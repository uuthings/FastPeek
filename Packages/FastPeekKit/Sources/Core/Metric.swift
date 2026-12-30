import Foundation

/// 一项能画成曲线、能存进历史的读数。传感器用它的编号，例如 Metric("Tp01")。
public struct Metric: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ s: String) { rawValue = s }

    public static let cpu = Metric("cpu"), cpuSystem = Metric("cpu.system"), cpuTemperature = Metric("cpu.temperature"), cpuWatts = Metric("cpu.watts")
    public static let efficiencyMHz = Metric("cpu.e.mhz"), performanceMHz = Metric("cpu.p.mhz"), superMHz = Metric("cpu.s.mhz")
    public static let gpu = Metric("gpu"), gpuTemperature = Metric("gpu.temperature"), gpuWatts = Metric("gpu.watts"), gpuMHz = Metric("gpu.mhz")
    public static let ane = Metric("ane")
    public static let memory = Metric("memory"), swap = Metric("memory.swap"), memorySpeed = Metric("memory.speed")
    public static let diskRead = Metric("disk.read"), diskWrite = Metric("disk.write"), diskFree = Metric("disk.free")
    /// 读加写。只用来画图，由上面两项加出来
    public static let disk = Metric("disk")
    public static let netDown = Metric("net.down"), netUp = Metric("net.up"), ping = Metric("net.ping"), loss = Metric("net.loss")
    public static let battery = Metric("battery"), power = Metric("power"), powerInput = Metric("power.input")
    public static func core(_ i: Int) -> Metric { Metric("core.\(i)") }
    public static func fan(_ i: Int) -> Metric { Metric("fan.\(i)") }
}

/// 面板上的七样，也是七张细项
public enum Topic: String, Codable, Sendable, CaseIterable {
    case temperature, cpu, gpu, memory, battery, network, disk

    public var name: String {
        switch self {
        case .temperature: L("温度")
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: L("内存")
        case .battery: L("电池")
        case .network: L("网络")
        case .disk: L("磁盘")
        }
    }
    /// 从这一类去看历史，先画哪一项
    public var metric: Metric {
        switch self {
        case .temperature: .cpuTemperature
        case .cpu: .cpu
        case .gpu: .gpu
        case .memory: .memory
        case .battery: .battery
        case .network: .netDown
        case .disk: .disk
        }
    }
    /// 列“谁占得最多”时按什么排：温度和电池都看谁最费电
    public var rank: Rank {
        switch self {
        case .temperature, .battery: .power
        case .cpu: .cpu
        case .gpu: .gpu
        case .memory: .memory
        case .network: .net
        case .disk: .io
        }
    }
}

public extension Snapshot {
    /// 按名字取一项。历史就是照这个存的
    subscript(_ m: Metric) -> Double? {
        switch m {
        case .cpu: cpu.use
        case .cpuSystem: cpu.system
        case .cpuTemperature: cpu.temperature
        case .cpuWatts: cpu.watts
        case .efficiencyMHz: cpu.efficiencyMHz
        case .performanceMHz: cpu.performanceMHz
        case .superMHz: cpu.superMHz
        case .gpu: gpu.use
        case .gpuTemperature: gpu.temperature
        case .gpuWatts: gpu.watts
        case .gpuMHz: gpu.mhz
        case .ane: ane.use
        case .memory: memory.use
        case .swap: memory.swap
        case .memorySpeed: memory.speed
        case .disk: disk.read.flatMap { r in disk.write.map { r + $0 } }
        case .diskRead: disk.read
        case .diskWrite: disk.write
        case .diskFree: disk.main?.free
        case .netDown: network.down
        case .netUp: network.up
        case .ping: network.ping
        case .loss: network.loss
        case .battery: battery?.percent
        case .power: power.system
        case .powerInput: power.input
        default:
            if let i = Int(m.rawValue.dropFirst(5)), m.rawValue.hasPrefix("core.") { cpu.cores.indices.contains(i) ? cpu.cores[i].use : nil }
            else if let i = Int(m.rawValue.dropFirst(4)), m.rawValue.hasPrefix("fan.") { fans.indices.contains(i) ? fans[i].rpm : nil }
            else { sensors.first { $0.id == m.rawValue }?.value }
        }
    }
}

