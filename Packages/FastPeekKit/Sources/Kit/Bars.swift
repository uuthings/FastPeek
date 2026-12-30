import AppKit
import Core

/// 一秒一根的柱：隔得一样宽，从底画起，身子淡、顶上一道实的，满高的一排也不会糊成一大块深色，高低看顶就行。
/// 没有记录的（nil）贴着底边薄薄一道，不留空。low 是叠在下面的另一份（CPU 的系统占用），深一档；level 给每根定要紧程度；on 是选中的那根，身子加深。
public final class Columns: Box {
    private let ink: Ink, h: CGFloat, bw: CGFloat, gap: CGFloat, cap: CGFloat
    private var shapes: [Int: Shape] = [:]
    public var tint: CGColor
    public init(count: Int, height: CGFloat, bar: CGFloat = 4, gap: CGFloat = 2, cap: CGFloat = 2, ink: Ink, tint: CGColor? = nil) {
        self.ink = ink; h = height; bw = bar; self.gap = gap; self.cap = cap; self.tint = tint ?? ink.accent
        super.init(CGRect(x: 0, y: 0, width: CGFloat(count) * (bar + gap) - gap, height: height))
    }
    public func set(_ v: [Double?], min lo: Double = 0, max hi: Double, low: [Double]? = nil, level: ((Double) -> Level)? = nil, on: Int = -1) {
        var by: [Int: CGMutablePath] = [:]
        func px(_ n: Double) -> CGFloat { CGFloat((((Swift.min(Swift.max(n, lo), hi) - lo) / Swift.max(hi - lo, 1e-9)) * Double(h)).rounded()) }
        // 三种部位乘三种颜色：顶、身子、下面叠的那份；选中的身子另算一种
        func put(_ part: Int, _ l: Level, _ x: CGFloat, _ y: CGFloat, _ hh: CGFloat) { guard hh > 0 else { return }; let k = part * 3 + l.rawValue, p = by[k] ?? CGMutablePath(); p.addRect(CGRect(x: x, y: y, width: bw, height: hh)); by[k] = p }
        for (i, n) in v.enumerated() {
            let x = CGFloat(i) * (bw + gap); guard let n else { put(1, .normal, x, h - 2, 2); continue }
            let t = Swift.max(n > lo ? cap : 0, px(n)), b = low.map { Swift.min(px($0[i]), t - cap) } ?? 0, l = level?(n) ?? .normal
            put(0, l, x, h - t, Swift.min(cap, t)); put(i == on ? 3 : 1, l, x, h - t + cap, t - cap - b); put(2, l, x, h - b, b)
        }
        for (k, s) in shapes where by[k] == nil { s.path = nil }
        for (k, p) in by {
            let s = shapes[k] ?? { let s = Shape(); s.opacity = Float([1, ink.body, 0.5, ink.bodyOn][k / 3]); add(s); shapes[k] = s; return s }()
            s.fillColor = ink.fill(Level(rawValue: k % 3) ?? .normal, tint); s.path = p
        }
    }
}

