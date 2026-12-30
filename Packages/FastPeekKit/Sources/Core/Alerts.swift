import Foundation

/// 一条提醒：出了什么事，说的是谁，从什么时候开始
public struct Alert: Sendable, Equatable {
    /// 名字也是设置里 alertsOff 的钥匙。watch 是自己加的那些，不想要就删掉，没有开关
    public enum Kind: String, Codable, Sendable, CaseIterable { case heat, memory, disk, runaway, offline, low, full, moved, watch }
    public let kind: Kind
    /// 说的是整台电脑时是空的。软件失控写软件名，蓝牙设备快没电写设备名，网络变了写换成了什么，盯着一个传感器的写它叫什么
    public let who: String
    /// 响的那一刻是多少：磁盘剩几 GB，占满几个核，电量百分之几，自己加的照它自己的单位。别的几种用不上
    public let value: Double
    public let since: Date
    public let watch: Watch?
    public init(_ kind: Kind, who: String = "", value: Double = 0, since: Date, watch: Watch? = nil) { self.kind = kind; self.who = who; self.value = value; self.since = since; self.watch = watch }

    /// 点了去看哪一样。旁边画的表盘、列出来的“谁占得最多”也按它
    public var topic: Topic {
        switch kind {
        case .heat: .temperature
        case .memory: .memory
        case .disk: .disk
        case .runaway: .cpu
        case .offline, .moved: .network
        case .low, .full: .battery
        case .watch: watch?.topic ?? .temperature
        }
    }
    /// 和哪个软件有关，按什么排它：太热、电量低看谁最费电，内存紧张看谁占得多，失控的写它自己。别的几种和软件没关系，是 nil
    public var rank: Rank? { switch kind { case .heat, .memory, .runaway: topic.rank; case .low where who.isEmpty: .power; default: nil } }
    private var percent: String { Amount(Format.whole(value), "%").text }

