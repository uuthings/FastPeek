import AppKit
import Core
import Kit

/// 大窗口里的“历史”页。左边看过去，右边看现在：上面八张小卡挑看哪一类，右边列着这一类的全部读数，点哪一样，左边就画哪一样；
/// 点图、点最高的几次，图、大数、谁在占三处一起换。
///
/// 过去的数都从历史库里取。常驻程序每五分钟才写一次盘，所以打开时和每过一分钟，请它把手里的先写下去。
final class HistoryPane: WindowPane {
    /// 在看哪一类、里面的哪一样、多长一段、点了哪一刻（没点是空的，看最高的那次）。换页、换深浅色时这一页会重建，留着
    static var kept: (kind: Kind, metric: Metric, period: Period, pin: HistorySpan.Point?) = (.temperature, .cpuTemperature, .day, nil)
    /// 刚从别处点进来看某一样：右边那一栏滚到它。不是的话，接着上次滚到的地方
    static var isSeeking = false, scrolled: CGFloat = 0
    /// 上次的柱是照哪个时区的零点分的
    private static var zone: TimeZone?
    static func look(_ m: Metric) { kept.kind = Kind(m.plain); kept.metric = m.plain; kept.pin = nil; isSeeking = true }

    /// 页头底下从这儿起能滚：窗口比内容矮时（小屏幕），下面的也看得到
    private static let low: CGFloat = 52
    private let history: History, help: HistoryHelp, opened = Date(), page = Box(), scroll: ThinScroll, tiles: [KindTile]
    private let big: Card, chart: HistoryChart, title: TextLine, note: TextLine, how = TextLine(), number = TextLine(), when = TextLine(), what = TextLine(), facts: [(name: TextLine, value: TextLine)] = [(TextLine(), TextLine()), (TextLine(), TextLine())], voice = Voice()
    private let asks: WhoCard, most: PeakCard, side: HistorySide, blank: Box
    /// 页名旁边那句：主时区和电脑的钟不一样时，写明照哪儿的时间
    private var whose: TextLine?
    /// 能挑哪几段，“全部”记够一年才有
    private var spans: [Period] = [], periods: Segments?
    /// 整页都没有记录；只有正看的这一类没有（删掉了）时，大图那张卡片上写的
    private var isEmpty = true, gone: Empty?
    private var kind: Kind { Self.kept.kind }
    private var metric: Metric { Self.kept.metric }
    private var period: Period { Self.kept.period }
    private var pin: HistorySpan.Point? { Self.kept.pin }

    /// 读出来的：正看的那样、每样今天最高的数。一条记录都没有时 record 是空的
    private var record: Record?, best: [Metric: Double] = [:], now = Date(), seen = -1, asked = -1, drawn = -1
    private var traffic: HistoryHelp.Traffic?, outages: [HistoryHelp.Outage]?, lookup = Lookup.idle, known: String?

