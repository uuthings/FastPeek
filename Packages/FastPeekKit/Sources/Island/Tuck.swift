import Foundation

/// 菜单栏：往里放空白图标，问它们排到哪了。真的在 Bar，测试时换成假的。
/// 横的位置都从岛那块屏的左边算起，说的都是图标的窗口，它左右各比图案多 8 点
protocol Slots: AnyObject {
    /// 放不下的图标，系统会收进它自己画的双箭头里。macOS 27 起才会
    var folds: Bool { get }
    /// 能不能收图标：装着别的收图标软件时不收，免得互相推
    var isFree: Bool { get }
    /// 正在用的是不是岛这块屏。每块屏各有一条菜单栏，图标在哪块屏上都一样多，这边收了，那边也空出一截
    var isHere: Bool { get }
    /// 在最左边放几个 2 点宽的小记号：量的时候两个，留一个就听得到图标来了、走了、变宽变窄。宽是 0 的，收走以后报的位置不准
    func mark(_ count: Int)
    /// 靠里那个小记号的右边沿；两个报的在一处，就是都被收走了。还没摆上去是空的
    var marks: (right: Double, isAway: Bool)? { get }
    /// 放一个空白图标，或者拿掉。number 管它排在谁前面，越大越靠左。已经有了就挪过去，宽度不变
    func plug(_ number: Double?)
    var plug: (left: Double, right: Double)? { get }
    /// 撑多宽。isOpen 是上面那个双箭头朝哪边，空的是不画
    func stretch(_ length: Double, isOpen: Bool?)
    /// 自己的菜单栏图标从哪到哪，没开是空的。能给它换个先后，换不了是 false
    var own: (left: Double, right: Double)? { get }
    func tow(_ number: Double) -> Bool
    /// 这一段里看不看得到别人的图标。macOS 27 上问不到，当作没有
    func isClear(_ r: ClosedRange<Double>) -> Bool
    /// 上回试出来的先后，下回先用它
    var number: Double? { get set }
}

/// 被岛的右边盖住的图标怎么收起来、怎么放回去：在它们右边插一个空白图标，撑到放不下，它和它左边的就都收走了；收窄，都回原处。
/// 这里只定插在哪、撑多宽、归谁管（见 Yield.Way），碰菜单栏的都经过 Slots。哪一步没成，都退回“鼠标过去就让开”。量过的数见 docs/03 的“岛和球的窗口”
final class Tuck {
    /// 刘海的右边沿（没有刘海是空的），岛收着时的右头，屏幕多宽
    struct Span: Equatable { var notch: Double?; var end: Double, width: Double }

    /// 图案比窗口左右各窄多少；被收走以后，右边沿少报多少；小记号连两边的空多宽
    static let side = 8.0, hop = 8.0, mark = 18.0
    /// 窗口左边沿离刘海至少这么远才画得出来，再近就被收走
    static let least = 19.5
    /// 双箭头占的一格多宽；箭头画在这一格的右边沿往左数的哪一段；鼠标碰到哪一段算碰到它
    static let cell = 36.0, glyph = 9.7...21.7, touch = 3.7...27.7
    /// 放上、挪地方、撑宽、收窄以后，等这么久再量。最慢的一次量到 80 毫秒，画面上滑的 0.3 秒不用等
    static let settle = 0.12

    /// 右边归谁管。换了告诉岛
    private(set) var way = Yield.Way.none { didSet { if way != oldValue { isSpread = false; onWay(way) } } }
    var onWay: (Yield.Way) -> Void = { _ in }
    /// 双箭头那一格的右边沿，也就是剩下的头一个图标从哪开始。没有箭头是空的。变了也说一声
    private(set) var edge: Double? { didSet { if edge != oldValue { onEdge() } } }
    var onEdge: () -> Void = {}
    /// 收着；岛的右边让开了，图标都在原处
    private(set) var isTucked = false, isOut = false
    /// 归系统管时，它的双箭头点开了、收起来了：点开了，收着的都摆到刘海左边去，最左边的小记号也跟着过去
    var onSpread: (Bool) -> Void = { _ in }
    private(set) var isSpread = false

    private let slots: Slots, wait: (Double, @escaping () -> Void) -> Void
    private var span: Span?
    /// 都摊开、也没有我们的东西时，最左边那个图标从哪开始；塞满了，有几个系统自己先收走了。isStale 是不能信了，该重新量
    private var start: Double?, isCrowded = false, isStale = false
    /// 收走的里面最靠右那个多宽
    private var beside = Hunt.usual
    /// 空白图标排在哪个先后，不在菜单栏里是空的；edge 是排在哪个先后时量的，找到一半被打断就对不上了
    private var at: Double?, sure: Double?
    /// 放着几个小记号；正在一步一步量
    private var count = 0, isBusy = false
    /// 每起一趟就加一，走到一半的旧一趟就不算了；十秒里找了几回
    private var turn = 0, rounds = 0

