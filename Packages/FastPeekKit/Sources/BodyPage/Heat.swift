import Foundation

/// 温度场：把机身当一块会往外散热的薄板，零件那一块就是它的读数，其余的点由四周推出来（稳态导热方程，一格一格迭代到不动）。
/// 算法和参数照网页定稿。定稿每次从头推 320 遍，这里接着上次的推 120 遍：从平时一下子变成满载，也只差 0.01°。
nonisolated struct Heat {
    struct Spot { var box: CGRect, round: Bool }
    /// 一条等值线。closed 是绕成一圈
    struct Line { var closed: Bool, points: [CGPoint] }

    static let columns = 143, rows = 100
    /// 四周多留一圈空格子，推的时候不用判断边界
    private static let wide = columns + 2, count = wide * (rows + 2)
    /// 离热源约 70 毫米，高出来的温度剩三分之一
    private static let loss: Float = 1 / (70 * 70)

    let dx, dy: CGFloat
    /// 每格和右边、下边那格之间导热多快，和四面加起来的倒数
    private var right = [Float](repeating: 0, count: count), down = [Float](repeating: 0, count: count), share = [Float](repeating: 0, count: count)
    private let away: Float
    private var spots: [[Int]] = []
    /// 读数是多少就钉住的格子
    private var pinned = [Bool](repeating: false, count: count)
    private var raw = [Float](repeating: 0, count: count), isFresh = true
    /// 抹平以后的温度，一行一行排
    private(set) var field = [Float](repeating: 0, count: columns * rows)

    init(size: CGSize, conduct: [(box: CGRect, speed: Float)], spots: [Spot]) {
        dx = size.width / CGFloat(Self.columns - 1); dy = size.height / CGFloat(Self.rows - 1); away = Self.loss * Float(dx * dx)
        var speed = [Float](repeating: 0, count: Self.count)
        for j in 0..<Self.rows { for i in 0..<Self.columns {
            let p = CGPoint(x: CGFloat(i) * dx, y: CGFloat(j) * dy)
            speed[Self.at(i, j)] = conduct.last { p.x >= $0.box.minX && p.x <= $0.box.maxX && p.y >= $0.box.minY && p.y <= $0.box.maxY }?.speed ?? 1
        } }
        func between(_ a: Float, _ b: Float) -> Float { a > 0 && b > 0 ? 2 * a * b / (a + b) : 0 }
        for c in 0..<(Self.count - Self.wide) { right[c] = between(speed[c], speed[c + 1]); down[c] = between(speed[c], speed[c + Self.wide]) }
        for j in 0..<Self.rows { for i in 0..<Self.columns { let c = Self.at(i, j); share[c] = 1 / (away + right[c] + right[c - 1] + down[c] + down[c - Self.wide]) } }
        self.spots = spots.map { s in
            var cells: [Int] = []
            for j in stride(from: max(0, Int((s.box.minY / dy).rounded(.up))), through: min(Self.rows - 1, Int(s.box.maxY / dy)), by: 1) { for i in stride(from: max(0, Int((s.box.minX / dx).rounded(.up))), through: min(Self.columns - 1, Int(s.box.maxX / dx)), by: 1) {
                if !s.round || hypot(CGFloat(i) * dx - s.box.midX, CGFloat(j) * dy - s.box.midY) <= s.box.width / 2 { cells.append(Self.at(i, j)) }
            } }
            return cells
        }
    }
    private static func at(_ i: Int, _ j: Int) -> Int { (j + 1) * wide + i + 1 }

    /// 按这些读数推一遍。读不到的那块不参与，它的温度也由四周推出来。一个都读不到就不推
    mutating func solve(_ temps: [Double?], passes: Int = 120) {
        guard let least = temps.compactMap({ $0 }).min() else { return }
        let low = Float(least) - 2.4
        if isFresh { for i in raw.indices { raw[i] = low }; isFresh = false }
        for i in pinned.indices { pinned[i] = false }
        for (cells, t) in zip(spots, temps) { if let t { for c in cells { raw[c] = Float(t); pinned[c] = true } } }
        // 每次多走一点（1.92 倍）收得快。每格要用左边刚算出来的那格，把不用等它的先算好，等的只剩一次乘加，快将近五倍
        let wide = Self.wide, base = away * low, over: Float = 1.92
        raw.withUnsafeMutableBufferPointer { t in pinned.withUnsafeBufferPointer { pin in right.withUnsafeBufferPointer { r in down.withUnsafeBufferPointer { d in share.withUnsafeBufferPointer { s in
            for _ in 0..<passes { for j in 0..<Self.rows {
                let from = Self.at(0, j); var left = t[from - 1]
                for c in from..<(from + Self.columns) {
                    if pin[c] { left = t[c]; continue }
                    let k = over * s[c], ready = k * (base + r[c] * t[c + 1] + d[c - wide] * t[c - wide] + d[c] * t[c + wide]) + (1 - over) * t[c]
                    left = ready + k * r[c - 1] * left; t[c] = left
                }
            } }
        } } } } }
        for j in 0..<Self.rows { for i in 0..<Self.columns { field[j * Self.columns + i] = raw[Self.at(i, j)] } }
        smooth(16)
    }
    /// 传感器是一小块一小块的，边上有棱，抹平了线才顺。每遍左右、上下各和邻格按 1:2:1 平均
    private mutating func smooth(_ times: Int) {
        let w = Self.columns, h = Self.rows; var next = field
        for _ in 0..<times {
            field.withUnsafeBufferPointer { a in next.withUnsafeMutableBufferPointer { b in
                for j in 0..<h { let o = j * w; b[o] = (3 * a[o] + a[o + 1]) / 4; for i in 1..<(w - 1) { b[o + i] = (a[o + i - 1] + 2 * a[o + i] + a[o + i + 1]) / 4 }; b[o + w - 1] = (a[o + w - 2] + 3 * a[o + w - 1]) / 4 }
            } }
            next.withUnsafeBufferPointer { a in field.withUnsafeMutableBufferPointer { b in
                for j in 0..<h { let o = j * w, up = max(0, j - 1) * w, dn = min(h - 1, j + 1) * w; for i in 0..<w { b[o + i] = (a[up + i] + 2 * a[o + i] + a[dn + i]) / 4 } }
            } }
        }
    }

    /// 等值线（marching squares）：一条条首尾相接的折线。读数都取了整，写 40° 的其实是 39.5 起，所以圈往外让半度，写着 40° 的点都在 40° 圈里。
    /// 和正经地图一样，短于 least 的碎圈不画
    func contour(_ level: Double, least: CGFloat = 55) -> [Line] {
        let L = Float(level - 0.45), w = Self.columns
        // 每条格边最多有一个交点，用格边当名字：横边是偶数，竖边是奇数
        var links: [Int: (a: Int, b: Int)] = [:], order: [Int] = [], spot: [Int: CGPoint] = [:]
        func edge(_ e: Int) -> Int {
            if spot[e] == nil {
                let c = e / 2, i = CGFloat(c % w), j = CGFloat(c / w), a = field[c], b = field[e % 2 == 1 ? c + w : c + 1], t = CGFloat((L - a) / (b - a))
                spot[e] = e % 2 == 1 ? CGPoint(x: i * dx, y: (j + t) * dy) : CGPoint(x: (i + t) * dx, y: j * dy); order.append(e); links[e] = (-1, -1)
            }
            return e
        }
        func link(_ x: Int, _ y: Int) {
            let a = edge(x), b = edge(y)
            if links[a]!.a < 0 { links[a]!.a = b } else { links[a]!.b = b }
            if links[b]!.a < 0 { links[b]!.a = a } else { links[b]!.b = a }
        }
        for j in 0..<(Self.rows - 1) { for i in 0..<(w - 1) {
            let c = j * w + i, m = (field[c] > L ? 8 : 0) | (field[c + 1] > L ? 4 : 0) | (field[c + w + 1] > L ? 2 : 0) | (field[c + w] > L ? 1 : 0)
            if m == 0 || m == 15 { continue }
            let top = 2 * c, bottom = 2 * (c + w), left = 2 * c + 1, right = 2 * (c + 1) + 1
            switch m {
            case 1, 14: link(left, bottom)
            case 2, 13: link(bottom, right)
            case 3, 12: link(left, right)
            case 4, 11: link(top, right)
            case 6, 9: link(top, bottom)
            case 7, 8: link(left, top)
            case 5: link(left, top); link(bottom, right)
            default: link(top, right); link(left, bottom)
            }
        } }
        var rest = Set(order), lines: [Line] = []
        func walk(_ from: Int, closed: Bool) {
            var run = [from], at = from; rest.remove(from)
            while true {
                let n = links[at]!
                if rest.contains(n.a) { at = n.a } else if rest.contains(n.b) { at = n.b } else { break }
                rest.remove(at); run.append(at)
            }
            let line = Line(closed: closed, points: run.map { spot[$0]! }).softened()
            if line.points.length > least { lines.append(line) }
        }
        // 先收两头开着的，剩下的都是圈
        for e in order where links[e]!.b < 0 && rest.contains(e) { walk(e, closed: false) }
        for e in order where rest.contains(e) { walk(e, closed: true) }
        return lines
    }
}

nonisolated extension Heat.Line {
    /// 小尖角抹圆：每个点和左右两个取平均，抹三遍
    func softened() -> Heat.Line {
        var p = points; let n = p.count
        for _ in 0..<3 {
            let q = p
            for i in 0..<n where closed || (i > 0 && i < n - 1) { let a = q[(i + n - 1) % n], b = q[(i + 1) % n]; p[i] = CGPoint(x: (a.x + 2 * q[i].x + b.x) / 4, y: (a.y + 2 * q[i].y + b.y) / 4) }
        }
        return Heat.Line(closed: closed, points: p)
    }
}
nonisolated extension [CGPoint] {
    /// 一段段加起来多长
    var length: CGFloat { zip(self, dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }
}
