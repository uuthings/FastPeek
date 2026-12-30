import AppKit
import Core
import Kit

// 选择卡里的图：一整块屏幕、一截菜单栏、软件自己的窗口。都是一笔一笔画的图层，坐标照定稿的部件样板，跟着卡片的宽放大缩小。

/// 一张图。坐标照稿子那么大写，画的时候乘上倍数
class Picture: Box {
    private let k: CGFloat, sheet = Layer()
    init(_ width: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        k = width / w; super.init(CGRect(x: 0, y: 0, width: width, height: h * k)); sheet.frame = bounds; sheet.masksToBounds = true; add(sheet)
    }
    /// 整个换一遍
    fileprivate func wipe() { sheet.sublayers?.forEach { $0.removeFromSuperlayer() } }
    @discardableResult fileprivate func put<L: CALayer>(_ l: L) -> L { l.contentsScale = Box.forcedScale ?? window?.backingScaleFactor ?? 2; sheet.addSublayer(l); return l }
    fileprivate func path(_ d: String) -> CGPath { var t = CGAffineTransform(scaleX: k, y: k); return SVGPath.parse(d).copy(using: &t)! }
    fileprivate func fill(_ d: String, _ c: CGColor, edge: CGColor? = nil) { let s = put(Shape(fill: c)); s.path = path(d); if let edge { s.strokeColor = edge; s.lineWidth = 0.5 * k } }
    fileprivate func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0, _ c: CGColor, edge: CGColor? = nil, _ width: CGFloat = 0.5) {
        let s = put(Shape(fill: c)), b = CGRect(x: x * k, y: y * k, width: w * k, height: h * k); s.path = r > 0 ? CGPath(roundedRect: b, cornerWidth: r * k, cornerHeight: r * k, transform: nil) : CGPath(rect: b, transform: nil)
        if let edge { s.strokeColor = edge; s.lineWidth = width * k }
    }
    fileprivate func line(_ d: String, _ width: CGFloat, _ c: CGColor) { let s = put(Shape(stroke: c, width * k)); s.lineCap = .round; s.lineJoin = .round; s.path = path(d) }
    fileprivate func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ c: CGColor, _ a: TextLine.Anchor = .left) { let t = put(TextLine(s, Fonts.number(size * k), c)); t.put(x * k, y * k, a) }

    /// 桌面的底：从左上往右下暗一点
    fileprivate func sky(_ isDark: Bool) {
        let g = CAGradientLayer(), a = 168 * CGFloat.pi / 180, w = bounds.width, h = bounds.height, far = abs(w * sin(a)) + abs(h * cos(a)), dx = sin(a) * far / 2 / w, dy = -cos(a) * far / 2 / h; g.frame = bounds
        g.colors = isDark ? [Ink.hex(0x3E4F5F), Ink.hex(0x1D2833)] : [Ink.hex(0xD5E1EC), Ink.hex(0xA9BDCF)]; g.startPoint = CGPoint(x: 0.5 - dx, y: 0.5 - dy); g.endPoint = CGPoint(x: 0.5 + dx, y: 0.5 + dy); put(g)
    }
}

/// 桌面上那几样的颜色
private struct DeskInk {
    let isDark: Bool
    private func by(_ light: CGColor, _ dark: CGColor) -> CGColor { isDark ? dark : light }
    private func white(_ a: CGFloat) -> CGColor { Ink.hex(0xFFFFFF, a) }
    var hill: CGColor { by(white(0.3), white(0.04)) }
    var bar: CGColor { by(white(0.5), Ink.hex(0, 0.3)) }
    var dim: CGColor { by(Ink.hex(0x111827, 0.26), white(0.3)) }
    var win: CGColor { by(Ink.hex(0xF8FAFB), Ink.hex(0x303840)) }
    var side: CGColor { by(Ink.hex(0xE9EEF2), Ink.hex(0x272E35)) }
    var line: CGColor { by(Ink.hex(0xD3DBE2), Ink.hex(0x505A64)) }
    var dock: CGColor { by(white(0.5), white(0.14)) }
    var lit: CGColor { by(white(1), white(0.2)) }
    func app(_ i: Int) -> CGColor { isDark ? [Ink.hex(0x6D879F), Ink.hex(0x64778A), Ink.hex(0x7C97B1), Ink.hex(0x596875)][i % 4] : [Ink.hex(0x7F9DBC), Ink.hex(0x93A7B8), Ink.hex(0x6C8BAC), Ink.hex(0xA7B5C1)][i % 4] }
}
/// 岛的底板：浅色的白底描一圈细边，深色的纯黑
private func board(_ isDark: Bool) -> (fill: CGColor, edge: CGColor?) { isDark ? (Ink.hex(0), nil) : (Ink.hex(0xFFFFFF), Ink.hex(0x111827, 0.14)) }

