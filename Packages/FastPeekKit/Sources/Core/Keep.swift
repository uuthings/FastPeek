import Foundation

/// 统计数据分十样：各自能定留多久，各自能删。历史页一类一张小卡也照它分
public enum Keep: String, Codable, Sendable, CaseIterable {
    case temperature, cpu, gpu, memory, power, network, disk, battery, apps, stress

    /// 在历史库里的九样。压力测试一次存一个文件，见 StressLog；断网记录跟着网络走，见 NetLog
    public static let inHistory = Set(allCases).subtracting([.stress])

    public var name: String {
        switch self {
        case .temperature: L("温度"); case .cpu: "CPU"; case .gpu: "GPU"; case .memory: L("内存"); case .power: L("功耗"); case .network: L("网络"); case .disk: L("磁盘"); case .battery: L("电池")
        case .apps: L("软件排名"); case .stress: L("压力测试")
        }
    }
    /// 一样读数归哪一类。几类里都列着的（GPU 温度、电池温度），归头一个列它的
    public init(_ m: Metric) {
        switch m {
        case .cpu, .cpuSystem, .cpuWatts, .efficiencyMHz, .performanceMHz, .superMHz: self = .cpu
        case .gpu, .gpuWatts, .gpuMHz, .ane: self = .gpu
        case .memory, .swap, .memorySpeed: self = .memory
        case .power, .powerInput: self = .power
        case .netDown, .netUp, .ping, .loss: self = .network
        case .disk, .diskRead, .diskWrite, .diskFree: self = .disk
        case .battery: self = .battery
        case .cpuTemperature, .gpuTemperature: self = .temperature
        default: self = m.rawValue.hasPrefix("core.") ? .cpu : m.rawValue.hasPrefix("fan.") || Sensor.Kind(id: m.rawValue) == .temperature ? .temperature : .power
        }
    }
    /// 只留 n 天，是从哪一刻留起：今天也算一天，从当地的零点分
    public static func start(_ days: Int, now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now); return calendar.date(byAdding: .day, value: 1 - max(1, days), to: today).map(calendar.startOfDay) ?? .distantPast      // 算不出来就当全留着
    }
    /// 清过期时，这一刻以前的才清。界面上说的是 start，清得比它少一点：零点跟着主时区走，换一次能差出将近一天，照它清，最早那天会提前没了，换回来也找不着。
    /// 不管主时区在哪，今天都是 24 小时以内开始的，所以往前数满 n 个 24 小时，一定不比 start 晚。再多 3 小时，是夏令时来回拨的
    static func edge(_ days: Int, now: Date) -> Date { max(.distantPast, now - (Double(max(1, days)) * 86_400 + 3 * 3600)) }
}

/// 留多久
public struct KeepSpan: Codable, Equatable, Hashable, Sendable {
    /// 现成的几档，和自己能填多少天
    public static let usual = [30, 90, 365], range = 1...9999
    /// 0 是一直留着
    public var days: Int
    /// 是自己填的天数，不是现成的那几档
    public var isOwn: Bool
    public init(_ days: Int, isOwn: Bool = false) { self.days = days; self.isOwn = isOwn }
    /// 比另一个短，已经记着的可能要删掉一些
    public func isShorter(than other: KeepSpan) -> Bool { days > 0 && (other.days <= 0 || days < other.days) }
}

public extension Settings {
    /// 这一样留多少天，没单独设的跟着总的走。一直留着是 nil
    func days(_ k: Keep) -> Int? { let n = (keepApart[k.rawValue] ?? keep).days; return n > 0 ? n : nil }
    /// 每一样留多少天，一直留着的不写
    var days: [Keep: Int] { Dictionary(uniqueKeysWithValues: Keep.allCases.compactMap { k in days(k).map { (k, $0) } }) }
    /// 和原来比，哪几样留得短了：这几样已经记着的可能要删掉一些
    func shortened(from was: Settings) -> Set<Keep> { Set(Keep.allCases.filter { k in days(k).map { $0 < was.days(k) ?? .max } ?? false }) }
    /// 整份换掉：导入、恢复默认。留多久一变短，常驻程序当场就把旧的删了，找不回来，所以只要有一样会变短，这一块就照旧，返回 true；
    /// 真要改短，在“留多久”那一行改，那里会先问
    @discardableResult mutating func replace(with new: Settings) -> Bool {
        let isKept = !new.shortened(from: self).isEmpty, was = (keep, keepApart); self = new; if isKept { (keep, keepApart) = was }; return isKept
    }
}
