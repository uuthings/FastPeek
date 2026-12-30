import Foundation
import os
import Probe
import Testing
@testable import Core

/// 哪一样系统没给、给晚了，别的照走，也不拿错的数顶上。从哪儿读换成写死的，都不连外面
@MainActor @Suite struct 读不成的时候 {
    /// 一个在跑的 Reader：最新的一份数，和它问了几回
    private final class Run: Sendable {
        private let state = OSAllocatedUnfairLock(initialState: (now: Snapshot(), lists: [Procs](), asked: 0))
        var now: Snapshot { state.withLock { $0.now } }
        var lists: [Procs] { state.withLock { $0.lists } }
        var asked: Int { state.withLock { $0.asked } }
        func ask() -> Int { state.withLock { $0.asked += 1; return $0.asked } }
        func start(_ plan: Schedule, _ from: Sources) -> Reader { Reader(plan, from: from) { [state] now, p in state.withLock { if let now { $0.now = now }; if let p { $0.lists.append(p) } } } }
    }
    private func plan(_ needs: Set<Feed.Need> = []) -> Schedule { var p = Schedule(always: true, needs: needs); p.ping = nil; p.pace = .live; p.slowOnBattery = false; return p }
    private nonisolated static func card(_ address: String) -> (Network, UInt64) { var n = Network(); n.interface = "en0"; n.address = address; return (n, 0) }

    /// 当成“一个也没有”的话，下一遍每个进程从启动到现在用的 CPU，全算成刚才这一会儿的
    @Test(arguments: ["ps", "名单"]) func 进程有一次没读成_下一遍不冒大尖(_ what: String) async {
        let run = Run(); var from = Sources(), p = plan([.procs]); let ps = from.ps, processes = from.processes
        // 刚说要看进程的那一刻读一遍，半秒后再读一遍。第三回没读成
        if what == "ps" { from.ps = { run.ask() == 3 ? [] : ps() } } else { from.processes = { run.ask() == 3 ? nil : processes() } }
        let r = run.start(p, from); for n in [2, 4, 6] { await until { run.asked >= n }; p.needs = []; r.follow(p); p.needs = [.procs]; r.follow(p) }; r.stop()
        let sums = run.lists.map { $0.all.reduce(0) { $0 + ($1.cpu ?? 0) } }; #expect(sums.count >= 3 && sums.allSatisfy { $0 < 150 }, "各行加起来 \(sums.map { Int($0) })")
        #expect(run.lists.last?.all.contains { $0.isSystem && $0.id != 0 } == true, "再往后系统进程又一个个列出来")
    }

    /// 几块盘之间谁也不等谁，在 DisksTests 里
    @Test func 盘不回话_电池照读() async {
        let run = Run(), gate = DispatchSemaphore(value: 0), stuck = OSAllocatedUnfairLock(initialState: 0); var from = Sources(), p = plan()
        from.disks.list = { [probe_volume("系统盘", on: 1)] }; from.disks.space = { _ in stuck.withLock { $0 += 1 }; gate.wait(); return nil }; from.battery = { Battery(percent: Double(run.ask()), state: .plugged) }
        let r = run.start(p, from); await until { stuck.withLock { $0 } > 0 && run.now.battery != nil }; #expect(stuck.withLock { $0 } == 1 && run.now.battery != nil); let before = run.now.battery?.percent ?? 0
        // 关了哪一类，当场重新读一遍电池和网络
        p.off = [.gpu]; r.follow(p); await until { run.now.battery?.percent ?? 0 > before }; #expect(run.now.battery?.percent ?? 0 > before); r.stop(); for _ in 0..<32 { gate.signal() }
    }

    /// 软件叫什么，要问系统的登记服务。它答得慢，只有名单跟着慢
    @Test func 登记的名字问不回来_每秒那几样照读() async {
        let run = Run(), gate = DispatchSemaphore(value: 0), stuck = OSAllocatedUnfairLock(initialState: 0); var from = Sources()
        from.listed = { _ in stuck.withLock { $0 += 1 }; gate.wait(); return nil }
        let r = run.start(plan(), from); await until { stuck.withLock { $0 } > 0 }; let before = run.now.time
        await until { run.now.time.timeIntervalSince(before) > 2 }; #expect(run.now.time.timeIntervalSince(before) > 2 && stuck.withLock { $0 } == 1 && run.lists.isEmpty, "读数照走，只有名单还没好")
        for _ in 0..<5000 { gate.signal() }; await until { !run.lists.isEmpty }; #expect(!run.lists.isEmpty); r.stop()
    }

