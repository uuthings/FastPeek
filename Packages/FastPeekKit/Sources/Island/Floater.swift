import AppKit
import Core
import Kit

/// 一块浮着的东西：一扇透明窗口，里面一张画板。管它怎么从一个样子走到另一个样子、怎么跟着手走；
/// 什么时候是什么样子，由 Perch 和它下面的 Island、Ball 定。
///
/// 窗口大小是定死的，能装下所有样子，只挪不变大小：变大小的那一帧，屏幕上会先露出没跟上的旧画面。
/// 空白处点得穿、又收得到鼠标进出，都是系统照透明的地方自己给的。不要去设 ignoresMouseEvents，设过一次就两样都没了。
final class Floater: NSObject {
    /// 鼠标在附近动了，或者进来、出去了
    var onLook: () -> Void = {}
    /// 点了一下；拖着，给的是鼠标在系统屏幕坐标里的位置；松手了；要弹菜单，给的是挨着哪一点
    var onPress: () -> Void = {}, onCarry: (CGPoint) -> Void = { _ in }, onDrop: () -> Void = {}, onMenu: (CGPoint) -> Void = { _ in }
    /// 系统换了深浅
    var onTone: () -> Void = {}
    /// 读屏软件念的
    var title: () -> String = { "" }, say: () -> String = { "" }

    private let ball: Bool, room: CGSize, margin: CGFloat, windowed: Bool
    /// 全屏的桌面上露不露面。只管得到没放上 Shelf 的窗口
    var inFullScreen = false { didSet { if inFullScreen != oldValue { panel?.collectionBehavior = behavior } } }
    private var behavior: NSWindow.CollectionBehavior { inFullScreen ? [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle] : [.canJoinAllSpaces, .stationary, .fullScreenNone, .ignoresCycle] }

    private(set) var display: Display?, edge = Edge.top
    /// 要走到的样子；没露面是空的
    private(set) var goal: Skin?
    private var panel: FloatingPanel?, stage: Stage?, origin: CGPoint?
    /// 窗口放在哪一层上，切桌面时才停得住。没放成是空的；窗口关了才能丢开
    private(set) var shelf: Shelf?

    /// 窗口的正中间钉在屏幕的哪儿。岛贴着上边时用：两边的字停在原处，只有皮在动。空的就跟着身子走
    var middle: Double?
    /// 鼠标在哪几块地方算在它上面，从屏幕左上角算起。空的就是身子那一整块
    var zone: [CGRect]? { didSet { if zone != oldValue, stage != nil, goal != nil { watch() } } }
    /// 上边从头到尾这么高的一条也留意着鼠标：要知道它是从菜单栏上横着过来的，还是从下面上来的
    var strip = 0.0

    /// 走弹簧的六个数：沿着边的中点、离边多远、宽、高、圆角、底盘。拖在手里时，前两个换成中心离手多远
    private var x = SIMD8<Double>.zero, v = SIMD8<Double>.zero
    private var spring: Spring?, began = 0.0, last = 0.0, side = 0.0, link: CADisplayLink?
    /// 拖着时手在哪，从这块屏的左上角算起
    private(set) var hand: CGPoint?
    private var leaving = false

    /// room 是窗口多大，margin 是鼠标离多近就算靠近。windowed 写 false 时不开窗口，测试用
    init(ball: Bool, room: CGSize, margin: CGFloat, windowed: Bool = true) { self.ball = ball; self.room = room; self.margin = margin; self.windowed = windowed }

    var isShown: Bool { goal != nil && !leaving }
    /// 停稳了没有。拖滑杆时停稳了的直接跟着变，还在路上的继续走
    var isStill: Bool { spring == nil }
    /// 真的看得见：没被别的桌面、锁屏挡在外面
    var isVisible: Bool { isShown && (panel?.occlusionState.contains(.visible) ?? !windowed) }
    var body: Body? { stage }

    // MARK: 走

