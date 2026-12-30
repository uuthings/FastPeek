import AppKit
import Core
import Kit

// 历史页的几样算法和说法，不碰画面，都有测试

/// 历史分成八类，页面上面一类一张小卡
enum Kind: Int, CaseIterable {
    case temperature, cpu, gpu, memory, power, network, disk, battery

    /// 主读数：小卡上写它，点了这一类先画它
    var main: Metric { self == .power ? .power : topic.metric }
    var name: String { self == .power ? L("功耗") : topic.name }
    /// 设置里关掉哪一类，这里的“现在”就没有数了。功耗没有自己的开关，整机的归电池管
    var topic: Topic {
        switch self { case .temperature: .temperature; case .cpu: .cpu; case .gpu: .gpu; case .memory: .memory; case .power, .battery: .battery; case .network: .network; case .disk: .disk }
    }
    /// 一样读数归哪一类，和留多久、删哪几样是同一种分法
    init(_ m: Metric) { let k = Keep(m); self = Self.allCases.first { $0.keep == k } ?? .temperature }
    var keep: Keep { switch self { case .temperature: .temperature; case .cpu: .cpu; case .gpu: .gpu; case .memory: .memory; case .power: .power; case .network: .network; case .disk: .disk; case .battery: .battery } }
    /// 右边那一栏每一行都要有数，得读哪几样。插没插着电是和电池一起读的，所以功耗也要 .basics；在不在线也是，只要 .ping 的话网回来了没人知道
    var needs: Set<Feed.Need> {
        switch self { case .temperature: [.sensors]; case .cpu, .power, .disk, .battery: [.basics, .sensors]; case .gpu: [.basics, .sensors, .frameRate]; case .memory: [.basics]; case .network: [.basics, .ping] }
    }
}

extension Metric {
    var isCore: Bool { rawValue.hasPrefix("core.") }
    var isFan: Bool { rawValue.hasPrefix("fan.") }
    /// 整机功耗、电源输入另外各有一个传感器编号，是同一样东西
    var plain: Metric { rawValue == "PSTR" ? .power : rawValue == "PDTR" ? .powerInput : self }
}

/// 名字后面接着写中文的，末尾是英文和数字时隔开一点：CPU 的功耗、性能核 3 的温度
func apart(_ name: String) -> String { Tongue.isChinese && name.last?.isASCII == true ? name + " " : name }

/// 夹在中文正中间的，两头是英文和数字时都隔开一点：按 GMT-8 时间
func wedged(_ name: String) -> String { (Tongue.isChinese && name.first?.isASCII == true ? " " : "") + apart(name) }

// MARK: 一样读数

/// 数是哪一种：怎么写，图顶取多高
enum Style {
    case degree, percent, loss, watts, volts, amps, turns, ghz, mhz, latency, net, io, memory, storage

