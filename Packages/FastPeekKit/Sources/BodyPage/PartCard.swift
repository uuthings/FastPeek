import AppKit
import Core
import Kit

/// 下面那张卡：选中的零件现在多少、今天的曲线、它自己的几个数。
final class PartCard: Card {
    var onHistory: ((Metric) -> Void)? { didSet { curve.onHistory = onHistory } }
    let curve: DayCurve
    private let name = TextLine(), whens = [TextLine(), TextLine()], number = LiveLine(), word = TextLine(), more = LiveLine(), facts: Facts, voice = Voice(CGRect(x: 16, y: 16, width: 188, height: 128))
    private var shown: (Part.ID, Look)?

    init(ink: Ink) {
        curve = DayCurve(ink: ink); facts = Facts(ink: ink); super.init(CGRect(x: 0, y: 0, width: 876, height: 160), ink: ink)
        add(name, Card.pad, 32.5); for (l, y) in zip(whens, [CGFloat(53), 71]) { add(l, Card.pad, y) }; for l in [number.line, word, more.line] { add(l) }
        add(curve, 220, 0); add(facts, 540, 0); addSubview(voice)
    }

    func show(_ part: Part, _ s: Snapshot, look: Look, _ feed: Feed) {
        curve.show(part, look: look, feed); facts.show(part, s, look: look, feed)
        if shown.map({ $0 != (part.id, look) }) ?? true { shown = (part.id, look); number.forget(); more.forget() }
        // 太热降速时，这一句比什么时候看它要紧
        let hot = part.id == .cpu && s.cpu.throttled == true, small = Fonts.text(Size.note), when = hot ? L("当前温度过高，正在降速") : part.when
        name.set(part.name, Fonts.text(Size.body, .semibold), ink.ink, limit: 188)
        for (l, t) in zip(whens, Self.fold(when, small, 176)) { l.set(t, small, hot ? ink.hot : ink.ink2, limit: 188) }

        // 大数，旁边两行：这个数怎么样，另一样是多少
        let showsUse = part.showsUse(look), t = part.temperature?(s), use = part.use?(s) ?? Snapshot.unknown, big = showsUse ? use : t.map(Format.degree) ?? Snapshot.unknown
        // 写成字的（停转）只有 12 号，摆在旁边那两行的正中间
        number.set(big.runs(Size.big, ink)); number.line.put(Card.pad, big.isWord ? 129.5 : 137.5); let x = Card.pad + number.line.width + 12, room = 212 - x
        let say = part.remark(s, look); word.set(say.text, Fonts.text(Size.body), say.level == .normal ? ink.ink : ink.text(say.level), limit: room)
        func other(_ name: String, _ a: Amount) -> [TextLine.Run] { [ink.small(name + " ")] + (a == Snapshot.unknown ? [ink.small(a.number)] : a.isWord ? [.init(a.number, Fonts.word, ink.ink2)] : a.runs(Size.body, ink.ink, unit: ink.ink2, unitSize: Size.note, gap: 2)) }
        let rest = !showsUse ? (part.use == nil ? [] : other(part.noun, use)) : part.temperature == nil ? [ink.small(L("无温度读数"))] : other(L("温度", of: "窄处"), t.map(Format.degree) ?? Snapshot.unknown)
        more.set(rest); word.put(x, rest.isEmpty ? 137.5 : 118); more.line.put(x, 137.5)
        voice.read(part.name, when, big.text, say.text, rest.map(\.text).joined())
    }

    /// 写不下时在逗号后面换行，不把一个词掰开；没有逗号的照宽折
    static func fold(_ text: String, _ font: NSFont, _ width: CGFloat) -> [String] {
        func fits(_ s: String) -> Bool { (s as NSString).size(withAttributes: [.font: font]).width <= width }
        guard !fits(text) else { return [text, ""] }
        // 每一截带着后面那个标点
        var bits = [""]; for c in text { bits[bits.count - 1].append(c); if "，,；;".contains(c) { bits.append("") } }
        var one = ""; var i = 0; while i < bits.count, fits(one + bits[i]) { one += bits[i]; i += 1 }
        let rest = bits[i...].joined().trimmingCharacters(in: .whitespaces)
        return one.isEmpty || !fits(rest) ? text.folded(font, width, lines: 2) : [one, rest]
    }
}
