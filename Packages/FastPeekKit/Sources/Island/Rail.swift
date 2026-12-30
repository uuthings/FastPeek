import AppKit
import Core
import Kit

/// 岛在菜单栏上的耳目和手脚：鼠标进没进菜单栏、谁的菜单和小窗口开着，右边的图标收起来、放回去。几时让、怎么让由岛和 Yield 定。
/// 只在岛贴着有菜单栏的屏幕上边时才干活，别的时候窗口、监听、空白图标都不留。都不要权限
final class Rail: NSObject {
    /// 鼠标在菜单栏里动了，进来、出去了；菜单、图标弹的小窗口、系统的双箭头开了关了；点了双箭头（读屏软件按的是真）；右边换了归谁管；菜单栏换了深浅
    var onLook: () -> Void = {}, onMenu: (Bool) -> Void = { _ in }, onPop: (Bool) -> Void = { _ in }, onSpread: (Bool) -> Void = { _ in }, onTap: (Bool) -> Void = { _ in }, onWay: (Yield.Way) -> Void = { _ in }, onTone: () -> Void = {}
    private let bar = Bar(), tuck: Tuck, late = Later(), poll = Later(), sort = Later()
    private var display: Display?, sides: [Sill] = [], pad: Pad?, presses: Presses?, pops: Set<Int> = [], old: Set<Int> = [], apps: NSKeyValueObservation?
    /// 岛正收着。展开了会盖住双箭头，那时候箭头上不接鼠标
    private var isShut = true
    /// 双箭头停上去那张小卡的颜色，跟着岛
    var ink = Ink.light { didSet { if ink.tone != oldValue.tone { seat() } } }

    override init() {
        tuck = Tuck(bar) { s, run in DispatchQueue.main.asyncAfter(deadline: .now() + s) { MainActor.assumeIsolated(run) } }; super.init()
        tuck.onWay = { [weak self] in self?.onWay($0); self?.seat() }; tuck.onEdge = { [weak self] in self?.seat() }; tuck.onSpread = { [weak self] in self?.onSpread($0) }
        bar.onMove = { [weak self] in self?.tuck.moved() }; bar.onWide = { [weak self] in self?.changed() }; bar.onTone = { [weak self] in self?.onTone() }
    }
    /// 自己的菜单栏图标，外面给
    var icon: () -> NSStatusBarButton? { get { bar.icon } set { bar.icon = newValue; if display != nil { bar.listen(); onTone() } } }
    var shift: ((Double) -> Void)? { get { bar.shift } set { bar.shift = newValue } }
    var isDark: Bool? { bar.isDark }
    var way: Yield.Way { tuck.way }
    /// 双箭头在哪，从屏幕左边算起
    var arrow: ClosedRange<Double>? { tuck.edge.map { $0 - Tuck.touch.upperBound...$0 - Tuck.touch.lowerBound } }

    /// 岛收着时占着哪儿，现在是不是收着。空的是它不在菜单栏上
    func lay(_ w: Wings?, on d: Display?, isShut: Bool = true) {
        guard let w, let d, d.field.menu > 0 else { return stop() }
        if display?.id != d.id || display?.frame != d.frame || display?.field.menu != d.field.menu { stop(); display = d; bar.display = d; start(d) }
        tuck.lay(.init(notch: d.field.notch.map { Double($0.maxX) }, end: d.field.middle + w.end, width: d.frame.width)); if isShut != self.isShut { self.isShut = isShut; seat() }
    }
    /// 自己的图标开了、关了。刚开的，系统可能正好摆在收起来的那几个里，从头量才看得到
    func check() { if display != nil { bar.listen(); weigh(0.5, isDeep: true) } }
    /// 岛的右边让开了，或者回来了
    func open(_ on: Bool) { tuck.open(on); seat() }

