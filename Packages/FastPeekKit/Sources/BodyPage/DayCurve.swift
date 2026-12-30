import AppKit
import Core
import Kit

/// 选中的零件今天的曲线：从头一条记录到现在，画法和历史页的大图一样，从零画起、过线换颜色。一分钟才换一次，平时不重画。
final class DayCurve: Box {
    static let width: CGFloat = 292
    /// 图从多高开始；图里面，顶、底边、横轴的字各在多高
    private static let top: CGFloat = 40, base: CGFloat = 80, foot: CGFloat = 100
    /// 点了“看历史”，去看哪一项。没接上时不显示这个按钮
    var onHistory: ((Metric) -> Void)? { didSet { more.isHidden = onHistory == nil } }

    private let ink: Ink, title = TextLine(), best = TextLine(), plot: Plot, none: Empty
    private lazy var more = More(ink) { [weak self] in if let self, let metric { onHistory?(metric) } }
    private var metric: Metric?
    /// 画的是哪个零件、哪一样、到几点、有几条、是不是别的盘，一样就不重画
    private var drawn: (Part.ID, String, Date, Int, Bool)?

    init(ink: Ink) {
        self.ink = ink; plot = Plot(ink: ink); none = Empty(L("没有记录"), L("一两分钟后显示曲线"), icon: .history, width: Self.width, ink: ink)
        super.init(CGRect(x: 0, y: 0, width: Self.width, height: 160))
        add(title, 0, 32.5); add(best, 0, 32.5); add(plot, 0, Self.top); add(none, 0, Self.top); more.isHidden = true; add(more, Self.width + 6 - more.frame.width, 16)
    }

    func show(_ part: Part, look: Look, _ feed: Feed) {
        // 雷雳口没有曲线
        let c = part.curve(look); isHidden = c == nil; guard let c else { return }
        // 历史里的读写记的是外面放的那块盘，不是里面这块时没得画
        let disk = feed.now.disk, isOther = c.metric == .disk && disk.main?.path != disk.system?.path
        let day = feed.day, key = (part.id, c.name, day.end, day.curves[c.metric]?.count ?? 0, isOther)
        if let drawn, drawn == key { return }
        drawn = key; metric = c.metric

        let points = isOther ? [] : Graphs.points(day, c.metric, step: Double(4 / (Self.width - 40)), last: feed.now[c.metric], low: c.isLow), known = points.filter { $0.value != nil }
        let end = known.max { c.isLow ? $0.value! > $1.value! : $0.value! <= $1.value! }, isEmpty = known.count < 2
        let says = isEmpty ? "" : end.map { c.isLow ? L("最低 %@，%@", c.show($0.value!).text, Format.clock($0.time)) : L("最高 %@，%@", c.show($0.value!).text, Format.clock($0.time)) } ?? ""
        title.set(L("今天的%@", c.name), Fonts.text(Size.body, .semibold), ink.ink)
        // 英文的标题长，几点那半句写不下就不写，不写半截
        let x = ceil(title.width) + 8, room = more.frame.minX - x, font = Fonts.text(Size.note), brief = isEmpty ? "" : end.map { c.isLow ? L("最低 %@", c.show($0.value!).text) : L("最高 %@", c.show($0.value!).text) } ?? ""
        best.set(TextLine(says, font, ink.ink2).width > room ? brief : says, font, ink.ink2, limit: room); best.put(x, 32.5)
        plot.isHidden = isEmpty; none.isHidden = !isEmpty; if !isEmpty { plot.show(points, c) }
        plot.setAccessibilityLabel(L("%@今天的%@", part.name, c.name) + L("，") + says)
    }

    /// “看历史 ›”：没有底，箭头跟在字后面
    private final class More: Press {
        init(_ ink: Ink, press: @escaping () -> Void) {
            let word = L("查看历史"), font = Fonts.text(Size.body, .medium), line = TextLine(word, font, ink.ink2), next = Glyph(.next, 14, 1.5, ink.ink2), w = ceil(line.width)
            super.init(CGRect(x: 0, y: 0, width: w + 32, height: 24), label: word, press: press)
            shade(ink.ink, radius: 8); add(line, 10, 16.5); add(next, w + 12, 5); onHover = { let c = $0 ? ink.ink : ink.ink2; line.set(word, font, c); next.color = c }
        }
    }