/// 历史里的柱：一根挨一根，隔得一样宽，从底画到最高。底是平的，立在底线上，顶上带一点圆角；整根一个蓝。
/// 整排共用一片颜色，线以上是橙、是红，所以过线的只有顶上那一截变；低了才要紧的（.juice，电量）到了线整根换。
/// 没有记录的（nil）贴着底边薄薄一层。样子照部件样板第 18 项
public final class Posts: Box {
    private let ink: Ink, cuts: Lines?, back = Layer(), face = Fade(), shape = Shape(), blank: Shape, low: [Shape]; private var count = 1, high = 1.0
    /// 鼠标停在第几格：那一格后面垫一条淡灰
    public var on: Int? { didSet { back.isHidden = on == nil; if let on { back.frame = CGRect(x: CGFloat(on) * slot, y: 0, width: slot, height: bounds.height) } } }
    public init(width: CGFloat, height: CGFloat, cuts: Lines? = nil, ink: Ink) {
        self.ink = ink; self.cuts = cuts; blank = Shape(fill: ink.deep); low = [Shape(fill: ink.warnFill), Shape(fill: ink.hotFill)]
        super.init(CGRect(x: 0, y: 0, width: width, height: height)); back.backgroundColor = ink.isDark ? Ink.hex(0xFFFFFF, 0.1) : Ink.hex(0x111827, 0.085); back.isHidden = true; add(back)
        face.frame = bounds; face.mask = shape; add(face); add(blank); low.forEach { add($0) }
    }
    /// 一格多宽；第几根的正中间在哪；这个数画多高。要在柱顶上放点、旁边写刻度的照它摆，set 过才准
    public var slot: CGFloat { bounds.width / CGFloat(count) }
    public func x(_ i: Int) -> CGFloat { (CGFloat(i) + 0.5) * slot }
    public func y(_ v: Double) -> CGFloat { bounds.height * (1 - CGFloat(share(v))) }
    private func share(_ v: Double) -> Double { min(Swift.max(v / high, 0), 1) }
    /// 顶上圆角 2，底平。窄的柱放不下两个 2，就圆到一半宽
    private static func post(_ p: CGMutablePath, _ x: CGFloat, _ w: CGFloat, top: CGFloat, foot: CGFloat) {
        let r = min(2, w / 2, foot - top), end = x + w
        p.move(to: CGPoint(x: x, y: foot)); p.addArc(tangent1End: CGPoint(x: x, y: top), tangent2End: CGPoint(x: x + r, y: top), radius: r)
        p.addArc(tangent1End: CGPoint(x: end, y: top), tangent2End: CGPoint(x: end, y: top + r), radius: r); p.addLine(to: CGPoint(x: end, y: foot)); p.closeSubpath()
    }
    /// gap 是一格里空几成，wide 是一根最宽多少
    public func set(_ v: [Double?], max hi: Double, gap: CGFloat = 0.42, wide: CGFloat = 10) {
        count = Swift.max(1, v.count); high = Swift.max(hi, 1e-9); let hi = high, h = bounds.height, w = min(Swift.max(slot * (1 - gap), 2), wide)
        let all = CGMutablePath(), none = CGMutablePath(), bad = [CGMutablePath(), CGMutablePath()]
        for (i, n) in v.enumerated() {
            let l = cuts.flatMap { c in n.flatMap { c.isLow ? c.level($0) : nil } } ?? .normal
            Self.post(n == nil ? none : l == .normal ? all : bad[l.rawValue - 1], x(i) - w / 2, w, top: min(h - 2, y(n ?? 0)), foot: h)
        }
        shape.path = all; blank.path = none; for (s, p) in zip(low, bad) { s.path = p }
        var tones: [(Double, CGColor)] = [(0, ink.accent), (1, ink.accent)]
        if let c = cuts, !c.isLow { tones[1].0 = (c.warn - 0.5) / hi; tones += [((c.warn + 0.5) / hi, ink.warnFill), ((c.hot - 3) / hi, ink.warnFill), ((c.hot + 2) / hi, ink.hotFill)] }
        let top = Swift.max(tones.last!.0, 1); face.startPoint = CGPoint(x: 0.5, y: 1); face.endPoint = CGPoint(x: 0.5, y: 1 - top); face.colors = tones.map(\.1); face.locations = tones.map { NSNumber(value: $0.0 / top) }
    }
}

