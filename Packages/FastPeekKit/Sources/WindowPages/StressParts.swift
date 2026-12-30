import AppKit
import Core
import Kit

// 压力测试页的几样：三样各一条、图例、大图、现在的读数、以前压过的

/// 一样一条：叫什么、管什么、几分；横条越短慢得越多；下面写慢了多少、比那次高低多少
final class Lane: Box {
    struct State { let mark: Amount?, fill: Double, isHard: Bool, slow: String, diff: String }
    private let ink: Ink, title: String, full: String, job: String, name = TextLine(), mark = TextLine(), bar: Meter, slow = TextLine(), diff = TextLine(), voice: Voice
    /// title 是写出来的名字，full 是读屏软件念的
    init(_ title: String, full: String, _ job: String, width: CGFloat, ink: Ink) {
        self.ink = ink; self.title = title; self.full = full; self.job = job; bar = Meter(width: width, ink: ink); voice = Voice(CGRect(x: 0, y: 0, width: width, height: 52)); super.init(CGRect(x: 0, y: 0, width: width, height: 52))
        for l in [name, mark, slow, diff] { add(l) }; add(bar, 0, 24); add(voice, 0, 0)
    }
    /// 名字、管什么、分数，一行写不写得下
    static func fits(_ title: String, _ job: String, _ width: CGFloat) -> Bool {
        let end = max(TextLine(L("未测试"), Fonts.text(), .black).width, TextLine(Amount("10000", L("分", of: "分数")).runs(Size.row, .black, unit: .black, gap: 2)).width)
        return TextLine([.init(title, Fonts.text(Size.body, .semibold), .black), .init(job, Fonts.text(Size.note), .black, gap: 6)]).width + 12 + end <= width
    }
    /// 空的是这次没测它
    func set(_ s: State?) {
        let tiny = Fonts.text(Size.note), wide = bounds.width, end = L("未测试"), text = Fonts.text(Size.body, s == nil ? .regular : .semibold), color = s == nil ? ink.ink2 : ink.ink
        mark.set(s.map { $0.mark?.runs(Size.row, ink.ink, unit: ink.ink2, gap: 2) ?? [.init("—", Fonts.number(Size.row), ink.ink2)] } ?? [.init(end, Fonts.text(), ink.ink2)]); mark.put(wide, 14, .right)
        // 实在放不下就不写管什么
        let all = [[TextLine.Run(title, text, color), .init(job, tiny, ink.ink2, gap: 6)], [.init(title, text, color)]]; name.set(TextLine(all[0]).width <= wide - mark.width - 12 ? all[0] : all[1]); name.put(0, 14)
        bar.set(s?.fill ?? 0, s?.isHard == true ? .warn : .normal); slow.set(s?.slow ?? "", tiny, ink.ink2); slow.put(0, 48.2); diff.set(s?.diff ?? "", tiny, ink.ink2); diff.put(wide, 48.2, .right)
        voice.read(full + " " + (s.map { ($0.mark ?? Snapshot.unknown).text } ?? end), s?.slow ?? "", s?.diff ?? "")
    }
}

/// 大图上面那一行：画的是温度。正比着的时候，写两条线各是哪一次、能比到什么程度，和“取消对比”
final class Legend: Box {
    var onClose: (() -> Void)?
    private let ink: Ink, what: TextLine, dots: [Layer], mine = TextLine(), other = TextLine(), note = TextLine(), close: PushButton, voice = Voice()
    init(ink: Ink) {
        self.ink = ink; weak var me: Legend?; what = TextLine(L("温度"), Fonts.text(Size.note), ink.ink2); dots = [ink.accent, ink.tick2].map { let l = Layer(); l.backgroundColor = $0; l.cornerRadius = 4; l.frame = CGRect(x: 0, y: 8, width: 8, height: 8); return l }
        close = PushButton(L("取消对比"), .blue, small: true, ink: ink) { me?.onClose?() }; super.init(CGRect(x: 0, y: 0, width: 844, height: 24)); me = self
        add(what, 0, 16.2); dots.forEach { add($0) }; for t in [mine, other, note] { add(t) }; add(voice, 0, 0); addSubview(close)
    }
    /// other 空的是没在比，只留“温度”
    func set(_ mine: String, _ other: String, _ words: String) {
        let font = Fonts.text(Size.note), isOn = !other.isEmpty; var x = what.width; dots.forEach { $0.isHidden = !isOn }; for t in [self.mine, self.other, note] { t.isHidden = !isOn }; close.isHidden = !isOn; voice.isHidden = !isOn; guard isOn else { return }
        for (i, (t, s)) in [(self.mine, mine), (self.other, other)].enumerated() { x += 16; t.set(s, font, ink.ink); dots[i].frame.origin.x = x.rounded(); t.put(x + 14, 16.2); x += 14 + t.width }
        note.set(words, font, ink.ink2, limit: max(0, 844 - x - 24 - close.frame.width)); if !words.isEmpty { note.put(x + 16, 16.2); x += 16 + note.width }
        close.setFrameOrigin(NSPoint(x: (x + 8).rounded(), y: 0)); voice.setFrameSize(NSSize(width: x, height: 24)); voice.read(mine, other, words)
    }
}

