import AppKit
import Core
import Kit

/// 机身图。底图只画一次，每秒只换变了的字和涂灰的高低；圈几秒算一次，温度没变就不算。
/// 和地图一样，线到字跟前断开、过了字再接上。
final class MapView: Box {
    static let width: CGFloat = 620
    var onPick: ((Part.ID) -> Void)?, onHover: ((Part.ID, Bool) -> Void)?

    private let plan: Plan, k: CGFloat, ink: Ink, colors: MapInk, runs: Runs
    private var base: [(shape: Shape, strokes: Strokes)] = []
    private let grid, edge: Shape, tanks: [(Plan.Tank, [Layer])], cord = Layer(), pick, ghost: Shape
    private let captions: [Caption], numbers: [TextLine]
    private var asides: [(caption: Caption, spot: Spot)] = []
    private var look: Look?, picked: Part.ID?, hovered: Part.ID?

    private var heat: Heat?, drawn: [Double?] = [], drawnAt = 0.0
    private var rings, old: RingSet
    /// 每个零件的折角会落在哪。圈上的度数避开它们，换着选、停上去时不会压上
    private let corners: [Hole]

    init(_ plan: Plan, ink: Ink) {
        self.plan = plan; self.ink = ink; colors = MapInk.of(ink); runs = Runs(ink: ink); k = Self.width / plan.size.width
        grid = Shape(stroke: colors.fine, 0.5); edge = Shape(stroke: colors.out, 1); pick = Shape(stroke: ink.accent, 2); ghost = Shape(stroke: ink.tick2, 2); for l in [pick, ghost] { l.lineCap = .round; l.opacity = 0 }
        captions = plan.labels.map(Caption.init); numbers = plan.cores.map { _ in TextLine() }; rings = RingSet(ink, colors); old = RingSet(ink, colors)
        let k = k; corners = plan.places.values.joined().flatMap { Nooks.holes(Self.around($0, k)) }; tanks = plan.tanks.map { t in (t, t.boxes.map { b in let l = Layer(); l.anchorPoint = CGPoint(x: 0, y: 1); l.position = CGPoint(x: b.minX * k, y: b.maxY * k); l.bounds.size = CGSize(width: b.width * k, height: 0); return l }) }
        super.init(CGRect(x: 0, y: 0, width: Self.width, height: (plan.size.height * k).rounded()))

        for (_, layers) in tanks { layers.forEach { add($0) } }
        for w in Plan.Weight.allCases { if let p = plan.lines[w] { draw(w, p) } }
        add(grid); add(old.layer); add(rings.layer); sharpen(old.layer); sharpen(rings.layer)
        add(edge); fit()
        if let c = plan.cord {
            let line = Shape(stroke: colors.out, 1.5), plug = Shape(stroke: colors.out, 1); line.path = c.line.scaled(k); plug.path = c.plug.scaled(k); plug.fillColor = ink.paper
            cord.addSublayer(line); cord.addSublayer(plug); add(cord); sharpen(cord)
        }
        for w in plan.words { add(TextLine(w.text, Fonts.text(Size.note), ink.ink2), w.at.x * k, w.at.y * k, w.anchor) }
        for c in captions { c.rows.forEach { add($0.line) } }
        for n in numbers { add(n) }
        add(ghost); add(pick)
        func spot(_ id: Part.ID, _ b: CGRect) -> Spot { let s = Spot(b, label: "") { [weak self] in self?.onPick?(id) }; s.onHover = { [weak self] in self?.onHover?(id, $0) }; addSubview(s); return s }
        for (id, boxes) in plan.places { for b in boxes { _ = spot(id, b.scaled(k)) } }
        // 字写在零件外面的（内存、硬盘、无线网卡、雷雳口），点字也算点它
        asides = captions.filter { c in !(plan.places[c.part.id] ?? []).contains { $0.contains(CGPoint(x: c.label.x, y: c.label.y)) } }.map { ($0, spot($0.part.id, .zero)) }
        if !plan.sources.isEmpty { heat = Heat(size: plan.size, conduct: plan.conduct, spots: plan.sources.map { .init(box: $0.box, round: $0.round) }) }
        // 读屏软件从旁边的零件表读每个零件，图只念一句
        setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel(L("机身平面图")); setAccessibilityChildren([])
    }
    /// 图上能点的一块。用键盘走零件表，图上的不再占 Tab 键
    private final class Spot: Press { override var acceptsFirstResponder: Bool { false }; override func isAccessibilityElement() -> Bool { false } }

    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); fit() }
    /// 外框是图上最重的线。1 倍屏上，压着整点的 1 点线会糊成两列浅灰，往里挪半点，正好占一列
    private func fit() {
        let p = plan.outline.scaled(k); guard Box.forcedScale ?? window?.backingScaleFactor ?? 2 < 1.5 else { edge.path = p; return }
        let b = p.boundingBoxOfPath; func half(_ v: CGFloat) -> CGFloat { (v - 0.01).rounded(.down) + 0.5 }
        var t = CGAffineTransform(a: (half(b.maxX) - 0.5) / b.maxX, b: 0, c: 0, d: (half(b.maxY) - 0.5) / b.maxY, tx: 0.5, ty: 0.5); edge.path = p.copy(using: &t)
    }

    private func draw(_ w: Plan.Weight, _ path: CGPath) {
        let s: Shape, p = path.scaled(k)
        switch w {
        case .fine: s = Shape(stroke: colors.fine, 0.5)
        case .part, .hidden: s = Shape(stroke: colors.part, 0.75)
        case .main: s = Shape(stroke: colors.main, 0.75)
        case .hole: s = Shape(stroke: colors.part, 1); s.lineCap = .round; s.lineDashPattern = [0, NSNumber(value: Double(1.5 * k))]
        }
        s.lineJoin = .round; add(s); s.path = p
        // 虚线先切成一段段，挖掉写字的地方以后，剩下的线段才不会挪位置。喇叭那里没有字，不用挖
        if w != .hole { base.append((s, Strokes(w == .hidden ? p.copy(dashingWithPhase: 0, lengths: [2.5, 2.5]) : p))) }
    }

    // MARK: 每秒一次

    func show(_ now: Snapshot, look: Look, pick id: Part.ID, hover: Part.ID?) {
        var s = now; s.cpu.cores = s.cpu.inOrder
        let turned = look != self.look, first = self.look == nil; self.look = look
        for (tank, layers) in tanks {
            let on = tank.always || look == .use, v = on ? tank.read(s) : nil
            for (l, b) in zip(layers, tank.boxes) {
                if turned { l.backgroundColor = look == .use ? colors.level : colors.lake }
                let whole = tank.span ?? b.minY...b.maxY, top = whole.upperBound - (whole.upperBound - whole.lowerBound) * CGFloat(min(100, max(0, v ?? 0))) / 100, h = max(0, b.maxY - max(b.minY, top)) * k
                l.cornerRadius = h >= b.height * k ? k : 0
                if abs(l.bounds.height - h) > 0.4 || h == 0 && l.bounds.height > 0 { if first { l.bounds.size.height = h } else { Motion.set(l, "bounds.size.height", to: h) } }
            }
        }
        var moved = false
        for c in captions { if turned { c.forget() }; moved = c.set(rows(c, s), k) || moved }
        if moved { cut() }
        for (i, n) in numbers.enumerated() {
            let core = s.cpu.cores.indices.contains(i) ? s.cpu.cores[i] : nil, b = plan.cores[i]
            n.set(look == .use ? runs.amount(core?.use.map { Amount(String(Int($0.rounded())), "%") } ?? Snapshot.unknown, Size.row) : runs.degrees(core?.temperature, Size.row, .of(temperature: core?.temperature?.rounded()))); n.put(b.midX * k, b.midY * k + 5, .center)
        }
        cord.isHidden = s.battery.map { $0.state == .unplugged } ?? true

        // 鼠标停着的零件，套的是灰的折角，点了才变蓝
        let faint = hover == id ? nil : hover
        if id != picked { move(pick, to: id, 0.3); picked = id; moved = true }
        if faint != hovered { move(ghost, to: faint, 0.2); hovered = faint }
        ring(s, again: moved || turned, first: first)
    }
    /// 折角挪到这个零件上。图上没有的（只画了芯片的机型，选了电池）就淡出去
    private func move(_ mark: Shape, to id: Part.ID?, _ time: Double) {
        let b = id.map(boxes) ?? []; guard !b.isEmpty else { return Motion.set(mark, "opacity", to: Float(0), 0.15) }
        // 只有一块的零件画两遍，路径的点数都一样，从一个零件挪到另一个才走得顺
        let path = Nooks.path(b.count == 1 ? b + b : b)
        if mark.opacity == 0 { mark.path = path } else { Motion.set(mark, "path", to: path, time) }
        Motion.set(mark, "opacity", to: Float(1), 0.15)
    }
    /// 折角套在零件外面 6 个像素
    private static func around(_ b: CGRect, _ k: CGFloat) -> CGRect { b.scaled(k).insetBy(dx: -6, dy: -6) }
    private func boxes(_ id: Part.ID) -> [CGRect] { (plan.places[id] ?? []).map { Self.around($0, k) } }

    /// 字挪了地方：底图给它让开，能点的地方也跟着挪
    private func cut() {
        var holes: [CGRect] = []
        for c in captions { switch c.label.cut { case .text: holes += c.holes; case .box(let b): holes += c.holes + [b.scaled(k)]; case .none: break } }
        for (shape, strokes) in base { shape.path = strokes.cut(holes) }
        for (c, s) in asides { s.frame = c.holes.reduce(c.holes.first ?? .zero) { $0.union($1) } }
        guard let g = plan.grid else { return }
        let w = g.box.width / CGFloat(g.columns), h = g.box.height / CGFloat(g.rows), path = CGMutablePath()
        var hidden = Int((((captions.first { $0.label.part == .gpu }?.width ?? 0) + 4) / k / w).rounded(.up))
        if (g.columns - hidden) % 2 != 0 { hidden += 1 }
        let gap = (g.columns - hidden) / 2..<(g.columns + hidden) / 2
        for i in 0..<g.columns where !gap.contains(i) { for j in 0..<g.rows { path.addPath(Pen.rounded(CGRect(g.box.minX + CGFloat(i) * w, g.box.minY + CGFloat(j) * h, w, h).insetBy(dx: g.inset, dy: g.inset), g.radius)) } }
        grid.path = path.scaled(k)
    }

    // MARK: 等温线

    /// 圈跟着温度走。温度最快 3 秒推一次，而且要有一处变了 1.5° 以上；again 是字挪了地方、换了选中的零件，圈要马上让开
    private func ring(_ s: Snapshot, again: Bool, first: Bool) {
        guard heat != nil else { return }
        guard look == .temperature else { if rings.layer.opacity > 0 { Motion.set(rings.layer, "opacity", to: Float(0), 0.2) }; return }
        // 离谱的读数不拿去推，不然要画上百圈
        let temps = plan.sources.map { $0.read(s).flatMap { (-40...150).contains($0) ? $0 : nil } }, now = CACurrentMediaTime()
        // 窗口是打开以后才开始读的，头一回画的时候往往还没有数；读到了马上画，不等 3 秒
        let moved = drawn.contains { $0 != nil } ? now - drawnAt >= 3 && zip(temps, drawn).contains { a, b in (a == nil) != (b == nil) || abs((a ?? 0) - (b ?? 0)) >= 1.5 } : temps.contains { $0 != nil }
        guard again || moved else { return }
        if moved {
            // 推一遍要几千万条指令，是这页最费的。变得不多时，接着上次的推一半就够
            let most = zip(temps, drawn).map { a, b in abs((a ?? 0) - (b ?? 0)) }.max() ?? .infinity
            heat!.solve(temps, passes: most < 5 ? 60 : 120); drawn = temps
            // 打开时画的是别的页留下的旧数，新的一到就重推，不等 3 秒：不然零件上写着 101°，圈还是七十来度的
            drawnAt = first ? 0 : now
        }
        // 选中的折角也要让开
        let holes = captions.flatMap { $0.holes.map { Hole($0) } } + (picked.map(boxes) ?? []).flatMap(Nooks.holes)
        let set = drawn.contains { $0 != nil } ? Rings(heat!, scale: k, holes: holes, corners: corners, outline: Hole(CGRect(origin: .zero, size: bounds.size), radius: plan.corner * k), centre: CGPoint(x: plan.centre.x * k, y: plan.centre.y * k), few: plan.few, many: plan.many, width: RingSet.width) : nil
        // 温度变了，新的淡进来、旧的慢一点淡出去。只是要让开，圈还是那些圈，原地重画；要是也淡一遍，看着像闪了一下
        if moved, rings.layer.opacity > 0 { swap(&rings, &old); Motion.set(old.layer, "opacity", to: Float(0), 0.6) }
        rings.show(set); sharpen(rings.layer)
        if rings.layer.opacity < 1 { Motion.set(rings.layer, "opacity", to: Float(1), first ? 0 : 0.25) }
    }
    /// 自己套了一层的图层，清晰度也要跟着屏幕
    private func sharpen(_ l: CALayer) { let s = l.superlayer?.contentsScale ?? 2; for x in l.sublayers ?? [] { x.contentsScale = Box.forcedScale ?? window?.backingScaleFactor ?? s } }

    // MARK: 图上的字

    /// 每个零件写哪几行：离上一行多远，和一截截的字。看温度时大数是温度、小数是占用，看占用时倒过来；只有正在看的那样到了线变色
    private func rows(_ caption: Caption, _ s: Snapshot) -> [(CGFloat, [TextLine.Run])] {
        let use = look == .use, r = runs, one = caption.part, temp = one.temperature?(s), share = one.use?(s) ?? Snapshot.unknown, l = one.level(s), warmth = use ? .normal : one.warmth(s)
        func big(_ size: CGFloat = Size.head) -> [TextLine.Run] { use ? r.amount(share, size, l) : r.degrees(temp, size, warmth) }
        func small(_ word: String = L("占用 ")) -> [TextLine.Run] { use ? [r.word(L("温度 "))] + r.degrees(temp, Size.row) : [r.word(word)] + r.amount(share, Size.row) }
        func head(_ size: CGFloat = Size.head) -> [TextLine.Run] { [r.word(one.name + " ")] + (one.temperature == nil ? r.amount(share, size, use ? l : .normal) : big(size)) }
        switch (one.id, caption.label.rows) {
        case (_, .head): return [(0, head(caption.label.size))]
        case (_, .tail): return [(0, small())]
        case (_, .side(let p)):
            // 没接东西就空着；小到写出来是 0 的，也当没接
            let watts = Part.Side.supply(p, s).map(Format.watts)
            return [(0, watts.map { $0.number == "0" ? [] : r.amount($0, Size.row) } ?? [])]
        case (.gpu, _): return [(0, head()), (18, small())]
        case (.cpu, _):
            // 读不到时只有一道短横，往上提到两行中间
            let number = big(Size.big), lift: CGFloat = number[0].text == Snapshot.unknown.number ? 8 : 0
            return [(0, [r.word(one.name)]), (39 - lift, number), (21 + lift, small())]
        case (.memory, _):
            // 压力只写两个字，芯片上放不下更多。旁边有话，数就不变色
            let word = s.memory.pressure.map { [L("正常"), L("偏紧"), L("紧张")][$0.rawValue] } ?? Snapshot.unknown.number
            return [(0, [r.word(one.name)]), (21, r.amount(share, Size.head)), (18, [r.word(word, l == .normal ? nil : use ? ink.text(l) : ink.ink)])]
        case (.disk, _): return [(0, head()), (18, small(L("已用 "))), (17, [r.word(L("剩余 "))] + r.amount(s[.diskFree], Size.row))]
        case (.wifi, _): return [(0, [r.word(one.name + " ")] + r.degrees(temp, use ? Size.row : Size.head, warmth)), (18, [r.word("↓ ")] + r.amount(s[.down], Size.row)), (17, [r.word("↑ ")] + r.amount(s[.up], Size.row))]
        case (.battery, _): return [(0, head()), (20, (use ? r.degrees(temp, Size.row) : r.amount(share, Size.row)) + (s.batteryNow.map { [r.word(L("，%@", $0))] } ?? []))]
        case (.fan, _): return [(1, r.degrees(temp, Size.head, warmth)), (15, r.amount(share, Size.body))]
        case (.sink, _): return [(0, [r.word(one.name + " ")] + r.degrees(temp, Size.head, warmth))]
        default: return [(0, head())]
        }
    }
}

