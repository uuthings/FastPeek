import AppKit
import Core
import Kit

/// 零件表：每行名字、温度、占用，热的排前面。点一行和点图上的零件是一回事。
/// 键盘上只算一站：停在这里时，上下键换零件，左右键换看温度还是看占用。
final class PartTable: Card {
    var onPick: ((Part.ID) -> Void)?, onHover: ((Part.ID, Bool) -> Void)?
    /// 键盘：往上往下走几行；换看法
    var onStep: ((Int) -> Void)?, onLook: ((Look) -> Void)?
    /// 鼠标在哪一行上。在的时候先不重排，不然点下去的是另一行
    var isBusy: Bool { rows.contains { $0.isOver } }

    /// 头一行从多高开始，每行多高，几列字从哪开始
    static let first: CGFloat = 76, tall: CGFloat = 40, heat: CGFloat = 106, use: CGFloat = 148
    private let mark = Layer(), ghost = Layer(), heads: [TextLine]
    private var rows: [Row] = [], pitch = tall, picked: Part.ID?, hovered: Part.ID?

    init(ink: Ink) {
        heads = [TextLine(), TextLine()]
        super.init(CGRect(x: 0, y: 0, width: 216, height: 456), ink: ink); let small = Fonts.text(Size.note)
        head(L("零件")); add(TextLine(L("按温度排序"), small, ink.ink2, limit: 140), bounds.width - Card.pad, 30.5, .right)
        add(TextLine(L("名称"), small, ink.ink2), Card.pad, 66); add(heads[0], Self.heat, 66); add(heads[1], Self.use, 66)
        for (l, c) in [(ghost, ink.ink.copy(alpha: 0.055)!), (mark, ink.accentWash)] { l.backgroundColor = c; l.cornerRadius = 8; l.anchorPoint = .zero; l.opacity = 0; add(l) }
        setAccessibilityElement(true); setAccessibilityRole(.list); setAccessibilityLabel(L("零件表"))
    }

    /// 换了一批零件，或者换了先后，重新摆。九行正好放满，多了就矮一点
    private func lay(_ parts: [Part]) {
        let old = Dictionary(rows.map { ($0.part.id, $0) }) { a, _ in a }; rows.forEach { $0.removeFromSuperview() }
        pitch = min(Self.tall, ((bounds.height - Self.first - 8) / CGFloat(max(1, parts.count))).rounded(.down))
        rows = parts.enumerated().map { i, p in
            let r = old[p.id].flatMap { $0.frame.height == pitch ? $0 : nil } ?? Row(p, height: pitch, ink: ink) { [weak self] in self?.onPick?(p.id) }
            r.onHover = { [weak self] in self?.onHover?(p.id, $0) }; return add(r, 8, Self.first + CGFloat(i) * pitch)
        }
        for l in [mark, ghost] { l.bounds.size = CGSize(width: 200, height: pitch) }; picked = nil; hovered = nil
    }

    func show(_ parts: [Part], _ s: Snapshot, look: Look, pick: Part.ID, hover: Part.ID?) {
        if parts.map(\.id) != rows.map(\.part.id) { lay(parts) }
        for (i, (l, t)) in zip(heads, [L("温度", of: "窄处"), L("占用")]).enumerated() { let isOn = (i == 1) == (look == .use); l.set(t, Fonts.text(Size.note, isOn ? .semibold : .regular), isOn ? ink.ink : ink.ink2) }
        for r in rows { r.show(s, look: look, on: r.part.id == pick) }
        // 垫底从这一行滑到那一行；刚摆好、刚停上来的直接放过去
        func slide(_ l: Layer, to id: Part.ID?, from old: Part.ID?, _ time: Double) {
            guard let id, let i = rows.firstIndex(where: { $0.part.id == id }) else { return Motion.set(l, "opacity", to: Float(0), Motion.fast) }
            Motion.set(l, "position", to: CGPoint(x: 8, y: Self.first + CGFloat(i) * pitch), old == nil ? 0 : time); Motion.set(l, "opacity", to: Float(1), old == nil && l === mark ? 0 : Motion.fast)
        }
        if pick != picked { slide(mark, to: pick, from: picked, Motion.move); picked = pick; noteFocusRingMaskChanged() }
        let faint = hover == pick ? nil : hover; if faint != hovered { slide(ghost, to: faint, from: hovered, Motion.fast); hovered = faint }
    }

    // MARK: 键盘

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 125: onStep?(1)
        case 126: onStep?(-1)
        case 123: onLook?(.temperature)
        case 124: onLook?(.use)
        default: super.keyDown(with: event)
        }
    }
    /// 平时有垫底就够了；开了“全键盘控制”的人要看得出键盘停在哪，才画系统的焦点圈
    override var focusRingType: NSFocusRingType { get { NSApp.isFullKeyboardAccessEnabled ? .default : .none } set {} }
    private var focused: CGRect { rows.first { $0.part.id == picked }?.frame ?? bounds }
    override var focusRingMaskBounds: NSRect { focused }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: focused, xRadius: 8, yRadius: 8).fill() }
}

private final class Row: Press {
    let part: Part
    private let ink: Ink, name = TextLine(), heat = TextLine(), use = LiveLine(), base: CGFloat
    private var said = "", isOn = false, look = Look.temperature

    init(_ part: Part, height: CGFloat, ink: Ink, press: @escaping () -> Void) {
        self.part = part; self.ink = ink; base = (height / 2).rounded() + 5
        super.init(CGRect(x: 0, y: 0, width: 200, height: height), label: part.name, press: press)
        add(name, 8, base); add(heat); add(use.line, PartTable.use - 8, base)
    }
    /// 整张表是键盘的一站，行自己不再占
    override var acceptsFirstResponder: Bool { false }

    func show(_ s: Snapshot, look: Look, on: Bool) {
        if look != self.look { use.forget() }; self.look = look; isOn = on
        name.set(part.name, Fonts.text(Size.body, on ? .semibold : .regular), ink.ink, limit: PartTable.heat - Card.pad - 2)
        // 正在看的那列是墨色，到了线变色；另一列浅一档
        func color(_ mine: Bool, _ l: Level) -> CGColor { mine ? (l == .normal ? ink.ink : ink.text(l)) : ink.ink2 }
        var said: [String] = []; let left = PartTable.heat - 8
        if let t = part.temperature {
            let v = t(s); heat.set((v.map(Format.degree) ?? Snapshot.unknown).runs(Size.row, ink, color(look == .temperature, part.warmth(s)))); heat.put(left + 28, base, .right)
            said.append(v.map { L("温度 %@", Format.degree($0).text) } ?? L("温度无法读取"))
        } else { heat.set(L("无", of: "温度"), Fonts.text(Size.note), ink.ink2); heat.put(left, base) }
        if let u = part.use { let v = u(s); use.set(v.runs(Size.row, ink, color(look == .use, part.level(s)))); said.append(v == Snapshot.unknown ? L("占用无法读取") : v.text) }
        self.said = said.joined(separator: L("，"))
    }

    override func accessibilityValue() -> Any? { said }
    override func accessibilityHelp() -> String? { part.when }
    override func isAccessibilitySelected() -> Bool { isOn }
}
