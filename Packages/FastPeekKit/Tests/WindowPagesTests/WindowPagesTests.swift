import AppKit
@testable import Core
import Fixture
import Kit
import Testing
@testable import WindowPages

/// 照读屏软件念的名字点一下。藏起来的不算
@discardableResult func press(_ name: String, in v: NSView) -> Bool {
    if v.isHidden { return false }
    if v.isAccessibilityElement(), v.accessibilityLabel()?.hasPrefix(name) == true, v.accessibilityPerformPress() { return true }
    return v.subviews.contains { press(name, in: $0) }
}
func all<V: NSView>(_ t: V.Type, in v: NSView) -> [V] { ((v as? V).map { [$0] } ?? []) + v.subviews.flatMap { all(t, in: $0) } }
/// 画面上看得见的每一行字，和末尾截掉了没有
private func written(_ v: NSView) -> [(text: String, isCut: Bool)] {
    func runs(_ l: CALayer) -> [(String, Bool)] {
        if l.isHidden || l.delegate is NSView { return [] }
        guard l is TextLine else { return (l.sublayers ?? []).flatMap(runs) }
        let all = (Swift.Mirror(reflecting: l).children.first { $0.label == "runs" }?.value as? [TextLine.Run] ?? []).map { ($0.text, !$0.text.isEmpty && ($0.text as NSString).size(withAttributes: [.font: $0.font]).width > $0.limit) }
        return [(all.map { $0.1 ? $0.0 + "…" : $0.0 }.joined(), all.contains { $0.1 })]
    }
    return v.isHidden ? [] : (v.layer?.sublayers ?? []).flatMap(runs) + v.subviews.flatMap(written)
}
/// 看得见的每一行字，放不下截掉了的末尾是“…”
func words(_ v: NSView) -> [String] { written(v).map(\.text) }
/// 放不下、截掉了的
func cut(_ v: NSView) -> [String] { written(v).filter(\.isCut).map(\.text) }
/// 在问一句的那张卡片上点一下
@discardableResult func answer(_ name: String, in p: NSView) -> Bool { all(Ask.self, in: p).first.map { press(name, in: $0) } ?? false }
/// 一行后面的红垃圾桶
func trash(_ p: NSView) -> [IconButton] { all(IconButton.self, in: p).filter { $0.accessibilityLabel()?.hasPrefix("删除") == true } }
/// 没有压测记录的一份
let noStress = StressLog(folder: URL(filePath: "/dev/null/x"))
/// 搭好一页，和大窗口一样叫
func page(_ page: WindowPage, _ feed: Feed, _ store: SettingsStore, _ agent: AgentLink = AgentLink(showing: AgentState()), _ update: UpdateLink = UpdateLink(showing: UpdateState())) throws -> SettingsPane {
    let p = try #require(settingsPage(page, feed: feed, ink: .light, store: store, agent: agent, update: update, stress: noStress, history: { History(path: "/dev/null/x", readOnly: true) }) as? SettingsPane); p.refresh(feed); return p
}
/// 一行设置哪里没摆好：控件出了界，字压着控件。摆好了的是空
func squeezed(_ r: SettingRow) -> String? {
    guard let c = r.subviews.first(where: { !($0 is Voice) && !($0 is Glyph) && !$0.isHidden })?.frame else { return nil }
    if c.minX < -0.01 || c.maxX > r.bounds.width + 0.01 || c.maxY > r.bounds.height + 0.01 { return "控件出界 \(c)" }
    return r.layer!.sublayers!.compactMap { ($0 as? TextLine)?.frame }.first { $0.width > 4 && $0.insetBy(dx: -8, dy: 0).intersects(c) }.map { "字 \($0) 压着控件 \(c)" }
}
nonisolated let settingPages: [WindowPage] = [.general, .display, .reads, .keys, .alerts, .clock, .me, .about, .stress]

/// 读屏软件听得到的：看得见的每一块的名字、值、说明
func heard(_ v: NSView) -> [String] {
    if v.isHidden { return [] }; let own = v.isAccessibilityElement() ? [v.accessibilityLabel(), v.accessibilityValue() as? String, v.accessibilityHelp()].compactMap { $0 }.filter { !$0.isEmpty } : []
    return own + v.subviews.flatMap(heard)
}

/// 放进一个不上屏的窗口，格子里才打得了字。窗口要有人留着
func host(_ p: NSView) -> NSWindow { let w = NSWindow(contentRect: p.frame, styleMask: .borderless, backing: .buffered, defer: true); w.isReleasedWhenClosed = false; w.contentView = p; return w }
/// 在弹窗里按一个键
func hit(_ v: Kit.Reader, _ c: UInt16, _ m: NSEvent.ModifierFlags = []) { v.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: c)!) }
/// 测试里替系统说一声“键盘导航开着”，做完还原
func withKeys(_ f: () throws -> Void) rethrows {
    let on: @convention(block) (AnyObject) -> Bool = { _ in true }; _ = NSApplication.shared; let m = class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.isFullKeyboardAccessEnabled))!, was = method_setImplementation(m, imp_implementationWithBlock(on)); defer { method_setImplementation(m, was) }; try f()
}
/// 一行字写的什么
func read(_ l: TextLine) -> String { (Swift.Mirror(reflecting: l).children.first { $0.label == "runs" }?.value as? [TextLine.Run] ?? []).map(\.text).joined() }
/// 清单里的一版，写了 n 条，都没归类
func many(_ n: Int, _ version: String = "0.2.0") -> UpdateState.Found { .init(version: version, build: "2", notes: (1...n).map { "第 \($0) 条" }.joined(separator: "\n"), bytes: 2.1e6) }
/// 点进这一格，把原来的全换成 t，还没离开
func type(_ t: String, _ e: Entry) throws {
    e.focus(); let v = try #require(e.window?.fieldEditor(false, for: nil) as? NSTextView); v.selectAll(nil); v.insertText(t, replacementRange: NSRange(location: NSNotFound, length: 0)); #expect(e.isEditing)
}

@Suite struct 设置页 {
    let store = SettingsStore(inMemory: Settings()), feed = Fixture.idle.feed()

