import AppKit
import Testing
@testable import Core
@testable import Detail
@testable import Kit

// MARK: 摆一张时钟

private func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
/// 某个时区的日历，默认周一开头、第一周至少四天，和定稿一样
private func calendar(_ zone: String, first: Int = 2, least: Int = 4) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: zone)!; c.firstWeekday = first; c.minimumDaysInFirstWeek = least; return c }
private let chinese = Locale(identifier: "zh-Hans_GB"), english = Locale(identifier: "en_US")
/// 定稿里那一刻：北京 2026 年 12 月 22 日 17:42
private let usual = date("2026-12-22T09:42:00Z")
private let four = [City("Asia/Shanghai", name: "北京"), City("Asia/Tokyo"), City("Europe/London"), City("America/New_York")]
/// 每种历法一个
private let eras = zip(["Asia/Shanghai", "Asia/Hong_Kong", "Asia/Riyadh", "Asia/Jerusalem", "Asia/Bangkok", "Asia/Tokyo"], City.Era.allCases).map { City($0, era: $1) }

private func set(_ cities: [City] = four, _ change: (inout Settings) -> Void = { _ in }) -> Settings { var s = Settings(); s.hours = .h24; s.cities = cities; change(&s); return s }
private func feed(_ t: Date) -> Feed { let f = Feed(); var s = Snapshot(); s.time = t; f.push(s); return f }
/// c 的时区是主时区；system 是电脑在哪，不写就和主时区一样
private func page(_ s: Settings = set(), at t: Date = usual, _ c: Calendar = calendar("Asia/Shanghai"), _ l: Locale = chinese, system: String? = nil, act: PanelActions = PanelActions(), room: CGFloat = PanelPage.usual) -> ClockPage { let p = ClockPage(feed: feed(t), ink: .light, act: act, settings: s, calendar: c, system: system.map { TimeZone(identifier: $0)! } ?? c.timeZone, locale: l); p.room = room; return p }
/// 主时区定在一座城市，电脑在另一处
private func apart(_ city: City, _ system: String, _ cities: [City] = Array(four.dropFirst()), at t: Date = usual, _ change: (inout Settings) -> Void = { _ in }, _ l: Locale = chinese) -> ClockPage { page(set(cities) { $0.homeCity = city; change(&$0) }, at: t, calendar(city.zone), l, system: system) }

/// 会念的每一块念什么
private func spoken(_ v: NSView) -> [String] { find(v, Spoken.self).filter { $0.isAccessibilityElement() }.map(\.words) }
/// 几个城市各写着什么：名字 几点 差多少
private func rows(_ p: NSView) -> [String] { find(find(p, Cities.self)[0], Spoken.self).map(\.words) }
/// 月历上写着几月。后面几个 Head 是第几周
private func title(_ p: NSView) -> String { find(p, Month.self)[0].subviews.lazy.compactMap { ($0 as? Head)?.shown }.first ?? "" }
private func days(_ p: NSView) -> [Month.Day] { find(p, Month.self)[0].subviews.compactMap { $0 as? Month.Day } }
/// 一行一行地念
private func week(_ p: NSView, _ i: Int) -> [String] { days(p)[i * 7..<i * 7 + 7].map { $0.accessibilityLabel()! } }
/// 念着这一句的那格
private func day(_ p: NSView, _ s: String) -> Month.Day { days(p).first { $0.accessibilityLabel()!.contains(s) }! }
/// “各地”那一行写着什么
private func over(_ p: NSView) -> String { find(p, Section.self)[0].subviews.compactMap { ($0 as? Head)?.shown }.joined().trimmingCharacters(in: .whitespacesAndNewlines) }
/// 钟走到这一刻
private func turn(_ p: ClockPage, _ t: String) { var s = Snapshot(); s.time = date(t); p.feed.push(s); p.refresh(p.feed) }
/// 一个从不显示的窗口
private func window(_ v: NSView) -> NSWindow { let w = NSWindow(contentRect: v.bounds, styleMask: [.borderless], backing: .buffered, defer: true); w.isReleasedWhenClosed = false; return w }
private func key(_ code: UInt16) -> NSEvent { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)! }