/// 图上的一处字：几行，和它们占了哪几块地方
private final class Caption {
    let label: Plan.Label, part: Part
    private(set) var rows: [LiveLine], holes: [CGRect] = []
    init(_ label: Plan.Label) { self.label = label; part = Part.make(label.part, fans: 2); rows = (0..<(label.rows == .all ? 3 : 1)).map { _ in LiveLine() } }
    var width: CGFloat { rows.map(\.line.width).max() ?? 0 }
    func forget() { rows.forEach { $0.forget() } }

    /// 返回要不要重新给它让地方
    func set(_ new: [(CGFloat, [TextLine.Run])], _ k: CGFloat) -> Bool {
        var y = label.y * k, last: CGFloat?, now: [CGRect] = []; let x = label.x * k
        for ((dy, runs), row) in zip(new, rows) {
            y += dy; row.set(runs); row.line.put(x, y, label.anchor); if runs.isEmpty { continue }
            let w = row.line.width, size = runs.map(\.font.pointSize).max() ?? 13, left = label.anchor == .center ? x - w / 2 : label.anchor == .right ? x - w : x
            // 数字没有往下伸的笔画，大字底下可以贴近些；最大的字是数，上面也能贴近些
            let digits = runs.allSatisfy { $0.font.pointSize < size || $0.font == Fonts.number(size) }, top = min(y - size * (digits ? 0.74 : 0.88) - 1.6, last ?? .infinity), bottom = y + (size >= 20 ? 2 : 3); last = y + 3
            // 特大的度数，右边那个圈底下是空的，线可以伸进来
            let tail = size > 24 && runs.last?.text == "°" ? ("°" as NSString).size(withAttributes: [.font: Fonts.number(size)]).width : 0
            now.append(CGRect(left - label.gap, top, w + 2 * label.gap - (tail > 0 ? tail + 4 : 0), bottom - top)); if tail > 0 { now.append(CGRect(left + w - tail, top, tail, size * 0.46)) }
        }
        // 窄了一两个字先不管，旁边的线不跟着接回来又断开
        if now.count == holes.count, zip(now, holes).allSatisfy({ $1.insetBy(dx: -0.6, dy: -0.6).contains($0) && $1.width - $0.width < 16 }) { return false }
        holes = now; return true
    }
}