    /// 走到这个样子。jump 是直接到位：睡醒、换分辨率、拖滑杆时用。第一次露面、松手后弹回别的屏，从边上长出来；别的时候换屏直接过去。
    /// fill 把里面的东西换好，画板这时已经备好了
    func go(_ s: Skin, _ e: Edge, on d: Display, ink: Ink, jump: Bool = false, fill: (Body) -> Void) {
        let away = display.map { $0.frame != d.frame } ?? true, old = stage == nil ? nil : now, grows = old == nil || (away && hand != nil), fresh = stage?.ink.tone != ink.tone
        if fresh { open(ink) }; fill(stage!)
        if !fresh, !away, !jump, !leaving, hand == nil, e == edge, s == goal { return }
        let to = s.numbers(e, in: d.field.size)
        if let old, !away {
            // 换了边、刚松手：离边多远照新的边重新算
            if e != edge || hand != nil { x = old.numbers(e, in: d.field.size); v[0] = 0; v[1] = 0 }
        } else { x = to; v = .zero; if grows { x[e.isSide ? 2 : 3] = 0 } }
        display = d; edge = e; goal = s; hand = nil; leaving = false
        run(to, jump: jump || (away && !grows)); watch()
        if let panel { panel.orderFrontRegardless(); if shelf == nil { shelf = Shelf.take(panel) } }
    }

    /// 跟着手走。p 是手在这块屏上的位置，s 是拖着时的样子，e 是离得最近的边，快碰到它时底盘张开
    func carry(_ p: CGPoint, _ s: Skin, _ e: Edge, on d: Display, fill: (Body) -> Void) {
        guard let stage else { return }; fill(stage)
        if hand == nil { let old = now; x[0] = old.x + old.w / 2 - p.x; x[1] = old.y + old.h / 2 - p.y; v[0] = 0; v[1] = 0 }
        let to = SIMD8(0, 0, s.w, s.h, s.r, s.k, 0, 0), same = hand != nil && (spring?.goal ?? x) == to; hand = p; display = d; edge = e; goal = s; leaving = false
        if same { paint() } else { run(to, jump: false) }
    }

    /// 缩回边里去，缩完把窗口和里面的东西都放掉。锁着屏、在别的桌面上时看不见，也不会一帧一帧地叫，直接关
    func leave() {
        guard var s = goal, let d = display, !leaving else { return }; guard isVisible else { return close() }
        if hand != nil { x = now.numbers(edge, in: d.field.size); v[0] = 0; v[1] = 0; hand = nil }
        if edge.isSide { s.w = 0 } else { s.h = 0 }
        var to = s.numbers(edge, in: d.field.size); to[1] = x[1]; leaving = true; run(to, jump: false)
    }
    func close() { rest(); panel?.contentView = nil; panel?.close(); panel = nil; shelf = nil; stage = nil; goal = nil; hand = nil; origin = nil; leaving = false }

    private func open(_ ink: Ink) {
        rest(); let s = Stage(room, ball: ball, ink: ink); s.floater = self; stage = s; origin = nil; guard windowed else { return }
        let p = panel ?? {
            // 盖住菜单栏，又在菜单、提示下面
            let p = FloatingPanel(CGRect(origin: .zero, size: room), level: .init(NSWindow.Level.mainMenu.rawValue + 3))
            p.collectionBehavior = behavior; p.allowsToolTipsWhenApplicationIsInactive = true; return p
        }()
        p.contentView = s; panel = p
    }

    /// 这一刻的样子
    private var now: Skin {
        let size = display!.field.size; guard let hand else { return Skin(x, edge, in: size) }
        // 不拖出屏幕：“显示器各有各的空间”开着时，跨屏的窗口整个不显示
        return Skin(x: min(max(hand.x + x[0] - x[2] / 2, 0), size.width - x[2]), y: min(max(hand.y + x[1] - x[3] / 2, 0), size.height - x[3]), w: x[2], h: x[3], r: x[4], k: x[5])
    }