/// 有进有出的小图：上面上传（写），下面下载（读），两边同一把尺子，谁多谁少一眼看出来。up 是上面占几成高，faint 是上面多淡
public final class Mirror: Box {
    private let top: Shape, bottom: Shape, h1: CGFloat, h2: CGFloat, w: CGFloat
    public var tint: CGColor { didSet { Motion.set(top, "fillColor", to: tint, 0.2); Motion.set(bottom, "fillColor", to: tint, 0.2) } }
    public init(_ a: Metric, _ b: Metric, width: CGFloat, height: CGFloat, up: CGFloat = 1.0 / 3, faint: CGFloat = 0.5, ink: Ink, tint: CGColor? = nil) {
        w = width; h1 = ((height - 2) * up).rounded(); h2 = height - 2 - h1; self.tint = tint ?? ink.arc
        top = Shape(fill: self.tint); bottom = Shape(fill: self.tint); top.opacity = Float(faint)
        super.init(CGRect(x: 0, y: 0, width: width, height: height)); add(top); add(bottom)
        live { [weak self] f in self?.set(Array(f.trail[a].dropFirst()), Array(f.trail[b].dropFirst())) }
    }
    private func set(_ a: [Double], _ b: [Double]) {
        let k = max(max(a.max() ?? 0, 0) / Double(h1), max(b.max() ?? 0, 0) / Double(h2), 1e-6)
        top.path = bars(a, k * Double(h1), h1, y: 0, down: false); bottom.path = bars(b, k * Double(h2), h2, y: h1 + 2, down: true)
    }
    /// 宽 2 隔 1。放不下 60 根时，每根取那一小段里最高的，不漏掉冲高
    private func bars(_ v: [Double], _ hi: Double, _ h: CGFloat, y: CGFloat, down: Bool) -> CGPath {
        let n = Int((w + 1) / 3), p = CGMutablePath(); guard n > 0, !v.isEmpty else { return p }
        for i in 0..<n {
            let a = i * v.count / n, m = v[a..<max(a + 1, (i + 1) * v.count / n)].max() ?? 0; guard m > 0 else { continue }
            let hh = max(1, CGFloat((min(m, hi) / hi * Double(h)).rounded())); p.addRect(CGRect(x: CGFloat(i) * 3, y: down ? y : y + h - hh, width: 2, height: hh))
        }
        return p
    }
}

/// 有满格的横条：有底槽
public final class Meter: Box {
    private let slide = Layer(), bar = Layer(), ink: Ink, gap: CGFloat
    public var tint: CGColor
    /// gap 是填充和槽之间空多少。空的地方是透的，垫在什么底上都一样；岛上的不空，写 0
    public init(width: CGFloat, height: CGFloat = 6, radius: CGFloat = 3, gap: CGFloat = 2, ink: Ink, tint: CGColor? = nil) {
        self.ink = ink; self.gap = gap; self.tint = tint ?? ink.accent; super.init(CGRect(x: 0, y: 0, width: width, height: height))
        let track = Layer(), r = min(radius, height / 2); track.frame = bounds; track.cornerRadius = r; track.masksToBounds = true; add(track)
        bar.frame = bounds; bar.cornerRadius = r; slide.anchorPoint = .zero; track.addSublayer(slide)
        if gap == 0 { track.backgroundColor = ink.track } else {
            // 槽接在填充后面，跟着它一起平移。左头顺着填充的圆头凹进去，缝处处一样宽
            let rest = Shape(fill: ink.track), p = CGMutablePath(), turn = asin(r / (r + gap)), far = width * 2 + gap
            p.move(to: CGPoint(x: far, y: 0)); p.addArc(center: CGPoint(x: width - r, y: r), radius: r + gap, startAngle: -turn, endAngle: 0, clockwise: false)
            p.addArc(center: CGPoint(x: width - r, y: height - r), radius: r + gap, startAngle: 0, endAngle: turn, clockwise: false); p.addLine(to: CGPoint(x: far, y: height)); p.closeSubpath(); rest.path = p; slide.addSublayer(rest)
        }
        slide.addSublayer(bar); set(0)
    }
    /// 一点没有的，连缝也不留，整条都是槽
    public func set(_ f: Double, _ l: Level = .normal) {
        bar.backgroundColor = ink.fill(l, tint); let f = CGFloat(min(1, max(0, f))); Motion.set(slide, "position.x", to: f == 0 ? -bounds.width - gap : (f - 1) * bounds.width)
    }
}