    init(_ slots: Slots, wait: @escaping (Double, @escaping () -> Void) -> Void) { self.slots = slots; self.wait = wait }

    // MARK: 外面叫的

    /// 岛占着的地方变了。空的是它收了、挪走了：图标都放回去
    func lay(_ s: Span?) {
        guard s != span else { return }; if s?.width != span?.width || s?.notch != span?.notch { start = nil }; span = s
        if s == nil { drop(.none) } else { again() }
    }
    /// 岛变宽变窄了，换到另一块屏上用了，或者换回来了：重新想一遍
    func again() { guard span != nil, !isOut else { return }; begin(); if start == nil || isStale && !isTucked { measure() } else { decide() } }
    /// 有软件打开、退出了。我们收着的先不管：放出来量，图标会闪一下，下回让开时反正要量。归系统管的等不到那一回，只好闪一下；它正点开着就先记下，收起来了再量
    func check() { if way == .system || !isTucked || isOut { renew() } }
    /// 睡醒了，自己的图标开了关了，不怕闪这一下，从头来
    func renew() { guard span != nil else { return }; if way == .system, isOut || isSpread { isStale = true } else { measure() } }

    /// 岛的右边让开了，或者要回来了
    func open(_ on: Bool) {
        guard isTucked, on != isOut, way != .none, way != .near else { return }; begin(); isOut = on; guard on else { return way == .system && isStale ? measure() : decide() }
        // 归系统管的，收着的正摆在刘海左边，空白图标也在里面，别占那么宽一截。不去量，量不准
        if way == .system { return slots.stretch(Tuck.mark - 2 * Tuck.side, isOpen: nil) }
        // 腾出来的就是它们原来的地方。留一格画掉了头的箭头，不然图标会顶到鼠标底下；连这一格也没有时，箭头先不摆
        if isFull { plug(nil); edge = nil } else { slots.stretch(Tuck.cell - 2 * Tuck.side, isOpen: true) }
        // 都摊开了，顺便量一遍：收着的时候，左边来了谁、走了谁都看不见
        measure()
    }
    /// 我们放的挪了地方：有图标来了、走了、变宽变窄。没收着的时候看小记号，又盖住谁了、不盖了，都从头量
    func moved() {
        // 正量着，分不清是自己挪的还是别人挪的：先前记的不算数了，量完会再来一回
        guard !isBusy else { sure = nil; return }; let m = count > 0 ? slots.marks : nil, isAside = m.map(isAside) ?? false
        if !isTucked { guard at == nil, let m, !isAside else { return }; let was = isHit; start = m.right; if isStale || isHit != was { measure() }; return }
        if way == .system, m != nil, isAside != isSpread { isSpread = isAside; onSpread(isAside) }
        // 收着，或者让开着：箭头跟着挪，还合适就只改撑多宽，不合适再找
        guard !isBusy, !isSpread, let was = edge, let x = spot else { return }; let isSure = at == sure; edge = x; sure = at
        guard abs(x - was) >= 1 else { return }; if isSure { start = start.map { $0 + x - was } }; if !isOut { if fits(x), isHit, way == kind { stretch(x, isReady: true) } else { decide() } }
    }

    // MARK: 量

    private func begin() { turn += 1; isBusy = false }
    /// 都摆好了。没收图标时留一个小记号听着；归系统管时也留，看它的双箭头点没点开；我们收着时空白图标自己就听得到。
    /// 塞满了又没盖住谁的，不去插手，免得那里头多一块空的；有别的收图标软件在，也不留，免得它列出来
    private func rest() { begin(); mark(span != nil && slots.isFree && (at == nil ? !isOut && (isStale || !isCrowded) : way == .system) ? 1 : 0) }
    private func mark(_ n: Int) { if n != count { count = n; slots.mark(n) } }
    private func plug(_ n: Double?) { at = n; slots.plug(n) }
    /// 等停稳了再接着做。还没摆上去的多等几回，中间换了一趟就算了
    private func after(_ tries: Int = 4, _ run: @escaping (Tuck) -> Void) {
        let t = turn; isBusy = true
        wait(Tuck.settle) { [weak self] in
            guard let self, t == turn else { return }
            if tries > 0, count > 0 && slots.marks == nil || at != nil && slots.plug == nil { after(tries - 1, run) } else { run(self) }
        }
    }
    /// 不收了，都放回原处。收着的时候左边来了谁、走了谁看不见，所以下回要重新量
    private func drop(_ w: Yield.Way) { if isTucked, !isOut { isStale = true }; plug(nil); isTucked = false; isOut = false; edge = nil; rest(); way = w }

