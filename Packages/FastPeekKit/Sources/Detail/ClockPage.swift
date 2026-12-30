import AppKit
import Core
import Kit

/// 时钟细项：主时区几点，加进来的城市各是几点，下面一个月历，点一天就看那天各地几点。加城市、怎么写，都在大窗口的“世界时钟”里设，主时区在“通用”里选。
public func clockPage(feed: Feed, ink: Ink, act: PanelActions, settings: Settings) -> PanelPage { ClockPage(feed: feed, ink: ink, act: act, settings: settings) }

final class ClockPage: PanelPage {
    /// 只要知道几点，不用为它多读什么
    override var needs: Set<Feed.Need> { [] }
    private let settings: Settings, home: TimeZone, system: TimeZone, locale: Locale, lead: Now, cities: Cities, month: Month, floor: Floor
    /// 主时区和电脑的钟现在一不一样。夏令时开始、结束时会变
    private var isApart: Bool?
    /// 采集最后送来的是哪一刻；是示例数据的话，它离系统的钟多远
    private var seen = Date.distantPast, ahead: TimeInterval = 0, timer: Timer?

    /// base 的时区就是主时区，system 是电脑的
    init(feed: Feed, ink: Ink, act: PanelActions, settings s: Settings, calendar base: Calendar = .current, system: TimeZone = HomeZone.system, locale: Locale = Tongue.locale) {
        // 系统的日历可能选了佛历、伊斯兰历。这里都按公历排，只借它的时区、周几开头、第一周怎么算
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = base.timeZone; calendar.firstWeekday = base.firstWeekday; calendar.minimumDaysInFirstWeek = base.minimumDaysInFirstWeek
        let moon = s.showsLunar; home = calendar.timeZone; self.system = system; self.locale = locale
        // “跟着系统”要去问系统，问好了再往下给，不用每写一次问一次
        let hours: HourStyle = WorldClock.is24(s.hours) ? .h24 : .h12
        settings = s; lead = Now(WorldClock.name(HomeZone.city(s, home: home), locale), hours, seconds: s.clockSeconds, moon: moon, calendar: calendar, locale: locale, ink: ink)
        cities = Cities(hours, home: home, locale: locale, ink: ink); month = Month(moon: moon, weeks: s.weekNumbers, calendar: calendar, locale: locale, ink: ink); floor = Floor(ink: ink, foot: Self.foot)
        super.init(feed: feed, ink: ink, act: act)
        header(L("时钟"), L("设置"), label: L("世界时钟的设置")) { act.open(.clock, nil) }; add(lead, Self.margin, 52); add(floor, 0, lead.frame.maxY + 30)
        floor.stack.put(Section(L("各地"), ink: ink, title: { [weak month] _ in month?.about?.title ?? L("各地") }, note: { [weak month, weak cities] _ in Remark(month?.about?.note ?? (cities?.rows.count ?? 0 > 1 ? L("鼠标悬停查看各地对应时间") : L("在“设置”中添加城市"))) }, cities)); floor.stack.put(month)
        month.onPick = { [weak self] in if let self { refresh(self.feed) } }; refresh(feed)
    }

    /// 底边留多少
    private static let foot: CGFloat = 14
    /// 面板给多高就多高：月历占满剩下的，不够时先让城市那块自己滚；月历最矮的样子也放不下了，整块一起滚，城市就全列出来
    override func fit() {
        tall(room); floor.setFrameSize(NSSize(width: Self.width, height: max(0, room - floor.frame.minY)))
        let left = floor.frame.height - Self.foot - 24 - 20 - month.least; cities.show(high: left >= min(cities.all, 2 * Cities.row) ? min(left, Cities.most) : cities.all); floor.lay()
    }

    // MARK: 几点了

