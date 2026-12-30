import AppKit
import Fixture
import Testing
@testable import Core
@testable import Kit

/// 鼠标停着不动，名单照两秒一份地来：底下的一直得是同一个软件，不然点“退出”就退错了
extension 名单 {
    /// 点在第几行的“退出”上，点到的是哪个按钮
    private func under(_ i: Int) -> Press? {
        let p = list.convert(NSPoint(x: 252, y: CGFloat(i) * 26 + 13), to: nil); var v = page.hitTest(page.superview!.convert(p, from: nil)); while let x = v, !(x is Press) { v = x.superview }; return v as? Press
    }
    private var ended: [String] { list.rows.filter(\.isEnded).map(\.proc.name) }
    /// 几个同名的命令行工具合成的一行。领头的退了，进程号就换成下一个的
    private func merged(_ lead: Int32) {
        var q = Procs(); func p(_ id: Int32, _ n: String, _ c: Double) -> Proc { var p = Proc(id: id, name: n); p.cpu = c; p.path = "/x/\(n)"; return p }
        var a = p(lead, "clang", 90); a.children = [p(lead, "clang", 45), p(lead + 1, "clang", 45)]
        q.all = [a, p(1, "甲", 8), p(2, "乙", 7), p(3, "丙", 6), p(4, "丁", 5), p(5, "戊", 4)]; feed.load(feed.now, trail: feed.trail, procs: q, day: feed.day); page.refresh(feed)
    }

