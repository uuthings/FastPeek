import AppKit
import Core
import Kit

extension Ask {
    /// 问要不要退这一行。free 是占着端口的那张表才有：退了会放开哪几个、哪几个放不开
    convenience init(_ l: Roster.Line, _ how: Roster.Leave, _ free: (ports: [Int], shared: [Int])?, _ ink: Ink, no: @escaping () -> Void, yes: @escaping () -> Void) {
        let isForced = how == .forced, gap = Tongue.isChinese ? "" : " ", lose = L("未保存的内容将丢失。"), all = l.isBunch ? L("其下 %d 个进程将一同退出。", l.kids) : nil
        // 能问要不要保存的只有正经的软件，别的收到通知后自己收尾
        var note = isForced ? [all, lose].compactMap { $0 }.joined(separator: gap) : all ?? (l.proc.isApp ? L("如有未保存的内容，软件会先提示。") : L("软件会先完成收尾再退出。"))
        if let free { note = free.ports.isEmpty ? note + L("%@仍被其他进程占用，无法释放。", Ports.names(free.shared)) : L("将释放 %@", Ports.names(free.ports)) + L("。") + note }
        self.init(isForced ? L("强制退出 %@") : L("退出 %@"), l.proc.name, note, button: isForced ? Tool.kill.title : Tool.quit.title, danger: isForced, ink: ink, no: no, yes: yes)
    }
}

extension Roster.Leave {
    var tool: Tool { self == .forced ? .kill : .quit }
}
