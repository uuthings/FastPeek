import Core
import Kit

/// 温度和风扇，分三块：今天的曲线和每个零件一根横条，全部传感器，今天费了多少电
final class HeatPage: DetailPage {
    init(_ s: Setup) {
        // 整机功耗算在电池那一类
        let ink = s.ink, hasFan = !s.feed.now.fans.isEmpty, power = !s.help.off.contains(.battery)
        super.init(.temperature, hasFan ? L("温度和风扇") : L("温度"), s)
        lay(Lead(.temperature, ink: ink, say: { $0.now.heat }) { f in power ? [ink.note(L("整机功耗"))] + f.now[.power].runs(18, ink, before: 6) : [] }, tabs: [
            Tab(title: hasFan ? L("零件和风扇") : L("零件"), metric: .cpuTemperature) { Self.parts($0, s) },
            Tab(title: L("全部传感器"), metric: .cpuTemperature) { $0.put(SensorGrid(s)) },
            Tab(title: L("功耗"), metric: power ? .power : nil) { b in
                if power { Self.power(b, ink) }
                b.put(Who(L("耗电最高"), .power, empty: L("无法读取"), s))
            },
        ])
    }
    private static func parts(_ b: Stack, _ s: Setup) {
        let ink = s.ink, slots = Rows.Slots.parts(Part.allCases.map(\.name) + s.feed.now.fans.map(\.title))
        // 零件少的电脑，空出来的地方给曲线
        b.put(Grown(140, least: 96, most: 260) { h in
            let g = DayGraph(.cpuTemperature, width: 360, height: h, max: Snapshot.dial.upperBound, cuts: Wave.heat, ink: ink, show: { Format.degree($0) }); g.tipsInside = true; return Still.day(g, .cpuTemperature)
        })
        b.put(Graphs.hours(360, ink: ink), gap: 4)
        b.put(Section(L("每个零件"), ink: ink, note: { _ in Remark(L("上限 %@", Format.degree(Snapshot.dial.upperBound).text)) }, Rows(slots, ink: ink) { Part.lines($0.now) }))
        b.put(Section(L("风扇", of: "标题"), ink: ink, note: { f in Remark(f.now.fans.compactMap(\.max).max().map { L("上限 %d 转，仅显示，不可调节", Int($0)) } ?? L("仅显示，不可调节")) }, Rows(slots, ink: ink) { f in
            f.now.fans.map { v in Line(v.title, v.speed(s.help.fanPercent), share: v.share, note: v.rpm.map { $0 > 0 ? L("正在排出热风") : L("温度较低，无需转动") } ?? "") }
        }))
    }
    private static func power(_ b: Stack, _ ink: Ink) {
        let today = Stack(), g = DayGraph(.power, width: 360, height: 150, max: 20, grows: true, peak: false, ink: ink, show: { Format.watts($0) }); today.put(Still.day(g, .power)); today.put(Graphs.hours(360, ink: ink), gap: 4)
        b.put(Section(L("今天的功耗"), ink: ink, note: { $0.most(.power) { Format.watts($0) } }, today))
        b.put(Still(Facts(ink: ink) { Self.today($0) }) { [$0.day.start, $0.day.end] })
    }
    /// 今天一共费了多少电。照每分钟的平均算，不拿曲线来加：曲线画的是每分钟最高的一刻
    static func today(_ f: Feed) -> [Fact] {
        let watts = f.day.averageWatts, used = f.day.energy, blank = Snapshot.unknown
        return [
            Fact(L("今天平均"), watts.map { Format.watts($0) } ?? blank, f.day.since(whole: true)),
            Fact(L("今天用电"), watts == nil ? blank : used < 1000 ? .whole(used, "Wh") : Amount(String(format: "%.1f", used / 1000), "kWh"), L("1000 Wh 为一度电")),
        ]
    }
}

/// 温度那张上面列的几个零件：每样取它最热的一处
enum Part: CaseIterable {
    case superb, performance, efficiency, gpu, right, left, wifi, ssd, battery, sink

    var name: String {
        switch self {
        case .superb: CPU.Kind.superb.name
        case .performance: CPU.Kind.performance.name
        case .efficiency: CPU.Kind.efficiency.name
        case .gpu: "GPU"
        case .right: L("右风道")
        case .left: L("左风道")
        case .wifi: L("无线网卡")
        case .ssd: L("硬盘")
        case .battery: L("电池")
        case .sink: L("散热片")
        }
    }
    var note: String {
        switch self {
        case .superb: L("干最重的活时，看它最准")
        case .performance: L("干重活时，看它最准")
        case .efficiency: L("后台任务让电脑发热时")
        case .gpu: L("剪片、玩游戏、跑模型时")
        case .right: L("两侧温差大时可能堵塞")
        case .left: L("出风口位置，可触摸到")
        case .wifi: L("网速莫名变慢时")
        case .ssd: L("长时间拷大文件时")
        case .battery: L("长期偏热会加速老化")
        case .sink: L("反映散热效果")
        }
    }
    /// 这个传感器算不算它的。对照表里的名字是中文，按名字认，换一代芯片编号变了也不用改
    func has(_ s: Sensor) -> Bool {
        guard s.kind == .temperature else { return false }
        switch self {
        case .superb: return s.name.contains("超级核")
        case .performance: return s.name.contains("性能核")
        case .efficiency: return s.name.contains("能效核")
        case .gpu: return s.name.contains("GPU") && !s.name.contains("散热片")
        case .right: return s.name.contains("右风道")
        case .left: return s.name.contains("左风道")
        case .wifi: return s.name.contains("无线网卡")
        case .ssd: return s.name.contains("硬盘")
        case .battery: return s.name.contains("电池")
        case .sink: return s.name.contains("散热片")
        }
    }
    /// 它的每一处各是多少。CPU 那一类关掉时一个核都没有，去传感器里找，读的是同一个编号
    func all(_ now: Snapshot) -> [Double?] {
        guard let kind, !now.cpu.cores.isEmpty else { return now.sensors.filter(has).map(\.value) }
        return now.cpu.cores.filter { $0.kind == kind }.map(\.temperature)
    }
    private var kind: CPU.Kind? { switch self { case .superb: .superb; case .performance: .performance; case .efficiency: .efficiency; default: nil } }

    /// 这台电脑有的零件各一行，没有的不列
    static func lines(_ now: Snapshot) -> [Line] {
        // 核闲着时没有温度，写“—”；连整块的温度都没有，才是真的读不到
        let idle = now.cpu.temperature == nil && now.sensors.isEmpty ? Amount.missing : Snapshot.unknown
        return allCases.compactMap { p in
            let all = p.all(now); guard !all.isEmpty else { return nil }; let t = all.compactMap(\.self).max()
            return Line(p.name, t.map { Format.degree($0) } ?? idle, share: t.map { $0 / Snapshot.dial.upperBound }, .of(temperature: t?.rounded()), note: p.note)
        }
    }
}

extension Fan {
    var share: Double? { rpm.flatMap { r in max.map { r / $0 } } }
    func speed(_ percent: Bool) -> Amount? {
        guard let rpm else { return nil }
        if rpm <= 0 { return Amount(L("停转")) }
        if percent, let share { return .whole(share * 100, "%") }
        return .whole(rpm, L("转"))
    }
}
