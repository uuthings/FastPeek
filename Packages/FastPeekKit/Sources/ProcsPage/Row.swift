import AppKit
import Core
import Kit

/// 表里的格子，照定稿量的，从卡片的左边算起。行两头各离卡边 10，右边那 10 是滚动条的位置
enum Grid {
    static let width: CGFloat = 876, left: CGFloat = 10, right: CGFloat = 866
    /// 三个小图标：从哪儿开始、点得着的有多大、隔多远放下一个。“操作”两个字和头一个图标对齐
    static let tools: CGFloat = 768, tool: CGFloat = 28, step: CGFloat = 32, words: CGFloat = 774
    /// 表头占多高，行从这儿开始
    static let head: CGFloat = 44
    /// 数右边对齐到这么宽，单位跟在后面
    static let digits: CGFloat = 28

    /// 占着端口的那张表没有子进程要收放，图标和名字往左靠
    static func icon(_ k: Roster.Kind) -> CGFloat { k == .ports ? 16 : 32 }
    static func name(_ k: Roster.Kind) -> CGFloat { icon(k) + 28 }
    /// 表头写在哪，格子里的也从这里写起；和这一列有多宽
    static func place(_ c: Column, _ k: Roster.Kind) -> (x: CGFloat, width: CGFloat) {
        switch (c, k) {
        case (.name, .ports): (16, 202)
        case (.name, _): (32, 190)
        case (.port, _): (218, 200)
        case (.reach, _): (418, 124)
        case (.cpu, .ports): (542, 76)
        case (.memory, .ports): (618, 84)
        case (.cpu, _): (222, 76)
        case (.memory, _): (298, 84)
        case (.gpu, _): (382, 72)
        case (.io, _): (454, 88)
        case (.net, _): (542, 88)
        case (.power, _): (630, 72)
        case (.age, _): (702, 72)
        }
    }
    static func x(_ c: Column, _ k: Roster.Kind) -> CGFloat { place(c, k).x }
    static func width(_ c: Column, _ k: Roster.Kind) -> CGFloat { place(c, k).width }
    /// 名字最多写多宽，离后面的数留 8
    static func room(_ k: Roster.Kind) -> CGFloat { x(k.columns[0], k) - name(k) - 8 }
}

extension Tool {
    var icon: Glyph.Name { switch self { case .info: .info; case .quit: .quit; case .kill: .kill } }
}

/// 一行里的小图标先画成图，几十行共用一张。Kit 的 Glyph 一个就是一块 NSView，一屏要七十多个，太多
struct Art {
    /// 三个图标一排。平时灰；停着、选中的那一行深一档，强制退出变红；退不了的，后两个一直是淡的
    private let calm, lit, calmOff, litOff: CGImage
    let twist, twistLit: CGImage

    init(_ ink: Ink, _ scale: CGFloat) {
        let paths = Tool.allCases.map { Self.path($0.icon, 16) }
        func row(_ isLit: Bool, _ canQuit: Bool) -> CGImage {
            Self.draw(Grid.step * 2 + Grid.tool, Grid.tool, scale) { c in
                c.setLineWidth(1.5)
                for (i, t) in Tool.allCases.enumerated() {
                    let isOff = t != .info && !canQuit
                    c.setStrokeColor(isOff ? ink.tick2.copy(alpha: 0.4)! : !isLit ? ink.tick2 : t == .kill ? ink.hot : ink.ink); c.addPath(paths[i].moved(6 + CGFloat(i) * Grid.step, 6)); c.strokePath()
                }
            }
        }
        func turn(_ color: CGColor) -> CGImage { Self.draw(12, 12, scale) { c in c.setStrokeColor(color); c.setLineWidth(1.8); c.addPath(Self.path(.next, 12)); c.strokePath() } }
        calm = row(false, true); lit = row(true, true); calmOff = row(false, false); litOff = row(true, false); twist = turn(ink.ink2); twistLit = turn(ink.ink)
    }
    func tools(isLit: Bool, canQuit: Bool) -> CGImage { canQuit ? isLit ? lit : calm : isLit ? litOff : calmOff }
    /// 右键菜单里的那个。颜色跟着菜单走，强制退出是红的
    static func sign(_ t: Tool, _ ink: Ink) -> NSImage {
        let p = path(t.icon, 16), i = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.setLineCap(.round); c.setLineJoin(.round); c.setLineWidth(1.5); c.setStrokeColor(t == .kill ? ink.hot : CGColor(gray: 0, alpha: 1)); c.addPath(p); c.strokePath(); return true
        }
        i.isTemplate = t != .kill; return i
    }
    /// Glyph 的路径没有对外给，从它的图层上取
    static func path(_ n: Glyph.Name, _ size: CGFloat) -> CGPath {
        (Glyph(n, size, 1, CGColor(gray: 0, alpha: 1)).layer?.sublayers?.first as? CAShapeLayer)?.path ?? CGMutablePath()
    }
    private static func draw(_ w: CGFloat, _ h: CGFloat, _ k: CGFloat, _ f: (CGContext) -> Void) -> CGImage {
        let c = CGContext(data: nil, width: Int(w * k), height: Int(h * k), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: h * k); c.scaleBy(x: k, y: -k); c.setLineCap(.round); c.setLineJoin(.round)
        f(c); return c.makeImage()!
    }
}
private extension CGPath {
    func moved(_ x: CGFloat, _ y: CGFloat) -> CGPath { var t = CGAffineTransform(translationX: x, y: y); return copy(using: &t) ?? self }
}

