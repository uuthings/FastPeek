import Foundation
import Probe
import Testing
@testable import Core

/// 造几遍进程的原始数。4 个核，两遍隔 5 秒，一共 20 个核秒
private let me = ProcReader.me, root: UInt32 = 0
private func proc(_ pid: Int32, parent: Int32 = 1, user: UInt32 = me, started: Double = 50, name: String = "") -> probe_process {
    var p = probe_process(); p.pid = pid; p.parent = parent; p.user = user; p.started = started
    withUnsafeMutableBytes(of: &p.name) { $0.copyBytes(from: name.utf8.prefix(32)) }
    return p
}
private func use(_ cpu: Double, children: Double = 0, memory: Double = 0, read: Double = 0, written: Double = 0, energy: Double = 0) -> probe_process_usage {
    probe_process_usage(cpu: cpu, children: children, memory: memory, read: read, written: written, energy: energy)
}
private func tops(_ memory: [Int32: Double], threads: Int32 = 3) -> [Int32: probe_top_value] { Dictionary(uniqueKeysWithValues: memory.map { ($0, probe_top_value(pid: $0, threads: threads, memory: $1)) }) }
private func started(_ pid: Int32) -> Date { var p = probe_process(); return probe_find_process(pid, &p) ? Date(timeIntervalSince1970: p.started) : .distantPast }
private func pass(_ time: Double, busy: Double, _ list: [(probe_process, probe_process_usage?)]) -> ProcRaw {
    var r = ProcRaw(); r.time = time; r.list = list.map(\.0)
    for (p, u) in list { if let u { r.used[p.pid] = u } }
    // 从开机起一共忙了 busy 秒，平摊到 4 个核上，一秒 100 格
    r.ticks = (0..<4).map { _ in probe_core_ticks(user: UInt32(busy * 20), system: UInt32(busy * 5), idle: UInt32((time * 4 - busy) * 25)) }
    return r
}
/// 一遍一遍往里送。第一遍只记起点，后面每遍都该有数
private final class Passes {
    private var reader: ProcReader; private var isStarted = false
    init(_ r: ProcReader) { reader = r }
    func first(_ raw: ProcRaw) { #expect(!isStarted); isStarted = true; let p = reader.digest(raw); #expect(p == nil) }
    func next(_ raw: ProcRaw) throws -> Procs { let p = reader.digest(raw); return try #require(p) }
}
private func reader(_ paths: [Int32: String], listed: [Int32: ProcReader.Listed] = [:]) -> Passes { Passes(ProcReader(path: { paths[$0] }, owner: { _ in -1 }, listed: { listed[$0] })) }
private extension Procs {
    func named(_ s: String) -> Proc? { all.first { $0.name == s } }
    var cpu: Double { all.reduce(0) { $0 + ($1.cpu ?? 0) } }
}
private func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.01 } ?? false }

