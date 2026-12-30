import CoreGraphics
import Foundation

/// 一个圆角框：中心、半宽、半高、斜多少度。用来说字占了哪块地方，线擦着圆角过去不用断；也用来说机身的外形
nonisolated struct Hole: Equatable {
    var centre: CGPoint, half: CGSize, turn: CGVector, radius: CGFloat
    init(_ centre: CGPoint, _ halfWidth: CGFloat, _ halfHeight: CGFloat, degrees: Double = 0, radius: CGFloat = 3) {
        self.centre = centre; half = CGSize(width: halfWidth, height: halfHeight); turn = CGVector(dx: cos(degrees * .pi / 180), dy: sin(degrees * .pi / 180)); self.radius = min(radius, halfHeight)
    }
    init(_ b: CGRect, radius: CGFloat = 3) { self.init(CGPoint(x: b.midX, y: b.midY), b.width / 2, b.height / 2, radius: radius) }

    func covers(_ p: CGPoint) -> Bool {
        let dx = p.x - centre.x, dy = p.y - centre.y, x = abs(dx * turn.dx + dy * turn.dy) - half.width, y = abs(dy * turn.dx - dx * turn.dy) - half.height
        return x < 0 && y < 0 && (x < -radius || y < -radius || hypot(x + radius, y + radius) < radius)
    }
    /// 框边上和中间的几个点，用来看它压没压着别的字
    var samples: [CGPoint] {
        stride(from: -1, through: 1, by: 0.25).flatMap { u in [-1, 0, 1].map { v in CGPoint(x: centre.x + u * half.width * turn.dx - v * half.height * turn.dy, y: centre.y + u * half.width * turn.dy + v * half.height * turn.dx) } }
    }
    /// 四边各大一点
    func grown(_ d: CGFloat) -> Hole { var h = self; h.half.width += d; h.half.height += d; return h }
}

/// 一张图上的等温线，已经绕开字、换成像素：每 5° 一圈，每 20° 加粗一圈，上面写着几个度数
nonisolated struct Rings {
    /// 圈上的一个度数：写在哪、斜多少
    struct Mark { var degrees: Int, at: CGPoint, angle: Double }
    private(set) var paths: [(degrees: Int, path: CGPath)] = [], marks: [Mark] = []
    /// 从挑好的方向起，往两边一点点偏开
    private static let turns: [Double] = [0] + stride(from: 6.0, through: 180, by: 6).flatMap { [$0, -$0] }

    /// scale 是每个单位几个像素；holes 是图上的字，线到跟前断开；corners 是折角会落的地方，线照画，只是度数不写在上面；width 量一个度数有多宽；outline 是机身的外形，圈不出去
    init(_ heat: Heat, scale: CGFloat, holes: [Hole], corners: [Hole] = [], outline: Hole, centre: CGPoint, few: [Double], many: [Double], width: (Int) -> CGFloat) {
        guard let low = heat.field.min(), let high = heat.field.max(), low < high else { return }
        var all: [(degrees: Int, lines: [Heat.Line])] = []
        for d in stride(from: Int((low / 5).rounded(.up)) * 5, through: Int(high), by: 5) {
            // 先去掉不画的，再写度数，不然会剩下没有线的度数
            let lines = heat.contour(Double(d)).map { Heat.Line(closed: $0.closed, points: $0.points.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }) }.filter { !$0.isBuried(outside: outline, holes) }
            if !lines.isEmpty { all.append((d, lines)) }
        }
        // 圈不多时每圈都写度数；多了只写整十或加粗的，最多四个
        let step = [5, 10].first { s in all.count { $0.degrees % s == 0 } <= 4 } ?? 20, angles = step == 5 ? few : many
        var holes = holes
        for (i, ring) in all.filter({ $0.degrees % step == 0 }).enumerated() where !angles.isEmpty {
            // 离别的字、折角至少 3 个像素，离机身的边再远一点
            let half = width(ring.degrees) / 2 + 3, taken = (holes + corners).map { $0.grown(3) }, room = CGRect(origin: CGPoint(x: outline.centre.x - outline.half.width, y: outline.centre.y - outline.half.height), size: CGSize(width: outline.half.width * 2, height: outline.half.height * 2)).insetBy(dx: 20, dy: 14)
            func free(_ p: CGPoint) -> Bool { outline.covers(p) && !holes.contains { $0.covers(p) } }
            // 先试定稿挑的方向，被字挡住、那里拐弯太急就往两边找。两头都还有一截线的最好，只有一头的留着备用，两头都没有就不写
            var best: (spot: Hole, angle: Double)?
            for turn in Self.turns {
                guard let (at, angle) = Self.crossing(ring.lines, from: centre, degrees: angles[i % angles.count] + turn) else { continue }
                let spot = Hole(at, half, 5, degrees: angle)
                if !room.contains(at) || spot.samples.contains(where: { p in taken.contains { $0.covers(p) } }) || marks.contains(where: { hypot($0.at.x - at.x, $0.at.y - at.y) < 26 }) { continue }
                let ends = [-1.0, 1].count { side in [6.0, 14].allSatisfy { free(CGPoint(x: at.x + side * (half + $0) * spot.turn.dx, y: at.y + side * (half + $0) * spot.turn.dy)) } }
                if ends == 2 || ends == 1 && best == nil { best = (spot, angle) }
                if ends == 2 { break }
            }
            if let best { marks.append(Mark(degrees: ring.degrees, at: best.spot.centre, angle: best.angle)); holes.append(best.spot) }
        }
        for ring in all {
            let path = CGMutablePath()
            for l in ring.lines { for piece in l.broken(outside: outline, holes) { piece.trace(path) } }
            if !path.isEmpty { paths.append((ring.degrees, path)) }
        }
    }

    /// 从 from 朝 degrees 方向看出去，最外面碰到线的地方，和那里线的走向。拐弯太急的地方写不下字，不算
    private static func crossing(_ lines: [Heat.Line], from: CGPoint, degrees: Double) -> (CGPoint, Double)? {
        let dx = cos(degrees * .pi / 180), dy = sin(degrees * .pi / 180); var best: (far: CGFloat, at: CGPoint, angle: Double)?
        func side(_ p: CGPoint) -> CGFloat { (p.x - from.x) * dy - (p.y - from.y) * dx }
        func way(_ a: CGPoint, _ b: CGPoint) -> Double { atan2(b.y - a.y, b.x - a.x) * 180 / .pi }
        for p in lines.map(\.points) { for i in p.indices.dropFirst() {
            let a = side(p[i - 1]), b = side(p[i]); if a * b > 0 { continue }
            let t = a == b ? 0 : a / (a - b), at = CGPoint(x: p[i - 1].x + (p[i].x - p[i - 1].x) * t, y: p[i - 1].y + (p[i].y - p[i - 1].y) * t), far = (at.x - from.x) * dx + (at.y - from.y) * dy
            guard far > 0, far > best?.far ?? 0 else { continue }
            let before = p[max(0, i - 4)], after = p[min(p.count - 1, i + 3)], bend = abs(way(before, at) - way(at, after))
            let angle = way(before, after)
            best = (far, at, min(bend, 360 - bend) > 40 ? .nan : angle > 90 ? angle - 180 : angle < -90 ? angle + 180 : angle)
        } }
        return best.flatMap { $0.angle.isNaN ? nil : ($0.at, $0.angle) }
    }
}

