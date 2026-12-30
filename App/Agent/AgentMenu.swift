import AppKit
import Core
import Kit

/// 在菜单栏图标上点右键出来的系统菜单。每次弹出时现做，勾和“更新到 x”才是当时的
final class AgentMenu: NSObject {
    /// 菜单项不抓着自己的目标，得有人留着它
    private static var last: AgentMenu?
    private let menu = NSMenu()
    private var acts: [() -> Void] = []

    static func make(_ update: UpdateState, _ theme: Theme, login: @escaping () -> Void) -> NSMenu {
        // 不写的话系统照系统的深浅画，软件单独定了深色它还是白的
        let m = AgentMenu(); last = m; m.menu.appearance = theme.appearance
        if let f = update.found { m.add(L("更新至 %@", f.version)) { WindowLink.update() }; m.menu.addItem(.separator()) }
        m.add(L("进程")) { WindowLink.open(.procs) }; m.add(L("历史")) { WindowLink.open(.history) }; m.add(L("设置"), ",") { WindowLink.open(.general) }
        m.menu.addItem(.separator())
        m.add(L("登录时打开", of: "菜单"), run: login).state = Jobs.isLogin ? .on : .off
        m.add(L("退出 FastPeek"), "q") { NSApp.terminate(nil) }
        return m.menu
    }
    @discardableResult private func add(_ name: String, _ key: String = "", run: @escaping () -> Void) -> NSMenuItem {
        let i = menu.addItem(withTitle: name, action: #selector(act), keyEquivalent: key); i.target = self; i.tag = acts.count; acts.append(run); return i
    }
    @objc private func act(_ i: NSMenuItem) { acts[i.tag]() }
}
