import AppKit
import Core
import Kit

/// 灵动岛和吸附球。设置、屏幕、面板变了都自己跟上，外面只管接几句话。
///
/// 该是什么样子在 Island 和 Ball，两个共同的在 Perch，窗口和动画在 Floater，外形在 Skin，停在哪在 Field，里面画什么在 IslandFace、WingsFace 和 BallFace。
/// 岛给菜单栏上别人的东西让路：几时让在 Yield，两边怎么摆在 Wings，碰菜单栏的在 Rail。
public final class Floats: NSObject {
    /// 点了岛或球：面板挨着它开，再点一次收
    public var onOpen: (Anchor) -> Void = { _ in }
    /// 点了提醒：面板打开，看着这一样
    public var onShow: (Topic, Anchor) -> Void = { _, _ in }
    /// 刚拖起来，或者要弹菜单了。面板要是从它开的，就收了
    public var onLift: (Anchor.Kind) -> Void = { _ in }
    /// 点右键，或者按着 ⌃ 点，出来的菜单，点了才来要。空的就什么都不弹
    public var menu: () -> NSMenu? = { nil }

    /// 自己的菜单栏图标，没开就给空的。岛照它看菜单栏是深是浅，收别人的图标时不把它也收走
    public var icon: () -> NSStatusBarButton? { get { island.rail?.icon ?? { nil } } set { island.rail?.icon = newValue } }
    /// 给自己的图标换个先后，数越大越靠左。它排在要收的那几个里时，岛靠这个把它挪出来；没给，就不收图标，改成鼠标过去就让开
    public var moveIcon: ((Double) -> Void)? { get { island.rail?.shift } set { island.rail?.shift = newValue } }

    /// 面板占着哪一块，没开是空的。开了、换了大小、收了都告诉这里
    public var panelFrame: CGRect? { didSet { if panelFrame != oldValue { settle() } } }
    /// 贴在左右两侧的占着哪几块，给面板让位用。系统的屏幕坐标
    public var frames: [CGRect] { isRunning ? [island, ball].compactMap(\.claim) : [] }

    /// 现在看得见的那个在哪，岛优先；没开的、全屏时藏起来的不算，都没有就是空的。和点它时 onOpen 给的一样：
    /// 菜单栏图标关掉以后，快捷键和系统通知打开的面板靠着它
    public var anchor: Anchor? { ([island, ball] as [Perch]).first { $0.floater.isShown }?.anchor }

    let feed: Feed, store: SettingsStore
    private(set) var island: Island!, ball: Ball!
    private(set) var displays: [Display] = []
    /// 哪几块屏正在全屏，或者被某个软件自己铺满了，在那儿先收起来
    private(set) var covered: Set<String> = []
    /// 正在全屏的那几块。换桌面时才会变，记着，不每秒问
    private var full: Set<String> = []
    /// 系统现在收没收菜单栏和程序坞。问一次要两百万条指令，每秒问一次就占了后台的一成；变了系统会来说，所以记着
    private var bars: NSApplication.PresentationOptions = []
    /// 岛和球上写的几处时间。名字要问系统，记着，设置或者电脑的时区变了才重算
    private(set) var clocks: Clocks
    private var zone = HomeZone.system
    /// 采集暂停着，数停在什么时候
    private(set) var halt: Halt?
    private let list: () -> [Display], ask: @MainActor ([Display]) -> Set<String>
    /// 暂停时没有每秒那一下，隔两秒自己看一眼
    private let round = Later()
    private var isRunning = false, undo: [() -> Void] = [], options: NSKeyValueObservation?

