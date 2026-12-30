import AppKit
import Core
import Kit

// 细项里反复用的几种小件，写法都一样：给一个“现在该写什么”的闭包，每秒叫一次。
// 行数变了自己增减、自己定高；没变的字和条不重画。

// MARK: 字和数

extension Fonts {
    /// 写成字的读数（停转、没有、读不到）：一律 12 号、中等粗细，不照数字那么大
    static var word: NSFont { text(Size.note, .medium) }
}

extension Ink {
    /// 一节的小标题
    func title(_ s: String) -> TextLine.Run { .init(s, Fonts.text(Size.body, .semibold), ink) }
    /// 小一号的说明，有事时变橙变红
    func note(_ s: String, gap: CGFloat = 0, _ l: Level = .normal) -> TextLine.Run { .init(s, Fonts.text(Size.note), text(l), gap: gap) }
    /// 数的颜色：平时是正文色
    func number(_ l: Level) -> CGColor { l == .normal ? ink : text(l) }
}

extension Amount {
    static var missing: Amount { Amount(L("无法读取")) }
    /// 取整的数
    static func whole(_ v: Double, _ unit: String = "") -> Amount { Amount(String(Int(v.rounded())), unit) }
    /// “6 天 4 小时”拆成两个数，数和单位才好各写各的
    static func split(_ s: String) -> [Amount] { s.matches(of: #/(\d+)\s*([^\d\s]+)/#).map { Amount(String($0.1), String($0.2)) } }
    var isMissing: Bool { self == .missing }
    /// 没有数，但不是坏了：核闲着、今天还没记到
    var isBlank: Bool { self == Snapshot.unknown }
    /// 照定稿的写法拼。读不到的浅一档；没有数的只画一小截横线，用大字号画会像一根黑杠
    func runs(_ size: CGFloat, _ ink: Ink, _ level: Level = .normal, digits: CGFloat = 0, before: CGFloat = 0) -> [TextLine.Run] {
        if isBlank { return [.init(number, Fonts.text(Size.note), ink.ink2, gap: before)] }
        if isWord { return [.init(number, Fonts.word, isMissing ? ink.ink2 : ink.number(level), gap: before)] }
        return runs(size, ink.number(level), unit: ink.ink2, digits: digits, before: before)
    }
}

/// 会动的数要留多宽：最近 10 次里最长是几位，就一直留着那么宽，后面的单位才不跟着晃
struct Held {
    private var seen: [CGFloat] = []
    mutating func digits(_ a: Amount) -> CGFloat { seen.append(a.digits); if seen.count > 10 { seen.removeFirst() }; return seen.max() ?? 0 }
}

extension Feed {
    /// 今天最高（电量看最低）是多少、几点。刚刚这一分钟比记下来的还高，就写“刚才”
    func best(_ m: Metric, lowest: Bool = false) -> (value: Double, when: String)? {
        let fresh = lowest ? now[m] : now[m].map { max($0, trail[m].max() ?? 0) }
        guard let past = day.best(m, lowest: lowest), let v = past.value else { return fresh.map { ($0, L("刚才")) } }
        if let fresh, lowest ? fresh < v : fresh > v { return (fresh, L("刚才")) }
        return (v, Format.clock(past.time))
    }
    /// 开头右边那一截：今天最高 96% 15:08
    func top(_ m: Metric, lowest: Bool = false, _ ink: Ink, _ show: (Double) -> Amount = { .whole($0, "%") }) -> [TextLine.Run] {
        guard let b = best(m, lowest: lowest) else { return [] }
        return [ink.note(lowest ? L("今天最低") : L("今天最高")), .init(show(b.value).text, Fonts.number(18), ink.ink, gap: 6), ink.note(b.when, gap: 6)]
    }
    /// 小一号的，写在图的小标题那一行：今天最高 2.1 GB/s 11:24。今天一点都没动过，说几点没意思，不写
    func high(_ m: Metric, _ ink: Ink, _ show: (Double) -> Amount) -> [TextLine.Run] {
        guard let b = best(m), case let a = show(b.value), a.number != "0" else { return [] }
        return [ink.note(L("今天最高")), .init(a.text, Fonts.text(Size.note, .semibold), ink.ink, gap: 6), ink.note(b.when, gap: 6)]
    }
    /// 写在一节标题后面的：最高 88%，15:08
    func most(_ m: Metric, _ show: (Double) -> Amount) -> Remark { Remark(best(m).map { L("最高 %@，%@", show($0.value).text, $0.when) } ?? "") }
}

// MARK: 给读屏软件念的

/// 读屏软件念得到的一块。字是直接画的，不写这个它就看不见
class Spoken: Box {
    /// 念什么，一项一行
    var words: String { "" }
    override func isAccessibilityElement() -> Bool { !isHidden && frame.height > 0 }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityValue() -> Any? { words }
}
/// 自己不算念什么，由外面填
final class Head: Spoken { var shown = ""; override var words: String { shown } }

extension [TextLine.Run] {
    var words: String { map(\.text).joined(separator: " ") }
}

// MARK: 开头

/// 一个大数、一句话，右边是今天的最高
final class Lead: Spoken {
    private var shown = ""
    override var words: String { shown }
    private let number: Number, say = TextLine(), side = TextLine(), figure: Figure, text: (Feed) -> Remark, right: (Feed) -> [TextLine.Run], ink: Ink
    init(_ figure: Figure, ink: Ink, say text: @escaping (Feed) -> Remark, right: @escaping (Feed) -> [TextLine.Run]) {
        self.figure = figure; self.text = text; self.right = right; self.ink = ink; number = Number(figure, size: 40, ink: ink, unitSize: 18, unitGap: 2)
        super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 40)); add(number, 0, 34); add(say, 0, 34); add(side, PanelPage.content, 34, .right)
    }
    override func refresh(_ feed: Feed) {
        super.refresh(feed); let t = text(feed), r = right(feed), none = feed.now[figure].isBlank; side.set(r); number.isHidden = none
        shown = (none ? "" : feed.now[figure].text + " ") + t.text + "\n" + r.words
        // 放不下时截的是这句话，不是右边的数。读不到时只剩这句话，它就是读数
        let x = none ? 0 : number.width + 10
        say.set(t.text, none ? Fonts.word : Fonts.text(), none ? ink.ink2 : ink.number(t.level), limit: PanelPage.content - side.width - 10 - x); say.put(x, 34)
    }
}