    /// 照系统的钟写，不照送来的那一刻：它有早有晚，暂停以后还会停住
    private var now: Date { ahead == 0 ? Date() : max(seen, Date(timeIntervalSinceNow: ahead)) }
    /// 差出 10 分钟以上的是示例数据，从那一刻往下走
    private func follow(_ t: Date) { guard t != seen else { return }; seen = t; let d = t.timeIntervalSinceNow; ahead = settings.paused || abs(d) < 600 ? 0 : d }
    override func refresh(_ feed: Feed) {
        follow(feed.now.time); let t = now, apart = HomeZone.isApart(at: t, home: home, system: system)
        if apart != isApart { isApart = apart; cities.set(Spot.list(settings, home: home, system: system, isApart: apart, locale: locale)); fit() }
        // 月历先走：选中的那天到了，就回到现在
        lead.show(t); month.show(t); cities.show(month.moment(t), isDated: month.picked != nil)
        super.refresh(feed)
    }
    /// 对着下一个整秒（不写秒时是整分）醒一次。跟着采集跳会漏掉一秒，再连跳两秒
    private func arm() {
        timer?.invalidate(); timer = nil; guard window != nil else { return }
        let step: Double = settings.clockSeconds ? 1 : 60, past = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: step)
        let t = Timer(timeInterval: step - past + 0.01, repeats: false) { [weak self] _ in
            // 锁着屏就不画，亮回来时面板会叫一次
            MainActor.assumeIsolated { guard let self else { return }; if !self.feed.dark { self.refresh(self.feed) }; self.arm() }
        }
        RunLoop.main.add(t, forMode: .common); timer = t
    }

    // MARK: 键盘

    /// 打开了全键盘控制的人，按键才会到面板里来。不用先选中哪一格，按方向键就进月历：左右一天，上下一周
    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); arm(); focus() }
    /// 没有哪个按钮选着，就由整张接着
    private func focus() { if let window, acceptsFirstResponder, window.firstResponder === window { window.makeFirstResponder(self) } }
    override func keyDown(with e: NSEvent) {
        if let n = [123: -1, 124: 1, 126: -7, 125: 7][e.keyCode], e.modifierFlags.isDisjoint(with: [.command, .option, .control]) { month.walk(n) } else { super.keyDown(with: e) }
    }
    /// 按 Esc 先取消选中的那天，再按才回主页。有弹窗问着的，先只收弹窗
    override func dismiss() -> Bool { super.dismiss() || month.clear() }
    /// 拆页时底下那层也会叫 dismiss。先忘掉选中的那天，就不会为一张要扔的页重画一遍
    override func viewWillMove(toSuperview new: NSView?) { if new == nil { month.forget() }; super.viewWillMove(toSuperview: new) }
}

// MARK: 开头

/// 开头：主时区几点、是哪座城市，右边是今天几号。要写农历，下面就多一行。城市名只是字，不能点着换主时区，免得随手看个时间把统计也换了
final class Now: Spoken {
    private let place: String, hours: HourStyle, seconds: Bool, moon: Bool, calendar: Calendar, locale: Locale, ink: Ink, time = TextLine(), name = TextLine(), date = TextLine(), second = TextLine()
    private var today: Date?, shown = ["", ""]
    override var words: String { shown.joined(separator: "\n") }
    init(_ place: String, _ hours: HourStyle, seconds: Bool, moon: Bool, calendar: Calendar, locale: Locale, ink: Ink) {
        self.place = place; self.hours = hours; self.seconds = seconds; self.moon = moon; self.calendar = calendar; self.locale = locale; self.ink = ink
        super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: moon ? 54 : 40)); add(time, 0, 34); add(name, 0, 34); add(date, PanelPage.content, 34, .right); add(second, PanelPage.content, 51, .right)
    }
    func show(_ t: Date) {
        let r = WorldClock.runs(t, calendar.timeZone, hours, seconds: seconds, size: 40, ink); time.set(r); shown[0] = r.words + " " + place
        defer { let x = time.width + 10; name.set(place, Fonts.text(), ink.ink, limit: PanelPage.content - date.width - 10 - x); name.put(x, 34) }
        let d = calendar.startOfDay(for: t); guard d != today else { return }; today = d
        let day = Format.date(t, "MMMdEEEE", calendar: calendar, locale: locale), old = moon ? L("农历%@", WorldClock.lunar(t, calendar.timeZone, locale).full) : ""
        date.set(day, Fonts.text(), ink.ink); second.set(old, Fonts.text(Size.note), ink.ink2); shown[1] = day + " " + old
    }
}
