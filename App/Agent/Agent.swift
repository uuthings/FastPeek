import AppKit
import Core
import Detail
import Island
import Kit
import Panel

/// 常驻程序：采集、菜单栏图标、面板、岛和球、历史、提醒都在这里接起来。
/// 界面那几份互相不认识，谁要叫谁，都写在这个文件里。
final class Agent: NSObject, NSApplicationDelegate {
    private let feed = Feed(), store = SettingsStore(), link = AgentLink(owner: true), update = UpdateLink(owner: true)
    private let history = History(readOnly: false), net = NetLog()
    private lazy var sampler = Sampler(feed: feed, always: true)
    private lazy var panel = PanelController(feed: feed, store: store)
    private lazy var floats = Floats(feed: feed, store: store)
    /// 说过的存在自己的偏好设置里，重开以后不再说一遍
    private lazy var alerts = Alerts(feed: feed, store: store, defaults: .standard)
    private lazy var updater = Updater(store: store, link: update)
    private lazy var jobs = Jobs(link: link, store: store, feed: feed, sampler: sampler)
    private var asleep = false, locked = false, away = false

    func applicationDidFinishLaunching(_ n: Notification) {
        replaceOld(); Tongue.use(store.value.language, in: .code); HomeZone.use(store.value); follow(store.value); store.watch { [weak self] in self?.follow($1, from: $0) }; HomeZone.onMove { [weak self] in self?.move() }
        keep(); wire(); watchScreens()
        sampler.start(); floats.start(); updater.start()
        if !store.value.greeted { WindowLink.hello() }
    }
    func applicationWillTerminate(_ n: Notification) {
        history.flush(); net.save()
        // 大窗口是我们打开的，我们退了它没有数可看
        NSRunningApplication.runningApplications(withBundleIdentifier: Place.id + ".window").forEach { $0.terminate() }
    }
    /// 又点了一次软件本身：图标可能被刘海或别的图标挤没了，打开大窗口，总有地方能进去
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { WindowLink.open(.display); return false }

    /// 同一个软件开了两份（例如刚下载的新版和装着的旧版），留新开的这份
    private func replaceOld() {
        for a in NSRunningApplication.runningApplications(withBundleIdentifier: Place.id) where a != .current { a.terminate() }
    }
    private func follow(_ s: Settings, from was: Settings? = nil) {
        let isMoved = HomeZone.use(s); Units.use(s); Graphs.use(s); sampler.settings = s; tellFresh(); last(s, was)
        // 换了语言、换了主时区：面板收起来，下次打开就是新的。岛和球收到设置变了会自己重写，它们比这里晚听到，用的已经是新的
        if Tongue.use(s.language, in: .code) || isMoved { DispatchQueue.main.async { [self] in panel.closeAll() } }
    }
    /// 电脑换了时区。定住了主时区的，钟点不变，可“本机”换了一座，面板一样要收。钟拨一下，岛、球、图标上写着的几点当场重写
    private func move() { HomeZone.use(store.value); panel.closeAll(); feed.turn(to: Date()) }

    // MARK: 记下来

    /// 每一样留多久。改短了，过期的当场清掉
    private func last(_ s: Settings, _ was: Settings?) {
        history.days = s.days; net.days = store.knowsKeep ? s.days(.network) : nil; guard let was else { return }
        let short = s.shortened(from: was), past = short.intersection(Keep.inHistory)
        if !past.isEmpty { history.trim(past) }; if short.contains(.network) { net.trim(); net.save() }; if short.contains(.stress) { StressLog().trim(s.days(.stress)) }
    }
    /// 历史、断网。黑屏时也记
    private func keep() {
        feed.on(.tick, self, inDark: true) { [weak self] in guard let self else { return }; history.add(feed.now); net.take(feed.now) }
        feed.on(.procs, self, inDark: true) { [weak self] in guard let self else { return }; history.add(feed.procs) }
        feed.loadDay = { [history] in history.today() }; history.onAsk = { [net] in net.save() }
        history.onClear = { [feed, net] in feed.forgetDay(); if $0.contains(.network) { net.clear() } }
        history.onTidy = { [store] in if store.knowsKeep { StressLog().trim(store.value.days(.stress), now: $0, most: 1) } }
    }

    // MARK: 谁叫谁

