import AppKit
import Core
import Testing
@testable import Kit

/// 部件自己守的规矩：大小照定稿，画面只听设置的，键盘和读屏软件都走得到
@Suite struct 共用部件 {
    private let ink = Ink.windowLight
    private func host(_ v: NSView, _ size: CGSize = CGSize(width: 600, height: 400)) -> NSWindow {
        let w = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true); w.isReleasedWhenClosed = false
        let page = Box(CGRect(origin: .zero, size: size)); page.addSubview(v); w.contentView = page; return w
    }
    private func click(_ v: Press) {
        func e(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        v.mouseDown(with: e(.leftMouseDown)); v.mouseUp(with: e(.leftMouseUp))
    }

    /// 横条正中间那一排像素，一格一个：f 是填充，t 是槽，空格是透的
    private func row(_ m: Meter) -> String {
        let w = Int(m.bounds.width), h = Int(m.bounds.height), c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        CATransaction.flush(); m.layer!.render(in: c); let d = c.data!.assumingMemoryBound(to: UInt8.self)
        return String((0..<w).map { x in let p = (h / 2 * w + x) * 4; return d[p + 3] < 128 ? " " : Int(d[p + 2]) > Int(d[p]) + 60 ? "f" : "t" })
    }
    @Test func 横条留缝() {
        func bar(_ gap: CGFloat = 2) -> Meter { Meter(width: 20, height: 8, radius: 4, gap: gap, ink: ink) }; let f = String(repeating: "f", count: 10), t = { String(repeating: "t", count: $0) }
        let a = bar(); #expect(row(a) == t(20)); a.set(0.5); #expect(row(a) == f + "  " + t(8)); a.set(1); #expect(row(a) == f + f); a.set(0); #expect(row(a) == t(20)); a.set(-3); #expect(row(a) == t(20))
        let b = bar(0); b.set(0.5); #expect(row(b) == f + t(10)); b.set(0); #expect(row(b) == t(20))
    }

    @Test func 大小照定稿() {
        #expect(Switch("开", true, ink: ink) { _ in }.frame.size == CGSize(width: 32, height: 18))
        #expect(PushButton("完成", ink: ink).frame.height == 28 && PushButton("完成", small: true, ink: ink).frame.height == 24 && IconButton(.quit, "退出", ink: ink).frame.size == CGSize(width: 28, height: 28))
        #expect(Segments("看", ["一", "二"], ink: ink) { _ in }.frame.height == 28 && Choice("选", ink: ink, list: { [Pick("甲")] }, pick: { _ in }).frame.size == CGSize(width: 104, height: 28))
        #expect(Entry("写", width: 200, ink: ink).frame.height == 28 && Tag("实验", ink: ink).frame.height == 20 && Notice("有新版", width: 640, ink: ink).frame.height == 40)
        // 放在一句话里的下拉照给的宽，没给的最窄 104
        #expect(Choice("选", least: 66, ink: ink, list: { [Pick("甲")] }, pick: { _ in }).frame.width == 66)
        #expect(Tag("新版", .blue, mini: true, ink: ink).frame.height == 18 && Tag("新版", .blue, mini: true, ink: ink).layer?.cornerRadius == 6 && Tag("新版", mini: true, ink: ink).frame.width == ceil(TextLine("新版", Fonts.text(Size.mini, .medium), ink.ink).width) + 12)
        #expect(Size.note == 12 && [Size.mini, Size.note, Size.row, Size.head, Size.big, Size.dial].allSatisfy { $0.truncatingRemainder(dividingBy: 2) == 0 })
    }
    /// 更新日志里的小标：字压在它的淡底上，淡底又压在弹窗的底上，深浅都要到 4.5。底下那句灰字、页底的灰字一起量
    @Test func 小标上的字至少四点五比一() {
        func light(_ c: [CGFloat]) -> CGFloat { zip([0.2126, 0.7152, 0.0722], c).reduce(0) { $0 + $1.0 * ($1.1 <= 0.04045 ? $1.1 / 12.92 : pow(($1.1 + 0.055) / 1.055, 2.4)) } }
        func over(_ c: CGColor, _ back: [CGFloat]) -> [CGFloat] { let k = c.components!; return (0..<3).map { back[$0] + (k[$0] - back[$0]) * k[3] } }
        func ratio(_ c: CGColor, _ back: [CGFloat]) -> CGFloat { let a = light(over(c, back)), b = light(back); return (max(a, b) + 0.05) / (min(a, b) + 0.05) }
        for ink in [Ink.light, .dark] {
            let card = Array(ink.float.components!.prefix(3)); for (tint, text) in [(Tag.Tint.plain, "当前版本"), (.blue, "新版")] {
                let t = Tag(text, tint, mini: true, ink: ink), line = t.layer!.sublayers!.compactMap { $0 as? TextLine }[0], runs = Swift.Mirror(reflecting: line).children.first { $0.label == "runs" }!.value as! [TextLine.Run]
                let k = ratio(runs[0].color, over(t.layer!.backgroundColor!, card)); #expect(k >= 4.5, "\(text) \(ink.isDark ? "深" : "浅") \(k)")
            }
            #expect(ratio(ink.ink2, card) >= 4.5 && ratio(ink.ink2, Array(ink.page.components!.prefix(3))) >= 4.5)
        }
    }
    /// 灰的平时灰、停上去变深加下划线；四周留的也算它，去浏览器的念成链接
    @Test func 能点的几个字() {
        var n = 0; let plain = TextButton("看看", ink: ink), b = TextButton("看看", gray: true, pad: CGSize(width: 8, height: 4), link: true, ink: ink) { n += 1 }; func color() -> CGColor { (Swift.Mirror(reflecting: b.layer!.sublayers!.compactMap { $0 as? TextLine }[0]).children.first { $0.label == "runs" }!.value as! [TextLine.Run])[0].color }
        #expect(plain.frame.height == 16 && b.frame.size == CGSize(width: plain.frame.width + 16, height: 24) && b.accessibilityRole() == .link && plain.accessibilityRole() == .button && b.accessibilityPerformPress() && n == 1)
        #expect(color() == ink.ink2); b.over(true); #expect(color() == ink.ink); b.over(false); #expect(color() == ink.ink2)
    }
    @Test func 分段每段一样宽() {
        let s = Segments("看", ["一", "长一点的", "二"], ink: ink) { _ in }, w = s.subviews.map(\.frame.width); #expect(Set(w).count == 1 && s.frame.width == w[0] * 3 + 4)
        #expect(Segments("看", ["Temperature", "Network throughput"], limit: 180, ink: ink) { _ in }.frame.width <= 180, "太长就挤一挤")
    }
    @Test func 按钮停上去和按下都只盖一层灰() {
        var n = 0; let b = PushButton("完成", .go, ink: ink) { n += 1 }, w = host(b); click(b); #expect(n == 1 && !b.isDown); b.set("再来", .red); #expect(b.accessibilityLabel() == "再来"); _ = w
    }
    @Test func 停上去写什么() {
        let b = IconButton(.kill, "强制退出", key: "⌥⌫", ink: ink); #expect(b.tipText == "强制退出 ⌥⌫"); b.turn(.quit, "退出"); #expect(b.tipText == "退出" && b.accessibilityLabel() == "退出")
        var use = 7; let v = Box(10, 10); v.tip(ink: ink) { use > 9 ? nil : [[.init("占用", Fonts.text(), ink.ink), .init("\(use)", Fonts.text(), ink.ink)]] }; #expect(v.tipText == "占用 7"); use = 8; #expect(v.tipText == "占用 8"); use = 10; #expect(v.tipText == nil)
        // 真鼠标停上来，系统叫的是这两个名字；对不上就一直不出
        let who = v.trackingAreas.compactMap { $0.owner as? NSObject }; #expect(who.count == 1 && who.allSatisfy { $0.responds(to: #selector(NSResponder.mouseEntered(with:))) && $0.responds(to: #selector(NSResponder.mouseExited(with:))) })
        v.tip("", ink: ink); #expect(v.tipText == nil && v.trackingAreas.isEmpty)
    }
    @Test func 下拉_选中的打勾_挑了只告诉外面() {
        var got: [Int] = [], opened = 0; let c = Choice("温度", ink: ink, list: { [Pick("摄氏"), Pick("华氏")] }, pick: { got.append($0) }); c.onOpen = { opened += 1 }; c.set(1)
        #expect(c.accessibilityValue() as? String == "华氏"); c.take(0); #expect(got == [0] && opened == 1 && c.accessibilityValue() as? String == "华氏", "画面等设置来换")
        c.set(9, "没插着"); #expect(c.accessibilityValue() as? String == "没插着")
    }
    @Test func 单子朝下开_走键盘_打字就筛() throws {
        var got: [Int] = [], gone = 0; let b = Box(CGRect(x: 40, y: 20, width: 120, height: 28)), w = host(b), all = (0..<40).map { Pick("第 \($0) 样", group: $0 < 20 ? "前" : "后", also: $0 == 33 ? "abc" : "") }
        let d = try #require(Drop.toggle(b, all, now: 30, hint: "打字就找", ink: ink, take: { got.append($0) }, gone: { gone += 1 })); #expect(Drop.open === d && w.childWindows?.count == 1)
        let at = w.convertToScreen(b.convert(b.bounds, to: nil)), list = try #require(w.childWindows?.first); #expect(list.frame.maxY - 40 <= at.minY - 3, "在下面")
        _ = d.key(.down); _ = d.key(.enter); #expect(got == [31] && gone == 1 && Drop.open == nil && w.childWindows?.isEmpty != false)
        let e = try #require(Drop.toggle(b, all, now: nil, hint: "找", ink: ink, take: { got.append($0) })); e.filter("ABC"); #expect(e.titles == ["第 33 样"]); _ = e.key(.enter); #expect(got == [31, 33]); #expect(Drop.toggle(b, all, now: nil, ink: ink, take: { _ in }) != nil && Drop.toggle(b, all, now: nil, ink: ink, take: { _ in }) == nil, "再点一下是收起")
    }
    @Test func 单子里的几项_读屏软件问得到() throws {
        var got: [Int] = []; let b = Box(CGRect(x: 40, y: 20, width: 120, height: 28)), w = host(b), d = try #require(Drop.toggle(b, [Pick("摄氏"), Pick("华氏")], now: 1, ink: ink, take: { got.append($0) }))
        func find(_ v: NSView) -> NSView? { v.accessibilityRole() == .list ? v : v.subviews.lazy.compactMap(find).first }; let list = try #require(d.view.flatMap(find))
        // 系统只记着它们，不替我们留着：做一批丢一批的话，等问到名字时已经没了
        weak var first: NSAccessibilityElement?; autoreleasepool { first = list.accessibilityChildren()?.first as? NSAccessibilityElement }
        #expect(first?.accessibilityLabel() == "摄氏" && (list.accessibilityChildren() as? [NSAccessibilityElement])?.map { $0.accessibilityValue() as? Int } == [0, 1])
        #expect(first?.accessibilityPerformPress() == true && got == [0] && Drop.open == nil); _ = w
    }
    @Test func 提示条_字读得到_收了以后按钮也不在了() async throws {
        let t = Toast(ink), w = host(t); func reach() -> [String] { func go(_ v: NSView) -> [NSView] { v.isHidden ? [] : [v] + v.subviews.flatMap(go) }; return go(t).filter { $0.isAccessibilityElement() }.compactMap { $0.accessibilityLabel() } }
        #expect(reach().isEmpty); t.say("甲还没退出", button: "强制退出", seconds: 0.1) {}; #expect(reach() == ["甲还没退出", "强制退出"])
        for _ in 0..<60 where !reach().isEmpty { try await Task.sleep(for: .milliseconds(50)) }; #expect(reach().isEmpty)
        t.say("乙退出了", button: "重新打开", seconds: 0.1) {}; t.say("丙退出了", seconds: 9); try await Task.sleep(for: .milliseconds(600)); #expect(reach() == ["丙退出了"], "前一句到点了，不能把后一句收走"); t.stop(); #expect(reach().isEmpty); _ = w
    }
    @Test func 选择卡_勾几样的是勾选框() {
        let one = Tile("灵动岛", "平时一小条", width: 200, picture: 100, ink: ink), many = Tile("吸附球", "贴在边上，几秒没人理就缩回去，只露一窄条", width: 200, picture: 100, lines: 2, many: true, ink: ink)
        #expect(one.accessibilityRole() == .radioButton && many.accessibilityRole() == .checkBox && many.frame.height == one.frame.height + 17); many.isOn = true; #expect(many.accessibilityValue() as? Int == 1 && many.accessibilityHelp()?.contains("缩回去") == true)
    }
    @Test func 折行不丢字() {
        let t = "停靠在屏幕边缘，闲置数秒后收起", f = Fonts.text(12), l = t.folded(f, 120, lines: 3); #expect(l.count == 3 && l.joined() == t && l[0].isEmpty == false); #expect("短".folded(f, 120, lines: 2) == ["短", ""])
    }
    @Test func 填数_过了头改回来_下面写一句() {
        var got: [Double] = [], said: [String] = []; let n = NumberEntry("度", 80, 40...110, unit: "°", ink: ink) { got.append($0) }; n.onBad = { said.append($0) }
        n.text = "200"; n.finish(); #expect(got == [110] && n.text == "110" && said == [L("可填 %@ 至 %@，已改为 %@", "40", "110", "110")]); n.text = "没有数"; n.finish(); #expect(n.text == "110" && got == [110]); n.text = "72,5"; n.finish(); #expect(got == [110, 72.5] && said.last == "")
    }
    @Test func 搜索_有字才有叉() throws {
        var got: [String] = [], left = 0; let s = Search("搜索名称", ink: ink); s.onChange = { got.append($0) }; s.onLeave = { left += 1 }; let x = try #require(s.subviews.first { $0.accessibilityLabel() == L("清空搜索") }); #expect(x.isHidden); s.text = "a"; #expect(!x.isHidden)
        _ = s.onKey?(.escape); #expect(s.text.isEmpty && got == [""] && left == 0); _ = s.onKey?(.escape); #expect(left == 1)
    }
    /// 真的放进窗口、真的用系统那块打字的地方，照输入法的样子一个一个拼。占位字、叉、告诉外面的都看得到
    private func typing(_ s: Entry, _ f: (_ e: NSTextView, _ spell: (String) -> Void, _ hint: TextLine) throws -> Void) throws {
        func says(_ l: TextLine) -> String { (Swift.Mirror(reflecting: l).children.first { $0.label == "runs" }?.value as? [TextLine.Run] ?? []).map(\.text).joined() }
        let w = host(s); s.focus(); let e = try #require(w.fieldEditor(false, for: s.input) as? NSTextView), lines: [TextLine] = (s.layer?.sublayers ?? []).compactMap { $0 as? TextLine }, hint = try #require(lines.first { says($0) == "搜索名称" })
        try f(e, { e.setMarkedText($0, selectedRange: NSRange(location: ($0 as NSString).length, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0)) }, hint)
    }
    private func soon() { RunLoop.main.run(until: Date() + 0.02) }
    @Test func 拼着拼音时占位字让开_删光了再回来_没选定不去搜() throws {
        var got: [String] = []; let s = Search("搜索名称", ink: ink); s.onChange = { got.append($0) }; let x = try #require(s.subviews.first { $0.accessibilityLabel() == L("清空搜索") }); #expect(x.tipText == "清空搜索 Esc")
        try typing(s) { e, spell, hint in
            #expect(!hint.isHidden && x.isHidden); for t in ["d", "do", "don", "dong"] { spell(t); #expect(hint.isHidden && !x.isHidden, "拼到 \(t)") }
            spell(""); soon(); #expect(!hint.isHidden && x.isHidden && got.isEmpty, "删光了")
            spell("dong"); e.insertText("东", replacementRange: NSRange(location: NSNotFound, length: 0)); #expect(hint.isHidden && s.text == "东" && got == ["东"], "选定了才去搜，只搜一次")
            spell("jing"); soon(); #expect(got == ["东"]); s.clear(); soon(); #expect(s.text.isEmpty && !hint.isHidden && x.isHidden && !e.hasMarkedText() && got == ["东", ""], "拼到一半点了叉，不拿拼音去搜")
        }
    }
    @Test func 选中几个字再拼又取消_原来的字也没了_要告诉外面() throws {
        var got: [String] = []; let s = Search("搜索名称", ink: ink); s.onChange = { got.append($0) }; s.text = "东京"
        try typing(s) { e, spell, hint in e.selectAll(nil); spell("bei"); soon(); #expect(got.isEmpty && hint.isHidden); spell(""); soon(); #expect(s.text.isEmpty && got == [""] && !hint.isHidden) }
    }
    @Test func 拼到一半走开_拼音就算是字() throws {
        var got: [String] = [], done: [String] = []; let s = Entry("搜索名称", hint: "搜索名称", width: 200, ink: ink); s.onChange = { got.append($0) }; s.onDone = { done.append($0) }
        try typing(s) { _, spell, hint in spell("dong"); s.window?.makeFirstResponder(nil); #expect(!s.isEditing && s.text == "dong" && got == ["dong"] && done == ["dong"] && hint.isHidden); s.text = ""; #expect(!hint.isHidden && got == ["dong"], "外面换的字不再告诉外面") }
    }

    /// 替系统说一声：鼠标进来了、出去了
    private func pass(_ v: NSView, _ isIn: Bool) {
        let e = NSEvent.enterExitEvent(with: isIn ? .mouseEntered : .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
        for o in v.trackingAreas.compactMap({ $0.owner as? NSObject }) where o !== v { _ = o.perform(isIn ? #selector(NSResponder.mouseEntered(with:)) : #selector(NSResponder.mouseExited(with:)), with: e) }
    }
    @Test func 提示停一会儿才出_字换了原地换_按下去就收() {
        let b = IconButton(.kill, "强制退出", ink: ink), w = host(b)
        withTips { said, live in
            pass(b, true); live(0.02); #expect(said().isEmpty); live(0.2); #expect(said() == ["强制退出"]); b.turn(.kill, "强制退出"); live(0.1); #expect(said() == ["强制退出"], "没换字的不动")
            b.turn(.quit, "退出"); #expect(said() == ["强制退出", "退出"]); scroll(0); scroll(-3); live(0.2); #expect(said().count == 2, "滚轮转了，东西没走，它也不走")
            down(w); b.turn(.kill, "强制退出"); live(0.3); #expect(said() == ["强制退出", "退出", "收了"], "按过了，挪开再回来才再出"); pass(b, false); pass(b, true); live(0.2); #expect(said().last == "强制退出")
            pass(b, false); #expect(said().last == "收了"); live(0.4); let n = said().count; pass(b, true); live(0.02); down(w); live(0.3); #expect(said().count == n, "还没出来就按下去的，按完也不冒")
            pass(b, false); pass(b, true); live(0.2); #expect(said().count == n + 1); b.isHidden = true; live(1.1); #expect(said().last == "收了", "底下的东西没了")
        }
    }
    /// 只数冒没冒出来不够：窗口曾经一直是 0×0，冒出来了也看不见。这里查真的那扇窗口，摆好了，没排到屏幕上
    @Test func 提示的窗口装得下整张卡_摆在按钮上面() throws {
        let b = IconButton(.kill, "强制退出", ink: ink), w = host(b), room = try #require(NSScreen.main).frame; func at() -> CGRect { w.convertToScreen(b.convert(b.bounds, to: nil)) }
        // 卡片在屏幕上的哪儿。四边各留 40 给影子
        func card() throws -> CGRect { let p = try #require(Tips.window), v = try #require(p.contentView), c = try #require(v.subviews.first); #expect(!p.isVisible && v.frame.size == p.frame.size && c.frame == v.bounds.insetBy(dx: 40, dy: 40)); return p.convertToScreen(c.convert(c.bounds, to: nil)) }
        func want() throws -> CGRect { let s = try #require(b.tipView).frame.size; #expect(s.width > 40 && s.height >= 26); return CGRect(x: (at().midX - s.width / 2).rounded(), y: at().maxY + 6, width: s.width, height: s.height) }
        func again(_ x: CGFloat, _ y: CGFloat, atRight: Bool = false, _ live: (Double) -> Void) throws -> CGRect { pass(b, false); b.setFrameOrigin(NSPoint(x: atRight ? w.frame.width - b.frame.width : 0, y: 0)); w.setFrameOrigin(NSPoint(x: x, y: y)); pass(b, true); live(0.05); return try card() }
        try withTips { said, live in
            w.setFrameOrigin(NSPoint(x: room.midX, y: room.midY)); pass(b, true); live(0.2); let first = try want(); #expect(try card() == first)
            b.turn(.quit, "退出，放开 8080、8081、8082 端口"); #expect(try card() == want() && card().width > first.width, "字长了，原地跟着变宽"); b.turn(.kill, "退出"); #expect(try card() == want() && card().width < first.width)
            pass(b, false); #expect(Tips.window?.contentView == nil); b.tip(ink: ink) { [[.init("第 1 核", Fonts.text(Size.note), Ink.light.ink)], [.init("占用 38%，56 度", Fonts.text(Size.note), Ink.light.ink)]] }; pass(b, true); live(0.05); #expect(try card() == want() && card().height == 49, "收了再出，换成两行的")
            // 顶上放不下，翻到下面；贴着左右两边的，离屏幕的边 8
            #expect(try again(room.midX, room.maxY - w.frame.height, live).maxY == at().minY - 6); #expect(try again(room.minX, room.midY, live).minX == room.minX + 8); #expect(try again(room.maxX - w.frame.width, room.midY, atRight: true, live).maxX == room.maxX - 8); #expect(said().count > 6)
        }
    }
    private let note = TipNote("让选中的部件满载运行，记录温度、频率、功耗和风扇转速的变化，用于了解散热能力。测试不评分。", [.init("性能核", "处理高负载任务"), .init("神经引擎", "暂不支持。系统未提供单独调用神经引擎的方式，无法对其单独进行压力测试", isOff: true)])
    /// 说明卡装的是折行的正文，也查真的那扇窗口：装得下全文，摆在问号下面，底下放不下翻到上面
    @Test func 说明卡的窗口装得下全文_摆在问号下面() throws {
        let b = IconButton(help: note, ink: ink), w = host(b), room = try #require(NSScreen.main).frame, want = try #require(b.tipView).frame.size; func at() -> CGRect { w.convertToScreen(b.convert(b.bounds, to: nil)) }
        func card() throws -> CGRect { let p = try #require(Tips.window), v = try #require(p.contentView), c = try #require(v.subviews.first); #expect(!p.isVisible && v.frame.size == p.frame.size && c.frame == v.bounds.insetBy(dx: 40, dy: 40)); return p.convertToScreen(c.convert(c.bounds, to: nil)) }
        // 开头两行，两样东西一行加两行：16 + 36 + 12 + 18 + 10 + 36 + 16
        #expect(want == CGSize(width: 372, height: 144) && b.accessibilityLabel() == b.tipText && b.tipText?.hasSuffix("神经引擎：暂不支持。系统未提供单独调用神经引擎的方式，无法对其单独进行压力测试") == true)
        try withTips { said, live in
            w.setFrameOrigin(NSPoint(x: room.midX, y: room.midY)); pass(b, true); live(0.05); #expect(said().isEmpty, "刚停上去不出"); live(0.2); try #expect(card() == CGRect(x: at().minX - 12, y: at().minY - 8 - want.height, width: want.width, height: want.height)); #expect(said() == [b.tipText])
            pass(b, false); #expect(said().last == "收了" && Tips.window?.contentView == nil); w.setFrameOrigin(NSPoint(x: room.midX, y: w.frame.minY - at().minY + room.minY + 20)); pass(b, true); live(0.1); try #expect(card().minY == at().maxY + 8, "底下放不下，翻到上面")
            pass(b, false); w.setFrameOrigin(NSPoint(x: room.minX, y: room.midY)); b.setFrameOrigin(.zero); pass(b, true); live(0.1); try #expect(card().minX == room.minX + 8); pass(b, false)
        }
        let wide = TipNote("Lead", [.init("Super and performance cores", "Handle demanding tasks, such as exporting video, compiling code, and playing games")]), v = IconButton(help: wide, ink: ink), c = try #require(v.tipView); #expect(c.frame.width > 372 && c.frame.width.truncatingRemainder(dividingBy: 2) == 0, "名字太长，卡片放宽")
    }
    /// 键盘走到问号就出，走开就收；按空格不收；换到别的窗口也收。鼠标点它，也不收
    @Test func 说明卡键盘走到也出() throws {
        let page = Box(200, 60), b = IconButton(help: note, ink: ink), other = PushButton("开始", ink: ink) {}; page.addSubview(b); page.addSubview(other); other.setFrameOrigin(NSPoint(x: 60, y: 0)); let w = host(page)
        func key(_ code: UInt16, _ s: String) { NSApplication.shared.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!) }
        try withKeys { try withTips { said, live in
            let full = try #require(b.tipText); Tips.mouse = { .zero }; #expect(w.makeFirstResponder(b)); live(0.2); #expect(said() == [full], "走到就出"); pass(b, true); pass(b, false); #expect(said() == [full], "鼠标路过不收"); key(49, " "); #expect(said() == [full], "空格不收")
            key(53, "\u{1b}"); #expect(said() == [full, "收了"], "别的键收"); b.onPress?(); live(0.2); #expect(said() == [full, "收了", full], "再按一下又出"); #expect(w.makeFirstResponder(other)); #expect(said().last == "收了" && said().count == 4); live(0.3); #expect(said().count == 4)
            #expect(w.makeFirstResponder(b)); live(0.2); #expect(said().count == 5); NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: w); #expect(said().last == "收了" && said().count == 6, "换到别的窗口"); w.makeFirstResponder(nil)
            let r = w.convertToScreen(b.convert(b.bounds, to: nil)); Tips.mouse = { CGPoint(x: r.midX, y: r.midY) }; pass(b, true); live(0.2); #expect(said().count == 7); down(w); live(0.1); #expect(said().count == 7, "点它自己不收"); Tips.mouse = { .zero }; down(w); #expect(said().last == "收了", "点别处收")
        } }
    }
    @Test func 滚的时候提示先收着_停稳了还在上面才再出() throws {
        let tall = Box(200, 900), v = ThinScroll(tall), b = IconButton(.kill, "强制退出", ink: ink), w = host(v); v.frame = CGRect(x: 0, y: 0, width: 200, height: 300); tall.addSubview(b); b.setFrameOrigin(NSPoint(x: 20, y: 100)); var isOver = true
        withTips { said, live in
            Tips.mouse = { let r = w.convertToScreen(b.convert(b.bounds, to: nil)); return isOver ? CGPoint(x: r.midX, y: r.midY) : .zero }
            pass(b, true); live(0.2); #expect(said() == ["强制退出"]); for y in 1...8 { v.contentView.scroll(to: NSPoint(x: 0, y: CGFloat(y))); live(0.01); #expect(said() == ["强制退出", "收了"], "滚到 \(y)") }
            live(0.25); #expect(said() == ["强制退出", "收了", "强制退出"]); isOver = false; v.contentView.scroll(to: NSPoint(x: 0, y: 60)); live(0.3); #expect(said() == ["强制退出", "收了", "强制退出", "收了"], "滚走了，不在鼠标底下")
        }
    }
    private func scroll(_ dy: Int32) { NSApplication.shared.sendEvent(NSEvent(cgEvent: CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0)!)!) }
    private func down(_ w: NSWindow) { NSApplication.shared.sendEvent(NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 1, y: 1), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!) }

    @Test func 提示条放不下时按钮换行() {
        func bar(_ w: CGFloat) -> CGFloat { Notice("有新版 0.2.0", "改了七处", icon: .fresh, .blue, width: w, ink: ink, buttons: [PushButton("更新", .go, small: true, ink: ink), PushButton("稍后", .quiet, small: true, ink: ink)]).frame.height }; #expect(bar(640) == 40 && bar(240) == 72)
    }
    @Test func 深浅各取各的() {
        #expect(Ink.island(dark: false).paper == Ink.light.paper && Ink.island(dark: true).paper == Ink.hex(0) && Ink.window(dark: true).paper != Ink.panel(dark: true).paper)
        #expect(Theme.follow.appearance == nil && Theme.dark.appearance?.isDark == true && Theme.light.appearance?.isDark == false)
        for i in [Ink.light, .windowLight, .bareLight] { #expect(i.warnFill == Ink.hex(0xDD7A10), "橙全软件一份") }
    }
}
