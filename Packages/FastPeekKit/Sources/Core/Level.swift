import Foundation

// 几时变橙、变红。全软件只有这一套线，就是 docs/04“颜色”那张表；图标、岛、球、面板、细项、机身、历史都从这里问，别处不另写数。
// 变在哪儿也只有一句：图一定变；旁边有一句话的，话跟着变、数字不变；没有话的，数字跟着变。

/// 要紧程度：没事、橙、红
public enum Level: Int, Sendable, Comparable {
    case normal, warn, hot
    public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }

    public static func of(temperature t: Double?) -> Level { t.map { Lines.heat.level($0) } ?? .normal }
    /// 内存空着的，系统会拿去当缓存，用得多不等于不够用，所以听系统说的压力，不看百分比
    public static func of(pressure p: Memory.Pressure?) -> Level { p == .critical ? .hot : p == .warn ? .warn : .normal }
    /// 磁盘两样都满足才算：不到一成而且不到 100 GB 是橙，不到半成而且不到 50 GB 是红。多出一成才变回去
    static func of(free: Double, of total: Double, was: Level = .normal) -> Level {
        func short(_ share: Double, _ bytes: Double, _ l: Level) -> Bool { free < min(bytes, total * share) * (was >= l ? 1.1 : 1) }
        return total <= 0 ? .normal : short(0.05, 50e9, .hot) ? .hot : short(0.1, 100e9, .warn) ? .warn : .normal
    }
}

/// 一对线：过了前一个是橙，过了后一个是红
public struct Lines: Sendable {
    public let warn: Double, hot: Double
    /// 退下来要多退多少才变回去，免得在线上来回跳
    let slack: Double
    /// 低了才要紧的
    public let isLow: Bool
    init(_ warn: Double, _ hot: Double, slack: Double, isLow: Bool = false) { self.warn = warn; self.hot = hot; self.slack = slack; self.isLow = isLow }

    public static let heat = Lines(80, 95, slack: 2)
    /// CPU、GPU 占用：和温度是同一对数，好记。看的是屏幕上写着的那个数，所以先取整再问。一秒一变，跳得快，要多退一些
    public static let busy = Lines(80, 95, slack: 5)
    /// 电量。插着电的不问它，电在往上走
    public static let juice = Lines(40, 20, slack: 5, isLow: true)
    /// 蓝牙设备的电量：只有红
    public static let device = Lines(15, 15, slack: 5, isLow: true)

    /// was 是刚才那一级。给图上色、一秒一根的柱只看那一刻自己，不用给
    public func level(_ v: Double, was: Level = .normal) -> Level {
        func past(_ line: Double, _ l: Level) -> Bool { let give = was >= l ? slack : 0; return isLow ? v < line + give : v >= line - give }
        return past(hot, .hot) ? .hot : past(warn, .warn) ? .warn : .normal
    }
}

/// 上一份读数里各样是第几级、从什么时候起断的网。一份接一份往下传，变色才不会在线上来回跳
public struct Levels: Sendable, Equatable {
    fileprivate var was: [String: Level] = [:]
    fileprivate var offline: Date?
    fileprivate static let patience = 10.0
    public init() {}
}

public extension Snapshot {
    /// 每一样的要紧程度
    func level(_ t: Topic) -> Level {
        let was = before.was[t.rawValue] ?? .normal
        switch t {
        case .temperature: return cpu.temperature.map { Lines.heat.level($0.rounded(), was: was) } ?? .normal
        case .cpu: return cpu.use.map { Lines.busy.level($0.rounded(), was: was) } ?? .normal
        case .gpu: return gpu.use.map { Lines.busy.level($0.rounded(), was: was) } ?? .normal
        case .memory: return .of(pressure: memory.pressure)
        case .battery: return battery.map { $0.state == .unplugged ? Lines.juice.level($0.percent.rounded(), was: was) : .normal } ?? .normal
        case .disk: return disk.main.map(level) ?? .normal
        // 断得久一点才变：换个 Wi‑Fi、刚睡醒，几秒就连回去了
        case .network: return network.isOnline == false && before.offline.map({ time.timeIntervalSince($0) >= Levels.patience }) ?? true ? .warn : .normal
        }
    }
    /// 某一块盘
    func level(_ v: Disk.Volume) -> Level { .of(free: v.free, of: v.total, was: before.was[v.path] ?? .normal) }
    /// 蓝牙键盘、鼠标、耳机的电量
    func level(_ a: Accessory) -> Level { Lines.device.level(a.percent.rounded(), was: before.was[a.id] ?? .normal) }

    /// 接着上一份：记下它各样是第几级
    internal mutating func follow(_ last: Snapshot) {
        var b = Levels(); func keep(_ key: String, _ l: Level) { if l > .normal { b.was[key] = l } }
        for t in Topic.allCases { keep(t.rawValue, last.level(t)) }
        for v in last.disk.volumes { keep(v.path, last.level(v)) }
        for a in last.accessories { keep(a.id, last.level(a)) }
        if network.isOnline == false { b.offline = last.before.offline ?? time }
        before = b
    }
}

/// 一句会变的话，和它要不要变色
public struct Remark: Sendable, Equatable {
    public var text: String
    public var level: Level
    public init(_ text: String, _ level: Level = .normal) { self.text = text; self.level = level }
}

public extension Snapshot {
    /// 温度怎么样，不带风扇
    var heat: Remark {
        guard cpu.temperature != nil else { return Remark(L("无法读取")) }
        if cpu.throttled == true { return Remark(L("正在降速"), .hot) }
        let l = level(.temperature)
        return Remark([L("正常"), L("偏高"), L("很高")][l.rawValue], l)
    }

    /// 每一样一句话
    func remark(_ t: Topic) -> Remark {
        let l = level(t)
        func busy(_ v: Double?) -> Remark { Remark(v.map { l == .hot ? L("满载") : l == .warn ? L("占用高") : $0 >= 30 ? L("占用适中") : L("占用低") } ?? L("无法读取"), l) }
        switch t {
        case .cpu: return busy(cpu.use)
        case .gpu: return busy(gpu.use)
        case .temperature:
            guard let rpm = fans.compactMap(\.rpm).max() else { return heat }        // 没有风扇的机型
            return Remark(heat.text + (rpm > 0 ? L("，风扇 %@ 转", Format.whole(rpm)) : L("，风扇停转")), heat.level)
        case .memory:
            guard let p = memory.pressure else { return Remark(L("无法读取")) }
            return Remark([L("压力正常"), L("压力偏紧"), L("压力紧张")][p.rawValue], l)
        case .battery:
            guard let b = battery else { return Remark(L("无法读取")) }
            switch b.state {
            case .plugged: return Remark(L("已接电源"))
            case .charging: return Remark(b.minutes.map { L("%@充满", Format.duration($0 * 60)) } ?? L("正在充电"))
            case .unplugged: return Remark(b.minutes.map { L("剩余 %@", Format.duration($0 * 60)) } ?? L("使用电池"), l)
            }
        case .disk:
            return Remark(disk.main.map { let g = Format.whole($0.free / 1e9); return l > .normal ? L("空间不足，剩余 %@ GB", g) : L("剩余 %@ GB", g) } ?? L("无法读取"), l)
        case .network:
            if network.isOnline == false { return Remark(L("断网"), l) }
            return Remark(network.ping.map { L("延迟 %@ 毫秒", Format.whole($0)) } ?? "")
        }
    }
}
