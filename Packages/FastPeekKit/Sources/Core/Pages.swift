import Foundation

/// 大窗口的各页。常驻程序叫大窗口看哪一页时，说的就是 rawValue
public enum WindowPage: String, Sendable, CaseIterable {
    case procs, history, body, about, stress
    /// about 是本机信息，me 才是软件自己
    case general, display, reads, keys, alerts, clock, me

    public var name: String {
        switch self {
        case .procs: L("进程")
        case .history: L("历史")
        case .body: L("机身")
        case .about: L("本机信息")
        case .stress: L("压力测试")
        case .general: L("通用")
        case .display: L("显示")
        case .reads: L("读数", of: "页名")
        case .keys: L("快捷键")
        case .alerts: L("提醒")
        case .clock: L("世界时钟")
        case .me: L("关于")
        }
    }
    /// 别的程序叫的是哪一页。0.0.5 以前的“模块”和“刷新”并成了“读数”；正在更新时，说话的可能还是旧的那个
    public static func called(_ name: String) -> WindowPage? { ["modules", "refresh"].contains(name) ? .reads : WindowPage(rawValue: name) }
}
