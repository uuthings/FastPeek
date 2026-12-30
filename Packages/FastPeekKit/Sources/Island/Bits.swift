import AppKit
import Core
import Kit

extension Box {
    /// 这块屏一个点是几个像素。内容是先建好再放进窗口的，建的时候由 Body 先说好
    var density: CGFloat { Box.forcedScale ?? window?.backingScaleFactor ?? 2 }
    /// 落在整像素上，不然 1 倍屏上的字和细线会发虚
    func snap(_ v: CGFloat) -> CGFloat { (v * density).rounded() / density }
    @discardableResult func put<V: NSView>(_ v: V, _ x: CGFloat, _ y: CGFloat) -> V { add(v, snap(x), snap(y)) }
    func move(_ v: NSView, _ x: CGFloat, _ y: CGFloat) { v.setFrameOrigin(NSPoint(x: snap(x), y: snap(y))) }
    /// 会变的一行字，由几截拼成
    func line(_ x: CGFloat, _ baseline: CGFloat, _ a: TextLine.Anchor = .left, _ say: @escaping (Feed) -> [TextLine.Run]) { let t = add(TextLine(), x, baseline, a); live { t.set(say($0)) } }
}

/// 写出来的一处时间：哪儿的、带不带城市名。岛和球平时显示的时间、展开后写的主时区都是它，都不写秒。
/// 名字要问系统，先记好，不每秒问
struct Clock: Equatable {
    let zone: TimeZone, style: HourStyle
    /// 不写城市名时是空的
    let name: String
    /// 12 小时制，后面还跟着上午、下午
    let isHalf: Bool
    /// 横着写成一行有多宽。照最宽的留，数字一样宽，钟在走也不变
    let width: CGFloat

    init(_ t: Town, isNamed: Bool = true, _ s: Settings) {
        let f = Fonts.text(Size.note); zone = t.zone(); style = s.hours; isHalf = !WorldClock.is24(style); name = isNamed ? t.name(s).cut(f, 98) : ""
        width = ceil((name.isEmpty ? 0 : name.width(f) + 5) + "00:00".width(Fonts.number(13)) + (isHalf ? 4 + max(L("上午").width(f), L("下午").width(f)) : 0))
    }
    /// 平时显示里的时间。那一样不是时间就没有
    init?(_ r: Rest?, _ s: Settings) { guard let r, r.kind == .time else { return nil }; self.init(r.town, isNamed: r.isNamed, s) }
    /// 数和上午、下午分开给
    func amount(_ t: Date) -> Amount { WorldClock.amount(t, zone, style) }
    /// 东京 22:41
    func line(_ t: Date, _ ink: Ink) -> [TextLine.Run] {
        var at = WorldClock.runs(t, zone, style, size: 13, ink); if name.isEmpty { return at }; at[0].gap = 5; return [.init(name, Fonts.text(Size.note), ink.ink2)] + at
    }
    /// 展开后写的主时区，一整句都淡一档
    func note(_ t: Date, _ ink: Ink) -> [TextLine.Run] { line(t, ink).map { var r = $0; r.color = ink.ink2; return r } }
    /// 读屏软件念的
    func spoken(_ t: Date) -> String { (name.isEmpty ? L("时间") : name) + " " + WorldClock.time(t, zone, style) }
}

/// 要写的几处时间：岛和球平时显示的，自己选了主时区时展开后写的
struct Clocks: Equatable {
    var island, ball, home: Clock?
    init(_ s: Settings) { island = Clock(s.islandRest?.first { $0.kind == .time }, s); ball = Clock(s.ballRest, s); home = s.homeCity == nil ? nil : Clock(.home, s) }
}

/// 采集暂停着，数停在什么时候：今天的写几点，再早的写哪一天；一打开就停着、一次都没读到过，是空的
struct Halt: Equatable {
    let at: String
    /// 横着写成一行有多宽
    var width: CGFloat { ceil(L("已暂停").width(Fonts.text(Size.note, .semibold)) + (at.isEmpty ? 0 : 5 + at.width(Fonts.text(Size.note)))) }
    private var isDay: Bool { !at.contains(":") }

