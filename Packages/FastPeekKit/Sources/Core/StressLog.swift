import Foundation

/// 压哪一样。数和 stress.h 里的一样，几样一起压就加起来。性能核里算上超级核
public enum StressPart: Int, Sendable, CaseIterable { case performance = 1, efficiency = 2, gpu = 4 }

/// 压过的一次：什么时候、压了什么、多久，一秒一格的几条曲线。第 0 格是刚开始那一刻
public struct StressRun: Codable, Equatable, Sendable {
    /// 压了哪几样，加起来：1 性能核和超级核，2 能效核，4 GPU。和 stress_start 用的一样
    public var start: Date, parts: Int
    /// 打算压几秒，真压了几秒
    public var planned: Int, seconds: Int
    /// 一格两个字节的 Float16，读不到的是 NaN
    private var heats, speeds, powers, fans: Data
    /// 三样各算完多少，照 StressPart 的先后。GPU 一秒几亿，Float16 装不下，一格四个字节。0.0.5 以前的记录没有这两项
    private var works: [Data]?, crowded: Bool?

    /// rates 里有哪几样，就是压了哪几样
    public init(start: Date, parts: Int, planned: Int, seconds: Int, heat: [Double?], speed: [Double?], watts: [Double?], fan: [Double?], rates: [StressPart: [Double?]] = [:], isBusy: Bool = false) {
        self.start = start; self.parts = parts; self.planned = planned; self.seconds = seconds; heats = Self.pack(heat); speeds = Self.pack(speed); powers = Self.pack(watts); fans = Self.pack(fan)
        if !rates.isEmpty { works = StressPart.allCases.map { Data((rates[$0] ?? []).map { Float($0 ?? .nan) }.raw) }; crowded = isBusy }
    }
    public var heat: [Double?] { Self.read(heats) }
    public var speed: [Double?] { Self.read(speeds) }
    public var watts: [Double?] { Self.read(powers) }
    public var fan: [Double?] { Self.read(fans) }
    /// 第几秒里算完了多少，数是 stress_done 给的。第 0 格是空的；没压的那样、以前的记录一格也没有
    public func rates(_ p: StressPart) -> [Double?] { works?[StressPart.allCases.firstIndex(of: p)!].withUnsafeBytes { [Float](raw: $0).map { $0.isNaN ? nil : Double($0) } } ?? [] }
    /// 压的时候别的软件平均占了整台电脑一成以上，分数只供参考
    public var isBusy: Bool { crowded == true }

    private static func pack(_ v: [Double?]) -> Data { Data(v.map { Float16($0 ?? .nan) }.raw) }
    private static func read(_ d: Data) -> [Double?] { d.withUnsafeBytes { p in (0..<p.count / 2).map { p.number($0) } } }
}

/// 压力测试的记录，一次一个文件，放在历史库旁边的 Stress 文件夹里。文件名是开始的那一刻，所以过期、删除不用打开看，两个程序也不会抢着写同一个。
public struct StressLog: Sendable {
    let folder: URL
    public init(folder: URL = Place.folder.appending(path: "Stress")) { self.folder = folder }

    private func file(_ t: Date) -> URL { folder.appending(path: "\(Int(t.timeIntervalSince1970.rounded(.down))).plist") }
    /// 一共记了几次、各是什么时候，近的在前。只看文件名
    public var times: [Date] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap { $0.hasSuffix(".plist") ? Double($0.dropLast(6)) : nil }.sorted(by: >).map(Date.init(timeIntervalSince1970:))
    }
    /// 全部读出来，近的在前。读不懂的跳过
    public var runs: [StressRun] { times.compactMap { t in (try? Data(contentsOf: file(t))).flatMap { try? PropertyListDecoder().decode(StressRun.self, from: $0) } } }

    @discardableResult public func save(_ r: StressRun) -> Bool {
        let e = PropertyListEncoder(); e.outputFormat = .binary; try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try? e.encode(r).write(to: file(r.start), options: .atomic)) != nil
    }
    /// 全删掉
    public func clear() { times.forEach { try? FileManager.default.removeItem(at: file($0)) } }
    /// 把过期的删掉。平时一次最多删一条：电脑的时间被人拨到几年以后，也不会一下删光。写空的是一直留着
    public func trim(_ days: Int?, now: Date = Date(), most: Int = .max) {
        guard let days else { return }; let from = Keep.edge(days, now: now)
        times.reversed().prefix { $0 < from }.prefix(most).forEach { try? FileManager.default.removeItem(at: file($0)) }
    }
    /// 一共占多少字节
    public var size: Double { times.reduce(0) { $0 + ((try? FileManager.default.attributesOfItem(atPath: file($1).path)[.size] as? Double) ?? 0) } }
}
