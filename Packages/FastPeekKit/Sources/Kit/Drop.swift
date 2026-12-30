import AppKit
import Core

// 下拉。单子自己画，不用系统的菜单：系统的会从选中的那一项往上展开，项一多就够不着。
// 一律朝下，点开停在选中的那一项；底下不够高就在单子里滚。单子是个小窗，能伸到大窗口外面去。

/// 单子里的一项
public struct Pick: Equatable {
    /// 写什么；归在哪一组（和前一项不同时，上面写一行组名）；打字找它时还认哪几个字
    public var title: String, group: String, also: String
    public init(_ title: String, group: String = "", also: String = "") { self.title = title; self.group = group; self.also = also }
}

/// 不管在哪儿按了鼠标都说一声：鼠标在哪，按着的是自己的哪扇窗口（空的是别人的）。留着它就一直看，放掉就停。
///
/// 不用系统的全局监听：0.0.3 装着它，点别的软件面板却不收，同样的写法放在没有窗口的小程序里一下不漏，原因没查到底（2026-12-28，macOS 27.0）。
/// 系统另外记着鼠标一共按了几下，不要权限，也不管那一下归谁，所以看这个数变没变。看着时约占 0.25% CPU，只在面板、单子开着时看
public final class Presses {
    private let count: () -> UInt32, run: (CGPoint, NSWindow?) -> Void
    private var seen: UInt32
    nonisolated(unsafe) private var timer: Timer?

    /// count 测试时换掉
    public init(count: @escaping () -> UInt32 = Presses.count, _ run: @escaping (CGPoint, NSWindow?) -> Void) {
        self.count = count; self.run = run; seen = count()
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        t.tolerance = 0.02; RunLoop.main.add(t, forMode: .common); timer = t
    }
    deinit { timer?.invalidate() }
    nonisolated public static func count() -> UInt32 { [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown].reduce(0) { $0 &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: $1) } }
    public func look() {
        let n = count(); guard n != seen else { return }; seen = n
        let p = NSEvent.mouseLocation; run(p, NSApp.window(withWindowNumber: NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: 0)))
    }
}

/// 点开的那张单子，同一时刻只有一张
public final class Drop {
    public private(set) static var open: Drop?
    private let from: NSView, ink: Ink, all: [Pick], now: Int?, take: (Int) -> Void, gone: () -> Void
    private let panel: FloatingPanel, list: Rows, scroll: ThinScroll, card: Box, plate: Plate, find: Entry?, most: CGFloat
    private var watch: [Any] = [], notes: [NSObjectProtocol] = [], presses: Presses?
    /// 影子要的边
    private static let margin: CGFloat = 40