    @Test func 停着时上面那个自己退了_留着位置_按不到() {
        put([9, 8, 7, 6, 5, 4]); hover(1); put([9, 8, 7, 6, 5, 4], without: [1]); #expect(order == [1, 2, 3, 4, 5] && lit == [2] && ended == ["示例 1"]); #expect(under(1)?.accessibilityLabel() == "退出 示例 2" && under(0) == nil)
        #expect(list.rows[0].accessibilityLabel() == "示例 1 已退出"); hover(0); #expect(lit == [1] && under(0) == nil, "底下就是它：亮着，也没有按钮")
        // 又开起来了，还是这一行；挪开了再排
        put([9, 8, 7, 6, 5, 4]); #expect(ended.isEmpty && under(0)?.accessibilityLabel() == "退出 示例 1"); put([9, 8, 7, 6, 5, 4], without: [1]); hover(nil); put([9, 8, 7, 6, 5, 4], without: [1]); #expect(order == [2, 3, 4, 5, 6] && ended.isEmpty)
    }
    /// 不然次序一直是老的，新冒出来的也进不来
    @Test func 停够十秒没动_照常排_停在退出上的一直不挪() {
        put([9, 8, 7]); hover(1); put([1, 2, 30, 40], after: 5); #expect(order == [1, 2, 3, 4] && lit == [2]); put([1, 2, 30, 40], after: 11); #expect(order == [4, 3, 2, 1] && lit == [])
        hover(0); #expect(lit == [4], "再动一下又算在用"); put([50, 2, 30, 4], after: 5); #expect(order == [4, 3, 2, 1])
        list.point(list.convert(NSPoint(x: 252, y: 13), to: nil)); put([50, 2, 30, 4], after: 600); #expect(order == [4, 3, 2, 1] && lit == [4] && under(0)?.accessibilityLabel() == "退出 示例 4")
    }
    /// 窗口在不动的鼠标底下打开，系统也会补“进来了”，带的位置还是偏的
    @Test func 从没动过的不算有人在用() {
        func event(_ x: CGFloat) -> NSEvent { NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: x, y: 50), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)! }
        for onButton in [true, false] {
            var x = 100.0, h = Hand { NSPoint(x: x, y: 50) }; h.see(event(107)); #expect(h.point?.x == 107); h.rest(onButton: onButton, Date()); #expect(h.point == nil); x = 100.4; h.see(event(100)); #expect(h.point == nil, "没到一点，不算动")
            x = 103; h.see(event(103)); #expect(h.point?.x == 103); h.rest(onButton: onButton, Date() + 9); #expect(h.point != nil); h.rest(onButton: onButton, Date() + 11); #expect((h.point != nil) == onButton)
            h.leave(); #expect(h.point == nil); h.stir(at: .zero); #expect(h.point == .zero)
        }
    }
    /// 按住久了再松开，系统把松开记成第 0 下
    @Test func 慢慢按也算数_连着点的第二下不算() throws {
        put([9, 8, 7]); hover(0); let b = try #require(under(0)); var asked: [Bool] = []
        func click(_ down: Int, _ up: Int) {
            func event(_ t: NSEvent.EventType, _ n: Int) -> NSEvent { NSEvent.mouseEvent(with: t, location: b.convert(NSPoint(x: 9, y: 9), to: nil), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: n, pressure: 1)! }
            page.dismiss(); b.mouseDown(with: event(.leftMouseDown, down)); b.mouseUp(with: event(.leftMouseUp, up)); asked.append(card != nil)
        }
        click(2, 2); click(2, 0); click(1, 0); click(1, 1); #expect(asked == [false, false, true, true]); page.dismiss(); #expect(b.accessibilityPerformPress() && card != nil, "读屏软件和键盘按的，不看鼠标刚点过几下")
    }
    @Test func 停着时进程号给了别的程序_原来那行算退了_新的补在后面() {
        put([9, 8, 7]); hover(0); var q = feed.procs; q.all[0].name = "其他"; feed.load(feed.now, trail: feed.trail, procs: q, day: feed.day); page.refresh(feed)
        #expect(list.rows.map(\.proc.name) == ["示例 1", "示例 2", "示例 3", "其他"] && ended == ["示例 1"]); hover(nil); page.refresh(feed); #expect(list.rows.map(\.proc.name) == ["其他", "示例 2", "示例 3"])
    }
    @Test func 合成一行的换了领头_还是那一行_正问着的不收() {
        merged(100); let was = list.rows[0]; hover(2); for i in 1...3 { merged(100 + Int32(i)); #expect(list.rows[0] === was && lit == [2] && ended.isEmpty) }
        press(103); #expect(card != nil); merged(104); #expect(card != nil && list.rows[0] === was); var asked: [Int32] = []; list.onQuit = { asked.append($0.id) }; card?.yes(); #expect(asked == [104], "退的是现在的那几个")
    }
    /// 别的用户也开着同一个：名字、位置都一样，是两行
    @Test func 名字位置都一样的两行_不认错() {
        func load(_ a: Int32?, _ b: Int32?, first: Double = 9) {
            var q = Procs(); func p(_ id: Int32, _ c: Double, _ system: Bool) -> Proc { var p = Proc(id: id, name: "node"); p.cpu = c; p.path = "/x/node"; p.isSystem = system; return p }
            q.all = [a.map { p($0, first, false) }, b.map { p($0, 8, true) }].compactMap { $0 }.sorted { $0.cpu! > $1.cpu! }; feed.load(feed.now, trail: feed.trail, procs: q, day: feed.day); page.refresh(feed)
        }
        load(1, 2); let mine = list.rows[0], theirs = list.rows[1]; hover(0); load(3, 2); #expect(list.rows[0] === mine && list.rows[1] === theirs && mine.id == 3)
        load(5, 4, first: 7); #expect(mine.id == 5 && theirs.id == 4, "两个的进程号一起换了，还各是各的"); load(nil, 4); #expect(mine.isEnded && list.rows[1] === theirs && !theirs.isEnded)
    }

    /// 随便停、随便变：有的自己退了，新的冒出来，合成一行的换领头，有时正问着
    @Test func 停上几百回_底下的一直是它() {
        struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
        struct One { var name: String, path: String, ids: [Int32], cpu: Double; var isTool: Bool { !path.hasSuffix(".app") } }
        let was = Motion.forcedOff; Motion.forcedOff = true; defer { Motion.forcedOff = was }
        var g = Dice(s: 7), next: Int32 = 1000, quits: [String] = [], gone: [Int32] = [], say: [String] = []; list.onQuit = { p in quits.append(p.name); gone = p.children.isEmpty ? [p.id] : p.children.map(\.id) }
        func R(_ n: Int) -> Int { Int.random(in: 0..<n, using: &g) }
        func new() -> One { next += 100; let tool = R(3) == 0; return One(name: "\(tool ? "工具" : "软件") \(next)", path: tool ? "/x/bin/t\(next)" : "/x/a\(next).app", ids: (0..<Int32(tool ? 1 + R(4) : 1)).map { next + $0 }, cpu: Double(R(900)) / 10) }
        var all = (0..<9).map { _ in new() }
        func push() {
            var q = Procs(); q.time = feed.procs.time + 2
            q.all = all.map { o in var p = Proc(id: o.ids[0], name: o.name); p.cpu = o.cpu; p.path = o.path; if o.ids.count > 1 { p.children = o.ids.map { var c = Proc(id: $0, name: o.name); c.path = o.path; return c } }; return p }
            feed.push(q); page.refresh(feed)
        }
        func change() {
            for i in all.indices { all[i].cpu = Double(R(900)) / 10 }
            for i in all.indices where all[i].isTool && R(2) == 0 { next += 100; all[i].ids.append(next); if all[i].ids.count > 2 || R(2) == 0 { all[i].ids.removeFirst() } }
            if R(3) == 0, all.count > 3 { all.remove(at: R(all.count)) }; if R(3) == 0, all.count < 14 { all.append(new()) }
        }
        for _ in 0..<400 {
            hover(nil); page.dismiss(); push(); guard !list.rows.isEmpty else { continue }
            let i = R(list.rows.count); hover(i); let aim = list.rows[i].proc.name, asks = R(4) == 0 && list.rows[i].proc.isBunch, asked = Set(all.first { $0.name == aim }?.ids ?? []); if asks { press(list.rows[i].id) }
            for _ in 0..<(1 + R(6)) {
                change(); push(); let one = all.first { $0.name == aim }, names = list.rows.map(\.proc.name)
                if names[i] != aim || Set(names).count != names.count || names.count > 5 { say.append("瞄着 \(aim)，成了 \(names)"); break }
                if asks {
                    // 问着的：问过的那几个只要还剩一个，卡片就开着，点头退的就是剩下的那几个；一个不剩就收掉
                    let left = (one?.ids ?? []).filter(asked.contains); if left.isEmpty != (card == nil) { say.append("\(aim) 问过的还剩 \(left.count) 个，卡片\(card == nil ? "收了" : "还开着")") }
                    if left.isEmpty { break }; if R(4) == 0 { gone = []; card?.yes(); if gone != left { say.append("\(aim) 该退 \(left)，退了 \(gone)") }; break }; continue
                }
                // 按下去：还在的，退的是它；自己退了的，什么都按不到
                quits = []; let b = under(i); if (b?.accessibilityLabel()).map({ $0 == "退出 " + aim }) != (one == nil ? nil : true) { say.append("\(aim) \(one == nil ? "没了" : "还在")，按到 \(b?.accessibilityLabel() ?? "空的")") }
            }
        }
        #expect(say.isEmpty, "\(say.count) 回不对：\(say.prefix(4))")
    }

    /// 开着“键盘导航”：Tab 走到哪一行的“退出”，哪一行就亮出来
    @Test func 键盘走到的那一行亮着_它自己退了就松开() throws {
        withKeys {
            put([9, 8, 7]); window.recalculateKeyViewLoop(); let b = list.rows.map { $0.buttons[0] }; #expect(b[0].nextValidKeyView != nil && window.makeFirstResponder(b[1])); #expect(lit == [2] && list.rows[1].tail.alphaValue == 1)
            put([1, 2, 30]); #expect(order == [3, 2, 1] && lit == [2], "名次变了，跟着它走"); #expect(window.makeFirstResponder(b[0]) && lit == [1]); hover(1); #expect(lit == [2, 1])
            // 停着时它自己退了：键盘不能自己跳到下一行的“退出”上
            put([1, 2, 30], without: [1]); #expect(ended == ["示例 1"] && !(window.firstResponder is Press) && lit == [2]); hover(nil); window.makeFirstResponder(nil); #expect(lit == [])
        }
    }
    /// 接着按空格就答了，所以会丢东西的先停在“取消”上。收了弹窗，键盘回到原来的按钮；用鼠标点的，面板没有键盘，也不描圈
    @Test func 用键盘按的_退出停在退出上_强制退出停在取消上() {
        withKeys {
            put([9, 8, 7]); for (i, name) in ["退出", "取消"].enumerated() { let b = list.rows[1].buttons[i]; #expect(window.makeFirstResponder(b)); b.onPress?(); #expect(window.firstResponder === card && card.map { $0.buttons[$0.at].text } == name); page.dismiss(); #expect(window.firstResponder === b && lit == [2]) }
            window.makeFirstResponder(nil); list.rows[1].buttons[0].onPress?(); #expect(card != nil && window.firstResponder === window)
        }
    }
    /// 正打着字，用鼠标点一个按钮：开着“键盘导航”也不能把键盘抢走
    @Test func 鼠标点按钮不抢键盘() throws {
        try withKeys {
            let f = NSTextField(frame: CGRect(x: 0, y: 0, width: 90, height: 20)), b = Press(CGRect(x: 100, y: 0, width: 50, height: 20), label: "试试") {}; page.addSubview(f); page.addSubview(b); #expect(window.makeFirstResponder(f)); let typing = try #require(window.firstResponder as? NSTextView)
            let e = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: b.convert(NSPoint(x: 9, y: 9), to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            withEvent(e) { #expect(!b.acceptsFirstResponder); window.sendEvent(e); #expect(window.firstResponder === typing) }; #expect(b.acceptsFirstResponder)
        }
    }
}

/// 测试里提示不真的弹出来，写了什么、收了，都记下来。live 让时间真的走这么久
func withTips(_ f: (_ said: () -> [String], _ live: (Double) -> Void) throws -> Void) rethrows {
    _ = NSApplication.shared; var all: [String] = []; let mouse = Tips.mouse; Tips.hide(); Tips.onTrial = { all.append($0 ?? "收了") }; defer { Tips.hide(); Tips.onTrial = nil; Tips.mouse = mouse }
    try f({ all }) { let end = Date() + $0; while Date() < end { RunLoop.main.run(until: min(end, Date() + 0.01)) } }
}
/// 测试里替系统说一声“键盘导航开着”，做完还原
func withKeys(_ f: () throws -> Void) rethrows { let on: @convention(block) (AnyObject) -> Bool = { _ in true }; try instead(#selector(getter: NSApplication.isFullKeyboardAccessEnabled), on, f) }
/// 测试里当作正在处理 e。不能真的 postEvent 再 nextEvent：用 `swift test` 跑时，nextEvent 会让整个程序悄悄退出，退出码还是 0，后面的就都没跑
func withEvent(_ e: NSEvent, _ f: () throws -> Void) rethrows { let now: @convention(block) (AnyObject) -> NSEvent? = { _ in e }; try instead(#selector(getter: NSApplication.currentEvent), now, f) }
private func instead(_ s: Selector, _ block: Any, _ f: () throws -> Void) rethrows {
    _ = NSApplication.shared; let m = class_getInstanceMethod(NSApplication.self, s)!, was = method_setImplementation(m, imp_implementationWithBlock(block)); defer { method_setImplementation(m, was) }; try f()
}
