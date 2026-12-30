import CoreGraphics
import Core
import Kit

typealias Item = Settings.Item

extension Item {
    /// 小巧展开时，一根竖条占多宽
    var column: CGFloat { 41 + topic.name.over(29) }
    var topic: Topic { Topic(rawValue: rawValue) ?? .temperature }
}
extension Rest.Kind {
    /// 收起时横着写占多宽。照字宽留的，数变了岛不跟着变宽。时间另算
    var room: CGFloat { switch self { case .temperature: 44; case .network: 62; default: 52 + name.over() } }
    /// 只有几十点宽的地方怎么叫：英文的 Temperature、Download 写不下
    var brief: String { switch self { case .temperature: L("温度", of: "窄处"); case .network: L("下载", of: "窄处"); default: name } }
}
extension Topic {
    /// 这一样的主读数
    var figure: Figure {
        switch self { case .temperature: .temperature; case .cpu: .cpu; case .gpu: .gpu; case .memory: .memory; case .battery: .battery; case .network: .down; case .disk: .diskUsed }
    }
}

/// 岛上放哪几样、排成什么样、多大。只算数，不画。
/// 展开后多宽只看挑了哪几样，不看软件名多长：不然最费电的换一个，岛就跳一下
struct Plan: Equatable {
    enum Mode { case compact, open, alert }
    var items: Set<Item>
    var wide: Bool
    var edge: Edge
    /// 围着的刘海多宽、多高。没围着刘海（别的边、没有刘海的屏、拖在手里）是 nil
    var notch: CGSize?
    /// 收着时的三种样式，只有贴着上边时才看得出
    var style = IslandStyle.band
    /// 拿在手里：贴哪边都是一整块
    var isHeld = false
    /// 有新版，岛上要画小箭头：是哪一版。它不占放几样的名额
    var fresh: String?
    /// 定好的平时显示哪几样，照这个先后。空的是自动挑
    var rests: [Rest.Kind]?
    /// 平时显示里的时间
    var clock: Clock?
    /// 自己选了主时区：展开后写那边几点
    var home: Clock?
    /// 自己的菜单栏图标上已经写着哪几样，“只有字”自动挑时跳过
    var icon: Set<Item> = []
    /// 菜单栏多高，这块屏上没有是 0；收着时从屏幕正中间往两边最多能伸多远
    var bar = 0.0, half = Double.infinity
    /// 采集暂停着：展开后顶上左边写“已暂停”
    var halt: Halt?

    func has(_ i: Item) -> Bool { items.contains(i) }

    // MARK: 平时那一小条

    /// 自动时小巧放两样，全看放四样，从展开后的几样里挑
    private var most: Int { rests?.count ?? (wide ? 4 : 2) }
    private func pick(_ n: Int, seen: Set<Item> = []) -> [Bit] { (rests.map { Array($0.prefix(n)) } ?? Rest.auto(n, from: items, seen: seen).map(\.kind)).map(Bit.item) }
    /// 收着时是一整块（贴左、右、下边，或者拿在手里）里从头到尾写的几样
    var bits: [Bit] { pick(most) + (fresh == nil ? [] : [.fresh]) }
    private func room(_ b: Bit) -> CGFloat { switch b { case .item(.time): clock?.width ?? 0; case .item(let k): k.room; case .fresh: Mark.size } }
    /// 贴着上边：收着时字分在刘海两边，不是一整块
    var isSplit: Bool { edge == .top && !isHeld }
    /// 贴着上边收着时，两边各放什么、摆在哪
    var wings: Wings {
        // “只有字”紧挨着自己的图标，看着就像另一个图标：图标上已经写着的跳过，免得并排写两遍。自己定的照放
        func lay(_ n: Int) -> Wings { Wings(pick(n, seen: style == .bare ? icon : []), fresh: fresh != nil, style: style, notch: notch, bar: bar) { room($0) } }
        // 名字长、屏幕又小时写不下，就少放一样
        var n = most, out = lay(n); while out.reach > half, n > 1 { n -= 1; out = lay(n) }; return out
    }
    /// 收着时那一整块多大。竖着排时每样一样高：上面名字、下面数，共 30，隔 12，上下各留 12
    var compact: CGSize {
        if edge.isSide { return CGSize(width: 46, height: bits.reduce(12) { $0 + ($1 == .fresh ? Mark.size : Plan.row) + 12 }) }
        return CGSize(width: bits.reduce(14) { $0 + room($1) + 14 }, height: 30)
    }
    static let row: CGFloat = 30

