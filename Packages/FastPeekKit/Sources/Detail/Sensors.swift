import AppKit
import Core
import Kit

/// 分五类：四类传感器，加上风扇
enum SensorClass: CaseIterable {
    case temperature, voltage, current, power, fan

    var name: String { kind?.name ?? L("风扇", of: "标题") }
    private var kind: Sensor.Kind? { switch self { case .temperature: .temperature; case .voltage: .voltage; case .current: .current; case .power: .power; case .fan: nil } }
    /// 横条的满格从哪几档里挑
    var steps: [Double] { switch self { case .voltage: [15, 20, 30, 50]; case .current: [1, 2, 5, 10]; case .power: [10, 20, 50, 100, 150, 200]; case .temperature, .fan: [] } }
    /// 零写成 0，负的用真正的减号，和历史页一样
    func amount(_ v: Double) -> Amount {
        guard let a = kind?.amount(v) else { return .whole(v, L("转")) }
        return Amount(Double(a.number) == 0 ? "0" : a.number.replacing("-", with: "−"), a.unit)
    }

    /// 一样读数。short 是格子里写的名字，note 是什么时候看它
    struct Reading { var metric: Metric, name: String, short = "", value: Double?, note: String, most: Double? }
    func all(_ now: Snapshot) -> [Reading] {
        guard let kind else {
            return now.fans.enumerated().map { i, v in
                // 系统刚让它变快变慢，还没转到的时候，写要转到多少
                let going = v.target.flatMap { t in v.rpm.map { t > 0 && abs(t - $0) > 100 ? t : nil } } ?? nil
                return Reading(metric: .fan(i), name: v.title, short: v.title, value: v.rpm, note: going.map { L("正在调至 %d 转", Int($0)) } ?? v.min.flatMap { a in v.max.map { L("转速范围 %d 到 %d", Int(a), Int($0)) } } ?? "", most: v.max)
            }
        }
        return now.sensors.filter { $0.kind == kind }.map { Reading(metric: Metric($0.id), name: $0.title, short: Self.short($0), value: $0.value, note: Self.use($0), most: nil) }
    }

    /// 什么时候看它。“每个零件”里有的，用同一句；电流、功率每一路说自己的事；别的用对照表里那句
    static func use(_ s: Sensor) -> String {
        if let p = Part.allCases.first(where: { $0.has(s) }) { return p == .performance || p == .superb ? L("看哪个核最热") : p == .left ? Part.right.note : p.note }
        return uses.first { $0.kind == s.kind && s.name.contains($0.word) }?.use ?? s.purpose ?? L("苹果未公开用途")
    }
    /// 一格只有 108 宽，英文名写不下的有个短的，停上去写全名
    private static let shorts: Set = ["性能核｜小格", "能效核｜小格", "超级核｜小格", "屏幕背光｜小格", "左雷雳口｜小格", "右雷雳口｜小格", "雷雳口｜小格", "温区｜小格"] // L
    static func short(_ s: Sensor) -> String {
        // 后面的编号不在表里，拆开翻
        let cut = s.name.lastIndex(of: " ") ?? s.name.endIndex, tail = s.name[cut...], head = String(tail.contains(where: \.isNumber) ? s.name[..<cut] : s.name[...])
        return shorts.contains(head + "｜小格") ? L(head, of: "小格") + (head.count < s.name.count ? tail : "") : s.title
    }
    private static var uses: [(kind: Sensor.Kind, word: String, use: String)] { [
        (.current, "屏幕", L("随屏幕亮度升高")), (.current, "雷雳", L("未连接设备时也有读数")), (.current, "电池", L("电池充放电功率")), (.current, "电源", L("充电器当前供电")),
        (.power, "整机", L("整机功耗")), (.power, "雷雳", L("未连接设备时也有读数")), (.power, "电池", L("电池充放电功率")), (.power, "电源", L("充电器当前供电")), (.power, "屏幕", L("随屏幕亮度升高")),
    ] }
}

/// 同一个单位的几样并排画横条，用同一把尺子：满格是它们里最高的往上取一档。开着的时候只往上换，不然条会忽长忽短
struct Ruler {
    let steps: [Double]; private(set) var full = 0.0
    init(_ steps: [Double]) { self.steps = steps }
    mutating func fit(_ v: [Double]) { let most = v.map(abs).max() ?? 0; full = max(full, steps.first { $0 >= most } ?? most) }
}

/// 全部传感器，一屏放完：三列小格，一格一个，名字、数、一条细横条。停上去写什么时候看它、今天最高多少；点一下去看它的历史
final class SensorGrid: Box {
    /// 一列多宽、隔多远，一格占多高
    private static let step: CGFloat = 126, high: CGFloat = 34
    private let setup: Setup, side = Caption(200, isRight: true), none = Caption(200)
    private var heads: [SensorClass: Caption] = [:], cells: [Metric: Cell] = [:], order: [[Metric]] = [], rulers: [SensorClass: Ruler]
    /// 今天到现在各样的最高，一分钟问一次
    private var best: [Metric: Double] = [:], asked: Date?

