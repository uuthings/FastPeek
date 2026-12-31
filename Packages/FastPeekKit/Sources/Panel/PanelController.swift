import AppKit
import Core
import Kit

/// 面板：开、合、换页、摆位置。菜单栏图标和它下面弹的提醒归它管，岛和球点了也叫它。
///
/// 开着时才有窗口、页和图层，收起来全部放掉。提醒也是。
public final class PanelController: NSObject {
    /// 面板里的一页：主页、某一类的细项、时钟
    public enum Page: Equatable { case main, detail(Topic), clock }
    public let icon: StatusIcon
    /// 七张细项和时钟，由别的库给
    public var makeDetail: (Topic, Feed, Ink, PanelActions) -> PanelPage = { PanelPage(feed: $1, ink: $2, act: $3) }
    public var makeClock: (Feed, Ink, PanelActions, Settings) -> PanelPage = { feed, ink, act, _ in PanelPage(feed: feed, ink: ink, act: act) }
    /// 打开大窗口的某一页
    public var onOpenWindow: (WindowPage, Metric?) -> Void = { _, _ in }
    /// 点了“更新”
    public var onUpdate: () -> Void = {}
    /// 点了“稍后”，或者关掉了“已更新至”那一条
    public var onLater: () -> Void = {}
    /// 刚换上的是哪一版。看过更新内容就没了
    public var updated: String? { didSet { if updated != oldValue { renew() } } }
    /// 点了“查看更新内容”
    public var onLog: () -> Void = {}
    /// 强制退出一个进程，已经问过了
    public var onKill: (Proc) -> Void = { _ in }
    /// 真的让一个软件退出。名单里那一行已经先拿掉了
    public var onQuit: (Proc) -> Void = { _ in }
    /// 岛和球现在占着哪几块，面板让开贴在左右两侧的。屏幕坐标，y 朝上
    public var avoid: () -> [CGRect] = { [] }
    /// 面板占着哪一块，换页、挪地方都会再叫；收起了是 nil
    public var onFrame: (CGRect?) -> Void = { _ in }
    public var isOpen: Bool { pane != nil }

    private let feed: Feed, store: SettingsStore
    private var pane: Pane?, from: Anchor?
    /// 现在摆在哪。开着时换页、变高，左右不动
    private var seat: CGRect?
    /// 打开时那块屏在哪、多大。记成数：改了分辨率，系统可能就在 from.screen 这个对象上改，回头再问它就比不出来了
    private var room = CGRect.zero
    private(set) var page: PanelPage?
    /// 看着哪一页；主页选着哪一项，从细项回来时还选着它
    private(set) var at = Page.main, topic = Topic.temperature
    private var esc: EscKey?, presses: Presses?, undo: [() -> Void] = []
    /// 开着时哪个软件在最前面，在面板里点了退出的有哪几个。都是进程号
    private var front: pid_t?, quit: Set<pid_t> = []

    public init(feed: Feed, store: SettingsStore) {
        self.feed = feed; self.store = store; icon = StatusIcon(feed: feed, store: store); super.init()
        icon.onClick = { [weak self] in self?.toggle(from: $0) }; icon.onMenu = { [weak self] in self?.closeAll() }
        store.watch(self) { [weak self] in self?.changed($0, $1) }
    }

    // MARK: 开合

    /// 在同一处再点一下就收起；从别处点，就挪到那边去，看着哪一页还是哪一页
    public func toggle(from a: Anchor) { if isHere(a) { close() } else { open(pane == nil ? .main : at, from: a) } }
    /// 按快捷键：直接看这一页，已经在看就收起。面板从别处开着的，就在那儿换过去
    public func toggle(_ p: Page, from a: Anchor) { if pane != nil, p == at { close() } else { open(p, from: from ?? a) } }
    /// 直接打开这一页。细项和时钟从哪儿进来都能回主页
    public func open(_ p: Page, from a: Anchor) {
        if pane == nil { topic = MainPage.worst(feed.now, off: store.value.off) }
        look(p); if isHere(a) { fill(.forward) } else { open(a) }
    }
    /// 打开主页选中这一项。hint：占得最多的那个直接露出“退出”，从过热提醒过来时用
    public func show(_ t: Topic, from a: Anchor, hint: Bool = false) { at = .main; topic = t; open(a, hint: hint) }
    /// 岛或球被拿起来了：从它那儿开的收起，从别处开的不管
    public func close(from k: Anchor.Kind) { if from?.kind == k { close() } }
    private func isHere(_ a: Anchor) -> Bool { pane != nil && from?.kind == a.kind && from?.screen.frame == a.screen.frame }

