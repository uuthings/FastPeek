import AppKit
import Core
import Kit

/// 灵动岛：平时一小条，鼠标停一下就展开，有提醒时自己展开几秒。贴着上边收着时，两边的字各管各的，要给菜单栏上别人的东西让路
final class Island: Perch {
    private(set) var mode = Plan.Mode.compact
    /// 鼠标停了多久，路过的不算；让开以后几时回来
    private let wait = Later(), back = Later()
    /// 里面现在放的是什么，一样就不重建。换了语言，字都要重写
    private struct Key: Equatable { var plan: Plan, mode: Plan.Mode, alert: Alert?, scale: CGFloat, zh: Bool }
    /// 分在两边的字单独记，展开、收起时不用重写。dark 是菜单栏现在深不深，“只有字”跟着它
    private struct Worn: Equatable { var plan: Plan, dark: Bool, scale: CGFloat, zh: Bool }
    private var key: Key?, worn: Worn?
    /// 两边各让没让开
    private(set) var yield = Yield()
    /// 上一眼看到鼠标时，它就在菜单栏这么高的地方：是沿着菜单栏横着来的，多半去点菜单、点图标
    private var isAcross = false
    /// 左边那截跟前，从屏幕左边算起：鼠标到了这里头，左边才让开。空的是左边没有字，或者没贴着上边
    private(set) var front: ClosedRange<Double>?
    /// 菜单栏那边的耳目和手脚。测试时没有；双箭头在哪，测试时换成假的
    let rail: Rail?
    lazy var arrow: () -> ClosedRange<Double>? = { [weak self] in self?.rail?.arrow }

    /// 窗口要装得下最大的全看，加上最大的底盘和留意鼠标的那一圈；贴着上边收着时，两边的字也都在里面。
    /// 不能再宽：Mac 最窄的屏幕是 1024，窗口跨出屏幕，系统会整个不显示
    static let room = CGSize(width: 1024, height: 512), margin: CGFloat = 14
    init(_ hub: Floats, windowed: Bool) {
        rail = windowed ? Rail() : nil
        super.init(.island, hub, Floater(ball: false, room: Self.room, margin: Self.margin, windowed: windowed), on: \.islandOn, seats: \.islandSeats, wish: \.islandScreens, start: .init(.top, 0.5))
        floater.title = { L("灵动岛") }
        rail?.onLook = { [weak self] in self?.glance() }; rail?.onMenu = { [weak self] in self?.menu($0) }; rail?.onPop = { [weak self] in self?.pop($0) }
        rail?.onTap = { [weak self] in self?.tap(voice: $0) }; rail?.onWay = { [weak self] in self?.take($0) }; rail?.onSpread = { [weak self] in self?.spread($0) }; rail?.onTone = { [weak self] in self?.settle() }
    }
    override var rests: [Rest.Kind] {
        guard let d = display else { return [] }; let p = plan(d, seat(on: d).edge)
        return (p.isSplit ? p.wings.left.bits + p.wings.right.bits : p.bits).compactMap { if case .item(let k) = $0 { k } else { nil } }
    }
    override var clock: Clock? { hub.clocks.island }
    override var timers: [Later] { super.timers + [wait, back] }
    override var ink: Ink { .island(dark: settings.isDark(\.islandTheme, system: NSApp.effectiveAppearance.isDark)) }

    // MARK: 该是什么样子

    private func plan(_ d: Display, _ e: Edge) -> Plan {
        let s = settings, f = d.field
        // 自己定的平时显示里，关掉的读数、这台电脑没有的跳过；一样都不剩就回到自动
        let power = hub.feed.machine.hasBattery, own = s.islandRest?.map(\.kind).filter { $0.topic.map { s.has($0, battery: power) } ?? true }
        return Plan(items: s.islandItems(battery: power), wide: s.islandWidth == .wide, edge: e, notch: f.wraps(e) && !isHeld ? f.notch?.size : nil, style: s.islandStyle, isHeld: isHeld, fresh: s.nudge == .island ? hub.feed.fresh?.version : nil,
                    rests: own?.isEmpty == false ? own : nil, clock: hub.clocks.island, home: hub.clocks.home, icon: s.iconItems, bar: f.menu, half: min(f.size.width / 2 - 8, Self.room.width / 2 - Self.margin), halt: hub.halt)
    }
    /// 收着时的圆角和底盘：设置里调的是展开以后的，收起时照六成
    private var thin: (r: Double, k: Double) { let f = settings.islandForm; return (Skin.twos(f.radius * 0.6), Skin.twos(f.base * 0.6)) }
    private func skin(_ s: CGSize, _ isThin: Bool) -> Skin { let f = settings.islandForm; return Skin(w: s.width, h: s.height, r: isThin ? thin.r : f.radius, k: isThin ? thin.k : f.base) }
    private func pose(_ d: Display, _ s: Settings.Seat, _ m: Plan.Mode) -> Skin {
        let p = plan(d, s.edge); guard m == .compact, p.isSplit else { return d.field.seat(s, skin(p.size(m), m == .compact), rest: skin(p.compact, true)) }
        var q = p.wings.skin(thin.r, thin.k, seen(p)); q.x += d.field.middle; return q
    }
    /// 收着时给面板看的：贴着上边时只算刘海那一截，两边让不让开，面板都摆在一个地方
    override func pose(_ d: Display, _ s: Settings.Seat, resting: Bool = false) -> Skin {
        let p = plan(d, s.edge); if resting, p.isSplit { var q = p.wings.rest(thin.r, thin.k); q.x += d.field.middle; return q }
        return pose(d, s, resting || isHeld ? .compact : mode)
    }
    private func seen(_ p: Plan) -> Wings.Seen { p.wings.seen(shy: yield.shy, out: yield.out) }