/// 城市再怪、字再长、哪种写法、哪天，都要摆得下
private let odd: [(String, Settings, Date, Calendar, Locale)] = [
    ("定稿", set(), usual, calendar("Asia/Shanghai"), chinese), ("没加城市", set([]), usual, calendar("Asia/Shanghai"), chinese),
    ("12 小时制带秒", set { $0.hours = .h12; $0.clockSeconds = true }, date("2026-12-22T04:59:59Z"), calendar("Asia/Shanghai"), chinese),
    ("都不写", set { $0.lunar = false; $0.weekNumbers = false }, usual, calendar("Asia/Shanghai"), chinese),
    ("英文", set { $0.hours = .h12; $0.clockSeconds = true }, usual, calendar("America/Los_Angeles", first: 1, least: 1), english),
    ("各种历法", set(eras), usual, calendar("Asia/Shanghai"), chinese),
    ("名字长", set([City("America/Argentina/Buenos_Aires", era: .islamic), City("Europe/Berlin", name: "一个自己起的特别特别特别长的名字", era: .japanese)]) { $0.hours = .h12 }, usual, calendar("Asia/Shanghai"), chinese),
    ("差一整天", set(["Asia/Kolkata", "Asia/Kathmandu", "Australia/Lord_Howe", "Pacific/Kiritimati", "Pacific/Honolulu"].map { City($0) }), usual, calendar("Pacific/Honolulu"), chinese),
    ("23 小时的一天", set(), date("2027-03-14T20:00:00Z"), calendar("America/New_York"), chinese), ("25 小时的一天", set(), date("2026-11-01T20:00:00Z"), calendar("America/New_York"), chinese),
    ("没有城市的时区", set(), usual, calendar("GMT"), chinese),
    ("电脑在别处", set { $0.homeCity = City("Asia/Shanghai"); $0.hours = .h12; $0.clockSeconds = true }, usual, calendar("Asia/Shanghai"), chinese),
]
private let away = "America/Los_Angeles"

// MARK: 测试

