import AppKit
import Core
import Kit

/// 大窗口里的“历史”页。左边看过去，右边看现在：上面八张小卡挑看哪一类，右边列着这一类的全部读数，点哪一样，左边就画哪一样；
/// 点图、点最高的几次，图、大数、谁在占三处一起换。画成柱的，选中哪一根，就能点进去只看那个月、那一周、那一天，一层一层进，一层一层退。
///
/// 过去的数都从历史库里取。常驻程序每五分钟才写一次盘，所以打开时和每过一分钟，请它把手里的先写下去。
final class HistoryPane: WindowPane {
    /// 点了哪一刻，或者点了哪一根没有记录的柱（它从哪开始）
    enum Pin: Equatable {
        case at(HistorySpan.Point), void(Date)
        var time: Date { switch self { case .at(let p): p.time; case .void(let t): t } }
        var point: HistorySpan.Point? { if case .at(let p) = self { p } else { nil } }
    }
    /// 点进去的一层：看的哪一段；进来时外面选着哪一刻、看的哪一样、照哪个时区分的
    struct Layer { var part: Part, pin: Pin?, metric: Metric, zone: TimeZone }
    /// 换页、换深浅色时这一页会重建，这些留着；关了窗口就从头来
    struct Kept {
        /// 在看哪一类、里面的哪一样
        var kind = Kind.temperature, metric = Metric.cpuTemperature
        /// 看多长一段。own 是“自定义”里填的，换到别的再换回来还是它
        var period = Period.day, own = Own.load()
        /// 点进去的一层层，最后一个是正在看的
        var into: [Layer] = []
        /// 小卡写哪个数
        var stat = Stat.high
        /// 没点是空的，看最高的那次
        var pin: Pin?
        /// 刚从里面退出来，读数或者时区换过了：要选中管着这一刻的那一根柱
        var seek: Date?
    }
    static var kept = Kept()
    /// 刚从别处点进来看某一样：右边那一栏滚到它。不是的话，接着上次滚到的地方
    static var isSeeking = false, scrolled: CGFloat = 0
    /// 上次的柱是照哪个时区的零点分的
    private static var zone: TimeZone?
    static func look(_ m: Metric) { kept.kind = Kind(m.plain); kept.metric = m.plain; kept.into = []; kept.pin = nil; kept.seek = nil; isSeeking = true }
    /// 关了窗口：下次打开从头来，自定义填的那个数另外存着
    static func forget() { kept = Kept(); scrolled = 0 }

    /// 页头底下从这儿起能滚：窗口比内容矮时（小屏幕），下面的也看得到
    private static let low: CGFloat = 52
    private let history: History, help: HistoryHelp, opened = Date(), page = Box(), scroll: ThinScroll, tiles: [KindTile]
    private let big: Card, chart: HistoryChart, title: TextLine, note: TextLine, how = TextLine(), number = TextLine(), when = TextLine(), what = TextLine(), facts: [(name: TextLine, value: TextLine)] = [(TextLine(), TextLine()), (TextLine(), TextLine())], voice = Voice()
    /// 看选中的那一段；从那一段退出来
    private let look: PushButton, back: PushButton
    private let asks: WhoCard, most: PeakCard, side: HistorySide, blank: Box
    private var stats: Segments?, periods: Segments?, span: SpanBox?
    private lazy var toast: Toast = { let t = Toast(ink); addSubview(t); return t }()
    /// 整页都没有记录；只有正看的这一类没有（删掉了，或者点进去的那一段里没有）时，大图那张卡片上写的
    private var isEmpty = true, gone: Empty?
    private var kind: Kind { Self.kept.kind }
    private var metric: Metric { Self.kept.metric }
    private var period: Period { Self.kept.period }
    private var pin: Pin? { Self.kept.pin }
    /// 点进去看的那一段。在外面是空的
    private var part: Part? { Self.kept.into.last?.part }
    private var reach: Reach { part.map(Reach.part) ?? period.reach(Self.kept.own) }

    /// 读出来的：正看的那样、每样今天最高的数。一条记录都没有时 record 是空的
    private var record: Record?, best: [Metric: Double] = [:], now = Date(), seen = -1, asked = -1, drawn = -1
    private var traffic: HistoryHelp.Traffic?, outages: [HistoryHelp.Outage]?, lookup = Lookup.idle, known: String?

