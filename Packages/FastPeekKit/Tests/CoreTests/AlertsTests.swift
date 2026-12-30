import Fixture
import Foundation
import Testing
@testable import Core

/// 一秒一秒往里送假的读数，记下叫了哪几次。不用真等
@MainActor final class AlertBench {
    let feed = Feed(), store: SettingsStore, alerts: Alerts; var told: [Alert] = [], s = Snapshot()
    var kinds: [Alert.Kind] { told.map(\.kind) }

    /// defaults 是说过的存哪，不写就不存
    init(defaults: UserDefaults? = nil, _ change: (inout Settings) -> Void = { _ in }) {
        var set = Settings(); change(&set); store = SettingsStore(inMemory: set); alerts = Alerts(feed: feed, store: store, defaults: defaults); ready()
    }
    /// 换成自己写的几条
    init(rules: [Rule]) { store = SettingsStore(inMemory: Settings()); alerts = Alerts(feed: feed, store: store) { _ in rules }; ready() }
    private func ready() { var m = Machine(); m.efficiencyCores = 4; m.performanceCores = 8; feed.machine = m; s.time = Date(timeIntervalSince1970: 1_000_000); alerts.onAlert = { [unowned self] in told.append($0) } }

    /// 照现在的样子过这么多秒
    func run(_ seconds: Int, every step: Int = 1, _ change: (inout Snapshot) -> Void = { _ in }) { change(&s); for _ in 0..<seconds / step { s.time += Double(step); feed.push(s) } }
    func run(_ seconds: Int, throttled: Bool?) { run(seconds) { $0.cpu.throttled = throttled } }
    /// 睡了一觉：这么久没有读数
    func sleep(_ seconds: Double) { s.time += seconds }
    /// 名单换成这几个，各占满几个核
    func busy(_ all: [String: Double], id: String? = nil, isSystem: Bool = false) {
        var p = Procs(); p.time = s.time; p.all = [Proc(id: 9, name: "闲着的")] + all.map { var x = Proc(id: 10, name: $0); x.cpu = $1 / 12 * 100; x.bundleID = id; x.isSystem = isSystem; return x }; feed.push(p)
    }
}

@MainActor @Suite struct 提醒 {
    @MainActor final class Hot { var names: [String] = [] }