// MARK: 小读数

/// 一个小读数：名字、数、一句用途
struct Fact {
    var name: String, values: [Amount], note: String?, level = Level.normal
    /// 几个数之间隔多远
    var gap: CGFloat = 8
    init(_ name: String, _ value: Amount?, _ note: String? = nil, _ level: Level = .normal) { self.init(name, [value ?? .missing], note, level) }
    init(_ name: String, _ values: [Amount], gap: CGFloat = 8, _ note: String? = nil, _ level: Level = .normal) { self.name = name; self.values = values.isEmpty ? [.missing] : values; self.gap = gap; self.note = note; self.level = level }
    /// 6 天 4 小时
    init(_ name: String, long: String?, _ note: String? = nil) { self.init(name, long.map(Amount.split) ?? [], gap: 3.5, note) }
}

/// 几个小读数排成几列。要紧的：名字在上，数大一号在下；次要的：名字和数写在一行
final class Facts: Spoken {
    enum Look { case big, small }
    private struct Cell { let name = TextLine(), value = TextLine(), note = TextLine(); var held: [Held] = [], shown = Fact("", nil) }
    private let cols: Int, look: Look, ink: Ink; private var cells: [Cell] = []
    init(_ cols: Int = 2, _ look: Look = .big, ink: Ink, _ list: @escaping (Feed) -> [Fact]) {
        self.cols = cols; self.look = look; self.ink = ink; super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 0))
        live { [weak self] f in self?.show(list(f)) }
    }
    private func show(_ list: [Fact]) {
        while cells.count > list.count { let c = cells.removeLast(); [c.name, c.value, c.note].forEach { $0.removeFromSuperlayer() } }
        while cells.count < list.count { let c = Cell(); add(c.name); add(c.value); add(c.note); cells.append(c) }
        let wide = (frame.width - 16 * CGFloat(cols - 1)) / CGFloat(cols), gap: CGFloat = look == .big ? 14 : 12; var y: CGFloat = 0
        for start in stride(from: 0, to: list.count, by: cols) {
            let row = start..<min(start + cols, list.count), hasNote = row.contains { list[$0].note != nil }
            for i in row { place(i, list[i], CGFloat(i - start) * (wide + 16), y, wide) }
            y += (look == .big ? hasNote ? 51 : 37 : hasNote ? 34 : 18) + gap
        }
        tall(max(0, y - gap))
    }
    private func place(_ i: Int, _ f: Fact, _ x: CGFloat, _ y: CGFloat, _ wide: CGFloat) {
        let c = cells[i], isBig = look == .big; cells[i].shown = f; var runs: [TextLine.Run] = []
        while cells[i].held.count < f.values.count { cells[i].held.append(Held()) }
        // 三列的一格窄，英文的“读不到”和名字一起放不下，换个短的
        for (k, a) in f.values.enumerated() { runs += a.isMissing && !isBig && cols > 2 ? [.init(L("无法读取", of: "小格"), Fonts.word, ink.ink2)] : a.runs(isBig ? 18 : Size.row, ink, f.level, digits: cells[i].held[k].digits(a), before: k == 0 ? 0 : f.gap) }
        c.value.set(runs); c.note.set(f.note ?? "", Fonts.text(Size.note), ink.ink2, limit: wide)
        if isBig { c.name.set(f.name, Fonts.text(Size.note), ink.ink2, limit: wide); c.name.put(x, y + 11); c.value.put(x, y + 33); c.note.put(x, y + 48) }
        else { c.name.set(f.name, Fonts.text(), ink.ink, limit: wide - 6 - c.value.width); c.name.put(x, y + 14); c.value.put(x + c.name.width + 6, y + 14); c.note.put(x, y + 31) }
    }
    override var words: String { cells.map { c in [c.shown.name, c.shown.values.map(\.text).joined(separator: " "), c.shown.note ?? ""].filter { !$0.isEmpty }.joined(separator: " ") }.joined(separator: "\n") }
}