    init(feed: Feed, ink: Ink, store: SettingsStore, history: History, help: HistoryHelp) {
        self.history = history; self.help = help; scroll = ThinScroll(page)
        // 没有电池的机型不列电池。一张宽一点一张窄一点，边都落在整点上
        let kinds = Kind.allCases.filter { $0 != .battery || feed.machine.hasBattery }, step = (Self.room + 8) / CGFloat(kinds.count)
        tiles = kinds.enumerated().map { i, k in let a = (step * CGFloat(i)).rounded(), t = KindTile(k, width: (step * CGFloat(i + 1) - 8).rounded() - a, ink: ink); t.setFrameOrigin(NSPoint(x: Self.side + a, y: Self.top - Self.low)); return t }
        big = Card(CGRect(x: Self.side, y: 176 - Self.low, width: 560, height: 346), ink: ink); chart = HistoryChart(ink: ink); (title, note) = big.head("")
        look = PushButton(L("查看"), small: true, ink: ink); back = PushButton(L("返回"), small: true, icon: .back, ink: ink)
        asks = WhoCard(CGRect(x: Self.side, y: 538 - Self.low, width: 272, height: 158), ink: ink); most = PeakCard(CGRect(x: Self.side + 288, y: 538 - Self.low, width: 272, height: 158), ink: ink); side = HistorySide(height: 520, ink: ink); blank = Box()
        super.init(feed: feed, ink: ink, store: store)
        if kind == .battery, !feed.machine.hasBattery { Self.look(.power) }
        let name = head(L("历史")).title, s = Segments(L("卡片数值"), Stat.allCases.map(\.short), pad: 10, says: Stat.allCases.map(\.name), ink: ink) { [weak self] in self?.choose(Stat(rawValue: $0)!) }, p = Segments(L("时间范围"), Period.allCases.map(\.short), pad: 10, says: Period.allCases.map(\.name), ink: ink) { [weak self] in self?.choose(period: Period(rawValue: $0)!) }
        stats = add(s, Self.side + ceil(name.width) + 12, 20); periods = add(p, Self.side + Self.room - p.frame.width, 20); s.set([Self.kept.stat.rawValue])
        addSubview(scroll); page.add(blank, Self.side, Self.top - Self.low)
        for t in tiles { page.addSubview(t); t.onPress = { [weak self, k = t.kind] in self?.choose(k) } }
        for v in [big, asks, most] { page.addSubview(v) }; page.add(side, 600, 176 - Self.low)
        big.add(back, Card.pad, 14); big.add(how); big.add(number, Card.pad, 87); big.add(when); big.add(what); for f in facts { big.add(f.name); big.add(f.value) }; voice.frame = CGRect(x: Card.pad, y: 48, width: 528, height: 48); big.addSubview(voice); big.add(look, 0, 70); big.add(chart, Card.pad, 108)
        chart.onPick = { [weak self] in self?.choose(pin: .at($0)) }; chart.onVoid = { [weak self] in self?.choose(pin: .void($0)) }; most.onPick = { [weak self] in self?.choose(pin: .at($0)) }; side.onPick = { [weak self] in self?.choose($0) }; side.onAct = { [weak self] in self?.act($0) }
        look.onPress = { [weak self] in self?.enter() }; back.onPress = { [weak self] in self?.leavePart() }
        chart.who = { [weak self] t in self.flatMap { p in p.record.map { p.history.who($0.reading.blame, at: t).first?.name ?? "" } } ?? "" }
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

    /// 点进去以后，点正亮着的那个也是离开
    private func choose(period p: Period) { guard p != period || part != nil else { return }; Self.kept.period = p; surface(); load() }
    /// 回到最外面，从最高的那次看起
    private func surface() { Self.kept.into = []; Self.kept.pin = nil; Self.kept.seek = nil }
    private func choose(_ s: Stat) { Self.kept.stat = s; stats?.set([s.rawValue]); for t in tiles { t.stat = s } }
    /// 上面换一类，左边画这一类的主读数
    private func choose(_ k: Kind) { guard k != kind || metric != k.main else { return }; let isNew = k != kind; Self.kept.kind = k; Self.kept.metric = k.main; Self.kept.pin = nil; load(); if isNew { side.top = 0; onNeeds?() } }
    /// 右边换一样，左边画它
    private func choose(_ m: Metric) { guard m != metric else { return }; Self.kept.metric = m; Self.kept.pin = nil; load() }
    private func choose(pin p: Pin) { Self.kept.pin = p; point() }
    /// 自定义：填了个数、换了单位。换单位数不变；填多了、换了单位装不下的，改成最长，说一声为什么。many 是粘贴来的超过了四位
    private func choose(_ n: Int, _ u: Own.Unit, many: Bool = false) {
        let s = store.value, new = Own(n, u).fit(s), top = Own.most(u, s), isOver = n > top || many && top == Own.most
        if new != Self.kept.own { Self.kept.own = new; new.save(); surface(); load() }; span?.set(new)
        if isOver {
            let days = Own(top, u).text, t = toast; t.setFrameOrigin(NSPoint(x: (bounds.width - t.frame.width) / 2, y: bounds.height - 68))
            t.say(top == Own.most || Own.kept(s) == nil ? L("最长 %@", days) : L("已改为 %@，与保留时间一致", days), icon: .info)
        }
    }
    /// 点进去看选中的那一根
    private func enter() {
        guard let r = record, let p = pin ?? r.tops.first.map(Pin.at), let i = r.cell(p.time), let part = r.aim(i) else { return }; let isHeld = window?.firstResponder === look
        Self.kept.into.append(Layer(part: part, pin: p, metric: metric, zone: r.calendar.timeZone)); Self.kept.pin = nil; load(); if isHeld { window?.makeFirstResponder(back) }
    }
    /// 退一层
    private func leavePart() { guard part != nil else { return }; let isHeld = window?.firstResponder === back; out(); load(); if isHeld { window?.makeFirstResponder(part == nil ? look : back) } }
    /// 外面原来选着哪一根还选着。在里面换过读数、换过主时区的，选管着那一刻的那一根
    private func out() {
        let x = Self.kept.into.removeLast(); Self.kept.pin = nil; Self.kept.seek = nil
        if x.metric == metric, x.zone == Calendar.current.timeZone { Self.kept.pin = x.pin } else { Self.kept.seek = x.pin?.time }
    }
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
        traffic = help.traffic?(); outages = help.outages?(); let c = Calendar.current, s = store.value; seen = history.version; now = feed.now.time; drawn = Int(now.timeIntervalSince1970 / 60); let firsts = history.firsts
        // 设置里改短了保留时间，填着的数跟着改短
        let own = Self.kept.own.fit(s); if own != Self.kept.own { Self.kept.own = own; own.save(); if period == .own, part == nil { Self.kept.pin = nil } }; tools()
        // 每一类各从自己头一条画起：有的删过，有的留得短。
        // 正看的那样照它自己归哪一类算，不照上面选中的那张：右边那一栏里有归别类的，GPU 里的 GPU 温度、电池里的电池温度都跟着“温度”删、跟着“温度”留
        let mains = tiles.map(\.kind.main), kinds = Set(mains.map { Keep($0) }), all = mains + (mains.contains(metric) ? [] : [metric])
        let born = Dictionary(uniqueKeysWithValues: kinds.union([Keep(metric)]).compactMap { k in Plan.born(firsts[k], days: s.days(k), now: now, calendar: c).map { (k, $0) } })
        var plans: [Keep: Plan] = [:], got: [Metric: HistorySpan] = [:]
        while true {
            plans = [:]; got = [:]; for (k, t) in born { plans[k] = Plan(reach, first: t, now: now, calendar: c) }
            // 同样一段的一起读
            var left = all; while let m = left.first { let p = plans[Keep(m)], same = left.filter { plans[Keep($0)] == p }; left.removeAll(where: same.contains); if let p { for (m, x) in zip(same, history.read(same, p.edges, hourly: !(p.shape == .line))) { got[m] = x } } }
            guard part != nil else { break }
            // 点进去的那一段里一条都没有的，不画一张空图。八类都没有了（改短了保留时间、删掉了、换了主时区），退到外面还有的那一层
            for (m, x) in got where x.seconds == 0 { got[m] = nil }; if mains.contains(where: { got[$0] != nil }) { break }; out()
        }
        isEmpty = part == nil && !kinds.contains { plans[$0] != nil }; empty(isEmpty); if isEmpty { record = nil; Self.kept.pin = nil; Self.kept.seek = nil; return }
        for t in tiles { let m = t.kind.main; t.show(Reading(m, feed.now, feed.machine), got[m], plans[t.kind.keep], stat: Self.kept.stat, isOn: t.kind == kind) }
        best = history.best(history.metrics, since: feed.day.start, now: now)
        // 刚装好时，排名比曲线晚记出来一会儿，那不是删掉的
        let apps = firsts[.apps] ?? now, early = firsts.filter { $0.key != .apps }.values.min(); ranked = early.map { apps.timeIntervalSince($0) < 600 } == true ? .distantPast : apps
        guard let plan = plans[Keep(metric)], let span = got[metric] else { record = nil; Self.kept.pin = nil; Self.kept.seek = nil; lost(); list(); return }; found()
        // 长的一段只有每小时的，短的按分钟找
        let a = plan.edges[0], z = plan.edges[plan.edges.count - 1]
        // 点的那一刻已经走出这一段，或者历史清空了
        if let p = pin, p.time < a || p.time >= z { Self.kept.pin = nil }
        let r = Record(Reading(metric, feed.now, feed.machine), reach, plan, span, tops: history.peaks(metric, [a, a.addingTimeInterval(plan.isOld(now) ? 3600 : 60), z]), born: born[Keep(metric)], now: now, calendar: c); record = r
        // 换了主时区，柱按新的零点分过了：点着的那根没有了，回到最高的那次。曲线上的一刻、最高的几次不跟着柱走，都还在
        if Self.zone != c.timeZone, let p = pin?.point, !r.shape.isLine, !r.points.contains(where: { $0?.time == p.time }), !r.tops.contains(where: { $0.time == p.time }) { Self.kept.pin = nil }; Self.zone = c.timeZone
        // 点着的是没有记录的一根：又记出来了，或者格子挪了，换成那一根现在的样子
        if let t = Self.kept.seek ?? (pin?.point == nil ? pin?.time : nil) { Self.kept.pin = r.shape.isLine ? nil : r.cell(t).map { i in r.points[i].map(Pin.at) ?? .void(r.edges[i]) } }; Self.kept.seek = nil
        // 点的要是正在记的那一分钟，后来又高了，换成新读的
        if let p = pin?.point, now.timeIntervalSince(p.time) < 600, let q = history.read([metric], [p.time, p.time + 60])[0].points[0] { Self.kept.pin = .at(q) }
        draw(); list()
    }
    /// 软件排名从什么时候记起。比它早的问不到是谁
    private var ranked = Date.distantPast
    /// 页头右边：时间范围，选了“自定义”，它左边紧挨着出来“最近 3 天”
    private func tools() {
        periods?.set([period.rawValue]); guard period == .own, let periods else { span?.removeFromSuperview(); span = nil; return }
        if span == nil { let b = SpanBox(ink: ink) { [weak self] in self?.choose($0, $1, many: $2) }; span = add(b, periods.frame.minX - 12 - b.frame.width, 20) }; span?.set(Self.kept.own)
    }
    /// 只有正看的这一类没有记录：大图和最高的几次写一句，别的照旧
    private func lost() {
        // 模块关着的不会重新记出来，也可能从来没记过，不能说“删掉了”。点进去看的一段里没有，不说为什么
        let q = Reading(metric, feed.now, feed.machine), topic = Kind(metric).topic, isOff = store.value.off.contains(topic)
        let sign = Empty(L("没有记录"), part != nil ? "" : isOff ? off(topic) : L("已删除，从现在重新记录，一两分钟后显示曲线"), icon: .history, width: big.frame.width, ink: ink)
        gone?.removeFromSuperview(); gone = big.add(sign, 0, 40 + ((big.frame.height - 48 - sign.frame.height) / 2).rounded()); parts(true); name(q, room: 544)
        most.lose(q, isInside: part != nil); who(q, now)
    }
    private func off(_ t: Topic) -> String { L("“%@”已停用", t.name) }
    private func found() { gone?.removeFromSuperview(); gone = nil; parts(false) }
    private func parts(_ off: Bool) { for l in [how, number, when, what] + facts.flatMap({ [$0.name, $0.value] }) { l.isHidden = off }; chart.isHidden = off; voice.isHidden = off; look.isHidden = off }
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
    /// 大图的标题：这一样叫什么、是什么。点进去以后，前面是“返回”，后面写看的是哪一段。room 是写到哪为止
    private func name(_ q: Reading, room: CGFloat) {
        back.isHidden = part == nil; let small = Fonts.text(Size.note), x = part == nil ? Card.pad : back.frame.maxX + 6
        title.set(q.name, Fonts.text(Size.body, .semibold), ink.ink, limit: 220); title.put(x, 31); let next = x + ceil(title.width) + 6
        if let part { note.set(part.name(now: now), Fonts.text(), ink.ink, limit: max(0, room - next)) } else {
            // 右边写得长，说明写不全的就不写，不留半句
            note.set(q.note, small, ink.ink2); if note.width > room - next { note.set("", small, ink.ink2) }
        }; note.put(next, 31)
    }
    private func draw() {
        guard let r = record else { return }; let q = r.reading, small = Fonts.text(Size.note)
        // 点进去以后不写从哪开始记的：外面写着，横轴上也看得出
        how.set([r.shape.each(low: q.isLow), r.since.map { L("记录始于 %@", r.brief($0)) } ?? ""].filter { !$0.isEmpty }.joined(separator: L("。")), small, ink.ink2); how.put(544, 31, .right); name(q, room: 544 - how.width - 16)
        // 这两个说的是过去，不变色。过 95° 一共多久，库里只记了 CPU 的
        let none = [Snapshot.unknown], of = { (v: Double?) in v.map { [q.style.show($0)] } ?? none }, isHeat = metric == .cpuTemperature
        let list: [(String, [Amount])] = [(L("平均"), of(r.average)), isHeat ? (L("超过 %@ 合计", q.style.show(Lines.heat.hot).text), r.average == nil ? none : r.hot > 0 ? When.long(r.hot) : [Amount(L("无"))]) : q.isLow ? (L("最高"), of(r.highest)) : (L("最低"), of(r.lowest))]
        var right: CGFloat = 544
        for (f, (name, value)) in zip(facts, list).reversed() {
            f.name.set(name, small, ink.ink2); f.value.set(value.runs(Size.head, ink.ink, ink)); right = (right - max(f.name.width, f.value.width)).rounded(.down); f.name.put(right, 61); f.value.put(right, 88); right -= 24
        }; free = right
        said = list.map { $0.0 + " " + ($0.1 == When.long(1) ? L("不到 1 分钟") : $0.1.text) }        // 小于号念出来别扭
        chart.show(r); most.show(r, who: { [history] in history.who(q.blame, at: $0).first?.name ?? "" }); point()
    }
    /// 读屏软件念的那两个小数；它们左边空到哪儿
    private var said: [String] = [], free: CGFloat = 0
    /// 正看着的那一刻：大数、图上的白圈、是谁占的、最高的几次里是哪一次
    private func point() {
        guard let r = record else { return }; let q = r.reading, now = pin ?? r.tops.first.map(Pin.at), p = now?.point, i = now.flatMap { r.cell($0.time) }, to = i.flatMap(r.aim); chart.select(p, void: now?.time); most.select(p)
        let text = p.map { [q.style.show($0.value)] } ?? [Snapshot.unknown], l = p.map { q.level($0.value) } ?? .normal
        number.set(p == nil ? [.init(Snapshot.unknown.text, Fonts.number(Size.big), ink.ink2)] : text.runs(Size.big, l > .normal ? ink.text(l) : ink.ink, ink)); let x = (Card.pad + number.width + 12).rounded(), small = Fonts.text(Size.note)
        // 柱是几个小时、一天、一周里最高的那次；从最高的几次里点的，可能不是那根柱的顶
        let isBest = p != nil && p?.time == r.tops.first?.time, isTop = p.map { p in !r.shape.isLine && r.points.contains { $0?.time == p.time } } ?? false
        // 没有记录的写是哪一段：几个小时一根的写从几点到几点，别的写它叫什么
        var isHours = false; if case .hours = r.shape { isHours = true }
        let time = p.map { When.moment($0.time, now: r.now, calendar: r.calendar) } ?? i.map { isHours ? r.time($0..<$0 + 1) : to?.name(now: r.now, calendar: r.calendar) ?? "" } ?? "", say = p == nil ? L("没有记录") : isBest ? r.reach.best(low: q.isLow) : isTop ? r.shape.best(low: q.isLow) : L("所选时刻")
        // 主时区和电脑的钟不一样时，写明是哪儿的时间。没有钟点的不写。一样不一样要看这一刻，开着的时候也会变：哪边换了夏令时
        let zone = (p != nil || isHours && i != nil) && HomeZone.isApart(at: self.now) ? L("%@时间", apart(WorldClock.name(HomeZone.city(store.value)))) : ""
        when.set(time, Fonts.text(), ink.ink); if !zone.isEmpty { when.set([.init(time, Fonts.text(), ink.ink), .init(zone, small, ink.ink2, gap: 8, limit: max(0, free - x - when.width - 8))]) }; when.put(x, 63); what.set(say, small, ink.ink2); what.put(x, 86)
        // 去看选中的那一段。那一段没有记录时按不动。里面的不写年份，标题上有
        look.isHidden = to == nil
        if let to {
            let name = to.name(now: r.now, calendar: r.calendar, year: part == nil); look.set(L("查看%@", (Tongue.isChinese && name.first?.isNumber == true ? " " : "") + name))
            look.isShut = p == nil && !hasAny(to, r.calendar); look.setFrameOrigin(NSPoint(x: x + ceil(what.width) + 8, y: 70))
        }
        voice.read(text.text, [time, zone].filter { !$0.isEmpty }.joined(separator: " "), say, said.joined(separator: L("，"))); who(q, p?.time, or: time)
    }
    /// 选中的那根没有记录，它要去看的那一段里有没有。去看的可能比这根柱宽：四小时、两小时一根的看那一整天，头一根柱只有半个月的看那整个月
    private func hasAny(_ p: Part, _ c: Calendar) -> Bool {
        guard let r = record, let plan = Plan(.part(p), first: r.born, now: r.now, calendar: c) else { return false }
        return history.read([metric], plan.edges, hourly: plan.shape != .line)[0].seconds > 0
    }
    /// t 空着是点中了没有记录的一根，word 写它是哪一段
    private func who(_ q: Reading, _ t: Date?, or word: String = "") {
        // CPU 按单个核算时，名单里的数乘上有几个核
        let cores = q.rank == .cpu && store.value.perCoreCPU ? Double(max(1, feed.machine.cores)) : 1, list = t.map { history.who(q.blame, at: $0) } ?? []
        // 名单比曲线记得晚的，是排名删过、留得短
        asks.show(q.question, t.map { When.moment($0, now: now) } ?? word, list, q.rank, cores: cores, why: !list.isEmpty ? nil : t == nil ? .void : t! < ranked ? .gone : .idle)
    }
}

