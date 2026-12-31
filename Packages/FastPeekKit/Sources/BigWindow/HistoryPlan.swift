import Core
import Foundation
import Kit

// 历史页看多长一段、这一段怎么切成一格一格，都有测试。画出来以后写什么字，见 HistoryWords.swift

/// 时间范围，右上角那一排
enum Period: Int, CaseIterable {
    case hours, day, week, month, all, own
    /// 格子里写的。英文写全了一排放不下，写短的
    var short: String { switch self { case .hours: L("6 小时", of: "窄处"); case .day: L("24 小时", of: "窄处"); case .week: L("7 天"); case .month: L("30 天"); case .all: name; case .own: L("自定义") } }
    var name: String { switch self { case .hours, .day, .week, .month: reach(Own()).name(now: Date()); case .all: L("全部"); case .own: L("自定义") } }
    /// own 是“自定义”里填着的
    func reach(_ own: Own) -> Reach { switch self { case .hours: .last(Own(6, .hour)); case .day: .last(Own(24, .hour)); case .week: .last(Own(7, .day)); case .month: .last(Own(30, .day)); case .all: .all; case .own: .last(own) } }
}

/// 最近几天、几小时、几分钟。天数照日历算，今天算一天；小时和分钟从现在往回数满
struct Own: Equatable {
    enum Unit: Int, CaseIterable {
        case day, hour, minute
        var minutes: Int { switch self { case .day: 1440; case .hour: 60; case .minute: 1 } }
        var name: String { switch self { case .day: L("天"); case .hour: L("小时"); case .minute: L("分钟") } }
        /// 控件一档里只放一个字
        var letter: String { switch self { case .day: L("天", of: "一个字"); case .hour: L("时", of: "一个字"); case .minute: L("分", of: "一个字") } }
        fileprivate var key: Character { switch self { case .day: "d"; case .hour: "h"; case .minute: "m" } }
    }
    var n = 3, unit = Unit.day
    init(_ n: Int = 3, _ unit: Unit = .day) { self.n = n; self.unit = unit }

    /// 3 天、24 小时、90 分钟
    var text: String {
        switch unit {
        case .day: n == 1 ? L("1 天") : String(format: L("%d 天", of: "多长一段"), n)
        case .hour: n == 1 ? L("1 小时") : String(format: L("%d 小时", of: "多长一段"), n)
        case .minute: n == 1 ? L("1 分钟") : String(format: L("%d 分钟", of: "多长一段"), n)
        }
    }

    // MARK: 最多填到几

    /// 框里刚好放四位。通用里的保留天数最多也是它
    static let most = 9999
    /// 能画成曲线的八类里，留得最长的那一类留多少天；有一类一直留着就是 nil。软件排名、压力测试不算
    static func kept(_ s: Settings) -> Int? { let all = Kind.allCases.map { s.days($0.keep) }; return all.contains(nil) ? nil : all.compactMap(\.self).max() }
    /// 天数跟着保留时间走，小时和分钟照它换算
    static func most(_ unit: Unit, _ s: Settings) -> Int { min(most, (kept(s) ?? most) * (1440 / unit.minutes)) }
    /// 填多了、换了单位装不下、保留时间改短了：改成最长
    func fit(_ s: Settings) -> Own { Own(min(n, Self.most(unit, s)), unit) }

    // MARK: 记着

    /// 关了大窗口还记得上次填的。只有大窗口程序用得着，存在它自己的偏好里（com.uuthings.fastpeek.window 的 historySpan，写成 3d、24h、90m），常驻程序读的那份设置里没有。
    /// 测试和预览没有自己的标识名，不存
    static var memory: (read: () -> String?, write: (String) -> Void)? = Bundle.main.bundleIdentifier != Place.id + ".window" ? nil : ({ UserDefaults.standard.string(forKey: key) }, { UserDefaults.standard.set($0, forKey: key) })
    private static let key = "historySpan"
    static func load() -> Own { memory?.read().flatMap(Own.init(saved:)) ?? Own() }
    func save() { Self.memory?.write(String(n) + String(unit.key)) }
    /// 存的那份被人改坏了，就当没存过
    init?(saved s: String) {
        guard let unit = Unit.allCases.first(where: { $0.key == s.last }), let n = Int(s.dropLast()), (1...Self.most).contains(n) else { return nil }; self.init(n, unit)
    }
}

