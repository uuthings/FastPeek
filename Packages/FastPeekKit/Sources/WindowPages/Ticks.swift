import AppKit
import Core
import Kit

/// 勾选单：一次挑好几样再动手。浮在按钮旁边，一开始都勾着，要留的点掉；左下角全选，右下角取消和动手，一样没勾就按不动。
/// 尺寸照定稿的部件样板
final class Ticks: Box {
    struct Item { var name: String, note: String, has = true }
    static let width: CGFloat = 328
    private static let row: CGFloat = 28

    /// 摆在 v 旁边，下面放不下就往上，不出窗口。picked 是勾着哪几样，不给就是能勾的全勾上。yes 拿到的是挑了第几样
    static func open(by v: NSView, in pane: NSView, _ title: String, _ note: String, _ items: [Item], picked: Set<Int>? = nil, button: String, ink: Ink, yes: @escaping (Set<Int>) -> Void) -> Ticks {
        let host = pane.window?.contentView ?? pane, was = pane.window?.firstResponder as? NSView, hasKeys = was.map { $0 === v || $0.isDescendant(of: v) } == true
        let t = Ticks(title, note, items, picked, button, ink, yes), c = Cover(host.bounds, t, by: v); t.back = hasKeys ? v : nil; t.cover = c; c.autoresizingMask = [.width, .height]; c.add(t, 0, 0); host.addSubview(c); c.place()
        if !Motion.isOff {
            for (k, from, to) in [("opacity", 0.0, 1.0), ("transform.translation.y", -4, 0)] {
                let a = CABasicAnimation(keyPath: k); a.fromValue = from; a.toValue = to; a.duration = Motion.fast; a.timingFunction = Motion.ease; t.layer!.add(a, forKey: k)
            }
        }
        t.window?.makeFirstResponder(t); if hasKeys { t.point() }; NSAccessibility.post(element: host, notification: .layoutChanged, userInfo: [.uiElements: [t]]); return t
    }

    private let ink: Ink, button: String, go: PushButton, gate: Gate, no: PushButton, all: Tick, rows: [Tick], ring = Layer(), done: (Set<Int>) -> Void
    /// 键盘停在哪一样上，一开始是“取消”
    private var at: Press
    private weak var back: NSView?
    private weak var cover: Cover?

    private init(_ title: String, _ note: String, _ items: [Item], _ picked: Set<Int>?, _ button: String, _ ink: Ink, _ yes: @escaping (Set<Int>) -> Void) {
        self.ink = ink; self.button = button; done = yes; let w = Self.width, pad: CGFloat = 16
        rows = items.enumerated().map { i, x in Tick(x.name, x.note, width: w - 16, off: !x.has, on: x.has && picked?.contains(i) != false, ink: ink) }
        all = Tick(L("全选"), "", width: nil, off: false, on: true, ink: ink); no = PushButton(L("取消"), ink: ink); go = PushButton(button, .stop, ink: ink); gate = Gate(go); at = no
        let top: CGFloat = 62, foot = top + Self.row * CGFloat(items.count) + 16
        super.init(CGRect(x: 0, y: 0, width: w, height: foot + 28 + pad))
        let plate = Plate(ink, ink.float, radius: 14, lift: .float, edge: ink.hair); plate.frame = bounds; add(plate)
        add(TextLine(title, Fonts.text(Size.body, .semibold), ink.ink, limit: w - pad * 2), pad, 30); add(TextLine(note, Fonts.text(Size.note), ink.ink2, limit: w - pad * 2), pad, 50)
        for (i, r) in rows.enumerated() { add(r, 8, top + CGFloat(i) * Self.row); r.onPress = { [weak self, weak r] in if let self, let r { r.state = r.state == .on ? .off : .on; count() } } }
        add(all, 8, foot); add(gate, w - pad - gate.frame.width, foot); add(no, gate.frame.minX - 8 - no.frame.width, foot)
        // 勾了一部分时点它，先全勾上
        all.onPress = { [weak self] in guard let self else { return }; let on: Tick.State = all.state == .on ? .off : .on; for r in rows where !r.isOff { r.state = on }; count() }
        no.onPress = { [weak self] in self?.close() }; go.onPress = { [weak self] in guard let self else { return }; let p = self.picked; close(); done(p) }
        ring.borderWidth = 2; ring.borderColor = ink.accent; ring.isHidden = true; ring.zPosition = 1; add(ring)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(title + " " + note); count()
    }
    /// 勾着第几样
    var picked: Set<Int> { Set(rows.indices.filter { rows[$0].state == .on }) }
    private func count() {
        let can = rows.count { !$0.isOff }, n = picked.count; all.state = n == can ? .on : n > 0 ? .some : .off; gate.isOff = n == 0
        // 按不动时不涂满：淡了的红和别的红混在一起看不清
        go.set(button, n == 0 ? .plain : .stop); if at === go, n == 0 { at = no; point(!ring.isHidden) }
    }
    func close() {
        guard let c = cover else { return }; cover = nil; let w = window; c.removeFromSuperview(); if let back { w?.makeFirstResponder(back) }
    }

