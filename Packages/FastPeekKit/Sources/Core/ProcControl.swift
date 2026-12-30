import AppKit
import Probe

/// 退出软件和进程。发出去就返回，退没退看下一遍名单：软件可能弹“要不要保存”，用户也可能取消
public enum ProcControl {
    /// 系统的、别的用户的、我们自己，都不给退
    public static func canQuit(_ p: Proc) -> Bool {
        p.id > 1 && !p.isSystem && probe_process_owner(p.id) != -1 && !isOurs(p.id)
    }
    /// 好好退：软件走它自己的退出，能弹“要不要保存”；没有窗口的收到 SIGTERM。返回 false 是没发出去
    @discardableResult public static func quit(_ p: Proc) -> Bool { end(p, force: false) }
    /// 强制退出：没保存的就没了，先问过用户再叫
    @discardableResult public static func forceQuit(_ p: Proc) -> Bool { end(p, force: true) }

    private static func end(_ p: Proc, force: Bool) -> Bool {
        guard canQuit(p) else { return false }
        let all = (p.children.isEmpty ? [p] : p.children).filter { canQuit($0) && isSame($0) }
        // 名单里软件那一行写的是软件包，点开后下面的一个个写的是可执行文件：那些是帮手，不理会“请退出”，要用信号。
        // 只请主程序退，它会带走自己的帮手。有的软件外面一层不登记，界面在包里的另一个软件里，就请有窗口的那个
        if !force, p.path?.hasSuffix(".app") == true {
            let apps = all.compactMap { NSRunningApplication(processIdentifier: $0.id) }
            let main = apps.first { $0.bundleURL?.path == p.path } ?? apps.first { $0.activationPolicy == .regular } ?? apps.first { $0.processIdentifier == p.id }
            if let main { return main.terminate() }
        }
        return all.reduce(false) { kill($1.id, force ? SIGKILL : SIGTERM) == 0 || $0 }
    }
    /// 名单是几秒前读的，进程号可能已经给了别人：启动时刻对得上才是它
    static func isSame(_ p: Proc) -> Bool {
        var now = probe_process(); return p.started.map { probe_find_process(p.id, &now) && abs(now.started - $0.timeIntervalSince1970) < 0.001 } ?? false
    }
    /// 我们有两个程序，套在同一个软件包里
    private static func isOurs(_ pid: Int32) -> Bool {
        if pid == getpid() { return true }
        guard let mine = ProcReader.app(in: Bundle.main.bundlePath + "/"), let path = ProcReader.path(pid) else { return false }
        return path.hasPrefix(mine + "/")
    }
}

public extension Proc {
    /// 问“要不要退”的时候它是 old，现在还剩哪几个；一个都不剩是 nil。点头退的得是问过的那些：
    /// 退了又打开的软件，名字一样，已经是另一个，里面可能有新写的东西；几个合成一行的，问完以后才开的也没问过他
    func left(of old: Proc) -> Proc? {
        func isSame(_ a: Proc, _ b: Proc) -> Bool { a.id == b.id && a.started == b.started }
        // 软件认主进程：底下的帮手来来去去，都算它的
        if path?.hasSuffix(".app") == true { return isSame(self, old) ? self : nil }
        let asked = old.children.isEmpty ? [old] : old.children, here = (children.isEmpty ? [self] : children).filter { p in asked.contains { isSame($0, p) } }
        guard let lead = here.first(where: { $0.id == id }) ?? here.first else { return nil }
        var p = self; p.id = lead.id; p.started = lead.started; p.children = here.count > 1 ? here : []; return p
    }
}
