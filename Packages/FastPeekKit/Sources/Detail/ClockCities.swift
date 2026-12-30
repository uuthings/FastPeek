import AppKit
import Core
import Kit

/// 要列的一处
struct Spot {
    /// 标哪一个：主时区，电脑所在的
    enum Mark { case home, here }
    let city: City, name: String, mark: Mark?

    /// 主时区总在第一行，没加过也列。两边的钟不一样时，电脑所在的城市也总有一行，没加过就排第二
    static func list(_ s: Settings, home: TimeZone, system: TimeZone, isApart: Bool, locale: Locale) -> [Spot] {
        let own = HomeZone.city(s, home: home), here = isApart ? HomeZone.here(s, system: system) : nil; var all = [own] + HomeZone.order(s, home: home).filter { $0.id != own.id }
        if let here, !all.contains(where: { $0.id == here.id }) { all.insert(here, at: 1) }
        return all.map { Spot(city: $0, name: WorldClock.name($0, locale), mark: $0.id == own.id ? .home : $0.id == here?.id ? .here : nil) }
    }
    /// 快 1 小时，明天。看的是月历里选的那天，写明那边是几日，不写昨天、明天。选了别的历法的，后面写上那边是几月几号。
    /// 主时区那行不和自己比。后面几句是放不下时的：先不说哪天，再不说差多少
    func notes(_ t: Date, home: TimeZone, isDated: Bool, locale: Locale) -> [String] {
        let z = city.timeZone, own = mark == .home, off = WorldClock.day(z, from: home, at: t), date = date(t, locale), gap = own ? nil : WorldClock.gap(z, from: home, at: t)
        // 接在后面的，英文不用大写开头
        let day = own ? nil : isDated ? number(t, locale) : off == 0 ? nil : WorldClock.dayName(off).lowercased()
        return [[gap, day, date], [gap, date ?? day], [date ?? day ?? gap]].map { $0.compactMap(\.self).joined(separator: L("，")) }
    }
    /// 18 日。英文光写一个数看不出是日子，带上月份
    private func number(_ t: Date, _ locale: Locale) -> String { var c = Calendar(identifier: .gregorian); c.timeZone = city.timeZone; return Format.date(t, locale.language.languageCode == .chinese ? "d" : "MMMd", calendar: c, locale: locale) }
    /// 光写“7 月 13 日”看不出是哪种历法，把名字也写上。佛历、日本历带着年份，写出来就有名字
    private func date(_ t: Date, _ locale: Locale) -> String? {
        let day = WorldClock.date(t, city, locale)
        return switch city.era { case .gregorian: nil; case .chinese: L("农历%@", day); case .buddhist, .japanese: day; case .islamic, .hebrew: city.era.name + " " + day }
    }
}

/// 主时区的一天，从 0 点到 24 点，一小时一格。夏令时开始、结束那天只有 23 格、25 格
struct Hours {
    let start: Date, length: TimeInterval
    init(_ t: Date, _ z: TimeZone) { var c = Calendar(identifier: .gregorian); c.timeZone = z; let d = c.dateInterval(of: .day, for: t)!; start = d.start; length = d.duration }
    /// 最后一格可能不到一小时：有的地方夏令时只拨半小时
    var count: Int { Int((length / 3600).rounded(.up)) }
    func has(_ t: Date) -> Bool { t >= start && t < start.addingTimeInterval(length) }
    func time(_ i: Int) -> Date { start.addingTimeInterval(Double(i) * 3600) }
    func share(_ t: Date) -> CGFloat { CGFloat(min(1, max(0, t.timeIntervalSince(start) / length))) }

    /// 第 i 格从哪开始，每格之间隔 1。都落在整点上，1 倍的屏幕也不发虚
    func left(_ i: Int) -> CGFloat { (min(1, CGFloat(i) * 3600 / length) * (PanelPage.content + 1)).rounded() }
    func cell(_ x: CGFloat) -> Int { (0..<count).last { left($0) <= x } ?? 0 }
}

/// 各地几点。格子是主时区的一天，颜色是那边的白天黑夜；鼠标停在哪一格，全部换成那一刻
final class Cities: Loose {
    /// 一个城市多高；最多露多高，再多自己滚
    static let row: CGFloat = 44, most: CGFloat = 234
    private let style: HourStyle, home: TimeZone, locale: Locale, ink: Ink, list = Box(PanelPage.content, 0)
    private(set) var rows: [Row] = []; private var hours: Hours?, now = Date.distantPast, isDated = false, cell: Int?, area: NSTrackingArea?