/// 看的是哪一段：右上角选的，或者点进去的某月、某周、某天
enum Reach: Equatable {
    case last(Own), all, part(Part)
    /// “近 24 小时最高”
    func best(low: Bool) -> String {
        switch self {
        case .last(let own): low ? L("近 %@最低", own.text) : L("近 %@最高", own.text)
        case .all: low ? L("历史最低") : L("历史最高")
        case .part(let p): switch p.kind { case .month: low ? L("当月最低") : L("当月最高"); case .week: low ? L("当周最低") : L("当周最高"); case .day: low ? L("当天最低") : L("当天最高") }
        }
    }
    func name(now: Date, calendar c: Calendar = .current) -> String { switch self { case .last(let own): own.text; case .all: Period.all.name; case .part(let p): p.name(now: now, calendar: c) } }
}

/// 点进去看的一段：某月、某周、某天，记头尾两天是几月几号。不记成时刻：换了主时区，12月20日还是 12月20日
struct Part: Equatable {
    enum Kind { case month, week, day }
    let kind: Kind
    private let a: DateComponents, z: DateComponents
    init(_ kind: Kind, _ first: Date, _ last: Date, calendar c: Calendar = .current) { self.kind = kind; a = c.dateComponents([.year, .month, .day], from: first); z = c.dateComponents([.year, .month, .day], from: last) }
    /// 有的地方夏令时从零点跳起，那天没有零点，所以从中午往回找这一天的开头
    private static func open(_ d: DateComponents, _ c: Calendar) -> Date { var d = d; d.hour = 12; return c.startOfDay(for: c.date(from: d) ?? .distantPast) }
    func start(_ c: Calendar = .current) -> Date { Self.open(a, c) }
    /// 最后一天过完的那个零点
    func end(_ c: Calendar = .current) -> Date { let d = Self.open(z, c); return c.startOfDay(for: c.date(byAdding: .day, value: 1, to: d) ?? d) }

    /// 2025年5月、12月16日–22日、12月20日、今天。year 传 false 不写年份：点进去以后，标题上已经有了
    func name(now: Date, calendar c: Calendar = .current, year: Bool = true) -> String {
        let from = start(c), to = Self.open(z, c), y = year && c.component(.year, from: from) < c.component(.year, from: now)
        switch kind {
        case .day: return When.day(from, now: now, calendar: c, year: year)
        case .month: return When.month(from, calendar: c, year: y)
        case .week:
            func say(_ t: Date) -> String { When.date(t, calendar: c, year: false) }
            let isOne = c.isDate(from, equalTo: to, toGranularity: .month), day = c.component(.day, from: to)
            if Tongue.isChinese { return When.date(from, calendar: c, year: y) + "–" + (isOne ? "\(day)日" : say(to)) }
            // 英文的年份写在后面：Dec 16–22, 2025。跨年的只写头一天是哪年
            let last = isOne ? String(day) : say(to); return !y ? say(from) + "–" + last : c.isDate(from, equalTo: to, toGranularity: .year) ? say(from) + "–" + last + ", " + String(c.component(.year, from: from)) : When.date(from, calendar: c, year: true) + "–" + last
        }
    }

    /// 从这根柱点进去看哪一段。a、z 是这根柱从哪到哪。一月一根的看那个月，只要还留着就是日历上的整月；一周一根的看那根柱的几天；再短的看那一整天。
    /// 一共只有一天的，直接看那天。first 是这一样从哪一刻开始有记录
    static func aim(_ shape: Plan.Shape, _ a: Date, _ z: Date, first: Date?, now: Date, calendar c: Calendar = .current) -> Part {
        func day(_ t: Date) -> Part { Part(.day, t, t, calendar: c) }; let last = min(z.addingTimeInterval(-60), now)
        switch shape {
        case .weeks: return c.isDate(a, inSameDayAs: last) ? day(a) : Part(.week, a, last, calendar: c)
        case .months:
            guard let m = c.dateInterval(of: .month, for: a) else { return day(a) }; let end = min(m.end.addingTimeInterval(-60), now)
            return c.startOfDay(for: max(m.start, first ?? m.start)) >= c.startOfDay(for: end) ? day(end) : Part(.month, m.start, end, calendar: c)
        default: return day(a)
        }
    }
}

