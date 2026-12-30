import AppKit
import Core
@testable import Kit
@testable import ProcsPage
import Testing

/// 鼠标停着不动，名单照两秒一份地来：底下的一直得是同一行，不然点“退出”就退错了
extension Views {
    /// 放进一个从不显示的窗口，把鼠标的位置直接交给表：和真的停在那儿一样
    @MainActor final class Desk {
        let s: Sheet, window: NSWindow; var at = NSPoint.zero, quits: [String] = []
        init(_ p: ProcsPane) {
            s = p.sheet; window = NSWindow(contentRect: p.bounds, styleMask: .borderless, backing: .buffered, defer: true); window.isReleasedWhenClosed = false; window.contentView = p
            p.onQuit = { [unowned self] in quits.append($0.name) }; s.hand = Hand { [unowned self] in at }
        }
        private func event(_ t: NSEvent.EventType, off: CGFloat = 0, clicks: Int = 1) -> NSEvent { NSEvent.mouseEvent(with: t, location: NSPoint(x: at.x + off, y: at.y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)! }
        /// “退出”那个图标在哪
        static let quit = Row.spot(.quit, 34).midX
        /// 停到这一行的“退出”上
        func rest(on k: Roster.Key, x: CGFloat = Desk.quit) { at = s.convert(NSPoint(x: x, y: s.line(k)!.y + 17), to: nil); s.mouseMoved(with: event(.mouseMoved)) }
        /// 窗口在不动的鼠标底下打开：系统补两个“进来了”，头一个来时窗口还在放大，带的位置差 7 点（12-23 上屏看到的）
        func open(on k: Roster.Key, x: CGFloat) { at = s.convert(NSPoint(x: x, y: s.line(k)!.y + 17), to: nil); s.hand = Hand { [unowned self] in at }; for d in [7.0, 0] { s.mouseEntered(with: event(.mouseMoved, off: d)) } }
        /// n：连着点的第几下。慢慢按的，松开时系统记成第 0 下
        func click(_ n: Int = 1, slow: Bool = false) { s.mouseDown(with: event(.leftMouseDown, clicks: n)); s.mouseUp(with: event(.leftMouseUp, clicks: slow ? 0 : n)) }
        /// 点“退出”，再点头
        func quit() { click(); s.asking?.card.yes() }
        func leave() { s.mouseExited(with: event(.mouseMoved)) }
        var under: String { s.spot(at: s.convert(at, from: nil)).flatMap { s.line($0.key)?.proc.name } ?? "空的" }
        var limit: CGFloat { max(0, s.roster.height + 8 - s.enclosingScrollView!.contentView.bounds.height) }
    }

