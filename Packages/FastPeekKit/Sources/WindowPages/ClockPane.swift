import AppKit
import Core
import Kit

/// 世界时钟：加城市、拖着换顺序，再是怎么写
final class ClockPane: SettingsPane {
    private let cities: CityList, none: Empty, adder = Box(636, 44), way = Box(400, 24)
    private var search: CityFinder?
    /// 开了“显示秒”，正看着这一页时每秒走
    override var needs: Set<Feed.Need> { [.seconds] }

    init(feed: Feed, ink: Ink, store: SettingsStore) {
        cities = CityList(store: store, ink: ink)
        none = Empty(L("未添加城市"), L("添加后显示当地时间和时差"), icon: .globe, width: 626, ink: ink)
        super.init(.clock, feed: feed, ink: ink, store: store)
        let s = section(L("城市"), say: { v in
            let home = HomeZone.city(v), has = v.cities.contains { $0.id == home.id }, far = !v.cities.isEmpty && !has, sorts = v.cities.count - (has ? 1 : 0) > 1, name = far ? WorldClock.name(home) : ""
            return far ? (sorts ? L("添加城市后显示在面板中，可拖动排序。时差以主时区%@为准", name) : L("添加城市后显示在面板中。时差以主时区%@为准", name)) : sorts ? L("添加城市后显示在面板中，可拖动排序") : L("添加城市后显示在面板中")
        }); s.rows.put(none); s.rows.put(cities); s.rows.put(adder)
        // 加过的不再列；差几小时、那边几点写在每一组上面
        let find = CityFinder(L("添加城市"), hint: L("搜索并添加城市"), width: 200, pane: self) { [weak self] words in
            guard let t = self?.feed.clock else { return [] }; let have = Set(store.value.cities.map { WorldClock.name($0) })
            return CityFinder.cities(words, from: HomeZone.now, at: t).compactMap { c in let n = WorldClock.name(c); return have.contains(n) ? nil : .init(town: .city(c), title: n, head: WorldClock.gap(c.timeZone, at: t) + L("，") + WorldClock.time(t, c.timeZone, store.value.hours)) }
        } take: { t in if case let .city(c) = t { store.edit { $0.cities.append(c) } } }; adder.addSubview(find); search = find
        // 加过城市的，告诉人还能放到图标、岛和球上
        let say = TextLine(L("可在“显示”中设为平时显示"), Fonts.text(Size.note), ink.ink2), read = Voice(), go = PushButton(L("前往"), .quiet, small: true, label: L("前往“显示”"), ink: ink) { [weak self] in let v = store.value; self?.onGo?(.display, v.islandOn ? .island : v.ballOn ? .ball : .icon) }
        way.add(go, way.bounds.width - go.frame.width, 0); way.add(say, go.frame.minX - 2, 16.3, .right); way.add(read, go.frame.minX - 2 - ceil(say.width), 0); read.setFrameSize(NSSize(width: ceil(say.width), height: 24)); read.read(L("可在“显示”中设为平时显示")); adder.add(way, 636 - way.bounds.width, 8)

        let write = section(L("显示格式"), L("仅影响时钟，历史和图表不变"))
        // 设置里能“跟着系统”，这里只有两种：第一次拨才算自己选过
        let h24 = Switch(L("24 小时制"), WorldClock.is24(store.value.hours), ink: ink) { on in store.edit { $0.hours = on ? .h24 : .h12 } }
        write.row(L("24 小时制"), "", h24); onSync { [weak h24] in h24?.set(WorldClock.is24($0.hours)) }
        write.toggle(L("显示秒"), \.clockSeconds, L("每秒刷新，占用略有增加")); write.toggle(L("月历显示农历"), \.showsLunar); write.toggle(L("月历显示周数"), \.weekNumbers)

        onSync { [weak self] v in
            guard let self, let search else { return }; let isEmpty = v.cities.isEmpty; none.isHidden = !isEmpty; way.isHidden = isEmpty; cities.show(v)
            search.setFrameOrigin(NSPoint(x: isEmpty ? 213 : 0, y: isEmpty ? 0 : 6)); adder.setFrameSize(NSSize(width: 636, height: isEmpty ? 48 : 44))
        }
        cities.onGone = { [weak self] c, i in
            self?.say(L("已删除%@", WorldClock.name(c)), button: L("撤销"), seconds: 6) { store.edit { v in if !v.cities.contains(where: { $0.id == c.id }) { v.cities.insert(c, at: min(i, v.cities.count)) } } }
        }
        live { [weak self] f in self?.cities.tick(f.clock) }; sync()
    }
    override func leave() { super.leave(); search?.shut() }
}