/// 一套圈：平时两档深浅，偏热、很热各一种颜色，加上圈上的几个度数。有两套，换的时候一套淡出一套淡入
private final class RingSet {
    let layer = Layer()
    private let ink: Ink, plain, bold, warm, hot: Shape
    private var marks: [RingText] = []
    init(_ ink: Ink, _ c: MapInk) {
        self.ink = ink; plain = Shape(stroke: c.ring, 0.8); bold = Shape(stroke: c.ring20, 1.1); warm = Shape(stroke: ink.warnFill, 1.1); hot = Shape(stroke: ink.hotFill, 1.3)
        layer.opacity = 0; for s in [plain, bold, warm, hot] { s.lineJoin = .round; layer.addSublayer(s) }
    }
    static func text(_ degrees: Int, _ color: CGColor) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: Format.degree(Double(degrees)).text, attributes: [.font: Fonts.number(Size.note), NSAttributedString.Key(kCTForegroundColorAttributeName as String): color])) }
    static func width(_ degrees: Int) -> CGFloat { CGFloat(CTLineGetTypographicBounds(text(degrees, Ink.light.ink), nil, nil, nil)) }

    func show(_ r: Rings?) {
        let paths = [plain, bold, warm, hot].map { _ in CGMutablePath() }
        for (d, p) in r?.paths ?? [] { let l = Level.of(temperature: Double(d)); paths[l == .hot ? 3 : l == .warn ? 2 : d % 20 == 0 ? 1 : 0].addPath(p) }
        for (s, p) in zip([plain, bold, warm, hot], paths) { s.path = p }
        marks.forEach { $0.removeFromSuperlayer() }
        marks = (r?.marks ?? []).map { m in let t = RingText(Self.text(m.degrees, ink.text(.of(temperature: Double(m.degrees)))), at: m.at, degrees: m.angle); layer.addSublayer(t); return t }
    }
}

