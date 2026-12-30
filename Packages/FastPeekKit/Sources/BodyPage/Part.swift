import AppKit
import Core
import Kit

/// 一个零件：叫什么、什么时候看它、温度和占用是哪个读数、今天的曲线画哪一项。图、表、下面那张卡都从这里取。
/// 传感器编号对应哪个零件，照 docs/03 的“传感器和风扇”。用途照 docs/01 传感器表的“什么时候看它”，内存、神经引擎不在那张表里，是补写的。
struct Part {
    enum ID: Hashable { case cpu, gpu, ane, memory, disk, wifi, battery, fan(Int), sink, ports }
    /// 一条今天的曲线：画哪一项，叫什么，图顶怎么定，过哪两条线变色、那时说什么，数怎么写
    struct Curve {
        enum Scale { case degrees, percent, fromZero }
        var metric: Metric, name: String, scale = Scale.fromZero, cuts: Lines? = nil, words = ["", ""], show: (Double) -> Amount
        /// 低了才要紧的（电量），最高的一刻换成最低的一刻
        var isLow: Bool { cuts?.isLow == true }
        func level(_ v: Double) -> Level { cuts?.level(v.rounded()) ?? .normal }

        /// 图顶画到多少，右边标哪几个数，都从零起。most 是今天最高多少。
        /// 温度过了 60° 每 40° 一档，不然 20° 一档，顶上留到下一档；百分比固定到 100；别的就到最高
        func top(_ most: Double) -> (high: Double, marks: [(at: Double, text: String)]) {
            switch scale {
            case .percent: return (100, [(0, "0"), (50, "50"), (100, "100%")])
            case .degrees:
                let step = most > 60 ? 40.0 : 20, high = ((most + 1) / step).rounded(.up) * step
                return (high, stride(from: 0, to: high, by: step).map { ($0, show($0).text) })
            case .fromZero:
                guard most > 0 else { return (1, [(0, "0")]) }
                // 只有最高的写单位，所以一半那里也得按它的单位写：1.2 GB/s 的一半是 0.6，不是 600
                let full = show(most), half = show(most / 2)
                return (most, [(0, "0"), (most / 2, half.unit == full.unit ? half.number : String(format: "%.1f", (Double(full.number) ?? 0) / 2)), (most, full.text)])
            }
        }
    }

    let id: ID, name: String, when: String
    /// 没有这回事的是 nil（内存没有温度），有这回事但读不到的，取出来是 nil
    var temperature: ((Snapshot) -> Double?)?
    /// 占用、用了多少、网速、转速。没有这回事的是 nil（散热片）
    var use: ((Snapshot) -> Amount)?
    /// 它叫什么；到了第几级；到了橙、红各说什么
    var noun = L("占用"), level: (Snapshot) -> Level = { _ in .normal }, trouble = ["", ""]
    var heat: Curve?, work: Curve?

    private static func degrees(_ m: Metric) -> Curve { Curve(metric: m, name: L("温度"), scale: .degrees, cuts: Lines.heat, words: [L("偏高"), L("很高")], show: Format.degree) }
    private static func percents(_ m: Metric, _ name: String = L("占用"), _ cuts: Lines? = nil, _ words: [String] = ["", ""]) -> Curve { Curve(metric: m, name: name, scale: .percent, cuts: cuts, words: words) { Amount(String(Int($0.rounded())), "%") } }