    // MARK: 展开，小巧

    /// 画成竖条的几样
    var bars: [Item] { [.cpu, .gpu, .memory, .disk, .battery].filter(has) }
    /// 贴两侧时窄，不放网速；只挑了它一样时还是放，不能空着
    var showsNet: Bool { has(.network) && (!edge.isSide || (bars.isEmpty && !has(.temperature))) }
    /// 上面留多少：围着刘海时要让过它；贴两侧时顶上本来没有字，要写“已暂停”就往下让一行
    var top: CGFloat { edge.isSide ? halt == nil ? 16 : 36 : notch.map { $0.height + 10 } ?? 32 }
    /// 表盘、竖条、网速那一行多高
    var rowHeight: CGFloat { has(.temperature) || (!bars.isEmpty && showsNet) ? 76 : bars.isEmpty ? 60 : 72 }
    /// 那一行里面几块各多宽，隔 26
    var rowWidth: CGFloat { [has(.temperature) ? 96 : 0, bars.reduce(0) { $0 + $1.column }, showsNet ? 116 : 0].filter { $0 > 0 }.reduce(-26) { $0 + $1 + 26 } }
    /// 两侧时竖条一行放三根
    static let across = 3
    /// 主时区写在“整机”左边，连着隔开的 16 占多宽
    var note: CGFloat { home.map { $0.width + 16 } ?? 0 }
    private var small: CGSize {
        if edge.isSide {
            let lines = CGFloat((bars.count + Plan.across - 1) / Plan.across)
            let parts = [has(.temperature) ? 76 : 0, lines > 0 ? lines * 72 + (lines - 1) * 10 : 0, showsNet ? 60 : 0].filter { $0 > 0 }
            return CGSize(width: 220 + (has(.who) ? L("耗电最高").over(48) : 0), height: top + parts.reduce(0) { $0 + $1 + 12 } + 20 + 16)
        }
        // 页脚左边是最费电的那个，右边是主时区几点、整机多少瓦。名字至少留 80
        return CGSize(width: 48 + max(rowWidth, (has(.who) ? 264 + L("耗电最高").over(36) : 58) + L("整机").over() + note), height: top + rowHeight + 12 + 20 + 18)
    }

    // MARK: 展开，全看

    /// 一格一样的几样
    var cells: [Item] { [.cpu, .gpu, .memory, .disk, .network, .battery].filter(has) }
    static let dial: CGFloat = 122, list: CGFloat = 140, gap = CGSize(width: 28, height: 22)
    /// 上面一行左边名字、右边一句话，隔 8。最长的是网络那句，延迟按三位数留
    static var cell: CGSize { CGSize(width: 138 + max(0, L("网络").over(0, 13, bold: true) + 8 + L("延迟 %@ 毫秒", "888").over(0) - 138), height: 50) }
    /// 表盘、名单、每一格放在哪。上下两格一列，表盘排头、名单排尾；贴两侧时两列往下排，名单紧跟表盘
    var spots: [(Item, CGPoint)] {
        var out: [(Item, CGPoint)] = []
        let step = Plan.cell.height + Plan.gap.height
        if edge.isSide {
            // 一格一格找空位，表盘和名单各占上下两格。左边一列靠左，右边一列靠右：顶上那行长时岛会宽一点，宽出来的留在中间
            var taken = Set<Int>(); let right = open.width - 26 - Plan.cell.width
            for i in [.temperature, .who].filter(has) + cells {
                let tall = i == .temperature || i == .who, n = (0...).first { !taken.contains($0) && (!tall || !taken.contains($0 + 2)) }!
                taken.insert(n); if tall { taken.insert(n + 2) }
                out.append((i, CGPoint(x: n % 2 == 0 ? 26 : right, y: 44 + CGFloat(n / 2) * step)))
            }
            return out
        }
        let y = notch.map { $0.height + 12 } ?? 44; var x: CGFloat = 0
        if has(.temperature) { out.append((.temperature, CGPoint(x: x, y: y))); x += Plan.dial + Plan.gap.width }
        for (n, i) in cells.enumerated() { out.append((i, CGPoint(x: x + CGFloat(n / 2) * (Plan.cell.width + Plan.gap.width), y: y + CGFloat(n % 2) * step))) }
        x += CGFloat((cells.count + 1) / 2) * (Plan.cell.width + Plan.gap.width)
        if has(.who) { out.append((.who, CGPoint(x: x, y: y))); x += Plan.list + Plan.gap.width }
        let left = ((open.width - (x - Plan.gap.width)) / 2).rounded()          // 放得少时居中
        return out.map { ($0.0, CGPoint(x: $0.1.x + left, y: $0.1.y)) }
    }
    private var large: CGSize {
        if edge.isSide {
            let boxes = (has(.temperature) ? 2 : 0) + (has(.who) ? 2 : 0) + cells.count, both = has(.temperature) != has(.who)
            // 表盘和名单只有一个时，它旁边那两格先填满
            let rows = CGFloat(both ? 2 + max(0, cells.count - 2 + 1) / 2 : (boxes + 1) / 2)
            return CGSize(width: 80 + 2 * Plan.cell.width, height: 44 + rows * Plan.cell.height + (rows - 1) * Plan.gap.height + 22)
        }
        let cols = [has(.temperature) ? Plan.dial : 0, has(.who) ? Plan.list : 0].filter { $0 > 0 } + Array(repeating: Plan.cell.width, count: (cells.count + 1) / 2)
        // 只挑了一样读数时收成一行高，不在下面空一块
        let rows: CGFloat = has(.temperature) || has(.who) || cells.count > 1 ? 122 : Plan.cell.height
        return CGSize(width: 52 + cols.reduce(-Plan.gap.width) { $0 + $1 + Plan.gap.width }, height: (notch.map { $0.height + 12 } ?? 44) + rows + 22)
    }