/// 圈上的度数，顺着线斜写。直接斜着画，不靠转图层，字才不虚
private nonisolated final class RingText: Layer {
    private let line: CTLine, angle: CGFloat, centre: CGPoint
    init(_ line: CTLine, at: CGPoint, degrees: Double) {
        self.line = line; angle = degrees * .pi / 180
        let corner = CGPoint(x: (at.x - 18).rounded(.down), y: (at.y - 18).rounded(.down)); centre = CGPoint(x: at.x - corner.x, y: at.y - corner.y)
        super.init(); frame = CGRect(origin: corner, size: CGSize(width: 37, height: 37)); setNeedsDisplay()
    }
    override init(layer: Any) { let o = layer as! RingText; line = o.line; angle = o.angle; centre = o.centre; super.init(layer: layer) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override func draw(in ctx: CGContext) {
        ctx.textMatrix = .identity; ctx.setShouldSmoothFonts(false)
        if contentsAreFlipped() { ctx.translateBy(x: 0, y: bounds.height); ctx.scaleBy(x: 1, y: -1) }
        // 画布这时是从下往上算的，角度反过来
        ctx.translateBy(x: centre.x, y: bounds.height - centre.y); ctx.rotate(by: -angle)
        ctx.textPosition = CGPoint(x: -CTLineGetTypographicBounds(line, nil, nil, nil) / 2, y: -4); CTLineDraw(line, ctx)
    }
}

/// 选中的记号：四个角各一个小折角
enum Nooks {
    static func path(_ boxes: [CGRect]) -> CGPath {
        let p = CGMutablePath(), a: CGFloat = 8
        for b in boxes { for (x, y, dx, dy) in [(b.minX, b.minY, a, a), (b.maxX, b.minY, -a, a), (b.maxX, b.maxY, -a, -a), (b.minX, b.maxY, a, -a)] {
            p.move(to: CGPoint(x: x + dx, y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + dy))
        } }
        return p
    }
    /// 四个折角各占一小块地方
    static func holes(_ b: CGRect) -> [Hole] { [b.minX + 4, b.maxX - 4].flatMap { x in [b.minY + 4, b.maxY - 4].map { Hole(CGPoint(x: x, y: $0), 6.5, 6.5) } } }
}