    init(_ at: String) { self.at = at }
    /// 没暂停就没有
    init?(_ s: Settings, _ f: Feed) {
        guard s.paused else { return nil }; let t = f.now.time
        self.init(f.now.cpu.use == nil ? "" : Calendar.current.isDate(t, inSameDayAs: f.clock) ? Format.clock(t) : Format.date(t))
    }
    /// 已暂停 1:05
    func line(_ ink: Ink) -> TextLine { TextLine([.init(L("已暂停"), Fonts.text(Size.note, .semibold), ink.ink)] + (at.isEmpty ? [] : [.init(at, Fonts.text(Size.note), ink.ink2, gap: 5)])) }
    /// 球拉开后的头一格：上面几点，下面“已暂停”，和旁边几格对齐
    func cell(at x: CGFloat, _ ink: Ink) -> Box {
        let b = Box(x + 48, 30); if !at.isEmpty { b.add(TextLine(at, isDay ? Fonts.text(Size.note) : Fonts.number(13), ink.ink2), x, 11) }
        b.add(TextLine(L("已暂停"), Fonts.text(Size.note, .semibold), ink.ink), x, at.isEmpty ? 18 : 25.5); return b
    }
    /// 那一格多宽
    var room: CGFloat { 52 + max(L("已暂停").over(36, bold: true), at.over(36)) }
    /// 读屏软件念的
    var spoken: String { at.isEmpty ? L("已暂停") : L("已暂停") + " " + at }
}

/// 岛和球里面的东西。写着时间的那一块单记着：钟走了只重写它，别的不动
class Face: Box {
    var hour: Box?
    func turn(_ feed: Feed) { hour?.refresh(feed) }
}

extension Snapshot {
    /// 46 宽里写得下的下载：单位省掉 B，写 K/s、M/s，满 100 不带小数。按 Mbps 写的是 Kb、Mb，免得和字节混了
    var brisk: Amount {
        guard var v = network.down else { return Self.unknown }; v *= Units.bits ? 0.008 : 0.001; var i = 0; while v >= 999.5, i < 2 { v /= 1000; i += 1 }
        let tenth = (v * 10).rounded() / 10; return Amount(i > 0 && tenth < 100 && tenth != tenth.rounded() ? String(tenth) : String(Int(v.rounded())), ["K", "M", "G"][i] + (Units.bits ? "b" : "/s"))
    }
}

/// 整机 90 W
func whole(_ f: Feed, _ ink: Ink) -> [TextLine.Run] { [.init(L("整机"), Fonts.text(Size.note), ink.ink2)] + f.now[.power].runs(13, ink.ink2, unit: ink.ink2, before: 4) }

extension Number {
    /// 这一样的主读数，旁边没有话陪着，所以到了线自己变橙、变红。暂停时都是灰的，不上色
    static func alone(_ t: Topic, size: CGFloat, ink: Ink, unitSize: CGFloat = Size.note, unitGap: CGFloat = 1.5, anchor: TextLine.Anchor = .left) -> Number {
        let n = Number(t.figure, size: size, ink: ink, unitSize: unitSize, unitGap: unitGap, anchor: anchor); guard ink.warn != ink.hot else { return n }
        n.live { [unowned n] in let l = $0.now.level(t), c = l == .normal ? nil : ink.text(l); if c != n.color { n.color = c } }; return n
    }
}

/// “有新版”的小箭头，蓝底白线。和菜单栏图标后面的是同一个
final class Mark: Box {
    static let size: CGFloat = 12
    /// 停上去写的那句
    static func say(_ version: String) -> String { L("有新版 %@，点击查看", version) }
    static func blue(_ ink: Ink) -> CGColor { Ink.hex(ink.isDark ? 0x3D84EC : 0x2368D2) }
    init(_ ink: Ink) {
        super.init(CGRect(x: 0, y: 0, width: Mark.size, height: Mark.size)); let disc = Shape(fill: Mark.blue(ink)), arrow = Shape(stroke: Ink.hex(0xFFFFFF), 1.4), p = CGMutablePath()
        disc.path = CGPath(ellipseIn: bounds, transform: nil); p.move(to: CGPoint(x: 6, y: 8.8)); p.addLine(to: CGPoint(x: 6, y: 3.6)); p.addLines(between: [CGPoint(x: 3.7, y: 5.7), CGPoint(x: 6, y: 3.4), CGPoint(x: 8.3, y: 5.7)])
        arrow.path = p; arrow.lineCap = .round; arrow.lineJoin = .round; add(disc); add(arrow)
    }
}

/// 收起时的小温度圈。轨道上不分段，这么小画了看不清；两头是圆的
final class Ring: Box {
    init(_ size: CGFloat, ink: Ink) {
        let c = size / 2, r = c - 1.5, cap = 1.5 / r / (240 * .pi / 180), track = Shape(stroke: ink.track, 3), arc = Shape(stroke: ink.arc, 3), p = CGMutablePath()
        p.addArc(center: CGPoint(x: c, y: c), radius: r, startAngle: 150 * .pi / 180, endAngle: 390 * .pi / 180, clockwise: false)
        super.init(CGRect(x: 0, y: 0, width: size, height: size))
        for l in [track, arc] { l.path = p; l.lineCap = .round; l.strokeStart = cap; l.strokeEnd = 1 - cap; add(l) }
        // 它一直在屏幕上，一度只差半个点，直接到位，不为它每秒跑一段动画
        live { arc.strokeEnd = roundSpan($0.now.fraction(.temperature) ?? 0, cap: cap).to; arc.strokeColor = ink.fill($0.now.level(.temperature), ink.arc) }
    }
}

