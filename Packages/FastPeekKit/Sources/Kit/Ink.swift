import AppKit
import Core

/// 一套颜色。数值照定稿：面板、岛、球是一套，大窗口和部件是一套。
/// 面板浅深、岛的深色、大窗口浅深、直接写在菜单栏上的浅深，一共七套；浅色的岛和面板一样。用哪一套看 of、island、window、bare。
public struct Ink {
    public enum Tone { case light, dark, island }
    /// 深浅，island 是岛的深色（纯黑的底）
    public let tone: Tone
    /// 底、字、次要的字
    public let paper, ink, ink2: CGColor
    /// 圈平时的颜色；刻度浅、深两档；细底圈；没走到的底；鼠标停着时垫的底
    public let arc, tick, tick2, line, track, over: CGColor
    /// 强调色：图形用前一个，字用后一个
    public let accent, accentText: CGColor
    /// 偏高、很高：字用前两个，图形用后两个
    public let warn, hot, warnFill, hotFill: CGColor
    /// 曲线底下那片有多淡；柱的身子有多淡，选中的那根多淡
    public let wash, body, bodyOn: CGFloat
    /// 分段横条：强调色掺进底色的几档，从深到浅；最后是空着的
    let mixes: [CGFloat]; let rest: CGColor
    /// 分段横条和它的图例，每一段多深
    public func shade(_ s: Parts.Shade, _ tint: CGColor? = nil) -> CGColor { s == .rest ? rest : s == .warn ? warnFill : mix(tint ?? accent, mixes[s.rawValue]) }

    public var isDark: Bool { tone != .light }
    public func text(_ l: Level) -> CGColor { l == .hot ? hot : l == .warn ? warn : ink2 }
    /// 图形的颜色：有事时变橙变红，没事用给的那个
    public func fill(_ l: Level, _ normal: CGColor) -> CGColor { l == .hot ? hotFill : l == .warn ? warnFill : normal }
    /// 把 a 掺进底色
    public func mix(_ a: CGColor, _ share: CGFloat) -> CGColor {
        guard let x = a.components, let y = paper.components, x.count >= 3, y.count >= 3 else { return a }
        return CGColor(srgbRed: x[0] * share + y[0] * (1 - share), green: x[1] * share + y[1] * (1 - share), blue: x[2] * share + y[2] * (1 - share), alpha: 1)
    }
    /// 暂停时用的一套：数停在那一刻，都灰一档。数用平时标签的颜色，标签再淡一点，仍然看得清；图形更淡，偏高、很高也不上色
    public var paused: Ink {
        let label = mix(ink2, 0.8), shape = mix(ink2, 0.66)
        return Ink(tone: tone, paper: paper, ink: ink2, ink2: label, arc: shape, tick: tick, tick2: tick, line: line, track: track, over: over,
            accent: shape, accentText: ink2, warn: label, hot: label, warnFill: shape, hotFill: shape, wash: wash, body: body, bodyOn: bodyOn, mixes: mixes, rest: rest)
    }

    public static let light = Ink(tone: .light, paper: hex(0xFFFFFF), ink: hex(0x15181B), ink2: hex(0x5F676F), arc: hex(0x4A5157), tick: hex(0xB9C0C7), tick2: hex(0x7F8890), line: hex(0xD3D8DD), track: hex(0xE6EAED), over: hex(0xF0F2F4),
        accent: hex(0x2368D2), accentText: hex(0x1E5DBF), warn: hex(0xA85800), hot: hex(0xC92A1B), warnFill: hex(0xDD7A10), hotFill: hex(0xEF4630), wash: 0.1, body: 0.24, bodyOn: 0.6, mixes: [1, 0.68, 0.42, 0.2], rest: hex(0xE6EAED))
    public static let dark = Ink(tone: .dark, paper: hex(0x16181B), ink: hex(0xF1F3F5), ink2: hex(0x9DA5AD), arc: hex(0xBCC3CA), tick: hex(0x4D545C), tick2: hex(0x858E97), line: hex(0x3C434A), track: hex(0x2D3238), over: hex(0x24282C),
        accent: hex(0x3D84EC), accentText: hex(0x6BA4F5), warn: hex(0xFFB45C), hot: hex(0xFF8573), warnFill: hex(0xFFA23E), hotFill: hex(0xFF5C45), wash: 0.16, body: 0.3, bodyOn: 0.65, mixes: [1, 0.72, 0.5, 0.31], rest: hex(0x3A4047))
    /// 深色的岛，和刘海连成一片，所以是纯黑
    public static let island = Ink(tone: .island, paper: hex(0x000000), ink: hex(0xF5F6F7), ink2: hex(0xA3ABB3), arc: hex(0xC3C9CF), tick: hex(0x50575F), tick2: hex(0x858E97), line: hex(0x434A52), track: hex(0x2C3137), over: hex(0x24282C),
        accent: hex(0x4A8FF5), accentText: hex(0x7DB0FA), warn: hex(0xFFB45C), hot: hex(0xFF8573), warnFill: hex(0xFFA23E), hotFill: hex(0xFF5C45), wash: 0.24, body: 0.24, bodyOn: 0.6, mixes: [1, 0.72, 0.52, 0.36], rest: hex(0x2C3137))