    /// from 是从哪个控件点开的，单子和它一样宽，字长就再宽些。toRight 是和它的右边对齐。hint 给了，单子顶上放一个找东西的框
    @discardableResult public static func toggle(_ from: NSView, _ all: [Pick], now: Int?, hint: String? = nil, toRight: Bool = false, ink: Ink, take: @escaping (Int) -> Void, gone: @escaping () -> Void = {}) -> Drop? {
        if let o = open { o.close(); if o.from === from { return nil } }
        guard !all.isEmpty else { return nil }
        let d = Drop(from, all, now, hint, toRight, ink, take, gone); open = d; return d
    }
    private init(_ from: NSView, _ all: [Pick], _ now: Int?, _ hint: String?, _ toRight: Bool, _ ink: Ink, _ take: @escaping (Int) -> Void, _ gone: @escaping () -> Void) {
        self.from = from; self.ink = ink; self.all = all; self.now = now; self.take = take; self.gone = gone
        let at = from.window.map { $0.convertToScreen(from.convert(from.bounds, to: nil)) } ?? from.bounds, room = from.window.flatMap { ($0.screen ?? NSScreen.main)?.visibleFrame } ?? CGRect(x: -4000, y: -4000, width: 8000, height: 8000)
        list = Rows(ink, all, now: now); let head: CGFloat = hint == nil ? 0 : 36, w = max(from.bounds.width, list.wants, hint == nil ? 0 : 200)
        // 最多 280 高；屏幕底下不够就矮一点，至少露三项
        most = max(Rows.row * 3, min(280, at.minY - 4 - room.minY - 8 - head - 8)); let h = min(list.high, most), size = CGSize(width: w, height: h + head + 8)
        var x = toRight ? at.maxX - size.width : at.minX; x = min(max(x, room.minX + 8), room.maxX - 8 - size.width); let m = Drop.margin
        panel = FloatingPanel(CGRect(x: x - m, y: max(at.minY - 4 - size.height, room.minY + 8) - m, width: size.width + m * 2, height: size.height + m * 2), level: .init(rawValue: (from.window?.level.rawValue ?? 0) + 1), takesKeys: hint != nil)
        card = Box(size.width, size.height); plate = Plate(ink, ink.float, radius: 8, lift: .float, edge: ink.hair); plate.frame = card.bounds; card.add(plate)
        list.setFrameSize(NSSize(width: size.width - 8, height: list.high)); scroll = ThinScroll(list); scroll.frame = CGRect(x: 4, y: 4 + head, width: size.width - 8, height: h); card.addSubview(scroll)
        find = hint.map { Entry($0, hint: $0, icon: .search, width: size.width - 8, height: 32, plain: true, ink: ink) }
        let holder = Box(panel.frame.width, panel.frame.height); holder.add(card, m, m); panel.contentView = holder
        if let find { card.add(find, 4, 4); find.onChange = { [weak self] in self?.filter($0) }; find.onKey = { [weak self] in self?.key($0) ?? false } }
        list.onTake = { [weak self] in self?.pick($0) }; list.reveal(middle: true); start()
    }
    /// 整张单子的样子，四周带影子的边。给预览出图用
    public var view: Box? { panel.contentView as? Box }
    /// 打了几个字，只留对得上的，单子跟着变短
    public func filter(_ words: String) {
        list.filter(words); let h = min(list.high, most); list.setFrameSize(NSSize(width: list.frame.width, height: list.high)); scroll.setFrameSize(NSSize(width: scroll.frame.width, height: h))
        card.setFrameSize(NSSize(width: card.frame.width, height: scroll.frame.minY + h + 4)); plate.frame = card.bounds; list.reveal(middle: words.isEmpty)
    }
    public var titles: [String] { list.shown.map { all[$0].title } }
    public func pick(_ i: Int) { close(); take(i) }
    public func key(_ k: Entry.Key) -> Bool {
        switch k {
        case .up: list.move(-1); case .down: list.move(1)
        case .enter: if let i = list.at { pick(i) }
        case .escape: close(); from.window?.makeFirstResponder(from.acceptsFirstResponder ? from : nil)
        }
        return true
    }
    private func start() {
        guard let w = from.window else { return }
        w.addChildWindow(panel, ordered: .above); if let find { panel.makeKey(); find.focus() }
        if !Motion.isOff { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.duration = Motion.fast; panel.contentView?.layer?.add(a, forKey: "in") }
        let inside: (NSEvent) -> Bool = { [weak self] e in e.window === self?.panel }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel], handler: { [weak self] e in
            guard let self, !inside(e) else { return e }
            // 点回那个控件自己，交给它收
            if e.type == .leftMouseDown, e.window === from.window, from.bounds.contains(from.convert(e.locationInWindow, from: nil)) { return e }
            close(); return e
        }) { watch.append(m) }
        // 按在自己窗口上的，上面那个管
        presses = Presses { [weak self] _, on in if on == nil { self?.close() } }
        // 有打字框的，按键先给它；没有的在这里接住
        if find == nil, !(from is Entry), let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            guard let self else { return e }
            switch e.keyCode {
            case 125: list.move(1); case 126: list.move(-1); case 121: list.move(8); case 116: list.move(-8); case 115: list.move(-9999); case 119: list.move(9999)
            case 36, 76, 49: return key(.enter) ? nil : e
            case 53: return key(.escape) ? nil : e
            case 48: close(); return e
            default: return e
            }
            return nil
        }) { watch.append(m) }
        for n in [NSWindow.willCloseNotification, NSWindow.didResignKeyNotification, NSWindow.didMiniaturizeNotification] {
            notes.append(NotificationCenter.default.addObserver(forName: n, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self, n != NSWindow.didResignKeyNotification || !self.panel.isKeyWindow { self.close() } }
            })
        }
    }
    public func close() {
        guard Drop.open === self else { return }; Drop.open = nil
        watch.forEach(NSEvent.removeMonitor); notes.forEach(NotificationCenter.default.removeObserver); watch = []; notes = []; presses = nil
        panel.parent?.removeChildWindow(panel); panel.orderOut(nil); if find != nil { from.window?.makeKey() }; gone()
    }

    /// 单子里的行。时区那种有几百项，只画看得见的
    fileprivate final class Rows: Box {
        static let row: CGFloat = 28, group: CGFloat = 26
        private let ink: Ink, all: [Pick], now: Int?, back = Layer(), check: Glyph
        private var spots: [(item: Int?, title: String, y: CGFloat)] = [], drawn: [Int: [TextLine]] = [:], words = "", area: NSTrackingArea?
        /// 给读屏软件看的那几项。系统只记着它们，不替我们留着，所以单子开着就一直留在这里
        private var voices: [Int: Spot] = [:]
        private(set) var shown: [Int], at: Int?, high: CGFloat = 0
        var onTake: ((Int) -> Void)?

        init(_ ink: Ink, _ all: [Pick], now: Int?) {
            self.ink = ink; self.all = all; self.now = now; shown = Array(all.indices); at = now; check = Glyph(.check, 14, 2, ink.accentText)
            super.init(.zero); back.cornerRadius = 6; back.backgroundColor = ink.press; add(back); addSubview(check); lay()
            setAccessibilityElement(true); setAccessibilityRole(.list)
        }
        /// 最长的一项要多宽：左右各 8，右头留一个勾
        var wants: CGFloat { (all.map { TextLine($0.title, Fonts.text(Size.body, .semibold), ink.ink).width }.max() ?? 0).rounded(.up) + 16 + 30 + 8 }
        private func lay() {
            spots = []; high = 0; var group = ""
            for i in shown { if !all[i].group.isEmpty, all[i].group != group { group = all[i].group; spots.append((nil, group, high)); high += Rows.group }; spots.append((i, all[i].title, high)); high += Rows.row }
            if shown.isEmpty { spots.append((nil, L("未找到“%@”", words), 0)); high = 36 }
            drawn.values.joined().forEach { $0.removeFromSuperlayer() }; drawn = [:]; draw(); paint()
        }
        func filter(_ s: String) {
            words = s.trimmingCharacters(in: .whitespaces); let q = words.lowercased()
            shown = q.isEmpty ? Array(all.indices) : all.indices.filter { "\(all[$0].title) \(all[$0].group) \(all[$0].also)".lowercased().contains(q) }
            at = q.isEmpty ? now : shown.first; lay()
        }
        func move(_ d: Int) {
            guard !shown.isEmpty else { return }; let i = at.flatMap { shown.firstIndex(of: $0) } ?? (d > 0 ? -1 : shown.count); at = shown[min(max(i + d, 0), shown.count - 1)]; paint(); reveal()
            if let at, let window { NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [.announcement: all[at].title, .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
        }
        private var spot: CGRect? { at.flatMap { a in spots.first { $0.item == a } }.map { CGRect(x: 0, y: $0.y, width: bounds.width, height: Rows.row) } }
        func reveal(middle: Bool = false) {
            guard let r = spot, let clip = enclosingScrollView?.contentView else { return }
            if middle { clip.scroll(to: NSPoint(x: 0, y: min(max(0, r.midY - clip.bounds.height / 2), max(0, high - clip.bounds.height)))) } else { scrollToVisible(r.insetBy(dx: 0, dy: -4)) }
            draw()
        }
        private func paint() {
            back.isHidden = spot == nil; if let r = spot { back.frame = r }
            let mine = now.flatMap { n in spots.first { $0.item == n } }; check.isHidden = mine == nil; if let mine { check.setFrameOrigin(NSPoint(x: bounds.width - 22, y: mine.y + 7)) }
        }
        /// 露出来的几行写上字，滚出去的拿掉
        private func draw() {
            let v = enclosingScrollView?.contentView.bounds ?? bounds, top = v.minY - 60, low = v.maxY + 60
            for (k, s) in spots.enumerated() {
                let isIn = s.y + Rows.row > top && s.y < low
                if !isIn { drawn.removeValue(forKey: k)?.forEach { $0.removeFromSuperlayer() }; continue }
                guard drawn[k] == nil else { continue }; let isNow = s.item != nil && s.item == now, t = TextLine()
                if s.item == nil { t.set(s.title, shown.isEmpty ? Fonts.text(Size.body) : Fonts.text(Size.note, .medium), ink.ink2) } else { t.set(marked(s.title, Fonts.text(Size.body, isNow ? .semibold : .regular))) }
                add(t, 8, s.y + (s.item != nil ? 19 : shown.isEmpty ? 22 : 18)); drawn[k] = [t]
            }
        }
        /// 对上的那几个字写成蓝的
        private func marked(_ t: String, _ f: NSFont) -> [TextLine.Run] {
            guard !words.isEmpty, let r = t.range(of: words, options: .caseInsensitive) else { return [.init(t, f, ink.ink)] }
            return [.init(String(t[..<r.lowerBound]), f, ink.ink), .init(String(t[r]), Fonts.text(Size.body, .semibold), ink.accentText), .init(String(t[r.upperBound...]), f, ink.ink)]
        }
        override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); paint(); draw() }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow(); guard let clip = enclosingScrollView?.contentView else { return }; clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(slid), name: NSView.boundsDidChangeNotification, object: clip); draw()
        }
        @objc private func slid() { draw() }
        override func updateTrackingAreas() {
            super.updateTrackingAreas(); if let area { removeTrackingArea(area) }
            let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a
        }
        private func item(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return spots.first { $0.item != nil && p.y >= $0.y && p.y < $0.y + Rows.row }?.item }
        override func mouseMoved(with e: NSEvent) { if let i = item(e), i != at { at = i; paint() } }
        override func mouseUp(with e: NSEvent) { if let i = item(e) { onTake?(i) } }
        override func accessibilityChildren() -> [Any]? {
            spots.compactMap { s in s.item.map { i in
                let e = voices[i] ?? voice(i, s.title)
                e.setAccessibilityFrame(window?.convertToScreen(convert(CGRect(x: 0, y: s.y, width: bounds.width, height: Rows.row), to: nil)) ?? .zero); return e
            } }
        }
        private func voice(_ i: Int, _ title: String) -> Spot {
            let e = Spot(); e.setAccessibilityRole(.menuItem); e.setAccessibilityLabel(title); e.setAccessibilityParent(self); e.setAccessibilityValue(i == now ? 1 : 0); e.press = { [weak self] in self?.onTake?(i) }
            voices[i] = e; return e
        }
        /// 系统的这个类不分线程，读屏软件只在主线程上叫它
        private nonisolated final class Spot: NSAccessibilityElement {
            nonisolated(unsafe) var press: (@MainActor () -> Void)?
            override func accessibilityPerformPress() -> Bool { let go = press; MainActor.assumeIsolated { go?() }; return go != nil }
        }
    }
}

