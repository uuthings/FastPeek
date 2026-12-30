import Foundation
import Probe
import Testing
@testable import Core

@Suite struct 多久读一次 {
    @Test func 常驻程序没人看也读全部() {
        let s = Schedule(); #expect(s.every(.use) == 1); #expect(s.every(.sensors) == 3); #expect(s.every(.procs) == 5); #expect(s.every(.status) == 5); #expect(s.every(.space) == 60); #expect(s.every(.ping) == 10)
        // 贵的要有人看才读
        #expect(s.every(.top) == nil); #expect(s.every(.frames) == nil); #expect(s.every(.publicIP) == nil); #expect(s.beat() == 1)
    }
    @Test func 正看着的读得勤() {
        let s = Schedule(needs: [.basics, .sensors, .procs, .ping, .systemMemory, .frameRate])
        #expect(s.every(.sensors) == 1); #expect(s.every(.procs) == 2); #expect(s.every(.ping) == 1); #expect(s.every(.top) == 60); #expect(s.every(.frames) == 1)
    }
    /// “刷新”页上写着的，就得是真的。一拍一拍地醒，不是一拍的整数倍就要等到下一拍：省电档以前写 10 秒，其实 12 秒才读一遍
    @Test func 写多少秒就是多少秒() throws {
        for p in Pace.allCases {
            var s = Schedule(); s.pace = p; let x = p.seconds; #expect(([.use, .sensors, .procs, .status, .ping] as [Job]).map { s.every($0) } == [x.use, x.sensors, x.procs, x.status, x.ping])
            for dark in [false, true] { s.dark = dark; let beat = try #require(s.beat()) as Double; for j in Job.allCases { if let e = s.every(j) { #expect(e.truncatingRemainder(dividingBy: beat) == 0, "\(p) 档的 \(j)") } } }
        }
    }
    @Test func 大窗口没人看就一样不读() { let s = Schedule(always: false); #expect(s.beat() == nil); #expect(Job.allCases.allSatisfy { s.every($0) == nil }) }
    @Test func 大窗口只读正在看的() {
        let s = Schedule(always: false, needs: [.procs]); #expect(s.every(.procs) == 2); #expect(s.every(.use) == nil); #expect(s.every(.sensors) == nil); #expect(s.beat() == 2)
    }
    @Test func 用电池时降一档_正看着的不降() {
        var s = Schedule(); #expect(s.every(.use, unplugged: true) == 3); #expect(s.beat(unplugged: true) == 3)
        s.needs = [.basics]; #expect(s.every(.use, unplugged: true) == 1); s.needs = []; s.slowOnBattery = false; #expect(s.every(.use, unplugged: true) == 1)
    }
    @Test func 黑屏时比哪一档都慢_面板开着也不管() {
        for p in Pace.allCases { for unplugged in [false, true] {
            var x = Settings(); x.pace = p; let lit = Schedule(x, needs: [], always: true), dark = Schedule(x, needs: [.basics, .sensors, .procs, .ping, .frameRate, .systemMemory], always: true, dark: true)
            for j in Job.allCases { if let slow = dark.every(j, unplugged: unplugged) { #expect(slow >= lit.every(j, unplugged: unplugged)!) } else { #expect(lit.every(j) == nil) } }
            #expect(dark.beat() == 5, "慢过 10 秒，历史就当成电脑睡着了")
        } }
    }
    @Test func 暂停的是常驻的那份() { var s = Schedule(needs: [.basics]); s.paused = true; #expect(s.beat() == nil); s.always = false; #expect(s.every(.use) == 1) }
    @Test func 关掉的类别不读() {
        var s = Schedule(needs: [.basics, .frameRate, .ping]); s.off = [.gpu, .network, .disk, .memory]
        #expect(s.every(.frames) == nil); #expect(s.every(.ping) == nil); #expect(s.every(.space) == nil); #expect(s.every(.health) == nil); #expect(s.every(.speed) == nil); #expect(s.every(.use) == 1)
        // 内存读写和神经引擎读写是一起读的，两类都关了才停
        s.off = [.memory]; #expect(s.every(.speed) != nil); s.off = [.gpu]; #expect(s.every(.speed) != nil)
        // 传感器这一下里还有 CPU 频率和整机功率，都关了才停
        s.off = [.temperature]; #expect(s.every(.sensors) != nil); s.off = [.temperature, .cpu, .gpu, .battery]; #expect(s.every(.sensors) == nil)
    }
    @Test func 从设置来() {
        var x = Settings(); x.greeted = true; x.pace = .live; x.ping = .custom; x.publicIP = .hourly
        var s = Schedule(x, needs: [], always: true); #expect(s.every(.procs) == 2); #expect(s.every(.ping) == nil); #expect(s.every(.publicIP) == 3600)
        x.pingAddress = "example.com"; s = Schedule(x, needs: [], always: true); #expect(s.ping == "example.com"); #expect(s.every(.ping) == 5)
    }
    @Test func 没点好了之前不连外面() {
        var x = Settings(); x.publicIP = .hourly; #expect(!x.greeted, "新装的还没点过"); let all: Set<Feed.Need> = [.basics, .sensors, .procs, .ping, .systemMemory, .frameRate]
        for always in [true, false] {
            let shy = Schedule(x, needs: all, always: always); x.greeted = true; let open = Schedule(x, needs: all, always: always); x.greeted = false
            #expect(shy.every(.ping) == nil && shy.every(.publicIP) == nil); #expect(open.every(.ping) == 1 && open.every(.publicIP) == (always ? 3600 : nil))
            for j in Job.allCases where j != .ping && j != .publicIP { #expect(shy.every(j) == open.every(j), "\(j) 不联网，照读") }
        }
    }
}

@Suite struct 信不信得过 {
    @Test func 核闲着时的假温度() { #expect(Trust.sensor(5.1, .temperature, isChip: true) == nil); #expect(Trust.sensor(5.1, .temperature) == 5.1); #expect(Trust.sensor(48, .temperature, isChip: true) == 48) }
    @Test func 超出范围的() {
        #expect(Trust.sensor(129, .temperature) == nil); #expect(Trust.sensor(0, .temperature) == nil); #expect(Trust.sensor(.nan, .voltage) == nil); #expect(Trust.sensor(900, .power) == nil); #expect(Trust.sensor(-3, .current) == -3)
        #expect(Trust.percent(100.4) == 100); #expect(Trust.percent(130) == nil); #expect(Trust.percent(.nan) == nil); #expect(Trust.positive(0, below: 500) == nil); #expect(Trust.amount(0) == 0); #expect(Trust.amount(-1) == nil)
    }
    @Test func 假的物理地址() { #expect(Trust.hardwareAddress("02:00:00:00:00:00") == nil); #expect(Trust.hardwareAddress("") == nil); #expect(Trust.hardwareAddress("00:00:5e:00:53:01") == "00:00:5e:00:53:01") }
    @Test func 一分钟一点不动就是停了() {
        var s = Stuck(); #expect(s.pass("a", 40, at: 0) == 40); #expect(s.pass("a", 40, at: 59) == 40); #expect(s.pass("a", 40, at: 60) == nil); #expect(s.pass("a", 40, at: 500) == nil)
        #expect(s.pass("a", 40.1, at: 501) == 40.1); #expect(s.pass("a", 40.1, at: 510) == 40.1)
        // 没插东西的口子电流一直是 0，是真的
        #expect(s.pass("b", 0, at: 0) == 0); #expect(s.pass("b", 0, at: 999) == 0)
    }
    @Test func 延迟抖动丢包() {
        var p = PingLog(); p.add(nil); p.add(nil); p.add(nil); #expect(p.ping == nil); #expect(p.loss == nil); #expect(!p.isDown, "从来没通过，可能是这个网络不让 ping")
        p = PingLog(); for v in [10.0, 14, 12, 12] { p.add(v) }; #expect(p.ping == 12); #expect(p.jitter == 2); #expect(p.loss == 0)
        p.add(nil); #expect(p.ping == 12); #expect(p.loss == 20); #expect(p.misses == 1); p.add(nil); #expect(!p.isDown); p.add(nil); #expect(p.isDown); #expect(p.ping == nil); p.add(9); #expect(!p.isDown); #expect(p.ping == 9)
        for _ in 0..<30 { p.add(9) }; #expect(p.loss == 0)
    }
}

@Suite struct 认名字 {
    @Test(arguments: [("CPU performance core 3", "性能核 3"), ("CPU efficiency core 1", "能效核 1"), ("CPU super core 12", "超级核 12"), ("GPU 2", "GPU 2"), ("GPU", "GPU"), ("GPU heatsink", "GPU 散热片"), ("GPU High side", "GPU"), ("Airflow left", "左风道"), ("Airport", "无线网卡"), ("NAND", "硬盘"), ("Disk 0 (A)", "硬盘 0 A"),
        ("Battery 1", "电池 1"), ("System Total", "整机"), ("DC In Rail Power", "电源输入"), ("12V rail", "12V 供电"), ("Display Backlight", "屏幕背光"), ("Display", "屏幕"), ("Thunderbolt Left", "左雷雳口"), ("Thunderbolt right", "右雷雳口"), ("Memory Total", "内存"), ("Something new", "Something new")])
    func 传感器(_ english: String, _ chinese: String) {
        #expect(SensorNames.chinese(english).name == chinese)
        #expect(SensorNames.shown(chinese) == chinese) // 拆开翻再拼回来，中文里一个字也不能变
    }
    @Test func 顺序照清单() {
        let all = ["DC In", "Battery 1", "GPU heatsink", "Something new", "CPU performance core 1", "Airflow left", "12V rail", "CPU efficiency core 1", "GPU 1", "NAND"].map { SensorNames.chinese($0) }
        #expect(all.sorted { $0.order < $1.order }.map(\.name) == ["能效核 1", "性能核 1", "GPU 1", "GPU 散热片", "左风道", "硬盘", "电池 1", "电源输入", "12V 供电", "Something new"])
    }
    @Test func 每个有名字的都有用途() {
        for (n, k) in [("能效核 1", Sensor.Kind.temperature), ("GPU 散热片", .temperature), ("左风道", .temperature), ("电源输入", .voltage), ("左雷雳口", .current), ("整机", .power)] { #expect(Sensor(id: "TEST", kind: k, name: n, value: 1).purpose != nil, "\(n)") }
        #expect(Sensor(id: "GPU 散热片", kind: .temperature, name: "GPU 散热片", value: 1).purpose == nil); #expect(Sensor(id: "a", kind: .temperature, name: "GPU 散热片", value: 1).purpose != Sensor(id: "a", kind: .temperature, name: "GPU 1", value: 1).purpose)
    }
    @Test func 对照表里的都认得() {
        // 没换成中文的只该是写着电压的那几路供电
        let smc = SMC(unnamed: false); for s in smc?.sensors() ?? [] { #expect(s.name.unicodeScalars.contains { $0.value > 0x2E80 } || s.name.hasPrefix("GPU") || s.name.hasPrefix("CPU"), "\(s.name)") }
    }
    @Test(arguments: [("MacBook Pro (16-inch, 2023)", "MacBook Pro 16", "2023"), ("Mac mini (2024)", "Mac mini", "2024"), ("MacBook Air (13-inch, M4, 2025)", "MacBook Air 13", "2025"), ("Mac Studio", "Mac Studio", nil), ("", "", nil)] as [(String, String, String?)])
    func 机型(_ full: String, _ short: String, _ year: String?) { #expect(Machine.short(full) == short); #expect(Machine.year(full) == year) }
    /// 真的读这台电脑。M5 以后性能核的可能读不到，读到的不能离谱，也不能把两种核弄反
    @Test func 最快频率() {
        let c = Machine.topClocks, m = Machine.read(); #expect(c.cores.values.allSatisfy { (1500...8000).contains($0) } && (800...4000).contains(c.gpu ?? 0), "\(c)")
        #expect((c.cores[.efficiency] != nil) == (m.efficiencyCores > 0) && (c.cores[.superb] != nil) == (m.superCores > 0)); if m.performanceCores == 0 { #expect(c.cores[.performance] == nil) }
        if let e = c.cores[.efficiency], let p = c.cores[.performance] { #expect(e < p) }; if let p = c.cores[.performance], let s = c.cores[.superb] { #expect(p < s) }
    }
    @Test func 这台电脑有没有电池_每个核是哪种() {
        let m = Machine.read(); #expect(m.hasBattery == (Battery.read() != nil)); #expect(m.kinds.count == m.cores && m.cores == ProcessInfo.processInfo.processorCount && m.layout == m.kinds)
        for (k, n) in [(CPU.Kind.efficiency, m.efficiencyCores), (.performance, m.performanceCores), (.superb, m.superCores)] { #expect(m.kinds.count { $0 == k } == n) }
    }
}

@Suite struct 外面放哪块盘 {
    private func disk(_ chosen: String?, plugged: Bool = true) -> Snapshot {
        var s = Snapshot(); s.disk.volumes = [.init(name: "Macintosh HD", path: "/", total: 1000e9, free: 250e9)] + (plugged ? [.init(name: "外接盘", path: "/Volumes/外接盘", total: 4000e9, free: 400e9, isInternal: false)] : [])
        s.disk.chosen = chosen; return s
    }
    @Test func 选了哪块就是哪块_拔掉先用系统盘() {
        let path = "/Volumes/外接盘"; #expect(disk(nil).disk.main?.path == "/"); #expect(disk(path).disk.main?.path == path && disk(path)[.diskFree].text == "400 GB" && disk(path)[.diskUsed].text == "90%")
        #expect(disk(path, plugged: false).disk.main?.path == "/" && disk(path, plugged: false)[.diskUsed].text == "75%"); #expect(disk(path).disk.system?.path == "/"); #expect(Disk().main == nil && Disk().system == nil)
    }
    @Test func 设置里选的传得到采集() { var s = Settings(); s.disk = "/Volumes/外接盘"; #expect(Schedule(s, needs: [], always: true).disk == s.disk); #expect(Schedule(s, needs: [], always: true) != Schedule(Settings(), needs: [], always: true)) }
}

@Suite struct 公网地址 {
    @Test func 两家的回答() {
        let a = PublicIP.trace("fl=1\nh=www.example.com\nip=192.0.2.7\nts=1.2\nloc=JP\ntls=TLSv1.3\n"); #expect(a?.address == "192.0.2.7"); #expect(a?.country == "JP")
        #expect(PublicIP.trace("ip=2001:db8::1\nloc=XX\n")?.address == "2001:db8::1"); #expect(PublicIP.trace("ip=2001:db8::1\nloc=XX\n")?.country == nil)
        let b = PublicIP.ipip("当前 IP：192.0.2.9  来自于：中国 上海 上海  电信\n"); #expect(b?.address == "192.0.2.9"); #expect(b?.country == "中国")
    }
    @Test func 被带去登录页时不当真() { #expect(PublicIP.trace("<html><body>请先登录</body></html>") == nil); #expect(PublicIP.trace("ip=不是地址\nloc=CN") == nil); #expect(PublicIP.ipip("<html>403</html>") == nil) }
}

@Suite struct 自检 {
    @Test func 不写出地址和名字() {
        var s = Snapshot(); s.network.interface = "en0"; s.network.kind = .wifi; s.network.address = "192.0.2.7"; s.network.hardwareAddress = "02:00:00:aa:bb:cc"; s.network.router = "192.0.2.1"; s.network.dns = ["192.0.2.53"]; s.network.publicAddress = "198.51.100.4"
        var w = Network.WiFi(); w.name = "家里的网"; s.network.wifi = w; s.accessories = [Accessory(id: "x", name: "某人的键盘", percent: 70)]
        let all = SelfCheck.rows(s, Procs(), Machine(), hasSerial: true).map(\.text).joined(separator: "\n")
        for secret in ["192.0.2", "198.51", "aa:bb", "家里的网", "某人"] { #expect(!all.contains(secret), "\(secret)") }
    }
    @Test func 没有的部件不算坏() {
        let rows = SelfCheck.rows(Snapshot(), Procs(), Machine()), n = SelfCheck.count(rows); #expect(n.good == 0); #expect(n.all < rows.count)
        #expect(rows.first { $0.name == L("电池健康") }?.state == .absent); #expect(rows.first { $0.name == L("总占用") }?.state == .bad)
    }
    /// 读得到、只是这几秒没人用，不能写成“系统未提供”
    @Test func 没有软件在用也算读到了() {
        var x = Proc(id: 1, name: "甲"); x.cpu = 0.5; x.memory = 1e6; x.watts = 0.1; var p = Procs(); p.count = 1
        func rows() -> [SelfCheck.Row] { p.all = [x]; let r = SelfCheck.rows(Snapshot(), p, Machine()); return [L("GPU 占用最高"), L("网络占用最高"), L("读写最高")].compactMap { n in r.first { $0.name == n } } }
        #expect(rows().map(\.state) == [.bad, .bad, .bad], "读不到才算坏")
        x.gpu = 0; x.net = 0; x.read = 0; x.write = 0; #expect(rows().map(\.state) == [.good, .good, .good]); #expect(rows().map(\.text) == [L("没有软件使用 GPU"), L("没有软件使用网络"), L("没有软件读写磁盘")])
        x.gpu = 3; x.net = 10; x.read = 10; #expect(rows().map(\.text) == [String](repeating: L("%d 个软件", 1), count: 3))
    }
    /// GPU 整段都歇着，就没有频率可说
    @Test func GPU闲着没有频率不算坏() {
        func row(_ use: Double?) -> SelfCheck.Row? { var s = Snapshot(); s.gpu.use = use; return SelfCheck.rows(s, Procs(), Machine()).first { $0.group == "GPU" && $0.name == L("频率") } }
        #expect(row(0)?.state == .good && row(0)?.text == L("空闲，无频率")); #expect(row(3)?.state == .bad); #expect(row(nil)?.state == .bad)
    }
    @Test func 核的温度都是假的那一阵不算坏() {
        var s = Snapshot(); s.cpu.cores = [CPU.Core(kind: .performance, use: 5), CPU.Core(kind: .performance, use: 5)]
        func state(_ v: [Double?]) -> SelfCheck.State? { s.sensors = v.enumerated().map { Sensor(id: "T\($0)", kind: .temperature, name: "性能核 \($0 + 1)", value: $1) }; return SelfCheck.rows(s, Procs(), Machine()).first { $0.name == L("每个核的温度") }?.state }
        #expect(state([nil, nil]) == .good); #expect(state([]) == .bad); #expect(state([60, 61]) == .bad, "传感器有数，却没有一个对上核")
    }
    /// 权限是给常驻程序的，自检在大窗口里跑，自己读不到
    @Test func 要授权的两样听常驻程序的() {
        var s = Snapshot(), a = AgentState(); s.network.interface = "en0"; s.network.kind = .wifi; s.network.wifi = Network.WiFi()
        func state() -> [SelfCheck.State?] { let r = SelfCheck.rows(s, Procs(), Machine(), agent: a); return [L("Wi‑Fi 名称"), L("到路由器的延迟")].map { n in r.first { $0.name == n }?.state } }
        #expect(state() == [.locked(.location), .locked(.localNetwork)]); a.localNetwork = .denied; #expect(state() == [.locked(.location), .locked(.localNetwork)])
        a.hasWiFiName = true; #expect(state() == [.good, .locked(.localNetwork)]); a.localNetwork = .allowed; #expect(state() == [.good, .good])
        // “定位”给了还是没有，就不是差权限，别再叫他去允许
        a.hasWiFiName = false; a.location = .denied; #expect(state() == [.locked(.location), .good]); a.location = .allowed; #expect(state() == [.bad, .good])
        // 拔了网，这两样本来就没有
        s.network = Network(); #expect(state() == [.absent, .absent])
    }
    @Test func 点了自检就全都查() {
        var x = Settings(); x.off = Set(Topic.allCases); x.paused = true; let s = Schedule(SelfCheck.full(x), needs: [.basics, .sensors, .procs, .systemMemory, .frameRate, .ping], always: true)
        #expect(Job.allCases.filter { s.every($0) == nil } == [.publicIP], "公网地址要连外面的网站，另外点")
    }
}

/// 真的在这台电脑上读。虚拟机里没有传感器和电池，所以只看一定有的
@MainActor @Suite(.serialized) struct 真的跑起来 {
    @Test func 开起来就有数_停了就没有() async {
        let feed = Feed(), s = Sampler(feed: feed, always: true), page = NSObject(); var n = 0; feed.on(.tick, page) { n += 1 }
        s.start(); await until { feed.now.cpu.use != nil && !feed.procs.all.isEmpty }
        #expect(feed.machine.memory > 0); #expect(feed.now.cpu.use != nil); #expect(feed.now.memory.use != nil); #expect(feed.now.cpu.cores.count == feed.machine.cores); #expect(feed.now.disk.main != nil || n < 2)
        #expect(!feed.procs.all.isEmpty); s.stop(); let before = n; await wait(1.5); #expect(n == before)
    }
    @Test func 大窗口一开先把进程读一遍备着_以后没人看就不醒_看了才读() async {
        let feed = Feed(), s = Sampler(feed: feed, always: false), page = NSObject(); var ticks = 0, lists = 0; feed.on(.tick, page) { ticks += 1 }; feed.on(.procs, page) { lists += 1 }
        s.start(); await until { lists > 0 }; #expect(feed.procs.all.count > 1 && feed.procs.all.contains { ($0.cpu ?? 0) > 0 })
        await wait(3); #expect(lists == 1 && ticks == 0)
        feed.need([.basics], for: page); await until { feed.now.cpu.use != nil }; #expect(feed.now.cpu.use != nil && lists == 1)
        feed.need([], for: page); await wait(0.3); let before = ticks; await wait(1.5); #expect(ticks == before)
        // 睡醒了重新开始，手里还有一份，不用再读；常驻程序本来就一直读，不算在内
        s.stop(); s.start(); await wait(1.5); #expect(lists == 1); s.stop()
    }
    /// 刚开时还不知道用着电池，读到了才降一档。这一降不能把原定半秒后的头一次也推到 3 秒后
    @Test func 用着电池开起来也马上有数() async {
        @MainActor final class Log { var first: Duration?, known: [Duration] = [] }
        var plan = Schedule(always: true), isSeen = false; plan.ping = nil
        for _ in 0..<10 where !isSeen {
            await quiet(); let log = Log(), from = ContinuousClock.now
            let r = Reader(plan, from: Sources(battery: { Battery(percent: 80, state: .unplugged) })) { now, _ in
                guard let now, now.cpu.use != nil else { return }; let isKnown = now.battery != nil, t = ContinuousClock.now - from
                Task { @MainActor in log.first = log.first ?? t; if isKnown { log.known.append(t) } }
            }
            let isCalm = await calm(4.5); r.stop(); guard isCalm else { continue }; isSeen = true
            #expect(log.first ?? .seconds(9) < .seconds(1.6)); #expect(log.known.count == 2 && log.known[1] - log.known[0] > .seconds(2), "以后是 3 秒一次")
        }
        #expect(isSeen, "一直没安静下来，没看成")
    }
    /// 设置里的世界时钟页什么数都不要，暂停了也没有新的数，写着的几点照样得对
    @Test func 没在读数时钟也走() async {
        let feed = Feed(), page = NSObject(); var n = 0, old = Snapshot(); old.time = Date(timeIntervalSinceNow: -3600); feed.push(old); feed.on(.clock, page) { n += 1 }
        func isRight() -> Bool { abs(feed.clock.timeIntervalSinceNow) < 2 }
        let window = Sampler(feed: feed, always: false); #expect(!isRight()); window.start(); #expect(n == 1 && isRight())
        feed.need([.basics], for: page); await until { feed.now.cpu.use != nil && isRight() }; #expect(n == 1 && isRight()); feed.need([], for: page); #expect(n == 2 && isRight()); window.stop()
        let agent = Sampler(feed: feed, always: true); agent.start(); #expect(n == 2); agent.settings.paused = true; #expect(n == 3 && isRight()); agent.settings.paused = false; agent.settings.paused = true; #expect(n == 4); agent.stop()
    }
    @Test func 看进程页时系统的一个个列出来() async {
        let feed = Feed(), s = Sampler(feed: feed, always: false), page = NSObject(); feed.need([.procs], for: page); s.start()
        await until { feed.procs.all.contains { $0.isSystem && $0.id != 0 && $0.memory == nil && ($0.cpu ?? 0) > 0 } }
        #expect(feed.procs.all.contains { $0.isSystem && $0.id != 0 && $0.memory == nil && ($0.cpu ?? 0) > 0 }); #expect(feed.now.cpu.use == nil); s.stop()
    }
    @Test func 关掉一类就没有那一类() async {
        let feed = Feed(), s = Sampler(feed: feed, always: true); s.settings.off = [.memory, .disk]; s.start(); await until { feed.now.cpu.use != nil }
        #expect(feed.now.memory.use == nil); #expect(feed.now.disk.volumes.isEmpty); #expect(feed.now.cpu.use != nil)
        s.settings.off = [.cpu]; await until { feed.now.memory.use != nil && feed.now.cpu.use == nil }; #expect(feed.now.memory.use != nil); #expect(feed.now.cpu.use == nil); s.stop()
    }
}