    /// 大窗口：卡片上的那一层
    public static let windowLight = Ink(tone: .light, paper: hex(0xFFFFFF), ink: hex(0x15181B), ink2: hex(0x5F676F), arc: hex(0x4A5157), tick: hex(0xB9C0C7), tick2: hex(0x7F8890), line: hex(0xD3D8DD), track: hex(0xE6E9ED), over: hex(0x111827, 0.055),
        accent: hex(0x2368D2), accentText: hex(0x1E5DBF), warn: hex(0xA85800), hot: hex(0xC92A1B), warnFill: hex(0xDD7A10), hotFill: hex(0xEF4630), wash: 0.1, body: 0.24, bodyOn: 0.6, mixes: [1, 0.68, 0.42, 0.2], rest: hex(0xE6E9ED))
    public static let windowDark = Ink(tone: .dark, paper: hex(0x22262A), ink: hex(0xF1F3F5), ink2: hex(0xA3ABB3), arc: hex(0xBCC3CA), tick: hex(0x4D545C), tick2: hex(0x858E97), line: hex(0x4A5159), track: hex(0x373D43), over: hex(0xFFFFFF, 0.08),
        accent: hex(0x3D84EC), accentText: hex(0x6BA4F5), warn: hex(0xFFB45C), hot: hex(0xFF8573), warnFill: hex(0xFFA23E), hotFill: hex(0xFF5C45), wash: 0.16, body: 0.3, bodyOn: 0.65, mixes: [1, 0.72, 0.5, 0.31], rest: hex(0x4A5159))
    /// 没有底板、直接写在菜单栏上的（岛的“只有字”）。和菜单栏图标一个颜色
    public static let bareLight = Ink(tone: .light, paper: hex(0xFFFFFF, 0), ink: hex(0x16191C), ink2: hex(0x3C434A), arc: hex(0x16191C), tick: hex(0xB9C0C7), tick2: hex(0x7F8890), line: hex(0x16191C, 0.26), track: hex(0x16191C, 0.2), over: hex(0x808890, 0.22),
        accent: hex(0x2368D2), accentText: hex(0x1E5DBF), warn: hex(0x9A5000), hot: hex(0xC02718), warnFill: hex(0xDD7A10), hotFill: hex(0xEF4630), wash: 0.1, body: 0.24, bodyOn: 0.6, mixes: [1, 0.68, 0.42, 0.2], rest: hex(0x16191C, 0.2))
    public static let bareDark = Ink(tone: .dark, paper: hex(0x000000, 0), ink: hex(0xF4F6F8), ink2: hex(0xC3CAD1), arc: hex(0xF4F6F8), tick: hex(0x4D545C), tick2: hex(0x858E97), line: hex(0xF4F6F8, 0.32), track: hex(0xF4F6F8, 0.25), over: hex(0x808890, 0.22),
        accent: hex(0x3D84EC), accentText: hex(0x6BA4F5), warn: hex(0xFFB45C), hot: hex(0xFF8573), warnFill: hex(0xFFA23E), hotFill: hex(0xFF5C45), wash: 0.16, body: 0.3, bodyOn: 0.65, mixes: [1, 0.72, 0.5, 0.31], rest: hex(0xF4F6F8, 0.25))

    /// 面板、球用的
    public static func panel(dark: Bool) -> Ink { dark ? .dark : .light }
    /// 岛用的
    public static func island(dark: Bool) -> Ink { dark ? .island : .light }
    public static func window(dark: Bool) -> Ink { dark ? .windowDark : .windowLight }
    public static func bare(dark: Bool) -> Ink { dark ? .bareDark : .bareLight }
    /// 面板那一套，跟着给的深浅走
    public static func of(_ a: NSAppearance) -> Ink { panel(dark: a.isDark) }
    public static func hex(_ v: Int, _ alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: alpha) }
}

public extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}
extension Theme {
    /// 给窗口用的外观。跟着上一层的就不写死，系统换深浅时它跟着换
    @MainActor public var appearance: NSAppearance? { self == .follow ? nil : NSAppearance(named: self == .dark ? .darkAqua : .aqua) }
}

/// 部件用的颜色，只看深浅，面板里和大窗口里一样
public extension Ink {
    private func pick(_ light: Int, _ dark: Int) -> CGColor { Ink.hex(isDark ? dark : light) }
    /// 底色四层，越靠里越亮：侧栏、页底、卡片（大窗口的 paper）、浮在上面的
    var side: CGColor { pick(0xECEEF1, 0x131518) }
    var page: CGColor { pick(0xF4F5F7, 0x191B1F) }
    var float: CGColor { pick(0xFFFFFF, 0x2E3338) }
    /// 压在蓝和红上面的字
    var on: CGColor { Ink.hex(0xFFFFFF) }
    /// 浅一档的蓝；柱的渐变最底下、往上一点
    var accent2: CGColor { pick(0x5287DA, 0x8AB5F7) }
    var pale: CGColor { pick(0xC6D8F6, 0x2A4168) }
    var deep: CGColor { pick(0x5A8EDD, 0x3F77C8) }
    /// 蓝按钮和开着的开关、红按钮；关着的开关；分段切换里滑的那块
    var go: CGColor { pick(0x2368D2, 0x2C70DA) }
    var stop: CGColor { pick(0xCF3427, 0xD83A2C) }
    var off: CGColor { pick(0xC6CCD3, 0x4A5159) }
    var thumb: CGColor { pick(0xFFFFFF, 0x4A5159) }
    /// 卡片的细边，按钮和输入框的边、停上去再深一点的边
    var hair: CGColor { isDark ? Ink.hex(0xFFFFFF, 0.07) : Ink.hex(0x111827, 0.07) }
    var edge: CGColor { pick(0xD9DEE4, 0x454C54) }
    var edge2: CGColor { pick(0xB6BEC7, 0x5B636C) }
    /// 停上去、按下垫的一点灰；三种颜色的淡底
    var veil: CGColor { isDark ? Ink.hex(0xFFFFFF, 0.08) : Ink.hex(0x111827, 0.055) }
    var press: CGColor { isDark ? Ink.hex(0xFFFFFF, 0.14) : Ink.hex(0x111827, 0.1) }
    var accentWash: CGColor { isDark ? Ink.hex(0x3D84EC, 0.2) : Ink.hex(0x2368D2, 0.1) }
    var warnWash: CGColor { isDark ? Ink.hex(0xFFA23E, 0.16) : Ink.hex(0xDD7A10, 0.12) }
    var hotWash: CGColor { isDark ? Ink.hex(0xFF5C45, 0.16) : Ink.hex(0xEF4630, 0.1) }
    /// 弹窗里小标上的字，灰的和蓝的。深色时弹窗的底亮一档，字也跟着亮一档，不然看不清
    var tagText: CGColor { pick(0x5F676F, 0xB4BBC2) }
    var tagBlue: CGColor { pick(0x1E5DBF, 0x8AB5F7) }
    /// 每个核那两块浅底里：槽深一点、橙深一档，才一样清楚
    var kindTrack: CGColor { pick(0xDDE1E6, 0x454B52) }
    var kindWarn: CGColor { pick(0xCF7210, 0xFFA23E) }
}

/// 垫在下面的一块底板：圆角、细边、影子。影子三档：贴着的（按钮、分段里的滑块）、卡片、浮起来的
public final class Plate: Layer {
    public enum Lift { case none, control, card, float }
    private let ring = Shape(), far = Layer(), near = Layer(), face = Layer(), lift: Lift