@Suite(.serialized) struct 时钟 {
    @Test func 和定稿写的一样() {
        let p = page(); #expect(p.frame.size == CGSize(width: 400, height: 675) && p.needs.isEmpty)
        #expect(rows(p) == ["北京 17:42 主时区", "东京 18:42 快 1 小时", "伦敦 9:42 慢 8 小时", "纽约 4:42 慢 13 小时"])
        #expect(spoken(p).contains("17:42 北京\n12 月 22 日 星期二 农历十一月十四") && title(p) == "2026 年 12 月" && over(p) == "各地 鼠标悬停查看各地对应时间")
        #expect(days(p).count == 42 && spoken(p).filter { $0.hasPrefix("第") } == [49, 50, 51, 52, 53, 1].map { "第 \($0) 周" })
        #expect(week(p, 3)[0...2] == ["2026 年 12 月 21 日 星期一，农历十一月十三", "2026 年 12 月 22 日 星期二，农历十一月十四，今天", "2026 年 12 月 23 日 星期三，农历十一月十五"] && week(p, 5)[0] == "2027 年 1 月 4 日 星期一，农历十一月廿七")
        // 初一写月名
        #expect(seen(p).contains { $0.text == "十一月" } && seen(p).contains { $0.text == "三十" })
    }
    @Test func 各种情况都摆得下() {
        for (name, s, t, c, l) in odd { for system in [nil, away] { for picks in [false, true] {
            func look(_ l: Locale, _ name: String) { let p = page(s, at: t, c, l, system: system); if picks { days(p)[41].onPress?() }; fits(p, "\(name) \(system ?? "") \(picks)") }
            look(l, name); inEnglish { look(english, name + "，英文") }
        } } }
    }
    /// 面板给多高就多高。月历占满剩下的，不够了先是城市那块自己滚，再不够整块一起滚，城市就全列出来
    @Test func 给多高就多高() {
        let zones = ["Asia/Shanghai", "Asia/Tokyo", "Europe/London", "America/New_York", "Asia/Kolkata", "Asia/Kathmandu", "Australia/Lord_Howe", "Pacific/Kiritimati", "Pacific/Honolulu", "Asia/Singapore", "Europe/Paris", "America/Los_Angeles"]
        for n in [0, 1, 2, 4, 5, 8, 12] { for moon in [true, false] { for room in stride(from: 340.0, through: 960, by: 20) {
            let name = "\(n) 个城市，\(moon ? "有" : "没有")农历，\(room)", p = page(set(zones.prefix(n).map { City($0) }) { $0.lunar = moon }, room: room), floor = find(p, Floor.self)[0], cities = find(p, Cities.self)[0], month = find(p, Month.self)[0], count = max(1, n)
            #expect(p.frame.height == room && rows(p).count == count && days(p).count == 42, "\(name)"); fits(p, name)
            // 露着的：全列出来，或者至少两行、最多五行出头
            let high = cities.frame.height; #expect(high == CGFloat(count) * 44 || cities.reel != nil && high >= 88 && high <= 234 && cities.reel!.frame.height == high, "\(name)"); #expect(floor.reel == nil || cities.reel == nil, "\(name)：别滚动框里再套一个")
            // 六行一样高，垫到底；太高了一行最高 60，不拉得更开
            let top = (0..<6).map { days(p)[$0 * 7].frame.minY }, line = zip(top.dropFirst(), top).map(-), foot = floor.frame.minY + floor.stack.frame.minY + month.frame.maxY; #expect(line.max()! - line.min()! <= 1 && line.min()! >= (moon ? 36 : 28) && line.max()! <= 60 && days(p)[41].frame.maxY <= month.frame.height + 0.5 && days(p).allSatisfy { $0.frame.height == days(p)[0].frame.height && $0.frame.height <= 40 }, "\(name) \(line)"); if floor.reel == nil { #expect(abs(foot - room + 14) < 0.01, "\(name) \(foot)") }
        } } }
        // 平时这么高，加八个城市也不用整块滚
        #expect(find(page(set(zones.prefix(8).map { City($0) })), Floor.self)[0].reel == nil && find(page(), Cities.self)[0].reel == nil)
    }
    /// 城市那块滚着的时候，停在哪一格照样换得对
    @Test func 城市滚下去也停得准() {
        let zones = ["Asia/Shanghai", "Asia/Tokyo", "Europe/London", "America/New_York", "Asia/Kolkata", "Asia/Kathmandu", "Pacific/Honolulu", "Asia/Singapore"], p = page(set(zones.map { City($0) })), c = find(p, Cities.self)[0], w = window(p); w.contentView = p; defer { w.contentView = nil }
        let scroll = find(c, NSScrollView.self)[0], list = scroll.documentView!; list.scroll(NSPoint(x: 0, y: 1000)); #expect(list.visibleRect.maxY == list.bounds.maxY && scroll.contentView.bounds.minY > 100)
        // 最下面一行的格子，画面上离这一块的底边 44 - 33，加滚动框底下留的空
        let foot = list.frame.height - 8 * 44, at = c.convert(NSPoint(x: 302, y: c.bounds.height - foot - 11), to: nil); c.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: at, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!); #expect(rows(p)[0] == "上海 20:00 主时区" && rows(p)[7] == "新加坡 20:00 时间相同")
    }
    /// 数、条都落在整点上，1 倍的屏幕才不发虚
    @Test func 每一格都在整点上() {
        for (name, s, t, c, l) in odd {
            each(page(s, at: t, c, l)) { x, at in if !(x is TextLine), !(x is Shape), x.backgroundColor != nil { #expect(at.x == at.x.rounded() && at.y == at.y.rounded() && x.bounds.width == x.bounds.width.rounded(), "\(name) \(at)") } }
        }
    }
    @Test func 时差() {
        let far = set(["Asia/Kolkata", "Asia/Kathmandu", "Australia/Lord_Howe", "Pacific/Kiritimati", "Pacific/Honolulu", "Asia/Singapore"].map { City($0) })
        #expect(rows(page(far)) == ["上海 17:42 主时区", "加尔各答 15:12 慢 2 小时 30 分", "加德满都 15:27 慢 2 小时 15 分", "豪勋爵岛 20:42 快 3 小时", "基里地马地岛 23:42 快 6 小时", "檀香山 23:42 慢 18 小时，昨天", "新加坡 17:42 时间相同"])
        #expect(rows(page(set([City("Asia/Tokyo")]), at: date("2026-12-22T15:30:00Z"))).last == "东京 0:30 快 1 小时，明天")
        inEnglish { #expect(rows(page(far, at: usual, calendar("Asia/Shanghai"), english))[5] == "Honolulu 23:42 18h behind, yesterday") }
    }
    @Test func 历法写上名字() {
        #expect(rows(page(set(eras))) == ["上海 17:42 主时区", "香港 17:42 时间相同，农历十一月十四", "利雅得 12:42 慢 5 小时，伊斯兰历 7 月 13 日", "耶路撒冷 11:42 慢 6 小时，希伯来历 4 月 12 日", "曼谷 16:42 慢 1 小时，佛历 2569 年 12 月 22 日", "东京 18:42 快 1 小时，令和 8 年 12 月 22 日"])
    }
    @Test func 主时区叫什么() {
        func names(_ c: [City], _ zone: String) -> [String] { rows(page(set(c), calendar(zone))).map { String($0.split(separator: " ")[0]) } }
        #expect(names([], "Asia/Shanghai") == ["上海"] && names([City("Asia/Tokyo"), City("Asia/Shanghai", name: "深圳")], "Asia/Shanghai") == ["深圳", "东京"])
        // 加了两个同一时区的，第一个当主时区，另一个照列
        #expect(names([City("America/Los_Angeles", name: "旧金山"), City("America/Los_Angeles", name: "西雅图")], "America/Los_Angeles") == ["旧金山", "西雅图"])
        #expect(names([], "GMT") == ["GMT+0"] && names([], "Etc/GMT+8") == ["GMT-8"])
        let p = page(set([])); #expect(rows(p) == ["上海 17:42 主时区"] && says(p, "添加城市") && !says(p, "别处几点"))
    }
    /// 主时区总在第一行，没加过也列；电脑所在的没加过排第二，加过的留在原来的地方。两边的钟一样就不标“本机”
    @Test func 主时区和电脑不一样() {
        let shanghai = City("Asia/Shanghai"), seattle = City(away, name: "西雅图")
        #expect(rows(apart(shanghai, away)) == ["上海 17:42 主时区", "洛杉矶 1:42 本机，慢 16 小时", "东京 18:42 快 1 小时", "伦敦 9:42 慢 8 小时", "纽约 4:42 慢 13 小时"])
        #expect(rows(apart(shanghai, away, [City("Asia/Tokyo"), seattle, shanghai])) == ["上海 17:42 主时区", "东京 18:42 快 1 小时", "西雅图 1:42 本机，慢 16 小时"])
        // 定在同一个时区的另一座城市、钟一样的另一个时区，都不算不一样
        #expect(rows(apart(shanghai, "Asia/Shanghai", [City("Asia/Shanghai", name: "北京")])) == ["上海 17:42 主时区", "北京 17:42 时间相同"] && rows(apart(shanghai, "Asia/Singapore", [])) == ["上海 17:42 主时区"])
        // 大钟、日期、月历的今天都是主时区的：北京已经 23 日，电脑那边还是 22 日
        let p = apart(shanghai, away, at: date("2026-12-22T17:00:00Z")); #expect(spoken(p)[1].hasPrefix("1:00 上海\n12 月 23 日 星期三") && day(p, "12 月 23 日").isToday && rows(p)[1] == "洛杉矶 9:00 本机，慢 16 小时，昨天")
        inEnglish { #expect(rows(apart(shanghai, away, [], { _ in }, english)) == ["Shanghai 17:42 Home", "Los Angeles 1:42 This Mac, 16h behind"]) }
    }
    /// 圣诞前后丹佛和凤凰城的钟一样，三月丹佛拨快一小时就不一样了：开着的时候当场多出“本机”那一行，外框和月历的底都不动
    @Test func 开着的时候两边的钟从一样变成不一样() {
        let p = apart(City("America/Phoenix"), "America/Denver", [City("Asia/Tokyo")], at: date("2027-03-14T08:58:00Z")), foot = days(p)[41].convert(NSPoint.zero, to: p); #expect(rows(p) == ["凤凰城 1:58 主时区", "东京 17:58 快 16 小时"])
        turn(p, "2027-03-14T09:01:00Z"); #expect(rows(p) == ["凤凰城 2:01 主时区", "丹佛 3:01 本机，快 1 小时", "东京 18:01 快 16 小时"] && p.frame.height == 675 && abs(days(p)[41].convert(NSPoint.zero, to: p).y - foot.y) <= 5); fits(p, "多出一行")
    }
    @Test func 写法照设置() {
        let p = page(set { $0.hours = .h12; $0.clockSeconds = true }, at: date("2026-12-22T04:05:09Z"))
        #expect(spoken(p).contains { $0.hasPrefix("12:05:09 下午 北京\n") } && rows(p)[3] == "纽约 11:05 下午 慢 13 小时，昨天")
        let q = page(set { $0.lunar = false; $0.weekNumbers = false }); #expect(!says(q, "农历") && !says(q, "十四") && !seen(q).contains { $0.text == "周" || $0.text == "52" } && week(q, 3)[0...1] == ["2026 年 12 月 21 日 星期一", "2026 年 12 月 22 日 星期二，今天"] && !spoken(q).contains { $0.hasPrefix("第") })
        // 没选过农历的：中文界面写，别的不写；选了就照选的
        inEnglish { #expect(!says(page(set(), at: usual, calendar("Asia/Shanghai"), english), "Lunar") && says(page(set { $0.lunar = true }, at: usual, calendar("Asia/Shanghai"), english), "Lunar 11/14")) }
        #expect(title(page(set(), at: usual, calendar("Asia/Shanghai"), english)) == "December 2026" && rows(page(set(), at: usual, calendar("Asia/Shanghai"), english))[3].hasPrefix("New York 4:42"))
    }
    /// 英文界面里开了农历，写数，不写汉字。读屏软件念到时说明是农历，不然两个数挨着
    @Test func 英文的农历写数() {
        inEnglish {
            let c = calendar("Asia/Shanghai"), p = page(set(eras) { $0.lunar = true }, at: usual, c, english), leap = page(set { $0.lunar = true }, at: date("2025-07-25T02:00:00Z"), c, english)
            #expect(rows(p)[1].hasPrefix("Hong Kong 17:42 ") && rows(p)[1].hasSuffix(", Lunar 11/14") && week(p, 3)[1] == "Tuesday, Dec 22, 2026, Lunar 11/14, Today" && seen(p).contains { $0.text == "11/1" })
            #expect(says(leap, "Lunar leap 6/1") && seen(leap).contains { $0.text == "leap 6/1" }); fits(p, "英文农历"); fits(leap, "英文闰月")
            for q in [p, leap] { #expect(!(seen(q).map(\.text) + spoken(q) + days(q).map { $0.accessibilityLabel()! }).joined().contains(#/\p{Han}/#)) }
        }
    }
    /// 系统里选了佛历、伊斯兰历的人，月历还是按公历排
    @Test func 系统用别的历法也不乱() {
        var c = Calendar(identifier: .buddhist); c.timeZone = TimeZone(identifier: "Asia/Bangkok")!; c.firstWeekday = 1
        let p = page(set(), at: usual, c); #expect(title(p) == "2026 年 12 月" && week(p, 0)[0] == "2026 年 11 月 29 日 星期日，农历十月廿一" && spoken(p).contains { $0.contains("12 月 22 日 星期二") })
    }
}

@Suite(.serialized) struct 昼夜 {
    @Test func 夏令时那天少一格多一格() {
        func hours(_ t: String, _ z: String) -> Hours { Hours(date(t), TimeZone(identifier: z)!) }
        #expect(hours("2026-12-22T09:42:00Z", "Asia/Shanghai").count == 24 && hours("2027-03-14T20:00:00Z", "America/New_York").count == 23 && hours("2026-11-01T20:00:00Z", "America/New_York").count == 25)
        // 只拨半小时的，最后一格短一半
        #expect(hours("2026-10-04T02:00:00Z", "Australia/Lord_Howe").count == 24 && hours("2027-04-04T02:00:00Z", "Australia/Lord_Howe").count == 25)
        for h in [hours("2026-12-22T09:42:00Z", "Asia/Shanghai"), hours("2027-03-14T20:00:00Z", "America/New_York"), hours("2026-11-01T20:00:00Z", "America/New_York"), hours("2026-10-04T02:00:00Z", "Australia/Lord_Howe")] {
            // 一格挨一格，正好排满 360，每一格里头都认得出是它自己
            #expect(h.left(0) == 0 && h.left(h.count) == 361); for i in 0..<h.count { let w = h.left(i + 1) - 1 - h.left(i); #expect(w >= 6 && w <= 16 && h.cell(h.left(i)) == i && h.cell(h.left(i) + w) == i && h.has(h.time(i))) }
        }
    }
    @Test func 停在哪一格就换成那一刻_移开就变回来() {
        let p = page(), c = find(p, Cities.self)[0], was = rows(p), top = spoken(p)[1]
        c.point(CGPoint(x: 302, y: 33)); #expect(rows(p) == ["北京 20:00 主时区", "东京 21:00 快 1 小时", "伦敦 12:00 慢 8 小时", "纽约 7:00 慢 13 小时"] && spoken(p)[1] == top)
        // 停在哪一行都一样；只认格子，不认上面的字
        c.point(CGPoint(x: 302, y: 44 * 3 + 33)); #expect(rows(p)[0] == "北京 20:00 主时区"); c.point(CGPoint(x: 302, y: 12)); #expect(rows(p) == was)
        c.point(CGPoint(x: 2, y: 33)); #expect(rows(p)[2] == "伦敦 16:00 慢 8 小时，昨天"); c.point(nil); #expect(rows(p) == was)
        // 夏令时开始那天，2 点跳到 3 点，前后和北京差得也不一样
        let q = page(set(), at: date("2027-03-14T20:00:00Z"), calendar("America/New_York")), d = find(q, Cities.self)[0], h = Hours(date("2027-03-14T20:00:00Z"), TimeZone(identifier: "America/New_York")!)
        d.point(CGPoint(x: h.left(1) + 3, y: 33)); #expect(rows(q)[0] == "纽约 1:00 主时区" && rows(q)[1] == "北京 14:00 快 13 小时"); d.point(CGPoint(x: h.left(2) + 3, y: 33)); #expect(rows(q)[0] == "纽约 3:00 主时区" && rows(q)[1] == "北京 15:00 快 12 小时")
    }
}

@Suite(.serialized) struct 月历 {
    /// 一直六行，翻到哪个月格子都不动，按钮不会从鼠标底下跑掉
    @Test func 翻月和回今天() throws {
        let p = page(), next = try #require(button(p, "下个月")), back = try #require(button(p, "上个月")), home = try #require(button(p, "回今天")), at = days(p).map(\.frame); var told = 0; p.onResize = { told += 1 }
        #expect(home.isHidden && at.count == 42)
        next.onPress?(); #expect(title(p) == "2027 年 1 月" && !home.isHidden && !days(p).contains(where: \.isToday))
        for _ in 0..<4 { next.onPress?() }; #expect(title(p) == "2027 年 5 月" && days(p).map(\.frame) == at)
        // 五月有六行；四月只有五行，多的一行写五月的
        back.onPress?(); #expect(title(p) == "2027 年 4 月" && days(p).map(\.frame) == at && week(p, 4)[5].contains("5 月 1 日") && week(p, 5)[0].contains("5 月 3 日"))
        home.onPress?(); #expect(title(p) == "2026 年 12 月" && home.isHidden && days(p).map(\.frame) == at && told == 0 && p.frame.height == 675 && day(p, "12 月 22 日").isToday)
    }
    /// 不是这个月的日子浅一档，还是看得清的那种浅。选中的描一圈蓝，今天实心
    @Test func 别的月的日子写浅一档() {
        let p = page(); day(p, "12 月 30 日").onPress?()
        func look(_ s: String) -> (tone: CGColor?, back: CGColor?, ring: CGFloat) {
            let l = day(p, s).layer!.sublayers!, t = l.lazy.compactMap { $0 as? TextLine }.first!; return ((Swift.Mirror(reflecting: t).children.first { $0.label == "runs" }!.value as! [TextLine.Run])[0].color, l[0].backgroundColor, l[0].borderWidth)
        }
        #expect(look("11 月 30 日") == (Ink.light.ink2, nil, 0) && look("12 月 1 日") == (Ink.light.ink, nil, 0) && look("12 月 22 日") == (Ink.light.paper, Ink.light.accent, 0) && look("12 月 30 日") == (Ink.light.ink, nil, 2) && look("1 月 4 日") == (Ink.light.ink2, nil, 0))
        #expect(days(p).filter { $0.isAccessibilitySelected() }.count == 1 && day(p, "12 月 30 日").isAccessibilitySelected())
    }
    /// 二月从周一开始时正好四行，补一整行也不能重
    @Test func 翻多远都接得上() {
        for (first, least) in [(1, 1), (2, 4), (7, 1)] {
            let m = find(page(set(), at: usual, calendar("Asia/Shanghai", first: first, least: least)), Month.self)[0]; var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
            for step in [1, -1] { for _ in 0..<30 { m.flip(step); let all = days(m).map(\.date); #expect(all.count == 42 && zip(all, all.dropFirst()).allSatisfy { c.date(byAdding: .day, value: 1, to: $0) == $1 }, "\(first) \(all)") } }
        }
    }
    /// 定稿里的例子：西雅图看上海，冬天快 16 小时，三月十八快 15 小时
    @Test func 点一天看那天各地几点() throws {
        let p = apart(City(away, name: "西雅图"), away, [City("Asia/Shanghai"), City("Europe/London"), City("America/Phoenix")]), next = try #require(button(p, "下个月")), was = rows(p), lead = spoken(p)[1]
        #expect(was == ["西雅图 1:42 主时区", "上海 17:42 快 16 小时", "伦敦 9:42 快 8 小时", "凤凰城 2:42 快 1 小时"]); let at = days(p).map(\.frame), list = find(p, Cities.self)[0], place = list.convert(NSPoint.zero, to: p)
        for _ in 0..<3 { next.onPress?() }; #expect(rows(p) == was); day(p, "3 月 18 日").onPress?()
        let then = ["西雅图 1:42 主时区", "上海 16:42 快 15 小时，18 日", "伦敦 8:42 快 7 小时，18 日", "凤凰城 1:42 时间相同，18 日"]; #expect(over(p) == "3 月 18 日 星期四 86 天后的各地时间" && rows(p) == then && spoken(p)[1] == lead)
        // 停在格子上照样看那天别的钟点，移开回到同一钟点
        list.point(CGPoint(x: Hours(date("2027-03-18T12:00:00Z"), TimeZone(identifier: away)!).left(20) + 3, y: 33)); #expect(rows(p)[1] == "上海 11:00 快 15 小时，19 日"); list.point(nil); #expect(rows(p) == then)
        // 外框、上面那块、月历都没动；翻到别的月还留着
        #expect(p.frame.height == 675 && days(p).map(\.frame) == at && list.convert(NSPoint.zero, to: p) == place && title(p) == "2027 年 3 月"); next.onPress?(); #expect(rows(p) == then && !days(p).contains(where: \.isPicked)); button(p, "上个月")?.onPress?(); #expect(day(p, "3 月 18 日").isPicked)
        // 再点一次、点今天、点“回今天”，都回到现在
        day(p, "3 月 18 日").onPress?(); #expect(rows(p) == was && over(p).hasPrefix("各地") && title(p) == "2027 年 3 月")
        day(p, "3 月 1 日").onPress?(); let home = try #require(button(p, "回今天")); home.onPress?(); #expect(rows(p) == was && title(p) == "2026 年 12 月" && home.isHidden)
        // 前后两个月的日子也能点，不跟着翻；过去的写几天前
        day(p, "1 月 9 日").onPress?(); #expect(over(p) == "1 月 9 日 星期六 18 天后的各地时间" && title(p) == "2026 年 12 月" && !home.isHidden); day(p, "12 月 1 日").onPress?(); #expect(over(p) == "12 月 1 日 星期二 21 天前的各地时间"); day(p, "12 月 22 日").onPress?(); #expect(rows(p) == was && home.isHidden)
    }
    /// 开着不关过了半夜：选中的那天从“1 天后”变成今天，就是现在；再往后的一天天近，过去的一天天远
    @Test func 选着一天过了半夜() {
        func open(_ s: String) -> ClockPage { let p = page(at: date("2026-12-22T15:59:00Z")); day(p, s).onPress?(); return p }
        let next = open("12 月 23 日"); #expect(rows(next)[1] == "东京 0:59 快 1 小时，24 日" && over(next).contains("1 天后")); turn(next, "2026-12-22T16:00:00Z"); #expect(rows(next)[1] == "东京 1:00 快 1 小时" && over(next).hasPrefix("各地") && !days(next).contains(where: \.isPicked) && day(next, "12 月 23 日").isToday)
        let late = open("12 月 25 日"); turn(late, "2026-12-22T16:00:00Z"); #expect(over(late).contains("2 天后") && rows(late)[0] == "北京 0:00 主时区"); turn(late, "2026-12-25T16:00:00Z"); #expect(over(late).contains("1 天前") && day(late, "12 月 25 日").isPicked)
        let past = open("12 月 21 日"); turn(past, "2026-12-22T16:00:00Z"); #expect(over(past).contains("2 天前"))
    }
    /// 夏令时：那天没有的钟点往后挪到有的；从零点跳起的地方，那天从 1 点开始，数日子、挪格子都不能错
    @Test func 选到夏令时那天() {
        let p = page(set(), at: date("2027-03-10T07:30:00Z"), calendar("America/New_York")); day(p, "3 月 14 日").onPress?(); #expect(rows(p)[0] == "纽约 3:30 主时区" && over(p).contains("4 天后"))
        var c = calendar("Africa/Cairo"); c.firstWeekday = 1; let q = page(set([]), at: date("2027-04-28T09:00:00Z"), c); let d = day(q, "4 月 30 日"); d.onPress?(); #expect(d.isPicked && over(q).contains("2 天后") && rows(q)[0] == "开罗 11:00 主时区")
        let r = page(set([]), at: date("2027-04-30T09:00:00Z"), c); #expect(day(r, "4 月 30 日").isToday); day(r, "5 月 1 日").onPress?(); #expect(over(r).contains("1 天后"))
    }
    /// Esc 归面板收，它先来问页：答 true 就停在这儿，答 false 才退回主页
    @Test func 选着一天_第一下Esc只取消选中_第二下才退() {
        let p = page(), was = rows(p); #expect(!p.dismiss(), "没选着的，一下就退"); button(p, "下个月")?.onPress?(); day(p, "1 月 20 日").onPress?(); #expect(rows(p) != was)
        #expect(p.dismiss() && rows(p) == was && over(p).hasPrefix("各地") && !days(p).contains(where: \.isPicked) && title(p) == "2027 年 1 月", "只取消选中，不翻回去"); #expect(!p.dismiss())
    }
    /// 正在拆的页只忘掉选中的，不重画；再摆出来是现在
    @Test func 拆页时不重画() {
        let p = page(), was = rows(p), box = Box(400, 700); box.addSubview(p); day(p, "12 月 30 日").onPress?(); let then = rows(p); p.removeFromSuperview()
        #expect(find(p, Month.self)[0].picked == nil && rows(p) == then && day(p, "12 月 30 日").isPicked && !p.dismiss()); box.addSubview(p); p.refresh(p.feed); #expect(rows(p) == was && !days(p).contains(where: \.isPicked) && day(p, "12 月 22 日").isToday)
    }
    /// 打开了全键盘控制的人：按方向键就进月历，先停在今天；走出这个月跟着翻，回车、空格选，Esc 先取消再退
    @Test func 键盘能走() throws {
        _ = NSApplication.shared; let m = try #require(class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.isFullKeyboardAccessEnabled))), old = method_getImplementation(m)
        method_setImplementation(m, imp_implementationWithBlock({ _ in true } as @convention(block) (AnyObject) -> Bool)); defer { method_setImplementation(m, old) }
        let p = page(), w = window(p); w.contentView = p; defer { w.contentView = nil }; #expect(w.firstResponder === p)
        func on() -> String { (w.firstResponder as? Month.Day)?.accessibilityLabel() ?? "不在格子上" }
        // 只有一格走得到，不用按 42 下 Tab
        #expect(days(p).filter(\.acceptsFirstResponder).count == 1); w.sendEvent(key(124)); #expect(on().contains("12 月 22 日")); w.sendEvent(key(124)); w.sendEvent(key(125)); #expect(on().contains("12 月 30 日") && title(p) == "2026 年 12 月")
        w.sendEvent(key(125)); #expect(on().contains("2027 年 1 月 6 日") && title(p) == "2027 年 1 月" && days(p).filter(\.acceptsFirstResponder).count == 1); w.sendEvent(key(36)); #expect(over(p).hasPrefix("1 月 6 日 星期三 15 天后") && on().contains("1 月 6 日"))
        w.sendEvent(key(126)); w.sendEvent(key(123)); #expect(on().contains("12 月 29 日") && title(p) == "2026 年 12 月" && over(p).hasPrefix("1 月 6 日")); w.sendEvent(key(49)); #expect(over(p).hasPrefix("12 月 29 日"))
        // Esc 归面板收，它先来问页：有选中的就只取消选中
        #expect(p.dismiss() && over(p).hasPrefix("各地") && on().contains("12 月 29 日") && !p.dismiss())
        let home = try #require(button(p, "回今天")); day(p, "12 月 29 日").onPress?(); #expect(w.makeFirstResponder(home)); w.sendEvent(key(49)); #expect(home.isHidden && on().contains("今天"))
        // 带着 ⌘ 的不是给它的
        w.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 124)!); #expect(on().contains("今天"))
    }
    @Test func 鼠标停上去有反应_按下去才选() throws {
        let p = page(), d = day(p, "12 月 30 日"), w = window(p); w.contentView = p; defer { w.contentView = nil }; let shade = d.layer!.sublayers![1]
        func mouse(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: d.convert(NSPoint(x: 9, y: 9), to: nil), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        #expect(shade.opacity == 0); d.over(true); #expect(shade.opacity > 0); d.over(false); d.mouseDown(with: mouse(.leftMouseDown)); #expect(!d.isPicked); d.mouseUp(with: mouse(.leftMouseUp)); #expect(d.isPicked && over(p).hasPrefix("12 月 30 日"))
        #expect(d.accessibilityPerformPress() && !d.isPicked)
    }
    @Test func 过了零点今天那格跟着走() {
        let p = page(at: date("2026-12-22T15:59:00Z")); #expect(days(p).filter(\.isToday).map(\.date) == [date("2026-12-21T16:00:00Z")]); turn(p, "2026-12-22T16:00:00Z")
        #expect(days(p).filter(\.isToday).map(\.date) == [date("2026-12-22T16:00:00Z")] && rows(p)[0] == "北京 0:00 主时区" && spoken(p).contains { $0.contains("12 月 23 日 星期三") })
    }
}

@Suite(.serialized) struct 时钟走不走 {
    /// 什么都没变就一笔不画；写秒的，过一秒只画开头那几个数
    @Test func 只画变了的字() {
        func changed(_ s: Settings, _ later: TimeInterval) -> [String] {
            let p = page(s); each(p) { l, _ in l.displayIfNeeded(); l.removeAllAnimations() }; var n = Snapshot(); n.time = usual.addingTimeInterval(later); p.feed.push(n); p.refresh(p.feed)
            var out: [String] = []; each(p) { l, at in if l.needsDisplay() || !(l.animationKeys() ?? []).isEmpty { out.append(l is TextLine ? at.y < 100 ? "开头" : "各地" : "\(type(of: l)) \(at)") } }; return out
        }
        #expect(changed(set(), 0).isEmpty && changed(set(), 1).isEmpty && changed(set { $0.clockSeconds = true }, 1) == ["开头"])
        // 过一分钟：开头和四个城市的几点。竖线只是挪一下，不用重画
        #expect(changed(set(), 60) == ["开头", "各地", "各地", "各地", "各地"])
    }
    @Test func 自己对着整秒走_拿下来就停() async throws {
        let from = Date(), p = page(set { $0.clockSeconds = true }), w = window(p)
        func now() -> String { spoken(p)[1].components(separatedBy: " ")[0] }
        // 没人送新的来，它自己也走
        #expect(now() == "17:42:00"); w.contentView = p; for _ in 0..<200 where now() == "17:42:00" { try await Task.sleep(for: .milliseconds(100)) }
        // 机器忙的时候醒得晚，几秒都算对，只是不能比真的走过的还多
        let on = now(); #expect(on > "17:42:00" && on <= String(format: "17:42:%02.0f", min(59, Date().timeIntervalSince(from).rounded(.up))))
        p.feed.dark = true; try await Task.sleep(for: .seconds(1.1)); #expect(now() == on); p.feed.dark = false
        w.contentView = nil; let off = now(); try await Task.sleep(for: .seconds(1.1)); #expect(now() == off)
    }
    /// 点了“暂停”，采集不再送来，时钟照样是对的
    @Test func 暂停以后照系统的钟走() {
        let old = Date(timeIntervalSinceNow: -7200), p = page(set { $0.paused = true }, at: old, .current); #expect(rows(p)[0].contains(WorldClock.time(Date(), .current, .h24)) || rows(p)[0].contains(WorldClock.time(Date(timeIntervalSinceNow: -2), .current, .h24)))
    }
    /// 送来的那一刻早点晚点，都不算数
    @Test func 早送晚送都照系统的钟走() {
        func at(_ s: TimeInterval) -> String { WorldClock.time(Date(timeIntervalSinceNow: s), .current, .h24) }
        for sent in [0.0, 95, -95, -300] { let old = at(0), row = rows(page(at: Date(timeIntervalSinceNow: sent), .current))[0]; #expect(row.contains(old) || row.contains(at(0)), "\(sent) \(row)") }
    }
    @Test func 关掉就放掉() {
        struct Weak { weak var it: NSView? }; var all: [Weak] = []; func note(_ v: NSView) { all.append(Weak(it: v)); v.subviews.forEach(note) }
        autoreleasepool {
            let p = page(set { $0.clockSeconds = true }), w = window(p); w.contentView = p
            button(p, "下个月")?.onPress?(); days(p)[20].onPress?(); find(p, Cities.self)[0].point(CGPoint(x: 100, y: 33)); p.refresh(p.feed); note(p); w.contentView = nil
        }
        #expect(all.count > 15 && all.compactMap(\.it).isEmpty)
    }
    @Test func 左上回面板_右上去设置() { var back = 0, went: [WindowPage] = [], act = PanelActions(); act.back = { back += 1 }; act.open = { p, _ in went.append(p) }; let p = page(act: act); button(p, "回面板")?.onPress?(); button(p, "世界时钟的设置")?.onPress?(); #expect(back == 1 && went == [.clock]) }
}