    public var title: String {
        switch kind {
        case .heat: L("温度过高，系统正在降速")
        case .memory: L("内存紧张，电脑可能变慢")
        case .disk: L("磁盘空间不足，只剩 %@", Format.storage(value * 1e9).text)
        case .runaway: L("%@ 持续占用 CPU", who)
        case .offline: L("已断网，无法连接外部网站")
        case .low: who.isEmpty ? L("电量低，只剩 %@", percent) : L("%@ 电量低", who)
        case .full: L("已充至 %@，可拔下电源", percent)
        case .moved: L("网络变化")
        case .watch: who.isEmpty ? short : watch?.line(who) ?? ""
        }
    }
    /// 球上地方小，短一点。名字留到下面那一行写，太长只截名字
    public var short: String {
        switch kind {
        case .heat: L("温度过高，正在降速")
        case .memory: L("内存紧张")
        case .disk: L("磁盘只剩 %@", Format.storage(value * 1e9).text)
        case .runaway: L("占用异常")
        case .offline: L("已断网")
        case .low: who.isEmpty ? L("电量只剩 %@", percent) : L("蓝牙设备电量低")
        case .full: L("已充至 %@，可拔下", percent)
        case .moved: L("网络变化")
        case .watch: watch.map { $0.line($0.called) } ?? ""
        }
    }
    /// 15:02 开始，已经 6 分钟
    public func lasted(_ now: Date) -> String {
        let s = now.timeIntervalSince(since), at = Format.clock(since)
        if kind == .moved { return L("%@ 换的", at) }
        return s < 60 ? L("%@ 刚开始", at) : L("%@ 开始，已经 %@", at, Format.duration(s))
    }
    /// 再说细一点，一句短话：只剩 14%、一共 995 GB。和软件有关的那几种不用它，写是哪个软件
    public func note(_ now: Snapshot) -> String {
        switch kind {
        case .heat, .memory: ""
        case .disk: now.disk.system.map { L("共 %@", Format.storage($0.total).text) } ?? ""
        // 英文里带小数才能一直跟复数
        case .runaway: L("占满 %@ 个核", String(format: "%.1f", value))
        // 网卡还有地址，就是路由器那头不通；没有地址是这台电脑自己没连上
        case .offline: now.network.address == nil ? L("未连接网络") : now.network.kind == .wifi ? L("Wi‑Fi 已连接，无法上网") : L("网线已连接，无法上网")
        case .low: L("只剩 %@", percent)
        case .full: L("不充满可延缓电池老化")
        case .moved: who
        case .watch: watch.map { L("现在 %@", at(now, $0)) } ?? ""
        }
    }
    /// 自己加的那条，现在是多少。提醒要留好几秒，数还在变；读不到了，才写响的那一刻的
    private func at(_ now: Snapshot, _ w: Watch) -> String { w.amount(w.read(now)?.values.first ?? value).text }
    /// 球上和系统通知里写在 short 下面：Final Cut Pro 最费电，33 W。没什么可说就是空的。地方小时 name 把名字截短
    @MainActor public func most(_ feed: Feed, name: (String) -> String = { $0 }) -> String {
        if kind == .runaway || kind == .low && !who.isEmpty { return name(who) + " " + note(feed.now) }
        if let watch, !who.isEmpty { return L("%@ 现在 %@", name(who), at(feed.now, watch)) }
        guard let rank else { return name(note(feed.now)) }
        guard let p = feed.top(rank, 1).first, let v = p[rank].map({ Format.by(rank, $0).text }) else { return "" }
        return rank == .memory ? L("%@ 占内存最多，%@", name(p.name), v) : L("%@ 耗电最高 %@", name(p.name), v)
    }
    /// 表盘里写多少、走到哪、要不要变色。没有满格的（断网、换网络、网速、读写、瓦数、转速）不画表盘，是 nil
    public func dial(_ s: Snapshot) -> (amount: Amount, share: Double?, level: Level)? {
        func own(_ f: Figure, _ t: Topic) -> (Amount, Double?, Level) { (s[f], s.fraction(t), s.level(t)) }
        /// 不是 CPU 的温度，也用那个表盘
        func heat(_ v: Double?) -> (Amount, Double?, Level) { var x = s; x.cpu.temperature = v; return (x[.temperature], x.fraction(.temperature), .of(temperature: v?.rounded())) }
        switch (kind, watch?.what) {
        case (.heat, _), (_, .cpuTemperature): return own(.temperature, .temperature)
        case (.memory, _), (_, .memory): return own(.memory, .memory)
        case (.disk, _), (_, .diskFree): var x = s; x.disk.chosen = nil; return (x[.diskUsed], x.fraction(.disk), x.level(.disk))
        case (.runaway, _), (_, .cpu): return own(.cpu, .cpu)
        case (_, .gpu): return own(.gpu, .gpu)
        case (_, .gpuTemperature): return heat(s.gpu.temperature)
        case (_, .sensor) where watch?.kind == .temperature: return heat(s.sensors.first { $0.id == watch?.sensor }?.value)
        case (_, .neural): return (s.ane.use.map { Amount(Format.whole($0), "%") } ?? Snapshot.unknown, s.ane.use.map { $0 / 100 }, .normal)
        case (.low, _), (.full, _), (_, .battery): return who.isEmpty ? own(.battery, .battery) : (Amount(Format.whole(value), "%"), value / 100, Lines.device.level(value.rounded()))
        default: return nil
        }
    }
}

extension Watch {
    /// 盯的是传感器时，它是哪一类。只有编号也认得出，不用等读到
    public var kind: Sensor.Kind? { what == .sensor ? sensor.map(Sensor.Kind.init(id:)) ?? .temperature : nil }

