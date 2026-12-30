import Foundation

// 读到的数能不能信。超出合理范围的、一直该有数却是 0 的、本来总在抖却很久一点不动的，都当读不到：宁可写“—”，也不显示假数。
// 系统升级就可能弄坏一项（macOS 27 已经让 CPU 功耗失效过一次），所以每一项都过一遍，不等出了事再补。

enum Trust {
    /// 传感器。范围比 2026-12-21、22 日在 M2 Max 上见过的数宽不少。isChip：CPU 和 GPU 里面的，核闲着时系统给的是 5° 左右的假值；
    /// 硬盘、电池、风道在冷屋子里真的会很冷
    static func sensor(_ v: Double, _ kind: Sensor.Kind, isChip: Bool = false) -> Double? {
        let ok = switch kind {
        case .temperature: v > (isChip ? 10 : -20) && v < 120 && v != 0
        case .voltage: v >= 0 && v <= 300
        case .current: abs(v) <= 50
        case .power: abs(v) <= 500
        }
        return ok ? v : nil
    }
    static func percent(_ v: Double) -> Double? { v > -0.5 && v < 101 ? min(100, max(0, v)) : nil }
    /// 一直该有数的，0 就是坏了：整机功率、芯片功率、内存读写
    static func positive(_ v: Double, below most: Double) -> Double? { v > 0 && v < most ? v : nil }
    /// 可以是 0，不能是负的
    static func amount(_ v: Double, below most: Double = .infinity) -> Double? { v >= 0 && v < most ? v : nil }
    /// 累计的字节又走了多少。变小了：是 32 位的绕了一圈，约 4 GB，取余数减正好对；原来就超过 4 GB 的，是网卡重置过，不知道走了多少
    static func gone(_ new: UInt64, _ old: UInt64) -> Double? {
        new >= old ? Double(new - old) : old > UInt32.max ? nil : Double(UInt32(truncatingIfNeeded: new) &- UInt32(truncatingIfNeeded: old))
    }
    /// 网卡的物理地址。系统不想给真的时，给的是这个
    static func hardwareAddress(_ s: String) -> String? { s.isEmpty || s == "02:00:00:00:00:00" ? nil : s }
}

extension Sensor {
    /// 核和 GPU 里面的，闲着时会给假值。散热片在外面，不会
    var isChip: Bool { kind == .temperature && ["能效核", "性能核", "超级核", "CPU 核", "GPU"].contains { name.hasPrefix($0) } && !name.contains("散热片") }
    /// 每秒都会抖一点的，才好看它是不是停了
    var isRestless: Bool { kind != .temperature || isChip || name.contains("风道") || name == "无线网卡" }
}

/// 盯着本来每秒都会抖一点的读数：一分钟一点没动，就是传感器停了。
/// 平时就能很久不动的别拿来问：电池温度、GPU 散热片只精确到零点几度或整度，能好几分钟不变。正好是 0 的也不算，那是真的没有电流
struct Stuck {
    static let limit = 60.0
    private var seen: [String: (value: Double, since: Double)] = [:]

    mutating func pass(_ id: String, _ v: Double?, at now: Double) -> Double? {
        guard let v, v != 0 else { seen[id] = nil; return v }
        guard let old = seen[id], old.value == v else { seen[id] = (v, now); return v }
        return now - old.since < Self.limit ? v : nil
    }
}

/// 最近二十次延迟，算出抖动、丢包，和是不是断网了
struct PingLog {
    static let kept = 20
    /// 没回来的是 nil
    private var recent: [Double?] = []
    /// 有的网络本来就不让 ping，那样不能说是断网：在这个网络上通过一次，后来不通了才算
    private var worked = false

    mutating func add(_ ms: Double?) {
        recent.append(ms); if recent.count > Self.kept { recent.removeFirst() }
        if ms != nil { worked = true }
    }
    /// 连着几次没回来
    var misses: Int { recent.reversed().prefix { $0 == nil }.count }
    var isDown: Bool { worked && misses >= 3 }
    /// 偶尔丢一次还写上一次的，连着丢三次才写读不到
    var ping: Double? { misses < 3 ? recent.last { $0 != nil } ?? nil : nil }
    /// 相邻两次差多少，取平均
    var jitter: Double? {
        let all = recent.compactMap { $0 }
        return all.count > 1 ? zip(all, all.dropFirst()).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(all.count - 1) : nil
    }
    var loss: Double? { recent.isEmpty || !worked ? nil : Double(recent.count { $0 == nil }) / Double(recent.count) * 100 }
}
