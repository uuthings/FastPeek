@testable import Core
import Foundation
import Testing

@Suite struct 留多久 {
    private let folder = URL.temporaryDirectory.appending(path: "fastpeek-stress-\(UUID().uuidString)")
    private let now = Date(timeIntervalSince1970: 1_798_012_800)

    @Test func 没单独设的跟着总的走() {
        var s = Settings(); #expect(Keep.allCases.allSatisfy { s.days($0) == 365 }); s.keep = KeepSpan(0); s.keepApart["cpu"] = KeepSpan(30); s.keepApart["stress"] = KeepSpan(400, isOwn: true)
        #expect(s.days(.gpu) == nil && s.days == [.cpu: 30, .stress: 400]); let back = SettingsStore.decode(SettingsStore.encode(s)!); #expect(back?.keep == s.keep && back?.keepApart == s.keepApart)
        #expect(KeepSpan(30).isShorter(than: KeepSpan(365)) && KeepSpan(365).isShorter(than: KeepSpan(0)) && !KeepSpan(0).isShorter(than: KeepSpan(30)) && !KeepSpan(30).isShorter(than: KeepSpan(30, isOwn: true)))
    }
    /// 0.1.0 最多能填 3650 天，换了新版一天不差。新填的四位数，旧版也读得出来
    @Test func 旧设置里的天数_照旧读得出来() throws {
        for n in [1, 730, 3650, 9999] { let v = try #require(SettingsStore.decode(#"{"keep":{"days":\#(n),"isOwn":true},"keepApart":{"cpu":{"days":\#(n),"isOwn":true}}}"#)); #expect(KeepSpan.range.contains(n) && v.keep == KeepSpan(n, isOwn: true) && v.days(.cpu) == n && v.days(.gpu) == n) }
        #expect(KeepSpan.range == 1...9999 && !KeepSpan(9999, isOwn: true).isShorter(than: KeepSpan(3650)) && KeepSpan(9999, isOwn: true).isShorter(than: KeepSpan(0)))
        let c = Calendar(identifier: .gregorian), from = Keep.start(9999, now: now, calendar: c); #expect(c.dateComponents([.day], from: from, to: c.startOfDay(for: now)).day == 9998, "今天也算一天")
    }
    @Test func 今天也算一天_从当地零点分() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; func at(_ m: Int, _ d: Int, _ h: Int = 0) -> Date { c.date(from: DateComponents(year: 2026, month: m, day: d, hour: h))! }
        #expect(Keep.start(1, now: at(12, 22, 15), calendar: c) == at(12, 22) && Keep.start(30, now: at(12, 22, 15), calendar: c) == at(11, 23)); #expect(Keep.start(3, now: at(3, 9, 10), calendar: c) == at(3, 7))
    }
    /// 主时区换到哪儿，都不能比界面上说的那天多清一点；也不多留一天多
    @Test func 清到哪儿_不比任何时区的那天零点晚() {
        for z in TimeZone.knownTimeZoneIdentifiers {
            var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: z)!
            // 最险的是拨钟那天快到半夜的时候：那天有 25 小时
            var all = [now, now + 11 * 3600, now + 23 * 3600], at = now - 365 * 86_400.0; while let p = c.timeZone.nextDaylightSavingTimeTransition(after: at), p < now + 365 * 86_400.0 { all.append(c.dateInterval(of: .day, for: p)!.end - 60); at = p }
            for t in all { for n in [1, 30, 365] { let d = Keep.start(n, now: t, calendar: c).timeIntervalSince(Keep.edge(n, now: t)) / 3600; #expect(d >= 0 && d < 30, "\(z) \(n) 天，\(d) 小时") } }
        }
    }
    /// 手改过的设置文件里什么数都可能有：再大也只是留得久，不能算出一个荒唐的日子
    @Test func 天数再离谱_也不会删近的_也不会退出() {
        let now = now; for n in [3650, 9999, 1_000_000, 1_000_000_000_000, Int.max] { #expect(Keep.start(n, now: now) < now - 3600 * 86_400.0 && Keep.start(n, now: now) > now - 1e10 * 1000, "\(n)"); _ = History.minute(Keep.start(n, now: now)); #expect(Keep.edge(n, now: now) < now - 3600 * 86_400.0); _ = History.minute(Keep.edge(n, now: now)) }
        #expect(Keep.start(0, now: now) == Calendar.current.startOfDay(for: now) && Keep.start(-5, now: now) == Calendar.current.startOfDay(for: now)); var s = Settings(); s.keep = KeepSpan(-5); #expect(s.days(.cpu) == nil && KeepSpan(30).isShorter(than: s.keep))
    }
    /// 恢复默认、导入设置都不问一句，不能顺手把历史删了
    @Test func 整份换掉设置_留多久只能变长() {
        var s = Settings(); s.keep = KeepSpan(0); s.keepApart = ["cpu": KeepSpan(30)]; s.panelRows = 9; let was = s; var isKept = s.replace(with: Settings()); #expect(isKept && s.keep == was.keep && s.keepApart == was.keepApart && s.panelRows == Settings().panelRows, "别的几样本来一直留着")
        var long = Settings(); long.keep = KeepSpan(0); s = Settings(); s.keepApart = ["gpu": KeepSpan(90)]; isKept = s.replace(with: long); #expect(!isKept && s == long)
        // 总的变长了，可是有一样单独变短，也算
        var mixed = long; mixed.keepApart = ["disk": KeepSpan(3)]; s = Settings(); isKept = s.replace(with: mixed); #expect(isKept && mixed.shortened(from: s) == [.disk] && s.keep == Settings().keep && s.keepApart.isEmpty)
    }
    @Test func 流量的起点() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; #expect(TrafficSince.all.start(now, c) == nil && TrafficSince.month.start(now, c).map { c.component(.day, from: $0) } == 1 && TrafficSince.day.start(now, c) == c.startOfDay(for: now))
    }
    @Test func 压测一次一个文件_近的在前_能过期能删() throws {
        defer { try? FileManager.default.removeItem(at: folder) }; let log = StressLog(folder: folder); #expect(log.runs.isEmpty && log.times.isEmpty && log.size == 0); log.clear(); log.trim(3, now: now)
        func run(_ back: Double) -> StressRun { StressRun(start: now - back * 86_400, parts: 5, planned: 300, seconds: 299, heat: [50, nil, 103.4], speed: [3200, 3100, nil], watts: [9, 60, 71.5], fan: [nil, nil, nil]) }
        for d in [0.0, 5, 2] { #expect(log.save(run(d))) }; #expect(log.times == [now, now - 2 * 86_400, now - 5 * 86_400] && log.runs.map(\.start) == log.times)
        let r = log.runs[1]; #expect(r == run(2) && r.heat == [50, nil, 103.375] && r.speed[2] == nil && r.fan == [nil, nil, nil] && r.parts == 5 && r.seconds == 299)
        // 混进来读不懂的文件，跳过去
        try Data("坏的".utf8).write(to: folder.appending(path: "123.plist")); try Data().write(to: folder.appending(path: ".DS_Store")); #expect(log.times.count == 4 && log.runs.count == 3)
        log.trim(3, now: now, most: 1); #expect(log.times.count == 3); log.trim(nil, now: now); #expect(log.times.count == 3); log.trim(3, now: now); #expect(log.times.count == 2); log.clear(); #expect(log.times.isEmpty)
        // 界面上说留 3 天，真清的是 3 个 24 小时再加 3 小时以前的
        for h in [74.0, 76] { log.save(run(h / 24)) }; log.trim(3, now: now); #expect(log.times == [now - 74 * 3600])
    }
    /// GPU 一秒几亿，Float16 装不下。0.0.5 以前的记录里没有这几项
    @Test func 压测各算完多少_原样读回来_旧记录里没有() throws {
        defer { try? FileManager.default.removeItem(at: folder) }; let log = StressLog(folder: folder), heat: [Double?] = [50, 60], run = { StressRun(start: now, parts: 5, planned: 60, seconds: 1, heat: heat, speed: heat, watts: heat, fan: heat, rates: $0, isBusy: true) }
        #expect(log.save(run([.performance: [nil, 66_123], .gpu: [nil, 370_000_000]]))); let r = try #require(log.runs.first); #expect(r.rates(.performance) == [nil, 66_123] && r.rates(.gpu) == [nil, 370_000_000] && r.rates(.efficiency).isEmpty && r.isBusy && r.heat == heat)
        let old = run([:]), file = folder.appending(path: "\(Int(now.timeIntervalSince1970)).plist"); log.save(old); let kept = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any]); #expect(Set(kept.keys) == ["start", "parts", "planned", "seconds", "heats", "speeds", "powers", "fans"], "和 0.0.5 存的一样")
        #expect(log.runs == [old] && old.rates(.gpu).isEmpty && !old.isBusy && StressScore(old) == nil)
    }
    @Test func 十分钟的一次有多大() {
        defer { try? FileManager.default.removeItem(at: folder) }; let log = StressLog(folder: folder), v = { (k: Double) in (0...600).map { Double?(k + Double($0)) } }
        // 四条得不一样：一模一样的，系统只存一份
        log.save(StressRun(start: now, parts: 7, planned: 600, seconds: 600, heat: v(0), speed: v(1), watts: v(2), fan: v(3))); #expect(log.size > 4808 && log.size < 5200, "\(log.size)")
    }
}
