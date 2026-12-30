import AppKit
import Core
import Kit

// 历史页右边那一栏写什么：每一类现在的全部读数，分好组。细项里有的，这里一样都不少。
// 有历史的带着 metric，点了左边就画它；没有历史的只说现在。

/// 要外面帮忙的几件事。哪样没接，画面上就没有哪样，不会点了没反应
public struct HistoryHelp {
    public enum Permission: Sendable { case location, localNetwork }
    /// 从哪天起一共用了多少流量
    public struct Traffic: Sendable {
        public var since: Date, down: Double, up: Double
        public init(since: Date, down: Double, up: Double) { self.since = since; self.down = down; self.up = up }
    }
    /// 断过一次网。还没好时 end 是 nil
    public struct Outage: Sendable {
        public var start: Date, end: Date?
        public init(start: Date, end: Date?) { self.start = start; self.end = end }
    }
    /// 查公网地址和国家：用户点了才叫，查不到给 nil
    public var findAddress: (() async -> (address: String, country: String?)?)?
    /// 去要一项权限，用户点了才叫
    public var ask: ((Permission) -> Void)?
    /// 这一项给过了没有。权限归常驻程序，给了也只有它读得到，这里就写去哪看，不能再叫人去允许
    public var hasGiven: (Permission) -> Bool = { _ in false }
    /// 流量、断网记录，最近的在前。都是常驻程序记的，一分钟问一次
    public var traffic: (() -> Traffic?)?
    public var outages: (() -> [Outage])?
    public var copy: (String) -> Void = { NSPasteboard.general.clearContents(); NSPasteboard.general.setString($0, forType: .string) }
    public init() {}
}

/// 一行读数
struct Fact: Equatable {
    /// 点一下做什么
    enum Act: Equatable { case copy(String), ask(HistoryHelp.Permission), find }
    var name: String
    /// 有历史的：点了左边就画它
    var metric: Metric?
    /// 写成什么。负载有三个数、开机时长是几天几小时，挨着写，gap 是隔多远
    var values: [Amount] = [], gap: CGFloat = 4
    /// 停上去写的那句；地址那几行直接写在后面
    var note = ""
    /// 横条占几成。没有横条的，数从横条那里写起
    var share: Double?
    var level = Level.normal
    /// 地址长，名字窄一点，点一下复制
    var isAddress = false, act: Act?
}

/// 一组。note 写在组名后面，isLong 的那句长，另起一行；isAnswer 的一行都没有也列着，组名后面那句就是答案（“今天断过网 没断过”）
struct FactGroup: Equatable { var name: String, note = "", isLong = false, isAnswer = false, rows: [Fact] }

/// 查公网地址查到哪一步了
enum Lookup: Equatable { case idle, busy, failed, found(address: String, country: String?) }

/// 照这一刻的读数列出一类
struct FactList {
    let now: Snapshot, day: Day, machine: Machine, settings: Settings
    /// 每样今天最高（电池、磁盘剩余是最低）的数，从历史库里读
    var best: [Metric: Double] = [:]
    var traffic: HistoryHelp.Traffic?, outages: [HistoryHelp.Outage]?, canAsk = false, canFind = false, lookup = Lookup.idle, given: (HistoryHelp.Permission) -> Bool = { _ in false }

    func groups(_ k: Kind) -> [FactGroup] {
        let all = switch k { case .temperature: temperature; case .cpu: cpu; case .gpu: gpu; case .memory: memory; case .power: power; case .network: network; case .disk: disk; case .battery: battery }
        return all.filter { !$0.rows.isEmpty || $0.isAnswer }
    }

    // MARK: 一行