    private func run(_ to: SIMD8<Double>, jump: Bool) {
        guard !jump, !Motion.isOff, let stage, stage.window != nil else { x = to; v = .zero; rest(); if leaving { close() } else { paint() }; return }
        began = link == nil ? CACurrentMediaTime() : last; spring = Spring(from: x, speed: v, to: to); side = (x[1] - to[1]).sign == .minus ? -1 : 1
        guard link == nil else { return }
        last = began; let l = stage.displayLink(target: self, selector: #selector(tick)); l.add(to: .main, forMode: .common); link = l
    }
    @objc private func tick(_ l: CADisplayLink) {
        guard let spring else { return rest() }
        last = l.targetTimestamp; (x, v) = spring.at(max(0, last - began))
        // 离边多远不回弹：碰到就停住，不然贴着边的那头会弹起来露一条缝
        if hand == nil, (x[1] - spring.goal[1]) * side <= 0 { x[1] = spring.goal[1]; v[1] = 0 }
        if Spring.still(x, v, spring.goal) { x = spring.goal; v = .zero; rest(); if leaving { return close() } }
        paint()
    }
    /// 停下来，不留着每帧叫一次的那条线
    private func rest() { link?.invalidate(); link = nil; spring = nil }

    /// 身子在这儿时窗口放哪，从屏幕左上角算起：钉在 middle 正中间，没有就照身子，不出屏幕。
    /// 从别的边放到顶上时身子还在半路，先迁就它，不然前半截在窗口外面
    func place(_ s: Skin, middle: Double?, in size: CGSize) -> CGPoint {
        let l = min(max((middle ?? s.x + s.w / 2) - room.width / 2, s.x + s.w + margin - room.width), s.x - margin)
        return CGPoint(x: min(max(l, 0), size.width - room.width).rounded(), y: min(max(s.y + s.h / 2 - room.height / 2, 0), size.height - room.height).rounded())
    }
    private func paint() {
        guard let stage, let d = display else { return }
        let s = now, size = d.field.size
        let o = place(s, middle: hand == nil ? middle : nil, in: size)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // 窗口挪多少，里面反着挪多少，两样在同一帧里换，看着就没动
        let at = d.global(CGRect(origin: o, size: room)).origin; if at != origin { origin = at; panel?.setFrameOrigin(at) }
        stage.lay(s, edge, base: s.base(gap: s.gap(edge, in: size)), from: o, moving: spring != nil, middle: middle)
        CATransaction.commit(); if spring == nil { watch() }
    }

    // MARK: 鼠标

    /// 鼠标在系统屏幕坐标里的位置，左键按没按着，正在处理的是哪个事件。测试时换成假的
    var mouse: () -> CGPoint = { NSEvent.mouseLocation }, isPressed: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }, event: () -> NSEvent? = { NSApp.currentEvent }
    /// 鼠标离要走到的样子有没有这么近。照要走到的算，不照走到一半的：张开的时候鼠标不会忽然落在外面。也能先问还没走的样子
    func isNear(_ m: CGFloat, _ to: Skin? = nil) -> Bool {
        guard let g = to ?? goal, let d = display, d.holds(mouse()) else { return false }; let p = d.local(mouse())
        return (to == nil ? zone ?? [g.rect] : [g.rect]).contains { r in p.x >= r.minX - m && p.x <= r.maxX + m && p.y >= r.minY - m && p.y <= r.maxY + m }
    }
    /// 按下以后挪开了没有。手抖一下不算
    func isMoved(from a: CGPoint) -> Bool { let p = mouse(); return hypot(p.x - a.x, p.y - a.y) >= 5 }
    /// 读屏软件叫菜单。鼠标不一定在这儿，挨着身子正中摆
    func callMenu() { if let g = goal, let d = display { let r = d.global(g.rect); onMenu(CGPoint(x: r.midX, y: r.midY)) } }
    /// 窗口停下、或者要去的地方变了：重新圈一遍要留意鼠标的那一片
    private func watch() {
        guard let stage, let g = goal, let d = display, let origin else { return }
        let all = zone.map { $0.dropFirst().reduce($0[0]) { $0.union($1) } } ?? g.rect, r = all.offsetBy(dx: d.frame.minX - origin.x, dy: origin.y + room.height - d.frame.maxY), near = r.insetBy(dx: -margin, dy: -margin)
        stage.watch(r, strip > 0 ? near.union(CGRect(x: 0, y: 0, width: room.width, height: strip)) : near)
    }
    /// 被面板盖住时先藏起来，不关窗口
    func veil(_ on: Bool) { if let l = stage?.layer, l.opacity != (on ? 0 : 1) { Motion.set(l, "opacity", to: on ? 0 : 1, 0.16) } }
}

