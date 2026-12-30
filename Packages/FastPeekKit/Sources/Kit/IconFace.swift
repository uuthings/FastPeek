import AppKit
import Core

/// 菜单栏图标这一刻长什么样，全是值：两次一样就不用重画。由 IconMaker 拼出来。
/// 坐标从左上角算起，高 22，和系统给的按钮一样高；宽由里面的东西定。
public struct IconFace: Equatable {
    /// 什么颜色：和菜单栏上别的字一样、上了色但没事、偏高、很高
    enum Tone { case plain, calm, warn, hot }
    /// 上下两行里的一行：前头是名字、箭头，或者什么都没有。有名字的数靠右，别的靠左
    struct Row: Equatable { enum Head: Equatable { case none, up, down, name(String) }; var head = Head.none; var value: Amount; var tone = Tone.plain }
    enum Part: Equatable {
        /// 圈走到几成。gauge 是缺口朝下的表盘，不是的画整圈
        case ring(Double?, gauge: Bool, Tone)
        /// digits：最近一分钟里最多几位
        case number(Amount, Tone, digits: CGFloat)
        /// 小曲线，0 到 1，空的那段断开。heat：画的是温度，过了线的几截换颜色
        case curve([Double?], width: CGFloat, Tone, heat: Bool)
        /// 每个核一根，单位是半点，满格 28；breaks 是哪几根前面多隔一点，一种核一块；后面是每根什么颜色
        case cores([Int], breaks: Set<Int>, [Tone])
        /// 一根粗柱，单位同上。low：下面这么高的一截是系统占的，上面是用户的，浅一档；不分两截的是 nil
        case bar(Int?, low: Int? = nil, Tone)
        case dot(Tone)
        /// 电池，单位是半点，满格 34
        case cell(Int?, Tone)
        case rows([Row], width: CGFloat)
        /// 两个速度的图：上面上传、写，最高 6；下面下载、读，最高 8
        case flow(up: [Int], down: [Int], Tone)
        case sign(Glyph.Name)
        /// 名字，小一号、浅一档
        case word(String)
        /// 自己写的一段文字
        case text(String, width: CGFloat)
    }
    public static let height: CGFloat = 22
    /// 一块看一样，一块里从左到右放几样
    var blocks: [[Part]] = []
    /// 块和块隔多远
    var gap: CGFloat = 10
    /// 面板从这儿开着，下面垫了一层底，字要换成在底上也看得清的那一档
    public var isOpen = false
    /// 设置里点了暂停：数停在那儿，整个变灰
    var isPaused = false
    /// 有新版：最后面跟一个蓝底小箭头，暂停着也不灰
    public var isFresh = false
    public init() {}

    public var width: CGFloat { lay(nil, .light) + (isFresh ? 18 : 0) }
    public func draw(_ c: CGContext, dark: Bool) {
        let ink = BarInk.of(dark: dark, open: isOpen); c.saveGState(); defer { c.restoreGState() }
        if isPaused { c.saveGState(); c.setAlpha(0.4); c.beginTransparencyLayer(auxiliaryInfo: nil) }
        let w = lay(c, ink); if isPaused { c.endTransparencyLayer(); c.restoreGState() }
        if isFresh { mark(c, CGPoint(x: w + 6, y: 5), ink.calmFill) }
    }