    public convenience init(feed: Feed, store: SettingsStore) { self.init(feed: feed, store: store, windowed: true, displays: Display.all) }
    /// 测试时换上假的屏幕、假的全屏，也不开窗口
    init(feed: Feed, store: SettingsStore, windowed: Bool, displays: @escaping () -> [Display], full: @escaping @MainActor ([Display]) -> Set<String> = Shelf.full) {
        self.feed = feed; self.store = store; list = displays; ask = full; clocks = Clocks(store.value); super.init()
        island = Island(self, windowed: windowed); ball = Ball(self, windowed: windowed)
        store.watch { [weak self] in self?.changed($0, $1) }
        // 数从这儿来。Feed 挂上了摘不下来，所以只挂这一次，停着时来了不管
        func on(_ e: Feed.Event, _ run: @escaping (Floats) -> Void) { feed.on(e, self) { [weak self] in if let self, isRunning { run(self) } } }
        on(.tick) { $0.tick() }; on(.procs) { $0.refresh() }; on(.clock) { $0.turn() }; on(.fresh) { $0.settle() }
    }

    /// 主循环转起来以后再叫，放在 applicationDidFinishLaunching 里就行：run() 之前开的窗口，关了系统也一直不放
    public func start() {
        guard !isRunning else { return }; isRunning = true; clocks = Clocks(store.value); zone = HomeZone.system; halt = Halt(store.value, feed); displays = list(); watch(); check(desktops: true); settle(); patrol()
    }
    public func stop() {
        guard isRunning else { return }; isRunning = false; undo.forEach { $0() }; undo = []; options = nil; round.cancel()
        for p in [island, ball] as [Perch] { p.gone(); p.floater.close(); feed.need([], for: p) }
    }

    /// 弹一条提醒。岛露着就在岛上，不然用球。都不在画面里，或者面板正开在那儿、弹出来会盖住它，就返回 false，由外面发系统通知
    @discardableResult public func alert(_ a: Alert) -> Bool { isRunning && ([island, ball] as [Perch]).contains { $0.floater.isVisible && $0.show(a) } }

    // MARK: 菜单

    /// 菜单开着，岛和球都原样停着，计时也停住，关了接着数
    private(set) var isMenuOpen = false { didSet { for p in [island, ball] as [Perch] { for t in p.timers { t.isHalted = isMenuOpen } } } }
    /// 弹出来，关了才回来。at 是第一行的左上角，菜单自己上面还有 5 点的边。测试时换掉：真弹出来会停在那儿等人点
    var popUp: (NSMenu, CGPoint) -> Void = { $0.popUp(positioning: nil, at: $1, in: nil) }
    /// 在 k 上要菜单，挨着 p 摆。面板先收，关了菜单再看鼠标在哪
    func pop(_ k: Anchor.Kind, by p: CGPoint, on d: Display) {
        guard !isMenuOpen, let m = menu() else { return }; onLift(k)
        let r = d.global(d.field.beside(d.local(p), m.size)); isMenuOpen = true; popUp(m, CGPoint(x: r.minX, y: r.maxY - 5)); isMenuOpen = false
        for p in [island, ball] as [Perch] { p.glance() }
    }

    // MARK: 里面用