    init(_ s: Setup) {
        setup = s; rulers = Dictionary(uniqueKeysWithValues: SensorClass.allCases.map { ($0, Ruler($0.steps)) })
        super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 0)); none.set([s.ink.note(L("无传感器读数"))], tip: "", s.ink)
        live { [weak self] f in self?.show(f) }
    }

    private func show(_ f: Feed) {
        let ink = setup.ink, kinds = SensorClass.allCases, all = kinds.map { $0.all(f.now) }, ids = all.map { $0.map(\.metric) }
        if asked != f.day.end { asked = f.day.end; best = setup.help.highs?(ids.flatMap(\.self)) ?? [:] }
        if ids != order || heads.isEmpty { order = ids; build(f.now, Dictionary(uniqueKeysWithValues: zip(kinds, all))) }
        for (k, list) in zip(kinds, all) where !list.isEmpty {
            rulers[k]?.fit(list.flatMap { [$0.value, best[$0.metric]].compactMap(\.self) }); let most = k == .temperature ? Snapshot.dial.upperBound : k == .fan ? list.compactMap(\.most).max() : rulers[k]?.full
            heads[k]?.set([ink.title(k.name)] + (most.map { [ink.note(String(format: L("上限 %@", of: "小标题"), Self.round(k, $0).text), gap: 7)] } ?? []), tip: Self.count(k, list) + (k == .temperature ? L("。") + L("共 %d 个传感器", f.now.sensors.count) : ""), ink)
            for r in list {
                let t = k == .temperature ? r.value?.rounded() : nil, a = k == .fan ? f.now.fans.first { $0.title == r.name }?.speed(setup.help.fanPercent) ?? .missing : r.value.map(k.amount) ?? Snapshot.unknown
                let top = [best[r.metric], r.value].compactMap(\.self).max()
                cells[r.metric]?.show(r, a, share: r.value.map { abs($0) / max(r.most ?? most ?? 1, 1e-9) } ?? 0, .of(temperature: t), best[r.metric] == nil ? nil : top.map { k.amount($0).text }, ink)
            }
        }
        let (say, more) = Self.mean(f); side.set([ink.note(say)], tip: more, ink)
    }
    /// 满格都是整数
    private static func round(_ k: SensorClass, _ v: Double) -> Amount { k == .temperature ? Format.degree(v) : .whole(v, k.amount(v).unit) }
    /// 停在小标题上：几个，有没有偏热的，最热的是谁
    private static func count(_ k: SensorClass, _ list: [SensorClass.Reading]) -> String {
        guard k == .temperature else { return k == .fan ? list.count > 1 ? list.filter { ($0.value ?? 0) > 0 }.max { $0.value! < $1.value! }.map { L("%d 个", list.count) + L("，") + L("最快为%@", $0.name) } ?? L("%d 个", list.count) : L("%d 个", list.count) : L("%d 个", list.count) }
        let hot = list.count { Level.of(temperature: $0.value?.rounded()) != .normal }, top = list.filter { $0.value != nil }.max { $0.value! < $1.value! }
        return [hot > 0 ? L("%d 个，%d 个偏热", list.count, hot) : L("%d 个，均正常", list.count), top.map { L("最热为%@", $0.name) }].compactMap(\.self).joined(separator: L("，"))
    }

    // MARK: 摆

    private func build(_ now: Snapshot, _ all: [SensorClass: [SensorClass.Reading]]) {
        subviews.forEach { $0.removeFromSuperview() }; heads = [:]; cells = [:]; add(none, 0, 0); var y: CGFloat = 0
        func head(_ k: SensorClass, _ x: CGFloat, _ y: CGFloat, _ wide: CGFloat) { heads[k] = add(Caption(wide), x, y) }
        func cell(_ r: SensorClass.Reading, _ x: CGFloat, _ y: CGFloat) { let act = setup.act; cells[r.metric] = add(Cell(setup.ink) { act.open(.history, r.metric) }, x - Cell.out, y) }
        if let list = all[.temperature], !list.isEmpty {
            head(.temperature, 0, 0, 156); add(side, PanelPage.content - 200, 0); y = 24
            // 一种核一组，GPU 一组，别的一组，照这个先后
            let group = Dictionary(uniqueKeysWithValues: now.sensors.map { s in (Metric(s.id), [[Part.superb], [.performance], [.efficiency], [.gpu, .sink]].firstIndex { $0.contains { $0.has(s) } } ?? 4) })
            var rest = (0...4).map { g in list.filter { group[$0.metric] == g } }.flatMap(\.self)[...]; let plan = Self.split((0...4).map { g in list.count { group[$0.metric] == g } })
            for (c, n) in plan.enumerated() { for i in 0..<n { cell(rest.removeFirst(), CGFloat(c) * Self.step, y + CGFloat(i) * Self.high) } }
            y += CGFloat(plan.max() ?? 0) * Self.high - 4 + 20
        }
        var most: CGFloat = 0
        for (c, column) in [[SensorClass.voltage, .fan], [.current], [.power]].map({ $0.filter { all[$0]?.isEmpty == false } }).filter({ !$0.isEmpty }).enumerated() {
            let x = CGFloat(c) * Self.step; var at: CGFloat = 0
            for k in column { if at > 0 { at += 10 }; head(k, x, y + at, Cell.wide); at += 22; for r in all[k]! { cell(r, x, y + at); at += Self.high } }
            most = max(most, at - 4)
        }
        none.isHidden = !cells.isEmpty; tall(cells.isEmpty ? 16 : most > 0 ? y + most : y - 20)
    }
    /// 几组排成三列，各列几个：在组和组之间切，最高的一列尽量矮。怎么切都高出一截，就不管组，平着分
    static func split(_ groups: [Int]) -> [Int] {
        let n = groups.reduce(0, +), even = (n + 2) / 3; var best = [n, 0, 0]
        for i in 0...groups.count { for j in i...groups.count { let c = [groups[..<i], groups[i..<j], groups[j...]].map { $0.reduce(0, +) }; if c.max()! < best.max()! { best = c } } }
        return best.max()! <= even + 1 ? best : [min(even, n), min(even, max(0, n - even)), max(0, n - even * 2)]
    }
    /// CPU、GPU 现在的平均，和停上去说的最热是多少
    static func mean(_ f: Feed) -> (String, String) {
        let cpu = [Part.efficiency, .performance, .superb].flatMap { $0.all(f.now) }.compactMap(\.self), gpu = Part.gpu.all(f.now).compactMap(\.self)
        guard f.now.cpu.temperature != nil || !f.now.sensors.isEmpty else { return ("", "") }
        func mean(_ v: [Double]) -> String { (v.isEmpty ? Snapshot.unknown : Format.degree(v.reduce(0, +) / Double(v.count))).text }
        return (L("CPU 平均 %@，GPU 平均 %@", mean(cpu), mean(gpu)), [cpu.max().map { L("最高 %@", Format.degree($0).text) } ?? L("所有核均空闲"), gpu.max().map { L("最高 %@", Format.degree($0).text) } ?? "GPU " + L("空闲")].joined(separator: L("，")))
    }

    /// 一格。停着时垫的底左右各多出一点
    private final class Cell: Press {
        static let wide: CGFloat = 108, out: CGFloat = 6
        private let name = TextLine(), value = TextLine(), bar: Meter; private var held = Held(), last: (Double, Level)?, said = ""
        init(_ ink: Ink, _ press: @escaping () -> Void) {
            bar = Meter(width: Self.wide, height: 4, radius: 2, ink: ink); super.init(CGRect(x: 0, y: 0, width: Self.wide + Self.out * 2, height: 31), label: "", press: press)
            hoverBack(ink.over, inset: 0, radius: 6); add(name, Self.out, 15); add(value, Self.out + Self.wide, 15, .right); add(bar, Self.out, 23)
        }
        func show(_ r: SensorClass.Reading, _ a: Amount, share: Double, _ l: Level, _ high: String?, _ ink: Ink) {
            value.set(a.runs(Size.body, ink, l, digits: held.digits(a))); let room = Self.wide - value.width - 6; name.set(r.short, Fonts.text(Size.note), ink.ink, limit: room); bar.show(share, l, &last)
            // 名字写不全的，停上去先写全名
            let isCut = r.short != r.name || TextLine(r.name, Fonts.text(Size.note), ink.ink).width > room, tip = [isCut ? r.name : "", r.note, high.map { L("今天最高 %@", $0) } ?? ""].filter { !$0.isEmpty }.joined(separator: Tongue.isChinese ? "。" : ". ")
            setAccessibilityLabel(L("%@，查看历史", r.name + " " + a.text)); if tip != said { said = tip; self.tip(tip, ink: ink); setAccessibilityHelp(tip) }
        }
    }
}

/// 一组的小标题，停上去再说一句
private final class Caption: Spoken {
    private let line = TextLine(); private var shown = "", said = ""
    override var words: String { shown }
    init(_ wide: CGFloat, isRight: Bool = false) { super.init(CGRect(x: 0, y: 0, width: wide, height: 16)); add(line, isRight ? wide : 0, 13, isRight ? .right : .left) }
    /// 每秒都来问一遍，话没变就不重新挂
    func set(_ r: [TextLine.Run], tip more: String, _ ink: Ink) { line.set(r); shown = (r.map(\.text) + [more]).filter { !$0.isEmpty }.joined(separator: " "); if more != said { said = more; tip(more, ink: ink) } }
}