    /// 从左往右摆。不给画布就只量宽。每样都从整点开始，圈和柱子在 1 倍屏上才利落
    private func lay(_ c: CGContext?, _ ink: BarInk) -> CGFloat {
        c?.setShouldSmoothFonts(false); c?.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        var x: CGFloat = 0
        for (i, block) in blocks.enumerated() {
            if i > 0 { x = (x + gap).rounded() }
            for (j, part) in block.enumerated() { if j > 0 { x = (x + 4).rounded() }; x = put(part, x, c, ink) }
        }
        return ceil(x)
    }
    /// 画一样，返回它的右边。单行的字都站在 16 这条线上，两行的在 9 和 20
    private func put(_ part: Part, _ x: CGFloat, _ c: CGContext?, _ ink: BarInk) -> CGFloat {
        let whole = c.map { abs($0.ctm.a) < 1.5 } ?? false
        /// 半点数换成多高。1 倍屏上取整点，边才利落；再小也露一点
        func tall(_ half: Int) -> CGFloat { max(1, whole ? (CGFloat(half) / 2).rounded() : CGFloat(half) / 2) }
        switch part {
        case let .ring(f, gauge, tone):
            if let c { ring(c, CGPoint(x: x + 8, y: 11), gauge, f, ink.ring, ink.fill(tone)) }
            return x + 16
        case let .number(a, tone, digits):
            // 总是留够两位，9 变成 10 时整个图标不变宽。一直是一位数就靠左，挨着前面的图；上过两位就靠右，来回跳时单位不动
            func runs(_ a: Amount, _ digits: CGFloat) -> [TextLine.Run] { a.isWord ? [.init(a.number, Fonts.text(Size.row, .semibold), ink.text(tone))] : a.runs(Size.row, ink.text(tone), unit: ink.ink2, unitSize: IconFace.least, digits: digits) }
            return max(IconFace.write(runs(a, digits), x, 16, c), IconFace.write(runs(a.widest, max(2, digits)), x, 16, nil))
        case let .curve(v, width, tone, heat):
            if let c { curve(c, CGRect(x: x, y: 4, width: width, height: 14), v, ink.fill(tone), heat, ink) }
            return x + width
        case let .cores(v, breaks, tones):
            // 核特别多的机型每根收成 1 点宽，不然一个图标占掉半条菜单栏
            let w: CGFloat = v.count > 20 ? 1 : 2; var x = x
            for (i, h) in v.enumerated() {
                if breaks.contains(i) { x += 2 }
                c?.setFillColor(ink.track); c?.fill(CGRect(x: x, y: 4, width: w, height: 14))
                c?.setFillColor(ink.fill(tones[i])); c?.fill(CGRect(x: x, y: 18 - tall(h), width: w, height: tall(h))); x += w + 1
            }
            return x
        case let .bar(h, low, tone):
            if let c {
                let r = CGRect(x: x, y: 4, width: 6, height: 14), color = ink.fill(tone); c.saveGState(); c.addPath(CGPath(roundedRect: r, cornerWidth: 2, cornerHeight: 2, transform: nil)); c.clip()
                func fill(_ high: CGFloat, _ color: CGColor) { c.setFillColor(color); c.fill(CGRect(x: x, y: 18 - high, width: 6, height: high)) }
                fill(14, ink.track)
                if let h {
                    let all = tall(h), dot: CGFloat = whole ? 1 : 0.5
                    fill(all, low == nil ? color : color.copy(alpha: 0.5) ?? color)
                    // 两截都有时，再少也各露一个像素；一共只有一格就都算系统的
                    if let low, low > 0 { fill(low < h ? max(dot, min(tall(low), all - dot)) : all, color) }
                }
                c.restoreGState()
            }
            return x + 6
        case let .dot(tone):
            c?.setFillColor(ink.fill(tone)); c?.fillEllipse(in: CGRect(x: x, y: whole ? 7 : 6.5, width: 9, height: 9))
            return x + 9
        case let .cell(w, tone):
            if let c {
                let box = CGRect(x: x, y: whole ? 6 : 5.5, width: 22, height: 11), inner = box.insetBy(dx: whole ? 2 : 2.5, dy: whole ? 2 : 2.5)
                c.addPath(CGPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 3.5, cornerHeight: 3.5, transform: nil)); c.setStrokeColor(ink.line); c.setLineWidth(1); c.strokePath()
                if let w, w > 0 {
                    // 先定下多长再算圆角：圆角的两倍比长还大，CGPath 会直接崩
                    let room = inner.width * CGFloat(w) / 34, long = max(1, whole ? room.rounded() : room), r = min(2, long / 2)
                    c.addPath(CGPath(roundedRect: CGRect(x: inner.minX, y: inner.minY, width: long, height: inner.height), cornerWidth: r, cornerHeight: r, transform: nil)); c.setFillColor(ink.fill(tone)); c.fillPath()
                }
            }
            return x + 22
        case let .rows(rows, width):
            // 宽早就定好了，只量宽时不用把字再排一遍
            if let c {
                for (r, y) in zip(rows, [CGFloat(9), 20]) {
                    let v = r.runs(ink)
                    switch r.head {
                    case .none: _ = IconFace.write(v, x, y, c)
                    case .up, .down: stroke(c, r.head == .up ? .up : .down, 8, CGPoint(x: x, y: y - 7.5), ink.ink); _ = IconFace.write(v, x + 11, y, c)
                    case let .name(s): _ = IconFace.write([.init(s, Fonts.text(IconFace.least), ink.ink2)], x, y, c); _ = IconFace.write(v, x + width - IconFace.write(v, 0, y, nil), y, c)
                    }
                }
            }
            return x + width
        case let .flow(up, down, tone):
            if let c {
                c.setFillColor(ink.fill(tone))
                for (i, h) in up.enumerated() { c.fill(CGRect(x: x + CGFloat(i) * 3, y: 9 - CGFloat(h), width: 2, height: CGFloat(h))) }
                for (i, h) in down.enumerated() { c.fill(CGRect(x: x + CGFloat(i) * 3, y: 11, width: 2, height: CGFloat(h))) }
            }
            return x + 32
        case let .sign(name):
            if let c { stroke(c, name, 14, CGPoint(x: x, y: 4), ink.ink) }
            return x + 14
        case let .word(s): return IconFace.write([.init(s, Fonts.text(Size.note), ink.ink2, limit: 66)], x, 16, c)
        case let .text(s, width):
            if let c { _ = IconFace.write(IconFace.own(s, ink), x, 16, c) }
            return x + width
        }
    }

    // MARK: 几样画法

    /// 轨道和走过的一样宽，走过的盖在上面，一共 16 宽，两头是圆的。平时一个颜色，过线了整段变色
    private func ring(_ c: CGContext, _ o: CGPoint, _ gauge: Bool, _ f: Double?, _ track: CGColor, _ color: CGColor) {
        let start = (gauge ? -210 : -90) * Double.pi / 180, all = (gauge ? 240 : 360) * Double.pi / 180
        func arc(_ f: Double, _ color: CGColor) {
            // 整圈的不分两头
            let s = gauge || f < 1 ? roundSpan(f, cap: 1.25 / 6.75 / all) : (from: 0, to: 1)
            c.addArc(center: o, radius: 6.75, startAngle: start + all * s.from, endAngle: start + all * s.to, clockwise: false)
            c.setStrokeColor(color); c.setLineWidth(2.5); c.setLineCap(.round); c.strokePath()
        }
        arc(1, track); if let f, f > 0 { arc(f, color) }
    }
    /// 小曲线画温度时从多少度到多少度
    static let heat = 30.0...106.0
    /// 只知道一刻时画一小截平的，免得空着。线的两头是圆的，左右各让出半条线，不然画到图标外面会被切平
    private func curve(_ c: CGContext, _ r: CGRect, _ v: [Double?], _ base: CGColor, _ heat: Bool, _ ink: BarInk) {
        let half: CGFloat = 0.625, top = r.minY + half, room = r.height - half, left = r.minX + half, step = (r.width - half * 2) / CGFloat(max(1, v.count - 1))
        func y(_ f: Double) -> CGFloat { top + room * (1 - CGFloat(f)) }
        var runs: [[CGPoint]] = [[]]
        for (i, f) in v.enumerated() { if let f { runs[runs.count - 1].append(CGPoint(x: left + CGFloat(i) * step, y: y(f))) } else if runs.last?.isEmpty == false { runs.append([]) } }
        let line = CGMutablePath(), area = CGMutablePath()
        for var p in runs where !p.isEmpty {
            if p.count == 1 { p.insert(CGPoint(x: max(left, p[0].x - 2), y: p[0].y), at: 0) }
            line.addLines(between: p); area.addLines(between: p + [CGPoint(x: p[p.count - 1].x, y: r.maxY), CGPoint(x: p[0].x, y: r.maxY)]); area.closeSubpath()
        }
        let warm = y(IconFace.heat.share(Lines.heat.warn)), hot = y(IconFace.heat.share(Lines.heat.hot)), low = r.maxY + 1, high = r.minY - 1
        for (from, to, color) in heat ? [(low, warm, base), (warm, hot, ink.warnFill), (hot, high, ink.hotFill)] : [(low, high, base)] {
            c.saveGState(); c.clip(to: CGRect(x: r.minX - 2, y: to, width: r.width + 4, height: from - to))
            c.saveGState(); c.setAlpha(ink.wash); c.addPath(area); c.setFillColor(color); c.fillPath(); c.restoreGState()
            c.addPath(line); c.setStrokeColor(color); c.setLineWidth(half * 2); c.setLineJoin(.round); c.setLineCap(.round); c.strokePath(); c.restoreGState()
        }
    }
    /// 有新版的小箭头：12 点的蓝圆，里面一个白的向上箭头
    private func mark(_ c: CGContext, _ at: CGPoint, _ color: CGColor) {
        c.saveGState(); defer { c.restoreGState() }; c.translateBy(x: at.x, y: at.y); c.setFillColor(color); c.fillEllipse(in: CGRect(x: 0, y: 0, width: 12, height: 12))
        c.move(to: CGPoint(x: 6, y: 8.8)); c.addLine(to: CGPoint(x: 6, y: 3.6)); c.addLines(between: [CGPoint(x: 3.7, y: 5.7), CGPoint(x: 6, y: 3.4), CGPoint(x: 8.3, y: 5.7)])
        c.setStrokeColor(Ink.hex(0xFFFFFF)); c.setLineWidth(1.4); c.setLineCap(.round); c.setLineJoin(.round); c.strokePath()
    }
    private func stroke(_ c: CGContext, _ name: Glyph.Name, _ size: CGFloat, _ at: CGPoint, _ color: CGColor) {
        c.saveGState(); c.translateBy(x: at.x, y: at.y); c.addPath(Glyph.path(name, size)); c.setStrokeColor(color); c.setLineWidth(1.5); c.setLineCap(.round); c.setLineJoin(.round); c.strokePath(); c.restoreGState()
    }

    // MARK: 字

    /// 最小的字：单位，和叠成两行时的数、名字。全软件只有图标、岛和球里能小到这么小
    static let least: CGFloat = 10
    /// 两行要多宽。两个速度的最窄 50，数短的时候旁边不空着跳
    static func room(_ rows: [Row]) -> CGFloat {
        ceil(rows.map { r in
            let v = write(r.runs(.light), 0, 0, nil)
            return switch r.head { case .none: v; case .up, .down: max(50, 11 + v); case let .name(s): write([.init(s, Fonts.text(least), BarInk.light.ink)], 0, 0, nil) + 4 + max(v, write(Row(value: r.value.widest).runs(.light), 0, 0, nil)) }
        }.max() ?? 0)
    }
    static func room(_ text: String) -> CGFloat { ceil(write(own(text, .light), 0, 0, nil)) }
    /// 自己写的那段文字。太长就截断：图标太宽，系统会整个藏起来
    private static func own(_ s: String, _ ink: BarInk) -> [TextLine.Run] { [.init(s, Fonts.text(13), ink.ink, limit: 180)] }
    /// 几截字写在一条基线上，返回写到哪。不给画布就只量宽
    private static func write(_ runs: [TextLine.Run], _ x: CGFloat, _ baseline: CGFloat, _ c: CGContext?) -> CGFloat {
        var x = x
        for r in runs {
            let look: [NSAttributedString.Key: Any] = [.font: r.font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): r.color]
            var line = CTLineCreateWithAttributedString(NSAttributedString(string: r.text, attributes: look)), w = CTLineGetTypographicBounds(line, nil, nil, nil)
            if w > r.limit, let cut = CTLineCreateTruncatedLine(line, r.limit, .end, CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: look))) { line = cut; w = CTLineGetTypographicBounds(cut, nil, nil, nil) }
            let room = max(w, r.width); x += r.gap
            if let c { c.textPosition = CGPoint(x: x + room - w, y: baseline); CTLineDraw(line, c) }
            x += room
        }
        return x
    }
}

