import CoreGraphics
import Core

/// 一块屏幕：多大，哪儿不能压。坐标从它的左上角算起，y 朝下
struct Field: Equatable {
    /// 程序坞在哪条边、沿着边从哪到哪、从屏幕边上起占多厚
    struct Dock: Equatable { var edge: Edge; var span: ClosedRange<Double>; var depth: Double }

    var size: CGSize
    /// 刘海从哪到哪、多高。没有刘海是 nil
    var notch: CGRect?
    /// 菜单栏多高。这块屏上没有菜单栏是 0
    var menu = 0.0
    var dock: Dock?

    /// 停在菜单栏下面、程序坞旁边时，离它们多远
    static let air = 8.0

    private func length(_ e: Edge) -> Double { e.isSide ? size.height : size.width }

    /// 上边的正中间。有刘海就是刘海的正中间
    var middle: Double { Double(notch?.midX ?? size.width / 2) }
    /// 岛贴着顶边时要围着刘海，别的时候停在哪就是哪
    func wraps(_ e: Edge) -> Bool { e == .top && notch != nil }

    /// 停在哪条边、沿着边的哪儿，算出样子。size 只看宽、高、圆角、底盘。
    /// rest 是收起时多大：落在程序坞上还是旁边看它，不然收起时贴着边、一展开就跳到程序坞上面去了。
    /// clear 是要不要让开菜单栏：球要，停在它下面；岛不要，它就长在顶上，总在正中间
    func seat(_ s: Settings.Seat, _ size: Skin, rest: Skin? = nil, clear: Bool = false) -> Skin {
        let e = s.edge, all = length(e), rest = rest ?? size
        /// 沿着边的中点。两头连底盘都要在屏幕里，再留 6 点；两侧的上头还要让开菜单栏
        func along(_ q: Skin) -> Double {
            let half = (e.isSide ? q.h : q.w) / 2 + q.k + 6
            return max(min(s.at * all, all - half), half + (e.isSide ? menu : 0)).rounded()
        }
        var out = size, c = along(size), gap = 0.0
        if clear, e == .top, menu > 0 { gap = menu + Field.air }
        if let dock, dock.edge == e {
            let c0 = along(rest), half = (e.isSide ? rest.h : rest.w) / 2 + rest.k + Field.air
            if c0 + half > dock.span.lowerBound, c0 - half < dock.span.upperBound { gap = dock.depth + Field.air }
        }
        if e == .top, !clear { c = middle }
        // 没有边可贴，就没有底盘，四个角都圆
        if gap > 0 { out.k = -out.r }
        out = Skin([c, gap, out.w, out.h, out.r, out.k, 0, 0], e, in: self.size)
        out.x.round(); out.y.round()
        return out
    }

    /// 离哪条边最近，沿着那条边在哪儿
    func nearest(_ p: CGPoint) -> Settings.Seat {
        let far: [(Edge, Double)] = [(.top, p.y), (.bottom, size.height - p.y), (.left, p.x), (.right, size.width - p.x)]
        let e = far.min { $0.1 < $1.1 }!.0
        return Settings.Seat(e, min(1, max(0, e.isSide ? p.y / size.height : p.x / size.width)))
    }

    /// 弹出来的菜单挨着 p 摆在哪：平时在它的右下边，放不下就翻到左边、上面。
    /// 横竖都离 p 4 点，不盖住它：盖住了，菜单一出来就停在某一行上，再点一下就选中了。
    /// 菜单栏和程序坞从头到尾那一整条都不占，p 自己在里面也不占，还要再离 6 点：系统不许菜单挨得更近，会截短它，最底下的“退出”要滚下去才看得到
    func beside(_ p: CGPoint, _ s: CGSize) -> CGRect {
        func keep(_ e: Edge) -> Double { (dock?.edge == e ? dock!.depth : 0) + 6 }
        let right = size.width - keep(.right), low = size.height - keep(.bottom), x = max(p.x + 4, keep(.left)), y = max(p.y + 4, menu + 6)
        return CGRect(x: x + s.width <= right ? x : min(p.x - 4, right) - s.width, y: y + s.height <= low ? y : min(p.y - 4, low) - s.height, width: s.width, height: s.height)
    }

    /// 球和岛快叠上时，球沿着自己那条边往旁边让，让到隔 8 点的地方。taken 是岛占着的地方，连底盘。
    /// balls 是照多大让，从大到小，最后一个是收起时的：照大的让不开，就照下一个；都让不开就不动。
    /// 收起时本来就碰不到的，是他特意放在这一头的：只在这一头让，不跳到岛的另一边去
    func aside(_ s: Settings.Seat, _ balls: [Skin], from taken: CGRect?) -> Settings.Seat {
        guard let taken, let rest = balls.last else { return s }; let up = s.edge.isSide, low = up ? taken.minY : taken.minX, high = up ? taken.maxY : taken.maxX
        func room(_ at: Double, _ ball: Skin) -> CGRect { seat(.init(s.edge, at), ball, rest: rest, clear: true).whole(s.edge) }
        /// 挨着岛的哪一头放得下。在程序坞上面没有底盘，到了旁边又有，大小差一圈：照原处的大小算了不够，照那儿的再算一回
        func spot(_ after: Bool, _ ball: Skin) -> Double? {
            var at = s.at
            for _ in 0..<2 {
                let q = room(at, ball), half = (up ? q.height : q.width) / 2 + Field.air; at = (after ? high + half : low - half) / length(s.edge)
                if !room(at, ball).intersects(taken) { return at }
            }
            return nil
        }
        let here = room(s.at, rest), stays = !here.intersects(taken), after = up ? here.midY > taken.midY : here.midX > taken.midX
        for ball in balls {
            if !room(s.at, ball).intersects(taken) { return s }
            if let at = spot(after, ball) ?? (stays ? nil : spot(!after, ball)) { return .init(s.edge, at) }          // 先往近的那头让
        }
        return s
    }
}
