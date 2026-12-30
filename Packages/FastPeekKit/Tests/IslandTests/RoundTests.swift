import AppKit
import Core
import Fixture
@testable import Island
import Kit
import Testing

/// 收起的岛上那个小圈和球上那道弧：轨道和走过的一样宽，两头是圆的。圆头往里收，看着多长就是走到几成
@MainActor @Suite struct 两头是圆的 {
    /// 垫在下面的轨道和走过的那段。轨道一直从头到尾，和走过的一样宽、走同一条路、从同一个地方起
    private func lines(_ v: NSView, _ ink: Ink, _ why: Comment = "") -> Shape {
        let all = (v.layer?.sublayers ?? []).compactMap { $0 as? Shape }.filter { $0.lineCap == .round }; #expect(all.count == 2); let (track, walked) = (all[0], all[1])
        #expect(track.lineWidth == walked.lineWidth && track.path == walked.path && track.strokeColor == ink.track && walked.strokeColor != ink.track, why)
        #expect(track.strokeStart == walked.strokeStart && track.strokeStart > 0 && abs(track.strokeStart + track.strokeEnd - 1) < 1e-6, why); return walked
    }
    /// 露在外面的有多长，占整道的几成
    private func seen(_ s: Shape, of long: Double) -> Double { s.strokeEnd > s.strokeStart ? s.strokeEnd - s.strokeStart + s.lineWidth / long : 0 }
    private func feeds() -> [Feed] { let f = Fixture.idle.feed(); var s = f.now; s.cpu.temperature = nil; f.load(s, trail: f.trail, procs: f.procs, day: f.day); return [Fixture.idle.feed(), Fixture.busy.feed(), f] }

    @Test(arguments: [18.0, 24]) func 收起的岛上的小圈(_ size: Double) {
        let r = Ring(size, ink: .dark), long = 240 * Double.pi / 180 * (size / 2 - 1.5)
        for f in feeds() {
            r.refresh(f); let v = f.now.fraction(.temperature) ?? 0; #expect(abs(seen(lines(r, .dark), of: long) - v) < 1e-6)
        }
    }
    @Test func 球上的弧_外形变了长短也对() {
        let b = Body(CGSize(width: 300, height: 200), ball: true, ink: .light)
        for f in feeds() { for (w, h, r, k) in [(54.0, 64.0, 22.0, 26.0), (12, 60, 8, 14), (200, 64, 22, 26), (54, 64, 22, 26)] { for e in [Edge.right, .left] {
            // 有时先换外形，有时先来新的数
            let s = Skin(w: w, h: h, r: r, k: k); if e == .right { b.refresh(f) }; b.lay(s, e, base: k, from: .zero, moving: false); if e == .left { b.refresh(f) }
            let long = s.rim(e, inset: 5).length, v = f.now.fraction(.temperature) ?? 0; #expect(long > 40 && abs(seen(lines(b, .light, "\(w) \(e)"), of: long) - v) < 1e-6, "\(w) \(e)")
        } } }
    }
    @Test func 折线有多长() { let p = CGMutablePath(); p.addLines(between: [.zero, CGPoint(x: 3, y: 4), CGPoint(x: 3, y: 10)]); #expect(p.length == 11 && CGMutablePath().length == 0) }
}