private extension Amount {
    /// 留多宽照它量。速度的位数和单位老是跳，一律按 888 MB/s 留，旁边的图标才不会跟着挪
    var widest: Amount { unit.hasSuffix("B/s") ? Amount("888", "MB/s") : self }
}
private extension IconFace.Row {
    func runs(_ ink: BarInk) -> [TextLine.Run] { value.runs(IconFace.least, ink.text(tone), unit: ink.ink2, unitSize: IconFace.least) }
}
extension IconFace.Tone {
    /// calm：没事时也上色，用蓝的
    init(_ l: Level, calm: Bool) { self = l == .hot ? .hot : l == .warn ? .warn : calm ? .calm : .plain }
}
extension ClosedRange<Double> {
    /// 这个数走到了几成，出了头算到头
    func share(_ v: Double) -> Double { (Swift.min(Swift.max(v, lowerBound), upperBound) - lowerBound) / (upperBound - lowerBound) }
}

/// 菜单栏上的一套颜色。底是壁纸透上来的，字比面板里更深或更亮；数值照定稿
public struct BarInk {
    let ink, ink2, line, track, ring, calm, warn, hot, calmFill, warnFill, hotFill: CGColor, wash: CGFloat
    func text(_ t: IconFace.Tone) -> CGColor { switch t { case .plain: ink; case .calm: calm; case .warn: warn; case .hot: hot } }
    func fill(_ t: IconFace.Tone) -> CGColor { switch t { case .plain: ink; case .calm: calmFill; case .warn: warnFill; case .hot: hotFill } }

