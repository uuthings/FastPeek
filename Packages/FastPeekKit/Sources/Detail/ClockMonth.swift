import AppKit
import Core
import Kit

/// 月历：今天是实心蓝，点一天就选中它，上面换成那天各地几点。一直是六行，翻到哪个月格子都在老地方；占满剩下的高。周几开头、第几周怎么数，都跟着系统的地区
final class Month: Box, Elastic {
    /// 选中的那天，空的是没选，看的是现在
    private(set) var picked: Date?
    /// 选了一天、回到了现在
    var onPick: (() -> Void)?
    /// 月份和星期几占多高；六行，一行最高多少
    private static let top: CGFloat = 50, count = 6, most: CGFloat = 60
    /// 一行最矮多少：写农历的是两行字
    private let low: CGFloat; private var high: CGFloat = 0
    /// 左边写第几周的，先让出 24；一格多宽
    private let left: CGFloat, wide: CGFloat
    private let calendar: Calendar, locale: Locale, moon: Bool, ink: Ink, head = Head(240, 24), title = TextLine()
    private var home: Press!, days: [Day] = [], numbers: [(head: Head, line: TextLine)] = [], today: Date?, move = 0
    /// 键盘走到了哪一天
    private var at: Date?

    init(moon: Bool, weeks: Bool, calendar: Calendar, locale: Locale, ink: Ink) {
        self.calendar = calendar; self.locale = locale; self.moon = moon; self.ink = ink; low = moon ? 36 : 28; left = weeks ? 24 : 0; wide = (PanelPage.content - left) / 7
        super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: Self.top))
        add(head, 0, 0); head.add(title, 0, 17); let font = Fonts.text(Size.note), first = calendar.firstWeekday - 1; var c = calendar; c.locale = locale
        if weeks { add(TextLine(L("周"), font, ink.ink2), left / 2, 43, .center) }
        let names = c.veryShortStandaloneWeekdaySymbols; for (i, n) in (names[first...] + names[..<first]).enumerated() { add(TextLine(n, font, ink.ink2), middle(i), 43, .center) }
        // 两个尖角的格子往右伸出 6，尖角自己才和右边对齐
        add(button(L("上个月"), Glyph(.back, 13, 1.7, ink.ink2), 24) { $0.flip(-1) }, 316, 0); add(button(L("下个月"), Glyph(.next, 13, 1.7, ink.ink2), 24) { $0.flip(1) }, 342, 0)
        let back = TextLine(L("回今天"), font, ink.ink2), w = ceil(back.width) + 8
        home = add(Press(CGRect(x: 0, y: 0, width: w, height: 24), label: L("回今天")) { [weak self] in self?.flip(0) }, 314 - w, 0); home.isHidden = true
        home.hoverBack(ink.over, inset: 0, radius: 6); home.add(back, 4, 16); home.onHover = { back.set(L("回今天"), font, $0 ? ink.ink : ink.ink2) }
    }
    private func button(_ label: String, _ g: Glyph, _ w: CGFloat, _ press: @escaping (Month) -> Void) -> Press {
        let b = Press(CGRect(x: 0, y: 0, width: w, height: w), label: label) { [weak self] in if let self { press(self) } }, ink = ink
        b.hoverBack(ink.over, inset: 0, radius: 6); b.add(g, 5.5, 5.5); b.onHover = { g.color = $0 ? ink.ink : ink.ink2 }; b.tip(label, ink: ink); return b
    }

    // MARK: 摆

    var least: CGFloat { Self.top + CGFloat(Self.count) * low }
    func stretch(_ height: CGFloat?) {
        let h = height ?? least; tall(h); let one = min(Self.most, max(low, (h - Self.top) / CGFloat(Self.count))); if one != high { high = one; place() }
    }
    private func middle(_ i: Int) -> CGFloat { left + wide * (CGFloat(i) + 0.5) }
    /// 一格 40 高，在这一行里上下居中；行比它矮时，格子跟着矮，字还在正中。行高取整后会差 1，格子照矮的那种，换一天选不会忽高忽低
    private func place() {
        func y(_ i: Int) -> CGFloat { Self.top + (CGFloat(i) * high).rounded() }; let tall = min(40, high.rounded(.down))
        for (i, d) in days.enumerated() {
            let row = i / 7, h = y(row + 1) - y(row), up = ((h - 40) / 2).rounded(), x = (left + wide * CGFloat(i % 7)).rounded() + 2
            d.frame = CGRect(x: x, y: y(row) + max(0, up), width: wide.rounded() - 4, height: tall); d.lay(middle(i % 7) - x, min(0, up))
        }
        for (i, n) in numbers.enumerated() { let h = y(i + 1) - y(i); n.head.frame = CGRect(x: 0, y: y(i), width: left, height: h); n.line.put(left / 2, ((h - 40) / 2).rounded() + 24, .center) }
    }

    // MARK: 看哪一天

    /// 过了零点才要重排。选中的那天到了，就是现在
    func show(_ t: Date) { let d = calendar.startOfDay(for: t); if d != today { today = d; if same(picked, d) { picked = nil }; draw() } }
    /// 往后翻几个月，选中的那天还留着；0 是回到现在
    func flip(_ n: Int) {
        // “回今天”按完就藏起来，键盘正停在它上面的，挪到今天那格去
        let held = window?.firstResponder === home; at = nil; move = n == 0 ? 0 : move + n; if n == 0 { pick(nil) } else { draw() }; tell(head.shown)
        if held { window?.makeFirstResponder(days.first { $0.isToday }) }
    }
    /// 点了一天。再点一次、点今天，都回到现在
    private func press(_ d: Day) { at = d.date; pick(d.isToday || d.isPicked ? nil : d.date); tell(about.map { $0.title + L("，") + $0.note } ?? L("各地")) }
    private func pick(_ d: Date?) { let isNew = d != picked; picked = d; draw(); if isNew { onPick?() } }
    /// 选着一天的，回到现在；翻到哪个月不动
    func clear() -> Bool { if picked == nil { return false }; pick(nil); return true }
    /// 页拆掉时用：只把选中的那天忘了，什么都不画。今天也当没记过，这页要是再摆出来，会从头排一遍
    func forget() { picked = nil; at = nil; today = nil }
    /// 键盘挪几天，走出这个月就跟着翻。键盘还不在哪一格上的，先停到该停的那格，不然不知道从哪儿走的
    func walk(_ n: Int) {
        guard let today, let on = days.first(where: \.isStop), let d = window?.firstResponder === on ? calendar.date(byAdding: .day, value: n, to: on.date) : on.date else { return }
        func month(_ d: Date) -> Int { calendar.component(.year, from: d) * 12 + calendar.component(.month, from: d) }
        at = d; move = month(d) - month(today); draw(); window?.makeFirstResponder(days.first(where: \.isStop))
    }
    /// 按的是按钮，变的是上面的字，要告诉读屏软件
    private func tell(_ s: String) { if let window { NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.high.rawValue]) } }

    /// 选中的那天几月几号、离今天几天
    var about: (title: String, note: String)? {
        guard let picked, let today else { return nil }
        // 数日子，不数小时：有的地方夏令时从零点跳起，那天是从 1 点开始的
        func number(_ d: Date) -> Int { calendar.ordinality(of: .day, in: .era, for: d) ?? 0 }
        let n = number(picked) - number(today); return (Format.date(picked, "MMMdEEEE", calendar: calendar, locale: locale), n > 0 ? L("%d 天后的各地时间", n) : L("%d 天前的各地时间", -n))
    }
    /// 选中的那天，和现在同一个钟点。那天正好跳过去了的，往后挪到有的
    func moment(_ t: Date) -> Date {
        guard let picked else { return t }; var c = calendar.dateComponents([.year, .month, .day], from: picked)
        let now = calendar.dateComponents([.hour, .minute], from: t); c.hour = now.hour; c.minute = now.minute; return calendar.date(from: c) ?? picked
    }

    // MARK: 画

    private func same(_ a: Date?, _ b: Date) -> Bool { a.map { calendar.isDate($0, inSameDayAs: b) } ?? false }
    private func draw() {
        guard let today else { return }; let page = MonthPage(today, move: move, calendar: calendar), last = page.weeks[page.weeks.count - 1].days[0].date
        // 不到六行的，后面接着写下个月的
        let weeks = (page.weeks + MonthPage(today, move: move + 1, calendar: calendar).weeks.filter { $0.days[0].date > last }).prefix(Self.count), all = weeks.flatMap(\.days), inside = all.indices.filter { all[$0].inside && $0 < page.weeks.count * 7 }
        if days.isEmpty {
            days = all.map { _ in let d = add(Day(moon: moon, calendar: calendar, locale: locale, ink: ink), 0, 0); d.onPress = { [weak self, weak d] in if let d { self?.press(d) } }; return d }
            if left > 0 { numbers = weeks.map { _ in let h = add(Head(left, 0), 0, 0); return (h, h.add(TextLine(), 0, 0)) } }; place()
        }
        for (n, w) in zip(numbers, weeks) { n.head.shown = L("第 %d 周", w.number); n.line.set("\(w.number)", Fonts.text(Size.note), ink.ink2) }
        // 按 Tab 只进来一次：停在走到的、选中的、今天，都不在这个月就停在 1 号
        let stop = [at, picked, today].lazy.compactMap { d in inside.first { self.same(d, all[$0].date) } }.first ?? inside[0]
        for (i, (d, x)) in zip(days, all).enumerated() { d.show(x, isOut: !inside.contains(i), isPicked: same(picked, x.date), isStop: i == stop) }
        let name = Format.date(calendar.date(from: DateComponents(year: page.year, month: page.month, day: 1)) ?? today, "yMMMM", calendar: calendar, locale: locale)
        title.set(name, Fonts.text(Size.body, .semibold), ink.ink); head.shown = name; home.isHidden = move == 0 && picked == nil
    }

    /// 一天。停上去垫一层浅底，和别的按钮一样；选中的描一圈蓝
    final class Day: Press {
        private(set) var date = Date.distantPast, isToday = false, isPicked = false, isStop = false
        private let moon: Bool, calendar: Calendar, locale: Locale, ink: Ink, back = Layer(), number = TextLine(), old = TextLine()

        init(moon: Bool, calendar: Calendar, locale: Locale, ink: Ink) {
            self.moon = moon; self.calendar = calendar; self.locale = locale; self.ink = ink; super.init(.zero, label: "")
            // 今天那格深浅两套都是这个蓝，上面的字是白的
            back.cornerRadius = 10; back.borderColor = ink.accent; add(back); shade(ink.ink, radius: 10); add(number); add(old)
        }
        /// 字写在哪：横着的正中、往上挪多少
        func lay(_ x: CGFloat, _ up: CGFloat) { back.frame = bounds; number.put(x, up + (moon ? 17.5 : 25), .center); old.put(x, up + 31.5, .center) }
        /// isOut：前后两个月的，写浅一点
        func show(_ d: MonthPage.Day, isOut: Bool, isPicked: Bool, isStop: Bool) {
            date = d.date; isToday = d.isToday; self.isPicked = isPicked; self.isStop = isStop; setAccessibilitySelected(isPicked)
            back.backgroundColor = isToday ? Ink.light.accent : nil; back.borderWidth = isPicked ? 2 : 0; number.set("\(d.number)", Fonts.number(Size.row), isToday ? ink.on : isOut ? ink.ink2 : ink.ink)
            if moon { old.set(WorldClock.lunar(date, calendar.timeZone, locale).cell, Fonts.text(Size.note), isToday ? ink.on : ink.ink2) }
        }
        /// 2027 年 3 月 18 日 星期四，农历二月十一。念的时候才拼
        override func accessibilityLabel() -> String? {
            [Format.date(date, "yMMMdEEEE", calendar: calendar, locale: locale), moon ? L("农历%@", WorldClock.lunar(date, calendar.timeZone, locale).full) : "", isToday ? L("今天") : ""].filter { !$0.isEmpty }.joined(separator: L("，"))
        }
        override var acceptsFirstResponder: Bool { isStop && super.acceptsFirstResponder }
        override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill() }
    }
}
