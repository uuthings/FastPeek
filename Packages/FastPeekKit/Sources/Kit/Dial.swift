import AppKit
import Core

/// 圆头的一段弧从几成画到几成。圆头往里收，算在长度里，看着还是 share 那么长；再少也有一个圆点，是 0 就什么也不画。cap：半条线宽占整道弧的几成。
/// 一直挂在屏幕上的三样用它：菜单栏图标、收起的岛、吸附球。点开以后的表盘有刻度和指针，用平头
public func roundSpan(_ share: Double, cap: Double) -> (from: Double, to: Double) { (cap, share > 0 ? max(cap + 0.001, share - cap) : cap) }

/// 圈和表盘：轨道和走过的一样宽，走过的盖在上面，平头。温度是缺口朝下的表盘，从 20° 到 110°，轨道从 80°、95° 起各深一档。
/// 过了线只有走过的变色，轨道一直是灰的：一样宽，再跟着变色就分不清走到哪了。
/// ticks 画刻度，这时末端有一根细针伸进刻度里。中间的字由用它的地方自己加。说的不是这一样的主读数（GPU 温度、鼠标的电量）时，走到哪由 read 说。
public final class Dial: Box {
    public let size: CGFloat
    private let ink: Ink, open: Bool, start: CGFloat, sweep: CGFloat
    private let arc: Shape, needle: Shape?
    private var level = Level.normal, fraction: Double?
    /// 选中时用强调色；过线时还是橙和红
    public var tint: CGColor { didSet { recolor(0.2) } }

    public init(_ topic: Topic, size: CGFloat, stroke: CGFloat, ticks: Bool = false, ink: Ink, read: ((Snapshot) -> (share: Double?, level: Level))? = nil) {
        self.size = size; self.ink = ink; open = topic == .temperature; tint = ink.arc
        let c = size / 2, a0: CGFloat = open ? -120 : 0, all: CGFloat = open ? 240 : 360, lo = Snapshot.dial.lowerBound, span = Snapshot.dial.upperBound - lo
        start = a0; sweep = all
        func deg(_ v: Double) -> CGFloat { a0 + CGFloat((v - lo) / span) * all }
        func band(_ a: CGFloat, _ b: CGFloat, _ color: CGColor) -> Shape { let s = Shape(stroke: color, stroke); s.path = Dial.arc(c, c - stroke / 2, a, b); return s }
        arc = band(a0, a0 + all, ink.arc); arc.strokeEnd = 0
        if ticks { let n = Shape(stroke: ink.arc, 1.5), p = CGMutablePath(); p.move(to: .zero); p.addLine(to: CGPoint(x: 0, y: stroke + 15)); n.path = p.copy(using: [CGAffineTransform(translationX: 0, y: -c)]); n.position = CGPoint(x: c, y: c); needle = n } else { needle = nil }
        super.init(CGRect(x: 0, y: 0, width: size, height: size))
        add(band(a0, a0 + all, ink.track)); if open { add(band(deg(Lines.heat.warn), deg(Lines.heat.hot), ink.line)); add(band(deg(Lines.heat.hot), a0 + all, ink.tick)) }
        if ticks {
            let n = open ? Int(span) : 100, r1 = c - stroke - 4
            func marks(_ color: CGColor, _ w: CGFloat, _ length: (Int) -> CGFloat?) { let p = CGMutablePath(); for i in 0..<(n + (open ? 1 : 0)) { if let l = length(i) { let a = a0 + CGFloat(i) / CGFloat(n) * all; p.move(to: Dial.point(c, r1 - l, a)); p.addLine(to: Dial.point(c, r1, a)) } }; let s = Shape(stroke: color, w); s.path = p; add(s) }
            marks(ink.tick, 0.75) { $0 % 10 == 0 ? nil : $0 % 5 == 0 ? 5 : 3 }; marks(ink.tick2, 1) { $0 % 10 == 0 ? 7 : nil }
        }
        add(arc); if let needle { add(needle); needle.isHidden = true }
        live { [weak self] f in let v = read?(f.now) ?? (share: f.now.fraction(topic), level: f.now.level(topic)); self?.set(v.share, v.level) }
    }

    /// 读不到时只剩轨道
    public func set(_ f: Double?, _ l: Level) {
        if f != fraction {
            let v = CGFloat(f ?? 0); needle?.isHidden = f == nil
            Motion.set(arc, "strokeEnd", to: v, fraction == nil ? 0 : 0.45)
            if let needle { Motion.set(needle, "transform.rotation.z", to: (start + v * sweep) * .pi / 180, fraction == nil ? 0 : 0.45) }
            fraction = f
        }
        if l != level { level = l; recolor(0.2) }
    }
    private func recolor(_ s: Double) {
        let c = ink.fill(level, tint); Motion.set(arc, "strokeColor", to: c, s); if let needle { Motion.set(needle, "strokeColor", to: c, s) }
    }
    /// 角度从正上方算起，顺时针
    static func point(_ c: CGFloat, _ r: CGFloat, _ deg: CGFloat) -> CGPoint { let a = (deg - 90) * .pi / 180; return CGPoint(x: c + r * cos(a), y: c + r * sin(a)) }
    static func arc(_ c: CGFloat, _ r: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGPath { let p = CGMutablePath(); p.addArc(center: CGPoint(x: c, y: c), radius: r, startAngle: (a - 90) * .pi / 180, endAngle: (b - 90) * .pi / 180, clockwise: false); return p }
}
