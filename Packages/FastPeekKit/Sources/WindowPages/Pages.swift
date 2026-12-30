import Core
import Kit

/// 大窗口里的九页：通用、显示、读数、快捷键、提醒、世界时钟、关于、本机信息、压力测试。别的页返回 nil。
/// agent 和 update 是跟常驻程序说话的；history 只有“通用”页看从哪天记起时才打开，stress 是压力测试的记录放在哪
public func settingsPage(_ page: WindowPage, feed: Feed, ink: Ink, store: SettingsStore, agent: AgentLink, update: UpdateLink, stress: StressLog = StressLog(), history: @escaping () -> History = { History(readOnly: true) }) -> WindowPane? {
    switch page {
    case .display: DisplayPane(feed: feed, ink: ink, store: store, agent: agent)
    case .reads: ReadsPane(feed: feed, ink: ink, store: store)
    case .keys: KeysPane(feed: feed, ink: ink, store: store, agent: agent)
    case .alerts: AlertsPane(feed: feed, ink: ink, store: store, agent: agent)
    case .clock: ClockPane(feed: feed, ink: ink, store: store)
    case .general: GeneralPane(feed: feed, ink: ink, store: store, agent: agent, stress: stress, history: history)
    case .me: SelfPane(feed: feed, ink: ink, store: store, update: update)
    case .about: AboutPane(feed: feed, ink: ink, store: store)
    case .stress: StressPane(feed: feed, ink: ink, store: store, stress: stress)
    case .history, .procs, .body: nil
    }
}