/// 加好的城市，一行一个：名字、那边几点、差几小时、用哪种历法、删除；左边的点按住能拖
private final class CityList: Box {
    /// 删掉了哪一个、原来排第几
    var onGone: ((City, Int) -> Void)?
    private static let high = CityRow.high
    private let store: SettingsStore, ink: Ink
    private var rows: [CityRow] = [], now = Date(), dragging: CityRow?
    /// 固定在最上面、不能拖的有几行：主时区那座加过了就是 1
    private var fixed = 0
    init(store: SettingsStore, ink: Ink) { self.store = store; self.ink = ink; super.init(CGRect(x: -14, y: 0, width: 648, height: 0)) }

    /// 主时区那座排第一；存着的先后不动。所以第几行不等于存在第几个，改哪一座都认它的 id
    func show(_ v: Settings) {
        guard dragging == nil else { return }; var old = rows; let list = HomeZone.order(v), hasMain = list.first?.id == HomeZone.city(v).id; fixed = hasMain ? 1 : 0
        // 名字那一列跟着最长的放宽，San Francisco 才写得全
        let wide = min(126, list.map { WorldClock.name($0) }.column(Fonts.text(Size.body, .medium), least: 72, gap: 2))
        rows = list.map { c in if let i = old.firstIndex(where: { $0.city.zone == c.zone && $0.city.name == c.name }) { return old.remove(at: i) }; return make(c) }
        subviews = rows; setFrameSize(NSSize(width: 648, height: rows.isEmpty ? 0 : 8 + CGFloat(rows.count) * Self.high))
        for (i, (r, c)) in zip(rows, list).enumerated() { r.city = c; r.wide = wide; r.isInset = rows.count - fixed > 1; r.hasGrip = r.isInset && i >= fixed; place(r, at: i) }; tick(now)
    }
    private func make(_ c: City) -> CityRow {
        let r = CityRow(c, ink: ink); r.setFrameOrigin(NSPoint(x: 0, y: -1))
        r.onRemove = { [weak self, weak r] in
            guard let self, let c = r?.city, let i = store.value.cities.firstIndex(where: { $0.id == c.id }) else { return }
            store.edit { $0.cities.remove(at: i) }; onGone?(c, i)
        }
        r.onEra = { [weak self, weak r] e in if let self, let id = r?.city.id { store.edit { if let i = $0.cities.firstIndex(where: { $0.id == id }) { $0.cities[i].era = e } } } }
        r.onDrag = { [weak self, weak r] y, done in if let r { self?.drag(r, y, done) } }
        r.onMove = { [weak self, weak r] d in if let self, let r, let i = rows.firstIndex(where: { $0 === r }) { move(i, i + d) } }
        return r
    }
    /// 从第几行挪到第几行。主时区那座不动，它原来存在第几个也留着，换了主时区还回到那儿
    private func move(_ from: Int, _ to: Int) {
        guard from != to, min(from, to) >= fixed, max(from, to) < rows.count else { return }; let hasMain = fixed == 1
        store.edit { v in var l = HomeZone.order(v); let i = v.cities.firstIndex(of: l[0])!; l.insert(l.remove(at: from), at: to); if hasMain { l.insert(l.removeFirst(), at: i) }; v.cities = l }
    }
    func tick(_ t: Date) {
        now = t; let v = store.value, main = HomeZone.city(v).id, here = HomeZone.isApart(at: t) ? HomeZone.here(v).id : nil
        for r in rows { r.tick(t, v, r.city.id == main ? .main : r.city.id == here ? .here : nil) }
    }