/// 大图：0 到 110 度，80 和 95 两条虚线。蓝的是这一次，灰的是拿来比的那次。
/// 停上去写那一刻的，数接着来的时候还停在那一刻
final class HeatChart: Box {
    static let wide: CGFloat = 808
    private static let base: CGFloat = 112
    /// 停在第几秒：多少度、几句小字
    var words: ((Int) -> (heat: Double, notes: [String])?)?
    private let ink: Ink, wave: Wave, ghost: Shape, now = Layer(), cross = Layer(), at = Layer(), card = Box(), plate: Plate, head = TextLine()
    private var marks: [TextLine] = [], foot: [TextLine] = [], length = 0, values: [Double?] = [], other: [Double?] = [], held: Int?, area: NSTrackingArea?

    init(ink: Ink) {
        self.ink = ink; wave = Wave(width: Self.wide, height: Self.base - 7, line: 2, cuts: Wave.heat, ink: ink); ghost = Shape(stroke: ink.tick2, 1.5); plate = Plate(ink, ink.float, radius: 8, lift: .float, edge: ink.hair); super.init(CGRect(x: 0, y: 0, width: 844, height: 136))
        let floor = add(Layer()); floor.frame = CGRect(x: 0, y: Self.base, width: Self.wide, height: 1); floor.backgroundColor = ink.track
        for (v, c) in [(80.0, ink.warnFill), (95, ink.hotFill)] { let l = add(Shape(stroke: c, 1)), y = Self.y(v).rounded() + 0.5, p = CGMutablePath(); p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: Self.wide, y: y)); l.path = p; l.lineDashPattern = [3, 4]; l.opacity = 0.55 }
        for v in [0.0, 20, 40, 60, 80, 95] { add(TextLine(Format.degree(v).text, Fonts.text(Size.note), ink.ink2), 844, Self.y(v) + 4.2, .right) }
        ghost.lineCap = .round; ghost.lineJoin = .round; ghost.contentsScale = wave.layer!.contentsScale; wave.between = ghost
        add(wave, 0, 7); for (l, r) in [(now, 6.0), (at, 5)] { l.bounds = CGRect(x: 0, y: 0, width: r * 2, height: r * 2); l.cornerRadius = r; l.borderWidth = 2; l.borderColor = ink.paper; l.zPosition = 2; l.isHidden = true; add(l) }
        cross.backgroundColor = ink.tick2; cross.isHidden = true; cross.zPosition = 1; add(cross); card.add(plate); card.add(head); card.isHidden = true; card.layer!.zPosition = 3; addSubview(card); setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel(L("最热的核的温度"))
    }
    private static func y(_ v: Double) -> CGFloat { 8 + CGFloat((110 - min(110, max(0, v))) / 110) * (base - 10) }
    private func x(_ i: Int) -> CGFloat { CGFloat(i) / CGFloat(max(1, length)) * Self.wide }

    /// of 是横轴一共几秒，两次不一样长就照长的那次。isNow 是正压着、刚压完的这次，最后一点画个圈。names 是两条线各叫什么，念给人听的
    func set(_ v: [Double?], of length: Int, against g: [Double?], isNow: Bool, names: (String, String)) {
        func high(_ v: [Double?], _ name: String) -> String { v.compactMap { $0 }.max().map { name + L("，") + L("最高 %@", Format.degree($0).text) } ?? "" }
        setAccessibilityValue([high(v, names.0), high(g, names.1)].filter { !$0.isEmpty }.joined(separator: L("。"))); let isLong = length != self.length
        guard isLong || v != values || g != other || now.isHidden == isNow else { return hold(held) }
        if isLong { self.length = length; ruler() }; values = v; other = g; now.isHidden = true; wave.isHidden = v.isEmpty
        let spots = pick(v)
        if isNow, let p = spots.last { now.isHidden = false; now.position = CGPoint(x: x(p.i), y: Self.y(p.v)); now.backgroundColor = ink.fill(Level.of(temperature: p.v.rounded()), ink.accent) }
        wave.set(spots.map(\.v), at: spots.map { Double($0.i) / Double(max(1, length)) }, min: 0, max: 110)
        // 两点之间从正中间拐过去，不出尖角
        let p = pick(g).map { CGPoint(x: x($0.i), y: Self.y($0.v) - 7) }, path = CGMutablePath()
        if let a = p.first, let b = p.last { path.move(to: a); for (k, q) in p.enumerated().dropFirst() where k < p.count - 1 { path.addQuadCurve(to: CGPoint(x: (q.x + p[k + 1].x) / 2, y: (q.y + p[k + 1].y) / 2), control: q) }; path.addLine(to: b) }
        ghost.path = path; hold(held)
    }
    /// 每 3 点宽取最高的一刻，画得圆滑，真的最高也一定留着；头一刻和最后一刻也留着
    private func pick(_ v: [Double?]) -> [(i: Int, v: Double)] {
        var spots: [(i: Int, v: Double)] = [], cell = -1
        for (i, h) in v.enumerated() { guard let h else { continue }; let c = Int(x(i) / 3); if c != cell { spots.append((i, h)); cell = c } else if h > spots[spots.count - 1].v { spots[spots.count - 1] = (i, h) } }
        guard let a = v.firstIndex(where: { $0 != nil }), let b = v.lastIndex(where: { $0 != nil }) else { return [] }
        if spots[spots.count - 1].i != b { spots.append((b, v[b]!)) }; if spots[0].i != a, x(spots[0].i) - x(a) > 1 { spots.insert((a, v[a]!), at: 0) }; return spots
    }
    /// 横轴。两头一定写，中间挑一个放得下的间隔，和最后那个挨得太近的不写
    private func ruler() {
        marks.forEach { $0.removeFromSuperlayer() }; let step = [5, 10, 15, 30, 60, 120].first { x($0) >= 84 } ?? 300, font = Fonts.text(Size.note), y = Self.base + 20
        marks = [add(TextLine(L("开始"), font, ink.ink2), 0, y), add(TextLine(StressPane.clock(length), font, ink.ink2), Self.wide, y, .right)] + stride(from: step, to: length, by: step).filter { x($0) < Self.wide - 56 }.map { add(TextLine(StressPane.clock($0), font, ink.ink2), x($0), y, .center) }
    }
    /// 停在第几秒上，nil 是走开了
    private func hold(_ i: Int?) {
        held = i; let i = i.flatMap { i in values.lastIndex { $0 != nil }.map { min(i, $0) } }, w = i.flatMap { words?($0) }; for l in [cross, at] { l.isHidden = w == nil }; card.isHidden = w == nil; guard let i, let w else { return }
        let level = Level.of(temperature: w.heat.rounded()), p = CGPoint(x: x(i), y: Self.y(w.heat)); cross.frame = CGRect(x: p.x - 0.5, y: 0, width: 1, height: Self.base); at.position = p; at.backgroundColor = ink.fill(level, ink.accent)
        head.set([.init(Format.degree(w.heat).text, Fonts.number(Size.row), ink.ink)] + (level == .normal ? [] : [.init(level == .hot ? L("很高") : L("偏高"), Fonts.text(Size.note), ink.text(level), gap: 6)])); head.put(10, 21)
        while foot.count < w.notes.count { foot.append(card.add(TextLine(), 10, 39 + 18 * CGFloat(foot.count))) }; while foot.count > w.notes.count { foot.removeLast().removeFromSuperlayer() }
        for (t, s) in zip(foot, w.notes) { t.set(s, Fonts.text(Size.note), ink.ink2) }
        let size = NSSize(width: ceil(([head] + foot).map(\.width).max()!) + 20, height: 32 + 18 * CGFloat(foot.count)); card.setFrameSize(size); plate.frame = card.bounds
        card.setFrameOrigin(NSPoint(x: (p.x + 14 + size.width <= Self.wide ? p.x + 14 : max(0, p.x - 14 - size.width)).rounded(), y: min(max(p.y - size.height / 2, -6), Self.base - size.height).rounded()))
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a
    }
    override func mouseMoved(with e: NSEvent) { point(convert(e.locationInWindow, from: nil).x) }
    override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
    override func mouseExited(with e: NSEvent) { hold(nil) }
    /// 鼠标在从左数几点的地方
    func point(_ at: CGFloat) { hold(values.isEmpty || at > Self.wide + 6 ? nil : Int((max(0, at) / Self.wide * CGFloat(length)).rounded())) }
}

