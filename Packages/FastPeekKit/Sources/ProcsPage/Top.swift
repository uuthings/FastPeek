import AppKit
import Core
import Kit

/// 表头：点一列就按它排，再点反过来。没在排的那几列，停上去才露出小箭头
final class Heads: Box {
    var onSort: ((Column) -> Void)?
    private let ink: Ink
    private var heads: [Head] = []

    init(_ ink: Ink) {
        self.ink = ink; super.init(CGRect(x: 0, y: 0, width: Grid.width, height: 28))
        // 只是写着，不能按它排
        add(TextLine(L("操作"), Fonts.text(Size.note), ink.ink2), Grid.words, 18)
    }
    func show(_ c: Roster.Choice) {
        let all = [.name] + c.kind.columns + [.age]
        // 两种表的列不一样，换过去时重新摆一排
        if heads.map(\.column) != all {
            heads.forEach { $0.removeFromSuperview() }
            heads = all.map { k in add(Head(k, ink) { [weak self] in self?.onSort?(k) }, Grid.x(k, c.kind) - Head.pad, 4) }
        }
        for h in heads { h.show(h.column == c.by ? c.order.isRising : nil) }
    }

    private final class Head: Press {
        static let pad: CGFloat = 4
        let column: Column
        private let ink: Ink, line = TextLine(), arrow = Shape()
        /// 正在按它排：从小到大是 true；没在排是 nil
        private var rising: Bool?

        init(_ c: Column, _ ink: Ink, press: @escaping () -> Void) {
            column = c; self.ink = ink; super.init(CGRect(x: 0, y: 0, width: 0, height: 20), label: L("按%@排序", c.title), press: press)
            shade(ink.press, radius: 6, over: 0, down: 1); add(line, Self.pad, 14); add(arrow)
            arrow.fillColor = nil; arrow.lineWidth = 1.6; arrow.lineCap = .round; arrow.lineJoin = .round; onHover = { [weak self] _ in self?.paint() }
        }
        func show(_ rising: Bool?) {
            self.rising = rising; paint()
            setAccessibilityValue(rising.map { column == .name ? $0 ? L("从前往后") : L("从后往前") : $0 ? L("从小到大") : L("从大到小") })
        }
        private func paint() {
            let isOn = rising != nil, color = isOn || isOver ? ink.ink : ink.ink2
            line.set(column.title, Fonts.text(Size.note, isOn ? .semibold : .regular), color)
            // 朝下是从大到小，朝上反过来
            var turn = CGAffineTransform(a: 1, b: 0, c: 0, d: rising == true ? -1 : 1, tx: Self.pad + line.width + 2, ty: rising == true ? 16 : 4)
            arrow.path = Art.path(.chevron, 12).copy(using: &turn); arrow.strokeColor = color; arrow.opacity = isOn ? 1 : isOver ? 0.55 : 0
            setFrameSize(NSSize(width: ceil(line.width) + 14 + Self.pad * 2, height: 20))
        }
    }
}

/// 一排按键怎么用：键帽，后面写做什么
final class Hints: Box {
    init(_ list: [(key: String, text: String)], _ ink: Ink) {
        let cap = Fonts.text(Size.note, .medium), font = Fonts.text(Size.note); var x: CGFloat = 0
        super.init(.zero)
        for (i, h) in list.enumerated() {
            if i > 0 { x += 16 }
            let key = TextLine(h.key, cap, ink.ink2), back = add(Layer()), w = max(20, ceil(key.width) + 12)
            back.frame = CGRect(x: x, y: 0, width: w, height: 20); back.cornerRadius = 6; back.backgroundColor = ink.veil
            add(key, x + w / 2, 14, .center); x += w + 6; x += ceil(add(TextLine(h.text, font, ink.ink2), x, 14).width)
        }
        setFrameSize(NSSize(width: x, height: 20)); add(Voice(bounds), 0, 0).read(list.map { $0.key + " " + $0.text }.joined(separator: L("，")))
    }
}

extension Search {
    /// 能搜什么，看的是哪张表
    func show(_ k: Roster.Kind) { let t = k == .ports ? L("搜索名称或端口") : L("搜索名称"); say(t); input.setAccessibilityLabel(t) }
}
