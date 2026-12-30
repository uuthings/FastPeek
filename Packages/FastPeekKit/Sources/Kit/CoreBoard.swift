import AppKit
import Core

/// 每个核。一种核垫一块浅底：上面写叫什么、平均占用多少，中间一个核一根柱，底下写几个、多快。
/// 几块里的柱一样宽、一样高、一样颜色，隔得也一样开，差别只写在字上。高矮是占用，颜色看这个核有多热；停上去写是哪个核、占用多少、多热。样子照部件样板第 16 项。
///
/// 有几种核、一种几个都照读到的来，变了自己重排；一个都没读到时，照这台电脑有几个核画空的。
/// bar 是柱多高，gap 是柱离上下两行字多远；hasHeat 是读不读温度，设置里关掉了那一类就不提它、柱也不变色。
public final class CoreBoard: Box {
    /// 一种核摆在哪
    struct Block: Equatable { let kind: CPU.Kind, count: Int, x: CGFloat, width: CGFloat }
    private struct Part { let plan: Block, box: Box, name = Box(), sum = Box(), voice = Voice(), title = TextLine(), value = TextLine(), foot = TextLine() }
    /// 块和块隔多远；块里左右、上下留多少
    static let between: CGFloat = 12, side: CGFloat = 12, edge: CGFloat = 8

    private let ink: Ink, bar: CGFloat, gap: CGFloat, hasHeat: Bool, last = TextLine()
    private var parts: [Part] = [], cells: [Cell] = [], shown = CPU()
    /// 高矮改看温度，右上角换成这一种里最热的。机身页点散热片时用
    public var isHeat = false { didSet { if isHeat != oldValue { name(); fill() } } }
    /// 末一块的右下角再写一句
    public var note = "" { didSet { if note != oldValue { fill() } } }

    public init(width: CGFloat, bar: CGFloat = 48, gap: CGFloat = 8, hasHeat: Bool = true, ink: Ink) {
        self.ink = ink; self.bar = bar; self.gap = gap; self.hasHeat = hasHeat; super.init(CGRect(x: 0, y: 0, width: width, height: Self.edge * 2 + 16 + 14 + gap * 2 + bar))
        live { [weak self] f in
            var c = f.now.cpu; if c.cores.isEmpty { c.cores = f.machine.layout.map { CPU.Core(kind: $0) } }
            self?.set(c)
        }
    }
    public func set(_ c: CPU) {
        // 同一种的排在一起，画面上的顺序和分块才对得上
        var c = c; c.cores = c.cores.enumerated().sorted { ($0.element.kind.rawValue, $0.offset) < ($1.element.kind.rawValue, $1.offset) }.map(\.element)
        let isSame = c.cores.map(\.kind) == shown.cores.map(\.kind); shown = c; if !isSame { build() }; fill()
    }

    // MARK: 摆