/// 图里写的两个数：现在多热、下得多快
struct SceneNumbers: Equatable {
    var temperature = "43°", down = "40"
    init() {}
    init(_ s: Snapshot) { temperature = s[.temperature].text; down = s[.down].number }
}

/// 一整块屏幕缩成的小图，224×140：只画一样，看得出它在屏幕上占多大。真照比例缩，字只剩 3 点，所以字放大了些
final class DeskPicture: Picture {
    enum What { case icon, island, ball }
    private let what: What, ink: Ink, hasNotch: Bool
    private var shown: SceneNumbers?
    init(_ what: What, width: CGFloat, notch: Bool, ink: Ink) { self.what = what; self.ink = ink; hasNotch = notch; super.init(width, 224, 140); show(SceneNumbers()) }
    func show(_ n: SceneNumbers) {
        guard n != shown else { return }; shown = n; wipe(); let c = DeskInk(isDark: ink.isDark), isLong = n.temperature.count > 3, size: CGFloat = isLong ? 6.5 : 8
        sky(ink.isDark); fill("M0 108C36 86 70 90 110 101s80 12 114-12v51H0z", c.hill)
        rect(0, 0, 224, 11, 0, c.bar); line("M7 5.5h4M16 5.5h9M30 5.5h7M42 5.5h9M187 5.5h4M196 5.5h6M207 5.5h10", 2, c.dim)
        rect(40, 26, 144, 88, 6, c.win); fill("M46 26h26v88H46a6 6 0 0 1-6-6V32a6 6 0 0 1 6-6z", c.side)
        line("M46.5 33h.01M51 33h.01M55.5 33h.01M47 44h16M47 52h12M47 60h14M82 40h36M82 52h88M82 62h74M82 72h82M82 82h50", 3, c.line)
        rect(64, 121, 94, 16, 5, c.dock); for i in 0..<8 { rect(68.5 + CGFloat(i) * 11, 125, 8, 8, 2, c.app(i)) }
        if what == .icon {
            rect(150, 1, 31, 9, 3, c.lit); line("M155.2 7.7a2.9 2.9 0 1 1 4.6 0", 1.4, ink.ink.copy(alpha: 0.3)!); line("M155.2 7.7a2.9 2.9 0 0 1-.2-3.3", 1.4, ink.ink); text(n.temperature, 162.5, 8.3, size, ink.ink)
        }
        if what == .island {
            let (l, r): (CGFloat, CGFloat) = hasNotch ? (83, 141) : (90, 134), (a, b): (CGFloat, CGFloat) = hasNotch ? (isLong ? 90.6 : 91, 134.4) : (100.5, 122.5), back = board(hasNotch || ink.isDark), word = hasNotch ? Ink.hex(0xF4F6F8) : ink.ink
            fill("M\(l - 5) 0a5 5 0 0 1 5 5V7a5 5 0 0 0 5 5H\(r - 5)a5 5 0 0 0 5-5V5a5 5 0 0 1 5-5z", back.fill, edge: back.edge)
            text(n.temperature, a, isLong ? 8.6 : 9, size, word, .center); line("M\(b - 5.5) 3.9v4.6m-1.5-1.5 1.5 1.5 1.5-1.5", 1.1, word); text(n.down, b - 3, 9, 8, word)
        }
        if hasNotch { fill("M98 0h28v7a4 4 0 0 1-4 4h-20a4 4 0 0 1-4-4z", Ink.hex(0)) }
        if what == .ball {
            fill("M0 74a5 5 0 0 0 5 5h3a7 7 0 0 1 7 7v4a7 7 0 0 1-7 7H5a5 5 0 0 0-5 5z", ink.paper, edge: ink.isDark ? Ink.hex(0xFFFFFF, 0.12) : Ink.hex(0x111827, 0.1)); text(n.temperature, 7.2, isLong ? 90.5 : 91, size, ink.ink, .center)
        }
    }
}

