import AppKit
import Core

/// 曲线：经过每个点、不冲过最高最低的圆滑线，底下一片从上往下淡没。
/// 没有记录的（nil）当零画，线不断：直直落到底，贴着底边走，有记录了再直直上去，那一段一直是平时的颜色。空档窄到几个像素的直接连过去，免得扎下去一根刺。
/// 头一个有数的以前、最后一个有数的以后什么都不画，要画到头的用 head、tail 说明。
/// cuts 是过线换颜色，线和底下那片一起换：高了才要紧的，从线那儿起往上换；低了才要紧的（.juice，电量），哪一段低就把那一段整个换掉。
/// dot 在最后一个点画圆点，会在右边让出位置。
public final class Wave: Box {
    public static let heat = Lines.heat
    /// 贴着底边走的那截，离底边多远；窄过多少的空档直接连过去
    static let foot: CGFloat = 2, thin: CGFloat = 6
    private let ink: Ink, dot: CGFloat, line: CGFloat, cuts: Lines?
    private var coats: [Coat] = [], end: Shape?, low = 0.0, high = 1.0
    public var tint: CGColor
    /// 夹在那片颜色和线中间再画一样：拿来比的另一条线。放在下面会染上颜色，放在上面会盖住线。没给就什么都不多。只给整条是一件的用
    public var between: CALayer? { didSet { oldValue?.removeFromSuperlayer() } }
    public init(width: CGFloat, height: CGFloat, line: CGFloat = 1.5, dot: CGFloat = 0, cuts: Lines? = nil, ink: Ink, tint: CGColor? = nil) {
        self.ink = ink; self.dot = dot; self.cuts = cuts; self.line = line; self.tint = tint ?? ink.accent
        super.init(CGRect(x: 0, y: 0, width: width, height: height))
        if dot > 0 { let s = Shape(); s.path = CGPath(ellipseIn: CGRect(x: -dot, y: -dot, width: dot * 2, height: dot * 2), transform: nil); s.zPosition = 1; end = add(s) }
    }

    /// 从左数几成的地方画在哪；这个数画多高。要在线上放点、写字的照它摆，set 过才准
    public func x(_ f: Double) -> CGFloat { CGFloat(f) * (bounds.width - dot) }
    public func y(_ v: Double) -> CGFloat { height(min(max(v, low), high)) }
    private func height(_ v: Double) -> CGFloat { let top = max(line / 2, dot); return top + (bounds.height - Self.foot - top) * CGFloat((high - v) / (high - low)) }

    /// 头一个点离左边、最后一个点离右边还有一截的，那一截怎么画：不画；没有记录，和中间的空档一样贴着底边；差一点点没到头，平着接过去
    public enum Rim { case none, foot, flat }
    /// v 隔得一样宽。at 给了就照它摆：每个点在从左数几成的地方，从小到大
    public func set(_ v: [Double?], at: [Double]? = nil, min lo: Double, max hi: Double, head: Rim = .none, tail: Rim = .none) {
        low = lo; high = max(hi, lo + 1e-9)
        let step = 1 / Double(max(1, v.count - 1)); var runs: [[Spot]] = [], was = -1
        for (i, q) in v.enumerated() {
            guard let q else { continue }
            let p = Spot(at: CGPoint(x: x(at?[i] ?? Double(i) * step), y: y(q)), value: q)
            if let last = runs.last?.last, i - was == 1 || p.at.x - last.at.x < Self.thin { if p.at.x - last.at.x < 0.01 { runs[runs.count - 1].removeLast() }; runs[runs.count - 1].append(p) } else { runs.append([p]) }
            was = i
        }
        let foot = bounds.height - Self.foot, wide = x(1); end?.isHidden = runs.isEmpty
        guard let a = runs.first?.first, let b = runs.last?.last else {
            // 一处有数的都没有
            let path = CGMutablePath(), area = CGMutablePath(); guard head == .foot || tail == .foot else { return dress([], path, area) }
            path.move(to: CGPoint(x: 0, y: foot)); path.addLine(to: CGPoint(x: wide, y: foot)); area.addRect(CGRect(x: 0, y: foot, width: wide, height: Self.foot)); return dress([(-Coat.room, bounds.width + Coat.room, .normal)], path, area)
        }
        if let end { end.position = b.at; end.fillColor = ink.fill(cuts?.level(b.value) ?? .normal, tint) }
        let path = Self.chain(runs.map { $0.map(\.at) }, foot: foot, head: head, tail: tail, to: wide), area = path.mutableCopy()!
        area.addLine(to: CGPoint(x: tail == .none ? b.at.x : wide, y: bounds.height)); area.addLine(to: CGPoint(x: head == .none ? a.at.x : 0, y: bounds.height)); area.closeSubpath()
        dress(cuts.map { $0.isLow ? spans(runs, $0, head: head == .foot, tail: tail == .foot) : [(-Coat.room, bounds.width + Coat.room, .normal)] } ?? [(-Coat.room, bounds.width + Coat.room, .normal)], path, area)
    }

