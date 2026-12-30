import AppKit
import Core
import Kit
@testable import ProcsPage
import Testing

/// 真的按键：给一个系统的键盘事件，从头走一遍，不直接叫做事的那个方法
extension Views {
    /// 放进一个从不显示的窗口，键盘停在表里
    @MainActor final class Keys {
        let p: ProcsPane, s: Sheet, window: NSWindow; var quits: [Int32] = [], kills: [Int32] = [], most = 0
        init(_ p: ProcsPane) {
            self.p = p; s = p.sheet; window = NSWindow(contentRect: p.bounds, styleMask: .borderless, backing: .buffered, defer: true); window.isReleasedWhenClosed = false; window.contentView = p; window.makeFirstResponder(s)
            p.onQuit = { [unowned self] in quits.append($0.id) }; p.onForceQuit = { [unowned self] in kills.append($0.id) }
        }
        private static let all: [String: (Int, UInt16)] = ["↑": (NSUpArrowFunctionKey, 126), "↓": (NSDownArrowFunctionKey, 125), "←": (NSLeftArrowFunctionKey, 123), "→": (NSRightArrowFunctionKey, 124), "⌫": (0x7F, 51), "⌦": (NSDeleteFunctionKey, 117), "空格": (0x20, 49), "回车": (0x0D, 36), "Esc": (0x1B, 53), "Tab": (0x09, 48), "⇧Tab": (0x19, 48), "上一页": (NSPageUpFunctionKey, 116), "下一页": (NSPageDownFunctionKey, 121), "头": (NSHomeFunctionKey, 115), "尾": (NSEndFunctionKey, 119)]
        func event(_ k: String, _ mods: NSEvent.ModifierFlags = [], again: Bool = false) -> NSEvent {
            let (c, code) = Self.all[k] ?? (Int(k.unicodeScalars.first!.value), 0), t = String(UnicodeScalar(c)!), isFar = (0xF700...0xF8FF).contains(c)
            return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods.union(isFar ? .function : []).union(k == "⇧Tab" ? .shift : []), timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: t, charactersIgnoringModifiers: t, isARepeat: again, keyCode: code)!
        }
        /// 一个个按。⌥ 开头的按着 Option
        func press(_ keys: String..., again: Bool = false) { for k in keys { let isAlt = k.hasPrefix("⌥"); s.keyDown(with: event(isAlt ? String(k.dropFirst()) : k, isAlt ? .option : [], again: again)); most = max(most, rings.count) } }
        func command(_ k: String) -> Bool { p.performKeyEquivalent(with: event(k, .command)) }
        var picked: Int32? { s.line(s.picked)?.proc.id }

