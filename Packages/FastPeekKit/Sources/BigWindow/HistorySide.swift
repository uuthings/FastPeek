import AppKit
import Core
import Kit

/// 历史页右边那一栏：这一类现在的全部读数，自己滚。点哪一样，左边就画哪一样
final class HistorySide: Card {
    static let width: CGFloat = 300
    /// 行从卡片的多高开始，一行多高
    static let start: CGFloat = 40, row: CGFloat = 28
    var onPick: ((Metric) -> Void)?, onAct: ((Fact.Act) -> Void)?
    private let page = Box(), scroll: ThinScroll, note = TextLine(), up = Veil(12), down = Veil(32)
    private var titles: [TextLine] = [], rows: [(row: FactRow, y: CGFloat)] = [], looks: [String] = []

    init(height: CGFloat, ink: Ink) {
        scroll = ThinScroll(page); super.init(CGRect(x: 0, y: 0, width: Self.width, height: height), ink: ink); addSubview(scroll); add(up, 0, 0); add(down, 0, 0); head(L("现在")); add(note)
        up.dress(from: ink.paper, to: ink.paper.copy(alpha: 0)!); down.dress(from: ink.paper.copy(alpha: 0)!, to: ink.paper); lay()
        // 滚到底时，滚动条别压到卡片的圆角
        scroll.scrollerInsets.bottom = 10; scroll.contentView.postsBoundsChangedNotifications = true; NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); lay() }
    private func lay() {
        scroll.frame = CGRect(x: 0, y: Self.start, width: Self.width, height: max(0, bounds.height - Self.start)); up.setFrameOrigin(NSPoint(x: 0, y: Self.start)); down.setFrameOrigin(NSPoint(x: 0, y: bounds.height - 32)); moved()
    }

    // MARK: 写

    /// say 是头上那句；这一类的模块关着时说没有在读
    func show(_ groups: [FactGroup], on: Metric, say: String) {
        note.set(say, Fonts.text(Size.note), ink.ink2, limit: 226); note.put(Card.pad + room, 31, .right)
        // 有几组、每行长什么样没变，就只换数，滚到哪儿、鼠标停在哪儿都不动
        let new = groups.flatMap { g in ["\(g.isLong)" + (g.isLong ? g.note : "")] + g.rows.map(\.look) }
        if new != looks { looks = new; build(groups) }
        for (t, g) in zip(titles, groups) { t.set([.init(g.name, Fonts.text(Size.note, .medium), ink.ink2, limit: 268)] + (g.isLong || g.note.isEmpty ? [] : [.init(g.note, Fonts.text(Size.note), ink.ink2, gap: 6)])) }
        for (r, f) in zip(rows, groups.flatMap(\.rows)) { r.row.show(f, on: f.metric == on) }
    }
    private func build(_ groups: [FactGroup]) {
        page.subviews.forEach { $0.removeFromSuperview() }; page.layer!.sublayers?.forEach { $0.removeFromSuperlayer() }; titles = []; rows = []; var y: CGFloat = 4
        for (i, g) in groups.enumerated() {
            if i > 0 { y += 12 }; titles.append(page.add(TextLine(), Card.pad, y + 12)); y += 16
            if g.isLong { for l in g.note.folded(Fonts.text(Size.note), room, lines: lines(g.note)) { page.add(TextLine(l, Fonts.text(Size.note), ink.ink2, limit: room), Card.pad, y + 12); y += 16 } }
            y += 4; let column = g.rows.filter(\.isAddress).map(\.name).column(Fonts.text(Size.body), least: 72)
            for f in g.rows { let r = page.add(FactRow(f, column: column, ink), 8, y); r.onPick = { [weak self] in self?.onPick?($0) }; r.onAct = { [weak self] in self?.onAct?($0) }; rows.append((r, y)); y += Self.row }
        }
        page.setFrameSize(NSSize(width: Self.width, height: y + 12)); moved()
    }
    private func lines(_ s: String) -> Int { max(1, Int((TextLine(s, Fonts.text(Size.note), ink.ink2).width / (room - 8)).rounded(.up))) }

    // MARK: 滚

    /// 滚到了哪。换深浅色重搭以后接着
    var top: CGFloat {
        get { scroll.contentView.bounds.minY }
        set { let c = scroll.contentView; c.scroll(to: c.constrainBoundsRect(CGRect(origin: CGPoint(x: 0, y: newValue), size: c.bounds.size)).origin); scroll.reflectScrolledClipView(c); moved() }
    }
    /// 从别处点进来看某一样的，它在下面看不见就滚到中间
    func reveal(_ m: Metric) { if let r = rows.first(where: { $0.row.fact?.metric == m }), r.y + Self.row > scroll.frame.height { top = r.y - scroll.frame.height / 2 } }
    /// 上面、下面还有的，淡掉一截
    @objc private func moved() {
        let c = scroll.contentView.bounds; Motion.set(up.layer!, "opacity", to: Float(c.minY > 0.5 ? 1 : 0), 0); Motion.set(down.layer!, "opacity", to: Float(c.maxY < page.frame.height - 0.5 ? 1 : 0), Motion.move)
    }
}

private extension Fact {
    /// 点整行做事的：复制、查公网地址。去要权限的是行里的按钮
    var canPress: Bool { switch act { case .copy, .find: true; default: false } }
    /// 这一行长什么样。变了要重搭
    var look: String { "\(metric != nil)\(share != nil)\(isAddress)" + (act.map { switch $0 { case .copy: "c"; case .ask: "a"; case .find: "f" } } ?? "") }
}

