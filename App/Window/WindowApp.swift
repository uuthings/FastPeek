import AppKit
import BigWindow
import BodyPage
import Core
import Kit
import ProcsPage
import WindowPages

/// 大窗口程序：点开才跑，关窗就退出。数自己读，只读正在看的那几样；写历史、要权限这些事转告常驻程序。
final class WindowApp: NSObject, NSApplicationDelegate {
    private let feed = Feed(), store = SettingsStore(), agent = AgentLink(owner: false), update = UpdateLink(owner: false)
    private lazy var sampler = Sampler(feed: feed, always: false)
    private lazy var history = { let h = History(readOnly: true); h.onClear = { [feed] _ in feed.forgetDay() }; return h }()
    private lazy var window = WindowController(feed: feed, store: store, history: self.history) { [unowned self] in make($0) }
    private var hello: Hello?
    /// 从常驻程序打开时，要看哪一页比“启动完成”先到，先记着
    private var first = WindowLink.Target.page(.procs, nil), isUp = false

    func applicationDidFinishLaunching(_ n: Notification) {
        Tongue.use(store.value.language, in: .code); HomeZone.use(store.value); follow(store.value); store.watch { [weak self] in self?.follow($1) }
        // 定住了主时区的也要重搭：“本机”换了一座
        HomeZone.onMove { [weak self] in if let self { HomeZone.use(store.value); window.rebuild() } }
        // 机身页的曲线还要几个传感器，平时不带
        feed.loadDay = { [unowned self] in history.today(History.daily + BodyPane.curves.filter { !History.daily.contains($0) }) }
        // 导航里“关于”那一项的“有新版”。点过“以后再说”的也写
        update.on(self) { [feed, update] in feed.fresh = update.state.found }; feed.fresh = update.state.found
        // 断网记录是常驻程序攒的，从它存的那份里看；要权限也得它去要
        window.help.findAddress = { [sampler] in await sampler.findAddress() }; window.help.ask = { [agent] in agent.ask($0 == .location ? .location : .localNetwork) }
        window.help.hasGiven = { [agent] in ($0 == .location ? agent.state.location : agent.state.localNetwork) == .allowed }
        window.help.traffic = { [unowned self] in history.traffic(store.value.trafficSince).map { .init(since: $0.since, down: $0.down, up: $0.up) } }
        window.help.outages = { NetLog.peek(UserDefaults(suiteName: Place.id))?.outages.map { .init(start: $0.start, end: $0.end) } ?? [] }
        menu(); isUp = true; sampler.start(); go(first)
    }
    private func menu() { NSApp.mainMenu = MainMenu.make(settings: #selector(settings), target: self) }
    private func follow(_ s: Settings) {
        let isMoved = HomeZone.use(s); Units.use(s); Graphs.use(s); sampler.settings = s
        // 换了语言、换了主时区，整个窗口重搭。这时还在处理那一下点击，等它完了再动
        if Tongue.use(s.language, in: .code) || isMoved { DispatchQueue.main.async { [self] in menu(); window.rebuild() } }
    }
    func application(_ app: NSApplication, open urls: [URL]) {
        guard let to = urls.last.flatMap(WindowLink.read) else { return }
        if isUp { go(to) } else { first = to }
    }
    private func go(_ to: WindowLink.Target) {
        switch to {
        case .page(let page, let at): window.show(page, at: at)
        case .update: window.show(.me, to: .update)
        case .log: window.show(.me, to: .news)
        case .hello: let h = hello ?? Hello(store: store, agent: agent, feed: feed); hello = h; h.onDone = { [weak self] in self?.hello = nil }; return h.show()
        }
        window.window.makeKeyAndOrderFront(nil); NSApp.activate()
    }
    private func make(_ page: WindowPage) -> WindowPane? {
        let ink = window.ink
        // 自己打开了“关于”，也算看过更新内容，面板上不再提
        if page == .me, update.state.news != nil { update.ask(.later) }
        switch page {
        case .procs: let p = ProcsPane(feed: feed, ink: ink, store: store); p.onQuit = { ProcControl.quit($0) }; p.onForceQuit = { ProcControl.forceQuit($0) }; return p
        case .body: let p = BodyPane(feed: feed, ink: ink, store: store); p.onHistory = { [weak self] in self?.window.show(.history, at: $0) }; return p
        default: return settingsPage(page, feed: feed, ink: ink, store: store, agent: agent, update: update, history: { [unowned self] in history })
        }
    }
    @objc private func settings() { go(.page(.general, nil)) }
    func applicationDidBecomeActive(_ n: Notification) { agent.look() }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
}
