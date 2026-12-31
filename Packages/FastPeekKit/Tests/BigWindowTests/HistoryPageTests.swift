import AppKit
import Fixture
import Kit
import Testing
@testable import BigWindow
@testable import Core

/// 示例：定稿的那台 M2 Max。Fixture 里没有的传感器、蓝牙设备在这里补上，连着每个核一共 69 样能看历史
enum Sheet {
    static let mac = Fixture.machine
    static let sensors: [(id: String, kind: Sensor.Kind, name: String, value: Double)] =
        ["Tp1h", "Tp1t", "Tp1p", "Tp1l"].enumerated().map { ($1, .temperature, "能效核 \($0 + 1)", 40 + Double($0)) } + ["Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j"].enumerated().map { ($1, .temperature, "性能核 \($0 + 1)", 43 + Double($0)) } + [
            ("Tg0f", .temperature, "GPU 1", 41), ("Tg0j", .temperature, "GPU 2", 42), ("TG0H", .temperature, "GPU 散热片", 36), ("TaLP", .temperature, "左风道", 34), ("TaRF", .temperature, "右风道", 33),
            ("TW0P", .temperature, "无线网卡", 45), ("TH0x", .temperature, "硬盘", 38), ("TB1T", .temperature, "电池 1", 31), ("TB2T", .temperature, "电池 2", 30.6),
            ("VD0R", .voltage, "电源输入", 20.1), ("VP0R", .voltage, "12V 供电", 12.4), ("ID0R", .current, "电源输入", 0.9), ("IDBR", .current, "屏幕背光", 0.12), ("IU1R", .current, "左雷雳口", 0.1), ("IU2R", .current, "右雷雳口", 0),
            ("PSTR", .power, "整机", 18), ("PDTR", .power, "电源输入", 18), ("PPBR", .power, "电池", 0.4), ("PU1R", .power, "左雷雳口", 0.5), ("PU2R", .power, "右雷雳口", 0),
        ]
    static func full(_ f: Fixture = .idle) -> Snapshot {
        var s = f.snapshot; s.sensors = sensors.map { Sensor(id: $0, kind: $1, name: $2, value: $3) }; s.accessories = [Accessory(id: "a", name: "妙控键盘", percent: 76), Accessory(id: "b", name: "妙控板", percent: 11)]; return s
    }
    /// 定稿里能点出历史的 69 样。整机、电源输入的功率各有一个传感器编号，说的是同一样，不另算
    static let all: [Metric] = [.cpuTemperature, .gpuTemperature, .cpu, .cpuSystem, .cpuWatts, .efficiencyMHz, .performanceMHz, .gpu, .gpuWatts, .gpuMHz, .ane, .memory, .swap, .memorySpeed, .power, .powerInput, .netDown, .netUp, .ping, .loss, .disk, .diskRead, .diskWrite, .diskFree, .battery]
        + (0..<12).map(Metric.core) + [.fan(0), .fan(1)] + sensors.map { Metric($0.id) }.filter { $0.plain == $0 }
}