    // MARK: 线

    private struct Spot { let at: CGPoint, value: Double }
    /// 单调平滑，和部件样板（parts.js 的 smooth）是同一个算法。从 p 的头一个点画起，画笔已经在那儿了
    private static func smooth(_ p: [CGPoint], _ path: CGMutablePath) {
        let n = p.count; guard n > 2 else { return path.addLine(to: n == 2 ? p[1] : CGPoint(x: p[0].x + 0.01, y: p[0].y)) }
        let d = (0..<n - 1).map { (p[$0 + 1].y - p[$0].y) / (p[$0 + 1].x - p[$0].x) }; var t = [CGFloat](repeating: 0, count: n)
        for i in 1..<n - 1 where d[i - 1] * d[i] > 0 {
            let a = p[i].x - p[i - 1].x, b = p[i + 1].x - p[i].x, mean = (d[i - 1] * b + d[i] * a) / (a + b)
            t[i] = (d[i] > 0 ? 2 : -2) * min(abs(d[i - 1]), abs(d[i]), abs(mean) / 2)
        }
        t[0] = (3 * d[0] - t[1]) / 2; t[n - 1] = (3 * d[n - 2] - t[n - 2]) / 2
        for i in 0..<n - 1 { let h = (p[i + 1].x - p[i].x) / 3; path.addCurve(to: p[i + 1], control1: CGPoint(x: p[i].x + h, y: p[i].y + h * t[i]), control2: CGPoint(x: p[i + 1].x - h, y: p[i + 1].y - h * t[i + 1])) }
    }
    /// 几段接成一条。中间没有记录的那一截直直落到底，拐角抹圆，贴着底边走，再直直上去。wide 是右边画到哪
    static func chain(_ runs: [[CGPoint]], foot: CGFloat, head: Rim = .none, tail: Rim = .none, to wide: CGFloat = 0) -> CGMutablePath {
        let path = CGMutablePath(); var was: CGPoint?
        func bend(_ d: CGFloat, _ p: CGPoint) -> CGFloat { max(0, min(4, d / 2, foot - p.y)) }
        for r in runs {
            let b = r[0]; defer { was = r.last }
            if let a = was {
                let q = max(0, min(4, (b.x - a.x) / 2, foot - a.y, foot - b.y))
                path.addLine(to: CGPoint(x: a.x, y: foot - q)); path.addQuadCurve(to: CGPoint(x: a.x + q, y: foot), control: CGPoint(x: a.x, y: foot))
                path.addLine(to: CGPoint(x: b.x - q, y: foot)); path.addQuadCurve(to: CGPoint(x: b.x, y: foot - q), control: CGPoint(x: b.x, y: foot)); path.addLine(to: b)
            } else if head == .foot {
                let q = bend(b.x, b); path.move(to: CGPoint(x: 0, y: foot)); path.addLine(to: CGPoint(x: b.x - q, y: foot)); path.addQuadCurve(to: CGPoint(x: b.x, y: foot - q), control: CGPoint(x: b.x, y: foot)); path.addLine(to: b)
            } else if head == .flat, b.x > 0 { path.move(to: CGPoint(x: 0, y: b.y)); path.addLine(to: b) } else { path.move(to: b) }
            smooth(r, path)
        }
        if let a = was, wide > a.x {
            if tail == .flat { path.addLine(to: CGPoint(x: wide, y: a.y)) }
            if tail == .foot { let q = bend(wide - a.x, a); path.addLine(to: CGPoint(x: a.x, y: foot - q)); path.addQuadCurve(to: CGPoint(x: a.x + q, y: foot), control: CGPoint(x: a.x, y: foot)); path.addLine(to: CGPoint(x: wide, y: foot)) }
        }
        return path
    }