    init(feed: Feed, ink: Ink, store: SettingsStore, history: History, help: HistoryHelp) {
        self.history = history; self.help = help; scroll = ThinScroll(page)
        // 没有电池的机型不列电池。一张宽一点一张窄一点，边都落在整点上
        let kinds = Kind.allCases.filter { $0 != .battery || feed.machine.hasBattery }, step = (Self.room + 8) / CGFloat(kinds.count)
        tiles = kinds.enumerated().map { i, k in let a = (step * CGFloat(i)).rounded(), t = KindTile(k, width: (step * CGFloat(i + 1) - 8).rounded() - a, ink: ink); t.setFrameOrigin(NSPoint(x: Self.side + a, y: Self.top - Self.low)); return t }
        big = Card(CGRect(x: Self.side, y: 176 - Self.low, width: 560, height: 346), ink: ink); chart = HistoryChart(ink: ink); (title, note) = big.head("")
        asks = WhoCard(CGRect(x: Self.side, y: 538 - Self.low, width: 272, height: 158), ink: ink); most = PeakCard(CGRect(x: Self.side + 288, y: 538 - Self.low, width: 272, height: 158), ink: ink); side = HistorySide(height: 520, ink: ink); blank = Box()
        super.init(feed: feed, ink: ink, store: store)
        if kind == .battery, !feed.machine.hasBattery { Self.look(.power) }
        whose = head(L("历史")).note; addSubview(scroll); page.add(blank, Self.side, Self.top - Self.low)
        for t in tiles { page.addSubview(t); t.onPress = { [weak self, k = t.kind] in self?.choose(k) } }
        for v in [big, asks, most] { page.addSubview(v) }; page.add(side, 600, 176 - Self.low)
        big.add(how); big.add(number, Card.pad, 87); big.add(when); big.add(what); for f in facts { big.add(f.name); big.add(f.value) }; big.add(chart, Card.pad, 108); voice.frame = CGRect(x: Card.pad, y: 48, width: 528, height: 48); big.addSubview(voice)
        chart.onPick = { [weak self] in self?.choose(pin: $0) }; most.onPick = { [weak self] in self?.choose(pin: $0) }; side.onPick = { [weak self] in self?.choose($0) }; side.onAct = { [weak self] in self?.act($0) }
        chart.who = { [weak self] t in self.flatMap { p in p.record.map { p.history.who($0.reading.blame, at: t).first?.name ?? "" } } ?? "" }
        chart.ends = { [weak self] i in self.flatMap { p in p.record.map { let s = p.history.read([p.metric], [$0.edges[i], $0.edges[i + 1]])[0]; return (s.lowest, s.highest) } } ?? (nil, nil) }
        lay()
    }
    override var needs: Set<Feed.Need> { kind.needs }
    override func leave() { Self.scrolled = side.top; super.leave() }

    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); lay() }
    private func lay() {
        let h = max(Self.height, bounds.height) - Self.low; scroll.frame = CGRect(x: 0, y: Self.low, width: Self.width, height: max(0, bounds.height - Self.low))
        // 窗口拉高了，多出来的都给右边那一栏
        page.setFrameSize(NSSize(width: Self.width, height: h)); side.setFrameSize(NSSize(width: HistorySide.width, height: h - side.frame.minY - Self.side))
    }

    // MARK: 换着看

    private func choose(period p: Period) { guard p != period else { return }; Self.kept.period = p; Self.kept.pin = nil; load() }
    /// 上面换一类，左边画这一类的主读数
    private func choose(_ k: Kind) { guard k != kind || metric != k.main else { return }; let isNew = k != kind; Self.kept.kind = k; Self.kept.metric = k.main; Self.kept.pin = nil; load(); if isNew { side.top = 0; onNeeds?() } }
    /// 右边换一样，左边画它
    private func choose(_ m: Metric) { guard m != metric else { return }; Self.kept.metric = m; Self.kept.pin = nil; load() }
    private func choose(pin p: HistorySpan.Point) { Self.kept.pin = p; point() }
    private func act(_ a: Fact.Act) {
        switch a {
        case .copy(let s): help.copy(s)
        case .ask(let p): help.ask?(p)
        case .find:
            guard let find = help.findAddress, lookup != .busy else { return }; lookup = .busy; list()
            Task { [weak self] in let r = await find(); guard let self else { return }; lookup = r.map { .found(address: $0.address, country: $0.country) } ?? .failed; list() }
        }
    }

    // MARK: 取数

    override func refresh(_ feed: Feed) {
        super.refresh(feed); let minute = Int(feed.now.time.timeIntervalSince1970 / 60)
        if minute != asked { asked = minute; history.refresh() }
        // 暂停了、常驻程序没开着，等不来新的，过几分钟也要重画：右边那头走到了现在。传感器叫什么、盘有多大，读到了才知道
        if history.version != seen || minute - drawn >= 3 || record.map({ let r = Reading(metric, feed.now, feed.machine); return r.name != $0.reading.name || r.fixed != $0.reading.fixed }) == true { load() } else { list() }
    }
    private func load() {
        // 流量和断网记录跟着历史一起写下来，它答了再看才是新的
        traffic = help.traffic?(); outages = help.outages?(); let c = Calendar.current; seen = history.version; now = feed.now.time; drawn = Int(now.timeIntervalSince1970 / 60); let firsts = history.firsts
        // 软件排名不是曲线，它记得再久，也不多出“全部”
        let early = firsts.filter { $0.key != .apps }.values.min(); choices(early, c); zoned()
        // 每一类各从自己头一条画起：有的删过，有的留得短。同样一段的一起读。
        // 正看的那样照它自己归哪一类算，不照上面选中的那张：右边那一栏里有归别类的，GPU 里的 GPU 温度、电池里的电池温度都跟着“温度”删、跟着“温度”留
        var plans: [Keep: Plan] = [:], got: [Metric: HistorySpan] = [:]; for t in tiles { plans[t.kind.keep] = Plan(period, first: firsts[t.kind.keep], now: now, calendar: c) }
        isEmpty = plans.isEmpty; empty(isEmpty); if isEmpty { record = nil; return }
        let mains = tiles.map(\.kind.main); var left = mains + (mains.contains(metric) ? [] : [metric])
        while let m = left.first { let p = plans[Keep(m)], same = left.filter { plans[Keep($0)] == p }; left.removeAll(where: same.contains); if let p { for (m, s) in zip(same, history.read(same, p.edges)) { got[m] = s } } }
        for t in tiles { t.show(Reading(t.kind.main, feed.now, feed.machine), got[t.kind.main], plans[t.kind.keep], isOn: t.kind == kind) }
        best = history.best(history.metrics, since: feed.day.start, now: now)
        // 刚装好时，排名比曲线晚记出来一会儿，那不是删掉的
        let apps = firsts[.apps] ?? now; ranked = early.map { apps.timeIntervalSince($0) < 600 } == true ? .distantPast : apps
        guard let plan = plans[Keep(metric)], let span = got[metric] else { record = nil; Self.kept.pin = nil; lost(); list(); return }; found()
        // 点的那一刻已经走出这一段，或者历史清空了
        if let p = pin, p.time < plan.edges[0] { Self.kept.pin = nil }
        // 长的一段只有每小时的，短的按分钟找
        let a = plan.edges[0], z = plan.edges[plan.edges.count - 1], isLong = switch plan.shape { case .days, .weeks, .months: true; default: false }
        record = Record(Reading(metric, feed.now, feed.machine), period, plan, span, tops: history.peaks(metric, [a, a.addingTimeInterval(isLong ? 3600 : 60), z]), now: now, calendar: c)
        // 换了主时区，柱按新的零点分过了：点着的那根没有了，回到最高的那次。曲线上的一刻、最高的几次不跟着柱走，都还在
        if Self.zone != c.timeZone, let p = pin, let r = record, r.shape != .line, !r.points.contains(where: { $0?.time == p.time }), !r.tops.contains(where: { $0.time == p.time }) { Self.kept.pin = nil }; Self.zone = c.timeZone
        // 点的要是正在记的那一分钟，后来又高了，换成新读的
        if let p = pin, now.timeIntervalSince(p.time) < 600, let q = history.read([metric], [p.time, p.time + 60])[0].points[0] { Self.kept.pin = q }
        draw(); list()
    }
    /// 软件排名从什么时候记起。比它早的问不到是谁
    private var ranked = Date.distantPast
    /// 右上角能挑哪几段。多出“全部”、或者又没有了，才重做
    private func choices(_ first: Date?, _ c: Calendar) {
        let list = Period.list(first, now: now, calendar: c); if !list.contains(period) { Self.kept.period = .year }
        if list != spans {
            periods?.removeFromSuperview(); spans = list
            let s = Segments(L("时间范围"), list.map(\.name), ink: ink) { [weak self] in self?.choose(period: list[$0]) }; periods = add(s, Self.side + Self.room - s.frame.width, 34 - (s.frame.height / 2).rounded())
        }
        periods?.set([list.firstIndex(of: period)!])
    }
    /// 一样不一样只看这一刻的钟，开着的时候也会变：哪边换了夏令时
    private func zoned() {
        let s = store.value; guard let whose, let periods else { return }
        whose.set(HomeZone.isApart(at: now) ? L("按%@时间", wedged(WorldClock.name(HomeZone.city(s)))) : "", Fonts.text(Size.note), ink.ink2, limit: periods.frame.minX - 12 - whose.frame.minX)
    }
    /// 只有正看的这一类没有记录：大图和最高的几次写一句，别的照旧
    private func lost() {
        // 模块关着的不会重新记出来，也可能从来没记过，不能说“删掉了”
        let q = Reading(metric, feed.now, feed.machine), small = Fonts.text(Size.note), topic = Kind(metric).topic, isOff = store.value.off.contains(topic)
        let sign = Empty(L("没有记录"), isOff ? off(topic) : L("已删除，从现在重新记录，一两分钟后显示曲线"), icon: .history, width: big.frame.width, ink: ink)
        gone?.removeFromSuperview(); gone = big.add(sign, 0, 40 + ((big.frame.height - 48 - sign.frame.height) / 2).rounded()); parts(true)
        title.set(q.name, Fonts.text(Size.body, .semibold), ink.ink, limit: 220); let x = Card.pad + ceil(title.width) + 8; note.set(q.note, small, ink.ink2, limit: 544 - x); note.put(x, 31)
        most.lose(q); who(q, now)
    }
    private func off(_ t: Topic) -> String { L("“%@”已停用", t.name) }
    private func found() { gone?.removeFromSuperview(); gone = nil; parts(false) }
    private func parts(_ off: Bool) { for l in [how, number, when, what] + facts.flatMap({ [$0.name, $0.value] }) { l.isHidden = off }; chart.isHidden = off; voice.isHidden = off }
    private func empty(_ on: Bool) {
        for v in tiles + [big, asks, most, side] as [NSView] { v.isHidden = on }; blank.isHidden = !on; guard on, blank.subviews.isEmpty else { return }
        let card = Card(CGRect(x: 0, y: 0, width: Self.room, height: Self.height - Self.top - Self.side), ink: ink), e = Empty(L("没有记录"), L("每分钟记录一次，一两分钟后显示曲线"), icon: .history, width: Self.room, ink: ink)
        blank.setFrameSize(card.frame.size); blank.addSubview(card); card.add(e, 0, ((card.frame.height - e.frame.height) / 2).rounded())
    }

    // MARK: 画

    /// 右边那一栏，每秒跟着变
    private func list() {
        // 查完要过一会儿读数里才写上。它一变就照它的：换了网它没有了，不能还写着旧网络的
        let n = feed.now.network.publicAddress; if n != known { known = n; if lookup != .busy { lookup = .idle } }
        guard !isEmpty else { return }
        let l = FactList(now: feed.now, day: feed.day, machine: feed.machine, settings: store.value, best: best, traffic: traffic, outages: outages, canAsk: help.ask != nil, canFind: help.findAddress != nil, lookup: lookup, given: help.hasGiven)
        side.show(l.groups(kind), on: metric, say: store.value.off.contains(kind.topic) ? off(kind.topic) : L("选择读数后显示曲线"))
        if Self.isSeeking { Self.isSeeking = false; side.top = 0; side.reveal(metric) } else if Self.scrolled > 0 { side.top = Self.scrolled }; Self.scrolled = 0
    }
    private func draw() {
        guard let r = record else { return }; let q = r.reading, small = Fonts.text(Size.note)
        title.set(q.name, Fonts.text(Size.body, .semibold), ink.ink, limit: 220)
        how.set([r.shape.each(low: q.isLow), r.since.map { L("记录始于 %@", When.brief($0, now: now)) } ?? ""].filter { !$0.isEmpty }.joined(separator: L("。")), small, ink.ink2); how.put(544, 31, .right)
        let x = Card.pad + ceil(title.width) + 8; note.set(q.note, small, ink.ink2, limit: max(0, 544 - how.width - 16 - x)); note.put(x, 31)
        // 这两个说的是过去，不变色。过 95° 一共多久，库里只记了 CPU 的
        let none = [Snapshot.unknown], of = { (v: Double?) in v.map { [q.style.show($0)] } ?? none }, isHeat = metric == .cpuTemperature
        let list: [(String, [Amount])] = [(L("平均"), of(r.average)), isHeat ? (L("超过 %@ 合计", q.style.show(Lines.heat.hot).text), r.average == nil ? none : r.hot > 0 ? When.long(r.hot) : [Amount(L("无"))]) : q.isLow ? (L("最高"), of(r.highest)) : (L("最低"), of(r.lowest))]
        var right: CGFloat = 544
        for (f, (name, value)) in zip(facts, list).reversed() {
            f.name.set(name, small, ink.ink2); f.value.set(value.runs(Size.head, ink.ink, ink)); right = (right - max(f.name.width, f.value.width)).rounded(.down); f.name.put(right, 61); f.value.put(right, 88); right -= 24
        }
        said = list.map { $0.0 + " " + ($0.1 == When.long(1) ? L("不到 1 分钟") : $0.1.text) }        // 小于号念出来别扭
        chart.show(r); most.show(r, who: { [history] in history.who(q.blame, at: $0).first?.name ?? "" }); point()
    }
    /// 读屏软件念的那两个小数
    private var said: [String] = []
    /// 正看着的那一刻：大数、图上的白圈、是谁占的、最高的几次里是哪一次
    private func point() {
        guard let r = record else { return }; let q = r.reading, p = pin ?? r.tops.first; chart.select(p); most.select(p)
        let text = p.map { [q.style.show($0.value)] } ?? [Snapshot.unknown], l = p.map { q.level($0.value) } ?? .normal
        number.set(text.runs(Size.big, l > .normal ? ink.text(l) : ink.ink, ink)); let x = (Card.pad + number.width + 12).rounded()
        // 柱是几个小时、一天、一周里最高的那次；从最高的几次里点的，可能不是那根柱的顶
        let isBest = p?.time == r.tops.first?.time, isTop = p.map { p in r.shape != .line && r.points.contains { $0?.time == p.time } } ?? false, time = p.map { When.moment($0.time, now: now) } ?? L("没有记录")
        let say = p == nil ? "" : isBest ? period.best(low: q.isLow) : isTop ? r.shape.best(low: q.isLow) : L("所选时刻")
        when.set(time, Fonts.text(), ink.ink); when.put(x, 66); what.set(say, Fonts.text(Size.note), ink.ink2); what.put(x, 87); voice.read(text.text, time, say, said.joined(separator: L("，")))
        who(q, p?.time)
    }
    private func who(_ q: Reading, _ t: Date?) {
        // CPU 按单个核算时，名单里的数乘上有几个核
        let cores = q.rank == .cpu && store.value.perCoreCPU ? Double(max(1, feed.machine.cores)) : 1, list = t.map { history.who(q.blame, at: $0) } ?? []
        // 名单比曲线记得晚的，是排名删过、留得短
        asks.show(q.question, t.map { When.moment($0, now: now) } ?? "", list, q.rank, cores: cores, isGone: list.isEmpty && t.map { $0 < ranked } == true)
    }
}

