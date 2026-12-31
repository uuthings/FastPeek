import AppKit
import Core
import Sparkle
import SystemConfiguration

/// 更新。什么时候查由 UpdateClock 定；下载、验签、替换、重启交给 Sparkle；进度和按钮在大窗口的“关于”页，靠 UpdateLink 传话。
/// - 自动更新（默认）：每次打开查一次，一直开着就每 24 小时查一次。查到了只提一句，点了才下载，下好就换上、重开
/// - 不更新：一次网都不连，自己点“检查更新”除外
final class Updater: NSObject {
    private let store: SettingsStore, link: UpdateLink
    private var sparkle: SPUUpdater?
    /// opened：刚打开的那一次还没查
    private var timer: Timer?, online = true, opened = true
    /// 这次是用户自己点的。没成要说为什么；后台没成就不出声
    private var byHand = false
    private var item: SUAppcastItem?
    /// 这次读到的清单里的每一版，查完就放掉
    private var feed: [SUAppcastItem] = []
    /// 正在下的能停
    private var stop: (() -> Void)?
    /// 不想装了，但正在解开，停不下来，等解完马上撤掉
    private var drop = false
    private var size = 0.0, got = 0.0

    /// 没有配公钥的（自己编译的调试版）不查更新
    static let works = !(Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? "").isEmpty
    private static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"

    init(store: SettingsStore, link: UpdateLink) { self.store = store; self.link = link; super.init() }

    func start() {
        // 已经换上了，标记就不用再挂着；正是我们换的那一版，在面板和关于页说一声
        if let f = link.state.found, SUStandardVersionComparator.default.compareVersion(f.build, toVersion: Self.build) != .orderedDescending { link.set { $0.found = nil; $0.skipped = nil; $0.swapped = f.build == Self.build ? f.installed : nil } }
        // 后来又自己装了别的版本，上次那句就不对了
        if let s = link.state.swapped, s.build != Self.build { link.set { $0.swapped = nil } }
        link.onAsk = { [weak self] in self?.hear($0) }
        guard Self.works else { return }
        store.watch { [weak self] old, new in if old.update != new.update || old.greeted != new.greeted { self?.tick() } }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 30; RunLoop.main.add(t, forMode: .common); timer = t
        // 刚开起来时别的事多，错开一会儿
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.tick() }
    }

    /// 刚打开、睡醒、网络恢复、到了一天，都是这一处判断：每分钟看一眼，要是电脑睡着了，醒来马上补上这一眼
    private func tick() {
        let now = Self.isOnline(), back = now && !online; online = now
        guard store.value.greeted, store.value.update != .off, link.state.phase == .idle else { return }
        var c = link.state.clock; let go = c.shouldCheck(Date(), online: now, back: back, opened: opened)
        opened = false; link.set { $0.clock = c }
        if go { check(byHand: false) }
    }
    private func hear(_ ask: UpdateState.Ask) {
        switch ask {
        case .check: check(byHand: true)
        case .install: load()
        case .cancel: cancel()
        case .later: link.set { $0.skipped = ($0.found ?? $0.swapped)?.build }
        case .seen: link.set { $0.swapped = nil }
        }
    }

    // MARK: 查

    private func check(byHand hand: Bool) {
        // 后台正查着，用户又点了一次：用同一个，不另发，查完按他自己点的算
        if link.state.phase == .checking { byHand = byHand || hand; return }
        guard link.state.phase == .idle else { return }
        guard Self.works else { link.set { $0.trouble = .init(L("本地编译版本"), L("仅正式发布的版本可检查更新"), .check) }; return }
        byHand = hand; item = nil; feed = []; link.set { $0.phase = .checking; $0.trouble = nil }
        do { try ready().checkForUpdateInformation() } catch { checked(error) }
    }
    private func ready() throws -> SPUUpdater {
        if let sparkle { return sparkle }
        let s = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
        // 不带型号、系统版本、内存这些
        s.sendsSystemProfile = false
        try s.start(); sparkle = s; return s
    }
    private func checked(_ error: Error?) {
        let none = (error as NSError?).map { $0.domain == SUSparkleErrorDomain && $0.code == Int(SUError.noUpdateError.rawValue) } ?? false
        // 签名没对上的清单不能算查成了
        let signed = item.map { $0.signingValidationStatus != .failed } ?? true, all = feed; feed = []
        if (error == nil || none) && signed {
            let found = item.map { Self.found($0).with(all.map(Self.found), since: Self.build) { SUStandardVersionComparator.default.compareVersion($0, toVersion: $1) == .orderedDescending } }
            link.set { $0.phase = .idle; $0.clock.succeeded(Date()); $0.found = found; if found != nil { $0.swapped = nil } }
        } else {
            let e = error as NSError?, network = e.map(Self.isNetwork) ?? false, why = byHand ? Self.unchecked(e) : nil
            link.set { $0.phase = .idle; $0.clock.failed(Date(), network: network); $0.trouble = why }
        }
    }

    private static func found(_ i: SUAppcastItem) -> UpdateState.Found { .init(version: i.displayVersionString, build: i.versionString, notes: i.itemDescription ?? "", bytes: Double(i.contentLength), date: i.dateString ?? "") }

    // MARK: 下载、装

    private func load() {
        guard link.state.phase == .idle, link.state.found != nil, Self.works else { return }
        byHand = true; drop = false; size = 0; got = 0
        // 点过“更新”的，菜单栏和面板不再提：停下了、没成的，在关于页里再试
        link.set { $0.phase = .loading; $0.done = 0; $0.trouble = nil; $0.swapped = nil; $0.skipped = $0.found?.build }
        do { try ready().checkForUpdates() } catch { failed(error) }
    }
    private func cancel() {
        switch link.state.phase {
        case .loading: stop?()
        case .unpacking: drop = true
        default: break
        }
    }
    private func failed(_ error: Error) {
        let e = error as NSError, quiet = !byHand || (e.domain == SUSparkleErrorDomain && e.code == Int(SUError.installationCanceledError.rawValue))
        link.set { $0.phase = .idle; $0.trouble = quiet ? nil : Self.unloaded(e, $0.found?.version ?? "") }
    }

    // MARK: 小事

    /// 有没有能上网的路。只看本机的路由，不往外发东西
    private static func isOnline() -> Bool {
        var a = sockaddr_in(); a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET)
        var f = SCNetworkReachabilityFlags()
        guard let r = withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { SCNetworkReachabilityCreateWithAddress(nil, $0) } }), SCNetworkReachabilityGetFlags(r, &f) else { return true }
        return f.contains(.reachable) && !f.contains(.connectionRequired)
    }
    private static func isNetwork(_ e: NSError) -> Bool {
        e.domain == NSURLErrorDomain || (e.userInfo[NSUnderlyingErrorKey] as? NSError).map(isNetwork) ?? false
    }
    /// Sparkle 把真正的原因套在里面，一层层往里找
    private static func reasons(_ e: NSError?) -> [SUError] {
        guard let e else { return [] }
        return (e.domain == SUSparkleErrorDomain ? [SUError(rawValue: OSStatus(e.code))].compactMap { $0 } : []) + reasons(e.userInfo[NSUnderlyingErrorKey] as? NSError)
    }
    private static let unsigned: Set<SUError> = [.signatureError, .validationError], locked: Set<SUError> = [.installationWriteNoPermissionError, .authenticationFailure, .installationAuthorizeLaterError]
    /// 没查成。前一句是状态，写在版本号后面；后一句说怎么回事、怎么办
    private static func unchecked(_ e: NSError?) -> UpdateState.Trouble {
        let why = if let e, unsigned.isDisjoint(with: reasons(e)) { isNetwork(e) ? L("网络未连接，无法获取版本信息") : e.localizedDescription } else { L("更新清单未通过校验，已忽略。晚一点再试") }
        return .init(L("检查失败"), why, .check)
    }
    /// 没下完、没装上
    private static func unloaded(_ e: NSError, _ new: String) -> UpdateState.Trouble {
        if isNetwork(e) { return .init(L("下载中断"), L("网络已断开，%@ 尚未安装", new), .install) }
        let all = reasons(e); if !unsigned.isDisjoint(with: all) { return .init(L("%@ 未通过校验", new), L("下载的文件与发布版本不一致，已删除"), .install) }
        let why = if all.contains(.runningFromDiskImageError) || all.contains(.runningTranslocated) { L("先把 FastPeek 拖进“应用程序”，再更新") }
            else if !locked.isDisjoint(with: all) { L("没有权限替换“应用程序”中的 FastPeek") }
            else { e.localizedDescription }
        return .init(L("%@ 尚未安装", new), why, .install)
    }
}

