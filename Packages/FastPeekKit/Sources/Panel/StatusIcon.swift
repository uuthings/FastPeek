import AppKit
import Core
import Kit

/// 菜单栏上的图标。放哪几块由 IconMaker 照设置拼，字和图的颜色跟着菜单栏的深浅走。
///
/// 画面放在按钮的 image 里，不往按钮里加图层：接着两块屏时，另一块屏上的那份是系统给按钮拍的快照，
/// 换了 image 才会重拍，加图层的会一直停在第一张；换 image 的还会和旁边的图标一起压暗。
public final class StatusIcon: NSObject {
    /// 点了一下，给的是图标在屏幕上的位置。接着两块屏时，系统先把真的图标挪到被点的那块屏上再叫这里
    public var onClick: ((Anchor) -> Void)?
    /// 右键，或者按着 ⌃ 点，出来的菜单，点了才来要。没给就当左键处理
    public var menu: (() -> NSMenu)?
    /// 菜单要出来了，面板该收起来
    var onMenu: (() -> Void)?
    /// 面板从这儿开着：下面垫一层底
    public var isOpen = false { didSet { take(); pad.isOpen = isOpen } }
    /// 刘海右边放不下，被系统整个藏起来了。变了就叫 onCut
    public private(set) var isCut = false
    public var onCut: ((Bool) -> Void)?

    private let feed: Feed, store: SettingsStore
    private let item = NSStatusBar.system.statusItem(withLength: 24), pad = IconPad()
    private(set) var face = IconFace()
    private var maker = IconMaker(), shown: IconFace?, minute = 0
    /// 读屏软件念的整句
    private(set) var said = ""

    /// name 是系统记它站哪儿用的，同时开着的几个不能重
    public init(feed: Feed, store: SettingsStore, name: String = "FastPeekIcon") {
        self.feed = feed; self.store = store; super.init()
        // 一定要自己起名字，不然系统给的是 Item-0，换不了。还没有位置的，旁边一放新图标（岛的小记号也算），它就往右跳好几格，
        // 停上几秒系统还会认死那儿，以后写什么数都不理（2026-12-27 量的，macOS 27.0）。垫一个很大的数，和刚装的软件一样站在最左边；拖过的照拖的来
        first = name; let name = UserDefaults.standard.string(forKey: nameKey) ?? name
        UserDefaults.standard.register(defaults: [StatusIcon.spotKey(name): 8000.0]); item.autosaveName = name
        guard let b = item.button else { return }
        b.imagePosition = .imageOnly; b.imageScaling = .scaleNone; (b.cell as? NSButtonCell)?.highlightsBy = []
        // 面板按下就开；菜单等松开再弹，按下就弹的话，系统会把接下来点图标的那一下吃掉（macOS 27）
        b.target = self; b.action = #selector(pressed); b.sendAction(on: [.leftMouseDown, .leftMouseUp, .rightMouseUp])
        // 垫在按钮下面，不放进按钮里：另一块屏的快照只拍按钮，那边就不会也垫上一块
        if let under = b.superview { pad.frame = CGRect(x: b.frame.minX - 7, y: b.frame.midY - 12, width: b.frame.width + 14, height: 24); under.addSubview(pad, positioned: .below, relativeTo: b) }
        for e in [Feed.Event.tick, .clock] { feed.on(e, self) { [weak self] in self?.beat() } }; feed.on(.fresh, self) { [weak self] in self?.take() }
        // 自己变宽变窄、别的图标挤过来、换到另一块屏，窗口都会动
        if let w = b.window { for n in [NSWindow.didResizeNotification, NSWindow.didMoveNotification, NSWindow.didChangeScreenNotification] { NotificationCenter.default.addObserver(self, selector: #selector(moved), name: n, object: w) } }
        // 哪一项都可能动到它：露不露面、样式、颜色、单位、停用的读数、主时区和城市、暂停。换了语言，照旧的字留的宽不算数了
        store.watch(self) { [weak self] old, new in
            guard let self else { return }; if old.language != new.language { maker = IconMaker() }
            if old.iconOn != new.iconOn { show(new.iconOn); moved() }; take()
        }
        // 每次启动都明着设一遍：系统会记住它上次是藏着的，不设的话，设置里开着也不出来
        item.isVisible = store.value.iconOn; take()
    }

    /// 现在在屏幕上的哪儿；设置里关掉了就没有。被刘海挤掉时，系统给的是它停放的位置，仍然在菜单栏上
    public var anchor: Anchor? {
        guard item.isVisible, let w = item.button?.window, let s = w.screen ?? NSScreen.main else { return nil }
        return Anchor(.icon, w.frame, .top, s)
    }
    /// 真的看得见时在哪，弹提醒用。设置里关了、被刘海挤没了、菜单栏跟着全屏藏起来了、黑着屏锁着屏，都是空的。当场看，不照上次记的
    var seen: Anchor? {
        guard !feed.dark, let a = anchor, let at = spot(), !Self.isCut(left: at.left, notch: at.notch), Self.isOut(a.rect, on: a.screen.frame, Self.bars()) else { return nil }; return a
    }
    /// 图标那一处的菜单栏露没露着
    static func isOut(_ icon: CGRect, on screen: CGRect, _ bars: [CGRect]) -> Bool { bars.contains { $0.contains(CGPoint(x: icon.midX, y: screen.maxY - 4)) } }
    /// 露在屏幕上的菜单栏，一块屏一条。藏起来时，它的窗口不在这份单子里。位置、层级、归谁都不要权限
    static func bars() -> [CGRect] {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.mainMenuWindow)), w[kCGWindowOwnerName as String] as? String == "Window Server", w[kCGWindowAlpha as String] as? Double ?? 0 > 0,
                  let r = (w[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return nil }
            // 单子里的坐标从主屏左上角算起
            return CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height)
        }
    }

