import Foundation
import Testing
@testable import Core

/// 历史页取数：每一格的平均和另一头、照小时表读时头尾那半截小时、长时间的平均值准不准
@MainActor @Suite final class 历史取数 {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "fastpeek-history-\(UUID().uuidString)")
    /// 2026-12-22 08:00 UTC，正好是整点
    private let t0 = Date(timeIntervalSince1970: 1_798_012_800)
    init() { try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { History.back.sync {}; try? FileManager.default.removeItem(at: folder) }
    private func book() -> History { let h = History(path: folder.appending(path: UUID().uuidString).path, readOnly: false); h.days = [:]; return h }
    private func snap(_ t: Date, _ temp: Double, cpu: Double = 10, down: Double = 0, battery: Double? = nil) -> Snapshot {
        var s = Snapshot(); s.time = t; s.cpu.temperature = temp; s.cpu.user = cpu; s.cpu.system = 0; s.network.down = down; s.battery = battery.map { Battery(percent: $0, state: .unplugged) }; return s
    }

    @Test func 每一格带着平均和另一头() {
        let h = book(); for m in 0..<180 { h.add(snap(t0 + Double(m) * 60, m == 70 ? 90 : m == 80 ? 30 : 50, battery: m == 70 ? 20 : 60)) }; h.flush()
        for each in [30, 60] {
            let e = stride(from: 0, through: 180, by: each).map { t0 + Double($0) * 60 }, r = h.read([.cpuTemperature, .battery], e), i = 70 / each
            #expect(r[0].points[i] == .init(time: t0 + 70 * 60, value: 90, average: r[0].points[i]!.average, other: 30) && abs(r[0].points[i]!.average - (50 * Double(each - 2) + 120) / Double(each)) < 0.05, "\(each)：\(r[0].points[i]!)")
            #expect(r[1].points[i]?.value == 20 && r[1].points[i]?.other == 60 && r[1].highest == 60 && r[1].lowest == 20, "电池看的是最低，另一头是最高"); #expect(r[0].points[0]?.other == 50 && r[0].lowest == 30 && r[0].highest == 90)
        }
    }
    /// 看 24 小时、点进去的一段，头尾常在某个小时的半截上。分钟表里还有的只算那几分钟，已经清掉的只好整个小时算进来
    @Test func 照小时读_头尾半截的小时() {
        let h = book(); for m in 0..<240 { h.add(snap(t0 + Double(m) * 60, m == 10 ? 99 : m == 200 ? 88 : m == 100 ? 70 : 50)) }; h.flush()
        let e = [t0 + 30 * 60, t0 + 3600, t0 + 7200, t0 + 190 * 60], r = h.read([.cpuTemperature], e, hourly: true)[0]; #expect(r.seconds == 160 && r.points.map { $0?.value } == [50, 70, 50] && r.highest == 70 && r.points[1]?.time == t0 + 100 * 60, "10 分、200 分那两下在外面：\(r.points)")
        #expect(h.read([.cpuTemperature], e, hourly: false)[0].points.map { $0?.value } == r.points.map { $0?.value })
        h.file?.run("DELETE FROM minute"); let old = h.read([.cpuTemperature], e, hourly: true)[0]; #expect(old.seconds == 240 && old.points[1]?.value == 70 && old.points.allSatisfy { $0 != nil }); #expect(!old.points.contains { $0!.time < e[0] || $0!.time >= e[3] } && old.highest! < 88, "最高的那一刻在外面的，不能拿来说：\(old.points)")
    }
    /// 长时间的平均是一层层攒出来的：一秒秒合成分钟，分钟合成小时，小时再合成一天、一周。要和拿每一个读数直接算的一样
    @Test(arguments: [(3, 10.0), (365, 900)]) func 长时间的平均最高最低_和逐个读数直接算的一样(_ days: Int, _ every: Double) {
        struct Sum { var s = 0.0, n = 0.0, lo = Double.infinity, hi = -Double.infinity; mutating func add(_ v: Double) { s += v; n += 1; lo = min(lo, v); hi = max(hi, v) } }
        // 自己造随机数，每次都一样
        var seed: UInt64 = 20_261_230; func r(_ a: Double, _ b: Double) -> Double { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return a + (b - a) * Double(seed >> 33) / Double(1 << 31) }
        let h = book(), start = t0 - Double(days) * 86_400, size = days > 7 ? 7 : 1; var all = [Sum](repeating: Sum(), count: 3), part: [Int: Sum] = [:], busy = 0.0, t = 0.0
        while t < Double(days) * 86_400 {
            // 每天开着的时长不一样，夜里合盖；忙起来冲高，闲下来慢慢落
            let d = Int(t / 86_400); defer { t += every }; guard t.truncatingRemainder(dividingBy: 86_400) < Double(6 + d % 13) * 3600 else { continue }
            if r(0, 1) < 0.01 { busy = r(0.3, 1) }; busy *= 0.985; let temp = 40 + 64 * busy + r(-2, 2), cpu = min(100, 100 * busy * busy + r(0, 9)), down = busy > 0.5 ? 2.4e7 * busy : r(0, 3000)
            h.add(snap(start + t, temp, cpu: cpu, down: down)); for (i, v) in [temp, cpu, down].enumerated() { all[i].add(v) }; part[d / size, default: Sum()].add(temp)
        }
        h.flush(); History.back.sync {}; h.file?.run("DELETE FROM minute"); let edges = (0...(days + size - 1) / size).map { min(start + Double($0 * size) * 86_400, t0) }, x = h.read([.cpuTemperature, .cpu, .netDown], edges)
        for (s, e) in zip(x, all) { let mean = e.s / e.n; #expect(abs(s.average! / mean - 1) < 1e-3 && abs(s.highest! / e.hi - 1) < 1e-3 && abs(s.lowest! - e.lo) <= max(0.05, e.hi * 1e-5), "\(days) 天：\(s.average!) \(mean)，\(s.highest!) \(e.hi)，\(s.lowest!) \(e.lo)") }
        #expect(x[0].points.count == part.count && zip(x[0].points, part.sorted { $0.key < $1.key }).allSatisfy { p, e in abs(p!.average - e.value.s / e.value.n) < 0.05 && abs(p!.value - e.value.hi) < 0.05 && abs(p!.other - e.value.lo) < 0.05 })
    }
}