    /// 归哪一类。那一类的模块关着就读不到，永远不会响
    public var topic: Topic {
        switch what {
        case .cpu: .cpu
        case .gpu, .neural: .gpu
        case .memory, .swap: .memory
        case .power, .battery: .battery
        case .download, .upload, .latency, .loss: .network
        case .diskRead, .diskWrite, .diskFree: .disk
        case .cpuTemperature, .gpuTemperature, .fan, .sensor: .temperature
        }
    }
    /// 电脑睡着就自己落下去的：占用、温度、功耗、转速、网速、读写。内存、电量、剩余空间睡醒还是那样；延迟和丢包看的是网，也不算
    var rests: Bool { above && ![.memory, .swap, .battery, .diskFree, .latency, .loss].contains(what) }
    /// 每条自己一个名字，改了哪一处就是另一条了。说过的照它存着，写法不能变
    var id: String { [what.rawValue, sensor ?? "", above ? "above" : "below", "\(value)", "\(minutes)"].joined(separator: " ") }
    /// CPU 温度高于 90°
    func line(_ name: String) -> String {
        // 性能核 3 高于 95°：名字末尾是编号、英文的，和“高于”隔开一点
        let name = Tongue.isChinese && name.last?.isASCII == true ? name + " " : name, v = amount(value).text
        return above ? L("%@高于 %@", name, v) : L("%@低于 %@", name, v)
    }
    /// 写在“高于”“低于”前面。英文要短，球上才放得下；传感器的名字有长有短，这里只说是哪一类，名字另写
    var called: String {
        switch what {
        case .cpu: L("CPU 占用", of: "提醒")
        case .cpuTemperature: L("CPU 温度", of: "提醒")
        case .gpu: L("GPU 占用", of: "提醒")
        case .gpuTemperature: L("GPU 温度", of: "提醒")
        case .neural: L("神经引擎")
        case .memory: L("内存占用", of: "提醒")
        case .swap: L("交换区")
        case .power: L("整机功耗", of: "提醒")
        case .battery: L("电量", of: "提醒")
        case .fan: L("风扇转速", of: "提醒")
        case .download: L("下载", of: "提醒")
        case .upload: L("上传", of: "提醒")
        case .latency: L("延迟")
        case .loss: L("丢包")
        case .diskRead: L("磁盘读")
        case .diskWrite: L("磁盘写")
        case .diskFree: L("磁盘剩余", of: "提醒")
        case .sensor: (kind ?? .temperature).name
        }
    }
    /// 现在是谁、多少，单位和 value 一样；读不到是 nil。几个风扇看转得最快的；磁盘看系统盘，外面放的那块一拔就换，会误报
    func read(_ s: Snapshot) -> [String: Double]? {
        let v: Double? = switch what {
        case .cpu: s.cpu.use
        case .cpuTemperature: s.cpu.temperature
        case .gpu: s.gpu.use
        case .gpuTemperature: s.gpu.temperature
        case .neural: s.ane.use
        case .memory: s.memory.use
        case .swap: s.memory.swap.map { $0 / 1_073_741_824 }
        case .power: s.power.system
        case .battery: s.battery?.percent
        case .fan: s.fans.compactMap(\.rpm).max()
        case .download: s.network.down.map { $0 / 1e6 }
        case .upload: s.network.up.map { $0 / 1e6 }
        case .latency: s.network.ping
        case .loss: s.network.loss
        case .diskRead: s.disk.system?.read.map { $0 / 1e6 }
        case .diskWrite: s.disk.system?.write.map { $0 / 1e6 }
        case .diskFree: s.disk.system.map { $0.free / 1e9 }
        case .sensor: nil
        }
        guard what == .sensor else { return v.map { ["": $0] } }
        return s.sensors.first { $0.id == sensor }.flatMap { x in x.value.map { [x.title: $0] } }
    }
    /// 数连着几分钟用的。核和 GPU 闲下来，温度就读不到了，那是凉了，算 0°，不能当成没变：不然中间凉过几分钟，也算一直热着。
    /// 传感器一个都没列出来，才是真的读不到。写“现在多少”的别用它
    func lasting(_ s: Snapshot) -> [String: Double]? {
        if let now = read(s) { return now }
        guard above, let chip = s.sensors.first(where: { x in
            switch what {
            case .cpuTemperature: x.isChip && !x.name.hasPrefix("GPU")
            case .gpuTemperature: x.isChip && x.name.hasPrefix("GPU")
            case .sensor: x.isChip && x.id == sensor
            default: false
            }
        }) else { return nil }
        return [what == .sensor ? chip.title : "": 0]
    }
    /// 网速和读写照填的时候写 MB/s，不跟着设置里的单位换
    func amount(_ v: Double) -> Amount {
        switch what {
        case .cpu, .gpu, .neural, .memory, .battery: Amount(Format.whole(v), "%")
        case .cpuTemperature, .gpuTemperature: Format.degree(v)
        case .swap: Format.memory(v * 1_073_741_824)
        case .power: Format.watts(v)
        case .fan: Amount(Format.whole(v), L("转"))
        case .download, .upload, .diskRead, .diskWrite: Amount(Format.short(v), "MB/s")
        case .latency: Format.milliseconds(v)
        case .loss: Format.percent(v)
        case .diskFree: Format.storage(v * 1e9)
        case .sensor: (kind ?? .temperature).amount(v)
        }
    }
}