/// 岛收着时是哪种样子。几种只差菜单栏中间那一条，所以只画那一截菜单栏，200×72，底下留一点桌面
final class IslandPicture: Picture {
    struct Look: Equatable { var numbers = SceneNumbers(), isDark = false, isSkyDark = false, hasNotch = true }
    private let style: IslandStyle
    private var shown: Look?
    init(_ style: IslandStyle, width: CGFloat) { self.style = style; super.init(width, 200, 72); show(Look()) }
    /// isDark 是岛自己的深浅，isSkyDark 是菜单栏的
    func show(_ v: Look) {
        guard v != shown else { return }; shown = v; wipe(); let c = DeskInk(isDark: v.isSkyDark), hugs = style == .band && v.hasNotch, back = board(hugs || v.isDark)
        sky(v.isSkyDark); fill("M0 60c40-16 84-10 122-2 34 7 58 2 78-6v20H0z", c.hill); rect(0, 0, 200, 26, 0, c.bar)
        line(!v.hasNotch ? "M8 13h8M26 13h12M170 13h6M184 13h8" : style == .bare ? "M8 13h8M24 13h12M44 13h8" : "M8 13h8M184 13h8", 2, c.dim)
        let (a, b): (CGFloat, CGFloat) = !v.hasNotch ? (82, 118) : style == .bare ? (146, 173) : (50, 150), (l, r): (CGFloat, CGFloat) = v.hasNotch ? (32, 168) : (62, 138), y: CGFloat = style == .band ? 16.5 : 17
        // 只有字的直接写在菜单栏上，跟着菜单栏的深浅
        let word = hugs ? Ink.hex(0xF4F6F8) : Ink.window(dark: style == .bare ? v.isSkyDark : v.isDark).ink
        switch style {
        case .band: fill("M\(l - 10) 0a10 10 0 0 1 10 10v5a10 10 0 0 0 10 10H\(r - 10)a10 10 0 0 0 10-10v-5a10 10 0 0 1 10-10z", back.fill, edge: back.edge)
        case .apart: for x in [a, b] { rect(x - 17, 4, 34, 18, 9, back.fill, edge: back.edge) }
        case .bare: break
        }
        text(v.numbers.temperature, a, y, 12, word, .center); line("M\(b - 10) \(y - 8)v7m-2.5-2.5 2.5 2.5 2.5-2.5", 1.6, word); text(v.numbers.down, b - 5, y, 12, word)
        if v.hasNotch { fill("M70 0h60v17a8 8 0 0 1-8 8H78a8 8 0 0 1-8-8z", Ink.hex(0)) }
    }
}

/// 软件自己的窗口在浅色、深色里的样子，200×112。跟着系统的一边一半
final class LookPicture: Picture {
    init(_ t: Theme, width: CGFloat) {
        super.init(width, 200, 112); if t != .dark { half(false) }
        if t == .follow { let d = LookPicture(.dark, width: width), m = Shape(fill: Ink.hex(0)), w = bounds.width, h = bounds.height; let p = CGMutablePath(); p.addLines(between: [CGPoint(x: w * 0.62, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w, y: h), CGPoint(x: w * 0.38, y: h)]); p.closeSubpath(); m.path = p; d.layer!.mask = m; addSubview(d) }
        if t == .dark { half(true) }
    }
    private func half(_ isDark: Bool) {
        let c = Ink.window(dark: isDark), gray = isDark ? Ink.hex(0x4C545C) : Ink.hex(0xCBD2D9)
        rect(0, 0, 200, 112, 0, isDark ? Ink.hex(0x232C35) : Ink.hex(0xC3D2DF)); rect(22, 14, 156, 110, 8, c.page); fill("M30 14h34v98H22V22a8 8 0 0 1 8-8z", c.side)
        line("M29 22h.01M34 22h.01M39 22h.01M30 36h22M30 44h16M30 52h20M30 60h14", 3, gray); rect(72, 24, 98, 46, 5, c.paper, edge: c.hair, 1); line("M79 60c8 0 9-6 15-6s8 5 14 4 8-22 15-23 9 14 15 15 10-4 25-3", 2, c.accent)
        for x in [CGFloat(72), 125] { rect(x, 77, 45, 40, 5, c.paper, edge: c.hair, 1) }; line("M80 86h16M133 86h12", 3, gray); line("M80 96h28M133 96h18", 4, c.accent2)
    }
}