    /// 放到第几行。原来就在的滑过去
    private func place(_ r: CityRow, at i: Int) {
        let y = 4 + CGFloat(i) * Self.high, old = r.frame.minY; guard old != y else { return }; r.setFrameOrigin(NSPoint(x: 0, y: y)); if old < 0 || Motion.isOff { return }
        let a = CABasicAnimation(keyPath: "transform.translation.y"); a.fromValue = old - y; a.toValue = 0; a.duration = Motion.move; a.timingFunction = Motion.ease; r.layer?.add(a, forKey: "slide")
    }
    /// 跟着手走；越过半行，别的就让开。松手才存
    private func drag(_ r: CityRow, _ dy: CGFloat, _ done: Bool) {
        guard let from = rows.firstIndex(where: { $0 === r }) else { return }; if dragging == nil { dragging = r; r.isLifted = true }
        let last = CGFloat(rows.count - 1) * Self.high, y = min(max(CGFloat(from) * Self.high + dy, CGFloat(fixed) * Self.high), last), to = Int((y / Self.high).rounded())
        if done { dragging = nil; r.isLifted = false; r.setFrameOrigin(NSPoint(x: 0, y: 4 + y)); if to != from { move(from, to) } else { place(r, at: from) }; return }
        r.setFrameOrigin(NSPoint(x: 0, y: 4 + y)); for (i, x) in rows.enumerated() where x !== r { place(x, at: i + (i > from && i <= to ? -1 : i < from && i >= to ? 1 : 0)) }
    }
}

private final class CityRow: Box {
    static let high: CGFloat = 44
    var onRemove: (() -> Void)?, onEra: ((City.Era) -> Void)?, onDrag: ((CGFloat, Bool) -> Void)?, onMove: ((Int) -> Void)?
    var city: City { didSet { if city != oldValue { lay() } } }
    /// 名字那一列多宽
    var wide: CGFloat = 72
    /// 没有顺序可换时点不出来；主时区那行一直没有
    var hasGrip = false { didSet { grip.isHidden = !hasGrip } }
    /// 有哪一行有点，每一行的名字都让开，上下才对齐
    var isInset = false
    /// 名字后面标一下：是主时区；和主时区不一样时，电脑在这儿
    enum Mark { case main, here }
    private var sign: Tag?, mark: Mark?
    /// 正拖着：垫一层底，浮在别的行上面
    var isLifted = false { didSet { lift.isHidden = !isLifted; layer!.zPosition = isLifted ? 1 : 0 } }
    private let ink: Ink, lift: Plate, name = TextLine(), time = TextLine(), note = TextLine(), more = TextLine(), voice = Voice(), era: Choice, grip: Grip, gone: IconButton
    private var area: NSTrackingArea?
    /// 名字从哪开始。有点的让开：点的左边和下面那个框对齐，离名字 12
    private var left: CGFloat { isInset ? 32 : 14 }