/// 什么时候算出了一件事，什么时候算过去
struct Rule {
    enum Side { case above, below }
    /// 同一种里有几条时分得开：电脑和蓝牙设备的电量是两条线，自己加的每条都是一条
    let id: String, kind: Alert.Kind
    /// 过了 line 就算；回到 back 那头才算好。两条线隔开一截，在线上来回晃的不会反复响
    let side: Side, line: Double, back: Double
    /// 连着多少秒才响；好够多少秒才算过去，过去以后再犯才重新响
    var after = 0.0, calm = 600.0
    /// 刚开起来、刚睡醒，过这么多秒再看
    var settle = 0.0
    /// 睡着时自己就会好：芯片停了，热就散了。睡够 calm 这么久，醒来再犯是新的一件
    var rests = false
    /// 名单里不见了的，还照原来的算：蓝牙设备断开了，电还是那么少。别的不见了就是好了
    var keeps = false
    var watch: Watch?
    /// 响过以后叫一声
    var told: (@MainActor () -> Void)?
    /// 现在是谁、多少。说整台电脑时名字写空的；没事的可以不写；读不到是 nil，当作没变
    let read: @MainActor (Feed) -> [String: Double]?

    func isBad(_ v: Double) -> Bool { side == .above ? v >= line : v < line }
    func isGood(_ v: Double) -> Bool { side == .above ? v < back : v >= back }

    /// 写在前面的先响。moves 记着上次说过的网络是什么样
    @MainActor static func all(_ s: Settings, _ moves: Moves) -> [Rule] {
        func whole(_ v: Double?) -> [String: Double]? { v.map { ["": $0] } }
        let all = [
            // 只认系统说的降速。温度高不算：这台机器忙起来到 100° 是常事
            Rule(id: "heat", kind: .heat, side: .above, line: 1, back: 1, rests: true) { whole($0.now.cpu.throttled.map { $0 ? 1 : 0 }) },
            // 要回到“正常”才算过去，只退到“偏紧”不算
            Rule(id: "memory", kind: .memory, side: .above, line: 2, back: 1, after: 5) { whole($0.now.memory.pressure.map { Double($0.rawValue) }) },
            // 睡醒以后 Wi‑Fi 要几秒才连得回去
            Rule(id: "offline", kind: .offline, side: .above, line: 1, back: 1, after: s[.offline], settle: 30) { whole($0.now.network.isOnline.map { $0 ? 0 : 1 }) },
            // 一个线程空转，按说正好占满一个核。M2 Max 上量过（2026-12-23）：机器有空时 0.89 到 1 个核，中间 0.99；整台忙到四成多时，偶尔掉到 0.58。
            // 所以到 0.9 就算占满，偶尔掉下去的由一成的余地兜着。后台读不到系统进程是哪个，不算；压力测试是自己人，也不算
            Rule(id: "runaway", kind: .runaway, side: .above, line: 0.9, back: 0.7, after: s[.runaway] * 60, calm: 3600) { f in
                let cores = Double(f.machine.cores > 0 ? f.machine.cores : ProcessInfo.processInfo.processorCount)
                return f.procs.all.isEmpty ? nil : Dictionary(f.procs.all.compactMap { p in
                    guard !p.isSystem, let v = p.cpu.map({ $0 / 100 * cores }), v >= 0.7, p.bundleID?.hasPrefix("com.uuthings.fastpeek") != true else { return nil }; return (p.name, v)
                }, uniquingKeysWith: max)
            },
            // 插着电源就不算低，不管现在多少
            Rule(id: "low", kind: .low, side: .below, line: s[.low], back: s[.low] + 5) { whole($0.now.battery.map { $0.state == .unplugged ? $0.percent : 100 }) },
            Rule(id: "low.device", kind: .low, side: .below, line: s[.lowDevice], back: s[.lowDevice] + 5, keeps: true) { Dictionary($0.now.accessories.map { ($0.name, $0.percent) }, uniquingKeysWith: min) },
            // 系统盘满了电脑才出毛病，不跟着外面放的那块走
            Rule(id: "disk", kind: .disk, side: .below, line: s[.disk], back: s[.disk] * 1.1) { whole($0.now.disk.system.map { $0.free / 1e9 }) },
            Rule(id: "full", kind: .full, side: .above, line: s[.full], back: s[.full] - 5) { whole($0.now.battery.map { $0.state == .unplugged ? 0 : $0.percent }) },
            // Wi‑Fi、本机 IP、公网 IP 不是同时换好的，5 秒不再变才说，合成一条
            Rule(id: "moved", kind: .moved, side: .above, line: 1, back: 1, after: 5, told: moves.told) { f in moves.changes(f.now.network).map { [$0: 1] } ?? [:] },
        ]
        return all.filter { !s.alertsOff.contains($0.kind.rawValue) } + s.watches.map { w in
            // “高于”不带正好等于：填的是 0（丢包高于 0），一个都没丢时不算，也才退得回来
            Rule(id: w.id, kind: .watch, side: w.above ? .above : .below, line: w.above ? w.value.nextUp : w.value, back: w.above ? (w.value * 0.95).nextUp : w.value * 1.05, after: Double(w.minutes) * 60, rests: w.rests, watch: w) { w.lasting($0.now) }
        }
    }
}