// MARK: 上面那排小卡

/// 一类一张：这一类的主读数，这段时间最高多少、怎么走的
private final class KindTile: Press {
    let kind: Kind
    private let ink: Ink, ring = Layer(), most = TextLine(), number = TextLine(), wave: Wave; private var isOn = false
    init(_ k: Kind, width w: CGFloat, ink: Ink) {
        kind = k; self.ink = ink; wave = Wave(width: w - 20, height: 22.75, ink: ink, tint: ink.tick2); super.init(CGRect(x: 0, y: 0, width: w, height: 96), label: k.name)
        let plate = Plate(ink, ink.paper, radius: 14, lift: .card, edge: ink.hair); plate.frame = bounds; add(plate); shade(ink.ink, radius: 14, over: 0.03, down: 0.06)
        // 英文里“温度”长，写短的，右边还有一个词
        add(TextLine(k == .temperature ? L("温度", of: "窄处") : k.name, Fonts.text(Size.body, .medium), ink.ink, limit: w - 20), 10, 24); add(most); add(number, 10, 52); add(wave, 10, 65.25)
        ring.frame = bounds.insetBy(dx: -1, dy: -1); ring.cornerRadius = 15; ring.borderWidth = 2; ring.borderColor = ink.accent; ring.opacity = 0; ring.zPosition = 1; add(ring); setAccessibilityRole(.radioButton)
    }
    /// 曲线太密，三十来格一格取最高的；一根根柱的，每根一个点，头上裁掉几格和大图一样
    func show(_ r: Reading, _ s: HistorySpan?, _ plan: Plan?, isOn on: Bool) {
        let word = r.isLow ? L("最低") : L("最高"); isOn = on; Motion.set(ring, "opacity", to: Float(on ? 1 : 0), Motion.move); setAccessibilityValue(on ? 1 : 0); wave.tint = on ? ink.accent : ink.tick2
        guard let s, let plan else {
            // 这一类删掉了，还没重新记出来
            most.set(word, Fonts.text(Size.note), ink.ink2); most.put(bounds.width - 10, 24, .right); number.set(L("没有记录"), Fonts.text(), ink.ink2, limit: bounds.width - 20); number.put(10, 50); wave.set([0, 0], min: 0, max: 1); setAccessibilityHelp(L("没有记录")); return
        }
        let v = r.isLow ? s.lowest : s.highest, text = v.map { [r.style.show($0)] } ?? [Snapshot.unknown]
        most.set(word, Fonts.text(Size.note), ink.ink2); most.put(bounds.width - 10, 24, .right); number.set(text.runs(Size.head, ink.ink, ink)); number.put(10, 52)
        // 顶上留一点，和大图的顶对得上
        let all = s.points.map { $0?.value }; wave.set(plan.shape == .line ? thin(all, 36, low: r.isLow) : Array(all.dropFirst(plan.skip(all.map { $0 != nil }))), min: 0, max: max(r.top(v ?? 0) * (r.fixed != nil || r.style == .degree ? 1 : 1.05), 0.01))
        setAccessibilityHelp(word + " " + text.text)
    }
}