    /// edge 是一圈边：inside 画在里面（按钮、输入框），不然是外面一圈细边
    @MainActor public init(_ ink: Ink, _ fill: CGColor?, radius: CGFloat, lift: Lift, edge: CGColor? = nil, inside: Bool = false) {
        self.lift = lift; super.init(); let dark = ink.isDark
        func cast(_ l: Layer, _ y: CGFloat, _ blur: CGFloat, _ light: Float, _ deep: Float) { l.shadowColor = dark ? Ink.hex(0x000000) : Ink.hex(0x111827); l.shadowOpacity = dark ? deep : light; l.shadowRadius = blur / 2; l.shadowOffset = CGSize(width: 0, height: y) }
        switch lift {
        case .none: break
        case .control: cast(near, 2, 4, 0.14, 0.5)
        case .card: cast(near, 2, 4, 0.08, 0.3); cast(far, 8, 20, 0.13, 0.4)
        case .float: cast(near, 2, 6, 0.08, 0.3); cast(far, 16, 32, 0.2, 0.5)
        }
        for l in [far, near] where l.shadowOpacity > 0 { addSublayer(l) }
        face.cornerRadius = radius; face.backgroundColor = fill; addSublayer(face); self.radius = radius; self.inside = inside
        ring.fillColor = nil; ring.lineWidth = 1; ring.strokeColor = edge; addSublayer(ring)
    }
    override public init(layer: Any) { lift = .none; super.init(layer: layer) }
    @available(*, unavailable) public required init?(coder: NSCoder) { fatalError() }
    private var radius: CGFloat = 0, inside = false
    public var fill: CGColor? { get { face.backgroundColor } set { face.backgroundColor = newValue } }
    public var edge: CGColor? { get { ring.strokeColor } set { ring.strokeColor = newValue } }
    override public var frame: CGRect { didSet { if frame.size != oldValue.size { lay() } } }
    private func lay() {
        let b = CGRect(origin: .zero, size: frame.size); face.frame = b; ring.frame = b; near.frame = b; far.frame = b
        let d: CGFloat = inside ? 0.5 : -0.5; ring.path = CGPath(roundedRect: b.insetBy(dx: d, dy: d), cornerWidth: max(0, radius - d), cornerHeight: max(0, radius - d), transform: nil)
        // 影子往里收几点（css 的 spread），不然四周都露一圈
        func shape(_ inset: CGFloat) -> CGPath { let r = b.insetBy(dx: inset, dy: inset); return CGPath(roundedRect: r, cornerWidth: min(max(0, radius - inset), r.width / 2), cornerHeight: min(max(0, radius - inset), r.height / 2), transform: nil) }
        guard b.width > 24, b.height > 6 else { return }
        near.shadowPath = shape(lift == .float ? 0 : 2); far.shadowPath = shape(lift == .card ? 12 : 8)
    }
}

/// 字体。数用系统自带的 DIN Alternate，别的都是系统字体，数字等宽
public enum Fonts {
    private static var cache: [String: NSFont] = [:]
    public static func number(_ size: CGFloat) -> NSFont { keep("n\(size)") { NSFont(name: "DINAlternate-Bold", size: size) ?? .monospacedDigitSystemFont(ofSize: size, weight: .semibold) } }
    public static func text(_ size: CGFloat = 13, _ weight: NSFont.Weight = .regular) -> NSFont { keep("t\(size)\(weight.rawValue)") { .monospacedDigitSystemFont(ofSize: size, weight: weight) } }
    private static func keep(_ k: String, _ make: () -> NSFont) -> NSFont { if let f = cache[k] { return f }; let f = make(); cache[k] = f; return f }
}

/// 字号就这五档：说明和单位、正文、行里的数、页名、大数。只取双数，唯一的例外是正文的 13。另有两个各只用在一处：60 是面板上的温度表盘，10 是更新日志里跟在版本号后面的小标
public enum Size { public static let mini: CGFloat = 10, note: CGFloat = 12, body: CGFloat = 13, row: CGFloat = 14, head: CGFloat = 20, big: CGFloat = 44, dial: CGFloat = 60 }

/// 动不动。系统开了“减弱动态效果”、存图、窗口看不见时都不动
public enum Motion {
    public static var forcedOff = false
    public static var isOff: Bool { forcedOff || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// 多久：停上去、开关和切换、导航滑过去、数变了
    public static let fast = 0.12, move = 0.18, glide = 0.28, slow = 0.45
    public static let ease = CAMediaTimingFunction(controlPoints: 0.3, 0.7, 0.2, 1)
    /// 从现在画面上的样子走到新的值
    public static func set(_ layer: CALayer, _ key: String, to value: Any?, _ seconds: Double = 0.45) {
        // 已经是它了就不动，不然每秒都会加一段看不见的动画
        let was = layer.value(forKeyPath: key); if let a = was as AnyObject?, let b = value as AnyObject?, a.isEqual(b) { return }
        let from = layer.presentation()?.value(forKeyPath: key) ?? was
        layer.setValue(value, forKeyPath: key)
        guard !isOff, seconds > 0 else { return }
        let a = CABasicAnimation(keyPath: key); a.fromValue = from; a.toValue = value; a.duration = seconds; a.timingFunction = ease
        layer.add(a, forKey: key)
    }
}