/// “最近 3 天”：填一个数，挑一个单位
final class SpanBox: Box {
    private let field: CountEntry, units: Segments
    /// 当前的单位
    private var unit = Own.Unit.day
    /// change 给的是填了几、什么单位，和是不是粘贴来的、超过了四位
    init(ink: Ink, change: @escaping (Int, Own.Unit, Bool) -> Void) {
        let t = TextLine(L("最近", of: "自定义"), Fonts.text(), ink.ink), w = ceil(t.width) + 6; var pick: (Int) -> Void = { _ in }
        field = CountEntry(ink: ink); units = Segments(L("单位"), Own.Unit.allCases.map(\.letter), each: 28, says: Own.Unit.allCases.map(\.name), ink: ink) { pick($0) }
        super.init(CGRect(x: 0, y: 0, width: w + 52 + 6 + units.frame.width, height: 28)); add(t, 0, 19); add(field, w, 0); add(units, w + 58, 0)
        field.take = { [weak self] in if let self { change($0, unit, $1) } }; pick = { [weak self] in if let self, let u = Own.Unit(rawValue: $0), u != unit { change(field.value, u, false) } }
    }
    func set(_ own: Own) { unit = own.unit; units.set([own.unit.rawValue]); field.value = own.n }
}

/// 只收数字、最多四位的一格。别的字、第五位都打不进去，全角的数字照收；粘贴来的超过四位，当成填多了。留空、填 0，离开时回到上次的数
final class CountEntry: Entry {
    /// 离开时叫：填了几，是不是粘贴来的、超过了四位
    var take: ((Int, Bool) -> Void)?
    /// 上次的数
    var value = 0 { didSet { if !isEditing { write() } } }
    private var last = "", isMany = false
    init(ink: Ink) {
        super.init(L("时长"), align: .center, number: true, size: Size.body, width: 52, ink: ink); onChange = { [weak self] in self?.sift($0) }
        onKey = { [weak self] k in guard let self, let d = [.up: 1, .down: -1][k] else { return false }; put(String(min(max((Int(text) ?? value) + d, 1), Own.most))); return true }
    }
    private func write() { last = String(value); isMany = false; if text != last { text = last } }
    private func put(_ s: String, at i: Int? = nil) { last = s; text = s; caret = i ?? s.count }
    private func sift(_ s: String) {
        func digits(_ s: some Sequence<Character>) -> String { String(s.compactMap { c in c.unicodeScalars.first.flatMap { u in (0x30...0x39).contains(u.value) ? c : (0xFF10...0xFF19).contains(u.value) ? Character(UnicodeScalar(u.value - 0xFEE0)!) : nil } }) }
        let new = digits(s), before = digits(s.utf16.prefix(caret).map { Character(UnicodeScalar($0) ?? " ") }).count
        guard new.count > 4 else { isMany = false; if new != s { put(new, at: before) } else { last = new }; return }
        // 光标前面那个字拿掉就是原来的，是多打了一个：退回去，光标也退一格。不然是粘贴来的
        var was = new; if before > 0 { was.remove(at: was.index(was.startIndex, offsetBy: before - 1)) }
        isMany = was != last; if isMany { put(String(Own.most)) } else { put(last, at: before - 1) }
    }
    override func finish() { if let n = Int(text), n > 0 { take?(n, isMany) }; write() }
}