/// 一段时间怎么画。看真的记了多久，不看按了哪个按钮
struct Plan: Equatable {
    enum Shape: Equatable {
        /// 一条曲线，一分钟一个点：一天半以内的；选得更长，一共还没记满一天半的也是
        case line
        /// 一条曲线，一小时一个点：点进去看的那天早过 30 天了，只剩每小时一条
        case hourly
        /// 几小时一根：不到 8 天的，四天以内两小时一根，不然四小时
        case hours(Int)
        /// 一天一根、一周一根、一个月一根：45 天以内的，366 天以内的，和再长的
        case days, weeks, months
        var isLine: Bool { self == .line || self == .hourly }
    }
    var shape = Shape.line
    /// 每一格从哪开始，最后多一个结尾：现在这一分钟过完，或者那一段过完
    var edges: [Date] = []
    /// 这段时间没记满的，从哪一刻开始记的
    var since: Date?
    /// 是点进去看的一段
    var part: Part?
    /// 看一天的，横轴从 0 点画到 24 点，今天的画到现在。别的从头一条记录画起
    var axis: DateInterval?

    /// 分钟表留多少天。更早的一天，一小时只有一个点
    private static let fine = 30
    private static func minute(_ t: Date) -> Date { Date(timeIntervalSince1970: (t.timeIntervalSince1970 / 60).rounded(.down) * 60) }

    /// first 是从哪一刻开始有记录，见 born。一条都没有，或者才记了不到一分钟，是 nil
    init?(_ reach: Reach, first: Date?, now: Date, calendar c: Calendar = .current) {
        guard let first, case let end = Self.minute(now), end.timeIntervalSince(first) >= 60 else { return nil }
        let today = c.startOfDay(for: now), start: Date; var full: Double?        // 从现在往回数满的，一共几天
        func day(_ back: Int) -> Date { c.startOfDay(for: c.date(byAdding: .day, value: -back, to: today) ?? .distantPast) }
        switch reach {
        case .part(let p): guard inside(p, first: Self.minute(first), end: end.addingTimeInterval(60), now: now, c) else { return nil }; return
        case .all: start = .distantPast
        case .last(let own):
            if own.unit == .day, own.n > 1 { start = day(own.n - 1) } else { let m = own.n * own.unit.minutes; start = end.addingTimeInterval(Double(-m * 60)); full = Double(m) / 1440 }
        }
        let from = max(start, Self.minute(first)); since = first <= start.addingTimeInterval(60) ? nil : from
        if end.timeIntervalSince(from) <= 36 * 3600 { edges = History.steps(Int(end.timeIntervalSince(from) / 60) + 1, each: 1, now: now); return }
        let days = c.dateComponents([.day], from: c.startOfDay(for: from), to: today).day! + 1, size = min(Double(days), full ?? .infinity)
        if size <= 8 {
            let step = size <= 4 ? 2 : 4; shape = .hours(step); edges = Self.parts((0..<days).reversed().map(day), step, c)
        } else if size <= 45 { shape = .days; edges = (0..<days).reversed().map(day) } else if size <= 366 {
            // 从今天往回，七天一组；头一组可以不满
            shape = .weeks; edges = (0..<(days + 6) / 7).reversed().map { day(min(days, ($0 + 1) * 7) - 1) }
        } else {
            // 照日历上的月，头一个月从头一天起
            shape = .months; edges = [day(days - 1)]; while let m = c.dateInterval(of: .month, for: edges.last!)?.end, m <= now { edges.append(m) }
        }
        cut(from: start, to: end.addingTimeInterval(60))
    }
    /// 点进去看的一段，只算这一段。那时候还没开始记的，返回 false
    private mutating func inside(_ p: Part, first: Date, end: Date, now: Date, _ c: Calendar) -> Bool {
        let a = p.start(c), z = min(end, p.end(c)), from = max(a, first); guard from < z else { return false }; part = p
        let days = sequence(first: a) { d in c.date(byAdding: .day, value: 1, to: d).map(c.startOfDay) }.prefix { $0 < z }
        switch p.kind {
        case .month: shape = .days; edges = Array(days)
        case .week: shape = .hours(4); edges = Self.parts(Array(days), 4, c)
        case .day:
            axis = DateInterval(start: a, end: p.end(c) > now ? max(a, now) : p.end(c))
            // 从 0 点排起，哪怕那天是半路开始记的：小卡上的曲线也是一整天
            if a > now.addingTimeInterval(Double(-Self.fine * 86_400)) { edges = stride(from: a.timeIntervalSince1970, through: z.timeIntervalSince1970, by: 60).map(Date.init(timeIntervalSince1970:)); return true }
            // 库里照钟点存，一行管一个整点到下一个。差半小时的时区，一天从某一行的中间开始
            shape = .hourly; edges = [a] + stride(from: ((a.timeIntervalSince1970 / 3600).rounded(.down) + 1) * 3600, to: z.timeIntervalSince1970, by: 3600).map(Date.init(timeIntervalSince1970:))
        }
        cut(from: p.kind == .day ? a : from, to: z); return true
    }
    /// 一天切成几小时一格，照每天的钟点
    private static func parts(_ days: [Date], _ step: Int, _ c: Calendar) -> [Date] { days.flatMap { d in stride(from: 0, to: 24, by: step).compactMap { c.time($0 * 60, of: d) } } }
    /// 只留从哪到哪：头一格从 a 起，z 以后的不要，末尾补上结尾
    private mutating func cut(from a: Date, to z: Date) {
        edges = Array(edges.filter { $0 < z }); if let i = edges.lastIndex(where: { $0 <= a }) { edges.removeFirst(i); edges[0] = a }; edges.append(z)
    }