    /// 空白图标右边那个图标从哪开始
    private var spot: Double? { slots.plug.map { p in p.right + (slots.folds && span?.notch.map { p.left < $0 + Tuck.least - Tuck.hop / 2 } ?? false ? Tuck.hop : 0) } }
    /// 小记号摆到刘海左边去了：系统的双箭头正点开着
    private func isAside(_ m: (right: Double, isAway: Bool)) -> Bool { slots.folds && m.right < span?.notch ?? 0 }
    /// 让开了也放不下，或者挪不出箭头那一格。多算一个小记号，它没有地方，就分不清别人有没有
    private var isFull: Bool { guard let start, let notch = span?.notch else { return false }; return isCrowded || start - Tuck.cell - Tuck.mark < notch + Tuck.least }
    /// 收好以后归谁管
    private var kind: Yield.Way { !slots.folds ? .click : isFull ? .system : .touch }
    /// 岛盖没盖住谁：图案离岛不到 4 点就算，收起来的要再多空出 8 点才放回去。塞满了的，系统画的双箭头也不能盖住
    private var isHit: Bool { guard let start, let span else { return false }; return start < (isCrowded ? need : span.end - Tuck.side + (isTucked ? 12 : 4)) }
    /// 剩下的头一个图标至少要从哪开始：箭头和它底下那块淡灰，不碰着岛
    private var need: Double { (span?.end ?? 0) + Tuck.touch.upperBound }
    /// 够靠右，又没多收一个。空出来的要再多 8 点才放回一个，免得在边上来回闪
    private func fits(_ x: Double) -> Bool { x >= need && x < need + beside + 8 }

    /// 别人的图标从哪开始，塞没塞满
    private func measure() {
        begin(); if !isOut { plug(nil); isTucked = false; edge = nil }; isStale = true; mark(2)
        after { me in
            guard let m = me.slots.marks else { return me.drop(.near) }
            if me.isAside(m) { return me.hold() }; me.isStale = false; me.isCrowded = me.slots.folds && m.isAway
            // 我们那一格还在里面，它左边的都被往左挤了，加回去才是本来的地方
            me.start = m.right + (me.isCrowded ? Tuck.hop : 0) + (me.slots.plug.map { $0.right - $0.left } ?? 0)
            // 让开着，加上我们那一格才塞满的，最左边那个是被我们挤走的，它从哪开始量不到，会以为没盖住谁。那一格拿掉再量
            if me.isOut, me.isCrowded, me.at != nil, !me.isHit { me.isOut = false; return me.measure() }; me.decide()
        }
    }
    /// 系统的双箭头正点开着，位置都不能信。先放着，等它收起来，小记号回来了再量
    private func hold() { isStale = true; drop(.none) }
    private func decide() {
        guard let span else { return }; guard start != nil else { return drop(.near) }; guard isHit else { return drop(.none) }
        // 正用着另一块屏时也都放出来
        guard span.notch != nil, slots.isFree, slots.isHere else { return drop(.near) }
        // 让开着，才看出来放不下：收回去，归系统管
        if isOut { guard slots.folds, isFull else { rest(); return moved() }; isOut = false }
        seek()
    }

    // MARK: 摆