    // MARK: 键盘

    override var acceptsFirstResponder: Bool { true }
    /// 上下键在勾之间走，Tab 走一圈，空格勾上、去掉，回车按停着的那个。按过键才描出停在哪
    override func keyDown(with e: NSEvent) {
        let ticks = rows.filter { !$0.isOff } + [all], ring: [Press] = ticks + [no] + (gate.isOff ? [] : [go]), i = ticks.firstIndex { $0 === at }, k = ring.firstIndex { $0 === at } ?? 0
        switch e.keyCode {
        case 53: close()
        case 125: at = i.map { ticks[min($0 + 1, ticks.count - 1)] } ?? ticks[0]; point()
        case 126: at = i.map { ticks[max($0 - 1, 0)] } ?? all; point()
        case 48: at = ring[(k + (e.modifierFlags.contains(.shift) ? ring.count - 1 : 1)) % ring.count]; point()
        case 49, 36, 76: at.onPress?()
        default: super.keyDown(with: e)
        }
    }
    private func point(_ on: Bool = true) {
        let r = at.convert(at.bounds, to: self).insetBy(dx: -4, dy: at is Tick ? 0 : -4); ring.frame = r; ring.cornerRadius = at is Tick ? 6 : 12; ring.isHidden = !on
        if on { NSAccessibility.post(element: at, notification: .focusedUIElementChanged) }
    }
    override nonisolated var accessibilityFocusedUIElement: Any? { nonisolated(unsafe) var it: Any = self; MainActor.assumeIsolated { it = at }; return it }
    // 点在单子的空处不能漏给垫着的那层
    override func mouseDown(with e: NSEvent) {}
    override func mouseUp(with e: NSEvent) {}

    /// 一行一个勾：方框 16，名字，右头一句说明。勾不了的变淡
    private final class Tick: Press {
        enum State { case off, some, on }
        let isOff: Bool
        private let ink: Ink, back = Layer(), sign: Glyph, dash = Layer()
        /// width 不给就照名字的长短
        init(_ name: String, _ note: String, width: CGFloat?, off: Bool, on: Bool, ink: Ink) {
            self.ink = ink; isOff = off; state = on ? .on : .off; sign = Glyph(.check, 12, 1.8, ink.on)
            let t = TextLine(name, Fonts.text(), ink.ink), n = TextLine(note, Fonts.text(Size.note), ink.ink2)
            super.init(CGRect(x: 0, y: 0, width: width ?? ceil(t.width) + 42, height: Ticks.row), label: name)
            shade(ink.ink, radius: 6); back.frame = CGRect(x: 8, y: 6, width: 16, height: 16); back.cornerRadius = 4; back.borderColor = ink.tick2; add(back); add(sign, 10, 8)
            dash.frame = CGRect(x: 12, y: 13, width: 8, height: 2); dash.backgroundColor = ink.on; add(dash); add(t, 34, 18.5); add(n, bounds.width - 8, 18, .right)
            setAccessibilityRole(.checkBox); setAccessibilityHelp(note); setAccessibilityEnabled(!off); if off { alphaValue = 0.4 }; paint()
        }
        var state: State { didSet { if state != oldValue { paint() } } }
        private func paint() {
            back.backgroundColor = state == .off ? nil : ink.accent; back.borderWidth = state == .off ? 1 : 0; sign.isHidden = state != .on; dash.isHidden = state != .some
            // 勾了一部分，读屏软件念“混合”
            setAccessibilityValue(state == .on ? 1 : state == .off ? 0 : 2)
        }
        override func hitTest(_ p: NSPoint) -> NSView? { isOff ? nil : super.hitTest(p) }
        override func accessibilityPerformPress() -> Bool { !isOff && super.accessibilityPerformPress() }
    }

    /// 单子开着时垫在整扇窗口上：点单子外面就收掉，那一下不算点别的
    private final class Cover: Box {
        private unowned let card: Ticks
        private weak var from: NSView?
        init(_ frame: CGRect, _ card: Ticks, by v: NSView) { self.card = card; from = v; super.init(frame) }
        func place() {
            guard let from, superview != nil else { return }
            let r = from.convert(from.bounds, to: self), s = card.frame.size, low = bounds.height - 12 - s.height
            card.setFrameOrigin(NSPoint(x: max(12, min(r.maxX - s.width, bounds.width - 12 - s.width)).rounded(), y: max(12, r.maxY + 6 <= low ? r.maxY + 6 : min(r.minY - 6 - s.height, low)).rounded()))
        }
        // 窗口拉高、拉矮了，跟着按钮走
        override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); place() }
        override func mouseDown(with e: NSEvent) { card.close() }
        override func rightMouseDown(with e: NSEvent) { card.close() }
        override func scrollWheel(with e: NSEvent) {}
    }
}
