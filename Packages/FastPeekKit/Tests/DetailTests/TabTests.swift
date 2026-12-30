import AppKit
import Fixture
import Testing
@testable import Core
@testable import Detail
@testable import Kit

/// 系统里开了“键盘导航”，按 Tab 在按钮之间走。平时藏着、鼠标停上去才露出来的，走到时也要看得见
@Suite struct 只用键盘 {
    @Test(arguments: Topic.allCases) func 走到哪一站都看得见(_ t: Topic) throws {
        _ = NSApplication.shared
        let m = try #require(class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.isFullKeyboardAccessEnabled))), old = method_getImplementation(m)
        method_setImplementation(m, imp_implementationWithBlock({ _ in true } as @convention(block) (AnyObject) -> Bool)); defer { method_setImplementation(m, old) }
        let f = Fixture.busy.feed(); var s = f.now, u = Disk.Volume(name: "移动硬盘", path: "/Volumes/不存在的", total: 1e12, free: 5e11, isInternal: false, isEjectable: true); u.link = "USB"; s.disk.volumes.append(u); f.push(s)
        for tab in tabs(t) {
            let p = open(t, f, tab: tab), w = NSWindow(contentRect: p.bounds, styleMask: .borderless, backing: .buffered, defer: true); w.isReleasedWhenClosed = false; w.contentView = p; w.recalculateKeyViewLoop()
            let first: Press = try #require(find(p, Press.self).first { $0.acceptsFirstResponder }); w.makeFirstResponder(first); var met: [Press] = [], names: [String] = []
            while let b = w.firstResponder as? Press, !met.contains(where: { $0 === b }), met.count < 200 {
                let name = b.accessibilityLabel() ?? ""; met.append(b); names.append(name); var v: NSView? = b, clear = 1.0; while let x = v { clear *= x.isHidden ? 0 : x.alphaValue; v = x.superview }
                #expect(clear > 0 && !name.isEmpty, "第 \(met.count) 站“\(name)”"); w.selectNextKeyView(nil)
            }
            #expect(met.count > 1, "\(names)"); if t == .disk, tab == 1 { #expect(names.contains("推出 移动硬盘") && names.contains("在访达里打开 移动硬盘"), "\(names)") }
            // 换着看的那一排只停一站，左右键换；名单里的“退出”也走得到
            if tabs(t).count > 1 { #expect(names.count { ["零件和风扇", "全部传感器", "功耗", "空间和读写", "每块盘和健康", "网速和流量", "连接和地址"].contains($0) } == 1, "\(names)") }
            if !find(p, Who.self).isEmpty { #expect(names.contains { $0.hasPrefix("退出 ") }, "\(names)") }
        }
    }
}
