import AppKit
import Core
import Kit

// 历史页的几样算法和说法，不碰画面，都有测试。看多长一段、怎么切，见 HistoryPlan.swift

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

// MARK: 读出来的一段

/// 八张小卡写哪个数。只管小卡，大图和最高的几次不跟着换
enum Stat: Int, CaseIterable {
    case high, average, low
    var name: String { switch self { case .high: L("最高"); case .average: L("平均"); case .low: L("最低") } }
    /// 切换里、小卡上写的。英文的“平均”长，写短的
    var short: String { self == .average ? L("平均", of: "窄处") : name }
    /// 一格里的哪个数。电池存的头一个数是最低的
    func of(_ p: HistorySpan.Point, low isLow: Bool) -> Double { switch self { case .average: p.average; case .high: isLow ? p.other : p.value; case .low: isLow ? p.value : p.other } }
    func of(_ s: HistorySpan) -> Double? { switch self { case .high: s.highest; case .average: s.average; case .low: s.lowest } }
}

/// 一段时间里的一样读数：读出来、裁好了，等着画
struct Record {
    let reading: Reading, reach: Reach, shape: Plan.Shape, since: Date?, now: Date
    /// 看一天的，横轴从 0 点画到 24 点，今天的画到现在
    let axis: DateInterval?
    /// 每一格从哪开始，最后多一个结尾；每一格里最高的一刻，没有记录的是 nil
    let edges: [Date], points: [HistorySpan.Point?]
    let average: Double?, lowest: Double?, highest: Double?, hot: Double
    /// 冲得最高（电池是最低）的几次，从最高的说起
    let tops: [HistorySpan.Point]
    /// 这一样从哪一刻开始有记录
    let born: Date?
    let calendar: Calendar

    init(_ r: Reading, _ reach: Reach, _ plan: Plan, _ s: HistorySpan, tops: [HistorySpan.Point], born: Date? = nil, now: Date, calendar: Calendar = .current) {
        reading = r; self.reach = reach; shape = plan.shape; since = plan.since; axis = plan.axis; self.born = born; self.now = now; self.calendar = calendar
        let n = plan.skip(s.points.map { $0 != nil }, calendar: calendar); edges = Array(plan.edges.dropFirst(n)); points = Array(s.points.dropFirst(n))
        average = s.average; lowest = s.lowest; highest = s.highest; hot = s.hot; self.tops = tops
    }

    // MARK: 哪一格

    /// 这一刻在第几格。落在外面的是 nil
    func cell(_ t: Date) -> Int? { guard let a = edges.first, let z = edges.last, t >= a, t < z else { return nil }; return edges.dropLast().lastIndex { $0 <= t } }
    /// 从第几根柱点进去看哪一段。曲线点不进去
    func aim(_ i: Int) -> Part? { shape.isLine ? nil : Part.aim(shape, edges[i], edges[i + 1], first: born, now: now, calendar: calendar) }

    // MARK: 说法

    /// 点进去看的那一段，标题里有年份，图上和单子里不再写；看的是一天，只写几点
    private var place: When.Place { if case .part(let p) = reach { p.kind == .day ? .day : .inside } else { .outside } }
    func day(_ t: Date) -> String { When.day(t, now: now, calendar: calendar, year: place == .outside) }
    func moment(_ t: Date) -> String { When.moment(t, now: now, calendar: calendar, in: place) }
    func brief(_ t: Date) -> String { When.brief(t, now: now, calendar: calendar, in: place) }
    func till(_ a: Date, _ b: Date) -> String { When.till(a, b, now: now, calendar: calendar, in: place) }