/// 左下那张：现在的频率、功耗、风扇，一样一条细曲线。没有风扇的只有两样
final class NowCard: Card {
    struct Item {
        var name: String, value: Amount?, note: String, isBad = false
        /// (在从左数几成的地方, 多少)，和这条线从多少画到多少
        var line: [(at: Double, value: Double?)], low: Double, high: Double
        init(_ name: String, _ value: Amount?, _ note: String, isBad: Bool = false, _ line: [(at: Double, value: Double?)], _ low: Double, _ high: Double) { self.name = name; self.value = value; self.note = note; self.isBad = isBad; self.line = line; self.low = low; self.high = high }
    }
    private var rows: [(name: TextLine, note: TextLine, value: TextLine, wave: Wave, voice: Voice)] = [], items: [Item] = [], isIdle = true, high: CGFloat = 0
    init(ink: Ink) { super.init(CGRect(x: 0, y: 0, width: 272, height: 0), ink: ink) }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); if !items.isEmpty { draw() } }
    func set(_ items: [Item], isIdle: Bool) { self.items = items; self.isIdle = isIdle; draw() }

    /// 几样平分这张卡，窗口拉高了曲线跟着高，到 96 为止，再多出来的就隔开些。数一直写在名字底下
    private func draw() {
        let n = CGFloat(items.count), all = bounds.height - Card.pad * 2, wave = min(96, ((all - 6 * (n - 1)) / n - 21).rounded(.down)), step = (all - 21 - wave) / max(1, n - 1), tiny = Fonts.text(Size.note)
        if rows.count != items.count || high != bounds.height {
            for r in rows { r.name.removeFromSuperlayer(); r.note.removeFromSuperlayer(); r.value.removeFromSuperlayer(); r.wave.removeFromSuperview(); r.voice.removeFromSuperview() }; high = bounds.height
            rows = items.indices.map { i in let y = (16 + step * CGFloat(i)).rounded(); return (add(TextLine(), 16, y + 13), add(TextLine(), 256, y + 13, .right), add(TextLine(), 16, 0), add(Wave(width: 160, height: wave, ink: ink), 96, y + 21), add(Voice(CGRect(x: 0, y: 0, width: 240, height: 21 + wave)), 16, y)) }
        }
        for (r, x) in zip(rows, items) {
            let a = x.value ?? Snapshot.unknown, mid = r.wave.frame.minY + 12; r.name.set(x.name, tiny, ink.ink2)
            r.value.set(a.isWord ? [.init(a.number, Fonts.text(Size.row, .semibold), ink.ink)] : a.runs(Size.head, ink.ink, unit: ink.ink2, unitSize: Size.body, gap: 2)); r.value.put(16, mid + (a.isWord ? 5 : 7))
            r.note.set(x.note, tiny, x.isBad ? ink.warn : ink.ink2, limit: 232 - r.name.width); r.voice.read(x.name + " " + a.text, x.note)
            r.wave.tint = isIdle ? ink.tick2 : ink.accent; r.wave.set(x.line.map(\.value), at: x.line.map(\.at), min: x.low, max: max(x.high, x.low + 1))
        }
    }
}

