import AppKit
import Core
import Kit

/// 大窗口左边的导航，分两组：看的和设置。暂停着的时候左下角写一句；有新版时“关于”那一项右头有个小标
final class Nav: Box {
    static let width: CGFloat = 196
    private static let high: CGFloat = 30, gap: CGFloat = 4
    private let ink: Ink, thumb: Plate, onPick: (WindowPage) -> Void
    private var items: [Item] = [], halted: (text: String, press: Press)?
    private(set) var page: WindowPage?
    /// 点了左下角“已暂停”那一句
    var onHalted: (() -> Void)?
    static let groups: [[WindowPage]] = [[.procs, .history, .body, .about, .stress], [.general, .display, .reads, .keys, .alerts, .clock, .me]]

    init(height: CGFloat, ink: Ink, onPick: @escaping (WindowPage) -> Void) {
        self.ink = ink; self.onPick = onPick
        thumb = Plate(ink, ink.isDark ? Ink.hex(0x2A2F35) : ink.paper, radius: 8, lift: .control)
        super.init(CGRect(x: 0, y: 0, width: Self.width, height: height)); layer!.backgroundColor = ink.side; add(thumb)
        // 大小先给好，底板才会铺；以后只挪位置
        thumb.frame = CGRect(x: 12, y: 52, width: 172, height: Self.high); thumb.isHidden = true
        var y: CGFloat = 52
        for (k, group) in Self.groups.enumerated() {
            // 组名高 16，上面空 12，下面空 4
            if k > 0 { add(TextLine(L("设置"), Fonts.text(Size.note), ink.ink2), 22, y - Self.gap + 24); y += 32 - Self.gap }
            for p in group { items.append(add(Item(p, ink) { onPick(p) }, 12, y)); y += Self.high + Self.gap }
        }
        setAccessibilityElement(true); setAccessibilityRole(.radioGroup); setAccessibilityLabel(L("导航")); place()
    }
    /// 选中的那块白，从原来那一项滑过去
    func show(_ p: WindowPage) {
        guard p != page, let to = items.first(where: { $0.page == p }) else { return }
        for i in items { i.isOn = i === to }
        let at = CGPoint(x: to.frame.midX, y: to.frame.midY)
        if page == nil { thumb.position = at; thumb.isHidden = false } else { Motion.set(thumb, "position", to: at, Motion.glide) }
        page = p
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); if !items.isEmpty { place() } }

    // MARK: 左下角

    private func place() { halted?.press.setFrameOrigin(NSPoint(x: 12, y: bounds.height - 60)) }
    /// 查到了新版，“关于”那一项右头写“有新版”；没有给空的
    func offer(_ v: String?) { items.first { $0.page == .me }?.mark(v == nil ? "" : L("有新版")) }
    /// 暂停着，写一句历史记到几点；没暂停给空的。点了去“读数”页的刷新频率，开关在那儿
    func halt(_ text: String?) {
        guard text != halted?.text else { return }; halted?.press.removeFromSuperview(); halted = nil
        if let text {
            let p = Press(CGRect(x: 0, y: 0, width: 172, height: 44), label: L("已暂停") + L("，") + text) { [weak self] in self?.onHalted?() }
            p.shade(ink.ink, radius: 8); p.add(TextLine(L("已暂停"), Fonts.text(Size.body, .semibold), ink.ink), 10, 18); p.add(TextLine(text, Fonts.text(Size.note), ink.ink2, limit: 156), 10, 36)
            halted = (text, add(p, 0, 0))
        }
        place()
    }
    /// 空白处能按住拖动窗口，和别的软件的侧栏一样
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }

    /// 一项：图标和名字
    private final class Item: Press {
        let page: WindowPage
        private let ink: Ink, line = TextLine(), icon: Glyph; private var veil: Layer!, badge: Tag?
        init(_ p: WindowPage, _ ink: Ink, pick: @escaping () -> Void) {
            page = p; self.ink = ink; icon = Glyph(Item.icon(p), 16, 1.5, ink.ink2)
            super.init(CGRect(x: 0, y: 0, width: 172, height: Nav.high), label: p.name, press: pick)
            veil = shade(ink.ink, radius: 8); add(icon, 10, 7); add(line, 36, 20); setAccessibilityRole(.radioButton); paint()
        }
        /// 右头的小标，空的是没有
        func mark(_ text: String) {
            badge?.removeFromSuperview(); badge = nil; if !text.isEmpty { let t = Tag(text, .blue, ink: ink); badge = add(t, bounds.width - 10 - t.frame.width, 5) }
            setAccessibilityLabel(text.isEmpty ? page.name : page.name + L("，") + text); paint()
        }
        /// 选中的停上去不再变色，它已经垫着一块白了
        var isOn = false { didSet { if isOn != oldValue { paint() } } }
        private func paint() { line.set(page.name, Fonts.text(Size.body, isOn ? .semibold : .regular), ink.ink, limit: (badge?.frame.minX ?? 174) - 44); icon.color = isOn ? ink.ink : ink.ink2; veil.isHidden = isOn; setAccessibilityValue(isOn ? 1 : 0) }
        private static func icon(_ p: WindowPage) -> Glyph.Name {
            switch p {
            case .procs: .list; case .history: .history; case .body: .deck; case .about: .info; case .stress: .gauge
            case .general: .gear; case .display: .bar; case .reads: .grid; case .keys: .command; case .alerts: .bell; case .clock: .globe; case .me: .about
            }
        }
    }
}