// MARK: 上面那排小卡

/// 一类一张：这一类的主读数，这段时间最高、平均还是最低是多少，怎么走的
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
    /// 读出来的：三样数各是多少，三样小曲线各怎么走。换着看时不用再读
    private var amounts: [Stat: Double] = [:], lines: [Stat: [Double?]] = [:], reading: Reading?, top = 1.0
    var stat = Stat.high { didSet { if stat != oldValue { paint() } } }
    /// 曲线太密，收成三十来格；一根根柱的，每根一个点。没有记录的贴着底边，头上、尾上也画出来，头上裁掉几格都和大图一样
    func show(_ r: Reading, _ s: HistorySpan?, _ plan: Plan?, stat now: Stat, isOn on: Bool) {
        isOn = on; Motion.set(ring, "opacity", to: Float(on ? 1 : 0), Motion.move); setAccessibilityValue(on ? 1 : 0); wave.tint = on ? ink.accent : ink.tick2; reading = r; amounts = [:]; lines = [:]
        if let s, let plan {
            // 从头一条记录画起；看一整天的从 0 点画起，那天在第几个钟点就画在哪儿
            var all = Array(s.points.dropFirst(plan.skip(s.points.map { $0 != nil }))); if plan.shape == .line, plan.axis == nil { all = Array(all.drop { $0 == nil }) }
            for x in Stat.allCases { amounts[x] = x.of(s); lines[x] = plan.shape == .line ? thin(all, 36, x, low: r.isLow) : all.map { $0.map { x.of($0, low: r.isLow) } } }
            // 顶上留一点，和大图的顶对得上
            top = max(r.top(s.highest ?? 0) * (r.fixed != nil || r.style == .degree ? 1 : 1.05), 0.01)
        }
        stat = now; paint()
    }
    private func paint() {
        guard let r = reading else { return }; most.set(stat.short, Fonts.text(Size.note), ink.ink2); most.put(bounds.width - 10, 24, .right)
        guard let line = lines[stat] else {
            // 这一类删掉了，还没重新记出来；或者点进去的那一段里没有它
            number.set(L("没有记录"), Fonts.text(), ink.ink2, limit: bounds.width - 20); number.put(10, 50); wave.set([], min: 0, max: 1, head: .foot); setAccessibilityHelp(L("没有记录")); return
        }
        let text = amounts[stat].map { [r.style.show($0)] } ?? [Snapshot.unknown]; number.set(text.runs(Size.head, ink.ink, ink)); number.put(10, 52)
        wave.set(line, min: 0, max: top, head: (line.first ?? nil) == nil ? .foot : .none, tail: (line.last ?? nil) == nil ? .foot : .none); setAccessibilityHelp(stat.name + " " + text.text)
    }
}

