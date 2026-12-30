import Foundation
import Testing
@testable import Core

@MainActor @Suite final class 今天用了多少电 {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "fastpeek-energy-\(UUID().uuidString)")
    private let t0 = Date(timeIntervalSince1970: 1_798_012_800)
    init() { try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func add(_ h: History, _ seconds: Range<Int>, _ watts: (Int) -> Double?) { for i in seconds { var s = Snapshot(); s.time = t0 + Double(i); s.power.system = watts(i); h.add(s) } }

    /// 每分钟里有 6 秒冲到 100 W，别的时候 10 W：平均 19 W，一小时 19 瓦时。照曲线加就成了 100
    @Test func 照平均算_不照冲高的那一刻() {
        let h = History(path: folder.appending(path: "h.sqlite").path, readOnly: false); add(h, 0..<3600) { $0 % 60 < 6 ? 100 : 10 }
        let d = h.today(now: t0 + 3599); #expect(abs(d.energy - 19) < 0.1); #expect(d.energySeconds == 3600); #expect(abs((d.averageWatts ?? 0) - 19) < 0.1); #expect(d.best(.power)?.value == 100)
    }
    @Test func 没记到的时候不算进去() {
        let h = History(path: folder.appending(path: "h.sqlite").path, readOnly: false); #expect(h.today(now: t0).averageWatts == nil)
        add(h, 0..<600) { _ in nil }; add(h, 600..<1200) { _ in 30 }; let d = h.today(now: t0 + 1199); #expect(abs(d.energy - 5) < 0.05); #expect(abs((d.averageWatts ?? 0) - 30) < 0.05)
        // 断了三小时以上，从新的一段算起
        add(h, 15000..<15600) { _ in 60 }; let e = h.today(now: t0 + 15599); #expect(abs(e.energy - 10) < 0.1); #expect(e.energySeconds == 600)
    }
}