/// 本机 IP、公网 IP、Wi‑Fi 名字，和上次说过的比，换了哪几样。读不到的（断着网、没给权限、没查过）当没变
@MainActor final class Moves {
    private enum Part { case wifi, address, publicAddress }
    private var known: [Part: String] = [:], here: [Part: String] = [:]
    func changes(_ n: Network) -> String? {
        here = [.wifi: n.wifi?.name, .address: n.address, .publicAddress: n.publicAddress].compactMapValues { $0 }
        known.merge(here) { old, _ in old }       // 头一次见到的不算换
        func new(_ p: Part) -> String? { here[p].flatMap { $0 == known[p] ? nil : $0 } }
        let all = [new(.wifi).map { L("Wi‑Fi 换成 %@", $0) }, new(.address).map { L("本机 IP 换成 %@", $0) }, new(.publicAddress).map { L("公网 IP 换成 %@", $0) }].compactMap { $0 }
        return all.isEmpty ? nil : all.joined(separator: L("，"))
    }
    func told() { known.merge(here) { $1 } }
}

/// 盯着数，出了事叫一声。同一件事只叫一次：弹过以后要好够一阵、再犯，才重新叫，时好时坏不会弹个没完。
/// 说过的存着，软件重开以后也不再说：磁盘满着，不能每次登录都响一回
@MainActor public final class Alerts {
    public var onAlert: ((Alert) -> Void)?

    private struct Key: Hashable { var rule: String, who: String }
    /// 一件正在发生的事：从什么时候开始，中间好过几秒，叫过没有，从什么时候起好了
    private struct Case { var since: Date; var off = 0.0, told = false; var better: Date? }
    private var cases: [Key: Case] = [:], rules: [Rule]
    /// 存着的一件，都是说过的
    struct Told: Codable, Hashable { var rule: String, who: String, since: Date; var better: Date? }
    struct Kept: Codable { var told: Set<Told> = [] }
    /// 盘上现在的
    private var kept: Set<Told>
    private let feed: Feed, defaults: UserDefaults?
    /// 上一份读数是什么时候的，最近一次开起来或睡醒，上一次叫
    private var last: Date?, woke = Date.distantPast, rang = Date.distantPast
    /// 岛和球上一条留 9 秒，几件事赶在一起就一条一条来
    static let apart = 10.0
    /// 存盘的钥匙
    static let key = "alerts"