/// 一行要用到的图层，里面的坐标和 Grid 一样从卡片的左边算起。行是轮着用的：滚出去的马上拿去画滚进来的，所以每一样都能换掉。
/// 字没变的格子不会重画，TextLine 自己会比；位置只在换成另一种行（软件、子进程）、另一种表时才重摆。
final class Row {
    let layer = Layer()
    private(set) var key: Roster.Key?
    private var line: Roster.Line?, isChild: Bool?, kind = Roster.Kind.all, by = Column.name
    private let ink: Ink, art: Art
    /// 选中的底、停着的底、停在哪个小图标上的底
    private let mark = Layer(), over = Layer(), lit = Layer()
    private let bar = Layer(), icon = Layer(), twist = Layer(), tools = Layer(), name = TextLine(), age = TextLine(), cells = Roster.Kind.all.columns.map { _ in TextLine() }

    init(_ ink: Ink, _ art: Art, scale: CGFloat) {
        self.ink = ink; self.art = art; layer.anchorPoint = .zero; tools.anchorPoint = .zero; bar.anchorPoint = CGPoint(x: 0, y: 0.5)
        for l in [mark, over] { l.cornerRadius = 8; l.opacity = 0 }; mark.backgroundColor = ink.accentWash; mark.borderColor = ink.accent; over.backgroundColor = ink.ink.copy(alpha: 0.055)
        lit.cornerRadius = 6; lit.isHidden = true; bar.backgroundColor = ink.accentWash
        for l in [mark, over, bar, icon, lit, twist, tools, name, age] + cells { l.contentsScale = scale; layer.addSublayer(l) }
    }
    private func arrange(_ child: Bool, _ k: Roster.Kind) {
        guard child != isChild || k != kind else { return }
        isChild = child; kind = k; let h = child ? Roster.childHeight : Roster.rowHeight, base = h / 2 + 5
        layer.bounds = CGRect(x: Grid.left, y: 0, width: Grid.right - Grid.left, height: h); mark.frame = layer.bounds; over.frame = layer.bounds
        icon.isHidden = child; icon.frame = CGRect(x: Grid.icon(k), y: 7, width: 20, height: 20); twist.frame = Self.fold.insetBy(dx: 4, dy: 4)
        name.put(Grid.name(k), base - 0.5); age.put(Grid.x(.age, k), base - 0.5)
        for (c, l) in zip(k.columns, cells) { l.put(Grid.x(c, k), c == .reach ? base - 0.5 : base) }
        for l in cells.dropFirst(k.columns.count) { l.set([]) }
        tools.bounds = CGRect(x: 0, y: 0, width: Grid.step * 2 + Grid.tool, height: Grid.tool); tools.position = CGPoint(x: Grid.tools, y: (h - Grid.tool) / 2)
    }

    /// 写上这一行
    func show(_ l: Roster.Line, _ r: Roster) {
        let p = l.proc, k = r.choice.kind, isSame = key == l.key && by == r.choice.by, isEnded = l.state == .ended, color = l.isChild ? ink.ink2 : ink.ink
        key = l.key; line = l; by = r.choice.by; arrange(l.isChild, k); layer.opacity = isEnded ? 0.45 : 1
        // 换了一行，上一行没走完的动画不能留着
        if !isSame { bar.removeAllAnimations(); twist.removeAllAnimations() }
        // 属于哪个软件就用那个软件的图标，一眼看出是哪边的
        if !l.isChild { icon.contents = AppIcon.image(l.owner ?? p) }
        twist.isHidden = l.kids == 0; if l.kids > 0 { turn(l.isOpen, isSame) }
        name.set(Self.title(l, Grid.room(k), color, ink))
        let share = r.share(l), w = max(2, ((Grid.width(by, k) - 8) * CGFloat(share)).rounded()), time = isSame && share > 0 ? Motion.slow : 0
        bar.isHidden = share == 0; bar.position = CGPoint(x: Grid.x(by, k) - 4, y: layer.bounds.midY)
        // 比两个圆角还窄时，圆角跟着收，不然画成竖的椭圆
        Motion.set(bar, "bounds", to: CGRect(x: 0, y: 0, width: w, height: 22), time); Motion.set(bar, "cornerRadius", to: min(6, w / 2), time)
        for (c, cell) in zip(k.columns, cells) {
            switch c {
            // 端口放开了也留着，才知道说的是哪个
            case .port: cell.set(Ports.runs(l.ports, ink))
            // 别的电脑也连得上，才是要留意的，深一档
            case .reach: cell.set(isEnded ? "" : Ports.reach(l.isExposed), Fonts.text(), l.isExposed ? ink.ink : ink.ink2, limit: Grid.width(c, k) - 8)
            default: cell.set(isEnded ? [] : Self.figure(r.value(p, c), c.rank!, color, ink, isChild: l.isChild))
            }
        }
        let isStuck = l.state == .stuck
        age.set(isEnded ? l.ending : isStuck ? L("未退出") : p.started.map { Roster.age(r.time.timeIntervalSince($0)) } ?? "—", Fonts.text(Size.note, isStuck ? .semibold : .regular), isStuck ? ink.ink : ink.ink2, limit: Grid.width(.age, k) - 8)
        tools.isHidden = !l.isAlive
    }