/// 上面名字、下面数，对着一条中线。岛贴两侧时每样都是它，球上温度以外的也是它。它自己没有大小，不挡点击
final class Named: Box {
    /// big 是球上的，数大一号，下载多一个箭头；small 是名字都小一号。时间不写城市名时，上面写上午、下午；24 小时制的写“时间”，球上画个钟
    init(_ k: Rest.Kind, _ clock: Clock?, big: Bool = false, small: Bool = false, ink: Ink, lit: Ink) {
        let size: CGFloat = big ? 14 : 13, y1 = big ? 11.5 : 10.5, y2 = big ? 28.5 : 26.5
        super.init(.zero)
        func tag(_ s: String) -> [TextLine.Run] { [.init(s, Fonts.text(small || s.over(38) > 0 ? 10 : Size.note), ink.ink2, limit: big ? 40 : 42)] }
        switch k {
        case .time:
            guard let c = clock else { return }; line(0, y2, .center) { [.init(c.amount($0.clock).number, Fonts.number(size), lit.ink)] }
            if big, c.name.isEmpty, !c.isHalf { put(Glyph(.history, 14, 1.5, lit.ink2), -7, 0.5) } else { line(0, y1, .center) { tag(!c.name.isEmpty ? c.name : c.isHalf ? c.amount($0.clock).unit : k.name) } }
        case .network where big:
            let arrow = put(Glyph(.down, 11, 1.5, ink.ink), 0, 4), n = add(TextLine(), 0, 0), unit = add(TextLine(), 0, 0)
            live { [unowned self] f in
                let a = f.now[.down]; n.set(a.number, Fonts.number(size), ink.ink); unit.set(a.unit, Fonts.number(10), ink.ink2); let x = -(14 + n.width) / 2
                move(arrow, x, 4); n.put(x + 14, 14.5); unit.put(0, 26.5, .center)
            }
        default:
            add(TextLine(tag(k.brief)), 0, y1, .center)
            if let t = k.topic, k != .network { put(Number.alone(t, size: size, ink: ink, unitSize: 10, unitGap: 1, anchor: .center), 0, y2) } else { line(0, y2, .center) { $0.now.brisk.runs(size, ink.ink, unit: ink.ink2, unitSize: 10, gap: 1) } }
        }
    }
}

/// 收起时横着排的一样：小圈、名字或者箭头，后面跟着数
final class Tiny: Box {
    private let long: () -> CGFloat
    var width: CGFloat { long() }
    /// ink 是数的颜色，暂停时灰一档；时间和“有新版”的小箭头一直用 lit
    convenience init?(_ b: Bit, _ clock: Clock?, height: CGFloat, ink: Ink, lit: Ink) {
        switch b { case .item(.time): guard let clock else { return nil }; self.init(clock, height: height, ink: lit); case .item(let k): self.init(k, height: height, ink: ink); case .fresh: self.init(mark: lit, height: height) }
    }
    private init(mark ink: Ink, height: CGFloat) { long = { Mark.size }; super.init(CGRect(x: 0, y: 0, width: Mark.size, height: height)); put(Mark(ink), 0, (height - Mark.size) / 2) }
    private init(_ k: Rest.Kind, height: CGFloat, ink: Ink) {
        let c = height / 2, number = Number.alone(k.topic ?? .temperature, size: 13, ink: ink)
        let name = k == .temperature || k == .network ? nil : TextLine(k.name, Fonts.text(Size.note), ink.ink2)
        let head = name?.width ?? (k == .temperature ? 18 : 10); long = { head + 5 + number.width }
        super.init(CGRect(x: 0, y: 0, width: head + 5, height: height))
        if let name { add(name, 0, c + 4) } else if k == .temperature { put(Ring(18, ink: ink), 0, c - 9) } else { put(Glyph(.down, 10, 1.5, ink.ink), 0, c - 5) }
        put(number, head + 5, c + 4.5)
    }
    private init(_ clock: Clock, height: CGFloat, ink: Ink) {
        let t = TextLine(); long = { t.width }
        super.init(CGRect(x: 0, y: 0, width: clock.width, height: height)); add(t, 0, height / 2 + 4.5); live { t.set(clock.line($0.clock, ink)) }
    }
}