    func display(_ wish: [String]) -> Display? { Home.pick(wish, displays.map(\.id)).flatMap { id in displays.first { $0.id == id } } }
    /// 都照现在的样子摆好。球要让开岛，所以岛摆完会叫球
    func settle(jump: Bool = false) { if isRunning { island.settle(jump: jump) } }
    /// 收起以后，展开时用的今天的曲线、软件图标都放掉。free 掉的内存系统不会马上收回去，催一下
    func tidy() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, panelFrame == nil, island.mode == .compact else { return }; AppIcon.forget(); feed.forgetDay(); malloc_zone_pressure_relief(nil, 0)
        }
    }

    /// 换语言、换单位由外面先办好（Tongue.use、Units.use），这里只管照着重写
    private func changed(_ old: Settings, _ new: Settings) {
        if old.islandRest != new.islandRest || old.ballRest != new.ballRest || old.homeCity != new.homeCity || old.cities != new.cities || old.hours != new.hours || old.language != new.language { clocks = Clocks(new) }
        guard isRunning else { return }; halt = Halt(new, feed); patrol()
        if old.hideInFullScreen != new.hideInFullScreen { check() }
        // 换收着的样式要当场看得见，正展开着就先收
        if old.islandStyle != new.islandStyle, island.isOut { island.shrink() }
        if old.islandWidth != new.islandWidth || old.islandItems != new.islandItems { island.peek() } else if old.islandForm != new.islandForm { island.peek(sliding: true) }
        if old.ballForm != new.ballForm { ball.reshape() }; if old.iconOn != new.iconOn { island.rail?.check() }
        settle(); if old.fahrenheit != new.fahrenheit || old.bits != new.bits { refresh() }
    }

    private func watch() {
        func on(_ c: NotificationCenter, _ n: Notification.Name, _ run: @escaping @MainActor (Floats) -> Void) {
            let t = c.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if let self { run(self) } } }; undo.append { c.removeObserver(t) }
        }
        let work = NSWorkspace.shared.notificationCenter
        // 插拔、换分辨率、程序坞搬家、睡醒、换用户回来：重新看一遍有哪几块屏
        for (c, n) in [(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification), (work, NSWorkspace.didWakeNotification), (work, NSWorkspace.screensDidWakeNotification), (work, NSWorkspace.sessionDidBecomeActiveNotification)] { on(c, n) { $0.rescan() } }
        on(work, NSWorkspace.activeSpaceDidChangeNotification) { $0.check(desktops: true); $0.refresh() }
        on(work, NSWorkspace.didActivateApplicationNotification) { $0.check(desktops: true) }
        // 开关软件时程序坞会变长变短，停在它旁边的要跟着看还够不够地方。等它的动画走完
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] { on(work, n) { f in if f.isByDock { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak f] in f?.rescan() } } } }
        options = NSApp.observe(\.currentSystemPresentationOptions) { [weak self] _, _ in MainActor.assumeIsolated { self?.check(desktops: true) } }
    }
    private var isByDock: Bool { ([island, ball] as [Perch]).contains { p in p.floater.isShown && p.display.map { $0.field.dock?.edge == p.seat(on: $0).edge } ?? false } }
    private func rescan() { displays = list(); check(desktops: true); settle() }
    private func check(desktops: Bool = false) {
        if desktops { full = ask(displays); bars = NSApp.currentSystemPresentationOptions }
        let new = store.value.hideInFullScreen ? full.union(displays.filter { $0.isCovered(bars) }.map(\.id)) : []; if new != covered { covered = new; settle() }
    }

    private func tick() { look(); refresh() }
    /// 有两样光等消息不够：鼠标不是自己走开的（切了用户、被别的软件挪走），收不到它出去的消息，拿着时松手的消息也会丢；
    /// 软件自己铺满屏幕时，菜单栏先收起来，窗口过一会儿才铺满，听到消息就看会看早了
    private func look() { for p in [island, ball] as [Perch] where p.isOut || p.isHeld { p.glance() }; check() }
    private func patrol() { if halt == nil { round.cancel() } else { round.after(2) { [weak self] in self?.look(); self?.patrol() } } }
    /// 数没有换，只有钟在走：暂停时每分钟一次，开了“显示秒”每个整秒一次。过了半夜，停在几点要换成哪一天；电脑换了时区也从这儿来，几处时间重算
    private func turn() {
        let new = Halt(store.value, feed); if new != halt || zone != HomeZone.system { halt = new; zone = HomeZone.system; clocks = Clocks(store.value); settle() }
        for p in [island, ball] as [Perch] where p.floater.isVisible { p.floater.body?.turn(feed) }
    }
    /// 别的桌面上、锁屏时看不见，不画
    private func refresh() { for p in [island, ball] as [Perch] where p.floater.isVisible { p.floater.body?.refresh(feed) } }
}
