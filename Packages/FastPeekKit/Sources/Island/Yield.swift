/// 岛贴着上边收着时，怎么给菜单栏上别人的东西让路。只认鼠标在哪、什么时候、谁打开着，不碰系统，也不管画成什么样。
///
/// 左边的菜单不等点：鼠标到了左边那截跟前就让开，离开半秒再回来；离得远，或者只是有菜单打开着，都不动。右边的图标看归谁管，见 Way。
/// 两边各数各的半秒
struct Yield: Equatable {
    /// 右边被盖住的图标怎么回来
    enum Way: Equatable {
        /// 没盖住谁，不用让
        case none
        /// 系统收着，双箭头是它画的。鼠标一碰到箭头我们就让开，抢在点下去之前
        case touch
        /// 我们收着，双箭头也是我们画的，点一下才让
        case click
        /// 菜单栏本来就放不下，归系统管。点了它的箭头，图标排到刘海左边，岛的两边都让，再点一下才算完
        case system
        /// 收不走，或者还没量好：鼠标从旁边进了右半截菜单栏就让
        case near
    }
    /// 鼠标在哪：不在菜单栏里、停在岛上、在左边那截跟前、在左半截里离得远的地方、在右半截、在双箭头上
    enum Spot: Equatable { case off, isle, left, far, right, arrow }

    /// 离开多久才回来，也是拖着文件在箭头上停多久算点开；碰到箭头让开以后，多久以内跟着点下去的那一下不算
    static let pause = 0.5, grace = 1.0
    /// 有菜单打开着、左边还没让时，隔多久看一眼鼠标：那时它归开菜单的软件管，我们不一定收得到它动
    static let peek = 0.1

    /// 左边让着、右边让着、系统的双箭头点开着
    private(set) var shy = false, out = false, over = false
    /// 有菜单打开着，有图标弹的小窗口打开着
    private(set) var menu = false, pop = false
    private(set) var spot = Spot.off
    /// 到这个时候再来叫一次 tick。不用再叫是空的
    private(set) var due: Double?
    /// 归谁管。换了就从头来
    var way = Way.none { didSet { if way != oldValue { if over { shy = false }; over = false; out = way == .near && out; isKept = false; bye = -.infinity } } }
    /// 左边、右边各从几时起用不着让了，从那一刻数半秒。还用得着、本来就没让的是空的
    private var left: Double?, right: Double?
    /// 几时碰到箭头让开的；几时点了要收起系统的双箭头；拖着东西停在箭头上，从几时起
    private var met = -Double.infinity, bye = -Double.infinity, drag: Double?
    /// 读屏软件按开的。鼠标不在那儿，不能数半秒就收，要等再按一下
    private var isKept = false

    /// 让开以后还得接着让。左边：鼠标还在跟前，或者菜单还没关。右边：鼠标还没离开菜单栏，或者正用着图标弹出来的东西
    private var holdsLeft: Bool { over || menu || spot == .left }
    private var holdsRight: Bool { over || menu || pop || isKept || (spot != .off && spot != .isle) }
    /// 能不能展开。菜单、小窗口开着，或者刘海左边正摆着图标时，不去盖它们
    var canOpen: Bool { !menu && !pop && !over }

    /// 鼠标动了。held 是左键按着，多半拖着东西
    mutating func move(_ s: Spot, held: Bool, at t: Double) {
        let was = spot; spot = s; if s != .off { isKept = false }
        if s != .arrow || !held || out { drag = nil } else if drag == nil { drag = t }
        if way == .touch, s == .arrow, was != .arrow, !held, !out { out = true; met = t }
        settle(t)
    }
    /// 点了双箭头。voice 是读屏软件按的
    mutating func tap(at t: Double, voice: Bool = false) {
        switch way {
        case .none, .near: return
        // 先猜它要开了，左边先让；半秒里没真的开，自己就回来。右边不能抢着动：箭头还没接到这一下就挪走，就点空了
        case .system: if over { bye = t } else { bye = -.infinity; shy = true }
        case .touch where out && t - met < Yield.grace: return
        case .touch, .click: out.toggle(); isKept = voice && out
        }
        left = nil; right = nil; settle(t)
    }
    /// 系统的双箭头真的点开了、收起来了。不是点它收的（让开以后都放得下，它自己没了），两边照平常的规矩，用不着了再回来
    mutating func spread(_ on: Bool, at t: Double) {
        guard way == .system, on != over else { return }; over = on
        if on { shy = true; out = true } else if t - bye < Yield.pause { shy = false; out = false }
        left = nil; right = nil; settle(t)
    }
    /// 菜单关了，过半秒再看一眼：鼠标正停在岛上没动的，好接着展开
    mutating func menu(_ on: Bool, at t: Double) { let was = menu; menu = on; settle(t); if was, !on { due = due ?? t + Yield.pause } }
    mutating func pop(_ on: Bool, at t: Double) { pop = on; settle(t) }
    /// 到点了
    mutating func tick(at t: Double) {
        guard let d = due, t >= d else { return }; due = nil
        if let g = drag, t >= g + Yield.pause { drag = nil; if way == .touch || way == .click { out = true; met = t } }
        if let l = left, t >= l + Yield.pause { shy = false }; if let r = right, t >= r + Yield.pause { out = false }; settle(t)
    }

    private mutating func settle(_ t: Double) {
        if spot == .left { shy = true }; if way == .near, spot == .right || spot == .arrow { out = true }
        left = !shy || holdsLeft ? nil : left ?? t; right = !out || holdsRight ? nil : right ?? t
        // 让着的时候隔半秒也看一眼，漏了它离开的消息也回得来。系统的双箭头点开着时不催人，不用看
        var d = (shy || out) && !over ? t + Yield.pause : .infinity; if menu, !shy { d = t + Yield.peek }
        for s in [left, right, drag] { if let s { d = min(d, s + Yield.pause) } }; due = d.isFinite ? d : nil
    }
}