    override func fill(_ b: Body, _ d: Display, _ e: Edge) {
        let p = plan(d, e), m = isHeld ? .compact : mode, k = d.screen.backingScaleFactor, zh = Tongue.isChinese, isNew = b.face == nil && b.wings == nil, w = p.isSplit ? p.wings : nil, on = seen(p)
        // 贴着上边：两边的字、底下的皮各换各的
        let ears = w == nil ? nil : Worn(plan: p, dark: rail?.isDark ?? NSApp.effectiveAppearance.isDark, scale: k, zh: zh)
        if ears != worn || (b.wings == nil) != (ears == nil) {
            worn = ears; b.wear(scale: k) { ears.map { WingsFace($0.plan, ink: $0.plan.style == .bare ? .bare(dark: $0.dark) : $0.plan.notch != nil && $0.plan.style == .band ? .island : b.ink) } }
            if isNew { b.wings?.show(.init(left: false, right: false)) }; b.wings?.refresh(hub.feed)
        }
        let rests = w != nil && m == .compact; b.wings?.show(rests ? on : .init(left: false, right: false))
        b.dye(black: rests && p.style == .band && p.notch != nil, bare: rests && w!.isBare(on), jump: isNew)
        let new = Key(plan: p, mode: m, alert: alert, scale: k, zh: zh); guard new != key || (b.face == nil && !rests) else { return }; key = new
        let acts = IslandFace.Acts(width: { [weak self] in self?.hub.store.edit { $0.islandWidth = $0.islandWidth == .wide ? .small : .wide } }, see: { [weak self] in self?.press() }, dismiss: { [weak self] in self?.shrink() })
        b.put(scale: k, fade: true) { rests ? nil : IslandFace(p, m, ink: b.ink, alert: new.alert, acts) }; b.refresh(hub.feed)
        // 展开时温度要跟得紧，全看还写着延迟；平时只要每秒的那几样
        hub.feed.need(m == .compact ? [.basics] : m == .open && p.wide && p.has(.network) ? [.basics, .sensors, .ping] : [.basics, .sensors], for: self)
    }
    /// 在这块屏上占着哪儿，连底盘，球要让开它。resting 是收起时占着哪儿：贴着上边时两边的字都算，不管这会儿让没让开
    func taken(on d: Display, resting: Bool = false) -> CGRect? {
        guard floater.isShown, let here = display, here.id == d.id else { return nil }; let s = seat(on: d), p = plan(d, s.edge)
        if p.isSplit, resting || mode == .compact { let w = p.wings, half = w.reach + thin.k; return CGRect(x: d.field.middle - half, y: 0, width: half * 2, height: w.height) }
        return pose(d, s, resting: resting).whole(s.edge)
    }
    override func settle(jump: Bool = false) {
        // 贴着上边收着时，窗口钉在屏幕正中间，鼠标照两边的字认；别的时候照身子
        let d = display, p = d.map { plan($0, seat(on: $0).edge) }, w = p?.isSplit == true ? p!.wings : nil
        floater.middle = w == nil ? nil : d!.field.middle; floater.strip = w == nil ? 0 : max(d!.field.menu, w!.height)
        floater.zone = w == nil || mode != .compact ? nil : w!.zone(seen(p!)).map { $0.offsetBy(dx: d!.field.middle, dy: 0) }
        front = w?.front.map { $0.lowerBound + d!.field.middle...$0.upperBound + d!.field.middle }
        super.settle(jump: jump); rail?.ink = .panel(dark: ink.isDark); rail?.lay(floater.isShown ? w : nil, on: d, isShut: mode == .compact); hub.ball.settle(jump: jump)
    }