@Suite struct 算谁占了多少 {
    @Test func 加起来等于总占用() throws {
        let r = reader([10: "/Applications/甲.app/Contents/MacOS/甲", 11: "/Applications/甲.app/Contents/Frameworks/帮手.app/Contents/MacOS/帮手", 20: "/opt/bin/tool", 21: "/opt/bin/tool"])
        r.first(pass(100, busy: 100, [(proc(10), use(5)), (proc(11, parent: 10), use(1)), (proc(20), use(0)), (proc(21), use(0)), (proc(2, user: root), nil), (proc(1, parent: 0, user: root, started: 3), nil)]))
        let p = try r.next(pass(105, busy: 108, [(proc(10), use(7, memory: 300)), (proc(11, parent: 10), use(8.0 - 6, memory: 200)), (proc(20), use(0.5)), (proc(21), use(0.5)), (proc(2, user: root), nil), (proc(1, parent: 0, user: root, started: 3), nil)]))
        #expect(p.count == 6)
        #expect(near(p.named("甲")?.cpu, 15)); #expect(p.named("甲")?.memory == 500); #expect(p.named("甲")?.id == 10); #expect(p.named("甲")?.seconds == 9); #expect(p.named("甲")?.children.map(\.id) == [10, 11])
        #expect(near(p.named("tool")?.cpu, 5)); #expect(p.named("tool")?.children.count == 2)
        // 总共忙 8 秒是 40%，看得见的 20%，剩下的都写成“系统”
        let rest = try #require(p.all.first { $0.id == 0 }); #expect(near(rest.cpu, 20)); #expect(rest.isSystem); #expect(near(p.cpu, 40)); #expect(rest.started == Date(timeIntervalSince1970: 3), "跟着开机，和 1 号进程同时起来")
    }
    @Test func 一个进程的软件没有下一层() throws {
        let r = reader([10: "/opt/bin/tool"]); r.first(pass(100, busy: 0, [(proc(10), use(0))]))
        #expect(try r.next(pass(105, busy: 1, [(proc(10), use(1))])).named("tool")?.children.isEmpty == true)
    }
    @Test func 速度是两遍的差除以隔了多久() throws {
        let r = reader([10: "/opt/bin/tool"]); var a = pass(100, busy: 0, [(proc(10), use(0, read: 1000, written: 500, energy: 10))]), b = pass(105, busy: 1, [(proc(10), use(1, read: 6000, written: 500, energy: 20))])
        a.traffic = nil; b.traffic = ([10: 2500], 5); r.first(a); let p = try #require(try r.next(b).named("tool"))
        #expect(p.read == 1000); #expect(p.write == 0); #expect(p.watts == 2); #expect(p.net == 500)
    }
    /// 系统半秒没回话，这一遍就没有流量，没报的留到下一遍一起给，那是两遍的
    @Test func 有一遍没读到流量_下一遍的网速不翻倍() throws {
        let r = reader([10: "/opt/bin/tool"]); func at(_ t: Double, _ traffic: Traffic.Took?) -> ProcRaw { var x = pass(t, busy: 0, [(proc(10), use(0))]); x.traffic = traffic; return x }
        r.first(at(100, nil)); #expect(try r.next(at(105, ([10: 5e6], 5))).named("tool")?.net == 1e6); #expect(try r.next(at(110, nil)).named("tool")?.net == nil); #expect(try r.next(at(115, ([10: 10e6], 10))).named("tool")?.net == 1e6)
    }
    @Test func 进程号给了别人就重新算() throws {
        var paths: [Int32: String] = [10: "/opt/bin/old"]; nonisolated(unsafe) let look: (Int32) -> String? = { _ in paths[10] }
        let r = Passes(ProcReader(path: look, owner: { _ in -1 }, listed: { _ in nil })); r.first(pass(100, busy: 0, [(proc(10, started: 50), use(90))])); paths[10] = "/opt/bin/new"
        let p = try r.next(pass(105, busy: 2, [(proc(10, started: 103), use(1))])); #expect(near(p.named("new")?.cpu, 5)); #expect(p.named("old") == nil)
    }
    /// 启动脚本准备好以后，exec 成真正的程序：进程号、启动的时刻都没变
    @Test func 换成了别的程序_名字和归属跟着换() throws {
        nonisolated(unsafe) var path: String? = "/bin/bash"; let r = Passes(ProcReader(path: { _ in path }, owner: { _ in -1 }, listed: { _ in nil })); r.first(pass(100, busy: 0, [(proc(10, name: "bash"), use(1))]))
        #expect(try r.next(pass(105, busy: 1, [(proc(10, name: "bash"), use(2))])).named("bash")?.path == "/bin/bash")
        // 正在换的那一下查不到路径，先写短名字，不能就此记住
        path = nil; #expect(try r.next(pass(110, busy: 2, [(proc(10, name: "main"), use(3))])).named("main")?.path == nil)
        path = "/Applications/甲.app/Contents/MacOS/main"; let p = try r.next(pass(115, busy: 3, [(proc(10, name: "main"), use(4))])); #expect(p.named("甲")?.id == 10 && p.named("bash") == nil && p.named("main") == nil); #expect(near(p.named("甲")?.cpu, 5), "CPU 接着算")
    }
}

