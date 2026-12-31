import AppKit
import Core
import Kit

/// 大窗口：左边导航，右边一页。换页时放掉上一页，关窗时全放掉。
///
/// 只在看得见时读数、重画：收进程序坞、被别的窗口整个盖住时，告诉 Feed 什么都不要，露出来再接着。
public final class WindowController: NSObject, NSWindowDelegate {
    /// 窗口关了，该停的都停了
    public var onClose: (() -> Void)?
    public let window: NSWindow
    /// 历史页右边那一栏要外面帮忙的几样：流量、断网记录、去要权限、查公网地址。打开窗口以前给
    public var help = HistoryHelp()
    /// 现在该用哪一套颜色。别的库里的页照它画
    public var ink: Ink { .window(dark: window.effectiveAppearance.isDark) }
    private let feed: Feed, store: SettingsStore, make: (WindowPage) -> WindowPane?
    private let openHistory: () -> History
    /// 看到历史页才打开，关窗放掉
    private var history: History?
    private var root: Root?, nav: Nav?, pane: WindowPane?, page = WindowPage.procs
    /// 该重搭了，可是那一页正忙着，等它停下
    private var isStale = false
    private var focus: NSKeyValueObservation?

    /// make 给别的库里的页：进程、机身这些。返回 nil 就用这里自己的，这里也没有就写“还没做”。
    /// history 平时不用给，只读打开常驻程序写的那个库；预览和测试给示例的
    public init(feed: Feed, store: SettingsStore, history: @autoclosure @escaping () -> History = History(readOnly: true), make: @escaping (WindowPage) -> WindowPane?) {
        self.feed = feed; self.store = store; self.make = make; openHistory = history
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: Nav.width + WindowPane.width, height: WindowPane.height), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        super.init()
        window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden; window.isReleasedWhenClosed = false; window.tabbingMode = .disallowed
        // 照我们自己的颜色标准画，换成显示器的颜色留给系统合成时去做。不写明，窗口照显示器的标准画，系统就在这个进程里
        // 给每一种来源的颜色、图标各建一套 1.6 MB 的换算表，一直留着。写明以后走一遍十二页少占 3 MB，见 docs/03
        window.colorSpace = .sRGB
        // 宽是固定的，所以不进全屏，绿按钮是把高拉满
        window.collectionBehavior = .fullScreenNone; window.delegate = self; window.autorecalculatesKeyViewLoop = true
        // 空的工具栏只为把红黄绿按钮摆到和定稿一样靠里的位置，这是系统自己的摆法，不用每次再去挪
        window.toolbar = NSToolbar(identifier: "FastPeekWindow"); window.toolbarStyle = .unified; window.titlebarSeparatorStyle = .none
        focus = window.observe(\.firstResponder) { w, _ in MainActor.assumeIsolated { Self.reveal(w.firstResponder as? NSView) } }
        fit(); window.center(); window.setFrameAutosaveName("FastPeekWindow"); window.appearance = store.value.theme.appearance
        for e in [Feed.Event.tick, .clock] { feed.on(e, self) { [weak self] in self?.tick() } }
        feed.on(.fresh, self) { [weak self] in self?.offer() }
        store.watch(self) { [weak self] old, new in
            if old.paused != new.paused { self?.halt() }
            // 换了外观，最外面那块会知道，自己重搭
            if old.theme != new.theme { self?.window.appearance = new.theme.appearance }
        }
    }

    /// 打开某一页；开着就换过去。at 是看历史时先画哪一项，存着的随便哪一项都行：传感器的编号、core.3、fan.0。
    /// to 是停到页里的哪一块，像更新那张卡片、更新日志、刷新频率；已经在那一页的不重搭，只指一下
    public func show(_ page: WindowPage, at: Metric? = nil, to spot: WindowPane.Spot? = nil) {
        if let at { HistoryPane.look(at) }
        if root == nil || spot == nil || page != self.page { self.page = page; if root == nil { build() } else { turn(animated: true) } }
        if let spot { pane?.point(to: spot) }
    }

    /// 换了语言、换了主时区：字和时刻是搭的时候写好的，整个重搭一遍，还停在这一页
    public func rebuild() { if root != nil { build() } }

    // MARK: 搭起来

    private func fit() {
        // 屏幕放不下 720 高时（小屏幕选了大字），放矮一点，不然底下一截永远看不到
        let w = Nav.width + WindowPane.width, room = (window.screen ?? NSScreen.main)?.visibleFrame.height ?? .infinity
        window.contentMinSize = CGSize(width: w, height: min(WindowPane.height, room)); window.contentMaxSize = CGSize(width: w, height: .greatestFiniteMagnitude)
    }
    private func build() {
        if pane?.isBusy == true { isStale = true; return }
        isStale = false; let was = spot()
        let ink = ink, r = Root(window.contentView?.frame ?? .zero, dark: ink.isDark), n = Nav(height: r.frame.height, ink: ink) { [weak self] p in if p != self?.page { self?.show(p) } else { self?.pane?.revisit() } }
        n.onHalted = { [weak self] in self?.show(.reads, to: .pace) }; r.onAppearance = { [weak self] in self?.build() }; r.onSize = { [weak self] h in self?.nav?.setFrameSize(CGSize(width: Nav.width, height: h)); self?.pane?.setFrameSize(CGSize(width: WindowPane.width, height: h)) }
        r.add(n, 0, 0); r.layer!.backgroundColor = ink.page; window.backgroundColor = NSColor(cgColor: ink.page); root = r; nav = n; window.contentView = r; window.initialFirstResponder = r; turn(animated: false); back(to: was); halt(); offer()
    }
    /// 换右边那一页
    private func turn(animated: Bool) {
        guard let root, let nav else { return }
        drop(); if isStale { return build() }
        nav.show(page); window.title = page.name
        let p = make(page) ?? own(page); pane = p; p.onNeeds = { [weak self] in self?.tick() }; p.onGo = { [weak self] in self?.show($0, to: $1) }
        p.setFrameSize(CGSize(width: WindowPane.width, height: root.frame.height)); root.add(p, Nav.width, 0); tick()
        if animated, !Motion.isOff, let l = p.layer { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.toValue = 1; a.duration = 0.2; a.timingFunction = CAMediaTimingFunction(name: .easeOut); l.add(a, forKey: "in") }
        window.recalculateKeyViewLoop()
    }
    private func own(_ page: WindowPage) -> WindowPane {
        switch page {
        case .history: return HistoryPane(feed: feed, ink: ink, store: store, history: past(), help: help)
        default: return BlankPane(page, feed: feed, ink: ink, store: store)
        }
    }
    private func past() -> History { let h = history ?? openHistory(); history = h; return h }
    private func drop() { pane?.leave(); pane?.removeFromSuperview(); pane = nil }

    // MARK: 重搭以后接着

    /// 滚到了哪；键盘停在从外往里数第几个上；正打着字的，光标在哪
    private struct Spot { var top: CGFloat = 0, path: [Int] = [], caret: Int? }
    private var scroll: NSScrollView? { pane?.subviews.lazy.compactMap { $0 as? NSScrollView }.first }
    private func spot() -> Spot {
        var s = Spot(top: scroll?.contentView.bounds.minY ?? 0), v = window.firstResponder as? NSView
        // 打字时接着键盘的是系统借来的编辑器，输入框在它背后
        if let e = v as? NSTextView, e.isFieldEditor { s.caret = e.selectedRange().location; v = e.delegate as? NSView }
        while let x = v, x !== root { guard let i = (x.superview as? NSScrollView)?.contentView === x ? -1 : x.superview?.subviews.firstIndex(of: x) else { s.path = []; break }; s.path.insert(i, at: 0); v = x.superview }
        return s
    }
    private func back(to s: Spot) {
        var v = root as NSView?; for i in s.path { v = v.flatMap { i < 0 ? ($0 as? NSScrollView)?.contentView : $0.subviews.indices.contains(i) ? $0.subviews[i] : nil } }
        if let v, v !== root, window.makeFirstResponder(v), let at = s.caret, let e = window.firstResponder as? NSTextView {
            // 系统会把框里的字全选上，接着打就全没了
            e.setSelectedRange(NSRange(location: min(at, e.string.utf16.count), length: 0))
        }
        // 键盘停着的控件会自己滚进来，所以最后才滚
        if let scroll, case let c = scroll.contentView { c.scroll(to: c.constrainBoundsRect(CGRect(origin: CGPoint(x: 0, y: s.top), size: c.bounds.size)).origin); scroll.reflectScrolledClipView(c) }
    }

    // MARK: 暂停

    /// 历史记到哪一分钟。暂停的是常驻程序，大窗口照读，不写明就看不出历史停了
    private var ended: Date?
    private func halt() {
        guard store.value.paused, nav != nil else { return note() }
        let h = past(); ended = h.newest; note(); h.refresh { [weak self, weak h] in self?.ended = h?.newest; self?.note() }
    }
    private func note() {
        guard store.value.paused else { nav?.halt(nil); return }
        let now = feed.clock; nav?.halt(ended.map { L("历史记到 %@", Calendar.current.isDate($0, inSameDayAs: now) ? Format.clock($0) : When.moment($0, now: now)) } ?? L("期间无历史记录"))
    }

    /// 查到了新版，左边的“关于”带个小标
    private func offer() { nav?.offer(feed.fresh?.version) }

    /// 按 Tab 走到了没露出来的控件，把它滚进来。比一屏还高的是整张列表，不管
    private static func reveal(_ v: NSView?) {
        if let v, let clip = v.enclosingScrollView?.contentView, v !== clip.documentView, v.frame.height < clip.bounds.height { v.scrollToVisible(v.bounds.insetBy(dx: 0, dy: -16)) }
    }

    // MARK: 看不见就停

    /// 还没露过面时也算看得见，第一眼就要有数。露过面以后只听系统的：收进程序坞、被整个盖住、⌘H 藏起来，都算看不见
    private var wasSeen = false
    private var isSeen: Bool { !wasSeen || window.occlusionState.contains(.visible) }
    private func tick() {
        guard let pane else { return }
        if isStale, !pane.isBusy { return build() }
        note(); feed.need(isSeen ? pane.needs : [], for: self); if isSeen { pane.refresh(feed) }
    }
    public func windowDidChangeOcclusionState(_ n: Notification) { if window.occlusionState.contains(.visible) { wasSeen = true }; tick() }
    public func windowDidChangeScreen(_ n: Notification) { fit() }
    public func windowWillClose(_ n: Notification) {
        drop(); feed.need([], for: self); wasSeen = false; nav = nil; root = nil; window.contentView = nil; history = nil; HistoryPane.forget(); onClose?()
    }
}

