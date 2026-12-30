@testable import Core
import Foundation
import Testing

@MainActor @Suite struct 断网 {
    private let t0 = Date(timeIntervalSince1970: 1_798_000_000)
    private func shot(_ t: Double, online: Bool? = true) -> Snapshot { var s = Snapshot(); s.time = t0.addingTimeInterval(t); s.network.isOnline = online; return s }
    private func run(_ log: NetLog, _ r: ClosedRange<Int>, online: Bool? = true) { for i in r { log.take(shot(Double(i), online: online)) } }
    /// 第几天断过一次，断了一分钟
    private func cut(_ log: NetLog, day: Int) { let a = day * 86_400; run(log, a...a + 40); run(log, a + 41...a + 100, online: false); run(log, a + 101...a + 102) }

    /// 名字写成路径，存到临时目录里，不在偏好设置里留东西
    private func scratch() -> (UserDefaults, () -> Void) {
        let path = URL.temporaryDirectory.appending(path: "fastpeek.test.\(UUID().uuidString)").path, d = UserDefaults(suiteName: path)!
        return (d, { d.removePersistentDomain(forName: path); try? FileManager.default.removeItem(atPath: path + ".plist") })
    }

    @Test func 钟往回拨了_照样五分钟存一次() {
        let (d, drop) = scratch(); defer { drop() }; let a = NetLog(defaults: d, now: t0); run(a, 0...400); run(a, -10_800 ... -10_100)
        #expect(NetLog(defaults: d, now: t0).kept.saved <= t0.addingTimeInterval(-10_100))
    }
    @Test func 旧存档少一项_别的都还在() {
        // 0.0.3 以前流量也记在这里，多出来的几项不管
        let (d, drop) = scratch(); defer { drop() }; let t = t0.timeIntervalSinceReferenceDate
        d.set(Data(#"{"since":\#(t),"saved":\#(t),"down":99000000,"outages":[{"start":\#(t - 60),"end":\#(t - 30)},{"start":"坏的"}]}"#.utf8), forKey: NetLog.key)
        let log = NetLog(defaults: d, now: t0); #expect(log.outages == [.init(start: t0.addingTimeInterval(-60), end: t0.addingTimeInterval(-30))])
    }
    @Test func 断十秒以上才记() {
        let log = NetLog(defaults: nil, now: t0); run(log, 0...40)
        run(log, 41...45, online: false); run(log, 46...50); #expect(log.outages.isEmpty)
        run(log, 51...60, online: false); #expect(log.outages.isEmpty); run(log, 61...80, online: false); #expect(log.outages == [.init(start: t0.addingTimeInterval(51))])
        run(log, 81...82); #expect(log.outages == [.init(start: t0.addingTimeInterval(51), end: t0.addingTimeInterval(81))])
        // 读不到时不下结论
        run(log, 83...99, online: nil); #expect(log.outages.count == 1)
    }
    @Test func 睡着和刚醒都不算断网() {
        let log = NetLog(defaults: nil, now: t0); run(log, 0...40); run(log, 41...60, online: false)
        run(log, 5000...5025, online: false); #expect(log.outages == [.init(start: t0.addingTimeInterval(41), end: t0.addingTimeInterval(60))])
        // 醒来半分钟还没连上，才又算一次
        run(log, 5026...5045, online: false); #expect(log.outages.count == 2 && log.outages[0].start == t0.addingTimeInterval(5030))
    }
    /// 大窗口只看：正断着的照样写还断着；看完盘上一个字没动
    @Test func 大窗口看一眼_不替它收尾() {
        let (d, drop) = scratch(); defer { drop() }; #expect(NetLog.peek(d) == nil && NetLog.peek(nil) == nil)
        let a = NetLog(defaults: d, now: t0); run(a, 0...40); run(a, 41...70, online: false); a.save(t0.addingTimeInterval(70)); let was = d.data(forKey: NetLog.key)
        let p = NetLog.peek(d); #expect(p?.outages == [.init(start: t0.addingTimeInterval(41))]); p?.save(); #expect(d.data(forKey: NetLog.key) == was)
        // 才断了几秒的，这边也先不写
        run(a, 71...80); run(a, 81...85, online: false); a.save(t0.addingTimeInterval(85)); #expect(NetLog.peek(d)?.outages.count == 1)
    }
    @Test func 存了还能接着记_清掉就没了() {
        let (d, drop) = scratch(); defer { drop() }
        let a = NetLog(defaults: d, now: t0); run(a, 0...40); run(a, 41...70, online: false); a.save(t0.addingTimeInterval(70))
        let b = NetLog(defaults: d, now: t0.addingTimeInterval(9000)); #expect(b.outages == [.init(start: t0.addingTimeInterval(41), end: t0.addingTimeInterval(70))])
        b.clear(now: t0); #expect(b.outages.isEmpty && NetLog.peek(d)?.outages.isEmpty == true)
        // 清的时候正断着：从现在重新记一次
        run(a, 71...90, online: false); a.clear(); run(a, 91...110, online: false); #expect(a.outages == [.init(start: t0.addingTimeInterval(91))])
    }
    @Test func 过期的断网记录_平时一次丢一条_改短了一次丢干净() {
        let log = NetLog(defaults: nil, now: t0); for d in 0..<6 { cut(log, day: d) }; #expect(log.outages.count == 6); log.days = 3
        let now = t0.addingTimeInterval(5 * 86_400 + 500); log.take({ var s = shot(0); s.time = now; return s }()); #expect(log.outages.count == 5); log.trim(now); #expect(log.outages.count == 4)
        log.days = nil; log.trim(now.addingTimeInterval(1e9)); #expect(log.outages.count == 4)
    }
    /// 钟错的时候断过一次，次序就乱了：排在它后面的照样丢得掉，还没过期的不误丢
    @Test func 钟错时记的夹在中间_过期的照样丢() {
        let log = NetLog(defaults: nil, now: t0); cut(log, day: 0); cut(log, day: 900); cut(log, day: 1); cut(log, day: -3000); cut(log, day: 9); log.days = 3; let now = t0.addingTimeInterval(9 * 86_400 + 500); func left() -> [Int] { log.outages.map { Int(($0.start.timeIntervalSince(t0) / 86_400).rounded(.down)) } }
        #expect(left() == [9, -3000, 1, 900, 0]); log.trim(now, most: 1); #expect(left().count == 4); log.trim(now); #expect(left() == [9, 900])
    }
    @Test func 太多了只留最近的两百次() {
        let log = NetLog(defaults: nil, now: t0); for d in 0..<203 { cut(log, day: d) }; #expect(log.outages.count == 200 && log.outages[0].start == t0.addingTimeInterval(202 * 86_400 + 41))
    }
}
