import Foundation

/// 断过几次网。只有常驻程序记：每次读到数叫一次 take，睡前、退出前叫 save。流量不在这里，从历史库里加，见 History.traffic
@MainActor public final class NetLog {
    /// 断过一次网。还没好时 end 是 nil
    public struct Outage: Codable, Equatable, Sendable { public var start: Date; public var end: Date? }
    struct Kept: Codable, Equatable {
        var outages: [Outage] = []
        /// 什么时候存的
        var saved: Date
    }
    static let key = "netlog", most = 200
    /// 比这短的不算断网：换个路由器、Wi‑Fi 抖一下都会断几秒
    static let shortest = 10.0

    /// 留多少天，和“网络”这一样同一个期限。写空的是一直留着，反正最多 200 次
    public var days: Int?
    private(set) var kept: Kept
    private let defaults: UserDefaults?
    private var last: Date?, calm = Date.distantPast

    /// defaults 写空的就只放在内存里
    public init(defaults: UserDefaults? = .standard, now: Date = Date()) {
        self.defaults = defaults; kept = Self.load(defaults, now) ?? Kept(saved: now)
        // 上次退出时还断着的，只知道断到那时候
        if let o = kept.outages.first, o.end == nil { end(at: max(o.start, kept.saved)) }
    }
    /// 大窗口看一眼常驻程序记到哪了：只读它存的，不往里写。正断着的照样写还断着，不替它收尾。从没存过是 nil
    public static func peek(_ defaults: UserDefaults?) -> NetLog? { load(defaults, Date()).map { NetLog(seen: $0) } }
    private init(seen: Kept) { defaults = nil; kept = seen; last = seen.saved }
    private static func load(_ d: UserDefaults?, _ now: Date) -> Kept? {
        d?.data(forKey: key).flatMap { Archive.read($0, usual: Kept(saved: now), samples: ["outages": Outage(start: now)]) }
    }

    /// 最近的在前。刚断几秒的先不写
    public var outages: [Outage] { kept.outages.filter { $0.end != nil || (last ?? $0.start).timeIntervalSince($0.start) >= Self.shortest } }
    public func clear(now: Date = Date()) { kept.outages = []; save(now) }

    public func take(_ s: Snapshot) {
        let now = s.time, before = last, gap = before.map { now.timeIntervalSince($0) } ?? -1; last = now
        if !(gap > 0 && gap < 15) {
            // 刚开起来、睡了一觉：睡着的时候不算断网，醒来 Wi‑Fi 也要几秒才连得回去
            if let before { end(at: before) }; calm = now.addingTimeInterval(30)
        }
        if s.network.isOnline == true { end(at: now) }
        else if s.network.isOnline == false, now >= calm, kept.outages.first.map({ $0.end != nil }) ?? true { kept.outages.insert(Outage(start: now), at: 0) }
        // 过期的一次只丢一条：电脑的时间被人拨到几年以后，也不会一下丢光
        if abs(now.timeIntervalSince(kept.saved)) >= 300 { trim(now, most: 1); save(now) }
    }
    public func save(_ now: Date = Date()) { kept.saved = now; if let defaults, let d = try? JSONEncoder().encode(kept) { defaults.set(d, forKey: Self.key); defaults.synchronize() } }
    /// 丢掉过期的。期限改短时叫它，一次丢干净
    public func trim(_ now: Date = Date(), most: Int = .max) {
        guard let days else { return }; let from = Keep.edge(days, now: now); var left = most
        // 从最早的丢起。钟错过的话次序是乱的，所以每一次都要看，不能碰到没过期的就停
        kept.outages = kept.outages.reversed().filter { guard left > 0, ($0.end ?? now) < from else { return true }; left -= 1; return false }.reversed()
    }

    private func end(at t: Date) {
        guard let o = kept.outages.first, o.end == nil else { return }
        if t.timeIntervalSince(o.start) < Self.shortest { kept.outages.removeFirst() } else { kept.outages[0].end = t; kept.outages = Array(kept.outages.prefix(Self.most)) }
    }
}