/// 窗口里最外面的一块：高变了、深浅色换了，告诉控制器
private final class Root: Box {
    var onAppearance: (() -> Void)?, onSize: ((CGFloat) -> Void)?
    /// 里面是照哪一种画的
    private var dark: Bool
    init(_ frame: CGRect, dark: Bool) { self.dark = dark; super.init(frame) }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance(); let now = effectiveAppearance.isDark; guard now != dark else { return }; dark = now
        // 系统叫的时候正在画，等这一轮画完再重建
        DispatchQueue.main.async { [weak self] in self?.onAppearance?() }
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); onSize?(s.height) }
    // 窗口摆出来以前，系统要挑一个接键盘的，从最外面这块往后找：第一个能打字的框就亮起来，页面也跟着滚过去。
    // 那时由这块应下来，又不真接，键盘还在窗口手里，谁来接由那一页自己定。
    // 露着时不应，按 Tab 从它往后走：每回重搭都要把 initialFirstResponder 指给新的这块，不然 Tab 没处起头
    override var acceptsFirstResponder: Bool { window?.isVisible == false }
    override func becomeFirstResponder() -> Bool { false }
}

extension NSView {
    /// 这块屏一个点是几个像素
    var pixels: CGFloat { Box.forcedScale ?? window?.backingScaleFactor ?? 2 }
}