    /// 核多了柱一起变窄，三十几个也放得下
    static func pillar(_ n: Int) -> CGFloat { n > 24 ? 4 : n > 16 ? 6 : 8 }
    /// 宽照核数分，相邻两根在哪一块里都隔得一样开。least 是一块最窄多少：不够的先给够，剩下的再分
    static func plan(_ kinds: [CPU.Kind], width: CGFloat, least: (CPU.Kind) -> CGFloat = { _ in 104 }) -> [Block] {
        let all = [CPU.Kind.efficiency, .performance, .superb].compactMap { k in let n = kinds.count { $0 == k }; return n > 0 ? (kind: k, count: n) : nil }, base = pillar(kinds.count) + side * 2
        var wide = all.map { least($0.kind) }, open = Array(all.indices), room = width - between * CGFloat(all.count - 1)
        while !open.isEmpty {
            let gaps = CGFloat(max(1, open.reduce(0) { $0 + all[$1].count - 1 })), spare = room - base * CGFloat(open.count), fair = open.map { base + spare * CGFloat(all[$0].count - 1) / gaps }
            let tight = zip(open, fair).filter { $1 < wide[$0] }.map(\.0)
            if tight.isEmpty || tight.count == open.count { for (i, w) in zip(open, fair) { wide[i] = tight.isEmpty ? w : room / CGFloat(open.count) }; break }
            tight.forEach { room -= wide[$0] }; open.removeAll(where: tight.contains)
        }
        var x: CGFloat = 0; return zip(all, wide).map { k, w in defer { x += w + between }; return Block(kind: k.kind, count: k.count, x: x, width: w) }
    }
    private func build() {
        last.removeFromSuperlayer(); subviews.forEach { $0.removeFromSuperview() }; cells = []
        let kinds = shown.cores.map(\.kind), w = Self.pillar(kinds.count), full = TextLine(Format.percent(100).runs(Size.row, ink.ink, unit: ink.ink2, unitSize: Size.note, gap: 2)).width
        parts = Self.plan(kinds, width: frame.width) { max(104, (TextLine($0.name, Fonts.text(Size.body, .semibold), self.ink.ink).width + 8 + full + Self.side * 2).rounded(.up)) }.map { b in
            let p = Part(plan: b, box: add(Box(b.width, frame.height), b.x, 0)), back = Layer(), inner = b.width - Self.side * 2
            back.backgroundColor = ink.veil; back.cornerRadius = 8; back.frame = p.box.bounds; p.box.add(back); for t in [p.title, p.value, p.foot] { p.box.add(t) }
            for v in [p.name, p.sum] { p.box.add(v, Self.side, Self.edge) }; p.voice.frame = CGRect(x: Self.side, y: Self.edge, width: inner, height: 16); p.box.addSubview(p.voice); p.name.tip(b.kind.says, ink: ink)
            // 头尾两根贴着左右的内边，中间的照数量分；只有一根就放正中
            let step = b.count > 1 ? (inner - w) / CGFloat(b.count - 1) : 0, slot = step > 0 ? step : inner
            for i in 0..<b.count { cells.append(p.box.add(Cell(slot, bar, w, ink), (b.count > 1 ? Self.side + w / 2 + step * CGFloat(i) : b.width / 2) - slot / 2, Self.edge + 16 + gap)) }
            return p
        }
        parts.last?.box.add(last); name()
    }
    /// 右上角那个数是什么
    private func name() { for p in parts { p.sum.tip(isHeat ? L("%d 个核中的最高温度", p.plan.count) : L("%d 个核的平均占用", p.plan.count), ink: ink) } }

    // MARK: 填

    private func fill() {
        var rest = cells[...]; let y = frame.height - Self.edge - 3
        for (k, p) in parts.enumerated() {
            let mine = shown.cores.filter { $0.kind == p.plan.kind }, name = p.plan.kind.name, speed = switch p.plan.kind { case .efficiency: shown.efficiencyMHz; case .performance: shown.performanceMHz; case .superb: shown.superMHz }
            for (i, c) in mine.enumerated() { rest.removeFirst().set(c, name + " \(i + 1)", isHeat: isHeat, hasHeat: hasHeat) }
            // 看温度时旁边没有话替它说，到了线这个数自己变色
            let sum = Self.sum(mine, isHeat: isHeat), hot = isHeat ? Level.of(temperature: mine.compactMap(\.temperature).max()?.rounded()) : .normal, right = p.plan.width - Self.side
            p.title.set(name, Fonts.text(Size.body, .semibold), ink.ink); p.title.put(Self.side, 21); p.name.setFrameSize(NSSize(width: p.title.width, height: 16))
            p.value.set(sum?.runs(Size.row, hot == .normal ? ink.ink : ink.text(hot), unit: ink.ink2, unitSize: Size.note, gap: 2) ?? [.init("—", Fonts.text(Size.note), ink.ink2)]); p.value.put(right, 21, .right); p.sum.frame = CGRect(x: right - p.value.width, y: Self.edge, width: p.value.width, height: 16)
            // 中文的逗号落在一截字的末尾，系统只给它半格，补上另一半
            let foot = speed.map(Format.ghz); p.foot.set([.init(String(format: L("%d 个", of: "核"), p.plan.count) + (foot == nil ? "" : L("，")), Fonts.text(Size.note), ink.ink2)] + (foot?.runs(Size.note, ink.ink2, unit: ink.ink2, unitSize: Size.note, gap: 2, before: Tongue.isChinese ? 6 : 0) ?? [])); p.foot.put(Self.side, y)
            // 写不下就整句不写，剩半句没用
            if k == parts.count - 1 { last.set(note, Fonts.text(Size.note), ink.ink2); if last.width > right - Self.side - p.foot.width - 8 { last.set([]) }; last.put(right, y, .right) }
            p.voice.read(name, String(format: L("%d 个", of: "核"), p.plan.count), foot?.text ?? "", sum.map { (isHeat ? L("最热的 %@", $0.text) : L("平均占用 %@", $0.text)) } ?? "")
        }
    }
    /// 右上角那个数：平均占用，或者最热的。一个都没读到是 nil
    static func sum(_ c: [CPU.Core], isHeat: Bool) -> Amount? {
        let v = c.compactMap { isHeat ? $0.temperature : $0.use }; guard !v.isEmpty else { return nil }
        return isHeat ? Format.degree(v.max()!) : Format.percent((v.reduce(0, +) / Double(v.count)).rounded())
    }

