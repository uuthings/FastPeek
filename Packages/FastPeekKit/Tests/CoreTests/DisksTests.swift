import Foundation
import os
import Probe
import Testing
@testable import Core

extension probe_volume {
    /// 写死的一个卷，挂在哪儿就叫什么。手边没有外接盘；1 是系统盘
    init(_ path: String, on drive: UInt64) {
        self.init(); total = 1000e9; self.drive = drive; self.internal = drive == 1; withUnsafeMutableBytes(of: &self.path) { $0.copyBytes(from: path.utf8) }
    }
}

@MainActor @Suite struct 每块盘的健康 {
    private nonisolated static let good = probe_drive_health(life_used: 3, spare: 100, temperature: 41, read: 2e12, written: 5e12, power_on_hours: 900, unsafe_shutdowns: 4, errors: 0)
    /// 规范里的一份全是 0，换算出来温度是绝对零度
    private nonisolated static let blank = probe_drive_health(life_used: 0, spare: 0, temperature: -273.15, read: 0, written: 0, power_on_hours: 0, unsafe_shutdowns: 0, errors: 0)

    /// 插着哪些：名字、在哪块盘上。每块盘问过几次
    private struct Desk: Sendable { var volumes: [(name: String, drive: UInt64)], asked: [UInt64: Int] = [:] }
    private func disks(_ desk: OSAllocatedUnfairLock<Desk>) -> Disks {
        let d = Disks(); d.mark = { UInt64(desk.withLock { $0.volumes.count }) }
        d.list = { desk.withLock { $0.volumes }.map { probe_volume($0.name, on: $0.drive) } }
        d.space = { ($0, 400e9, 300e9) }
        d.health = { id in desk.withLock { $0.asked[id, default: 0] += 1 }; return [1: Self.good, 3: Self.blank][id] }
        return d
    }

    @Test func 读不到的是空的_不是0() {
        let h = Disk.Health(Self.good); #expect(h?.lifeUsed == 3 && h?.written == 5e12 && h?.unsafeShutdowns == 4 && h?.errors == 0 && h?.temperature == 41); #expect(Disk.Health(Self.blank) == nil)
    }
    @Test func 两块盘只有一块读得到_新插的马上问() async {
        let desk = OSAllocatedUnfairLock(initialState: Desk(volumes: [("系统盘", 1), ("读不到的", 2)])), seen = OSAllocatedUnfairLock(initialState: Snapshot())
        let r = Reader(Schedule(always: false, needs: [.basics]), from: Sources(disks: disks(desk))) { now, _ in if let now { seen.withLock { $0 = now } } }
        var all: [Disk.Volume] { seen.withLock { $0.disk.volumes } }; func has(_ n: Int) -> Bool { all.count == n && all[0].health != nil }
        await until { has(2) }; #expect(all.map(\.name) == ["系统盘", "读不到的"] && all.map { $0.health?.written } == [5e12, nil] && all.map { $0.health?.errors } == [0, nil])
        #expect(seen.withLock { $0.disk.health?.powerOnHours } == 900, "单写的那份还是系统盘的")
        // 同一块盘上多了一个卷：用它那块盘的，不用再问。不给看的也不追着问
        desk.withLock { $0.volumes.append(("系统盘上的另一个卷", 1)) }; await until { has(3) }; #expect(has(3) && all.last?.health?.written == 5e12); await wait(1.2); #expect(desk.withLock { $0.asked } == [1: 1, 2: 1])
        // 插上第三块：不等十分钟。它给的一份全是 0，也当没读到
        desk.withLock { $0.volumes.append(("新插的", 3)) }; await until { desk.withLock { $0.asked[3] } != nil }; await wait(1.2)
        #expect(desk.withLock { $0.asked } == [1: 1, 2: 1, 3: 1]); #expect(all.count == 4 && all.last?.health == nil && all[0].health != nil); r.stop()
    }
    /// 刚开起来时，剩余空间和健康前后脚来问，常常就是这样
    @Test func 健康还没答又来一轮剩余空间_健康只问一遍() async {
        let desk = OSAllocatedUnfairLock(initialState: Desk(volumes: [("系统盘", 1)])), d = disks(desk), spaces = OSAllocatedUnfairLock(initialState: 0), space = DispatchSemaphore(value: 0), health = DispatchSemaphore(value: 0)
        d.space = { path in if spaces.withLock({ $0 += 1; return $0 }) == 2 { space.wait() }; return (path, 400e9, 300e9) }; d.health = { id in desk.withLock { $0.asked[id, default: 0] += 1 }; health.wait(); return Self.good }
        d.ask(space: true); await until { desk.withLock { $0.asked[1] } == 1 }; d.ask(space: true); await until { spaces.withLock { $0 } == 2 }
        // 先答健康，再答剩余空间
        health.signal(); await until { d.systemHealth != nil }; space.signal(); await until { d.waiting == 0 }; #expect(desk.withLock { $0.asked } == [1: 1] && d.waiting == 0 && d.systemHealth?.lifeUsed == 3); health.signal()
    }
    /// 同一块盘的健康，系统一次只让一边问。睡醒时常驻程序和大窗口会一起来问，撞上了等一等，不能十分钟都写读不到
    @Test func 两边同时问_都问得到() throws {
        let drive = try #require((many(16) { probe_read_volumes($0, $1) } ?? []).first).drive, ask: @Sendable () -> Bool = { var h = probe_drive_health(); return probe_read_drive_health(drive, &h) }
        try #require(ask(), "虚拟机里没有"); let failed = OSAllocatedUnfairLock(initialState: 0); DispatchQueue.concurrentPerform(iterations: 3) { _ in for _ in 0..<60 where !ask() { failed.withLock { $0 += 1 } } }; #expect(failed.withLock { $0 } == 0, "180 次里失败了几次")
    }
    /// 真的读这台电脑的系统盘
    @Test func 系统盘还读得到() async {
        let feed = Feed(), s = Sampler(feed: feed, always: false), page = NSObject(); feed.need([.basics], for: page); s.start(); await until { feed.now.disk.system?.health != nil }; s.stop()
        #expect(feed.now.disk.system?.health?.written == feed.now.disk.health?.written)
    }
    /// 大窗口的传感器页不要磁盘，硬盘的温度在健康里
    @Test func 只看传感器的页也有() async {
        let desk = OSAllocatedUnfairLock(initialState: Desk(volumes: [("系统盘", 1)])), seen = OSAllocatedUnfairLock(initialState: Snapshot()); var plan = Schedule(always: false, needs: [.sensors])
        let r = Reader(plan, from: Sources(disks: disks(desk))) { now, _ in if let now { seen.withLock { $0 = now } } }; var now: Snapshot { seen.withLock { $0 } }; await until { now.disk.health != nil }; #expect(now.disk.health?.temperature == 41 && now.disk.volumes.isEmpty)
        plan.off = [.disk]; r.follow(plan); await until { now.disk.health == nil }; let t = now.time; await until { now.time.timeIntervalSince(t) > 1.5 }; #expect(now.disk.health == nil, "关了就不写"); r.stop()
    }
}