nonisolated extension Heat.Line {
    /// 整圈都不画：有三分之一以上压在字底下，断开以后只剩几截碎弧。那里多热，字已经写着了
    func isBuried(outside outline: Hole, _ holes: [Hole]) -> Bool {
        closed && points.count { p in !outline.covers(p) || holes.contains { $0.covers(p) } } * 100 > points.count * 34
    }
    /// 线碰到字就断开，断在框边上，出了机身的那截也去掉。不到 14 个像素的碎头不留
    func broken(outside outline: Hole, _ holes: [Hole]) -> [Heat.Line] {
        func inside(_ p: CGPoint) -> Bool { holes.contains { $0.covers(p) } || !outline.covers(p) }
        let n = points.count, hid = points.map(inside)
        guard let first = hid.firstIndex(of: true) else { return [self] }
        let order = closed ? (0...n).map { ($0 + first) % n } : Array(0..<n); var out: [[CGPoint]] = [], run: [CGPoint] = []
        // i 在外，j 在里，折半找到框边
        func edge(_ i: Int, _ j: Int) -> CGPoint { var a = points[i], b = points[j]; for _ in 0..<7 { let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2); if inside(m) { b = m } else { a = m } }; return a }
        for (q, i) in order.enumerated() where !hid[i] {
            if q > 0, hid[order[q - 1]] { run.append(edge(i, order[q - 1])) }
            run.append(points[i])
            if q == order.count - 1 { out.append(run) } else if hid[order[q + 1]] { run.append(edge(i, order[q + 1])); out.append(run); run = [] }
        }
        return out.filter { $0.length > 14 }.map { Heat.Line(closed: false, points: $0) }
    }
    /// 折线画成顺滑的曲线：隔两个点取一个，再用样条连起来
    func trace(_ path: CGMutablePath) {
        var a = points.enumerated().filter { $0.offset % 2 == 0 || (!closed && $0.offset == points.count - 1) }.map(\.element)
        // 收口处最后两点挨得太近，样条会甩出毛刺
        if !closed, a.count > 3, [a[a.count - 1], a[a.count - 2]].length < [a[a.count - 2], a[a.count - 3]].length / 2 { a.remove(at: a.count - 2) }
        let n = a.count; guard n >= 3 else { return }
        func at(_ i: Int) -> CGPoint { closed ? a[(i + n) % n] : a[min(max(i, 0), n - 1)] }
        path.move(to: a[0])
        for i in 0..<(closed ? n : n - 1) {
            let p0 = at(i - 1), p1 = at(i), p2 = at(i + 1), p3 = at(i + 2)
            path.addCurve(to: p2, control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6), control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
        }
        if closed { path.closeSubpath() }
    }
}