/// 右下那张：以前压过的，一行一次，近的在前。点一条就叠到图上比，再点一下就不比了。
/// 长了在卡里自己滚，只上下滚
final class RunCard: Card {
    var onPick: ((Int) -> Void)?
    private static let start: CGFloat = 64, row: CGFloat = 28, wide: CGFloat = 588
    private let machine: Machine, page = Box(588, 0), scroll: ThinScroll, foot: Fog, note = TextLine(), voice = Voice(CGRect(x: 16, y: 16, width: 556, height: 20))
    private var heads: [TextLine] = [], rows: [RunRow] = [], empty: Empty?, shown: Key?
    /// 单子照哪几样搭的，变了才重搭
    private struct Key: Equatable { let ids: [Int], blue: Int?, day: Date, hours: HourStyle, isF: Bool }

    init(machine: Machine, ink: Ink) {
        self.machine = machine; scroll = ThinScroll(page); foot = Fog(ink.paper); super.init(CGRect(x: 0, y: 0, width: Self.wide, height: 0), ink: ink); head(L("历史记录")); add(note); addSubview(voice); addSubview(scroll); addSubview(foot)
        // 滚到底时，滚动条别压到卡片的圆角；横着的从来没有，也拖不动
        scroll.scrollerInsets.bottom = 10; scroll.horizontalScrollElasticity = .none; scroll.contentView.postsBoundsChangedNotifications = true; NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); lay() }
    private func lay() {
        scroll.frame = CGRect(x: 0, y: Self.start, width: Self.wide, height: max(0, bounds.height - Self.start)); foot.setFrameOrigin(NSPoint(x: 0, y: bounds.height - 24)); moved()
        if let empty { empty.setFrameOrigin(NSPoint(x: 0, y: (36 + (bounds.height - 36 - empty.frame.height) / 2).rounded())) }
    }
    /// 下面还有的，淡掉一截
    @objc private func moved() { Motion.set(foot.layer!, "opacity", to: Float(scroll.contentView.bounds.maxY < page.frame.height - 0.5 ? 1 : 0), Motion.move) }

    func set(_ past: [Past], blue: Int?, gray: Int?, now: Date, _ hours: HourStyle) {
        let key = Key(ids: past.map(\.id), blue: blue, day: Calendar.current.startOfDay(for: now), hours: hours, isF: Units.fahrenheit)
        if key != shown { let isNew = key.ids != shown?.ids; shown = key; build(past, now, hours); if isNew { scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView) }; moved() }
        for r in rows { r.isOn = r.id == gray }
    }
    private func build(_ past: [Past], _ now: Date, _ hours: HourStyle) {
        heads.forEach { $0.removeFromSuperlayer() }; rows.forEach { $0.removeFromSuperview() }; empty?.removeFromSuperview(); heads = []; rows = []; empty = nil; scroll.isHidden = past.isEmpty; let tiny = Fonts.text(Size.note), say = past.count > 1 ? L("选择记录后叠加对比") : ""
        note.set(say, tiny, ink.ink2); note.put(572, 31, .right); voice.read(L("历史记录"), say)
        guard !past.isEmpty else { empty = add(Empty(L("没有记录"), L("每次测试自动保存，可叠加对比"), icon: .gauge, width: Self.wide, ink: ink), 0, 0); page.setFrameSize(NSSize(width: Self.wide, height: 0)); return lay() }
        let lines = past.map { RunLine($0, machine, now, hours) }, names = [L("时间"), L("项目"), L("时长"), L("分数"), L("最高温度"), L("最高功耗")], c = Columns(lines, names)
        heads = zip(names, c.spots).map { n, s in add(TextLine(n, tiny, ink.ink2), s.x, 54.2, s.side) }
        rows = lines.enumerated().map { i, l in
            let r = page.add(RunRow(l, c, isMine: l.id == shown?.blue, ink), 8, Self.row * CGFloat(i)); if l.id != shown?.blue { r.onPress = { [weak self] in self?.onPick?(l.id) } }; return r
        }
        page.setFrameSize(NSSize(width: Self.wide, height: Self.row * CGFloat(past.count) + 20)); lay()
    }

    /// 每一列从哪写起。数那三列靠右；字长了就把那一列放宽，匀的是“项目”那一列
    struct Columns {
        let spots: [(x: CGFloat, side: TextLine.Anchor)], room: CGFloat
        init(_ lines: [RunLine], _ names: [String]) {
            let tiny = Fonts.text(Size.note), wide = [64, 56, 56].enumerated().map { i, w in [names[3 + i]].column(tiny, least: w, gap: 0) }
            let when = max(lines.map(\.when).column(least: 104, gap: 0), [names[0]].column(tiny, least: 0, gap: 0)), last: CGFloat = 572, hot = last - wide[2] - 10, mark = hot - wide[1] - 10, long = mark - wide[0] - 10 - lines.map(\.long).column(least: 56, gap: 0), what = 34 + when + 10
            spots = [(34, .left), (what, .left), (long, .left), (mark, .right), (hot, .right), (last, .right)]; room = long - 10 - what
        }
    }
}

