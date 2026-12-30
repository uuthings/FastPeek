import Fixture
import Foundation
import Testing
@testable import Core

@MainActor @Suite struct 界面取数 {
    @Test func 谁关了就不再替它读() {
        let f = Feed(); var told: [Set<Feed.Need>] = []; f.onNeeds = { told.append($0) }
        let a = NSObject(), b = NSObject()
        f.need([.basics, .procs], for: a); f.need([.basics], for: b); f.need([], for: a)
        #expect(told == [[.basics, .procs], [.basics]]); f.need([], for: b); #expect(f.needs.isEmpty)
    }
    @Test func 退出的软件马上不列() {
        let f = Fixture.busy.feed(), first = f.top(.cpu, 5)[0]
        f.quitting(first.id); #expect(f.top(.cpu, 5)[0].id != first.id); #expect(f.top(.cpu, 5).count == 5)
        var p = f.procs; p.all.removeAll { $0.id == first.id }; f.push(p); #expect(f.gone.isEmpty)
        // 取消了保存，没退掉：等几秒放回来
        let second = f.top(.cpu, 1)[0], at = Date(); f.quitting(second.id, at: at)
        p.time = at + 2; f.push(p); #expect(f.top(.cpu, 1)[0].id != second.id)
        p.time = at + 7; f.push(p); #expect(f.top(.cpu, 1)[0].id == second.id && f.gone.isEmpty)
    }
    @Test func 窗口关了不再叫它() {
        let f = Feed(); var n = 0
        do { let owner = NSObject(); f.on(.tick, owner) { n += 1 }; f.push(Snapshot()); _ = owner }
        f.push(Snapshot()); #expect(n == 1)
    }
    @Test func 暂停时钟照走别的停住() {
        let f = Feed(), owner = NSObject(); var ticks = 0, turns = 0, s = Snapshot(); s.time = Date(timeIntervalSince1970: 1000)
        f.on(.tick, owner) { ticks += 1 }; f.on(.clock, owner) { turns += 1 }
        f.push(s); #expect(f.clock == s.time)
        let later = s.time + 90; f.turn(to: later); #expect(f.clock == later); #expect(f.now.time == s.time); #expect(ticks == 1); #expect(turns == 1)
        // 接着读了，又照读数的时刻
        s.time += 120; f.push(s); #expect(f.clock == s.time)
    }
    @Test func 早读的晚到了_钟不往回走() {
        let f = Feed(), t = Date(timeIntervalSince1970: 1000); var s = Snapshot()
        f.turn(to: t); s.time = t - 0.02; f.push(s); #expect(f.clock == t && f.now.time == s.time, "数换了，钟留着"); s.time = t - 3; f.push(s); #expect(f.clock == t)
        s.time = t + 0.9; f.push(s); #expect(f.clock == s.time); s.time = t + 0.8; f.push(s); #expect(f.clock == s.time, "没拨过的，就是读数的那一刻")
        // 有人把电脑的时间往回调了一小时，跟过去
        f.turn(to: t); s.time = t - 3600; f.push(s); #expect(f.clock == s.time)
    }
    @Test func 黑屏时只叫记历史的() {
        let f = Feed(), owner = NSObject(); var drawn = 0, kept = 0
        f.on(.tick, owner) { drawn += 1 }; f.on(.tick, owner, inDark: true) { kept += 1 }
        f.push(Snapshot()); f.dark = true; f.push(Snapshot()); f.push(Snapshot())
        #expect(drawn == 1); #expect(kept == 3)
        f.dark = false; #expect(drawn == 2); #expect(kept == 3)
    }
    @Test func 今天的曲线一分钟取一次() {
        let f = Feed(); var n = 0; var s = Snapshot()
        f.loadDay = { n += 1; return Day(start: s.time.addingTimeInterval(-3600), end: s.time) }
        f.push(s); _ = f.day; _ = f.day; #expect(n == 1)
        s.time += 61; f.push(s); _ = f.day; #expect(n == 2)
        f.forgetDay(); _ = f.day; #expect(n == 3)
    }
    @Test func 每秒往后挪一格() {
        var t = Trail(), s = Snapshot(); s.cpu.user = 30; s.cpu.system = 12; t.push(s, Trail.kept)
        #expect(t[.cpu].count == Trail.length); #expect(t[.cpu].last == 42); #expect(t[.cpuSystem].last == 12); #expect(t[.cpu].first == 0)
    }
    @Test func 几秒合成一根_柱子只会整根往左挪() {
        var t = Trail(), s = Snapshot(); func push(_ v: Double) { s.cpu.user = v; s.cpu.system = 0; t.push(s, [.cpu]) }
        for i in 1...303 { push(Double(i % 7) + 1) }; let a = t.columns(.cpu, each: 5); #expect(a.count == 60 && a.allSatisfy { $0 > 0 })
        push(90); let b = t.columns(.cpu, each: 5); #expect(b.last == 90 && a.dropLast() == b.dropLast()); push(1); let c = t.columns(.cpu, each: 5); #expect(c == b)
        push(2); let d = t.columns(.cpu, each: 5); #expect(d.last == 2 && Array(d.dropLast()) == Array(c.dropFirst())); #expect(t.columns(.cpu) == Array(t[.cpu].dropFirst()))
    }
    @Test func 最多留十分钟() {
        var t = Trail(), s = Snapshot(); s.cpu.system = 0; for i in 1...2000 { s.cpu.user = Double(i); t.push(s, [.cpu]) }
        let v = t.columns(.cpu, each: 10); #expect(v.count == 60 && v.last == 2000 && v.first == 1410 && t[.cpu].last == 2000); #expect(Trail().columns(.cpu, each: 10) == [Double](repeating: 0, count: 60))
    }
    @Test func 示例数据读得全() {
        for x in Fixture.allCases {
            let s = x.snapshot; #expect(s.cpu.cores.count == 12); #expect(s.battery != nil); #expect(s.fans.count == 2); #expect(x.procs.all.count == 8)
            #expect(x.trail[.cpu].count == Trail.length); #expect(x.day.curves[.cpuTemperature]!.count > 300); #expect(s.memory.used! / s.memory.total > 0.3)
        }
    }
}