// MARK: 横条

/// 有满格的一个数
struct Gauge {
    var name: String, share: Double?, amount: Amount, note: String, level = Level.normal
    init(_ name: String, _ share: Double?, _ amount: Amount?, _ note: String, _ level: Level = .normal) { self.name = name; self.share = share; self.amount = amount ?? .missing; self.note = note; self.level = level }
}

/// 一根，或者并排的两根：名字和数，下面粗一点的横条，再一句用途
final class Gauges: Spoken {
    private struct Cell { let name = TextLine(), value = TextLine(), note = TextLine(), bar: Meter; var last: (Double, Level)?, shown = "" }
    private var cells: [Cell] = []
    override var words: String { cells.map(\.shown).joined(separator: "\n") }
    init(_ count: Int = 2, ink: Ink, _ list: @escaping (Feed) -> [Gauge]) {
        super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 52)); let wide = (frame.width - 16 * CGFloat(count - 1)) / CGFloat(count)
        for i in 0..<count {
            let x = CGFloat(i) * (wide + 16), c = Cell(bar: add(Meter(width: wide, height: 8, radius: 4, ink: ink), x, 24)); add(c.name, x, 13); add(c.value, x + wide, 13, .right); add(c.note, x, 49); cells.append(c)
        }
        live { [weak self] f in
            guard let self else { return }
            for (i, g) in list(f).prefix(count).enumerated() {
                let c = cells[i]; c.value.set(g.amount.runs(Size.row, ink, g.level)); c.name.set(g.name, Fonts.text(Size.body, .semibold), ink.ink, limit: wide - c.value.width - 6)
                c.note.set(g.note, Fonts.text(Size.note), ink.ink2, limit: wide); c.bar.show(g.share ?? 0, g.level, &cells[i].last); cells[i].shown = [g.name, g.amount.text, g.note].filter { !$0.isEmpty }.joined(separator: " ")
            }
        }
    }
}

extension Meter {
    /// 变得不到半点就不动它，不然每秒都会加一段看不见的动画
    func show(_ f: Double, _ l: Level, _ last: inout (Double, Level)?) { let f = (f * 600).rounded() / 600; if let last, last == (f, l) { return }; last = (f, l); set(f, l) }
}

