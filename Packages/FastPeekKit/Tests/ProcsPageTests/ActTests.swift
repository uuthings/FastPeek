import AppKit
import Core
import Kit
@testable import ProcsPage
import Testing

/// 退出一个要走的几步：从哪儿叫的、问什么、问话摆在哪、退完选着谁、说一声、重新打开
extension Views {
    private var both: [Proc] { [app(1, "示例软件", cpu: 9, kids: [app(1, "示例软件", cpu: 5), app(4, "帮手", cpu: 4)], path: "/x/Demo.app"), app(2, "示例工具", cpu: 5, kids: [app(2, "示例工具"), app(3, "示例工具")], path: "/x/demo"), app(5, "示例服务", cpu: 3, path: "/x/server"), app(6, "垫底的", cpu: 1, path: "/x/last")] }
    /// 底下冒出来的那句话，和它的按钮
    private func toast(_ p: ProcsPane) -> [String] { words(p.toast) }
    private func button(_ p: ProcsPane) -> PushButton? { p.toast.subviews[0].subviews.compactMap { $0 as? PushButton }.first }

    @Test("图标和按键叫的退出先问，菜单和详情卡里的不问；一退就是好几个的、强制退出，从哪儿叫都问", arguments: [Sheet.From.icon, .key, .menu, .card]) func asking(_ from: Sheet.From) {
        let p = pane(both), s = p.sheet, isDirect = from == .menu || from == .card; var asked: [[Int32]] = [], forced: [Int32] = []; p.onQuit = { asked.append($0.children.map(\.id)) }; p.onForceQuit = { forced.append($0.id) }
        s.act(.quit, s.key(1), from); #expect((s.asking == nil) == isDirect); s.asking?.card.yes(); #expect(asked == [[1, 4]] && s.asking == nil)
        s.act(.quit, s.key(2), from); #expect(s.asking != nil); s.asking?.card.yes(); #expect(asked == [[1, 4], [2, 3]])
        s.act(.kill, s.key(5), from); #expect(s.asking?.how == .forced && forced.isEmpty); s.asking?.card.yes(); #expect(forced == [5] && names(s.roster) == ["垫底的"])
        // 按键退掉的，选中的换到挨着的那一行，能接着按；点出来退掉的，谁也不选
        #expect(s.picked == (from == .key ? s.key(6) : nil))
    }
    @Test("按键一个个退下去：选中的往下换，退到最后一行往上走；都退光了谁也不选") func inARow() {
        let p = pane(both), s = p.sheet; p.onQuit = { _ in }; var seen: [Int32?] = []
        s.pick(s.key(5)); for _ in 0..<4 { s.deleteBackward(nil); s.insertNewline(nil); seen.append(s.picked.map { s.line($0)!.proc.id }) }; #expect(seen == [6, 2, 1, nil] && s.roster.height == 0)
    }
    @Test("问什么：正经的软件会先问要不要保存，别的自己收尾，好几个的说一起退；强制退出写明会丢") func sentences() {
        let s = pane(both).sheet; func say(_ id: Int32, _ how: Roster.Leave) -> String? { s.ask(s.key(id), how, .icon); return s.asking?.card.accessibilityLabel() }
        #expect(say(1, .asked) == "退出 示例软件 如有未保存的内容，软件会先提示。" && say(2, .asked) == "退出 示例工具 其下 2 个进程将一同退出。" && say(5, .asked) == "退出 示例服务 软件会先完成收尾再退出。")
        #expect(say(1, .forced) == "强制退出 示例软件 未保存的内容将丢失。" && say(2, .forced) == "强制退出 示例工具 其下 2 个进程将一同退出。未保存的内容将丢失。"); #expect(s.asking!.card.buttons.map { $0.accessibilityLabel() } == ["取消", "强制退出"])
        // 点的是软件的主进程，说的、退的都是整个软件
        s.dismiss(); s.toggle(s.key(1).app); s.act(.quit, s.key(1, child: 1), .icon); #expect(s.asking?.proc.children.count == 2); s.act(.quit, s.key(1, child: 4), .icon); #expect(s.asking?.card.accessibilityLabel() == "退出 帮手 软件会先完成收尾再退出。")
    }
    @Test("弹窗在整扇窗口的正中间，连左边的导航一起盖住；从哪儿叫的都一样，那一行滚走了也不收", arguments: [Sheet.From.icon, .key, .menu, .card]) func spots(_ from: Sheet.From) {
        let p = pane(many(60) { 60 - Double($0) }), s = p.sheet, all = Box(196 + p.frame.width, p.frame.height), w = NSWindow(contentRect: all.frame, styleMask: .borderless, backing: .buffered, defer: true); w.isReleasedWhenClosed = false; all.add(p, 196, 0); w.contentView = all
        s.act(.kill, s.key(1002), from); let card = s.asking?.card; #expect(card?.superview === all && card?.frame == all.bounds && card?.face.frame.midX == all.bounds.midX && card?.face.frame.midY == all.bounds.midY && card?.face.frame.width == 360)
        s.reflow(top: 34 * 16); #expect(s.asking?.card === card && card?.superview === all); s.dismiss(); #expect(all.subviews == [p])
    }
    @Test("右键菜单和操作列同样三样，同样的先后、图标、按键；做不了的灰着，说为什么") func menus() throws {
        let p = pane(both + [app(9, "示例系统进程", cpu: 0.5, system: true)]), s = p.sheet; var quits: [Int32] = []; p.onQuit = { quits.append($0.id) }
        let m = s.menu(s.roster.line(5)), items = m.items.filter { !$0.isSeparatorItem }; #expect(items.map(\.title) == Tool.allCases.map(\.title) && m.items[1].isSeparatorItem && items.allSatisfy { $0.image != nil && $0.isEnabled })
        #expect(items.map(\.keyEquivalent) == [" ", "\u{8}", "\u{8}"] && items.map(\.keyEquivalentModifierMask) == [[], [], .option]); #expect(items.map { $0.image!.isTemplate } == [true, true, false], "强制退出是红的，别的跟着菜单的颜色")
        let no = s.menu(s.roster.line(9)).items; #expect(no.map(\.isEnabled) == [true, false, false, false] && no[2].toolTip == "系统进程，无法退出")
        // 窗口只用来算位置，从不显示。摆到屏幕外面：关了菜单，表会去问真的鼠标在哪，碰巧停在它底下就不对了
        let w = NSWindow(contentRect: p.frame.offsetBy(dx: -9999, dy: 0), styleMask: [.borderless], backing: .buffered, defer: true); w.isReleasedWhenClosed = false; w.contentView = p
        func click(_ v: NSView, _ at: NSPoint) -> NSEvent { NSEvent.mouseEvent(with: .rightMouseDown, location: v.convert(at, to: nil), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        func on(_ id: Int32) -> NSEvent { click(s, NSPoint(x: 300, y: s.roster.line(id).y + 10)) }
        let e = on(5), real = try #require(s.menu(for: e)); #expect(s.picked == s.key(5)); s.hover(nil); s.willOpenMenu(real, with: e); #expect(s.isHeld, "菜单开着，底下的行不挪"); s.didCloseMenu(real, with: nil); #expect(!s.isHeld)
        real.performActionForItem(at: 0); #expect(s.info != nil); real.performActionForItem(at: 3); #expect(s.asking?.how == .forced && s.info == nil && quits.isEmpty)
        #expect(s.menu(for: click(s.asking!.card, NSPoint(x: 5, y: 5))) == nil && s.asking != nil, "点在弹窗上不出菜单"); #expect(s.menu(for: click(s, NSPoint(x: 300, y: s.roster.height + 60))) == nil)
        #expect(s.menu(for: on(5)) == nil && s.asking != nil, "弹窗盖着，底下的行也不出菜单"); s.dismiss(); try #require(s.menu(for: on(5))).performActionForItem(at: 2); #expect(quits == [5] && s.asking == nil)
    }

    @Test("退了说一声；软件能重新打开，一出现就选中它，鼠标停在表上也进得来；打不开说一句") func reopen() throws {
        var opened: [(url: URL, done: @MainActor (Bool) -> Void)] = []; ProcsPane.launch = { opened.append(($0, $1)) }
        let rest = many(30) { 60 - Double($0) }, d = Desk(pane([app(1, "示例软件", cpu: 90, path: "/x/Demo.app")] + rest)), s = d.s, p = s.superview!.superview!.superview as! ProcsPane; #expect(toast(p).isEmpty)
        s.act(.quit, s.key(1), .menu); #expect(d.quits == ["示例软件"] && toast(p).isEmpty); feed.push(list(rest, after: 2)); #expect(toast(p) == ["已退出 示例软件", "重新打开"])
        button(p)?.onPress?(); #expect(opened.map(\.url.path) == ["/x/Demo.app"] && toast(p).isEmpty); opened[0].done(true); #expect(toast(p).isEmpty)
        d.rest(on: s.key(1004)); feed.push(list(rest, after: 4)); #expect(s.picked == nil)
        var back = app(77, "示例软件", cpu: 0.2, path: "/x/Demo.app"); back.started = start + 5; feed.push(list(rest + [back], after: 6)); let l = s.roster.line(77); #expect(s.picked == l.key && l.y >= s.top && l.y + 34 <= s.top + 556)
        // 只选中这一回，后面再来的名单不抢他的
        s.pick(s.key(1004)); feed.push(list(rest + [back], after: 8)); #expect(s.picked == s.key(1004)); opened[0].done(false); #expect(toast(p) == ["无法打开 示例软件"])
    }
    @Test("不是软件的不给重新打开；几秒还没退，说为什么，选中它，能接着强制退出，还是要问") func stubborn() {
        let p = pane(both), s = p.sheet; p.onQuit = { _ in }; p.onForceQuit = { _ in }; s.act(.quit, s.key(5), .menu); s.take(list(both.filter { $0.id != 5 }, after: 2), cores: 1); #expect(toast(p) == ["已退出 示例服务"] && button(p) == nil)
        let left = both.filter { $0.id != 5 }; s.act(.quit, s.key(1), .menu); #expect(s.picked == nil); s.take(list(left, after: 9), cores: 1, at: Date() + 7)
        #expect(toast(p) == ["示例软件 尚未退出，可能正在提示保存", "强制退出"] && s.picked == s.key(1) && s.line(s.key(1))?.state == .stuck); button(p)?.onPress?(); #expect(s.asking?.how == .forced && s.asking?.key == s.key(1))
        s.asking?.card.yes(); s.take(list(left, after: 18), cores: 1, at: Date() + 14); #expect(toast(p) == ["示例软件 尚未退出"], "强制退都没退掉，就没有别的办法了")
        // 从名单里又叫了一回：不等它真退，那句“还没退出”当场就收
        s.act(.kill, s.key(1), .menu); #expect(toast(p) == ["示例软件 尚未退出"]); s.asking?.card.yes(); #expect(toast(p).isEmpty)
    }
    @Test("名字特别长的，那句话里截短，后面要说的写得全") func longToast() {
        let long = String(repeating: "很长的名字", count: 20), p = pane([app(1, long, cpu: 9, path: "/x/Demo.app"), app(2, "b")]), s = p.sheet; p.onQuit = { _ in }; s.act(.quit, s.key(1), .menu); s.take(list([app(2, "b")], after: 2), cores: 1)
        let t = toast(p); #expect(t.count == 2 && t[0].hasPrefix("已退出 ") && t[0].hasSuffix("…") && t[0].count < 30 && p.toast.frame.width < 700)
    }
}