    // MARK: 颜色

    /// 低了才要紧的，从左到右一段段各是第几级。两个点不一样时从正中间换；没有记录的那截是平时的
    private func spans(_ runs: [[Spot]], _ cuts: Lines, head: Bool, tail: Bool) -> [(CGFloat, CGFloat, Level)] {
        var out: [(from: CGFloat, to: CGFloat, level: Level)] = []
        func go(_ to: CGFloat, _ l: Level) { let from = out.last?.to ?? -Coat.room; if out.last?.level == l { out[out.count - 1].to = to } else if to > from { out.append((from, to, l)) } }
        for (k, r) in runs.enumerated() {
            if k > 0 || head { go(r[0].at.x - 1, .normal) }
            for (i, p) in r.enumerated() { go(i + 1 < r.count ? ((p.at.x + r[i + 1].at.x) / 2).rounded() : p.at.x + 1, cuts.level(p.value)) }
        }
        if tail { go(bounds.width + Coat.room, .normal) }; out[out.count - 1].to = bounds.width + Coat.room; return out
    }
    /// 一段一件。高了才要紧的只有一件，颜色从上往下换
    private func dress(_ parts: [(from: CGFloat, to: CGFloat, level: Level)], _ path: CGPath, _ area: CGPath) {
        while coats.count > parts.count { coats.removeLast().removeFromSuperlayer() }
        while coats.count < parts.count { coats.append(add(Coat(bounds.size, line))) }
        if let between, let c = coats.first { c.slip(between) }
        for (c, p) in zip(coats, parts) {
            let tone = ink.fill(p.level, tint); var up: [(Double, CGColor)] = [(p.level > .normal ? cuts!.warn : high, tone)], down = [(up[0].0, tone.copy(alpha: 0.3)!), (low, tone.copy(alpha: 0)!)]
            // 刻度还到不了线的，用不着换
            if let l = cuts, !l.isLow, high > l.warn {
                let warn = ink.warnFill, hot = ink.hotFill; up = [(l.hot + 2, hot), (l.hot - 2, warn), (l.warn + 0.5, warn), (l.warn - 0.5, tone)]
                down = [(max(high, l.hot + 2), hot.copy(alpha: 0.34)!), (l.hot, hot.copy(alpha: 0.3)!), (l.hot - 5, warn.copy(alpha: 0.27)!), (l.warn + 0.5, warn.copy(alpha: 0.24)!), (l.warn - 0.5, tone.copy(alpha: 0.24)!), (low, tone.copy(alpha: 0)!)]
            }
            c.wear(from: p.from, to: p.to, path, area, line: up, wash: down, height)
        }
    }
}