    /// 总共撑到比空着的地方宽 40 点：系统觉得放不下，连它左边的一起收走。比半块屏还宽，它就只丢掉这一个。
    /// 更早的系统撑多宽都照着排，撑到刘海边，箭头我们自己画在右头。
    /// isReady 是已经藏好了，趁这时先把掉了头的箭头画好：收窄的时候才换，要过半秒多才露出来。归系统管的不画，点开系统的双箭头时它也露面
    private func stretch(_ x: Double, isReady: Bool = false) {
        guard let notch = span?.notch else { return }
        if slots.folds { slots.stretch(x - notch + 40 - 2 * Tuck.side, isOpen: isReady && way == .touch ? true : nil) } else { slots.stretch(max(x - notch - Tuck.cell, Tuck.cell - 2 * Tuck.side), isOpen: false) }
    }
    /// 找空白图标该插在哪个缝里。已经收着的，先看原来那个缝还行不行。tries 是还能把自己的图标挪几回。
    /// 系统的规矩哪天变了，宁可不收，也不能来回挪个没完
    private func seek(_ tries: Int = 2) {
        guard let span else { return }; rounds += 1; wait(10) { [weak self] in self?.rounds -= 1 }; guard rounds < 20 else { return drop(.near) }
        let x = isTucked && at != nil && at == sure ? edge : nil
        // 自己的图标也在要收的那一段里：先多留它一个的地方，找到了再把它挪过来
        let own = slots.own.map { $0.left < need ? $0.right - $0.left : 0 } ?? 0; if let x, fits(x), own == 0 { return squeeze(x) }
        var h = Hunt(need + own, first: at ?? slots.number ?? span.width - need - own + 10, top: span.width); if let x, h.tell(x) { settle(h, tries) } else { hunt(h, tries) }
    }
    /// 一直撑着找，别人的图标就不会来回晃
    private func hunt(_ h: Hunt, _ tries: Int) {
        mark(2); plug(h.at); stretch(h.need + 20)
        after { me in
            // 和小记号报的在一处，就是一起被收走了
            guard let p = me.slots.plug, let m = me.slots.marks else { return me.drop(.near) }; if me.isAside(m) { return me.hold() }; var h = h
            if h.tell(p.right + (me.slots.folds && abs(p.right - m.right) < 1 ? Tuck.hop : 0)) { me.settle(h, tries) } else { me.hunt(h, tries) }
        }
    }
    private func settle(_ h: Hunt, _ tries: Int) {
        guard let best = h.best else { return drop(.near) }; slots.number = best.at; beside = h.under.map { best.x - $0 } ?? Hunt.usual
        if best.at == at { join(best.x, tries) } else { plug(best.at); after { $0.join(best.x, tries) } }
    }
    /// 自己的图标还在左边，会跟着一起收走：紧挨着排到空白图标右边。它占了一格，空白图标往左让这么多，不够就再往右找
    private func join(_ x: Double, _ tries: Int) {
        guard let own = slots.own, own.left < x - 1 else { return squeeze(x) }; guard tries > 0, let at, slots.tow(at - 1) else { return drop(.near) }
        after { me in guard let x = me.spot else { return me.drop(.near) }; if x >= me.need { me.join(x, tries - 1) } else { me.seek(tries - 1) } }
    }
    /// 撑好，看一眼真收走了没有：收走了右边沿会少报 8 点
    private func squeeze(_ x: Double, _ tries: Int = 3) {
        guard let notch = span?.notch else { return drop(.near) }; stretch(x)
        after { me in
            guard let p = me.slots.plug else { return me.drop(.near) }
            guard me.slots.folds ? p.right < x - Tuck.hop / 2 : me.slots.isClear(notch...max(notch, x - Tuck.cell)) else { return tries > 0 ? me.squeeze(x, tries - 1) : me.drop(.near) }
            // 量的时候右边可能又动过，再看一眼。新放了小记号的不用，它摆好了自己会来叫
            let n = me.count; me.isTucked = true; me.edge = x; me.sure = me.at; me.way = me.kind; me.rest(); me.stretch(x, isReady: true); if me.count <= n { me.moved() }
        }
    }
}

/// 一个缝一个缝地试，找空白图标该插在哪：右边那个图标从 need 或者更靠右开始，又最靠左，收走的才最少。
/// 先后的数越大越靠左，和离屏幕右边多远差不多，差多少又不一定，所以要试。没试过的机器上多半四五次，记住以后一两次
struct Hunt {
    /// 图标最窄多宽，一般多宽。再窄的也有，多收它一个没关系
    static let slim = 34.0, usual = 38.0
    let need: Double
    private(set) var at: Double, best: (at: Double, x: Double)?
    /// 再往左一个缝，那个图标从哪开始
    private(set) var under: Double?
    private var low = 1.0, high: Double, tries = 0, last: Double?, step = 0.0
    init(_ need: Double, first: Double, top: Double) { self.need = need; high = top; at = min(max(first, 2), top - 1) }

    /// 插在 at 时，右边那个从 x 开始。真的是不用再试了，看 best；还要试的，at 已经换好
    mutating func tell(_ x: Double) -> Bool {
        tries += 1; let isEnough = x >= need
        if isEnough { if best.map({ x <= $0.x }) ?? true { best = (at, x) }; low = max(low, at) } else { under = max(under ?? x, x); high = min(high, at) }
        // 离得比最窄的图标还近，两个缝之间只容得下一个图标，或者两头夹得放不下一个缝了：不会有更好的
        if let best, best.x - need < Hunt.slim || best.x - (under ?? -.infinity) < 2 * Hunt.slim || high - low < 24 || tries > 12 { return true }
        if high - low < 2 || tries > 16 { return true }
        // 差多少就往那边挪多少，最少半个图标；挪了没动静就加倍，挪出了试过的两头就折半
        step = x == last ? step * 2 : max(isEnough ? x - need : need - x + 6, Hunt.usual / 2); last = x
        let next = isEnough ? at + step : at - step; at = next > low + 1 && next < high - 1 ? next : (low + high) / 2; return false
    }
}
