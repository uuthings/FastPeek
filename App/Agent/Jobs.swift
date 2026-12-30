import AppKit
import Core
import CoreLocation
import Kit
import ServiceManagement
import UserNotifications

/// 只有常驻程序做得了的几件事：登录时打开、向系统要权限、发系统通知、登记快捷键。
/// 权限给了哪个程序就归哪个程序，读数的是常驻程序，所以大窗口里点了“去允许”也由它来要。
final class Jobs: NSObject, CLLocationManagerDelegate, UNUserNotificationCenterDelegate {
    /// 试一次提醒
    var onTry: () -> Void = {}
    /// 点了一条系统通知，要去看哪一样
    var onNotice: (Topic) -> Void = { _ in }
    /// 按了快捷键
    var onKey: (HotKey.Action) -> Void { get { { [keys] in keys.onPress?($0) } } set { keys.onPress = newValue } }

    private let link: AgentLink, store: SettingsStore, feed: Feed, sampler: Sampler
    private let keys = HotKeys()
    private var place: CLLocationManager?

    init(link: AgentLink, store: SettingsStore, feed: Feed, sampler: Sampler) {
        self.link = link; self.store = store; self.feed = feed; self.sampler = sampler; super.init()
        link.onAsk = { [weak self] in self?.hear($0) }; link.onHello = { [weak self] in self?.look() }
        store.watch { [weak self] old, new in if old.keys != new.keys { self?.useKeys() } }
        sampler.pingsRouter = asksRouter; useKeys()
        // 上次运行时发的通知，这次点了也要认得
        UNUserNotificationCenter.current().delegate = self
        // 正录着快捷键时大窗口没了，把松开的登记回来
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { if id == Place.id + ".window" { self?.useKeys() } }
        }
    }

    private func hear(_ a: AgentState.Ask) {
        switch a {
        case .login: login(true)
        case .noLogin: login(false)
        case .location: askLocation()
        case .localNetwork: askRouter()
        case .notices: allowNotices()
        case .tryAlert: onTry()
        case .freeKeys: keys.use([:])
        case .useKeys: useKeys()
        }
    }
    /// 大窗口打开、回到最前面、要自检时看一眼现在怎样
    private func look() {
        link.set {
            $0.login = Self.isLogin; $0.loginBlocked = SMAppService.mainApp.status == .requiresApproval
            if feed.now.network.routerPing != nil { $0.localNetwork = .allowed }
        }
        // 问网卡叫什么要等系统答，不在主线程上等
        Task { let has = await SelfCheck.readsWiFiName(store.value); link.set { $0.hasWiFiName = has } }
        lookLocation(); lookNotices()
    }

    // MARK: 登录时打开

    static var isLogin: Bool { SMAppService.mainApp.status == .enabled }
    /// 用户在系统设置里关过的，系统不让我们直接打开，带他去那一页
    func login(_ on: Bool) {
        let me = SMAppService.mainApp
        do { if on { try me.register() } else { try me.unregister() } } catch { if on { SMAppService.openSystemSettingsLoginItems() } }
        if on, me.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        link.set { $0.login = me.status == .enabled; $0.loginBlocked = me.status == .requiresApproval }
    }

    // MARK: 权限。没问过的弹系统的窗；拒绝过的系统不再弹，只能带他去系统设置

    func ask(_ p: AgentState.Ask) { hear(p) }

    private func manager() -> CLLocationManager { let m = place ?? CLLocationManager(); if place == nil { m.delegate = self; place = m }; return m }
    private func lookLocation() {
        let s = manager().authorizationStatus
        link.set { $0.location = s == .notDetermined ? .unasked : s == .authorizedAlways ? .allowed : .denied }
    }
    private func askLocation() {
        let m = manager()
        if m.authorizationStatus == .notDetermined { NSApp.activate(); m.requestWhenInUseAuthorization() } else if m.authorizationStatus != .authorizedAlways { open("Privacy_LocationServices") }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) { MainActor.assumeIsolated { lookLocation() } }

    /// macOS 15 起，和同一个网里的设备说话要允许“本地网络”。这一项系统不给查，第一次去连时它自己弹窗
    private var asksRouter: Bool { if #available(macOS 15, *) { link.state.localNetwork != .unasked } else { true } }
    private func askRouter() {
        if asksRouter { if feed.now.network.routerPing == nil { open("Privacy_LocalNetwork") }; return }
        link.set { $0.localNetwork = .denied }; sampler.pingsRouter = true
    }

    private func lookNotices() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let now: AgentState.Access = s.authorizationStatus == .notDetermined ? .unasked : s.authorizationStatus == .denied ? .denied : .allowed
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.link.set { $0.notices = now } } }
        }
    }
    /// 点了“去允许”：拒绝过的系统不再弹，带他去系统设置
    private func allowNotices() { if link.state.notices == .denied { open("com.apple.Notifications-Settings.extension", isPane: true) } else { askNotices() } }
    /// 问过了再要一次，系统不会再弹，直接给上次的答复。答应了才叫 then
    private func askNotices(_ then: @escaping () -> Void = {}) {
        Task { let ok = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]); lookNotices(); if ok == true { then() } }
    }
    private func open(_ page: String, isPane: Bool = false) {
        NSWorkspace.shared.open(URL(string: isPane ? "x-apple.systempreferences:\(page)" : "x-apple.systempreferences:com.apple.preference.security?\(page)")!)
    }

    // MARK: 系统通知

    /// 岛和球都不在画面里时才用它。从没问过的，这时才问，答应了就把这一条发出去；拒绝过的不出声
    func notify(_ title: String, _ text: String, _ topic: Topic) {
        askNotices {
            let c = UNMutableNotificationContent(); c.title = title; c.body = text; c.sound = .default; c.userInfo = ["topic": topic.rawValue]
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: title, content: c, trigger: nil))
        }
    }
    /// 面板开着时系统当我们在最前面，不说一声就不弹
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let topic = (r.notification.request.content.userInfo["topic"] as? String).flatMap(Topic.init)
        if let topic { await MainActor.run { onNotice(topic) } }
    }

    // MARK: 快捷键

    private func useKeys() {
        let all = store.value.keys.reduce(into: [HotKey.Action: HotKey]()) { d, k in if let a = HotKey.Action(rawValue: k.key) { d[a] = k.value } }
        keys.use(all); let lost = Set(keys.refused.map(\.rawValue)); link.set { $0.refused = lost }
    }
}