// MARK: 底下两张

/// 那一刻是谁占的：图标、名字、排名条、多少
private final class WhoCard: Card {
    private let title: TextLine, time = TextLine(); private var rows: [Box] = [], none: Empty?
    override init(_ frame: CGRect, ink: Ink) { let t = TextLine(); title = t; super.init(frame, ink: ink); add(t, Card.pad, 31); add(time) }
    /// cores：CPU 按单个核算时有几个核，按整台电脑算是 1
    func show(_ ask: String, _ at: String, _ list: [HistoryTaker], _ rank: Rank, cores: Double, isGone: Bool) {
        title.set(ask, Fonts.text(Size.body, .semibold), ink.ink); time.set(at, Fonts.text(Size.note), ink.ink2); time.put(bounds.width - Card.pad, 31, .right)
        rows.forEach { $0.removeFromSuperview() }; none?.removeFromSuperview(); none = nil; let top = list.first?.value ?? 0
        rows = list.prefix(3).enumerated().map { i, t in
            let r = Box(240, 34), icon = Layer(), bar = Layer(), blue = Fade(), w = max(6, 40 * CGFloat(top > 0 ? t.value / top : 0)); var p = Proc(id: 0, name: t.name); p.path = t.path
            icon.contents = AppIcon.image(p); icon.frame = CGRect(x: 0, y: 7, width: 20, height: 20); r.add(icon); r.add(TextLine(t.name, Fonts.text(), ink.ink, limit: 88), 30, 21.5)
            // 颜色照最长的那根铺，短的只露出前面浅的一截
            bar.frame = CGRect(x: 128, y: 14, width: w, height: 6); bar.cornerRadius = 3; bar.masksToBounds = true; blue.frame = CGRect(x: 0, y: 0, width: 40, height: 6); blue.startPoint = CGPoint(x: 0, y: 0.5); blue.endPoint = CGPoint(x: 1, y: 0.5); blue.colors = [ink.accent2, ink.accent]; bar.addSublayer(blue); r.add(bar)
            let much = Format.by(rank, t.value * cores); r.add(TextLine([much].runs(Size.row, ink.ink, ink)), 178, 22); r.add(Voice(r.bounds), 0, 0).read(t.name, much.text); return add(r, Card.pad, 44 + CGFloat(i) * 34)
        }
        if list.isEmpty { none = add(isGone ? Empty(L("没有记录"), L("当时的排名已删除"), icon: .history, width: bounds.width, ink: ink) : Empty(L("无占用记录"), icon: .done, width: bounds.width, ink: ink), 0, isGone ? 28 : 44) }
    }
}

