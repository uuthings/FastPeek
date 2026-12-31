import AppKit
import Core
import Kit

/// 历史页的大图：曲线，或者一根根柱。右边标高低，下面标时刻，都从零画起；没有记录的地方当零，贴着底边走。
/// 鼠标停着写那一刻是多少、是谁；点一下、按住拖，或者用左右键，挑其中一刻。
final class HistoryChart: Box {
    static let width: CGFloat = 528, height: CGFloat = 220
    /// 图顶画在多高，柱从哪条线长起。曲线贴底走时比这条线高 2
    private static let top: CGFloat = 8, base: CGFloat = 196
    /// 挑了哪一刻
    var onPick: ((HistorySpan.Point) -> Void)?
    /// 点中了没有记录的一根柱，给的是那一格从哪开始
    var onVoid: ((Date) -> Void)?
    /// 那一刻占得最多的是谁。停上去才问
    var who: (Date) -> String = { _ in "" }

    /// 能停的一处：一刻，或者没有记录的一段
    private struct Stop {
        var x: CGFloat, y: CGFloat, point: HistorySpan.Point? = nil
        /// 没有记录的从哪到哪；柱是它那一格
        var room: ClosedRange<CGFloat>, cell = 0
        var gap = ""
    }
    private let ink: Ink, back = Box(width, height), front = Box(width, height), shade = Layer(), cross = Layer(), dot = Layer(), end = Shape(), ring = Layer(), tip: ChartTip
    /// 贴着底边走的曲线、没有记录的柱上的白圈，在多高
    private static let foot = base - 2
    private var wave: Wave?, posts: Posts?, words: [TextLine] = [], names: [(line: TextLine, x: CGFloat, name: Record.Name)] = []
    private(set) var record: Record?
    private var stops: [Stop] = [], room = width, high = 1.0, area: NSTrackingArea?
    /// 一分钟、一根柱各画在哪
    private var place: (HistorySpan.Point) -> CGPoint = { _ in .zero }
    /// 鼠标在哪；键盘挑到了第几处，也把小卡亮出来。void 是点中的那根没有记录的柱从哪开始
    private var mouse: CGFloat?, picked: HistorySpan.Point?, void: Date?, shown: Int?

    init(ink: Ink) {
        self.ink = ink; tip = ChartTip(ink); super.init(CGRect(x: 0, y: 0, width: Self.width, height: Self.height)); add(back, 0, 0); add(front, 0, 0)
        shade.backgroundColor = ink.isDark ? Ink.hex(0xFFFFFF, 0.1) : Ink.hex(0x111827, 0.085); shade.cornerRadius = 6; back.add(shade)
        end.path = CGPath(ellipseIn: CGRect(x: -5, y: -5, width: 10, height: 10), transform: nil); end.strokeColor = ink.paper; end.lineWidth = 2; cross.backgroundColor = ink.tick2
        for l in [dot, ring] { l.bounds = CGRect(x: 0, y: 0, width: 10, height: 10); l.cornerRadius = 5; l.borderWidth = 2 }; dot.borderColor = ink.paper; ring.borderColor = ink.ink; ring.backgroundColor = ink.paper
        front.add(end); for l in [cross, dot, ring] { front.add(l) }; front.add(tip, 0, 0); hide()
        setAccessibilityElement(true); setAccessibilityRole(.slider)
    }

    // MARK: 画

