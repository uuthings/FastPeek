import CoreGraphics
import Core

/// 收着时写出来的一样：平时显示里的一样，“有新版”的小箭头
enum Bit: Equatable { case item(Rest.Kind), fresh }

/// 岛贴着屏幕上边收着时，字不在一整块里，分在刘海两边。这里算每边放什么、摆在哪，让开以后剩哪儿，只算数。
/// 横的位置都从屏幕正中间往右算，左边是负的
struct Wings: Equatable {
    struct Wing: Equatable { var bits: [Bit] = [], x = 0.0, w = 0.0; var end: Double { x + w } }
    /// 两截现在各在不在。让开了，或者本来就没有，就不在
    struct Seen: Equatable { var left: Bool, right: Bool; var isEmpty: Bool { !left && !right } }

    private(set) var left = Wing(), right = Wing()
    let style: IslandStyle
    /// 围着的刘海多大。没有刘海是 nil
    let notch: CGSize?
    /// 每一截多高。围着刘海时和它一样高；没有刘海时，“连成一条”是 30，另两种写在菜单栏正中间，和它一样高
    let height: Double

    /// 鼠标离左边那截多近，它才让开。大约是一个菜单名宽：还在旁边那个菜单名上，被盖住的头一个就露出来了
    static let near = 48.0
    /// 没有刘海时，让开以后顶边上留的那道细线多宽、多高
    static let line = CGSize(width: 148, height: 4)
    /// 刘海的一半，或者那道细线的一半
    private var stem: Double { Double(notch?.width ?? Wings.line.width) / 2 }

    /// bits 是要写的几样，room 是一样占多宽。fresh 跟在最后一样后面，不参与两边平分
    init(_ bits: [Bit], fresh: Bool, style: IslandStyle, notch: CGSize?, bar: Double, room: (Bit) -> Double) {
        self.style = style; self.notch = notch; height = notch.map { Double($0.height) } ?? (style == .band || bar <= 0 ? 30 : bar)
        // 字两头一共留多少，离刘海多远。连成一条是外边 14、里边 10；两边各一块是两头各 10
        let (pad, gap) = switch style { case .band: (24.0, 0.0); case .apart: (20.0, 8.0); case .bare: (0.0, 12.0) }
        // “只有字”都写在刘海右边，左边是别人的菜单；没有刘海时，只有“两边各一块”还分两块
        let n = style == .bare && notch != nil ? 0 : style != .apart && notch == nil ? bits.count : (bits.count + 1) / 2
        var a = Array(bits.prefix(n)), b = Array(bits.dropFirst(n)); if fresh { if b.isEmpty { a.append(.fresh) } else { b.append(.fresh) } }
        func long(_ x: [Bit]) -> Double { x.isEmpty ? 0 : x.reduce(pad - 14) { $0 + room($1) + 14 } }
        var l = long(a), r = long(b)
        if let notch {
            // 连成一条的，两边一样宽
            if style == .band, l > 0, r > 0 { l = max(l, r); r = l }
            let from = notch.width / 2 + gap; left = Wing(bits: a, x: -from - l, w: l); right = Wing(bits: b, x: from, w: r)
        } else {
            // 没有刘海，都在正中间。总宽取双数，两头才落在整点上
            if style == .band { l += 4 }
            let g = r > 0 ? 8.0 : 0, odd = (l + g + r).truncatingRemainder(dividingBy: 2); if r > 0 { r += odd } else { l += odd }
            let x = -(l + g + r) / 2; left = Wing(bits: a, x: x, w: l); right = Wing(bits: b, x: x + l + g, w: r)
        }
    }

    /// shy 是左边让着，out 是右边让着。没有刘海时是一整条，要让就一起让
    func seen(shy: Bool = false, out: Bool = false) -> Seen { let gone = notch == nil && (shy || out); return Seen(left: left.w > 0 && !shy && !gone, right: right.w > 0 && !out && !gone) }
    /// 从正中间往两边量，最远伸到哪。展开以后不比它窄，鼠标停着的地方才不会一展开就跑到外面去
    var reach: Double { max(-left.x, right.end, stem) }
    /// 岛的右头在哪，右边的图标要给它让地方。右边那截没有时算左边那截的，没有刘海时才碰得到
    var end: Double { right.w > 0 ? right.end : left.end }

    // MARK: 底下那张皮

    /// r、k 是收着时的圆角和底盘。“连成一条”的皮托着字，另两种的缩在刘海后面，或者缩成顶边上一道细线，等着展开
    func skin(_ r: Double, _ k: Double, _ on: Seen) -> Skin {
        if style != .band, let notch { return Skin(x: 4 - stem, w: notch.width - 8, h: notch.height - 4, r: 10, k: 0) }
        guard let notch else { return style == .band && on.left ? Skin(x: left.x, w: left.w, h: height, r: r, k: k) : Skin(x: -stem, w: stem * 2, h: Wings.line.height, r: 2, k: k) }
        // 让开的那头缩到刘海后面，连底盘都不露
        let a = on.left ? left.x : k + 2 - stem, b = on.right ? right.end : stem - k - 2; return Skin(x: a, w: b - a, h: notch.height, r: r, k: k)
    }
    /// 皮这时候看不看得见：没托着字的都藏着，只有“连成一条”在没有刘海的屏上让开时，留一道细线
    func isBare(_ on: Seen) -> Bool { style != .band || (notch != nil && on.isEmpty) }
    /// 给面板看的：收着时占着哪儿。只算刘海那一截，字让不让开都一样
    func rest(_ r: Double, _ k: Double) -> Skin { Skin(x: -stem, w: stem * 2, h: height, r: r, k: k) }

    // MARK: 鼠标

    /// 左边那截跟前是从哪到哪：左沿再往左一点，到刘海为止；没有刘海时是一整条，到它的右头。左边没有字就没有。
    /// 让没让开都照原来的位置算，不然它一缩，范围跟着变，来回闪
    var front: ClosedRange<Double>? { left.w > 0 ? left.x - Wings.near...(notch == nil ? end : -stem) : nil }
    /// 鼠标在哪几块地方算在岛上。刘海自己也算；没有刘海时，两块中间的空也算，让开以后只剩那道细线
    func zone(_ on: Seen) -> [CGRect] {
        func strip(_ x: Double, _ w: Double) -> CGRect { CGRect(x: x, y: 0, width: w, height: height) }
        if notch != nil { return [strip(-stem, stem * 2)] + [(left, on.left), (right, on.right)].filter(\.1).map { strip($0.0.x, $0.0.w) } }
        return on.isEmpty ? [CGRect(x: -stem, y: 0, width: stem * 2, height: Wings.line.height)] : [strip(left.x, end - left.x)]
    }
}