    // MARK: 三种样子各多大

    /// 顶上那一行放得下要多宽。左边全看写“今天最高”，暂停时都写“已暂停”。围着刘海时两边各要放得下
    private var header: CGFloat {
        if edge.isSide { return 0 }; let mark = fresh == nil ? 0 : Mark.size + 4
        // 左边那句写不下就短写，见 isLong；短的那句和右边的按钮、小箭头要露在刘海外面
        if let notch { return notch.width + 2 * max(halt.map { $0.width + 38 } ?? 0, wide ? 94 + L("最高").over(24) : 0) }
        return max(wide && has(.temperature) ? 186 + L("今天最高").over(48) + mark : 0, halt.map { $0.width + 78 + mark } ?? 0)
    }
    /// 全看的左上角写不写得下整句“今天最高 102° 11:26”。写不下就只写“最高 102°”
    var isLong: Bool { notch.map { open.width >= $0.width + 308 + 2 * L("今天最高").over(48) } ?? true }
    /// 展开后写不写主时区几点。小巧横着的总写得下，岛会照着宽一点；别的宽窄不为它变，写得下才写：
    /// 小巧贴两侧的，挑了最费电的就没地方了；全看写在右上角按钮左边，围着刘海又不到 492 宽的不写，没有刘海的看左上角那句后面还剩多少
    var showsHome: Bool {
        guard let c = home else { return false }; let w = open.width, right = c.width + 54 + (fresh == nil ? 0 : Mark.size + 4)
        if !wide { return !edge.isSide || !has(.who) && note + 62 + L("整机").over() <= w - 36 }
        if let notch { return w >= notch.width + 308 && right <= (w - notch.width) / 2 }
        return right <= w - (halt.map { $0.width + 38 } ?? (has(.temperature) ? 146 + L("今天最高").over(48) : 96 + L("整机").over()))
    }
    /// 展开以后再少也不比收着时窄，不然鼠标停着的地方会跑到外面去
    private var least: CGFloat { edge.isSide ? 0 : isSplit ? 2 * wings.reach : compact.width }
    /// 宽取双数，正中间才落在整点上，字不发虚
    private func even(_ w: CGFloat) -> CGFloat { 2 * (w / 2).rounded(.up) }
    var open: CGSize { var s = wide ? large : small; s.width = even(max(s.width, header, least)); return s }
    var alert: CGSize { edge.isSide ? CGSize(width: 250, height: 138) : CGSize(width: even(max(472, least)), height: (notch.map { $0.height + 10 } ?? 22) + 94) }

    func size(_ m: Mode) -> CGSize { switch m { case .compact: compact; case .open: open; case .alert: alert } }
}