    func show(_ r: Record) {
        record = r; let q = r.reading; high = q.top(r.highest ?? 0); let marks = q.marks(high), font = Fonts.text(Size.note)
        for w in words { w.removeFromSuperlayer() }; words = []; names = []; wave?.removeFromSuperview(); posts?.removeFromSuperview(); wave = nil; posts = nil; back.layer!.sublayers?.filter { $0 !== shade }.forEach { $0.removeFromSuperlayer() }
        func wide(_ s: String) -> CGFloat { TextLine(s, font, ink.ink2).width }
        @discardableResult func write(_ s: String, _ x: CGFloat, _ y: CGFloat, _ a: TextLine.Anchor) -> TextLine { let l = back.add(TextLine(s, font, ink.ink2), x, y, a); words.append(l); return l }
        // 右边给刻度的字留多宽，照最宽的那个
        room = Self.width - max(36, (marks.map { wide($0.text) }.max() ?? 0).rounded(.up) + 12)
        let height: (Double) -> CGFloat
        if r.shape.isLine { height = curve(r, write, wide) } else { height = columns(r, write, wide) }
        let floor = Layer(); floor.backgroundColor = ink.track; floor.frame = CGRect(x: 0, y: Self.base, width: room, height: 1); back.add(floor)
        if let c = q.cuts { for (v, tone) in [(c.warn, ink.warnFill), (c.hot, ink.hotFill)] where v < high {
            let s = Shape(stroke: tone, 1), p = CGMutablePath(), y = height(v).rounded() + 0.5; p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: room, y: y)); s.path = p; s.lineDashPattern = [3, 4]; s.opacity = 0.55; back.add(s)
        } }
        for m in marks { write(m.text, Self.width, height(m.at) + 4, .right) }
        setAccessibilityLabel(q.name + L("，") + r.reach.name(now: r.now, calendar: r.calendar)); select(picked, void: void); track()
    }

    private func curve(_ r: Record, _ write: (String, CGFloat, CGFloat, TextLine.Anchor) -> TextLine, _ wide: @escaping (String) -> CGFloat) -> (Double) -> CGFloat {
        let all = r.points.compactMap(\.self), w = room, wave = Wave(width: w, height: 189, line: 2, cuts: r.reading.cuts, ink: ink); back.add(wave, 0, 7); self.wave = wave; stops = []; end.isHidden = true
        guard let first = all.first, let last = all.last else {
            // 以前有过，这一段里没有：贴着底边一条
            wave.set([], min: 0, max: high, head: .foot); let a = r.edges[0]
            stops = [Stop(x: w / 2, y: Self.foot, room: 0...w, gap: r.till(a, r.now.addingTimeInterval(60)))]; place = { _ in .zero }; _ = write(r.moment(a), 0, 216, .left); _ = write(L("现在"), w, 216, .right); return { 7 + wave.y($0) }
        }
        // 平时从头一条画到最后一条。看一整天的，从 0 点画到 24 点；今天的画到现在。
        // 最后一条离现在很远（暂停了、没开着），后面一截贴着底边走到现在
        let isHourly = r.shape == .hourly, from = r.axis?.start ?? first.time, isOpen = r.edges.last! > r.now, far = r.now.timeIntervalSince(last.time)
        let isStale = isOpen && far > Curve.brief && CGFloat(far) * w / CGFloat(r.now.timeIntervalSince(from)) >= Curve.thin, to = !isOpen ? r.axis?.end ?? last.time : isStale ? r.now : last.time
        let k = w / CGFloat(max(60, to.timeIntervalSince(from))), runs = Curve.runs(all, from: from, scale: k, low: r.reading.isLow, hourly: isHourly)
        var v: [Double?] = [], at: [Double] = []
        for (i, run) in runs.enumerated() {
            if i > 0 { v.append(nil); at.append(at.last!) }
            for s in run { v.append(s.point.value); at.append(Double(s.x / w)) }
        }
        // 看一整天的，两头没有记录的那两截和中间的一样贴着底边；只差一点点的平着接过去
        let isHead = r.axis != nil && (isHourly ? Curve.hour(first.time) > Curve.hour(from) : first.time.timeIntervalSince(from) > Curve.brief)
        let isTail = isStale || !isOpen && (isHourly ? Curve.hour(to) - Curve.hour(last.time) > 1 : to.timeIntervalSince(last.time) > Curve.brief)
        wave.set(v, at: at, min: 0, max: high, head: isHead ? .foot : r.axis == nil ? .none : .flat, tail: isTail ? .foot : isOpen ? .none : .flat)
        let y = { [high] (v: Double) in 7 + wave.y(min(v, high)) }; place = { CGPoint(x: CGFloat($0.time.timeIntervalSince(from)) * k, y: y($0.value)) }
        /// 从哪一刻到哪一刻没有记录，画在从哪到哪
        func gap(_ a: Date, _ b: Date, _ x: CGFloat, _ z: CGFloat) { let h = max(x, z); stops.append(Stop(x: (x + h) / 2, y: Self.foot, room: x...h, gap: r.till(a, b))) }
        /// 一条记录的那一分钟、那一小时，从哪开始、到哪过完
        func open(_ p: HistorySpan.Point) -> Date { isHourly ? Date(timeIntervalSince1970: Double(Curve.hour(p.time)) * 3600) : p.time }
        func shut(_ p: HistorySpan.Point) -> Date { open(p).addingTimeInterval(isHourly ? 3600 : 60) }
        if isHead { gap(from, open(first), 0, runs[0][0].x - 2) }
        for (i, run) in runs.enumerated() {
            if i > 0, let a = runs[i - 1].last { gap(shut(a.point), open(run[0].point), a.x + 2, run[0].x - 2) }
            stops += run.map { Stop(x: $0.x, y: y($0.point.value), point: $0.point, room: $0.x...$0.x) }
        }
        if isTail { gap(shut(last), isStale ? r.now.addingTimeInterval(60) : to, runs.last!.last!.x + 2, w) }
        if isOpen { end.isHidden = false; end.position = isStale ? CGPoint(x: w, y: Self.foot) : place(last); end.fillColor = isStale ? ink.accent : ink.fill(r.reading.level(last.value), ink.accent) }
        _ = write(r.moment(from), 0, 216, .left); _ = write(isOpen ? L("现在") : "24:00", w, 216, .right)
        for t in Curve.ticks(from: from, to: to, width: w, whole: r.axis != nil, now: r.now, calendar: r.calendar, wide: wide) { _ = write(t.text, t.x, 216, .center) }
        return y
    }

    private func columns(_ r: Record, _ write: (String, CGFloat, CGFloat, TextLine.Anchor) -> TextLine, _ wide: (String) -> CGFloat) -> (Double) -> CGFloat {
        let posts = Posts(width: room, height: Self.base - Self.top, cuts: r.reading.cuts, ink: ink); back.add(posts, 0, Self.top); self.posts = posts; end.isHidden = true
        // 五年以上一月一根的，一根只剩两点宽。照比例算会有粗有细，就都画成最窄的
        let gap: CGFloat = switch r.shape { case .months: r.points.count > 60 ? 1 : 0.36; case .weeks: 0.36; case .days: 0.42; default: 0.3 }; posts.set(r.points.map { $0?.value }, max: high, gap: gap, wide: 12)
        let y = { [high] (v: Double) in Self.top + posts.y(min(v, high)) }, slot = posts.slot; func edge(_ i: Int) -> CGFloat { CGFloat(i) * slot }
        place = { p in let i = max(0, (r.edges.dropLast().lastIndex { $0 <= p.time } ?? 0)); return CGPoint(x: posts.x(i), y: y(p.value)) }
        stops = r.points.indices.compactMap { i in r.points[i].map { Stop(x: posts.x(i), y: y($0.value), point: $0, room: edge(i)...edge(i + 1), cell: i) } }
            + r.gaps.map { Stop(x: (edge($0.lowerBound) + edge($0.upperBound)) / 2, y: Self.base - 24, room: edge($0.lowerBound)...edge($0.upperBound), gap: r.time($0)) }
        stops.sort { $0.x < $1.x }
        // 从左往右放，挨着前一个的不写。最后那个（今天、这周）一定写，挡着它的让开
        let spots = r.names.map { t in let half = wide(t.text) / 2; return (name: t, half: half, at: min(max((edge(t.from) + edge(t.from + t.span)) / 2, half - 2), room - half + 4)) }
        var free = -CGFloat.infinity
        for (i, s) in spots.enumerated() {
            let last = spots[spots.count - 1]; guard i == spots.count - 1 || s.at - s.half >= free && s.at + s.half + 4 <= last.at - last.half else { continue }
            free = s.at + s.half + 4; names.append((write(s.name.text, s.at, 216, .center), s.at, s.name))
        }
        return y
    }

    /// 白圈放在哪一刻，或者哪一根没有记录的柱底下。它那天的日期跟着加深
    func select(_ p: HistorySpan.Point?, void t: Date? = nil) {
        picked = p; void = p == nil ? t : nil; guard let r = record else { return }; let i = (p?.time ?? void).flatMap(r.cell)
        for t in names { let isOn = i.map { ($0 - t.name.from) >= 0 && $0 < t.name.from + t.name.span } ?? false; t.line.set(t.name.text, Fonts.text(Size.note, isOn ? .semibold : .regular), isOn ? ink.ink : ink.ink2); t.line.put(t.x, 216, .center) }
        ring.isHidden = true; setAccessibilityValue(L("没有记录"))
        if let p { ring.isHidden = false; ring.position = place(p); setAccessibilityValue(r.reading.style.show(p.value).text + L("，") + r.moment(p.time)) }
        else if void != nil, let i, let posts { ring.isHidden = false; ring.position = CGPoint(x: posts.x(i), y: Self.foot); setAccessibilityValue(L("没有记录") + L("，") + r.time(i..<i + 1)) }
    }

    // MARK: 停上去

    private func hide() { shown = nil; for l in [cross, dot, shade] { l.isHidden = true }; tip.isHidden = true }
    /// 停在没有记录的那段里就说那段，不然找最近的一处
    private func near(_ x: CGFloat) -> Int? { stops.firstIndex { $0.point == nil && $0.room.contains(x) } ?? stops.indices.filter { stops[$0].point != nil }.min { abs(stops[$0].x - x) < abs(stops[$1].x - x) } }
    private func track() { if let mouse, mouse <= room + 6, let i = near(mouse) { light(i, mouse) } else { hide() } }
    /// 亮出第几处的小卡。x 是鼠标在哪，没有记录的那段里竖线跟着它走
    private func light(_ i: Int, _ x: CGFloat? = nil) {
        guard let r = record else { return }; let s = stops[i], isLine = r.shape.isLine, at = s.point == nil && isLine ? min(max(x ?? s.x, s.room.lowerBound), s.room.upperBound) : s.x
        if shown != i || tip.isHidden { tip.show(words(s, r)) }; shown = i; tip.isHidden = false
        cross.isHidden = !isLine; dot.isHidden = !isLine; shade.isHidden = isLine; cross.frame = CGRect(x: at.rounded(), y: 0, width: 1, height: Self.base); dot.position = CGPoint(x: at, y: s.y)
        dot.backgroundColor = ink.fill(s.point.map { r.reading.level($0.value) } ?? .normal, ink.accent); shade.frame = CGRect(x: s.room.lowerBound, y: 0, width: s.room.upperBound - s.room.lowerBound, height: 200)
        let w = tip.frame.width, h = tip.frame.height; tip.setFrameOrigin(NSPoint(x: (at + 14 + w <= room ? at + 14 : max(0, at - 14 - w)).rounded(), y: min(max(s.y - h / 2, -6), max(-6, Self.base - h)).rounded()))
    }
    private func words(_ s: Stop, _ r: Record) -> [[TextLine.Run]] {
        let small = Fonts.text(Size.note), q = r.reading
        guard let p = s.point else { return [[.init(L("没有记录"), small, ink.ink)], [.init(s.gap, small, ink.ink2)]] }
        // 数很小时说是谁没有意思，过了图的一半才说
        let word = q.word(p.value), name = p.value > high / 2 ? who(p.time) : "", time = r.moment(p.time)
        var out: [[TextLine.Run]] = [[q.style.show(p.value)].runs(Size.row, ink.ink, ink) + (word.isEmpty ? [] : [.init(word, small, ink.text(q.level(p.value)), gap: 6)]), [.init([time, name].filter { !$0.isEmpty }.joined(separator: L("，")), small, ink.ink2)]]
        if !r.shape.isLine { out.append([.init(r.rest(s.cell), small, ink.ink2)]) }
        return out
    }
    /// 鼠标在从左数几点的地方。预览也用它
    func point(_ x: CGFloat?) { mouse = x; track() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas(); if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a
    }
    private func x(_ e: NSEvent) -> CGFloat { convert(e.locationInWindow, from: nil).x }
    override func mouseMoved(with e: NSEvent) { point(x(e)) }
    override func mouseEntered(with e: NSEvent) { point(x(e)) }
    override func mouseExited(with e: NSEvent) { point(nil) }

    // MARK: 挑一刻

    private func pick(_ e: NSEvent) { let x = min(max(x(e), 0), room); point(x); choose(x) }
    /// 点在从左数几点的地方。没有记录的柱也点得中；曲线上断开的那一截点不中
    func choose(_ x: CGFloat) {
        guard let r = record, let i = near(x) else { return }; if let p = stops[i].point { onPick?(p); return }
        if let posts { onVoid?(r.edges[min(max(Int(x / posts.slot), 0), r.points.count - 1)]) }
    }
    override func mouseDown(with e: NSEvent) { if x(e) <= room + 6 { pick(e) } }
    override func mouseDragged(with e: NSEvent) { pick(e) }
    override func mouseUp(with e: NSEvent) { if !bounds.contains(convert(e.locationInWindow, from: nil)) { point(nil) } }
    /// 往前往后走几处，没有记录的跳过去；一路没有到头，就往回找最近的
    private func step(_ d: Int) -> Bool {
        guard stops.contains(where: { $0.point != nil }) else { return false }; var here = picked.flatMap { p in stops.lastIndex { $0.point.map { $0.time <= p.time } ?? false } } ?? 0
        // 柱照现在在哪一根走起：从最高的几次里点的不一定是那根的顶，也可能停在没有记录的那根上
        if let t = picked?.time ?? void, let posts, let i = record?.cell(t) { here = stops.firstIndex { $0.room.contains(posts.x(i)) } ?? 0 }
        let to = min(max(here + d, 0), stops.count - 1), way = d > 0 ? 1 : -1
        func seek(_ i: Int, _ k: Int) -> Int? { var i = i; while stops.indices.contains(i) { if stops[i].point != nil { return i }; i += k }; return nil }
        guard let i = seek(to, way) ?? seek(to, -way) else { return false }; onPick?(stops[i].point!); light(i); return true
    }
    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled && stops.contains { $0.point != nil } }
    override func resignFirstResponder() -> Bool { if mouse == nil { hide() }; return super.resignFirstResponder() }
    override func keyDown(with e: NSEvent) {
        let many = e.modifierFlags.contains(.shift) ? 10 : 1
        switch e.keyCode {
        case 123, 125: _ = step(-many)
        case 124, 126: _ = step(many)
        case 116: _ = step(10)
        case 121: _ = step(-10)
        case 115: _ = step(-stops.count)
        case 119: _ = step(stops.count)
        default: super.keyDown(with: e)
        }
    }
    override func accessibilityPerformIncrement() -> Bool { step(1) }
    override func accessibilityPerformDecrement() -> Bool { step(-1) }
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: -6, dy: -6) }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: 8, yRadius: 8).fill() }
}

/// 停在图上时跟着走的小卡：两行或三行
private final class ChartTip: Box {
    private let plate: Plate; private var lines: [TextLine] = []
    init(_ ink: Ink) { plate = Plate(ink, ink.float, radius: 8, lift: .float, edge: ink.hair); super.init(.zero); add(plate) }
    func show(_ all: [[TextLine.Run]]) {
        lines.forEach { $0.removeFromSuperlayer() }; lines = zip(all, [CGFloat(20), 38, 57]).map { add(TextLine($0), 10, $1) }
        setFrameSize(NSSize(width: (lines.map(\.width).max() ?? 0).rounded(.up) + 20, height: all.count > 2 ? 68 : 50)); plate.frame = bounds
    }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
}