/// 一段曲线的颜色：线和底下那片各是一块从上往下的渐变，照线的样子剪出来
private final class Coat: Layer {
    /// 四周多留一点，线的圆头才不会被切掉
    static let room: CGFloat = 4
    private let wash = Fade(), stroke = Fade(), area = Shape(), line = Shape(stroke: CGColor(gray: 0, alpha: 1), 1)
    init(_ size: CGSize, _ width: CGFloat) {
        super.init(); masksToBounds = true; let r = CGRect(origin: .zero, size: size).insetBy(dx: -Self.room, dy: -Self.room)
        line.lineWidth = width; line.lineCap = .round; line.lineJoin = .round; area.fillColor = line.strokeColor
        for (f, m) in [(wash, area), (stroke, line)] { f.frame = CGRect(origin: .zero, size: r.size); m.position = CGPoint(x: Self.room, y: Self.room); f.mask = m; addSublayer(f) }
    }
    override init(layer: Any) { super.init(layer: layer) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var contentsScale: CGFloat { didSet { for l in [wash, stroke, area, line] { l.contentsScale = contentsScale } } }

    /// 塞在那片颜色和线中间，位置照曲线自己的左上角算
    func slip(_ l: CALayer) { if l.superlayer !== self { l.position = CGPoint(x: Self.room, y: Self.room); insertSublayer(l, above: wash) } }
    /// 颜色写成几对 (到这个数, 是什么颜色)，从上往下；y 把数变成高低
    func wear(from: CGFloat, to: CGFloat, _ path: CGPath, _ fill: CGPath, line up: [(Double, CGColor)], wash down: [(Double, CGColor)], _ y: (Double) -> CGFloat) {
        let h = wash.bounds.height; frame = CGRect(x: from, y: -Self.room, width: to - from, height: h); line.path = path; area.path = fill
        for (f, list) in [(stroke, up), (wash, down)] {
            f.position = CGPoint(x: f.bounds.width / 2 - Self.room - from, y: h / 2)
            let a = y(list[0].0), b = max(y(list.last!.0), a + 0.01), all = list.count == 1 ? [list[0], list[0]] : list
            f.startPoint = CGPoint(x: 0.5, y: (a + Self.room) / h); f.endPoint = CGPoint(x: 0.5, y: (b + Self.room) / h)
            f.colors = all.map(\.1); f.locations = all.map { NSNumber(value: Double((y($0.0) - a) / (b - a))) }
        }
    }
}
/// 不带默认动画的渐变
nonisolated public final class Fade: CAGradientLayer { override public func action(forKey event: String) -> (any CAAction)? { nil } }

/// 一张能停上去读数的图：鼠标在哪，就在那儿画一条竖线，上面写那一刻是多少
open class Chart: Box {
    let ink: Ink
    /// 鼠标在从左数几成的地方：返回写什么、竖线画在哪（0 到 1）。返回 nil 就不写
    public var read: ((CGFloat) -> (text: [TextLine.Run], at: CGFloat)?)?
    /// 提示平时浮在图的上面。头顶紧挨着切换条的写 true，提示落在图的顶上，不去压它
    public var tipsInside = false
    private let cross = Layer(), tip = Layer(), words = TextLine()
    private var area: NSTrackingArea?, mouse: CGFloat?
    /// 读屏软件念什么。图画的是什么它看不见，至少念出最高多少
    public var spoken = "" { didSet { if spoken != oldValue { setAccessibilityElement(!spoken.isEmpty); setAccessibilityRole(.image); setAccessibilityLabel(spoken) } } }
    public init(_ w: CGFloat, _ h: CGFloat, ink: Ink) {
        self.ink = ink; super.init(CGRect(x: 0, y: 0, width: w, height: h))
        cross.backgroundColor = ink.ink; tip.backgroundColor = ink.ink; tip.cornerRadius = 6
        for l in [cross, tip] { l.opacity = 0; l.zPosition = 5; add(l) }
        words.contentsScale = scale; tip.addSublayer(words)
        live { [weak self] _ in self?.track() }
    }
    /// 提示里的字：普通的和加粗的
    public func plain(_ s: String) -> TextLine.Run { .init(s, Fonts.text(Size.note), ink.paper) }
    public func bold(_ s: String) -> TextLine.Run { .init(s, Fonts.text(Size.note, .bold), ink.paper) }

    override open func updateTrackingAreas() {
        super.updateTrackingAreas(); if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a
    }
    override open func mouseMoved(with event: NSEvent) { if !isUnderAsk { point(convert(event.locationInWindow, from: nil).x / bounds.width) } }
    override open func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override open func mouseExited(with event: NSEvent) { point(nil) }
    public func point(_ f: CGFloat?) { mouse = f.map { min(1, max(0, $0)) }; track() }
    private func track() {
        guard let mouse, let out = read?(mouse) else { cross.opacity = 0; tip.opacity = 0; return clear(.null) }
        let x = (out.at * bounds.width).rounded(); cross.frame = CGRect(x: x, y: 0, width: 1, height: bounds.height); cross.opacity = 0.5
        // 在滚动框里最高到露着的那条边，再往上就被裁掉了
        words.set(out.text); let w = ceil(words.width) + 14, edge = enclosingScrollView.map { convert($0.contentView.bounds.origin, from: $0.contentView).y } ?? -23
        tip.frame = CGRect(x: min(max((x - w / 2).rounded(), 0), bounds.width - w), y: max(tipsInside ? 0 : -23, edge.rounded(.up)), width: w, height: 20); words.put(7, 14); tip.opacity = 1; clear(tip.frame.insetBy(dx: -4, dy: 0))
    }
    /// 图上被提示盖到的字先藏起来，不然旁边露出半截
    private func clear(_ r: CGRect) { for case let t as TextLine in layer?.sublayers ?? [] { t.opacity = t.frame.intersects(r) ? 0 : 1 } }
}