    /// 柱底下写的字：从第几根起、管几根、写什么。写不写得下由画的那边量
    struct Name: Equatable { var from: Int, span: Int, text: String }
    /// 柱少的时候写密一点：十来根的隔一根写一个。再多的，一天一根的一周写一个，一周一根的写月份；
    /// 一月一根的写月份，比一年多出不少的只在一月写是哪年，五年以上的挤，省掉“年”字
    var names: [Name] {
        let n = points.count; func month(_ i: Int) -> Int { calendar.component(.month, from: edges[i]) }
        func pick(_ keep: (Int) -> Bool, _ text: (Int) -> String) -> [Name] { (0..<n).filter(keep).map { Name(from: $0, span: 1, text: text($0)) } }
        switch shape {
        case .line, .hourly: return []
        case .hours:
            // 一天分成几根的，日子写在这几根的正中间
            var out: [Name] = []
            for i in 0..<n { if let last = out.last, calendar.isDate(edges[last.from], inSameDayAs: edges[i]) { out[out.count - 1].span += 1 } else { out.append(Name(from: i, span: 1, text: day(edges[i]))) } }
            return out
        // 点进去看的那个月从头一天数起
        case .days: return pick({ n <= 16 ? (n - 1 - $0) % 2 == 0 : place == .outside ? (n - 1 - $0) % 7 == 0 : $0 % 7 == 0 }) { day(edges[$0]) }
        case .weeks:
            let near = pick({ n <= 14 ? (n - 1 - $0) % 2 == 0 && $0 < n - 1 : $0 > 0 && $0 < n - 4 && month($0) != month($0 - 1) }) { n <= 14 ? day(edges[$0]) : When.month(edges[$0], calendar: calendar) }
            return near + [Name(from: n - 1, span: 1, text: L("本周"))]
        case .months:
            if n <= 14 { return pick({ _ in true }) { $0 == n - 1 ? L("本月") : When.month(edges[$0], calendar: calendar) } }
            return pick({ month($0) == 1 }) { When.year(edges[$0], short: n > 60, calendar: calendar) }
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
        let a = edges[r.lowerBound], b = edges[r.upperBound]; if case .hours = shape { return till(a, b) }
        let z = min(b.addingTimeInterval(-60), now); return calendar.isDate(a, inSameDayAs: z) ? day(a) : When.till(day(a), day(z))
    }
    /// 停在一根柱上，下面多写的那句：4 小时平均 61°，最低 48°
    func rest(_ i: Int) -> String {
        guard let p = points[i] else { return "" }; let a = edges[i], b = edges[i + 1], isOpen = b > now, mean = reading.style.show(p.average).text, other = reading.style.show(p.other).text
        let first = switch shape {
        case .line, .hourly: ""
        case .hours(let n):
            isOpen ? L("%@ 至今平均 %@", Format.clock(a, calendar: calendar), mean)
                // 头一格从中间开始的
                : b.timeIntervalSince(a) < Double(n) * 3600 ? L("%@ 至 %@平均 %@", Format.clock(a, calendar: calendar), When.ending(b, calendar), mean) : L("%d 小时平均 %@", n, mean)
        case .days: isOpen ? L("今天平均 %@", mean) : L("当天平均 %@", mean)
        case .weeks: L("当周平均 %@", mean)
        case .months: L("当月平均 %@", mean)
        }
        return first + L("，") + String(format: reading.isLow ? L("最高 %@", of: "句中") : L("最低 %@", of: "句中"), other)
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

    /// 从 1970 年起的第几个钟点
    static func hour(_ t: Date) -> Int { Int((t.timeIntervalSince1970 / 3600).rounded(.down)) }
    /// 从左到右分成几段，两段中间没有记录。每段里几点宽取最高的一个（电池取最低），真实的最高一定留着；头尾用真的。
    /// 一小时一个点的，挨着的两个小时都有才连着
    static func runs(_ all: [HistorySpan.Point], from: Date, scale k: CGFloat, low: Bool, hourly: Bool = false) -> [[Spot]] {
        var runs: [[Spot]] = []
        for p in all {
            let s = Spot(x: CGFloat(p.time.timeIntervalSince(from)) * k, point: p)
            if let last = runs.last?.last, hourly ? hour(p.time) - hour(last.point.time) <= 1 : p.time.timeIntervalSince(last.point.time) <= brief || s.x - last.x < thin { runs[runs.count - 1].append(s) } else { runs.append([s]) }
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
    /// wide 量一段字有多宽。whole 是看一整天的：两头是 0:00 和 24:00（今天是“现在”），中间不带日子
    static func ticks(from a: Date, to b: Date, width w: CGFloat, whole: Bool = false, now: Date, calendar c: Calendar = .current, wide: (String) -> CGFloat) -> [(x: CGFloat, text: String)] {
        let k = w / CGFloat(max(60, b.timeIntervalSince(a))), step = [5, 10, 15, 30, 60, 120, 180, 240, 360, 720].first { CGFloat($0) * 60 * k >= 84 } ?? 1440, end = w - wide(whole && b < now ? "24:00" : L("现在")) - 16
        var out: [(x: CGFloat, text: String)] = [], edge = wide(whole ? Format.clock(a, calendar: c) : When.moment(a, now: now, calendar: c)) + 16, day = c.startOfDay(for: a), was = day, last = a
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

/// 小卡上的曲线：收成最多 n 格，每格取最高、平均还是最低，照小卡上写的那个。没有记录的格是 nil，画的时候贴着底边
func thin(_ v: [HistorySpan.Point?], _ n: Int, _ stat: Stat, low: Bool) -> [Double?] {
    guard !v.isEmpty else { return [] }; let n = min(n, v.count)
    let out = (0..<n).map { i -> Double? in
        let part = v[(i * v.count / n)..<((i + 1) * v.count / n)].compactMap { $0.map { stat.of($0, low: low) } }
        return switch stat { case .high: part.max(); case .low: part.min(); case .average: part.isEmpty ? nil : part.reduce(0, +) / Double(part.count) }
    }
    return n == 1 ? out + out : out
}

// MARK: 时刻怎么说

/// 哪天、哪一刻。今年的不写年份，去年和更早的写：2025年7月28日。昨天就写昨天，过了年也一样
enum When {
    /// 写在哪儿：照规矩写年份的地方；点进去看的某月、某周里，标题上有年份了；点进去看的某天里，只写几点
    enum Place { case outside, inside, day }
    /// 中文里日子紧着写：12月20日。系统和别处的写法中间隔开一点，图上挤，照定稿不隔
    private static func tight(_ s: String) -> String { Tongue.isChinese ? s.replacing(" ", with: "") : s }
    static func date(_ t: Date, calendar c: Calendar = .current, year: Bool) -> String { tight(Format.date(t, year ? "yMMMd" : "MMMd", calendar: c)) }
    static func month(_ t: Date, calendar c: Calendar = .current, year: Bool = false) -> String { tight(Format.date(t, year ? "yMMM" : "MMM", calendar: c)) }
    static func year(_ t: Date, short: Bool = false, calendar c: Calendar = .current) -> String { short ? String(c.component(.year, from: t)) : tight(Format.date(t, "y", calendar: c)) }
    private static func isOld(_ t: Date, _ now: Date, _ c: Calendar) -> Bool { c.component(.year, from: t) < c.component(.year, from: now) }
    /// 不是今天、昨天，可以写成几月几号的
    private static func near(_ t: Date, _ now: Date, _ c: Calendar) -> String? { c.isDate(t, inSameDayAs: now) ? L("今天") : c.date(byAdding: .day, value: -1, to: now).map { c.isDate(t, inSameDayAs: $0) } == true ? L("昨天") : nil }
    /// 今天、昨天、12月20日、2025年12月20日。year 传 false 都不写年份
    static func day(_ t: Date, now: Date, calendar c: Calendar = .current, year: Bool = true) -> String { near(t, now, c) ?? date(t, calendar: c, year: year && isOld(t, now, c)) }
    /// 从哪天算起的流量。去年和更早的写到哪年哪月：右边那一栏名字只有 124 宽，再写上几号就截掉了
    static func since(_ t: Date, now: Date, calendar c: Calendar = .current) -> String { Format.date(t, isOld(t, now, c) ? "yMMM" : "MMMd", calendar: c) }
    /// 今天 15:26
    static func moment(_ t: Date, now: Date, calendar c: Calendar = .current, in p: Place = .outside) -> String { (p == .day ? "" : day(t, now: now, calendar: c, year: p == .outside) + " ") + Format.clock(t, calendar: c) }
    /// 地方窄的用这个：写了哪年的就只写到哪天，不写几点。再写几点，后面的软件名就只剩一个字母了
    static func brief(_ t: Date, now: Date, calendar c: Calendar = .current, in p: Place = .outside) -> String { p == .outside && near(t, now, c) == nil && isOld(t, now, c) ? day(t, now: now, calendar: c) : moment(t, now: now, calendar: c, in: p) }
    /// 到几点为止。正好到半夜写 24:00
    static func ending(_ b: Date, _ c: Calendar) -> String { c.startOfDay(for: b) == b ? "24:00" : Format.clock(b, calendar: c) }
    /// 从哪到哪：今天 8:00 到 12:00，昨天 20:00 到今天 4:00，今天 16:00 至今。同一天的日子只写一次
    static func till(_ a: Date, _ b: Date, now: Date, calendar c: Calendar = .current, in p: Place = .outside) -> String {
        if b > now { return till(moment(a, now: now, calendar: c, in: p), L("现在")) }
        let z = c.startOfDay(for: b) == b ? b.addingTimeInterval(-60) : b
        return till(moment(a, now: now, calendar: c, in: p), p == .day || c.isDate(a, inSameDayAs: z) ? ending(b, c) : day(z, now: now, calendar: c, year: p == .outside) + " " + ending(b, c))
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