    // MARK: 站在哪儿

    /// 菜单栏上的那个按钮，关掉了就没有。岛要知道它从哪到哪、菜单栏深不深
    public var button: NSStatusBarButton? { item.isVisible ? item.button : nil }
    /// 换个先后：岛要把左边的图标收起来时，自己先挪到看得见的这边来。数越大越靠左，约等于离屏幕右边多远
    public func move(to number: Double) {
        guard item.isVisible else { return }; let x = item.button?.window?.frame.minX, isStuck = asked.map { $0.number == number && $0.x == x } ?? false; asked = (number, x)
        // 藏一下再露面，系统才照新的数重排。藏的那一下会把数清掉，所以夹在中间写
        item.isVisible = false; if isStuck { rename() }; UserDefaults.standard.set(number, forKey: spotKey); item.isVisible = true
    }
    /// 上回叫它挪到哪，那时站在哪。同一个数又来叫，它却没动过，就是系统认死了这个名字站哪儿。重开也没用，换个名字就好
    private var asked: (number: Double, x: CGFloat?)?
    private func rename() {
        let d = UserDefaults.standard, n = (item.autosaveName ?? "").dropFirst(first.count); for k in [spotKey, keptKey] { d.removeObject(forKey: k) }
        item.autosaveName = first + String((Int(n) ?? 1) + 1); d.set(item.autosaveName, forKey: nameKey)
    }
    private var first = ""
    private var nameKey: String { "\(first) name" }
    /// 藏起来时系统会忘了它站哪儿，自己记一份，再露面时还给它
    private func show(_ on: Bool) {
        let d = UserDefaults.standard, kept = keptKey; if !on { d.set(d.object(forKey: spotKey), forKey: kept) } else if let at = d.object(forKey: kept) { d.set(at, forKey: spotKey) }; item.isVisible = on
    }
    /// 系统照图标的名字记着它站哪儿
    static func spotKey(_ name: String) -> String { "NSStatusItem Preferred Position \(name)" }
    var spotKey: String { StatusIcon.spotKey(item.autosaveName ?? "") }
    private var keptKey: String { "\(item.autosaveName ?? "") spot" }
    /// 测试完了不留下记着的位置
    func forget() { for k in [spotKey, keptKey, nameKey] { UserDefaults.standard.removeObject(forKey: k) } }

    // MARK: 点

