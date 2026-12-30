import Foundation
import Testing
@testable import Island

/// 一条假的菜单栏，照 docs/03 里量过的规矩排：图标从右往左一个挨一个，数大的靠左。macOS 27 上左边沿离刘海不到 19.5 点的，连它左边的
/// 一起收走，都停在一处，右边沿比剩下的头一个少 8 点；太宽的左边卡住，右边沿就不准了；比半块屏还宽的只丢掉它自己。动过以后 0.08 秒才停稳
@MainActor private final class FakeBar: Slots {
    struct Icon { var id: Int, width: Double, rank: Double }
    struct Spot { var id: Int, left: Double, right: Double, isHidden: Bool; var width: Double { right - left } }
    static let blank = -1, mine = -3, marks = [-4, -5]
    let width = 1728.0; var notch: Double? = 957
    /// 钟和控制中心左边从哪开始
    var from = 1560.0, icons: [Icon] = []
    var folds = true, isFree = true, isHere = true, number: Double?
    /// 撑宽了也不收别人的，像系统哪天改了规矩；自己的图标挪不动
    var isStubborn = false, isStuck = false
    /// 报的位置每回都不一样，像系统哪天改了规矩
    var isWild = false; private var asked = 0
    /// 系统的双箭头正点开着：收走的都摆到刘海左边。都放得下了，它自己就没了
    var isSpread = false
    /// 点一下系统的双箭头。没有收走谁时没有它
    func press() { if isSpread || row.contains(where: \.isHidden) { isSpread.toggle(); shift(own: false) } }
    private(set) var length: Double?, isOpen: Bool?, rank = 0.0, count = 0
    /// 放过、挪过几回空白图标；还没停稳就来读了几回
    private(set) var plugs = 0, early = 0

    // 时间是假的
    private(set) var now = 0.0; private var jobs: [(at: Double, run: () -> Void)] = [], changed = -1.0
    var onMove: () -> Void = {}
    func wait(_ s: Double, _ run: @escaping () -> Void) { jobs.append((now + s, run)) }
    func go(_ s: Double = 20) { let end = now + s; while let i = jobs.indices.filter({ jobs[$0].at <= end }).min(by: { jobs[$0].at < jobs[$1].at }) { let j = jobs.remove(at: i); now = max(now, j.at); j.run() }; now = end }
    /// 一秒里还有事要做。十秒后才轮到的那种只是记个数
    var isBusy: Bool { jobs.contains { $0.at < now + 1 } }
    private var beat = 0
    /// 有东西挪了：系统 0.04 秒后告诉空白图标，真的那边再等 0.06 秒才说
    func shift(own: Bool = true) { if own { changed = now }; beat += 1; let b = beat; wait(0.1) { [unowned self] in guard b == beat else { return }; if !row.contains(where: \.isHidden) { isSpread = false }; if length != nil || count > 0 { onMove() } } }
    private func calm<T>(_ v: T?) -> T? { if now - changed < 0.08 { early += 1; return nil }; return v }

    /// 从右往左排好
    var row: [Spot] {
        var all = icons; if let length { all.append(Icon(id: Self.blank, width: length + 16, rank: rank)) }; all += Self.marks.prefix(count).map { Icon(id: $0, width: 18, rank: .infinity) }
        var x = from, gone = false, out: [Spot] = []
        for i in all.enumerated().sorted(by: { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }).map(\.element) {
            if folds, i.id == Self.blank, isStubborn && i.width > 60 || i.width > width / 2 { out.append(Spot(id: i.id, left: x - i.width - 8, right: x - 8, isHidden: true)); continue }
            var l = x - i.width; if let notch { gone = folds ? gone || l < notch + 19.5 : l < notch }
            if folds, gone, isSpread { let r = out.last { $0.isHidden }?.left ?? notch! - 186 - 20; out.append(Spot(id: i.id, left: r - i.width, right: r, isHidden: true)); continue }
            if folds, gone { l = max(x - 8 - i.width, notch! - 143.5); out.append(Spot(id: i.id, left: l, right: l + i.width, isHidden: true)) } else { out.append(Spot(id: i.id, left: l, right: x, isHidden: gone)); x = l }
        }
        return out
    }
    func spot(_ id: Int) -> Spot? { row.first { $0.id == id } }
    /// 看得见的别人的图标，从右往左
    var seen: [Spot] { row.filter { $0.id >= 0 && !$0.isHidden } }
    /// 没有我们的东西时是什么样
    var bare: [Spot] { let l = length, m = count; defer { length = l; count = m }; length = nil; count = 0; return row }