    private func wire() {
        panel.icon.menu = { [weak self] in self?.menu ?? NSMenu() }
        // 图标太宽，被刘海整个挡住了：设置里要说一声
        panel.icon.onCut = { [link] cut in link.set { $0.iconCut = cut } }
        panel.onOpenWindow = { WindowLink.open($0, $1) }; panel.onUpdate = { WindowLink.update() }; panel.onLater = { [update] in update.ask(.later) }; panel.onLog = { [update] in update.ask(.later); WindowLink.log() }
        let told = { [weak self] in guard let self else { return }; tellFresh(); panel.updated = update.state.news?.version }; update.onChange = told; told()
        panel.onQuit = { ProcControl.quit($0) }; panel.onKill = { ProcControl.forceQuit($0) }
        panel.makeDetail = { [weak self] in detailPage($0, feed: $1, ink: $2, act: $3, help: self?.help() ?? DetailHelp()) }
        panel.makeClock = { clockPage(feed: $0, ink: $1, act: $2, settings: $3) }
        // 面板让开贴在两边的岛和球，岛和球也知道面板占着哪儿
        panel.avoid = { [weak self] in self?.floats.frames ?? [] }; panel.onFrame = { [weak self] in self?.floats.panelFrame = $0 }
        floats.onOpen = { [weak self] in self?.panel.toggle(from: $0) }; floats.onShow = { [weak self] in self?.panel.show($0, from: $1, hint: true) }
        // 拖着岛或球走时，从它那儿开的面板先收起来
        floats.onLift = { [weak self] in self?.panel.close(from: $0) }
        // 岛盖住了右边的图标时，要认得哪个是自己的，还要能把它挪到岛盖不到的地方
        floats.icon = { [weak self] in self?.panel.icon.button }; floats.moveIcon = { [weak self] in self?.panel.icon.move(to: $0) }
        // 和图标上点右键一样，面板先收
        floats.menu = { [weak self] in self?.panel.closeAll(); return self?.menu }

        alerts.onAlert = { [weak self] in self?.tell($0) }
        jobs.onTry = { [weak self] in self?.tell(Alert(.heat, since: Date(timeIntervalSinceNow: -360))) }
        jobs.onNotice = { [weak self] in self?.show($0) }
        jobs.onKey = { [weak self] in self?.press($0) }
    }
    /// 查到了新版，图标、岛、球里的一处和面板最上面提一句。选了“不更新”的不提
    private func tellFresh() { feed.fresh = store.value.update == .auto ? update.state.fresh : nil }
    /// 图标上点右键出来的。图标关掉以后，岛和球上点右键也是它，不然没地方退出
    private var menu: NSMenu { AgentMenu.make(update.state, store.value.theme) { [jobs] in jobs.login(!Jobs.isLogin) } }
    /// 细项里要外面帮忙的几件事
    private func help() -> DetailHelp {
        let s = store.value; var h = DetailHelp(); h.rows = s.detailRows; h.fanPercent = s.fanPercent; h.off = s.off; h.cores = s.perCoreCPU ? max(1, feed.machine.cores) : 1
        h.findAddress = { [weak self] in await self?.sampler.findAddress() }
        h.ask = { [weak self] in self?.jobs.ask($0 == .location ? .location : .localNetwork) }
        h.traffic = { [weak self] in self.flatMap { $0.history.traffic($0.store.value.trafficSince) }.map { .init(since: $0.since, down: $0.down, up: $0.up) } }
        h.outages = { [weak self] in self?.net.outages.map { .init(start: $0.start, end: $0.end) } ?? [] }
        h.highs = { [weak self] m in self.map { $0.history.best(m, since: $0.feed.day.start) } ?? [:] }
        return h
    }
    /// 从哪儿弹只在这一处定：岛、球、图标下面的小卡，哪个看得见就用哪个，都看不见才发系统通知。标题里写了是谁的，下面一行就不再写一遍
    private func tell(_ a: Alert) { if !floats.alert(a), !panel.alert(a) { jobs.notify(a.title, a.who.isEmpty ? a.most(feed) : a.note(feed.now), a.topic) } }
    private func show(_ t: Topic) { if let at = spot { panel.show(t, from: at, hint: true) } }
    /// 快捷键、系统通知叫出来的面板靠着谁：图标；图标关了靠岛或球；全屏时都藏着，就靠主屏的右上角
    private var spot: Anchor? {
        panel.icon.anchor ?? floats.anchor ?? NSScreen.screens.first.map { Anchor(.icon, CGRect(x: $0.frame.maxX - 48, y: $0.frame.maxY - 24, width: 24, height: 24), .top, $0) }
    }
    /// 每一类、时钟都直接进那一页，再按一次收起来
    private func press(_ a: HotKey.Action) {
        switch a {
        case .procs: return WindowLink.open(.procs)
        case .history: return WindowLink.open(.history)
        default: break
        }
        // 从岛或球那儿开着的，再按一次也是收起，不挪到图标下面去
        if a == .panel, panel.isOpen { return panel.close() }
        guard let at = spot else { return }
        if a == .panel { panel.toggle(from: at) } else { panel.toggle(Topic(rawValue: a.rawValue).map { .detail($0) } ?? .clock, from: at) }
    }

    // MARK: 黑屏、锁屏、睡眠

    private func watchScreens() {
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ run: @escaping @MainActor (Agent) -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if let self { run(self) } } }
        }
        let work = NSWorkspace.shared.notificationCenter, all = DistributedNotificationCenter.default()
        // 黑屏、锁屏、切到别的用户时，画面不用更新，数照样记
        on(work, NSWorkspace.screensDidSleepNotification) { $0.asleep = true; $0.checkDark() }; on(work, NSWorkspace.screensDidWakeNotification) { $0.asleep = false; $0.checkDark() }
        on(all, .init("com.apple.screenIsLocked")) { $0.locked = true; $0.checkDark() }; on(all, .init("com.apple.screenIsUnlocked")) { $0.locked = false; $0.checkDark() }
        on(work, NSWorkspace.sessionDidResignActiveNotification) { $0.away = true; $0.checkDark() }; on(work, NSWorkspace.sessionDidBecomeActiveNotification) { $0.away = false; $0.checkDark() }
        // 睡下以后系统会自己醒一小会儿，那几下不读也不记，不然“今天从几点开始”就乱了
        on(work, NSWorkspace.willSleepNotification) { $0.sampler.stop(); $0.history.flush(); $0.net.save() }; on(work, NSWorkspace.didWakeNotification) { $0.sampler.start() }
    }
    private func checkDark() { feed.dark = asleep || locked || away }
}