    /// 这一样从哪一刻算起：头一条记录，和保留时间的起点，取晚的那个。过期的那一天要分几个小时才清完，夜里库里会多出一两天，
    /// 不照保留时间夹住，留一年的看“全部”会在一周一柱和一月一柱之间来回跳。days 空的是一直留着
    static func born(_ first: Date?, days: Int?, now: Date, calendar c: Calendar = .current) -> Date? { first.map { f in days.map { max(f, Keep.start($0, now: now, calendar: c)) } ?? f } }

    /// 头一天开头还没开始记的几格不画。那一整天都没有的不算，那是没开机。点进去看的一段从 0 点画起，不裁
    func skip(_ known: [Bool], calendar c: Calendar = .current) -> Int {
        guard case .hours = shape, part == nil else { return 0 }
        let first = edges.dropLast().prefix { c.isDate($0, inSameDayAs: edges[0]) }.count, n = known.prefix(first).prefix { !$0 }.count
        return n == first ? 0 : n
    }
    /// 分钟表里已经没有了，要读小时表
    func isOld(_ now: Date) -> Bool { switch shape { case .line: false; case .hours: edges[0] < now.addingTimeInterval(Double(1 - Self.fine) * 86_400); default: true } }
}

extension Plan.Shape {
    /// 图上面写的那句：一根是多久
    func each(low: Bool) -> String {
        switch self {
        case .line: ""
        case .hourly: low ? L("每小时一个点，取最低值") : L("每小时一个点，取最高值")
        case .hours(let n): low ? L("每 %d 小时一柱，取最低值", n) : L("每 %d 小时一柱，取最高值", n)
        case .days: low ? L("每天一柱，取最低值") : L("每天一柱，取最高值")
        case .weeks: low ? L("每周一柱，取最低值") : L("每周一柱，取最高值")
        case .months: low ? L("每月一柱，取最低值") : L("每月一柱，取最高值")
        }
    }
    /// 点了一根柱，大数旁边写的：那 4 小时里最高、那天最高
    func best(low: Bool) -> String {
        switch self {
        case .line, .hourly: L("所选时刻")
        case .hours: low ? L("该时段最低") : L("该时段最高")
        case .days: low ? L("当天最低") : L("当天最高")
        case .weeks: low ? L("当周最低") : L("当周最高")
        case .months: low ? L("当月最低") : L("当月最高")
        }
    }
}

extension Calendar {
    /// 这一天零点过几分钟的那一刻。改夏令时跳过去的钟点，给后面最近的一刻；有的时区系统会给到第二天去（一次跳两小时、半小时的那种），那就当没有
    func time(_ minutes: Int, of day: Date) -> Date? {
        minutes == 0 ? day : date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day).flatMap { isDate($0, inSameDayAs: day) ? $0 : nil }
    }
}