/// 设置里“几样选一样”的：写着现在是哪样，点开一张单子。八样以内用它；再多，单子顶上自己多一个找东西的框
public final class Choice: Press {
    /// plain 是一个控件。另两种用在一句话里：平时没有底，停上去才有；head 是开头的名字，soft 是中间的字
    public enum Look { case plain, head, soft }
    /// 归在组里的那些，接着前面的往下数
    public typealias More = (name: String, parts: [(title: String, names: [String])])
    private let ink: Ink, line = TextLine(), sign: Glyph, list: () -> [Pick], pick: (Int) -> Void, look: Look, least: CGFloat, most: CGFloat, hint: String?
    private var plate: Plate?, on = 0
    /// 单子要列出来了。开着的时候名单可能变（拔了一块盘），第几个是谁，要记下这一刻的
    public var onOpen: (() -> Void)?

    /// 宽跟着现在选的那个走，最窄 104；写了 least 就照它的，几个上下对齐、放在一句话里时用。most 是最宽多少，名字太长就截
    public init(_ name: String, _ look: Look = .plain, least: CGFloat = 0, most: CGFloat = .infinity, hint: String? = nil, ink: Ink, list: @escaping () -> [Pick], pick: @escaping (Int) -> Void) {
        self.ink = ink; self.list = list; self.pick = pick; self.look = look; self.least = least > 0 || look != .plain ? least : 104; self.most = most; self.hint = hint; sign = Glyph(.chevron, look == .plain ? 14 : 10, 1.6, ink.ink2)
        super.init(CGRect(x: 0, y: 0, width: 0, height: 28), label: name)
        if look == .plain { let p = Plate(ink, ink.float, radius: 8, lift: .control, edge: ink.edge, inside: true); add(p); plate = p }
        shade(ink.ink, radius: 8); add(line, look == .plain ? 12 : 6, 19); addSubview(sign)
        setAccessibilityRole(.popUpButton); onPress = { [weak self] in self?.open() }; set(0)
    }
    public convenience init(_ name: String, _ look: Look = .plain, least: CGFloat = 0, most: CGFloat = .infinity, ink: Ink, more: (() -> More)? = nil, _ names: @escaping () -> [String], pick: @escaping (Int) -> Void) {
        self.init(name, look, least: least, most: most, ink: ink, list: { names().map { Pick($0) } + (more?().parts.flatMap { p in p.names.map { Pick($0, group: p.title) } } ?? []) }, pick: pick)
    }
    /// 选着第几个。名字要自己写时给 word
    public func set(_ i: Int, _ word: String? = nil) {
        let all = list(), now = word ?? (all.indices.contains(i) ? all[i].title : ""), side: CGFloat = look == .plain ? 38 : 25, font = Fonts.text(Size.body, look == .soft ? .regular : .medium); on = i; setAccessibilityValue(now)
        line.set(now, font, look == .soft ? ink.ink2 : ink.ink, limit: most - side); tip((now as NSString).size(withAttributes: [.font: font]).width > most - side ? now : "", ink: ink)
        setFrameSize(NSSize(width: max(least, ceil(line.width) + side), height: 28)); plate?.frame = bounds
        sign.setFrameOrigin(look == .plain ? NSPoint(x: bounds.width - 22, y: 7) : NSPoint(x: bounds.width - 15, y: 9))
    }
    /// 单子里现在有哪些
    public var picks: [Pick] { list() }
    /// 单子开着，挑第几个
    public func choose(_ i: Int) { pick(i) }
    /// 点开、挑第几个，一口气做完
    public func take(_ i: Int) { onOpen?(); pick(i) }
    @discardableResult public func open() -> Drop? {
        onOpen?(); let all = list(), isRight = (window?.contentView?.bounds.width).map { convert(bounds, to: nil).maxX > $0 / 2 } ?? false
        return Drop.toggle(self, all, now: on, hint: hint ?? (all.count > 8 ? L("搜索") : nil), toRight: look == .plain && isRight, ink: ink, take: { [weak self] in self?.pick($0) })
    }
    override public func keyDown(with e: NSEvent) { if e.keyCode == 125 || e.keyCode == 126 { if !isDimmed { open() } } else { super.keyDown(with: e) } }
}