    @objc private func pressed() { press(NSApp.currentEvent) }
    func press(_ e: NSEvent?) {
        let keys = e?.modifierFlags ?? []
        switch e?.type {
        // 按着 ⌘ 是要拖动图标换位置，那是系统的事；按着 ⌃ 的等松开
        case .leftMouseDown where !keys.isDisjoint(with: [.command, .control]): return
        case .leftMouseUp where !keys.contains(.control): return
        case .leftMouseUp, .rightMouseUp: if let m = menu?() { return pop(m) }
        // 读屏软件按的不是鼠标事件
        default: break
        }
        if let anchor { onClick?(anchor) }
    }
    private func pop(_ m: NSMenu) {
        onMenu?(); let mouse = NSEvent.mouseLocation
        // 右键点的是另一块屏上的那份：系统不像左键那样先把真的图标挪过去，菜单会弹在这块屏上，要自己摆
        if let w = item.button?.window, let here = w.screen, let there = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }), there != here {
            return popUp(m, Self.corner(w.frame, here.frame, there.frame, bar: there.menuBar, mouse))
        }
        popUp(m, nil)
    }
    /// 把菜单弹到屏幕上，左上角在 at；没给就由系统摆。测试时换掉：真弹出来会停在那儿等人点
    lazy var popUp: (NSMenu, CGPoint?) -> Void = { [weak self] m, at in
        if let at { m.popUp(positioning: nil, at: at, in: nil); return }
        // 系统只在挂着菜单时才会摆好位置弹出来；一直挂着，左键就也成了弹菜单
        guard let item = self?.item else { return }; item.menu = m; item.button?.performClick(nil); item.menu = nil
    }
    /// 另一块屏上，菜单的左上角摆在哪，和系统自己摆的一样。两块屏的图标都从右边排起，离右边一样远；那边排得不一样，就摆在鼠标下面
    static func corner(_ icon: CGRect, _ here: CGRect, _ there: CGRect, bar: CGFloat, _ mouse: CGPoint) -> CGPoint {
        let x = there.maxX - here.maxX + icon.minX
        // 给的是第一行的位置，菜单自己上面还有 5 点的边
        return CGPoint(x: ((x...x + icon.width).contains(mouse.x) ? x : mouse.x - icon.width / 2) - 5, y: there.maxY - bar - 4 - 5)
    }

    // MARK: 有没有被刘海挡住

    /// 等它停稳再看。改了宽，窗口先原地往右长，几十毫秒后才跳到真正的位置
    @objc private func moved() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(look), object: nil); perform(#selector(look), with: nil, afterDelay: 0.3)
    }
    @objc func look() {
        let now = item.isVisible && (spot().map { Self.isCut(left: $0.left, notch: $0.notch) } ?? isCut)
        if now != isCut { isCut = now; onCut?(now) }
    }
    /// 图标的窗口左边在哪，那块屏的刘海右边到哪（没有刘海就是空的）。还没摆上去时说不准：刚建好的停在屏幕最左边。测试时换掉
    lazy var spot: () -> (left: CGFloat, notch: CGFloat?)? = { [weak self] in
        guard let w = self?.item.button?.window, let s = w.screen, w.frame.minX > s.frame.minX else { return nil }
        return (w.frame.minX, s.auxiliaryTopRightArea?.minX)
    }
    /// 藏没藏，系统的那几个“看得见”都说看得见，只有窗口的位置说得准。量过（2026-12-23，macOS 27，刘海右边到 956.5）：
    /// 左边最远到 976 还看得见，再宽 1 点就没了；一没了，报的位置自己再往左跳 8 点，最右是 967。线划在这两个数中间
    static func isCut(left: CGFloat, notch: CGFloat?) -> Bool { notch.map { left < $0 + 15 } ?? false }

    // MARK: 画面

    /// 数来了，或者钟走了。每整分钟顺便看一眼还在不在，免得哪次挪动没告诉我们
    private func beat() {
        take(); let m = Int(feed.clock.timeIntervalSince1970) / 60; if m != minute { minute = m; moved() }
    }
    /// 照设置和现在的数画一遍，一样就不动。藏着时不画
    private func take() {
        guard item.isVisible, let b = item.button else { return }; let new = store.value.nudge == .icon ? feed.fresh?.version : nil
        face = maker.make(store.value, feed); face.isOpen = isOpen; face.isFresh = new != nil
        let all = L("FastPeek，%@", maker.spoken) + (new.map { L("，") + L("有新版 %@", $0) } ?? ""); if all != said { said = all; b.setAccessibilityLabel(all) }
        let tip = new.map { L("有新版 %@，点击查看", $0) } ?? L("打开或收起面板"); if tip != b.toolTip { b.toolTip = tip }
        guard face != shown else { return }; shown = face
        let f = face, w = f.width, i = NSImage(size: NSSize(width: w, height: IconFace.height), flipped: true) { _ in
            // 一次更新要画好几遍：每块屏各自的深浅、各自的倍数
            MainActor.assumeIsolated { NSGraphicsContext.current.map { f.draw($0.cgContext, dark: Ink.of(.currentDrawing()).isDark) } != nil }
        }
        i.cacheMode = .never
        if item.length != w { item.length = w }
        b.image = i
    }
}

/// 图标下面垫的那层底：面板开着时一直有，鼠标停着时淡淡地有
private final class IconPad: NSView {
    var isOpen = false { didSet { if isOpen != oldValue { paint() } } }
    private var isOver = false { didSet { if isOver != oldValue { paint() } } }
    init() {
        super.init(frame: .zero); wantsLayer = true; layer?.cornerRadius = 6; autoresizingMask = [.width]
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override func mouseEntered(with event: NSEvent) { isOver = true }
    override func mouseExited(with event: NSEvent) { isOver = false }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); paint() }
    private func paint() { if let layer { Motion.set(layer, "backgroundColor", to: isOpen ? BarInk.pad(dark: Ink.of(effectiveAppearance).isDark) : isOver ? BarInk.hover : nil, 0.12) } }
}