/// 装在窗口里的画板，认鼠标和读屏软件
private final class Stage: Body {
    weak var floater: Floater?
    private var area: NSTrackingArea?, down: CGPoint?, dragging = false
    /// 右键，或者按着 ⌃ 的左键，按在哪
    private var aim: CGPoint?
    private let opener = Opener()

    /// 除了按钮，点在哪都算点它自己：拖着时里面的东西会换掉，换掉的要是接了鼠标，后面的拖动就断了。要菜单的那一下，按钮也不接
    override func hitTest(_ p: NSPoint) -> NSView? {
        var v = super.hitTest(p); while let x = v, x !== self, !(x is Press) { v = x.superview }; return v != nil && floater?.event()?.asksMenu == true ? self : v
    }
    /// body 是身子在画板里的哪儿，around 是要留意鼠标的那一片
    func watch(_ body: CGRect, _ around: CGRect) {
        if opener.superview == nil { opener.stage = self; addSubview(opener) }; opener.frame = body
        let r = around.intersection(bounds); guard area?.rect != r else { return }; if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: r, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways], owner: self); addTrackingArea(a); area = a
    }
    override func mouseEntered(with event: NSEvent) { floater?.onLook() }
    override func mouseExited(with event: NSEvent) { floater?.onLook() }
    override func mouseMoved(with event: NSEvent) { floater?.onLook() }

    override func mouseDown(with event: NSEvent) { dragging = false; if event.asksMenu { down = nil; aim = floater?.mouse() } else { down = floater?.mouse() } }
    override func mouseDragged(with event: NSEvent) {
        guard let floater, let down, dragging || floater.isMoved(from: down) else { return }
        dragging = true; floater.onCarry(floater.mouse())
    }
    override func mouseUp(with event: NSEvent) { guard down != nil else { return ask() }; down = nil; if dragging { dragging = false; floater?.onDrop() } else { floater?.onPress() } }
    override func rightMouseDown(with event: NSEvent) { aim = floater?.mouse() }
    override func rightMouseUp(with event: NSEvent) { ask() }
    /// 松开才弹菜单：按下就弹，系统会把接下来的那一下点击吃掉，图标那边量过。按住挪开了再松手，就是不要了
    private func ask() { guard let floater, let a = aim else { return }; aim = nil; if !floater.isMoved(from: a) || floater.isNear(14) { floater.onMenu(floater.mouse()) } }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); if window != nil { floater?.onTone() } }

    // 读屏软件看到的是一组：一个“打开面板”，加上里面的按钮
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { floater?.title() }
    /// 菜单关了才回来，读屏软件等不了那么久：先答应，下一轮再弹。排进主循环，不排进主队列：从主队列里弹，菜单开着时别的都堵在后面，数也来不了
    override func accessibilityPerformShowMenu() -> Bool { RunLoop.main.perform { [weak self] in MainActor.assumeIsolated { self?.floater?.callMenu() } }; return true }

    /// 只给读屏软件按的，盖在身子上，看不见，鼠标也点不到它
    private final class Opener: NSView {
        weak var stage: Stage?
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .button }
        override func accessibilityLabel() -> String? { L("打开面板") }
        override func accessibilityValue() -> Any? { stage?.floater?.say() }
        override func accessibilityPerformPress() -> Bool { stage?.floater?.onPress(); return true }
        override func accessibilityPerformShowMenu() -> Bool { stage?.accessibilityPerformShowMenu() ?? false }
    }
}

private extension NSEvent {
    /// 要菜单的那一下：右键，或者按着 ⌃ 点
    var asksMenu: Bool { type == .rightMouseDown || type == .leftMouseDown && modifierFlags.contains(.control) }
}