    static func make(_ id: ID, fans: Int) -> Part {
        let busy = [L("占用高"), L("满载")], low = [L("偏低"), L("电量低")]
        return switch id {
        case .cpu: Part(id: id, name: "CPU", when: L("干重活时，看哪个核最热"), temperature: { $0.cpu.temperature }, use: { $0[.cpu] }, level: { $0.level(.cpu) }, trouble: busy, heat: degrees(.cpuTemperature), work: percents(.cpu, L("占用"), Lines.busy, busy))
        case .gpu: Part(id: id, name: "GPU", when: L("剪视频、玩游戏、跑模型时"), temperature: { $0.gpu.temperature }, use: { $0[.gpu] }, level: { $0.level(.gpu) }, trouble: busy, heat: degrees(.gpuTemperature), work: percents(.gpu, L("占用"), Lines.busy, busy))
        case .ane: Part(id: id, name: L("神经引擎"), when: L("听写、抠图等智能功能使用"), use: { $0.ane.use.map(Format.percent) ?? Snapshot.unknown }, work: percents(.ane))
        // 历史里只记了百分比，没记系统给的压力，所以内存的曲线不变色
        case .memory: Part(id: id, name: L("内存"), when: L("电脑变卡时，看是不是快满了"), use: { $0[.memory] }, level: { $0.level(.memory) }, trouble: [L("偏紧"), L("紧张")], work: percents(.memory))
        // 硬盘的温度先认传感器，没有这个编号的机型用硬盘自己报的
        case .disk: Part(id: id, name: L("硬盘"), when: L("长时间拷大文件时"), temperature: { $0[Metric("TH0x")] ?? $0.disk.health?.temperature }, use: { $0[.diskUsed] }, noun: L("已用"), level: { $0.level(.disk) }, trouble: [L("空间不足"), L("空间不足")], heat: degrees(Metric("TH0x")), work: Curve(metric: .disk, name: L("读写"), show: Format.io))
        case .wifi: Part(id: id, name: L("无线网卡"), when: L("网速莫名变慢时"), temperature: { $0[Metric("TW0P")] }, use: { $0[.down] }, noun: L("下载"), heat: degrees(Metric("TW0P")), work: Curve(metric: .netDown, name: L("下载"), show: Format.net))
        case .battery: Part(id: id, name: L("电池"), when: L("长期偏热会加速电池老化"), temperature: { $0.battery?.temperature ?? $0[Metric("TB1T")] }, use: { $0[.battery] }, noun: L("电量"), level: { $0.level(.battery) }, trouble: low, heat: degrees(Metric("TB1T")), work: percents(.battery, L("电量"), Lines.juice, low))
        // 风扇和散热片没有占用的曲线，切过去还是看温度。只有一个风扇的机型不分左右
        case .fan(let i):
            Part(id: id, name: fans < 2 ? L("风扇和风道") : i == 0 ? L("左风扇和风道") : L("右风扇和风道"), when: fans > 1 && i == 0 ? L("两侧温差大时，可能有一侧风道堵塞") : L("平时停转，高温时转动；仅显示，不可调节"),
                 temperature: { $0[air(i)] ?? (fans < 2 ? $0[air(1)] : nil) }, use: { s in s.fans.indices.contains(i) ? s.fans[i].rpm.map(turns) ?? Snapshot.unknown : Snapshot.unknown }, noun: L("转速"), heat: degrees(air(i)))
        case .sink: Part(id: id, name: L("散热片"), when: L("反映散热效果"), temperature: { $0[Metric("TG0H")] }, heat: degrees(Metric("TG0H")))
        case .ports: Part(id: id, name: L("雷雳口"), when: L("外接设备的用电"), use: { s in let w = Side.allCases.compactMap { Side.supply($0, s) }; return w.isEmpty ? Snapshot.unknown : Format.watts(w.reduce(0, +)) }, noun: L("功率"))
        }
    }
    /// 左、右风道的温度
    static func air(_ i: Int) -> Metric { Metric(i == 0 ? "TaLP" : "TaRF") }
    /// 0 就是真的停着
    static func turns(_ rpm: Double) -> Amount { rpm > 0 ? Amount(String(Int(rpm.rounded())), L("转")) : Amount(L("停转")) }
    /// 左、右雷雳口
    enum Side: CaseIterable {
        case left, right
        /// 接在这边口子上的东西用多少瓦。没接、不知道都是 nil：图上不写，两边都是 nil 时表里也没有这一行。
        /// 现在一直是 nil：传感器里的 PU1R、PU2R 在口子空着时也有 2.7 W、14.6 W（开发机，2026-12-23 量的），不是外设用的电。有了信得过的读数，从这里接
        static var supply: (Side, Snapshot) -> Double? = { _, _ in nil }
    }