    public func close() {
        guard let old = pane else { return }
        pane = nil; page = nil; from = nil; seat = nil; esc = nil; presses = nil; undo.forEach { $0() }; undo = []; quit = []
        icon.isOpen = false; feed.need([], for: self); onFrame(nil); old.leave(); tidy()
    }
    /// 正弹着的提醒也收：要弹菜单了，或者上面写的字要换了
    public func closeAll() { close(); lift() }
    /// 等淡出画完再清。free 掉的内存系统不会马上收回去，催一下
    private func tidy() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, pane == nil, card == nil else { return }
            AppIcon.forget(); feed.forgetDay(); malloc_zone_pressure_relief(nil, 0)
        }
    }

    private func open(_ a: Anchor, hint: Bool = false, animated: Bool = true) {
        let old = pane, new = Pane(ink: .panel(dark: isDark)); pane = new; from = a; room = a.screen.frame; if animated { seat = nil }
        new.onLook = { [weak self] in self?.relook() }
        fill(nil, hint: hint)
        if animated { lift(); new.appear() } else { new.orderFrontRegardless() }
        old?.leave(animated: animated)
        // 一秒一次；进程两秒一次，单独来
        for e in [Feed.Event.tick, .procs] { feed.on(e, new) { [weak self] in guard let self else { return }; page?.refresh(feed); note() } }
        // 只有钟在走：数都没换，动主页上那一行就够
        feed.on(.clock, new) { [weak self] in guard let self else { return }; (page as? MainPage)?.clock?.refresh(feed); note() }
        feed.on(.fresh, new) { [weak self] in self?.renew() }
        if old == nil { watch() }
        icon.isOpen = a.kind == .icon
    }
    /// 深浅听设置，设置里写着跟着系统的才听系统
    private var isDark: Bool { store.value.isDark(\.panelTheme, system: NSApp.effectiveAppearance.isDark) }
    /// 系统或者设置换了深浅：整块重建，不带动画
    private func relook() {
        if let pane, let from, pane.ink.isDark != isDark { open(from, animated: false) }
        if let card, card.ink.isDark != isDark { card.turn(.panel(dark: isDark)) }
    }
    /// 开着时改了设置，当场换。拖岛、拖球、拖滑杆时一秒改几十次的那几样，和面板没关系；时钟那页暂停着也照走，不用重画
    private func changed(_ old: Settings, _ new: Settings) {
        if !new.iconOn { lift() }; if card != nil { relook() }
        guard let pane else { return }; if pane.ink.isDark != isDark { return relook() }
        func seen(_ s: Settings) -> Settings { var s = s; s.islandSeats = [:]; s.ballSeats = [:]; s.islandForm = .init(); s.ballForm = .init(); if at == .clock { s.paused = false }; return s }
        if seen(old) != seen(new) { fill(nil, 0.22) } else { note() }
    }

    // MARK: 图标下面的提醒

    private(set) var card: AlertCard?
    /// 弹一条提醒，几秒后自己收；正弹着一条的，换成新的重新数。图标看不见就返回 false，由外面发系统通知
    public func alert(_ a: Alert) -> Bool {
        guard let at = icon.seen else { return false }
        let new = AlertCard(a, feed, ink: .panel(dark: isDark)), old = card, screen = at.screen; card = new
        // 面板开着就在原处换过去，没开就从图标那儿开
        new.onOpen = { [weak self] in guard let self else { return }; show(a.topic, from: from ?? icon.anchor ?? at, hint: true) }
        new.onDone = { [weak self] in self?.lift() }; new.onLook = { [weak self] in self?.relook() }
        new.place(Placing.card(new.face.frame.size, under: at.rect, beside: from?.screen.frame == screen.frame ? seat : nil, on: screen.frame, bar: screen.menuBar), on: screen.frame)
        new.appear(); old?.leave(); return true
    }
    /// 收走
    private func lift() { guard let old = card else { return }; card = nil; old.leave(); tidy() }

    // MARK: 换页

    private func look(_ p: Page) { at = p; if case let .detail(t) = p { topic = t } }
    private func go(_ p: Page) { look(p); fill(.forward) }
    private func back() { at = .main; fill(.back) }
    /// 按 Esc：正问着先收弹窗，细项里先回主页，再按才收起
    func escape() { if page?.dismiss() == true { return }; if at == .main { close() } else { back() } }

    private lazy var act: PanelActions = {
        var a = PanelActions()
        a.back = { [weak self] in self?.back() }; a.detail = { [weak self] in self?.go(.detail($0)) }
        a.quit = { [weak self] in self?.leaving($0); self?.onQuit($0) }; a.kill = { [weak self] in self?.leaving($0); self?.onKill($0) }
        a.open = { [weak self] in self?.onOpenWindow($0, $1); self?.close() }; a.update = { [weak self] in self?.onUpdate(); self?.close() }; a.later = { [weak self] in self?.onLater() }; return a
    }()
    private func leaving(_ p: Proc) { feed.quitting(p.id); quit.formUnion([p.id] + p.children.map(\.id)) }
    /// 换上现在该看的那一页。暂停着，数和图都停在那一刻，整页灰一档
    private func fill(_ turn: Pane.Turn?, hint: Bool = false, _ seconds: Double = 0) {
        guard let pane else { return }
        let ink = store.value.paused ? pane.ink.paused : pane.ink, new: PanelPage
        switch at {
        case .main:
            let m = MainPage(feed: feed, ink: ink, lit: pane.ink, act: act, topic: topic, hint: hint, settings: store.value); new = m
            m.onPick = { [weak self] in self?.topic = $0 }; m.onClock = { [weak self] in self?.go(.clock) }
        case let .detail(t): new = makeDetail(t, feed, ink, act)
        case .clock: new = makeClock(feed, pane.ink, act, store.value)
        }
        new.onResize = { [weak self] in self?.place(0.22) }; page = new; pane.say(banner(at), strip, along: turn)
        // 先告诉它有多高，它好一次排对
        if at != .main { new.room = frame(pane, new).height - pane.top }
        feed.need(new.needs, for: self); new.refresh(feed); pane.put(new, turn); place(turn == nil ? seconds : 0.22)
    }

    // MARK: 最上面那一条

    /// 暂停着，哪一页都说一声；有新版、刚换上新版只写在主页上。几样都有时先说暂停，接着读了再提新版
    private func banner(_ p: Page) -> Banner? { store.value.paused ? .paused(Self.halted(feed, p)) : p == .main ? feed.fresh.map { .fresh($0.version) } ?? updated.map { .updated($0) } : nil }
    private func strip(_ b: Banner) -> Notice {
        b.strip(pane!.ink, later: act.later) { [weak self] in
            guard let self else { return }
            switch b { case .paused: store.edit { $0.paused = false }; case .fresh: act.update(); case .updated: onLog(); close() }
        }
    }
    /// 有新版了、刚换上了、不再提了：主页多一条、少一条，正看着细项的也跟着高、跟着矮
    private func renew() { if at == .main { note() } else { place(0.22) } }
    private func note() { if let pane, case let b = banner(at), b != pane.banner { pane.say(b, strip); place(0.22) } }
    /// 数停在什么时候。时钟那页照走，没有停住的数
    static func halted(_ feed: Feed, _ at: Page) -> String {
        let s = feed.now; if at == .clock { return "" }
        if s.network.down == nil, s.network.up == nil, Topic.allCases.allSatisfy({ s.fraction($0) == nil }) { return L("暂无读数") }
        let time = Format.clock(s.time); return L("数停在 %@", Calendar.current.isDate(s.time, inSameDayAs: feed.clock) ? time : Format.date(s.time) + " " + time)
    }

    // MARK: 摆在哪

    /// 主页这会儿该多高，连最上面那一条。一类都没开时主页很矮，按平时的算
    private var tall: CGFloat {
        let v = store.value, main = MainPage.Plan(feed.now, off: v.off)
        return (main.all.isEmpty ? PanelPage.usual : main.height(v)) + (banner(.main).map { Pane.room(strip($0)) } ?? 0)
    }
    /// 细项和时钟跟主页一样高：点进点出，外框四条边都不动
    private func frame(_ pane: Pane, _ page: PanelPage) -> CGRect {
        guard let from else { return .zero }
        let s = from.screen, h = at == .main ? page.frame.height + pane.top : tall
        return Placing.frame(height: h, at: from.rect, from.edge, keeping: seat?.minX, on: s.frame, bar: s.menuBar, avoid: avoid())
    }
    private func place(_ seconds: Double) {
        guard let pane, let page, let from else { return }
        let r = frame(pane, page); seat = r; if at != .main { page.room = r.height - pane.top }
        pane.place(r, on: from.screen.frame, seconds); onFrame(r)
    }

    // MARK: 什么时候自己收起来

    /// 按了一下鼠标，on 是按着自己的哪扇窗口。面板的窗口比面板大一圈，按在影子上是按在后面
    func clicked(_ p: CGPoint, on: NSWindow?) { if !Self.keeps(p, panel: seat ?? .zero, icon: icon.anchor?.rect, isOurs: on != nil && on !== pane) { close() } }
    /// 按在面板里、自己别的窗口上（下拉、岛、球）、图标上的不收：岛、球和图标自己会来说是收还是挪，先收了，它们接着又会打开。
    /// 图标画在菜单栏上，窗口是系统的，只能照位置认。顶到屏幕最上面时，y 正好等于它的上边，CGRect.contains 不算在里面，要用算上边的那个
    static func keeps(_ p: CGPoint, panel: CGRect, icon: CGRect?, isOurs: Bool) -> Bool { isOurs || panel.contains(p) || icon.map { NSMouseInRect(p, $0, false) } == true }
    /// 最前面的软件换了。⌘Tab、点程序坞里的都算；最前面的那个刚在面板里点了退出，系统自己换上来一个，不算他换的；轮到我们自己也不算
    static func isAway(from old: pid_t?, to new: pid_t?, me: pid_t = getpid(), quit: Set<pid_t>) -> Bool { new != nil && new != old && new != me && old.map(quit.contains) != true }
    private func switched() {
        let new = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if Self.isAway(from: front, to: new, quit: quit) { close() } else if new != getpid() { front = new }
    }
    private func watch() {
        esc = EscKey { [weak self] in self?.escape() }; presses = Presses { [weak self] in self?.clicked($0, on: $1) }
        front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ run: @escaping @MainActor () -> Void) {
            let t = center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated(run) }; undo.append { center.removeObserver(t) }
        }
        // 屏幕睡了、换了桌面、用 ⌘Tab 换了软件，都没有按鼠标
        let system = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.screensDidSleepNotification, NSWorkspace.activeSpaceDidChangeNotification] { on(system, n) { [weak self] in self?.close() } }
        on(system, NSWorkspace.didActivateApplicationNotification) { [weak self] in self?.switched() }
        // 挨着的那块屏拔掉了、改了分辨率。别的改动（例如换了颜色描述文件）也发这个通知，不管
        on(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in
            if let self, !NSScreen.screens.contains(where: { $0.frame == room }) { close() }
        }
    }
}