    static let light = BarInk(ink: Ink.hex(0x16191C), ink2: Ink.hex(0x3C434A), line: Ink.hex(0x16191C, 0.26), track: Ink.hex(0x16191C, 0.14), ring: Ink.hex(0x16191C, 0.2), calm: Ink.light.accentText, warn: Ink.hex(0x9A5000), hot: Ink.hex(0xC02718), calmFill: Ink.light.accent, warnFill: Ink.light.warnFill, hotFill: Ink.light.hotFill, wash: Ink.light.wash)
    static let dark = BarInk(ink: Ink.hex(0xF4F6F8), ink2: Ink.hex(0xC3CAD1), line: Ink.hex(0xF4F6F8, 0.32), track: Ink.hex(0xF4F6F8, 0.22), ring: Ink.hex(0xF4F6F8, 0.25), calm: Ink.dark.accentText, warn: Ink.dark.warn, hot: Ink.dark.hot, calmFill: Ink.dark.accent, warnFill: Ink.dark.warnFill, hotFill: Ink.dark.hotFill, wash: Ink.dark.wash)
    private static let lightOpen = light.with(calm: Ink.hex(0x184E9F), warn: Ink.hex(0x8A4700), hot: Ink.hex(0xA82216)), darkOpen = dark.with(calm: Ink.hex(0x9AC2FA), warn: Ink.hex(0xFFC279), hot: Ink.hex(0xFFA194))
    private func with(calm: CGColor, warn: CGColor, hot: CGColor) -> BarInk { BarInk(ink: ink, ink2: ink2, line: line, track: track, ring: ring, calm: calm, warn: warn, hot: hot, calmFill: calmFill, warnFill: warnFill, hotFill: hotFill, wash: wash) }
    static func of(dark isDark: Bool, open: Bool) -> BarInk { isDark ? (open ? darkOpen : dark) : (open ? lightOpen : light) }

    /// 图标下面垫的底：面板开着时、鼠标停着时
    public static func pad(dark: Bool) -> CGColor { dark ? Ink.hex(0xFFFFFF, 0.18) : Ink.hex(0x0F1720, 0.12) }
    public static let hover = Ink.hex(0x808890, 0.22)
}