    /// 选中、停着时垫上底，图标深一档。part 是鼠标停在这一行的哪儿；ring：键盘停在表里，选中的描一圈
    func paint(isPicked: Bool, part: Sheet.Part?, isDown: Bool, ring: Bool) {
        guard let line else { return }; let isOver = part != nil
        mark.opacity = isPicked ? 1 : 0; mark.borderWidth = isPicked && ring ? 2 : 0; Motion.set(over, "opacity", to: Float(isOver ? 1 : 0), Motion.fast)
        tools.contents = art.tools(isLit: isPicked || isOver, canQuit: line.can(.quit)); twist.contents = part == .twist ? art.twistLit : art.twist
        switch part {
        case .twist: put(Self.fold, isDown ? ink.press : ink.veil)
        case .tool(let t) where line.can(t): put(Self.spot(t, layer.bounds.height), isDown ? ink.press : t == .kill ? ink.hotWash : ink.veil)
        default: lit.isHidden = true
        }
    }
    private func put(_ at: CGRect, _ color: CGColor) { lit.frame = at; lit.backgroundColor = color; lit.isHidden = false }
    /// 收放子进程的小箭头，点得着的这么大
    static let fold = CGRect(x: 12, y: 7, width: 20, height: 20)
    /// 哪个图标在一行里的哪儿。子进程那种矮一档的行，也矮一点
    static func spot(_ t: Tool, _ h: CGFloat) -> CGRect { let s = min(Grid.tool, h); return CGRect(x: Grid.tools + CGFloat(t.rawValue) * Grid.step, y: (h - s) / 2, width: Grid.tool, height: s) }

    /// 名字，后面浅一档写它属于谁，子进程写进程号。写不下时先截名字；属于谁也长的，最少给它留 80 点，不然认不出是谁
    static func title(_ l: Roster.Line, _ room: CGFloat, _ color: CGColor, _ ink: Ink) -> [TextLine.Run] {
        let name = l.proc.name, font = Fonts.text(), small = Fonts.text(Size.note), gap: CGFloat = 8
        guard let after = l.isChild ? L("进程号 %@", String(l.proc.id)) : l.whose else { return [.init(name, font, color, limit: room)] }
        let need = ceil(ProcsPane.width(after, small)) + 1, most = room - gap - (l.isChild ? need : min(80, need))
        return [.init(name, font, color, limit: most), .init(after, small, ink.ink2, gap: gap, limit: room - gap - min(most, ProcsPane.width(name, font)))]
    }
    /// 名字、属于谁，有一个没写全
    static func isCut(_ l: Roster.Line, _ k: Roster.Kind, _ ink: Ink) -> Bool { title(l, Grid.room(k), ink.ink, ink).contains { ProcsPane.width($0.text, $0.font) > $0.limit } }

    /// 数右边对齐，单位跟在后面，上下都对得齐
    static func figure(_ v: Double?, _ rank: Rank, _ color: CGColor, _ ink: Ink, isChild: Bool = false) -> [TextLine.Run] {
        let font = Fonts.number(Size.row); func one(_ s: String, _ c: CGColor) -> TextLine.Run { .init(s, font, c, width: Grid.digits) }
        guard let v else { return [one(Snapshot.unknown.number, ink.ink2)] }
        let shown = Roster.shown(v, rank)
        // 子进程没在用的空着：展开一个浏览器有几十行，满眼的 0 会盖住真在用的
        if shown == 0 { return isChild ? [] : [one("0", ink.ink2)] }
        var a = Format.by(rank, v)
        // 10 以下一律留一位小数，1 写成 1.0，上下才对得上。只有整数的那几种单位不用
        if a.number.count == 1, !["MB", "KB", "KB/s", "Kbps"].contains(a.unit) { a.number += ".0" }
        // 几百行里大半是“<0.1%”，浅一档，真在占的才显眼
        return [one(a.number, shown == 0.01 ? ink.ink2 : color), .init(a.unit, Fonts.number(Size.note), ink.ink2, gap: 2)]
    }
    private func turn(_ open: Bool, _ moves: Bool) { Motion.set(twist, "transform.rotation.z", to: open ? CGFloat.pi / 2 : 0, moves ? Motion.move : 0) }
}