/// 快坏的、接触不好的盘，问它什么都能一直不回话
@MainActor @Suite struct 盘不回话 {
    /// 插着哪些、哪几问没有回音，问过些什么。问健康记成“健康 几”
    private final class Desk: Sendable {
        struct State { var volumes: [(name: String, drive: UInt64)], stuck: Set<String>, free = 400e9, mark: UInt64 = 1, asked: [String] = [] }
        private let state: OSAllocatedUnfairLock<State>, gate = DispatchSemaphore(value: 0)
        let disks = Disks()
        init(_ volumes: [(String, UInt64)], stuck: Set<String> = []) {
            state = OSAllocatedUnfairLock(initialState: State(volumes: volumes.map { (name: $0.0, drive: $0.1) }, stuck: stuck)); let state = state
            disks.mark = { state.withLock { $0.mark } }; disks.list = { state.withLock { $0.volumes }.map { probe_volume($0.name, on: $0.drive) } }
            disks.total = { drive in state.withLock { s in s.volumes.contains { $0.drive == drive } ? (1e9, 2e9) : nil } }
            disks.space = { [self] path in let free = state.withLock { $0.free }; return ask(path) ? (path, free, 300e9) : nil }
            disks.health = { [self] id in ask("健康 \(id)") ? probe_drive_health(life_used: 3, spare: 100, temperature: 41, read: 2e12, written: 5e12, power_on_hours: 900, unsafe_shutdowns: 4, errors: 0) : nil }
        }
        /// 等到回话时，还插着就有数，拔掉了就没有
        private func ask(_ what: String) -> Bool {
            if state.withLock({ s in s.asked.append(what); return s.stuck.contains(what) }) { gate.wait() }
            return state.withLock { s in s.volumes.contains { $0.name == what || "健康 \($0.drive)" == what } }
        }
        /// 桌上变了样。系统的记号跟着变，也可能慢一步
        func change(isSeen: Bool = true, _ f: @Sendable (inout State) -> Void) { state.withLock { f(&$0); if isSeen { $0.mark += 1 } } }
        func asked(_ what: String) -> Int { state.withLock { $0.asked.count { $0 == what } } }
        /// 卡着的都有回音了
        func answer() { for _ in 0..<32 { gate.signal() } }
        /// 过这么久以后，写得出哪几个
        func names(after t: Double = 0) -> [String] { disks.volumes(probe_awake_seconds() + t).map(\.volume.name) }
    }