    private func start(_ d: Display) {
        bar.listen()
        // 岛的窗口最宽 1024，它自己留意着中间；两边剩下的菜单栏各盖一条全透明的，只用来知道鼠标进没进来，点得穿
        let gap = (d.frame.width - Island.room.width) / 2; if gap > 0 { sides = [0, d.frame.width - gap].map { x in let s = Sill(d.global(CGRect(x: x, y: 0, width: gap, height: d.field.menu))); s.onLook = { [weak self] in self?.onLook() }; return s } }
        // 别的软件开了菜单，系统会广播。自己不在前台时，默认要攒着，等到前台才给
        for (n, s) in [("HIToolbox.beginMenuTrackingNotification", #selector(began)), ("HIToolbox.endMenuTrackingNotification", #selector(ended)), ("screenIsUnlocked", #selector(woke))] { DistributedNotificationCenter.default().addObserver(self, selector: s, name: .init("com.apple.\(n)"), object: nil, suspensionBehavior: .deliverImmediately) }
        // 软件打开、退出的通知不发给只有菜单栏图标的那一类，要紧的正是它们，所以盯着名单。
        // 后台的小程序一秒里来去好几个；网页的助手也算在那一类里，每开一页就来一个，都放在软件的 Frameworks 里：这两样不算
        apps = NSWorkspace.shared.observe(\.runningApplications, options: [.old, .new]) { [weak self] _, c in
            if ((c.newValue ?? []) + (c.oldValue ?? [])).contains(where: { $0.activationPolicy != .prohibited && $0.bundleURL?.path.contains("/Contents/Frameworks/") != true }) { MainActor.assumeIsolated { self?.changed() } }
        }
        let c = NSWorkspace.shared.notificationCenter
        c.addObserver(self, selector: #selector(switched), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        c.addObserver(self, selector: #selector(moved), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil); c.addObserver(self, selector: #selector(woke), name: NSWorkspace.screensDidWakeNotification, object: nil)
    }
    private func stop() {
        guard display != nil else { return }; display = nil; tuck.lay(nil); sides.forEach { $0.close() }; sides = []; pad?.close(); pad = nil; hover(false)
        for l in [late, poll, sort] { l.cancel() }; pops = []; apps = nil; deep = false; onMenu(false); onPop(false); DistributedNotificationCenter.default().removeObserver(self); NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    // MARK: 菜单、小窗口

    /// 广播里不写是谁开的，在别处点右键也一样来。打开那一刻鼠标在这条菜单栏里的才当真；不在的，等它画出来，看是不是正挂在菜单栏底下（用键盘开的）
    @objc private func began() {
        guard let d = display else { return }; let m = NSEvent.mouseLocation; if d.holds(m), d.local(m).y < d.field.menu { onMenu(true); return wake() }
        late.after(0.06) { [weak self] in guard let self, display?.id == d.id, hangs(d) else { return }; onMenu(true); wake() }
    }
    private func hangs(_ d: Display) -> Bool {
        let top = (NSScreen.screens.first?.frame.maxY ?? 0) - d.frame.maxY + d.field.menu; return Bar.windows(Int(CGWindowLevelForKey(.popUpMenuWindow))).contains { abs($0.frame.minY - top) < 6 && d.frame.minX...d.frame.maxX ~= $0.frame.midX }
    }
    @objc private func ended() { late.cancel(); onMenu(false) }
    /// 关了的那一声没收到时，不能一直让着：过半分钟看一眼，屏幕上没有菜单了就当它关了
    private func wake() { late.after(30) { [weak self] in guard let self else { return }; if Bar.windows(Int(CGWindowLevelForKey(.popUpMenuWindow))).isEmpty { onMenu(false) } else { wake() } } }

    /// 鼠标在菜单栏里时才看点击：点了系统画的双箭头，点开了图标弹的小窗口，都不归我们接，只能从旁边看。
    /// 图标弹的小窗口没有广播，进来时先记下已经有哪些，点了以后看多了谁
    func hover(_ on: Bool) {
        if !on { presses = nil } else if presses == nil { switched(); old = popups; presses = Presses(count: { CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown) }) { [weak self] _, ours in if ours == nil { self?.clicked() } } }
    }
    private func clicked() {
        guard let d = display, d.holds(NSEvent.mouseLocation) else { return }; let p = d.local(NSEvent.mouseLocation); guard p.y < d.field.menu, p.x > d.field.middle else { return }
        if way == .system, arrow?.contains(p.x) == true { return onTap(false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in MainActor.assumeIsolated { self?.spot() } }
    }
    private func spot() { if display != nil { pops.formUnion(popups.subtracting(old)); follow() } }
    /// 图标弹的小窗口：和图标在一层，比菜单栏高得多
    private var popups: Set<Int> { let me = getpid(); return Set(Bar.windows(25).filter { $0.pid != me && $0.frame.height > 60 }.map(\.id)) }
    private func follow() { if !pops.isEmpty { pops.formIntersection(popups) }; onPop(!pops.isEmpty); if !pops.isEmpty { poll.after(0.5) { [weak self] in self?.follow() } } }

    // MARK: 图标

    /// 等新开的软件把图标摆上来再量
    @objc private func changed() { weigh(1.5) }
    /// 睡醒、解锁以后从头量一遍：睡着时少掉的图标，收着的时候看不出来
    @objc private func woke() { weigh(2, isDeep: true) }
    /// 过一会儿量一遍，几件事挨着来就并成一回。isDeep 是收着也放出来从头量，并的时候有一件要就算
    private func weigh(_ s: Double, isDeep: Bool = false) { deep = deep || isDeep; sort.after(max(s, sort.left)) { [weak self] in guard let self else { return }; let all = deep; deep = false; if all { tuck.renew() } else { tuck.check() } } }
    private var deep = false
    /// 换到前台的软件可能在另一块屏上
    private var wasHere = true
    @objc private func switched() { let now = bar.isHere; if now != wasHere { wasHere = now; tuck.again() } }
    /// 每张桌面的壁纸不一样，菜单栏的深浅也跟着变。自己没有图标在上面时，要放个小记号才看得到
    @objc private func moved() { switched(); if bar.isBlind { tuck.check() } }
    /// 我们管的双箭头上盖一小块接鼠标：一碰到就知道；手快、抢在系统的箭头没了之前点下去的那一下也由它接住，不落到系统的箭头上。
    /// 归系统管的那种不盖，要让点击落到它上面
    private func seat() {
        guard let d = display, let a = arrow, isShut, way == .touch || way == .click else { pad?.close(); pad = nil; return }
        let r = d.global(CGRect(x: a.lowerBound, y: 0, width: a.upperBound - a.lowerBound, height: d.field.menu))
        if pad == nil { let p = Pad(r); p.view.onLook = { [weak self] in self?.onLook() }; p.view.onTap = { [weak self] in self?.onTap($0) }; pad = p } else if pad!.frame != r { pad!.setFrame(r, display: true) }
        pad!.view.set(isOpen: tuck.isOut, ink: ink)
    }
}

/// 只留意鼠标的一条，全透明，点得穿。不要设 ignoresMouseEvents，见 Floater
private final class Sill: FloatingPanel {
    var onLook: () -> Void = {}
    init(_ r: CGRect) {
        super.init(r, level: .init(NSWindow.Level.mainMenu.rawValue + 3)); collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenNone, .ignoresCycle]
        let v = Feeler(CGRect(origin: .zero, size: r.size)); v.onLook = { [weak self] in self?.onLook() }; contentView = v; orderFrontRegardless()
    }
}
/// 鼠标进来、出去了都说一声
private class Feeler: Box {
    var onLook: () -> Void = {}
    override init(_ r: CGRect) { super.init(r); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)) }
    override func mouseEntered(with event: NSEvent) { onLook() }
    override func mouseExited(with event: NSEvent) { onLook() }
}

/// 盖在双箭头上的一小块。看着什么都没有，停着时垫一层淡灰
private final class Pad: FloatingPanel {
    let view: Knob
    init(_ r: CGRect) {
        view = Knob(CGRect(origin: .zero, size: r.size)); super.init(r, level: .init(NSWindow.Level.mainMenu.rawValue + 3)); collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenNone, .ignoresCycle]
        // 明着设过一次，透明的地方就也接点击
        ignoresMouseEvents = false; contentView = view; orderFrontRegardless()
    }
}
private final class Knob: Feeler {
    /// 按了一下，读屏软件按的是真
    var onTap: (Bool) -> Void = { _ in }
    private let plate = Layer(); private var name = "", tone: Ink.Tone?
    override init(_ r: CGRect) {
        super.init(r); plate.frame = CGRect(x: (r.width - 24) / 2, y: ((r.height - 24) / 2).rounded(), width: 24, height: 24); plate.cornerRadius = 6; plate.backgroundColor = Ink.hex(0x808890, 0.22); plate.opacity = 0; add(plate)
        // 拖着文件来，停半秒也算点开
        registerForDraggedTypes([.fileURL, .URL, .string, .png, .tiff])
    }
    func set(isOpen: Bool, ink: Ink) { let new = isOpen ? L("收起") : L("显示被遮挡的图标"); if new != name || ink.tone != tone { name = new; tone = ink.tone; tip(new, ink: ink) } }
    override func mouseEntered(with event: NSEvent) { Motion.set(plate, "opacity", to: 1, Motion.fast); super.mouseEntered(with: event) }
    override func mouseExited(with event: NSEvent) { Motion.set(plate, "opacity", to: 0, Motion.fast); super.mouseExited(with: event) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onTap(false) }
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { onLook(); return [] }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { onLook(); return [] }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { onLook() }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { name }
    override func accessibilityPerformPress() -> Bool { onTap(true); return true }
}