/// 一行一样东西：名字、（有满格的）横条、数、一句用途
struct Line {
    var name: String, share: Double?, value: Amount, level = Level.normal, note = ""
    /// 图例前面的小方块
    var swatch: CGColor?
    init(_ name: String, _ value: Amount?, share: Double? = nil, _ level: Level = .normal, note: String = "", swatch: CGColor? = nil) { self.name = name; self.value = value ?? .missing; self.share = share; self.level = level; self.note = note; self.swatch = swatch }
}

final class Rows: Spoken {
    /// 各列从哪开始、一行多高。bar 是 nil 就没有横条。中文照定稿，英文的名字长，照最长的那个让开
    struct Slots {
        var name: CGFloat = 0, bar: CGFloat?, value: CGFloat = 164, note: CGFloat = 218, high: CGFloat = 24
        /// 每个零件、每个风扇：多占的从横条里扣，横条最短 60，后面两列不动
        static func parts(_ names: [String]) -> Slots { Slots(bar: min(names.column(least: 64), 96)) }
        /// 分段横条下面的图例：后面两列一起往右挪
        static func legend(_ names: [String]) -> Slots { let more = names.column(least: 51) - 51; return Slots(name: 14, bar: nil, value: 65 + more, note: 136 + more, high: 21) }
    }
    private struct Row { let name = TextLine(), value = TextLine(), note = TextLine(); var bar: Meter?, swatch: Layer?, held = Held(), last: (Double, Level)?, shown = Line("", nil) }
    private let slots: Slots, ink: Ink; private var rows: [Row] = []
    init(_ slots: Slots, ink: Ink, _ list: @escaping (Feed) -> [Line]) {
        self.slots = slots; self.ink = ink; super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 0))
        live { [weak self] f in self?.show(list(f)) }
    }
    private func show(_ list: [Line]) {
        while rows.count > list.count { let r = rows.removeLast(); [r.name, r.value, r.note].forEach { $0.removeFromSuperlayer() }; r.bar?.removeFromSuperview(); r.swatch?.removeFromSuperlayer() }
        while rows.count < list.count {
            // 三样大小不一，各挪半点，看着才在一条线上
            var r = Row(); let y = CGFloat(rows.count) * slots.high, base = y + slots.high / 2 + 5; add(r.name, slots.name, base); add(r.value, slots.value, base - 0.5); add(r.note, slots.note, base - 1)
            if let x = slots.bar { r.bar = add(Meter(width: slots.value - 8 - x, ink: ink), x, y + (slots.high - 6) / 2) }
            rows.append(r)
        }
        for (i, l) in list.enumerated() {
            rows[i].shown = l; let r = rows[i], end = slots.bar ?? slots.value
            r.name.set(l.name, Fonts.text(), ink.ink, limit: end - slots.name - 6)
            r.value.set(l.value.runs(Size.body, ink, l.level, digits: rows[i].held.digits(l.value)))
            r.note.set(l.note, Fonts.text(Size.note), ink.ink2, limit: frame.width - slots.note)
            r.bar?.show(l.share ?? 0, l.level, &rows[i].last)
            if let c = l.swatch { let s = r.swatch ?? { let s = add(Layer()); s.cornerRadius = 2; s.frame = CGRect(x: 0, y: CGFloat(i) * slots.high + (slots.high - 7) / 2, width: 7, height: 7); rows[i].swatch = s; return s }(); s.backgroundColor = c }
        }
        tall(CGFloat(list.count) * slots.high)
    }
    override var words: String {
        rows.map { r in let l = r.shown; return [l.name, l.value.text, l.level == .hot ? L("很高") : l.level == .warn ? L("偏热") : "", l.note].filter { !$0.isEmpty }.joined(separator: " ") }.joined(separator: "\n")
    }
}

// MARK: 图和名单

