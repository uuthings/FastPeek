import AppKit
import Core
import Testing
@testable import Kit

// 曲线、柱、每个核：几张图自己的规矩。样子靠和部件样板并排比，这里管画没画对地方、颜色换没换对

@MainActor private let ink = Ink.panel(dark: false)

/// 一条路上走过的点，弯的地方拆成很多小段
private func walk(_ path: CGPath) -> [CGPoint] {
    var out: [CGPoint] = [], at = CGPoint.zero
    path.applyWithBlock { e in
        let p = e.pointee.points
        switch e.pointee.type {
        case .moveToPoint, .addLineToPoint: at = p[0]; out.append(at)
        case .addQuadCurveToPoint: for i in 1...8 { let t = CGFloat(i) / 8, u = 1 - t; out.append(CGPoint(x: u * u * at.x + 2 * u * t * p[0].x + t * t * p[1].x, y: u * u * at.y + 2 * u * t * p[0].y + t * t * p[1].y)) }; at = p[1]
        case .addCurveToPoint: for i in 1...16 { let t = CGFloat(i) / 16, u = 1 - t; out.append(CGPoint(x: u * u * u * at.x + 3 * u * u * t * p[0].x + 3 * u * t * t * p[1].x + t * t * t * p[2].x, y: u * u * u * at.y + 3 * u * u * t * p[0].y + 3 * u * t * t * p[1].y + t * t * t * p[2].y)) }; at = p[2]
        default: break
        }
    }
    return out
}
private func pens(_ path: CGPath) -> Int { var n = 0; path.applyWithBlock { if $0.pointee.type == .moveToPoint { n += 1 } }; return n }

/// 把一块画成 1 倍的位图，取某一点的颜色：红、绿、蓝、多实
@MainActor private struct Photo {
    let w: Int, h: Int, bytes: [UInt8]
    init(_ b: Box) {
        let w = Int(b.bounds.width), h = Int(b.bounds.height); var raw = [UInt8](repeating: 0, count: w * h * 4)
        raw.withUnsafeMutableBytes { p in
            let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1); b.layer!.render(in: c)
        }
        self.w = w; self.h = h; bytes = raw
    }
    func at(_ x: Int, _ y: Int) -> [Double] { let i = (y * w + x) * 4, a = Double(bytes[i + 3]); return a == 0 ? [0, 0, 0, 0] : (0..<3).map { Double(bytes[i + $0]) * 255 / a } + [a / 255] }
    /// 这一点离哪一级的颜色最近，底下那片很淡的也认得出
    func level(_ x: Int, _ y: Int) -> Level? {
        let c = at(x, y); guard c[3] > 0.02 else { return nil }
        func far(_ k: CGColor) -> Double { zip(k.components!, c).prefix(3).reduce(0) { $0 + pow(Double($1.0) * 255 - $1.1, 2) } }
        return [(Level.normal, far(ink.accent)), (.warn, far(ink.warnFill)), (.hot, far(ink.hotFill))].min { $0.1 < $1.1 }!.0
    }
}

