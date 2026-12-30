import AppKit

/// 界面小图标：24 格，圆头线条，跟着给的颜色走
public final class Glyph: Box {
    private let shape: Shape
    /// 换一个图标，大小、颜色不变
    public func turn(_ name: Name) { shape.path = Glyph.path(name, bounds.width) }
    /// width 是画出来的线多粗，不随大小变
    public init(_ name: Name, _ size: CGFloat = 16, _ width: CGFloat = 1.6, _ color: CGColor) {
        shape = Shape(stroke: color, width); super.init(CGRect(x: 0, y: 0, width: size, height: size))
        shape.path = Glyph.path(name, size); shape.lineCap = .round; shape.lineJoin = .round; add(shape)
    }
    public var color: CGColor? { get { shape.strokeColor } set { shape.strokeColor = newValue } }

    private static var cache: [Name: CGPath] = [:]
    static func path(_ n: Name, _ size: CGFloat) -> CGPath {
        let p = cache[n] ?? { let p = SVGPath.parse(paths[n] ?? ""); cache[n] = p; return p }()
        var t = CGAffineTransform(scaleX: size / 24, y: size / 24); return p.copy(using: &t) ?? p
    }
}

/// 网页里的路径写法转成系统的路径，只认定稿里用到的几种命令
nonisolated public enum SVGPath {
    public static func parse(_ s: String) -> CGPath {
        let p = CGMutablePath(); var cur = CGPoint.zero, start = CGPoint.zero, ctrl: CGPoint?, cmd: Character = "M"
        var i = s.startIndex
        func skip() { while i < s.endIndex, s[i] == " " || s[i] == "," { i = s.index(after: i) } }
        func more() -> Bool { skip(); return i < s.endIndex && (s[i].isNumber || s[i] == "-" || s[i] == "." || s[i] == "+") }
        func num() -> CGFloat {
            skip(); let a = i; var dot = false
            if i < s.endIndex, s[i] == "-" || s[i] == "+" { i = s.index(after: i) }
            while i < s.endIndex, s[i].isNumber || (s[i] == "." && !dot) { if s[i] == "." { dot = true }; i = s.index(after: i) }
            return CGFloat(Double(s[a..<i]) ?? 0)
        }
        func flag() -> Bool { skip(); defer { i = s.index(after: i) }; return s[i] == "1" }
        while true {
            skip(); guard i < s.endIndex else { break }
            if s[i].isLetter { cmd = s[i]; i = s.index(after: i); if cmd == "z" || cmd == "Z" { p.closeSubpath(); cur = start; ctrl = nil; continue } } else if !more() { break }
            let rel = cmd.isLowercase, o = rel ? cur : .zero
            func pt() -> CGPoint { let x = num(), y = num(); return CGPoint(x: x + o.x, y: y + o.y) }
            switch cmd.uppercased() {
            case "M": cur = pt(); start = cur; p.move(to: cur); cmd = rel ? "l" : "L"; ctrl = nil
            case "L": cur = pt(); p.addLine(to: cur); ctrl = nil
            case "H": cur.x = num() + o.x; p.addLine(to: cur); ctrl = nil
            case "V": cur.y = num() + o.y; p.addLine(to: cur); ctrl = nil
            case "C": let a = pt(), b = pt(); cur = pt(); p.addCurve(to: cur, control1: a, control2: b); ctrl = b
            case "S": let a = ctrl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur, b = pt(); cur = pt(); p.addCurve(to: cur, control1: a, control2: b); ctrl = b
            case "A": let r = num(); _ = num(); _ = num(); let big = flag(), sweep = flag(); let to = pt(); arc(p, cur, to, r, big, sweep); cur = to; ctrl = nil
            default: return p
            }
        }
        return p
    }
    /// 圆弧：两头的点、半径、走大的一边还是小的一边、顺不顺时针（y 朝下时）
    private static func arc(_ p: CGMutablePath, _ a: CGPoint, _ b: CGPoint, _ r0: CGFloat, _ big: Bool, _ sweep: Bool) {
        let dx = (b.x - a.x) / 2, dy = (b.y - a.y) / 2, half = hypot(dx, dy); guard half > 0 else { return }
        let r = max(r0, half), h = sqrt(max(0, r * r - half * half)) * (big == sweep ? -1 : 1)
        let c = CGPoint(x: (a.x + b.x) / 2 - dy / half * h, y: (a.y + b.y) / 2 + dx / half * h)
        p.addArc(center: c, radius: r, startAngle: atan2(a.y - c.y, a.x - c.x), endAngle: atan2(b.y - c.y, b.x - c.x), clockwise: !sweep)
    }
}