// MARK: 底下两张

/// 那一刻是谁占的：图标、名字、排名条、多少
private final class WhoCard: Card {
    private let title: TextLine, time = TextLine(); private var rows: [Box] = [], none: Empty?
    override init(_ frame: CGRect, ink: Ink) { let t = TextLine(); title = t; super.init(frame, ink: ink); add(t, Card.pad, 31); add(time) }
    /// 一个都列不出来是为什么：那时候的名单删掉了；没人在占；点中的那一根没有记录
    enum Why { case gone, idle, void }
    /// cores：CPU 按单个核算时有几个核，按整台电脑算是 1
    func show(_ ask: String, _ at: String, _ list: [HistoryTaker], _ rank: Rank, cores: Double, why: Why?) {
        title.set(ask, Fonts.text(Size.body, .semibold), ink.ink); time.set(at, Fonts.text(Size.note), ink.ink2); time.put(bounds.width - Card.pad, 31, .right)
        rows.forEach { $0.removeFromSuperview() }; none?.removeFromSuperview(); none = nil; let top = list.first?.value ?? 0
        rows = list.prefix(3).enumerated().map { i, t in
            let r = Box(240, 34), icon = Layer(), bar = Layer(), blue = Fade(), w = max(6, 40 * CGFloat(top > 0 ? t.value / top : 0)); var p = Proc(id: 0, name: t.name); p.path = t.path
            icon.contents = AppIcon.image(p); icon.frame = CGRect(x: 0, y: 7, width: 20, height: 20); r.add(icon); r.add(TextLine(t.name, Fonts.text(), ink.ink, limit: 88), 30, 21.5)
            // 颜色照最长的那根铺，短的只露出前面浅的一截
            bar.frame = CGRect(x: 128, y: 14, width: w, height: 6); bar.cornerRadius = 3; bar.masksToBounds = true; blue.frame = CGRect(x: 0, y: 0, width: 40, height: 6); blue.startPoint = CGPoint(x: 0, y: 0.5); blue.endPoint = CGPoint(x: 1, y: 0.5); blue.colors = [ink.accent2, ink.accent]; bar.addSublayer(blue); r.add(bar)
            let much = Format.by(rank, t.value * cores); r.add(TextLine([much].runs(Size.row, ink.ink, ink)), 178, 22); r.add(Voice(r.bounds), 0, 0).read(t.name, much.text); return add(r, Card.pad, 44 + CGFloat(i) * 34)
        }
        if let why { none = add(why == .idle ? Empty(L("无占用记录"), icon: .done, width: bounds.width, ink: ink) : Empty(L("没有记录"), why == .gone ? L("当时的排名已删除") : "", icon: .history, width: bounds.width, ink: ink), 0, why == .gone ? 28 : 44) }
    }
}

