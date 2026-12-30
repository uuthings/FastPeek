import AppKit
import Core
import Kit

/// 看温度，还是看占用
enum Look { case temperature, use }

/// 一种机型的平面图：线怎么画、零件在哪、字写在哪、哪个读数贴着哪一块，都是数据。
/// 以后加机型，照 MacBookPro16.swift 写一份，登记到 known 里，别处不用动。
///
/// 单位随便（16 寸那张是毫米），左上角是原点；画的时候按宽缩放到 620 点。
struct Plan {
    /// 底图的线分几档。main 是表里有的零件，part 是撑起结构的东西，fine 是细节，hidden 是压在别的东西下面的，hole 是喇叭的细孔
    enum Weight: CaseIterable { case fine, hole, part, hidden, main }

    /// 图上的一处字。y 是第一行的基线
    struct Label {
        /// all 是几行都写；head 只写名字和大数，tail 只写另一样，两处分开放时用；side 是左边或右边雷雳口上接的东西用多少瓦
        enum Rows: Equatable { case all, head, tail, side(Part.Side) }
        /// 底图的线怎么让开：照字的大小挖，不挖（那里本来就空），或者至少挖这么一块
        enum Cut { case text, none, box(CGRect) }
        var part: Part.ID, x: CGFloat, y: CGFloat, anchor = TextLine.Anchor.center, rows = Rows.all, size: CGFloat = Size.head, gap: CGFloat = 5, cut = Cut.text
    }
    /// 刻在底图上的小字，不会变
    struct Word { var text: String, at: CGPoint, anchor = TextLine.Anchor.left }
    /// 从底往上涂灰的几块，涂到百分之几。看占用时才涂，always 是看温度时也涂（电量）。写了 span 的是连着的一缸水，几块照它一起涨落
    struct Tank {
        var boxes: [CGRect], span: ClosedRange<CGFloat>? = nil, always = false, read: (Snapshot) -> Double?
    }
    /// 一块热源：这个读数贴在哪。读不到就不参与
    struct Source {
        var box: CGRect, round = false, read: (Snapshot) -> Double?
    }
    /// GPU 的一个个核。中间写字，字有多宽就空出几整列，不切坏格子
    struct Grid {
        var box: CGRect, columns: Int, rows: Int, inset: CGFloat, radius: CGFloat
    }
    /// 充电线：露在机身外面的那截，和插头
    struct Cord { var line: CGPath, plug: CGPath }

    var size: CGSize
    /// 图上方那句话：哪些是真读数，哪些是推算，哪些是示意
    var note: (Look) -> String
    /// 外框和它的圆角
    var outline: CGPath, corner: CGFloat
    /// 不变的线，画一次就不再动
    var lines: [Weight: CGPath] = [:]
    var labels: [Label] = [], words: [Word] = []
    /// 零件占的地方：点哪儿算点它，折角套在哪。左右各一块的写两块
    var places: [Part.ID: [CGRect]] = [:]
    var tanks: [Tank] = []
    var grid: Grid?
    /// 每个核一格，格子里写它自己的数。芯片画得够大才有
    var cores: [CGRect] = []
    var cord: Cord?

    // 等温线。没有热源就不画圈
    var sources: [Source] = []
    /// 导热快的、慢的几块，后面的盖住前面的，别处是 1
    var conduct: [(box: CGRect, speed: Float)] = []
    /// 圈上的度数写在哪：从 centre 朝这个角度看出去（朝右是 0，朝下是 90），从外圈到里圈一个个取。圈少时用 few
    var centre = CGPoint.zero, few: [Double] = [], many: [Double] = []

    /// 画过底图的机型，钥匙是机型标识
    static let known: [String: @MainActor (Machine) -> Plan] = ["Mac14,6": macBookPro16]
    static func of(_ m: Machine) -> Plan { (known[m.identifier] ?? chipOnly)(m) }
}