    // MARK: 让路

    /// 别的软件开了菜单、关了菜单。自己弹的不算，那时候岛停着不动
    func menu(_ on: Bool) { if !on || !hub.isMenuOpen { meet { $0.menu(on, at: $1) } } }
    /// 图标弹的小窗口开了、关了
    func pop(_ on: Bool) { meet { $0.pop(on, at: $1) } }
    /// 点了双箭头
    func tap(voice: Bool = false) { meet { $0.tap(at: $1, voice: voice) } }
    /// 系统的双箭头点开了、收起来了
    func spread(_ on: Bool) { meet { $0.spread(on, at: $1) } }
    /// 右边的图标归谁管
    func take(_ way: Yield.Way) { meet { y, _ in y.way = way } }

    /// 出了一件事，看看两边该不该换样子
    private func meet(_ what: (inout Yield, Double) -> Void) {
        let old = yield, t = CACurrentMediaTime(); what(&yield, t); guard yield != old else { return }
        if yield.out != old.out || yield.way != old.way { rail?.open(yield.out) }
        if yield.shy != old.shy || yield.out != old.out { settle() }; if !yield.canOpen { wait.cancel(); if mode != .compact, !hold.isOn { shrink() } }
        if let due = yield.due { if due != old.due || !back.isOn { back.after(max(0, due - t)) { [weak self] in self?.again() } } } else { back.cancel() }
    }
    /// 到点了：先看一眼鼠标还在不在，漏了它离开的消息也能回来；菜单刚关、鼠标还停在岛上的，也从这里开始数
    private func again() { look(); meet { $0.tick(at: $1) } }
    /// 鼠标在菜单栏的哪儿
    private func follow() {
        guard floater.isShown, !isHeld, let d = display, d.field.menu > 0, floater.middle != nil else { isAcross = false; return meet { $0.move(.off, held: false, at: $1) } }
        let m = floater.mouse(), p = d.local(m), bar = d.holds(m) && p.y < floater.strip
        // 动得快的，上一下还在左边远处，这一下就到了左边那截里：也是要去点菜单，不是来找岛的
        let near = front?.contains(p.x) == true, isle = floater.isNear(0) && !(near && yield.spot == .far && mode == .compact)
        let spot: Yield.Spot = !bar ? .off : isle ? .isle : arrow()?.contains(p.x) == true ? .arrow : near ? .left : p.x < d.field.middle ? .far : .right
        meet { $0.move(spot, held: floater.isPressed(), at: $1) }; if !isle { isAcross = bar }; rail?.hover(bar); floater.body?.wings?.hover(isle)
    }

    // MARK: 展开和收起

    private func fits(_ m: Plan.Mode) -> Bool { guard !isHeld, let d = display else { return false }; let s = seat(on: d); return !hits(pose(d, s, m), d, s.edge) }
    private func change(_ m: Plan.Mode, jump: Bool = false) { wait.cancel(); mode = m; settle(jump: jump) }
    override func shrink() { super.shrink(); wait.cancel(); if mode != .compact { change(.compact); hub.tidy(); hub.ball.glance() } }

    override var isOut: Bool { mode != .compact }
    override func look() {
        follow(); if mode != .compact { if !hold.isOn, !yield.canOpen || !floater.isNear(14) { shrink() }; return }
        // 按着鼠标键路过的，多半拖着东西，不展开
        guard floater.isNear(0), !floater.isPressed(), yield.canOpen else { return wait.cancel() }
        if !wait.isOn, fits(.open) { wait.after(isAcross ? 0.3 : 0.11) { [weak self] in guard let self, mode == .compact, floater.isNear(0), !floater.isPressed(), yield.canOpen, fits(.open) else { return }; change(.open) } }
    }
    /// 自己展开几秒给人看：换了宽窄、换了放哪几样，或者正拖着外形的滑杆。滑杆一直按着就一直开着
    func peek(sliding: Bool = false) {
        guard floater.isShown, mode != .alert, fits(.open) else { return }
        change(.open, jump: sliding && mode == .open && floater.isStill); linger()
    }
    private func linger() { hold.after(2.8) { [weak self] in guard let self else { return }; if floater.isPressed() { linger() } else { look() } } }

    override func warn() -> Bool { guard fits(.alert) else { return false }; change(.alert); return true }
    override func press() { wait.cancel(); super.press() }
    override func gone() { super.gone(); wait.cancel(); back.cancel(); mode = .compact; yield = Yield(); yield.way = rail?.way ?? .none; isAcross = false; rail?.lay(nil, on: nil) }
}