/// 底下淡掉的那截。盖着卡片的两个圆角，不能方着伸出去；点得穿，不挡底下那一行
private final class Fog: Box {
    init(_ c: CGColor) {
        super.init(CGRect(x: 0, y: 0, width: 588, height: 24)); let f = add(Fade()); f.frame = bounds; f.colors = [c.copy(alpha: 0)!, c]
        f.cornerRadius = 14; f.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]; f.masksToBounds = true
    }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
}

/// 名单里一行写什么
struct RunLine {
    let id: Int, when: String, what: String, short: String, long: String, mark: Amount?, hot: Amount?, watts: Amount?
    init(_ p: Past, _ m: Machine, _ now: Date, _ hours: HourStyle) {
        id = p.id; when = StressPane.alone(StressPane.when(p.run.start, now: now, hours)); what = Self.what(p.run.parts, m); short = Self.what(p.run.parts, m, short: true); long = StressPane.words(p.run.seconds)
        mark = p.sum.score.map { Amount(String($0.total), L("分", of: "分数")) }; hot = p.sum.hot.map(Format.degree); watts = p.sum.watts.map(Format.watts)
    }
    /// 全部项目；性能核、能效核；GPU。short 是英文太长、那一列写不下时用的：P-cores, E-cores
    static func what(_ parts: Int, _ m: Machine, short: Bool = false) -> String {
        let on = StressPart.allCases.filter { parts & $0.rawValue != 0 }; return on.count == 3 ? L("全部项目") : on.map { name($0, m, short: short) }.joined(separator: L("、"))
    }
    /// 一样叫什么。有超级核的芯片，超级核和性能核是一起压的
    static func name(_ p: StressPart, _ m: Machine, short: Bool = false) -> String {
        switch p {
        case .gpu: "GPU"
        case .efficiency: short ? L("能效核", of: "名单") : L("能效核")
        case .performance:
            if m.superCores == 0 { short ? L("性能核", of: "名单") : L("性能核") } else if m.performanceCores == 0 { short ? L("超级核", of: "名单") : L("超级核") } else { short ? L("超级核和性能核", of: "名单") : L("超级核和性能核") }
        }
    }
}

