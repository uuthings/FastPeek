import Foundation
import Testing
@testable import Core

@MainActor @Suite final class 历史库 {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "fastpeek-history-\(UUID().uuidString)")
    private var path: String { folder.appending(path: "h.sqlite").path }
    /// 2026-12-22 08:00 UTC，正好是整点
    private let t0 = Date(timeIntervalSince1970: 1_798_012_800)

    init() { try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { History.back.sync {}; try? FileManager.default.removeItem(at: folder) }        // 后台还开着库就删，旁边会冒出新的 -shm，文件夹删不掉

    private func snap(_ t: Date, temp: Double? = 50, cpu: Double = 10, down: Double = 0, battery: Double? = nil, sensors: [String: Double] = [:]) -> Snapshot {
        var s = Snapshot(); s.time = t; s.cpu.temperature = temp; s.cpu.user = cpu; s.cpu.system = 0; s.network.down = down; s.disk.read = down * 2; s.disk.write = down
        s.battery = battery.map { Battery(percent: $0, state: .unplugged) }
        s.sensors = sensors.sorted { $0.key < $1.key }.map { Sensor(id: $0, kind: .temperature, name: $0, value: $1) }
        return s
    }
    private func procs(_ t: Date, _ list: [(String, Double)], path: String? = nil) -> Procs {
        var p = Procs(); p.time = t
        p.all = list.enumerated().map { i, x in var q = Proc(id: Int32(i + 1), name: x.0); q.cpu = x.1; q.watts = x.1 / 2; q.memory = x.1 * 1e9; q.path = path; return q }
        return p
    }
    /// 一分钟记一次，f 给那一分钟的温度，nil 是合着盖子
    private func fill(_ h: History, _ minutes: Range<Int>, _ f: (Int) -> Double?) {
        for m in minutes { if let v = f(m) { h.add(snap(t0 + Double(m) * 60, temp: v, cpu: v)) } }
        h.flush(); History.back.sync {}        // 等后台并完日志：后面要删文件、换文件的，不能赶在它前头
    }

    // MARK: 往里记

    @Test func 一分钟合成一行() {
        let h = History(path: path, readOnly: false)
        for i in 0..<60 { h.add(snap(t0 + Double(i), temp: i < 30 ? 60 : i < 45 ? 94 : 98, cpu: Double(i))) }
        h.flush(); let r = h.rows("minute", 0...Int.max)
        #expect(r.count == 1); #expect(r[0].secs == 60); #expect(r[0].hot == 15)
        let c = h.columns[.cpu]!, t = h.columns[.cpuTemperature]!
        #expect(r[0].lo[c] == 0); #expect(r[0].hi[c] == 59); #expect(abs(r[0].av[c] - 29.5) < 0.02); #expect(r[0].lo[t] == 60); #expect(r[0].hi[t] == 98)
        #expect(r[0].av[h.columns[.gpu]!].isNaN)        // 读不到就是读不到，不记成 0
    }
    @Test func 攒五分钟写一次_叫它写就马上写() {
        let h = History(path: path, readOnly: false), r = History(path: path, readOnly: true)
        func seen() -> Int { r.rows("minute", 0...Int.max).count }
        for i in 0..<240 { h.add(snap(t0 + Double(i))) }; #expect(seen() == 0)
        h.flush(); #expect(seen() == 4)
        for i in 240..<600 { h.add(snap(t0 + Double(i))) }; #expect(seen() == 9)
    }
    @Test func 中途重开过_同一分钟合进同一行() {
        do { let h = History(path: path, readOnly: false); for i in 0..<20 { h.add(snap(t0 + Double(i), temp: 90)) }; h.add(procs(t0, [("甲", 80)])); h.flush() }
        let h = History(path: path, readOnly: false); for i in 30..<60 { h.add(snap(t0 + Double(i), temp: 40)) }; h.add(procs(t0, [("乙", 20)])); h.flush()
        let r = h.rows("minute", 0...Int.max), t = h.columns[.cpuTemperature]!
        #expect(r.count == 1); #expect(r[0].secs == 50); #expect(r[0].lo[t] == 40); #expect(r[0].hi[t] == 90); #expect(abs(r[0].av[t] - 60) < 0.1)
        #expect(h.who(.cpu, at: t0).map(\.name) == ["甲"])
    }
    @Test func 中途多出一个传感器() {
        let h = History(path: path, readOnly: false)
        h.add(snap(t0, sensors: ["Tb": 30])); h.add(snap(t0 + 60, sensors: ["Ta": 40, "Tb": 31])); h.flush()
        let s = h.read([Metric("Ta"), Metric("Tb")], History.steps(2, each: 1, now: t0 + 60))
        #expect(s[0].points.map { $0?.value } == [nil, 40]); #expect(s[1].points.map { $0?.value } == [30, 31]); #expect(h.metrics.count == History.watched.count - 1 + 2, "这份读数里没有超级核，少记它的频率")
    }
    @Test func 大数小数都存得下() {
        let h = History(path: path, readOnly: false)
        for (i, v) in [0, 40, 1_250, 24_100_000, 7.4e9].enumerated() { h.add(snap(t0 + Double(i) * 60, down: v)) }; h.flush()
        let p = h.read([.netDown], History.steps(5, each: 1, now: t0 + 240))[0].points.map { $0!.value }
        #expect(p[0] == 0); #expect(Format.net(p[2]).text == "1 KB/s"); #expect(Format.net(p[3]).text == "24.1 MB/s"); #expect(abs(p[4] / 7.4e9 - 1) < 0.0006)
    }

    // MARK: 是谁占的

    @Test func 记最忙的那一遍_只留三个() {
        let h = History(path: path, readOnly: false); h.add(snap(t0))
        h.add(procs(t0, [("甲", 10), ("乙", 30)])); h.add(procs(t0, [("甲", 5), ("乙", 60), ("丙", 40), ("丁", 50), ("戊", 0)], path: "/Applications/X.app")); h.add(procs(t0, [("甲", 90)])); h.flush()
        let w = h.who(.cpu, at: t0 + 30)
        #expect(w.map(\.name) == ["乙", "丁", "丙"]); #expect(w.map(\.value) == [60, 50, 40]); #expect(w[0].path == "/Applications/X.app")
        #expect(h.who(.cpuTemperature, at: t0).map(\.value) == [30, 25, 20])            // 看温度时列谁最费电
        #expect(abs(h.who(.memory, at: t0)[0].value / 60e9 - 1) < 0.0006); #expect(h.who(.gpu, at: t0).isEmpty); #expect(h.who(.cpu, at: t0 + 60).isEmpty)
    }
    /// 大窗口一换分钟就叫常驻程序写盘，那一分钟才过了一两秒，还没读过进程。放电时电池最低的总是最近这一分钟，CPU 一直占满时也是
    @Test func 刚换的一分钟还没读过进程_是谁看前一分钟的() {
        let h = History(path: path, readOnly: false)
        for s in 0...600 {
            let t = t0 + Double(s); h.add(snap(t, cpu: 100, battery: 80 - Double(s) / 60)); if s % 5 == 3 { h.add(procs(t, [("甲", 40)])) }
            guard s >= 60, s % 60 < 2 else { continue }; h.flush()
            for m in [Metric.battery, .cpu] { let q = h.peaks(m, History.steps(60, each: 1, now: t))[0]; #expect(q.time == t0 + Double(s / 60) * 60 && h.who(m, at: q.time).map(\.name) == ["甲"], "\(m) 第 \(s) 秒") }
        }
    }
    /// 刚睡醒的两秒 CPU 冲到最高，头一遍进程落在了下一分钟
    /// 0 号是系统自己，名字照当时的语言写
    @Test func 系统自己_换了语言还是同一个() throws {
        let h = History(path: path, readOnly: false), app = try #require(Bundle(path: #filePath.components(separatedBy: "/Packages/")[0] + "/App/Shared"), "要带上 App/Shared"); defer { Tongue.use(.zh) }
        for (m, l) in [Language.zh, .en].enumerated() {
            Tongue.use(l, in: app); var me = Proc(id: 0, name: L("系统")), other = Proc(id: 7, name: "系统"); me.cpu = 30; other.cpu = 20; other.path = "/Applications/系统.app"
            var p = Procs(); p.all = [me, other]; h.add(snap(t0 + Double(m) * 60)); h.add(p)
        }
        h.flush(); var n = 0; h.file!.run("SELECT count(*) FROM app") { n = $0.int(0) }; #expect(n == 2)
        func names() -> [[String]] { (0..<2).map { h.who(.cpu, at: t0 + Double($0) * 60).map(\.name) } }
        #expect(names() == [["System", "系统"], ["System", "系统"]]); Tongue.use(.zh); #expect(names() == [["系统", "系统"], ["系统", "系统"]])
    }
    @Test func 睡醒的头几秒还没读过进程_是谁看后一分钟的() {
        let h = History(path: path, readOnly: false), wake = t0 + 1200, e = History.steps(60, each: 1, now: t0 + 1500), d = History.days(2, now: t0 + 1500)
        for s in 0..<120 { h.add(snap(t0 + Double(s))); if s % 5 == 3 { h.add(procs(t0 + Double(s), [("睡前", 5)])) } }
        for s in 1258..<1500 { h.add(snap(t0 + Double(s), cpu: s < 1260 ? 100 : 10)); if s >= 1263, s % 5 == 3 { h.add(procs(t0 + Double(s), [("醒来", 90)])) } }; h.flush()
        for x in [e, d] { #expect(h.peaks(.cpu, x)[0].time == wake && h.who(.cpu, at: wake).map(\.name) == ["醒来"]) }
        // 隔得远的不拿来充数。分钟表过期以后，小时表里记下的也是它，不是睡前那个
        #expect(h.who(.cpu, at: t0 + 600).isEmpty); h.file?.run("DELETE FROM minute"); #expect(h.peaks(.cpu, d)[0].time == wake && h.who(.cpu, at: wake).map(\.name) == ["醒来"])
    }
    @Test func 分钟表过期以后_数_时刻_是谁都不变() {
        let h = History(path: path, readOnly: false), day = 1440
        fill(h, 0..<120) { _ in 50 }; let hot = t0 + 47 * 60
        h.add(snap(hot, temp: 101, cpu: 88)); h.add(procs(hot, [("编译", 80), ("其他", 3)])); h.flush()
        let near = h.peaks(.cpuTemperature, History.steps(721, each: 2, now: t0 + 7200))[0], who = h.who(.cpuTemperature, at: hot)
        // 往后记到 40 天，每小时记一分钟，好让清理跟着跑起来
        for i in stride(from: 180, to: 40 * day, by: 60) { h.add(snap(t0 + Double(i) * 60)) }; h.flush()
        #expect(h.rows("minute", 0...History.minute(t0) + 119).isEmpty)
        let far = h.peaks(.cpuTemperature, History.days(52, each: 7, now: t0 + Double(40 * day * 60)))[0]
        #expect(near.time == hot); #expect(far.time == hot); #expect(near.value == 101); #expect(far.value == 101); #expect(who.map(\.name) == ["编译", "其他"]); #expect(h.who(.cpuTemperature, at: far.time) == who)
        #expect(h.who(.cpuTemperature, at: hot + 60).isEmpty)       // 小时表里只记了最高那一分钟是谁，别的时刻不能拿它充数
    }
    /// 一个月以前只剩小时表。二十六样（这台有超级核）各在不同的分钟到头，那时在占的也各不相同，一样样对
    @Test func 分钟表过期以后_每一样到头时是谁都还在() {
        let h = History(path: path, readOnly: false), all = History.watched.map(\.metric); func at(_ m: Metric) -> Int { all.firstIndex(of: m)! * 2 + 5 }
        for m in 0..<60 {
            /// 到头的那一分钟是 top，别的时候是 rest
            func v(_ x: Metric, _ rest: Double, _ top: Double) -> Double { at(x) == m ? top : rest }
            var s = Snapshot(); s.time = t0 + Double(m) * 60; s.cpu.temperature = v(.cpuTemperature, 50, 90); s.cpu.system = v(.cpuSystem, 5, 9); s.cpu.user = v(.cpu, 40, 95) - s.cpu.system!; s.cpu.watts = v(.cpuWatts, 5, 40)
            s.cpu.efficiencyMHz = v(.efficiencyMHz, 1000, 2400); s.cpu.performanceMHz = v(.performanceMHz, 2000, 3500); s.cpu.cores = [.init(kind: .superb)]; s.cpu.superMHz = v(.superMHz, 3000, 4500); s.gpu.use = v(.gpu, 5, 80); s.gpu.temperature = v(.gpuTemperature, 40, 70); s.gpu.watts = v(.gpuWatts, 1, 30); s.gpu.mhz = v(.gpuMHz, 400, 1300)
            s.ane.use = v(.ane, 1, 60); s.memory.use = v(.memory, 50, 80); s.memory.swap = v(.swap, 1e9, 4e9); s.memory.speed = v(.memorySpeed, 1e9, 9e10); s.network.down = v(.netDown, 1e5, 2e7); s.network.up = v(.netUp, 1e4, 3e6); s.network.ping = v(.ping, 16, 90); s.network.loss = v(.loss, 0, 20)
            s.disk.read = at(.disk) == m ? 1.9e8 : v(.diskRead, 1e7, 2e8); s.disk.write = at(.disk) == m ? 1.9e8 : v(.diskWrite, 1e7, 2e8); s.disk.volumes = [.init(name: "盘", path: "/", total: 1e12, free: v(.diskFree, 3e11, 1e11))]
            s.power.system = v(.power, 10, 90); s.power.input = v(.powerInput, 10, 100); s.battery = Battery(percent: v(.battery, 90, 30), state: .unplugged); h.add(s)
            var p = Proc(id: 1, name: "第 \(m) 分"), l = Procs(); l.time = s.time; p.cpu = 9; p.gpu = 9; p.memory = 1e9; p.net = 1e6; p.read = 1e6; p.write = 0; p.watts = 3; l.all = [p]; h.add(l)
        }
        h.flush(); let day = [t0, t0 + 3600]; func names(_ m: Metric, _ minute: Int) -> [String] { h.who(m, at: t0 + Double(minute) * 60).map(\.name) }
        for full in [true, false] {
            for m in all { #expect(h.peaks(m, day).first?.time == t0 + Double(at(m)) * 60 && names(m, at(m)) == ["第 \(at(m)) 分"], "\(m.rawValue)，\(full ? "分钟表" : "小时表")") }
            h.file?.run("DELETE FROM minute")
        }
        // 没有自己那份的（一个核、一个传感器）借别的：同一份名单正好记过这一分钟就有，没记过就是没有，不拿旁边的充数
        #expect(names(.cpu, at(.cpuSystem)) == ["第 \(at(.cpuSystem)) 分"] && names(.cpu, at(.gpu)).isEmpty && names(.cpu, 0).isEmpty)
        // 以前的版本只记了前八项
        h.file?.run("UPDATE hour SET top = substr(top, 1, 96)"); for (i, m) in all.enumerated() { #expect(names(m, at(m)).isEmpty == (i >= 8), "\(m.rawValue)") }
        // 那时几样同一分钟到头，后面没记的不能把前面记了的盖掉
        let k = History(path: path + "2", readOnly: false); k.add(snap(t0)); k.add(procs(t0, [("甲", 9)])); k.flush(); for x in ["DELETE FROM minute", "UPDATE hour SET top = substr(top, 1, 96)"] { k.file?.run(x) }; #expect(k.who(.cpu, at: t0).map(\.name) == ["甲"])
    }

    /// 没有超级核的电脑，库里一个字节都不多：不编号，每行的数、每小时的名单都还是原来那么长
    @Test func 超级核的频率_有这种核才记() {
        func rec(_ h: History, _ k: CPU.Kind, _ m: Int, _ mhz: Double?) { var s = snap(t0 + Double(m) * 60); s.cpu.cores = [.init(kind: .efficiency, use: 5), .init(kind: k, use: 9)]; s.cpu.superMHz = mhz; h.add(s); h.add(procs(t0, [("甲", 9)])); h.flush() }
        let h = History(path: path, readOnly: false); rec(h, .performance, 0, nil); let n = History.watched.count - 1; History.back.sync {}
        #expect(!h.metrics.contains(.superMHz) && h.metrics.count == n + 2 && h.rows("minute", 0...Int.max)[0].lo.count == n + 2 && h.rows("hour", 0...Int.max)[0].top.count == n * HistorySlot.list && h.who(.superMHz, at: t0).map(\.name) == ["甲"])
        // 普通 M5 换上这一版：以前记的还在，从这时起多一项，接着原来的往后编号
        rec(h, .superb, 61, 4300); let i = h.columns[.superMHz]; #expect(i == n + 2 && h.columns[.core(1)] == n + 1 && h.best([.superMHz], since: t0, now: t0 + 3720) == [.superMHz: 4300]); #expect(h.rows("hour", 0...Int.max).map { $0.top.count / HistorySlot.list } == [n, n + 1])
        h.file?.run("DELETE FROM minute"); #expect(h.who(.superMHz, at: t0 + 3660).map(\.name) == ["甲"] && h.who(.cpu, at: t0).map(\.name) == ["甲"], "以前那一小时的名单短一份，照样读得出")
    }

    // MARK: 清理

    @Test func 过期的会清掉_一次不多清() {
        let h = History(path: path, readOnly: false), day = 86_400.0
        for i in 0..<1000 { h.add(snap(t0 + Double(i) * 60)) }; h.flush(); #expect(h.rows("minute", 0...Int.max).count == 1000)
        h.add(snap(t0 + 100 * day)); h.flush(); #expect(h.rows("minute", 0...Int.max).count == 1000 + 1 - 240)
        for i in 1...4 { h.add(snap(t0 + 100 * day + Double(i) * 3600)) ; h.flush() }; #expect(h.rows("minute", 0...Int.max).count == 5)
        #expect(h.rows("hour", 0...Int.max).count == 17 + 5)
        // 小时表也是一次最多 4 小时
        for i in 0..<5 { h.add(snap(t0 + 400 * day + Double(i) * 3600)); h.flush(); #expect(h.rows("hour", 0...Int.max).count == max(5, 22 - 4 * (i + 1)) + i + 1) }
    }
    @Test func 每小时把日志并回库里() throws {
        let h = History(path: path, readOnly: false), one = path + "-one"; fill(h, 0..<200) { _ in 50 }
        // 只拿走库这一个文件，不要日志，也读得到：说明并回去了
        try FileManager.default.copyItem(atPath: path, toPath: one); #expect(History(path: one, readOnly: true).rows("minute", 0...Int.max).count > 100); #expect(h.rows("minute", 0...Int.max).count == 200)
        // 轮到后台去并的时候，库刚好被人挪走了：不能冒出一个空库来
        History.back.suspend(); h.add(snap(t0 + 300 * 60)); h.flush(); for tail in ["", "-wal", "-shm"] { try FileManager.default.removeItem(atPath: path + tail) }
        History.back.resume(); History.back.sync {}; #expect(!FileManager.default.fileExists(atPath: path))
    }
    /// 并完了，下一次就从日志的开头接着写，日志最多攒一小时的。读的那边要是一直占着，就只能往后写，越写越长
    @Test func 日志不会越攒越大_大窗口开着也一样() throws {
        let h = History(path: path, readOnly: false), r = History(path: path, readOnly: true), many = Dictionary(uniqueKeysWithValues: (10..<56).map { ("Ts\($0)", 40.0) })
        var logs: [Int] = []
        for m in 0..<24 * 60 {
            h.add(snap(t0 + Double(m) * 60, sensors: many)); guard m % 5 == 0, m > 5 else { continue }
            History.back.sync {}        // 真用时两次写隔着五分钟，后台早就并完了
            #expect(r.read([.cpu], History.steps(60, each: 1, now: t0 + Double(m) * 60))[0].seconds > 0)
            logs.append(try #require(FileManager.default.attributesOfItem(atPath: path + "-wal")[.size] as? Int))
        }
        #expect(logs.max()! < 1_000_000)        // 量到 37 万字节。一直不从头写的话，一天就是六百多万
    }
    @Test func 一键清空() {
        let h = History(path: path, readOnly: false), r = History(path: path, readOnly: true)
        for i in 0..<3000 { h.add(snap(t0 + Double(i) * 60)) }; h.add(procs(t0, [("甲", 10)])); h.flush(); #expect(r.first == t0)
        let before = size(); h.clear(); #expect(r.first == nil); #expect(h.first == nil); #expect(size() < before / 5)
        h.add(snap(t0)); h.flush(); #expect(h.rows("minute", 0...Int.max).count == 1); #expect(h.read([.cpu], History.steps(1, each: 1, now: t0))[0].points[0]?.value == 10)
    }
    /// 窗口叫常驻程序去清：真清完了才说，两边另存着的今天的曲线都跟着丢
    @Test func 清空时_坏过的那份也删掉() throws {
        let h = History(path: path, readOnly: false); h.add(snap(t0)); h.flush(); try Data("旧的".utf8).write(to: URL(filePath: path + ".bad"))
        h.clear(); #expect(!FileManager.default.fileExists(atPath: path + ".bad"))
    }
    @Test func 不再读的传感器_后面的记录里不占地方() {
        let h = History(path: path, readOnly: false); func wide(_ table: String) -> [Int] { h.rows(table, 0...Int.max).map(\.lo.count) }
        h.add(snap(t0)); h.flush(); let usual = wide("minute")[0]
        h.add(snap(t0 + 60, sensors: Dictionary(uniqueKeysWithValues: (0..<264).map { ("X\($0)", 30) }))); h.flush(); #expect(wide("minute")[1] == usual + 264)
        h.add(snap(t0 + 3600)); h.flush(); #expect(wide("minute")[2] == usual && wide("hour") == [usual + 264, usual])
    }
    @Test func 钟拨回一个多月前_不盖掉原来整小时的() {
        let h = History(path: path, readOnly: false); fill(h, 0..<120) { $0 == 20 ? 90 : 50 }; h.file?.run("DELETE FROM minute")      // 过了三十天，分钟的已经删了
        h.add(snap(t0 + 600, temp: 35)); h.flush(); let r = h.rows("hour", 0...Int.max), t = h.columns[.cpuTemperature]!
        #expect(r.map(\.secs) == [60, 60] && r[0].hi[t] == 90 && r[0].lo[t] == 50)
    }
    @Test func 清空以后_两边当场都是空的() async throws {
        let h = History(path: path, readOnly: false), r = History(path: path, readOnly: true), feeds = [Feed(), Feed()]; fill(h, 0..<10) { _ in 50 }; var said: [String] = []
        for (i, x) in [h, r].enumerated() { let f = feeds[i]; f.push(snap(t0 + 540)); f.loadDay = { [t0] in x.today(now: t0 + 540) }; x.onClear = { _ in said.append(["常驻", "窗口"][i]); f.forgetDay() } }
        #expect(feeds.allSatisfy { $0.day.best(.cpuTemperature)?.value == 50 })
        r.refresh { said.append("写好了") }; r.clear { said.append("清完了"); #expect(r.first == nil) }; #expect(said.isEmpty && r.first == t0)
        for _ in 0..<100 where said.count < 4 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(said.filter { $0 != "写好了" } == ["常驻", "窗口", "清完了"]); #expect(said.firstIndex(of: "写好了") ?? 9 < said.firstIndex(of: "清完了") ?? 0)
        #expect(feeds.allSatisfy { $0.day.best(.cpuTemperature) == nil }); _ = feeds
    }
    // MARK: 分开删，分开留

    /// 各样都有数、都有名单的一分钟
    private func mixed(_ t: Date, _ v: Double = 50) -> Snapshot {
        var s = snap(t, temp: v, cpu: v, down: 1e6, battery: 60); s.cpu.cores = [.init(kind: .performance, use: v)]; s.fans = [Fan(name: "左", rpm: 2000, max: 5000)]
        s.gpu.use = v; s.memory.use = v; s.power.system = 20; s.network.up = 1e5; return s
    }
    private func fillAll(_ h: History, _ minutes: StrideTo<Int>) { for m in minutes { h.add(mixed(t0 + Double(m) * 60)); h.add(procs(t0, [("甲", 9)])) }; h.flush(); History.back.sync {} }

    @Test func 读数归哪一类() {
        let all: [(Metric, Keep)] = [(.cpu, .cpu), (.core(3), .cpu), (.cpuWatts, .cpu), (.superMHz, .cpu), (.ane, .gpu), (.gpuTemperature, .temperature), (.fan(0), .temperature), (.swap, .memory), (.powerInput, .power), (Metric("PSTR"), .power), (.ping, .network), (.diskFree, .disk), (.battery, .battery)]
        for (m, k) in all { #expect(Keep(m) == k, "\(m.rawValue)") }; #expect(History.watched.allSatisfy { Keep.inHistory.contains(Keep($0.metric)) } && !Keep.inHistory.contains(.stress))
    }
    @Test func 只删几样_别的一个数不动() {
        let h = History(path: path, readOnly: false), r = History(path: path, readOnly: true); fillAll(h, stride(from: 0, to: 600, by: 1)); let now = t0 + 599 * 60, day = History.steps(721, each: 2, now: now); var gone: [Set<Keep>] = []; h.onClear = { gone.append($0) }
        let keep: [Metric] = [.cpu, .core(0), .gpu, .memory, .power, .battery, .disk], lose: [Metric] = [.cpuTemperature, .fan(0), .netDown, .netUp]
        let was = h.read(keep, day).map(\.points), before = size(); #expect(h.firsts.count == 9 && h.firsts.values.allSatisfy { $0 == t0 })
        h.add(mixed(t0 + 600 * 60)); h.clear([.temperature, .network])
        for x in [h, r] {
            #expect(x.read(keep, day).map(\.points) == was && x.read(lose, day).allSatisfy { $0.points.allSatisfy { $0 == nil } }); #expect(x.read(lose, History.days(30, now: now)).allSatisfy { $0.highest == nil && $0.hot == 0 })
            #expect(Set(x.firsts.keys) == Keep.inHistory.subtracting([.temperature, .network]) && x.first == t0 && x.who(.cpu, at: now).map(\.name) == ["甲"])
        }
        #expect(gone == [[.temperature, .network]] && size() <= before)
        // 手里没写盘的那一分钟也删了；接着记的照常记，只从现在起
        h.flush(); #expect(h.firsts[.temperature] == nil); h.add(mixed(t0 + 601 * 60, 70)); h.flush(); #expect(h.firsts[.temperature] == t0 + 601 * 60 && h.firsts[.cpu] == t0 && h.read([.cpuTemperature], day)[0].highest == nil)
        #expect(h.read([.cpuTemperature, .cpu], History.days(1, now: t0 + 601 * 60)).map(\.highest) == [70, 70])
    }
    @Test func 只删软件排名_删完这一分钟接着记也不错位() {
        let h = History(path: path, readOnly: false); fillAll(h, stride(from: 0, to: 120, by: 1)); h.clear([.apps])
        #expect(h.who(.cpu, at: t0).isEmpty && h.firsts[.apps] == nil && h.firsts[.cpu] == t0); var names = 0; h.file?.run("SELECT count(*) FROM app") { names = $0.int(0) }; #expect(names == 0)
        // 只有内存那一份名单：合进抹掉了名单的同一分钟，不能写到第一份（耗电）里去
        var p = Procs(); p.time = t0; var q = Proc(id: 1, name: "乙"); q.memory = 1e9; p.all = [q]; let last = t0 + 119 * 60; h.add(mixed(last + 30)); h.add(p); h.flush()
        for full in [true, false] { #expect(h.who(.memory, at: last).map(\.name) == ["乙"] && h.who(.power, at: last).isEmpty && h.who(.cpu, at: last).isEmpty, "\(full)"); h.file?.run("DELETE FROM minute") }
    }
    @Test func 一样样删光_行也没了() {
        let h = History(path: path, readOnly: false); fillAll(h, stride(from: 0, to: 90, by: 1)); for k in Keep.inHistory { h.clear([k]) }
        #expect(h.first == nil && h.firsts.isEmpty && h.rows("minute", 0...Int.max).isEmpty && h.rows("hour", 0...Int.max).isEmpty)
    }
    @Test func 大窗口叫删几样_两边都知道是哪几样() async throws {
        let h = History(path: path, readOnly: false), r = History(path: path, readOnly: true); fillAll(h, stride(from: 0, to: 10, by: 1)); var said: [String] = []
        h.onClear = { said.append("常驻 \($0.count)") }; r.onClear = { said.append("窗口 \($0.count)") }; r.clear([.cpu, .gpu]) { said.append("完成") }
        for _ in 0..<100 where said.count < 3 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(said == ["常驻 2", "窗口 2", "完成"] && r.firsts[.cpu] == nil && r.firsts[.memory] == t0); _ = h
    }
    @Test func 期限改短_当场清掉过期的_各样各清各的() {
        // 每小时记一分钟，记 100 天
        let h = History(path: path, readOnly: false), day = 1440; h.days = [:]; fillAll(h, stride(from: 0, to: 100 * day, by: 60)); let now = t0 + Double(100 * day - 60) * 60
        #expect(h.firsts.values.allSatisfy { $0 == t0 }); h.trim(now: now); #expect(h.firsts[.cpu] == t0)        // 一直留着的不动
        h.days = [.cpu: 30, .gpu: 7]; h.trim(now: now); func from(_ n: Int) -> Date { Keep.edge(n, now: now) }
        #expect(h.firsts[.cpu] == from(30) && h.firsts[.gpu] == from(7) && h.firsts[.memory] == t0 && h.first == t0); #expect(h.read([.memory], History.days(100, now: now))[0].points.allSatisfy { $0 != nil })
        // 全都改成 10 天：再早的整行都删了；改长了回不来
        h.days = Dictionary(uniqueKeysWithValues: Keep.inHistory.map { ($0, 10) }); h.trim(now: now); #expect(h.first == from(10) && h.firsts[.gpu] == from(7) && h.firsts[.apps] == from(10) && h.rows("minute", 0...Int.max).count == h.rows("hour", 0...Int.max).count)
        h.days = [:]; h.trim(now: now); #expect(h.first == from(10))
    }
    /// 平时每小时清一点：关机一个月以后也要追得上，钟拨错了也不会一下清光
    @Test func 平时每样一次最多清四小时_各清各的() {
        let h = History(path: path, readOnly: false), day = 86_400.0; h.days = [.cpu: 7]; var told: [Date] = []; h.onTidy = { told.append($0) }; fillAll(h, stride(from: 0, to: 60 * 40, by: 60)); func first(_ k: Keep) -> Int { Int(h.firsts[k]!.timeIntervalSince(t0) / 3600) }
        #expect(first(.cpu) == 0); for i in 0..<3 { h.add(mixed(t0 + 20 * day + Double(i) * 3600)); h.flush(); #expect(first(.cpu) == 4 * (i + 1) && first(.memory) == 0) }
        #expect(told.count == 11 && told.last == t0 + 20 * day + 7200)
    }
    @Test func 流量从哪天算起() throws {
        let c = Calendar.current, noon = c.date(bySettingHour: 12, minute: 0, second: 0, of: c.date(from: DateComponents(year: 2026, month: 12, day: 23))!)!, h = History(path: path, readOnly: false)
        /// 那一分钟里记到一秒，一秒一兆
        func use(_ t: Date) { var s = snap(t, down: 1e6); s.network.up = 2e5; h.add(s) }
        for back in [40, 20, 2, 1, 0] { for m in 0..<10 { use(noon - Double(back) * 86400 - Double(m) * 60) } }; h.flush()
        func sum(_ x: TrafficSince) -> [Double]? { h.traffic(x, now: noon).map { [($0.down / 1e6).rounded(), ($0.up / 1e5).rounded()] } }
        let month = try #require(h.traffic(.month, now: noon)); #expect(sum(.all) == [50, 100] && sum(.month) == [40, 80] && month.since == c.dateInterval(of: .month, for: noon)!.start)
        #expect(sum(.day) == nil)       // 就是“今天”那一行，不另写
        // 手里还没写盘的也算上，每秒都跟着变
        use(noon + 60); #expect(sum(.month) == [41, 82]); use(noon + 61); #expect(h.traffic(.month, now: noon + 61).map { ($0.down / 1e6).rounded() } == 42)
        // 记着的比起点晚：写头一条的日子。只记了今天的，也不另写
        h.clear([.network]); #expect(sum(.all) == nil); use(noon + 120); h.flush(); #expect(sum(.month) == nil); #expect(h.traffic(.all, now: noon + 86400)?.since == noon + 120)
    }
    /// 删掉、关掉过的那半小时没有流量，不是“也按后来这么快”：平均乘上秒数要等于真的收到的
    @Test func 一小时里只记到几分钟的流量_不多算() {
        let h = History(path: path, readOnly: false); fillAll(h, stride(from: 0, to: 50, by: 1)); h.clear([.network]); for m in 50..<60 { h.add(snap(t0 + Double(m) * 60, down: 6e6)) }; h.flush()
        func down() -> Double { ((h.traffic(.all, now: t0 + 40 * 86400)?.down ?? 0) / 1e6).rounded() }; #expect(down() == 60)
        // 过了三十天，分钟的没了，只剩小时那一行
        h.file?.run("DELETE FROM minute"); h.clear([.gpu]); #expect(down() == 60); let span = h.read([.netDown], History.days(1, now: t0 + 3600))[0]; #expect(((span.average ?? 0) * span.seconds / 1e6).rounded() == 60 && (span.highest ?? 0) > 5.9e6)
    }
    @Test func 一分钟里只记到一半的流量_不多算() {
        let h = History(path: path, readOnly: false); for i in 0..<60 { if i == 50 { h.clear([.network]) }; h.add(mixed(t0 + Double(i))) }; h.flush()
        #expect(((h.traffic(.all, now: t0 + 3 * 86400)?.down ?? 0) / 1e6).rounded() == 10 && (h.today([.netDown], now: t0 + 60).downloaded / 1e6).rounded() == 10)
    }
    /// 电池放光再开机，钟会先停在好几年前，记下几分钟才对准
    @Test func 钟错到几年前时记的_对准以后也会过期() {
        let h = History(path: path, readOnly: false), day = 86_400.0; fillAll(h, stride(from: 0, to: 60 * 40, by: 60)); h.days = [.cpu: 7, .gpu: 7]; h.trim(now: t0 + 9 * day); #expect(h.firsts[.cpu] == nil && h.firsts[.memory] == t0)
        h.add(mixed(t0 - 2000 * day)); h.flush(); #expect(h.firsts[.cpu] == t0 - 2000 * day)
        for i in 0..<4 { h.add(mixed(t0 + 9 * day + Double(i) * 3600)); h.flush() }; #expect(h.firsts[.cpu]! >= Keep.edge(7, now: t0 + 9 * day) && h.firsts[.gpu]! >= Keep.edge(7, now: t0 + 9 * day) && h.firsts[.memory] == t0 - 2000 * day)
    }
    /// 改短 CPU 的时候钟正好是错的，或者别的几样还在慢慢清：只有改短的那样一次清到底
    @Test func 改短一样_别的照旧一次只清四小时() {
        let h = History(path: path, readOnly: false), day = 86_400.0, now = t0 + 400 * day; h.days = [.cpu: 365, .memory: 365]; fillAll(h, stride(from: 0, to: 60 * 40, by: 60)); h.add(mixed(now)); h.flush()
        func first(_ k: Keep) -> Int { Int(h.firsts[k]!.timeIntervalSince(t0) / 3600) }; #expect(first(.cpu) == 4 && first(.memory) == 4)
        h.days[.cpu] = 30; h.trim(now: now); #expect(h.firsts[.cpu] == now && first(.memory) <= 8)
    }
    /// 一直留着的改成默认的一年，写盘又正好赶上整点
    @Test func 改回一年_当场清到底() {
        let h = History(path: path, readOnly: false), day = 86_400.0, now = t0 + 400 * day; h.days = [:]; fillAll(h, stride(from: 0, to: 60 * 40, by: 60)); h.add(mixed(now)); h.flush(); #expect(h.first == t0)
        h.add(mixed(now + 3600)); h.days = Settings().days; h.trim(now: now + 3600); #expect(h.first == now)
    }
    /// 设置丢了、读坏了，一直留着的会变回默认的一年。没人改过，就先不清；后来只改短了 CPU，也只清 CPU
    @Test func 没人改过却变回一年_不清() {
        let h = History(path: path, readOnly: false), day = 86_400.0, now = t0 + 400 * day; h.days = [:]; fillAll(h, stride(from: 0, to: 60 * 40, by: 60)); h.add(mixed(now)); h.flush()
        h.days = Settings().days; for i in 1..<4 { h.add(mixed(now + Double(i) * 3600)); h.flush() }; #expect(h.firsts.count == 9 && h.firsts.values.allSatisfy { $0 == t0 })
        h.days[.cpu] = 30; h.trim([.cpu], now: now + 4 * 3600); #expect(h.firsts[.cpu] == now && h.firsts.filter { $0.value == t0 }.count == 8)
    }
    /// 改的那一下没清成，不能当成没改过
    @Test func 改回一年时没清成_下个小时接着清() {
        let h = History(path: path, readOnly: false), day = 86_400.0, now = t0 + 400 * day; h.days = [:]; fillAll(h, stride(from: 0, to: 60 * 40, by: 60)); h.add(mixed(now)); h.flush(); h.days = Settings().days
        h.file?.script("CREATE TRIGGER stop BEFORE DELETE ON hour BEGIN SELECT RAISE(ABORT, '满了'); END"); h.trim(now: now); #expect(h.first == t0); h.file?.script("DROP TRIGGER stop"); h.add(mixed(now + 3600)); h.flush(); #expect(h.first == now)
    }
    /// 没有电池的电脑，不能每小时都把几年的从头翻一遍去找电池
    @Test func 一直没有的那一样_记着翻到哪了() {
        let h = History(path: path, readOnly: false), day = 86_400.0; h.days = [.battery: 30]; for i in 0..<48 { h.add(snap(t0 + Double(i) * 3600)) }; h.add(snap(t0 + 60 * day)); h.flush()
        var at = 0; h.file?.run("SELECT hour FROM kept WHERE kind='battery'") { at = $0.int(0) }; #expect(at == History.minute(Keep.edge(30, now: t0 + 60 * day)) / 60 && h.first == t0)
    }
    /// 大窗口里改短的时候常驻程序没在跑，或者刚要清就被关了：下次开起来补上，不是一小时四小时地磨
    @Test func 改短时没清成_下次开起来一次清完() {
        let day = 86_400.0, now = t0 + 60 * day; func open() -> History { History(path: path, readOnly: false) }
        do { let h = open(); fillAll(h, stride(from: 0, to: 60 * 24 * 60, by: 60)) }
        do { let h = open(); h.days = [.cpu: 7]; h.add(mixed(now)); h.flush(); #expect(h.firsts[.cpu] == Keep.edge(7, now: now) && h.firsts[.gpu] == t0) }
    }
    @Test func 清不成就都不算数_下次接着清() {
        let h = History(path: path, readOnly: false), now = t0 + 60 * 86_400.0; h.days = [:]; fillAll(h, stride(from: 0, to: 60 * 24 * 60, by: 60)); h.days = [.cpu: 7]
        // 改到第三百行时写不进去
        h.file?.script("CREATE TRIGGER stop BEFORE UPDATE ON hour WHEN NEW.t = \(Int(t0.timeIntervalSince1970) / 3600 + 300) BEGIN SELECT RAISE(ABORT, '满了'); END"); h.trim(now: now); #expect(h.firsts[.cpu] == t0)
        h.file?.script("DROP TRIGGER stop"); h.add(mixed(now)); h.flush(); #expect(h.firsts[.cpu] == Keep.edge(7, now: now) && h.firsts[.gpu] == t0)
    }
    /// 前半小时只开着网络这一类，删了网络，那几分钟整行都没了
    @Test func 这一小时里删空了几分钟_剩下的照样合进小时表() {
        let h = History(path: path, readOnly: false); func only(_ m: Int) -> Snapshot { var s = Snapshot(); s.time = t0 + Double(m) * 60; s.network.down = 1e6; return s }
        for m in 0..<40 { h.add(only(m)) }; h.add(mixed(t0 + 40 * 60)); h.flush(); h.clear([.network]); for m in 41..<45 { h.add(mixed(t0 + Double(m) * 60, 80)) }; h.flush()
        #expect(h.read([.cpu], History.days(1, now: t0 + 3600))[0].highest == 80); #expect(h.rows("hour", 0...Int.max).map(\.secs) == [45])
    }
    /// 坏了的库里删不干净：照“坏了就重建”办，坏的那份里也有要删的，不能留着
    @Test func 库坏着的时候删_不留在坏的那份里() throws {
        let h = History(path: path, readOnly: false); fillAll(h, stride(from: 0, to: 3000, by: 1)); h.merge(); let f = try FileHandle(forUpdating: URL(filePath: path)), size = try f.seekToEnd()
        for at in stride(from: UInt64(8192 * 12), to: size - 8192, by: 8192 * 3) { try f.seek(toOffset: at); try f.write(contentsOf: Data(repeating: 0xA5, count: 4096)) }; try f.close()
        h.clear([.cpu]); #expect(h.firsts[.cpu] == nil && !FileManager.default.fileExists(atPath: path + ".bad")); h.add(mixed(t0 + 3000 * 60)); h.flush(); #expect(h.firsts[.cpu] == t0 + 3000 * 60 && !FileManager.default.fileExists(atPath: path + ".bad"))
    }
    /// 0.0.3 的库里没有记“清到哪了”的那张表
    @Test func 旧版的库接着用_一条不少() {
        do { let h = History(path: path, readOnly: false); fillAll(h, stride(from: 0, to: 60 * 24 * 100, by: 60)); h.file?.script("DROP TABLE cut"); h.merge() }
        let r = History(path: path, readOnly: true); #expect(r.firsts.count == 9 && r.first == t0)
        let h = History(path: path, readOnly: false); #expect(h.rows("hour", 0...Int.max).count == 2400); h.add(mixed(t0 + 100 * 86_400)); h.flush(); #expect(h.rows("hour", 0...Int.max).count == 2401 && h.firsts.values.allSatisfy { $0 == t0 })
        // 改短照样清得动
        h.days[.cpu] = 30; h.trim(now: t0 + 100 * 86_400); #expect(h.firsts[.cpu] == Keep.edge(30, now: t0 + 100 * 86_400) && h.firsts[.gpu] == t0)
    }
    @Test func 流量从头一条算起_那一小时不多算() {
        let h = History(path: path, readOnly: false); for m in 30..<90 { h.add(snap(t0 + Double(m) * 60, down: 1e6)) }; h.flush(); let t = h.traffic(.all, now: t0 + 3 * 86400)
        #expect(t?.since == t0 + 1800 && abs((t?.down ?? 0) - 60e6) < 1e5)
    }

    private func size() -> Int { ["", "-wal"].reduce(0) { $0 + ((try? FileManager.default.attributesOfItem(atPath: path + $1)[.size] as? Int) ?? 0) } }

    // MARK: 读

    @Test func 今天从断了三小时以上之后算起() {
        let h = History(path: path, readOnly: false)
        // 昨天用到 100，歇到 280（整整三小时没记），用到 400，歇了 100 分钟，又用到 600
        for m in 0..<101 { h.add(snap(t0 + Double(m) * 60, temp: 99, down: 9e6)) }; fill(h, 281..<400) { _ in 60 }
        for m in 500..<600 { h.add(snap(t0 + Double(m) * 60, temp: 70, down: 1000)) }
        let d = h.today(now: t0 + 600 * 60)
        #expect(d.start == t0 + 281 * 60); #expect(d.end == t0 + 600 * 60)
        let c = d.curves[.cpuTemperature]!; #expect(c.count == 320); #expect(c[0].value == 60); #expect(c[150].value == nil); #expect(c[219].value == 70); #expect(d.best(.cpuTemperature)?.value == 70)
        #expect(abs(d.downloaded - 100 * 1000) < 600)     // 一分钟只记到一秒，流量就只算那一秒的
        #expect(h.today(now: t0 + 900 * 60).curves[.cpuTemperature]!.allSatisfy { $0.value == nil })
    }
    @Test func 今天最多往前一天() {
        let h = History(path: path, readOnly: false); fill(h, 0..<3000) { Double($0 % 100) }
        let d = h.today([.cpu], now: t0 + 2999 * 60); #expect(d.start == t0 + 1559 * 60); #expect(d.curves[.cpu]!.count == 1441); #expect(d.curves[.cpu]!.last?.value == 99)
    }
    /// 细项“全部传感器”写的今天最高，和“今天的曲线”从同一分钟算起：早一分钟的那次冲高不能算进来
    @Test func 今天最高_和今天的曲线同一个起点() throws {
        let h = History(path: path, readOnly: false); fill(h, 0..<3000) { $0 == 1558 ? 104 : $0 == 2000 ? 90 : 50 }; h.flush(); let now = t0 + 2999 * 60, d = h.today(now: now)
        #expect(d.start == t0 + 1559 * 60 && d.best(.cpuTemperature)?.value == 90)
        let b = h.best([.cpuTemperature, .battery, Metric("没有这一样")], since: d.start, now: now); #expect(b == [.cpuTemperature: 90])
        #expect(h.best([.cpuTemperature], since: d.start - 60, now: now) == [.cpuTemperature: 104])
        // 网速存的时候缩过，读出来要放回去；电池说的是最低
        let g = History(path: path + "-2", readOnly: false); for (m, left) in [80.0, 60, 70].enumerated() { g.add(snap(t0 + Double(m) * 60, down: 40e6 * Double(m + 1), battery: left)) }; g.flush()
        let low = g.best([.netDown, .battery], since: t0, now: t0 + 120); #expect(abs(try #require(low[.netDown]) - 120e6) < 1e5 && low[.battery] == 60)
    }
    /// 流量、断网记录不在库里，大窗口来问时跟着一起写下去，它才读得到新的
    @Test func 大窗口来问_答之前先叫一声() async throws {
        let h = History(path: path, readOnly: false), r = History(path: path, readOnly: true); var said: [String] = []
        h.onAsk = { said.append("存") }; r.refresh { said.append("完成") }
        for _ in 0..<100 where said.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(said == ["存", "完成"]); _ = h
    }
    @Test func 收拢时保住最高点_睡着的断开() {
        let h = History(path: path, readOnly: false)
        fill(h, 0..<1441) { $0 == 777 ? 104 : (300..<700).contains($0) ? nil : 50 }
        let s = h.read([.cpuTemperature, .battery], History.steps(721, each: 2, now: t0 + 1440 * 60))
        #expect(s[0].points.count == 721); #expect(s[0].points[388]?.value == 104); #expect(s[0].points[388]?.time == t0 + 777 * 60); #expect(s[0].points[389]?.value == 50)
        #expect(s[0].points[149] != nil); #expect(s[0].points[150...349].allSatisfy { $0 == nil }); #expect(s[0].points[350] != nil)
        #expect(s[0].highest == 104); #expect(s[0].lowest == 50); #expect(s[0].seconds == 1041); #expect(s[0].hot == 1); #expect(abs(s[0].average! - 50.05) < 0.02)
        #expect(s[1].points.allSatisfy { $0 == nil }); #expect(s[1].average == nil)
    }
    @Test func 每天一格_跟着当地的零点和夏令时() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date { c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))! }
        // 3 月 8 日只有 23 个小时，11 月 1 日有 25 个
        let spring = History.days(3, now: at(2026, 3, 9, 10), calendar: c); #expect(spring == [at(2026, 3, 7), at(2026, 3, 8), at(2026, 3, 9), at(2026, 3, 9, 10, 1)]); #expect(spring[2].timeIntervalSince(spring[1]) == 23 * 3600)
        let fall = History.days(2, now: at(2026, 11, 2, 10), calendar: c); #expect(fall[1].timeIntervalSince(at(2026, 11, 1)) == 25 * 3600)
        #expect(History.days(2, each: 7, now: at(2026, 12, 22, 17), calendar: c) == [at(2026, 12, 9), at(2026, 12, 16), at(2026, 12, 22, 17, 1)])

        let h = History(path: path, readOnly: false)
        for (t, v) in [(at(2026, 3, 7, 23, 50), 70.0), (at(2026, 3, 8, 0, 5), 80), (at(2026, 3, 8, 23, 59), 90), (at(2026, 3, 9, 0, 0), 60)] { h.add(snap(t, temp: v)) }; h.flush()
        #expect(h.read([.cpuTemperature], spring)[0].points.map { $0?.value } == [70, 90, 60])
        // 换到差半小时的时区看：每次发热归到当地的那一天
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!; let india = h.read([.cpuTemperature], History.days(3, now: at(2026, 3, 9, 23), calendar: c))[0].points
        #expect(india.map { $0?.value } == [nil, 80, 90])
        // 当地的零点在库里那一小时的正中间：前一半凉，后一半热，热的那下算第二天的
        h.add(snap(at(2026, 3, 9, 23, 40), temp: 70)); h.add(snap(at(2026, 3, 10, 0, 15), temp: 100)); h.flush()
        let next = h.read([.cpuTemperature], History.days(3, now: at(2026, 3, 10, 9), calendar: c))[0].points; #expect(next.map { $0?.value } == [80, 90, 100]); #expect(next[2]?.time == at(2026, 3, 10, 0, 15))
    }

    // MARK: 最高的几次

    private func times(_ h: History, _ m: Metric, _ n: Int) -> [Int] { h.peaks(m, History.steps(n, each: 1, now: t0 + Double(n - 1) * 60)).map { Int($0.time.timeIntervalSince(t0) / 60) } }
    @Test func 一直没降下来的算同一波() {
        let h = History(path: path, readOnly: false)
        // 连着热 6 个小时，中间高高低低；晚些时候又热了一阵，没前面高
        fill(h, 0..<1400) { (100..<460).contains($0) ? 95 + Double($0 % 7) : $0 == 1000 ? 90 : 45 + Double($0 % 3) }
        let t = times(h, .cpuTemperature, 1400); #expect(t.count == 3); #expect((100..<460).contains(t[0])); #expect(t[1] == 1000); #expect(!(10..<550).contains(t[2]))
    }
    @Test func 下坡路不算新的一波() {
        let h = History(path: path, readOnly: false)
        fill(h, 0..<900) { $0 < 200 ? 40 : $0 < 210 ? 100 : max(40, 99 - Double($0 - 210) * 0.15 + Double($0 % 2)) }
        let p = h.peaks(.cpuTemperature, History.steps(900, each: 1, now: t0 + 899 * 60)); #expect(p[0].value == 100); #expect(p.dropFirst().allSatisfy { $0.value < 60 })
    }
    @Test func 合上盖子就断成两波_离得太近的只算一次() {
        let h = History(path: path, readOnly: false)
        // 每两分钟起落一次。340 比 460 高，可是离 330 只有十分钟
        fill(h, 0..<600) { (200..<320).contains($0) ? nil : [190: 99, 330: 99, 340: 98, 460: 97][$0] ?? 90 - Double($0 % 2) * 40 }
        #expect(times(h, .cpuTemperature, 600) == [330, 190, 460])
        // 一直热着，中间合上过两个小时：醒来以后算新的一次。两张表都是
        let k = History(path: path + "2", readOnly: false); fill(k, 0..<600) { (200..<320).contains($0) ? nil : (100..<400).contains($0) ? [190: 99, 390: 98][$0] ?? 96 : 45 }
        for each in [1, 60] { let p = k.peaks(.cpuTemperature, stride(from: 0, through: 600, by: each).map { t0 + Double($0) * 60 }); #expect(p.prefix(2).map(\.time) == [t0 + 190 * 60, t0 + 390 * 60]) }
    }
    @Test func 电池看最低_满电的不算() {
        let h = History(path: path, readOnly: false)
        for m in 0..<1200 { let v = (100..<200).contains(m) ? 100 - Double(m - 99) * 0.4 : (300..<350).contains(m) ? 100 - Double(m - 299) * 0.6 : (700..<800).contains(m) ? 100 - Double(m - 699) * 0.2 : m > 1150 ? 96 : 100; h.add(snap(t0 + Double(m) * 60, battery: v)) }; h.flush()
        let p = h.peaks(.battery, History.steps(1200, each: 1, now: t0 + 1199 * 60)); #expect(p.map { Int($0.value) } == [60, 80])       // 349 分低到过 70，离 199 分那次不到六小时
        // 小时表里记的也是最低的那一刻
        let hours = h.peaks(.battery, stride(from: 0, through: 1200, by: 60).map { t0 + Double($0) * 60 }); #expect(hours.map(\.time) == [t0 + 199 * 60, t0 + 799 * 60]); #expect(hours.map(\.value) == p.map(\.value))
        let q = h.peaks(.battery, History.steps(100, each: 1, now: t0 + 99 * 60)); #expect(q.count == 1); #expect(q[0].value == 100)
    }
    /// 磁盘剩余也是越低越要紧，可它没有“满电”那条线，剩多少都算
    @Test func 磁盘剩余也看最低_小时表记的也是那一刻() {
        let h = History(path: path, readOnly: false)
        for m in 0..<600 { var s = snap(t0 + Double(m) * 60); s.disk.volumes = [.init(name: "盘", path: "/", total: 1e12, free: (m == 130 ? 20e9 : 300e9) - Double(m) * 1e7)]; h.add(s) }; h.flush()
        for each in [1, 60] {
            let e = stride(from: 0, through: 600, by: each).map { t0 + Double($0) * 60 }, p = h.peaks(.diskFree, e), line = h.read([.diskFree], e)[0]
            #expect(p.map(\.time) == [t0 + 130 * 60, t0 + 599 * 60] && abs(p[0].value - 18.7e9) < 0.1e9, "\(each) 分钟一格"); #expect(line.points[130 / each]?.time == t0 + 130 * 60 && line.points[130 / each]!.value == p[0].value)
        }
    }
    /// 神经引擎、风扇、交换区大多时候是 0。不够三次就少列，不拿停着的时候凑数；盘真满了的 0 要算
    @Test func 停着的时候不算一次() {
        let h = History(path: path, readOnly: false)
        for m in 0..<600 { var s = snap(t0 + Double(m) * 60); s.ane.use = (100..<130).contains(m) ? 80 : (400..<410).contains(m) ? 30 : 0; s.memory.swap = 0; s.disk.volumes = [.init(name: "盘", path: "/", total: 1e12, free: m == 300 ? 0 : 5e9)]; h.add(s) }; h.flush()
        for each in [1, 60] {
            let e = stride(from: 0, through: 600, by: each).map { t0 + Double($0) * 60 }; #expect(h.peaks(.ane, e).map { Int($0.value.rounded()) } == [80, 30], "\(each) 分钟一格")
            let none = h.peaks(.swap, e); #expect(none.count == 1 && none[0].value == 0, "一直是 0，也要有个样子"); #expect(h.peaks(.diskFree, e).first?.time == t0 + 300 * 60)
        }
    }
    @Test func 小时表和分钟表挑出来的一样() {
        let h = History(path: path, readOnly: false)
        fill(h, 0..<10_000) { m in let d = m % 1440; return d < 480 ? nil : (600..<640).contains(d) ? 80 + Double(m / 1440) * 2 : (900..<930).contains(d) ? 70 + Double(m / 1440) : 48 + Double(m % 5) }
        let now = t0 + 9_999 * 60, a = h.peaks(.cpuTemperature, History.steps(417, each: 24, now: now)), b = h.peaks(.cpuTemperature, stride(from: 0, through: 10_000, by: 120).map { t0 + Double($0) * 60 })
        #expect(a.count == 3); #expect(a.map(\.time) == b.map(\.time)); #expect(a.map(\.value) == b.map(\.value))
    }

    // MARK: 出事的时候

    /// 大窗口是另一个进程。拿系统带的 sqlite3 当它：打开库读过一遍，就一直开着，不知道文件换过
    private func window() throws -> Process {
        let p = Process(), i = Pipe(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3"); p.arguments = ["-readonly", path]; p.standardInput = i; p.standardOutput = o
        try p.run(); try i.fileHandleForWriting.write(contentsOf: Data("SELECT count(*) FROM minute;\n.print 好了\n".utf8)); _ = o.fileHandleForReading.availableData; return p
    }

    @Test func 库坏了就挪开重建() throws {
        let o = History(path: path, readOnly: false); for m in 0..<600 { o.add(snap(t0 + Double(m) * 60)) }; o.flush(); o.merge(); let good = try Data(contentsOf: URL(fileURLWithPath: path))
        for (i, spoil) in [{ (d: inout Data) in d = Data("这不是数据库".utf8) }, { $0 = Data() }, { $0.replaceSubrange(0..<200, with: Data(repeating: 7, count: 200)) }, { $0.replaceSubrange(8192..<$0.count, with: Data(repeating: 0xFF, count: $0.count - 8192)) }].enumerated() {
            let p = path + "\(i)"; var d = good; spoil(&d); try d.write(to: URL(fileURLWithPath: p))
            let r = History(path: p, readOnly: true); _ = r.first; _ = r.read([.cpu], History.steps(61, each: 1, now: t0)); _ = r.who(.cpu, at: t0)       // 只读的那边不能崩
            let h = History(path: p, readOnly: false); for m in 600..<700 { h.add(snap(t0 + Double(m) * 60)) }; h.flush()
            #expect(h.rows("minute", 0...Int.max).last?.t == History.minute(t0) + 699, "第 \(i) 种"); #expect(h.read([.cpu], History.steps(10, each: 1, now: t0 + 699 * 60))[0].seconds == 10, "第 \(i) 种")
            if i != 1 { #expect(FileManager.default.fileExists(atPath: p + ".bad"), "第 \(i) 种") }
        }
    }
    @Test func 大窗口读到坏页_叫常驻程序修() async throws {
        do { let h = History(path: path, readOnly: false); fill(h, 0..<2000) { _ in 50 }; h.merge() }
        let url = URL(fileURLWithPath: path); var d = try Data(contentsOf: url)
        // 只弄坏中间的几页，新的几页是好的
        d.replaceSubrange(d.count / 3..<d.count / 2, with: Data(repeating: 0xFF, count: d.count / 2 - d.count / 3)); try d.write(to: url)
        let h = History(path: path, readOnly: false), r = History(path: path, readOnly: true); h.add(snap(t0 + 2000 * 60))
        _ = r.read([.cpu], History.steps(2001, each: 1, now: t0 + 2000 * 60)); #expect(r.file?.isBroken == true); #expect(h.file?.isBroken == false)
        r.refresh(); for _ in 0..<100 where r.version == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(FileManager.default.fileExists(atPath: path + ".bad")); #expect(r.file?.isBroken == false); #expect(r.first == t0 + 2000 * 60)
    }
    @Test func 断电以后写过的都在() throws {
        let h = History(path: path, readOnly: false); for m in 0..<50 { h.add(snap(t0 + Double(m) * 60)) }; h.flush()
        // 软件还开着就把文件拷走，等于正写着突然没电；第二份再把日志尾巴截掉一段，等于最后一次没写完
        for (i, cut) in [0, 3000].enumerated() {
            let p = path + "-copy\(i)"; for tail in ["", "-wal"] { var d = try Data(contentsOf: URL(fileURLWithPath: path + tail)); if !tail.isEmpty { d.removeLast(cut) }; try d.write(to: URL(fileURLWithPath: p + tail)) }
            let n = History(path: p, readOnly: false).rows("minute", 0...Int.max).count; #expect(i == 0 ? n == 50 : (45..<50).contains(n))
        }
    }
    @Test func 边写边读不冲突() async {
        let h = History(path: path, readOnly: false); fill(h, 0..<2000) { _ in 50 }
        let p = path, start = t0
        // 另一个线程上一直在读，和大窗口程序一样是只读的连接
        let reading = Task.detached { () -> (Int, Int) in
            let f = HistoryFile(p, .read)!; var rounds = 0, bad = 0, most = 0
            for _ in 0..<300 { var n = 0; if !f.run("SELECT t, hi FROM minute ORDER BY t", [], { _ in n += 1 }) { bad += 1 }; if n < most { bad += 1 }; most = n; rounds += 1 }
            return (rounds, bad)
        }
        for m in 2000..<2600 { h.add(snap(start + Double(m) * 60)); h.flush(); if m % 20 == 0 { await Task.yield() } }
        let (rounds, bad) = await reading.value; #expect(rounds == 300); #expect(bad == 0); #expect(h.rows("minute", 0...Int.max).count == 2600)
    }
    @Test func 常驻程序退了也读得到() throws {
        do { let h = History(path: path, readOnly: false); fill(h, 0..<10) { _ in 50 } }
        func seconds(_ p: String) -> Double { History(path: p, readOnly: true).read([.cpu], History.steps(10, each: 1, now: t0 + 540))[0].seconds }
        #expect(seconds(path) == 10)
        // 只有库这一个文件、旁边没有日志那两个（从备份里拿回来的），也读得到
        History(path: path, readOnly: false).merge(); try FileManager.default.copyItem(atPath: path, toPath: path + "2"); #expect(seconds(path + "2") == 10)
        // 大窗口那边的连接改不了数据
        let r = HistoryFile(path, .read)!; #expect(!r.script("DELETE FROM minute")); #expect(!r.isBroken)
    }
    @Test func 库中途换过一份_等着写的不会错位() {
        do { let o = History(path: path + "2", readOnly: false); o.add(snap(t0, sensors: ["Tz": 77])); o.flush() }
        let h = History(path: path, readOnly: false); h.add(snap(t0 + 60, sensors: ["Ta": 40, "Tz": 41]))
        for tail in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + tail); try? FileManager.default.copyItem(atPath: path + "2" + tail, toPath: path + tail) }
        h.connect(); h.flush(); let s = h.read([Metric("Ta"), Metric("Tz")], History.steps(2, each: 1, now: t0 + 60)); #expect(s[0].points.map { $0?.value } == [nil, 40]); #expect(s[1].points.map { $0?.value } == [77, 41])
    }
    /// 删掉的几样：只删库，连日志一起删，整个文件夹都删
    @Test(arguments: [[""], ["", "-wal", "-shm"], ["/"]]) func 库被删了接着记(_ gone: [String]) throws {
        let h = History(path: path, readOnly: false); fill(h, 0..<8) { _ in 50 }; h.merge(); fill(h, 8..<10) { _ in 50 }; #expect(h.today(now: t0 + 540).curves[.cpu]!.count == 10); let open = History(path: path, readOnly: true); #expect(open.first == t0); let w = try window(); defer { w.terminate() }
        for tail in gone { try? FileManager.default.removeItem(atPath: tail == "/" ? folder.path : path + tail) }
        // 开着的连接还写得进那个没了名字的旧文件，不报错；要认出来，另建一个
        fill(h, 10..<20) { _ in 60 }; let r = History(path: path, readOnly: true)
        #expect(r.first == t0 + 600); #expect(open.first == t0 + 600, "一直开着的大窗口也换到新的上"); #expect(r.read([.cpu], History.steps(20, each: 1, now: t0 + 19 * 60))[0].seconds == 10); #expect(h.today(now: t0 + 19 * 60).start == t0 + 600)
    }
    /// 不认出来的话，后面写的都照样“成功”，过后全丢。只有最后两分钟还没并回库里，-wal 被删就救不回来了
    @Test(arguments: [["-shm"], ["-wal"], ["-wal", "-shm"]]) func 旁边的日志被当成临时文件删了_接着记(_ gone: [String]) throws {
        let h = History(path: path, readOnly: false); fill(h, 0..<8) { _ in 50 }; h.merge(); fill(h, 8..<10) { _ in 50 }; let w = try window(); defer { w.terminate() }
        for tail in gone { try FileManager.default.removeItem(atPath: path + tail) }
        for m in 10..<700 { fill(h, m..<m + 1) { _ in 60 } }
        for r in [h, History(path: path, readOnly: true)] { #expect(r.read([.cpu], History.steps(700, each: 1, now: t0 + 699 * 60))[0].seconds == (gone.contains("-wal") ? 698 : 700)) }
    }
    /// 只换了库、旁边还是原来的日志，大窗口又一直开着的时候最险：旧日志要是当成新库的，新库就坏了
    @Test(arguments: [[""], ["", "-wal", "-shm"]]) func 库被换成备份里的那份_接着往里记(_ moved: [String]) throws {
        do { let o = History(path: path + "2", readOnly: false); fill(o, 0..<5) { _ in 70 }; o.merge() }
        let h = History(path: path, readOnly: false), open = History(path: path, readOnly: true); fill(h, 5..<8) { _ in 50 }; h.merge(); fill(h, 8..<10) { _ in 50 }; #expect(open.first == t0 + 300); let w = try window(); defer { w.terminate() }
        for tail in moved { try FileManager.default.moveItem(atPath: path + tail, toPath: path + ".old" + tail) }; try FileManager.default.copyItem(atPath: path + "2", toPath: path)
        fill(h, 10..<12) { _ in 60 }
        for r in [open, h, History(path: path, readOnly: true)] { #expect(r.read([.cpuTemperature], History.steps(12, each: 1, now: t0 + 11 * 60))[0].points.map { $0?.value } == [70, 70, 70, 70, 70, nil, nil, nil, nil, nil, 60, 60]) }
        #expect(!FileManager.default.fileExists(atPath: path + ".bad")); h.file!.run("PRAGMA integrity_check") { #expect($0.text(0) == "ok") }
    }
    @Test func 大窗口开了又关_库一个字节也没动() throws {
        let h = History(path: path, readOnly: false), q = path + "2"; fill(h, 0..<10) { _ in 50 }; h.merge(); fill(h, 10..<20) { _ in 50 }
        for tail in ["", "-wal"] { try FileManager.default.copyItem(atPath: path + tail, toPath: q + tail) }        // 日志里有十分钟还没并回库里
        let was = try Data(contentsOf: URL(filePath: q)); do { var n = 0; HistoryFile(q, .read)!.run("SELECT count(*) FROM minute") { n = $0.int(0) }; #expect(n == 20) }
        #expect(try Data(contentsOf: URL(filePath: q)) == was)
    }
    @Test func 磁盘满了先留着_腾出地方再补上() {
        let h = History(path: path, readOnly: false); fill(h, 0..<10) { _ in 50 }
        h.file?.script("PRAGMA max_page_count=1")       // 不许文件再变大，SQLite 报的错和磁盘满了一样
        for m in 10..<400 { h.add(snap(t0 + Double(m) * 60, temp: 60, sensors: ["Tnew": 40])) }
        #expect(h.rows("minute", 0...Int.max).count < 40); #expect(h.read([.cpuTemperature], History.steps(400, each: 1, now: t0 + 399 * 60))[0].points[0]?.value == 50, "写不进的时候，以前的还要读得到")
        h.file?.script("PRAGMA max_page_count=4294967294"); h.add(snap(t0 + 400 * 60)); h.flush(); let got = h.rows("minute", 0...Int.max).map { $0.t - History.minute(t0) }
        // 最多留两小时，再早的丢掉
        #expect(got.last == 400); #expect(Array(got.suffix(120)) == Array(281...400)); #expect(got.filter { (100...250).contains($0) }.isEmpty)
        #expect(h.read([Metric("Tnew")], History.steps(2, each: 1, now: t0 + 399 * 60))[0].points.map { $0?.value } == [40, 40])
    }
    @Test func 建库的时候磁盘就是满的_后来腾出地方就建好() throws {
        // 库的位置上先占一个打不开的文件夹，等于建不成；挪开以后不用重启就该好
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let h = History(path: path, readOnly: false); fill(h, 0..<6) { _ in 50 }; #expect(h.first == nil)
        try FileManager.default.removeItem(atPath: path); fill(h, 6..<8) { _ in 50 }; #expect(h.rows("minute", 0...Int.max).count == 8)
        // 文件建出来了，表没建成
        let q = path + "3"; FileManager.default.createFile(atPath: q, contents: nil); let k = History(path: q, readOnly: false); k.file?.script("DROP TABLE minute; DROP TABLE hour; DROP TABLE app; DROP TABLE metric")
        for m in 0..<3 { fill(k, m..<m + 1) { _ in 50 } }; #expect(k.rows("minute", 0...Int.max).count == 3)
    }
    /// 没有缓存，一写就碰到坏页，手里的几分钟写进新库，一分不丢。有缓存时写照样“成功”，等面板来读“今天”才碰到，下次写盘换库，丢的就是中间那几分钟
    @Test(arguments: [true, false]) func 开着的时候坏了_挪开接着记(_ hasCache: Bool) throws {
        let h = History(path: path, readOnly: false); fill(h, 0..<3000) { _ in 50 }; if !hasCache { #expect(HistoryFile(path, .write)!.script("CREATE TABLE x(y)")) }; h.merge(); let w = try window(); defer { w.terminate() }
        let f = try FileHandle(forWritingTo: URL(fileURLWithPath: path)); let n = try f.seekToEnd(); try f.seek(toOffset: 0); try f.write(contentsOf: Data(repeating: 0xAB, count: Int(n))); try f.close()
        fill(h, 3000..<3003) { _ in 60 }; fill(h, 3003..<3005) { _ in 60 }        // 日志里留两分钟没并的
        _ = h.today(now: t0 + 3004 * 60); fill(h, 3005..<3020) { _ in 60 }; #expect(h.file?.isBroken == false); #expect(FileManager.default.fileExists(atPath: path + ".bad"))
        #expect(History(path: path, readOnly: true).rows("minute", 0...Int.max).map { $0.t - History.minute(t0) } == Array((hasCache ? 3005 : 3000)..<3020))
    }

    // MARK: 时间乱了

    @Test func 时间往回拨_不丢也不错位() {
        let h = History(path: path, readOnly: false); fill(h, 0..<120) { _ in 50 }
        // 拨回 40 分钟，又走了 20 分钟，这段记了两遍：合进原来那几行
        for m in 80..<100 { for i in 0..<60 { h.add(snap(t0 + Double(m * 60 + i), temp: 80)) } }; h.flush()
        let r = h.rows("minute", 0...Int.max), c = h.columns[.cpuTemperature]!, m0 = History.minute(t0)
        #expect(r.map { $0.t - m0 } == Array(0..<120)); #expect(r[90].lo[c] == 50); #expect(r[90].hi[c] == 80); #expect(r[90].secs == 61); #expect(r[100].hi[c] == 50)
        // 还没写盘就拨回去的，也一样
        h.add(snap(t0 + 200 * 60, temp: 70)); h.add(snap(t0 + 199 * 60, temp: 71)); h.add(snap(t0 + 200 * 60, temp: 72)); h.flush()
        let p = h.read([.cpuTemperature], History.steps(3, each: 1, now: t0 + 200 * 60))[0].points; #expect(p.map { $0?.value } == [nil, 71, 72])
        #expect(h.rows("hour", 0...Int.max).reduce(0) { $0 + $1.secs } == 1323)      // 小时表里一秒不多一秒不少：120 + 20 × 60 + 3
    }
    @Test func 时间拨到以后又拨回来_不当成现在的() {
        let h = History(path: path, readOnly: false), day = 86_400.0; for m in 0..<300 { h.add(snap(t0 + Double(m) * 60)); h.add(procs(t0, [("甲", 9)])) }; h.flush()
        for i in 0..<10 { h.add(snap(t0 + 700 * day + Double(i) * 60, temp: 99)) }; h.flush()      // 拨到两年后，记了 10 分钟
        fill(h, 300..<400) { _ in 60 }; let now = t0 + 399 * 60
        // 那 10 分钟里最多清掉了 4 小时的，今天的还在；两年后的那几分钟不算今天，也不算这 30 天
        #expect(h.today(now: now).start == t0 + 240 * 60); #expect(h.today(now: now).best(.cpuTemperature)?.value == 60); #expect(h.read([.cpuTemperature], History.days(30, now: now))[0].highest == 60)
        #expect(h.rows("hour", 0...Int.max).count == 7 - 4 + 1); #expect(h.who(.cpu, at: t0 + 299 * 60).map(\.name) == ["甲"])
    }
    /// 开机时钟还没对准，先按很早以前的日子记了几分钟，对准以后才是真的
    @Test func 时间一开始是很早以前_一小时内清掉() {
        let h = History(path: path, readOnly: false); for i in 0..<10 { h.add(snap(Date(timeIntervalSince1970: 978_307_200 + Double(i) * 60))) }; h.flush()
        fill(h, 0..<70) { _ in 50 }; #expect(h.first == t0); #expect(h.today(now: t0 + 69 * 60).start == t0)
    }
    @Test func 夏令时拨回的那天_两个一点半各记各的() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let first = c.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 1, minute: 30))!, second = first + 3600; #expect(c.component(.hour, from: second) == 1)
        let h = History(path: path, readOnly: false); for (t, v) in [(first, 60.0), (second, 90)] { h.add(snap(t, temp: v)) }; h.flush()
        #expect(h.rows("minute", 0...Int.max).count == 2); #expect(h.read([.cpuTemperature], History.days(2, now: second + 86_400, calendar: c))[0].points.map { $0?.value } == [90, nil])
        // 24 小时照样是 24 个小时，中间不缺也不重
        let e = History.steps(721, each: 2, now: second + 6 * 3600); #expect(zip(e, e.dropFirst()).dropLast().allSatisfy { $1.timeIntervalSince($0) == 120 })
    }
    @Test func 飞到别的时区_记录不动_按当地的日子重新分() {
        // 东京 12 月 22 日晚上 11 点半热过一次，飞到洛杉矶，那一刻是 22 日早上 6 点半
        var tokyo = Calendar(identifier: .gregorian), la = tokyo; tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!; la.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let hot = tokyo.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 23, minute: 30))!, now = hot + 5 * 3600
        let h = History(path: path, readOnly: false); h.add(snap(hot - 3600, temp: 50)); h.add(snap(hot, temp: 95)); h.add(snap(now, temp: 55)); h.flush()
        #expect(h.read([.cpuTemperature], History.days(2, now: now, calendar: tokyo))[0].points.map { $0?.value } == [95, 55]); #expect(h.read([.cpuTemperature], History.days(2, now: now, calendar: la))[0].points.map { $0?.value } == [nil, 95])
        #expect(h.peaks(.cpuTemperature, History.days(2, now: now, calendar: la))[0].time == hot)
    }
    /// 换主时区只是换一种分法。每一份都落进当地的那一天，23 小时、25 小时的一天也一样；加起来、最高的，一分不差
    @Test func 换主时区_总量和最高不变_一天一根照新的零点分() throws {
        func cal(_ z: String) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: z)!; return c }
        let la = cal("America/Los_Angeles")
        for (month, first, hours) in [(3, 5, 23.0), (10, 29, 25)] {
            let from = la.date(from: DateComponents(year: 2026, month: month, day: first))!, h = History(path: folder.appending(path: "\(month)").path, readOnly: false); h.days = [:]; var all: [(t: Date, temp: Double, down: Double)] = []
            for i in 0..<9 * 24 * 4 { let t = from + Double(i) * 900, k = Double(i * 37 % 101); all.append((t, 40 + k / 2, k * 1e5)); h.add(snap(t, temp: 40 + k / 2, down: k * 1e5)) }; h.flush()
            let now = all.last!.t, whole = all.reduce(0) { $0 + $1.down }
            for z in ["America/Los_Angeles", "Asia/Shanghai", "Pacific/Kiritimati", "Pacific/Pago_Pago", "Europe/London"] {
                let c = cal(z), edges = History.days(12, now: now, calendar: c), r = h.read([.cpuTemperature, .netDown], edges); #expect(r[0].highest == all.map(\.temp).max() && r[0].lowest == all.map(\.temp).min() && r[0].seconds == Double(all.count), "\(z)")
                #expect(abs(r[1].average! * r[1].seconds / whole - 1) < 1e-3 && abs(h.traffic(.all, now: now + 5 * 86_400, calendar: c)!.down / whole - 1) < 1e-3, "\(z)")
                for (i, a) in edges.dropLast().enumerated() {
                    let day = all.filter { c.isDate($0.t, inSameDayAs: a) }, p = r[0].points[i]; #expect(p?.value == day.map(\.temp).max() && p.map { c.isDate($0.time, inSameDayAs: a) } ?? day.isEmpty, "\(z) \(a)")
                    if !day.isEmpty { #expect(abs(r[1].points[i]!.average * Double(day.count) / day.reduce(0) { $0 + $1.down } - 1) < 1e-3, "\(z) \(a)") }
                }
                let start = try #require(h.traffic(.month, now: now + 5 * 86_400, calendar: c)).since; #expect(start == c.dateInterval(of: .month, for: now + 5 * 86_400)!.start || start == from, "本月从当地的 1 号算起")
            }
            let days = History.days(9, now: now, calendar: la); #expect(zip(days, days.dropFirst()).dropLast().map { $1.timeIntervalSince($0) / 3600 }.filter { $0 != 24 } == [hours])
        }
    }
    /// 清过期不看主时区。清完再换过去，那边说“只留 7 天”的头一天也是整的
    @Test func 清完再换主时区_头一天不缺() {
        let h = History(path: path, readOnly: false); h.days = [:]; fillAll(h, stride(from: 0, to: 60 * 24 * 20, by: 60)); let now = t0 + 20 * 86_400 - 3600; h.days = [.cpu: 7]; h.trim(now: now)
        for z in ["Pacific/Kiritimati", "Asia/Shanghai", "Europe/London", "America/Los_Angeles", "Pacific/Pago_Pago"] { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: z)!; #expect(h.firsts[.cpu]! <= Keep.start(7, now: now, calendar: c), "\(z)") }
        #expect(h.firsts[.cpu]! > now - 7.2 * 86_400)
    }
    @Test func 没有库时读出来是空的() {
        let r = History(path: path, readOnly: true); #expect(r.first == nil); #expect(r.who(.cpu, at: t0).isEmpty); #expect(r.peaks(.cpu, History.steps(61, each: 1, now: t0)).isEmpty)
        #expect(r.read([.cpu], History.steps(61, each: 1, now: t0))[0].points.count == 61); #expect(r.today(now: t0).start == t0)
        let h = History(path: path, readOnly: false); fill(h, 0..<10) { _ in 50 }; #expect(r.first == t0)        // 常驻程序后来才建的，不用重开窗口也读得到
    }
    @Test func 窗口先开着_后来多出来的读数也认得() {
        let h = History(path: path, readOnly: false), r = History(path: path, readOnly: true); #expect(r.read([.cpuTemperature], History.steps(3, each: 1, now: t0))[0].highest == nil)
        fill(h, 0..<3) { _ in 50 }; #expect(r.read([.cpuTemperature], History.steps(3, each: 1, now: t0 + 120))[0].highest == 50 && r.today(now: t0 + 120).best(.cpuTemperature)?.value == 50)
        h.add(snap(t0 + 180, sensors: ["Tnew": 40])); h.flush(); #expect(r.read([Metric("Tnew")], History.steps(3, each: 1, now: t0 + 180))[0].highest == 40)
    }
    @Test func 大窗口叫一声_常驻程序就写下去() async throws {
        let h = History(path: path, readOnly: false), r = History(path: path, readOnly: true); h.add(snap(t0)); #expect(r.first == nil)
        r.refresh(); for _ in 0..<100 where r.version == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(r.version == 1); #expect(r.first == t0)
        r.clear(); for _ in 0..<100 where r.version == 1 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(r.version == 2); #expect(r.first == nil); #expect(h.first == nil)
    }

    // MARK: 一年有多大、多快

    /// 平时不跑，要重新量时：HISTORY_YEAR=1，用发布版编译（见 docs/03 的“历史库”）
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HISTORY_YEAR"] != nil)) func 量一年() {
        func ms(_ f: () -> Void) -> Double { let c = ContinuousClock(); let d = c.measure(f); return Double(d.components.attoseconds) / 1e15 + Double(d.components.seconds) * 1e3 }
        func say(_ s: String) { print("量一年：" + s) }
        var seed = SystemRandomNumberGenerator(); func r(_ a: Double, _ b: Double) -> Double { .random(in: a...b, using: &seed) }
        func full(_ t: Date) -> Snapshot {
            var s = snap(t, temp: r(40, 104), cpu: r(0, 100), down: r(0, 2e7), battery: r(20, 100), sensors: Dictionary(uniqueKeysWithValues: (10..<42).map { ("Ts\($0)", r(30, 90)) }))
            s.cpu.cores = (0..<12).map { _ in .init(kind: .performance, use: r(0, 100)) }; s.fans = [Fan(name: "左", rpm: r(0, 5000), max: 5349), Fan(name: "右", rpm: r(0, 5000), max: 5349)]
            s.gpu.use = r(0, 100); s.memory.use = r(40, 90); s.power.system = r(5, 90); s.gpu.temperature = r(30, 80); s.memory.swap = r(0, 1e10); s.network.up = r(0, 1e6); s.network.ping = r(5, 60); return s
        }
        var many = Procs(); many.all = (0..<500).map { i in var p = Proc(id: Int32(i + 1), name: "进程\(i)"); p.cpu = r(0, 9); p.watts = r(0, 9); p.gpu = r(0, 9); p.memory = r(1e6, 4e9); p.net = r(0, 1e5); p.read = r(0, 1e6); p.write = r(0, 1e6); return p }

        let h = History(path: path, readOnly: false), minutes = 365 * 1440, last = t0 + Double(minutes - 1) * 60
        let second = (0..<3000).map { full(t0 + Double($0) / 60) }; say(String(format: "每秒记一次 %.3f 毫秒，每读一遍 500 个进程记一次 %.3f 毫秒", ms { second.forEach { h.add($0) } } / 3000, ms { for _ in 0..<200 { h.add(many) } } / 200))
        // 前 11 个月每小时只记一分钟：小时表的行数和大小都一样，快十倍。最后 31 天逐分钟记满，末一天每小时要清掉 60 行旧的
        var writes: [Double] = [], few = many; few.all = Array(many.all.prefix(40)); let full30 = minutes - (History.minuteDays + 1) * 1440
        for m in 0..<minutes where m >= full30 || m % 60 == 0 {
            let s = full(t0 + Double(m) * 60); if m % 7 == 0 { few.all.shuffle() }
            let d = ms { h.add(s); h.add(few) }; if m >= full30 { writes.append(d) }
        }
        h.flush(); writes = Array(writes.sorted().suffix(writes.count / 5))       // 五分钟里只有一次真的写盘，就是最慢的那次
        say(String(format: "写一次（五分钟的）中位 %.2f 毫秒，99%% 在 %.2f 以内，最慢 %.1f", writes[writes.count / 2], writes[writes.count * 99 / 100], writes.last!))
        say(String(format: "把日志并回去 %.1f 毫秒", ms { h.merge() }))
        say(String(format: "分钟 %d 行，小时 %d 行，文件 %.1f MB", h.rows("minute", 0...Int.max).count, h.rows("hour", 0...Int.max).count, Double(size()) / 1e6))
        let all = History.watched.prefix(8).map(\.metric), week = History.steps(421, each: 24, now: last), year = History.days(52, each: 7, now: last)
        for (name, e) in [("1 小时", History.steps(61, each: 1, now: last)), ("24 小时", History.steps(721, each: 2, now: last)), ("7 天", week), ("30 天", History.days(30, now: last)), ("1 年", year)] {
            say(String(format: "%@：八项一起读 %.1f 毫秒，最高的三次 %.1f 毫秒", name, ms { _ = h.read(all, e) }, ms { _ = h.peaks(.cpuTemperature, e) }))
        }
        say(String(format: "今天 %.1f 毫秒，是谁占的 %.2f 毫秒，头一次打开再读 24 小时 %.1f 毫秒", ms { _ = h.today(now: last) }, ms { _ = h.who(.cpu, at: last) }, ms { _ = History(path: path, readOnly: true).read(all, History.steps(721, each: 2, now: last)) }))
        say(String(format: "整库查一遍 %.1f 毫秒，清空 %.1f 毫秒", ms { HistoryFile(path, .read)!.run("PRAGMA quick_check(1)") }, ms { h.clear() }))
    }
}
