import AppKit
import Core

/// 大窗口程序在屏幕顶上的菜单。没有界面文件，都在这里拼；复制粘贴、关窗这些快捷键也靠它才有用
enum MainMenu {
    static func make(settings: Selector, target: AnyObject) -> NSMenu {
        let bar = NSMenu()
        func menu(_ name: String, _ fill: (NSMenu) -> Void) -> NSMenu { let m = NSMenu(title: name); fill(m); let i = NSMenuItem(); i.submenu = m; bar.addItem(i); return m }
        func add(_ m: NSMenu, _ name: String, _ what: Selector, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command) {
            m.addItem(withTitle: name, action: what, keyEquivalent: key).keyEquivalentModifierMask = mods
        }
        _ = menu("FastPeek") {
            add($0, L("关于 FastPeek"), #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
            $0.addItem(.separator())
            add($0, L("设置"), settings, ","); $0.items.last?.target = target
            $0.addItem(.separator())
            add($0, L("隐藏 FastPeek"), #selector(NSApplication.hide(_:)), "h")
            add($0, L("隐藏其他"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
            $0.addItem(.separator())
            add($0, L("关闭 FastPeek 窗口"), #selector(NSApplication.terminate(_:)), "q")
        }
        _ = menu(L("编辑")) {
            add($0, L("撤销"), Selector(("undo:")), "z"); add($0, L("重做"), Selector(("redo:")), "z", [.command, .shift])
            $0.addItem(.separator())
            add($0, L("剪切"), #selector(NSText.cut(_:)), "x"); add($0, L("拷贝"), #selector(NSText.copy(_:)), "c")
            add($0, L("粘贴"), #selector(NSText.paste(_:)), "v"); add($0, L("全选"), #selector(NSText.selectAll(_:)), "a")
        }
        NSApp.windowsMenu = menu(L("窗口")) {
            add($0, L("关闭"), #selector(NSWindow.performClose(_:)), "w"); add($0, L("最小化"), #selector(NSWindow.performMiniaturize(_:)), "m")
        }
        return bar
    }
}