    // MARK: 一个核

    /// 一根柱：两头圆，里面蓝的从底往上、灰的在上面，中间留一道缝。忙一点点也看得见，最矮 5%。整格都能停上去
    final class Cell: Box {
        private let fill = Layer(), track = Layer(), ink: Ink, bar: CGFloat; private var lines: [[TextLine.Run]] = []
        init(_ slot: CGFloat, _ bar: CGFloat, _ w: CGFloat, _ ink: Ink) {
            self.ink = ink; self.bar = bar; super.init(CGRect(x: 0, y: 0, width: slot, height: bar)); let hole = Layer(); hole.masksToBounds = true; hole.cornerRadius = w / 2; hole.frame = CGRect(x: (slot - w) / 2, y: 0, width: w, height: bar); add(hole)
            for l in [track, fill] { l.anchorPoint = .zero; l.bounds.size = hole.bounds.size; l.cornerRadius = 2; hole.addSublayer(l) }; track.backgroundColor = ink.kindTrack; fill.position.y = bar
            setAccessibilityElement(true); setAccessibilityRole(.image); tip(ink: ink) { [weak self] in self?.lines }
        }
        /// 几成高
        static func share(_ v: Double) -> CGFloat { let v = min(max(v, 0), 1); return CGFloat(max(v, min(v * 100, 0.05))) }
        func set(_ c: CPU.Core, _ name: String, isHeat: Bool, hasHeat: Bool) {
            let use = c.use.map { $0.rounded() }, t = hasHeat ? c.temperature.map { $0.rounded() } : nil, l = Level.of(temperature: t), v = (isHeat ? (t ?? 0) / 110 : (use ?? 0) / 100), top = bar * (1 - Self.share(v))
            // 垫了浅底，橙要深一点才一样清楚；暂停时橙红都是灰的，照给的来
            fill.backgroundColor = l == .warn && ink.warnFill != ink.hotFill ? ink.kindWarn : ink.fill(l, ink.accent)
            Motion.set(fill, "position.y", to: top); Motion.set(track, "position.y", to: top - bar - (v > 0 ? 2 : 0))
            let none = L("无法读取"), a = use.map { Format.percent($0).text } ?? none, b = t.map { Format.degree($0).text } ?? none, word = ["", L("偏高"), L("很高")][l.rawValue], small = Fonts.text(Size.note)
            func line(_ k: String, _ v: String) -> [TextLine.Run] { [.init(k, small, ink.ink2), .init(v, small, ink.ink, gap: 6)] }
            lines = [[.init(name, Fonts.text(Size.note, .semibold), ink.ink)], line(L("占用"), a)] + (hasHeat ? [line(L("温度"), b) + (word.isEmpty ? [] : [.init(word, small, ink.text(l), gap: 6)])] : [])
            setAccessibilityLabel(([name, L("占用") + " " + a] + (hasHeat ? [L("温度") + " " + b + (word.isEmpty ? "" : " " + word)] : [])).joined(separator: L("，")))
        }
    }
}

public extension CPU.Kind {
    var name: String { switch self { case .efficiency: L("能效核", of: "窄处"); case .performance: L("性能核", of: "窄处"); case .superb: L("超级核", of: "窄处") } }
    /// 这一种是干什么的
    var says: String {
        switch self {
        case .efficiency: L("处理后台任务，功耗较低")
        case .performance: L("处理高负载任务，温度较高")
        case .superb: L("速度最快，优先处理高负载任务")
        }
    }
}
