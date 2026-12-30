import Foundation

/// 加进来的一个城市
public struct City: Codable, Equatable, Hashable, Sendable {
    /// 日期用哪种历法写
    public enum Era: String, Codable, Sendable, CaseIterable {
        case gregorian, chinese, islamic, hebrew, buddhist, japanese
        public var identifier: Calendar.Identifier { switch self { case .gregorian: .gregorian; case .chinese: .chinese; case .islamic: .islamicUmmAlQura; case .hebrew: .hebrew; case .buddhist: .buddhist; case .japanese: .japanese } }
        public var name: String { switch self { case .gregorian: L("公历"); case .chinese: L("农历"); case .islamic: L("伊斯兰历"); case .hebrew: L("希伯来历"); case .buddhist: L("佛历"); case .japanese: L("日本历") } }
    }
    /// 系统时区表里的名字，例如 Asia/Tokyo
    public var zone: String
    /// 用别的名字加进来的（旧金山和洛杉矶是同一个时区），照他写的叫
    public var name: String?
    public var era = Era.gregorian
    public init(_ zone: String, name: String? = nil, era: Era = .gregorian) { self.zone = zone; self.name = name; self.era = era }
    public var timeZone: TimeZone { TimeZone(identifier: zone) ?? .current }
    /// 认得出是哪一座：同一个时区里可以有好几座，有自己名字的认名字
    public var id: String { name ?? zone }
}

/// 城市的名字、时差、日期怎么写。城市表和各种语言的名字都是系统自带的
public enum WorldClock {
    private static func namer(_ locale: Locale) -> DateFormatter { let f = DateFormatter(); f.locale = locale; f.dateFormat = "VVV"; return f }

    /// 系统的时区表一个时区只收一座城市，这些常找的补上
    static let also: [(zh: String, en: String, zone: String)] = [
        ("北京", "Beijing", "Asia/Shanghai"), ("深圳", "Shenzhen", "Asia/Shanghai"), ("广州", "Guangzhou", "Asia/Shanghai"), ("杭州", "Hangzhou", "Asia/Shanghai"), ("成都", "Chengdu", "Asia/Shanghai"),
        ("旧金山", "San Francisco", "America/Los_Angeles"), ("西雅图", "Seattle", "America/Los_Angeles"), ("圣何塞", "San Jose", "America/Los_Angeles"), ("拉斯维加斯", "Las Vegas", "America/Los_Angeles"),
        ("华盛顿", "Washington", "America/New_York"), ("波士顿", "Boston", "America/New_York"), ("迈阿密", "Miami", "America/New_York"), ("亚特兰大", "Atlanta", "America/New_York"),
        ("休斯敦", "Houston", "America/Chicago"), ("达拉斯", "Dallas", "America/Chicago"), ("奥斯汀", "Austin", "America/Chicago"), ("蒙特利尔", "Montreal", "America/Toronto"),
        ("大阪", "Osaka", "Asia/Tokyo"), ("京都", "Kyoto", "Asia/Tokyo"), ("釜山", "Busan", "Asia/Seoul"), ("新德里", "New Delhi", "Asia/Kolkata"), ("孟买", "Mumbai", "Asia/Kolkata"), ("班加罗尔", "Bengaluru", "Asia/Kolkata"),
        ("河内", "Hanoi", "Asia/Bangkok"), ("巴厘岛", "Bali", "Asia/Makassar"), ("阿布扎比", "Abu Dhabi", "Asia/Dubai"), ("日内瓦", "Geneva", "Europe/Zurich"), ("米兰", "Milan", "Europe/Rome"), ("慕尼黑", "Munich", "Europe/Berlin"), ("巴塞罗那", "Barcelona", "Europe/Madrid"),
        ("爱丁堡", "Edinburgh", "Europe/London"), ("堪培拉", "Canberra", "Australia/Sydney"), ("惠灵顿", "Wellington", "Pacific/Auckland"), ("里约热内卢", "Rio de Janeiro", "America/Sao_Paulo"), ("夏威夷", "Hawaii", "Pacific/Honolulu"),
    ]