@Suite struct 短命的子进程 {
    private let paths: [Int32: String] = [10: "/opt/bin/make", 11: "/opt/bin/shell", 12: "/opt/bin/cc"]
    @Test func 没被看见过的算在开它的那个头上() throws {
        let r = reader(paths); r.first(pass(100, busy: 0, [(proc(10), use(1, children: 4))]))
        let p = try r.next(pass(105, busy: 5, [(proc(10), use(1, children: 7))])); #expect(near(p.named("make")?.cpu, 15)); #expect(near(p.all.first { $0.id == 0 }?.cpu, 10))
    }
    @Test func 看见过的只补最后那一段() throws {
        let r = reader(paths); r.first(pass(100, busy: 0, [(proc(10), use(1)), (proc(12, parent: 10), use(2))]))
        // 它一共用了 2.6 秒，前 2 秒上一遍就在，这一遍只有 0.6 秒
        #expect(near(try r.next(pass(105, busy: 5, [(proc(10), use(1, children: 2.6))])).named("make")?.cpu, 3))
    }
    @Test func 隔了一代也找得到() throws {
        let r = reader(paths); r.first(pass(100, busy: 0, [(proc(10), use(0)), (proc(11, parent: 10), use(1, children: 1)), (proc(12, parent: 11), use(2))]))
        #expect(near(try r.next(pass(105, busy: 5, [(proc(10), use(0, children: 5))])).named("make")?.cpu, 5))
    }
    @Test func 不会超过真的忙过的() throws {
        // 开了一天的子进程是别的用户的，退出时一下子冒出几百秒
        let r = reader(paths); r.first(pass(100, busy: 0, [(proc(10), use(0))]))
        let p = try r.next(pass(105, busy: 4, [(proc(10), use(1, children: 500))])); #expect(near(p.named("make")?.cpu, 20)); #expect(near(p.cpu, 20))
    }
}

@Suite struct 系统进程 {
    private let paths: [Int32: String] = [2: "/usr/libexec/daemon", 10: "/opt/bin/tool"]
    @Test func 启动过两次才列出来() throws {
        let r = reader(paths); let list = { (t: Double) in [(proc(2, user: root), probe_process_usage?.none), (proc(10), use(t))] }
        var a = pass(100, busy: 0, list(0)), b = pass(105, busy: 4, list(1)), c = pass(110, busy: 8, list(2)); a.seconds = nil; b.seconds = [2: 30, 10: 1]; c.seconds = [2: 32, 10: 2]; c.top = tops([0: 1000, 2: 700])
        r.first(a); let one = try r.next(b); #expect(one.named("daemon") == nil); #expect(near(one.all.first { $0.id == 0 }?.cpu, 15))
        let two = try r.next(c), d = try #require(two.named("daemon")); #expect(near(d.cpu, 10)); #expect(d.isSystem); #expect(d.memory == 700 && d.threads == 3 && d.seconds == 32); #expect(d.read == nil); #expect(d.watts == nil)
        let rest = two.all.first { $0.id == 0 }; #expect(near(rest?.cpu, 5)); #expect(rest?.memory == 1000); #expect(near(two.cpu, 20))
        // 自己的进程，线程数看详情时才问
        #expect(two.named("tool")?.threads == nil && two.named("tool")?.seconds == 2)
    }
    @Test func 自己名下的系统服务也不给退() throws {
        let r = reader([10: "/usr/libexec/agent", 11: "/bin/zsh"]); let l = [(proc(10), use(0) as probe_process_usage?), (proc(11), use(0))]
        r.first(pass(100, busy: 0, l)); let p = try r.next(pass(105, busy: 1, l)); #expect(p.named("agent")?.isSystem == true); #expect(p.named("zsh")?.isSystem == false)
    }
    @Test func 同一个工具自己的和系统的分开() throws {
        let r = reader([10: "/bin/zsh", 11: "/bin/zsh"]); let l = [(proc(10), use(0) as probe_process_usage?), (proc(11, user: root), nil)]
        var a = pass(100, busy: 0, l), b = pass(105, busy: 1, l); a.seconds = [11: 1]; b.seconds = [11: 1]; r.first(a); #expect(try r.next(b).all.count { $0.name == "zsh" } == 2)
    }
}

@Suite struct GPU算给谁 {
    private func gpu(_ all: [(UInt64, Int32, Double)], busy: Double?) -> (Double) -> ProcRaw {
        { t in var r = pass(t, busy: 0, [(proc(10), use(0))]); r.gpu = all.map { probe_gpu_client(id: $0.0, pid: $0.1, seconds: $0.2) }; r.gpuBusy = busy; return r }
    }
    @Test func 一个进程的几个客户加起来_剩下的是系统() throws {
        let r = reader([10: "/opt/bin/tool"]); r.first(gpu([(1, 10, 1), (2, 10, 2), (3, 99, 5)], busy: nil)(100))
        // 第 2 个客户关了，第 4 个是新的
        let p = try r.next(gpu([(1, 10, 2), (4, 10, 0.5), (3, 99, 6)], busy: 55)(105)); #expect(near(p.named("tool")?.gpu, 30)); #expect(near(p.all.first { $0.id == 0 }?.gpu, 25))
    }
    @Test func 没读到就是空的() throws {
        let r = reader([10: "/opt/bin/tool"]); r.first(gpu([], busy: nil)(100)); let p = try r.next(gpu([], busy: nil)(105)); #expect(p.all.allSatisfy { $0.gpu == nil })
    }
}

