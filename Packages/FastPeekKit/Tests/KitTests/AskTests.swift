import AppKit
import Testing
@testable import Core
@testable import Kit

/// 确认弹窗：样子、键盘怎么走、暗下来的地方。装进一个从不显示的窗口
@Suite struct 确认弹窗 {
    /// 底下的东西：点到了、滚到了都记着
    final class Under: Box {
        var log: [String] = []
        override func mouseDown(with event: NSEvent) { log.append("点") }
        override func rightMouseDown(with event: NSEvent) { log.append("右键") }
        override func scrollWheel(with event: NSEvent) { log.append("滚") }
        override func keyDown(with event: NSEvent) { log.append("键") }
    }
    let under = Under(1120, 720), window: NSWindow; private let log = Log()
    private final class Log { var said: [String] = [] }
    init() { _ = NSApplication.shared; window = NSWindow(contentRect: under.frame, styleMask: .borderless, backing: .buffered, defer: true); window.isReleasedWhenClosed = false; window.contentView = under }

    /// 开一张，答了就收
    @discardableResult private func ask(_ title: String = "只留 30 天？", _ name: String = "", _ note: String = "11月23日以前的会马上删掉，找不回来。", danger: Bool = true, width: CGFloat = 360, by v: NSView? = nil, keys: Ask.Keys = .own) -> Ask {
        weak var me: Ask?; let log = log, a = Ask(title, name, note, button: "删除旧记录", danger: danger, width: width, ink: .windowLight, no: { log.said.append("取消"); me?.close() }, yes: { log.said.append("确认"); me?.close() }); me = a; a.open(by: v ?? under, keys: keys); return a
    }
    private var said: [String] { defer { log.said = [] }; return log.said }
    private func key(_ code: UInt16, again: Bool = false) { window.firstResponder?.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: again, keyCode: code)!) }
    private let enter: UInt16 = 36, space: UInt16 = 49, esc: UInt16 = 53, tab: UInt16 = 48, left: UInt16 = 123, right: UInt16 = 124
    /// 描着圈的是哪个按钮
    private func ringed(_ a: Ask) -> [String] {
        (a.face.layer!.sublayers ?? []).compactMap { l in (l as? Shape).flatMap { $0.lineWidth == 2 ? $0.path?.boundingBox : nil } }.compactMap { r in a.buttons.first { $0.frame.insetBy(dx: -3, dy: -3) == r }?.text }
    }

    /// 宽 360（面板里 336），四边 20；标题、说明行高都是 20，隔 4；按钮离说明 20，靠右，先取消后确认，隔 8
    @Test func 样子照稿子() {
        let a = ask(), (n, y) = (a.buttons[0], a.buttons[1]); #expect(a.frame == under.bounds && a.face.frame == CGRect(x: 380, y: 294, width: 360, height: 132))
        #expect(n.text == "取消" && n.look == .plain && y.text == "删除旧记录" && y.look == .stop && y.frame.maxX == 340 && y.frame.minX - n.frame.maxX == 8 && n.frame.minY == 84 && y.frame.maxY == 112); a.close()
        #expect(ask("只留 30 天？", "", "").face.frame.height == 108 && ask("只留 30 天？", "", "温度、CPU\n删了找不回来，从现在重新记。").face.frame.height == 152)
        let long = ask("退出 %@", String(repeating: "很长的名字", count: 20), String(repeating: "说明写得很长，", count: 12), danger: false, width: 336); #expect(long.face.frame.size == CGSize(width: 336, height: 192) && long.buttons[1].look == .go)
        #expect(ask(String(repeating: "Delete these records? ", count: 4), "", "Gone").face.frame.height == 152, "标题里没有名字的，写不下就折行")
        for d in [false, true] { let c = Ask("", "", "", button: "好", ink: d ? .windowDark : .windowLight, no: {}, yes: {}).layer!.backgroundColor!; #expect(c.alpha == (d ? 0.52 : 0.32)) }
    }
    /// 名字太长只截名字，后面的字留着
    @Test func 名字再长_一句话也写得完() {
        let font = Fonts.text(Size.row, .semibold), runs = Ask.sentence("强制退出“%@”", String(repeating: "长", count: 80), font, Ink.light.ink, 296); #expect(runs.map(\.text).last == "”" && TextLine(runs).width <= 296)
    }
    /// 一打开就圈着一个，像是替人选好了。回车、空格按的还是原来那个
    @Test func 打开时不描圈_会丢东西的回车是取消_平常的回车是确认() {
        for k in [enter, space] {
            let a = ask(); #expect(window.firstResponder === a && a.at == 0 && ringed(a) == []); key(k); #expect(said == ["取消"] && a.superview == nil)
            let b = ask(danger: false); #expect(b.at == 1 && ringed(b) == []); key(k); #expect(said == ["确认"])
        }
    }
    @Test func 头一下Tab或左右只描出圈_再按在两个按钮之间来回_Esc是取消_别的键不管() {
        for k in [tab, left, right] { for (danger, name) in [(true, "取消"), (false, "删除旧记录")] { let a = ask(danger: danger); key(k); #expect(ringed(a) == [name]); key(enter); #expect(said == [danger ? "取消" : "确认"]) } }
        let a = ask(); var seen: [[String]] = []; for k in [tab, right, left, left, tab] { key(k); seen.append(ringed(a)) }; #expect(seen == [["取消"], ["删除旧记录"], ["取消"], ["删除旧记录"], ["取消"]])
        for k in [0, 125, 126, 51] as [UInt16] { key(k) }; #expect(said == [] && a.superview != nil && under.log == []); key(esc); #expect(said == ["取消"] && a.superview == nil)
    }
    /// 叫出弹窗的那一下回车、空格还没松开，不能接着就答了
    @Test func 按住不放的不算() { ask(danger: false); for k in [enter, space] { key(k, again: true) }; #expect(said == []); key(enter); #expect(said == ["确认"]) }

    @Test func 点暗的地方不算_滚轮不动_底下的点不到() throws {
        let a = ask(); func at(_ x: CGFloat, _ y: CGFloat) -> NSView? { under.hitTest(under.superview!.convert(NSPoint(x: x, y: y), from: under)) }
        func event(_ t: NSEvent.EventType, _ v: NSView, _ n: Int = 1) -> NSEvent { NSEvent.mouseEvent(with: t, location: v.convert(NSPoint(x: 9, y: 9), to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1)! }
        #expect(at(5, 5) === a && at(1100, 700) === a && at(400, 300) === a.face)
        for v in [a, a.face] as [NSView] { v.mouseDown(with: event(.leftMouseDown, v)); v.mouseUp(with: event(.leftMouseUp, v)); v.rightMouseDown(with: event(.rightMouseDown, v)); v.scrollWheel(with: try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0).flatMap(NSEvent.init))) }
        #expect(under.log == [] && said == [] && a.superview != nil && ringed(a) == [], "只用鼠标的看不到圈")
        // 点图标时连着点了两下，第二下正好落在弹窗的按钮上
        let b = a.buttons[1]; func click(_ n: Int) { b.mouseDown(with: event(.leftMouseDown, b, n)); b.mouseUp(with: event(.leftMouseUp, b, n)) }; click(2); #expect(said == []); click(1); #expect(said == ["确认"])
    }
    /// 系统报一声鼠标进来了、出去了、动了：谁在 v 上接着就告诉谁，和真的一样
    private func tell(_ v: NSView, _ what: Selector, _ need: NSTrackingArea.Options, at p: NSPoint) {
        let e = NSEvent.mouseEvent(with: .mouseMoved, location: under.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
        for o in v.trackingAreas.filter({ $0.options.contains(need) }).compactMap({ $0.owner as? NSObject }) { _ = o.perform(what, with: e) }
    }
    private func enter(_ v: NSView, at p: NSPoint) { tell(v, #selector(NSResponder.mouseEntered(with:)), .mouseEnteredAndExited, at: p) }
    private func move(at p: NSPoint) { tell(under, #selector(NSResponder.mouseMoved(with:)), .mouseMoved, at: p) }
    /// 暗下来的东西不该再亮、再冒字；收了以后鼠标没挪开过，系统不会再报一次“进来了”
    @Test func 底下停着鼠标的暗回去_弹窗自己的照样亮_收了动一下又亮() {
        let b = under.add(IconButton(.kill, "强制退出", ink: .light), 20, 20), far = under.add(IconButton(.info, "详情", ink: .light), 700, 20), g = under.add(Chart(200, 60, ink: .light), 20, 100), at = NSPoint(x: 30, y: 30), on = NSPoint(x: 60, y: 130)
        var seen: [CGFloat] = []; g.read = { seen.append($0); return nil }; [b, far, g].forEach { $0.updateTrackingAreas() }
        withTips { said, live in
            enter(b, at: at); enter(g, at: on); live(0.3); #expect(b.isOver && said() == ["强制退出"] && seen == [0.2])
            let a = ask(by: b); #expect(!b.isOver && said() == ["强制退出", "收了"]); g.refresh(Fixtureless.feed); #expect(seen == [0.2], "图上那条线也收了")
            // 弹着时停上来的不算；弹窗自己的照样亮、照样冒字
            enter(b, at: at); enter(far, at: at); enter(g, at: on); live(0.3); #expect(!b.isOver && !far.isOver && seen == [0.2] && said().count == 2)
            let yes = a.buttons[1]; yes.tip("删掉", ink: .light); yes.updateTrackingAreas(); enter(yes, at: at); live(0.3); #expect(yes.isOver && said().last == "删掉")
            key(esc); live(0.3); #expect(!b.isOver, "没动，先不亮"); move(at: at); live(0.3); #expect(b.isOver && !far.isOver && said().last == "强制退出"); move(at: on); #expect(seen == [0.2] && under.trackingAreas.allSatisfy { !$0.options.contains(.mouseMoved) }, "只补一次")
            // 又开又收好几回，只留最后那一份
            for _ in 0..<3 { ask(); key(esc) }; #expect(under.trackingAreas.count { $0.options.contains(.mouseMoved) } == 1); move(at: on); #expect(seen == [0.2, 0.2]); enter(far, at: at); #expect(far.isOver)
        }
        _ = said
    }
    private enum Fixtureless { static let feed = Feed() }
    /// 键盘回到原来那处；那一处不在了，就回到叫出弹窗的那个
    @Test func 收了以后键盘回到原来那处() async throws {
        withKeys {
            let f = under.add(NSTextField(frame: CGRect(x: 0, y: 0, width: 90, height: 20)), 10, 10), b = under.add(Press(CGRect(x: 0, y: 0, width: 50, height: 20), label: "删除") {}, 200, 10)
            #expect(window.makeFirstResponder(b)); ask(by: b); key(esc); #expect(window.firstResponder === b)
            // 正打着字的，接着打的是那个框
            #expect(window.makeFirstResponder(f)); let a = ask(by: b); #expect(window.firstResponder === a); key(esc); #expect((window.firstResponder as? NSTextView)?.delegate === f)
            #expect(window.makeFirstResponder(f)); ask(by: b); f.removeFromSuperview(); key(esc); #expect(window.firstResponder === b)
        }
        _ = said
    }
    /// 离开一个框时叫出来的：系统正在换键盘归谁，换完会把它拿走
    @Test func 键盘被拿走了_要回来() async {
        let other = Keen(20, 20); under.addSubview(other); let a = ask(); window.makeFirstResponder(other); #expect(window.firstResponder === other); await Task.yield(); try? await Task.sleep(for: .milliseconds(20)); #expect(window.firstResponder === a && ringed(a) == [], "没用键盘走过，回来了也不描")
        key(tab); window.makeFirstResponder(other); #expect(ringed(a) == []); window.makeFirstResponder(a); #expect(ringed(a) == ["取消"])
        a.close(); try? await Task.sleep(for: .milliseconds(20)); #expect(window.firstResponder !== a)
    }
    private final class Keen: Box { override var acceptsFirstResponder: Bool { true } }
    /// 别人替它管键盘的，点它也不把键盘拿过来，圈一样是走过才描；面板平时没有键盘
    @Test func 不归它接键盘的() {
        let a = ask(keys: .host); #expect(!a.acceptsFirstResponder && window.firstResponder !== a && ringed(a) == []); a.step(); #expect(ringed(a) == ["取消"]); a.step(); #expect(ringed(a) == ["删除旧记录"]); a.press(); #expect(said == ["确认"])
        let b = ask(keys: .none); #expect(!b.acceptsFirstResponder && !b.needsPanelToBecomeKey && ringed(b) == [])
    }
    @Test func 出来时淡入放大_减少动态效果就直接到位() {
        let was = Motion.forcedOff; defer { Motion.forcedOff = was }; Motion.forcedOff = true; #expect(ask().face.layer!.animationKeys() == nil); Motion.forcedOff = false; if Motion.isOff { return }
        let a = ask(); #expect(a.layer!.animation(forKey: "opacity")?.duration == 0.12 && a.face.layer!.animation(forKey: "opacity")?.duration == 0.18); let t = (a.face.layer!.animation(forKey: "transform") as? CABasicAnimation)?.fromValue as? CATransform3D
        // 绕着正中间缩，不是往左上角缩
        #expect(t?.m11 == 0.96 && abs((t?.m41 ?? 0) - 180 * 0.04) < 0.01 && abs((t?.m42 ?? 0) - 66 * 0.04) < 0.01)
    }
    @Test func 读屏软件念得到() { let a = ask("退出 %@", "示例", "未保存的内容将丢失。"); #expect(a.accessibilityLabel() == "退出 示例 未保存的内容将丢失。" && a.isAccessibilityModal() && a.accessibilitySubrole() == .dialog && a.accessibilityFocusedUIElement as? PushButton === a.buttons[0]) }
}