@MainActor @Suite("曲线") struct WaveTests {
    @Test func 经过每个点_中间不冲过头() {
        let p = (0..<60).map { i in CGPoint(x: Double(i) * 6, y: 40 + 30 * sin(Double(i * i) * 0.37) * cos(Double(i) * 1.9)) }, path = Wave.chain([p], foot: 98), all = walk(path)
        #expect(pens(path) == 1)
        for (a, b) in zip(p, p.dropFirst()) {
            #expect(all.contains { hypot($0.x - b.x, $0.y - b.y) < 0.001 }, "没经过 \(b)")
            for q in all where q.x >= a.x && q.x <= b.x { #expect(q.y >= min(a.y, b.y) - 0.01 && q.y <= max(a.y, b.y) + 0.01, "\(a) 到 \(b) 之间冲到了 \(q)") }
        }
    }
    @Test func 没有记录的落到底_线不断() {
        let path = Wave.chain([[CGPoint(x: 0, y: 20), CGPoint(x: 10, y: 30)], [CGPoint(x: 60, y: 10), CGPoint(x: 70, y: 40)]], foot: 98), all = walk(path)
        #expect(pens(path) == 1); #expect(all.contains { $0 == CGPoint(x: 14, y: 98) }); #expect(all.contains { $0 == CGPoint(x: 56, y: 98) })
        // 直直落下去、直直上来，不是斜着连过去
        for q in all where q.x > 10.01 && q.x < 59.99 { #expect(q.y >= 94) }
        #expect(all.map(\.x) == all.map(\.x).sorted())
    }
    private func path(_ v: [Double?], at: [Double]? = nil, width: CGFloat = 100) -> [CGPoint] {
        let w = Wave(width: width, height: 100, ink: ink); w.set(v, at: at, min: 0, max: 100)
        func find(_ l: CALayer) -> CGPath? { if let s = l as? CAShapeLayer, s.strokeColor != nil, s.fillColor == nil { return s.path }; for s in (l.sublayers ?? []) + (l.mask.map { [$0] } ?? []) { if let p = find(s) { return p } }; return nil }
        return find(w.layer!).map(walk) ?? []
    }
    @Test func 窄的空档直接连过去_宽的才落到底() {
        var v = [Double?](repeating: 50, count: 101); v[40] = nil; v[41] = nil
        #expect(path(v).allSatisfy { $0.y < 60 })
        for i in 38..<50 { v[i] = nil }
        #expect(path(v).contains { $0.y == 98 })
    }
    @Test func 头一个以前_末一个以后什么都不画() {
        let p = path([nil, nil, 50, 60, 40, nil, nil, nil, nil, nil, nil]); #expect(p.first!.x == 20); #expect(p.last!.x == 40)
        #expect(path([nil, nil, nil]).isEmpty); #expect(path([]).isEmpty)
        // 只有一个数也画得出一点
        #expect(path([nil, 50, nil]).count > 1)
    }
    @Test func 照真的时刻摆_不是一格一格排() { #expect(path([10, 20, 30], at: [0, 0.1, 1]).contains { abs($0.x - 10) < 0.001 }) }
    @Test func 时刻重了也不出怪样() { for q in path([10, 20, 30, 30], at: [0, 0.5, 0.5, 1]) { #expect(q.x.isFinite && q.y.isFinite) } }
    @Test func 数出了格也不画到外面() { for q in path([-40, 250, .greatestFiniteMagnitude, 50]) { #expect(q.y >= 0 && q.y <= 98) } }
    @Test func 高低摆在哪_外面问得到() {
        let w = Wave(width: 210, height: 100, line: 2, dot: 5, ink: ink); w.set([0, 100], min: 0, max: 100)
        #expect(w.x(0) == 0 && w.x(1) == 205); #expect(w.y(100) == 5 && w.y(0) == 98); #expect(w.y(1000) == 5)
    }

    @Test func 过了线往上变色_底下那片一起() {
        let w = Wave(width: 90, height: 112, cuts: Wave.heat, ink: ink); w.set([Double?](repeating: 105, count: 30), min: 0, max: 110); let p = Photo(w)
        #expect(p.level(40, Int(w.y(105))) == .hot); #expect(p.level(40, Int(w.y(88))) == .warn); #expect(p.level(40, Int(w.y(70))) == .normal); #expect(p.at(40, Int(w.y(1)))[3] < 0.03, "底下没有淡没")
        let calm = Wave(width: 90, height: 112, cuts: Wave.heat, ink: ink); calm.set([Double?](repeating: 60, count: 30), min: 0, max: 110); #expect(Photo(calm).level(40, Int(calm.y(60))) == .normal)
        // 没给线的一直是蓝的
        let plain = Wave(width: 90, height: 112, ink: ink); plain.set([Double?](repeating: 105, count: 30), min: 0, max: 110); #expect(Photo(plain).level(40, Int(plain.y(105))) == .normal)
    }
    @Test func 刻度还不到线_用不着变() { let w = Wave(width: 90, height: 60, cuts: Wave.heat, ink: ink); w.set([Double?](repeating: 70, count: 9), min: 0, max: 75); #expect(Photo(w).level(40, Int(w.y(70))) == .normal) }
    @Test func 没有记录的那截一直是蓝的() {
        var v = [Double?](repeating: 104, count: 91); for i in 30...60 { v[i] = nil }
        let w = Wave(width: 90, height: 112, cuts: Wave.heat, ink: ink); w.set(v, min: 0, max: 110); #expect(Photo(w).level(45, 109) == .normal)
        // 电量低着的时候断了记录，也一样
        let j = Wave(width: 90, height: 112, cuts: .juice, ink: ink); j.set(v.map { $0.map { _ in 12 } }, min: 0, max: 100); let p = Photo(j)
        #expect(p.level(45, 109) == .normal); #expect(p.level(10, Int(j.y(12))) == .hot); #expect(p.level(80, Int(j.y(12))) == .hot)
    }
    @Test func 电量哪一段低就换哪一段() {
        let w = Wave(width: 91, height: 112, cuts: .juice, ink: ink); w.set((0...90).map { i in i < 30 ? 80 : i < 60 ? 35 : 10 }, min: 0, max: 100); let p = Photo(w)
        #expect(p.level(10, Int(w.y(80))) == .normal); #expect(p.level(45, Int(w.y(35))) == .warn); #expect(p.level(80, Int(w.y(10))) == .hot)
        // 整段从上到下都换，不只是线底下那一截
        #expect(p.level(45, Int(w.y(20))) == .warn)
    }
    /// 图层只有几件，换数时不越堆越多
    @Test func 换数不留下旧的() {
        let w = Wave(width: 90, height: 60, dot: 2, cuts: .juice, ink: ink); func count(_ l: CALayer) -> Int { 1 + (l.sublayers ?? []).reduce(0) { $0 + count($1) } }
        w.set([80, 80], min: 0, max: 100); let one = count(w.layer!); for _ in 0..<20 { w.set([80, 30, 10, 30, 80], min: 0, max: 100) }; #expect(count(w.layer!) > one); w.set([80, 80], min: 0, max: 100); #expect(count(w.layer!) == one)
    }
}

@MainActor @Suite("停上去写的那句") struct ChartTipTests {
    /// 提示浮在图上面。头顶是切换条的落在图里；在滚动框里不往框外伸，滚上去一截就跟着露着的那条边走
    @Test func 不压切换条_不被滚动框裁掉() throws {
        let g = Chart(200, 80, ink: ink); g.read = { ([g.plain("17:42")], $0) }
        func top() throws -> CGFloat { g.point(0.5); return try #require(g.layer?.sublayers?.first { $0.zPosition == 5 && $0.opacity == 1 }).frame.minY }
        #expect(try top() == -23); g.tipsInside = true; #expect(try top() == 0); g.tipsInside = false
        let all = Box(CGRect(x: 0, y: 0, width: 200, height: 400)), roll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 200, height: 100)); roll.documentView = all; all.add(g, 0, 10); #expect(try top() == -10)
        roll.contentView.scroll(to: CGPoint(x: 0, y: 40)); #expect(try top() == 30); roll.contentView.scroll(to: .zero); g.frame.origin.y = 60; #expect(try top() == -23)
        g.point(nil); #expect(g.layer?.sublayers?.contains { $0.zPosition == 5 && $0.opacity > 0 } == false)
    }
    @Test func 盖到的字先藏起来_鼠标走了再写() {
        let g = Chart(300, 80, ink: ink), near = g.add(TextLine("104°", Fonts.text(Size.note), ink.ink), 150, 14, .center), far = g.add(TextLine("93 W", Fonts.text(Size.note), ink.ink), 300, 14, .right)
        g.tipsInside = true; g.read = { ([g.plain("17:42")], $0) }; g.point(0.5); #expect(near.opacity == 0 && far.opacity == 1); g.point(0.95); #expect(near.opacity == 1 && far.opacity == 0); g.point(nil); #expect(near.opacity == 1 && far.opacity == 1)
        g.tipsInside = false; g.point(0.5); #expect(near.opacity == 1)
    }
}

@MainActor @Suite("今天的点") struct PointsTests {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)
    private func day(_ v: [(Double, Double?)], minutes: Double) -> Day { var d = Day(start: start, end: start.addingTimeInterval(minutes * 60)); d.curves[.cpu] = v.map { Sample(time: start.addingTimeInterval($0.0 * 60), value: $0.1) }; return d }

    @Test func 收成几十个点_冲高不会漏() {
        let p = Graphs.points(day((0..<600).map { (Double($0), $0 == 317 ? 99 : 20) }, minutes: 600), .cpu, step: 1 / 60, last: 21)
        #expect(p.count < 70); #expect(p.compactMap(\.value).max() == 99); #expect(p.allSatisfy { $0.value != nil }); #expect(p.last?.value == 21); #expect(p.last?.time == start.addingTimeInterval(36000)); #expect(p.first?.time == start)
        #expect(p.map(\.time) == p.map(\.time).sorted())
    }
    @Test func 电量取最低的() { #expect(Graphs.points(day((0..<600).map { (Double($0), $0 == 317 ? 8 : 90) }, minutes: 600), .cpu, step: 1 / 60, last: 90, low: true).compactMap(\.value).min() == 8) }
    @Test func 合着的那段夹一个空的_头尾用真的() {
        let v = (0..<100).map { (Double($0), Double?(20)) } + (100..<300).map { (Double($0), nil) } + (300..<400).map { (Double($0), Double?(40)) }, p = Graphs.points(day(v, minutes: 400), .cpu, step: 1 / 60, last: 40), gap = p.firstIndex { $0.value == nil }!
        #expect(p.count { $0.value == nil } == 1); #expect(p[gap - 1].time == start.addingTimeInterval(99 * 60)); #expect(p[gap + 1].time == start.addingTimeInterval(300 * 60))
    }
    @Test func 漏一两分钟不算断() { #expect(Graphs.points(day([(0, 1), (1, 2), (3.5, 3), (4, 4)], minutes: 5), .cpu, step: 1 / 60, last: 5).allSatisfy { $0.value != nil }) }
    @Test func 一个都没有() { #expect(Graphs.points(day([], minutes: 10), .cpu, step: 1 / 60, last: nil).isEmpty); #expect(Graphs.points(day([(0, nil), (1, nil)], minutes: 10), .cpu, step: 1 / 60, last: nil).isEmpty) }
}

@MainActor @Suite("柱") struct BarsTests {
    @Test func 没有记录的贴底薄薄一层_零什么都不画() {
        let c = Columns(count: 3, height: 40, ink: ink); c.set([nil, 0, 50], max: 100); let p = Photo(c)
        #expect(p.at(1, 39)[3] > 0.1); #expect(p.at(1, 37)[3] == 0); #expect(p.at(7, 39)[3] == 0); #expect(p.at(13, 21)[3] > 0.9); #expect(p.at(13, 30)[3] > 0.1)
    }
    @Test func 每一秒只看自己那一秒() {
        let c = Columns(count: 4, height: 40, ink: ink); c.set([20, 85, 97, 20], max: 100, level: { Lines.busy.level($0) }); let p = Photo(c)
        #expect(p.level(1, 32) == .normal); #expect(p.level(7, 6) == .warn); #expect(p.level(13, 1) == .hot); #expect(p.level(19, 32) == .normal)
    }
    @Test func 历史的柱_只有过线那截变() {
        let c = Posts(width: 60, height: 110, cuts: .heat, ink: ink); c.set([104, 60, nil], max: 110); let p = Photo(c), x = Int(c.x(0))
        #expect(p.level(x, 12) == .hot); #expect(p.level(x, 24) == .warn); #expect(p.level(x, 34) == .normal); #expect(p.level(Int(c.x(1)), 55) == .normal)
        #expect(p.at(Int(c.x(2)), 109)[3] > 0.5); #expect(p.at(Int(c.x(2)), 106)[3] == 0)
        // 线以下从头到脚一个蓝
        #expect([105, 80, 55, 34].allSatisfy { y in zip(p.at(x, y), p.at(x, 34)).allSatisfy { abs($0 - $1) < 2 } } && p.at(Int(c.x(1)), 105) == p.at(x, 105))
    }
    @Test func 历史的柱_底是平的_顶上只圆一点() {
        for (cuts, n) in [(Lines.heat, 60.0), (.juice, 90), (.juice, 35), (.juice, 10)] {
            let c = Posts(width: 60, height: 110, cuts: cuts, ink: ink); c.set([n, n, n], max: 110); let p = Photo(c), left = Int(c.x(0)) - 5, top = Int(c.y(n).rounded())
            #expect(p.at(left, 109)[3] > 0.99 && p.at(left + 9, 109)[3] > 0.99, "底角是实的：\(n)"); #expect(p.at(left, top)[3] < 0.8 && p.at(left + 9, top)[3] < 0.8, "顶角是圆的：\(n)")
            #expect(p.at(left, top + 3)[3] > 0.99 && p.at(left + 9, top + 3)[3] > 0.99, "只圆 2，不是整个圆头：\(n)"); #expect(p.at(left - 1, 60)[3] == 0 && p.at(left + 10, 60)[3] == 0, "左右不出格：\(n)")
        }
    }
    /// 一年 366 根、几像素宽的也画得出来，不是空的，也不出格
    @Test func 历史的柱_又窄又多也画得出() {
        let c = Posts(width: 732, height: 60, cuts: .heat, ink: ink); c.set((0..<366).map { $0 % 7 == 6 ? nil : Double($0 % 90) }, max: 110); let p = Photo(c)
        #expect(c.slot == 2 && p.at(2 * 85, 40)[3] > 0.9 && p.at(2 * 85, 5)[3] == 0 && p.at(2 * 6, 59)[3] > 0.5)
    }
    @Test func 历史的柱_电量低的整根换() {
        let c = Posts(width: 60, height: 100, cuts: .juice, ink: ink); c.set([90, 35, 10], max: 100); let p = Photo(c)
        #expect(p.level(Int(c.x(0)), 15) == .normal); #expect(p.level(Int(c.x(1)), 70) == .warn); #expect(p.level(Int(c.x(1)), 96) == .warn); #expect(p.level(Int(c.x(2)), 95) == .hot)
    }
    @Test func 柱顶在哪_外面问得到() { let c = Posts(width: 60, height: 100, ink: ink); c.set([90, 35, 10], max: 100); #expect(c.y(90).rounded() == 10); #expect(c.x(1) == 30); #expect(c.slot == 20) }
    @Test func 惹事的那一段变色() {
        #expect(Parts.Part("", 1, .s3, .warn).color(ink) == ink.warnFill); #expect(Parts.Part("", 1, .s1, .hot).color(ink) == ink.hotFill); #expect(Parts.Part("", 1, .s1).color(ink) == ink.shade(.s1))
    }
}

@MainActor @Suite("每个核的图") struct CoreBoardTests {
    private func cpu(_ e: Int, _ p: Int, _ s: Int = 0, use: Double? = 30, heat: Double? = 50) -> CPU {
        var c = CPU(); c.efficiencyMHz = 1300; c.performanceMHz = 2400; c.superMHz = 4400
        c.cores = [(CPU.Kind.efficiency, e), (.performance, p), (.superb, s)].flatMap { k, n in (0..<n).map { _ in CPU.Core(kind: k, use: use, temperature: heat) } }; return c
    }
    private func kinds(_ e: Int, _ p: Int, _ s: Int = 0) -> [CPU.Kind] { cpu(e, p, s).cores.map(\.kind) }
    private func cells(_ b: NSView) -> [CoreBoard.Cell] { b.subviews.flatMap { ($0 as? CoreBoard.Cell).map { [$0] } ?? cells($0) } }

    @Test(arguments: [(4, 8, 0), (4, 4, 0), (6, 4, 0), (4, 12, 0), (8, 16, 0), (0, 12, 6), (2, 6, 0), (8, 24, 0), (4, 6, 2), (0, 8, 0), (1, 1, 1)])
    func 铺满一行_每块装得下(_ n: (Int, Int, Int)) {
        for width in [360.0, 480] {
            let p = CoreBoard.plan(kinds(n.0, n.1, n.2), width: width); #expect(abs(p.last!.x + p.last!.width - width) < 0.01); #expect(p.allSatisfy { $0.width >= 103.99 }); #expect(p.map(\.count) == [n.0, n.1, n.2].filter { $0 > 0 })
            for (a, b) in zip(p, p.dropFirst()) { #expect(abs(b.x - a.x - a.width - 12) < 0.01) }
        }
    }
    /// 稿子里 4 个加 8 个是 117 和 231，两块里的柱隔得一样开
    @Test func 几块里的柱隔得一样开() {
        let p = CoreBoard.plan(kinds(4, 8), width: 360); #expect(abs(p[0].width - 117.2) < 0.01 && abs(p[1].width - 230.8) < 0.01)
        let step = p.map { ($0.width - 24 - 8) / CGFloat($0.count - 1) }; #expect(abs(step[0] - step[1]) < 0.01)
    }
    @Test func 核多了柱变窄() { #expect(CoreBoard.pillar(12) == 8); #expect(CoreBoard.pillar(16) == 8); #expect(CoreBoard.pillar(18) == 6); #expect(CoreBoard.pillar(32) == 4) }
    @Test func 忙一点点也看得见() { let s = CoreBoard.Cell.share; #expect(s(0) == 0); #expect(s(0.01) == 0.05); #expect(s(0.04) == 0.05); #expect(s(0.3) == 0.3); #expect(s(3) == 1); #expect(s(-1) == 0) }
    @Test func 停上去写哪个核_占用_温度() {
        let b = CoreBoard(width: 360, ink: ink); var c = cpu(4, 8); c.cores[5] = .init(kind: .performance, use: 34.4, temperature: 85.7); c.cores[6] = .init(kind: .performance, use: nil, temperature: nil); c.cores[7].temperature = 96; b.set(c); let all = cells(b)
        #expect(all.count == 12); #expect(all[0].tipText == "能效核 1\n占用 30%\n温度 50°"); #expect(all[5].tipText == "性能核 2\n占用 34%\n温度 86° 偏高"); #expect(all[6].tipText == "性能核 3\n占用 无法读取\n温度 无法读取"); #expect(all[7].tipText?.hasSuffix("96° 很高") == true)
        #expect(all[5].accessibilityLabel() == "性能核 2，占用 34%，温度 86° 偏高")
    }
    /// 设置里关掉了温度那一类：不提它，也不变色
    @Test func 关掉了温度() { let b = CoreBoard(width: 360, hasHeat: false, ink: ink); b.set(cpu(4, 4, heat: 99)); #expect(cells(b)[0].tipText == "能效核 1\n占用 30%") }
    @Test func 右上角_平均占用或者最热的() {
        var c = cpu(4, 0); c.cores[1].use = 90; c.cores[2].temperature = 71.6; c.cores[3].use = nil; #expect(CoreBoard.sum(c.cores, isHeat: false)?.text == "50%"); #expect(CoreBoard.sum(c.cores, isHeat: true)?.text == "72°")
        #expect(CoreBoard.sum(cpu(4, 0, use: nil, heat: nil).cores, isHeat: false) == nil); #expect(CoreBoard.sum([], isHeat: true) == nil)
    }
    /// 系统报的顺序不一定按种类排，画的时候照种类归到一起
    @Test func 顺序乱着也归得对() {
        let b = CoreBoard(width: 360, ink: ink); var c = CPU(); c.cores = [.init(kind: .performance, use: 10), .init(kind: .efficiency, use: 20), .init(kind: .performance, use: 30)]; b.set(c)
        #expect(cells(b).map { $0.tipText?.split(separator: "\n").prefix(2).joined(separator: " ") } == ["能效核 1 占用 20%", "性能核 1 占用 10%", "性能核 2 占用 30%"])
    }
    @Test func 核数变了重新排() { let b = CoreBoard(width: 360, ink: ink); b.set(cpu(4, 8)); b.set(cpu(2, 8)); #expect(cells(b).count == 10); b.set(cpu(0, 0)); #expect(cells(b).isEmpty) }
}