extension 大窗口 {
@Suite struct 历史的算法 {
    /// 有夏令时的地方：2026-03-08 两点拨到三点，2026-11-01 两点拨回一点
    private let la: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }()
    private func at(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date { la.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))! }
    /// 早就开始记了，哪一段都记满了
    private var old: Date { at(1, 1) - 300 * 86_400 }
    private func r(_ m: Metric, _ s: Snapshot = Sheet.full()) -> Reading { Reading(m, s, Sheet.mac) }

    // MARK: 一样读数

    @Test func 八类_每一类先画它的主读数_别的各归各的() {
        #expect(Sheet.all.count == 69 && Set(Sheet.all).count == 69); #expect(Kind.allCases.map(\.main) == [.cpuTemperature, .cpu, .gpu, .memory, .power, .netDown, .disk, .battery] && Kind.allCases.allSatisfy { Kind($0.main) == $0 })
        let want: [(Kind, [String])] = [(.temperature, ["gpu.temperature", "Tp0D", "Tg0f", "TaLP", "TH0x", "TB1T", "fan.1"]), (.cpu, ["core.11", "cpu.system", "cpu.watts", "cpu.p.mhz"]), (.gpu, ["ane", "gpu.watts", "gpu.mhz"]), (.memory, ["memory.swap", "memory.speed"]), (.power, ["PSTR", "PDTR", "VD0R", "ID0R", "PU1R", "power.input"]), (.network, ["net.up", "net.ping", "net.loss"]), (.disk, ["disk.read", "disk.write", "disk.free"])]
        for (k, list) in want { for m in list { #expect(Kind(Metric(m).plain) == k, "\(m)") } }
    }
    /// 单独写时带上是哪一种数：只写“左风道”，看不出是温度
    @Test func 单独写的名字_谁也不和谁重样() {
        let names = Sheet.all.map { r($0).name }; #expect(Set(names).count == 69, "\(Dictionary(grouping: names) { $0 }.filter { $1.count > 1 }.keys)")
        for (m, name) in [("Tp0D", "性能核 4 的温度"), ("TaLP", "左风道的温度"), ("TB1T", "电池 1 的温度"), ("VD0R", "电源输入的电压"), ("ID0R", "电源输入的电流"), ("PU1R", "左雷雳口的功率"), ("power.input", "电源输入的功率"), ("cpu.watts", "CPU 的功耗"), ("cpu.p.mhz", "性能核的频率"), ("gpu.mhz", "GPU 的频率"), ("core.4", "性能核 1"), ("fan.1", "右风扇"), ("cpu.temperature", "温度")] { #expect(r(Metric(m)).name == name) }
        // 传感器还没读到时先写编号，别的照样有名字
        #expect(r(Metric("Tp0D"), Snapshot()).name == "Tp0D 的温度" && r(.fan(0), Snapshot()).name == "风扇"); #expect(Sheet.all.allSatisfy { !r($0, Snapshot()).name.isEmpty })
        #expect(Sheet.all.allSatisfy { !r($0).note.isEmpty }, "每一样都说一句是干什么用的：\(Sheet.all.filter { r($0).note.isEmpty })")
    }
    @Test func 风扇那句写最慢多少_这台没有就不写() {
        #expect(r(.fan(0)).note == L("每分钟转数，最低 %d", 1350)); var s = Sheet.full(); s.fans[0].min = nil; #expect(r(.fan(0), s).note == L("每分钟转数"))
    }
    @Test func 每个核叫什么_数到第几个() {
        var m = Machine(); m.efficiencyCores = 2; m.performanceCores = 3; func say(_ s: Snapshot) -> [String] { (0..<5).map { Reading.core(.core($0), s, m) } }
        #expect(say(Snapshot()) == ["能效核 1", "能效核 2", "性能核 1", "性能核 2", "性能核 3"], "没在读的时候照这台电脑有几个核来")
        // 两块芯片拼成的，两种核是一段隔一段编号的
        var s = Snapshot(); let mixed = [CPU.Kind.efficiency, .performance, .superb, .efficiency, .performance]; s.cpu.cores = mixed.map { CPU.Core(kind: $0) }
        #expect(say(s) == ["能效核 1", "性能核 1", "超级核 1", "能效核 2", "性能核 2"]); m.kinds = mixed; #expect(say(Snapshot()) == say(s), "没在读的时候也照系统排的先后"); #expect(Reading.core(.core(40), s, m) == "core.40")
    }
    /// 名单只有六份，每一样借离它最近的那份
    @Test func 是谁占的_借最近的那一份() {
        let want: [(Rank, [String])] = [(.power, ["cpu.temperature", "Tp0D", "TaLP", "TB1T", "VD0R", "PU1R", "fan.0", "power.input", "ane", "battery"]), (.cpu, ["cpu", "core.3", "cpu.system", "cpu.p.mhz"]), (.gpu, ["gpu", "gpu.temperature", "gpu.watts"]), (.memory, ["memory", "memory.swap", "memory.speed"]), (.net, ["net.down", "net.ping", "net.loss", "TW0P"]), (.io, ["disk", "disk.free", "TH0x"])]
        for (rank, list) in want { for m in list { let q = r(Metric(m)); #expect(q.rank == rank && History.watched.contains { $0.metric == q.blame }, "\(m)") } }
    }
    @Test func 过了线才变色_照屏幕上写着的那个数看() {
        func levels(_ m: Metric, _ v: [Double]) -> [Level] { v.map { r(m).level($0) } }; func words(_ m: Metric, _ v: [Double]) -> [String] { v.map { r(m).word($0) } }
        for m in [Metric.cpuTemperature, .gpuTemperature, Metric("TB1T")] { #expect(levels(m, [79.4, 79.5, 94.4, 94.5]) == [.normal, .warn, .warn, .hot] && words(m, [79, 80, 95]) == ["", L("偏高"), L("很高")]) }
        for m in [Metric.cpu, .gpu, .core(3)] { #expect(levels(m, [79.4, 79.5, 94.5]) == [.normal, .warn, .hot] && words(m, [79, 80, 95]) == ["", L("占用高"), L("满载")]) }
        #expect(levels(.battery, [100, 40, 39, 20, 19]) == [.normal, .normal, .warn, .warn, .hot] && words(.battery, [40, 39, 19]) == ["", L("偏低"), L("电量低")])
        // 93 瓦不是 93 度；内存听系统说的压力，不看百分比，历史里没记压力，就不变
        for m in [Metric.memory, .power, Metric("PU1R"), .ping, .loss, .netDown, .diskFree, .fan(0), .cpuSystem, .ane] { #expect(levels(m, [0, 96, 5e12]) == [.normal, .normal, .normal] && r(m).word(96) == "", "\(m.rawValue)") }
        #expect(Sheet.all.filter { r($0).isLow } == [.diskFree, .battery])
    }

    // MARK: 刻度

    /// 写在图上的一个刻度，换回原来的数
    private func read(_ s: String, _ y: Style) -> Double {
        let n = Double(s.prefix { $0.isNumber || $0 == "." })!, unit = s.drop { $0.isNumber || $0 == "." || $0 == " " }
        let k: Double = switch unit { case "KB/s": 1e3; case "MB/s": 1e6; case "GB/s": 1e9; case "GHz": 1e3; case "KB": 1024; case "MB": 1_048_576; case "GB": y == .memory ? 1_073_741_824 : 1e9; case "TB": 1e12; default: 1 }; return n * k
    }
    /// 顶上留着一点，不贴着边，又不空太多；标在一半的那个数写出来不走样，不能把 1.25 写成 1.3
    @Test func 图顶取好念的数_一半的那个也写得准() {
        let tries: [(Style, [Double])] = [(.watts, [0.3, 3.1, 18, 47, 93, 100, 140]), (.volts, [0.2, 12.4, 20.1]), (.amps, [0.02, 0.12, 0.9, 4.7]), (.turns, [0, 1350, 2310, 5777]), (.ghz, [444, 2424, 3504]), (.mhz, [30, 444, 1398]), (.latency, [3, 16.2, 180, 2400]), (.loss, [0, 3, 12.5, 60, 100]), (.net, [0, 900, 1.26e6, 2e6, 25.6e6, 4.1e9]), (.io, [0, 6.1e5, 320e6, 6.1e9]), (.memory, [0, 0.4 * 1_073_741_824, 1.3 * 1_073_741_824, 21 * 1_073_741_824]), (.storage, [234e9, 3.2e12])]
        for (y, all) in tries { for v in all {
            let top = y.top(v); #expect((top >= v * 1.04 || y == .loss && top == 100) && (top <= max(v * 2.1, y == .loss ? 4 : y == .amps ? 0.2 : y == .turns ? 2000 : 2 * y.unit)), "\(y) \(v) → \(top)")
            for m in [top, top / 2] { #expect(abs(read(y.mark(m), y) - m) <= m * 1e-6, "\(y) \(v)：\(m) 写成 \(y.mark(m))") }
        } }
    }
    @Test(arguments: [
        (.netUp, 1.26e6, "1.3 MB/s", ["0", "750 KB/s", "1.5 MB/s"]), (.ping, 16.2, "16 毫秒", ["0", "10 毫秒", "20 毫秒"]), (.loss, 0, "0%", ["0", "2%", "4%"]), (.loss, 100, "100%", ["0", "50%", "100%"]), (.swap, 1.3 * 1_073_741_824, "1.3 GB", ["0", "1 GB", "2 GB"]), (.memorySpeed, 26e9, "26 GB/s", ["0", "15 GB/s", "30 GB/s"]),
        (.ane, 3, "3%", ["0%", "50%", "100%"]), (.memory, 41, "41%", ["0%", "50%", "100%"]), (.cpu, 9, "9%", ["0%", "20%", "40%", "60%", "80%", "95%"]), (.battery, 80, "80%", ["0%", "20%", "40%", "60%", "80%", "100%"]), (.cpuTemperature, 74, "74°", ["0°", "20°", "40°", "60°", "80°"]), (.gpuTemperature, 88, "88°", ["0°", "20°", "40°", "60°", "80°", "95°"]),
        (.cpuWatts, 23, "23 W", ["0", "15 W", "30 W"]), (.performanceMHz, 3504, "3.5 GHz", ["0", "2.0 GHz", "4.0 GHz"]), (.gpuMHz, 444, "444 MHz", ["0", "250 MHz", "500 MHz"]), (.diskRead, 320e6, "320 MB/s", ["0", "200 MB/s", "400 MB/s"]), (.diskWrite, 6.1e9, "6.1 GB/s", ["0", "4 GB/s", "8 GB/s"]),
        (.fan(0), 2310, "2310 转", ["0", "1500 转", "3000 转"]), (.fan(0), 0, "停转", ["0", "1000 转", "2000 转"]), (Metric("IU1R"), 0.12, "0.1 A", ["0", "0.1 A", "0.2 A"]), (Metric("VD0R"), 20.1, "20.1 V", ["0", "15.0 V", "30.0 V"]),
    ] as [(Metric, Double, String, [String])]) func 每一样照自己的单位写(_ m: Metric, _ v: Double, _ text: String, _ marks: [String]) {
        let q = r(m), top = q.top(v); #expect(q.style.show(v).text == text && top >= v && q.marks(top).map(\.text) == marks, "\(q.style.show(v).text) \(q.marks(top).map(\.text))"); #expect(q.marks(top)[0].at == 0, "都从零画起")
    }
    @Test func 磁盘剩余_满格是这块盘多大() {
        var s = Sheet.full(); s.disk.volumes[0].total = 995e9; #expect(r(.diskFree, s).top(234e9) == 995e9 && r(.diskFree, s).marks(995e9).map(\.text) == ["0 GB", "498 GB", "995 GB"]); s.disk.volumes = []; #expect(r(.diskFree, s).top(234.3e9) == 300e9, "盘没读到就照最高的取整")
    }

    // MARK: 怎么切

    private func plan(_ p: Period, _ first: Date?, _ now: Date) -> Plan? { Plan(p.reach(Own()), first: first, now: now, calendar: la) }
    /// “自定义”里填了几
    private func plan(_ n: Int, _ unit: Own.Unit, _ first: Date?, _ now: Date) -> Plan? { Plan(.last(Own(n, unit)), first: first, now: now, calendar: la) }
    @Test func 一条都没有就没有图_记了一分钟就有() {
        let now = at(12, 22, 15, 26).addingTimeInterval(20); for p in Period.allCases { #expect(plan(p, nil, now) == nil && plan(p, at(12, 22, 15, 26), now) == nil && plan(p, at(12, 22, 15, 25), now) != nil) }
    }
    @Test func 六小时和二十四小时是曲线_一分钟一格() throws {
        let now = at(12, 22, 15, 26).addingTimeInterval(20)
        for (p, n) in [(Period.hours, 361), (.day, 1441)] { let x = try #require(plan(p, old, now)); #expect(x.shape == .line && x.since == nil && x.edges.count == n + 1 && x.edges.last == at(12, 22, 15, 27) && zip(x.edges, x.edges.dropFirst()).allSatisfy { $1.timeIntervalSince($0) == 60 }) }
    }
    /// 看真的记了多久，不看按了哪个按钮：记了两天就按“30 天”，画一根柱没法看
    @Test func 一根管多久_照一共记了多久() throws {
        let now = at(12, 22, 15, 26); func shape(_ p: Period, _ hours: Double) -> Plan.Shape? { plan(p, now - hours * 3600, now)?.shape }
        for p in [Period.week, .month, .all] { #expect(shape(p, 36) == .line && shape(p, 36.1) == .hours(2) && shape(p, 24 * 3) == .hours(2) && shape(p, 24 * 5) == .hours(4), "\(p)") }
        #expect(shape(.week, 9000) == .hours(4) && shape(.month, 9000) == .days && shape(.all, 9000) == .months); #expect(shape(.month, 24 * 7) == .hours(4) && shape(.month, 24 * 8) == .days && shape(.all, 24 * 44) == .days && shape(.all, 24 * 45) == .weeks)
        #expect(shape(.all, 24 * 365) == .weeks && shape(.all, 24 * 366) == .months, "366 天以内一周一根")
        let all = try #require(plan(.all, now - 365 * 86_400, now)), month = try #require(plan(.month, old, now)), week = try #require(plan(.week, old, now)); #expect(all.edges.count == 54 && month.edges.count == 31 && week.edges.count == 7 * 6 - 2 + 1, "\(all.edges.count) \(week.edges.count)")
        #expect(week.edges[0] == at(12, 16) && month.edges[0] == at(11, 23) && all.edges.dropLast().last == at(12, 16), "最后一周是今天往回七天")
    }
    /// 填多长就照多长切。天数照日历算，今天算一天；只填一天、填小时分钟的，从现在往回数满
    @Test func 自定义_填几就看几() throws {
        let now = at(12, 22, 15, 26); func shape(_ n: Int, _ u: Own.Unit) -> Plan.Shape? { plan(n, u, old, now)?.shape }
        #expect([1, 2, 4, 5, 8, 9, 45, 46, 365, 366, 367].map { shape($0, .day) } == [.line, .hours(2), .hours(2), .hours(4), .hours(4), .days, .days, .weeks, .weeks, .weeks, .months]); #expect([1, 36, 37, 96, 97, 192, 193, 9999].map { shape($0, .hour) } == [.line, .line, .hours(2), .hours(2), .hours(4), .hours(4), .days, .months]); #expect([1, 90, 2160, 2161, 9999].map { shape($0, .minute) } == [.line, .line, .line, .hours(2), .hours(4)])
        let three = try #require(plan(3, .day, old, now)), one = try #require(plan(1, .day, old, now)), hours = try #require(plan(37, .hour, old, now)), short = try #require(plan(1, .minute, old, now))
        #expect(three.edges[0] == at(12, 20) && three.since == nil && one.edges[0] == at(12, 21, 15, 26) && hours.edges[0] == at(12, 21, 2, 26) && short.edges == [at(12, 22, 15, 25), now, now + 60])
        #expect(plan(2, .day, old, at(12, 22, 11))?.shape == .line, "上午看两天，一共才三十五个小时")
        #expect(plan(300, .day, at(12, 1), now)?.shape == .days && plan(300, .day, at(12, 1), now)?.since == at(12, 1), "没记这么久的，照记了多久切")
    }
    @Test func 没记满的说从哪一刻开始记的() throws {
        let now = at(12, 22, 15, 26), first = at(12, 22, 9, 3).addingTimeInterval(41); for p in [Period.day, .week, .all] { let x = try #require(plan(p, first, now)); #expect(x.since == at(12, 22, 9, 3) && x.edges[0] == at(12, 22, 9, 3)) }
        #expect(plan(.hours, first, now)?.since == nil && plan(.week, at(12, 1), now)?.since == nil && plan(.month, at(12, 1), now)?.since == at(12, 1))
    }
    /// 过期的那一天要分几个小时才清完：凌晨库里还有 365 天又 5 小时前的。照它画，“全部”一会儿一周一根，一会儿一月一根
    @Test func 全部的起点_夹在保留时间里_一周一柱不来回跳() throws {
        let now = at(12, 22, 1), first = now - (365 * 24 + 5) * 3600, born = try #require(Plan.born(first, days: 365, now: now, calendar: la)), x = try #require(plan(.all, born, now))
        #expect(plan(.all, first, now)?.shape == .months, "不夹住就是一月一根"); #expect(x.shape == .weeks && x.edges[0] == Keep.start(365, now: now, calendar: la) && x.since == x.edges[0])
        // 关机几天再打开，过期的还没来得及清；换夏令时的那两天也一样
        for now in [at(12, 22), at(12, 22, 0, 1), at(12, 22, 5, 59), at(12, 22, 23, 59), at(3, 8, 3, 1), at(11, 1, 1, 30)] { for late in [0.0, 1, 4] { #expect(plan(.all, Plan.born(now - (365 + late) * 86_400, days: 365, now: now, calendar: la), now)?.shape == .weeks, "\(now) \(late)") } }
        #expect(Plan.born(first, days: nil, now: now, calendar: la) == first && Plan.born(at(12, 1), days: 365, now: now, calendar: la) == at(12, 1) && Plan.born(nil, days: 365, now: now, calendar: la) == nil, "一直留着的不夹，记得还没那么久的也不夹")
    }

    /// 三月那天没有两点，十一月那天一点有两回：格子照样从早到晚，一格都不重
    @Test(arguments: [(3, 8), (3, 9), (11, 1), (11, 2), (12, 22)]) func 换夏令时的那天_四小时一格也对(_ month: Int, _ day: Int) throws {
        for back in [2.0, 6] { for hour in [0, 1, 3, 15, 23] {
            let now = at(month, day, hour, 26), x = try #require(plan(.week, now - back * 86_400, now)); guard case .hours(let n) = x.shape else { Issue.record("\(x.shape)"); return }
            #expect(zip(x.edges, x.edges.dropFirst()).allSatisfy { $0 < $1 } && x.edges.dropLast().allSatisfy { let c = la.dateComponents([.month, .day, .hour, .minute], from: $0); return c.minute == 0 && (c.hour! % n == 0 || c.month == 3 && c.day == 8 && c.hour == 3) }, "\(x.edges)")
            #expect(x.edges.last == at(month, day, hour, 27))
        } }
    }
    /// 每分钟的只留三十天。点进去看的一天，整天都还在的一分钟一个点，已经清掉一截的一小时一个点
    @Test(arguments: [(0, Plan.Shape.line), (1, .line), (29, .line), (30, .hourly), (31, .hourly), (45, .hourly), (400, .hourly)]) func 点进去看的一天_三十天以内一分钟一个点(_ back: Int, _ shape: Plan.Shape) throws {
        let now = at(12, 22, 17, 42), t = la.date(byAdding: .day, value: -back, to: now)!, x = try #require(Plan(.part(Part(.day, t, t, calendar: la)), first: .distantPast, now: now, calendar: la)); #expect(x.shape == shape && x.isOld(now) == (shape == .hourly) && x.edges[0] == la.startOfDay(for: t) && (back == 0 || x.edges.last == la.startOfDay(for: t + 86_400)))
        if shape == .hourly { #expect((24...26).contains(x.edges.count), "24 个点，改夏令时的那天差一个：\(x.edges.count)") }
    }
    /// 一次跳两小时、跳半小时的时区，问系统“这一天的两点”，它给的是第二天的
    @Test(arguments: [("Antarctica/Troll", 3, 29), ("Australia/Lord_Howe", 10, 4), ("America/Havana", 3, 8), ("Asia/Beirut", 3, 29)]) func 夏令时跳得怪的时区_格子和时刻也不乱(_ zone: String, _ month: Int, _ day: Int) throws {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: zone)!; let that = c.startOfDay(for: c.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!), now = c.date(from: DateComponents(year: 2026, month: month, day: day + 1, hour: 23, minute: 26))!
        for back in [2.5, 6] {
            let x = try #require(Plan(Period.week.reach(Own()), first: now - back * 86_400, now: now, calendar: c)); #expect(zip(x.edges, x.edges.dropFirst()).allSatisfy { $0 < $1 && $1.timeIntervalSince($0) <= 5 * 3600 } && x.edges.contains(that), "\(x.edges)")
        }
        let k = 492 / (now.timeIntervalSince(that)), all = Curve.ticks(from: that, to: now, width: 492, now: now, calendar: c) { CGFloat($0.count) * 7 }.map { Double($0.x) / k / 3600 }; #expect(all.count >= 3 && zip([0] + all, all + [now.timeIntervalSince(that) / 3600]).allSatisfy { $1 > $0 && $1 - $0 <= 16 }, "\(all)")
    }
    /// 记得比一年长：一个月一根，头一根从头一天起，往后都从一号起，不管大月小月、改没改夏令时
    @Test func 比一年还长的_一个月一根() throws {
        let now = at(12, 22, 15, 26), first = now - 1000 * 86_400, x = try #require(plan(.all, first, now)), n = x.edges.count - 1; #expect(x.shape == .months && x.since == first && x.edges[n] == at(12, 22, 15, 27))
        #expect(x.edges.dropFirst().dropLast().allSatisfy { let c = la.dateComponents([.day, .hour, .minute], from: $0); return c.day == 1 && c.hour == 0 && c.minute == 0 } && x.edges[0] == la.startOfDay(for: first) && x.edges[1] > first && la.component(.month, from: x.edges[n - 1]) == 12 && zip(x.edges, x.edges.dropFirst()).allSatisfy { $0 < $1 })
        let a = la.dateComponents([.year, .month], from: x.edges[0]); #expect(n == (2026 - a.year!) * 12 + 12 - a.month! + 1, "一个月都不少：\(n)")
        // 头一条正好是一号零点的，不多出一根空的
        #expect(plan(.all, at(1, 1) - 365 * 86_400, now)!.edges[0] == at(1, 1) - 365 * 86_400)
        // 这一类删过、只留了半年：照自己有多少画
        #expect(plan(.all, now - 200 * 86_400, now)?.shape == .weeks && plan(.all, now - 20 * 86_400, now)?.shape == .days && plan(.all, now - 3 * 3600, now)?.shape == .line)
        #expect(plan(365, .day, first, now)?.shape == .weeks && plan(365, .day, first, now)?.since == nil, "看一年的还是一周一根")
    }
    @Test func 头一天开始记以前的几格不画_整天没开机的留着() throws {
        let now = at(12, 22, 15, 26), x = try #require(plan(.week, at(12, 18, 9), now)), n = x.edges.count - 1; func skip(_ from: Int) -> Int { x.skip((0..<n).map { $0 >= from }, calendar: la) }
        #expect(x.shape == .hours(4) && skip(2) == 2 && skip(0) == 0 && skip(5) == 5 && skip(6) == 0 && skip(9) == 0); #expect(plan(.month, at(11, 1), now)!.skip([false, true], calendar: la) == 0, "一天一根的不裁")
    }

    // MARK: 裁好的一段

    /// 照每格开头的时刻给数，凑出从库里读来的样子
    private func record(_ m: Metric, at reach: Reach, first: Date, now: Date, calendar: Calendar? = nil, _ v: (Date) -> Double?) -> Record {
        let c = calendar ?? la, plan = Plan(reach, first: first, now: now, calendar: c)!; var s = HistorySpan(); s.points = plan.edges.dropLast().map { t in v(t).map { .init(time: t, value: $0, average: $0 * 0.8, other: $0 * (r(m).isLow ? 1.5 : 0.5)) } }
        let all = s.points.compactMap { $0?.value }; s.highest = all.max(); s.lowest = all.min(); s.average = all.isEmpty ? nil : all.reduce(0, +) / Double(all.count); return Record(r(m), reach, plan, s, tops: s.best(lowest: r(m).isLow).map { [$0] } ?? [], born: first, now: now, calendar: c)
    }
    /// 自定义的是 364 天，正好 52 周
    private func record(_ m: Metric, _ p: Period, first: Date, now: Date, calendar: Calendar? = nil, _ v: (Date) -> Double?) -> Record { record(m, at: p.reach(Own(364)), first: first, now: now, calendar: calendar, v) }
    @Test func 柱底下的日子_写在那天几根的正中间() {
        let now = at(12, 22, 15, 26), w = record(.cpu, .week, first: old, now: now) { _ in 9 }.names
        #expect(w.map(\.text) == ["12月16日", "12月17日", "12月18日", "12月19日", "12月20日", L("昨天"), L("今天")] && w.map(\.span) == [6, 6, 6, 6, 6, 6, 4] && w.map(\.from) == [0, 6, 12, 18, 24, 30, 36])
        let m = record(.cpu, .month, first: old, now: now) { _ in 9 }.names; #expect(m.map(\.from) == [1, 8, 15, 22, 29] && m.map(\.text) == ["11月24日", "12月1日", "12月8日", "12月15日", L("今天")])
        // 一年：换月的那一周写月份，挨着“这周”的不写
        let y = record(.cpu, .own, first: old, now: now) { _ in 9 }.names; #expect(y.map(\.text) == (1...11).map { "\($0)月" } + [L("本周")] && y.last == .init(from: 51, span: 1, text: L("本周")) && y.allSatisfy { $0.span == 1 }, "\(y.map(\.text))")
    }
    /// 一个月一根：每年一月写哪一年；停上去写这一个月
    @Test func 一个月一根的_写年份() {
        let now = at(12, 22, 15, 26), r = record(.cpuTemperature, .all, first: at(12, 22) - 1000 * 86_400, now: now) { t in t < at(1, 1) && t >= at(1, 1) - 62 * 86_400 ? nil : 60 }, n = r.points.count
        #expect(r.names.map(\.text) == ["2025年", "2026年"] && r.names.map(\.from) == [n - 24, n - 12] && r.names.allSatisfy { $0.span == 1 }, "\(r.names)"); #expect(r.gaps.map(r.time) == ["2025年11月1日 到 2025年12月31日"], "\(r.gaps.map(r.time))")
        #expect(r.shape.each(low: false) == "每月一柱，取最高值" && r.shape.best(low: true) == "当月最低" && r.rest(3) == "当月平均 48°，最低 30°" && r.reach.best(low: false) == "历史最高")
    }
    @Test func 没有记录的_挨着的说成一段() {
        let now = at(12, 22, 15, 26), w = record(.cpu, .week, first: old, now: now) { t in t >= at(12, 20, 20) && t < at(12, 21, 4) || t >= at(12, 22, 8) || t < at(12, 17) ? nil : 9 }
        #expect(w.gaps.map(w.time) == ["12月16日 0:00 到 24:00", "12月20日 20:00 到昨天 4:00", "今天 8:00 至今"], "\(w.gaps.map(w.time))")
        let m = record(.cpu, .month, first: old, now: now) { t in t < at(11, 25) || t == at(12, 21) ? nil : 9 }; #expect(m.gaps.map(m.time) == ["11月23日 到11月24日".replacing("到1", with: "到 1"), L("昨天")], "\(m.gaps.map(m.time))")
    }
    @Test func 停在一根柱上_下面写平均和最低() {
        let now = at(12, 22, 15, 26), w = record(.cpuTemperature, .week, first: old, now: now) { _ in 60 }, m = record(.power, .month, first: old, now: now) { _ in 50 }, y = record(.battery, .own, first: old, now: now) { _ in 50 }
        #expect(w.rest(3) == "4 小时平均 48°，最低 30°" && w.rest(w.points.count - 1) == "12:00 至今平均 48°，最低 30°"); #expect(m.rest(3) == "当天平均 40 W，最低 25 W" && m.rest(29) == "今天平均 40 W，最低 25 W")
        #expect(y.rest(3) == "当周平均 40%，最高 75%", "电池看的是最低，另一头是最高")
        // 从现在往回数满的，头一格从中间开始：写从几点到几点
        #expect(record(.power, at: .last(Own(37, .hour)), first: old, now: now) { _ in 50 }.rest(0) == "2:26 至 4:00平均 40 W，最低 25 W")
    }

    // MARK: 曲线上的点

    private func points(_ v: [Double?], from: Date) -> [HistorySpan.Point] { v.enumerated().compactMap { i, x in x.map { .init(time: from + Double(i) * 60, value: $0, average: $0) } } }
    @Test func 收点_最高的一刻一定留着_头尾是真的() {
        var g = SystemRandomNumberGenerator(); let t = at(12, 22)
        for low in [false, true] { for n in [2, 5, 61, 700, 1441] {
            let v = (0..<n).map { _ in Double.random(in: 0...100, using: &g) }, all = points(v, from: t), k = 480 / CGFloat(n * 60), runs = Curve.runs(all, from: t, scale: k, low: low)
            #expect(runs.count == 1 && runs[0].first!.x <= 1 && runs[0].last!.x >= CGFloat((n - 1) * 60) * k - 1); let kept = runs[0].map(\.point.value); #expect((low ? kept.min() : kept.max()) == (low ? v.min() : v.max()) && kept.count <= 480 / 6 + 3)
            #expect(runs[0].allSatisfy { all.contains($0.point) && abs($0.x - CGFloat($0.point.time.timeIntervalSince(t)) * k) < 0.001 } && zip(runs[0], runs[0].dropFirst()).allSatisfy { $0.x < $1.x })
        } }
    }
    /// 少记了一两分钟不算断；断得久，可是画出来窄得看不清的，也直接连过去，免得扎下去一根刺
    @Test func 断多久才算断() {
        let t = at(12, 22); func count(_ gap: Int, _ k: CGFloat) -> Int { Curve.runs(points((0..<200).map { (50..<50 + gap).contains($0) ? nil : 9 }, from: t), from: t, scale: k, low: false).count }
        #expect(count(2, 0.1) == 1 && count(3, 0.1) == 2 && count(20, 0.1) == 2); #expect(count(20, 0.006) == 1 && count(22, 0.006) == 2, "窄过 8 点的连过去")
    }
    /// 不管从几点看到几点、哪种语言：落在整点上，谁也不挨着谁，“现在”和头一个一直在
    @Test(arguments: [Language.zh, .en]) func 横轴上的时刻不叠_落在整点上(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let font = Fonts.text(Size.note); func wide(_ s: String) -> CGFloat { TextLine(s, font, light.ink).width }
        for w in [440, 492] as [CGFloat] { for minutes in [2, 9, 61, 200, 600, 1441, 2160] { for m in stride(from: 0, to: 1440, by: 47) {
            let b = at(11, 1) + Double(m) * 60, a = b - Double(minutes) * 60, all = Curve.ticks(from: a, to: b, width: w, now: b, calendar: la, wide: wide); var free = wide(When.moment(a, now: b, calendar: la)) + 8
            for x in all { #expect(x.x - wide(x.text) / 2 >= free && x.x + wide(x.text) / 2 <= w - wide(L("现在")) - 8, "\(l) \(minutes) \(m) \(all)"); free = x.x + wide(x.text) / 2 + 8; let t = a + Double(x.x / w) * b.timeIntervalSince(a), c = la.dateComponents([.minute, .second], from: t.addingTimeInterval(0.5)); #expect(c.minute! % 5 == 0 && c.second == 0) }
        } } }
    }
    @Test func 收成小图_保住最高点_换着看各取各的() {
        func thin(_ v: [Double?], _ n: Int, _ s: Stat, low: Bool = false) -> [Double?] { BigWindow.thin(v.map { $0.map { .init(time: old, value: $0, average: $0 + 1, other: $0 + 2) } }, n, s, low: low) }
        let v: [Double?] = [nil, nil, 1, 9, 2, nil, nil, nil, 3, 4, 0]; #expect(thin(v, 3, .high) == [1, 9, 4] && thin(v, 3, .average) == [2, 6.5, 10 / 3] && thin(v, 3, .low) == [3, 4, 2], "平时头一个数是最高的，另一头是最低的"); #expect(thin(v, 3, .low, low: true) == [1, 2, 0] && thin(v, 3, .high, low: true) == [3, 11, 6], "电池反过来")
        #expect(thin(v, 20, .high) == v && thin([1, 2, nil, nil], 2, .high) == [2, nil] && thin([nil, nil], 9, .high) == [nil, nil] && thin([5], 9, .high) == [5, 5] && thin([], 9, .high) == []); for n in [36, 61, 82, 721, 1441] { #expect(thin([Double?](repeating: 1, count: n), 36, .high).allSatisfy { $0 == 1 }) }
    }

    // MARK: 时刻怎么说

    /// 今年的不写年份，去年和更早的写。昨天就写昨天，过了年也一样
    @Test func 哪天哪一刻怎么说() {
        let now = at(12, 22, 15, 26), new = at(1, 1, 9), last = at(1, 1) - 3600; func day(_ t: Date, _ n: Date) -> String { When.day(t, now: n, calendar: la) }
        #expect([now, at(12, 21, 3), at(12, 20), at(1, 1)].map { day($0, now) } == [L("今天"), L("昨天"), "12月20日", "1月1日"] && day(last, now) == "2025年12月31日"); #expect(day(last, new) == L("昨天") && day(last - 86_400, new) == "2025年12月30日")
        #expect(When.moment(at(5, 4, 8, 5), now: now, calendar: la) == "5月4日 8:05" && When.moment(last, now: now, calendar: la) == "2025年12月31日 23:00" && When.brief(last, now: now, calendar: la) == "2025年12月31日" && When.brief(at(5, 4, 8), now: now, calendar: la) == "5月4日 8:00" && When.brief(last, now: new, calendar: la) == "昨天 23:00", "窄的地方，写了年份就不写几点")
        // 点进去以后，标题上有哪年、哪天了
        #expect(When.moment(last, now: now, calendar: la, in: .inside) == "12月31日 23:00" && When.brief(last, now: now, calendar: la, in: .inside) == "12月31日 23:00" && When.moment(last, now: now, calendar: la, in: .day) == "23:00"); #expect(When.till(last, last + 1800, now: now, calendar: la, in: .day) == "23:00 到 23:30" && When.till(last, last + 3600, now: now, calendar: la, in: .day) == "23:00 到 24:00" && When.till(last - 86_400, last, now: now, calendar: la, in: .inside) == "12月30日 23:00 到 12月31日 23:00")
        #expect(When.year(now, calendar: la) == "2026年")
    }
    @Test func 时长怎么说() {
        func long(_ minutes: Double) -> String { When.long(minutes * 60).text }
        #expect(long(0) == "0 分钟" && long(29) == "29 分钟" && long(59.6) == "1 小时" && long(60) == "1 小时" && long(85) == "1 小时 25 分" && long(47 * 60) == "47 小时" && long(50 * 60) == "2 天 2 小时" && long(72 * 60) == "3 天")
        #expect(long(1 / 60) == "<1 分钟" && long(0.99) == "<1 分钟" && long(1) == "1 分钟", "有过，就不能写 0")
    }
    @Test func 从几点到几点_同一天的日子只写一次() {
        let now = at(12, 22, 15, 26); func say(_ a: Date, _ b: Date) -> String { When.till(a, b, now: now, calendar: la) }
        #expect(say(at(12, 22, 8), at(12, 22, 12)) == "今天 8:00 到 12:00" && say(at(12, 21, 20), at(12, 22, 4)) == "昨天 20:00 到今天 4:00" && say(at(12, 21, 20), at(12, 22)) == "昨天 20:00 到 24:00"); #expect(say(at(12, 22, 12), now + 60) == "今天 12:00 至今" && say(at(12, 19, 20), at(12, 21)) == "12月19日 20:00 到12月20日 24:00".replacing("到1", with: "到 1"))
    }
    /// 右边每一行都要有数，得真的排上了读它们的那几个任务
    @Test func 看哪一类_就去读哪几样() {
        var s = Settings(); s.greeted = true        // 第一次打开点过“好了”才测延迟
        let jobs: [Kind: [Job]] = [.temperature: [.sensors], .cpu: [.use, .sensors], .gpu: [.use, .sensors], .memory: [.use, .speed], .power: [.sensors, .status], .network: [.use, .ping], .disk: [.use, .space, .sensors], .battery: [.status, .sensors]]
        for k in Kind.allCases { for j in jobs[k]! { #expect(Schedule(s, needs: k.needs, always: false).every(j) != nil, "\(k) \(j)") } }
        #expect(Kind.gpu.needs.contains(.frameRate) && Kind.allCases.filter { $0.needs.contains(.frameRate) } == [.gpu], "一秒刷新几次只在这一类里写，别处不去数")
    }

    // MARK: 大图

    /// 图上写着的字，从左到右。最下面一行是横轴，别的是右边的刻度
    private func marks(_ c: HistoryChart) -> (axis: [CGRect], scale: [CGRect], last: String) {
        let all = c.subviews[0].layer!.sublayers!.compactMap { $0 as? TextLine }.sorted { $0.frame.minX < $1.frame.minX }, axis = all.filter { $0.frame.midY > 200 }
        return (axis.map { $0.frame.insetBy(dx: 2, dy: 2) }, all.filter { $0.frame.midY <= 200 }.map { $0.frame.insetBy(dx: 2, dy: 2) }, text(axis.last!))
    }
    /// 横轴上的字：不管几点、哪种语言、一根管多久，谁也不挨着谁；最后那个（现在、今天、这周）一直在
    @Test(arguments: [Language.zh, .en]) func 图下面的字不叠_也不出去(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let c = HistoryChart(ink: light), here = Calendar.current; var most = 0
        for (p, back) in [(Period.hours, 400.0), (.day, 400), (.week, 0.2), (.week, 1.4), (.week, 1.6), (.week, 3), (.week, 5.2), (.week, 6.7), (.week, 400), (.month, 8), (.month, 400), (.own, 40), (.own, 60), (.own, 400), (.all, 400), (.all, 1000), (.all, 3650)] {
            let isLong = back > 9 && p != .hours && p != .day
            for m in stride(from: 3, to: isLong ? 366 * 1440 : 1440, by: isLong ? 17 * 1440 + 97 : 131) {
                // 头一天开始记以前的几格裁掉，那天可能只剩一两根柱，日子写不下
                let now = here.startOfDay(for: Date()) + Double(m) * 60, first = now - back * 86_400, r = record(.cpu, p, first: first, now: now, calendar: here) { p == .week && $0 < first ? nil : 9 }; c.show(r); let (axis, scale, last) = marks(c)
                #expect(zip(axis, axis.dropFirst()).allSatisfy { $1.minX - $0.maxX >= 4 } && axis[0].minX >= -4 && axis.last!.maxX <= 494, "\(l) \(p) \(back) 零点过 \(m) 分：\(axis)"); #expect((last == L("现在") ? axis.last!.maxX > 480 : r.shape == .months ? r.names.last?.text == last : [L("今天"), L("本周")].contains(last)) && scale.count == 6 && scale.allSatisfy { $0.minX >= 494 && $0.maxX <= 529 }, "\(last) \(axis.last!) \(scale)"); most = max(most, axis.count)
            }
        }
        #expect(most >= 9)
        // 点进去的：哪个月、从几号起的哪一周、哪一天，记了多久的也一样
        for d in stride(from: 0, through: 400, by: 13) {
            let now = here.startOfDay(for: Date()) + Double(d * 97 % 1440) * 60 + 180, t = here.startOfDay(for: now - Double(d) * 86_400), week = min(now, t + 6 * 86_400), month = here.dateInterval(of: .month, for: t)!
            for p in [Part(.day, t, t), Part(.month, month.start, min(now, month.end - 60))] + (here.isDate(week, inSameDayAs: t) ? [] : [Part(.week, t, week)]) {
                c.show(record(.cpu, at: .part(p), first: now - 500 * 86_400, now: now, calendar: here) { _ in 9 }); let (axis, _, last) = marks(c)
                #expect(zip(axis, axis.dropFirst()).allSatisfy { $1.minX - $0.maxX >= 4 } && axis[0].minX >= -4 && axis.last!.maxX <= 494 && (p.kind != .day || last == (d == 0 ? L("现在") : "24:00")), "\(l) \(p.name(now: now)) \(last) \(axis)")
            }
        }
    }
    /// 一年多以前的那次带着年份，软件名也得写全，别只剩一个 S
    @Test(arguments: [Language.zh, .en]) func 最高的几次_带上年份也写得下是谁(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let now = at(12, 22, 15, 26), ago = { (d: Double) in now - d * 86_400 }, plan = try #require(Plan(.all, first: ago(1000), now: now, calendar: .current))
        let tops = [ago(0), ago(728), ago(230)].map { HistorySpan.Point(time: $0, value: 25.6e6, average: 9e6) }, card = PeakCard(CGRect(x: 0, y: 0, width: 272, height: 158), ink: light)
        card.show(Record(r(.netDown), .all, plan, HistorySpan(), tops: tops, now: now, calendar: .current)) { _ in "Safari" }
        #expect(words(card).filter { $0 == "Safari" }.count == 3, "\(words(card))"); #expect(words(card).contains(When.day(ago(728), now: now)) && words(card).contains(When.moment(ago(230), now: now)))
    }
    /// 图画多宽：右边给刻度的字留的，照最宽的那个
    private func room(_ c: HistoryChart) -> CGFloat { c.subviews[0].layer!.sublayers!.first { !($0 is TextLine) && $0.frame.height == 1 }!.frame.width }
    /// 停上去写的那几行
    private func tip(_ c: HistoryChart, _ x: CGFloat) -> [String] { c.point(x); return words(c.subviews[1].subviews[0]) }
    @Test func 停在曲线上写多少_没有记录的写从几点到几点() {
        let now = at(12, 22, 15, 26), c = HistoryChart(ink: light); c.who = { _ in "甲" }
        // 十点到十二点没有记录；十五点整冲到 96%
        c.show(record(.cpu, .day, first: at(12, 22, 8), now: now) { t in t >= at(12, 22, 10) && t < at(12, 22, 12) ? nil : t == at(12, 22, 15) ? 96 : 9 }); let k = room(c) / CGFloat(now.timeIntervalSince(at(12, 22, 8)))
        func x(_ hour: Int, _ minute: Int = 0) -> CGFloat { CGFloat(at(12, 22, hour, minute).timeIntervalSince(at(12, 22, 8))) * k }
        #expect(tip(c, x(11)) == ["没有记录", "今天 10:00 到 12:00"] && tip(c, x(10, 5)) == tip(c, x(11)), "停在那一段的哪儿都一样"); #expect(tip(c, x(15)) == ["96%满载", "今天 15:00，甲"] && tip(c, x(9))[0] == "9%" && !tip(c, x(9))[1].contains("甲"), "数很小时不说是谁")
        c.point(nil); #expect(c.subviews[1].subviews[0].isHidden)
        // 停在刻度上不算停在图上
        c.point(520); #expect(c.subviews[1].subviews[0].isHidden)
    }
    /// 暂停了、常驻程序没开着：线贴着底边走到现在，停上去写到现在
    @Test func 后来一直没有记录的_写到现在() {
        let now = at(12, 22, 15, 26), c = HistoryChart(ink: light); c.show(record(.power, .day, first: at(12, 22, 8), now: now) { $0 >= at(12, 22, 13) ? nil : 9 }); #expect(tip(c, 480) == ["没有记录", "今天 13:00 至今"])
        // 这六小时里一条都没有，以前有过
        c.show(record(.power, .hours, first: at(12, 1), now: now) { _ in nil }); #expect(tip(c, 200) == ["没有记录", "今天 9:26 至今"] && c.accessibilityValue() as? String == "没有记录")
    }
    @Test func 停在柱上写三行_没有记录的写从哪天到哪天() {
        let now = at(12, 22, 15, 26), c = HistoryChart(ink: light); c.who = { _ in "甲" }
        c.show(record(.cpuTemperature, .month, first: old, now: now) { t in t >= at(12, 10) && t < at(12, 13) ? nil : t == at(12, 20) ? 96 : 60 }); let slot = room(c) / CGFloat(30)
        #expect(tip(c, slot * 27.5) == ["96°很高", "12月20日 0:00，甲", "当天平均 77°，最低 48°"] && tip(c, slot * 18.5) == ["没有记录", "12月10日 到 12月12日"], "\(tip(c, slot * 27.5)) \(tip(c, slot * 18.5))")
        // 小卡不出图：最右边那根往左放
        c.point(488); let t = c.subviews[1].subviews[0]; #expect(t.frame.maxX <= 492 && t.frame.minX >= 0); c.point(2); #expect(t.frame.minX >= 0 && t.frame.maxX <= 492)
    }
    /// 一根柱窄，单看白圈对不上是哪天
    @Test func 点了哪天_底下那天的字加深() {
        let now = at(12, 22, 15, 26), c = HistoryChart(ink: light), w = record(.cpu, .week, first: old, now: now) { _ in 9 }; c.show(w)
        func bold() -> [String] { c.subviews[0].layer!.sublayers!.compactMap { $0 as? TextLine }.filter { ($0.isBold) }.map { text($0) } }
        #expect(bold().isEmpty); c.select(w.points[8]); #expect(bold() == ["12月17日"]); c.select(w.points.last!); #expect(bold() == ["今天"]); c.select(nil); #expect(bold().isEmpty)
    }
    /// 没有记录的柱也点得中：圈落在底边，说是哪一格；键盘从它那儿接着走，还是跳过没有记录的
    @Test func 点中没有记录的一根() {
        let now = at(12, 22, 15, 26), c = HistoryChart(ink: light); var picked: HistorySpan.Point?, void: Date?; c.onPick = { [unowned c] in picked = $0; void = nil; c.select($0) }; c.onVoid = { [unowned c] in picked = nil; void = $0; c.select(nil, void: $0) }
        c.show(record(.cpu, .month, first: old, now: now) { t in t >= at(12, 10) && t < at(12, 13) ? nil : 9 }); let slot = room(c) / CGFloat(30); func bold() -> [String] { c.subviews[0].layer!.sublayers!.compactMap { $0 as? TextLine }.filter { ($0.isBold) }.map { text($0) } }
        c.choose(slot * 18.5); #expect(void == at(12, 11) && picked == nil && c.accessibilityValue() as? String == "没有记录，12月11日"); key(123, c); #expect(picked?.time == at(12, 9) && void == nil); c.choose(slot * 18.5); key(124, c); #expect(picked?.time == at(12, 13))
        c.choose(slot * 15.5); #expect(picked?.time == at(12, 8) && bold() == ["12月8日"])
        // 曲线上断开的那一截点不中
        c.show(record(.cpu, .day, first: at(12, 22, 8), now: now) { t in t >= at(12, 22, 10) && t < at(12, 22, 12) ? nil : 9 }); picked = nil; void = nil; c.choose(room(c) * 0.4); #expect(picked == nil && void == nil); c.choose(room(c) * 0.1); #expect(picked != nil)
    }
    @Test func 键盘挨个走_没有记录的跳过去() {
        let now = at(12, 22, 15, 26), c = HistoryChart(ink: light); var picked: HistorySpan.Point?; c.onPick = { [unowned c] in picked = $0; c.select($0) }
        c.show(record(.cpu, .month, first: old, now: now) { t in t >= at(12, 10) && t < at(12, 13) ? nil : 9 }); func day() -> Int { la.component(.day, from: picked!.time) }
        key(119, c); #expect(day() == 22); key(123, c); #expect(day() == 21); key(123, c, .shift); #expect(day() == 9 || day() == 13, "\(day())"); while day() > 13 || day() < 9 { key(123, c) }; key(119, c); for _ in 0..<9 { key(123, c) }; #expect(day() == 13); key(123, c); #expect(day() == 9); key(124, c); #expect(day() == 13)
        key(115, c); #expect(la.component(.month, from: picked!.time) == 11 && day() == 23); key(123, c); #expect(day() == 23, "到头了就停住"); #expect(c.accessibilityPerformIncrement() && day() == 24 && (c.accessibilityValue() as? String)?.contains("11月24日") == true)
    }
}
}

extension 大窗口 {
@Suite struct 右边那一栏 {
    private func groups(_ k: Kind, _ s: Snapshot = Sheet.full(), _ change: (inout FactList) -> Void = { _ in }) -> [FactGroup] { var l = FactList(now: s, day: Fixture.idle.day, machine: Sheet.mac, settings: Settings()); change(&l); return l.groups(k) }
    private func rows(_ k: Kind, _ s: Snapshot = Sheet.full(), _ change: (inout FactList) -> Void = { _ in }) -> [Fact] { groups(k, s, change).flatMap(\.rows) }
    private func row(_ name: String, in list: [FactGroup], _ group: String? = nil) -> Fact? { list.filter { group == nil || $0.name == group }.flatMap(\.rows).first { $0.name == name } }

    /// 稿子里能点出历史的 69 样，八类加起来一样都不少，也不多列一样点不出来的
    @Test func 六十九样都列着() {
        let seen = Kind.allCases.flatMap { rows($0) }.compactMap(\.metric); #expect(Set(seen) == Set(Sheet.all), "\(Set(seen).symmetricDifference(Sheet.all).map(\.rawValue))")
        // 从别处点进来看某一样，它一定在自己那一类里，不然右边没有亮着的
        for m in Sheet.all { #expect(rows(Kind(m)).contains { $0.metric == m }, "\(m.rawValue)") }
        #expect(Set(History.watched.map(\.metric)).subtracting(seen) == [.superMHz], "以后历史里多记一样，忘了列出来，就会在这里看到。超级核的频率这台没有")
    }
    /// 有哪几种核就列哪几种的频率，都点得出历史
    @Test(arguments: [([CPU.Kind.efficiency, .performance], ["性能核频率", "能效核频率"], [Metric.performanceMHz, .efficiencyMHz]), ([.efficiency, .superb], ["超级核频率", "能效核频率"], [.superMHz, .efficiencyMHz]), ([.performance, .superb], ["超级核频率", "性能核频率"], [.superMHz, .performanceMHz])])
    func 有哪几种核的频率(_ kinds: [CPU.Kind], _ names: [String], _ metrics: [Metric]) {
        var s = Sheet.full(); s.cpu.cores = kinds.map { .init(kind: $0, use: 10) }; s.cpu.superMHz = 4300; let all = rows(.cpu, s) { $0.best = [.superMHz: 4600] }.filter { $0.name.hasSuffix("频率") }; #expect(all.map(\.name) == names && all.compactMap(\.metric) == metrics)
        if let f = all.first(where: { $0.metric == .superMHz }) { let q = Reading(.superMHz, s, Sheet.mac); #expect(f.values.map(\.text) == ["4.3 GHz"] && f.note.hasSuffix("今天最高 4.6 GHz") && q.name == "超级核的频率" && q.rank == .cpu && Kind(.superMHz) == .cpu) }
    }
    /// 不记历史的也列着，停上去写明
    @Test func 不记历史的写只看现在() {
        for k in Kind.allCases { for f in rows(k) where f.metric == nil && !f.isAddress && f.act == nil { #expect(f.note.hasSuffix(L("无历史记录，仅显示当前值")), "\(k) \(f.name)") } }
        #expect(rows(.temperature).filter { $0.metric == nil }.map(\.name) == ["CPU 平均", "GPU 平均"]); #expect(rows(.cpu).contains { $0.name == "负载" && $0.values.count == 3 })
    }
    @Test func 什么都读不到也列得出_不崩() {
        for s in [Snapshot(), { var s = Sheet.full(); s.sensors = s.sensors.map { var x = $0; x.value = nil; return x }; s.fans = s.fans.map { var f = $0; f.rpm = nil; f.max = nil; return f }; s.disk.volumes[0].total = 0; s.memory = Memory(); return s }()] {
            for k in Kind.allCases { for f in rows(k, s) { #expect((f.share ?? 0) >= 0 && (f.share ?? 0) <= 1 && !f.name.isEmpty && (f.isAddress || !f.values.isEmpty), "\(k) \(f)") } }
        }
        // 关掉的模块：主读数还在，写横
        #expect(row("合计", in: groups(.cpu, Snapshot()))?.values == [Snapshot.unknown] && row("占用", in: groups(.memory, Snapshot()))?.values == [Snapshot.unknown])
    }
    /// 各画各的满格，2.5 W 的条会比 8 W 的还长
    @Test func 同一个单位用同一把尺子() {
        let best: [Metric: Double] = [.power: 91, .cpuWatts: 60, .netDown: 23e6, .disk: 1.8e9, Metric("ID0R"): 4.6]; func share(_ k: Kind, _ name: String, _ group: String? = nil) -> Double { row(name, in: groups(k) { $0.best = best }, group)!.share! }; func note(_ k: Kind, _ i: Int) -> String { groups(k) { $0.best = best }[i].note }
        #expect(note(.power, 0) == "上限 100 W" && share(.power, "整机") == Sheet.full()[.power]! / 100 && share(.network, "上传") == Sheet.full()[.netUp]! / 50e6 && share(.disk, "写") == Sheet.full()[.diskWrite]! / 2e9 && note(.network, 0) == "上限 50 MB/s" && note(.disk, 0) == "上限 2 GB/s" && groups(.power) { $0.best = best }.first { $0.name == "电流" }?.note == "上限 5 A", "\(note(.power, 0)) \(note(.network, 0)) \(note(.disk, 0))")
        // 功耗也写在 CPU、GPU、电池那几类里，条一样长
        #expect(share(.cpu, "功耗") == share(.power, "CPU") && share(.gpu, "功耗") == share(.power, "GPU") && share(.battery, "整机功耗") == share(.power, "整机")); #expect(note(.temperature, 0) == "上限 110°" && share(.temperature, "左风道") == 34.0 / 110)
        #expect(row("整机", in: groups(.power) { $0.best = best })?.note == "整机功耗。今天最高 91 W")
    }
    /// 尺子最高那一档也不够长、温度超过 110°、传感器读出负数：横条最多画满，最少画空
    @Test func 读数离谱时_横条也不出格() {
        for k in [-3.0, 900] { var s = Sheet.full(); s.sensors = s.sensors.map { var x = $0; x.value = k; return x }; s.cpu.temperature = k; s.power.system = k * 9; s.network.down = k * 1e9; s.network.jitter = k; s.disk.read = k * 1e9; s.memory.swap = k * 1e9; s.fans[0].rpm = k * 99; s.gpu.mhz = k * 99
            for kind in Kind.allCases { for f in rows(kind, s) { #expect((0...1).contains(f.share ?? 0), "\(kind) \(f)") } }; #expect(row("CPU 最高温度", in: groups(.temperature, s))?.share == (k > 0 ? 1 : 0) && row("下载", in: groups(.network, s))?.share == (k > 0 ? 1 : 0)) }
    }
    @Test func 停上去写今天最高_低了才要紧的写最低() {
        let list = Kind.allCases.flatMap { groups($0) { $0.best = [.battery: 62, .diskFree: 231e9, .cpu: 97, .fan(0): 2310] } }; func end(_ name: String) -> String { String(row(name, in: list)!.note.split(separator: "。").last!) }
        #expect(end("电量") == "今天最低 62%" && end("剩余") == "今天最低 231 GB" && end("合计") == "今天最高 97%" && end("左风扇") == "今天最高 2310 转" && !row("系统", in: list)!.note.contains("今天"), "没记到的不写"); }
    /// 两块芯片拼成的，两种核一段隔一段编号：同一种的排在一起，编号照系统的
    @Test func 每个核_快的一种在前_各排各的() {
        func names(_ s: Snapshot) -> [String] { groups(.cpu, s).last!.rows.map(\.name) }; let eight = (1...8).map { "性能核 \($0)" }, four = (1...4).map { "能效核 \($0)" }; #expect(names(Sheet.full()) == ["性能核平均", "能效核平均"] + eight + four && groups(.cpu).last!.rows.compactMap(\.metric).map(\.rawValue) == (Array(4..<12) + Array(0..<4)).map { "core.\($0)" })
        var s = Sheet.full(); s.cpu.cores = [CPU.Kind.efficiency, .performance, .superb, .efficiency, .performance].map { .init(kind: $0, use: $0 == .performance ? 90 : 10) }; let all = groups(.cpu, s).last!.rows
        #expect(all.map(\.name) == ["超级核平均", "性能核平均", "能效核平均", "超级核 1", "性能核 1", "性能核 2", "能效核 1", "能效核 2"] && all.compactMap(\.metric) == [2, 1, 4, 0, 3].map { .core($0) } && all.prefix(3).map { $0.values[0].text } == ["10%", "90%", "10%"] && all.prefix(3).map(\.level) == [.normal, .warn, .normal], "\(all.map(\.name))")
    }
    @Test func 变色照这几条线() {
        var s = Sheet.full(.busy); s.memory.pressure = .critical; s.battery?.state = .unplugged; s.battery?.percent = 12; s.disk.volumes[0].total = 995e9; s.disk.volumes[0].free = 30e9; s.disk.health?.errors = 2; s.cpu.throttled = true
        func level(_ k: Kind, _ name: String) -> Level? { row(name, in: groups(k, s))?.level }
        #expect(level(.cpu, "合计") == .hot && level(.cpu, "过热降速") == .hot && level(.temperature, "CPU 最高温度") == .hot && level(.battery, "电量") == .hot && level(.disk, "剩余") == .hot && level(.disk, "已用") == .hot && level(.disk, "错误") == .warn && level(.battery, "妙控板") == .hot && level(.battery, "妙控键盘") == .normal)
        // 分段的横条只变惹事的那一段：内存是“压缩”
        #expect(groups(.memory, s)[1].rows.map(\.level) == [.normal, .normal, .hot, .normal, .normal] && level(.memory, "占用") == .hot); #expect(Kind.allCases.allSatisfy { rows($0).allSatisfy { $0.level == .normal || $0.name == "妙控板" } }, "平时一样都不变")
    }
    @Test func 断过几次网() {
        let f = Fixture.idle, now = f.now, start = f.day.start; func say(_ all: [HistoryHelp.Outage]?) -> FactGroup? { groups(.network) { $0.outages = all }.first { $0.name == "今天断网" } }
        #expect(say(nil) == nil, "没接上就不列"); #expect(say([])?.note == "未断网" && say([])?.rows.isEmpty == true); let before = say([.init(start: start - 2 * 86_400, end: start - 2 * 86_400 + 60)]); #expect(before?.note == "未断网，上次为 " + Format.date(start - 2 * 86_400) && before?.rows.isEmpty == true)
        let some = say([.init(start: now - 130, end: nil), .init(start: now - 7200, end: now - 7155), .init(start: start - 600, end: start + 60)]); #expect(some?.note == "3 次" && some?.rows.map { $0.values[0].text } == ["已恢复", "断网 45 秒", "断网 11 分钟"] && some?.rows.map(\.level) == [.normal, .normal, .normal] && some?.rows[1].name == Format.clock(now - 7200), "\(some?.rows.map { $0.values[0].text } ?? [])")
    }
    /// 从今天算起就是今天那两行，库那边不给，这里不另列。一年多以前的写上哪一年
    @Test func 流量_从哪天算起() {
        let now = Fixture.idle.now; func names(_ since: Date?) -> [String] { groups(.network) { $0.traffic = since.map { .init(since: $0, down: 84e9, up: 5e9) } }.first { $0.name == "流量" }!.rows.map(\.name) }
        #expect(names(nil) == ["今天下载", "今天上传"] && names(now - 20 * 86_400).dropFirst(2) == ["12 月 2 日起下载", "12 月 2 日起上传"] && names(now - 400 * 86_400)[2] == When.since(now - 400 * 86_400, now: now) + "起下载" && names(now - 400 * 86_400)[2].hasPrefix("2025") && names(now - 400 * 86_400).allSatisfy { TextLine($0, Fonts.text(Size.body), light.ink).width <= 124 }, "\(names(now - 20 * 86_400)) \(names(now - 400 * 86_400))")
    }
    @Test func 地址_没接上的不列_要权限的给按钮() {
        func row(_ name: String, _ change: (inout Snapshot) -> Void = { _ in }, _ set: (inout FactList) -> Void = { _ in }) -> Fact? { var s = Sheet.full(); change(&s); return self.row(name, in: groups(.network, s, set), "地址") }
        #expect(row("网络名") == nil && row("公网 IP") == nil && row("到路由器") == nil); #expect(row("网络名", { _ in }, { $0.canAsk = true })?.act == .ask(.location) && row("到路由器", { _ in }, { $0.canAsk = true })?.act == .ask(.localNetwork)); #expect(row("网络名", { $0.network.wifi?.name = "家里" }, { $0.canAsk = true })?.act == .copy("家里") && row("网络名", { $0.network.kind = .ethernet; $0.network.wifi = nil }, { $0.canAsk = true }) == nil)
        #expect(row("本机 IP")?.act == .copy("192.0.2.10") && row("本机 IP", { $0.network.address = nil })?.note == "无法读取" && row("本机 IP", { $0.network.address = nil })?.act == nil)
        let found = Lookup.found(address: "203.0.113.58", country: "CN"), all = [Lookup.idle, .busy, .failed, found].map { l in row("公网 IP", { _ in }, { $0.canFind = true; $0.lookup = l }) }; #expect(all.map { $0?.act } == [.find, nil, .find, .copy("203.0.113.58")] && all.map { $0?.note } == ["点击查询", "正在查询…", "查询失败，点击重试", "中国大陆"] || all[3]?.note.contains("中国") == true, "\(all.map { $0?.note })")
        #expect(row("公网 IP", { $0.network.publicAddress = "203.0.113.7"; $0.network.country = "一个国家" })?.note == "一个国家", "已经查过的直接写")
    }
    /// 权限归常驻程序，给过了也只有它读得到：不能再叫人去允许，写去哪看
    @Test func 权限给过了的写去哪看() {
        func row(_ name: String, _ given: HistoryHelp.Permission...) -> Fact? { self.row(name, in: groups(.network) { $0.canAsk = true; $0.given = { given.contains($0) } }, "地址") }
        #expect(row("网络名", .location)?.note == "可在面板中查看" && row("网络名", .location)?.act == nil && row("到路由器", .location)?.act == .ask(.localNetwork)); #expect(row("到路由器", .localNetwork)?.note == "可在面板中查看" && row("到路由器", .localNetwork)?.act == nil && row("网络名", .localNetwork)?.act == .ask(.location))
    }
    /// 换个 Wi‑Fi 也会断几秒：满 10 秒才变色，和细项、图标一样
    @Test func 断网的时候_延迟写没有网络_满十秒才变色() {
        let feed = Feed(machine: Sheet.mac); var s = Sheet.full(); feed.push(s); s.network.isOnline = false; s.network.ping = nil
        for (after, l) in [(1.0, Level.normal), (9, .normal), (12, .warn)] {
            s.time = Sheet.full().time + after; feed.push(s); let all = groups(.network, feed.now) { $0.outages = [.init(start: Sheet.full().time + 1, end: nil)] }, f = row("延迟", in: all), last = all.last!
            #expect(f?.values.map(\.text) == ["无网络"] && f?.level == l && f?.share == 0 && last.note == "已断网" && last.rows.map(\.level) == [l] && last.rows[0].values[0].text == "尚未恢复，已持续 \(Int(after) - 1 > 0 ? Int(after) - 1 : 1) 秒", "\(after) 秒：\(last.note)，\(last.rows[0].values[0].text)")
        }
    }
    /// 传感器一个都不读了，细项里照样写着电池多少度
    @Test func 关了温度_电池多热还写着() {
        func heat(_ change: (inout Snapshot) -> Void) -> [Fact] { var s = Sheet.full(); s.battery?.temperature = 31; change(&s); return groups(.battery, s).first { $0.name == "温度" }?.rows ?? [] }
        #expect(heat { _ in }.map(\.name) == ["电池 1", "电池 2"]); let one = heat { $0.sensors = [] }; #expect(one.map(\.name) == ["电池"] && one[0].values.map(\.text) == ["31°"] && one[0].metric == nil && one[0].note == "无历史记录，仅显示当前值" && abs(one[0].share! - 31 / 110) < 0.001)
        #expect(heat { $0.sensors = []; $0.battery?.temperature = nil }.isEmpty && heat { $0.sensors = []; $0.battery = nil }.isEmpty)
    }
    /// 细项最上面的那句
    @Test func 电池那一组写还能用多久() {
        func say(_ state: Battery.State, _ minutes: Double?) -> String { var s = Sheet.full(); s.battery?.state = state; s.battery?.minutes = minutes; return groups(.battery, s)[0].note }
        #expect(say(.unplugged, 95) == "剩余 1 小时 35 分钟" && say(.unplugged, nil) == "使用电池" && say(.charging, 40) == "再过 40 分钟充满" && say(.charging, nil) == "正在充电" && say(.plugged, nil) == "已接电源"); var s = Sheet.full(); s.battery = nil; #expect(groups(.battery, s)[0].note == "")
    }
    @Test func 没有电池的机型() {
        var m = Sheet.mac; m.hasBattery = false; let list = groups(.power) { $0 = FactList(now: $0.now, day: $0.day, machine: m, settings: $0.settings) }
        #expect(row("电源输入", in: list, "功率") == nil && list.last?.name == "蓝牙设备", "从插座进来多少就是整机功耗，不列两遍；蓝牙设备原来在电池那一类里")
    }
    @Test func 每块盘一组_外接的才写速度() {
        var s = Sheet.full(), a = Disk.Volume(name: "剪片子的盘", path: "/Volumes/a", total: 4e12, free: 2e12, isInternal: false), h = Disk.Health(); h.lifeUsed = 94; h.temperature = 63; a.health = h; a.fileSystem = "APFS"; a.link = "Thunderbolt"; a.read = 1e9; a.write = 6e8
        s.disk.volumes += [a, .init(name: "第二个卷", path: "/Volumes/b", total: 1e12, free: 3e11)]; let all = groups(.disk, s)
        #expect(all.map(\.name) == ["读写", "空间", "健康", "剪片子的盘", "第二个卷"] && all[3].rows.map(\.name) == ["剩余", "写", "读", "健康"] && all[4].rows.map(\.name) == ["剩余"] && all[3].isLong && all[3].note == "共 4 TB，APFS，雷雳", "\(all[3].note)"); #expect(all[3].rows[3].level == .hot && all[3].rows[3].values[0].text == "已用寿命 94%，63°" && all[3].rows[0].level == .normal && all[3].rows[0].share == 0.5)
        s.disk.volumes[1].free = 60e9; s.disk.volumes[2].free = 30e9; #expect(groups(.disk, s)[3...].map { $0.rows[0].level } == [.warn, .hot], "快满了的那块自己变色")
        // 外面放的是外接盘：健康那一组写它的，温度没有历史，历史里存的是自带那块的
        #expect(row("温度", in: groups(.disk, s))?.metric == Metric("TH0x")); s.disk.chosen = "/Volumes/a"; let main = groups(.disk, s); #expect(row("温度", in: main, "健康")?.metric == nil && row("温度", in: main, "健康")?.values[0].text == "63°" && main.map(\.name).suffix(2) == ["Macintosh HD", "第二个卷"])
    }
    @Test func 风扇按百分之几写() {
        var s = Sheet.full(); s.fans[0].rpm = 2675; s.fans[0].max = 5350; s.fans[1].rpm = 0; func text(_ p: Bool) -> [String] { var set = Settings(); set.fanPercent = p; return groups(.temperature, s) { $0 = FactList(now: $0.now, day: $0.day, machine: $0.machine, settings: set) }.first { $0.name == "风扇" }!.rows.map { $0.values[0].text } }
        #expect(text(false) == ["2675 转", "停转"] && text(true) == ["50%", "停转"])
        // 系统让它变快变慢，还没转到的时候说一声
        func note(_ target: Double?) -> String { s.fans[0].target = target; return row("左风扇", in: groups(.temperature, s))!.note }; let usual = note(nil); #expect(note(3400) == "正在调至 3400 转。" + usual && note(2700) == usual && note(0) == usual)
    }
    /// 编号没有名字的传感器列在最后；整机、电源输入另有一行，不重复列
    @Test func 传感器的先后() {
        var s = Sheet.full(); s.sensors.insert(Sensor(id: "Txyz", kind: .temperature, name: "Txyz", value: 40), at: 0); let t = groups(.temperature, s)
        #expect(t.map(\.name) == ["温度", "其他位置", "风扇", "每个核"] && t[1].rows.map(\.name) == ["左风道", "右风道", "无线网卡", "硬盘", "电池 1", "电池 2", "GPU 散热片", "Txyz"] && t[3].rows.map(\.name).prefix(2) == ["性能核 1", "性能核 2"] && t[3].rows.last?.name == "GPU 2", "\(t[1].rows.map(\.name)) \(t[3].rows.map(\.name))")
        #expect(groups(.power, s)[0].rows.map(\.name) == ["整机", "CPU", "GPU", "电源输入", "电池", "左雷雳口", "右雷雳口"])
    }
}
}

extension 大窗口 {
@Suite final class 历史页 {
    let file = FileManager.default.temporaryDirectory.appending(path: "fastpeek-window-\(UUID().uuidString)"), feed = Feed(machine: Sheet.mac)
    let now = Calendar.current.date(bySettingHour: 15, minute: 40, second: 0, of: Date())!
    /// 上一次造的那个库
    var book: History!, help = HistoryHelp()
    init() { try! FileManager.default.createDirectory(at: file, withIntermediateDirectories: true) }
    deinit { History.back.sync {}; try? FileManager.default.removeItem(at: file) }

    /// 头一次打开看 look 那一样。minutes 分钟的记录，temperature 给每一分钟的温度，nil 是那一分钟没有记录。with 是再改些什么
    func pane(_ minutes: Int, look: Metric = .cpuTemperature, settings: Settings = Settings(), _ temperature: (Int) -> Double? = { _ in 45 }, with: (inout Snapshot, Int) -> Void = { _, _ in }) -> HistoryPane {
        // 别的测试留下的不要。不能放在 init 里：几条测试的 init 会先一起跑完
        clean(look)
        let h = History(path: file.appending(path: UUID().uuidString).path, readOnly: false), base = Sheet.full()
        func snap(_ m: Int) -> Snapshot { var s = base; s.time = now - Double(m) * 60; s.cpu.temperature = temperature(m); s.cpu.user = 15; s.cpu.system = 5; with(&s, m); return s }
        for m in (0..<minutes).reversed() where temperature(m) != nil {
            var a = Proc(id: 1, name: "甲"), b = Proc(id: 2, name: "乙"); a.watts = temperature(m)!; b.watts = 3; a.cpu = 61; b.cpu = 0.5; b.net = 3e6; var p = Procs(); p.time = now - Double(m) * 60; p.all = [b, a]; h.add(snap(m)); h.add(p)
        }
        h.flush(); let s = snap(0); feed.load(s, trail: Trail(), procs: Procs(), day: h.today(now: s.time)); book = h; return again(settings)
    }
    func clean(_ look: Metric = .cpuTemperature) { HistoryPane.forget(); HistoryPane.kept.kind = Kind(look); HistoryPane.kept.metric = look; HistoryPane.isSeeking = false }
    /// 照同一个库再搭一遍，和换深浅色、换语言时一样
    func again(_ settings: Settings = Settings()) -> HistoryPane { let p = HistoryPane(feed: feed, ink: light, store: SettingsStore(inMemory: settings), history: book, help: help); p.refresh(feed); return p }
    func chart(_ p: NSView) -> HistoryChart { all(p).compactMap { $0 as? HistoryChart }[0] }
    func side(_ p: NSView) -> HistorySide { all(p).compactMap { $0 as? HistorySide }[0] }
    func said(_ v: NSView) -> String { v.accessibilityValue() as? String ?? "" }
    /// 正画着哪一样
    func title(_ p: NSView) -> String { (chart(p).accessibilityLabel() ?? "").components(separatedBy: "，")[0] }
    /// 看得见的、点不了的一句句话：大数那几行、谁在占
    func texts(_ p: NSView) -> [String] { all(p).filter { $0.isAccessibilityElement() && !$0.isHiddenOrHasHiddenAncestor && $0.accessibilityRole() == .staticText }.map(said) }
    func big(_ p: NSView) -> String { texts(p).first { $0.contains("平均 ") } ?? "" }
    /// 右边那一栏里叫这个名字的一行
    func row(_ name: String, in p: NSView) -> NSView? { all(side(p)).first { ($0.accessibilityLabel() ?? said($0)).hasPrefix(name + "，") } }
    func tiles(_ p: NSView) -> [NSView] { all(p).filter { $0.frame.height == 96 && $0.accessibilityRole() == .radioButton } }

    // MARK: 一共记了多少

    @Test func 一条都没有_整页说一声_记上两分钟就有了() {
        let p = pane(0); #expect(words(p).contains("没有记录") && words(p).contains { $0.contains("每分钟记录一次") } && tiles(p).allSatisfy(\.isHidden) && chart(p).isHiddenOrHasHiddenAncestor && side(p).isHidden)
        for m in 1...3 { var s = feed.now; s.time = now + Double(m) * 60; s.cpu.temperature = 45; book.add(s); feed.push(s) }; book.flush(); p.refresh(feed)
        #expect(!words(p).contains("没有记录") && !tiles(p).contains(where: \.isHidden) && said(chart(p)).hasPrefix("45°") && words(p).contains { $0.contains("记录始于 ") })
    }
    /// 六小时、一天、一周、一月、全部、自定义，刚装好、几个小时、断断续续两天：八类都画得出，说的都对得上
    @Test func 六段时间八类都画得出() {
        for n in [2, 300, 2990] {
            let p = pane(n) { n > 2000 && (900..<1500).contains($0) ? nil : 45 }; #expect(tiles(p).count == 8)
            #expect(find("1 小时", .radioButton, in: p) == nil && find("1 年", .radioButton, in: p) == nil, "一小时、一年拿掉了"); for period in Period.allCases { press(period.name, .radioButton, in: p); #expect(value(period.name, .radioButton, in: p) == 1); for k in Kind.allCases {
                press(k.name, .radioButton, in: p); #expect(HistoryPane.kept.metric == k.main && title(p) == Reading(k.main, feed.now, feed.machine).name && !said(chart(p)).contains("没有记录") && value(k.name, .radioButton, in: p) == 1 && big(p).contains("平均 "), "\(n) \(period) \(k)")
                for x in stride(from: 0, to: 528, by: 44) { chart(p).point(CGFloat(x)) }
            } }
        }
    }
    /// 没记满一天半，按哪一段都是同一条曲线，说从哪开始记的
    @Test func 才记了几个小时_哪一段都画曲线() {
        let p = pane(300); for period in Period.allCases { press(period.name, .radioButton, in: p); #expect(words(p).contains("记录始于 今天 10:41"), "\(period)") }; let r = pane(400); #expect(words(r).contains("记录始于 今天 9:01")); press(Period.hours.name, .radioButton, in: r); #expect(!words(r).contains { $0.contains("记录始于") })
        let q = pane(2990); press(Period.month.name, .radioButton, in: q); #expect(words(q).contains { $0.hasPrefix("每 2 小时一柱，取最高值。") && $0.contains("记录始于 ") }, "\(words(q))"); press("电池", .radioButton, in: q); #expect(words(q).contains { $0.hasPrefix("每 2 小时一柱，取最低值。") })
    }
    @Test func 没有电池的机型不列电池() {
        feed.machine.hasBattery = false; let p = pane(30); #expect(tiles(p).count == 7 && tiles(p).last!.frame.maxX == 900 && find("电池", .radioButton, in: p) == nil)
        // 从别处点进来看电池的，落到功耗
        HistoryPane.look(.battery); #expect(title(again()) == "功耗")
    }
    @Test func 清空以后_当场就是空的_接着记又有() {
        let p = pane(300) { $0 == 100 ? 99 : 45 }; key(123, chart(p)); #expect(texts(p).contains { $0.hasPrefix("甲") }); book.clear(); p.refresh(feed); #expect(words(p).contains("没有记录") && !texts(p).contains { $0.hasPrefix("甲") })
        for m in 1...2 { var s = feed.now; s.time = now + Double(m) * 60; feed.push(s); book.add(s) }; book.flush(); p.refresh(feed); #expect(said(chart(p)).hasPrefix("45°"))
    }

    /// 一直保留
    static let forever: Settings = { var s = Settings(); s.keep = KeepSpan(0); return s }()
    /// 每天记一笔，一共 days 天。留多久不限，不然一写就清掉了
    func long(_ days: Int, _ settings: Settings = 历史页.forever) -> HistoryPane { library((0..<days).reversed().map { (now - Double($0) * 86_400, $0 == 500 ? 99 : 45) }, settings) }
    /// 照给的时刻和温度造一个库，从早到晚。with 是再改些什么
    func library(_ list: [(time: Date, temperature: Double)], _ settings: Settings = 历史页.forever, with: (inout Snapshot) -> Void = { _ in }) -> HistoryPane {
        clean(); let h = History(path: file.appending(path: UUID().uuidString).path, readOnly: false); h.days = [:]
        for x in list { var s = Sheet.full(); s.time = x.time; s.cpu.temperature = x.temperature; with(&s); h.add(s); var a = Proc(id: 1, name: "甲"); a.watts = 9; var p = Procs(); p.time = s.time; p.all = [a]; h.add(p) }
        h.flush(); var s = Sheet.full(); s.time = now; s.cpu.temperature = 45; feed.load(s, trail: Trail(), procs: Procs(), day: h.today(now: now)); book = h; return again(settings)
    }
    @Test func 记得比一年长_全部是一月一柱() {
        let p = long(800); press(Period.all.name, .radioButton, in: p); #expect(HistoryPane.kept.period == .all && value(Period.all.name, .radioButton, in: p) == 1 && words(p).contains { $0.hasPrefix("每月一柱，取最高值。") && $0.contains("记录始于 ") && $0.contains("年") && !$0.contains(":") }, "去年和更早的只写到哪天：\(words(p))")
        #expect(said(chart(p)).hasPrefix("99°，") && said(chart(p)).contains("年") && big(p).contains("，历史最高，") && texts(p).contains("甲，9 W")); for x in stride(from: 0, to: 528, by: 11) { chart(p).point(CGFloat(x)) }; for k in Kind.allCases { press(k.name, .radioButton, in: p); #expect(!said(chart(p)).contains("没有记录"), "\(k)") }
        // 正看着“全部”，删了：还是“全部”，照剩下的画
        book.clear(Set(Keep.inHistory).subtracting([.apps])); for m in (0..<3).reversed() { var s = feed.now; s.time = now - Double(m) * 60; book.add(s) }; book.flush(); p.refresh(feed); #expect(HistoryPane.kept.period == .all && value(Period.all.name, .radioButton, in: p) == 1 && !words(p).contains { $0.contains("一柱") })
        // 留一年的：过了期还没清掉的不算，一周一柱
        let q = long(368, Settings()); press(Period.all.name, .radioButton, in: q); #expect(words(q).contains { $0.hasPrefix("每周一柱，取最高值。") }, "\(words(q))")
    }

    // MARK: 只删了一类

    @Test func 只删温度_只有温度那几处写没有记录() throws {
        let p = pane(300) { $0 == 100 ? 99 : 45 }; key(123, chart(p)); book.clear([.temperature]); p.refresh(feed)
        #expect(words(p).contains("已删除，从现在重新记录，一两分钟后显示曲线") && words(p).contains("有记录后显示") && chart(p).isHiddenOrHasHiddenAncestor && HistoryPane.kept.pin == nil && !words(p).contains("每分钟记录一次，一两分钟后显示曲线"), "\(words(p))"); #expect(texts(p).contains { $0.hasPrefix("甲") }, "谁最费电照旧")
        #expect(tiles(p).allSatisfy { !$0.isHidden } && tiles(p)[0].accessibilityHelp() == "没有记录" && tiles(p)[1].accessibilityHelp() == "最高 20%" && !side(p).isHidden && row("左风道", in: p) != nil)
        // 温度归它管的，别的类里也列着；别的都照旧
        for (name, inside) in [("GPU", "温度"), ("电池", "电池 1"), ("磁盘", "温度")] { press(name, .radioButton, in: p); #expect(!chart(p).isHiddenOrHasHiddenAncestor && said(chart(p)) != "没有记录", "\(name)"); _ = try #require(row(inside, in: p)).accessibilityPerformPress(); #expect(chart(p).isHiddenOrHasHiddenAncestor && words(p).contains("有记录后显示") && row(inside, in: p)?.isAccessibilitySelected() == true, "\(name)") }
        press("CPU", .radioButton, in: p); #expect(said(chart(p)).hasPrefix("20%") && !words(p).contains("有记录后显示"))
        // 接着记，几分钟就回来，只画这几分钟；别的还是从头画起
        for m in 1...5 { var s = feed.now; s.time = now + Double(m) * 60; s.cpu.temperature = 50; book.add(s) }; book.flush(); var s = feed.now; s.time = now + 300; feed.push(s); p.refresh(feed); #expect(words(p).contains("记录始于 今天 10:41")); press("温度", .radioButton, in: p); #expect(said(chart(p)).hasPrefix("50°") && words(p).contains("记录始于 今天 15:41") && !words(p).contains("有记录后显示"), "\(words(p))")
    }
    /// 右边那一栏里归别类管的：照它自己那一类从哪天记起来画，不照上面选中的那张
    @Test func 两类记得不一样久_各画各的() throws {
        let p = pane(300); book.clear([.temperature]); for m in (0..<20).reversed() { var s = feed.now; s.time = now - Double(m) * 60; book.add(s) }; book.flush(); p.refresh(feed); press("GPU", .radioButton, in: p); #expect(words(p).contains("记录始于 今天 10:41"))
        _ = try #require(row("温度", in: p)).accessibilityPerformPress(); #expect(title(p) == "GPU 温度" && words(p).contains("记录始于 今天 15:21") && said(chart(p)).hasPrefix("\(Int(Sheet.full().gpu.temperature!.rounded()))°")); for x in stride(from: 0, to: 528, by: 22) { chart(p).point(CGFloat(x)); #expect(!words(chart(p)).contains("没有记录")) }
        press("温度", .radioButton, in: p); _ = try #require(row("左风扇", in: p)).accessibilityPerformPress(); #expect(words(p).contains("记录始于 今天 15:21"))
    }
    /// 模块一直关着的没记过，也不会重新记出来，不能说删掉了
    @Test func 模块关着又没有记录的_说关着() {
        _ = pane(300); book.clear([.gpu]); var s = Settings(); s.off = [.gpu]; let p = again(s); press("GPU", .radioButton, in: p); #expect(words(p).count { $0 == "“GPU”已停用" } == 2 && !words(p).contains { $0.contains("删掉了") }, "\(words(p))")
    }
    @Test func 排名删掉了的说一声_刚装好没有名单的不说() {
        let gone = "当时的排名已删除", p = pane(300) { $0 == 100 ? 99 : 45 }; #expect(!words(p).contains(gone)); book.clear([.apps]); p.refresh(feed); #expect(words(p).contains(gone) && !words(p).contains("无占用记录") && said(chart(p)).hasPrefix("99°"))
        // 重新记出来以后：后面的有名单，前面的还是说删掉了
        for m in 0...1 { var s = feed.now; s.time = now + Double(m) * 60; book.add(s); var a = Proc(id: 1, name: "丙"); a.watts = 9; var l = Procs(); l.time = s.time; l.all = [a]; book.add(l) }; book.flush(); var s = feed.now; s.time = now + 60; feed.push(s); p.refresh(feed); #expect(words(p).contains(gone)); key(119, chart(p)); #expect(texts(p).contains("丙，9 W") && !words(p).contains(gone), "\(texts(p))")
        // 刚装好：排名比曲线晚一会儿
        let q = pane(0); for m in 1...3 { var s = feed.now; s.time = now + Double(m) * 60; s.cpu.temperature = 60 - Double(m) * 5; book.add(s); feed.push(s) }; book.flush(); q.refresh(feed); #expect(!words(q).contains(gone) && words(q).contains("无占用记录"))
    }

    // MARK: 看哪一刻

    @Test func 先看最高的那一刻_列出是谁_点别的几次跟着换() throws {
        let p = pane(300) { $0 == 100 ? 99 : $0 == 250 ? 80 : 45 }, t = When.moment(now - 6000, now: now); #expect(said(chart(p)) == "99°，" + t && texts(p).contains("甲，99 W") && big(p).hasPrefix("99°，\(t)，近 24 小时最高，平均 45°"))
        let first = try #require(find("99°，\(t)，甲", in: p)), other = try #require(find("80°，\(When.moment(now - 15_000, now: now))，甲", in: p)); #expect(first.isAccessibilitySelected() && !other.isAccessibilitySelected())
        _ = other.accessibilityPerformPress(); #expect(said(chart(p)).hasPrefix("80°") && other.isAccessibilitySelected() && !first.isAccessibilitySelected() && texts(p).contains("甲，80 W") && big(p).contains("，所选时刻，"))
        // 才记了一会儿，凑不出三次
        let q = pane(20); #expect(words(q).contains("最热的一次") && words(q).contains("记录时间较长后显示三次") && !words(p).contains("记录时间较长后显示三次"))
    }
    /// 热过一下也是热过，不能写一共 0 分钟；读屏软件念“不到”，不念小于号
    @Test func 过线不到一分钟的说清楚() {
        let p = pane(300) { $0 == 100 ? 99 : 45 }; #expect(words(p).contains("<1分钟") && big(p).hasSuffix("超过 95° 合计 不到 1 分钟"), "\(words(p)) \(big(p))"); #expect(big(pane(300)).hasSuffix("超过 95° 合计 无")); #expect(big(pane(30, look: .cpu)).hasSuffix("最低 20%") && big(pane(30, look: .battery)).contains("，最高 "))
    }
    /// 点的是正在记的那一分钟：后面又热了，大数、圆点跟着换成这一分钟真正的最高
    @Test func 点着正在记的那一分钟_跟着往上走() {
        let p = pane(30) { $0 == 10 ? 60 : 45 }, c = chart(p); key(119, c); #expect(said(c) == "45°，" + When.moment(now, now: now)); func add(_ after: Double, _ v: Double) { var s = feed.now; s.time = now + after; s.cpu.temperature = v; book.add(s); feed.push(s) }
        add(40, 90); add(65, 97); book.flush(); p.refresh(feed); #expect(said(c) == "90°，" + When.moment(now, now: now), "还是那一分钟，下一分钟的 97° 不算"); #expect(big(p).hasPrefix("90°"))
    }
    @Test func 左右键挨个看_跳过没有记录的() {
        // 中间睡了 100 分钟，往左一下就跨过去，两头都是真的那一刻
        let p = pane(300) { (101..<200).contains($0) ? nil : $0 == 100 ? 99 : 45 }, c = chart(p); #expect(said(c).hasPrefix("99°")); key(123, c); #expect(said(c) == "45°，" + When.moment(now - 200 * 60, now: now)); key(124, c); #expect(said(c).hasPrefix("99°"))
        key(119, c); #expect(said(c).hasSuffix(Format.clock(now))); key(115, c); #expect(said(c).hasSuffix(Format.clock(now - 299 * 60))); let before = said(c); #expect(c.accessibilityPerformDecrement() && said(c) == before)
        // 停上去说从几点到几点
        c.point(492 * 149 / 299); #expect(words(c).contains("没有记录") && words(c).contains("今天 12:21 到 14:00"), "\(words(c))")
    }
    @Test func 点中的那一刻_重搭还在_换着看就不留了() {
        let p = pane(300) { $0 == 100 ? 99 : 45 }; for _ in 0..<5 { key(123, chart(p)) }; let picked = said(chart(p)); #expect(picked.hasPrefix("45°") && said(chart(again())) == picked)
        let q = again(); press(Period.hours.name, .radioButton, in: q); #expect(said(chart(q)) != picked)
        // 六小时里点的，一天里也有这一刻，照样不留
        key(123, chart(q)); press(Period.day.name, .radioButton, in: q); #expect(said(chart(q)).hasPrefix("99°"))
        // 六小时里点的那一刻，过一会儿就走出这六小时了
        let r = pane(400); press(Period.hours.name, .radioButton, in: r); key(115, chart(r)); let first = said(chart(r)); #expect(said(chart(again())) == first)
        var s = feed.now; s.time += 300; feed.push(s); book.add(s); book.flush(); #expect(said(chart(again())) != first)
    }
    /// 右边一样样的数每秒都变，左边不用跟着重画；过了几分钟等不来新的（暂停了），也要重画，右边那头走到了现在
    @Test func 没有新的也隔几分钟画一次() {
        let p = pane(30); var s = feed.now; s.time += 61; feed.push(s); p.refresh(feed); chart(p).point(490); let was = words(chart(p)); s.time += 240; feed.push(s); p.refresh(feed); chart(p).point(490); #expect(!was.contains("没有记录") && words(chart(p)).contains("没有记录"), "\(was) \(words(chart(p)))")
    }

    // MARK: 主时区

    /// 换的是整个进程的时区，别的测试会跟着歪：平时跳过，名字里带“单独跑”的由 tests.sh 另起一趟
    @MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["FP_ALONE"] == "1")) struct 主时区_单独跑 {
        /// 装成电脑在 here，主时区选了 home，空的是跟着系统
        func move(_ here: String, _ home: City?) -> Settings { setenv("TZ", here, 1); NSTimeZone.resetSystemTimeZone(); var s = Settings(); s.homeCity = home; HomeZone.use(s); return s }
        let shanghai = City("Asia/Shanghai"), beijing = City("Asia/Shanghai", name: "北京"), la = "America/Los_Angeles"

        @Test func 两边的钟不一样_时刻后面写是哪儿的时间() throws {
            var s = move(la, shanghai); let t = 历史页(); /// 大数的时刻后面写的
            func note(_ p: NSView) -> [String] { words(p).filter { $0.contains(":") && $0.hasSuffix("时间") }.map { String($0[$0.range(of: #"\d+:\d\d"#, options: .regularExpression)!.upperBound...]) } }
            #expect(note(t.pane(30, settings: s)) == ["上海时间"]); let none = t.pane(0, settings: s); #expect(!words(none).contains { $0.contains("时间") } && words(none).contains("没有记录")); _ = t.pane(30, settings: s)
            for (here, home, say) in [(la, beijing, ["北京时间"]), (la, nil, []), (la, City("America/Tijuana"), []), ("Asia/Shanghai", beijing, []), ("Asia/Shanghai", City("Asia/Singapore"), []), (la, City("Etc/GMT-8"), ["GMT+8 时间"])] as [(String, City?, [String])] { s = move(here, home); #expect(note(t.again(s)) == say, "\(here) \(say)") }
            // 开着的时候哪边换了夏令时：凤凰城不换，夏天和洛杉矶一样，冬天快一个小时
            s = move(la, City("America/Phoenix")); let p = t.again(s); let year = Calendar.current.component(.year, from: t.now); for (after, month, say) in [(1, 7, []), (1, 12, ["凤凰城时间"]), (2, 7, [])] as [(Int, Int, [String])] { var n = t.feed.now; n.time = Calendar.current.date(from: DateComponents(year: year + after, month: month, day: 5, hour: 9))!; for m in [2.0, 1, 0] { var x = n; x.time = n.time - m * 60; t.book.add(x) }; t.book.flush(); t.feed.push(n); p.refresh(t.feed); #expect(note(p) == say, "\(month) 月") }
            // 最长的城市名也写得全，不压到右边那两个数
            for l in [Language.zh, .en] {
                try speak(l); defer { Tongue.use(.zh) }; let long = TimeZone.knownTimeZoneIdentifiers.map { City($0) }.max { WorldClock.name($0).count < WorldClock.name($1).count }!, q = t.long(800, move(long.zone.hasPrefix("Asia/") ? la : "Asia/Shanghai", long)); #expect(words(q).contains { $0.contains(WorldClock.name(long)) && !$0.hasSuffix("…") }, "\(words(q))")
            }
        }
        /// 电脑带到了洛杉矶、主时区选着上海，和电脑就在上海，写出来的一个字都不差：八类、六段、停上去的、右边那一栏
        @Test func 每一处钟点和日子都按主时区() {
            _ = move("Asia/Shanghai", nil); let t = 历史页(); t.help.traffic = { [now = t.now] in .init(since: now - 20 * 86_400 - 9 * 3600, down: 9e9, up: 1e9) }; t.help.outages = { [now = t.now] in [.init(start: now - 3 * 3600, end: now - 2 * 3600)] }
            func say(_ here: String, _ home: City?) -> [String] {
                let p = t.again(move(here, home)), c = t.chart(p); var out: [String] = []
                for period in Period.allCases { press(period.name, .radioButton, in: p); for k in [Kind.temperature, .network, .battery] {
                    press(k.name, .radioButton, in: p); out += words(p) + t.texts(p); for x in stride(from: 0, to: 528, by: 24) { c.point(CGFloat(x)); out += words(c) }; for _ in 0..<3 { key(123, c); out += [t.said(c)] + t.texts(p) }
                } }
                return out
            }
            for make in [{ t.long(800) }, { t.pane(2990) { $0 % 700 == 0 ? 99 : 45 } }] {
                _ = move("Asia/Shanghai", nil); _ = make(); let home = say("Asia/Shanghai", nil), away = say(la, shanghai).map { $0.replacing(" 上海时间", with: "").replacing("上海时间", with: "") }; #expect(home.count > 900 && away == home, "\(zip(home, away).filter { $0 != $1 }.prefix(5))"); #expect(say(la, nil) != home, "跟着系统就写洛杉矶的")
            }
        }
        /// 一天一根的柱照新的零点重分。洛杉矶那天最高的那根，到了上海多半和别的并在一天里
        @Test func 换了主时区重搭_停在原处_没有了的那根回到最高() {
            let s = move(la, nil), t = 历史页(), here = Calendar.current; t.clean(); HistoryPane.kept.period = .month
            // 往前第几天、几点，多少度。平时 45
            func at(_ back: Int, _ hour: Int) -> Date { here.date(bySettingHour: hour, minute: 10, second: 0, of: t.now - Double(back) * 86_400)! }
            let high = [at(10, 20): 60.0, at(9, 3): 70, at(9, 22): 80, at(6, 12): 65, at(3, 12): 90, at(2, 3): 88, at(15, 12): 85], h = History(path: t.file.appending(path: "h").path, readOnly: false); h.days = [:]
            for i in (0..<480).reversed() { var x = Sheet.full(); x.time = here.date(bySettingHour: here.component(.hour, from: t.now - Double(i) * 3600), minute: 10, second: 0, of: t.now - Double(i) * 3600)!; x.cpu.temperature = high[x.time] ?? 45; h.add(x) }
            h.flush(); var x = Sheet.full(); x.time = t.now; t.feed.load(x, trail: Trail(), procs: Procs(), day: h.today(now: t.now))
            let store = SettingsStore(inMemory: s), c = WindowController(feed: t.feed, store: store, history: h) { _ in nil }; func root() -> NSView { c.window.contentView! }
            func home(_ city: City?) { store.edit { $0.homeCity = city }; HomeZone.use(store.value); c.rebuild() }
            c.show(.history); #expect(t.said(t.chart(root())).hasPrefix("90°") && words(root()).contains { $0.hasPrefix("每天一柱") })
            // 60 度那根在上海和 70 度的是同一天，没有了；65 度的还是那天最高；88 度和 90 度的也并在一天，可它是最高的三次之一
            for (back, hour, v, left) in [(10, 20, 60, 90), (6, 12, 65, 65), (2, 3, 88, 88)] {
                let from = at(back, hour); t.chart(root()).onPick!(h.read([.cpuTemperature], [from, from + 60])[0].points[0]!); #expect(t.said(t.chart(root())).hasPrefix("\(v)°")); t.side(root()).top = 80
                home(shanghai); let p = root(); #expect(c.window.title == WindowPage.history.name && HistoryPane.kept.period == .month && HistoryPane.kept.metric == .cpuTemperature && value(Period.month.name, .radioButton, in: p) == 1 && t.side(p).top == 80 && words(p).contains { $0.contains("上海时间") })
                #expect(t.said(t.chart(p)) == "\(left)°，" + When.moment(left == 90 ? at(3, 12) : from, now: t.now) && (HistoryPane.kept.pin == nil) == (left == 90), "\(v)：\(t.said(t.chart(p)))"); home(nil); HistoryPane.kept.pin = nil
            }
            c.window.close()
        }
    }

    // MARK: 右边那一栏

    @Test func 点右边哪样_左边画哪样_上面还是这一类() throws {
        let p = pane(300, with: { s, m in if m == 150 { s.sensors = s.sensors.map { var x = $0; if x.id == "TH0x" { x.value = 62 }; return x } } }); #expect(try #require(row("CPU 最高温度", in: p)).isAccessibilitySelected())
        let disk = try #require(row("硬盘", in: p)); for _ in 0..<5 { key(123, chart(p)) }        // 先点着别的时刻，换一样就不留
        _ = disk.accessibilityPerformPress(); #expect(title(p) == "硬盘的温度" && said(chart(p)) == "62°，" + When.moment(now - 9000, now: now) && texts(p).allSatisfy { !$0.contains("过 95°") } && big(p).contains("最低 38°"))
        #expect(disk.isAccessibilitySelected() && row("CPU 最高温度", in: p)?.isAccessibilitySelected() == false && value("温度", .radioButton, in: p) == 1 && p.needs == [.sensors])
        _ = row("左风扇", in: p)?.accessibilityPerformPress(); #expect(title(p) == "左风扇" && said(chart(p)).hasPrefix("停转，")); press("温度", .radioButton, in: p); #expect(title(p) == "温度", "再点一下上面那张，回到这一类的主读数")
        // 不记历史的点不了
        #expect(row("CPU 平均", in: p)?.accessibilityRole() == .staticText && row("CPU 平均", in: p)?.accessibilityPerformPress() != true && title(p) == "温度")
    }
    /// 从面板、细项点进来的什么都有：传感器的编号、某一个核、某一个风扇
    @Test func 六十九样都落得到_右边亮着那一样_看得见() {
        _ = pane(90); for m in Sheet.all {
            HistoryPane.look(m); let p = again(), on = all(side(p)).filter { $0.isAccessibilitySelected() }; #expect(HistoryPane.kept.kind == Kind(m) && title(p) == Reading(m, feed.now, feed.machine).name && !said(chart(p)).contains("没有记录") && on.count == 1, "\(m.rawValue) \(title(p)) \(said(chart(p))) \(on.count)")
            if let r = on.first, let clip = r.enclosingScrollView?.contentView { #expect(clip.bounds.contains(r.frame), "\(m.rawValue) \(r.frame) \(clip.bounds)") }
        }
    }
    @Test func 换一类从头看起_重搭接着上次滚到的地方() {
        let p = pane(90); side(p).top = 300; #expect(side(p).top == 300); p.leave(); let q = again(); #expect(side(q).top == 300, "换深浅、换语言是重搭"); press("CPU", .radioButton, in: q); #expect(side(q).top == 0)
        // 同一类里点别的，不挪
        side(q).top = 200; _ = row("性能核 3", in: q)?.accessibilityPerformPress(); #expect(title(q) == "性能核 3" && side(q).top == 200)
        // 从别处点进来滚到那一样；自己再滚开，下一秒不拽回去
        HistoryPane.look(Metric("Tg0j")); let r = again(); #expect(side(r).top > 0); side(r).top = 0; var s = feed.now; s.time += 1; feed.push(s); r.refresh(feed); #expect(side(r).top == 0)
    }
    /// 每秒换一次数：行还是那几行，滚到哪、鼠标停在哪都不动
    @Test func 只换数_不重搭() throws {
        let p = pane(90), a = try #require(row("左风道", in: p)); side(p).top = 120; var s = feed.now; s.time += 1; s.sensors = s.sensors.map { var x = $0; if x.id == "TaLP" { x.value = 84 }; return x }; feed.push(s); p.refresh(feed); #expect(row("左风道", in: p) === a && a.accessibilityLabel() == "左风道，84°" && side(p).top == 120)
        // 多插一块盘，才重搭
        press("磁盘", .radioButton, in: p); let b = try #require(row("已用", in: p)); s.time += 1; s.disk.volumes.append(.init(name: "移动硬盘", path: "/Volumes/x", total: 2e12, free: 1e12, isInternal: false)); feed.push(s); p.refresh(feed); #expect(row("已用", in: p) !== b && words(side(p)).contains("移动硬盘"))
    }
    /// 100° 和 99° 之间来回跳时，度的圈不跟着晃；十次没再变长，才收回去
    @Test func 数短了一位_后面的先不挪() throws {
        let p = pane(30), r = try #require(row("CPU 最高温度", in: p)); func set(_ v: Double) -> CGFloat { var s = feed.now; s.time += 1; s.cpu.temperature = v; feed.push(s); p.refresh(feed); return r.layer!.sublayers!.compactMap { $0 as? TextLine }[1].width }
        let two = set(99), three = set(100); #expect(three > two + 4); for i in 1...9 { #expect(set(99) == three, "第 \(i) 次") }; #expect(set(99) == two && r.accessibilityLabel() == "CPU 最高温度，99°")
    }
    @Test func 窗口拉高了_多的给右边那一栏() {
        let p = pane(30); p.setFrameSize(NSSize(width: 924, height: 720)); let was = side(p).frame.height; p.setFrameSize(NSSize(width: 924, height: 900)); #expect(was == 520 && side(p).frame.height == 700)
        // 矮了就整页滚，右边那一栏不压扁
        p.setFrameSize(NSSize(width: 924, height: 600)); #expect(side(p).frame.height == 520 && p.subviews.compactMap { $0 as? NSScrollView }.first?.frame.maxY == 600)
    }
    /// 关了模块只是不再读，以前记下的还在
    @Test func 模块关了说一声_以前的照样看() {
        _ = pane(90) { $0 == 40 ? 99 : 45 }; var bare = Snapshot(); bare.time = feed.now.time; feed.push(bare); var s = Settings(); s.off = [.temperature, .cpu]; let p = again(s)
        #expect(words(p).contains("“温度”已停用") && said(chart(p)).hasPrefix("99°") && row("CPU 最高温度", in: p)?.accessibilityLabel() == "CPU 最高温度，—"); press("CPU", .radioButton, in: p); #expect(words(p).contains("“CPU”已停用") && said(chart(p)).hasPrefix("20%")); press("内存", .radioButton, in: p); #expect(words(p).contains("选择读数后显示曲线"))
    }

    // MARK: 要外面帮忙的

    @Test func 点一下查公网地址() async throws {
        var answers: [(String, String?)?] = [nil, ("203.0.113.58", nil)], asked = 0; help.findAddress = { asked += 1; await Task.yield(); return answers.removeFirst().map { (address: $0.0, country: $0.1) } }; let p = pane(30, look: .netDown)
        func say() -> String { row("公网 IP", in: p).map { $0.accessibilityLabel() ?? said($0) } ?? "" }; func wait(_ s: String) async throws { for _ in 0..<200 where say() != s { try await Task.sleep(for: .milliseconds(5)) }; #expect(say() == s) }
        #expect(say() == "公网 IP，点击查询"); _ = row("公网 IP", in: p)?.accessibilityPerformPress(); #expect(say() == "公网 IP，正在查询…"); try await wait("公网 IP，查询失败，点击重试"); _ = row("公网 IP", in: p)?.accessibilityPerformPress(); try await wait("公网 IP，203.0.113.58"); #expect(asked == 2)
        // 读数里写上了就照它的；换了网它又没有了，不能还写着旧网络的
        var s = feed.now; s.network.publicAddress = "203.0.113.58"; s.network.country = "某国"; feed.push(s); p.refresh(feed); #expect(say() == "公网 IP，203.0.113.58，某国"); s.network.publicAddress = nil; feed.push(s); p.refresh(feed); #expect(say() == "公网 IP，点击查询")
    }
    @Test func 地址点一下复制_权限点一下去要() throws {
        var copied: [String] = [], asked: [HistoryHelp.Permission] = []; help.copy = { copied.append($0) }; help.ask = { asked.append($0) }; let p = pane(30, look: .netDown), r = try #require(row("本机 IP", in: p))
        #expect(r.accessibilityHelp() == "点击复制"); _ = r.accessibilityPerformPress(); #expect(copied == ["192.0.2.10"] && words(r).contains("已复制")); press("允许 网络名", in: p); press("允许 到路由器", in: p); #expect(asked == [.location, .localNetwork])
        #expect(title(p) == "下载", "点地址不换左边")
    }

    // MARK: 放得下、放得掉

    /// 万兆网线、雷雳网桥一秒几千 MB
    @Test(arguments: [false, true]) func 网速特别大也写得下(_ bits: Bool) {
        Units.bits = bits; defer { Units.bits = false }; let p = pane(60, look: .netDown, with: { s, m in s.network.down = m == 20 ? 4.1e9 : 1.3e9 })
        let c = chart(p), right = c.subviews[0].layer!.sublayers!.compactMap { $0 as? TextLine }.map { $0.frame.insetBy(dx: 2, dy: 0).maxX }; #expect(right.max()! > 520 && right.max()! <= 528.5, "\(right)"); #expect(!words(p).contains { $0.hasSuffix("…") }, "\(words(p).filter { $0.hasSuffix("…") })")
    }
    /// 上面八张小卡、大数那一行、右边每一行的名字：哪种语言都写得全。右边英文长的名字停上去有全的，数不能截
    @Test(arguments: [Language.zh, .en]) func 八张小卡排得下_名字写得全(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let p = pane(90), t = tiles(p); #expect(t.count == 8 && t[0].frame.minX == 24 && t.last!.frame.maxX == 900 && zip(t, t.dropFirst()).allSatisfy { $1.frame.minX - $0.frame.maxX == 8 && abs($0.frame.width - $1.frame.width) <= 1 })
        for x in t { #expect(!words(x).contains { $0.contains("…") }, "\(words(x))"); let lines = x.layer!.sublayers!.compactMap { $0 as? TextLine }.map { $0.frame.insetBy(dx: 2, dy: 2) }; #expect(lines.allSatisfy { $0.maxX <= x.bounds.width - 9 && $0.minX >= 9 } && zip(lines, lines.dropFirst()).allSatisfy { !$0.intersects($1) }, "\(l) \(words(x)) \(lines)") }
        for k in Kind.allCases { press(k.name, .radioButton, in: p); let cut = words(p).filter { $0.hasSuffix("…") }; #expect(cut.isEmpty, "\(l) \(k) \(cut)") }
    }
    @Test func CPU按单个核算时_是谁占的也乘上核数() {
        var s = Settings(); #expect(texts(pane(5, look: .cpu, settings: s)).contains("甲，61%")); s.perCoreCPU = true; let p = pane(5, look: .cpu, settings: s); #expect(texts(p).contains("甲，732%"))
        // 只有软件的 CPU 要乘。整台电脑的读数还是 20%，耗电也不乘
        #expect(big(p).hasPrefix("20%")); #expect(texts(pane(5, settings: s)).contains("甲，45 W"))
    }
    /// 换一次页就建一页，漏一块就越用越大
    @Test func 页关了都放掉() {
        let left = NSHashTable<NSView>.weakObjects()
        autoreleasepool {
            let p = pane(300) { $0 == 100 ? 99 : 45 }; for t in [Period.own, .hours, .day] { press(t.name, .radioButton, in: p) }; for k in Kind.allCases { press(k.name, .radioButton, in: p) }; key(123, chart(p)); chart(p).point(200); p.refresh(feed); all(p).forEach(left.add); #expect(left.count > 40); p.leave()
        }
        #expect(left.allObjects.isEmpty, "\(Set(left.allObjects.map { "\(type(of: $0))" }))")
    }
}
}
