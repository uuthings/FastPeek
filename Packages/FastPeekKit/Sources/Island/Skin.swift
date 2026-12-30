import CoreGraphics
import Core

typealias Edge = Settings.Edge

extension Edge {
    /// 左右两侧：沿着边是上下走
    var isSide: Bool { self == .left || self == .right }
}

/// 岛和球的外形：从屏幕边上长出来的一张皮。贴边那头往两边张开一道弧，叫底盘；伸出来的那头是两个圆角。
/// 算法照网页定稿。坐标从这块屏幕的左上角算起，y 朝下。
struct Skin: Equatable {
    var x = 0.0, y = 0.0, w: Double, h: Double
    /// 伸出来那头的两个角有多圆
    var r: Double
    /// 底盘往两边各张开多少。负数是离开了边、没有底盘，四个角都圆
    var k: Double

    var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
    /// 连底盘在内占多大
    func whole(_ e: Edge) -> CGRect { let d = max(0, k); return e.isSide ? rect.insetBy(dx: 0, dy: -d) : rect.insetBy(dx: -d, dy: 0) }

    /// 离自己那条边多远
    func gap(_ e: Edge, in s: CGSize) -> Double {
        switch e { case .left: x; case .right: s.width - x - w; case .top: y; case .bottom: s.height - y - h }
    }
    /// 底盘这时候张开多少：离边 18 点以外四个角都圆，越近张得越开，碰到边才全张开
    func base(gap: Double) -> Double { gap > 0.5 ? k - (k + r) * min(gap / 18, 1) : k }

    // MARK: 走弹簧用的六个数

    /// 沿着边的中点、离边多远、宽、高、圆角、底盘。离边多远单独是一个数，才好让它不回弹
    func numbers(_ e: Edge, in s: CGSize) -> SIMD8<Double> { [e.isSide ? y + h / 2 : x + w / 2, gap(e, in: s), w, h, r, k, 0, 0] }
    init(_ n: SIMD8<Double>, _ e: Edge, in s: CGSize) {
        w = n[2]; h = n[3]; r = n[4]; k = n[5]
        x = switch e { case .left: n[1]; case .right: s.width - n[1] - w; default: n[0] - w / 2 }
        y = switch e { case .top: n[1]; case .bottom: s.height - n[1] - h; default: n[0] - h / 2 }
    }
    /// 收着时圆角、底盘照比例缩小，也只取双数
    static func twos(_ n: Double) -> Double { 2 * (n / 2).rounded() }
    init(x: Double = 0, y: Double = 0, w: Double, h: Double, r: Double, k: Double) { self.x = x; self.y = y; self.w = w; self.h = h; self.r = r; self.k = k }

    // MARK: 画

    /// 弧的松紧：0.45 是正圆，小一点两头收得更顺
    private static let ease = 0.4
    /// 都先按贴着上边画：u 沿着边走，v 是离开边多远。再转到别的边
    private func turn(_ e: Edge) -> CGAffineTransform {
        switch e {
        case .top: .identity
        case .bottom: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
        case .left: CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        case .right: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: w, ty: 0)
        }
    }
    /// 沿着边多长、伸出来多少
    private func span(_ e: Edge) -> (Double, Double) { e.isSide ? (h, w) : (w, h) }

    /// 外形的路径，从自己的左上角算起。base 是底盘这时候张开多少
    func outline(_ e: Edge, base k: Double) -> CGPath {
        let (l, o) = span(e), r = max(0, min(self.r, o / 2, l / 2)), a = min(abs(k), o - r), q = Skin.ease, p = CGMutablePath(), t = turn(e)
        func at(_ u: Double, _ v: Double) -> CGPoint { CGPoint(x: u, y: v) }
        p.move(to: at(-k, 0), transform: t)
        p.addCurve(to: at(0, a), control1: at(-k * q, 0), control2: at(0, a * q), transform: t)
        p.addLine(to: at(0, o - r), transform: t)
        p.addCurve(to: at(r, o), control1: at(0, o - r * q), control2: at(r * q, o), transform: t)
        p.addLine(to: at(l - r, o), transform: t)
        p.addCurve(to: at(l, o - r), control1: at(l - r * q, o), control2: at(l, o - r * q), transform: t)
        p.addLine(to: at(l, a), transform: t)
        p.addCurve(to: at(l + k, 0), control1: at(l, a * q), control2: at(l + k * q, 0), transform: t)
        p.closeSubpath()
        return p
    }

    /// 照着外形往里收 d 的一道弧，只绕着伸出来的那头，球用它画温度：伸出来时带上两个圆角，缩进去就剩一道直线。
    /// 贴两侧时从下往上走，贴上下时从左往右
    func rim(_ e: Edge, inset d: Double) -> CGPath {
        let (l, o) = span(e), c = max(2, min(r, o / 2, l / 2) - d), t = o - d, q = Skin.ease
        // 往回伸多长。圆角再小也不短于 25
        let leg = max(c + 8, 25), deep = min(max((o - 12) * 0.75, 0), leg)
        var near = [CGPoint(x: d, y: t - leg)]
        for i in 0...16 { let s = Double(i) / 16, m = 1 - s; near.append(CGPoint(x: d + c * s * s * (3 * m * q + s), y: t - c * m * m * (m + 3 * s * q))) }
        near.removeAll { $0.y < t - deep - 0.01 }
        let far = near.map { CGPoint(x: l - $0.x, y: $0.y) }, p = CGMutablePath()
        p.addLines(between: e.isSide ? far + near.reversed() : near + far.reversed(), transform: turn(e))
        return p
    }
}

/// 弹簧。按时间直接算出走到哪，不一帧帧攒：掉几帧也不走样，两块屏刷新快慢不一样也是同一个手感。
/// 中途换目标时带着当时的速度走，不会顿一下
struct Spring {
    /// 刚度 420、阻尼 34，样机上试出来的
    private static let slow = 34.0 / 2, swing = (420 - slow * slow).squareRoot()
    let goal: SIMD8<Double>
    private let from: SIMD8<Double>, push: SIMD8<Double>

    init(from x: SIMD8<Double>, speed v: SIMD8<Double> = .zero, to goal: SIMD8<Double>) {
        self.goal = goal; from = x - goal; push = (v + Spring.slow * from) / Spring.swing
    }
    /// 过了 t 秒，走到哪了，多快
    func at(_ t: Double) -> (SIMD8<Double>, speed: SIMD8<Double>) {
        let c = cos(Spring.swing * t), s = sin(Spring.swing * t), left = exp(-Spring.slow * t), x = from * c + push * s
        return (goal + left * x, left * (Spring.swing * (push * c - from * s) - Spring.slow * x))
    }
    /// 停稳了没有：看不出还在动就算停，不然会一直占着 CPU
    static func still(_ x: SIMD8<Double>, _ v: SIMD8<Double>, _ goal: SIMD8<Double>) -> Bool {
        (0..<6).allSatisfy { abs(x[$0] - goal[$0]) < 0.1 && abs(v[$0]) < 4 }
    }
}

extension CGPath {
    /// 一道折线有多长
    var length: Double {
        var sum = 0.0, last: CGPoint?
        applyWithBlock { let e = $0.pointee; guard e.type == .moveToPoint || e.type == .addLineToPoint else { return }; let p = e.points[0]; if let last, e.type == .addLineToPoint { sum += hypot(p.x - last.x, p.y - last.y) }; last = p }
        return sum
    }
}