    // MARK: 图

    /// 曲线、右边的刻度、下面的时刻，和停上去的那张小卡
    private final class Plot: Box {
        private let ink: Ink, back = Box(DayCurve.width, 104), front = Box(DayCurve.width, 104), cross = Layer(), dot = Layer(), end = Shape(), tip: Tip
        private var stops: [(x: CGFloat, y: CGFloat, point: Sample)] = [], gaps: [(ClosedRange<CGFloat>, String)] = [], room = DayCurve.width, curve: Part.Curve?, mouse: CGFloat?, area: NSTrackingArea?

        init(ink: Ink) {
            self.ink = ink; tip = Tip(ink); super.init(CGRect(x: 0, y: 0, width: DayCurve.width, height: 104)); add(back, 0, 0); add(front, 0, 0)
            end.path = CGPath(ellipseIn: CGRect(x: -5, y: -5, width: 10, height: 10), transform: nil); end.strokeColor = ink.paper; end.lineWidth = 2; cross.backgroundColor = ink.tick2
            dot.bounds = CGRect(x: 0, y: 0, width: 10, height: 10); dot.cornerRadius = 5; dot.borderWidth = 2; dot.borderColor = ink.paper
            for l in [end, cross, dot] { front.add(l) }; front.add(tip, 0, 0); track(); setAccessibilityElement(true); setAccessibilityRole(.image)
        }

        func show(_ points: [Sample], _ c: Part.Curve) {
            curve = c; back.subviews.forEach { $0.removeFromSuperview() }; back.layer!.sublayers?.forEach { $0.removeFromSuperlayer() }
            let known = points.filter { $0.value != nil }, from = known[0].time, to = known.last!.time, most = known.compactMap(\.value).max()!, (high, marks) = c.top(most), font = Fonts.text(Size.note)
            func wide(_ s: String) -> CGFloat { TextLine(s, font, ink.ink2).width }
            func write(_ s: String, _ x: CGFloat, _ y: CGFloat, _ a: TextLine.Anchor) { back.add(TextLine(s, font, ink.ink2), x, y, a) }
            // 右边给刻度的字留多宽，照最宽的那个
            let w = DayCurve.width - max(40, (marks.map { wide($0.text) }.max() ?? 0).rounded(.up) + 6), k = w / CGFloat(max(60, to.timeIntervalSince(from))); room = w
            let wave = back.add(Wave(width: w, height: DayCurve.base - 7, line: 2, cuts: c.cuts, ink: ink), 0, 7), x = { (t: Date) in CGFloat(t.timeIntervalSince(from)) * k }
            wave.set(points.map(\.value), at: points.map { $0.value == nil ? 0 : Double(x($0.time) / w) }, min: 0, max: high); let y = { (v: Double) in 7 + wave.y(v) }
            stops = known.map { (x($0.time), y($0.value!), $0) }
            // 不到 6 个像素的空档，曲线直接连了过去，不单说
            gaps = points.indices.filter { points[$0].value == nil && $0 > 0 && $0 + 1 < points.count }.map { (points[$0 - 1].time, points[$0 + 1].time) }.filter { x($1) - x($0) >= 6 }.map { (x($0) + 2...x($1) - 2, L("%@ 到 %@", Format.clock($0), Format.clock($1))) }
            let floor = Layer(); floor.backgroundColor = ink.track; floor.frame = CGRect(x: 0, y: DayCurve.base, width: w, height: 1); back.add(floor)
            if let l = c.cuts { for (v, tone) in [(l.warn, ink.warnFill), (l.hot, ink.hotFill)] where v < high {
                let s = Shape(stroke: tone, 1), p = CGMutablePath(), at = y(v).rounded() + 0.5; p.move(to: CGPoint(x: 0, y: at)); p.addLine(to: CGPoint(x: w, y: at)); s.path = p; s.lineDashPattern = [3, 4]; s.opacity = 0.55; back.add(s)
            } }
            for m in marks { write(m.text, DayCurve.width, y(m.at) + 4, .right) }
            write(Format.clock(from), 0, DayCurve.foot, .left); write(L("现在"), w, DayCurve.foot, .right)
            for t in DayCurve.ticks(from: from, to: to, width: w, wide: wide) { write(t.text, t.x, DayCurve.foot, .center) }
            let last = stops.last!; end.position = CGPoint(x: last.x, y: last.y); end.fillColor = ink.fill(c.level(last.point.value!), ink.accent); track()
        }

