import CoreGraphics

/// 底图的一档线，拆成一笔一笔。图上的字要挖掉哪几块，只动碰得着的那几笔，别的原样留着。
///
/// 系统的 lineSubtracting 有两处会丢线（macOS 27.0 上试出来的）。“开口、又不止一段”的路径会丢掉最后一段，单段的和闭合的没事，所以这种要先拆开再挖。
/// 比要挖的每一块都高的横线会整根不见，所以在图外面很高的地方垫一小块，让哪根线都不是最高的。
nonisolated struct Strokes {
    private var strokes: [(path: CGPath, box: CGRect, parts: CGPath)] = []

    init(_ path: CGPath) {
        var whole = CGMutablePath(), parts = CGMutablePath(), at = CGPoint.zero, count = 0, closed = false, all: [(CGPath, CGRect, CGPath)] = []
        func finish() {
            if count > 0 { all.append((whole, whole.boundingBoxOfPath, closed || count == 1 ? whole : parts)) }
            whole = CGMutablePath(); parts = CGMutablePath(); count = 0; closed = false
        }
        path.applyWithBlock { e in
            let p = e.pointee.points
            func grow(_ to: CGPoint, _ add: (CGMutablePath) -> Void) { parts.move(to: at); add(parts); add(whole); at = to; count += 1 }
            switch e.pointee.type {
            case .moveToPoint: finish(); at = p[0]; whole.move(to: at)
            case .addLineToPoint: let a = p[0]; grow(a) { $0.addLine(to: a) }
            case .addQuadCurveToPoint: let a = p[0], b = p[1]; grow(b) { $0.addQuadCurve(to: b, control: a) }
            case .addCurveToPoint: let a = p[0], b = p[1], c = p[2]; grow(c) { $0.addCurve(to: c, control1: a, control2: b) }
            case .closeSubpath: whole.closeSubpath(); closed = true
            @unknown default: break
            }
        }
        finish(); strokes = all
    }

    /// 挖掉这几块以后剩下的线
    func cut(_ holes: [CGRect]) -> CGPath {
        let out = CGMutablePath(), hit = CGMutablePath(), mask = CGMutablePath(); mask.addRects(holes); mask.addRect(CGRect(0, -100, 1, 1))
        for s in strokes { if holes.contains(where: { $0.insetBy(dx: -1, dy: -1).intersects(s.box) }) { hit.addPath(s.parts) } else { out.addPath(s.path) } }
        if !hit.isEmpty { out.addPath(hit.lineSubtracting(mask)) }
        return out
    }
}
