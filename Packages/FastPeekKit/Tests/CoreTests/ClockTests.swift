import Foundation
import Testing
@testable import Core

@Suite struct 世界时钟 {
    let beijing = TimeZone(identifier: "Asia/Shanghai")!, zh = Locale(identifier: "zh_CN")
    func at(_ s: String) -> Date { let f = ISO8601DateFormatter(); return f.date(from: s)! }

    @Test func 中英文都能找到() {
        #expect(WorldClock.find("东京", zh).first?.zone == "Asia/Tokyo")
        #expect(WorldClock.find("paris", zh).first?.zone == "Europe/Paris")
        let sf = WorldClock.find("旧金山", zh).first; #expect(sf?.zone == "America/Los_Angeles" && sf.map { WorldClock.name($0, zh) } == "旧金山")
        #expect(sf.map { WorldClock.name($0, Locale(identifier: "en_US")) } == "San Francisco")
        #expect(WorldClock.find("  ", zh).isEmpty && WorldClock.find("没有这个地方", zh).isEmpty)
    }
    @Test func 补的城市都落在真的时区里() { for c in WorldClock.also { #expect(TimeZone(identifier: c.zone) != nil, "\(c.zh)") } }
    @Test func 时差和昨天明天() {
        let t = at("2026-12-22T09:42:00Z"), ny = TimeZone(identifier: "America/New_York")!, tokyo = TimeZone(identifier: "Asia/Tokyo")!, delhi = TimeZone(identifier: "Asia/Kolkata")!
        #expect(WorldClock.minutes(ny, from: beijing, at: t) == -13 * 60 && WorldClock.minutes(tokyo, from: beijing, at: t) == 60 && WorldClock.minutes(delhi, from: beijing, at: t) == -150)
        #expect(WorldClock.gap(delhi, from: beijing, at: t) == "慢 2 小时 30 分" && WorldClock.gap(beijing, from: beijing, at: t) == "时间相同" && WorldClock.gap(TimeZone(identifier: "Asia/Singapore")!, from: beijing, at: t) == "时间相同")
        #expect(WorldClock.day(ny, from: beijing, at: at("2026-12-22T01:00:00Z")) == -1 && WorldClock.day(tokyo, from: beijing, at: at("2026-12-22T15:30:00Z")) == 1 && WorldClock.day(ny, from: beijing, at: at("2026-12-22T15:30:00Z")) == 0)
        // 夏令时：纽约夏天慢 12 小时
        #expect(WorldClock.minutes(ny, from: beijing, at: at("2026-07-01T00:00:00Z")) == -12 * 60)
    }
    @Test func 不挨着哪座城市的时区_写比格林尼治差几小时() {
        let en = Locale(identifier: "en_US"); for (zone, say) in [("Etc/GMT+8", "GMT-8"), ("GMT+0530", "GMT+5:30"), ("PST8PDT", "GMT-")] { for l in [zh, en] { #expect(WorldClock.name(City(zone), l).hasPrefix(say), "\(zone)") } }
        for zone in ["UTC", "GMT", "Etc/UTC"] { #expect(WorldClock.name(City(zone), zh).hasPrefix("GMT")) }; #expect(WorldClock.name(City("Japan"), zh) == "东京" && WorldClock.name(City("Asia/Shanghai"), en) == "Shanghai")
    }
    @Test func 时间怎么写() {
        let t = at("2026-12-22T09:42:08Z")
        #expect(WorldClock.time(t, beijing, .h24) == "17:42" && WorldClock.time(t, beijing, .h24, seconds: true) == "17:42:08" && WorldClock.time(t, beijing, .h12) == "下午 5:42")
        #expect(WorldClock.time(at("2026-12-21T16:05:00Z"), beijing, .h12) == "上午 12:05" && WorldClock.amount(t, beijing, .h12, seconds: true) == Amount("5:42:08", "下午") && WorldClock.amount(t, beijing, .h24) == Amount("17:42"))
    }
    /// 各地区的 12 小时制写法不一样：美国写 a，中文写 B，香港、日本又写 a
    @Test func 系统用的是哪种小时制() {
        func is24(_ id: String) -> Bool { WorldClock.is24(.system, Locale(identifier: id)) }
        for id in ["zh_CN", "en_US@hours=h23", "en_GB", "ja_JP", "de_DE", "fr_CA"] { #expect(is24(id), "\(id)") }
        for id in ["zh_CN@hours=h12", "zh_TW", "zh_HK", "en_US", "en_GB@hours=h12", "ja_JP@hours=h12", "ko_KR"] { #expect(!is24(id), "\(id)") }
        // 应用里自己定了的，不看系统
        #expect(WorldClock.is24(.h24, Locale(identifier: "en_US")) && !WorldClock.is24(.h12, Locale(identifier: "zh_CN")))
    }
    @Test func 农历() {
        func l(_ s: String) -> String { WorldClock.lunar(at(s), beijing, zh).full }
        #expect(l("2026-12-22T09:42:00Z") == "十一月十四" && l("2026-12-09T02:00:00Z") == "十一月初一" && l("2026-02-17T02:00:00Z") == "正月初一" && l("2027-02-05T02:00:00Z") == "腊月廿九")
        #expect(l("2025-07-25T02:00:00Z") == "闰六月初一")
        #expect(WorldClock.date(at("2026-12-22T09:42:00Z"), City("Asia/Shanghai", era: .chinese), zh) == "十一月十四" && WorldClock.date(at("2026-12-22T09:42:00Z"), City("Asia/Shanghai"), zh) == "12 月 22 日")
    }
    /// 佛历、日本历的月和日跟公历一样，不写年份就看不出选没选
    @Test func 每种历法写出来都不一样() {
        func all(_ l: Locale) -> [String] { City.Era.allCases.map { WorldClock.date(at("2026-12-22T09:42:00Z"), City("Asia/Bangkok", era: $0), l) } }
        #expect(all(zh) == ["12 月 22 日", "十一月十四", "7 月 13 日", "4 月 12 日", "佛历 2569 年 12 月 22 日", "令和 8 年 12 月 22 日"])
        let en = all(Locale(identifier: "en_US")); #expect(Set(en).count == 6 && en[0] == "Dec 22" && en[4].contains("2569") && en[5].contains("Reiwa"), "\(en)")
    }
    @Test func 日期带不带星期和年份() {
        let t = at("2026-12-22T09:42:00Z"); var c = Calendar(identifier: .gregorian); c.timeZone = beijing
        #expect(["MMMd", "MMMdEEEE", "yMMMM"].map { Format.date(t, $0, calendar: c, locale: zh) } == ["12 月 22 日", "12 月 22 日 星期二", "2026 年 12 月"])
    }
    /// 系统的农历把这两天算成下个月的 0 日。月历往后翻三十来年就会碰到，以前一碰就崩
    @Test func 系统算错的两天_接着前一天数() {
        for (y, m, d, want) in [(2057, 9, 28, ["八月廿九", "八月三十", "九月初一"]), (2097, 8, 7, ["六月廿九", "六月三十", "七月初一"])] {
            var c = Calendar(identifier: .gregorian); c.timeZone = beijing; let t = c.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
            #expect((-1...1).map { WorldClock.lunar(t + Double($0) * 86400, beijing, zh).full } == want); #expect(!WorldClock.lunar(t, beijing, Locale(identifier: "en")).full.hasSuffix("/0"))
        }
    }
    /// 格子窄，平时只写几号，每月头一天写月份。英文界面里不写汉字
    @Test func 农历的两种写法() {
        let en = Locale(identifier: "en_US"), days = ["2026-12-22T09:42:00Z", "2026-12-09T02:00:00Z", "2025-07-25T02:00:00Z", "2025-08-07T02:00:00Z"].map(at)
        #expect(days.map { WorldClock.lunar($0, beijing, zh).full } == ["十一月十四", "十一月初一", "闰六月初一", "闰六月十四"] && days.map { WorldClock.lunar($0, beijing, zh).cell } == ["十四", "十一月", "闰六月", "十四"])
        #expect(days.map { WorldClock.lunar($0, beijing, en).full } == ["11/14", "11/1", "leap 6/1", "leap 6/14"] && days.map { WorldClock.lunar($0, beijing, en).cell } == ["14", "11/1", "leap 6/1", "14"])
        #expect(WorldClock.date(days[0], City("Asia/Shanghai", era: .chinese), en) == "11/14")
    }
    @Test func 月历() {
        var c = Calendar(identifier: .gregorian); c.timeZone = beijing; c.firstWeekday = 2; c.minimumDaysInFirstWeek = 4
        let m = MonthPage(at("2026-12-22T09:42:00Z"), calendar: c)
        #expect(m.year == 2026 && m.month == 12 && m.weeks.map(\.number) == [49, 50, 51, 52, 53] && m.weeks[0].days.map(\.number) == [30, 1, 2, 3, 4, 5, 6] && !m.weeks[0].days[0].inside)
        #expect(m.weeks.flatMap(\.days).filter(\.isToday).map(\.number) == [22])
        let next = MonthPage(at("2026-12-22T09:42:00Z"), move: 1, calendar: c); #expect(next.year == 2027 && next.month == 1 && next.weeks.flatMap(\.days).allSatisfy { !$0.isToday } && next.weeks.flatMap(\.days).filter(\.inside).count == 31)
        c.firstWeekday = 1; #expect(MonthPage(at("2026-12-22T09:42:00Z"), calendar: c).weeks[0].days[0].number == 29)
        // 1 月 31 日往后翻一个月，要落在 2 月
        #expect(MonthPage(at("2027-01-31T04:00:00Z"), move: 1, calendar: c).month == 2)
    }
}

@Suite struct 主时区 {
    fileprivate static func home(_ c: City?, _ cities: [City] = []) -> Settings { var s = Settings(); s.homeCity = c; s.cities = cities; return s }
    fileprivate static func zone(_ id: String) -> TimeZone { TimeZone(identifier: id)! }
    fileprivate static let la = "America/Los_Angeles", shanghai = City("Asia/Shanghai"), beijing = City("Asia/Shanghai", name: "北京")

    @Test func 主时区叫哪座城市_电脑在哪座() {
        let tokyo = City("Asia/Tokyo", era: .japanese), paris = City("Europe/Paris"), z = Self.zone("Asia/Shanghai"), home = Self.home, shanghai = Self.shanghai, beijing = Self.beijing
        // 跟着系统：加过同一个时区的就用那座，没有就是系统给的
        #expect(HomeZone.city(home(nil, []), home: z) == shanghai && HomeZone.city(home(nil, [tokyo, beijing, shanghai]), home: z) == beijing && HomeZone.here(home(nil, [tokyo]), system: z) == shanghai)
        // 定住：就是选的那座。加过同一座的，带着它挑的历法
        var s = home(City("Asia/Tokyo"), [beijing, tokyo]); #expect(HomeZone.city(s, home: tokyo.timeZone) == tokyo && HomeZone.here(s, system: z) == beijing); #expect(HomeZone.city(home(beijing, [shanghai]), home: z) == beijing && HomeZone.here(home(beijing, [shanghai]), system: z) == beijing, "同一个时区，两边叫一个名字")
        // 主时区那座排第一，存着的先后不动
        s.cities = [paris, beijing, tokyo]; #expect(HomeZone.order(s, home: tokyo.timeZone) == [tokyo, paris, beijing] && s.cities[0] == paris); s.homeCity = shanghai; #expect(HomeZone.order(s, home: z) == s.cities, "加的是北京，选的是上海，是两座"); s.homeCity = nil; #expect(HomeZone.order(s, home: z) == [beijing, paris, tokyo])
        // 同一个地方有新旧两个名字；不挨着哪座城市的，写差几小时
        let delhi = City("Asia/Kolkata", name: "新德里"); #expect(HomeZone.here(home(nil, [City("Asia/Colombo"), delhi]), system: Self.zone("Asia/Calcutta")) == delhi); #expect(WorldClock.name(HomeZone.city(home(nil, [City("Europe/London")]), home: Self.zone("UTC"))).hasPrefix("GMT"))
    }
    /// 平时显示、自己拼图标里的时间写哪儿的
    @Test func 时间写哪儿的_哪个时区_叫什么() throws {
        let home = Self.zone("Asia/Shanghai"), here = Self.zone(Self.la), s = Self.home(Self.beijing), sf = City(Self.la, name: "旧金山"), lost = City("没有/这儿", name: "这儿")
        func see(_ t: Town) -> String { t.zone(home: home, system: here).identifier + " " + t.name(s, home: home, system: here) }; func name(_ c: City) -> String { WorldClock.name(c) }
        #expect(see(.home) == "Asia/Shanghai " + name(Self.beijing) && see(.here) == Self.la + " " + name(City(Self.la)) && see(.city(sf)) == Self.la + " " + name(sf)); #expect(see(.city(lost)) == see(.home), "认不出来的按主时区")
        for t in [Town.home, .here, .city(City("Asia/Tokyo", era: .japanese))] { #expect(try JSONDecoder().decode(Town.self, from: JSONEncoder().encode(t)) == t) }; #expect(try JSONDecoder().decode([Town].self, from: Data(#"["以后才有的"]"#.utf8)) == [.home])
    }
    /// 只看那一刻的钟：北京和新加坡一样；凤凰城不拨夏令时，夏天和洛杉矶一样，冬天快一小时
    @Test func 两边的钟一不一样_看那一刻() {
        let winter = Date(timeIntervalSince1970: 1_798_012_800), summer = winter - 180 * 86_400, z = Self.zone; #expect(!HomeZone.isApart(at: winter, home: z("Asia/Singapore"), system: z("Asia/Shanghai")) && HomeZone.isApart(at: winter, home: z("Asia/Shanghai"), system: z(Self.la)))
        #expect(!HomeZone.isApart(at: summer, home: z("America/Phoenix"), system: z(Self.la)) && HomeZone.isApart(at: winter, home: z("America/Phoenix"), system: z(Self.la)))
    }
}

/// 换的是整个进程的时区，别的测试会跟着歪。平时跳过，另起一趟才跑
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["FP_ALONE"] == "1")) struct 主时区_单独跑 {
    @Test func 定住就不动_换回跟着系统还跟得上() {
        let t = Date(timeIntervalSince1970: 1_798_012_800)     // 上海 12 月 23 日 16 点，洛杉矶 0 点
        /// 说的、日历算的、写出来的，是不是都在这个时区
        func all(_ z: String) -> Bool {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm"; let hour = (z == 主时区.la ? 0 : z == "Asia/Shanghai" ? 16 : z == "Europe/London" ? 8 : 17)
            return HomeZone.now.identifier == z && Calendar.current.timeZone.identifier == z && Calendar.current.component(.hour, from: t) == hour && Format.clock(t) == "\(hour):00" && WorldClock.time(t, HomeZone.now, .h24) == "\(hour):00" && f.string(from: t) == String(format: "%02d:00", hour)
        }
        setenv("TZ", 主时区.la, 1); NSTimeZone.resetSystemTimeZone()
        var s = 主时区.home(nil), moved: [Bool] = []; #expect(!HomeZone.use(s) && all(主时区.la)); HomeZone.onMove { moved.append(HomeZone.use(s)) }
        func fly(_ z: String) { setenv("TZ", z, 1); NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil) }
        fly("Asia/Tokyo"); #expect(moved == [true] && all("Asia/Tokyo")); fly(主时区.la); #expect(moved == [true, true] && all(主时区.la))
        s.homeCity = 主时区.shanghai; #expect(HomeZone.use(s) && all("Asia/Shanghai") && HomeZone.system.identifier == 主时区.la); #expect(!HomeZone.use(s), "没变的不说变了")
        // 不写和谁比、在哪儿，就是和主时区比、在主时区
        let there = 主时区.zone(主时区.la), zh = Locale(identifier: "zh_CN"); #expect(HomeZone.isApart(at: t) && HomeZone.city(s) == 主时区.shanghai && HomeZone.here(s) == City(主时区.la)); #expect(WorldClock.minutes(there, at: t) == -16 * 60 && WorldClock.gap(there, at: t) == "慢 16 小时" && WorldClock.day(there, at: t - 3600) == -1)
        #expect(WorldClock.time(t) == WorldClock.time(t, 主时区.zone("Asia/Shanghai")) && WorldClock.amount(t) == WorldClock.amount(t, 主时区.zone("Asia/Shanghai"))); #expect(WorldClock.lunar(t + 9 * 3600).cell == WorldClock.lunar(t + 9 * 3600, 主时区.zone("Asia/Shanghai")).cell && WorldClock.lunar(t, HomeZone.now, zh).full == "十一月十五"); #expect(MonthPage(t + 9 * 3600).weeks.flatMap(\.days).filter(\.isToday).map(\.number) == [24])
        fly("Europe/London"); #expect(moved == [true, true, false] && all("Asia/Shanghai") && HomeZone.system.identifier == "Europe/London")
        s.homeCity = 主时区.beijing; #expect(HomeZone.use(s) && all("Asia/Shanghai"), "时区没换，叫法换了，写着上海的要重写")
        // 换回跟着系统：先是现在这个，电脑再走还跟得上
        s.homeCity = nil; #expect(HomeZone.use(s) && all("Europe/London") && !HomeZone.isApart(at: t)); fly("Asia/Tokyo"); #expect(moved.last == true && all("Asia/Tokyo")); fly(主时区.la); #expect(moved.last == true && all(主时区.la))
        // 时区认不出来的，照跟着系统
        HomeZone.use(主时区.home(主时区.shanghai)); HomeZone.use(主时区.home(City("没有/这儿"))); #expect(all(主时区.la))
    }
}

@Suite struct 存档 {
    @Test func 读不懂的只丢那一项() {
        let s = SettingsStore.decode(#"{"ballOn":true,"pace":"没有这一档","chartMinutes":5,"islandForm":{"radius":30,"base":10}}"#)
        #expect(s?.ballOn == true && s?.pace == .standard && s?.chartMinutes == 5 && s?.islandForm.radius == 30)
    }
    @Test func 新加的几类都存得下() {
        var s = Settings(); s.iconParts = [IconPart(.cpu, .cores), IconPart(.text, text: "CPU {CPU}")]; s.off = [.gpu]; s.keys["panel"] = HotKey(49, [.option], "空格"); s.watches = [Watch(.gpuTemperature, above: true, 70, minutes: 3)]; s.cities = [City("Asia/Tokyo", era: .chinese)]; s.lunar = false
        #expect(SettingsStore.encode(s).flatMap(SettingsStore.decode) == s && s.keys["panel"]?.signs == ["⌥", "Space"])
    }
    @Test func 单位能换() {
        #expect(Format.degree(43).text == "43°" && Format.net(1_500_000).text == "1.5 MB/s")
        #expect(Format.degree(43, fahrenheit: true).text == "109°" && Format.net(1_500_000, bits: true).text == "12 Mbps" && Format.net(10_000, bits: true).text == "80 Kbps")
    }
    @Test func 省一档() { #expect(Pace.live.lower == .standard && Pace.standard.lower == .save && Pace.save.lower == .save) }
}