    /// 有历史的一行。name 是在这一组里叫什么，full 是横条满格，不给就是今天最高的那个数
    private func row(_ m: Metric, _ name: String, full: Double? = nil, level l: Level? = nil) -> Fact {
        let r = Reading(m, now, machine), v = now[r.metric], top = full ?? r.fixed ?? max(best[r.metric] ?? 0, v ?? 0)
        let most = best[r.metric].map { r.isLow ? L("今天最低 %@", r.style.show($0).text) : L("今天最高 %@", r.style.show($0).text) }
        return Fact(name: name, metric: r.metric, values: [v.map(r.style.show) ?? Snapshot.unknown], note: Self.join(r.note, most), share: v.map { part($0, top) } ?? 0, level: v.map { l ?? r.level($0) } ?? .normal)
    }
    /// 没有历史的一行
    private func word(_ name: String, _ v: Amount?, _ note: String = "", share: Double? = nil, _ l: Level = .normal) -> Fact { word(name, [v ?? Snapshot.unknown], note, share: share, l) }
    private func word(_ name: String, _ v: [Amount], _ note: String = "", share: Double? = nil, gap: CGFloat = 4, _ l: Level = .normal) -> Fact {
        Fact(name: name, values: v, gap: gap, note: Self.join(note, L("无历史记录，仅显示当前值")), share: share.map { min(1, max(0, $0)) }, level: l)
    }
    private static func join(_ a: String?...) -> String { a.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: L("。")) }
    private func part(_ v: Double, _ full: Double) -> Double { full > 0 ? min(1, max(0, v / full)) : 0 }
    /// 几处的平均，写成温度
    private func mean(_ name: String, _ all: [Double], hottest: Double?, _ say: (String) -> String) -> Fact {
        guard !all.isEmpty else { return word(name, nil, hottest == nil ? "" : L("空闲时无法读取"), share: 0) }
        let v = all.reduce(0, +) / Double(all.count); return word(name, Format.degree(v), hottest.map { say(Format.degree($0).text) } ?? "", share: v / Self.hottest, Lines.heat.level(v.rounded()))
    }
    private static let hottest = 110.0

    /// 某一类的传感器。整机、电源输入另有一行，不重复列
    private func sensors(_ k: Sensor.Kind) -> [Sensor] { now.sensors.filter { $0.kind == k && Metric($0.id).plain.rawValue == $0.id } }
    private func row(_ s: Sensor, full: Double? = nil) -> Fact { row(Metric(s.id), s.title, full: full) }

    /// 同一个单位的几样并排画横条，用同一把尺子：满格是它们今天最高的那个数，往上取一档。各画各的满格，2.5 W 的条会比 8 W 的还长
    private func ruler(_ s: Style) -> (full: Double, note: String) {
        let all: [Metric], steps: [Double]
        switch s {
        case .watts: all = [.power, .cpuWatts, .gpuWatts, .powerInput] + sensors(.power).map { Metric($0.id) }; steps = [10, 20, 50, 100, 150, 200]
        case .volts: all = sensors(.voltage).map { Metric($0.id) }; steps = [15, 20, 30, 50]
        case .amps: all = sensors(.current).map { Metric($0.id) }; steps = [1, 2, 5, 10]
        case .net: all = [.netDown, .netUp]; steps = Units.bits ? [10, 50, 100, 200, 500, 1000, 2000, 5000, 10000].map { $0 * 125_000 } : [1, 5, 10, 20, 50, 100, 200, 500, 1000].map { $0 * 1e6 }
        case .io: all = [.disk, .diskRead, .diskWrite]; steps = [100, 200, 500, 1000, 2000, 5000, 10000].map { $0 * 1e6 }
        default: all = [.ping]; steps = [50, 100, 200, 500, 1000]
        }
        let most = all.map { max(best[$0] ?? 0, now[$0] ?? 0) }.max() ?? 0, full = steps.first { $0 >= most } ?? steps[steps.count - 1]
        return (full, L("上限 %@", (s == .volts || s == .amps ? Amount(String(Int(full)), s == .volts ? "V" : "A") : s.show(full)).text))
    }

    // MARK: 八类

    private var temperature: [FactGroup] {
        let all = sensors(.temperature), one = all.filter(\.isOne), order = ["左风道", "右风道", "无线网卡", "硬盘", "电池"] // L
        /// 有名字的在前，常看的几样在最前
        func rank(_ s: Sensor) -> Int { s.name == s.id ? 99 : order.firstIndex { s.name.hasPrefix($0) } ?? order.count }
        let rest = all.filter { !$0.isOne }.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        let kinds = ["超级核", "性能核", "能效核", "CPU 核", "GPU"], cores = one.enumerated().sorted { a, b in // L
            func at(_ s: Sensor) -> Int { kinds.firstIndex { s.name.hasPrefix($0) } ?? kinds.count }; return (at(a.element), a.offset) < (at(b.element), b.offset)
        }.map(\.element)
        // CPU 那一类关掉时一个核都没有，去传感器里找，读的是同一个编号
        let mine = now.cpu.cores.isEmpty ? one.filter { !$0.name.hasPrefix("GPU") }.compactMap(\.value) : now.cpu.cores.compactMap(\.temperature)
        let full = now.fans.compactMap(\.max).max()
        return [
            FactGroup(name: L("温度"), note: L("上限 %@", Format.degree(Self.hottest).text), rows: [
                row(.cpuTemperature, L("CPU 最高温度"), full: Self.hottest, level: now.level(.temperature)), row(.gpuTemperature, L("GPU 最高温度"), full: Self.hottest),
                mean(L("CPU 平均"), mine, hottest: now.cpu.temperature) { L("最高 %@", $0) }, mean(L("GPU 平均"), one.filter { $0.name.hasPrefix("GPU") }.compactMap(\.value), hottest: now.gpu.temperature) { L("最高 %@", $0) },
            ]),
            FactGroup(name: L("其他位置"), rows: rest.map { row($0, full: Self.hottest) }),
            FactGroup(name: L("风扇", of: "标题"), note: full.map { L("上限 %@", Amount(String(Int($0)), L("转")).text) } ?? "", rows: now.fans.indices.map { i in
                let f = now.fans[i]; var r = row(.fan(i), f.title, full: f.max); if settings.fanPercent, let v = f.rpm, v > 0, let m = f.max { r.values = [.whole(v / m * 100, "%")] }
                // 系统刚让它变快变慢，还没转到的时候
                if let v = f.rpm, let t = f.target, t > 0, abs(t - v) > 100 { r.note = Self.join(L("正在调至 %d 转", Int(t)), r.note) }; return r
            }),
            FactGroup(name: L("每个核"), rows: cores.map { row($0, full: Self.hottest) }),
        ]
    }
    /// 这台电脑有哪几种核，快的在前
    private var kinds: [CPU.Kind] { let all = layout; return [.superb, .performance, .efficiency].filter(all.contains) }
    private var layout: [CPU.Kind] { now.cpu.cores.isEmpty ? machine.layout : now.cpu.cores.map(\.kind) }
    private var cpu: [FactGroup] {
        let c = now.cpu, all = layout, watts = ruler(.watts).full, use = c.use.map { $0.rounded() }
        let speeds = kinds.map { k in
            switch k {
            case .superb: row(.superMHz, L("超级核频率", of: "窄处"))
            case .performance: row(.performanceMHz, L("性能核频率", of: "窄处"))
            case .efficiency: row(.efficiencyMHz, L("能效核频率", of: "窄处"))
            }
        }
        let means = kinds.map { k in
            let v = c.cores.filter { $0.kind == k }.compactMap(\.use), a = v.isEmpty ? nil : v.reduce(0, +) / Double(v.count), name = switch k { case .superb: L("超级核平均"); case .performance: L("性能核平均"); case .efficiency: L("能效核平均") }
            return word(name, a.map { .whole($0, "%") }, L("同类核合计"), share: (a ?? 0) / 100, a.map { Lines.busy.level($0.rounded()) } ?? .normal)
        }
        return [
            FactGroup(name: L("占用"), rows: [
                row(.cpu, L("合计"), level: now.level(.cpu)), row(.cpuSystem, L("系统")),
                word(L("用户"), now[.user], L("软件占用"), share: (use ?? 0) / 100 - (c.system ?? 0) / 100), word(L("空闲"), now[.free], share: use.map { 1 - $0 / 100 } ?? 0),
            ]),
            FactGroup(name: L("运行速度"), rows: speeds + [
                row(.cpuWatts, L("功耗"), full: watts),
                word(L("过热降速"), c.throttled.map { Amount($0 ? L("已开始") : L("无")) }, L("温度过高时降低速度"), c.throttled == true ? .hot : .normal),
                word(L("负载"), c.load.isEmpty ? [Snapshot.unknown] : c.load.map { Amount(String(format: "%.1f", $0)) }, L("1、5、15 分钟，超过 %d 排队", machine.cores), gap: 10),
                word(L("开机"), c.bootTime.map { When.long(now.time.timeIntervalSince($0)) } ?? [Snapshot.unknown], L("自上次重启起")),
            ]),
            // 同一种的排在一起。编号照系统的，不照排好的先后
            FactGroup(name: L("每个核"), rows: means + kinds.flatMap { k in all.indices.filter { all[$0] == k }.map { row(.core($0), Reading.core(.core($0), now, machine)) } }),
        ]
    }
    private var gpu: [FactGroup] {
        let g = now.gpu, n = now.ane
        return [
            FactGroup(name: L("占用"), rows: [
                row(.gpu, L("合计"), level: now.level(.gpu)), word(L("渲染"), g.renderer.map { .whole($0, "%") }, L("画面着色和计算"), share: (g.renderer ?? 0) / 100), word(L("几何"), g.tiler.map { .whole($0, "%") }, L("图形的形状和位置，游戏时较高"), share: (g.tiler ?? 0) / 100),
            ]),
            FactGroup(name: L("运行速度"), rows: [
                row(.gpuMHz, L("频率"), full: g.maxMHz), row(.gpuWatts, L("功耗"), full: ruler(.watts).full), row(.gpuTemperature, L("温度"), full: Self.hottest),
                word(L("显存"), g.memory.map(Format.memory), L("图形占用的内存")), word(L("屏幕"), g.framesPerSecond.map { .whole($0, L("帧/秒")) }, L("每秒刷新次数")),
            ]),
            FactGroup(name: L("神经引擎"), rows: [row(.ane, L("占用")), word(L("读内存"), n.read.map(Format.io), L("读取待处理的数据")), word(L("写内存"), n.write.map(Format.io), L("写入处理结果"))]),
        ]
    }
    private var memory: [FactGroup] {
        let m = now.memory, total = m.total > 0 ? m.total : machine.memory, all = Format.memory(total).text, gb = { (v: Double) in Amount(String(format: "%.1f", v / 1_073_741_824), "GB") }
        // 几块怎么分和面板上那条分段横条一样，加起来正好是全部
        let used = m.used ?? 0, wired = m.wired ?? 0, squeezed = m.compressed ?? 0, rest = max(0, total - used), cache = min(m.cache ?? 0, rest)
        let parts: [(String, Double, String)] = [
            (L("应用"), max(0, used - wired - squeezed), L("软件正在使用")), (L("系统"), wired, L("系统占用，无法释放")), (L("压缩"), squeezed, L("压缩不常用的数据，节省空间")), (L("缓存"), cache, L("可随时释放给软件")), (L("空闲", of: "内存"), rest - cache, L("未使用")),
        ]
        return [
            FactGroup(name: L("合计"), rows: [row(.memory, L("占用"), level: now.level(.memory)), word(L("已用"), m.used.map(gb), L("共 %@", all))]),
            FactGroup(name: L("内存组成"), note: L("共 %@", all), rows: parts.enumerated().map { i, p in word(p.0, m.use == nil ? nil : gb(p.1), p.2, share: m.use == nil ? 0 : p.1 / total, i == 2 ? now.level(.memory) : .normal) }),
            FactGroup(name: L("其他"), rows: [row(.swap, L("交换区"), full: total), row(.memorySpeed, L("读写速度", of: "内存"))]),
        ]
    }
    private var power: [FactGroup] {
        let watts = ruler(.watts), amps = ruler(.amps), volts = ruler(.volts), d = day.averageWatts
        return [
            FactGroup(name: L("功率"), note: watts.note, rows: [row(.power, L("整机"), full: watts.full), row(.cpuWatts, "CPU", full: watts.full), row(.gpuWatts, "GPU", full: watts.full)]
                // 没有电池的，从插座进来多少就是整机功耗，不列两遍
                + (machine.hasBattery ? [row(.powerInput, L("电源输入"), full: watts.full)] : []) + sensors(.power).map { row($0, full: watts.full) }),
            FactGroup(name: L("今天"), rows: [
                word(L("平均"), d.map(Format.watts), day.since()), word(L("用电"), d.map { _ in day.energy < 1000 ? .whole(day.energy, "Wh") : Amount(String(format: "%.1f", day.energy / 1000), "kWh") }, L("1000 Wh 为一度电")),
            ]),
            FactGroup(name: L("电流"), note: amps.note, rows: sensors(.current).map { row($0, full: amps.full) }),
            FactGroup(name: L("电压"), note: volts.note, rows: sensors(.voltage).map { row($0, full: volts.full) }),
        ] + (machine.hasBattery ? [] : [accessories])
    }
    private var network: [FactGroup] {
        let n = now.network, speed = ruler(.net), wait = ruler(.latency); var out: [FactGroup] = []
        out.append(FactGroup(name: L("网速"), note: speed.note, rows: [row(.netDown, L("下载"), full: speed.full), row(.netUp, L("上传"), full: speed.full)]))
        var ping = row(.ping, L("延迟"), full: wait.full); if n.isOnline == false { ping.values = [Amount(L("无网络"))]; ping.level = now.level(.network) }
        out.append(FactGroup(name: L("连接质量"), note: wait.note, rows: [ping, word(L("抖动"), n.jitter.map(Format.milliseconds), L("延迟的波动，越小越稳定"), share: (n.jitter ?? 0) / wait.full), row(.loss, L("丢包"), full: 100)]))
        var flow = [word(L("今天下载"), Format.storage(day.downloaded), day.since()), word(L("今天上传"), Format.storage(day.uploaded), day.since())]
        if let t = traffic {
            let since = When.since(t.since, now: now.time); flow += [word(L("%@起下载", since), Format.storage(t.down)), word(L("%@起上传", since), Format.storage(t.up))]
        }
        out.append(FactGroup(name: L("流量"), rows: flow))
        if let w = n.wifi {
            let far = w.noise.flatMap { b in w.signal.map { L("比信号低 %d，差值越大越好", Int(($0 - b).rounded())) } }, good = w.signal.map { $0 >= -60 ? L("当前良好") : $0 >= -70 ? L("当前一般") : L("当前偏弱") }
            out.append(FactGroup(name: "Wi‑Fi", rows: [
                word(L("信号"), w.signal.map(Self.dbm), good.map { L("越接近 0 越好，%@", $0) } ?? "", share: w.signal.map { ($0 + 100) / 60 } ?? 0), word(L("噪声"), w.noise.map(Self.dbm), far ?? ""),
                word(L("速率"), w.rate.map { .whole($0, "Mbps") }, [w.standard, w.band, w.channel.map { L("%d 信道", $0) }].compactMap(\.self).joined(separator: L("，"))),
            ]))
        }
        out.append(FactGroup(name: L("地址"), note: L("点击复制"), rows: addresses))
        // 今天的，加上现在还没好的；今天没断过，以前断过的说一声是哪天。和细项一个算法
        if let outages { let today = outages.filter { $0.end == nil || $0.start >= day.start || Calendar.current.isDate($0.start, inSameDayAs: now.time) }, none = outages.first.map { L("未断网，上次为 %@", Format.date($0.start)) } ?? L("未断网")
            out.append(FactGroup(name: L("今天断网"), note: n.isOnline == false ? L("已断网") : today.isEmpty ? none : L("%d 次", today.count), isAnswer: true, rows: today.map { o in
                let far = (o.end ?? now.time).timeIntervalSince(o.start), long = far < 60 ? L("%d 秒", max(1, Int(far))) : Format.duration(far)
                // 记录一分钟才来一次，网通没通自己每秒都读着：已经通了的，不能还写“还没好”
                let say = o.end != nil ? L("断网 %@", long) : n.isOnline == true ? L("已恢复") : String(format: L("尚未恢复，已持续 %@", of: "窄处"), long)
                return Fact(name: Format.clock(o.start), values: [Amount(say)], level: o.end == nil ? now.level(.network) : .normal)
            }))
        }
        return out
    }
    /// 负号用数学里的那个，和数一样宽
    private static func dbm(_ v: Double) -> Amount { let n = Int(v.rounded()); return Amount(n < 0 ? "−\(-n)" : String(n), "dBm") }
    private var addresses: [Fact] {
        let n = now.network; var out: [Fact] = []
        func add(_ name: String, _ v: String?, _ note: String = "", _ act: Fact.Act? = nil) { out.append(Fact(name: name, values: v.map { [Amount($0)] } ?? [], note: note, isAddress: true, act: act ?? (v == nil ? nil : .copy(v!)))) }
        if let k = n.kind {
            let name = switch k { case .wifi: "Wi‑Fi"; case .ethernet: L("有线"); case .other: L("其他") }
            out.append(Fact(name: L("连接方式"), values: [Amount([name, n.interface].compactMap(\.self).joined(separator: L("，")))], note: n.wifi?.channel.map { L("%d 信道", $0) } ?? "", isAddress: true))
        }
        if n.kind == .wifi { if let name = n.wifi?.name { add(L("网络名"), name) } else if given(.location) { add(L("网络名"), nil, L("可在面板中查看")) } else if canAsk { add(L("网络名"), nil, L("需要“定位”权限", of: "窄处"), .ask(.location)) } }
        if let a = n.address { add(L("本机 IP"), a) } else { add(L("本机 IP"), nil, L("无法读取")) }
        switch lookup {
        case .busy: add(L("公网 IP"), nil, L("正在查询…"))
        case .found(let a, let c): add(L("公网 IP"), a, Self.country(c))
        case .failed: if canFind { add(L("公网 IP"), nil, L("查询失败，点击重试"), .find) }
        case .idle: if let a = n.publicAddress { add(L("公网 IP"), a, Self.country(n.country)) } else if canFind { add(L("公网 IP"), nil, L("点击查询"), .find) }
        }
        if let r = n.router { add(L("路由器"), r) }
        if let v = n.routerPing { out.append(Fact(name: L("到路由器"), values: [Amount(Format.milliseconds(v).text)], note: n.wifi == nil ? L("仅本地网络") : L("仅本地网络，偏高时应检查 Wi‑Fi"), isAddress: true)) }
        else if n.router != nil, given(.localNetwork) { add(L("到路由器"), nil, L("可在面板中查看")) }
        else if n.router != nil, canAsk { add(L("到路由器"), nil, L("需要“本地网络”权限", of: "窄处"), .ask(.localNetwork)) }
        for (i, d) in n.dns.prefix(3).enumerated() { add(i == 0 ? "DNS" : "", d) }
        if let h = n.hardwareAddress { add(L("物理地址"), h) }
        return out
    }
    /// 查到的常常是两个字母的代号，写成国家的名字
    private static func country(_ c: String?) -> String { c.map { $0.count == 2 ? Tongue.locale.localizedString(forRegionCode: $0) ?? $0 : $0 } ?? "" }

    private var disk: [FactGroup] {
        let d = now.disk, flow = ruler(.io), v = d.main, h = v?.isInternal == false ? v?.health : d.health, total = max(v?.total ?? 0, 1), size = Style.storage.show
        let used = v.map { $0.total - $0.free }, empty = v.map { $0.free - $0.purgeable }, left = h?.lifeUsed.map { max(0, 100 - $0.rounded()) }, hot = sensors(.temperature).first { $0.name.hasPrefix("硬盘") }
        var out = [
            FactGroup(name: L("读写"), note: flow.note, rows: [
                row(.disk, L("读写合计"), full: flow.full), row(.diskWrite, L("写"), full: flow.full), row(.diskRead, L("读"), full: flow.full),
                word(L("开机后写入"), d.totalWritten.map(Format.storage), L("自上次重启起")), word(L("开机后读取"), d.totalRead.map(Format.storage), L("自上次重启起")),
            ]),
            FactGroup(name: L("空间"), note: v.map { [L("共 %@", size($0.total).text), $0.fileSystem].compactMap(\.self).joined(separator: L("，")) } ?? "", rows: [
                row(.diskFree, L("剩余"), level: now.level(.disk)), word(L("已用"), used.map(size), share: (used ?? 0) / total, now.level(.disk)),
                word(L("可清除"), v.map { size($0.purgeable) }, L("空间不足时由系统自动清理"), share: (v?.purgeable ?? 0) / total), word(L("空闲", of: "磁盘"), empty.map(size), L("不含可清除的空间"), share: (empty ?? 0) / total),
            ]),
        ]
        out.append(FactGroup(name: L("健康"), note: v?.model ?? "", rows: [
            word(L("硬盘健康"), left.map { .whole($0, "%") }, left.map { L("剩余寿命 %d%%，%@", Int($0), $0 >= 90 ? L("状态良好") : $0 >= 50 ? L("状态正常") : $0 >= 10 ? L("磨损较多") : L("应备份并更换")) } ?? "", share: (left ?? 0) / 100, left.map { $0 < 10 ? .warn : .normal } ?? .normal),
            word(L("备用块"), h?.spare.map { .whole($0, "%") }, L("替换损坏区域，用尽应更换硬盘"), share: (h?.spare ?? 0) / 100),
            // 外面放的是外接盘时，这一格是它自己的温度，历史里存的是自带那块的
            hot.flatMap { v?.isInternal == false ? nil : row(Metric($0.id), L("温度"), full: Self.hottest) } ?? word(L("温度"), h?.temperature.map(Format.degree), share: (h?.temperature ?? 0) / Self.hottest, h?.temperature.map { Lines.heat.level($0.rounded()) } ?? .normal),
            word(L("通电"), h?.powerOnHours.map { .whole($0, L("小时")) }, h?.powerOnHours.map { L("累计 %d 天", Int(($0 / 24).rounded())) } ?? ""),
            word(L("累计写入"), h?.written.map(Format.storage), L("自出厂起")), word(L("累计读取"), h?.read.map(Format.storage), L("自出厂起")),
            word(L("异常断电"), h?.unsafeShutdowns.map { .whole(Double($0), L("次")) }, L("未关机时断电的次数")), word(L("错误"), h?.errors.map { .whole(Double($0)) }, L("出现错误时应先备份"), (h?.errors ?? 0) > 0 ? .warn : .normal),
        ]))
        // 别的盘一块一组
        for x in d.volumes where x.path != v?.path {
            let l = now.level(x); var rows = [word(L("剩余"), size(x.free), L("共 %@", size(x.total).text), share: x.total > 0 ? (x.total - x.free) / x.total : 0, l)]
            // 自带的几个卷在同一块盘上，速度和健康上面写过了
            if !(x.isInternal && v?.isInternal == true) {
                rows += [word(L("写"), x.write.map(Format.io)), word(L("读"), x.read.map(Format.io))]
                let life = x.health?.lifeUsed, words = [life.map { L("已用寿命") + " " + Amount.whole($0, "%").text }, x.health?.temperature.map { Format.degree($0).text }].compactMap(\.self), isBad = (life ?? 0) > 90
                if !words.isEmpty { rows.append(word(L("健康"), Amount(words.joined(separator: L("，"))), isBad ? L("寿命将尽，应先备份") : "", isBad ? .hot : .normal)) }
            }
            out.append(FactGroup(name: x.name, note: ([L("共 %@", size(x.total).text)] + [x.fileSystem, x.link.map { $0 == "Thunderbolt" ? L("雷雳") : $0 }, x.model].compactMap(\.self)).joined(separator: L("，")), isLong: true, rows: rows))
        }
        return out
    }
    /// 还能用多久、多久充满：细项最上面的那句
    private var lasting: String {
        guard let b = now.battery else { return "" }; let time = b.minutes.map { Format.duration($0 * 60, whole: true) }
        switch b.state {
        case .plugged: return L("已接电源")
        case .charging: return time.map { L("再过 %@充满", $0) } ?? L("正在充电")
        case .unplugged: return time.map { L("剩余 %@", $0) } ?? L("使用电池")
        }
    }
    private var battery: [FactGroup] {
        let b = now.battery, w = b?.watts, whole = b?.capacity.map { Int($0.rounded()) }, new = b?.designCapacity.map { Int($0.rounded()) }
        let life = whole.map { w in new.map { L("当前 %d mAh，出厂 %d mAh", w, $0) } ?? L("当前 %d mAh", w) }, heat = sensors(.temperature).filter { $0.name.hasPrefix("电池") }
        return [
            FactGroup(name: L("电量和寿命"), note: lasting, rows: [
                row(.battery, L("电量"), level: now.level(.battery)), word(L("健康"), b?.health.map { .whole($0, "%") }, life ?? "", share: (b?.health ?? 0) / 100),
                word(L("充电循环"), b?.cycles.map { .whole(Double($0), L("次")) }, L("设计寿命 1000 次"), share: Double(b?.cycles ?? 0) / 1000), word(L("当前容量"), whole.map { Amount(String($0), "mAh") }, new.map { L("出厂容量 %d mAh", $0) } ?? ""),
            ]),
            // 正数是在充，负数是在放；接着电源又充满了，两样都接近 0
            FactGroup(name: L("用电"), rows: [
                row(.power, L("整机功耗"), full: ruler(.watts).full), word(L("充电器"), b?.state == .unplugged ? Amount(L("未连接")) : b?.adapterWatts.map { .whole($0, "W") }, L("充电器的最大功率")),
                word(L("充放电"), w.map { Format.watts(abs($0)) }, w.map { abs($0) < 0.5 ? L("未充电，未放电") : $0 > 0 ? L("正在充电") : L("正在放电") } ?? ""),
                word(L("电压"), b?.volts.map { Amount(String(format: "%.1f", $0), "V") }, L("随电量升高")), word(L("电流"), b?.amps.map { Amount(String(format: "%.1f", abs($0)), "A") }, L("乘以电压即为功率")),
            ]),
            // 关了“温度”，传感器一个都不读，只有电池的还单独读着
            FactGroup(name: L("温度"), rows: heat.isEmpty ? b?.temperature.map { [word(L("电池"), Format.degree($0), share: $0 / Self.hottest, Lines.heat.level($0.rounded()))] } ?? [] : heat.map { row($0, full: Self.hottest) }),
            accessories,
        ]
    }
    private var accessories: FactGroup { FactGroup(name: L("蓝牙设备"), rows: now.accessories.map { word($0.name, .whole($0.percent, "%"), share: $0.percent / 100, now.level($0)) }) }
}

extension Amount {
    static func whole(_ v: Double, _ unit: String = "") -> Amount { Amount(String(Int(v.rounded())), unit) }
}