    /// 只有它自己没有数。系统盘剩多少要接着变，不然“磁盘快满”也不响了
    @Test(arguments: ["打开时", "用着用着", "问健康时"]) func 别的盘照走(_ when: String) async {
        let desk = Desk([("系统盘", 1), ("快坏的", 2)], stuck: when == "打开时" ? ["快坏的"] : when == "问健康时" ? ["健康 2"] : []), seen = OSAllocatedUnfairLock(initialState: Disk())
        let r = Reader(Schedule(always: false, needs: [.basics]), from: Sources(disks: desk.disks)) { now, _ in if let now { seen.withLock { $0 = now.disk } } }; var now: Disk { seen.withLock { $0 } }
        await until { now.system?.free == 400e9 && now.health != nil && now.volumes.count == (when == "打开时" ? 1 : 2) }; #expect(now.system?.free == 400e9 && now.system?.health != nil && now.health != nil && now.volumes.count == (when == "打开时" ? 1 : 2))
        // 记号变了就再问一遍，不用等满一分钟
        desk.change { $0.free = 5e9; if when == "用着用着" { $0.stuck = ["快坏的"] } }; await until { now.system?.free == 5e9 }; #expect(now.system?.free == 5e9)
        if when == "问健康时" { await until { now.volumes.last?.free == 5e9 }; #expect(now.volumes.last?.free == 5e9 && now.volumes.count == 2, "它自己剩多少也照问") }
        #expect(desk.disks.waiting == 1); r.stop(); desk.answer(); await until { desk.disks.waiting == 0 }; #expect(desk.disks.waiting == 0)
    }

    /// 一分钟一轮、十分钟一次健康、关了“磁盘”再开，都不能再搭进去一个
    @Test func 最多占一个线程_拔掉就收干净() async {
        let desk = Desk([("系统盘", 1), ("快坏的", 2), ("同一块盘上的", 2)], stuck: ["快坏的"]), d = desk.disks
        for n in 1...4 { d.ask(space: true); d.ask(health: true); await until { desk.asked("系统盘") >= n && d.waiting == 1 }; if n == 2 { d.clear(); #expect(desk.names() == [], "关了就不留着") } }
        #expect(d.waiting == 1 && desk.asked("快坏的") == 1 && desk.asked("同一块盘上的") == 0 && desk.asked("健康 2") == 0); #expect(desk.names() == ["系统盘"])
        desk.change { $0.volumes.removeLast(2) }; d.ask(space: true); desk.answer(); await until { d.waiting == 0 }; #expect(d.waiting == 0 && desk.asked("同一块盘上的") == 0 && desk.asked("健康 2") == 0, "盘都没了，不接着问"); #expect(desk.names() == ["系统盘"])
    }
    /// 睡醒会换一个新的 Reader，没回话的那一问还在
    @Test func 睡醒几次也还是那一个线程() async {
        let desk = Desk([("系统盘", 1), ("快坏的", 2)], stuck: ["快坏的"]), feed = Feed(), page = NSObject(), s = Sampler(feed: feed, always: false, from: Sources(disks: desk.disks)); feed.need([.basics], for: page)
        for n in 1...3 { s.start(); await until { desk.asked("系统盘") == n }; #expect(desk.asked("系统盘") == n); s.stop() }
        #expect(desk.disks.waiting == 1 && desk.asked("快坏的") == 1); desk.answer()
    }

    @Test func 等久了_以前的数不写了_回了话又有() async {
        let desk = Desk([("系统盘", 1), ("睡着的", 2)]), d = desk.disks; d.ask(space: true); await until { desk.names().count == 2 }; #expect(desk.names(after: 3600) == ["系统盘", "睡着的"], "没在问，数就还是真的")
        desk.change { $0.stuck = ["睡着的"] }
        // 从问的那一刻算起：主线程被别的测试占住，看这一眼可能已经是十几秒以后
        let t = probe_awake_seconds(); d.ask(space: true); await until { desk.asked("睡着的") == 2 }; #expect(d.volumes(t + 15).map(\.volume.name) == ["系统盘", "睡着的"], "转起来要十几秒"); #expect(desk.names(after: 31) == ["系统盘"])
        desk.answer(); await until { d.waiting == 0 }; #expect(desk.names(after: 31) == ["系统盘", "睡着的"])
    }
    /// 外面都把第一个当系统盘
    @Test func 系统盘还没有数_就一个也不给() async {
        let desk = Desk([("系统盘", 1), ("外接的", 2)], stuck: ["系统盘"]), d = desk.disks; d.ask(space: true); await until { desk.asked("健康 2") == 1 && d.waiting == 1 }; #expect(desk.asked("外接的") == 1 && desk.names() == [])
        desk.answer(); await until { d.waiting == 0 }; #expect(desk.names() == ["系统盘", "外接的"])
    }
    /// 拔了又插上另一块，还挂在老地方
    @Test func 换了一块盘_上一块的数不算它的() async {
        let desk = Desk([("系统盘", 1), ("备份", 2)]), d = desk.disks; d.ask(space: true); await until { desk.names().count == 2 }
        desk.change { $0.volumes[1].drive = 3; $0.stuck = ["备份"] }; d.ask(space: true); await until { desk.asked("备份") == 2 }; #expect(desk.names() == ["系统盘"], "新的这块还没回话")
        // 正问着又换了一块，这块答得快；上一块的回音晚到
        desk.change { $0.volumes[1].drive = 4; $0.stuck = []; $0.free = 5e9 }; d.ask(space: true); func free() -> Double? { d.volumes(probe_awake_seconds()).last?.volume.free }; await until { free() == 5e9 }
        desk.answer(); await until { d.waiting == 0 }; #expect(free() == 5e9 && desk.names() == ["系统盘", "备份"])
    }
    @Test func 正问着又多了一个卷_接着问() async {
        let desk = Desk([("系统盘", 1), ("慢的", 2)], stuck: ["慢的"]), d = desk.disks; d.ask(space: true); await until { desk.asked("慢的") == 1 }
        desk.change { $0.stuck = []; $0.volumes.append(("后来的", 2)) }; d.ask(space: true); #expect(desk.asked("后来的") == 0); desk.answer(); await until { desk.names().count == 3 }; #expect(desk.names() == ["系统盘", "慢的", "后来的"])
    }
    /// 读写累计先没有的，新名单要过一会儿才来
    @Test func 拔掉的马上就没有() async {
        let desk = Desk([("系统盘", 1), ("外接的", 2)]), seen = OSAllocatedUnfairLock(initialState: [Snapshot]()), r = Reader(Schedule(always: false, needs: [.basics]), from: Sources(disks: desk.disks)) { now, _ in if let now { seen.withLock { $0.append(now) } } }
        await until { seen.withLock { $0.last?.disk.volumes.last?.read } != nil }; desk.change(isSeen: false) { $0.volumes.removeLast() }; await until { seen.withLock { $0.last?.disk.volumes.count } == 1 }; seen.withLock { $0 = [] }; await until { seen.withLock { $0.count } >= 3 }; r.stop()
        #expect(seen.withLock { $0 }.allSatisfy { $0.disk.volumes.map(\.name) == ["系统盘"] && $0.disk.system?.read == 0 }, "也不会再冒出来")
    }
    /// 名单也要去别处读，读着的时候又插上一块
    @Test func 正读着名单又插了一块_也认得() async {
        let desk = Desk([("系统盘", 1)]), gate = DispatchSemaphore(value: 0), slow = OSAllocatedUnfairLock(initialState: (isOn: false, lists: 0)), list = desk.disks.list, seen = OSAllocatedUnfairLock(initialState: Snapshot())
        desk.disks.list = { let all = list(); if slow.withLock({ $0.lists += 1; return $0.isOn }) { gate.wait() }; return all }
        let r = Reader(Schedule(always: false, needs: [.basics]), from: Sources(disks: desk.disks)) { now, _ in if let now { seen.withLock { $0 = now } } }; var now: Snapshot { seen.withLock { $0 } }; await until { now.disk.volumes.count == 1 }
        let before = slow.withLock { $0.isOn = true; return $0.lists }; desk.change { $0.volumes.append(("先插的", 2)) }; await until { slow.withLock { $0.lists } > before }
        desk.change { $0.volumes.append(("后插的", 3)) }; let t = now.time; await until { now.time.timeIntervalSince(t) > 2 }; slow.withLock { $0.isOn = false }; for _ in 0..<8 { gate.signal() }
        await until { now.disk.volumes.count == 3 }; #expect(now.disk.volumes.map(\.name) == ["系统盘", "先插的", "后插的"]); r.stop()
    }
}