    // MARK: 现在怎么样

    /// 温度到了第几级。CPU 的和图标、面板问的是同一处，退下来要多退一点才变回去
    func warmth(_ s: Snapshot) -> Level { id == .cpu ? s.level(.temperature) : .of(temperature: temperature?(s)?.rounded()) }
    /// 看这一样时，大数写不写占用。没有温度的一直写占用，没有占用的一直写温度
    func showsUse(_ look: Look) -> Bool { use != nil && (look == .use || temperature == nil) }
    /// 切到占用时看哪条曲线：没有占用曲线的还是看温度，没有温度的（内存）一直看占用
    func curve(_ look: Look) -> Curve? { look == .use ? work ?? heat : heat ?? work }
    /// 大数旁边那句话：平时说它是什么，到了线说怎么了。内存一直写压力
    func remark(_ s: Snapshot, _ look: Look) -> Remark {
        // 传感器一个都没有，是刚打开还没读到，或者温度模块关着，不说读不到
        let none = Remark(s.sensors.isEmpty ? "" : L("无法读取"))
        guard showsUse(look) else { let l = warmth(s); return temperature?(s) == nil ? none : Remark([L("正常"), L("偏高"), L("很高")][l.rawValue], l) }
        let l = level(s); if l > .normal { return Remark(trouble[l.rawValue - 1], l) }
        return use?(s) == Snapshot.unknown || id == .memory && s.memory.pressure == nil ? none : Remark(id == .memory ? L("正常") : noun)
    }

    // MARK: 有哪些，怎么排

    static let every: [ID] = [.cpu, .gpu, .ane, .memory, .disk, .wifi, .battery, .fan(0), .fan(1), .sink, .ports]
    /// 这台电脑上有哪些零件。底图上画了的都有；没画过的，读到了才算有：没有风扇、没有电池的机型不出现那几样
    static func list(_ plan: Plan, _ s: Snapshot) -> [ID] {
        func drawn(_ id: ID) -> Bool { plan.places[id] != nil }
        func reads(_ ids: Metric...) -> Bool { ids.contains { id in s.sensors.contains { $0.id == id.rawValue } } }
        return every.filter { id in
            switch id {
            case .cpu, .gpu, .memory, .disk: true
            case .ane: drawn(id)
            case .wifi: drawn(id) || s.network.wifi != nil || reads(Metric("TW0P"))
            case .battery: drawn(id) || s.battery != nil
            case .fan(let i): drawn(id) || s.fans.count > i
            case .sink: drawn(id) || reads(Metric("TG0H"))
            // 口子画在底图上，可是没有读数就没什么好看的
            case .ports: Side.allCases.contains { Side.supply($0, s) != nil }
            }
        }
    }
    /// 热的排前面，没有温度的排最后，一样热的照原来的先后。
    /// 温度每秒都在上下跳，差不到 slack 度的先不换，不然挨着的两行来回挪
    static func sorted(_ all: [Part], _ s: Snapshot, slack: Double) -> [Part] {
        let heat = all.map { $0.temperature?(s)?.rounded() ?? -300 }
        guard heat.indices.contains(where: { i in heat[..<i].contains { heat[i] - $0 > slack } }) else { return all }
        return heat.indices.sorted { (heat[$1], $0) < (heat[$0], $1) }.map { all[$0] }
    }
}

extension Snapshot {
    /// 电池现在怎么样：“接着电源”“剩 35 分钟”。还没读到时是 nil，图上明明画着电池，不能说“没有电池”
    var batteryNow: String? {
        guard let b = battery else { return nil }
        return b.state == .unplugged ? b.minutes.map { L("剩余 %@", Format.duration($0 * 60)) } ?? L("使用电池") : remark(.battery).text
    }
}
extension CPU {
    /// 按能效核、性能核、超级核排好队：图上的格子是这个先后，系统给的不一定
    var inOrder: [Core] { [.efficiency, .performance, .superb].flatMap { k in cores.filter { $0.kind == k } } }
}