/// 一排选择卡，一行几张、隔 12。只能选一样的，一排里只有一张停得住 Tab，方向键在里面换
final class TileGroup: Box, Lays {
    let list: [any OneOf]
    private let gap: CGFloat, top: CGFloat, bottom: CGFloat
    /// 一行放 columns 张时，占 span 格的一张多宽
    static func width(_ all: CGFloat, _ columns: CGFloat, span: CGFloat = 1, gap: CGFloat = 12) -> CGFloat { let one = (all - gap * (columns - 1)) / columns; return one * span + gap * (span - 1) }
    init(_ name: String, _ list: [any OneOf], width: CGFloat = 626, gap: CGFloat = 12, top: CGFloat, bottom: CGFloat) {
        self.list = list; self.gap = gap; self.top = top; self.bottom = bottom; super.init(CGRect(x: 0, y: 0, width: width, height: 0)); setAccessibilityElement(true); setAccessibilityRole(.radioGroup); setAccessibilityLabel(name)
        for (i, t) in list.enumerated() { addSubview(t); t.onArrow = { [weak self] d in self?.move(to: i + d) } }; list.first?.isStop = true; lay()
    }
    func set(_ on: Int?) { for (i, t) in list.enumerated() { t.isOn = i == on; t.isStop = i == on ?? 0 } }
    private func move(to i: Int) { if list.indices.contains(i), !list[i].isHidden { list[i].onPress?(); window?.makeFirstResponder(list[i]) } }
    func lay() {
        var x: CGFloat = 0, y = top, high: CGFloat = 0
        for t in list where !t.isHidden { if x > 0, x + t.frame.width > bounds.width + 1 { x = 0; y += high + gap; high = 0 }; t.setFrameOrigin(NSPoint(x: x, y: y)); x += t.frame.width + gap; high = max(high, t.frame.height) }
        let h = y + high + bottom; if frame.height != h { setFrameSize(NSSize(width: bounds.width, height: h)) }
    }
}
/// 一排里的一张：一排只有一张停得住 Tab，方向键换着选
protocol OneOf: Press { var isOn: Bool { get set }; var isStop: Bool { get set }; var onArrow: ((Int) -> Void)? { get set } }
class PickTile: Tile, OneOf {
    var isStop = false, onArrow: ((Int) -> Void)?
    override var acceptsFirstResponder: Bool { super.acceptsFirstResponder && isStop }
    override func keyDown(with e: NSEvent) { switch e.keyCode { case 123, 126: onArrow?(-1); case 124, 125: onArrow?(1); default: super.keyDown(with: e) } }
}

/// 菜单栏上的真图标，和菜单栏用同一份代码画，跟着读数走。大小跟着图标走
final class FaceView: Box {
    private var maker = IconMaker(), was: (dark: Bool, scale: CGFloat, room: CGFloat)?
    private(set) var face = IconFace()
    /// 最多画多宽，再宽的截掉
    var room = CGFloat.infinity
    init() { super.init(CGRect(x: 0, y: 0, width: 0, height: IconFace.height)) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    /// 照这份设置画，样子没变就不重画
    func show(_ v: Settings, _ feed: Feed, dark: Bool) {
        let f = maker.make(v, feed), k = Box.forcedScale ?? window?.backingScaleFactor ?? 2; if let was, f == face, was == (dark, k, room) { return }
        face = f; was = (dark, k, room); let w = max(0, min(f.width, room)), h = IconFace.height
        guard w > 0, let c = CGContext(data: nil, width: Int(ceil(w * k)), height: Int(h * k), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        c.translateBy(x: 0, y: h * k); c.scaleBy(x: k, y: -k); f.draw(c, dark: dark); setFrameSize(NSSize(width: w, height: h)); layer!.contents = c.makeImage(); layer!.contentsScale = k; layer!.contentsGravity = .topLeft
    }
    /// 菜单栏的底色
    static func sky(_ dark: Bool) -> CGColor { dark ? Ink.hex(0x15181C) : Ink.hex(0xE3E8ED) }
    /// 系统在图标两边各留 8 点。带刘海的屏上右半边放不下时，图标不会截短，是整个不见：量过，239 点的不见了，122 点的还在
    static func isTooWide(_ width: CGFloat) -> Bool { width + 16 > 200 }
}
