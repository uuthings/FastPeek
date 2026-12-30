import AppKit
import Core
@testable import Kit
import Testing

/// 面板、展开的岛和提醒里的表盘和小圈：轨道和走过的一样宽，轨道一直是灰的
@MainActor @Suite struct 表盘和小圈 {
    /// 软件里用到的五种
    static let all: [(topic: Topic, size: CGFloat, stroke: CGFloat, ticks: Bool)] = [(.temperature, 160, 7, true), (.cpu, 56, 4, false), (.temperature, 96, 5, true), (.temperature, 108, 5.5, true), (.temperature, 84, 5, false)]
    /// 画出来放大 8 倍。返回的函数看一个点是什么颜色，没画到的是空的。点用离外沿多远、从正上方顺时针转过几度来说
    private func look(_ d: Dial) -> (_ depth: CGFloat, _ deg: CGFloat) -> [Int] {
        let k: CGFloat = 8, n = Int(d.size * k), c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(n)); c.scaleBy(x: k, y: -k); d.layer!.render(in: c)
        let p = [UInt8](UnsafeBufferPointer(start: c.data!.assumingMemoryBound(to: UInt8.self), count: n * n * 4)), half = d.size / 2
        return { depth, deg in let a = (deg - 90) * .pi / 180, r = half - depth, i = (Int((half + r * sin(a)) * k) * n + Int((half + r * cos(a)) * k)) * 4; return p[i + 3] == 0 ? [] : (0..<3).map { Int(p[i + $0]) } }
    }
    private func rgb(_ c: CGColor) -> [Int] { c.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)!.components!.prefix(3).map { Int(($0 * 255).rounded()) } }
    private func same(_ a: [Int], _ b: CGColor) -> Bool { let b = rgb(b); return a.count == 3 && zip(a, b).allSatisfy { abs($0 - $1) <= 2 } }

    @Test func 轨道和走过的一样宽() {
        for v in Self.all {
            let d = Dial(v.topic, size: v.size, stroke: v.stroke, ticks: v.ticks, ink: .light), open = v.topic == .temperature; d.set(0.4, .normal); let at = look(d)
            // 走过的中间、轨道上每一段的中间，里外两条边都在同一个地方
            for (deg, color) in open ? [(-72, Ink.light.arc), (8, Ink.light.track), (60, Ink.light.line), (100, Ink.light.tick)] : [(70, Ink.light.arc), (250, Ink.light.track)] as [(CGFloat, CGColor)] {
                let why: Comment = "\(v.size) \(deg)"
                #expect(same(at(0.3, deg), color) && same(at(v.stroke - 0.3, deg), color), why); #expect(at(-0.3, deg).isEmpty && at(v.stroke + 0.3, deg).isEmpty, why)
            }
            // 缺口在下面
            if open { #expect(at(v.stroke / 2, 180).isEmpty) }
        }
    }
    @Test func 走到哪就画到哪_轨道从80度和95度起各深一档() {
        for ink in [Ink.light, .dark, .island] { for v in Self.all where v.topic == .temperature {
            let d = Dial(v.topic, size: v.size, stroke: v.stroke, ticks: v.ticks, ink: ink), mid = v.stroke / 2; d.set(0.3, .normal); let at = look(d), end: CGFloat = -120 + 240 * 0.3
            #expect(same(at(mid, end - 1.5), ink.arc) && same(at(mid, end + 1.5), ink.track)); #expect(same(at(mid, 39.2), ink.track) && same(at(mid, 40.8), ink.line) && same(at(mid, 79.2), ink.line) && same(at(mid, 80.8), ink.tick) && same(at(mid, 119), ink.tick))
        } }
    }
    @Test func 过了线只有走过的变色() {
        for v in Self.all where v.topic == .temperature {
            let d = Dial(v.topic, size: v.size, stroke: v.stroke, ticks: v.ticks, ink: .dark), mid = v.stroke / 2
            for (f, level, fill) in [(0.7, Level.warn, Ink.dark.warnFill), (0.9, .hot, Ink.dark.hotFill)] {
                d.set(f, level); let at = look(d); #expect(same(at(mid, -100), fill) && same(at(mid, -120 + 240 * f - 1.5), fill)); #expect(same(at(mid, 110), Ink.dark.tick)); if f < 0.8 { #expect(same(at(mid, 60), Ink.dark.line)) }
                // 有刻度的带一根针，比刻度还往里伸
                if v.ticks { #expect(same(at(v.stroke + 13, -120 + 240 * f), fill)) }
            }
            // 读不到时只剩轨道，针也收起来
            d.set(nil, .normal); let at = look(d); #expect(same(at(mid, -118), Ink.dark.track) && same(at(mid, 0), Ink.dark.track) && at(v.stroke + 13, -120).isEmpty)
        }
    }
}