private final class RunRow: Press {
    let id: Int
    private let ink: Ink, dot = Layer(), wash = Layer(), isMine: Bool
    /// 正拿它来比
    var isOn = false { didSet { if isOn != oldValue { wash.isHidden = !isOn; dot.isHidden = !isOn && !isMine; setAccessibilitySelected(isOn) } } }

    init(_ l: RunLine, _ c: RunCard.Columns, isMine: Bool, _ ink: Ink) {
        id = l.id; self.ink = ink; self.isMine = isMine
        super.init(CGRect(x: 0, y: 0, width: 572, height: 28), label: ""); wash.frame = bounds; wash.cornerRadius = 8; wash.backgroundColor = ink.accentWash; wash.isHidden = true; add(wash)
        let all = ([l.when, l.what, l.long] + zip([L("分数"), L("最高温度"), L("最高功耗")], [l.mark, l.hot, l.watts]).map { $0 + " " + ($1 ?? Snapshot.unknown).text }).joined(separator: L("，"))
        // 图上那条蓝线就是它，点不了
        if isMine { setAccessibilityRole(.staticText); setAccessibilityLabel(nil); setAccessibilityValue(all); setAccessibilityHelp(L("当前显示的记录")) } else { shade(ink.ink, radius: 8); setAccessibilityLabel(all) }
        dot.backgroundColor = isMine ? ink.accent : ink.tick2; dot.cornerRadius = 4; dot.frame = CGRect(x: 8, y: 10, width: 8, height: 8); dot.isHidden = !isMine; add(dot)
        let text = Fonts.text(Size.body), isCut = TextLine(l.what, text, ink.ink).width > c.room
        for (i, s) in [l.when, isCut ? l.short : l.what, l.long].enumerated() { add(TextLine(s, text, ink.ink, limit: i == 1 ? c.room : .infinity), c.spots[i].x - 8, 18.5) }
        for (i, a) in [l.mark, l.hot, l.watts].enumerated() { add(TextLine(a?.runs(Size.row, ink.ink, unit: ink.ink2, gap: 2) ?? [.init("—", Fonts.number(Size.row), ink.ink2)]), c.spots[3 + i].x - 8, 19, .right) }
        tip([isCut ? l.what : "", isMine ? L("当前显示的记录") : ""].filter { !$0.isEmpty }.joined(separator: L("。")), ink: ink)
    }
}