    public static func name(_ c: City, _ locale: Locale = Tongue.locale) -> String {
        if let n = c.name { return also.first { $0.zh == n || $0.en == n }.map { locale.language.languageCode == .chinese ? $0.zh : $0.en } ?? n }
        let f = namer(locale); f.timeZone = c.timeZone
        // UTC、Etc/GMT+8 这些不挨着哪座城市，系统写“未知地点”
        if !c.zone.contains("/") || c.zone.hasPrefix("Etc/") { let n = f.string(from: Date()); f.timeZone = .gmt; if n == f.string(from: Date()) { f.dateFormat = "O" }; f.timeZone = c.timeZone }
        return f.string(from: Date())
    }
    /// 按名字找，中文、英文都行。名字开头就对上的排前面
    public static func find(_ text: String, _ locale: Locale = Tongue.locale) -> [City] {
        let key = text.trimmingCharacters(in: .whitespaces); guard !key.isEmpty else { return [] }
        let names = [namer(locale), namer(Locale(identifier: "en_US")), namer(Locale(identifier: "zh_CN"))], now = Date()
        var out: [(rank: Int, city: City)] = []
        func rank(_ ns: [String]) -> Int? {
            ns.compactMap { n in n.range(of: key, options: [.caseInsensitive, .diacriticInsensitive]).map { $0.lowerBound == n.startIndex ? (n.count == key.count ? 0 : 1) : 2 } }.min()
        }
        for (zh, en, zone) in also { if let r = rank([zh, en]) { out.append((r, City(zone, name: zh))) } }
        for id in TimeZone.knownTimeZoneIdentifiers where id.contains("/") {
            let z = TimeZone(identifier: id); if let r = rank(names.map { $0.timeZone = z; return $0.string(from: now) }) { out.append((r, City(id))) }
        }
        return out.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element.city)
    }

    /// 比主时区快几分钟
    public static func minutes(_ z: TimeZone, from home: TimeZone = HomeZone.now, at t: Date) -> Int { (z.secondsFromGMT(for: t) - home.secondsFromGMT(for: t)) / 60 }
    /// 快 1 小时、慢 9 小时 30 分、时间相同
    public static func gap(_ z: TimeZone, from home: TimeZone = HomeZone.now, at t: Date) -> String {
        let m = minutes(z, from: home, at: t), h = abs(m) / 60, rest = abs(m) % 60
        if m == 0 { return L("时间相同") }
        if rest == 0 { return m > 0 ? L("快 %d 小时", h) : L("慢 %d 小时", h) }
        return m > 0 ? L("快 %d 小时 %d 分", h, rest) : L("慢 %d 小时 %d 分", h, rest)
    }
    /// 那边是主时区的昨天（-1）、今天（0）还是明天（1）
    public static func day(_ z: TimeZone, from home: TimeZone = HomeZone.now, at t: Date) -> Int {
        func index(_ z: TimeZone) -> Int { Int(floor((t.timeIntervalSince1970 + Double(z.secondsFromGMT(for: t))) / 86400)) }
        return index(z) - index(home)
    }
    public static func dayName(_ d: Int) -> String { d < 0 ? L("昨天") : d > 0 ? L("明天") : L("今天") }
    /// 那边那一刻是几点（0–23），画昼夜用
    public static func hour(_ z: TimeZone, at t: Date) -> Int { ((Int(floor((t.timeIntervalSince1970 + Double(z.secondsFromGMT(for: t))) / 3600)) % 24) + 24) % 24 }

    /// 一整句，念给人听的：17:42、下午 5:42、5:42 PM、17:42:08
    public static func time(_ t: Date, _ z: TimeZone = HomeZone.now, _ style: HourStyle = .system, seconds: Bool = false) -> String {
        let a = amount(t, z, style, seconds: seconds); return a.unit.isEmpty ? a.number : Tongue.isChinese ? a.unit + " " + a.number : a.number + " " + a.unit
    }
    /// 拆成数和单位，画面上用：12 小时制的上午、下午当单位，小一号跟在后面
    public static func amount(_ t: Date, _ z: TimeZone = HomeZone.now, _ style: HourStyle = .system, seconds: Bool = false) -> Amount {
        var c = Calendar(identifier: .gregorian); c.timeZone = z; let p = c.dateComponents([.hour, .minute, .second], from: t), h = p.hour ?? 0
        let tail = String(format: seconds ? ":%02d:%02d" : ":%02d", p.minute ?? 0, p.second ?? 0)
        return is24(style) ? Amount("\(h)\(tail)") : Amount("\((h + 11) % 12 + 1)\(tail)", h < 12 ? L("上午") : L("下午"))
    }
    /// 跟着系统的，看它会怎么写“几点”：24 小时制的写 H。不能反过来找 a，中文的 12 小时制写的是 B（“下午”“晚上”）
    public static func is24(_ s: HourStyle, _ locale: Locale = .current) -> Bool {
        switch s { case .h24: true; case .h12: false; case .system: DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?.contains("H") ?? true }
    }
    /// 按那个城市选的历法写日期：12 月 22 日、十一月十四。佛历、日本历只有年份和公历不一样，不写年份就看不出选没选：佛历 2569 年 12 月 22 日
    public static func date(_ t: Date, _ c: City, _ locale: Locale = Tongue.locale) -> String {
        if c.era == .chinese { return lunar(t, c.timeZone, locale).full }
        var cal = Calendar(identifier: c.era.identifier); cal.timeZone = c.timeZone
        return Format.date(t, c.era == .buddhist || c.era == .japanese ? "GyMMMd" : "MMMd", calendar: cal, locale: locale)
    }

    static let digits = ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]
    /// 农历的两种写法。full 是完整的：十一月十四、闰六月初一；cell 写在月历的格子里：平时只写十四，每月头一天写十一月。
    /// 中文以外的写数：11/14、leap 6/1，格子里 14、11/1
    public static func lunar(_ t: Date, _ z: TimeZone = HomeZone.now, _ locale: Locale = Tongue.locale) -> (full: String, cell: String) {
        var c = Calendar(identifier: .chinese); c.timeZone = z
        func split(_ t: Date) -> (m: Int, d: Int, isLeap: Bool) { let p = c.dateComponents([.month, .day, .isLeapMonth], from: t); return (p.month ?? 1, p.day ?? 1, p.isLeapMonth == true) }
        // 系统的农历有两天算错，写成下个月的 0 日（2057-09-28、2097-08-07，1901 到 2150 年里就这两天）：接着前一天往下数
        var (m, d, isLeap) = split(t); if d < 1, let y = c.date(byAdding: .day, value: -1, to: t) { (m, d, isLeap) = split(y); d = min(30, d + 1) }
        guard locale.language.languageCode == .chinese else { let full = (isLeap ? "leap " : "") + "\(m)/\(d)"; return (full, d == 1 ? full : "\(d)") }
        let month = (isLeap ? "闰" : "") + (m == 1 ? "正" : m <= 10 ? digits[m - 1] : m == 11 ? "十一" : "腊") + "月"
        let day = d <= 10 ? "初" + digits[d - 1] : d < 20 ? "十" + digits[d - 11] : d == 20 ? "二十" : d < 30 ? "廿" + digits[d - 21] : "三十"
        return (month + day, d == 1 ? month : day)
    }
}