    /// 几种情形同时跑，只等一回
    @Test func 公网地址没查到再试几次_断网不等域名() async {
        let never = Run(), late = Run(), away = Run(), lost = Run(), isBack = OSAllocatedUnfairLock(initialState: false), gate = DispatchSemaphore(value: 0); var p = plan(); p.publicIP = .daily
        func from(_ run: Run, _ answer: @escaping @Sendable (Int) -> Bool) -> Sources { Sources(network: { _ in Self.card("192.0.2.5") }, address: { answer(run.ask()) ? ("192.0.2.9", "CN") : nil }, retries: [0.3, 0.3, 0.3]) }
        var cut = from(away) { _ in isBack.withLock { $0 } }; cut.network = { _ in isBack.withLock { $0 } ? Self.card("192.0.2.6") : nil }
        // 头一次通，后来断了，在域名上一直耗着
        var slow = plan([.ping]); slow.ping = "test.invalid"; let dns = Sources(network: { _ in Self.card("192.0.2.5") }, ping: { _ in if lost.ask() == 1 { return 12 }; gate.wait(); return nil })
        let all = [never.start(p, from(never) { _ in false }), late.start(p, from(late) { $0 == 2 }), away.start(p, cut), lost.start(slow, dns)]
        await until { lost.now.network.isOnline == false }; #expect(lost.now.network.isOnline == false && lost.asked == 2, "还耗在域名上，也写断网")
        await until { never.asked >= 4 && late.now.network.publicAddress != nil && away.now.network.isOnline == false }; let before = away.asked; await wait(1.5)
        #expect(never.asked == 4, "头一次，再加三次，都不成就等下一轮"); #expect(late.asked == 2 && late.now.network.publicAddress == "192.0.2.9"); #expect(away.asked == before && before < 4 && away.now.network.publicAddress == nil, "头一次还不知道断着，知道了就不问，也不算进那三次")
        isBack.withLock { $0 = true }; await until { away.now.network.publicAddress != nil }; #expect(away.asked == before + 1 && away.now.network.publicAddress == "192.0.2.9", "重新连上当场就问"); for r in all { r.stop() }; gate.signal()
    }