    func show(_ v: Double) -> Amount {
        switch self {
        case .degree: Format.degree(v); case .percent, .loss: Format.percent(v); case .watts: Format.watts(v)
        case .volts: v == 0 ? Amount("0", "V") : Sensor.Kind.voltage.amount(v); case .amps: v == 0 ? Amount("0", "A") : Amount(String(format: "%.1f", v).replacing("-", with: "−"), "A")
        case .turns: v <= 0 ? Amount(L("停转")) : Amount(whole(v), L("转")); case .ghz: Format.ghz(v); case .mhz: Amount(whole(v), "MHz"); case .latency: Format.milliseconds(v)
        case .net: Format.net(v); case .io: Format.io(v)
        // 0 写成 0 GB；1 TB 以下的盘写整数，几块加起来看着才对得上
        case .memory: v < 1 ? Amount("0", "GB") : Format.memory(v); case .storage: v < 999.5e9 ? Amount(whole(v / 1e9), "GB") : Format.storage(v)
        }
    }
    private func whole(_ v: Double) -> String { String(Int(v.rounded())) }
    /// 刻度上写的。电流小，多写一位；停转的那条就是 0
    func mark(_ v: Double) -> String {
        switch self { case .amps: Amount(String(format: "%.2f", v).replacing(#/\.?0+$/#, with: ""), "A").text; case .turns: Amount(whole(v), L("转")).text; default: show(v).text }
    }

    /// 写出来的一个单位合多少。图顶照它取整
    var unit: Double { switch self { case .ghz: 1000; case .net: Units.bits ? 125 : 1000; case .io: 1e6; case .memory: 1_073_741_824; case .storage: 1e9; default: 1 } }
    /// 最高的也很小时，图顶至少画到几个单位。风扇一直停着的，画到两千转
    private var least: Double { switch self { case .loss: 3.8; case .amps: 0.19; case .turns: 1900; default: 1 } }
    /// 写得出的最细一格是多少
    private func grain(_ v: Double) -> Double {
        switch self {
        case .percent, .loss, .watts: v < 10 ? 0.1 : 1; case .volts: 0.1; case .amps: 0.01; case .ghz: 100; case .memory: unit / 10
        case .net: Units.bits ? (v < 125_000 ? 125 : 12_500) : v < 1e6 ? 1000 : 1e5
        case .io: v < 1e6 ? 1000 : v < 1e7 ? 1e5 : v < 1e9 ? 1e6 : 1e8
        default: unit
        }
    }
    /// 图顶：比最高的稍高一点的整数。标在一半的那个数也要写得准，写成约数的不取
    func top(_ highest: Double) -> Double {
        func isClear(_ v: Double) -> Bool { let n = v / grain(v); return abs(n - n.rounded()) < 1e-6 }
        let v = max(highest, least * unit) * 1.04; var e = pow(10, log10(v / unit).rounded(.down)) * unit
        while true {
            if let k = [1, 1.5, 2, 3, 4, 5, 6, 8, 10].first(where: { $0 * e >= v && isClear($0 * e) && isClear($0 * e / 2) }) { return self == .loss ? min(100, k * e) : k * e }
            e *= 10
        }
    }
}

/// 能看历史的一样读数。单独写的时候叫什么、是干什么用的；右边那一栏里它在自己那一组，名字写得短
struct Reading {
    let metric: Metric, name: String, note: String, style: Style
    /// 过了哪两条线变色。没有线的（网速、频率这些）不变
    let cuts: Lines?
    /// 图顶定死的：温度到 110°，占用到 100%，磁盘剩余到这块盘多大。别的照最高的那个数取整
    let fixed: Double?
    /// 问历史库“是谁占的”时按哪一项问。单个的核、传感器没有自己的名单，借相近的
    let blame: Metric

    init(_ metric: Metric, _ s: Snapshot, _ machine: Machine) {
        let m = metric.plain; self.metric = m; var cuts: Lines?, fixed: Double?, blame = m
        switch m {
        case .cpuTemperature: (name, note, style) = (L("温度"), L("CPU 中温度最高的核"), .degree)
        case .gpuTemperature: (name, note, style) = (L("GPU 温度"), L("GPU 中温度最高的位置"), .degree)
        case .cpu: (name, note, style, cuts) = ("CPU", L("占整机的比例"), .percent, .busy)
        case .cpuSystem: (name, note, style) = (L("系统占用的 CPU"), L("系统占用"), .percent)
        case .cpuWatts: (name, note, style) = (Self.name("CPU", .watts), L("估算值"), .watts)
        case .efficiencyMHz: (name, note, style) = (Self.name(L("能效核"), .ghz), L("频率越高，速度越快，耗电越多"), .ghz)
        case .performanceMHz: (name, note, style) = (Self.name(L("性能核"), .ghz), L("频率越高，速度越快，耗电越多"), .ghz)
        case .superMHz: (name, note, style) = (Self.name(L("超级核"), .ghz), L("频率越高，速度越快，耗电越多"), .ghz)
        case .gpu: (name, note, style, cuts) = ("GPU", L("占用比例"), .percent, .busy)
        case .gpuWatts: (name, note, style) = (Self.name("GPU", .watts), L("估算值"), .watts)
        case .gpuMHz: (name, note, style) = (Self.name("GPU", .mhz), L("频率越高，速度越快，耗电越多"), .mhz)
        case .ane: (name, note, style) = (L("神经引擎"), L("听写、抠图等智能功能使用"), .percent)
        case .memory: (name, note, style) = (L("内存"), L("已用比例"), .percent)
        case .swap: (name, note, style) = (L("交换区"), L("内存不足时使用硬盘，速度较慢"), .memory)
        case .memorySpeed: (name, note, style) = (L("内存的读写速度"), L("大量复制数据时较高"), .io)
        case .power: (name, note, style) = (L("功耗"), L("整机功耗"), .watts)
        case .powerInput: (name, note, style) = (L("%@的功率", L("电源输入")), L("充电器当前供电"), .watts)
        case .netDown: (name, note, style) = (L("下载"), L("下载速度"), .net)
        case .netUp: (name, note, style) = (L("上传"), L("上传速度"), .net)
        case .ping: (name, note, style) = (L("延迟"), L("网络往返时间，低于 50 为流畅"), .latency)
        case .loss: (name, note, style) = (L("丢包"), L("未返回的数据，过高时会议容易卡顿"), .loss)
        case .disk: (name, note, style) = (L("读写"), L("硬盘读写合计"), .io)
        case .diskRead: (name, note, style) = (L("读"), L("硬盘读取速度"), .io)
        case .diskWrite: (name, note, style) = (L("写"), L("硬盘写入速度"), .io)
        case .diskFree: (name, note, style, fixed) = (L("硬盘剩余空间"), L("空间不足前应及时清理"), .storage, s.disk.main?.total)
        case .battery: (name, note, style, cuts) = (L("电池"), L("剩余电量"), .percent, .juice)
        default:
            if m.isCore { (name, note, style, cuts, blame) = (Self.core(m, s, machine), L("单个核的占用比例"), .percent, .busy, .cpu) }
            else if m.isFan {
                let i = Int(m.rawValue.dropFirst(4)) ?? 0, f = s.fans.indices.contains(i) ? s.fans[i] : nil
                (name, note, style, blame) = (f?.title ?? L("风扇"), f?.min.map { L("每分钟转数，最低 %d", Int($0.rounded())) } ?? L("每分钟转数"), .turns, .power)
            }
            else {
                // 传感器的名字要从正读着的里面拿。还没读到的先写编号
                let x = s.sensors.first { $0.id == m.rawValue } ?? Sensor(id: m.rawValue, kind: .init(id: m.rawValue), name: m.rawValue, value: nil)
                style = switch x.kind { case .temperature: .degree; case .voltage: .volts; case .current: .amps; case .power: .watts }
                (name, note) = (Self.name(x.title, style, isPart: true), x.about); blame = x.name.hasPrefix("无线网卡") ? .netDown : x.name.hasPrefix("硬盘") ? .disk : .power
            }
        }
        if style == .degree { cuts = .heat }; if style == .percent { fixed = 100 }
        self.cuts = cuts; self.fixed = fixed; self.blame = blame
    }
    /// 单独写时带上是哪一种数：左风道的温度、性能核 3 的温度。isPart 是传感器读的，功耗叫功率
    private static func name(_ n: String, _ s: Style, isPart: Bool = false) -> String {
        let n = apart(n)
        switch s { case .degree: return L("%@的温度", n); case .volts: return L("%@的电压", n); case .amps: return L("%@的电流", n); case .ghz, .mhz: return L("%@的频率", n); default: return isPart ? L("%@的功率", n) : L("%@的功耗", n) }
    }
    /// 同一种的排在一起，各从 1 数起，和别处一样
    static func core(_ m: Metric, _ s: Snapshot, _ machine: Machine) -> String {
        let all = s.cpu.cores.isEmpty ? machine.layout : s.cpu.cores.map(\.kind); guard let i = Int(m.rawValue.dropFirst(5)), all.indices.contains(i) else { return m.rawValue }
        return all[i].name + " \(all[..<i].count { $0 == all[i] } + 1)"
    }

    var isLow: Bool { History.wantsLowest(metric) }
    var rank: Rank { History.watched.first { $0.metric == blame }?.rank ?? .power }
    /// 看这一样时，列谁在占它
    var question: String {
        switch rank { case .power: L("耗电最高"); case .cpu: L("CPU 占用最高"); case .gpu: L("GPU 占用最高"); case .memory: L("内存占用最高"); case .net: L("网络占用最高"); case .io: L("读写最高") }
    }
    /// “最热的三次”
    func peaks(_ n: Int) -> String {
        let kind = style == .degree ? L("最热的") : isLow ? L("最低的") : L("最高的"); return kind + (n < 2 ? L("一次") : n == 2 ? L("两次") : L("三次"))
    }
    /// 照屏幕上写着的那个数看是第几级，所以先取整。历史里不带余量
    func level(_ v: Double) -> Level { cuts?.level(v.rounded()) ?? .normal }
    /// 数旁边的那句话。没过线的不写
    func word(_ v: Double) -> String {
        let l = level(v); guard l > .normal, let cuts else { return "" }
        return cuts.isLow ? (l == .hot ? L("电量低") : L("偏低")) : style == .degree ? (l == .hot ? L("很高") : L("偏高")) : l == .hot ? L("满载") : L("占用高")
    }

    /// 图顶。温度一直不高时只画到 85°，免得上半截空着
    func top(_ highest: Double) -> Double { style == .degree ? (highest < 75 ? 85 : 110) : fixed ?? style.top(highest) }
    /// 右边标哪几条：有线的标出线来，别的标零、一半、顶
    func marks(_ top: Double) -> [(at: Double, text: String)] {
        let list = cuts.map { $0.isLow ? [0, 20, 40, 60, 80, 100] : [0, 20, 40, 60, 80, 95].filter { $0 < top } } ?? [0, top / 2, top]
        return list.map { ($0, $0 == 0 && style != .degree && fixed == nil ? "0" : style.mark($0)) }
    }
}

extension Sensor {
    /// 停上去写的一句用途
    var about: String {
        if name == id { return L("苹果未公开用途") }
        switch kind {
        case .temperature:
            for (word, say) in [("左风道", "出风口位置，可触摸到"), ("右风道", "两侧温差大时可能堵塞"), ("无线网卡", "网速莫名变慢时看它"), ("硬盘", "长时间拷大文件时看它"), ("电池", "长期偏热会加速老化")] where name.hasPrefix(word) { return L(say) } // L
            return name.contains("散热片") ? L("反映散热效果") : isOne ? L("空闲时无法读取") : purpose ?? ""
        case .voltage: return name == "电源输入" ? L("未接电源时为零") : name.hasSuffix("供电") ? L("主板供电，数值基本稳定") : ""
        case .current, .power: return name.contains("雷雳口") ? L("未连接设备时也有读数") : name.contains("屏幕") ? L("随屏幕亮度升高") : name == "电池" ? L("电池充放电功率") : name == "电源输入" ? L("充电器当前供电") : ""
        }
    }
    /// 是单个的核（“性能核 3”“GPU 1”），不是风道、硬盘这些
    var isOne: Bool { kind == .temperature && name.last?.isNumber == true && ["能效核", "性能核", "超级核", "CPU 核", "GPU"].contains(name[..<(name.lastIndex(of: " ") ?? name.startIndex)]) }
}

// MARK: 多长一段、怎么切

/// 时间范围
enum Period: Int, CaseIterable {
    case hour, day, week, month, year, all
    var name: String { switch self { case .hour: L("1 小时"); case .day: L("24 小时"); case .week: L("7 天"); case .month: L("30 天"); case .year: L("1 年"); case .all: L("全部", of: "多长一段") } }
    /// 能挑哪几段。记得比一年还多出一周，才有“全部”：默认只留一年，每天半夜过期的那一天要分几个小时才清完，不多留一周，按钮就会夜里冒出来、早上又没了
    static func list(_ first: Date?, now: Date, calendar c: Calendar = .current) -> [Period] {
        let isLong = first.map { f in c.date(byAdding: .day, value: -371, to: c.startOfDay(for: now)).map { f < $0 } ?? false } ?? false; return isLong ? allCases : allCases.filter { $0 != .all }
    }
    /// 一共几天，头一天从 0 点算；不到一天的是几分钟
    fileprivate var days: Int? { switch self { case .hour, .day: nil; case .week: 7; case .month: 30; case .year: 364; case .all: 36_500 } }
    /// “近 24 小时最高”
    func best(low: Bool) -> String {
        switch self {
        case .hour: low ? L("近 1 小时最低") : L("近 1 小时最高"); case .day: low ? L("近 24 小时最低") : L("近 24 小时最高"); case .week: low ? L("近 7 天最低") : L("近 7 天最高")
        case .month: low ? L("近 30 天最低") : L("近 30 天最高"); case .year: low ? L("近一年最低") : L("近一年最高"); case .all: low ? L("历史最低") : L("历史最高")
        }
    }
}

/// 一段时间怎么画。看真的记了多久，不看按了哪个按钮
struct Plan: Equatable {
    enum Shape: Equatable {
        /// 一条曲线：1 小时、24 小时；别的几段里，一共还没记满一天半的
        case line
        /// 几小时一根：从头一条到今天不到 8 天的，四天以内两小时一根，不然四小时
        case hours(Int)
        /// 一天一根、一周一根、一个月一根：45 天以内的，一年以内的，和再长的
        case days, weeks, months
    }
    var shape: Shape
    /// 每一格从哪开始，最后多一个结尾：现在这一分钟过完
    var edges: [Date]
    /// 这段时间没记满的，从哪一刻开始记的
    var since: Date?

    /// first 是库里最早的一条。一条都没有，或者才记了不到一分钟，是 nil
    init?(_ p: Period, first: Date?, now: Date, calendar c: Calendar = .current) {
        func minute(_ t: Date) -> Date { Date(timeIntervalSince1970: (t.timeIntervalSince1970 / 60).rounded(.down) * 60) }
        guard let first, case let end = minute(now), end.timeIntervalSince(first) >= 60 else { return nil }
        let today = c.startOfDay(for: now), start = p.days.map { c.date(byAdding: .day, value: 1 - $0, to: today)! } ?? end.addingTimeInterval(p == .hour ? -3600 : -86400), from = max(start, minute(first))
        since = first <= start.addingTimeInterval(60) ? nil : from
        guard let most = p.days, end.timeIntervalSince(from) > 36 * 3600 else {
            shape = .line; edges = History.steps(Int(end.timeIntervalSince(from) / 60) + 1, each: 1, now: now); return
        }
        let days = min(most, c.dateComponents([.day], from: c.startOfDay(for: from), to: today).day! + 1)
        func day(_ back: Int) -> Date { c.startOfDay(for: c.date(byAdding: .day, value: -back, to: today)!) }
        if days <= 8 {
            // 照每天的钟点切
            let step = days <= 4 ? 2 : 4; shape = .hours(step); var all: [Date] = []
            for d in (0..<days).reversed() { for h in stride(from: 0, to: 24, by: step) { if let t = c.time(h * 60, of: day(d)), t <= now { all.append(t) } } }
            edges = all + [end.addingTimeInterval(60)]
        } else if days <= 45 { shape = .days; edges = History.days(days, now: now, calendar: c) } else if days > 364 {
            shape = .months; var all: [Date] = [], m = c.dateInterval(of: .month, for: from)?.start ?? from
            while m <= now { all.append(m); guard let next = c.date(byAdding: .month, value: 1, to: m) else { break }; m = next }; edges = all + [end.addingTimeInterval(60)]
        } else {
            // 从今天往回，七天一组；头一组可以不满
            shape = .weeks; let n = (days + 6) / 7; edges = (0..<n).reversed().map { day(min(days, ($0 + 1) * 7) - 1) } + [end.addingTimeInterval(60)]
        }
    }

    /// 头一天开头还没开始记的几格不画。那一整天都没有的不算，那是没开机
    func skip(_ known: [Bool], calendar c: Calendar = .current) -> Int {
        guard case .hours = shape else { return 0 }
        let first = edges.dropLast().prefix { c.isDate($0, inSameDayAs: edges[0]) }.count, n = known.prefix(first).prefix { !$0 }.count
        return n == first ? 0 : n
    }
}

extension Plan.Shape {
    /// 图上面写的那句：一根是多久
    func each(low: Bool) -> String {
        switch self {
        case .line: ""
        case .hours(let n): low ? L("每 %d 小时一柱，取最低值", n) : L("每 %d 小时一柱，取最高值", n)
        case .days: low ? L("每天一柱，取最低值") : L("每天一柱，取最高值")
        case .weeks: low ? L("每周一柱，取最低值") : L("每周一柱，取最高值")
        case .months: low ? L("每月一柱，取最低值") : L("每月一柱，取最高值")
        }
    }
    /// 点了一根柱，大数旁边写的：那 4 小时里最高、那天最高
    func best(low: Bool) -> String {
        switch self {
        case .line: L("所选时刻")
        case .hours: low ? L("该时段最低") : L("该时段最高")
        case .days: low ? L("当天最低") : L("当天最高")
        case .weeks: low ? L("当周最低") : L("当周最高")
        case .months: low ? L("当月最低") : L("当月最高")
        }
    }
}

/// 一段时间里的一样读数：读出来、裁好了，等着画
struct Record {
    let reading: Reading, period: Period, shape: Plan.Shape, since: Date?, now: Date
    /// 每一格从哪开始，最后多一个结尾；每一格里最高的一刻，没有记录的是 nil
    let edges: [Date], points: [HistorySpan.Point?]
    let average: Double?, lowest: Double?, highest: Double?, hot: Double
    /// 冲得最高（电池是最低）的几次，从最高的说起
    let tops: [HistorySpan.Point]
    var calendar = Calendar.current

    init(_ r: Reading, _ period: Period, _ plan: Plan, _ s: HistorySpan, tops: [HistorySpan.Point], now: Date, calendar: Calendar = .current) {
        reading = r; self.period = period; shape = plan.shape; since = plan.since; self.now = now; self.calendar = calendar
        let n = plan.skip(s.points.map { $0 != nil }, calendar: calendar); edges = Array(plan.edges.dropFirst(n)); points = Array(s.points.dropFirst(n))
        average = s.average; lowest = s.lowest; highest = s.highest; hot = s.hot; self.tops = tops
    }

    /// 柱底下写的字：从第几根起、管几根、写什么。写不写得下由画的那边量
    struct Name: Equatable { var from: Int, span: Int, text: String }
    var names: [Name] {
        let n = points.count; func month(_ i: Int) -> Int { calendar.component(.month, from: edges[i]) }
        switch shape {
        case .line: return []
        case .hours:
            // 一天分成几根的，日子写在这几根的正中间
            var out: [Name] = []
            for i in 0..<n { if let last = out.last, calendar.isDate(edges[last.from], inSameDayAs: edges[i]) { out[out.count - 1].span += 1 } else { out.append(Name(from: i, span: 1, text: When.day(edges[i], now: now, calendar: calendar))) } }
            return out
        case .days: return (0..<n).filter { (n - 1 - $0) % 7 == 0 }.map { Name(from: $0, span: 1, text: When.day(edges[$0], now: now, calendar: calendar)) }
        case .weeks: return (1..<n).filter { $0 < n - 4 && month($0) != month($0 - 1) }.map { Name(from: $0, span: 1, text: When.month(edges[$0], calendar: calendar)) } + [Name(from: n - 1, span: 1, text: L("本周"))]
        // 哪年从哪儿起
        case .months: return (0..<n - 1).filter { month($0) == 1 }.map { Name(from: $0, span: 1, text: When.year(edges[$0], calendar: calendar)) } + [Name(from: n - 1, span: 1, text: L("本月"))]
        }
    }
    /// 没有记录的几段：挨着的几格说成一段
    var gaps: [Range<Int>] {
        var out: [Range<Int>] = []
        for i in points.indices where points[i] == nil { if out.last?.upperBound == i { out[out.count - 1] = out.last!.lowerBound..<i + 1 } else { out.append(i..<i + 1) } }
        return out
    }
    /// 几格连着是从几点到几点，或者从哪天到哪天
    func time(_ r: Range<Int>) -> String {
        let a = edges[r.lowerBound], b = edges[r.upperBound]
        if case .hours = shape { return When.till(a, b, now: now, calendar: calendar) }
        let z = min(b.addingTimeInterval(-60), now); return calendar.isDate(a, inSameDayAs: z) ? When.day(a, now: now, calendar: calendar) : When.till(When.day(a, now: now, calendar: calendar), When.day(z, now: now, calendar: calendar))
    }
    /// 停在一根柱上，下面多写的那句：4 小时平均 61°，最低 48°
    func rest(_ i: Int, lowest: Double?, highest: Double?) -> String {
        guard let p = points[i] else { return "" }; let isLast = i == points.count - 1, mean = reading.style.show(p.average).text
        let first = switch shape {
        case .line: ""
        case .hours(let n): isLast ? L("%@ 至今平均 %@", Format.clock(edges[i], calendar: calendar), mean) : L("%d 小时平均 %@", n, mean)
        case .days: isLast ? L("今天平均 %@", mean) : L("当天平均 %@", mean)
        case .weeks: L("当周平均 %@", mean)
        case .months: L("当月平均 %@", mean)
        }
        let other = reading.isLow ? highest.map { String(format: L("最高 %@", of: "句中"), reading.style.show($0).text) } : lowest.map { String(format: L("最低 %@", of: "句中"), reading.style.show($0).text) }
        return [first, other].compactMap(\.self).joined(separator: L("，"))
    }
}

private extension Calendar {
    /// 这一天零点过几分钟的那一刻。改夏令时跳过去的钟点，给后面最近的一刻；有的时区系统会给到第二天去（一次跳两小时、半小时的那种），那就当没有
    func time(_ minutes: Int, of day: Date) -> Date? {
        minutes == 0 ? day : date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day).flatMap { isDate($0, inSameDayAs: day) ? $0 : nil }
    }
}

// MARK: 曲线上的点

/// 曲线怎么收点、横轴标哪几个时刻
enum Curve {
    struct Spot: Equatable { var x: CGFloat, point: HistorySpan.Point }
    /// 几点宽取一个点
    static let bin: CGFloat = 6
    /// 空档超过这么多秒，而且画出来有这么宽，才算断；不然直接连过去，免得扎下去一根刺
    static let brief = 180.0, thin: CGFloat = 8

    /// 从左到右分成几段，两段中间没有记录。每段里几点宽取最高的一个（电池取最低），真实的最高一定留着；头尾用真的
    static func runs(_ all: [HistorySpan.Point], from: Date, scale k: CGFloat, low: Bool) -> [[Spot]] {
        var runs: [[Spot]] = []
        for p in all {
            let s = Spot(x: CGFloat(p.time.timeIntervalSince(from)) * k, point: p)
            if let last = runs.last?.last, p.time.timeIntervalSince(last.point.time) <= brief || s.x - last.x < thin { runs[runs.count - 1].append(s) } else { runs.append([s]) }
        }
        return runs.map { run in
            var out: [Spot] = [], cell = -1
            for s in run {
                let c = Int(s.x / bin)
                if c != cell { out.append(s); cell = c } else if low ? s.point.value < out[out.count - 1].point.value : s.point.value > out[out.count - 1].point.value { out[out.count - 1] = s }
            }
            if let a = run.first, out[0] != a, out[0].x - a.x > 1 { out.insert(a, at: 0) }
            if let z = run.last, out[out.count - 1] != z, z.x - out[out.count - 1].x > 1 { out.append(z) }
            return out
        }
    }

    /// 横轴上的时刻，落在整点上，隔得放得下。头一个写带日子的开始时刻，末一个写“现在”，挨着它们的不写；换了一天的带上日子。
    /// wide 量一段字有多宽
    static func ticks(from a: Date, to b: Date, width w: CGFloat, now: Date, calendar c: Calendar = .current, wide: (String) -> CGFloat) -> [(x: CGFloat, text: String)] {
        let k = w / CGFloat(max(60, b.timeIntervalSince(a))), step = [5, 10, 15, 30, 60, 120, 180, 240, 360, 720].first { CGFloat($0) * 60 * k >= 84 } ?? 1440, end = w - wide(L("现在")) - 16
        var out: [(x: CGFloat, text: String)] = [], edge = wide(When.moment(a, now: now, calendar: c)) + 16, day = c.startOfDay(for: a), was = day, last = a
        while day <= b {
            for m in stride(from: 0, to: 1440, by: step) {
                guard let t = c.time(m, of: day), t > last, t < b else { continue }; last = t
                let text = day == was ? Format.clock(t, calendar: c) : When.moment(t, now: now, calendar: c), x = CGFloat(t.timeIntervalSince(a)) * k, half = wide(text) / 2
                if x - half < edge || x + half > end { continue }; out.append((x, text)); was = day; edge = x + half + 10
            }
            day = c.date(byAdding: .day, value: 1, to: day)!
        }
        return out
    }
}

/// 收成最多 n 段，每段取最高的（电池取最低），小卡上的曲线用。从头一条有记录的画起；一直没有记录到现在的，末尾落到底
func thin(_ v: [Double?], _ n: Int, low: Bool) -> [Double?] {
    let v = Array(v.drop { $0 == nil }); guard !v.isEmpty else { return [0, 0] }; let n = min(n, v.count)
    var out = (0..<n).map { i in let part = v[(i * v.count / n)..<((i + 1) * v.count / n)].compactMap(\.self); return low ? part.min() : part.max() }
    if out.last! == nil { out[n - 1] = 0 }; return out.count == 1 ? out + out : out
}

// MARK: 时刻怎么说

enum When {
    /// 中文里日子紧着写：12月20日。系统和别处的写法中间隔开一点，图上挤，照定稿不隔
    private static func tight(_ s: String) -> String { Tongue.isChinese ? s.replacing(" ", with: "") : s }
    static func month(_ t: Date, calendar c: Calendar = .current) -> String { tight(Format.date(t, "MMM", calendar: c)) }
    static func year(_ t: Date, calendar c: Calendar = .current) -> String { tight(Format.date(t, "y", calendar: c)) }
    /// 今天、昨天、12月20日。一年多以前的带上是哪年
    static func day(_ t: Date, now: Date, calendar c: Calendar = .current) -> String {
        c.isDate(t, inSameDayAs: now) ? L("今天") : c.date(byAdding: .day, value: -1, to: now).map { c.isDate(t, inSameDayAs: $0) } == true ? L("昨天") : tight(Format.date(t, now.timeIntervalSince(t) > 366 * 86_400 ? "yMMMd" : "MMMd", calendar: c))
    }
    /// 从哪天算起的流量。一年多以前的写到哪年哪月：右边那一栏名字只有 124 宽，再写上几号就截掉了
    static func since(_ t: Date, now: Date) -> String { now.timeIntervalSince(t) > 366 * 86_400 ? Format.date(t, "yMMM") : Format.date(t) }
    /// 今天 15:26
    static func moment(_ t: Date, now: Date, calendar c: Calendar = .current) -> String { day(t, now: now, calendar: c) + " " + Format.clock(t, calendar: c) }
    /// 地方窄的用这个：一年多以前的只写到哪天，不写几点。带上年份再写几点，后面的软件名就只剩一个字母了
    static func brief(_ t: Date, now: Date, calendar c: Calendar = .current) -> String { now.timeIntervalSince(t) > 366 * 86_400 ? day(t, now: now, calendar: c) : moment(t, now: now, calendar: c) }
    /// 从哪到哪：今天 8:00 到 12:00，昨天 20:00 到今天 4:00，今天 16:00 至今。同一天的日子只写一次，正好到半夜写 24:00
    static func till(_ a: Date, _ b: Date, now: Date, calendar c: Calendar = .current) -> String {
        if b > now { return till(moment(a, now: now, calendar: c), L("现在")) }
        let isMidnight = c.startOfDay(for: b) == b, z = isMidnight ? b.addingTimeInterval(-60) : b, clock = isMidnight ? "24:00" : Format.clock(b, calendar: c)
        return till(moment(a, now: now, calendar: c), c.isDate(a, inSameDayAs: z) ? clock : day(z, now: now, calendar: c) + " " + clock)
    }
    static func till(_ a: String, _ b: String) -> String { b == L("现在") ? L("%@ 至今", a) : b == L("今天") ? L("%@ 至今天", a) : L("%@ 到%@", a, Tongue.isChinese && b.first?.isNumber == true ? " " + b : b) }
    /// 一共多久，拆成数和单位：1 小时 25 分、29 分钟。不到一分钟的写 <1 分钟，写成 0 就像没有过
    static func long(_ seconds: Double) -> [Amount] {
        if seconds > 0, seconds < 60 { return [Amount("<1", L("分钟"))] }
        let m = Int((seconds / 60).rounded()); if m < 60 { return [Amount(String(m), L("分钟"))] }
        if m >= 2880 { let h = Int((Double(m) / 60).rounded()); return [Amount(String(h / 24), L("天"))] + (h % 24 > 0 ? [Amount(String(h % 24), L("小时"))] : []) }
        return [Amount(String(m / 60), L("小时"))] + (m % 60 > 0 ? [Amount(String(m % 60), L("分"))] : [])
    }
}

extension [Amount] {
    /// 几截连着写：数用 DIN，单位小一号、浅一档；写成字的（停转、读不到）用系统字体，12 号、中等粗细，和别处一样。gap 是两截之间隔多远，digits 是每个数至少留几位宽
    func runs(_ size: CGFloat, _ color: CGColor, _ ink: Ink, gap: CGFloat = 4, digits: [CGFloat] = []) -> [TextLine.Run] {
        enumerated().flatMap { i, a -> [TextLine.Run] in
            let before = i > 0 ? gap : 0; if a.isWord || a == Snapshot.unknown { return [.init(a.number, Fonts.text(Size.note, .medium), color, gap: before)] }
            return a.runs(size, color, unit: ink.ink2, unitSize: size > 20 ? Size.head : size == 20 ? Size.body : Size.note, gap: size > 20 ? 4 : 2, digits: digits.indices.contains(i) ? digits[i] : 0, before: before)
        }
    }
    var text: String { map(\.text).joined(separator: " ") }
}