/// 月历的一页：一行一周，前后不够的用上个月、下个月补
public struct MonthPage: Sendable, Equatable {
    public struct Day: Sendable, Equatable { public let date: Date, number: Int, inside: Bool, isToday: Bool }
    public struct Week: Sendable, Equatable { public let number: Int, days: [Day] }
    public let year: Int, month: Int, weeks: [Week]
    /// 星期几开头，1 是星期日。排表头用
    public let first: Int

    /// move 是往后翻几个月，往前是负的
    public init(_ today: Date, move: Int = 0, calendar base: Calendar = .current) {
        var c = Calendar(identifier: .gregorian); c.timeZone = base.timeZone; c.firstWeekday = base.firstWeekday; c.minimumDaysInFirstWeek = base.minimumDaysInFirstWeek
        let start = c.dateInterval(of: .month, for: today)!.start, at = c.date(byAdding: .month, value: move, to: start)!
        let count = c.range(of: .day, in: .month, for: at)!.count, lead = (c.component(.weekday, from: at) - c.firstWeekday + 7) % 7
        year = c.component(.year, from: at); month = c.component(.month, from: at); first = c.firstWeekday
        weeks = (0..<(lead + count + 6) / 7).map { w in
            let days = (0..<7).map { i -> Day in
                let d = c.date(byAdding: .day, value: w * 7 + i - lead, to: at)!, k = w * 7 + i - lead
                return Day(date: d, number: c.component(.day, from: d), inside: k >= 0 && k < count, isToday: c.isDate(d, inSameDayAs: today))
            }
            return Week(number: c.component(.weekOfYear, from: days[0].date), days: days)
        }
    }
}