/// 最近这一阵，一秒一格，最后一格是现在。平时画 60 秒，设置里能改成画 5 分钟、10 分钟
public struct Trail: Sendable {
    public static let length = 61
    /// 最多留多少秒。七样一起约 37 KB
    static let longest = 600
    /// 隔了这么多秒才来下一份，就不是读得慢，是睡着了、暂停了、没人看：中间空着，不拿后来的数去补
    static let broken = 10.0
    /// 面板一点开就要画出前 60 秒的几样，常驻程序一直记着。温度、内存、电量变得慢，画的是今天，不在这里
    public static let kept: [Metric] = [.cpu, .cpuSystem, .gpu, .netDown, .netUp, .diskRead, .diskWrite]
    /// 没读到的格子是 NaN
    private var rows: [Metric: [Double]] = [:]
    /// 一共走过多少格，和最近一份是什么时候的
    private var count = 0, last: Date?
    public init() {}
    /// 最近 61 个，没读到的、还没记够的都是 0
    public subscript(_ m: Metric) -> [Double] {
        get { let r = (rows[m] ?? []).suffix(Trail.length); return [Double](repeating: 0, count: Trail.length - r.count) + r.map { $0.real ?? 0 } }
        set { rows[m] = newValue }
    }
    /// 隔了几秒就占几格。省电时 3 秒、黑屏时 5 秒才来一份，里面的数是这几秒的平均，每一格都写它
    public mutating func push(_ s: Snapshot, _ metrics: [Metric]) {
        let gap = last.map { s.time.timeIntervalSince($0) } ?? 1, n = max(1, Int(min(gap, 1e6).rounded())), empty = gap >= Trail.broken ? n - 1 : 0
        last = s.time; count += n
        func add(_ r: inout [Double], _ v: Double) {
            if empty >= Trail.longest { r = [] } else if empty > 0 { r.append(contentsOf: repeatElement(.nan, count: empty)) }
            r.append(contentsOf: repeatElement(v, count: n - empty)); if r.count >= Trail.longest + 60 { r.removeFirst(r.count - Trail.longest) }
        }
        for m in metrics { add(&rows[m, default: []], s[m] ?? .nan) }
    }
    /// 60 根柱，一根管 each 秒，取里面最高的一秒，冲高不会漏；整根都没读到的是 nil，画线的在那里断开，指着看的写“没有记录”。
    /// 照走过多少格对齐，所以柱子只会整根往左挪，不会每秒都换一个样
    public func known(_ m: Metric, each: Int = 1) -> [Double?] {
        let r = rows[m] ?? []; var out = [Double?](repeating: nil, count: 60), end = r.count, n = count % each == 0 ? each : count % each
        for i in out.indices.reversed() where end > 0 { let start = max(0, end - n); out[i] = r[start..<end].reduce(.nan, Double.maximum).real; end = start; n = each }
        return out
    }
    /// 同上，没读到的写 0，给只画柱子的用
    public func columns(_ m: Metric, each: Int = 1) -> [Double] { known(m, each: each).map { $0 ?? 0 } }
}

/// 曲线上的一个点。电脑合着、没有记录时 value 是 nil，画面上要断开
public struct Sample: Sendable, Equatable {
    public var time: Date
    public var value: Double?
    public init(time: Date, value: Double?) { self.time = time; self.value = value }
}

/// 今天：从早上开盖到现在。温度、内存、电量这些变得慢的看它
public struct Day: Sendable {
    public var start: Date
    public var end: Date
    /// 每分钟一个点
    public var curves: [Metric: [Sample]] = [:]
    /// 今天下载、上传了多少字节
    public var downloaded: Double = 0
    public var uploaded: Double = 0
    /// 今天整机用了多少瓦时，和一共记到多少秒。曲线上每分钟画的是最高的一刻，拿它来加会多出一大截
    public var energy: Double = 0
    public var energySeconds: Double = 0
    /// 今天平均多少瓦。一秒都没记到是 nil
    public var averageWatts: Double? { energySeconds > 0 ? energy * 3600 / energySeconds : nil }
    public init(start: Date, end: Date) { self.start = start; self.end = end }

    /// 今天的合计从几点算起，whole 是整机的。断开 3 小时以上才另起一天，所以半夜还开着时，起点在昨天。
    /// 和图上的时刻一样，都写 24 小时制
    public func since(whole: Bool = false) -> String {
        let t = Format.clock(start) + (Tongue.isChinese ? " " : "")
        if Calendar.current.isDate(start, inSameDayAs: end) { return whole ? L("整机，自 %@起", t) : L("自 %@起", t) }
        return whole ? L("整机，自昨天 %@起", t) : L("自昨天 %@起", t)
    }
    /// 今天最高（或最低）的一刻
    public func best(_ m: Metric, lowest: Bool = false) -> Sample? {
        (curves[m] ?? []).filter { $0.value != nil }.max { a, b in lowest ? a.value! > b.value! : a.value! < b.value! }
    }
}
