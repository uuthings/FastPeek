import AppKit
import Core
import Kit

/// 过一会儿再做一件事；再叫一次就从头数
final class Later {
    private var timer: Timer?, run: (@MainActor () -> Void)?, rest = 0.0
    var isOn: Bool { run != nil }
    /// 还要几秒
    var left: Double { timer.map { max(0, $0.fireDate.timeIntervalSinceNow) } ?? rest }
    /// 停住，放开了接着数剩下的。停着时才叫的，放开了才开始数
    var isHalted = false { didSet { if isHalted { rest = left; timer?.invalidate(); timer = nil } else if oldValue { go() } } }
    func after(_ s: Double, _ run: @escaping @MainActor () -> Void) { cancel(); self.run = run; rest = s; if !isHalted { go() } }
    func cancel() { timer?.invalidate(); timer = nil; run = nil; rest = 0 }
    private func go() {
        guard let run else { return }; let t = Timer(timeInterval: rest, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.cancel(); run() } }
        t.tolerance = rest * 0.1; RunLoop.main.add(t, forMode: .common); timer = t
    }
}

/// 岛和球共同的一半：停在哪块屏的哪条边，拖起来、放下，关掉和被全屏挡住时收起来，弹提醒。
/// 现在是什么样子、里面放什么，各写在 Island 和 Ball 里
class Perch {
    let kind: Anchor.Kind, floater: Floater
    unowned let hub: Floats
    private let on: KeyPath<Settings, Bool>, seats: WritableKeyPath<Settings, [String: Settings.Seat]>, wish: WritableKeyPath<Settings, [String]>, start: Settings.Seat
    /// 正拖着时：手在系统屏幕坐标里的哪儿，在哪块屏上，离哪条边最近
    private var held: (at: CGPoint, display: Display, seat: Settings.Seat)?
    /// 正弹着的提醒
    private(set) var alert: Alert?
    /// 自己展开的留多久。数着时鼠标不在也不收
    let hold = Later()

    init(_ kind: Anchor.Kind, _ hub: Floats, _ floater: Floater, on: KeyPath<Settings, Bool>, seats: WritableKeyPath<Settings, [String: Settings.Seat]>, wish: WritableKeyPath<Settings, [String]>, start: Settings.Seat) {
        self.kind = kind; self.hub = hub; self.floater = floater; self.on = on; self.seats = seats; self.wish = wish; self.start = start
        floater.onLook = { [weak self] in self?.glance() }
        floater.onPress = { [weak self] in self?.press() }
        floater.onCarry = { [weak self] in self?.carry($0) }; floater.onDrop = { [weak self] in self?.drop() }
        floater.onMenu = { [weak self] in self?.ask(by: $0) }
        floater.onTone = { [weak self] in self?.settle(jump: true) }
        floater.say = { [weak self] in self?.spoken ?? "" }
    }

    var settings: Settings { hub.store.value }
    var isHeld: Bool { held != nil }
    /// 该在哪块屏上。只在想去的那块拔掉时才换地方
    var display: Display? { held?.display ?? hub.display(settings[keyPath: wish]) }
    func seat(on d: Display) -> Settings.Seat { held?.seat ?? settings[keyPath: seats][d.id] ?? start }

    // MARK: 各自写的

    /// 平时显示着哪几样，其中的时间是哪儿的
    var rests: [Rest.Kind] { [] }
    var clock: Clock? { nil }
    /// 停在这儿时是什么样子
    func pose(_ d: Display, _ s: Settings.Seat, resting: Bool = false) -> Skin { fatalError() }
    /// 里面的东西换好。没变就不动
    func fill(_ b: Body, _ d: Display, _ e: Edge) {}
    /// 正展开着
    var isOut: Bool { false }
    /// 鼠标在附近动了
    func look() {}
    /// 换成提醒的样子。会盖住面板、正拖在手里时不换，返回 false
    func warn() -> Bool { false }
    /// 收回平时的样子
    func shrink() { hold.cancel(); alert = nil }
    /// 刚拖起来，或者整个不见了：计时都停掉，回到平时的样子，怎么摆由叫它的定
    func gone() { hold.cancel(); alert = nil; held = nil }
    /// 几个计时，菜单开着时都停住
    var timers: [Later] { [hold] }
    var ink: Ink { fatalError() }
    /// 读屏软件念的：平时显示的几样。暂停着先说一声
    private var spoken: String {
        let feed = hub.feed; return ((hub.halt.map { [$0.spoken] } ?? []) + rests.compactMap { k in k.topic.map { "\(k.name) \(feed.now[$0.figure].text)" } ?? clock?.spoken(feed.clock) }).joined(separator: L("，"))
    }

