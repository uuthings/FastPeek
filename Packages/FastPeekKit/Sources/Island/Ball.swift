import AppKit
import Core
import Kit

/// 吸附球：平时露着一样，默认是温度，几秒没人理就缩成一条，鼠标靠近再拉开
final class Ball: Perch {
    private(set) var state = BallFace.Look.rest
    /// 多久没人理了
    private let idle = Later()
    private struct Key: Equatable { var state: BallFace.Look, edge: Edge, rest: Rest.Kind, others: [Topic], clock: Clock?, alert: Alert?, halt: Halt?, fresh: String?, scale: CGFloat, zh: Bool }
    private var key: Key?

    /// 窗口要装得下拉得最开的样子（暂停着），加上留意鼠标的那一圈
    static let room = CGSize(width: 340, height: 244), margin: CGFloat = 26
    init(_ hub: Floats, windowed: Bool) {
        super.init(.ball, hub, Floater(ball: true, room: Self.room, margin: Self.margin, windowed: windowed), on: \.ballOn, seats: \.ballSeats, wish: \.ballScreens, start: .init(.left, 0.7))
        floater.title = { L("吸附球") }
    }
    override var ink: Ink { .panel(dark: settings.isDark(\.ballTheme, system: NSApp.effectiveAppearance.isDark)) }
    override var timers: [Later] { super.timers + [idle] }
    /// 平时显示哪一样。它的读数关掉了、这台电脑没有，就换成温度；温度也关了，换后面还开着的头一样
    private var rest: Rest.Kind {
        func has(_ k: Rest.Kind) -> Bool { k.topic.map { settings.has($0, battery: hub.feed.machine.hasBattery) } ?? true }
        return [settings.ballRest.kind, .temperature, .cpu, .gpu, .memory].first(where: has) ?? .temperature
    }
    override var rests: [Rest.Kind] { [rest] + others.compactMap { Rest.Kind(rawValue: $0.rawValue) } }
    override var clock: Clock? { hub.clocks.ball }
    /// 拉开后多出来的几样、几格
    private var others: [Topic] { BallFace.others(rest, off: settings.off) }
    private var cells: [CGFloat] { BallFace.cells(others, hub.halt) }

    /// 圆角和底盘：缩成一条时再小一些
    private func skin(_ l: BallFace.Look, _ e: Edge, _ cells: [CGFloat]) -> Skin {
        let s = l.size(e, cells), f = settings.ballForm, thin = l == .dock
        return Skin(w: s.width, h: s.height, r: thin ? Skin.twos(f.radius * 0.4) : f.radius, k: thin ? Skin.twos(f.base * 0.5) : f.base)
    }
    private func pose(_ d: Display, _ s: Settings.Seat, _ l: BallFace.Look) -> Skin {
        let e = s.edge, f = d.field, isle = hub.island!, cells = cells, rest = skin(.rest, e, cells), now = skin(l, e, cells); var at = s
        if !isHeld {
            // 岛收着时，按拉开、弹提醒里最大的让，到时候就不用再挪
            let near = skin(.near, e, cells), warn = skin(.alert, e, cells), open = isle.taken(on: d); var most = rest; most.w = max(near.w, warn.w); most.h = max(near.h, warn.h)
            at = f.aside(s, [most, near, rest], from: isle.taken(on: d, resting: true))
            // 岛展开了，再照现在多大让一次。鼠标停在球上时，先照收起的定下在哪一头：不然它会跳到岛的另一边，从鼠标底下跑掉
            if l == .near { at = f.aside(at, [rest], from: open) }
            at = f.aside(at, l == .dock ? [rest] : [now, rest], from: open)
        }
        return f.seat(at, now, rest: rest, clear: true)
    }
    override func pose(_ d: Display, _ s: Settings.Seat, resting: Bool = false) -> Skin { pose(d, s, resting || isHeld ? .rest : state) }

    override func fill(_ b: Body, _ d: Display, _ e: Edge) {
        // 太热了的提醒弹着时，一直写着温度
        let new = Key(state: isHeld ? .rest : state, edge: e, rest: alert?.kind == .heat ? .temperature : rest, others: others, clock: clock, alert: alert, halt: hub.halt, fresh: settings.nudge == .ball ? hub.feed.fresh?.version : nil, scale: d.screen.backingScaleFactor, zh: Tongue.isChinese)
        guard new != key || b.face == nil else { return }; key = new; b.topic = new.rest == .network ? nil : new.rest.topic; b.isPaused = new.halt != nil; b.hasDot = new.fresh != nil && new.state == .dock
        b.put(scale: new.scale, fade: true) { BallFace(new.state, e, new.rest, new.others, clock: new.clock, alert: new.alert, halt: new.halt, fresh: new.fresh, ink: b.ink) }; b.refresh(hub.feed)
        hub.feed.need(new.state == .near || new.state == .alert ? [.basics, .sensors] : [], for: self)
    }

    // MARK: 拉开和缩回

    /// 换成这个样子会不会盖住面板。under 是还要看鼠标在不在它上面：停在角上、岛在旁边正展开着时，拉开要躲到一头去，
    /// 鼠标就落空了，缩回来又被停到，会来回闪，所以先不拉开
    private func fits(_ l: BallFace.Look, under: Bool = false) -> Bool {
        guard !isHeld, let d = display else { return false }; let s = seat(on: d), p = pose(d, s, l); return !hits(p, d, s.edge) && (!under || floater.isNear(14, p))
    }
    private func change(_ l: BallFace.Look, jump: Bool = false) { idle.cancel(); state = l; settle(jump: jump) }
    override func shrink() { super.shrink(); change(.rest) }

    override var isOut: Bool { state == .near || state == .alert }
    override func look() {
        switch state {
        case .rest, .dock:
            guard floater.isNear(state == .dock ? Self.margin : 0) else { return }
            if !cells.isEmpty, fits(.near, under: true) { change(.near) } else if state == .dock { change(.rest) }
        case .near, .alert: if !hold.isOn, !floater.isNear(14) { shrink() }
        }
    }
    private func doze() { idle.after(5) { [weak self] in self?.nap() } }
    /// 五秒没人理，缩成一条。面板正从它这儿开着、滑杆还按着、鼠标还在旁边时不缩，再等五秒。
    /// 旁边照缩了以后多近会醒来算：不然鼠标停着没动，它一缩又醒，隔几秒动一下
    func nap() {
        guard state == .rest, floater.isShown, let d = display else { return }
        if fits(.near), !floater.isNear(0), !floater.isNear(Self.margin, pose(d, seat(on: d), .dock)), !floater.isPressed() { change(.dock) } else { doze() }
    }
    /// 拖外形的滑杆：球一直在外面，跟着手变
    func reshape() { change(state == .dock ? .rest : state, jump: floater.isStill && state != .dock) }

    override func warn() -> Bool { guard fits(.alert) else { return false }; change(.alert); return true }
    override func press() { if alert == nil { change(.rest) }; super.press() }
    override func gone() { super.gone(); idle.cancel(); state = .rest }
    override func settle(jump: Bool = false) { super.settle(jump: jump); if state == .rest, !isHeld, floater.isShown, !idle.isOn { doze() } }
}