    @Test("没退掉的放回来，停着的那一行不动；表短得滚不动也一样，松开了再收回去", arguments: [(60, 0.0), (60, 340), (6, 0)]) func backAbove(_ n: Int, _ top: CGFloat) {
        let all = many(n) { 90 - Double($0) }, d = Desk(pane(all)), s = d.s; if top > 0 { s.reflow(top: top) }; let first: Int32 = top > 0 ? 1012 : 1000
        d.rest(on: s.key(first)); d.quit(); #expect(d.quits.count == 1); d.rest(on: s.key(first + 3)); let aim = d.under
        for t in [2.0, 4, 6.5, 8, 10] { s.take(list(all, after: t), cores: 1, at: Date() + t); #expect(d.under == aim, "第 \(t) 秒"); #expect(s.over?.key == s.key(first + 3)) }
        #expect(names(s.roster).count == n && s.line(s.key(first))?.state == .stuck, "放回来了"); d.click(); #expect(s.asking?.proc.name == aim); s.dismiss()
        d.leave(); s.take(list(all, after: 12), cores: 1, at: Date() + 12); #expect(s.top <= d.limit)
    }
    /// 原来提示出来以后，来一个滚轮事件就收了，名单没动就再也不出（2026-12-28 查到）
    @Test("停在图标上，0.15 秒出名字；名单每秒换一份、手抖一两点、滚轮空转，都不收也不重来；真滚了先收着，停稳再出", arguments: [0.0, 340]) func hints(_ top: CGFloat) {
        let d = Desk(pane(many(60) { 90 - Double($0) })), s = d.s, id: Int32 = top > 0 ? 1012 : 1002, k = s.key(id); s.reflow(top: top); var said: [String] = [], t = 0.0; Tips.onTrial = { said.append($0 ?? "收了") }; defer { Tips.hide(); Tips.onTrial = nil }
        func live(_ x: Double) { let end = Date() + x; while Date() < end { RunLoop.main.run(until: min(end, Date() + 0.01)) } }
        /// 又一份：谁忙谁不忙全变了，走了几个，来了几个
        func fresh() { t += 1; let i = Int(t); s.take(list(many(60 + i * 2) { Double(($0 * 7 + i * 13) % 97) }.filter { $0.id % 9 != Int32(i % 9) || $0.id == id }, after: t), cores: 1, at: Date() + t) }
        for x in stride(from: 640, to: Desk.quit, by: 9) { d.rest(on: k, x: x) }; let since = Date(); d.rest(on: k); for _ in 0..<3 { live(0.02); fresh(); if Date().timeIntervalSince(since) < 0.14 { #expect(said.isEmpty) } }; live(0.2); #expect(said == ["退出 ⌫"])
        for i in 0..<8 { fresh(); d.rest(on: k, x: Desk.quit + CGFloat(i % 3)); live(0.04); NSApplication.shared.sendEvent(NSEvent(cgEvent: CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0)!)!) }
        live(1.2); fresh(); live(0.1); #expect(said == ["退出 ⌫"], "一直在，没闪过")
        // 滚轮真的滚：半行还是这一行，一行多就换了人
        let clip = s.enclosingScrollView!.contentView; for y in stride(from: 4.0, through: 40, by: 4) { clip.scroll(to: NSPoint(x: 0, y: top + y)); live(0.01); #expect(said == ["退出 ⌫", "收了"], "滚了 \(y)") }
        live(0.3); #expect(said == ["退出 ⌫", "收了", "退出 ⌫"]); d.rest(on: s.over!.key, x: Row.spot(.kill, 34).midX); live(0.05); #expect(said.suffix(2) == ["收了", "强制退出 ⌥⌫"], "刚看过一个，隔壁的马上出"); d.leave(); #expect(said.last == "收了")
    }
    @Test("停在图标上时，没退掉的那个放回到上面来，表自己滚了一点，提示也不闪") func hintsHold() {
        let all = many(60) { 90 - Double($0) }, d = Desk(pane(all)), s = d.s; s.reflow(top: 340); d.rest(on: s.key(1012)); d.quit(); d.rest(on: s.key(1015)); let was = s.top; var said: [String] = []; Tips.onTrial = { said.append($0 ?? "收了") }; defer { Tips.hide(); Tips.onTrial = nil }
        func live(_ x: Double) { let end = Date() + x; while Date() < end { RunLoop.main.run(until: min(end, Date() + 0.01)) } }
        d.leave(); d.rest(on: s.key(1015)); live(0.2); #expect(said == ["退出 ⌫"]); for t in [2.0, 4, 6.5, 8, 10] { s.take(list(all, after: t), cores: 1, at: Date() + t); live(0.05) }; #expect(s.top != was && said == ["退出 ⌫"], "滚到 \(s.top)")
    }
    @Test("慢慢按“退出”也算数，连着点两下问话还开着；退掉以后顶上来的那一行，连着点的第二下不算在它头上") func slowly() {
        let d = Desk(pane(many(8) { 90 - Double($0) })), s = d.s; d.rest(on: s.key(1000)); let first = d.under; d.click(slow: true); #expect(s.asking?.proc.name == first && d.quits.isEmpty); d.click(2); #expect(s.asking?.proc.name == first)
        s.asking?.card.yes(); #expect(d.quits == [first] && s.picked == nil); let next = d.under; #expect(next != first && next != "空的")
        for slow in [false, true] { d.click(2, slow: slow) }; #expect(s.asking == nil); d.click(); #expect(s.asking?.proc.name == next && d.quits == [first])
    }
    @Test("点一行选中它，双击看详情，再双击不收；点小三角收放；点表里空的地方谁也不选；弹窗盖着，底下的行点不到") func clicks() {
        let kids = [app(1, "主进程"), app(2, "帮手")], d = Desk(pane([app(1, "示例软件", cpu: 90, kids: kids, path: "/x/Demo.app")] + many(3) { 9 - Double($0) })), s = d.s
        d.rest(on: s.key(1000), x: 100); d.click(); #expect(s.picked == s.key(1000) && s.info == nil); d.click(2); #expect(s.info != nil); d.click(2); #expect(s.info != nil); d.rest(on: s.key(1001), x: 100); d.click(); #expect(s.info?.accessibilityLabel() == "示例软件 2 的详情")
        d.rest(on: s.key(1001), x: Row.spot(.info, 34).midX); d.click(); #expect(s.info == nil); d.click(); #expect(s.info != nil); s.dismiss(); d.rest(on: s.key(1001)); d.click(); #expect(s.asking != nil)
        d.rest(on: s.key(1002), x: 100); #expect(s.over == nil && d.window.contentView!.hitTest(d.at) is Ask && s.asking != nil); s.dismiss(); #expect(s.over?.key == s.key(1002), "弹窗一收，鼠标底下的又算停着了")
        d.rest(on: s.key(1), x: Row.fold.midX); d.click(); #expect(s.roster.lines.count == 6 && s.picked == s.key(1)); d.click(); #expect(s.roster.lines.count == 4); d.at.y -= 34 * 6; d.click(); #expect(d.under == "空的" && s.picked == nil && d.quits.isEmpty)
    }
    /// 不然次序一直是头一份的，新冒出来的也进不来
    @Test("鼠标碰巧搁在表上：从没动过的当场就排，动过的停够十秒再排；停在按钮上是正要点，一直不挪") func idle() {
        let d = Desk(pane(many(60) { 60 - Double($0) })), s = d.s, new = many(61) { Double($0) }
        /// 倒过来，再多一个最忙的。返回排在最上面的
        func top(_ t: Double, _ all: [Proc]) -> Int32 { s.take(list(all, after: t), cores: 1, at: Date() + t); return s.roster.lines[0].proc.id }
        for x: CGFloat in [100, Desk.quit] {
            _ = top(0, many(60) { 60 - Double($0) }); d.open(on: s.key(1003), x: x); #expect(s.over?.key == s.key(1003)); #expect(top(2, new) == 1060 && s.over == nil && !s.isHeld && s.top == 0, "从没动过"); d.leave()
        }
        d.rest(on: s.key(1057), x: 100); let old = many(60) { 60 - Double($0) }; #expect(top(5, old) == 1060 && s.over?.key == s.key(1057)); #expect(top(11, old) == 1000 && s.over == nil && s.top == 0, "停够了")
        d.rest(on: s.key(1003), x: 160); #expect(s.over?.key == s.key(1003)); #expect(top(5, new) == 1000, "再动一下又算在用")
        d.rest(on: s.key(1003)); #expect(top(600, new) == 1000 && s.over == .init(key: s.key(1003), part: .tool(.quit)), "停在退出上")
        // 滚了、按了，也是有人在用
        d.open(on: s.key(1004), x: 100); _ = top(2, old); #expect(s.hand.point == nil); NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: s.enclosingScrollView); #expect(s.hand.point != nil)
        d.open(on: s.key(1004), x: 100); _ = top(4, old); #expect(s.hand.point == nil); d.click(); #expect(s.picked == s.key(1004) && s.over?.key == s.key(1004) && top(6, new) == 1000)
    }
    /// 刚按过键也算有人正用着，表底下会垫一截空白好让停着的那一行留得住；翻页不能翻进空白里去
    @Test("翻页、翻到底：停在最后一行，看得见；一页就放得下的不动；开着详情翻到底，来了新名单也还在", arguments: [6, 40, 100]) func pages(_ n: Int) {
        let k = Keys(pane(many(n) { 90 - Double($0) })), s = k.s, end = max(0, s.roster.height + 8 - 556), last = Int32(1000 + n - 1)
        for i in 1...14 { k.press("下一页"); #expect(s.top <= end && rows(s) > 0, "第 \(i) 下，滚到 \(s.top)") }; #expect(s.top == end && k.picked == last)
        k.press("头"); #expect(s.top == 0 && k.picked == 1000); k.press("空格", "尾"); #expect(s.top == end && k.picked == last && s.info != nil && s.frame.height.isFinite)
        s.take(list(many(n) { 90 - Double($0) }, after: 2), cores: 1, at: Date() + 2); #expect(s.top == end && rows(s) > 0 && s.info != nil)
    }
    /// 弹窗开着的几秒里名单照样换：点头退的得是问的那个
    @Test("问着的那个自己退了又打开：弹窗收掉，新开的那个退不着") func relaunched() {
        func editor(_ id: Int32, _ ago: Double) -> Proc { var a = app(id, "示例编辑器", cpu: 50, path: "/x/Editor.app"); a.started = start - ago; return a }
        let rest = many(10) { 20 - Double($0) }, p = pane([editor(10, 3600)] + rest), s = p.sheet; var forced: [Int32] = []; p.onForceQuit = { forced.append($0.id) }
        s.act(.kill, s.key(10), .icon); let card = s.asking?.card; #expect(card != nil); feed.push(list([editor(10, 3600)] + rest, after: 2)); #expect(s.asking != nil, "没变就还开着")
        feed.push(list([editor(777, -1)] + rest, after: 4)); #expect(s.asking == nil); card?.yes(); #expect(forced.isEmpty); s.act(.kill, s.key(777), .icon); s.asking?.card.yes(); #expect(forced == [777], "再问一次就能退")
    }
    @Test("问的时候是两个，点头时已经是五个：退的还是问过的两个") func moreKids() {
        func tool(_ ids: ClosedRange<Int32>) -> Proc { app(ids.lowerBound, "示例工具", kids: ids.map { app($0, "示例工具") }, path: "/x/demo") }
        let p = pane([tool(1...2)]), s = p.sheet; var asked: [[Int32]] = []; p.onQuit = { asked.append($0.children.map(\.id)) }; s.act(.quit, s.key(1), .menu); let said = s.asking?.card.accessibilityLabel()
        feed.push(list([tool(1...5)], after: 2)); #expect(s.asking?.card.accessibilityLabel() == said && said?.contains("2 个") == true); s.asking?.card.yes(); #expect(asked == [[1, 2]])
        s.act(.quit, s.key(1), .menu); feed.push(list([tool(8...9)], after: 4)); #expect(s.asking == nil, "问过的都走了，不用问了")
    }
    @Test("问着要不要退时，上面放回来一个，弹窗和那一行都不动") func backWhileAsking() {
        let all = many(40) { 90 - Double($0) }, d = Desk(pane(all)), s = d.s; s.act(.quit, s.key(1000), .menu); s.ask(s.key(1005), .forced, .icon)
        func seen() -> CGRect { s.asking!.card.face.frame }; let was = seen(), row = s.line(s.key(1005))!.y - s.top
        for t in [2.0, 6.5, 8] { s.take(list(all, after: t), cores: 1, at: Date() + t); #expect(seen() == was && s.line(s.key(1005))!.y - s.top == row) }; #expect(names(s.roster).count == 40)
    }
    @Test("退一个展开着的软件：帮手先走，主程序还在收尾，收起来的几行不再冒出来") func kidsFirst() {
        func editor(_ kids: [Int32]) -> Proc { app(10, "示例编辑器", cpu: 50, kids: kids.map { app($0, "帮手 \($0)", cpu: 5) }, path: "/x/Editor.app") }
        let rest = (1...30).map { app(Int32(100 + $0), "软件 \($0)", cpu: 40 - Double($0), path: "/x/a\($0).app") }, d = Desk(pane([editor([10, 11, 12, 13, 14])] + rest)), s = d.s
        s.toggle(s.key(10).app); #expect(names(s.roster).count == 36); d.rest(on: s.key(10)); d.quit(); #expect(d.quits == ["示例编辑器"] && names(s.roster) == rest.map(\.name)); d.rest(on: s.key(104))
        for (t, kids) in [(2.0, [10, 11] as [Int32]), (4, [10]), (5, [])] { s.take(list((kids.isEmpty ? [] : [editor(kids)]) + rest, after: t), cores: 1, at: Date() + t); #expect(d.under == "软件 4" && names(s.roster) == rest.map(\.name), "第 \(t) 秒") }
    }
    @Test("软件正在退，它底下占着端口的先放开了，也不再冒出来") func portsFirst() {
        let editor = app(10, "示例编辑器", cpu: 6, kids: [app(10, "editor", cpu: 5), app(11, "示例帮手", cpu: 1)], path: "/x/DemoEditor.app"), base = app(30, "demo-db", cpu: 4, path: "/usr/local/bin/demo-db")
        func held(_ who: [Int32: Int]) -> [Int32: [Core.Port]] { who.mapValues { [Core.Port(number: $0, pid: 0, isOpen: false, owner: nil)] } }
        var r = roster([editor, base]); r.quit(10); r.choice.kind = .ports; r.held = held([11: 3000, 30: 5432]); r.arrange(); #expect(names(r) == ["demo-db"])
        r.held = held([30: 5432]); _ = r.take(list([editor, base], after: 2), hold: true, at: start + 2); #expect(names(r) == ["demo-db"])
    }
}