    /// defaults 是说过的存哪，不给就不存。只有常驻程序存
    public convenience init(feed: Feed, store: SettingsStore, defaults: UserDefaults? = nil) { self.init(feed: feed, store: store, defaults: defaults) { Rule.all($0, Moves()) } }
    init(feed: Feed, store: SettingsStore, defaults: UserDefaults? = nil, rules make: @escaping (Settings) -> [Rule]) {
        self.feed = feed; self.defaults = defaults; rules = make(store.value)
        kept = defaults?.data(forKey: Self.key).flatMap { Archive.read($0, usual: Kept(), samples: ["told": Told(rule: "", who: "", since: Date())]) }?.told ?? []
        // 重开当成睡了一觉：说过的还算说过，没说过的从头数
        for t in kept { cases[Key(rule: t.rule, who: t.who)] = Case(since: t.since, told: true, better: t.better) }; tidy()
        store.watch(self) { [weak self] old, new in
            guard let self, old.alertsOff != new.alertsOff || old.alertLimits != new.alertLimits || old.watches != new.watches else { return }
            rules = make(new); tidy(); save()
        }
        // 黑屏时也盯着，知道是几点开始的；亮了再叫，不然没人看见
        feed.on(.tick, self, inDark: true) { [weak self] in self?.look() }
    }

    /// 关掉的、删掉的不留着，再打开时从头算；改了数的接着算，叫过的不重新叫
    private func tidy() { let ids = Set(rules.map(\.id)); cases = cases.filter { ids.contains($0.key.rule) } }
    /// 说过的变了才写盘。好了不到一分钟的先不记：在线上来回晃的，一秒变一次
    private func save() {
        guard let defaults, let last else { return }
        let told = Set(cases.filter(\.value.told).map { k, c in Told(rule: k.rule, who: k.who, since: c.since, better: c.better.flatMap { last.timeIntervalSince($0) >= 60 ? $0 : nil }) })
        guard told != kept, let d = try? JSONEncoder().encode(Kept(told: told)) else { return }; kept = told; defaults.set(d, forKey: Self.key)
    }
    private func look() {
        let now = feed.now.time, gap = last.map { now.timeIntervalSince($0) } ?? -1; last = now; rang = min(rang, now)
        // 刚开起来、睡了一觉、改了钟：还没叫的从头数
        if gap < 0 || gap >= Trail.broken {
            let over = Set(rules.filter { $0.rests && gap >= $0.calm }.map(\.id)); woke = now
            cases = cases.filter { !over.contains($0.key.rule) }.mapValues { $0.told ? $0 : Case(since: now) }
        }
        for rule in rules where now.timeIntervalSince(woke) >= rule.settle {
            guard let read = rule.read(feed) else { continue }
            for (who, v) in read where rule.isBad(v) { let k = Key(rule: rule.id, who: who); if cases[k] == nil { cases[k] = Case(since: now) } }
            for (k, c) in cases where k.rule == rule.id && (read[k.who] != nil || !rule.keeps) { cases[k] = step(c, rule, k.who, read[k.who], now, gap) }
        }
        save()
    }
    /// 这件事过了一下以后怎样了，nil 是过去了。v 是现在多少，名单里没有它就是 nil
    private func step(_ old: Case, _ rule: Rule, _ who: String, _ v: Double?, _ now: Date, _ gap: Double) -> Case? {
        var c = old; let bad = v.map(rule.isBad) ?? false
        if c.told {
            if bad { rule.told?() }
            c.better = v.map(rule.isGood) ?? true ? min(c.better ?? now, now) : nil
            return c.better.map { now.timeIntervalSince($0) < rule.calm } ?? true ? c : nil
        }
        // 要连着几分钟的，中间好了几秒不算断，加起来别超过十分之一：再忙的软件也会歇一下。只要连着几秒的，断一下就重新数
        guard bad else { c.off += max(0, gap); return c.off > (rule.after < 60 ? 0 : rule.after / 10) ? nil : c }
        if let v, !feed.dark, now.timeIntervalSince(c.since) >= rule.after, now.timeIntervalSince(rang) >= Self.apart {
            c.told = true; rang = now; rule.told?(); onAlert?(Alert(rule.kind, who: who, value: v, since: c.since, watch: rule.watch))
        }
        return c
    }
}