    func mark(_ n: Int) { #expect(n != count); if n > count { shift() }; count = n }
    var marks: (right: Double, isAway: Bool)? { let r = Self.marks.prefix(count).compactMap { spot($0)?.right }; guard let a = r.first else { return nil }; return calm((a, r.count > 1 && abs(a - r[1]) < 1)) }
    func plug(_ n: Double?) { if let n { if length == nil || n != rank { plugs += 1; shift() }; length = length ?? 0; rank = n } else if length != nil { length = nil; isOpen = nil; shift() } }
    var plug: (left: Double, right: Double)? {
        asked += 1; let d = isWild ? Double(asked * 37 % 90) : 0; return length == nil ? nil : calm(spot(Self.blank).map { ($0.left - d, $0.right - d) })
    }
    func stretch(_ l: Double, isOpen o: Bool?) { isOpen = o; if l != length { length = l; shift() } }
    var own: (left: Double, right: Double)? { spot(Self.mine).map { ($0.left, $0.right) } }
    func tow(_ n: Double) -> Bool { guard !isStuck else { return false }; icons[icons.firstIndex { $0.id == Self.mine }!].rank = n; shift(); return true }
    func isClear(_ r: ClosedRange<Double>) -> Bool { !row.contains { $0.id >= 0 && !$0.isHidden && r.contains($0.left) && r.contains($0.right) } }

    /// 从右边起摆几个。rank 是系统记着的数：和离屏幕右边多远差不多，差多少每台机器、每天都不一样
    func fill(_ widths: [Double], off: Double = 20) { var x = from; icons = widths.enumerated().map { n, w in x -= w; return Icon(id: n, width: w, rank: width - x + off + Double(n % 3) * 4) } }
    init(_ widths: [Double], off: Double = 20, change: (FakeBar) -> Void = { _ in }) { change(self); fill(widths, off: off) }
}

/// 收图标这一半。island 是岛的右头在哪：小巧的连成一条是 957+86，全看是 957+152
@MainActor private struct Bench {
    let bar: FakeBar, tuck: Tuck; let ways: Ways
    final class Ways { var all: [Yield.Way] = [] }
    /// own 是自己的图标排在哪，没有就是关着
    init(_ widths: [Double], end: Double = 1043, own: Double? = nil, off: Double = 20, change: (FakeBar) -> Void = { _ in }) {
        let b = FakeBar(widths, off: off, change: change); if let own { b.icons.append(.init(id: FakeBar.mine, width: 40, rank: own)) }; let t = Tuck(b) { [unowned b] in b.wait($0, $1) }, w = Ways(); bar = b; tuck = t; ways = w; t.onWay = { w.all.append($0) }; b.onMove = { [unowned t] in t.moved() }
        lay(end); b.go()
    }
    func lay(_ end: Double?) { tuck.lay(end.map { .init(notch: bar.notch, end: $0, width: bar.width) }) }
    func need(_ end: Double) -> Double { end + 27.7 }
    /// 没有我们的东西时：最左边看得见的从哪开始，塞没塞满，让开了排不排得下、挪不挪得出箭头那一格
    var bare: (left: Double, isCrowded: Bool, isFull: Bool) { let r = bar.bare, l = r.filter { !$0.isHidden }.map(\.left).min() ?? bar.from, c = bar.folds && r.contains(where: \.isHidden); return (l, c, c || l - 36 - 18 < 957 + 19.5) }
    /// 停稳了以后该是什么样（spare 是最多能多收几个）：收着的一个不露，也没多收；露着的离岛、离箭头都够远，箭头紧挨着剩下的头一个；归谁管没弄错
    func check(_ end: Double, isFresh: Bool = false, spare: Int = 0, _ what: Comment = "", sourceLocation l: SourceLocation = #_sourceLocation) {
        // 小记号：归系统管的留一个；没收图标的也留，除非塞满了，或者有别的收图标软件
        let bare = bare, isTight = bare.isCrowded || bar.folds && bar.notch.map { bare.left - 18 < $0 + 19.5 } ?? false
        #expect(!bar.isBusy && bar.early == 0 && bar.count == (bar.isFree && (tuck.way == .system || bar.length == nil && !tuck.isOut && !isTight) ? 1 : 0), what, sourceLocation: l); let left = bar.seen.map(\.left).min() ?? bar.from
        switch tuck.way {
        case .none: #expect(bar.length == nil && left + 8 >= end + 4, what, sourceLocation: l)
        case .touch, .click, .system:
            if tuck.isOut { #expect(bar.length == nil || (tuck.way == .system ? bar.length == 2 && bar.isOpen == nil : bar.length == 20 && bar.isOpen == true), what, sourceLocation: l); return }
            guard let e = tuck.edge, let b = bar.spot(FakeBar.blank) else { Issue.record(what, sourceLocation: l); return }
            #expect(left >= e && e >= need(end) && tuck.isTucked, "\(what) 剩下的头一个在 \(left)，箭头挨着 \(e)，岛到 \(end)", sourceLocation: l); #expect(b.right == (bar.folds ? e - 8 : e), what, sourceLocation: l)
            #expect(bar.isOpen == (bar.folds ? tuck.way == .touch ? true : nil : false), "藏着的时候先把掉了头的箭头画好，归系统管的不画。\(what)", sourceLocation: l)
            if isFresh { #expect(bar.folds ? (tuck.way == .system) == bare.isFull : tuck.way == .click, "\(what) \(bare)", sourceLocation: l); let gone = bar.row.filter { $0.isHidden && $0.id != FakeBar.blank }; #expect(gone.count <= spare || e - gone.prefix(spare + 1).reduce(0) { $0 + $1.width } < need(end) + 8, "\(what) 收多了", sourceLocation: l) }
        case .near: #expect(bar.length == nil, what, sourceLocation: l)
        }
    }
}
private func icons(_ n: Int, _ w: Double = 38) -> [Double] { Array(repeating: w, count: n) }
/// 盖住一两个，让开了放得下：最左边的窗口从 1036 起，离刘海 79
private let some = icons(13) + [30]

@MainActor @Suite struct 收图标 {
    @Test func 没盖住谁就什么都不放() { let b = Bench(icons(10)); #expect(b.tuck.way == .none && b.ways.all.isEmpty && b.bar.plugs == 0 && b.bar.seen.count == 10); b.check(1043, isFresh: true) }
    /// 岛的右头在 1043
    @Test func 盖住的收走箭头挨着剩下的头一个() {
        let b = Bench(some); #expect(b.tuck.way == .touch && b.ways.all == [.touch]); b.check(1043, isFresh: true); #expect(b.bar.seen.count == 12, "再放一个就碰着箭头了"); #expect(b.tuck.edge == 1104)
        b.lay(nil); b.bar.go(); #expect(b.tuck.way == .none && b.bar.length == nil && b.bar.seen.count == 14, "岛收了，图标都回来"); #expect(b.bar.number != nil)
    }
    @Test func 系统记的数差得再多也找得到() { for off in stride(from: -65.0, through: 60, by: 5) { for n in [13, 14] { let b = Bench(icons(n) + [30], off: off); b.check(1043, isFresh: true, "差 \(off)，\(n) 个，\(b.bar.number ?? 0)"); #expect(b.bar.plugs <= 6, "差 \(off)，试了 \(b.bar.plugs) 回") } } }
    @Test func 记着上回试出来的先后就只放一次() { let a = Bench(some), n = a.bar.number; let b = Bench(some) { $0.number = n }; #expect(b.bar.plugs == 1 && b.tuck.way == .touch); b.check(1043, isFresh: true) }
    @Test func 碰到就让开图标都回来箭头留在原处() {
        let b = Bench(some), was = b.tuck.edge; b.tuck.open(true); b.bar.go(); #expect(b.tuck.isOut && b.bar.seen.count == 14 && b.tuck.edge == was); let p = b.bar.spot(FakeBar.blank)!; #expect(p.width == 36 && p.right == was); b.check(1043)
        let n = b.bar.plugs; b.tuck.open(true); b.bar.go(); b.tuck.open(false); b.bar.go(); #expect(!b.tuck.isOut && b.tuck.way == .touch && b.tuck.edge == was && b.bar.plugs == n); b.check(1043); #expect(b.ways.all == [.touch], "来回都是同一种，不说第二遍")
        // 刚让开就收，刚收就让开，都不许拿没停稳的位置去算
        for s in [0.02, 0.05, 0.1, 0.13, 0.2, 0.7] { b.tuck.open(true); b.bar.go(s); b.tuck.open(false); b.bar.go(s); b.tuck.open(true); b.bar.go(s); b.tuck.open(false); b.bar.go(); b.check(1043, "隔 \(s) 秒"); #expect(b.tuck.edge == was) }
    }
    @Test func 本来就放不下的归系统管() {
        let b = Bench(icons(18)); #expect(b.tuck.way == .system); b.check(1043, isFresh: true)
        // 一直排到刘海边，放得下，可是挪不出箭头那一格：1560 - 15×38 = 990，离刘海 33
        let c = Bench(icons(15)); #expect(c.bar.bare.allSatisfy { !$0.isHidden } && c.tuck.way == .system); c.check(1043, isFresh: true); let d = Bench(icons(13) + [35]); #expect(d.bare.left - 957 == 74 && d.tuck.way == .touch, "离刘海 74 就挪得出"); d.check(1043, isFresh: true)
        // 塞满了，看得见的最左边那个离刘海还远：下一个太宽，早就被系统收走了。一个小记号分不出这种
        let e = Bench(icons(13) + [110]); #expect(e.bare.isCrowded && e.bare.left - 957 == 109 && e.tuck.way == .system); e.check(1043, isFresh: true)
        // 系统的双箭头没被盖着，就不用管，也不往里头放东西
        let f = Bench(icons(12) + [160]); #expect(f.bare.isCrowded && f.tuck.way == .none && f.bar.count == 0); f.check(1043)
    }
    /// 收着的时候，左边来了谁看不见。让开才看出来排不下：马上收回去，归系统管
    @Test func 让开才看出来放不下() {
        let b = Bench(some); b.bar.fill(some + [38, 38]); b.tuck.open(true); b.bar.go(0.2); #expect(!b.tuck.isOut && b.tuck.isTucked); b.bar.go(); #expect(b.tuck.way == .system && b.ways.all == [.touch, .system]); b.check(1043, isFresh: true)
        // 软件又退了：归系统管的等不到让开，当场量
        b.bar.fill(some); b.tuck.check(); b.bar.go(); #expect(b.tuck.way == .touch); b.check(1043, isFresh: true)
    }
    @Test func 更早的系统我们推箭头我们画() {
        let b = Bench(some) { $0.folds = false }; #expect(b.tuck.way == .click); b.check(1043, isFresh: true); let p = b.bar.spot(FakeBar.blank)!; #expect(p.left - 957 >= 19.5 && p.left - 957 < 28, "撑到刘海边，自己还看得见")
        b.tuck.open(true); b.bar.go(); #expect(b.tuck.isOut && b.bar.isOpen == true && b.bar.seen.count == 14); b.check(1043); b.tuck.open(false); b.bar.go(); b.check(1043)
        // 让开以后一直排到刘海边，连箭头也放不下：先不摆，离开了照样收
        let c = Bench(icons(15)) { $0.folds = false }; #expect(c.tuck.way == .click); c.tuck.open(true); c.bar.go(); #expect(c.tuck.isOut && c.bar.length == nil && c.tuck.edge == nil && c.bar.seen.count == 15); c.tuck.open(false); c.bar.go(); #expect(c.tuck.way == .click && c.tuck.isTucked); c.check(1043)
    }
    @Test func 推不动或者有别的收图标软件就退回鼠标过去() {
        let a = Bench(icons(14)) { $0.isStubborn = true }; #expect(a.tuck.way == .near && a.bar.length == nil && a.bar.seen.count == 14); a.check(1043)
        let b = Bench(some) { $0.isFree = false }; #expect(b.tuck.way == .near && b.bar.plugs == 0); b.bar.isFree = true; b.tuck.check(); b.bar.go(); #expect(b.tuck.way == .touch, "那个软件退出了"); b.check(1043)
    }
    @Test func 没有刘海的屏上碰得到才让() {
        let far = Bench(icons(10), end: 938) { $0.notch = nil }; #expect(far.tuck.way == .none); let near = Bench(icons(14), end: 1100) { $0.notch = nil }; #expect(near.tuck.way == .near && near.bar.plugs == 0); near.check(1100)
    }
    /// 新装时，自己的图标排在最左边：先挪到空白图标右边，再收别人的
    @Test func 自己的图标不收走() {
        for (n, folds) in [(12, true), (13, true), (12, false), (17, true)] {
            let b = Bench(icons(n) + [30], own: 9999) { $0.folds = folds }; let o = b.bar.spot(FakeBar.mine)!; #expect(!o.isHidden && o.left >= b.need(1043) && b.tuck.way != .near, "\(n) 个"); b.check(1043, isFresh: true, "\(n) 个")
            b.tuck.renew(); b.bar.go(); #expect(b.bar.spot(FakeBar.mine)!.left >= b.need(1043)); b.check(1043, isFresh: true)
        }
        let b = Bench(icons(12) + [30], own: 120); #expect(b.tuck.way == .touch && b.bar.icons[13].rank == 120, "够靠右的不去动它"); b.check(1043, isFresh: true)
        #expect(Bench(icons(13), own: 9999) { $0.isStuck = true }.tuck.way == .near, "挪不动就不收")
        // 用着用着被拖到左边去了，或者刚打开：从头量一遍，又挪回来
        b.bar.icons[13].rank = 9999; b.bar.shift(own: false); b.bar.go(); b.tuck.renew(); b.bar.go(); #expect(b.bar.spot(FakeBar.mine)!.isHidden == false && b.tuck.way != .near); b.check(1043)
    }
    @Test func 换到另一块屏上用就先放出来() {
        let b = Bench(some); b.bar.isHere = false; b.tuck.again(); b.bar.go(); #expect(b.tuck.way == .near && b.bar.length == nil && b.bar.seen.count == 14); b.check(1043); let n = b.bar.plugs
        b.bar.isHere = true; b.tuck.again(); b.bar.go(); #expect(b.tuck.way == .touch && b.bar.plugs == n + 1, "记着插在哪，一次就对"); b.check(1043, isFresh: true)
        // 收着的时候左边来了个宽的，看不见；换屏幕时都放出来了，顺便看清
        let d = Bench(icons(12), end: 1109); #expect(d.tuck.way == .touch); d.bar.icons.append(.init(id: 70, width: 160, rank: 2000)); d.bar.isHere = false; d.tuck.again(); d.bar.go(); d.bar.isHere = true; d.tuck.again(); d.bar.go(); #expect(d.tuck.way == .system); d.check(1109, isFresh: true)
        // 一开始就在另一块屏上
        let c = Bench(some) { $0.isHere = false }; #expect(c.tuck.way == .near && c.bar.plugs == 0); c.bar.isHere = true; c.tuck.again(); c.bar.go(); #expect(c.tuck.way == .touch); c.check(1043, isFresh: true)
    }
    @Test func 岛变宽了多收几个变窄了放回来() {
        let b = Bench(icons(14)); let n = b.bar.seen.count; b.lay(1109); b.bar.go(); b.check(1109, isFresh: true); #expect(b.bar.seen.count < n); b.lay(1043); b.bar.go(); b.check(1043, isFresh: true); #expect(b.bar.seen.count == n)
        // 连着换几次，中间不等停稳
        for s in [0.03, 0.1, 0.3] { for e in [1109.0, 1043, 1200, 1043, 1109] { b.lay(e); b.bar.go(s) }; b.bar.go(); b.check(1109, isFresh: true, "隔 \(s) 秒") }
    }
    /// 右边的图标跟着自己的数变宽变窄：还放得下就只跟着挪，中间箭头一直在。岛是全看，右边还空着 138
    @Test func 右边的图标变宽了箭头跟着挪() {
        let b = Bench(icons(11) + [30, 17], end: 1109), was = b.tuck.edge!, n = b.bar.plugs; var gone = 0; b.tuck.onEdge = { [unowned t = b.tuck] in if t.edge == nil { gone += 1 } }
        func widen(_ d: Double) { b.bar.icons[0].width += d; b.bar.shift(own: false); b.bar.go(); b.check(1109, "\(d)") }
        widen(3); #expect(b.tuck.edge == was - 3 && b.tuck.way == .touch); widen(-3); #expect(b.tuck.edge == was && b.bar.plugs == n && gone == 0, "小打小闹不重放")
        // 来了一个 38 宽的，再走；变宽很多，再变窄
        b.bar.icons.append(.init(id: 99, width: 38, rank: 1)); b.bar.shift(own: false); b.bar.go(0.6); #expect(b.tuck.isTucked && b.tuck.edge != nil && !b.bar.isBusy, "半秒里就摆好了"); b.check(1109); b.bar.icons.removeLast(); b.bar.shift(own: false); b.bar.go(); b.check(1109)
        for d in [-12.0, 30, 24, -30, -8] { widen(d) }; for _ in 0..<4 { widen(9) }; #expect(gone == 0 && b.ways.all == [.touch], "一直收着，箭头没断过：\(b.ways.all)"); b.tuck.renew(); b.bar.go(); b.check(1109, isFresh: true)
        // 让开着的时候变宽，箭头也跟着
        b.tuck.open(true); b.bar.go(); let e = b.tuck.edge!; b.bar.icons[0].width += 5; b.bar.shift(own: false); b.bar.go(); #expect(b.tuck.edge == e - 5); b.tuck.open(false); b.bar.go(); b.check(1109)
        // 一直变宽，宽到让开了也放不下，不用等让开就知道该归系统管；变窄了又归我们
        gone = 0; for _ in 0..<6 { widen(12) }; #expect(b.tuck.way == .system); for _ in 0..<6 { widen(-12) }; #expect(b.tuck.way == .touch && gone == 0); b.tuck.renew(); b.bar.go(); b.check(1109, isFresh: true)
    }
    /// 正量着的时候右边冒出来一个：先前记的位置不算数了。自己的图标挨着空白图标，最容易对不上，挪来挪去停不下来
    @Test func 量到一半右边来了一个() {
        // 收走的是个宽的，右边还空着一截；来两个，才会以为原来那个缝还行
        for (row, own, more) in [(some, nil, 1), (icons(12) + [30], 9999.0, 1), (icons(10) + [108], 9999, 2)] { for s in [0.01, 0.03, 0.06, 0.09, 0.11, 0.13, 0.2] {
            let b = Bench(row, own: own); var ways: [Yield.Way] = []; #expect(b.tuck.way == .touch); b.tuck.onWay = { ways.append($0) }; b.tuck.open(true); b.bar.go(s); for n in 0..<more { b.bar.icons.append(.init(id: 60 + n, width: 38, rank: 1)) }; b.bar.shift(own: false); b.bar.go(0.03); b.tuck.open(false); b.bar.go()
            #expect(!ways.contains(.near) && b.bar.plugs < 16, "隔 \(s) 秒来 \(more) 个，放了 \(b.bar.plugs) 回，中间归过 \(ways)"); b.check(1043, "隔 \(s) 秒来 \(more) 个"); #expect(b.bar.spot(FakeBar.mine).map { !$0.isHidden } ?? true)
        } }
    }
    @Test func 报的位置乱跳也收得住场() { let b = Bench(some) { $0.isWild = true }; b.bar.go(60); #expect(b.tuck.way == .near && b.bar.length == nil && !b.bar.isBusy && b.bar.plugs < 400, "放了 \(b.bar.plugs) 回"); let n = b.bar.plugs; b.bar.go(60); #expect(b.bar.plugs == n) }
    @Test func 新开的软件() {
        // 本来没盖住，多了几个就盖住了
        let b = Bench(icons(12)); #expect(b.tuck.way == .none); b.bar.fill(some); b.tuck.check(); b.bar.go(); #expect(b.tuck.way == .touch); b.check(1043, isFresh: true)
        // 我们收着时先不管，不闪；让开的时候顺便量
        let n = b.bar.plugs; b.bar.icons.removeLast(3); b.tuck.check(); b.bar.go(); #expect(b.tuck.way == .touch && b.bar.plugs == n && b.bar.count == 0); b.tuck.open(true); b.bar.go(); #expect(b.tuck.way == .none && b.bar.length == nil && b.bar.seen.count == 11, "都不碰着了，箭头也不留")
        b.check(1043)
    }
    /// 不是新开的软件，是运行中途冒出来的：专注模式、录屏提示。没收着时靠留着的小记号听见
    @Test func 中途冒出来的图标() {
        let b = Bench(icons(12)); #expect(b.tuck.way == .none && b.bar.count == 1); b.bar.icons.append(.init(id: 60, width: 70, rank: 2)); b.bar.shift(own: false); b.bar.go(); #expect(b.tuck.way == .touch); b.check(1043, isFresh: true)
        b.bar.icons.removeLast(); b.bar.shift(own: false); b.bar.go(); #expect(b.tuck.way == .none && b.bar.count == 1); b.check(1043)
        // 退回“鼠标过去”的也一样：没刘海的屏上，挤到岛底下才算
        let c = Bench(icons(12), end: 1100) { $0.notch = nil }; #expect(c.tuck.way == .none); c.bar.icons[0].width += 20; c.bar.shift(own: false); c.bar.go(); #expect(c.tuck.way == .near && c.bar.count == 1); c.bar.icons[0].width -= 20; c.bar.shift(own: false); c.bar.go(); #expect(c.tuck.way == .none)
    }
    @Test func 睡醒了从头量() { let b = Bench(icons(18)); #expect(b.tuck.way == .system); b.bar.icons.removeLast(8); b.tuck.renew(); b.bar.go(); #expect(b.tuck.way == .none && b.bar.length == nil); b.check(1043, isFresh: true) }
    /// 点开了系统的双箭头，收着的都摆到刘海左边，空白图标也在里面：收成最窄，别占三百多点一截；收起来再撑开
    @Test func 系统的双箭头点开了就收窄() {
        let b = Bench(icons(18)), n = b.bar.plugs, e = b.tuck.edge, long = b.bar.length!; var said: [Bool] = []; b.tuck.onSpread = { [unowned t = b.tuck] in said.append($0); t.open($0) }
        b.bar.press(); b.bar.go(); #expect(said == [true] && b.tuck.isOut && b.bar.length == 2 && b.bar.isSpread && b.tuck.way == .system && b.bar.plugs == n && b.tuck.edge == e); b.check(1043)
        // 点开着的时候有软件打开、睡醒，都等收起来再量
        b.tuck.check(); b.tuck.renew(); b.bar.go(); #expect(b.bar.plugs == n && b.bar.length == 2 && said == [true]); b.bar.press(); b.bar.go(); #expect(said == [true, false] && b.bar.length == long && !b.tuck.isOut); b.check(1043, isFresh: true)
        // 点开着的时候走了一大半：收起来以后就放得下了
        b.bar.press(); b.bar.go(); b.bar.fill(some); b.bar.shift(own: false); b.tuck.check(); b.bar.go(); b.tuck.open(false); b.bar.go(); #expect(b.tuck.way == .touch); b.check(1043, isFresh: true)
    }
    /// 正点开着时才来量，或者量到一半点开了：先放着，等它收起来，小记号回来了再量
    @Test func 点开着的时候不量() {
        let b = Bench(icons(12) + [160]); #expect(b.tuck.way == .none); b.bar.press(); b.bar.go(); b.bar.icons[0].width += 40; b.bar.shift(own: false); b.tuck.check(); b.bar.go(); #expect(b.tuck.way == .none && b.bar.plugs == 0 && b.bar.count == 1); b.bar.press(); b.bar.go(); #expect(b.tuck.way == .system); b.check(1043, isFresh: true)
        for s in [0.02, 0.06, 0.1, 0.13, 0.2, 0.3] { let c = Bench(icons(18)); c.tuck.onSpread = { [unowned t = c.tuck] in t.open($0) }; c.tuck.check(); c.bar.go(s); c.bar.press(); c.bar.go(); if c.bar.isSpread { c.bar.press() }; c.bar.go(); #expect(c.tuck.way == .system && !c.tuck.isOut, "隔 \(s) 秒"); c.check(1043, isFresh: true, "隔 \(s) 秒") }
    }
    /// 图标一直变宽变窄，正好在要收不收的边上：不能来回闪
    @Test func 在边上不来回闪() {
        let b = Bench(some); #expect(b.tuck.way == .touch); let first = b.ways.all.count          // 最左边的图案从 1044 起，离岛 1 点
        for n in 0..<20 { b.bar.icons[13].width = n % 2 == 0 ? 26 : 32; b.tuck.check(); b.bar.go(2); b.tuck.open(true); b.bar.go(2); b.tuck.open(false); b.bar.go(2) }; #expect(b.ways.all.count - first <= 1, "换了 \(b.ways.all.count - first) 回")
    }
    /// 收着时左边来了一个，看不见。一让开，加上箭头那一格就放不下了，最左边那个宽的被系统收走：不能当成没盖住谁
    @Test func 让开才看出放不下_最左边的又很宽() {
        let b = Bench([72, 55, 110, 110, 34, 34, 110], end: 1052); #expect(b.tuck.way == .touch); b.bar.icons.append(.init(id: 50, width: 38, rank: 900)); b.bar.shift(own: false); b.bar.go(); #expect(b.tuck.way == .touch, "来的在左边，看不见")
        b.tuck.open(true); b.bar.go(); #expect(b.tuck.way == .system && !b.tuck.isOut); b.tuck.open(false); b.bar.go(); b.check(1052, isFresh: true)
    }
    /// 图标多少、宽窄、先后都随便，岛的宽窄、屏幕、软件也随便变，中间停多久也随便。停稳以后都得对，拿掉岛以后一个不少
    @Test func 随便怎么变都对() {
        var seen: [String: Int] = [:], most = 0; let first = Int.random(in: 0..<1_000_000)
        for round in first..<first + 3000 {
            var r = Dice(round)
            let seed = (0..<Int.random(in: 0...20, using: &r)).map { _ in Double([34, 38, 38, 38, 46, 55, 72, 110].randomElement(using: &r)!) }, folds = round % 3 != 0, ends = [1022.0, 1043, 1052, 1099, 1109, 1202, 1221]; var end = ends.randomElement(using: &r)!
            let off = Double.random(in: -65...60, using: &r), own = Bool.random(using: &r) ? nil : [9999.0, 100, 600].randomElement(using: &r)!; var what = "种子 \(round) \(seed) 27:\(folds) \(end) 差\(off) 自己\(own ?? 0)"
            let kept = Bool.random(using: &r) ? nil : Double.random(in: 200...900, using: &r), b = Bench(seed, end: end, own: own, off: off) { $0.folds = folds; $0.number = kept }; b.check(end, isFresh: true, "\(what)"); #expect(b.tuck.way != .near, "\(what)"); most = max(most, b.bar.plugs); b.tuck.onSpread = { [unowned t = b.tuck] in t.open($0) }
            for _ in 0..<8 {
                switch Int.random(in: 0..<10, using: &r) {
                // 塞满了又没盖住谁的不留小记号，图标变宽变窄听不见，要等有软件打开、退出
                case 0: end = ends.randomElement(using: &r)!; b.lay(end); what += "宽\(end)"
                case 1, 2: b.tuck.open(true); what += "让"
                case 3: b.tuck.open(false); what += "回"
                case 4: if !b.bar.icons.isEmpty { b.bar.icons[Int.random(in: 0..<b.bar.icons.count, using: &r)].width += Double.random(in: -9...9, using: &r).rounded(); b.bar.shift(own: false); if b.bar.count == 0, b.tuck.way == .none { b.tuck.check() }; what += "变" }
                case 5: b.bar.isHere.toggle(); b.tuck.again(); what += "屏"
                case 6: if let i = b.bar.icons.lastIndex(where: { $0.id >= 0 }), Bool.random(using: &r) { b.bar.icons.remove(at: i); b.bar.shift(own: false) }; b.tuck.check(); what += "走"
                case 7: b.bar.icons.append(.init(id: 50 + b.bar.icons.count, width: 38, rank: Double.random(in: 0...900, using: &r))); b.bar.shift(own: false); b.tuck.check(); what += "来"
                case 8: b.bar.press(); what += "点"
                default: b.tuck.renew(); what += "醒"
                }
                b.bar.go([0.02, 0.05, 0.09, 0.13, 0.3, 3].randomElement(using: &r)!)
            }
            // 都停下来：离开了，自己就该对；从头量一遍，要正正好
            if b.bar.isSpread { b.bar.press(); b.bar.go() }; b.bar.isHere = true; b.tuck.open(false); b.bar.go(); b.tuck.again(); b.bar.go(); b.check(end, "\(what)"); b.tuck.renew(); b.bar.go(); b.check(end, isFresh: true, spare: what.count { $0 == "来" || $0 == "变" }, "\(what)"); #expect(b.tuck.way != .near && b.bar.plugs < 90, "\(what)"); seen["\(b.tuck.way)", default: 0] += 1
            #expect(b.tuck.way == .none || b.bar.spot(FakeBar.mine).map { !$0.isHidden } ?? true, "自己的图标要露着。\(what)"); b.lay(nil); b.bar.go(); #expect(b.bar.length == nil && b.bar.count == 0 && b.tuck.way == .none && b.tuck.edge == nil, "\(what)")
        }
        #expect(seen.count == 4 && most <= 12, "几种归谁管的都该碰到过：\(seen)，头一回最多试了 \(most) 个地方")
    }
}
