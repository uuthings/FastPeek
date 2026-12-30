import Testing
@testable import Island

/// 给菜单栏上别人的东西让路。时间都是随手给的
@MainActor @Suite struct 让路 {
    private struct Bench { var y = Yield(), t = 0.0
        init(_ w: Yield.Way = .none) { y.way = w }
        /// 过 s 秒，该叫的都叫到
        mutating func go(_ s: Double) { let end = t + s; while let d = y.due, d <= end { t = d; y.tick(at: d) }; t = end }
        mutating func move(_ s: Yield.Spot, held: Bool = false) { y.move(s, held: held, at: t) }
        mutating func tap(voice: Bool = false) { y.tap(at: t, voice: voice) }
        mutating func menu(_ on: Bool) { y.menu(on, at: t) }
        mutating func pop(_ on: Bool) { y.pop(on, at: t) }
        mutating func spread(_ on: Bool) { y.spread(on, at: t) }
    }

    @Test func 鼠标到了左边那截跟前就让开离开半秒回来() {
        var b = Bench(); b.move(.far); b.go(3); #expect(!b.y.shy && b.y.due == nil, "进了左半截但离得远，一动不动，也不用老看"); b.move(.left); #expect(b.y.shy && !b.y.out && b.y.canOpen); b.go(3); #expect(b.y.shy, "一直停在那儿就一直让着")
        b.move(.off); b.go(0.45); #expect(b.y.shy); b.go(0.1); #expect(!b.y.shy && b.y.due == nil)
        // 半秒从离开那一刻数起，中间又回来就不算
        b.move(.left); b.move(.off); b.go(0.4); b.move(.left); b.go(0.4); #expect(b.y.shy); b.move(.isle); b.go(0.3); b.move(.off); b.go(0.25); #expect(!b.y.shy, "离开以后在别处动，不重新数")
        b.move(.left); b.move(.far); b.go(0.45); #expect(b.y.shy); b.go(0.1); #expect(!b.y.shy && b.y.due == nil, "还在菜单栏里，离远了一样回来")
        // 在边上来回，半秒里又回到跟前就一直让着
        for _ in 0..<40 { b.move(.left); b.go(0.02); b.move(.far); b.go(0.4); #expect(b.y.shy) }
    }
    @Test func 从岛上和右边过都不动左边() { var b = Bench(); for s in [Yield.Spot.isle, .right, .off, .arrow, .far, .off] { b.move(s); #expect(!b.y.shy && !b.y.out) } }
    @Test func 有菜单开着不展开左边还是看鼠标远近() {
        var b = Bench(); b.move(.far); b.menu(true); #expect(!b.y.shy && !b.y.canOpen); b.move(.off); b.go(30); #expect(!b.y.shy, "开着的是远处的菜单，和岛挨不着"); #expect((b.y.due ?? .infinity) - b.t <= 0.11, "鼠标动了不一定有人告诉它，自己勤看着")
        b.move(.left); #expect(b.y.shy); b.move(.off); b.go(30); #expect(b.y.shy, "已经让开的，菜单没关就先不回来"); b.menu(false); #expect(b.y.shy && b.y.canOpen); b.go(0.6); #expect(!b.y.shy && b.y.due == nil)
        b.menu(true); b.go(9); b.menu(false); #expect(b.y.due == b.t + 0.5, "再看最后一眼，鼠标可能正停在岛上"); b.go(0.6); #expect(b.y.due == nil, "以后就不看了")
    }
    @Test func 两边各数各的() {
        var b = Bench(.touch); b.move(.arrow); b.move(.far); b.go(9); #expect(b.y.out && !b.y.shy, "右边一直让到离开菜单栏，左边离得远不动"); b.move(.left); #expect(b.y.out && b.y.shy); b.move(.far); b.go(0.45); #expect(b.y.shy); b.go(0.1); #expect(b.y.out && !b.y.shy, "左边自己先回来")
        b.move(.left); b.move(.off); b.go(0.45); #expect(b.y.out && b.y.shy); b.go(0.1); #expect(!b.y.out && !b.y.shy && b.y.due == nil)
    }

    @Test func 归系统收着时碰到箭头就让开() {
        var b = Bench(.touch); b.move(.right); #expect(!b.y.out, "没碰到箭头不让"); b.move(.arrow); #expect(b.y.out && !b.y.shy)
        b.go(0.4); b.tap(); #expect(b.y.out, "头一秒里跟着点下去的那一下不算"); b.go(0.7); b.tap(); #expect(!b.y.out, "过了一秒再点，收回去")
        b.go(2); #expect(!b.y.out, "鼠标还停在箭头上，不会又让开"); b.move(.right); b.move(.arrow); #expect(b.y.out)
        b.move(.right); b.go(9); #expect(b.y.out, "在图标上停着就一直让着"); b.move(.isle); b.go(0.6); #expect(!b.y.out)
    }
    @Test func 离开菜单栏半秒右边回来() { for w in [Yield.Way.touch, .click] { var b = Bench(w); if w == .touch { b.move(.arrow) } else { b.move(.arrow); b.tap() }; #expect(b.y.out); b.move(.off); b.go(0.45); #expect(b.y.out); b.go(0.1); #expect(!b.y.out && b.y.due == nil) } }
    @Test func 自己画的箭头点一下才让再点一下回去() { var b = Bench(.click); b.move(.arrow); b.go(5); #expect(!b.y.out); b.tap(); #expect(b.y.out); b.go(0.2); b.tap(); #expect(!b.y.out) }
    @Test func 点开的图标弹着小窗口就一直让着() {
        var b = Bench(.touch); b.move(.arrow); b.move(.right); b.pop(true); b.move(.off); b.go(60); #expect(b.y.out && !b.y.canOpen, "鼠标到小窗口里去了，岛不能回来，也不展开"); b.pop(false); b.go(0.4); #expect(b.y.out); b.go(0.2); #expect(!b.y.out && b.y.canOpen)
        // 图标弹的是菜单，也一样
        b.move(.arrow); b.move(.right); b.menu(true); b.move(.off); b.go(60); #expect(b.y.out && !b.y.shy); b.menu(false); b.go(0.6); #expect(!b.y.out)
    }
    @Test func 归系统管的点开了两边都让着再点一下才算完() {
        var b = Bench(.system); b.move(.arrow); b.go(3); #expect(!b.y.shy && !b.y.out, "碰到不算"); b.tap(); #expect(b.y.shy && !b.y.out && !b.y.over, "左边先让；右边不能抢着动，箭头还没接到这一下"); b.go(0.15); b.spread(true); #expect(b.y.shy && b.y.out && b.y.over && !b.y.canOpen)
        b.move(.off); b.go(600); #expect(b.y.shy && b.y.out && b.y.due == nil, "一直开着，不催人，也不用老看"); b.move(.left); b.move(.off); b.go(1); #expect(b.y.shy && b.y.out); b.move(.arrow); b.tap(); #expect(b.y.out, "等它真的收了"); b.go(0.15); b.spread(false); #expect(!b.y.shy && !b.y.out && !b.y.over && b.y.canOpen, "点它收的，马上回来")
        // 点了没开成：半秒后左边自己回来
        b.go(1); b.tap(); #expect(b.y.shy); b.go(0.6); #expect(!b.y.shy && !b.y.over && b.y.canOpen && b.y.due == nil)
        // 不是点它收的：图标都放得下了，它自己没了。鼠标还在右边就先让着，离开半秒再回来
        b.tap(); b.go(0.1); b.spread(true); b.go(0.1); b.spread(false); #expect(b.y.out && b.y.shy && b.y.canOpen); b.go(5); #expect(b.y.out && !b.y.shy, "左边那儿没有图标了，鼠标也不在，先回来"); b.move(.off); b.go(0.6); #expect(!b.y.out && !b.y.shy && b.y.due == nil)
        // 从别处收的，鼠标不在菜单栏里
        b.spread(true); b.go(9); #expect(b.y.out && b.y.shy); b.spread(false); b.go(0.6); #expect(!b.y.out && !b.y.shy); var c = Bench(.touch); c.spread(true); #expect(!c.y.over && !c.y.out, "不归系统管的不听这个")
    }
    @Test func 收不走的鼠标从旁边进来就让() { var b = Bench(.near); b.move(.isle); #expect(!b.y.out, "从下面直接上去碰到的是岛"); b.move(.right); #expect(b.y.out); b.go(9); #expect(b.y.out); b.move(.off); b.go(0.6); #expect(!b.y.out); b.tap(); #expect(!b.y.out) }

    @Test func 拖着文件停在箭头上半秒算点开() {
        for w in [Yield.Way.touch, .click] {
            var b = Bench(w); b.move(.right, held: true); b.move(.arrow, held: true); #expect(!b.y.out, "拖着的碰到不算"); b.go(0.4); #expect(!b.y.out); b.go(0.2); #expect(b.y.out); b.move(.right, held: true); b.go(5); #expect(b.y.out); b.move(.off); b.go(0.6); #expect(!b.y.out)
            b.move(.arrow, held: true); b.go(0.3); b.move(.right, held: true); b.go(3); #expect(!b.y.out, "没停够半秒就走了")
        }
        var s = Bench(.system); s.move(.arrow, held: true); s.go(3); #expect(!s.y.over, "系统的箭头替不了人点")
    }
    @Test func 读屏软件按开的等它再按() { var b = Bench(.touch); b.tap(voice: true); #expect(b.y.out); b.go(60); #expect(b.y.out, "鼠标不在那儿，不能数半秒就收"); b.go(1); b.tap(voice: true); #expect(!b.y.out); b.tap(voice: true); b.move(.right); b.move(.off); b.go(0.6); #expect(!b.y.out, "换成用鼠标了，照鼠标的规矩") }
    @Test func 换了归谁管就从头来() {
        var b = Bench(.system); b.move(.arrow); b.tap(); b.spread(true); b.y.way = .none; #expect(!b.y.shy && !b.y.over && !b.y.out && b.y.canOpen); b.y.way = .touch; b.move(.off); b.move(.arrow); #expect(b.y.out); b.y.way = .none; #expect(!b.y.out)
        var c = Bench(.near); c.move(.right); c.y.way = .touch; #expect(!c.y.out, "收好了，不用整个让开了")
    }
    /// 随便乱动，最后鼠标走开、菜单和小窗口都关了：一秒以后都得回来，也不能留着计时
    @Test func 不会让开了就回不来() {
        var r = SystemRandomNumberGenerator(); let spots: [Yield.Spot] = [.off, .isle, .left, .far, .right, .arrow], ways: [Yield.Way] = [.none, .touch, .click, .system, .near]
        for _ in 0..<3000 {
            var b = Bench(ways.randomElement(using: &r)!)
            for _ in 0..<12 {
                let was = b.y.shy; switch Int.random(in: 0..<10, using: &r) { case 0...3: b.move(spots.randomElement(using: &r)!, held: Int.random(in: 0..<4, using: &r) == 0); case 4: b.tap(); case 5: b.menu(.random()); case 6: b.pop(.random()); case 7: b.y.way = ways.randomElement(using: &r)!; case 8: b.spread(.random()); default: b.tap(voice: true) }
                #expect(!b.y.out || b.y.way != .none); #expect(was || !b.y.shy || b.y.spot == .left || b.y.way == .system, "鼠标不在跟前，左边不能自己让开"); #expect(!b.y.over || b.y.way == .system && b.y.shy && b.y.out); b.go(Double.random(in: 0...1.2, using: &r))
            }
            b.menu(false); b.pop(false); b.move(.right); b.move(.off); b.go(1.1); #expect(b.y.out == b.y.over && b.y.shy == b.y.over && b.y.due == nil, "\(b.y)")
        }
    }
}
