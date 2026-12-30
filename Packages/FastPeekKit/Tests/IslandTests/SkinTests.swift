import CoreGraphics
import Testing
@testable import Core
@testable import Island
@testable import Kit

/// 一条路径上的全部点，一位小数。用来和定稿的路径对
private func dots(_ p: CGPath) -> [CGPoint] {
    var out: [CGPoint] = []
    p.applyWithBlock { e in let n = [1, 1, 2, 3, 0][Int(e.pointee.type.rawValue)]; for i in 0..<n { let q = e.pointee.points[i]; out.append(CGPoint(x: (q.x * 10).rounded() / 10, y: (q.y * 10).rounded() / 10)) } }
    return out
}
private func same(_ a: CGPath, _ svg: String, sourceLocation: SourceLocation = #_sourceLocation) {
    let x = dots(a), y = dots(SVGPath.parse(svg)); #expect(x.count == y.count, sourceLocation: sourceLocation)
    for (p, q) in zip(x, y) { #expect(abs(p.x - q.x) < 0.11 && abs(p.y - q.y) < 0.11, "\(p) 应该是 \(q)", sourceLocation: sourceLocation) }
}

// 对照的路径是从定稿的网页里量出来的（1440 宽）。网页多画了伸出屏幕的 2 点，这里没有：
// 真窗口能伸到旁边那块屏上，画了会露出来
@Suite struct 外形 {
    @Test func 贴着四条边和定稿一样() {
        same(Skin(w: 356, h: 32, r: 13, k: 16).outline(.top, base: 16), "M-16 0C-6.4 0 0 6.4 0 16L0 19C0 26.8 5.2 32 13 32L343 32C350.8 32 356 26.8 356 19L356 16C356 6.4 362.4 0 372 0Z")
        same(Skin(w: 46, h: 116, r: 13, k: 16).outline(.left, base: 16), "M0 -16C0 -6.4 6.4 0 16 0L33 0C40.8 0 46 5.2 46 13L46 103C46 110.8 40.8 116 33 116L16 116C6.4 116 0 122.4 0 132Z")
        same(Skin(w: 222, h: 64, r: 22, k: 26).outline(.right, base: 26), "M222 -26C222 -10.4 211.6 0 196 0L22 0C8.8 0 0 8.8 0 22L0 42C0 55.2 8.8 64 22 64L196 64C211.6 64 222 74.4 222 90Z")
        same(Skin(w: 80, h: 166, r: 22, k: 26).outline(.bottom, base: 26), "M-26 166C-10.4 166 0 155.6 0 140L0 22C0 8.8 8.8 0 22 0L58 0C71.2 0 80 8.8 80 22L80 140C80 155.6 90.4 166 106 166Z")
    }
    @Test func 没有边可贴就四个角都圆() {
        same(Skin(w: 435, h: 158, r: 22, k: -22).outline(.bottom, base: -22), "M22 158C8.8 158 0 149.2 0 136L0 22C0 8.8 8.8 0 22 0L413 0C426.2 0 435 8.8 435 22L435 136C435 149.2 426.2 158 413 158Z")
        same(Skin(w: 60, h: 13, r: 9, k: -9).outline(.top, base: -9), "M9 0C3.6 0 0 2.6 0 6.5L0 6.5C0 10.4 2.6 13 6.5 13L53.5 13C57.4 13 60 10.4 60 6.5L60 6.5C60 2.6 56.4 0 51 0Z")
    }
    @Test func 球头上的弧和定稿一样() {
        same(Skin(w: 54, h: 64, r: 22, k: 26).rim(.left, inset: 5), "M24 59L32 59L33.87 58.92L35.66 58.69L37.36 58.31L38.96 57.78L40.46 57.11L41.86 56.31L43.15 55.38L44.33 54.33L45.38 53.15L46.31 51.86L47.11 50.46L47.78 48.96L48.31 47.36L48.69 45.66L48.92 43.87L49 42L49 22L48.92 20.13L48.69 18.34L48.31 16.64L47.78 15.04L47.11 13.54L46.31 12.14L45.38 10.85L44.33 9.68L43.15 8.62L41.86 7.69L40.46 6.89L38.96 6.22L37.36 5.69L35.66 5.31L33.87 5.08L32 5L24 5")
        same(Skin(w: 12, h: 60, r: 8, k: 14).rim(.right, inset: 5), "M5.01 53.22L5 53L5 7L5.01 6.78")
        same(Skin(w: 60, h: 12, r: 8, k: 14).rim(.bottom, inset: 5), "M6.78 5.01L7 5L53 5L53.22 5.01")
    }
    @Test func 离边越近底盘张得越开() {
        let s = Skin(w: 54, h: 64, r: 22, k: 26)
        #expect(s.base(gap: 0) == 26); #expect(s.base(gap: 0.5) == 26); #expect(s.base(gap: 40) == -22); #expect(s.base(gap: 18) == -22); #expect(s.base(gap: 9) == 2)
        var far = s; far.k = -22; #expect(far.base(gap: 82) == -22); #expect(far.base(gap: 0) == -22)
    }
    @Test func 调到头也画得出来() {
        for e in Edge.allCases { for r in [8.0, 32] { for k in [0.0, 40] { for (w, h) in [(13.0, 60.0), (0, 32), (54, 64), (356, 32)] {
            let s = Skin(w: w, h: h, r: r, k: k), box = s.outline(e, base: k).boundingBoxOfPath
            #expect(box.minX.isFinite && box.width <= w + 2 * k + 0.01 && box.height <= h + 2 * k + 0.01)
            if w > 13 { #expect(!s.rim(e, inset: 5).isEmpty) }
        } } } }
    }
    @Test func 换成弹簧的数再换回来不变() {
        let s = Skin(x: 1174, y: 233, w: 266, h: 64, r: 22, k: 26), size = CGSize(width: 1440, height: 858)
        for e in Edge.allCases { let t = Skin(s.numbers(e, in: size), e, in: size); #expect(abs(t.x - s.x) < 1e-9 && abs(t.y - s.y) < 1e-9 && t.w == s.w && t.k == s.k) }
    }
}

@Suite struct 弹簧 {
    private let a: SIMD8<Double> = [178, 0, 46, 116, 13, 16, 0, 0], b: SIMD8<Double> = [178, 0, 220, 224, 22, 26, 0, 0]
    @Test func 半秒内停稳() {
        let s = Spring(from: a, to: b); var t = 0.0
        while t < 2 { let (x, v) = s.at(t); if Spring.still(x, v, b) { break }; t += 1 / 120 }
        #expect(t > 0.2 && t < 0.5, "用了 \(t) 秒")
    }
    @Test func 只多走一点点就回来() {
        let s = Spring(from: a, to: b), most = stride(from: 0, to: 1, by: 0.004).map { s.at($0).0[2] }.max()!
        #expect(most > 220 && most < 224)
    }
    @Test func 中途换目标不顿一下() {
        let (x, v) = Spring(from: a, to: b).at(0.08), back = Spring(from: x, speed: v, to: a)
        #expect(abs(back.at(0).0[2] - x[2]) < 1e-9); #expect(abs(back.at(0).speed[2] - v[2]) < 1e-6)
        #expect(back.at(0.01).0[2] > x[2], "还带着原来的速度")
        #expect(abs(back.at(1).0[2] - 46) < 0.01)
    }
    @Test func 算出来的速度和位置对得上() {
        let s = Spring(from: a, to: b), h = 1e-6
        for t in [0.01, 0.1, 0.3] { let d = (s.at(t + h).0 - s.at(t - h).0) / (2 * h); #expect(abs(d[2] - s.at(t).speed[2]) < 0.01) }
    }
}