    init(_ c: City, ink: Ink) {
        city = c; self.ink = ink; let title = WorldClock.name(c); grip = Grip(L("%@，拖动或按上下键排序", title), ink: ink); lift = Plate(ink, ink.float, radius: 8, lift: .float, edge: ink.hair); weak var me: CityRow?
        era = Choice(L("%@的历法", title), least: 104, most: 104, ink: ink) { City.Era.allCases.map(\.name) } pick: { me?.onEra?(City.Era.allCases[$0]) }; gone = IconButton(delete: L("删除%@", title), ink: ink) { me?.onRemove?() }
        super.init(CGRect(x: 0, y: 0, width: 648, height: Self.high)); me = self; lift.frame = CGRect(x: 6, y: 0, width: 642, height: Self.high); lift.isHidden = true
        add(lift); add(name); add(time); add(note); add(more); addSubview(voice); add(era, 0, 8); add(gone, 620, 8); add(grip, 10, 8); grip.onDrag = { me?.onDrag?($0, $1) }; grip.onMove = { me?.onMove?($0) }; lay()
    }
    /// 历法那个下拉靠右，字长字短右边都对齐
    private func lay() { era.set(City.Era.allCases.firstIndex(of: city.era)!); era.setFrameOrigin(NSPoint(x: gone.frame.minX - 10 - era.frame.width, y: 8)) }
    func tick(_ t: Date, _ s: Settings, _ m: Mark?) {
        let says = m.map { $0 == .main ? L("主时区", of: "标记") : L("本机", of: "标记") }
        if m != mark { mark = m; sign?.removeFromSuperview(); sign = says.map { add(Tag($0, m == .main ? .blue : .plain, ink: ink), 0, 12) } }
        let z = city.timeZone, title = WorldClock.name(city), font = Fonts.text(Size.note), x = left + wide + 10
        name.set(title, Fonts.text(Size.body, .medium), ink.ink, limit: wide); name.put(left, 26.5); time.set(WorldClock.runs(t, z, s.hours, seconds: s.clockSeconds, size: Size.head, ink)); time.put(x, 29)
        sign?.setFrameOrigin(NSPoint(x: x + 130, y: 12)); let far = m == .main ? "" : WorldClock.gap(z, at: t), date = WorldClock.date(t, city), at = x + 130 + (sign.map { $0.frame.width + 8 } ?? 0), room = era.frame.minX - 10 - at
        // 主时区那行不用和自己比
        let day = WorldClock.dayName(WorldClock.day(z, at: t)).lowercased(), full = far.isEmpty ? day + " " + date : L("%@，%@ %@", far, day, date); func fits(_ s: String) -> Bool { [s].column(font, least: 0, gap: 0) <= room }
        // 佛历、日本历带着年份，时差又长时放不下：几号写着了，就不写昨天、明天；还放不下，差几小时一行、几号一行
        let one = [full, far.isEmpty ? date : far + L("，") + date].first(where: fits) ?? (far.isEmpty ? date : nil), under = one != nil ? "" : fits(day + " " + date) ? day + " " + date : date
        note.set(one ?? far, font, ink.ink2, limit: room); note.put(at, one == nil ? 18 : 26.5); more.isHidden = one != nil; more.set(under, font, ink.ink2, limit: room); more.put(at, 35); voice.frame = CGRect(x: left, y: 0, width: max(0, era.frame.minX - 10 - left), height: Self.high); voice.read(says.map { title + L("，") + $0 } ?? title, WorldClock.time(t, z, s.hours), full)
    }
    // 这一行点了没有反应，停上去不垫底，只有点变深
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a
    }
    override func mouseEntered(with event: NSEvent) { grip.isNear = true }
    override func mouseExited(with event: NSEvent) { grip.isNear = false }

    /// 按住拖的那六个点。键盘停在上面时按上下键挪；读屏软件里是两个动作：上移、下移
    private final class Grip: Press {
        var onDrag: ((CGFloat, Bool) -> Void)?, onMove: ((Int) -> Void)?
        /// 鼠标停在这一行上：点深一档；停在点上，再深一档
        var isNear = false { didSet { paint() } }
        private let ink: Ink, dots: Glyph
        private var start: CGFloat?
        init(_ label: String, ink: Ink) {
            self.ink = ink; dots = Glyph(.grip, 14, 1.6, ink.tick2); super.init(CGRect(x: 0, y: 0, width: 14, height: 28), label: label) {}; add(dots, 0, 7); onHover = { [weak self] _ in self?.paint() }; tip(L("拖动排序"), ink: ink); setAccessibilityRole(.handle)
            setAccessibilityCustomActions([NSAccessibilityCustomAction(name: L("上移")) { [weak self] in self?.onMove?(-1); return true }, NSAccessibilityCustomAction(name: L("下移")) { [weak self] in self?.onMove?(1); return true }])
        }
        private func paint() { dots.color = isOver ? ink.ink : isNear ? ink.ink2 : ink.tick2 }
        override func mouseDown(with e: NSEvent) { start = e.locationInWindow.y; NSCursor.closedHand.set() }
        override func mouseDragged(with e: NSEvent) { if let start { NSCursor.closedHand.set(); onDrag?(start - e.locationInWindow.y, false) } }
        override func mouseUp(with e: NSEvent) { if let start { onDrag?(start - e.locationInWindow.y, true) }; start = nil; NSCursor.openHand.set() }
        override func keyDown(with e: NSEvent) { switch e.keyCode { case 126: onMove?(-1); case 125: onMove?(1); default: super.keyDown(with: e) } }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
}