/// 滚动框上下两头淡掉的那截
private final class Veil: Box {
    private let fade = Fade()
    init(_ h: CGFloat) {
        super.init(CGRect(x: 0, y: 0, width: HistorySide.width, height: h)); fade.frame = bounds
        // 下面那截盖着卡片的两个圆角，不能方着伸出去
        if h > 12 { fade.cornerRadius = 14; fade.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]; fade.masksToBounds = true }; add(fade)
    }
    func dress(from: CGColor, to: CGColor) { fade.colors = [from, to] }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
}

/// 一行：名字、横条、数。地址那几行没有横条，名字窄一点，点一下复制
private final class FactRow: Press {
    private(set) var fact: Fact?
    var onPick: ((Metric) -> Void)?, onAct: ((Fact.Act) -> Void)?
    private let ink: Ink, wash = Layer(), name = TextLine(), value = TextLine(), hint = TextLine(), canPress: Bool, column: CGFloat; private var bar: Meter?, ask: PushButton?, isOn = false, done: Timer?
    /// 每个数最近十次里各占几位；照最长的留宽，在 9 和 10 之间来回跳时，后面的单位不跟着晃
    private var seen: [[CGFloat]] = [], digits: [CGFloat] = []
    /// column：地址那几行，名字占多宽
    init(_ f: Fact, column: CGFloat, _ ink: Ink) {
        self.ink = ink; self.column = column; canPress = f.metric != nil || f.canPress; super.init(CGRect(x: 0, y: 0, width: 284, height: HistorySide.row), label: ""); wash.frame = bounds; wash.cornerRadius = 8; add(wash)
        if canPress { shade(ink.ink, radius: 8); onPress = { [weak self] in self?.go() } } else { setAccessibilityRole(.staticText) }
        add(name, 8, 18.5); add(value); add(hint); if f.share != nil { bar = add(Meter(width: 56, ink: ink), 142, 11) }
        if case .ask(let p) = f.act { let b = PushButton(L("允许"), .quiet, small: true, label: L("允许") + " " + f.name, ink: ink) { [weak self] in self?.onAct?(.ask(p)) }; ask = add(b, 284 - b.frame.width, 2) }
        if case .copy = f.act { onHover = { [weak self] _ in self?.say() } }
    }
    private func go() { if let m = fact?.metric { onPick?(m) } else if let a = fact?.act { onAct?(a); if case .copy = a { copied() } } }

    func show(_ f: Fact, on: Bool) {
        if on != isOn { isOn = on; wash.backgroundColor = on ? ink.accentWash : nil; setAccessibilitySelected(on) }
        seen = (seen + [f.values.map { $0.isWord ? 0 : $0.digits }]).suffix(10); let most = f.values.indices.map { i in seen.map { $0.indices.contains(i) ? $0[i] : 0 }.max()! }
        guard f != fact || most != digits else { return }; fact = f; digits = most; f.isAddress ? address(f) : number(f)
        // 点不了的念成一句话，能点的念成按钮
        let all = ([f.name] + f.values.map(\.text) + (f.isAddress ? [f.note] : [])).filter { !$0.isEmpty }.joined(separator: L("，")); setAccessibilityLabel(canPress ? all : nil); setAccessibilityValue(canPress ? nil : all)
        if case .copy = f.act { setAccessibilityHelp(L("点击复制")) } else { setAccessibilityHelp(f.isAddress ? nil : f.note) }
    }
    private func number(_ f: Fact) {
        let font = Fonts.text(Size.body), isCut = TextLine(f.name, font, ink.ink).width > 124
        name.set(f.name, font, f.metric == nil ? ink.ink2 : ink.ink, limit: 124); bar?.set(f.share ?? 0, f.level)
        value.set(f.values.runs(Size.row, f.level > .normal ? ink.text(f.level) : ink.ink, ink, gap: f.gap, digits: digits)); value.put(bar == nil ? 142 : 208, 19)
        // 名字写不全的，停上去写全
        tip([isCut ? f.name : "", f.note].filter { !$0.isEmpty }.joined(separator: L("。")), ink: ink)
    }
    private func address(_ f: Fact) {
        let bold = Fonts.text(Size.body, .medium), small = Fonts.text(Size.note), text = f.values.first?.text ?? "", from = 8 + column, room = (ask.map { $0.frame.minX - 8 } ?? 276) - from, wide = TextLine(text, bold, ink.ink).width
        // 后面那句说明，写不下就不写半句，停上去再说
        let isTight = !text.isEmpty && !f.note.isEmpty && wide + 8 + TextLine(f.note, small, ink.ink2).width > room
        name.set(f.name, Fonts.text(Size.body), ink.ink2, limit: column - 8); value.set((text.isEmpty ? [] : [.init(text, bold, ink.ink, limit: room)]) + (f.note.isEmpty || isTight ? [] : [.init(f.note, small, ink.ink2, gap: text.isEmpty ? 0 : 8, limit: room)])); value.put(from, 18.5)
        tip(wide > room ? text : isTight ? f.note : "", ink: ink); say()
    }
    /// 能复制的，停上去右头写“复制”，点了写一会儿“已复制”。字长的先淡下去，两样不叠在一起
    private func say() {
        guard case .copy = fact?.act else { return }; let isDone = done != nil
        hint.set(isDone ? L("已复制") : isOver ? L("复制") : "", Fonts.text(Size.note), isDone ? ink.accentText : ink.ink2); hint.put(276, 18.5, .right); value.opacity = hint.width > 0 && 8 + column + value.width > 268 - hint.width ? 0.2 : 1
    }
    private func copied() { done?.invalidate(); done = .scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.done = nil; self?.say() } }; say() }
}