        /// 描着圈的都是谁：选中的那一行、弹窗或者详情卡上的哪个按钮、整张表。同一时刻最多一处
        var rings: [String] {
            let accent = Ink.light.accent, stops: [Press] = s.asking?.card.buttons ?? s.info?.stops ?? []
            return (Views.layers(s) + Views.layers(s.stage!) + (s.asking.map { Views.layers($0.card) } ?? [])).compactMap { l in
                if l.borderWidth == 2, l.borderColor == accent { return "行" }
                guard let r = l as? CAShapeLayer, r.lineWidth == 2, r.strokeColor == accent, let box = r.path?.boundingBox else { return nil }
                return stops.first { $0.frame.insetBy(dx: -3, dy: -3) == box }?.accessibilityLabel() ?? "表"
            }
        }
    }
    private var few: [Proc] { [app(1, "示例软件", cpu: 9, kids: [app(1, "主进程", cpu: 5), app(7, "帮手", cpu: 4)], path: "/x/Demo.app"), app(2, "示例工具", cpu: 5, path: "/x/demo"), app(3, "示例服务", cpu: 3, path: "/x/server")] }

    @Test("上下挑，走到头就停；翻页走八行，Home、End 到头尾，都滚到看得见") func arrows() {
        let k = Keys(pane(many(60) { 60 - Double($0) })), s = k.s; func isSeen() -> Bool { let l = s.line(s.picked)!; return l.y >= s.top && l.y + 34 <= s.top + 556 }
        for (key, want) in [("↓", 1000), ("↓", 1001), ("↑", 1000), ("↑", 1000), ("下一页", 1008), ("下一页", 1016), ("上一页", 1008), ("尾", 1059), ("↓", 1059), ("头", 1000)] as [(String, Int32)] { k.press(key); #expect(k.picked == want && isSeen(), "\(key) 以后是 \(k.picked ?? 0)") }
        #expect(k.most == 1 && k.rings == ["行"])
    }
    @Test("选着的那个自己退了，再按上下，从它原来的位置接着走，不跳回头上", arguments: [("↓", 1011), ("↑", 1009)]) func carriesOn(_ key: String, _ want: Int32) {
        let k = Keys(pane(many(60) { 60 - Double($0) })); for _ in 0...10 { k.press("↓") }; #expect(k.picked == 1010)
        feed.push(list(many(60) { 60 - Double($0) }.filter { $0.id != 1010 }, after: 2)); #expect(k.picked == nil); k.press(key); #expect(k.picked == want)
    }
    @Test("选中的滚出去了，按键做事先滚回来，看得见说的是谁", arguments: ["⌫", "⌥⌫", "空格"]) func comesBack(_ key: String) {
        let k = Keys(pane(many(60) { 60 - Double($0) })), s = k.s; k.press("↓"); s.reflow(top: 900); #expect(s.top == 900); k.press(key); #expect((s.asking != nil || s.info != nil) && s.top == 0)
    }
    @Test("左右收放底下的进程；在底下的一个上收起，选到它的软件；没有底下的不理") func folds() {
        let k = Keys(pane(few)), s = k.s; k.press("↓", "→"); #expect(names(s.roster).count == 5); k.press("→"); #expect(names(s.roster).count == 5); k.press("↓", "↓"); #expect(k.picked == 7)
        k.press("←"); #expect(names(s.roster).count == 3 && s.picked == s.key(1)); k.press("←"); #expect(names(s.roster).count == 3); k.press("↓", "→"); #expect(k.picked == 2 && names(s.roster).count == 3)
    }
    @Test("空格看详情，开着时上下跟着换，再按收起；Esc 先收卡片，再取消选中，再清搜索") func space() {
        let k = Keys(pane(few)), s = k.s; k.press("空格"); #expect(s.info == nil, "谁也没选着"); k.press("↓", "空格"); #expect(s.info != nil); k.press("↓"); #expect(s.info?.accessibilityLabel() == "示例工具 的详情" && k.picked == 2)
        k.press("空格"); #expect(s.info == nil && k.picked == 2); #expect(k.command("i") && s.info != nil && k.command("i") && s.info == nil)
        k.p.search.text = "示例"; k.p.search.onChange?("示例"); k.press("↓", "空格", "Esc"); #expect(s.info == nil && s.picked != nil); k.press("Esc"); #expect(s.picked == nil && k.p.search.text == "示例"); k.press("Esc"); #expect(k.p.search.text.isEmpty)
        #expect(!Keys(pane(few)).command("i") && k.most == 1)
    }
    @Test("键盘在表里、谁也没选着时描整张表；一行都没有就不描，又有了再描") func nobody() {
        let k = Keys(pane(few)), s = k.s; k.press("↓", "Esc"); #expect(s.picked == nil && k.rings == ["表"])
        k.p.search.text = "没有这个"; k.p.search.onChange?("没有这个"); #expect(s.roster.height == 0 && k.rings.isEmpty); k.press("Esc"); #expect(s.roster.height > 0 && k.rings == ["表"])
    }
    @Test("⌫ 先问，回车就算；⌥⌫ 一定问，回车是“取消”；弹窗打开时不描圈，头一下 Tab、左右键才描出停在哪；Esc 是不退") func leaving() {
        let k = Keys(pane(few)), s = k.s; k.press("↓", "↓", "⌫"); #expect(s.asking?.how == .asked && k.rings == [] && k.quits.isEmpty); k.press("→"); #expect(k.rings == ["退出"]); k.press("Esc"); #expect(s.asking == nil && k.picked == 2 && k.rings == ["行"])
        k.press("⌫", "回车"); #expect(k.quits == [2] && k.picked == 3 && s.asking == nil); k.press("⌥⌫"); #expect(s.asking?.how == .forced && k.rings == []); k.press("回车"); #expect(s.asking == nil && k.kills.isEmpty && k.picked == 3)
        k.press("⌥⌫", "Tab"); #expect(k.rings == ["取消"]); k.press("Tab"); #expect(k.rings == ["强制退出"]); k.press("Tab"); #expect(k.rings == ["取消"]); k.press("←"); #expect(k.rings == ["强制退出"]); k.press("→", "⇧Tab", "空格"); #expect(k.kills == [3] && k.picked == 1 && k.most == 1)
        k.press("⌦"); #expect(s.asking?.how == .asked)
    }
    @Test("按住不放的不算；正问着的时候，别的键都不管") func steady() {
        let k = Keys(pane(few)), s = k.s; k.press("↓"); k.press("⌫", "⌫", again: true); #expect(s.asking == nil && k.quits.isEmpty); k.press("空格", again: true); #expect(s.info == nil)
        k.press("⌫"); let card = s.asking?.card; k.press("↓", "⌫", "⌥⌫", "a", "下一页"); #expect(s.asking?.card === card && k.picked == 1 && k.p.search.text.isEmpty && k.quits.isEmpty); k.press("↓", again: true); #expect(k.picked == 1)
        // 叫出弹窗的那一下还按着，不能接着就答了；⌘I 也不管
        k.press("回车", "空格", again: true); #expect(s.asking?.card === card && k.quits.isEmpty && s.info == nil); for key in ["i", "f"] { #expect(k.command(key) && s.asking?.card === card && s.info == nil && k.window.firstResponder === s) }; #expect(!k.command("w"), "⌘W 照旧关窗"); k.press("回车"); #expect(k.quits == [1])
    }
    @Test("用鼠标点出来的弹窗，键盘一样能答；键盘在搜索框里、点底下那句话叫出来的，弹窗自己接键盘，收了还给搜索框") func byMouse() {
        let k = Keys(pane(few)), s = k.s; s.act(.kill, s.key(2), .icon); #expect(k.rings == []); k.press("Tab", "Tab", "空格"); #expect(k.kills == [2] && k.window.firstResponder === s)
        k.p.search.focus(); #expect(k.window.firstResponder is NSTextView); s.act(.kill, s.key(3), .key); let card = s.asking?.card; #expect(card != nil && k.window.firstResponder === card && k.rings == []); card?.keyDown(with: k.event("Tab")); #expect(k.rings == ["取消"])
        card?.keyDown(with: k.event("Esc")); #expect(s.asking == nil && (k.window.firstResponder as? NSTextView)?.delegate === k.p.search.input && k.kills == [2])
    }
    @Test("Tab 走进详情卡，一个个走，走完回到表里；回车按的是描着圈的那个；用鼠标时不描") func tabs() {
        let k = Keys(pane(few)), s = k.s; var found: [String] = []; s.find = { found.append($0.path) }; k.press("↓", "↓", "空格"); var seen: [[String]] = [k.rings]; for _ in 0..<5 { k.press("Tab"); seen.append(k.rings) }
        #expect(seen == [["行"], ["在访达里打开"], ["退出"], ["强制退出"], ["收起"], ["行"]]); k.press("⇧Tab"); #expect(k.rings == ["收起"]); k.press("回车"); #expect(s.info == nil && k.rings == ["行"])
        k.press("空格", "Tab", "Tab", "Tab", "空格"); #expect(s.asking?.how == .forced && k.rings == []); k.press("Esc", "空格", "Tab", "Tab", "回车"); #expect(k.quits == [2] && s.info == nil && k.most == 1)
    }
    @Test("直接打字就是搜，第一个字也不丢；⌘F 哪儿都到得了；搜索框里向下、回车进表里，Esc 先清空再回到表里") func typing() async {
        let k = Keys(pane(few)), s = k.s, search = k.p.search; k.press("↓", "空格", "x"); #expect(s.info == nil && search.text == "x" && k.window.firstResponder is NSTextView); await Task.yield()
        #expect(k.p.filler?.text.hasPrefix("无搜索结果") == true); #expect(search.onKey?(.escape) == true && search.text.isEmpty && k.window.firstResponder is NSTextView); _ = search.onKey?(.escape); #expect(k.window.firstResponder === s)
        #expect(k.command("f")); #expect(k.window.firstResponder is NSTextView); s.pick(nil); _ = search.onKey?(.down); #expect(k.window.firstResponder === s && k.picked == 1); await Task.yield(); #expect(k.rings == ["行"])
        s.peek(); #expect(s.info != nil && k.command("f") && s.info == nil, "开着的卡片先收掉"); s.pick(s.key(3)); _ = search.onKey?(.enter); #expect(k.window.firstResponder === s && k.picked == 3); s.pick(nil); #expect(k.rings == ["表"], "谁也没选着，描整张表")
        k.window.makeFirstResponder(nil); await wait(); #expect(k.rings.isEmpty)
    }
    /// 描圈要等键盘真的换了地方才画，晚一拍
    private func wait() async { try? await Task.sleep(for: .milliseconds(30)) }
}