/// 里面的图只在钥匙变了时才重画：今天的曲线一分钟才多一个点，不用每秒都把一整天算一遍
final class Still: Box {
    private let key: (Feed) -> [AnyHashable]; private var last: [AnyHashable]?
    init(_ b: Box, _ key: @escaping (Feed) -> [AnyHashable]) { self.key = key; super.init(b.bounds); add(b, 0, 0) }
    override func refresh(_ feed: Feed) { let k = key(feed); guard k != last else { return }; last = k; super.refresh(feed); if let b = subviews.first { tall(b.frame.height) } }
    /// 今天的曲线
    static func day(_ g: DayGraph, _ m: Metric) -> Still { Still(g) { [$0.day.start, $0.day.end, $0.day.curves[m]?.count, $0.now[m]?.rounded()] } }
    /// 分段横条。没有数时画一整条空的；挪不到半点的不动
    static func parts(ink: Ink, _ list: @escaping (Feed) -> [Parts.Part]) -> Still {
        func parts(_ f: Feed) -> [Parts.Part] { let p = list(f); return p.isEmpty ? [.init("", 1, .rest)] : p }
        return Still(Parts(width: PanelPage.content, height: 28, ink: ink, parts)) { f in
            let p = parts(f), all = max(1, p.reduce(0) { $0 + $1.value }); return p.map { [Int($0.value / all * 720), $0.shade.rawValue, $0.level.rawValue] }
        }
    }
}

/// 剩多高就画多高的图，太高了也不好看，到 most 为止。高变了重新画一张
final class Grown: Box, Elastic {
    let least: CGFloat; private let usual: CGFloat, most: CGFloat, make: (CGFloat) -> Box; private weak var feed: Feed?
    init(_ usual: CGFloat, least: CGFloat, most: CGFloat, _ make: @escaping (CGFloat) -> Box) { self.usual = usual; self.least = least; self.most = most; self.make = make; super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: usual)); add(make(usual), 0, 0) }
    override func refresh(_ feed: Feed) { self.feed = feed; super.refresh(feed) }
    func stretch(_ height: CGFloat?) {
        let h = min(height ?? usual, most).rounded(.down); guard h != frame.height else { return }
        tall(h); subviews.forEach { $0.removeFromSuperview() }; let b = add(make(h), 0, 0); if let feed { b.refresh(feed) }
    }
}

/// 谁在占：标题加进程列表，摆在最底下，剩多高占多高，列不下的自己滚。进程两秒才来一份，没来新的就不重排
final class Who: Loose, Elastic {
    /// 至少看得见四行，不到就整块一起滚
    let least: CGFloat
    private static let top: CGFloat = 20
    private let head = Head(PanelPage.content, 16), title: String, note: String, list: ProcList, count: Int, rank: Rank, none = TextLine(), empty: String, ink: Ink
    private var last: (time: Date, gone: Set<Int32>)?, seen: [Int] = [], high: CGFloat?
    init(_ title: String, _ rank: Rank, note: String = "", empty: String, _ s: Setup) {
        self.title = title; self.note = note; self.rank = rank; count = s.help.rows; self.empty = empty; ink = s.ink; least = min(134, Self.top + 26 * CGFloat(count) + 14)
        list = ProcList(rank, count: count, ink: s.ink, cores: s.help.cores); list.onQuit = s.act.quit; list.onKill = s.act.kill
        super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 0))
        head.add(TextLine(), 0, 13).set([ink.title(title)] + (note.isEmpty ? [] : [ink.note(note, gap: 7)])); add(head, 0, 0); add(list, 0, Self.top); add(none, 0, 37)
    }
    func stretch(_ height: CGFloat?) {
        high = height; roll(list, height != nil, 0, Self.top, ink); size()
    }
    private func size() {
        // 用显卡、用网络的软件一会儿多一会儿少，自己不滚的时候别跟着一跳一跳：最近 10 秒里最多几行，就留几行
        let h = high ?? Self.top + 26 * CGFloat(max(1, seen.max() ?? 0)); tall(h); if let reel, reel.frame.height != h - Self.top { reel.setFrameSize(NSSize(width: PanelPage.width, height: h - Self.top)) }
    }
    override func refresh(_ feed: Feed) {
        guard last?.time != feed.procs.time || last?.gone != feed.gone else { return }
        last = (feed.procs.time, feed.gone); super.refresh(feed)
        let all = feed.top(rank, count); seen.append(max(all.count, list.lines)); if seen.count > 5 { seen.removeFirst() }
        let say = !all.isEmpty ? "" : feed.procs.all.isEmpty ? L("正在读取…") : empty; none.set(say, Fonts.text(Size.note), ink.ink2)
        head.shown = [title, note, say].filter { !$0.isEmpty }.joined(separator: " "); size()
    }
}