    @Test func 系统说降速才弹() {
        let b = AlertBench(); b.s.cpu.temperature = 104; b.run(60, throttled: false); #expect(b.told.isEmpty, "只是温度高不算")
        b.run(1, throttled: true); #expect(b.told == [Alert(.heat, value: 1, since: b.s.time)])
    }
    @Test func 一直降速只弹一次() { let b = AlertBench(); b.run(7200, throttled: true); #expect(b.told.count == 1) }
    @Test func 时好时坏不反复弹() { let b = AlertBench(); for _ in 0..<50 { b.run(20, throttled: true); b.run(30, throttled: false) }; #expect(b.told.count == 1) }
    @Test func 好够十分钟再犯才重新弹() {
        let b = AlertBench(); b.run(5, throttled: true); b.run(590, throttled: false); b.run(1, throttled: true); #expect(b.told.count == 1)
        b.run(602, throttled: false); b.run(1, throttled: true); #expect(b.told.count == 2); #expect(b.told[1].since == b.s.time)
    }
    @Test func 读不到当作没变() { let b = AlertBench(); b.run(5, throttled: true); b.run(900, throttled: nil); b.run(5, throttled: true); #expect(b.told.count == 1); let c = AlertBench(); c.run(30, throttled: nil); #expect(c.told.isEmpty) }
    @Test func 黑屏时先不叫亮了再叫() {
        let b = AlertBench(); b.feed.dark = true; b.run(1, throttled: true); let began = b.s.time; b.run(359, throttled: true); #expect(b.told.isEmpty)
        b.feed.dark = false; b.run(1, throttled: true); #expect(b.told.count == 1); #expect(b.told[0].since == began)
        #expect(b.told[0].lasted(b.s.time) == Format.clock(began) + " 开始，已经 6 分钟")
        let c = AlertBench(); c.feed.dark = true; c.run(300, every: 5) { $0.cpu.throttled = true }; c.run(5, every: 5) { $0.cpu.throttled = false }; c.feed.dark = false; c.run(5); #expect(c.told.isEmpty, "亮回来以前已经好了的不说")
    }
    @Test func 睡着的时候不算在内() {
        let b = AlertBench { $0.watches = [Watch(.cpu, above: true, 90, minutes: 5)] }; b.run(200) { $0.cpu.user = 95; $0.cpu.system = 0 }; b.sleep(28800); b.run(290); #expect(b.told.isEmpty, "醒来从头数")
        b.run(20); #expect(b.told.count == 1)
    }
    /// 睡着时芯片停了，热早就散了，醒来再犯是新的一件；磁盘可不会自己空出来
    @Test func 睡了一夜_又太热了重新说_磁盘还满着不说() {
        let b = AlertBench { $0.watches = [Watch(.gpuTemperature, above: true, 70, minutes: 3), Watch(.memory, above: true, 80, minutes: 1)] }
        b.run(240) { $0.cpu.throttled = true; $0.gpu.temperature = 80; $0.memory.use = 90; $0.disk.volumes = [.init(name: "Macintosh HD", path: "/", total: 994e9, free: 40e9)] }
        #expect(Set(b.kinds) == [.heat, .disk, .watch] && b.told.count == 4); b.sleep(300); b.run(240); #expect(b.told.count == 4, "只睡了几分钟，还是那一件")
        b.sleep(28800); b.run(240); #expect(b.kinds.dropFirst(4) == [.heat, .watch] && b.told.last?.watch?.what == .gpuTemperature)
        #expect(!Watch(.cpu, above: false, 5, minutes: 5).rests && !Watch(.battery, above: true, 80, minutes: 1).rests && Watch(.fan, above: true, 3000, minutes: 5).rests)
    }
    @Test func 几件事赶在一起就一条一条来() {
        let b = AlertBench(); b.feed.dark = true; b.run(60) { $0.cpu.throttled = true; $0.memory.pressure = .critical; $0.battery = Battery(percent: 9, state: .unplugged) }; b.feed.dark = false
        b.run(1); #expect(b.kinds == [.heat]); b.run(9); #expect(b.told.count == 1); b.run(1); #expect(b.kinds == [.heat, .memory]); b.run(10); #expect(b.kinds == [.heat, .memory, .low])
    }
    @Test func 设置里关掉的不弹() {
        let b = AlertBench(); b.store.edit { $0.alertsOff.insert("heat") }; b.run(60, throttled: true); #expect(b.told.isEmpty)
        b.store.edit { $0.alertsOff = [] }; b.run(1, throttled: true); #expect(b.told.map(\.since) == [b.s.time], "打开以后从头算")
        b.store.edit { $0.chartMinutes = 5; $0.alertLimits["disk"] = 60 }; b.run(60); #expect(b.told.count == 1, "改别的不会重新叫")
    }
    @Test func 几个软件各算各的() {
        let hot = Hot(), b = AlertBench(rules: [Rule(id: "", kind: .heat, side: .above, line: 1, back: 1) { _ in Dictionary(uniqueKeysWithValues: hot.names.map { ($0, 1) }) }]); func now(_ n: [String], _ seconds: Int) { hot.names = n; b.run(seconds) }
        now(["甲"], 2); now(["甲", "乙"], 12); now(["乙"], 700); now(["甲", "乙"], 12)
        #expect(b.told.map(\.who) == ["甲", "乙", "甲"])
    }
    /// 设置页上写的名字、能改的数，和规则对得上
    @Test func 每一种都有规则() {
        var s = Settings(); #expect(Set(Rule.all(s, Moves()).map(\.kind)) == Set(Alert.Kind.allCases).subtracting([.full, .moved, .watch]), "这两种默认关着")
        s.alertsOff = []; let all = Rule.all(s, Moves()); #expect(Set(all.map(\.kind)) == Set(Alert.Kind.allCases).subtracting([.watch])); #expect(Set(all.map(\.id)).count == all.count)
    }
}

/// 说过的存着，软件重开以后不再说一遍。重开当成睡了一觉
@MainActor @Suite struct 重开以后的提醒 {
    /// 数一数写了几次盘
    private final class Disk: UserDefaults, @unchecked Sendable { var count = 0; override func set(_ v: Any?, forKey k: String) { count += 1; super.set(v, forKey: k) } }
    /// 名字写成路径，存到临时目录里，不在偏好设置里留东西
    private func scratch() -> (Disk, () -> Void) {
        let path = URL.temporaryDirectory.appending(path: "fastpeek.test.\(UUID().uuidString)").path, d = Disk(suiteName: path)!
        return (d, { d.removePersistentDomain(forName: path); try? FileManager.default.removeItem(atPath: path + ".plist") })
    }
    /// 关了，过这么多秒再开：设置和读数照旧，change 是这中间改了的设置
    private func reopen(_ b: AlertBench, _ d: UserDefaults, after seconds: Double = 3600, _ change: (inout Settings) -> Void = { _ in }) -> AlertBench {
        let new = AlertBench(defaults: d) { $0 = b.store.value; change(&$0) }; new.s = b.s; new.sleep(seconds); return new
    }
    private func disk(_ free: Double) -> (inout Snapshot) -> Void { { $0.disk.volumes = [.init(name: "Macintosh HD", path: "/", total: 994e9, free: free * 1e9)] } }
    private let mine = Watch(.gpuTemperature, above: true, 70, minutes: 3)

    @Test func 说过的_没好就不再说() {
        let (d, clean) = scratch(); defer { clean() }; let b = AlertBench(defaults: d) { $0.alertsOff = []; $0.watches = [mine] }
        b.run(240) { s in disk(40)(&s); s.accessories = [Accessory(id: "a", name: "鼠标", percent: 9), Accessory(id: "b", name: "键盘", percent: 90)]; s.battery = Battery(percent: 88, state: .charging); s.gpu.temperature = 80 }
        #expect(Set(b.kinds) == [.disk, .low, .full, .watch] && b.told.count == 4); let c = reopen(b, d); c.run(900); #expect(c.told.isEmpty, "\(c.told.map(\.title))")
        // 开几次都一样。没说过的照常说：键盘也快没电了
        let e = reopen(c, d); e.run(300) { $0.accessories[1].percent = 8 }; #expect(e.told.map(\.who) == ["键盘"]); let f = reopen(e, d); f.run(300); #expect(f.told.isEmpty)
    }
    @Test func 说过的_好够了又犯就响一次() {
        let (d, clean) = scratch(); defer { clean() }; let b = AlertBench(defaults: d); b.run(5, disk(40)); #expect(b.told.count == 1)
        let c = reopen(b, d); c.run(590, disk(60)); c.run(20, disk(40)); #expect(c.told.isEmpty, "好得还不够久"); c.run(602, disk(60)); c.run(300, disk(40)); #expect(c.kinds == [.disk])
        // 关掉以前就好了一阵的，接着算
        c.run(300, disk(60)); let e = reopen(c, d, after: 400); e.run(2); e.run(20, disk(40)); #expect(e.kinds == [.disk])
    }
    @Test func 没说过的_从头数() {
        let (d, clean) = scratch(); defer { clean() }; let b = AlertBench(defaults: d) { $0.watches = [mine] }; b.run(170) { $0.gpu.temperature = 80 }
        let c = reopen(b, d, after: 5); c.run(170); #expect(b.told.isEmpty && c.told.isEmpty); c.run(12); #expect(c.kinds == [.watch])
        // 黑着屏没说出口的，不算说过
        let (x, drop) = scratch(); defer { drop() }; let e = AlertBench(defaults: x); e.feed.dark = true; e.run(600, every: 5, disk(40)); #expect(e.told.isEmpty); let f = reopen(e, x); f.run(2); #expect(f.kinds == [.disk])
    }
    @Test func 关掉和删掉的_再打开从头算() {
        let (d, clean) = scratch(); defer { clean() }; let b = AlertBench(defaults: d) { $0.watches = [mine] }; b.run(200) { disk(40)(&$0); $0.gpu.temperature = 80 }; #expect(b.told.count == 2)
        let c = reopen(b, d) { $0.alertsOff.insert("disk"); $0.watches = [] }; c.run(5); #expect(c.told.isEmpty)
        // 关着的时候又重开过一次，存着的也不能再算数
        let e = reopen(c, d); e.run(5); e.store.edit { $0.alertsOff.remove("disk"); $0.watches = [mine] }; e.run(170); #expect(e.kinds == [.disk]); e.run(30); #expect(e.kinds == [.disk, .watch])
        // 没重开，关了又开，马上就重开：也是从头算，说一次
        e.store.edit { $0.alertsOff.insert("disk") }; e.store.edit { $0.alertsOff.remove("disk") }; let f = reopen(e, d); f.run(300); #expect(f.kinds == [.disk])
    }
    @Test func 变了才写盘() {
        let (d, clean) = scratch(); defer { clean() }; let b = AlertBench(defaults: d); b.run(600, disk(300)); #expect(d.count == 0); b.run(3600, disk(40)); #expect(d.count == 1)
        for _ in 0..<300 { b.run(1, disk(56)); b.run(1, disk(54)) }; #expect(d.count == 1, "在线上来回晃，不能一秒写一次"); b.run(500, disk(60)); #expect(d.count == 2); b.run(3600, disk(60)); #expect(d.count == 3 && b.told.count == 1)
        let c = reopen(b, d); c.run(60); #expect(d.count == 3, "没变就不写")
    }
    /// 照这个名字存着，写法变了就对不上以前说过的
    @Test func 自己加的那几条叫什么() {
        #expect(Watch(.sensor, sensor: "TH0x", above: true, 80, minutes: 3).id == "sensor TH0x above 80.0 3" && Watch(.diskFree, above: false, 99.5, minutes: 1).id == "diskFree  below 99.5 1")
    }
    @Test func 存档坏了_别的照留() {
        let (d, clean) = scratch(); defer { clean() }; let t = 1_000_000 - 978_307_200.0; d.set("其他", forKey: "settings")
        for bad in ["", "坏的", "[]", "{}", #"{"told":3}"#, #"{"told":[1,{"rule":7}]}"#] { d.set(Data(bad.utf8), forKey: Alerts.key); let b = AlertBench(defaults: d); b.run(3, disk(40)); #expect(b.kinds == [.disk], "\(bad)") }
        // 一条读不懂，只丢那一条；少了后来加的项，用默认的补
        d.set(Data(#"{"told":[{"rule":"disk","who":"","since":"昨天"},{"rule":"low.device","who":"鼠标","since":\#(t)},{"rule":"memory","since":\#(t)}]}"#.utf8), forKey: Alerts.key)
        let b = AlertBench(defaults: d); b.run(60) { s in disk(40)(&s); s.memory.pressure = .critical; s.accessories = [Accessory(id: "a", name: "鼠标", percent: 9)] }; #expect(b.kinds == [.disk]); #expect(d.string(forKey: "settings") == "其他")
        d.set(["不是数据"], forKey: Alerts.key); let c = AlertBench(defaults: d); c.run(3, disk(40)); #expect(c.kinds == [.disk])
    }
}

/// 照设置页上的话，一种一种试
@MainActor @Suite struct 每种提醒 {
    @Test func 内存到了紧张才弹_回到正常才算过去() {
        let b = AlertBench(); b.run(600) { $0.memory.pressure = .warn }; #expect(b.told.isEmpty); b.run(3) { $0.memory.pressure = .critical }; b.run(60) { $0.memory.pressure = .warn }; #expect(b.told.isEmpty, "闪一下不算")
        b.run(6) { $0.memory.pressure = .critical }; #expect(b.kinds == [.memory]); for _ in 0..<5 { b.run(1200) { $0.memory.pressure = .warn }; b.run(60) { $0.memory.pressure = .critical } }; #expect(b.told.count == 1, "只退到偏紧不算过去")
        b.run(602) { $0.memory.pressure = .normal }; b.run(6) { $0.memory.pressure = .critical }; #expect(b.told.count == 2)
    }
    private func disk(_ free: Double) -> (inout Snapshot) -> Void { { $0.disk.volumes = [.init(name: "Macintosh HD", path: "/", total: 994e9, free: free * 1e9)] } }
    @Test func 磁盘少于五十就弹_多出一成才算过去() {
        let b = AlertBench(); b.run(60, disk(50)); #expect(b.told.isEmpty); b.run(1, disk(49.6)); #expect(b.kinds == [.disk]); #expect(b.told[0].title == "磁盘空间不足，只剩 49.6 GB" && b.told[0].most(b.feed) == "共 994 GB")
        for _ in 0..<5 { b.run(1200, disk(52)); b.run(60, disk(49)) }; #expect(b.told.count == 1); b.run(602, disk(56)); b.run(1, disk(49)); #expect(b.told.count == 2)
        let c = AlertBench { $0[.disk] = 200 }; c.run(1, disk(150)); #expect(c.kinds == [.disk], "照改过的数")
    }
    @Test func 磁盘的提醒只看系统盘() {
        func both(_ system: Double, _ outer: Double?) -> (inout Snapshot) -> Void { { s in
            s.disk.volumes = [.init(name: "Macintosh HD", path: "/", total: 1000e9, free: system * 1e9)] + (outer.map { [.init(name: "外接盘", path: "/Volumes/外接盘", total: 64e9, free: $0 * 1e9, isInternal: false)] } ?? []); s.disk.chosen = "/Volumes/外接盘"
        } }
        let b = AlertBench { $0.watches = [Watch(.diskFree, above: false, 100, minutes: 1)] }; b.run(200, both(300, 8)); #expect(b.told.isEmpty, "外面放的小盘快满了不算"); b.run(200, both(300, nil)); #expect(b.told.isEmpty, "拔掉也不算")
        b.run(1, both(49, 30)); #expect(b.kinds == [.disk] && b.told[0].most(b.feed) == "共 1 TB"); let dial = b.told[0].dial(b.feed.now); #expect(dial?.amount.text == "95%" && abs((dial?.share ?? 0) - 0.951) < 0.001)
    }
    @Test func 软件占满一个核五分钟才弹() {
        let b = AlertBench(); func go(_ cores: Double, _ seconds: Int) { b.busy(["甲": cores]); b.run(seconds) }
        go(0.97, 290); #expect(b.told.isEmpty); go(1.4, 20); #expect(b.told.map(\.who) == ["甲"]); #expect(b.told[0].most(b.feed) == "甲 占满 1.4 个核")
        go(0.8, 4000); go(1.2, 400); #expect(b.told.count == 1, "还占着大半个核，不算好了"); go(0.1, 1800); go(1.2, 400); #expect(b.told.count == 1, "一小时里不再说"); go(0.1, 3700); go(1.2, 310); #expect(b.told.count == 2)
    }
    @Test func 中间歇一下不算断_歇久了重新数() {
        let b = AlertBench(); for _ in 0..<10 { b.busy(["甲": 1.1]); b.run(29); b.busy(["甲": 0.2]); b.run(2) }; #expect(b.told.count == 1, "五分钟里一共歇了不到 30 秒")
        let c = AlertBench(); for _ in 0..<30 { c.busy(["甲": 1.1]); c.run(20); c.busy(["甲": 0.2]); c.run(10) }; #expect(c.told.isEmpty, "三分之一的时间闲着")
    }
    @Test func 系统进程和自己不算失控() {
        let b = AlertBench(); b.busy(["系统": 6], isSystem: true); b.run(900); b.busy(["FastPeek": 12], id: "com.uuthings.fastpeek"); b.run(900); #expect(b.told.isEmpty)
        b.busy([:]); b.run(5); b.busy(["甲": 2]); b.run(200); b.busy([:]); b.run(5); b.busy(["甲": 2]); b.run(110); #expect(b.told.count == 1, "退了又开的，算同一个")
    }
    @Test func 连着十秒连不上才弹() {
        let b = AlertBench(); b.run(60) { $0.network.isOnline = true }; for _ in 0..<5 { b.run(9) { $0.network.isOnline = false }; b.run(1) { $0.network.isOnline = true } }; #expect(b.told.isEmpty)
        b.run(12) { $0.network.isOnline = false; $0.network.kind = .wifi; $0.network.address = "192.0.2.10" }; #expect(b.kinds == [.offline]); #expect(b.told[0].most(b.feed) == "Wi‑Fi 已连接，无法上网")
        b.run(300) { $0.network.isOnline = true }; b.run(60) { $0.network.isOnline = false }; #expect(b.told.count == 1); #expect(AlertBench().told.isEmpty)
    }
    @Test func 刚睡醒的半分钟不说断网() {
        let b = AlertBench(); b.run(60) { $0.network.isOnline = true }; b.sleep(3600); b.run(25) { $0.network.isOnline = false }; b.run(60) { $0.network.isOnline = true }; #expect(b.told.isEmpty)
        b.sleep(3600); b.run(42) { $0.network.isOnline = false }; #expect(b.kinds == [.offline])
    }
    private func battery(_ percent: Double, _ state: Battery.State = .unplugged) -> (inout Snapshot) -> Void { { $0.battery = Battery(percent: percent, state: state) } }
    @Test func 电量低于两成才弹_插上就算好() {
        let b = AlertBench(); b.run(60, battery(20)); #expect(b.told.isEmpty); b.run(60, battery(19)); #expect(b.kinds == [.low]); #expect(b.told[0].title == "电量低，只剩 19%" && b.told[0].short == "电量只剩 19%")
        b.run(3000, battery(12)); #expect(b.told.count == 1); b.run(602, battery(14, .charging)); b.run(1, battery(14)); #expect(b.told.count == 2)
        let c = AlertBench(); c.run(60, battery(5, .plugged)); #expect(c.told.isEmpty, "插着电源不说"); let d = AlertBench(); d.run(60); #expect(d.told.isEmpty, "没有电池")
    }
    @Test func 蓝牙设备各算各的_断开不算好() {
        func here(_ all: [(String, Double)]) -> (inout Snapshot) -> Void { { $0.accessories = all.map { Accessory(id: $0.0, name: $0.0, percent: $0.1) } } }
        let b = AlertBench(); b.run(20, here([("鼠标", 15), ("键盘", 80)])); #expect(b.told.isEmpty); b.run(20, here([("鼠标", 14), ("键盘", 9)])); #expect(Set(b.told.map(\.who)) == ["鼠标", "键盘"])
        let mouse = b.told.first { $0.who == "鼠标" }!; #expect(mouse.title == "鼠标 电量低" && mouse.note(b.s) == "只剩 14%" && mouse.most(b.feed) == "鼠标 只剩 14%" && mouse.dial(b.s)?.amount.text == "14%")
        for _ in 0..<5 { b.run(1800, here([])); b.run(60, here([("鼠标", 12), ("键盘", 8)])) }; #expect(b.told.count == 2, "断开又连上，还是那么少，不再说")
        b.run(602, here([("鼠标", 100), ("键盘", 8)])); b.run(20, here([("鼠标", 13), ("键盘", 8)])); #expect(b.told.count == 3)
    }
    @Test func 充到八成弹一次() {
        let b = AlertBench { $0.alertsOff = [] }; b.run(60, battery(79, .charging)); #expect(b.told.isEmpty); b.run(3600, battery(80, .charging)); b.run(3600, battery(100, .plugged)); #expect(b.kinds == [.full] && b.told[0].title == "已充至 80%，可拔下电源")
        b.run(602, battery(95)); b.run(60, battery(95, .charging)); #expect(b.told.count == 2)
    }
    @Test func 网络换了合成一条() {
        func net(_ a: String?, _ p: String? = nil, _ w: String? = nil) -> (inout Snapshot) -> Void { { $0.network.address = a; $0.network.publicAddress = p; $0.network.wifi = Network.WiFi(); $0.network.wifi?.name = w } }
        let b = AlertBench { $0.alertsOff = [] }; b.run(60, net("192.0.2.10", nil, "家")); b.run(60, net("192.0.2.10", "198.51.100.7", "家")); b.run(60, net(nil)); b.run(60, net("192.0.2.10", "198.51.100.7", "家")); #expect(b.told.isEmpty, "头一次见到的、断开又连回来的不算")
        b.run(2, net(nil, nil, "公司")); b.run(2, net("192.0.2.77", nil, "公司")); b.run(20, net("192.0.2.77", "198.51.100.9", "公司")); #expect(b.told.map(\.who) == ["Wi‑Fi 换成 公司，本机 IP 换成 192.0.2.77，公网 IP 换成 198.51.100.9"])
        #expect(b.told[0].lasted(b.s.time).hasSuffix("换的") && b.told[0].dial(b.s) == nil)
        let c = AlertBench { $0.alertsOff = [] }; for _ in 0..<20 { c.run(30, net("192.0.2.1")); c.run(30, net("192.0.2.2")) }; #expect(c.told.map(\.who) == ["本机 IP 换成 192.0.2.2", "本机 IP 换成 192.0.2.1"], "两个网络来回跳，各说一次")
        let d = AlertBench { $0.alertsOff = [] }; d.run(9, net("192.0.2.1")); d.feed.dark = true; d.run(600, every: 5, net("192.0.2.2")); d.feed.dark = false; d.run(2); #expect(d.told.count == 1, "黑着屏换的，亮了再说")
    }

    @Test func 自己加的连着几分钟才弹() {
        let b = AlertBench { $0.watches = [Watch(.gpuTemperature, above: true, 70, minutes: 3), Watch(.diskFree, above: false, 100, minutes: 1)] }
        b.run(170) { $0.gpu.temperature = 74 }; #expect(b.told.isEmpty); b.run(12); #expect(b.kinds == [.watch]); let a = b.told[0]
        #expect(a.short == "GPU 温度高于 70°" && a.title == a.short && a.lasted(b.s.time).hasSuffix("已经 3 分钟") && a.most(b.feed) == "现在 74°" && a.topic == .temperature && a.dial(b.s)?.amount.text == "74°")
        for _ in 0..<5 { b.run(1200) { $0.gpu.temperature = 68 }; b.run(300) { $0.gpu.temperature = 71 } }; #expect(b.told.count == 1, "差一点点不算好")
        b.run(62, disk(80)); #expect(b.told.last?.short == "磁盘剩余低于 100 GB" && b.told.count == 2)
        b.store.edit { $0.watches[0].value = 60 }; b.run(182) { $0.gpu.temperature = 71 }; #expect(b.told.count == 3, "改了数从头算"); b.store.edit { $0.watches = [] }; b.run(900) { $0.gpu.temperature = 99 }; #expect(b.told.count == 3)
    }
    @Test func 自己加的每一样都读得到() {
        var s = Fixture.busy.feed().now; s.disk.volumes[0].read = 2.1e9; s.disk.volumes[0].write = 3e8
        for w in Watch.What.allCases.map({ Watch($0, sensor: $0 == .sensor ? "TH0x" : nil, above: true, 1, minutes: 1) }) { let v = w.read(s); #expect(v?.count == 1, "\(w.what)"); #expect(!w.amount(v?.values.first ?? 0).text.isEmpty && !w.called.isEmpty) }
        func now(_ k: Watch.What) -> String { let w = Watch(k, above: true, 1, minutes: 1); return w.read(s)?[""].map { w.amount($0).text } ?? "" }
        #expect(now(.diskRead) == "2100 MB/s" && now(.diskWrite) == "300 MB/s" && now(.latency) == "\(Int(s.network.ping!)) 毫秒" && now(.loss) == "0%" && now(.battery) == "\(Int(s.battery!.percent))%")
        #expect(now(.swap) == Format.memory(s.memory.swap!).text); func says(_ k: Watch.What, _ v: Double) -> String { Alert(.watch, since: s.time, watch: Watch(k, above: true, v, minutes: 1)).short }; #expect(says(.download, 24.4) == "下载高于 24.4 MB/s" && says(.fan, 3200) == "风扇转速高于 3200 转")
        #expect([Watch.What.neural, .battery].allSatisfy { Alert(.watch, since: s.time, watch: Watch($0, above: true, 1, minutes: 1)).dial(s)?.share != nil }); #expect(Alert(.watch, since: s.time, watch: Watch(.loss, above: true, 1, minutes: 1)).dial(s) == nil)
    }
    /// 磁盘的几条都看系统盘，外面放的那块在忙不算
    @Test func 磁盘读写看系统盘() {
        let b = AlertBench { $0.watches = [Watch(.diskRead, above: true, 500, minutes: 1), Watch(.diskWrite, above: true, 500, minutes: 1)] }
        func both(_ system: Double, _ outer: Double) -> (inout Snapshot) -> Void { { s in
            var a = Disk.Volume(name: "Macintosh HD", path: "/", total: 1000e9, free: 500e9), x = Disk.Volume(name: "外接盘", path: "/Volumes/外接盘", total: 64e9, free: 8e9, isInternal: false); a.read = system; a.write = system; x.read = outer; x.write = outer
            s.disk.volumes = [a, x]; s.disk.chosen = x.path; s.disk.read = outer; s.disk.write = outer
        } }
        b.run(200, both(1e6, 9e8)); #expect(b.told.isEmpty); b.run(80, both(9e8, 0)); #expect(b.told.map(\.short) == ["磁盘读高于 500 MB/s", "磁盘写高于 500 MB/s"])
    }
    private func sensors(_ all: [(String, String, Double?)]) -> (inout Snapshot) -> Void { { $0.sensors = all.map { Sensor(id: $0.0, kind: .init(id: $0.0), name: $0.1, value: $0.2) } } }
    @Test func 盯着一个传感器() {
        let b = AlertBench { $0.watches = [Watch(.sensor, sensor: "TH0x", above: true, 60, minutes: 1), Watch(.sensor, sensor: "VP0R", above: false, 12, minutes: 1), Watch(.sensor, sensor: "Tp0j", above: true, 95, minutes: 1)] }
        b.run(120, sensors([("TH0x", "硬盘", 58), ("VP0R", "12V 供电", 12.4), ("Tp01", "性能核 1", 104), ("Tp0j", "性能核 8", 90)])); #expect(b.told.isEmpty, "别的核热不算")
        b.run(70, sensors([("TH0x", "硬盘", 64.2), ("VP0R", "12V 供电", 12.4), ("Tp0j", "性能核 8", 90)])); let a = b.told[0]
        #expect(b.told.count == 1 && a.title == "硬盘高于 60°" && a.short == "温度高于 60°" && a.note(b.s) == "现在 64°" && a.most(b.feed) == "硬盘 现在 64°" && a.topic == .temperature); #expect(a.most(b.feed) { _ in "硬…" } == "硬… 现在 64°", "名字太长只截名字")
        let d = a.dial(b.s); #expect(d?.amount.text == "64°" && abs((d?.share ?? 0) - (64.2 - 20) / 90) < 0.001 && d?.level == .normal); #expect(a.dial(Snapshot())?.amount == Snapshot.unknown, "还没读到时表盘空着")
        b.run(80, sensors([("TH0x", "硬盘", 64), ("VP0R", "12V 供电", 11.7), ("Tp0j", "性能核 8", 96)])); #expect(b.told.suffix(2).map(\.title) == ["12V 供电低于 12.0 V", "性能核 8 高于 95°"] && b.told[1].short == "电压低于 12.0 V" && b.told[1].dial(b.s) == nil)
        // 换了一台电脑，编号没有了：不响，也不算好了
        b.run(4000) { $0.sensors = [] }; b.run(70, sensors([("TH0x", "硬盘", 64)])); #expect(b.told.count == 3)
    }
    /// 提醒要留好几秒，“现在”写的得是现在的，和旁边的表盘对得上。读不到了才写响的那一刻的，闲下来的核不能写成 0°
    @Test func 现在多少跟着变() {
        let b = AlertBench { $0.watches = [Watch(.cpuTemperature, above: true, 60, minutes: 1), Watch(.sensor, sensor: "Tp01", above: true, 90, minutes: 1)] }
        func heat(_ all: Double?, _ core: Double?) -> (inout Snapshot) -> Void { { $0.cpu.temperature = all; $0.sensors = [Sensor(id: "Tp01", kind: .temperature, name: "性能核 1", value: core)] } }
        func says(_ a: Int, _ c: Int) -> Bool { b.told.flatMap { [$0.note(b.s), $0.most(b.feed)] } == ["现在 \(a)°", "现在 \(a)°", "现在 \(c)°", "性能核 1 现在 \(c)°"] }
        b.run(90, heat(83, 99)); #expect(b.told.count == 2 && says(83, 99)); b.run(1, heat(66, 71)); #expect(says(66, 71) && b.told[0].dial(b.s)?.amount.text == "66°"); b.run(1, heat(nil, nil)); #expect(says(83, 99))
    }
    /// 闲下来的核给的是假值，读不到；那是凉了，不是没变
    @Test func 核闲着的时候算凉了() {
        func core(_ v: Double?, _ id: String = "Tp01", _ name: String = "性能核 1") -> (inout Snapshot) -> Void { sensors([(id, name, v)]) }
        let b = AlertBench { $0.watches = [Watch(.sensor, sensor: "Tp01", above: true, 90, minutes: 3)] }; b.run(60, core(99)); b.run(170, core(nil)); b.run(60, core(99)); #expect(b.told.isEmpty); b.run(125, core(99)); #expect(b.told.count == 1)
        // 总温度是从这些核来的，闲下来一样没有。别的芯片还热着，不算它凉没凉
        for (what, id, name) in [(Watch.What.cpuTemperature, "Tp01", "性能核 1"), (.gpuTemperature, "Tg01", "GPU 1")] {
            func all(_ v: Double?) -> (inout Snapshot) -> Void { { core(v, id, name)(&$0); if what == .cpuTemperature { $0.cpu.temperature = v } else { $0.gpu.temperature = v } } }
            let t = AlertBench { $0.watches = [Watch(what, above: true, 90, minutes: 3)] }; t.run(60, all(99)); t.run(170, all(nil)); t.run(60, all(99)); #expect(t.told.isEmpty, "一共只热了两分钟"); t.run(125, all(99)); #expect(t.told.count == 1)
            t.run(650, all(nil)); #expect(t.told.count == 1); t.run(185, all(99)); #expect(t.told.count == 2, "凉过了，再热算新的一回")
            // 传感器一个都没列出来，或者列出来的是别的，才是真的读不到，当作没变
            let u = AlertBench { $0.watches = [Watch(what, above: true, 90, minutes: 3)] }; u.run(60, all(99)); u.run(125) { all(nil)(&$0); $0.sensors = [Sensor(id: "TX", kind: .temperature, name: what == .cpuTemperature ? "GPU 1" : "性能核 1", value: nil)] }; u.run(5, all(99)); #expect(u.told.count == 1)
        }
        let c = AlertBench { $0.watches = [Watch(.sensor, sensor: "TH0x", above: true, 60, minutes: 3)] }; c.run(60, core(70, "TH0x", "硬盘")); c.run(170, core(nil, "TH0x", "硬盘")); c.run(5, core(70, "TH0x", "硬盘")); #expect(c.told.count == 1, "别的读不到，当作没变")
        let d = AlertBench { $0.watches = [Watch(.sensor, sensor: "Tp01", above: false, 30, minutes: 1)] }; d.run(600, core(nil)); #expect(d.told.isEmpty, "读不到不能说它低于多少")
    }
    @Test func 高于零的时候_一个都没有不算() {
        let b = AlertBench { $0.watches = [Watch(.loss, above: true, 0, minutes: 1)] }; func loss(_ v: Double, _ t: Int) { b.run(t) { $0.network.loss = v } }
        loss(0, 300); #expect(b.told.isEmpty); loss(2, 70); #expect(b.told.map(\.short) == ["丢包高于 0%"] && b.told[0].note(b.s) == "现在 2%"); loss(0, 650); loss(3, 70); #expect(b.told.count == 2, "回到 0 就算过去了")
    }
    /// 设置里存的只有编号，认得出是哪一类
    @Test func 看编号认得出是哪一类() {
        for (id, kind) in [("Tp01", Sensor.Kind.temperature), ("TG0H", .temperature), ("VD0R", .voltage), ("ID0R", .current), ("PSTR", .power), ("PMU tdie1", .temperature), ("Inlet", .temperature), ("", .temperature)] { #expect(Sensor.Kind(id: id) == kind, "\(id)") }
        for s in Fixture.busy.feed().now.sensors { #expect(Sensor.Kind(id: s.id) == s.kind) }
        #expect(Watch(.sensor, above: true, 1, minutes: 1).kind == .temperature && Watch(.cpu, above: true, 1, minutes: 1).kind == nil)
    }
    @Test func 旧的设置照样读得出() throws {
        let old = #"{"watches":[{"above":true,"minutes":3,"value":70,"what":"gpuTemperature"},{"above":false,"minutes":1,"value":100,"what":"diskFree"}],"chartMinutes":5}"#
        var s = try #require(SettingsStore.decode(old)); #expect(s.watches == [Watch(.gpuTemperature, above: true, 70, minutes: 3), Watch(.diskFree, above: false, 100, minutes: 1)] && s.chartMinutes == 5)
        s.watches.append(Watch(.sensor, sensor: "Tp01", above: true, 95, minutes: 2)); #expect(SettingsStore.encode(s).flatMap(SettingsStore.decode) == s)
    }
}

@MainActor @Suite struct 提醒写的话 {
    @Test func 过热的话() {
        let f = Fixture.busy.feed(), a = Alert(.heat, since: f.now.time.addingTimeInterval(-30))
        #expect(a.lasted(f.now.time) == Format.clock(a.since) + " 刚开始"); #expect(a.most(f) == "Final Cut Pro 耗电最高 33 W"); #expect(a.most(Feed()) == "")
        #expect(Alert(.heat, since: f.now.time.addingTimeInterval(-7300)).lasted(f.now.time).hasSuffix("已经 2 小时"))
    }
    @Test func 每一种都有话说() {
        let f = Fixture.busy.feed()
        for k in Alert.Kind.allCases {
            let a = Alert(k, who: k == .runaway ? "甲" : "", value: 1.4, since: f.now.time, watch: k == .watch ? Watch(.cpu, above: true, 90, minutes: 5) : nil)
            #expect(!a.title.isEmpty && !a.short.isEmpty, "\(k)"); if k != .moved { #expect(!a.most(f).isEmpty, "\(k)") }
        }
        #expect(Alert(.memory, since: f.now.time).most(f).contains("占内存最多")); #expect(Alert(.watch, value: 96, since: f.now.time, watch: Watch(.cpu, above: true, 90, minutes: 5)).title == "CPU 占用高于 90%")
    }
    /// 名字太长时只截名字，后面那句留着
    @Test func 只截名字() { let f = Fixture.busy.feed(); #expect(Alert(.runaway, who: "很长的名字", value: 2, since: f.now.time).most(f) { _ in "" } == " 占满 2.0 个核"); #expect(Alert(.heat, since: f.now.time).most(f) { String($0.prefix(3)) } == "Fin 耗电最高 33 W") }
}
