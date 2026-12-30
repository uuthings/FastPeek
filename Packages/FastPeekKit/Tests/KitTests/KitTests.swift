import AppKit
import Fixture
import Testing
@testable import Core
@testable import Kit

@Suite struct 部件 {
    @Test func 小图标都画在格子里() { for n in Glyph.Name.allCases { let b = Glyph.path(n, 24).boundingBoxOfPath; #expect(!b.isEmpty && CGRect(x: 1, y: 1, width: 22, height: 22).contains(b), "\(n.rawValue) \(b)") } }
    @Test func 圆弧走对方向() {
        let b = SVGPath.parse("M12 4a8 8 0 1 0 0 16a8 8 0 1 0 0 -16z").boundingBoxOfPath
        #expect(abs(b.minX - 4) < 0.1 && abs(b.maxX - 20) < 0.1 && abs(b.minY - 4) < 0.1 && abs(b.maxY - 20) < 0.1)
    }
    @Test func 名字太长写省略号() { #expect(TextLine("一个非常非常非常非常长的软件名字", Fonts.text(), Ink.light.ink, limit: 80).width <= 80) }
    @Test(arguments: ["", " ", "名称"]) func 没有地方就不写_也不崩(_ s: String) { for room in [-40, 0, 2] as [CGFloat] { #expect(TextLine(s, Fonts.text(), Ink.light.ink, limit: room).width <= max(0, room)) } }
    @Test func 换到一倍屏_字重新落在整点() {
        let t = TextLine("正常", Fonts.text(), Ink.light.ink); t.contentsScale = 2; for x in [50.0, 50.3, 50.6] { t.put(x, 11, .center); t.contentsScale = 1; #expect(t.position.x == t.position.x.rounded() && t.position.y == t.position.y.rounded()); t.contentsScale = 2 }
    }
    @Test func 时间轴和图例用完能放掉() {
        weak var a: Box?, b: Box?; autoreleasepool { a = Graphs.hours(300, ink: .light); b = Graphs.legend(300, ink: .light, Parts.memory, show: { "\($0)" }); a?.refresh(Fixture.idle.feed()); b?.refresh(Fixture.idle.feed()) }; #expect(a == nil && b == nil)
    }
    @Test func 一段里取最高的一刻() {
        let t = Date(timeIntervalSince1970: 0); var d = Day(start: t, end: t.addingTimeInterval(600 * 60))
        d.curves[.cpuTemperature] = (0...600).map { Sample(time: t.addingTimeInterval(Double($0) * 60), value: $0 == 333 ? 104 : 45) }
        #expect(Graphs.thin(d, .cpuTemperature, 180, last: 44).compactMap(\.value).max() == 104)
    }
    @Test func 睡着的一段要断开() {
        let t = Date(timeIntervalSince1970: 0); var d = Day(start: t, end: t.addingTimeInterval(600 * 60))
        d.curves[.memory] = (0...600).map { Sample(time: t.addingTimeInterval(Double($0) * 60), value: (200...400).contains($0) ? nil : 50) }
        #expect(Graphs.thin(d, .memory, 100, last: 50)[50].value == nil)
    }
    @Test func 照设置画几分钟() {
        var s = Settings(); s.chartMinutes = 5; Graphs.use(s); defer { Graphs.use(Settings()) }
        #expect(Graphs.span() == "最近 5 分钟" && Graphs.ago(59, 5) == "现在" && Graphs.ago(47, 5) == "1 分钟前" && Graphs.ago(46, 5) == "1 分 5 秒前"); Graphs.use(Settings()); #expect(Graphs.span() == "最近 60 秒" && Graphs.ago(0) == "59 秒前")
    }
    @Test func 读不到就不写零() {
        let f = Feed(), g = UseGraph(.gpu, height: 74, ink: .light), d = DuoGraph((.netUp, "上传"), (.netDown, "下载"), height: 92, ink: .light, show: Format.net); g.refresh(f); d.refresh(f)
        #expect(g.spoken.isEmpty && g.read?(0.5) == nil && d.spoken.contains("无法读取")); g.refresh(Fixture.busy.feed()); #expect(g.spoken.hasPrefix("最近 60 秒，最高") && g.read?(0.5) != nil)
    }
    @Test func 已经是它了就不加动画() {
        let l = Layer(), was = Motion.forcedOff; Motion.forcedOff = false; defer { Motion.forcedOff = was }
        for (k, v) in [("opacity", 1 as Any), ("bounds", CGRect(x: 0, y: 0, width: 8, height: 6)), ("position", CGPoint(x: 3, y: 0)), ("backgroundColor", Ink.light.accent), ("transform.rotation.z", 0.5)] {
            l.setValue(v, forKeyPath: k); Motion.set(l, k, to: v); #expect(l.animationKeys() == nil, "\(k)"); }
        Motion.set(l, "bounds", to: CGRect(x: 0, y: 0, width: 9, height: 6)); #expect(l.animationKeys() == ["bounds"])
    }
    @Test func 名单一行一行念得到() {
        let l = ProcList(.cpu, count: 3, ink: .light); l.refresh(Fixture.busy.feed()); let r = l.subviews; #expect(r.count == 3 && r.allSatisfy { $0.isAccessibilityElement() && ($0.accessibilityLabel() ?? "").hasSuffix("%") })
    }
    /// 刚醒来只记了一格，或者前后都空着：没有第二个点可连，也得看得见
    @Test func 曲线上孤零零一格_画一个点() {
        func inked(_ v: [Double?]) -> Int {
            let w = Wave(width: 200, height: 40, ink: .light); w.set(v, min: 0, max: 100); w.layoutSubtreeIfNeeded()
            let c = CGContext(data: nil, width: 200, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            w.layer!.render(in: c); let d = c.data!.assumingMemoryBound(to: UInt8.self); return (0..<200 * 40).count { d[$0 * 4 + 3] > 20 }
        }
        var one = [Double?](repeating: nil, count: 60); #expect(inked(one) == 0); one[30] = 80; #expect(inked(one) > 0); one[59] = 40; #expect(inked(one) > 4)
    }
    @Test func 占用图往上取一档() { #expect(UseGraph.cap([3, 8]) == 10); #expect(UseGraph.cap([12]) == 20); #expect(UseGraph.cap([97]) == 100) }
}

/// 开着“键盘导航”时才走得到按钮
@Suite struct 变灰的按钮 {
    private func key(_ code: UInt16, _ v: NSView) { v.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: code)!) }

    @Test func 键盘走不到_读屏软件也按不动() {
        withKeys {
            var n = 0; let g = SettingGroup(CGRect(x: 0, y: 0, width: 100, height: 40)), b = Press(CGRect(x: 0, y: 0, width: 50, height: 20), label: "试试") { n += 1 }; g.addSubview(b)
            #expect(b.acceptsFirstResponder && b.accessibilityPerformPress()); key(49, b); key(36, b); #expect(n == 3)
            g.isOff = true; #expect(!b.acceptsFirstResponder && !b.accessibilityPerformPress()); key(49, b); key(36, b); #expect(n == 3)
            g.isOff = false; #expect(b.acceptsFirstResponder && b.accessibilityPerformPress() && n == 4)
        }
    }
}

/// 一页里放一张名单，装进一个从不显示的窗口：有窗口才换算得出鼠标在哪一行
@Suite struct 名单 {
    let feed = Fixture.busy.feed(), page: PanelPage, list: ProcList, window: NSWindow
    init() {
        _ = NSApplication.shared; page = PanelPage(feed: feed, ink: .light, act: PanelActions()); page.setFrameSize(NSSize(width: 400, height: 676)); list = page.add(ProcList(.cpu, count: 5, ink: .light), 20, 498)
        window = NSWindow(contentRect: page.frame, styleMask: .borderless, backing: .buffered, defer: true); window.isReleasedWhenClosed = false; window.contentView = page
    }
    /// 几个软件各占多少 CPU，进程号从 1 起。kids：同名的有几个
    func put(_ cpu: [Double], kids: [Int32: Int] = [:], without gone: Set<Int32> = [], after t: Double = 0) {
        var q = Procs(); q.time = Date() + t; q.all = cpu.enumerated().map { i, v in var p = Proc(id: Int32(i + 1), name: "示例 \(i + 1)"); p.cpu = v; p.path = "/x/demo"; p.children = (0..<(kids[p.id] ?? 0)).map { Proc(id: p.id * 100 + Int32($0), name: p.name) }; return p }.filter { !gone.contains($0.id) }
        feed.load(feed.now, trail: feed.trail, procs: q, day: feed.day); page.refresh(feed)
    }
    var order: [Int32] { list.rows.map(\.id) }
    var lit: [Int32] { list.rows.filter(\.isOn).map(\.id) }
    var card: Ask? { page.subviews.lazy.compactMap { $0 as? Ask }.first }
    /// 点这一行的“退出”，force 是“强制退出”
    func press(_ id: Int32, force: Bool = false) { button(id, force: force)?.onPress?() }
    func button(_ id: Int32, force: Bool = false) -> Press? { list.rows.first { $0.id == id }?.buttons.dropFirst(force ? 1 : 0).first }
    /// 鼠标停在第几行；nil 是移开了
    func hover(_ i: Int?) { list.point(i.map { list.convert(NSPoint(x: 100, y: CGFloat($0) * 26 + 13), to: nil) }) }

    @Test func 只有图标的_退出和强制退出都先问() {
        put([9, 8, 7], kids: [2: 23]); var quit: [Int32] = [], kill: [Int32] = []; list.onQuit = { quit.append($0.id) }; list.onKill = { kill.append($0.id) }
        press(1); #expect(quit == [] && lit == [1] && card?.accessibilityLabel() == "退出 示例 1 软件会先完成收尾再退出。"); page.dismiss(); #expect(card == nil && lit == [] && quit == [])
        press(1); card?.yes(); #expect(quit == [1] && kill == [] && card == nil && lit == [])
        press(3, force: true); #expect(kill == [] && card?.accessibilityLabel() == "强制退出 示例 3 未保存的内容将丢失。"); card?.yes(); #expect(quit == [1] && kill == [3])
        // 好几个同名的合成一行，说清楚一起退几个
        press(2); #expect(card?.accessibilityLabel() == "退出 示例 2 其下 23 个进程将一同退出。"); press(2, force: true); #expect(card?.accessibilityLabel() == "强制退出 示例 2 其下 23 个进程将一同退出。未保存的内容将丢失。" && page.subviews.count { $0 is Ask } == 1)
        #expect(button(1)?.accessibilityLabel() == "退出 示例 1" && button(1, force: true)?.accessibilityLabel() == "强制退出 示例 1" && button(1)?.tipView != nil && button(1, force: true)?.tipView != nil)
    }
    /// 横条那一栏够 220 宽，按钮带字，不会点错
    @Test func 带字的点了就退_强制的和合成一行的还是先问() {
        let wide = page.add(ProcList(.cpu, count: 5, width: 460, ink: .light), 20, 100); put([9, 8, 7], kids: [2: 23]); var quit: [Int32] = [], kill: [Int32] = []; wide.onQuit = { quit.append($0.id) }; wide.onKill = { kill.append($0.id) }
        func tap(_ i: Int, _ n: Int) { wide.rows[i].buttons[n].onPress?() }
        #expect(wide.rows[0].hasWords && !list.rows[0].hasWords && wide.rows[0].buttons.allSatisfy { $0 is PushButton && $0.tipView == nil })
        tap(0, 0); #expect(quit == [1] && card == nil); tap(0, 1); #expect(kill == [] && card != nil); card?.yes(); #expect(kill == [1]); tap(1, 0); #expect(quit == [1] && card != nil); card?.yes(); #expect(quit.count == 2)
        // 按钮都在横条那一栏里头，挨着右边的数
        for l in [wide, list] { for r in l.rows { #expect(r.buttons.allSatisfy { r.tail.bounds.contains($0.frame) } && r.buttons[0].frame.maxX + 4 == r.buttons[1].frame.minX && r.buttons[1].frame.maxX == r.tail.bounds.maxX - 4) } }
    }
    /// 点了就退的那种，下面一行会顶上来，正好在鼠标底下
    @Test func 连着点两下_第二下不算在顶上来的那个头上() {
        let wide = page.add(ProcList(.cpu, count: 5, width: 460, ink: .light), 20, 100); put([9, 8, 7]); var quit: [Int32] = []; wide.onQuit = { [feed] in quit.append($0.id); feed.quitting($0.id) }
        func click(_ n: Int) {
            let b = wide.rows[0].buttons[0], at = b.convert(NSPoint(x: 12, y: 12), to: nil)
            for (t, f) in [(NSEvent.EventType.leftMouseDown, b.mouseDown), (.leftMouseUp, b.mouseUp)] { f(NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1)!) }
            page.refresh(feed)
        }
        click(1); #expect(quit == [1] && wide.rows[0].id == 2); click(2); #expect(quit == [1]); click(1); #expect(quit == [1, 2])
    }
    @Test func 系统的没有按钮_写一句为什么() {
        put([9, 8]); var q = feed.procs; q.all[0].isSystem = true; feed.load(feed.now, trail: feed.trail, procs: q, day: feed.day); page.refresh(feed); hover(0)
        #expect(lit == [1] && list.rows[0].buttons.isEmpty && list.rows[0].tail.alphaValue == 1 && button(2) != nil); press(1); #expect(card == nil)
    }
    /// 两三秒就换一次人，一起变的话两个名字会叠在一块
    @Test func 换人时走的先淡完_来的再露出来() async throws {
        let was = Motion.forcedOff; Motion.forcedOff = false; defer { Motion.forcedOff = was }; if Motion.isOff { return }
        put([9, 8, 7]); let old = list.rows[2]; #expect(list.rows.allSatisfy { $0.layer?.animation(forKey: "enter") != nil }); for r in list.rows { r.layer?.removeAllAnimations() }
        put([9, 8, 1, 7], without: [3]); #expect(order == [1, 2, 4] && list.rows[0].layer?.animation(forKey: "enter") == nil)
        let new = try #require(list.rows[2].layer), a = try #require(new.animation(forKey: "enter")); #expect(a.beginTime - new.convertTime(CACurrentMediaTime(), from: nil) > 0.05 && a.fillMode == .backwards && list.rows[2].alphaValue == 1)
        #expect(old.superview != nil); for _ in 0..<100 where old.superview != nil { try await Task.sleep(for: .milliseconds(30)) }; #expect(old.superview == nil, "淡完就拿掉")
    }
    /// 停上去只盖住右头一截，占多少照样看得出；自己退了的那行才没有横条
    @Test func 停上去横条还在_退了的才没有() {
        put([9, 6, 3]); func bar(_ i: Int) -> CALayer? { list.rows[i].layer?.sublayers?.first { $0.bounds.height == 6 } }
        hover(0); #expect(lit == [1] && bar(0)?.opacity == 1 && bar(0)?.bounds.width == 128)
        // 剩下的里面最高的那个顶上去，算满格
        put([9, 6, 3], without: [1]); #expect(list.rows[0].isEnded && bar(0)?.opacity == 0 && bar(1)?.opacity == 1 && bar(1)?.bounds.width == 128 && bar(2)?.bounds.width == 64)
    }
    /// 面板正好在不动的鼠标底下打开：“退出”没露出来，按下去不能退
    @Test func 没露出来的退出按不到() {
        put([9, 8, 7]); var quit: [Int32] = []; list.onQuit = { quit.append($0.id) }
        func hit(_ i: Int) -> NSView? { page.hitTest(page.superview!.convert(list.convert(NSPoint(x: 252, y: CGFloat(i) * 26 + 13), to: nil), from: nil)) }
        #expect(lit == [] && (0..<3).allSatisfy { hit($0) === list.rows[$0] }); hover(1); #expect(lit == [2] && hit(1)?.isDescendant(of: button(2)!) == true && hit(0) === list.rows[0]); hover(nil); #expect(hit(1) === list.rows[1])
        // 键盘走到了就露出来；读屏软件不管露没露都按得到
        button(3)?.onFocus?(true); #expect(lit == [3] && hit(2)?.isDescendant(of: button(3)!) == true); button(3)?.onFocus?(false); #expect(lit == []); #expect(button(3)?.accessibilityPerformPress() == true && card != nil); card?.yes(); #expect(quit == [3])
    }
    @Test func 问的时候几个就退几个() {
        put([9, 8], kids: [1: 2]); var quit: [[Int32]] = []; list.onQuit = { quit.append($0.children.map(\.id)) }; press(1); let said = card?.accessibilityLabel()
        put([9, 8], kids: [1: 5]); #expect(said?.contains("2 个") == true && card?.accessibilityLabel() == said); card?.yes(); #expect(quit == [[100, 101]] && card == nil)
        // 问过的都走了，后来开的几个没问过
        press(1); var q = Procs(), p = Proc(id: 900, name: "示例 1"); p.path = "/x/demo"; p.cpu = 9; p.children = [901, 902].map { Proc(id: $0, name: p.name) }; q.all = [p]; let was = card; feed.load(feed.now, trail: feed.trail, procs: q, day: feed.day); page.refresh(feed); #expect(was != nil && card == nil)
    }
    @Test func 软件自己的好几个进程_不说几个() {
        var p = Proc(id: 1, name: "示例"), q = Procs(); p.cpu = 9; p.path = "/x/a.app"; p.children = [p, p]; q.all = [p]; feed.load(feed.now, trail: feed.trail, procs: q, day: feed.day); page.refresh(feed)
        press(1); #expect(card?.accessibilityLabel() == "退出 示例 如有未保存的内容，软件会先提示。")
    }
    @Test func 停着和问着的时候谁都不挪_移开了再排() {
        put([9, 8, 7]); hover(1); #expect(lit == [2]); put([1, 2, 30, 40]); #expect(order == [1, 2, 3, 4] && lit == [2]); hover(nil); put([1, 2, 30, 40]); #expect(order == [4, 3, 2, 1] && lit == [])
        put([1, 2, 30, 40], kids: [2: 5]); press(2); put([50, 2, 30, 40], kids: [2: 5]); #expect(order == [4, 3, 2, 1] && lit == [2] && card != nil)
        // 问的那个自己没了：收起来，照常排
        put([50, 2, 30, 40], without: [2]); #expect(card == nil && lit == []); put([50, 2, 30, 40], without: [2]); #expect(order == [1, 4, 3])
    }
    @Test func 进程号换成了别的程序_正问着的收掉_行重新来() {
        put([9, 8, 7], kids: [2: 5]); press(2); let was = list.rows[1]; var q = feed.procs; q.all[1].name = "其他"; feed.load(feed.now, trail: feed.trail, procs: q, day: feed.day); page.refresh(feed)
        #expect(card == nil && lit == [] && order == [1, 2, 3] && list.rows[1] !== was && list.rows[1].proc.name == "其他")
    }
    @Test func 停着时退掉一个_下面的顶上来_新的补在最后() { put([9, 8, 7, 6, 5, 4]); hover(0); feed.quitting(1); page.refresh(feed); #expect(order == [2, 3, 4, 5, 6] && lit == [2]) }
    /// 不管点的是哪一行，都在正中间；底下整页盖住了，鼠标停在哪一行都不算，只有问着的那一行亮着
    @Test func 弹窗在正中间_底下的行不亮_行没了就收() {
        put([9, 8, 7, 6, 5]); for id in [1, 5] as [Int32] {
            press(id); #expect(card?.frame == page.bounds && card?.face.frame == CGRect(x: 32, y: 272, width: 336, height: 132) && lit == [id] && page.subviews.count { $0 is Ask } == 1)
            hover(2); #expect(lit == [id]); page.dismiss(); #expect(lit == [3]); hover(nil)
        }
        // 切到别的一块，名单整个拿走了
        press(1); list.removeFromSuperview(); page.refresh(feed); #expect(card == nil && !page.isAsking)
    }
    /// 弹窗不在页里，在外面那一块上，连最上面那一条一起盖住。页换掉时它得跟着走
    @Test func 盖住外面那一块_换页跟着收() {
        final class Whole: Box, AskHost {}
        let all = Box(500, 900), whole = all.add(Whole(400, 750), 50, 100), scroll = ThinScroll(); scroll.frame = CGRect(x: 0, y: 50, width: 400, height: 700); window.contentView = all; whole.addSubview(scroll); scroll.documentView = page; put([9, 8])
        press(1); let up = whole.subviews.last as? Ask; #expect(up?.frame == whole.bounds && up?.face.frame.midY == 375 && card == nil && page.isAsking)
        whole.setFrameSize(NSSize(width: 400, height: 600)); #expect(up?.frame == whole.bounds && up?.face.frame.midY == 300, "面板变矮了，还在正中间")
        scroll.documentView = Box(400, 100); #expect(!page.isAsking && lit == [] && !whole.subviews.contains { $0 is Ask })
    }
    @Test func 停着时自己退了的_留着位置_按钮收起来() {
        put([9, 8, 7]); hover(1); put([9, 8, 7], without: [2]); #expect(order == [1, 2, 3] && list.rows[1].isEnded && list.rows[1].accessibilityLabel() == "示例 2 已退出" && list.rows[1].tail.isHidden && !list.rows[0].tail.isHidden)
        hover(nil); put([9, 8, 7], without: [2]); #expect(order == [1, 3])
    }
    @Test func 从提醒过来时第一行亮着_鼠标一进来就算了() throws {
        put([9, 8, 7]); list.hint = true; #expect(lit == [1]); put([1, 8, 7]); #expect(order == [2, 3, 1] && lit == [2]); hover(2); #expect(lit == [1])
        // 进来过又走了，也不再亮
        list.mouseEntered(with: try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))); hover(nil); #expect(lit == [])
    }
    @Test func 按单个核算时乘上核数_只有CPU这样() {
        func say(_ r: Rank) -> String? { let l = ProcList(r, count: 1, ink: .light, cores: 12); l.refresh(feed); return l.rows.first?.accessibilityLabel() }
        var p = Proc(id: 1, name: "示例"), q = Procs(); p.cpu = 50; p.gpu = 50; q.all = [p]; feed.load(feed.now, trail: feed.trail, procs: q, day: feed.day); #expect(say(.cpu) == "示例 600%" && say(.gpu) == "示例 50%")
    }
}

@Suite struct 自己滚的一块 {
    let feed = Fixture.busy.feed(), page: PanelPage, list: ProcList, reel: Reel, window: NSWindow
    init() {
        _ = NSApplication.shared; page = PanelPage(feed: feed, ink: .light, act: PanelActions()); page.setFrameSize(NSSize(width: 400, height: 675)); list = ProcList(.cpu, count: 8, ink: .light); reel = page.add(Reel(list, ink: .light), 0, 510)
        window = NSWindow(contentRect: page.frame, styleMask: .borderless, backing: .buffered, defer: true); window.isReleasedWhenClosed = false; window.contentView = page; reel.setFrameSize(NSSize(width: 400, height: 165))
    }
    func put(_ n: Int) { var q = Procs(); q.time = Date(); q.all = (0..<n).map { var p = Proc(id: Int32($0 + 1), name: "示例 \($0 + 1)"); p.cpu = Double(n - $0); p.path = "/x/demo"; return p }; feed.load(feed.now, trail: feed.trail, procs: q, day: feed.day); page.refresh(feed) }
    func roll(_ y: CGFloat) { reel.scroll.contentView.scroll(to: NSPoint(x: 0, y: y)) }
    /// 上下两头淡掉没有
    var dim: [Bool] { [reel.top, reel.bottom].map { $0.opacity == 1 } }
    var lit: [Int32] { list.rows.filter(\.isOn).map(\.id) }

    @Test func 放不下才滚_哪头还有哪头淡掉() {
        put(5); #expect(!reel.scroll.hasVerticalScroller && reel.scroll.verticalScrollElasticity == .none && dim == [false, false] && reel.scroll.documentView?.frame.height == 165)
        put(8); #expect(reel.scroll.hasVerticalScroller && dim == [false, true] && reel.scroll.documentView?.frame.height == 8 * 26 + 14)
        roll(2); #expect(dim == [false, true]); roll(20); #expect(dim == [true, true]); roll(8 * 26 + 14 - 165); #expect(dim == [true, false])
        // 高矮换了、行少了，跟着来
        roll(0); reel.setFrameSize(NSSize(width: 400, height: 300)); #expect(!reel.scroll.hasVerticalScroller && dim == [false, false]); reel.setFrameSize(NSSize(width: 400, height: 165)); put(3); #expect(dim == [false, false])
        // 里面的一直是从 20 到 380，和不滚的一样
        #expect(list.convert(list.bounds, to: page).minX == 20 && list.bounds.width == 360)
    }
    @Test func 滚了以后亮的是鼠标底下那一行_正问着的不收() {
        put(8); list.point(page.convert(NSPoint(x: 100, y: 510 + 13), to: nil)); #expect(lit == [1]); roll(26); #expect(lit == [2]); roll(52); #expect(lit == [3])
        list.rows[2].buttons[0].onPress?(); #expect(page.subviews.contains { $0 is Ask } && lit == [3]); roll(26); #expect(page.subviews.contains { $0 is Ask } && lit == [3]); page.dismiss(); #expect(lit == [2])
    }
}