    // MARK: 点和提醒

    /// 看一眼鼠标：它动了，或者每次刷新时。拿着的时候锁屏、换用户、来电话，松手的消息会丢，左键已经松了就当松手。
    /// 菜单开着时不看：鼠标去了菜单里，不是走开了
    func glance() { if hub.isMenuOpen { return }; if !isHeld { look() } else if !floater.isPressed() { drop() } }
    /// 弹着提醒时点了去看那一样，不然开面板
    func press() {
        guard let anchor else { return }
        if let a = alert { shrink(); hub.onShow(a.topic, anchor) } else { hub.onOpen(anchor) }
    }
    /// 弹菜单，挨着 p 摆。拿在手里、左键还按着时不弹
    private func ask(by p: CGPoint) { if floater.isShown, !isHeld, !floater.isPressed(), let d = display { hub.pop(kind, by: p, on: d) } }
    /// 弹提醒，留几秒。弹不了时返回 false
    func show(_ a: Alert) -> Bool {
        let old = alert; alert = a; guard warn() else { alert = old; return false }
        hold.after(9) { [weak self] in self?.look() }; return true
    }

    // MARK: 摆好

    /// 照现在的设置、屏幕和该有的样子摆好。什么变了都叫它，没变的它自己会跳过
    func settle(jump: Bool = false) {
        // 拿在手里时，从正全屏的屏上过也一直画着
        guard settings[keyPath: on], let d = display, isHeld || !hub.covered.contains(d.id) else { gone(); hub.feed.need([], for: self); floater.leave(); return }
        let s = seat(on: d), skin = pose(d, s)
        // 展开着时面板来了，或者自己变大、挪了地方，碰到它就收：要看的面板里都有
        if isOut, hits(skin, d, s.edge) { return shrink() }
        floater.inFullScreen = !settings.hideInFullScreen
        if let held { floater.carry(d.local(held.at), skin, s.edge, on: d) { fill($0, d, s.edge) } } else { floater.go(skin, s.edge, on: d, ink: ink, jump: jump) { fill($0, d, s.edge) }; cover() }
    }

    private func carry(_ p: CGPoint) {
        guard let d = hub.displays.first(where: { $0.holds(p) }) ?? display else { return }
        if held == nil { hub.onLift(kind); gone() }
        held = (p, d, d.field.nearest(d.local(p))); settle()
    }
    private func drop() {
        guard var h = held else { return }; held = nil
        // 那块屏正全屏，在那儿本来就藏着，放下去当场不见，会以为丢了：不记，弹回原来的地方
        if hub.covered.contains(h.display.id) { return hub.settle() }
        // 围着刘海时沿着边在哪没有用，记成正中，以后没有刘海了也在中间
        if kind == .island, h.display.field.wraps(h.seat.edge) { h.seat.at = 0.5 }
        let id = h.display.id, seat = h.seat, all = hub.displays.map(\.id)
        hub.store.edit { $0[keyPath: seats][id] = seat; $0[keyPath: wish] = Home.moved($0[keyPath: wish], to: id, all) }
        hub.settle()
    }

    // MARK: 和面板

    /// 收起时占着哪儿，从这块屏的左上角算起
    private func resting(_ d: Display) -> Skin { pose(d, seat(on: d), resting: true) }
    /// 面板挨着它摆。算的是收起时的身子，不算底盘
    var anchor: Anchor? { display.map { d in Anchor(kind, d.global(resting(d).rect), seat(on: d).edge, d.screen) } }
    /// 贴在左右两侧时占着的地方，连底盘；贴上下边的不用面板让，被盖住时自己先藏起来
    var claim: CGRect? {
        guard floater.isShown, let d = display else { return nil }; let e = seat(on: d).edge
        return e.isSide ? d.global(resting(d).whole(e)) : nil
    }
    /// 变成 s 这个样子会不会碰到面板，会碰到就不展开
    func hits(_ s: Skin, _ d: Display, _ e: Edge) -> Bool { hub.panelFrame.map(d.global(s.whole(e)).intersects) ?? false }
    /// 贴上下边、正好被面板盖住时先看不见
    func cover() { if let d = display { let e = seat(on: d).edge; floater.veil(!e.isSide && !isHeld && hits(resting(d), d, e)) } }
}