    init(_ style: HourStyle, home: TimeZone, locale: Locale, ink: Ink) { self.style = style; self.home = home; self.locale = locale; self.ink = ink; super.init(list.bounds); add(list, 0, 0) }
    /// 列哪几处
    func set(_ spots: [Spot]) {
        // 有名字长的，后面的几点一起往右让，几行还是对齐的
        let font = Fonts.text(Size.body, .medium), wide = spots.map { min(110, ceil(TextLine($0.name, font, ink.ink).width)) + 4 }.reduce(52, max)
        rows.forEach { $0.removeFromSuperview() }; rows = spots.enumerated().map { list.add(Row($1, wide, style, home: home, locale: locale, ink: ink), 0, CGFloat($0) * Self.row) }; list.tall(CGFloat(rows.count) * Self.row); hours = nil; now = .distantPast
    }
    /// 全列出来要多高
    var all: CGFloat { list.frame.height }
    func show(high: CGFloat) { let h = min(high, all).rounded(.down); tall(h); roll(list, h < all, 0, 0, ink); reel?.setFrameSize(NSSize(width: PanelPage.width, height: h)) }
    /// 一分钟才变一次。isDated：看的是月历里选的那天，不是今天
    func show(_ t: Date, isDated: Bool = false) {
        guard isDated != self.isDated || Int(t.timeIntervalSinceReferenceDate / 60) != Int(now.timeIntervalSinceReferenceDate / 60) else { return }; now = t; self.isDated = isDated
        if hours?.has(t) != true { let h = Hours(t, home); hours = h; cell = nil; rows.forEach { $0.paint(h) } }
        write()
    }
    private func write() { guard let hours else { return }; let t = cell.map(hours.time) ?? now; rows.forEach { $0.write(t, hours.share(t), isDated) } }

    /// 鼠标在哪，照整张名单算。格子只有 10 高，上下各放宽 4 才好停住
    func point(_ p: CGPoint?) {
        let y = p.map { $0.y.truncatingRemainder(dividingBy: Self.row) } ?? 0
        let new = p.flatMap { p in hours.flatMap { list.bounds.contains(p) && y >= 24 && y < 42 ? $0.cell(p.x) : nil } }
        if new != cell { cell = new; write() }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a
    }
    override func mouseMoved(with event: NSEvent) { point(list.convert(event.locationInWindow, from: nil)) }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { point(nil) }

    /// 一个城市：名字、几点、标记、差多少，下面一条昼夜
    final class Row: Spoken {
        private let spot: Spot, style: HourStyle, home: TimeZone, locale: Locale, ink: Ink, at: CGFloat, time = TextLine(), note = TextLine(), strip = Layer(), mark = Layer(), badge: Tag?, says: String?
        /// 白天、早晚、夜里
        private let tones: [Shape]; private var shown = ""
        override var words: String { shown }

        init(_ spot: Spot, _ wide: CGFloat, _ style: HourStyle, home: TimeZone, locale: Locale, ink: Ink) {
            self.spot = spot; self.style = style; self.home = home; self.locale = locale; self.ink = ink; at = wide + 6
            says = spot.mark.map { $0 == .home ? L("主时区", of: "标记") : L("本机", of: "标记") }; badge = says.map { Tag($0, spot.mark == .home ? .blue : .plain, ink: ink) }
            tones = [ink.mix(ink.accent, 0.34), ink.mix(ink.accent, 0.14), ink.track].map { Shape(fill: $0) }
            super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: Cities.row))
            add(TextLine(spot.name, Fonts.text(Size.body, .medium), ink.ink, limit: 110), 0, 20); add(time, at, 20); add(note, frame.width, 20, .right); if let badge { add(badge, 0, 6) }
            strip.frame = CGRect(x: 0, y: 28, width: frame.width, height: 10); strip.cornerRadius = 4; strip.masksToBounds = true; add(strip); tones.forEach(strip.addSublayer)
            mark.backgroundColor = ink.ink; mark.cornerRadius = 1; add(mark)
        }
        func paint(_ h: Hours) {
            let paths = tones.map { _ in CGMutablePath() }
            for i in 0..<h.count { let x = h.left(i); paths[Self.tone(WorldClock.hour(spot.city.timeZone, at: h.time(i)))].addRect(CGRect(x: x, y: 0, width: h.left(i + 1) - 1 - x, height: 10)) }
            for (s, p) in zip(tones, paths) { s.path = p }
        }
        func write(_ t: Date, _ share: CGFloat, _ isDated: Bool) {
            let r = WorldClock.runs(t, spot.city.timeZone, style, size: 18, ink), notes = spot.notes(t, home: home, isDated: isDated, locale: locale), font = Fonts.text(Size.note)
            time.set(r); let room = frame.width - at - time.width - 10 - (badge.map { $0.frame.width + 8 } ?? 0); for s in notes { note.set(s, font, ink.ink2); if note.width <= room { break } }
            if note.width > room { note.set(notes.last!, font, ink.ink2, limit: room) }
            // 标记挨在话的前面，没有话就靠到最右边
            if let badge { badge.setFrameOrigin(NSPoint(x: (frame.width - (note.width > 0 ? note.width + 8 : 0) - badge.frame.width).rounded(), y: 6)) }
            shown = spot.name + " " + r.words + " " + [says ?? "", notes[0]].filter { !$0.isEmpty }.joined(separator: L("，"))
            mark.frame = CGRect(x: (share * frame.width).rounded() - 1, y: 26, width: 2, height: 14)
        }
        /// 9 点到 18 点是白天，起床以后和睡觉以前浅一档
        static func tone(_ hour: Int) -> Int { (9..<18).contains(hour) ? 0 : (7..<22).contains(hour) ? 1 : 2 }
    }
}