/// 画底图的笔：几档线各攒成一条路径
struct Pen {
    private(set) var paths: [Plan.Weight: CGMutablePath] = [:]
    /// 图有多宽，左右对称的照它翻
    let width: CGFloat
    init(width: CGFloat) { self.width = width }

    private mutating func on(_ w: Plan.Weight) -> CGMutablePath { let p = paths[w] ?? CGMutablePath(); paths[w] = p; return p }
    private var mirror: CGAffineTransform { CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: width, ty: 0) }

    mutating func rect(_ w: Plan.Weight, _ b: CGRect, r: CGFloat = 0) { if r > 0 { on(w).addRoundedRect(in: b, cornerWidth: r, cornerHeight: r) } else { on(w).addRect(b) } }
    mutating func rects(_ w: Plan.Weight, _ boxes: [CGRect], r: CGFloat = 0) { for b in boxes { rect(w, b, r: r) } }
    mutating func ring(_ w: Plan.Weight, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) { on(w).addEllipse(in: CGRect(x - r, y - r, 2 * r, 2 * r)) }
    mutating func line(_ w: Plan.Weight, _ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) { let p = on(w); p.move(to: CGPoint(x: x0, y: y0)); p.addLine(to: CGPoint(x: x1, y: y1)) }
    /// both 是右边照着翻一份
    mutating func add(_ w: Plan.Weight, _ p: CGPath, both: Bool = false) { on(w).addPath(p); if both { on(w).addPath(p, transform: mirror) } }
    mutating func svg(_ w: Plan.Weight, _ s: String, both: Bool = false) { add(w, SVGPath.parse(s), both: both) }

    /// 圆角过渡更顺的外框，真机的角就是这样。gap 是上边留的缺口，转轴在那里
    static func soft(_ b: CGRect, _ r: CGFloat, gap: ClosedRange<CGFloat>? = nil) -> CGPath {
        let a = r * 1.32, c = r * 0.36, p = CGMutablePath()
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        p.move(to: pt(gap?.upperBound ?? b.minX + a, b.minY))
        p.addLine(to: pt(b.maxX - a, b.minY)); p.addCurve(to: pt(b.maxX, b.minY + a), control1: pt(b.maxX - c, b.minY), control2: pt(b.maxX, b.minY + c))
        p.addLine(to: pt(b.maxX, b.maxY - a)); p.addCurve(to: pt(b.maxX - a, b.maxY), control1: pt(b.maxX, b.maxY - c), control2: pt(b.maxX - c, b.maxY))
        p.addLine(to: pt(b.minX + a, b.maxY)); p.addCurve(to: pt(b.minX, b.maxY - a), control1: pt(b.minX + c, b.maxY), control2: pt(b.minX, b.maxY - c))
        p.addLine(to: pt(b.minX, b.minY + a)); p.addCurve(to: pt(b.minX + a, b.minY), control1: pt(b.minX, b.minY + c), control2: pt(b.minX + c, b.minY))
        if let gap { p.addLine(to: pt(gap.lowerBound, b.minY)) } else { p.closeSubpath() }
        return p
    }
    static func rounded(_ b: CGRect, _ r: CGFloat) -> CGPath { CGPath(roundedRect: b, cornerWidth: r, cornerHeight: r, transform: nil) }
}

nonisolated extension CGRect {
    init(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { self.init(x: x, y: y, width: w, height: h) }
    var centre: CGPoint { CGPoint(x: midX, y: midY) }
    /// 左右翻过去的那一块
    func flipped(in width: CGFloat) -> CGRect { CGRect(width - maxX, minY, self.width, height) }
    func scaled(_ k: CGFloat) -> CGRect { CGRect(minX * k, minY * k, width * k, height * k) }
}
nonisolated extension CGPath {
    func scaled(_ k: CGFloat) -> CGPath { var t = CGAffineTransform(scaleX: k, y: k); return copy(using: &t) ?? self }
}