    @Test(arguments: settingPages) func 只有图标的按钮停上去都有名字(_ one: WindowPage) throws {
        store.edit { $0.cities = ["Asia/Tokyo", "Europe/Paris"].map { City($0) } }; let p = try page(one, feed, store), bare = all(Press.self, in: p).filter { !$0.isHiddenOrHasHiddenAncestor && !all(Glyph.self, in: $0).isEmpty && words($0).isEmpty }
        #expect(bare.filter { $0.tipText == nil }.map { $0.accessibilityLabel() ?? "未命名" } == []); if one == .clock { #expect(bare.contains { $0.tipText == "显示城市列表" }) }
    }
    /// 关掉一类：它自己那几行还在，只是变淡、点不动，旁边说一声为什么
    @Test func 关掉一类_它那几行点不动() throws {
        let p = ReadsPane(feed: feed, ink: .light, store: store), card = try choice("网卡", p), why = "已停用，启用后生效", mine = try #require(sequence(first: card as NSView, next: \.superview).first { $0 is SettingSection })
        func alive() -> Int { all(Press.self, in: mine).count { $0.isAccessibilityEnabled() } }; let was = alive(), high = p.list.frame.height; #expect(was >= 4 && !words(p).contains(why))
        #expect(press("网络", in: p) && store.value.off == [.network] && words(mine).contains(why) && alive() == 0 && !press("网卡", in: p))
        // 别处改了设置，这里也跟着变
        store.edit { $0.off = []; $0.ping = .custom }; #expect(alive() == was && !words(p).contains(why) && p.list.frame.height > high)
    }
    /// 几样选一样的都是下拉：挑哪个就写哪个
    @Test(arguments: [WindowPage.general, .display, .reads, .alerts, .clock]) func 下拉挑哪个就写哪个(_ one: WindowPage) throws {
        store.edit { $0.islandOn = true; $0.ballOn = true; $0.cities = [City("Asia/Tokyo"), City("Europe/London")]; $0.watches = [Watch(.cpu, above: true, 90, minutes: 3)] }
        let p = try page(one, feed, store), list = all(Choice.self, in: p); defer { p.leave() }; #expect(list.count >= 2)
        for c in list where c.accessibilityLabel() != "灵动岛停靠位置" || !NSScreen.screens.isEmpty { for (i, x) in c.picks.enumerated() { c.take(i); #expect(c.accessibilityValue() as? String == x.title, "\(c.accessibilityLabel() ?? "")") } }
    }
    private func choice(_ name: String, _ p: NSView) throws -> Choice { try #require(all(Choice.self, in: p).first { $0.accessibilityLabel() == name }) }
    /// 选过的网卡拔了：单子上还是它，不能写成“正在用的那个”
    @Test func 选过的网卡没插着() throws {
        store.edit { $0.interface = "en99" }; let p = ReadsPane(feed: feed, ink: .light, store: store), c = try choice("网卡", p), says = { words(p).contains("有线网络未连接，无法读取网速") }
        #expect(c.accessibilityValue() as? String == "en99，未连接" && says()); #expect(c.picks.last?.title == "en99，未连接")
        // 插上了会读到它，那时再问一遍有哪些网卡。没变就不问
        var times = 0; p.onSync { _ in times += 1 }; p.refresh(feed); let was = times; var s = feed.now; s.time += 1; s.network.interface = "en99"; feed.push(s); for _ in 0..<2 { p.refresh(feed) }; #expect(times == was + 1)
        store.edit { $0.interface = nil }; #expect(c.accessibilityValue() as? String == "自动选择" && !says() && !c.picks.contains { $0.title.contains("未连接") })
    }
    @Test func 选过的盘没插着() throws {
        func plug(_ names: [String]) { var s = feed.now; s.time += 1; s.disk.volumes = names.enumerated().map { .init(name: $1, path: $0 == 0 ? "/" : "/Volumes/" + $1, total: 1e12, free: 3e11) }; feed.push(s) }
        store.edit { $0.disk = "/Volumes/备份 盘" }; plug([]); let p = ReadsPane(feed: feed, ink: .light, store: store), c = try choice("显示的磁盘", p); func now() -> String { c.accessibilityValue() as? String ?? "" }
        let gone = { words(p).contains("外接盘未连接，暂时显示系统盘") }; p.refresh(feed); #expect(now() == "备份 盘" && !gone(), "盘还没读到，先不下结论")
        plug(["Macintosh HD", "相机"]); p.refresh(feed); #expect(now() == "备份 盘，未连接" && gone() && c.picks.map(\.title) == ["系统盘", "相机", "备份 盘，未连接"])
        plug(["Macintosh HD", "相机", "备份 盘"]); p.refresh(feed); #expect(now() == "备份 盘" && !gone() && c.picks.count == 3); store.edit { $0.disk = "/Volumes/相机" }; #expect(now() == "相机" && !gone())
    }
    /// 单子点开着时拔掉一块：点的是哪块就得是哪块，不能照第几个去新名单里找
    @Test func 单子开着时拔掉一块盘() throws {
        func plug(_ names: [String]) { var s = feed.now; s.time += 1; s.disk.volumes = names.enumerated().map { .init(name: $1, path: $0 == 0 ? "/" : "/Volumes/" + $1, total: 1e12, free: 3e11) }; feed.push(s) }
        plug(["Macintosh HD", "相机", "备份 盘"]); let p = ReadsPane(feed: feed, ink: .light, store: store), c = try choice("显示的磁盘", p); c.onOpen?(); #expect(c.picks.map(\.title) == ["系统盘", "相机", "备份 盘"])
        plug(["Macintosh HD", "备份 盘"]); p.refresh(feed); c.choose(1); #expect(store.value.disk == "/Volumes/相机"); c.take(1); #expect(store.value.disk == "/Volumes/备份 盘")
    }
    /// 说明先在控件左边折行，三行还写不下，控件才换到字的下面；写得下就还在右边
    @Test func 说明再长也写得全() {
        let row = SettingRow("放哪几样", "宽度随内容增减", Box(CGRect(x: 0, y: 0, width: 480, height: 26)), ink: .light); #expect(row.frame.height == 52 && row.subviews[0].frame.maxX == 626)
        let long = "说明写得特别长的时候，放在控件左边那一小块里，折成三行也写不完，后面的就都看不见了"; row.note = Remark(long); #expect(row.subviews[0].frame.minX == 146, "还没重新摆，控件不动"); #expect(cut(row).first?.hasPrefix("说明") == true, "字也不能写到控件底下去")
        row.lay(); #expect(row.frame.height == 87 && row.subviews[0].frame.minX == 0 && words(row).contains(long))
        let some = "说明稍微长一点，在左边折成两行"; row.note = Remark(some); row.lay(); #expect(row.frame.height == 69 && row.subviews[0].frame.maxX == 626 && cut(row).isEmpty && words(row).dropFirst().joined() == some)
        row.note = Remark("短的"); row.lay(); #expect(row.frame.height == 52 && row.subviews[0].frame.maxX == 626); row.note = Remark(""); row.lay(); #expect(row.frame.height == 44)
    }
    @Test func 页关了就不再跟着设置变() {
        weak var gone: ReadsPane?
        autoreleasepool { let p = ReadsPane(feed: feed, ink: .light, store: store); gone = p }
        #expect(gone == nil); store.edit { $0.off = [.cpu] }
    }
    /// 设置里没有点进去的二级页：每个按钮、开关点一下，这一块还在原处。会弹存文件的窗、碰剪贴板（本机页每一行点了就复制）、真的去读去压的不点，“检查全部读数”那几个是整个程序一份，别处测
    @Test(arguments: settingPages) func 点哪个按钮都不换掉整页(_ one: WindowPage) throws {
        let was = SelfPane.visit; defer { SelfPane.visit = was }; SelfPane.visit = { _ in }      // 关于页的网址不真打开
        let out = ["导出", "导入", "拷贝", "复制", "检查", "重新检查", "查看全部", "收起", "开始", "重新测试"]
        func open() throws -> (SettingsPane, [NSView]) {
            let s = SettingsStore(inMemory: Settings()); s.edit { $0.cities = [City("Asia/Tokyo"), City("Europe/London")]; $0.watches = [Watch(.cpu, above: true, 90, minutes: 3)]; $0.islandOn = true; $0.ballOn = true }; let p = try page(one, feed, s)
            return (p, all(NSView.self, in: p).filter { v in (v is Press || v is Switch) && !(v is Choice) && !v.isHiddenOrHasHiddenAncestor && v.isAccessibilityElement() && v.accessibilityHelp() != "点击复制" && !out.contains { v.accessibilityLabel()?.hasPrefix($0) == true } })
        }
        let (first, some) = try open(); first.leave(); var hit = 0
        for i in some.indices {
            let (p, b) = try open(), v = b[i], name = v.accessibilityLabel() ?? "", mine = sequence(first: v, next: \.superview).first { $0 is SettingSection }, was = all(SettingSection.self, in: p)
            if v.accessibilityPerformPress() { hit += 1 }
            #expect(words(p.head).first == one.name && was.allSatisfy { $0.isDescendant(of: p) } && mine?.isHiddenOrHasHiddenAncestor != true && was.first?.isHiddenOrHasHiddenAncestor != true, "\(name)"); p.leave()
        }
        #expect(hit > 0 || some.isEmpty, "一个都没点着")
    }
    /// 换一次页就建一页，漏一块就越用越大
    @Test(arguments: settingPages) func 页关了都放掉(_ one: WindowPage) throws {
        let left = NSHashTable<NSView>.weakObjects(), agent = AgentLink(showing: AgentState()); store.edit { $0.cities = [City("Asia/Tokyo")]; $0.watches = [Watch(.cpu, above: true, 90, minutes: 3)]; $0.icon = .custom; $0.islandOn = true; $0.ballOn = true }
        try autoreleasepool {
            let p = try page(one, feed, store, agent)
            // 会另搭东西的都来一遍：问一句的卡片、点两下才算的按钮、展开的自定义图标、底下冒出来的一句话，还有设置变一次
            for name in ["删除提醒“", "恢复默认", "编辑", "删除东京"] { press(name, in: p) }; p.ask(by: p, "删不删", "删了找不回来", button: "删") {}; #expect(answer("取消", in: p) && all(Ask.self, in: p).isEmpty); p.say("一句话", button: "点") {}
            store.edit { $0.paused = true; $0.cities.append(City("Europe/London")); $0.watches.append(Watch(.gpu, above: true, 90, minutes: 3)) }; p.refresh(feed)
            all(NSView.self, in: p).forEach(left.add); #expect(left.count > 10); p.leave()
        }
        #expect(left.allObjects.isEmpty, "\(Set(left.allObjects.map { "\(type(of: $0))" }))"); #expect(agent.onChange == nil)
    }
    @Test func 点一列换一档() {
        let p = ReadsPane(feed: feed, ink: .light, store: store)
        #expect(press("实时", in: p) && store.value.pace == .live); store.edit { $0.paused = true }; #expect(!press("标准", in: p) && store.value.pace == .live, "停着的时候点不动")
    }
    /// CPU 要隔一会儿看两眼才算得出，所以这一页要每秒叫一次
    @Test func 自己占多少_看第二眼就有CPU() throws {
        let p = ReadsPane(feed: feed, ink: .light, store: store), own = try #require(all(OwnUse.self, in: p).first); #expect(p.needs.contains(.basics)); own.find = { getpid() }
        func said() -> [String] { (own.accessibilityValue() as? String ?? "").components(separatedBy: "，") }
        p.refresh(feed); #expect(said()[1] == "CPU —" && said()[0] != "内存 —"); p.refresh(feed); #expect(said()[1].hasSuffix("%"))
        // 常驻程序重开过，又从头看两眼
        own.find = { getppid() }; p.refresh(feed); #expect(said()[1] == "CPU —"); own.find = { nil }; p.refresh(feed); #expect(said()[0] == "内存 —" && said()[1] == "CPU —")
    }
    @Test func 自己占多少读得出来() throws {
        let me = try #require(OwnUse.usage(getpid())); #expect(me.memory > 1e6 && me.cpu > 0 && me.cpu < 3600 && OwnUse.usage(0) == nil)
    }
}

@Suite struct 快捷键页 {
    let store = SettingsStore(inMemory: Settings()), agent = AgentLink(showing: AgentState())
    private func pane(free: Bool = true) -> (KeysPane, () -> [String]) {
        var asked: [String] = []; agent.onAsk = { asked.append($0.rawValue) }
        let p = KeysPane(feed: Fixture.idle.feed(), ink: .light, store: store, agent: agent); p.isFree = { _ in free }; return (p, { asked })
    }
    private func note(_ p: KeysPane, _ a: HotKey.Action) -> String { all(SettingRow.self, in: p).first { all(KeyCap.self, in: $0).contains { all(Press.self, in: $0).contains { $0.accessibilityLabel()?.hasPrefix(a.name) == true } } }?.note.text ?? "没找到这一行" }

    @Test func 录一个新的() {
        let (p, asked) = pane(); p.begin(.panel); #expect(asked() == ["freeKeys"])
        p.press(HotKey(49, .option, "空格")); #expect(store.value.keys["panel"]?.signs == ["⌥", "Space"] && asked() == ["freeKeys", "useKeys"])
        #expect(press("移除“面板”的快捷键", in: p) && store.value.keys.isEmpty)
    }
    @Test func 录不进去要说为什么() {
        let (p, asked) = pane(); store.edit { $0.keys["procs"] = HotKey(35, [.option, .command], "P") }; p.begin(.history)
        p.press(HotKey(35, [.option, .command], "P")); #expect(note(p, .history).contains("进程")); p.press(nil); #expect(note(p, .history).contains("⌘"))
        #expect(store.value.keys["history"] == nil && asked() == ["freeKeys"]); p.leave(); #expect(asked() == ["freeKeys", "useKeys"] && note(p, .history) == "")
        let (q, _) = pane(free: false); q.begin(.cpu); q.press(HotKey(8, .command, "C")); #expect(store.value.keys["cpu"] == nil && note(q, .cpu).contains("其他软件"))
    }
    @Test func 从一格换到另一格不用来回登记() { let (p, asked) = pane(); p.begin(.panel); p.begin(.cpu); #expect(asked() == ["freeKeys"]); p.leave() }
    @Test func 设好以后被抢了也说() {
        let (p, _) = pane(); store.edit { $0.keys["disk"] = HotKey(2, .command, "D") }; agent.set { $0.refused = ["disk", "gpu"] }
        #expect(note(p, .disk).contains("其他软件") && note(p, .gpu) == "")
    }
}

@Suite struct 提醒页 {
    let store = SettingsStore(inMemory: Settings())
    @Test func 数在句子里改() throws {
        let p = AlertsPane(feed: Fixture.idle.feed(), ink: .light, store: store, agent: AgentLink(showing: AgentState()))
        let e = try #require(all(SmallNumber.self, in: p).first), high = p.list.frame.height; e.text = "80"; e.finish(); #expect(store.value[.disk] == 80 && store.value.alertLimits.count == 1)
        // 填得不对改回来，太大的按最大的算，下面说一声改成了多少；再填对了就收起来
        e.text = "好多"; e.finish(); #expect(e.text == "80" && store.value[.disk] == 80); e.text = "123456"; e.finish(); #expect(store.value[.disk] == AlertLimit.disk.range.upperBound)
        func told() -> Bool { words(p).contains { $0.hasPrefix("可填 ") } }; #expect(told() && p.list.frame.height > high); e.text = "80"; e.finish(); #expect(!told() && p.list.frame.height == high)
        #expect(press("电量充足", in: p) && store.value.alertsOff == ["moved"])
    }
    /// 句子里填数的小框：长了跟着变宽，写得全；上下键一次一个
    @Test func 填数的小框() {
        var got = 5.0, bad = "还没说"; let e = SmallNumber("数值", 5, 1...120000, ink: .light) { got = $0 }; e.onBad = { bad = $0 }; #expect(e.frame.size == NSSize(width: 44, height: 24))
        e.text = "99999"; e.finish(); #expect(got == 99999 && bad.isEmpty && e.frame.width > 44 && words(e) == ["99999"]); #expect(e.onKey?(.up) == true && got == 100000 && words(e) == ["100000"]); #expect(e.onKey?(.down) == true && got == 99999)
        e.text = "0"; e.finish(); #expect(got == 1 && bad == "可填 1 至 120000，已改为 1" && e.text == "1" && e.frame.width == 44)
    }
    /// 点了就删，不问；底下说一声删了哪条，能放回原来的地方
    @Test func 自己加和删() throws {
        let p = AlertsPane(feed: Fixture.idle.feed(), ink: .light, store: store, agent: AgentLink(showing: AgentState()))
        #expect(press("添加", in: p) && press("添加", in: p) && store.value.watches.count == 2)
        let n = all(SmallNumber.self, in: p); #expect(n.count == 10); n[8].text = "66"; n[8].finish(); #expect(store.value.watches.map(\.value) == [80, 66])
        #expect(press("删除提醒“GPU 温度高于 80°”", in: p) && store.value.watches.map(\.value) == [66] && all(Ask.self, in: p).isEmpty && words(p).contains("已删除“GPU 温度高于 80°”"))
        #expect(press("撤销", in: p) && store.value.watches.map(\.value) == [80, 66]); #expect(press("删除提醒“", in: p) && press("删除提醒“", in: p) && store.value.watches.isEmpty); #expect(press("撤销", in: p) && store.value.watches.map(\.value) == [66])
    }
    /// 红垃圾桶：不停上去也红。图标的右边和上面开关的右边对齐，伸出去的那一截也点得到；改了条件，读屏软件念的跟着变
    @Test func 删除的垃圾桶() throws {
        store.edit { $0.watches = [Watch(.gpuTemperature, above: true, 80, minutes: 3), Watch(.download, above: false, 50, minutes: 1)] }
        let p = AlertsPane(feed: feed, ink: .light, store: store, agent: agent), desk = Box(WindowPane.width, 1600); desk.addSubview(p); p.setFrameSize(desk.frame.size); let b = trash(p); try #require(b.count == 2)
        #expect(b.map { $0.accessibilityLabel() } == ["删除提醒“GPU 温度高于 80°”", "删除提醒“下载低于 50 MB/s”"] && b.allSatisfy { $0.tipText == "删除" && $0.frame.size == NSSize(width: 28, height: 28) })
        let edge = try #require(all(Switch.self, in: p).first); for x in b { #expect(x.convert(x.bounds, to: p).maxX - edge.convert(edge.bounds, to: p).maxX == 8); for at in [1, 14, 27.0] { #expect(p.hitTest(x.convert(CGPoint(x: at, y: 14), to: desk))?.isDescendant(of: x) == true, "从左数第 \(at) 点") } }
        store.edit { $0.watches[0].value = 66; $0.watches[0].above = false }; #expect(trash(p)[0].accessibilityLabel() == "删除提醒“GPU 温度低于 66°”")
        let sign = all(Glyph.self, in: b[0])[0], other = IconButton(.kill, "强制退出", red: true, ink: .light), plain = all(Glyph.self, in: other)[0]; #expect(sign.color == Ink.light.hot && plain.color == Ink.light.ink2, "别处的红按钮照旧，停上去才红")
        for x in [b[0], other] { x.over(true) }; #expect(sign.color == Ink.light.hot && plain.color == Ink.light.hot); for x in [b[0], other] { x.over(false) }; #expect(sign.color == Ink.light.hot && plain.color == Ink.light.ink2)
    }
    /// 每一格记着自己是第几条，条数一变就对不上：先收下正填着的，再删、再加
    @Test func 正填着时删别的_加一条() throws {
        var sent: [Settings] = []; let store = SettingsStore(inMemory: Settings()) { t, _ in sent += [SettingsStore.decode(t)].compactMap { $0 } }
        store.edit { $0.watches = [Watch(.cpu, above: true, 10, minutes: 1), Watch(.gpu, above: true, 20, minutes: 2), Watch(.memory, above: true, 30, minutes: 3)] }
        let p = AlertsPane(feed: feed, ink: .light, store: store, agent: agent), w = host(p); func rows() -> Int { trash(p).count }
        try type("66", all(SmallNumber.self, in: p)[8]); #expect(press("删除提醒“", in: p))
        #expect(store.value.watches == [Watch(.gpu, above: true, 66, minutes: 2), Watch(.memory, above: true, 30, minutes: 3)] && rows() == 2 && sent.last == store.value)
        try type("44", all(SmallNumber.self, in: p)[8]); #expect(press("添加", in: p))
        #expect(store.value.watches.map(\.value) == [66, 44, 80] && rows() == 3 && sent.last == store.value); _ = w
    }
    /// 条数不是在这一页里变的：正填着的那条可能已经没了，填到一半的不要了，不能盖掉别的
    @Test func 正填着时条数从别处变了() throws {
        store.edit { $0.watches = [Watch(.cpu, above: true, 10, minutes: 1), Watch(.gpu, above: true, 20, minutes: 2), Watch(.memory, above: true, 30, minutes: 3)] }; let p = pane(), w = host(p)
        try type("66", all(SmallNumber.self, in: p)[8]); store.edit { $0.watches.removeFirst() }
        #expect(store.value.watches == [Watch(.gpu, above: true, 20, minutes: 2), Watch(.memory, above: true, 30, minutes: 3)] && all(Choice.self, in: p).count == 4); _ = w
    }
    /// 有人比这一页先听到（换语言要整页重搭），正填着的那格抢在换行以前就交了数。这时条数已经变了，哪条都不能动
    @Test func 正填着时条数变了_先被别人收了字() throws {
        let old = [Watch(.cpu, above: true, 10, minutes: 1), Watch(.gpu, above: true, 20, minutes: 2), Watch(.memory, above: true, 30, minutes: 3)]
        var w: NSWindow?; store.watch { _, _ in w?.makeFirstResponder(nil) }; store.edit { $0.watches = old }; let p = pane(); w = host(p)
        try type("66", all(SmallNumber.self, in: p)[8]); store.edit { $0.watches.removeFirst() }; #expect(store.value.watches == Array(old[1...]))
        try type("77", all(SmallNumber.self, in: p)[8]); store.edit { $0.watches.removeLast() }; #expect(store.value.watches == [old[1]])
    }
    @Test func 华氏填的存成摄氏() {
        Units.fahrenheit = true; defer { Units.fahrenheit = false }; store.edit { $0.watches = [Watch(.gpuTemperature, above: true, 80, minutes: 3)] }
        let p = AlertsPane(feed: Fixture.idle.feed(), ink: .light, store: store, agent: AgentLink(showing: AgentState())), e = all(SmallNumber.self, in: p)[6]
        #expect(e.text == "176"); e.text = "212"; e.finish(); #expect(store.value.watches[0].value == 100)
        store.edit { $0.watches = [Watch(.sensor, sensor: "TH0x", above: true, 60, minutes: 3)] }; #expect(e.text == "140"); e.text = "149"; e.finish(); #expect(store.value.watches[0].value == 65, "温度传感器也一样")
    }

    @Test func 华氏填过再换回摄氏_写得下() {
        Units.fahrenheit = true; defer { Units.fahrenheit = false }; store.edit { $0.fahrenheit = true; $0.watches = [Watch(.cpuTemperature, above: true, 95, minutes: 3)] }; let p = pane(), e = all(SmallNumber.self, in: p)[6]; e.text = "200"; e.finish()
        Units.fahrenheit = false; store.edit { $0.fahrenheit = false }; #expect(e.text == "93.3" && words(e) == ["93.3"]); e.finish(); #expect(abs(store.value.watches[0].value - 93.3) < 0.1)
    }
    /// 台式机没有电池，有的笔记本没有风扇：盯着它们也不会响
    @Test func 这台电脑没有的要说一声() {
        store.edit { $0.alertsOff = []; $0.watches = [Watch(.battery, above: false, 30, minutes: 3), Watch(.fan, above: true, 3000, minutes: 3), Watch(.cpu, above: true, 90, minutes: 3)] }; let f = Feed(), p = pane(f), battery = "这台电脑没有电池", fan = "这台电脑没有风扇，或无法读取"
        func says() -> [String] { words(p).filter { $0 == battery || $0 == fan } }; #expect(says().isEmpty, "还没读到第一份数"); var s = feed.now; f.push(s); p.refresh(f); #expect(says().isEmpty)
        s.battery = nil; f.push(s); p.refresh(f); #expect(says().isEmpty, "读数里没有，可能只是刚打开模块，还没读到"); f.machine.hasBattery = false; s.fans = []; f.push(s); p.refresh(f)
        #expect(says() == [battery, battery, fan], "“充得够了”也一样；“电量低”还管蓝牙设备，不说"); store.edit { $0.off = [.battery] }; #expect(says() == [fan] && words(p).contains("“电池”已停用，此提醒不生效"))
        s.cpu = CPU(); f.push(s); store.edit { $0.off = [.cpu] }; #expect(says() == [battery, battery, fan], "关了“CPU”也认得出")
    }

    private let agent = AgentLink(showing: AgentState()), feed = Fixture.idle.feed()
    private func pane(_ f: Feed? = nil) -> AlertsPane { AlertsPane(feed: f ?? feed, ink: .light, store: store, agent: agent) }
    private func what(_ p: AlertsPane, _ row: Int = 0) -> Choice { all(Choice.self, in: p).filter { $0.accessibilityLabel() == "读数" }[row] }
    /// 加上电压、电流、功率各一个
    private func rich() -> Feed { var s = feed.now; s.sensors += [("VP0R", "12V 供电", 12.4), ("ID0R", "电源输入", 1.6), ("PSTR", "整机", 31)].map { Sensor(id: $0, kind: .init(id: $0), name: $1, value: $2) }; feed.push(s); return feed }

    /// “预览提醒”和“提醒条件”在同一行，靠着左边那栏的右边；每条提醒那一行右头只有开关
    @Test(arguments: [Language.zh, .en]) func 预览提醒摆在标题那一行(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let p = pane(), w = host(p), b = try #require(all(PushButton.self, in: p).first { $0.text == L("预览提醒") }), s = try #require(b.superview as? SettingSection), r = b.frame
        #expect(r.maxX == SettingSection.side && r.height == 24 && r.midY == 24 && p.list.subviews.first === s, "\(r)")
        // 名字一行写完，不压着按钮；说明从按钮底边往下写，折行也不出那一栏
        let lines = (s.layer?.sublayers ?? []).compactMap { $0 as? TextLine }, title = try #require(lines.first); #expect(words(s).first == L("提醒条件") && cut(s).isEmpty && title.frame.maxX <= r.minX - 8, "\(title.frame.maxX) \(r.minX)")
        #expect(lines.count > 1 && lines.dropFirst().allSatisfy { $0.frame.minY >= r.maxY - 1 && $0.frame.maxX <= SettingSection.side + 0.5 }, "\(lines.map(\.frame)) \(r)"); #expect(p.hitTest(b.convert(CGPoint(x: 10, y: 12), to: p.superview)).map { $0.isDescendant(of: b) } == true, "点得到")
        #expect(all(PushButton.self, in: s) == [b], "过热那一行不再有按钮"); p.leave(); _ = w
    }
    /// 点了就请常驻程序弹一条。三处都看不到、系统通知又没允许，才说一声；有一处看得到就不说
    @Test func 没处可弹才提示() {
        var asked: [String] = []; agent.onAsk = { asked.append($0.rawValue) }; let says = "灵动岛、吸附球和菜单栏图标均不可见，请允许系统通知"
        func tried(_ change: (inout Settings) -> Void, cut: Bool = false, _ notices: AgentState.Access) -> Bool {
            store.edit { $0 = Settings(); change(&$0) }; agent.set { $0.iconCut = cut; $0.notices = notices }; asked = []; let p = pane(); defer { p.leave() }; #expect(!words(p).contains(says) && press("预览提醒", in: p) && asked == ["tryAlert"]); return words(p).contains(says)
        }
        #expect(!tried({ _ in }, .denied), "图标看得见，从图标那儿弹"); #expect(tried({ _ in }, cut: true, .denied) && tried({ _ in }, cut: true, .unasked)); #expect(!tried({ _ in }, cut: true, .allowed), "有系统通知")
        #expect(!tried({ $0.islandOn = true }, cut: true, .denied) && !tried({ $0.ballOn = true }, cut: true, .denied)); #expect(!tried({ $0.islandOn = true; $0.iconOn = false }, .denied))
    }
    @Test func 单子里每样都有_传感器跟在后面一组一组排() throws {
        store.edit { $0.watches = [Watch(.cpu, above: true, 90, minutes: 3)] }; let all = what(pane(rich())).picks, plain = all.filter(\.group.isEmpty), rest = all.filter { !$0.group.isEmpty }
        #expect(plain.map(\.title) == Watch.What.allCases.filter { $0 != .sensor }.map(\.name) && all.prefix(plain.count).elementsEqual(plain), "先是平铺的")
        #expect(rest.map(\.title) == feed.now.sensors.map(\.title)); #expect(rest.map(\.group).reduce(into: []) { if $0.last != $1 { $0.append($1) } } == ["温度", "电压", "电流", "功率"])
        store.edit { $0.off = [.temperature] }; #expect(what(pane(Feed())).picks.filter { !$0.group.isEmpty }.isEmpty, "一个都没读到，就不列")
    }
    @Test func 换成一个传感器再换回来() throws {
        store.edit { $0.watches = [Watch(.diskFree, above: false, 100, minutes: 7)] }; let p = pane(rich()), n = Watch.What.allCases.count - 1, at = { (id: String) in n + self.feed.now.sensors.firstIndex { $0.id == id }! }
        func pick(_ i: Int) throws { let c = what(p); #expect(c.picks.indices.contains(i)); c.take(i) }
        try pick(at("TH0x")); #expect(store.value.watches == [Watch(.sensor, sensor: "TH0x", above: true, 80, minutes: 7)] && what(p).accessibilityValue() as? String == "硬盘")
        // 电压、电流、功率：比现在多两成，不会一加上就响
        try pick(at("VP0R")); #expect(store.value.watches[0] == Watch(.sensor, sensor: "VP0R", above: true, 15, minutes: 7) && words(p).contains { $0.contains("V，连续") }); try pick(at("ID0R")); #expect(store.value.watches[0].value == 2 && words(p).contains { $0.contains("A，连续") })
        store.edit { $0.watches[0].value = 9 }; try pick(at("ID0R")); #expect(store.value.watches[0].value == 9, "还是这一个，填过的数留着")
        try pick(Watch.What.allCases.firstIndex(of: .battery)!); #expect(store.value.watches == [Watch(.battery, above: false, 30, minutes: 7)] && what(p).accessibilityValue() as? String == "电量")
    }
    /// 换了电脑、关了“没有名字的传感器”，原来选的就没有了
    @Test func 选的传感器不见了要说一声() {
        store.edit { $0.watches = [Watch(.sensor, sensor: "Tq9z", above: true, 80, minutes: 3), Watch(.sensor, sensor: "TH0x", above: true, 80, minutes: 3)] }
        let f = Feed(), p = pane(f), lost = "无法读取此传感器，此提醒不生效"; func name(_ i: Int) -> String? { what(p, i).accessibilityValue() as? String }
        #expect(name(0) == "传感器" && !words(p).contains(lost), "刚打开，还没读"); let high = p.list.frame.height; f.push(feed.now); p.refresh(f)
        #expect(name(0) == "Tq9z" && name(1) == "硬盘" && words(p).filter { $0 == lost }.count == 1 && p.list.frame.height == high + 28, "\(high) \(p.list.frame.height)")
        store.edit { $0.watches.removeFirst() }; #expect(!words(p).contains(lost))
    }
    @Test func 名字太长只截名字() {
        var s = feed.now; s.sensors = [Sensor(id: "TH0x", kind: .temperature, name: "名字特别特别长的传感器 With A Very Long Name", value: 40)]; feed.push(s); store.edit { $0.watches = [Watch(.sensor, sensor: "TH0x", above: true, 80, minutes: 3), Watch(.gpu, above: true, 80, minutes: 3)] }
        let p = pane(), a = what(p), b = what(p, 1), side = all(Choice.self, in: p).filter { $0.accessibilityLabel() == "条件" }[0], gap = side.convert(side.bounds, to: p).minX - a.convert(a.bounds, to: p).maxX
        #expect(gap >= -0.5 && gap < 12, "\(gap)"); #expect(a.tipText == s.sensors[0].name && b.tipText == nil)
    }
    @Test func 模块关着的说清楚_能点了打开() {
        store.edit { $0.off = [.network, .temperature]; $0.watches = [Watch(.latency, above: true, 200, minutes: 1), Watch(.sensor, sensor: "TH0x", above: true, 80, minutes: 3), Watch(.cpu, above: true, 80, minutes: 3)] }; let p = pane()
        func off(_ t: String) -> Int { words(p).filter { $0 == "“\(t)”已停用，此提醒不生效" }.count }
        #expect(off("网络") == 2 && off("温度和风扇") == 1, "断网、自己加的延迟；网络变了默认关着，不说"); store.edit { $0.alertsOff = [] }; #expect(off("网络") == 3)
        #expect(press("启用", in: p) && store.value.off == [.temperature] && off("网络") == 0); #expect(press("启用", in: p) && store.value.off.isEmpty && off("温度和风扇") == 0)
    }
    /// 公网 IP 默认点了才查，Wi‑Fi 名字要给“定位”，没满足时开着也不会响
    @Test func 网络变了还差什么() {
        var asked: [String] = []; agent.onAsk = { asked.append($0.rawValue) }; let p = pane(), ip = "公网 IP 为手动查询，无法发现变化；定时查询需连接外部网站", wifi = "读取 Wi‑Fi 名称需要“定位”权限"; func says() -> [String] { words(p).filter { [ip, wifi].contains($0) } }
        #expect(says().isEmpty, "默认关着，不说"); let high = p.list.frame.height; #expect(press("网络变化", in: p) && says() == [ip, wifi] && p.list.frame.height == high + 62)
        #expect(press("改为每天查询", in: p) && store.value.publicIP == .daily && says() == [wifi]); #expect(press("允许，读取 Wi‑Fi", in: p) && asked == ["location"] && says() == [wifi], "点了还要用户在系统的窗口里答应")
        agent.set { $0.location = .allowed }; #expect(says().isEmpty && p.list.frame.height == high); store.edit { $0.publicIP = .onTap }; #expect(says() == [ip]); store.edit { $0.publicIP = .hourly }; #expect(says().isEmpty)
    }
}

/// 每一页，中文英文、平时和样样都有的时候，各摆一遍
@Suite struct 摆得下 {
    /// 平时；三样都开着、东西多、名字长；关了几类、没有电池和风扇
    private static let kinds: [(String, (inout Settings) -> Void)] = [("常规", { _ in }), ("样样都有", {
        $0.islandOn = true; $0.ballOn = true; $0.islandWidth = .wide; $0.islandTheme = .light; $0.panelTheme = .dark; $0.ballForm.radius = 10; $0.icon = .custom; $0.iconParts = Settings.IconStyle.four.parts; $0.alertsOff = []; $0.ping = .custom; $0.perCoreCPU = true; $0.fahrenheit = true; $0.bits = true
        $0.cities = [City("America/Los_Angeles", name: "San Francisco Bay"), City("Asia/Kathmandu"), City("Pacific/Auckland", era: .japanese)]; $0.islandRest = [Rest(.time, town: .city(City("Asia/Kathmandu"))), Rest(.network)]; $0.ballRest = Rest(.time); $0.watches = [Watch(.gpuTemperature, above: true, 80, minutes: 3), Watch(.fan, above: true, 12000, minutes: 120), Watch(.sensor, sensor: "TH0x", above: false, 60, minutes: 3)]
        $0.keys = ["panel": HotKey(49, [.control, .option, .command], "空格")]
    }), ("缺这缺那", { $0.off = [.network, .temperature, .battery]; $0.alertsOff = []; $0.watches = [Watch(.latency, above: true, 200, minutes: 1), Watch(.battery, above: false, 30, minutes: 3), Watch(.fan, above: true, 3000, minutes: 3)]; $0.interface = "en99"; $0.disk = "/Volumes/备份 盘"; $0.paused = true; $0.update = .off; $0.iconOn = false; $0.islandOn = true })]

    @Test(arguments: settingPages, [Language.zh, .en]) func 字都写得全_谁也不压着谁(_ one: WindowPage, _ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }
        for (kind, change) in Self.kinds {
            let feed = Fixture.idle.feed(), store = SettingsStore(inMemory: Settings()), isPoor = kind == "缺这缺那"; Units.fahrenheit = kind == "样样都有"; defer { Units.fahrenheit = false }; store.edit(change)
            if isPoor { feed.machine.hasBattery = false; var s = feed.now; s.battery = nil; s.fans = []; feed.push(s) }; var a = AgentState(), u = UpdateState(); a.loginBlocked = isPoor; a.iconCut = true; a.notices = isPoor ? .denied : .allowed; if kind == "样样都有" { u.found = .init(version: "0.2.0", build: "2", notes: "<p>改了几处</p>", bytes: 1.6e6) } else if isPoor { u.trouble = .init("检查失败", "网络未连接，无法获取版本信息", .check) }
            let p = try page(one, feed, store, AgentLink(showing: a), UpdateLink(showing: u)); defer { p.leave() }; let own = ["备份", "en99", "Kathmandu", "Cloudflare 公共"], short = cut(p).filter { s in !own.contains { s.hasPrefix($0) } }; #expect(short.isEmpty, "\(kind)：\(short)，盘、网卡、城市的名字太长才截，停上去看全名")
            for r in all(SettingRow.self, in: p) where !sequence(first: r as NSView, next: \.superview).contains(where: \.isHidden) { if let bad = squeezed(r) { Issue.record("\(kind)：\(words(r).first ?? "") \(bad)") } }
            // 右边那一栏不短过左边那几句话，两块才不会叠上
            for s in all(SettingSection.self, in: p) where !s.isHidden { let side = (s.layer?.sublayers ?? []).compactMap { ($0 as? TextLine)?.frame.maxY }.max() ?? 0; #expect(side <= s.bounds.height, "\(kind)：\(words(s).first ?? "")") }
        }
    }
}

/// 说明、状态都是画上去的字，读屏软件自己看不见
@Suite struct 读屏软件听得到 {
    let store = SettingsStore(inMemory: Settings()), feed = Fixture.idle.feed()
    private func rows(_ v: NSView) -> [SettingRow] { v.isHidden ? [] : ((v as? SettingRow).map { [$0] } ?? []) + v.subviews.flatMap(rows) }

    @Test func 每行的说明_每页开头那句() throws {
        var a = AgentState(), u = UpdateState(); a.loginBlocked = true; a.refused = [HotKey.Action.panel.rawValue]; u.trouble = .init("检查失败", "网络未连接，无法获取版本信息", .check); u.found = .init(version: "0.2.0", build: "2", notes: "<p>改了几处</p>", bytes: 1.6e6)
        store.edit { $0.keys = [HotKey.Action.panel.rawValue: HotKey(49, .control, "空格")]; $0.interface = "en99" }; var notes = 0
        for page in WindowPage.allCases {
            guard settingPages.contains(page) else { continue }; let p = try WindowPagesTests.page(page, feed, store, AgentLink(showing: a), UpdateLink(showing: u)), all = heard(p); for r in rows(p) where !r.note.text.isEmpty { notes += 1; #expect(all.contains { $0.contains(r.note.text) }, "\(page)：\(r.note.text)") }
            #expect(all.contains { $0.hasPrefix(page.name) }, "\(page)"); p.leave()
        }
        #expect(notes > 25, "\(notes)")
    }
    /// 控件和这一行同名，或者自己起了名字，说明跟着它念；不同名的，这一行写的另念一遍，不然只听到“清空…”，不知道清空的是什么
    @Test func 说明变了跟着变() {
        let r = SettingRow("登录时打开", "", Switch("登录时打开", false, ink: .light) { _ in }, ink: .light); #expect(heard(r) == ["登录时打开"]); r.note = Remark("在系统设置里关着"); #expect(heard(r) == ["登录时打开", "在系统设置里关着"]); r.note = Remark(""); #expect(heard(r) == ["登录时打开"])
        let b = SettingRow("历史", "占 12 MB", PushButton("清空…", ink: .light), ink: .light); #expect(Set(heard(b)) == ["历史，占 12 MB", "清空…"]); b.replaceName("以前的"); b.note = Remark(""); #expect(Set(heard(b)) == ["以前的", "清空…"]); b.note = Remark("刚清空"); #expect(Set(heard(b)) == ["以前的，刚清空", "清空…"])
        b.replace(Switch("以前的", true, ink: .light) { _ in }); #expect(heard(b) == ["以前的", "刚清空"] && all(Voice.self, in: b).map(\.isHidden) == [true], "有控件替它说话，就不多占一站"); #expect(heard(SettingRow("名称", "一句说明", ink: .light)) == ["名称，一句说明"])
        #expect(heard(SettingRow("主题", "收起和展开时均生效", Switch("灵动岛主题", true, ink: .light) { _ in }, own: true, ink: .light)) == ["灵动岛主题", "收起和展开时均生效"])
        // 念字的那块不挡鼠标
        let c = SettingRow("历史", "占 12 MB", ink: .light); #expect(c.hitTest(NSPoint(x: 20, y: 20)) === c)
    }
    @Test func 提醒那几句() throws {
        store.edit { $0[.low] = 25; $0.watches = [Watch(.sensor, sensor: "没有这个", above: true, 80, minutes: 3)] }; let p = AlertsPane(feed: feed, ink: .light, store: store, agent: AgentLink(showing: AgentState())); p.refresh(feed); let says = heard(p)
        for t in ["剩余少于 50 GB", "电脑低于 25 %，蓝牙设备低于 15 %", "系统因温度过高开始降速", "无法读取此传感器，此提醒不生效"] { #expect(says.contains(t), "\(t)") }
        // 每一格都分得清填的是哪一个
        let names = all(NSTextField.self, in: p).compactMap { $0.accessibilityLabel() }; #expect(Set(names).count == names.count && names.contains("电量低，蓝牙设备"), "\(names)")
    }
}

/// 开着的那张勾选单
func ticks(_ p: NSView) -> NSView { all(Ticks.self, in: p).first ?? NSView() }

/// 两头的线都是真的。名字别处用不到，碰不到正开着的 FastPeek
@Suite final class 请常驻程序做事 {
    private let id = "fastpeek.test.\(UUID().uuidString)", store = SettingsStore(inMemory: Settings()), feed = Fixture.idle.feed(), lost = "FastPeek 后台程序未运行，无法执行"
    private let agent: AgentLink, update: UpdateLink
    private let folder = FileManager.default.temporaryDirectory.appending(path: "fastpeek-ask-\(UUID().uuidString)")
    init() { agent = AgentLink(owner: false, id: id); update = UpdateLink(owner: false, id: id); agent.patience = 0.2; update.patience = 0.2; try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { History.back.sync {}; try? FileManager.default.removeItem(at: folder) }

    private func more(_ path: String = "/dev/null/x") -> GeneralPane { GeneralPane(feed: feed, ink: .light, store: store, agent: agent, stress: noStress) { History(path: path, readOnly: true) } }
    /// 等到它说做不了。数的是看了几眼，不看钟：别的测试能把主线程一占好几秒
    private func isLost(_ p: NSView) async throws -> Bool { for _ in 0..<1000 where !words(p).contains(lost) { try await Task.sleep(for: .milliseconds(20)) }; return words(p).contains(lost) }
    private func login(_ p: NSView) -> Bool { all(Switch.self, in: p).first { $0.accessibilityLabel() == "登录时打开" }?.accessibilityValue() as? Int == 1 }

    @Test func 没在跑_都说做不了() async throws {
        for (name, p) in [("登录时打开", more()), ("检查更新", SelfPane(feed: feed, ink: .light, store: store, update: update))] { #expect(press(name, in: p) && !words(p).contains(lost)); #expect(try await isLost(p) && !login(p), "\(name)") }
        store.edit { $0.alertsOff = [] }
        for name in ["预览提醒", "允许，读取 Wi‑Fi", "允许系统通知"] { let p = AlertsPane(feed: feed, ink: .light, store: store, agent: agent); #expect(press(name, in: p) && !words(p).contains(lost)); #expect(try await isLost(p), "\(name)") }
    }
    /// 没删成就还是原来那句，不能一直“正在删除…”
    @Test func 没在跑_删历史也说得出来() async throws {
        let path = folder.appending(path: "h.sqlite").path; do { let h = History(path: path, readOnly: false); var s = Snapshot(); s.time = Date().addingTimeInterval(-86_400); s.cpu.user = 5; s.cpu.system = 1; h.add(s); h.flush() }
        let p = more(path); func note() -> String { all(SettingRow.self, in: p).map(\.note.text).first { $0.contains("记录始于") || $0.contains("正在删除") } ?? "" }
        let was = note(); #expect(was.contains("记录始于")); #expect(press("删除数据", in: p) && press("删除", in: ticks(p)) && answer("确认删除", in: p) && note() == "正在删除…" && !press("删除数据", in: p)); #expect(try await isLost(p) && note() == was); #expect(press("删除数据", in: p), "还能再点")
    }
    /// 它答了就不能说没在跑，没办成、什么都没变的也一样。电脑忙时回音要好几秒，所以多等
    @Test func 在跑_照它说的摆() async throws {
        agent.patience = 60; let there = AgentLink(owner: true, id: id); var asked: [AgentState.Ask] = [], works = true
        func answered(_ n: Int) async throws { for _ in 0..<1000 where asked.count < n { try await Task.sleep(for: .milliseconds(20)) }; #expect(await withCheckedContinuation { c in agent.look { c.resume(returning: $0) } }) }
        there.onAsk = { [weak there] a in asked.append(a); if works { there?.set { $0.login = a == .login } } }
        let p = more(); press("登录时打开", in: p); try await answered(1); #expect(asked == [.login] && login(p))
        works = false; press("登录时打开", in: p); try await answered(2); #expect(asked == [.login, .noLogin] && login(p) && !words(p).contains(lost))
    }
}

@Suite struct 世界时钟页 {
    /// 主时区那座会排到最前面，也不能拖。定在一座下面都没加的，这台电脑带到哪儿结果都一样
    let store = SettingsStore(inMemory: { var s = Settings(); s.homeCity = City("Asia/Shanghai"); return s }())
    private func names() -> [String] { store.value.cities.map { WorldClock.name($0) } }
    private func eras(_ p: ClockPane) -> [Choice] { all(Choice.self, in: p).filter { $0.accessibilityLabel()?.hasSuffix("的历法") == true } }
    @Test func 打字找城市回车加上() throws {
        let p = ClockPane(feed: Fixture.idle.feed(), ink: .light, store: store), e = try #require(all(Entry.self, in: p).first)
        for t in ["东京", "伦敦", "纽约"] { e.text = t; e.onChange?(t); #expect(e.onKey?(.enter) == true && e.text.isEmpty) }
        #expect(names() == ["东京", "伦敦", "纽约"])
        // 加过的不再列；Esc 先清字，空了才放手
        e.text = "东京"; e.onChange?("东京"); _ = e.onKey?(.enter); #expect(names().count == 3 && e.text == "东京")
        #expect(e.onKey?(.escape) == true && e.text.isEmpty); #expect(e.onKey?(.escape) == false); p.leave()
    }
    /// 一个字都没写，按向下先列常找的：离这里近的在前，加过的不列，一座只有一行；上下键挑着走
    @Test func 不会写也挑得到() throws {
        store.edit { $0.cities = [City("Asia/Tokyo")] }; let p = ClockPane(feed: Fixture.idle.feed(), ink: .light, store: store), e = try #require(all(Entry.self, in: p).first), none = p.paper.subviews.count
        #expect(e.onKey?(.down) == true && p.paper.subviews.count == none + 1); let box = p.paper.subviews.last!, list = all(Press.self, in: box).compactMap { $0.accessibilityLabel()?.components(separatedBy: "，")[0] }
        #expect(list.count > 20 && Set(list).count == list.count && !list.contains("东京") && list.contains("大阪")); #expect(e.onKey?(.down) == true && e.onKey?(.enter) == true && names() == ["东京", list[1]] && box.superview == nil)
        e.text = "没有这座城"; e.onChange?(e.text); #expect(words(box) == ["未找到，请尝试附近较大的城市"] && e.onKey?(.enter) == true && names().count == 2); p.leave()
    }
    @Test func 换顺序和删除() throws {
        store.edit { $0.cities = ["Asia/Tokyo", "Europe/London", "America/New_York"].map { City($0) } }
        let p = ClockPane(feed: Fixture.idle.feed(), ink: .light, store: store), grips = all(NSView.self, in: p).filter { $0.accessibilityRole() == .handle }
        #expect(grips.count == 3); let down = try #require(grips[0].accessibilityCustomActions()?.last?.handler); _ = down(); #expect(names() == ["伦敦", "东京", "纽约"])
        #expect(press("删除伦敦", in: p) && names() == ["东京", "纽约"] && words(p).contains("已删除伦敦") && all(Ask.self, in: p).isEmpty)
        // 删错了能放回去，还在原来那一行
        #expect(press("撤销", in: p) && names() == ["伦敦", "东京", "纽约"])
    }
    /// 左边的点、右边的垃圾桶都往卡片的边距里伸，也要点得到
    @Test func 伸到外面的把手和垃圾桶也点得到() {
        store.edit { $0.cities = [City("Asia/Tokyo"), City("Europe/London")] }; let p = ClockPane(feed: Fixture.idle.feed(), ink: .light, store: store), desk = Box(WindowPane.width, 900); desk.addSubview(p); p.setFrameSize(desk.frame.size)
        for g in all(NSView.self, in: p).filter({ $0.accessibilityRole() == .handle }) { for x in [1, g.bounds.midX, g.bounds.maxX - 1] { let hit = p.hitTest(g.convert(CGPoint(x: x, y: 14), to: desk))?.isDescendant(of: g) == true; #expect(hit, "从左数第 \(x) 点") } }
        #expect(trash(p).count == 2); for b in trash(p) { for x in [1, 14, 27.0] { #expect(p.hitTest(b.convert(CGPoint(x: x, y: 14), to: desk))?.isDescendant(of: b) == true, "垃圾桶从左数第 \(x) 点") } }
    }
    /// 点的左边和下面“加城市”那个框对齐，离名字 12；垃圾桶的图标和下面开关的右边对齐。只有一座城市时没有点，名字回到最左边
    @Test func 点和垃圾桶摆在哪() throws {
        store.edit { $0.cities = [City("Asia/Tokyo"), City("Europe/London")] }; let p = ClockPane(feed: Fixture.idle.feed(), ink: .light, store: store), box = try #require(all(Entry.self, in: p).first), left = box.convert(box.bounds, to: p).minX
        func row() -> NSView { trash(p)[0].superview! }; func starts() -> [CGFloat] { /* 每行字左边自己留了 2 点 */ (row().layer?.sublayers ?? []).filter { $0 is TextLine && $0.frame.width > 4 }.map { row().convert($0.frame, to: p).minX + 2 }.sorted() }
        let grip = try #require(all(NSView.self, in: row()).first { $0.accessibilityRole() == .handle }), dots = all(Glyph.self, in: grip)[0].convert(CGRect(x: 14 * 9 / 24 - 0.8, y: 0, width: 14 * 6 / 24 + 1.6, height: 14), to: p), two = starts()
        #expect(abs(dots.minX - left) < 1 && abs(two[0] - dots.maxX - 12) < 1.5, "点从 \(dots.minX) 到 \(dots.maxX)，框从 \(left)，名字从 \(two[0])"); let edge = try #require(all(Switch.self, in: p).first); #expect(trash(p).allSatisfy { $0.convert($0.bounds, to: p).maxX - edge.convert(edge.bounds, to: p).maxX == 8 && $0.tipText == "删除" })
        #expect(press("删除伦敦", in: p) && names() == ["东京"] && grip.isHidden); let one = starts(); #expect(one.count == two.count && zip(one, two).allSatisfy { $1 - $0 == 18 } && abs(one[0] - left) < 1, "\(one) \(two)")
    }
    /// 停在一行上只有点变深，停在点上再深一档；行上不垫底
    @Test func 停上去只有点变深() throws {
        store.edit { $0.cities = [City("Asia/Tokyo"), City("Europe/London")] }; let p = ClockPane(feed: Fixture.idle.feed(), ink: .light, store: store), row = try #require(trash(p)[0].superview), grip = try #require(all(Press.self, in: row).first { $0.accessibilityRole() == .handle }), dots = all(Glyph.self, in: grip)[0], i = Ink.light
        func see() -> [CALayer] { (row.layer?.sublayers ?? []).filter { !$0.isHidden && $0.opacity > 0 && $0.backgroundColor != nil } }; let e = NSEvent(), none = see().count; #expect(dots.color == i.tick2); row.mouseEntered(with: e); #expect(dots.color == i.ink2 && see().count == none)
        grip.over(true); #expect(dots.color == i.ink); grip.over(false); #expect(dots.color == i.ink2); row.mouseExited(with: e); #expect(dots.color == i.tick2)
    }
    @Test func 名字写得全_换历法右边不跑() throws {
        let long = "San Francisco Bay"; store.edit { $0.cities = [City("America/Los_Angeles", name: long), City("Asia/Tokyo")] }; let p = ClockPane(feed: Fixture.idle.feed(), ink: .light, store: store)
        #expect(words(p).contains(long) && cut(p).isEmpty); let right = eras(p)[0].frame.maxX
        for e in City.Era.allCases { store.edit { $0.cities[0].era = e }; #expect(eras(p).map(\.frame.maxX) == [right, right], "\(e)") }
        for r in eras(p).compactMap(\.superview) { let t = (r.layer?.sublayers ?? []).filter { $0 is TextLine && $0.frame.width > 4 }.map(\.frame).sorted { $0.minX < $1.minX }; for (a, b) in zip(t, t.dropFirst()) { #expect(a.maxX <= b.minX + 4, "\(a) \(b)") } }
    }
    /// 佛历、日本历的月和日跟公历一样，要连年份一起写，才看得出选了什么。挑时差写出来最长的时区，名字那一列撑到最宽，昨天、今天、明天都看一遍
    @Test(arguments: [Language.zh, .en]) func 每种历法写出来都不一样_也写得全(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let feed = Fixture.idle.feed(), t = feed.clock
        func long(_ id: String) -> Double { [WorldClock.gap(TimeZone(identifier: id)!, at: t)].column(Fonts.text(Size.note), least: 0, gap: 0) }; let zone = TimeZone.knownTimeZoneIdentifiers.max { long($0) < long($1) }!
        store.edit { $0.cities = City.Era.allCases.map { City(zone, name: "名字特别特别特别长的一座城市 \($0.rawValue)", era: $0) } }
        let p = ClockPane(feed: feed, ink: .light, store: store), rows = all(NSView.self, in: p).filter { $0.accessibilityRole() == .handle }.compactMap(\.superview); try #require(rows.count == 6)
        for h in stride(from: 0.0, to: 24, by: 3) {
            feed.turn(to: t + h * 3600); p.refresh(feed); let notes = rows.map { r in words(r).dropLast(r.subviews.flatMap(words).count).dropFirst(2).joined(separator: "，") }
            #expect(Set(notes).count == 6 && !notes.contains { $0.contains("…") } && notes[4].contains("2569") && notes[5].contains(l == .zh ? "令和 8 年" : "8 Reiwa"), "\(zone) \(notes)")
        }
    }
    /// 开了“显示秒”，这一页要采集对着每个整秒叫它，叫一次走一秒；没开就写到分
    @Test func 写着秒就每秒走() {
        store.edit { $0.cities = [City("Asia/Tokyo")]; $0.hours = .h24; $0.clockSeconds = true }; let feed = Fixture.idle.feed(), p = ClockPane(feed: feed, ink: .light, store: store), t = feed.clock, z = TimeZone(identifier: "Asia/Tokyo")!
        #expect(p.needs == [.seconds]); func has(_ t: Date, _ seconds: Bool) -> Bool { words(p).contains(WorldClock.time(t, z, .h24, seconds: seconds)) }
        for i in 1...3 { feed.turn(to: t + Double(i)); p.refresh(feed); #expect(has(t + Double(i), true) && !has(t + Double(i - 1), true), "\(i) \(words(p))") }
        store.edit { $0.clockSeconds = false }; #expect(has(feed.clock, false)); p.leave()
    }
    /// 加过城市，才告诉人还能放到图标、岛和球上；点“前往”去的是正开着的那一样
    @Test func 前往显示页() throws {
        let p = ClockPane(feed: Fixture.idle.feed(), ink: .light, store: store), e = try #require(all(Entry.self, in: p).first), say = "可在“显示”中设为平时显示"; var went: [(WindowPage, WindowPane.Spot)] = []; p.onGo = { went.append(($0, $1)) }
        // 一座都没有时框在正中间，不说这句
        func mid() -> CGFloat { e.convert(e.bounds, to: p.list).midX }; let left = mid(); #expect(e.frame.width == 200 && words(p).contains("未添加城市") && !words(p).contains(say) && !press("前往", in: p))
        store.edit { $0.cities = [City("Asia/Tokyo")] }; #expect(words(p).contains(say) && !words(p).contains("未添加城市") && mid() < left && cut(p).isEmpty)
        for (island, ball) in [(true, true), (false, true), (false, false)] { store.edit { $0.islandOn = island; $0.ballOn = ball }; #expect(press("前往", in: p)) }; #expect(went.map(\.0) == [.display, .display, .display] && went.map(\.1) == [.island, .ball, .icon])
        store.edit { $0.cities = [] }; #expect(mid() == left && !words(p).contains(say))
    }
    /// 去显示页那一块：岛、球、图标都滚得到，开头那张标题看得见
    @Test func 前往以后停在哪() throws {
        store.edit { $0.islandOn = true; $0.ballOn = true }; let p = try page(.display, Fixture.idle.feed(), store); p.setFrameSize(NSSize(width: WindowPane.width, height: 420)); let w = host(p); let clip = try #require(all(NSScrollView.self, in: p).first).contentView
        for (spot, name) in [(WindowPane.Spot.island, "灵动岛"), (.ball, "吸附球"), (.icon, "菜单栏图标")] { p.point(to: spot); let s = try #require(all(SettingSection.self, in: p).last { words($0).first == name }), at = s.convert(s.bounds, to: clip.documentView).minY - clip.bounds.minY; #expect(at >= 0 && at < 60, "\(name) 离顶 \(at)") }; _ = w
    }
}

@Suite struct 其他页 {
    let now = Date(timeIntervalSince1970: 1_798_000_000)
    @Test func 更新做到哪步写哪句() {
        var u = UpdateState(); func now(_ f: (inout UpdateState) -> Void = { _ in }) -> UpdateCard.Words { f(&u); return .init(u, self.now) }; var w = now()
        #expect(w.title == "尚未检查" && w.tip == "仅查询版本，不发送电脑信息" && w.note.isEmpty && w.button == "检查更新" && w.ask == .check); w = now { $0.clock.good = self.now.addingTimeInterval(-20) }; #expect(w.title == "已是最新版本" && w.note == "上次检查：刚刚" && w.tip.isEmpty); w = now { $0.clock.good = self.now.addingTimeInterval(-60) }; #expect(w.title == "已是最新版本" && w.note.hasPrefix("上次检查：今天 "))
        w = now { $0.phase = .checking }; #expect(w.isWaiting && w.title == "正在检查" && w.note.hasPrefix("上次检查：今天 ") && w.button == "检查更新")
        w = now { $0.phase = .idle; $0.found = .init(version: "0.2.0", build: "2", notes: "<ul><li>打开更快</li></ul>", bytes: 1.6e6) }; #expect(w.title == "有新版 0.2.0" && w.note == "大小 1.6 MB" && w.tip.isEmpty && w.hasNews && w.look == .go && w.ask == .install && w.canInstall); w = now { $0.phase = .checking }; #expect(w.title == "有新版 0.2.0" && w.hasNews && !w.canInstall, "后台又去查，不闪一下，这会儿装不了")
        w = now { $0.phase = .loading; $0.done = 0.426 }; #expect(w.title == "正在下载 0.2.0" && w.note == "0.7 MB，共 1.6 MB" && w.done == 0.426 && w.button == "取消" && w.ask == .cancel && !w.isWaiting && !w.hasNews)
        // 正解开、正换着，都不能停，写的也一样：“取消”还在，只是淡着
        for x in [UpdateState.Phase.unpacking, .installing] { w = now { $0.phase = x }; #expect(w.title == "正在安装" && w.note == "即将重新打开" && w.button == "取消" && w.isWaiting && w.done == 1 && !w.isBad, "\(x)") }
        // 没成的：状态写成红的，怎么回事、怎么办写在下面，再试的是刚才那一样
        w = now { $0.phase = .idle; $0.trouble = .init("下载中断", "网络已断开，0.2.0 尚未安装", .install) }; #expect(w.isBad && w.title == "下载中断" && w.tip == "网络已断开，0.2.0 尚未安装" && w.note == "大小 1.6 MB" && w.button == "重试" && w.ask == .install && w.canInstall && !w.hasNews)
        w = now { $0.trouble = .init("检查失败", "网络未连接，无法获取版本信息", .check) }; #expect(w.isBad && w.note.hasPrefix("上次检查：") && w.ask == .check)
        w = now { $0.trouble = nil; $0.swapped = $0.found; $0.found = nil }; #expect(w.title == "已更新" && w.note == "刚刚完成" && w.hasNews && !w.canInstall && w.button == "关闭" && w.ask == .seen)
    }
    /// 更新那张卡跟着常驻程序走，点什么就请它做什么。改了什么不写在卡里，写得再多也和平时一样高
    @Test func 更新卡片走一遍() throws {
        var asked: [UpdateState.Ask] = [], u = UpdateState(); let update = UpdateLink(showing: u), p = SelfPane(feed: Fixture.idle.feed(), ink: .light, store: SettingsStore(inMemory: Settings()), update: update), card = all(UpdateCard.self, in: p)[0]; update.onAsk = { asked.append($0) }
        let log = try #require(all(PushButton.self, in: p).first { $0.accessibilityLabel() == "更新日志" }?.superview), auto = all(SettingRow.self, in: p)[0]
        func turn(_ f: @escaping (inout UpdateState) -> Void) -> CGFloat {
            f(&u); update.set { $0 = u }
            // 卡片高矮变了，下面的跟着挪，不叠在一起
            #expect(log.frame.minY == card.frame.maxY + 16 && auto.convert(auto.bounds, to: p.list).minY == log.convert(log.bounds, to: p.list).maxY + 16 + 16 + 6); return card.frame.height
        }
        let calm = turn { $0.clock.good = self.now }; #expect(calm == 64 && press("检查更新", in: card)); #expect(turn { $0.phase = .checking } == calm && !press("检查更新", in: card), "正查着，不能再点")
        for n in [1, 100] { let high = turn { $0.phase = .idle; $0.found = many(n) }; #expect(high == calm && !words(card).contains { $0.contains("第 1 条") } && words(card).contains("查看更新内容")) }; #expect(press("更新", in: card))
        #expect(turn { $0.phase = .loading; $0.done = 0.4 } == calm + 22 && !words(card).contains("查看更新内容") && press("取消", in: card) && asked == [.check, .install, .cancel]); _ = turn { $0.phase = .installing }; #expect(!press("取消", in: card) && asked.count == 3)
        #expect(turn { $0.phase = .idle; $0.trouble = .init("下载中断", "网络已断开，0.2.0 尚未安装", .install) } == calm + 34 && !words(card).contains("查看更新内容"))
        #expect(turn { $0.trouble = nil; $0.swapped = many(100); $0.found = nil } == calm && words(card).contains("查看更新内容")); p.leave()
    }
    /// 状态后面那几个蓝字：紧跟着状态，点了打开更新日志，键盘能停上去，关掉以后回到它。中英都放得下
    @Test(arguments: [Language.zh, .en]) func 查看更新内容(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let still = Motion.forcedOff, was = SelfPane.version; Motion.forcedOff = true; SelfPane.version = "10.10.10"; defer { Motion.forcedOff = still; SelfPane.version = was }
        for f in [{ $0.found = many(3, "10.10.11") }, { $0.swapped = many(3, "10.10.10") }] as [(inout UpdateState) -> Void] {
            var u = UpdateState(); f(&u); let p = try page(.me, Fixture.idle.feed(), SettingsStore(inMemory: Settings()), AgentLink(showing: AgentState()), UpdateLink(showing: u)), w = host(p), card = all(UpdateCard.self, in: p)[0], see = try #require(all(TextButton.self, in: card).first)
            let title = try #require(card.layer?.sublayers?.compactMap { $0 as? TextLine }.first { read($0) == card.now?.title }), note = try #require(card.layer?.sublayers?.compactMap { $0 as? TextLine }.first { read($0) == card.now?.note })
            #expect(cut(card).isEmpty && see.accessibilityLabel() == L("查看更新内容") && see.frame.height == 24 && (0...4).contains(see.frame.minX - title.frame.maxX) && see.frame.maxX + 16 <= note.frame.minX, "\(see.frame) \(title.frame) \(note.frame)")
            try withKeys { #expect(see.acceptsFirstResponder && w.makeFirstResponder(see) && see.accessibilityPerformPress()); let v = try #require(all(Kit.Reader.self, in: p).first); #expect(w.firstResponder === v); hit(v, 53); #expect(all(Kit.Reader.self, in: p).isEmpty && w.firstResponder === see) }; p.leave()
        }
    }
    /// 从“更新到 x”点过来：滚回最上面那张卡片，亮一圈。别的页不管
    @Test func 从有新版点过来() throws {
        var u = UpdateState(); u.found = .init(version: "0.2.0", build: "2", notes: (1...12).map { "第 \($0) 条" }.joined(separator: "\n"), bytes: 1.6e6)
        let p = try page(.me, Fixture.idle.feed(), SettingsStore(inMemory: Settings()), AgentLink(showing: AgentState()), UpdateLink(showing: u)); p.setFrameSize(NSSize(width: WindowPane.width, height: 200)); let scroll = try #require(all(NSScrollView.self, in: p).first), top = { scroll.contentView.bounds.minY }
        func lit(_ v: NSView) -> Bool { v.layer?.sublayers?.contains { $0.animation(forKey: "light") != nil } == true || v.subviews.contains(where: lit) }
        p.scroll(to: all(SettingRow.self, in: p).last!); #expect(top() > 100 && !lit(p)); p.point(to: .update); #expect(top() == 0 && lit(p)); p.leave()
        let q = try page(.general, Fixture.idle.feed(), SettingsStore(inMemory: Settings())); q.point(to: .update); #expect(!lit(q)); q.leave()
    }
    /// 请人点 Star 的那一条：用浏览器打开源码，星是黄的
    @Test func 关于页打开源码() throws {
        let was = SelfPane.visit; defer { SelfPane.visit = was }; var went: [URL] = []; SelfPane.visit = { went.append($0) }
        let p = try page(.me, Fixture.idle.feed(), SettingsStore(inMemory: Settings())); #expect(words(p).contains("FastPeek") && press("在 GitHub 中打开", in: p) && went.map(\.absoluteString) == ["https://github.com/uuthings/FastPeek"]); p.leave()
    }
    /// 第一张卡里的三个按钮：靠左一排，更新日志是弹窗，另外两个用浏览器打开。最底下两处灰字也去浏览器，读屏软件念成链接
    @Test(arguments: [Language.zh, .en]) func 关于页去别处(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let was = SelfPane.visit; defer { SelfPane.visit = was }; var went: [String] = []; SelfPane.visit = { went.append($0.absoluteString) }
        let p = try page(.me, Fixture.idle.feed(), SettingsStore(inMemory: Settings())), row = all(PushButton.self, in: p).filter { !all(Glyph.self, in: $0).isEmpty }, links = all(TextButton.self, in: p).filter { !$0.isHidden }, both = row.map { $0 as Press } + links.map { $0 as Press }
        #expect(row.map { $0.accessibilityLabel() } == [L("更新日志"), L("官方网站"), L("反馈问题")] && row.map(\.frame.minX) == [0, row[0].frame.width + 8, row[0].frame.width + row[1].frame.width + 16] && row.allSatisfy { $0.frame.height == 28 && $0.frame.width >= 80 })
        #expect(links.map { $0.accessibilityLabel() } == [L("隐私说明"), L("Apache 2.0 许可证")] && links.allSatisfy { $0.accessibilityRole() == .link && $0.frame.height == 24 } && row.allSatisfy { $0.accessibilityRole() == .button })
        #expect(cut(p).isEmpty && all(SettingRow.self, in: p).allSatisfy { squeezed($0) == nil }); for x in both.dropFirst() { #expect(x.accessibilityPerformPress()) }
        #expect(went == ["https://uuthings.com/products/fastpeek/", "https://github.com/uuthings/FastPeek/issues", "https://github.com/uuthings/FastPeek/blob/main/PRIVACY.md", "https://github.com/uuthings/FastPeek/blob/main/LICENSE"])
        withKeys { let w = host(p); w.recalculateKeyViewLoop(); w.makeFirstResponder(row[0]); var met: [NSView] = []; while let v = w.firstResponder as? NSView, !met.contains(v), met.count < 50 { met.append(v); w.selectNextKeyView(nil) }; for x in both { #expect(met.contains(x), "Tab 走不到“\(x.accessibilityLabel() ?? "")”") } }; p.leave()
    }
    /// 最底下那行灰字：地方够就沉在窗口底，不够就跟在最后一张卡后面，隔 16，压不住卡片。左右居中
    @Test func 关于页底下那行字() throws {
        var u = UpdateState(); u.trouble = .init("检查失败", "网络未连接，无法获取版本信息", .check); let update = UpdateLink(showing: u), p = try page(.me, Fixture.idle.feed(), SettingsStore(inMemory: Settings()), AgentLink(showing: AgentState()), update), foot = try #require(all(TextButton.self, in: p).last?.superview), paper = try #require(foot.superview); var sunk = 0, pushed = 0
        for high in stride(from: CGFloat(200), through: 1200, by: 50) {
            for clear in [true, false] {
                update.set { $0.trouble = clear ? nil : u.trouble }; p.setFrameSize(NSSize(width: WindowPane.width, height: high)); let view = try #require(p.list.enclosingScrollView).contentView.bounds.height, end = p.list.frame.maxY
                #expect(foot.frame.minY >= end + 16 && paper.frame.height == foot.frame.maxY + 16 && abs(foot.frame.midX - paper.frame.width / 2) <= 0.5); if view > end + 56 { sunk += 1; #expect(paper.frame.height == view) } else { pushed += 1; #expect(foot.frame.minY == end + 16) }
            }
        }
        #expect(sunk > 4 && pushed > 4); p.leave()
    }
    /// 软件里不再放许可原文的弹窗，但原文要跟着安装包走：这份文件不能丢，自己的和用到的两家都在，工程也还把它装进去
    @Test func 许可原文还在安装包里() throws {
        let home = #filePath.components(separatedBy: "/Packages/")[0], text = try String(contentsOfFile: home + "/App/Window/Licenses.txt", encoding: .utf8), parts = text.components(separatedBy: "\n\n\n")
        #expect(parts.count == 3 && parts[0].hasPrefix("FastPeek") && parts[0].contains("Apache License, Version 2.0") && parts[1].contains("Sparkle") && parts[1].contains("Colin Percival") && parts[2].contains("Stats") && parts[2].contains("Serhiy Mytrovtsiy"))
        for f in ["/Vendor/Sparkle-LICENSE.txt", "/Packages/FastPeekKit/Sources/Probe/LICENSE-Stats.txt"] { if let own = try? String(contentsOfFile: home + f, encoding: .utf8) { #expect(text.contains(own), "\(f) 要原样在里面") } }
        #expect(try String(contentsOfFile: home + "/project.yml", encoding: .utf8).contains("includes: [main.c, Licenses.txt]"))
    }
    /// 更新日志：按钮点得开，从“查看更新内容”点过来也开得了；叉、Esc、点暗的地方都关，键盘回到按钮上
    @Test func 更新日志弹窗() throws {
        let p = try page(.me, Fixture.idle.feed(), SettingsStore(inMemory: Settings())), w = host(p); p.setFrameSize(NSSize(width: WindowPane.width, height: 720)); let b = try #require(all(PushButton.self, in: p).first { $0.accessibilityLabel() == "更新日志" })
        let still = Motion.forcedOff; Motion.forcedOff = true; defer { Motion.forcedOff = still }; func up() -> Kit.Reader? { all(Kit.Reader.self, in: p.window?.contentView ?? p).first }
        func click(_ v: Kit.Reader, _ at: CGPoint) { v.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: v.convert(at, to: nil), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!) }
        // 系统没开“键盘导航”时，按钮接不了键盘，弹窗放手就行
        func isBack() -> Bool { b.acceptsFirstResponder ? w.firstResponder === b : !(w.firstResponder is NSView) }
        #expect(up() == nil && press("更新日志", in: p)); var v = try #require(up()); let said = words(v.face)
        #expect(w.firstResponder === v && v.accessibilityLabel() == "更新日志" && v.face.frame.width == 520 && v.face.frame.height <= 560 && News.all.allSatisfy { said.contains($0.version) } && cut(v).isEmpty)
        click(v, CGPoint(x: v.face.frame.midX, y: v.face.frame.midY)); #expect(up() === v, "点在卡片上不关"); hit(v, 53); #expect(up() == nil && isBack())
        p.point(to: .news); v = try #require(up()); p.point(to: .news); #expect(all(Kit.Reader.self, in: w.contentView!).count == 1); v = try #require(up()); click(v, CGPoint(x: 4, y: 4)); #expect(up() == nil && isBack())
        press("更新日志", in: p); v = try #require(up()); #expect(press("关闭", in: v) && up() == nil && isBack())
        // Tab 走到叉上，回车也关；页关了，弹窗跟着没
        press("更新日志", in: p); v = try #require(up()); hit(v, 36); #expect(up() === v); hit(v, 48); hit(v, 36); #expect(up() == nil); press("更新日志", in: p); p.leave(); #expect(up() == nil)
    }
    /// 每版写了什么：新的在上，版本不重，最多十二句，每句都归了类，没写日期的只能是最上面那版
    @Test(arguments: [Language.zh, .en]) func 更新日志写得全(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let all = News.all; #expect(Set(all.map(\.version)).count == all.count && all.map(\.version) == all.map(\.version).sorted { $0.compare($1, options: .numeric) == .orderedDescending } && all.dropFirst().allSatisfy { $0.day != nil } && all.allSatisfy { (1...12).contains($0.what.count) })
        #expect(all.allSatisfy { $0.what.allSatisfy { $0.kind > 0 } }, "软件自带的每一句都要归类")
        for now in ["0.1.0", "9.9.9"] { let v = News.page(News.list(nil), now: now, ink: .light); #expect(v.frame.width == Kit.Reader.room && cut(v).isEmpty && WindowPagesTests.all(Tag.self, in: v).flatMap(words) == (now == "0.1.0" ? [L("当前版本")] : []) && heard(v).count == all.count) }
    }
    /// 更新清单里的一条，照开头的词归类，那个词不再写出来。冒号全角半角、中英都认；不是这么开头的原样列
    @Test func 一条归哪一类() {
        for (line, want) in [("新增：甲", .new("甲")), ("优化:乙", .better("乙")), ("修复 ： 丙", .fixed("丙")), ("New: A", .new("A")), ("Improved: B: C", .better("B: C")), ("Fixed：D", .fixed("D")), ("fixed: e", .fixed("e")), ("新增：第一行\n第二行", .new("第一行\n第二行")),
                             ("新增功能：甲", .plain("新增功能：甲")), ("新增甲", .plain("新增甲")), ("新增：", .plain("新增：")), ("News: A", .plain("News: A")), ("一句话", .plain("一句话")), ("这次新增：甲", .plain("这次新增：甲"))] as [(String, Change)] { #expect(Change.read(line) == want, "\(line)") }
    }
    /// 一版里分组写：没写类别的在最前面、没有组名，再是新增、优化、修复；没有的那一组不写。读屏软件一版念一段
    @Test func 一版分几组() {
        let v = News.page([News(version: "2.0", day: (2026, 3, 9), what: [.fixed("丁"), .new("乙"), .plain("甲"), .new("丙")]), News(version: "1.0", day: nil, what: [.better("戊")])], now: "1.0", new: "2.0", ink: .light)
        #expect(words(v).filter { !$0.contains("月") } == ["2.0", "甲", "新增", "乙", "丙", "修复", "丁", "1.0", "优化", "戊", "新版", "当前版本"] && words(v).count { $0.contains("月") } == 1, "\(words(v))"); let said = heard(v); #expect(said.count == 2 && said[0].contains("新版") && said[1].contains("当前版本"), "\(said)")
        let tags = all(Tag.self, in: v); #expect(tags.count == 2 && tags.allSatisfy { $0.frame.height == 18 && $0.frame.minX > 6 }); #expect(v.layer!.sublayers!.count { $0.frame.height == 1 && $0.frame.width == v.frame.width } == 1, "两版之间一条细线，头尾都没有")
    }
    /// 隔了几版：清单里的接在软件自带的上面，从新到旧，软件里已经有的不再列一遍。没查到新版、装好以后，只看自带的
    @Test func 弹窗列哪几版() throws {
        let own = News.all.map(\.version); #expect(News.list(nil).map(\.version) == own); var f = many(2, "9.2.0"); #expect(News.list(f).map(\.version) == ["9.2.0"] + own)
        f.older = [many(1, "9.1.0"), many(1, "9.1.0"), many(1, own[0])]; let list = News.list(f); #expect(list.map(\.version) == ["9.2.0", "9.1.0"] + own && list[0].what == [.plain("第 1 条"), .plain("第 2 条")] && list[2].what == News.all[0].what, "自带的那份写得全，不用清单里的")
        // 清单里中英写在一起，照界面的语言挑一份，再照开头的词归类
        f.notes = #"<ul lang="zh-Hans"><li>新增：甲</li><li>修复:乙</li></ul><ul lang="en"><li>New: A</li><li>Fixed: B</li></ul>"#; #expect(News.list(f)[0].what == [.new("甲"), .fixed("乙")]); try speak(.en); defer { Tongue.use(.zh) }; #expect(News.list(f)[0].what == [.new("A"), .fixed("B")])
    }
    /// 日期照清单写的那一天，在哪个时区看都一样。没写、写错的不猜
    @Test func 清单里的日期() {
        for (s, want) in [("Tue, 22 Dec 2026 23:30:00 +0800", "2026-12-22"), ("Tue, 22 Dec 2026 00:10:00 -1100", "2026-12-22"), ("1 Jan 2027 08:00:00 GMT", "2027-1-1"), ("Mon, 02 March 2026 08:00:00 +0000", "2026-3-2"), ("", ""), ("昨天", ""), ("Tue, 31 Feb 2026 08:00:00 +0800", ""), ("Tue, 12 Foo 2026 08:00:00 +0800", ""), ("2026-12-22", "")] { #expect(News.day(s).map { "\($0.y)-\($0.m)-\($0.d)" } ?? "" == want, "\(s)") }
        var f = many(1, "9.2.0"); #expect(!words(News.page([News.list(f)[0]], now: "", ink: .light)).contains { $0.contains("年") }); f.date = "Tue, 22 Dec 2026 23:30:00 +0800"; #expect(words(News.page([News.list(f)[0]], now: "", ink: .light)).contains { $0.replacing(" ", with: "") == "2026年12月22日" })
    }
    /// 有新版还没装：底下固定一排写大小和“更新”，点了收起弹窗、开始更新。下载断了、没过校验的也有；别的时候没有。窗口多矮、写了多少都看得见
    @Test(arguments: [Language.zh, .en]) func 弹窗底下那一排(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let still = Motion.forcedOff; Motion.forcedOff = true; defer { Motion.forcedOff = still }; var f = many(60, "9.2.0"); f.older = (1...19).map { many(6, "9.1.\(20 - $0)") }
        let states: [(name: String, has: Bool, set: (inout UpdateState) -> Void)] = [("有新版", true, { $0.found = f }), ("断了", true, { $0.found = f; $0.trouble = .init("下载中断", "", .install) }), ("平时", false, { _ in }), ("没查成", false, { $0.trouble = .init("检查失败", "", .check) }), ("在下", false, { $0.found = f; $0.phase = .loading }), ("在装", false, { $0.found = f; $0.phase = .installing }), ("装好了", false, { $0.swapped = f })]
        for s in states { for high in [CGFloat(720), 480, 300] {
            var u = UpdateState(), asked: [UpdateState.Ask] = []; s.set(&u); let update = UpdateLink(showing: u), p = try page(.me, Fixture.idle.feed(), SettingsStore(inMemory: Settings()), AgentLink(showing: AgentState()), update), w = host(p); update.onAsk = { asked.append($0) }; p.setFrameSize(NSSize(width: WindowPane.width, height: high)); #expect(press(L("更新日志"), in: p))
            let v = try #require(all(Kit.Reader.self, in: p).first), text = try #require(all(ThinScroll.self, in: v).first), go = all(PushButton.self, in: v).first; #expect((go != nil) == s.has && v.face.frame.height <= min(560, high - 32) && v.face.frame.minY >= 16 && cut(v).isEmpty, "\(s.name) \(high)")
            guard let go else { #expect(text.frame.maxY == v.face.frame.height, "没有那一排的，正文到底"); p.leave(); continue }
            let at = go.convert(go.bounds, to: v.face); #expect(at == CGRect(x: 520 - 24 - go.frame.width, y: v.face.frame.height - 48, width: go.frame.width, height: 28) && text.frame.maxY == at.minY - 15 && go.frame.width >= 80, "\(at) \(text.frame)")
            #expect(words(v).contains(L("大小 %@，更新后自动重新打开", "2.1 MB")) && heard(v).contains(L("大小 %@，更新后自动重新打开", "2.1 MB")))
            hit(v, 119); #expect(go.convert(go.bounds, to: v.face) == at && text.contentView.bounds.minY > 0, "滚到底也不动")
            // 后台又去查的那几秒按不动，查完又能按
            update.set { $0.phase = .checking }; #expect(!press(L("更新"), in: v) && asked.isEmpty); update.set { $0.phase = .idle }; #expect(press(L("更新"), in: v) && asked == [.install] && all(Kit.Reader.self, in: p).isEmpty, "点了收起，开始更新"); _ = w; p.leave()
        } }
    }
    /// 弹窗里 Tab 在正文、更新、叉之间转，Shift 往回；停在正文上时上下键、空格、翻页照旧，停在按钮上时回车和空格算点它
    @Test func 弹窗里键盘走一圈() throws {
        let still = Motion.forcedOff; Motion.forcedOff = true; defer { Motion.forcedOff = still }; var u = UpdateState(), asked: [UpdateState.Ask] = []; u.found = many(60, "9.2.0"); let update = UpdateLink(showing: u), p = try page(.me, Fixture.idle.feed(), SettingsStore(inMemory: Settings()), AgentLink(showing: AgentState()), update), w = host(p); p.setFrameSize(NSSize(width: WindowPane.width, height: 720)); update.onAsk = { asked.append($0) }
        func up() -> Kit.Reader? { all(Kit.Reader.self, in: p).first }; func open() throws -> Kit.Reader { #expect(press("更新日志", in: p)); return try #require(up()) }; var v = try open(); let y = { all(ThinScroll.self, in: v)[0].contentView.bounds.minY }
        func ring() -> CGRect? { v.face.layer!.sublayers!.compactMap { $0 as? Shape }.first { $0.strokeColor == Ink.light.accent }?.path?.boundingBox }; let go = try #require(all(PushButton.self, in: v).first), cross = try #require(all(IconButton.self, in: v).first); func on(_ b: NSView) -> CGRect { b.convert(b.bounds, to: v.face).insetBy(dx: -3, dy: -3) }
        #expect(ring() == nil, "一打开不描圈"); hit(v, 125); #expect(y() == 40); hit(v, 126); #expect(y() == 0); hit(v, 49); #expect(y() > 100); hit(v, 49, .shift); #expect(y() == 0); hit(v, 121); #expect(y() > 100); hit(v, 116); hit(v, 119); #expect(y() > 500); hit(v, 115); #expect(y() == 0)
        hit(v, 48); #expect(ring() == on(go)); hit(v, 48); #expect(ring() == on(cross)); hit(v, 48); #expect(ring() == all(ThinScroll.self, in: v)[0].frame.insetBy(dx: 2, dy: 2)); hit(v, 48, .shift); #expect(ring() == on(cross)); hit(v, 48, .shift); #expect(ring() == on(go))
        // 正查着，“更新”按不动，Tab 跳过它
        update.set { $0.phase = .checking }; hit(v, 48); hit(v, 48); #expect(ring()!.minY == 54); hit(v, 48); #expect(ring() == on(cross)); update.set { $0.phase = .idle }; hit(v, 48); hit(v, 48); #expect(ring() == on(go)); hit(v, 36); #expect(up() == nil && asked == [.install]); v = try open(); hit(v, 48); hit(v, 48); hit(v, 49); #expect(up() == nil && asked.count == 1); _ = w; p.leave()
    }
    @Test func 查过的时间() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        #expect(GeneralPane.when(now.addingTimeInterval(-600), now, c).hasPrefix("今天") && GeneralPane.when(now.addingTimeInterval(-86400), now, c).hasPrefix("昨天") && !GeneralPane.when(now.addingTimeInterval(-3 * 86400), now, c).contains("天"))
        #expect(GeneralPane.when(now.addingTimeInterval(-400 * 86400), now, c).contains("年"), "更早的写明哪年")
    }
    @Test func 更新说明只留字() {
        func items(_ s: String, isChinese: Bool = true) -> [String] { News.items(s, isChinese: isChinese) }; #expect(items("<h2>0.2.0</h2><ul><li>打开 <b>更快</b></li>\n<li>A &amp; B</li></ul>") == ["打开 更快", "A & B"] && items("一句话") == ["一句话"] && items("- 甲\n\n- 乙") == ["甲", "乙"] && items("<p>甲</p><p>乙</p>") == ["甲", "乙"] && items("").isEmpty)
        // 中英两份写在一起的，照界面的语言挑；只有一种语言的照原样
        let both = "<ul lang=\"zh-Hans\"><li>更快</li>\n<li>更省</li></ul><ul lang=\"en\"><li>Faster</li></ul>"; #expect(items(both, isChinese: true) == ["更快", "更省"] && items(both, isChinese: false) == ["Faster"])
        #expect(items("<ul lang=\"en\"><li>Faster</li></ul>", isChinese: true) == ["Faster"])
    }
    @Test func 导入只认自己的文件() throws {
        let store = SettingsStore(inMemory: Settings()), p = GeneralPane(feed: Fixture.idle.feed(), ink: .light, store: store, agent: AgentLink(showing: AgentState()), stress: noStress) { History(path: "/dev/null/x", readOnly: true) }
        var s = Settings(); s.fahrenheit = true; s.cities = [City("Asia/Tokyo")]; let text = try #require(SettingsStore.encode(s))
        #expect(p.take(text) && store.value.fahrenheit && store.value.cities.count == 1 && store.value.greeted)
        for bad in ["", "{}", "[1,2]", "{\"name\":\"别的软件\"}"] { #expect(!p.take(bad)) }; #expect(store.value.fahrenheit); p.leave()
    }
    /// 恢复默认要点两下。小窗答过了，恢复以后不再问
    @Test func 恢复默认点两下才算() {
        let store = SettingsStore(inMemory: Settings()); store.edit { $0.fahrenheit = true; $0.greeted = true }; let p = GeneralPane(feed: Fixture.idle.feed(), ink: .light, store: store, agent: AgentLink(showing: AgentState()), stress: noStress) { History(path: "/dev/null/x", readOnly: true) }
        #expect(press("恢复默认", in: p) && store.value.fahrenheit && !press("恢复默认", in: p)); var fresh = Settings(); fresh.greeted = true; #expect(press("再次点击确认", in: p) && store.value == fresh && press("恢复默认", in: p)); p.leave()
    }
    /// 又问了一次的，前一张先收掉。点“取消”、按 Esc 都叫 no，要退回去的靠它；换页收掉的不叫
    @Test func 确认弹窗() throws {
        var done = 0, not = 0; let p = try page(.keys, Fixture.idle.feed(), SettingsStore(inMemory: Settings())), all = Box(1120, 720), w = host(all); all.add(p, 196, 0); func ask() { p.ask(by: p.head, "删不删", "删了找不回来", button: "删", no: { not += 1 }) { done += 1 } }
        var cards: [Ask] { WindowPagesTests.all(Ask.self, in: all) }; ask(); ask(); #expect(cards.count == 1 && cards[0].superview === all && cards[0].frame == all.bounds && cards[0].face.frame.midX == 560 && cards[0].at == 0 && w.firstResponder === cards[0])
        w.firstResponder?.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)!); #expect(cards.isEmpty && done == 0 && not == 1)
        ask(); #expect(answer("取消", in: all) && cards.isEmpty && done == 0 && not == 2); ask(); #expect(answer("删", in: all) && done == 1 && not == 2 && cards.isEmpty); ask(); p.leave(); #expect(cards.isEmpty && done == 1 && not == 2)
    }
}

/// 换掉的那次读和上一遍的结果都是整个程序一份，不能同时跑
@Suite(.serialized) final class 自检 {
    private let link = AgentLink(showing: AgentState()), store = SettingsStore(inMemory: Settings()), log = Log()
    private final class Log { var links: [AgentLink] = [] }
    private var given: [AgentLink] { log.links }
    private let rows: [SelfCheck.Row] = [.init(group: "CPU", name: "总占用", state: .good, text: "12%"), .init(group: "CPU", name: "温度", state: .bad, text: "系统没给"),
        .init(group: "网络", name: "Wi‑Fi 名称", state: .locked(.location), text: "需要“定位”权限"), .init(group: "网络", name: "到路由器的延迟", state: .locked(.localNetwork), text: "需要“本地网络”权限"), .init(group: "电池", name: "健康", state: .absent, text: "没有电池")]
    /// 只在开头换，不在 deinit 里放回去：那一下有时晚到，正好把下一条换好的又换掉
    init() { GeneralPane.last = nil; GeneralPane.runCheck = { [log, rows] _, a in log.links.append(a); try? await Task.sleep(for: .milliseconds(20)); return rows } }

    private func pane(_ ink: Ink = .light) -> GeneralPane { GeneralPane(feed: Fixture.idle.feed(), ink: ink, store: store, agent: link, stress: noStress) { History(path: "/dev/null/x", readOnly: true) } }
    /// 只看自检这一块的字。几点查的不看
    private func says(_ p: GeneralPane) -> [String] { words(all(SettingSection.self, in: p)[2].rows).filter { !$0.hasPrefix("检查于") } }
    private func check(_ p: GeneralPane) async throws { press("检查", in: p); press("重新检查", in: p); for _ in 0..<200 where p.isBusy { try await Task.sleep(for: .milliseconds(10)) }; try #require(!p.isBusy) }

    @Test func 没读到的列出来_全部的点开才有() async throws {
        let p = pane(); press("检查", in: p); #expect(p.isBusy && says(p) == ["检查全部读数", "正在检查…", "检查"] && !press("检查", in: p), "正查着不能再点，也不重搭")
        for _ in 0..<200 where p.isBusy { try await Task.sleep(for: .milliseconds(10)) }
        func bad(_ more: String) -> [String] { ["4 项读数，1 项正常", more, "重新检查", "CPU 温度", "系统没给", "Wi‑Fi 名称", "需要“定位”权限", "允许", "到路由器的延迟", "需要“本地网络”权限", "允许"] }
        #expect(says(p) == bad("查看全部")); #expect(given.count == 1 && given[0] === link, "常驻程序那条线要交进去")
        // 按钮的字变长了，整排还是靠右，不伸到卡片外面
        let row = all(SettingRow.self, in: all(SettingSection.self, in: p)[2])[0], go = all(PushButton.self, in: row).last!; #expect(row.subviews[0].frame.maxX == 626 && go.convert(go.bounds, to: row).maxX == 626)
        let few = all(NSView.self, in: p).count; press("查看全部", in: p); #expect(all(NSView.self, in: p).count > few, "没点开就先不搭")
        #expect(says(p) == bad("收起") + ["CPU", "总占用", "12%", "温度", "系统没给", "网络", "Wi‑Fi 名称", "需要“定位”权限", "到路由器的延迟", "需要“本地网络”权限", "电池", "健康", "没有电池"]); press("收起", in: p); #expect(says(p) == bad("查看全部"))
    }
    /// 换深浅色是整页重搭
    @Test func 重搭以后结果还在() async throws {
        let p = pane(); try await check(p); press("查看全部", in: p); let was = says(p); p.leave(); #expect(says(pane(.dark)) == was && was.count > 20)
        // 结果里的话是照当时的单位和语言写的
        for change in [{ $0.fahrenheit = true }, { $0.bits = true }, { $0.language = .en }] as [(inout Settings) -> Void] {
            let q = pane(); #expect(says(q) == was); store.edit(change); #expect(says(q) == ["检查全部读数", "检查"]); store.edit { $0 = Settings() }; #expect(says(q) == was); q.leave()
        }
    }
    @Test func 允许了就不再叫人去允许() async throws {
        var asked: [AgentState.Ask] = []; link.onAsk = { asked.append($0) }; let p = pane(); try await check(p)
        press("允许Wi‑Fi 名称", in: p); press("允许到路由器的延迟", in: p); #expect(asked == [.location, .localNetwork])
        link.set { $0.location = .allowed }; #expect(says(p).filter { $0 == "已允许，重新检查后显示结果" }.count == 1 && says(p).filter { $0 == "允许" }.count == 1 && !press("允许Wi‑Fi 名称", in: p) && press("允许到路由器的延迟", in: p))
        link.set { $0.localNetwork = .allowed }; #expect(!says(p).contains("允许") && !says(p).contains("需要“本地网络”权限"))
        // 早就允许了、查完还是没有的，再查也一样，照原因写
        try await check(p); #expect(!says(p).contains("已允许，重新检查后显示结果") && says(p).contains("需要“本地网络”权限"))
    }
    @Test func 走开了就不查了() async throws {
        let p = pane(); press("检查", in: p); p.leave(); try await Task.sleep(for: .milliseconds(80)); #expect(GeneralPane.last == nil && given.count == 1)
    }
}