/// 一根竖条：底槽、走到几成、数和名字。竖着排时居中写在下面，横着排时写在右边
final class Upright: Box {
    init(_ i: Item, width w: CGFloat, ink: Ink) {
        super.init(CGRect(x: 0, y: 0, width: w, height: 72)); let c = w / 2
        bar(i.topic, 10, 38, ink, at: c - 5); put(Number.alone(i.topic, size: 13, ink: ink, anchor: .center), c, 54); add(TextLine(i.topic.name, Fonts.text(Size.note), ink.ink2), c, 69, .center)
    }
    /// 写在右边时怎么叫
    static func name(_ t: Topic) -> String { t == .temperature ? Rest.Kind.temperature.brief : t.name }
    init(beside t: Topic, ink: Ink) {
        super.init(CGRect(x: 0, y: 0, width: 48, height: 30))
        bar(t, 8, 30, ink, at: 0); put(Number.alone(t, size: 13, ink: ink), 14, 11); add(TextLine(Self.name(t), Fonts.text(Size.note), ink.ink2), 14, 25.5)
    }
    private func bar(_ t: Topic, _ w: CGFloat, _ h: CGFloat, _ ink: Ink, at x: CGFloat) {
        let b = put(Pillar(width: w, height: h, radius: 4, ink: ink, tint: ink.arc), x, 0)
        live { b.set($0.now.fraction(t) ?? 0, $0.now.level(t)) }
    }
}

/// 现在占用最高的那个：图标、名字、多少。名字太长就截短，后面两截跟着它走。only 是只看这一个，写它占满几个核
final class Eater: Box {
    private let icon = Layer(), name = TextLine(), word: TextLine, value = TextLine(); private var id: Int32?
    /// pale 把彩色的图标也淡下去
    init(_ rank: Rank, only who: String? = nil, width: CGFloat, ink: Ink, pale: Bool = false) {
        word = TextLine(who != nil ? L("占满") : rank == .power ? L("耗电最高") : L("占用最高"), Fonts.text(Size.note), ink.ink2)
        super.init(CGRect(x: 0, y: 0, width: width, height: 18))
        icon.frame = CGRect(x: 0, y: 0, width: 18, height: 18); icon.opacity = pale ? 0.5 : 1; add(icon); add(name, 25, 14); add(word, 0, 13); add(value, 0, 13.5)
        live { [weak self] f in
            guard let self else { return }; let p = who == nil ? f.top(rank, 1).first : f.procs.all.first { $0.name == who }; isHidden = p == nil; guard let p else { return }
            if id != p.id { id = p.id; icon.contents = AppIcon.image(p) }
            let much = p[rank].map { who == nil ? Format.by(rank, $0) : Amount(String(format: "%.1f", $0 / 100 * Double(f.machine.cores)), L("个核")) } ?? Snapshot.unknown
            value.set(much.runs(13, ink.ink, unit: ink.ink2))
            name.set(p.name, Fonts.text(), ink.ink, limit: width - 39 - word.width - value.width)
            word.put(32 + name.width, 13); value.put(39 + name.width + word.width, 13.5)
        }
    }
}

extension Press {
    /// 实底的小按钮：停着时亮一点
    convenience init(_ title: String, ink: CGColor, base: CGColor, over: CGColor, press: @escaping () -> Void) {
        let t = TextLine(title, Fonts.text(12), ink), w = ceil(t.width) + 22
        self.init(CGRect(x: 0, y: 0, width: w, height: 24), label: title, press: press)
        layer!.backgroundColor = base; layer!.cornerRadius = 12; hoverBack(over, inset: 0, radius: 12); add(t, w / 2, 16, .center)
    }
}

/// 量过的字宽。鼠标在岛上一动就要算好几遍要多宽，不每次都问系统。里面有软件的名字、读数，会越记越多，满 500 条就从头记
private struct Written: Hashable { var text: String, size: CGFloat, bold: Bool }
private var widths: [Written: CGFloat] = [:]

extension String {
    func width(_ font: NSFont) -> CGFloat { (self as NSString).size(withAttributes: [.font: font]).width }
    /// 比留好的地方宽出多少。宽窄都是照中文定的稿，名字两个字、12 号字、24 点；英文长，多出来的照数加上去
    func over(_ room: CGFloat = 24, _ size: CGFloat = Size.note, bold: Bool = false) -> CGFloat {
        let k = Written(text: self, size: size, bold: bold), w = widths[k] ?? width(Fonts.text(size, bold ? .semibold : .regular)); if widths[k] == nil { if widths.count >= 500 { widths = [:] }; widths[k] = w }; return max(0, ceil(w - room))
    }
    /// 截到放得下，末尾写省略号
    func cut(_ font: NSFont, _ room: CGFloat) -> String {
        if width(font) <= room { return self }
        var s = self; while !s.isEmpty, (s + "…").width(font) > room { s.removeLast() }
        return s.trimmingCharacters(in: .whitespaces) + "…"
    }
}