/// 竖着的进度条：每个核一根，岛上几样各一根
public final class Pillar: Box {
    private let bar = Layer(), ink: Ink
    public var tint: CGColor
    public init(width: CGFloat, height: CGFloat, radius: CGFloat, ink: Ink, tint: CGColor? = nil) {
        self.ink = ink; self.tint = tint ?? ink.accent; super.init(CGRect(x: 0, y: 0, width: width, height: height))
        let track = Layer(); track.frame = bounds; track.backgroundColor = ink.track; track.cornerRadius = radius; track.masksToBounds = true; add(track)
        bar.anchorPoint = CGPoint(x: 0, y: 1); bar.position = CGPoint(x: 0, y: height); bar.bounds = CGRect(x: 0, y: 0, width: width, height: 0); track.addSublayer(bar)
    }
    public func set(_ f: Double, _ l: Level = .normal) { bar.backgroundColor = ink.fill(l, tint); Motion.set(bar, "bounds.size.height", to: bounds.height * CGFloat(min(1, max(0, f)))) }
}

/// 分段横条：一条就是全部，几段接着排，中间隔 2
public final class Parts: Box {
    /// 深浅：从深到浅四档，warn 是有事的那段，rest 是空着的
    public enum Shade: Int { case s1, s2, s3, s4, warn, rest }
    /// 一段：叫什么、多少、多深。惹事的那一段带上 level，变橙变红
    public struct Part {
        public var name: String, value: Double, shade: Shade, level: Level
        public init(_ name: String, _ value: Double, _ shade: Shade, _ level: Level = .normal) { self.name = name; self.value = value; self.shade = shade; self.level = level }
        public func color(_ ink: Ink, _ tint: CGColor? = nil) -> CGColor { ink.fill(level, ink.shade(shade, tint)) }
    }
    private let ink: Ink, holder = Layer(); private var bars: [Layer] = [], shown: [Part] = []
    public var tint: CGColor { didSet { for (b, p) in zip(bars, shown) { Motion.set(b, "backgroundColor", to: p.color(ink, tint), 0.2) } } }
    public init(width: CGFloat, height: CGFloat, radius: CGFloat = 4, ink: Ink, tint: CGColor? = nil, _ parts: @escaping (Feed) -> [Part]) {
        self.ink = ink; self.tint = tint ?? ink.accent; super.init(CGRect(x: 0, y: 0, width: width, height: height))
        holder.frame = bounds; holder.cornerRadius = radius; holder.masksToBounds = true; add(holder)
        live { [weak self] f in self?.set(parts(f)) }
    }
    private func set(_ p: [Part]) {
        let first = bars.count != p.count
        if first { bars.forEach { $0.removeFromSuperlayer() }; bars = p.map { _ in let b = Layer(); b.anchorPoint = .zero; holder.addSublayer(b); return b } }
        shown = p; let all = max(p.reduce(0) { $0 + $1.value }, 1e-9), room = bounds.width - 2 * CGFloat(p.count - 1); var x: CGFloat = 0
        for (b, q) in zip(bars, p) {
            let w = max(2, room * CGFloat(q.value / all)); b.backgroundColor = q.color(ink, tint)
            Motion.set(b, "position", to: CGPoint(x: x, y: 0), first ? 0 : 0.45); Motion.set(b, "bounds", to: CGRect(x: 0, y: 0, width: w, height: bounds.height), first ? 0 : 0.45); x += w + 2
        }
    }
    /// 内存由哪几块组成。压力紧了，变色的是“压缩”那一段
    public static func memory(_ f: Feed) -> [Part] {
        let m = f.now.memory, used = m.used ?? 0, wired = m.wired ?? 0, squeezed = m.compressed ?? 0, rest = max(0, m.total - used), cache = min(m.cache ?? 0, rest)
        return [Part(L("应用"), max(0, used - wired - squeezed), .s1), Part(L("系统"), wired, .s2), Part(L("压缩"), squeezed, .s3, f.now.level(.memory)), Part(L("缓存"), cache, .s4), Part(L("空闲", of: "内存"), rest - cache, .rest)]
    }
    /// 磁盘的。快满了，变色的是“已用”那一段
    public static func disk(_ f: Feed) -> [Part] {
        guard let d = f.now.disk.main else { return [] }
        return [Part(L("已用"), d.total - d.free, .s1, f.now.level(.disk)), Part(L("可清除"), d.purgeable, .s3), Part(L("空闲", of: "内存"), d.free - d.purgeable, .rest)]
    }
}