extension Updater: SPUUpdaterDelegate {
    /// 读完清单、还没挑出新版。只有查的时候留着：下载时也会再读一遍，那时用不上。签名没对上的不要
    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) { if link.state.phase == .checking, appcast.signingValidationStatus != .failed { feed = appcast.items } }
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { self.item = item }
    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor check: SPUUpdateCheck, error: (any Error)?) { if check == .updateInformation { checked(error) } }
}

/// Sparkle 问什么，这里答什么。不弹它自己的窗口
extension Updater: SPUUserDriver {
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) { reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false)) }
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) { stop = cancellation }
    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        // 只有说明、没有安装包的：自己点了才打开网页，后台查到的不能突然冒出来
        guard !item.isInformationOnlyUpdate else { if byHand, let u = item.infoURL { NSWorkspace.shared.open(u) }; reply(.dismiss); return }
        reply(.install)
    }
    func showUpdateReleaseNotes(with data: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}
    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) { link.set { $0.phase = .idle; $0.found = nil }; acknowledgement() }
    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) { failed(error); acknowledgement() }

    func showDownloadInitiated(cancellation: @escaping () -> Void) { stop = cancellation }
    func showDownloadDidReceiveExpectedContentLength(_ length: UInt64) { size = Double(length) }
    func showDownloadDidReceiveData(ofLength length: UInt64) {
        got += Double(length); let done = size > 0 ? min(1, got / size) : 0
        // 传给另一个程序的，一格一格来就够了
        if done - link.state.done >= 0.02 || done == 1 { link.set { $0.done = done } }
    }
    func showDownloadDidStartExtractingUpdate() { stop = nil; link.set { $0.phase = .unpacking; $0.done = 0 } }
    func showExtractionReceivedProgress(_ progress: Double) { if progress - link.state.done >= 0.05 { link.set { $0.done = progress } } }
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        if drop { reply(.skip) } else { link.set { $0.phase = .installing }; reply(.install) }
    }
    func showInstallingUpdate(withApplicationTerminated terminated: Bool, retryTerminatingApplication: @escaping () -> Void) { link.set { $0.phase = .installing } }
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) { acknowledgement() }
    func dismissUpdateInstallation() {
        stop = nil; drop = false
        link.set { $0.phase = .idle; $0.done = 0 }
    }
}