        // MARK: 停上去

        private func track() {
            let on = mouse.map { $0 <= room + 6 } ?? false && !stops.isEmpty; for l in [cross, dot] { l.isHidden = !on }; tip.isHidden = !on; guard on, let mouse, let c = curve else { return }
            // 停在没有记录的那段里就说那段，不然找最近的一刻
            let small = Fonts.text(Size.note); var at = CGPoint(x: mouse, y: DayCurve.base - 2), l = Level.normal
            if let g = gaps.first(where: { $0.0.contains(mouse) }) { tip.show([[.init(L("没有记录"), small, ink.ink)], [.init(g.1, small, ink.ink2)]]) } else {
                let s = stops.min { abs($0.x - mouse) < abs($1.x - mouse) }!, v = s.point.value!; at = CGPoint(x: s.x, y: s.y); l = c.level(v)
                tip.show([c.show(v).runs(Size.row, ink) + (l > .normal ? [.init(c.words[l.rawValue - 1], small, ink.text(l), gap: 6)] : []), [.init(L("今天 %@", Format.clock(s.point.time)), small, ink.ink2)]])
            }
            cross.frame = CGRect(x: at.x.rounded(), y: 0, width: 1, height: DayCurve.base); dot.position = at; dot.backgroundColor = ink.fill(l, ink.accent)
            let size = tip.frame.size; tip.setFrameOrigin(NSPoint(x: (at.x + 14 + size.width <= room ? at.x + 14 : max(0, at.x - 14 - size.width)).rounded(), y: min(max(at.y - size.height / 2, -6), DayCurve.base - size.height).rounded()))
        }
        /// 鼠标在从左数几点的地方。预览也用它
        func point(_ x: CGFloat?) { mouse = x.map { max(0, $0) }; track() }
        override func updateTrackingAreas() {
            super.updateTrackingAreas(); if let area { removeTrackingArea(area) }
            let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a
        }
        override func mouseMoved(with e: NSEvent) { point(convert(e.locationInWindow, from: nil).x) }
        override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
        override func mouseExited(with e: NSEvent) { point(nil) }
    }
    /// 预览用：停在从左数几点的地方
    func point(_ x: CGFloat?) { plot.point(x) }

    /// 停在图上时跟着走的小卡：多少，什么时候
    private final class Tip: Box {
        private let plate: Plate, lines = [TextLine(), TextLine()]
        init(_ ink: Ink) { plate = Plate(ink, ink.float, radius: 8, lift: .float, edge: ink.hair); super.init(.zero); add(plate); add(lines[0], 10, 20); add(lines[1], 10, 38) }
        func show(_ all: [[TextLine.Run]]) { for (l, r) in zip(lines, all) { l.set(r) }; setFrameSize(NSSize(width: (lines.map(\.width).max() ?? 0).rounded(.up) + 20, height: 50)); plate.frame = bounds }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
    }

    /// 横轴上的时刻：落在整点上，隔得放得下，离两头也别太近。wide 量一段字有多宽
    static func ticks(from a: Date, to b: Date, width w: CGFloat, calendar c: Calendar = .current, wide: (String) -> CGFloat) -> [(x: CGFloat, text: String)] {
        let k = w / CGFloat(max(60, b.timeIntervalSince(a))), step = [5, 10, 15, 30, 60, 120, 180, 240, 360, 720].first { CGFloat($0) * 60 * k >= 72 } ?? 1440, last = w - wide(L("现在")) - 16
        var out: [(x: CGFloat, text: String)] = [], edge = wide(Format.clock(a, calendar: c)) + 16, t = c.startOfDay(for: a)
        while t < b {
            let text = Format.clock(t, calendar: c), x = CGFloat(t.timeIntervalSince(a)) * k, half = wide(text) / 2
            if t > a, x - half >= edge, x + half <= last { out.append((x, text)); edge = x + half + 10 }
            t.addTimeInterval(Double(step) * 60)
        }
        return out
    }
}