/// 最高的几次：多少、什么时候、是谁。点了就看那一刻
final class PeakCard: Card {
    var onPick: ((HistorySpan.Point) -> Void)?
    private let title: TextLine, hint = TextLine(), few = TextLine(); private var rows: [(row: Press, wash: Layer, point: HistorySpan.Point)] = [], none: Empty?
    override init(_ frame: CGRect, ink: Ink) { let t = TextLine(); title = t; super.init(frame, ink: ink); add(t, Card.pad, 31); add(hint); add(few) }
    /// 这一类删掉了，还没重新记出来
    func lose(_ q: Reading) {
        rows.forEach { $0.row.removeFromSuperview() }; rows = []; none?.removeFromSuperview(); title.set(q.peaks(3), Fonts.text(Size.body, .semibold), ink.ink); for l in [hint, few] { l.set("", Fonts.text(Size.note), ink.ink2) }
        none = add(Empty(L("没有记录"), L("有记录后显示"), icon: .history, width: bounds.width, ink: ink), 0, 28)
    }
    func show(_ r: Record, who: (Date) -> String) {
        none?.removeFromSuperview(); none = nil; let q = r.reading, right = bounds.width - Card.pad, small = Fonts.text(Size.note); title.set(q.peaks(r.tops.count), Fonts.text(Size.body, .semibold), ink.ink); hint.set(r.tops.isEmpty ? L("没有记录") : L("点击查看对应时刻"), small, ink.ink2); hint.put(right, 31, .right)
        rows.forEach { $0.row.removeFromSuperview() }; let values = r.tops.map { TextLine([q.style.show($0.value)].runs(Size.row, ink.ink, ink)) }, wide = values.map(\.width).max() ?? 0, x = (8 + wide + 10).rounded(.up)
        let times = r.tops.map { TextLine(When.brief($0.time, now: r.now, calendar: r.calendar), Fonts.text(), ink.ink) }
        rows = r.tops.enumerated().map { i, p in
            let name = who(p.time), b = Press(CGRect(x: 0, y: 0, width: 256, height: 34), label: [q.style.show(p.value).text, When.moment(p.time, now: r.now, calendar: r.calendar), name].filter { !$0.isEmpty }.joined(separator: L("，"))) { [weak self] in self?.onPick?(p) }, wash = Layer()
            wash.frame = b.bounds; wash.cornerRadius = 8; wash.backgroundColor = ink.accentWash; b.add(wash); b.shade(ink.ink, radius: 8); b.add(values[i], 8, 22); b.add(times[i], x, 21.5); b.add(TextLine(name, small, ink.ink2, limit: max(0, 238 - x - times[i].width)), 248, 21.5, .right); add(b, 8, 44 + CGFloat(i) * 34); return (b, wash, p)
        }
        // 还没记满这一段，后面会有
        few.set(r.tops.count < 3 && !r.tops.isEmpty && r.since != nil ? L("记录时间较长后显示三次") : "", small, ink.ink2); few.put(Card.pad, 44 + CGFloat(rows.count) * 34 + 18)
    }
    func select(_ p: HistorySpan.Point?) { for r in rows { let isOn = r.point.time == p?.time; r.wash.isHidden = !isOn; r.row.setAccessibilitySelected(isOn) } }
}