/// 最高的几次：多少、什么时候、是谁。点了就看那一刻
final class PeakCard: Card {
    var onPick: ((HistorySpan.Point) -> Void)?
    private let title: TextLine, hint = TextLine(), few = TextLine(); private var rows: [(row: Press, wash: Layer, point: HistorySpan.Point)] = [], none: Empty?
    override init(_ frame: CGRect, ink: Ink) { let t = TextLine(); title = t; super.init(frame, ink: ink); add(t, Card.pad, 31); add(hint); add(few) }
    /// 这一类删掉了，还没重新记出来；或者点进去的那一段里没有它
    func lose(_ q: Reading, isInside: Bool) {
        rows.forEach { $0.row.removeFromSuperview() }; rows = []; none?.removeFromSuperview(); title.set(q.peaks(3), Fonts.text(Size.body, .semibold), ink.ink); for l in [hint, few] { l.set("", Fonts.text(Size.note), ink.ink2) }
        none = add(Empty(L("没有记录"), isInside ? "" : L("有记录后显示"), icon: .history, width: bounds.width, ink: ink), 0, isInside ? 44 : 28)
    }
    func show(_ r: Record, who: (Date) -> String) {
        none?.removeFromSuperview(); none = nil; let q = r.reading, right = bounds.width - Card.pad, small = Fonts.text(Size.note); title.set(q.peaks(r.tops.count), Fonts.text(Size.body, .semibold), ink.ink); hint.set(r.tops.isEmpty ? L("没有记录") : L("点击查看对应时刻"), small, ink.ink2); hint.put(right, 31, .right)
        rows.forEach { $0.row.removeFromSuperview() }; let values = r.tops.map { TextLine([q.style.show($0.value)].runs(Size.row, ink.ink, ink)) }, wide = values.map(\.width).max() ?? 0, x = (8 + wide + 10).rounded(.up)
        let times = r.tops.map { TextLine(r.brief($0.time), Fonts.text(), ink.ink) }
        rows = r.tops.enumerated().map { i, p in
            let name = who(p.time), b = Press(CGRect(x: 0, y: 0, width: 256, height: 34), label: [q.style.show(p.value).text, When.moment(p.time, now: r.now, calendar: r.calendar), name].filter { !$0.isEmpty }.joined(separator: L("，"))) { [weak self] in self?.onPick?(p) }, wash = Layer()
            wash.frame = b.bounds; wash.cornerRadius = 8; wash.backgroundColor = ink.accentWash; b.add(wash); b.shade(ink.ink, radius: 8); b.add(values[i], 8, 22); b.add(times[i], x, 21.5); b.add(TextLine(name, small, ink.ink2, limit: max(0, 238 - x - times[i].width)), 248, 21.5, .right); add(b, 8, 44 + CGFloat(i) * 34); return (b, wash, p)
        }
        // 还没记满这一段，后面会有
        few.set(r.tops.count < 3 && !r.tops.isEmpty && r.since != nil ? L("记录时间较长后显示三次") : "", small, ink.ink2); few.put(Card.pad, 44 + CGFloat(rows.count) * 34 + 18)
    }
    func select(_ p: HistorySpan.Point?) { for r in rows { let isOn = r.point.time == p?.time; r.wash.isHidden = !isOn; r.row.setAccessibilitySelected(isOn) } }
}