@Suite struct 归到哪个软件 {
    @Test(arguments: [
        ("/Applications/甲.app/Contents/MacOS/甲", nil, "/Applications/甲.app"),
        ("/Applications/甲.app/Contents/Frameworks/F.framework/Versions/1/Helpers/帮手.app/Contents/MacOS/帮手", nil, "/Applications/甲.app"),
        ("/Users/x/Library/Application Support/乙/乙.app/Contents/MacOS/乙", nil, "/Users/x/Library/Application Support/乙/乙.app"),
        // 放在别的软件里、自己也是个软件
        ("/Applications/甲.app/Contents/Developer/Applications/丙.app/Contents/MacOS/丙", nil, "/Applications/甲.app/Contents/Developer/Applications/丙.app"),
        // 软件里带的编译器：软件自己在用，和在终端里用
        ("/Applications/甲.app/Contents/Developer/usr/bin/cc", "/Applications/甲.app/Contents/MacOS/甲", "/Applications/甲.app"),
        ("/Applications/甲.app/Contents/Developer/usr/bin/cc", "/Applications/终端.app/Contents/MacOS/终端", "/Applications/甲.app/Contents/Developer/usr/bin/cc"),
        // 系统的网页内容进程归用着它的浏览器；没人用的归自己
        ("/System/Library/Frameworks/W.framework/XPCServices/W.xpc/Contents/MacOS/W", "/Applications/甲.app/Contents/MacOS/甲", "/Applications/甲.app"),
        ("/System/Library/Frameworks/W.framework/XPCServices/W.xpc/Contents/MacOS/W", nil, "/System/Library/Frameworks/W.framework/XPCServices/W.xpc/Contents/MacOS/W"),
        ("/opt/bin/tool", "/Applications/甲.app/Contents/MacOS/甲", "/opt/bin/tool"),
    ] as [(String, String?, String)]) func 路径(_ path: String, _ owner: String?, _ home: String) { #expect(ProcReader.home(path) { owner } == home) }
    @Test func 主程序是登记过的那个() throws {
        // 10 是先开的帮手，也放在 Contents/MacOS 里；12 登记过，可是套在里面一层
        let r = reader([10: "/Applications/甲.app/Contents/MacOS/watch", 11: "/Applications/甲.app/Contents/MacOS/main", 12: "/Applications/甲.app/Contents/MacOS/帮手.app/Contents/MacOS/帮手"], listed: [11: ("甲的中文名", "test.a"), 12: ("帮手", "test.b")])
        let l = [10, 11, 12].map { (proc($0, started: Double($0)), use(0) as probe_process_usage?) }; r.first(pass(100, busy: 0, l))
        var p = try #require(try r.next(pass(105, busy: 0, l)).all.first { $0.id != 0 }); #expect(p.id == 11); #expect(p.name == "甲的中文名"); #expect(p.bundleID == "test.a"); #expect(p.children.map(\.id) == [11, 10, 12])
        // 主程序没了，名字留着，帮手按先后排
        p = try #require(try r.next(pass(110, busy: 0, [l[0], l[2]])).all.first { $0.id != 0 }); #expect(p.id == 10); #expect(p.name == "甲的中文名")
    }
    @Test func 没登记的用文件名() throws {
        let r = reader([10: "/Applications/甲.app/Contents/MacOS/main"]), l = [(proc(10), use(0) as probe_process_usage?)]; r.first(pass(100, busy: 0, l)); #expect(try r.next(pass(105, busy: 0, l)).named("甲")?.id == 10)
    }
    /// 10 是常驻的，11 是套在里面的大窗口，20 和 21 是它俩启动的，31 是用户自己在终端里开的
    @Test(arguments: [10, 11] as [Int32]) func 自己启动的算自己的(_ own: Int32) throws {
        let paths: [Int32: String] = [10: "/Applications/甲.app/Contents/MacOS/甲", 11: "/Applications/甲.app/Contents/Helpers/窗口.app/Contents/MacOS/窗口", 20: "/usr/bin/top", 21: "/bin/ps", 30: "/bin/zsh", 31: "/usr/bin/top"]
        let r = Passes(ProcReader(path: { paths[$0] }, owner: { _ in -1 }, listed: { _ in nil }, own: own))
        let l = [proc(10, started: 1), proc(11, started: 2), proc(20, parent: 10, user: root, started: 3), proc(21, parent: 11, user: root, started: 4), proc(30, started: 1), proc(31, parent: 30, user: root, started: 5)]
        var a = pass(100, busy: 0, l.map { ($0, $0.user == me ? use(0) : nil) }), b = pass(105, busy: 4, l.map { ($0, $0.user == me ? use(0.2) : nil) })
        a.seconds = [20: 0, 21: 0, 31: 0]; b.seconds = [20: 1, 21: 0.4, 31: 2]; r.first(a); let p = try r.next(b)
        let we = try #require(p.named("甲")); #expect(we.children.map(\.id) == [10, 11, 20, 21]); #expect(near(we.cpu, 9)); #expect(!we.isSystem)
        #expect(p.all.filter { $0.name == "top" }.map(\.id) == [31]); #expect(near(p.named("top")?.cpu, 10)); #expect(p.named("ps") == nil)
    }
    @Test func 版本号不当名字() { #expect(ProcReader.fileName("/Users/x/.local/tool/versions/2.1.0") == "tool"); #expect(ProcReader.fileName("/usr/bin/python3.12") == "python3.12"); #expect(ProcReader.fileName("/usr/bin/ps") == "ps") }
    @Test func 系统给的文字() {
        var v = [probe_process_value](repeating: probe_process_value(), count: 8)
        #expect(probe_parse_ps("    1   3:04.50\n  345   0:00.02\n   78 1-02:03:04\n", &v, 8) == 3); #expect(v[0].pid == 1 && near(v[0].value, 184.5)); #expect(near(v[1].value, 0.02)); #expect(v[2].value == 93784)
        var t = [probe_top_value](repeating: probe_top_value(), count: 8)
        #expect(probe_parse_top("Processes: 3 total\nPhysMem: 31G used\n\nPID   MEM   #TH\n0     123M+ 840/12\n77    1.5G  5+\n8     640K- 1\n9     1M\n10    2B    7\n", &t, 8) == 5)
        #expect(t[0].pid == 0 && t[0].memory == 123 * 1048576 && t[1].memory == 1.5 * 1073741824 && t[2].memory == 640 * 1024 && t[4].memory == 2); #expect(t.prefix(5).map(\.threads) == [840, 5, 1, 0, 7])
        #expect(probe_parse_ps("", &v, 8) == 0); #expect(probe_parse_top("没有表头", &t, 8) == 0)
        #expect(probe_parse_battery_health("{ \"sppower_battery_health\" : \"Good\",\n \"sppower_battery_health_maximum_capacity\" : \"84%\" }") == 84); #expect(probe_parse_battery_health("{ \"sppower_battery_health_maximum_capacity\" : \"\" }").isNaN)
    }
}

@Suite struct 退出进程 {
    private func child() throws -> (Process, Proc) {
        let p = Process(); p.executableURL = URL(filePath: "/bin/sleep"); p.arguments = ["30"]; try p.run()
        var x = Proc(id: p.processIdentifier, name: "sleep"); x.path = "/bin/sleep"; x.started = started(p.processIdentifier); return (p, x)
    }
    @Test func 收到信号就退() throws { let (p, x) = try child(); #expect(ProcControl.quit(x)); p.waitUntilExit(); #expect(p.terminationReason == .uncaughtSignal); #expect(p.terminationStatus == SIGTERM) }
    @Test func 强制是另一个信号() throws { let (p, x) = try child(); #expect(ProcControl.forceQuit(x)); p.waitUntilExit(); #expect(p.terminationStatus == SIGKILL) }
    @Test func 进程号给了别人就不动() throws { var (p, x) = try child(); x.started = x.started! - 5; #expect(!ProcControl.quit(x)); #expect(p.isRunning); p.terminate() }
    @Test func 系统的和自己不给退() {
        var own = Proc(id: getpid(), name: "自己"); own.started = started(getpid()); #expect(!ProcControl.canQuit(own))
        var other = Proc(id: 1, name: "launchd"); #expect(!ProcControl.canQuit(other)); other = Proc(id: 0, name: "系统"); #expect(!ProcControl.canQuit(other))
    }
}
