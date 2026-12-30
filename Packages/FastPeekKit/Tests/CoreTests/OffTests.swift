import Foundation
import os
import Probe
import Testing
@testable import Core

/// 关掉的、还不该碰的，真的不去读。都在这台电脑上真的跑；虚拟机里没有的几样跳过
@MainActor @Suite(.serialized) struct 不该读的真的不读 {
    /// 测的是本机自己，不连外面
    @Test func 没点好了之前不测延迟_点了当场就测() async {
        let feed = Feed(), s = Sampler(feed: feed, always: true), page = NSObject(); var x = Settings(); x.slowOnBattery = false; x.ping = .custom; x.pingAddress = "127.0.0.1"; s.settings = x
        feed.need([.ping], for: page); s.start(); await until { feed.now.cpu.use != nil }; await wait(0.8); #expect(feed.now.cpu.use != nil && feed.now.network.ping == nil)
        s.settings.greeted = true; await until { feed.now.network.ping != nil }; #expect(feed.now.network.ping != nil || feed.now.network.isOnline == false); s.stop()
    }

    // MARK: 关掉“网络”

    @MainActor private final class Log { var passes: [Procs] = []; var hasNet: Bool { passes.last?.all.contains { $0.net != nil } ?? false } }
    /// 订着每条连接时，系统每开每断一条都要叫我们一声
    @Test func 关了网络就不盯着每条连接() async {
        let log = Log(); var plan = Schedule(needs: [.procs]); plan.ping = nil
        let r = Reader(plan) { _, p in if let p { Task { @MainActor in log.passes.append(p) } } }
        // 刚说要看进程的那一刻，当场读一遍，半秒后再读一遍，不用等两秒
        func look(off: Set<Topic>) { plan.needs = []; plan.off = off; r.follow(plan); plan.needs = [.procs]; r.follow(plan) }
        await until { log.hasNet }; #expect(log.hasNet && r.isTracing)
        look(off: [.network]); #expect(!r.isTracing, "关了当场就放掉"); await wait(0.2)
        log.passes = []; await until { log.passes.count >= 2 }; #expect(log.passes.count >= 2 && log.passes.allSatisfy { !$0.all.isEmpty && $0.all.allSatisfy { $0.net == nil } }, "进程照读，只是没有网速"); #expect(!r.isTracing)
        look(off: []); log.passes = []; await until { log.hasNet }; #expect(log.hasNet && r.isTracing); r.stop()
    }
    /// 新订上时，系统给的是每条连接从建立起的总数，不能算成刚才这一会儿的。连接多的时候一口气给不完，有的要到下一遍才给，
    /// 晚到的也一样。本机开上五百条，差不多每次都有给晚的，再多试几回
    @Test func 重新盯着连接时不冒一个大尖() async throws {
        let (a, b) = try pair(), many = try crowd(500); defer { for s in many + [a, b] { close(s) } }
        try await push(8_000_000, a, b)
        for i in 1...4 {
            let t = try #require(Traffic()), a = ContinuousClock.now; #expect(t.read() == nil); let b = ContinuousClock.now; await wait(0.2); let c = ContinuousClock.now, took = t.read(), d = ContinuousClock.now
            // 等半秒没回话的那一遍没有数，字节和时间都留到下一遍，后面就不用比了
            guard let took else { continue }; let quiet = took.bytes[getpid()] ?? 0; #expect(quiet < 1_000_000, "第 \(i) 回：以前的不算，读到 \(quiet)"); #expect(took.seconds >= (c - b) / .seconds(1) && took.seconds <= (d - a) / .seconds(1), "是两次之间隔的")
            await wait(0.1); let e = ContinuousClock.now; if let took = t.read() { #expect(took.seconds >= (e - d) / .seconds(1) && took.seconds < (ContinuousClock.now - c) / .seconds(1), "再下一次又从头算") }
        }
        let t = try #require(Traffic()); #expect(t.read() == nil); func mine() -> Double { t.read()?.bytes[getpid()] ?? 0 }; await wait(0.2); _ = mine()
        try await push(4_000_000, a, b); var got = 0.0; await until { got += mine(); return got >= 8_000_000 }; #expect((8_000_000...10_000_000).contains(got), "一头发、一头收，各算一次，读到 \(got)")
    }
    /// 本机里连着的两头
    private func pair() throws -> (Int32, Int32) {
        var at = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size); at.sin_family = sa_family_t(AF_INET); at.sin_addr.s_addr = inet_addr("127.0.0.1")
        func with<R>(_ f: (UnsafeMutablePointer<sockaddr>) -> R) -> R { withUnsafeMutablePointer(to: &at) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1, f) } }
        let door = socket(AF_INET, SOCK_STREAM, 0), a = socket(AF_INET, SOCK_STREAM, 0); defer { close(door) }; let length = size
        try #require(with { bind(door, $0, length) } == 0 && listen(door, 1) == 0 && with { getsockname(door, $0, &size) } == 0 && with { connect(a, $0, length) } == 0)
        let b = accept(door, nil, nil); try #require(b >= 0); return (a, b)
    }
    /// 本机里 n 个 UDP，每个发过 64 KB，都发给第一个
    private func crowd(_ n: Int) throws -> [Int32] {
        var limit = rlimit(); getrlimit(RLIMIT_NOFILE, &limit); if limit.rlim_cur < 2048 { limit.rlim_cur = min(2048, limit.rlim_max); setrlimit(RLIMIT_NOFILE, &limit) }
        var at = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size); at.sin_family = sa_family_t(AF_INET); at.sin_addr.s_addr = inet_addr("127.0.0.1"); let part = [UInt8](repeating: 1, count: 8192)
        return try withUnsafeMutablePointer(to: &at) { try $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { p in
            let sink = socket(AF_INET, SOCK_DGRAM, 0); try #require(bind(sink, p, size) == 0 && getsockname(sink, p, &size) == 0)
            return [sink] + (0..<n).compactMap { _ in let s = socket(AF_INET, SOCK_DGRAM, 0); guard s >= 0 else { return nil }; connect(s, p, size); for _ in 0..<8 { send(s, part, part.count, MSG_DONTWAIT) }; return s }
        } }
    }
    private func push(_ bytes: Int, _ a: Int32, _ b: Int32) async throws {
        let sent = await Task.detached {
            let part = [UInt8](repeating: 7, count: 65536); var left = bytes, room = part
            while left > 0 { let n = write(a, part, min(left, part.count)); guard n > 0 else { return false }; var got = 0; while got < n { let m = read(b, &room, n - got); guard m > 0 else { return false }; got += m }; left -= n }
            return true
        }.value; try #require(sent)
    }

    // MARK: 关掉别的几类

    /// “过热”提醒靠它，关的是 CPU 那一类，不是这条提醒
    @Test func 关了CPU_太热了照样知道() async throws {
        try #require(probe_thermal_level() >= 0, "问不到的机器不算"); let seen = OSAllocatedUnfairLock(initialState: Snapshot()); var plan = Schedule(always: false, needs: [.basics]); plan.off = [.cpu]
        let r = Reader(plan) { now, _ in if let now { seen.withLock { $0 = now } } }; var now: Snapshot { seen.withLock { $0 } }; await until { now.memory.use != nil }; #expect(now.memory.use != nil && now.cpu.use == nil && now.cpu.throttled != nil)
        plan.off = []; r.follow(plan); await until { now.cpu.use != nil }; #expect(now.cpu.use != nil && now.cpu.throttled != nil); r.stop()
    }
    /// 传感器几秒才读一遍，清掉了就要空到下一遍，温度会闪一下“—”
    @Test(arguments: [Topic.cpu, .gpu]) func 关了一类_总温度不跟着闪(_ first: Topic) async throws {
        let fake = try #require(Fake(unnamed: false), "虚拟机里没有传感器"), seen = OSAllocatedUnfairLock(initialState: [Double?]()); var plan = Schedule(); plan.ping = nil; plan.slowOnBattery = false
        let r = Reader(plan, from: Sources(smc: { _ in fake })) { now, _ in if let now { seen.withLock { $0.append(first == .cpu ? now.cpu.temperature : now.gpu.temperature) } } }; await until { seen.withLock { $0.last ?? nil } != nil }
        // 先关它自己那一类，再关一类不相干的，都是刚读过传感器的时候关的
        for off in [[first], [first, .disk]] { let lists = fake.asked.withLock { $0.lists }; await until { fake.asked.withLock { $0.lists } > lists }; seen.withLock { $0 = [] }; plan.off = Set(off); r.follow(plan); await until { seen.withLock { $0.count } >= 2 }; let all = seen.withLock { $0 }; #expect(all.count >= 2 && all.allSatisfy { $0 != nil }, "\(off)") }
        r.stop()
    }

    // MARK: 关掉“温度”“内存”

    /// 数是写死的，记下问过哪几个编号、有没有全列过一遍
    private final class Fake: SMC, @unchecked Sendable {
        let asked = OSAllocatedUnfairLock(initialState: (ids: Set<String>(), lists: 0))
        override func value(_ id: String) -> Double { asked.withLock { _ = $0.ids.insert(id) }; return ["PSTR": 20.5, "PDTR": 65, "PHPS": 400, "TB1T": 30, "TB2T": 31.5, "TCMb": 60][id] ?? .nan }
        override func sensors() -> [Sensor] { asked.withLock { $0.lists += 1 }; return [Sensor(id: "PSTR", kind: .power, name: "整机", value: 20.5), Sensor(id: "TB1T", kind: .temperature, name: "电池 1", value: 30), Sensor(id: "Tp01", kind: .temperature, name: "性能核 1", value: 55), Sensor(id: "Tg01", kind: .temperature, name: "GPU 1", value: 52)] }
        override func fans() -> [Fan] { [] }
    }
    @Test func 关了温度只问别的几类要的() async throws {
        let fake = try #require(Fake(unnamed: false), "虚拟机里没有传感器"), seen = OSAllocatedUnfairLock(initialState: Snapshot())
        var plan = Schedule(); plan.ping = nil; plan.pace = .live; plan.slowOnBattery = false; plan.off = [.temperature]
        let r = Reader(plan, from: Sources(battery: { Battery(percent: 80, state: .plugged) }, smc: { _ in fake })) { now, _ in if let now { seen.withLock { $0 = now } } }
        var now: Snapshot { seen.withLock { $0 } }; await until { now.power.system != nil && now.battery?.temperature != nil && now.cpu.watts != nil && !now.cpu.cores.isEmpty }
        #expect(now.power.system == 20.5 && now.power.input == 65 && now.battery?.temperature == 31.5 && now.cpu.watts != nil, "别的几类照样有")
        #expect(now.sensors.isEmpty && now.cpu.temperature == nil && now.cpu.cores.allSatisfy { $0.temperature == nil })
        #expect(fake.asked.withLock { $0.lists } == 0 && fake.asked.withLock { $0.ids } == ["PSTR", "PDTR", "TB1T", "TB2T", "PHPS"])
        // 再打开：全列一遍。再关掉：每个核的也马上没有
        plan.off = []; r.follow(plan); await until { now.cpu.cores.contains { $0.temperature == 55 } }; #expect(now.cpu.cores.contains { $0.temperature == 55 } && now.cpu.temperature == 60 && now.sensors.count == 4 && now.battery?.temperature == 30)
        plan.off = [.temperature]; r.follow(plan); let lists = fake.asked.withLock { $0.lists }; await until { now.sensors.isEmpty }; #expect(now.sensors.isEmpty && now.cpu.temperature == nil && now.cpu.cores.allSatisfy { $0.temperature == nil })
        // 供电、CPU 也关了，一个都不问
        plan.off = [.temperature, .battery, .cpu]; r.follow(plan); await wait(0.3); fake.asked.withLock { $0.ids = [] }; await wait(1.3); #expect(fake.asked.withLock { $0.ids }.isEmpty && fake.asked.withLock { $0.lists } == lists); r.stop()
    }
    /// 只有功耗是写死的：GPU 5 瓦，CPU 的不给，新系统就是这样
    private final class Meter: Report { override func read() -> probe_report_values? { var v = super.read(); v?.gpu_watts = 5; v?.cpu_watts = .nan; return v } }
    /// 新系统不直接给 CPU 的功耗，要拿整块芯片的减去 GPU 的。关了 GPU、或者大窗口停在只看传感器的页，每秒那几样里都没有它
    @Test(arguments: [Schedule(), Schedule(always: false, needs: [.sensors])]) func 没在读GPU_CPU的功耗里也没有它的(_ how: Schedule) async throws {
        let fake = try #require(Fake(unnamed: false), "虚拟机里没有传感器"), seen = OSAllocatedUnfairLock(initialState: Snapshot()); _ = try #require(Report(PROBE_GPU), "虚拟机里没有")
        var plan = how; plan.ping = nil; plan.pace = .live; plan.slowOnBattery = false; plan.off = how.always ? [.gpu, .temperature] : [.temperature]
        let r = Reader(plan, from: Sources(smc: { _ in fake }, report: { Meter($0) })) { now, _ in if let now { seen.withLock { $0 = now } } }; var now: Snapshot { seen.withLock { $0 } }
        await until { now.cpu.watts != nil }; r.stop(); #expect(now.cpu.watts == 395, "整块芯片 400 瓦，减掉 GPU 的 5 瓦"); #expect(now.gpu.watts == nil && now.gpu.use == nil)
    }
    /// 记着哪几份还订着
    private final class Kept: Report {
        private let kind: probe_report_kind, open: OSAllocatedUnfairLock<Set<UInt32>>
        init?(_ kind: probe_report_kind, _ open: OSAllocatedUnfairLock<Set<UInt32>>) { self.kind = kind; self.open = open; super.init(kind); open.withLock { _ = $0.insert(kind.rawValue) } }
        deinit { open.withLock { [kind] in _ = $0.remove(kind.rawValue) } }
    }
    /// 先关哪一类都一样。只关一类时两份都还要用，两类都关了，温度照读，这两份就没人要了
    @Test(arguments: [Topic.cpu, .gpu]) func CPU和GPU都关了_频率和功耗的两份订阅也放掉(_ first: Topic) async throws {
        _ = try #require(Report(PROBE_CPU), "虚拟机里没有"); let open = OSAllocatedUnfairLock(initialState: Set<UInt32>()), both = Set([PROBE_CPU, PROBE_GPU].map(\.rawValue)); var now: Set<UInt32> { open.withLock { $0 }.intersection(both) }
        var plan = Schedule(); plan.ping = nil; plan.pace = .live; plan.slowOnBattery = false; let r = Reader(plan, from: Sources(report: { Kept($0, open) })) { _, _ in }; await until { now == both }; #expect(now == both)
        plan.off = [first]; r.follow(plan); await wait(1.3); #expect(now == both, "另一类还要")
        plan.off = [.cpu, .gpu]; r.follow(plan); await until { now.isEmpty }; await wait(1.3); #expect(now.isEmpty)
        plan.off = []; r.follow(plan); await until { now == both }; #expect(now == both); r.stop()
    }
    @Test func 电池温度的编号和对照表对得上() throws {
        let all = try #require(SMC(unnamed: false), "虚拟机里没有传感器").sensors(); #expect(all.filter { $0.kind == .temperature && $0.name.hasPrefix("电池") }.allSatisfy { Battery.sensors.contains($0.id) })
    }
    /// 这两样是一次读出来的
    @Test func 内存和GPU关一类_另一类的读写还有() async throws {
        _ = try #require(Report(PROBE_MEMORY_SPEED), "虚拟机里没有")
        let feed = Feed(), s = Sampler(feed: feed, always: true); s.settings.slowOnBattery = false; s.settings.pace = .live; s.settings.off = [.memory]; s.start()
        await until { feed.now.ane.read != nil }; #expect(feed.now.ane.read != nil && feed.now.ane.write != nil && feed.now.memory.speed == nil)
        s.settings.off = [.gpu]; await until { feed.now.memory.speed != nil }; #expect(feed.now.memory.speed != nil && feed.now.ane.read == nil); s.stop()
    }
}