    /// 上一次响晚了，这一次准时，中间就短一截
    @Test(arguments: [1.0, 3, 5, 10]) func 闹钟有早有晚_不漏一拍(_ beat: Double) {
        #expect(Reader.isDue(beat * 1.149, beat, beat: beat)); #expect(!Reader.isDue(beat * 2, beat, beat: beat), "两拍一次的不能一拍就读")
    }
    @Test func 读不到GPU的_CPU功耗也不写() { #expect(CPU.watts(chip: 40, gpu: 5) == 35 && CPU.watts(chip: 3, gpu: 5) == 0); #expect(CPU.watts(chip: 40, gpu: nil) == nil && CPU.watts(chip: nil, gpu: 5) == nil) }
    /// 设备树写的种类，换成界面上的三种。M5 几台的写法和档名是网友贴出来的，手上没有这些机器
    @Test(arguments: [("M2 Max", "EEEEPPPPPPPP", false, "EEEEPPPPPPPP"), ("普通 M5", "EEEEEEPPPP", true, "EEEEEESSSS"), ("普通 M5，系统还叫性能核", "EEEEEEPPPP", false, "EEEEEEPPPP"),
                      ("M5 Max", "MMMMMMMMMMMMPPPPPP", true, "PPPPPPPPPPPPSSSSSS"), ("M5 Max，系统还叫性能核", "MMMMMMMMMMMMPPPPPP", false, "PPPPPPPPPPPPSSSSSS"), ("读不到", "", true, "")])
    func 核是哪一种(_ who: String, _ tree: String, _ isSuper: Bool, _ want: String) {
        var k = tree.utf8.map { CChar($0) }; probe_name_kinds(&k, Int32(k.count), isSuper); #expect(String(decoding: k.map { UInt8($0) }, as: UTF8.self) == want, "\(who)")
    }
    @Test func 每个核多热() {
        func core(_ name: String, _ v: Double) -> Sensor { Sensor(id: name, kind: .temperature, name: name, value: v) }
        #expect(CPU.temperatures([.efficiency, .performance, .performance], [core("能效核 1", 40), core("性能核 1", 50), core("性能核 2", 60)]) == [40, 50, 60])
        #expect(CPU.temperatures([.efficiency, .performance, .performance], [core("能效核 1", 40), core("超级核 1", 50), core("超级核 2", 60)]) == [40, 50, 60], "两边叫法不一样")
        #expect(CPU.temperatures([.efficiency, .performance, .superb], [core("能效核 1", 40), core("超级核 1", 50)]) == [40, nil, 50], "三种都有的，没有就是没有")
        #expect(CPU.temperatures([.efficiency, .superb, .superb], [core("能效核 1", 40), core("超级核 1", 50), core("超级核 2", 60)]) == [40, 50, 60], "普通 M5"); #expect(CPU.temperatures([.performance, .superb], [core("超级核 1", 50)]) == [nil, 50], "两种快核都有的，不拿超级核的当性能核的")
    }
    @Test func 网卡的字节_绕一圈和重置() {
        #expect(Trust.gone(100, 40) == 60 && Trust.gone(30_000_000_007, 30_000_000_000) == 7); #expect(Trust.gone(10, 4_294_967_290) == 16, "32 位的绕了一圈"); #expect(Trust.gone(10, 30_000_000_000) == nil, "重置过")
        // 每秒 1 GB 的线。speed 是 0 的，是说不出自己多快
        func rate(_ old: [String: (UInt64, UInt64)], _ new: [String: (UInt64, UInt64)], speed: Double = 0) -> [Double]? {
            func links(_ all: [String: (UInt64, UInt64)]) -> [String: probe_link] { all.mapValues { var l = probe_link(); l.received = $0.0; l.sent = $0.1; l.speed = speed; return l } }
            return Network.speed(links(old), links(new), over: 2).map { [$0.down, $0.up] }
        }
        #expect(rate(["en0": (100, 0), "en1": (0, 0)], ["en0": (500, 40), "en1": (100, 0)]) == [250, 20]); #expect(rate(["en0": (100, 0)], ["en0": (100, 0)]) == [0, 0], "连着，只是没在传")
        #expect(rate([:], [:]) == nil && rate(["en0": (100, 0)], [:]) == nil && rate([:], ["en0": (100, 0)]) == nil, "一块也没有，或者头一次见到，说不出是多少，不是 0")
        #expect(rate(["en0": (4_294_967_290, 0)], ["en0": (10, 0)]) == [8, 0]); #expect(rate(["en0": (900_000_000, 0), "en1": (0, 0)], ["en0": (10, 0), "en1": (100, 0)]) == [50, 0], "重置过的看着像绕了一圈，一秒 1.7 GB，不信")
        #expect(rate(["bridge0": (0, 0)], ["bridge0": (6_000_000_000, 0)]) == [3e9, 0], "雷雳网桥说不出自己多快，真的能这么快"); #expect(rate(["en0": (4_000_000_000, 0)], ["en0": (5_032_704, 0)], speed: 1e9) == [150e6, 0], "线够快，绕一圈也不冤枉它")
    }
    /// 设置里能选的，不管叫什么、是哪种，都得读得到。本机内部那块每台电脑都有
    @Test func 选了哪块网卡就读哪块() async {
        func names(_ only: String?) -> [String] { (many(32) { probe_read_links(only, $0, $1) } ?? []).map { text($0.name) } }
        #expect(names("lo0") == ["lo0"] && names("没有这块") == [] && !names(nil).contains("lo0"), "没选时不能带上它，不然本机的流量也算进去")
        let own = Run(), none = Run(); var p = Schedule(always: false, needs: [.basics]); p.interface = "lo0"; let a = own.start(p, Sources(network: { _ in nil })); p.interface = "没有这块"; let b = none.start(p, Sources(network: { _ in nil }))
        let s = socket(AF_INET, SOCK_DGRAM, 0); defer { close(s) }; var at = sockaddr_in(); at.sin_family = sa_family_t(AF_INET); at.sin_addr.s_addr = inet_addr("127.0.0.1"); at.sin_port = 9
        await until { withUnsafePointer(to: &at) { _ = $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(s, "x", 1, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }; return own.now.network.down ?? 0 > 0 }
        #expect(own.now.network.down ?? 0 > 0 && own.now.network.up ?? 0 > 0); await until { none.now.cpu.use != nil }; #expect(none.now.cpu.use != nil && none.now.network.down == nil && none.now.network.up == nil, "不在的写“—”，不写 0"); a.stop(); b.stop()
    }
}
