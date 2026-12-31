import AppKit
import Core
import Fixture
import Testing
@testable import Kit
@testable import Panel

@Suite struct 面板摆哪儿 {
    let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    func place(_ height: CGFloat = 676, at a: CGRect, _ edge: Settings.Edge, keeping x: CGFloat? = nil, on s: CGRect? = nil, bar: CGFloat = 33, avoid: [CGRect] = []) -> CGRect { Placing.frame(height: height, at: a, edge, keeping: x, on: s ?? screen, bar: bar, avoid: avoid) }

    @Test func 图标正下方_离菜单栏八点() { #expect(place(at: CGRect(x: 1000, y: 1084, width: 56, height: 33), .top) == CGRect(x: 828, y: 1117 - 41 - 676, width: 400, height: 676)) }
    @Test func 图标太靠边就往里挪() {
        #expect(place(at: CGRect(x: 1690, y: 1084, width: 38, height: 33), .top).maxX == 1718)
        #expect(place(at: CGRect(x: 0, y: 1084, width: 38, height: 33), .top).minX == 10)
    }
    @Test func 从两侧点开就贴着它_上下居中() {
        let right = place(at: CGRect(x: 1700, y: 500, width: 28, height: 100), .right), left = place(at: CGRect(x: 0, y: 500, width: 28, height: 100), .left)
        #expect(right.maxX == 1690 && right.midY == 550); #expect(left.minX == 38 && left.midY == 550)
        // 靠近角上时不出屏
        #expect(place(at: CGRect(x: 1700, y: 20, width: 28, height: 28), .right).minY == 10)
    }
    @Test func 从底边点开就和它底对齐() { #expect(place(at: CGRect(x: 800, y: 40, width: 200, height: 40), .bottom).minY == 40) }
    @Test func 第二块屏按那块屏算() {
        let s = CGRect(x: 1728, y: 37, width: 1920, height: 1080), r = place(at: CGRect(x: 2992, y: 1084, width: 56, height: 33), .top, on: s, bar: 30)
        #expect(r == CGRect(x: 2820, y: 1117 - 38 - 676, width: 400, height: 676))
    }
    @Test func 放不下就收到屏幕里_位置落在整点() {
        let r = place(1500, at: CGRect(x: 900, y: 1084, width: 55.5, height: 33), .top); #expect(r.height == 1117 - 41 - 10 && r.minY == 10); #expect(r == r.integral)
    }
    /// 开着时图标变宽变窄、换页变高，左右都照原来的；只有出了屏、被挡着了才挪
    @Test func 摆好以后左右不再跟着图标() {
        let icon = CGRect(x: 1000, y: 1084, width: 90, height: 33), ball = CGRect(x: 1672, y: 700, width: 56, height: 56)
        for h in [CGFloat(676), 726, 1500] { #expect(place(h, at: icon, .top, keeping: 828).minX == 828 && place(h, at: ball, .right, keeping: 828).minX == 828) }
        #expect(place(at: icon, .top, keeping: 1700).maxX == 1718 && place(at: icon, .top, keeping: 1300, avoid: [ball]).maxX == 1662)
        let s = CGRect(x: 1728, y: 37, width: 1920, height: 1080); #expect(place(at: CGRect(x: 2992, y: 1084, width: 56, height: 33), .top, keeping: 2700, on: s, bar: 30).minX == 2700)
    }
    @Test func 让开贴在侧边的岛和球() {
        let icon = CGRect(x: 1500, y: 1084, width: 56, height: 33), ball = CGRect(x: 1672, y: 700, width: 56, height: 56)
        #expect(place(at: icon, .top, avoid: [ball]).maxX == 1662)
        #expect(place(at: CGRect(x: 60, y: 1084, width: 56, height: 33), .top, avoid: [CGRect(x: 0, y: 700, width: 56, height: 56)]).minX == 66)
        // 不挡着的、不贴两侧的、点开的就是它自己，都不用让
        let free = place(at: icon, .top); #expect(free.maxX == 1718)
        for r in [CGRect(x: 1672, y: 100, width: 56, height: 56), CGRect(x: 1400, y: 700, width: 56, height: 56), CGRect(x: 1900, y: 700, width: 56, height: 56)] { #expect(place(at: icon, .top, avoid: [r]) == free) }
        #expect(place(at: ball, .right, avoid: [ball]) == place(at: ball, .right))
    }
}

/// 真往菜单栏放图标、弹面板的几组。一个一个来，同时放好几个会互相挤，量位置的就不准了
@Suite(.serialized) struct 上屏的 {}

/// 0.0.3 里点别的软件、换软件都不收
@Suite struct 点别处就收 {
    @Test func 面板_图标_自己的窗口上不收_别处都收() {
        // 图标顶着屏幕上沿，面板在它下面；上沿那一排点也算图标的
        let panel = CGRect(x: 1100, y: 408, width: 400, height: 675), icon = CGRect(x: 1329, y: 1084, width: 41, height: 33)
        func keeps(_ x: CGFloat, _ y: CGFloat, ours: Bool = false, icon i: CGRect?) -> Bool { PanelController.keeps(CGPoint(x: x, y: y), panel: panel, icon: i, isOurs: ours) }
        #expect(keeps(1300, 700, icon: icon) && keeps(1340, 1100, icon: icon) && keeps(1340, 1117, icon: icon) && keeps(864, 1100, ours: true, icon: icon))
        for (x, y) in [(200.0, 500.0), (1300, 300), (1090, 700), (900, 1100), (1380, 1100), (864, 20), (2600, 600)] { #expect(!keeps(x, y, icon: icon), "\(x), \(y)") }
        #expect(!keeps(1340, 1100, icon: nil), "图标关掉了，那儿就是别人的")
    }
    @Test func 换了最前面的软件才收() {
        func isAway(_ old: pid_t?, _ new: pid_t?, _ quit: Set<pid_t> = []) -> Bool { PanelController.isAway(from: old, to: new, me: 9, quit: quit) }
        #expect(isAway(1, 2) && isAway(nil, 2) && isAway(1, 2, [3]))
        #expect(!isAway(1, 1) && !isAway(1, nil) && !isAway(1, 9), "没换，或者轮到我们自己")
        #expect(!isAway(1, 2, [1]), "在面板里退掉了最前面的那个，换上来的是系统挑的")
    }
    @Test func 按一下说一声_放掉就不看了() {
        _ = NSApplication.shared; var n: UInt32 = 7, told = 0, one: Presses? = Presses(count: { n }) { _, _ in told += 1 }
        func turn() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12)) }
        turn(); #expect(told == 0, "打开它的那一下不算"); n = 8; turn(); #expect(told == 1); turn(); #expect(told == 1); one?.look(); #expect(told == 1)
        // 数到头会从零再来
        n = 0; one?.look(); #expect(told == 2); one = nil; n = 1; turn(); #expect(told == 2)
    }
}

extension 上屏的 { @Suite struct 图标点一下 {
    @Test func 黑屏时没叫到的那段_亮回来补进小曲线() {
        _ = NSApplication.shared; let feed = Fixture.idle.feed(), t = feed.now.time; var set = Settings(); set.icon = .curve; let icon = StatusIcon(feed: feed, store: SettingsStore(inMemory: set))
        var day = Day(start: t, end: t.addingTimeInterval(3600)), s = feed.now; day.curves[.cpuTemperature] = (0...60).map { Sample(time: t.addingTimeInterval(Double($0) * 60), value: $0 == 30 ? 99 : 45) }; feed.loadDay = { day }
        var line: [Double?] { if case let .curve(v, _, _, _)? = icon.face.blocks.first?.first { v } else { [] } }
        let top = IconFace.heat.share(99); feed.dark = true; s.time = day.end; feed.push(s); #expect(line.count == 31 && !line.contains(top)); feed.dark = false; #expect(line.contains(top) && !line.suffix(15).contains(nil))
    }
    /// 在图标上按一下、松一下，看它依次叫了谁
    func click(_ icon: StatusIcon, right: Bool = false, _ keys: NSEvent.ModifierFlags = []) -> [String] {
        var log: [String] = []; icon.onClick = { _ in log.append("面板") }; icon.onMenu = { log.append("收起") }; icon.popUp = { m, _ in log.append(m.title) }
        for t in right ? [.rightMouseUp] : [NSEvent.EventType.leftMouseDown, .leftMouseUp] { icon.press(.mouseEvent(with: t, location: .zero, modifierFlags: keys, timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)) }
        return log
    }
    @Test func 左键开面板_右键先收面板再弹菜单_按着命令键是在拖图标() {
        _ = NSApplication.shared; guard NSScreen.main != nil else { return }; let icon = StatusIcon(feed: Fixture.idle.feed(), store: SettingsStore(inMemory: Settings()))
        // 没给菜单就都当左键
        #expect(click(icon) == ["面板"] && click(icon, .control) == ["面板"] && click(icon, right: true) == ["面板"] && click(icon, .command) == [])
        var asked = 0; icon.menu = { asked += 1; return NSMenu(title: "菜单") }
        #expect(click(icon) == ["面板"] && click(icon, .command) == [] && asked == 0); #expect(click(icon, right: true) == ["收起", "菜单"] && click(icon, .control) == ["收起", "菜单"] && asked == 2)
        // 读屏软件按的，没有鼠标事件
        var opened = false; icon.onClick = { _ in opened = true }; icon.press(nil); #expect(opened && asked == 2)
    }
    @Test func 右键点另一块屏上的图标_菜单摆在那边的图标下面() {
        func corner(_ x: CGFloat) -> CGPoint { StatusIcon.corner(CGRect(x: 1137, y: 1084, width: 55, height: 33), CGRect(x: 0, y: 0, width: 1728, height: 1117), CGRect(x: 1728, y: 37, width: 1920, height: 1080), bar: 30, CGPoint(x: x, y: 1103)) }
        // 两块屏的图标离右边一样远，按哪儿都摆在同一处；那边排得不一样，就跟着鼠标
        #expect(corner(3058) == CGPoint(x: 3052, y: 1078) && corner(3111) == corner(3058)); #expect(corner(2500) == CGPoint(x: 2467.5, y: 1078))
    }
    @Test func 暂停时图标上的钟照走_别的数一个不动() {
        _ = NSApplication.shared; let feed = Fixture.idle.feed(); var v = Settings(); v.paused = true; v.icon = .custom
        v.iconParts = [IconPart(.cpu, .ring), IconPart(.text, text: "{CPU} {内存}"), IconPart(.time, town: .city(City("Asia/Tokyo")), isNamed: true), IconPart(.text, text: "现在 {时间}")]
        let icon = StatusIcon(feed: feed, store: SettingsStore(inMemory: v)), was = icon.face.blocks; feed.turn(to: feed.now.time + 90); let now = icon.face.blocks
        // 前两块是读数，后两块是时间
        #expect(was.count == 4 && now.count == 4); #expect(zip(was, now).map { $0 == $1 } == [true, true, false, false])
    }
    /// 换语言由外面先办好（Tongue.use），再叫到这里
    @Test func 换了语言_图标上的字和念的都跟着换_不照旧的字留宽() {
        _ = NSApplication.shared; defer { Tongue.use(.zh) }; var v = Settings(); v.icon = .custom; v.iconParts = [IconPart(.memory, .used), IconPart(.cpu, tag: .word)]
        let store = SettingsStore(inMemory: v), icon = StatusIcon(feed: Fixture.idle.feed(), store: store), was = (icon.face, icon.said)
        func turn(_ l: Language) { Tongue.use(l, in: Bundle(path: #filePath.components(separatedBy: "/Packages/")[0] + "/App/Shared")!); store.edit { $0.language = l } }
        turn(.en); #expect(icon.said.hasPrefix("FastPeek, ") && !icon.said.contains { "\u{4E00}"..."\u{9FFF}" ~= $0 } && icon.face.width > was.0.width)
        turn(.zh); #expect(icon.face == was.0 && icon.said == was.1)
        // 两种语言写法一样的，前面那半句也要换
        store.edit { $0.icon = .cores }; let zh = icon.said; turn(.en); #expect(icon.said != zh && icon.said.hasPrefix("FastPeek, CPU"))
    }
    /// 藏没藏系统会记下来，留到下次打开，所以最后要让它露着
    @Test func 设置里关掉就藏起来_岛和球都收了又自己回来() {
        _ = NSApplication.shared; guard NSScreen.main != nil else { return }; var v = Settings(); v.ballOn = true; v.iconOn = false; let feed = Fixture.idle.feed(), store = SettingsStore(inMemory: v), icon = StatusIcon(feed: feed, store: store)
        // 藏着时没有地方可挨着，也不画；面板从别处开着也不管它
        feed.push(feed.now); icon.isOpen = true; icon.isOpen = false; #expect(icon.anchor == nil && icon.face == IconFace() && icon.said.isEmpty)
        store.edit { $0.ballOn = false }; #expect(icon.anchor != nil && icon.face.blocks.count == 1 && !icon.said.isEmpty); store.edit { $0.islandOn = true }; #expect(icon.anchor != nil, "开关是真的开回来了，再开岛它不会又没了"); store.edit { $0.iconOn = false }; #expect(icon.anchor == nil && icon.button == nil); store.edit { $0.iconOn = true }; #expect(icon.anchor != nil && icon.button != nil)
        store.edit { $0.islandOn = false; $0.iconOn = false }; #expect(icon.anchor != nil && store.value.iconOn)
    }
    /// 岛要收左边的图标时，得先把它挪到看得见的这边来
    @Test func 换个先后就挪地方_关掉再打开还站在那儿() async throws {
        _ = NSApplication.shared; guard NSScreen.main != nil else { return }; let store = SettingsStore(inMemory: Settings()), icon = StatusIcon(feed: Fixture.idle.feed(), store: store, name: "FastPeekIconMoves")
        func stop() async throws -> CGFloat { var was: CGFloat = -1, same = 0; for _ in 0..<60 where same < 6 { try await Task.sleep(for: .milliseconds(30)); let x = icon.anchor?.rect.maxX ?? -1; same = x == was && x > 100 ? same + 1 : 0; was = x }; return was }
        #expect(StatusIcon(feed: Fixture.idle.feed(), store: store).spotKey.hasSuffix(" FastPeekIcon"), "名字要自己起，用系统给的，真软件里挪不动")
        icon.move(to: 5000); let left = try await stop(); icon.move(to: 340); let right = try await stop(); #expect(right > left + 20, "\(left) \(right)")
        store.edit { $0.ballOn = true; $0.iconOn = false }; try await Task.sleep(for: .milliseconds(200)); store.edit { $0.iconOn = true }; let back = try await stop(); #expect(abs(back - right) < 1, "\(right) \(back)"); icon.forget()
    }
    /// 系统认死了一个名字站哪儿，写什么数都不理，重开也一样（macOS 27.0 上遇到过）。同一个数叫两回还没动，就换个名字
    @Test func 叫不动就换个名字_下回打开还用新的() async throws {
        _ = NSApplication.shared; guard NSScreen.main != nil else { return }; let icon = StatusIcon(feed: Fixture.idle.feed(), store: SettingsStore(inMemory: Settings()), name: "FastPeekIconStuck"); defer { icon.forget() }
        func go(_ n: Double) async throws -> CGFloat { icon.move(to: n); try await Task.sleep(for: .milliseconds(400)); return icon.anchor?.rect.maxX ?? -1 }
        func name() -> String { String(icon.spotKey.split(separator: " ").last!) }
        try await Task.sleep(for: .milliseconds(700)); let left = try await go(5000), right = try await go(340); #expect(right > left + 20 && name() == "FastPeekIconStuck", "\(left) \(right) \(name())")
        // 已经站在那儿了还叫它去，第一回照旧，第二回就当它是叫不动
        _ = try await go(340); #expect(name() == "FastPeekIconStuck"); let same = try await go(340); #expect(name() == "FastPeekIconStuck2" && abs(same - right) < 1, "\(name()) \(same) \(right)")
        let again = try await go(5000); #expect(name() == "FastPeekIconStuck2" && again < right - 20, "\(again)"); #expect(UserDefaults.standard.string(forKey: "FastPeekIconStuck name") == "FastPeekIconStuck2")
    }
    /// 岛一开就在最左边放小记号。没有位置的图标这时会往右跳好几格（macOS 27.0 量的）
    @Test func 新装的没存过位置_旁边放了东西也不乱跳() async throws {
        _ = NSApplication.shared; guard NSScreen.main != nil else { return }; let d = UserDefaults.standard, mark = StatusIcon.spotKey("FastPeekMarkTest"); d.removeObject(forKey: StatusIcon.spotKey("FastPeekIconNew"))
        let icon = StatusIcon(feed: Fixture.idle.feed(), store: SettingsStore(inMemory: Settings()), name: "FastPeekIconNew"); try await Task.sleep(for: .milliseconds(700)) // 前一条测试的图标要过三百多毫秒才走干净
        let was = try #require(icon.anchor?.rect.maxX)
        d.set(9000.0, forKey: mark); let i = NSStatusBar.system.statusItem(withLength: 2); i.autosaveName = "FastPeekMarkTest"; i.isVisible = true; try await Task.sleep(for: .milliseconds(300)); let now = try #require(icon.anchor?.rect.maxX)
        NSStatusBar.system.removeStatusItem(i); d.removeObject(forKey: mark); icon.forget(); #expect(now < was + 20, "\(was) \(now)")
    }
    /// 两头的数都是量来的：刘海右边到 956.5，窗口左边在 976 还看得见，在 967 已经没了
    @Test func 被刘海挡没挡住_照窗口的位置分() {
        #expect(!StatusIcon.isCut(left: 976, notch: 956.5)); #expect(StatusIcon.isCut(left: 967, notch: 956.5)); #expect(!StatusIcon.isCut(left: 0, notch: nil))
    }
    /// 藏没藏系统会记下来，留到下次打开，所以最后要让它露着
    @Test func 被刘海挡住了说一声_没变就不再说() async throws {
        _ = NSApplication.shared; guard NSScreen.main != nil else { return }; let feed = Fixture.idle.feed(), t = feed.now.time, store = SettingsStore(inMemory: Settings()), icon = StatusIcon(feed: feed, store: store)
        var at: (left: CGFloat, notch: CGFloat?)? = (900, 956.5), said: [Bool] = []; icon.spot = { at }; icon.onCut = { said.append($0) }
        func turned(_ on: Bool) async throws -> Bool { for _ in 0..<60 where icon.isCut != on { try await Task.sleep(for: .milliseconds(50)) }; return icon.isCut == on }
        // 刚摆好；自己变宽变窄；没收到挪动的消息，过了整分钟
        #expect(!icon.isCut); #expect(try await turned(true)); at = (1000, 956.5); store.edit { $0.icon = .memory }; #expect(try await turned(false)); feed.turn(to: t); at = (900, 956.5); feed.turn(to: t + 60); #expect(try await turned(true)); #expect(said == [true, false, true])
        // 自己关掉的不算；再打开还是放不下
        store.edit { $0.ballOn = true; $0.iconOn = false }; #expect(try await turned(false)); store.edit { $0.iconOn = true }; #expect(try await turned(true)); #expect(said == [true, false, true, false, true])
        // 还在挪，说不准，照上一次的；到了没有刘海的屏上就又看得见
        said = []; at = nil; icon.look(); #expect(icon.isCut && said.isEmpty); at = (900, nil); icon.look(); icon.look(); #expect(!icon.isCut && said == [false])
    }
    @Test func 有新版_图标后面多一个小箭头_念的也说_以后再说就收掉() {
        _ = NSApplication.shared; let feed = Fixture.idle.feed(), icon = StatusIcon(feed: feed, store: SettingsStore(inMemory: Settings())), was = (icon.face, icon.said)
        feed.fresh = .init(version: "0.2.0", build: "2", notes: "", bytes: 1); #expect(!was.0.isFresh && icon.face.isFresh && icon.face.blocks == was.0.blocks && icon.said == was.1 + "，有新版 0.2.0"); feed.fresh = nil; #expect(icon.face == was.0 && icon.said == was.1)
    }
    @Test func 设置一改图标就跟着变_不用等下一秒() {
        _ = NSApplication.shared; let store = SettingsStore(inMemory: Settings()), icon = StatusIcon(feed: Fixture.idle.feed(), store: store), was = icon.face; store.edit { $0.icon = .memory }; #expect(icon.face != was); store.edit { $0.paused = true }; #expect(icon.face.isPaused)
        store.edit { $0.off = [.memory] }; #expect(icon.face.blocks == [[.sign(.layers)]])
    }
} }

@Suite struct 面板主页 {
    func page(_ f: Fixture = .idle, _ t: Topic = .temperature, act: PanelActions = PanelActions(), set: (inout Settings) -> Void = { _ in }) -> (MainPage, Feed) {
        let feed = f.feed(); var v = Settings(); set(&v); let p = MainPage(feed: feed, ink: .light, act: act, topic: t, settings: v); p.refresh(feed); return (p, feed)
    }
    /// 最要紧的在前；一样要紧时照温度、内存、电池、磁盘、CPU、GPU
    @Test func 打开时先看最要紧的那一项() {
        var s = Fixture.idle.snapshot; #expect(MainPage.worst(s) == .temperature)
        for (t, set) in [(Topic.gpu, { $0.gpu.use = 85 }), (.cpu, { $0.cpu.user = 85; $0.cpu.system = 0 }), (.disk, { $0.disk.volumes[0].free = 0.08 * $0.disk.volumes[0].total; $0.disk.volumes[0].purgeable = 0 }), (.battery, { $0.battery!.percent = 30; $0.battery!.state = .unplugged }), (.memory, { $0.memory.pressure = .warn }), (.temperature, { $0.cpu.temperature = 85 })] as [(Topic, (inout Snapshot) -> Void)] {
            set(&s); #expect(s.level(t) == .warn && MainPage.worst(s) == t, "\(t) \(s.level(t))")
        }
        // 更要紧的盖过次序在前的；关掉的不算；都没事就是中间那一项
        s.gpu.use = 98; #expect(MainPage.worst(s) == .gpu); s.memory.pressure = .critical; #expect(MainPage.worst(s) == .memory && MainPage.worst(s, off: [.memory]) == .gpu && MainPage.worst(s, off: [.memory, .gpu]) == .temperature)
        s = Fixture.idle.snapshot; s.cpu.temperature = nil; #expect(MainPage.worst(s) == .cpu)
    }
    @Test func 点一下换项_再点一下进细项() {
        var act = PanelActions(), entered: [Topic] = []; act.detail = { entered.append($0) }; let (p, _) = page(act: act); var picked: [Topic] = []; p.onPick = { picked.append($0) }
        p.choose(.memory); #expect(p.topic == .memory && picked == [.memory] && entered.isEmpty); p.choose(.memory); #expect(entered == [.memory] && picked == [.memory])
    }
    @Test func 看着电池时电池没了_换到要紧的那项() {
        let (p, feed) = page(.idle, .battery); #expect(p.topic == .battery); var s = feed.now; s.battery = nil; feed.load(s, trail: feed.trail, procs: feed.procs, day: feed.day); p.refresh(feed); #expect(p.topic == .temperature)
    }
    @Test(arguments: Topic.allCases) func 什么都读不到也有话说(_ t: Topic) {
        let feed = Feed(), p = MainPage(feed: feed, ink: .dark, act: PanelActions(), topic: t); p.refresh(feed); #expect(MainPage.isMissing(t, feed)); #expect(p.frame.height == 675)
    }
    @Test func 关掉的类不出现_剩下的重新排() {
        func plan(_ off: Topic..., lack: Bool = false) -> MainPage.Plan { var s = Fixture.idle.snapshot; if lack { s.battery = nil; s.cpu.temperature = nil }; return .init(s, off: Set(off)) }
        let p = plan(); #expect(p.centre == .temperature && p.left == [.cpu, .gpu] && p.right == [.memory, .battery] && p.flows == [.network, .disk])
        // 中间没有温度就换下一个；一边空了，从另一边匀一个过来
        #expect(plan(.temperature).centre == .cpu && plan(.temperature).left == [.gpu] && plan(lack: true).centre == .cpu && plan(lack: true).right == [.memory] && plan(.cpu, lack: true).centre == .temperature)
        let a = plan(.cpu, .gpu); #expect(a.left == [.memory] && a.right == [.battery]); let b = plan(.memory, .battery); #expect(b.left == [.cpu] && b.right == [.gpu]); #expect(MainPage.worst(Fixture.busy.snapshot, off: [.temperature, .memory]) == .cpu)
    }
    @Test func 页有多高跟着放了什么走() {
        func height(_ set: (inout Settings) -> Void) -> CGFloat { page(set: set).0.frame.height }; let city = City("Asia/Tokyo"), rings: Set<Topic> = [.temperature, .cpu, .gpu, .memory, .battery]
        #expect(height { _ in } == 675 && height { $0.cities = [city] } == 712 && height { $0.homeCity = city } == 712 && height { $0.panelRows = 8 } == 753 && height { $0.off = [.network, .disk] } == 572 && height { $0.off = rings } == 455)
        #expect(height { $0.off = Set(Topic.allCases) } == 112 && height { $0.off = Set(Topic.allCases); $0.cities = [city] } == 157)
    }
    @Test func 只留电池_电池读到了再长出来() {
        let feed = Feed(); var v = Settings(); v.off = Set(Topic.allCases).subtracting([.battery]); let p = MainPage(feed: feed, ink: .light, act: PanelActions(), topic: .temperature, settings: v); var told = 0; p.onResize = { told += 1 }
        p.refresh(feed); #expect(p.frame.height == 112 && told == 0); feed.load(Fixture.idle.snapshot, trail: Trail(), procs: Procs(), day: feed.day); p.refresh(feed); #expect(p.frame.height == 572 && told == 1 && p.topic == .battery)
    }
    @Test func 时钟那一行_三个一起放不下_先都不写明天_再截长的名字() {
        func row(_ time: Amount, _ cities: (String, String)...) -> [[TextLine.Run]] { ClockRow.runs(cities.map { (name: $0.0, mark: "", day: $0.1, time: time) }, .light, room: 360) }
        func text(_ r: [[TextLine.Run]]) -> [String] { r.map { $0.map(\.text).joined(separator: "|") } }; func wide(_ r: [[TextLine.Run]]) -> [CGFloat] { r.map { TextLine($0).width } }
        #expect(text(row(Amount("10:42", "上午"), ("东京", "明天"), ("悉尼", "明天"), ("纽约", ""))) == ["东京| 明天|10:42|上午", "悉尼| 明天|10:42|上午", "纽约|10:42|上午"])
        // 名字长的那个占用短的省下的地方；只有一两个城市时更宽
        let a = row(Amount("10:42", "PM"), ("San Francisco", ""), ("London", ""), ("Tokyo", "")); #expect(text(a)[0] == "San Francisco|10:42|PM" && wide(a)[0] > 114 && a.allSatisfy { $0[0].limit == .infinity })
        let b = row(Amount("10:42:08", "上午"), ("东京", "明天"), ("悉尼", "明天"), ("奥克兰", "明天")); #expect(text(b) == ["东京|10:42:08|上午", "悉尼|10:42:08|上午", "奥克兰|10:42:08|上午"] && b.allSatisfy { $0[0].limit == .infinity })
        // 只截长的，短的照写；省出来的都给长的，空不出一个字
        let c = row(Amount("10:42:08", "下午"), ("布宜诺斯艾利斯", "明天"), ("洛杉矶", ""), ("东京", "明天")); #expect(TextLine([c[0][0]]).width < 76 && TextLine([c[1][0]]).width > 32 && (330...342).contains(wide(c).reduce(0, +)))
        for n in 1...3 { let d = ClockRow.runs(Array(repeating: (name: "一个名字特别特别特别特别特别特别特别特别特别特别长的城市", mark: "主时区", day: "明天", time: Amount("10:42:08", "下午")), count: n), .light, room: 360); #expect(wide(d).reduce(0, +) <= 360 - 9 * CGFloat(n - 1) && d.allSatisfy { $0.count == 3 }) }
    }
    /// 主时区排第一，选过的没加进城市也写上。写不下时“本机”先让给昨天、明天，再把标记都省了
    @Test func 时钟那一行_标主时区和本机() {
        let feed = Feed(); var s = Snapshot(); s.time = ISO8601DateFormatter().date(from: "2026-12-22T07:08:00Z")!; feed.push(s); func zone(_ id: String) -> TimeZone { TimeZone(identifier: id)! }
        func row(_ cities: [City], home: City?, in system: String, _ h: HourStyle = .h24) -> (said: String, drawn: [String]) {
            var v = Settings(); v.cities = cities; v.homeCity = home; v.hours = h; let r = ClockRow(v, .light, home: zone(home?.zone ?? system), system: zone(system)); r.refresh(feed)
            return (r.accessibilityLabel()!, r.layer!.sublayers!.compactMap { ($0 as? TextLine)?.words })
        }
        let shanghai = City("Asia/Shanghai"), seattle = City("America/Los_Angeles", name: "西雅图"), london = City("Europe/London"), tokyo = City("Asia/Tokyo")
        #expect(row([seattle, london], home: shanghai, in: seattle.zone) == ("时钟，上海 主时区 15:08，西雅图 本机 昨天 23:08，伦敦 7:08", ["上海 主时区15:08", "西雅图 本机 昨天23:08", "伦敦7:08"]))
        #expect(row([tokyo, seattle, london, shanghai], home: shanghai, in: seattle.zone).drawn == ["上海 主时区15:08", "东京16:08", "西雅图 本机 昨天23:08"] && row([tokyo, london], home: nil, in: shanghai.zone).drawn == ["东京16:08", "伦敦7:08"] && row([tokyo, shanghai], home: nil, in: shanghai.zone).drawn == ["上海 主时区15:08", "东京16:08"])
        // 钟一样的两处不写“本机”
        #expect(row([tokyo], home: shanghai, in: "Asia/Singapore").drawn == ["上海 主时区15:08", "东京16:08"]); #expect(row([tokyo, City("Asia/Singapore")], home: shanghai, in: "Asia/Singapore").drawn == ["上海 主时区15:08", "东京16:08", "新加坡15:08"])
        // 只有主时区一个，加没加进城市都一样：右头写那边几月几日。只有别的城市就不写
        for cities in [[], [shanghai]] { #expect(row(cities, home: shanghai, in: seattle.zone) == ("时钟，上海 主时区 15:08，12 月 22 日 星期二", ["上海 主时区15:08", "12 月 22 日 星期二"])) }
        #expect(row([tokyo], home: nil, in: shanghai.zone).drawn == ["东京16:08"])
        #expect(row([seattle, london], home: shanghai, in: seattle.zone, .h12).drawn == ["上海 主时区3:08下午", "西雅图 昨天11:08下午", "伦敦7:08上午"])
        let tight = row([City("America/Argentina/Buenos_Aires"), seattle], home: shanghai, in: seattle.zone, .h12); #expect(tight.drawn == ["上海3:08下午", "布宜诺斯艾利斯4:08上午", "西雅图 昨天11:08下午"] && tight.said.contains("西雅图 本机 昨天"))
    }
    /// 日子照那座城市的，过了那边的零点就换。英文照系统的写法
    @Test func 时钟那一行_只有主时区_日子跟着那边走_英文也放得下() {
        let feed = Feed(); var s = Snapshot(), v = Settings(); v.homeCity = City("Pacific/Auckland"); v.hours = .h12; let zone = TimeZone(identifier: "Pacific/Auckland")!; s.time = ISO8601DateFormatter().date(from: "2026-09-22T11:59:00Z")!; feed.push(s)
        func words(_ r: ClockRow) -> [TextLine] { r.refresh(feed); return r.layer!.sublayers!.compactMap { $0 as? TextLine } }
        let row = ClockRow(v, .light, home: zone); #expect(words(row).count == 2 && row.accessibilityLabel()?.hasSuffix("9 月 22 日 星期二") == true); feed.turn(to: feed.now.time + 60); #expect(words(row).count == 2 && row.accessibilityLabel()?.hasSuffix("9 月 23 日 星期三") == true)
        Tongue.use(.en, in: Bundle(path: #filePath.components(separatedBy: "/Packages/")[0] + "/App/Shared")!); defer { Tongue.use(.zh) }
        let en = ClockRow(v, .light, home: zone), l = words(en).map { $0.frame.insetBy(dx: 2, dy: 0) }; #expect(en.accessibilityLabel()?.hasSuffix("Wednesday, Sep 23") == true); #expect(l[0].minX == 8 && l[0].maxX + 9 <= l[1].minX && l[1].maxX <= 369, "\(l)")
    }
    @Test(arguments: [HourStyle.h24, .h12]) func 时钟那一行不写秒_一分钟里一动不动_谁也不压着谁(_ h: HourStyle) {
        var v = Settings(); v.hours = h; v.clockSeconds = true; let feed = Fixture.idle.feed(), t = Date(timeIntervalSince1970: (feed.now.time.timeIntervalSince1970 / 60).rounded(.down) * 60)
        for all in [["America/Argentina/Buenos_Aires", "America/Los_Angeles", "Asia/Tokyo"], ["Asia/Tokyo", "Europe/London", "America/New_York"], ["America/Los_Angeles", "Asia/Tokyo"], ["Asia/Tokyo"]] {
            v.cities = all.map { City($0) }; let row = ClockRow(v, .light)
            // 字的两边各多留 2 点，不算在里面
            func at(_ n: Int) -> [CGRect] { feed.turn(to: t + Double(n)); row.refresh(feed); return row.layer!.sublayers!.compactMap { ($0 as? TextLine)?.frame.insetBy(dx: 2, dy: 0) } }
            let one = at(0), said = row.accessibilityLabel(); #expect(one.count == all.count && one[0].minX == 8 && one.allSatisfy { $0.maxX <= 369 } && zip(one, one.dropFirst()).allSatisfy { $0.maxX + 7 <= $1.minX }, "\(one)")
            for n in 1..<60 { #expect(at(n) == one) }; #expect(row.accessibilityLabel() == said && said?.hasSuffix(WorldClock.time(t, v.cities.last!.timeZone, h)) == true)
        }
    }
    /// 圈里居中的只是数字，不给位数多的时候留地方；度的圈挂在外面
    @Test(arguments: [Fixture.idle, .busy]) func 圈里的数在正中(_ f: Fixture) throws {
        let (p, _) = page(f)
        for (t, x, shift) in [(Topic.cpu, CGFloat(52), CGFloat(1)), (.memory, 348, 1), (.temperature, 200, 0)] {
            let b = try #require(p.subviews.lazy.compactMap { $0 as? Press }.first { $0.accessibilityLabel()?.hasPrefix(t.name) == true })
            // 表盘后面那一块就是数
            let v = b.subviews[1], line = try #require(v.layer?.sublayers?.first as? TextLine), box = line.frame.insetBy(dx: 2, dy: 0).offsetBy(dx: b.frame.minX + v.frame.minX, dy: 0)
            let number = t == .temperature ? CGRect(x: box.minX, y: 0, width: box.width - TextLine("°", Fonts.number(52), Ink.light.ink).width, height: 1) : box; #expect(abs(number.midX - x - shift) <= 1, "\(t) \(number.midX)")
        }
    }
    @Test func 两格速度_中文照稿子_英文也不出边() {
        func cells(_ l: Language) -> [CGFloat] {
            Tongue.use(l, in: Bundle(path: #filePath.components(separatedBy: "/Packages/")[0] + "/App/Shared")!); defer { Tongue.use(.zh) }
            // 两样都是最宽的：三位数加 MB/s
            let feed = Fixture.busy.feed(); var s = feed.now; s.disk.read = 888e6; s.disk.write = 888e6; feed.load(s, trail: feed.trail, procs: feed.procs, day: feed.day); let p = MainPage(feed: feed, ink: .light, act: PanelActions(), topic: .cpu); p.refresh(feed)
            let b = p.subviews.compactMap { $0 as? Press }.first { $0.accessibilityLabel()?.hasPrefix(Topic.disk.name) == true }!, numbers = b.subviews.compactMap { $0 as? Number }
            return numbers.flatMap { [$0.frame.minX, $0.frame.minX + $0.width] }
        }
        let zh = cells(.zh), en = cells(.en); #expect(zh.count == 4 && zh[2] == 94 + TextLine("读", Fonts.text(Size.note), Ink.light.ink).width + 5); #expect(en.count == 4 && en[3] <= 172.5 && en[1] + 7 <= en[2] - TextLine("Read", Fonts.text(Size.note), Ink.light.ink).width, "\(en)")
    }
    /// 小圆环底下那句限宽 84，写不下会截成“Pressure crit…”
    @Test func 面板主页_圆环底下那句_中英文都写得全() {
        for l in [Language.zh, .en] {
            Tongue.use(l, in: Bundle(path: #filePath.components(separatedBy: "/Packages/")[0] + "/App/Shared")!); defer { Tongue.use(.zh) }
            var all: [String] = []; for use in [3.0, 40, 85, 99] { var s = Fixture.busy.snapshot; s.cpu.user = use; s.cpu.system = 0; all.append(s.remark(.cpu).text) }
            for p in 0...2 { var s = Fixture.busy.snapshot; s.memory.pressure = .init(rawValue: p); all.append(s.remark(.memory).text) }
            for (state, min) in [(Battery.State.plugged, nil), (.charging, nil), (.charging, 599), (.unplugged, nil), (.unplugged, 599)] as [(Battery.State, Double?)] { var s = Fixture.busy.snapshot; s.battery?.state = state; s.battery?.minutes = min; all.append(s.remark(.battery).text) }
            for t in all { let w = TextLine(t, Fonts.text(Size.note), Ink.light.ink).width; #expect(w <= 84, "\(t) 宽 \(w)") }
        }
    }
    @Test func 名单还没读到时先占着位置_暂停着就写明白() {
        /// 有没有灰条、写没写“暂无读数”；名单来了以后灰条收没收
        func look(_ paused: Bool) -> [Bool] {
            let feed = Feed(); var v = Settings(); v.paused = paused; let p = MainPage(feed: feed, ink: .light, act: PanelActions(), topic: .cpu, settings: v); p.refresh(feed)
            func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }; func has() -> Bool { all(p).contains { $0 is Bones } }
            let was = [has(), all(p).contains { $0 is Word && ($0.layer?.sublayers?.first as? TextLine)?.words == "暂无读数" }]; feed.load(Fixture.idle.snapshot, trail: Trail(), procs: Fixture.idle.procs, day: feed.day); p.refresh(feed); return was + [!has()]
        }
        #expect(look(false) == [true, false, true] && look(true) == [false, true, true])
    }
    @Test func 城市各是几点_暂停时钟照样走() {
        let zone = TimeZone(identifier: "Asia/Tokyo")!, (p, feed) = page { $0.cities = [City("Asia/Tokyo")]; $0.hours = .h24 }
        func isAt(_ t: Date) -> Bool { p.subviews.lazy.compactMap { $0 as? ClockRow }.first?.accessibilityLabel()?.hasSuffix(WorldClock.time(t, zone, .h24)) == true }
        #expect(isAt(feed.now.time)); let later = feed.now.time + 5400; feed.turn(to: later); p.refresh(feed); #expect(isAt(later))
    }
}

/// 画的是什么字
private extension TextLine {
    private var all: [Run] { Swift.Mirror(reflecting: self).children.first { $0.label == "runs" }!.value as! [Run] }
    var words: String { all.map(\.text).joined() }
    /// 有一截没写全
    var isCut: Bool { all.contains { $0.text.hasSuffix("…") || ($0.text as NSString).size(withAttributes: [.font: $0.font]).width > $0.limit + 0.5 } }
}
/// 从左到右
private extension Notice { var buttons: [Press] { subviews.compactMap { $0 as? Press }.sorted { $0.frame.minX < $1.frame.minX } } }

@Suite struct 最上面那一条 {
    @Test func 数停在什么时候_隔了天写上日期_没读过就直说() {
        let feed = Feed(); func say() -> String { PanelController.halted(feed, .main) }; #expect(say() == "暂无读数")
        // 只开着网络那一类，读到过网速也算读过
        var s = Snapshot(), day = Calendar.current.startOfDay(for: s.time); day += 15 * 3600 + 120; s.time = day; s.network.down = 1; feed.push(s); #expect(say() == "数停在 15:02")
        feed.turn(to: day + 86400); #expect(say() == "数停在 \(Format.date(day)) 15:02"); #expect(PanelController.halted(feed, .clock) == "")
    }
    @Test func 三种各有各的按钮_都只占一行() throws {
        func buttons(_ b: Banner, _ log: @escaping (String) -> Void) -> [Press] { let n = b.strip(.light, later: { log("以后") }, go: { log("去") }); #expect(n.frame.size == CGSize(width: 372, height: 40)); return n.buttons }
        var log: [String] = []; let fresh = buttons(.fresh("10.12.13")) { log.append($0) }, paused = buttons(.paused("数停在 12 月 21 日 17:42")) { log.append($0) }
        #expect(fresh.compactMap { $0.accessibilityLabel() } == ["稍后", "更新"] && paused.compactMap { $0.accessibilityLabel() } == ["继续"]); (fresh + paused).forEach { $0.onPress?() }; #expect(log == ["以后", "去", "去"]); log = []
        let updated = buttons(.updated("10.12.13")) { log.append($0) }; #expect(updated.compactMap { $0.accessibilityLabel() } == ["查看更新内容", "关闭"]); updated.forEach { $0.onPress?() }; #expect(log == ["去", "以后"])
    }
}

/// 岛和球都看不见时，从图标下面落下来的那张小卡。窗口只建不开，屏幕上什么都没有
@Suite struct 图标下的提醒 {
    let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117), icon = CGRect(x: 1400, y: 1084, width: 60, height: 33), size = CGSize(width: 280, height: 74)
    private func card(_ a: Alert, _ feed: Feed = Fixture.busy.feed(), ink: Ink = .light) -> AlertCard {
        _ = NSApplication.shared; let c = AlertCard(a, feed, ink: ink); c.place(Placing.card(c.face.frame.size, under: icon, on: screen, bar: 33), on: screen); return c
    }
    private func lines(_ f: AlertFace) -> [TextLine] { f.layer!.sublayers!.compactMap { $0 as? TextLine } }
    /// 表盘里的数、第一行、第二行
    private func words(_ f: AlertFace) -> [String] { lines(f).map(\.words) }

    @Test func 摆在图标正下方_离菜单栏八点_不出屏() {
        func at(_ i: CGRect, on s: CGRect? = nil, bar: CGFloat = 33) -> CGRect { Placing.card(size, under: i, on: s ?? screen, bar: bar) }
        #expect(at(icon) == CGRect(x: 1290, y: 1117 - 41 - 74, width: 280, height: 74)); #expect(at(icon.offsetBy(dx: 260, dy: 0)).maxX == 1718); #expect(at(CGRect(x: 5, y: 1084, width: 40, height: 33)).minX == 10)
        // 图标在第二块屏上，就落在那块屏
        #expect(at(CGRect(x: 3000, y: 1087, width: 60, height: 30), on: CGRect(x: 1728, y: 37, width: 1920, height: 1080), bar: 30) == CGRect(x: 2890, y: 1117 - 38 - 74, width: 280, height: 74))
    }
    @Test func 面板开着就挪到旁边_先左后右_都放不下才压在上面() {
        func at(_ p: CGRect) -> CGRect { Placing.card(size, under: icon, beside: p, on: screen, bar: 33) }
        let p = CGRect(x: 1230, y: 400, width: 400, height: 676); #expect(at(p) == CGRect(x: 1230 - 8 - 280, y: p.maxY - 74, width: 280, height: 74))
        // 左边放不下放右边；两边都放得下时放左边
        #expect(at(p.offsetBy(dx: 100 - 1230, dy: 0)).minX == 508 && at(p.offsetBy(dx: 600 - 1230, dy: 0)).maxX == 592)
        // 从两侧的球开着的面板在屏幕中间，也跟它上沿对齐
        #expect(at(CGRect(x: 1262, y: 100, width: 400, height: 676)).maxY == 776); #expect(Placing.card(size, under: CGRect(x: 300, y: 768, width: 60, height: 33), beside: CGRect(x: 130, y: 100, width: 400, height: 660), on: CGRect(x: 0, y: 0, width: 660, height: 800), bar: 33) == CGRect(x: 190, y: 685, width: 280, height: 74))
    }
    /// 全屏、自动隐藏时，菜单栏的窗口不在屏幕上那份单子里，或者滑到了屏幕外头
    @Test func 菜单栏没露着就不算看得见() {
        let bar = CGRect(x: 0, y: 1084, width: 1728, height: 33), other = CGRect(x: 1728, y: 1087, width: 1920, height: 30); func out(_ b: [CGRect]) -> Bool { StatusIcon.isOut(icon, on: screen, b) }
        #expect(out([other, bar]) && !out([]) && !out([other]) && !out([bar.offsetBy(dx: 0, dy: 33)]))
    }
    @Test func 过热和稿子一样_数跟着变() {
        let feed = Fixture.busy.feed(), f = card(Alert(.heat, since: feed.now.time), feed).face
        #expect(f.frame.size == size && words(f) == ["101°", "温度过高，系统正在降速", "Final Cut Pro 耗电最高 33 W"] && f.said == "温度过高，系统正在降速，Final Cut Pro 耗电最高 33 W" && f.accessibilityLabel() == f.said)
        var s = feed.now; s.cpu.temperature = 97; feed.push(s); feed.push(Procs()); f.refresh(feed); #expect(words(f) == ["97°", "温度过高，系统正在降速", ""] && f.said == "温度过高，系统正在降速")
        // 只剩一行时，字挪到正中间
        #expect(abs(lines(f)[1].frame.midY - 37) < 3)
    }
    /// 标题里写了是谁的，下面一行不再写一遍；有软件的前面放它的图标
    @Test func 说的是谁只写一遍() {
        let feed = Fixture.busy.feed(), who = feed.procs.all.first { $0.name == "Safari" }!.name; func say(_ a: Alert) -> ([String], Bool) { let f = card(a, feed).face; return (words(f), f.layer!.sublayers!.contains { !($0 is TextLine) && $0.contents != nil }) }
        #expect(say(Alert(.runaway, who: who, value: 1.2, since: feed.now.time)) == (["96%", "Safari 持续占用 CPU", "占满 1.2 个核"], true)); #expect(say(Alert(.low, who: "鼠标", value: 14, since: feed.now.time)) == (["14%", "鼠标 电量低", "只剩 14%"], false))
        // 名字长到第一行放不下：换成短的那句，名字写到下面一行，太长只截名字
        let long = say(Alert(.low, who: "一个名字特别特别特别特别特别特别长的蓝牙设备", value: 14, since: feed.now.time)).0; #expect(long[1] == "蓝牙设备电量低" && long[2].hasPrefix("一个名字") && long[2].hasSuffix("… 只剩 14%"), "\(long)")
    }
    /// 每一种都有图：有满格的画表盘，没有的放小图标；字不出边，第一行不压着叉
    @Test(arguments: [false, true]) func 每种提醒都有图_都放得下(_ english: Bool) {
        if english { Tongue.use(.en, in: Bundle(path: #filePath.components(separatedBy: "/Packages/")[0] + "/App/Shared")!) }; defer { Tongue.use(.zh) }
        let feed = Fixture.busy.feed(), t = feed.now.time
        for name in ["Safari", "一个名字特别特别长的软件 With A Very Long Name"] {
            let own = [Alert(.heat, since: t), Alert(.memory, value: 2, since: t), Alert(.disk, value: 49.6, since: t), Alert(.runaway, who: name, value: 11.4, since: t), Alert(.offline, value: 1, since: t), Alert(.low, value: 19, since: t), Alert(.low, who: name, value: 14, since: t), Alert(.full, value: 80, since: t), Alert(.moved, who: L("本机 IP 换成 %@", "192.0.2.144"), since: t)]
            for a in own + Watch.What.allCases.map({ Alert(.watch, value: 3200, since: t, watch: Watch($0, above: true, $0 == .fan ? 3000 : 100, minutes: 120)) }) {
                let f = card(a, feed).face, what = "\(a.kind) \(a.watch?.what.rawValue ?? "") \(words(f))", dial = f.subviews.first { $0 is Dial }, picture = dial ?? f.subviews.first { $0 is Glyph }, all = lines(f), text = all.suffix(2)
                #expect(picture != nil && (dial != nil) == (a.dial(feed.now) != nil), "\(what)"); #expect(f.frame.height == (dial == nil || a.topic == .temperature ? 74 : 84), "\(what)")
                // 字的两边各多留 2 点，不算在里面
                let r = text.map { $0.frame.insetBy(dx: 2, dy: 0) }, left = (picture!.frame.maxX + 8).rounded(); #expect(r[0].minX >= left && r[1].minX >= left && r[0].maxX <= 240.5 && r[1].maxX <= 266.5, "\(what) \(r)"); #expect(all.dropLast(2).allSatisfy { let n = $0.frame.insetBy(dx: 2, dy: 0); return n.minX >= 19 && n.maxX <= 65 }, "\(what) 数压着圈了 \(all[0].frame)")
                if name == "Safari" { #expect(text.allSatisfy { !$0.isCut }, "\(what) 截掉了") }
            }
        }
    }
    @Test func 鼠标停着不收_移开两秒半后收() {
        let c = card(Alert(.heat, since: Date())); var done = 0, at = CGPoint(x: 1300, y: 1010); c.onDone = { done += 1 }; c.mouse = { at }; #expect(AlertCard.stay == 9 && c.spot.contains(at) && c.left == nil)
        // 到点时还停在上面：过一会儿再看。移开了重新数，不照先前剩下的
        c.look(); #expect(done == 0 && abs((c.left ?? 0) - 2.5) < 0.1); c.leave(); #expect(c.left == nil)
        let d = card(Alert(.heat, since: Date())); d.onDone = { done += 1 }; d.mouse = { at }; d.face.over(true); #expect(d.left == nil); d.face.over(false); #expect(abs((d.left ?? 0) - 2.5) < 0.1)
        at.x = 1200; d.look(); #expect(done == 1); d.leave()
    }
    @Test func 点它去看_点叉收起_不接键盘() throws {
        let c = card(Alert(.heat, since: Date())); var log: [String] = []; c.onOpen = { log.append("看") }; c.onDone = { log.append("收") }
        #expect(!c.canBecomeKey && !c.canBecomeMain && c.styleMask.contains(.nonactivatingPanel)); let x = try #require(c.face.superview?.subviews.last as? Press); #expect(x.accessibilityLabel() == "关闭" && x.frame == CGRect(x: 248, y: 8, width: 24, height: 24))
        c.face.onPress?(); x.onPress?(); #expect(log == ["看", "收"]); c.leave(); #expect(c.contentView == nil || c.contentView!.subviews.isEmpty)
    }
    @Test func 换深浅还在原处_说的一样_点了照样管用() {
        let c = card(Alert(.heat, since: Date())), was = (c.spot, c.frame, c.face.said), old = c.face; var n = 0; c.onOpen = { n += 1 }; c.turn(.dark)
        #expect(c.ink.isDark && c.face !== old && c.spot == was.0 && c.frame == was.1 && c.face.said == was.2 && c.face.superview?.layer?.backgroundColor == Ink.dark.paper); c.face.onPress?(); #expect(n == 1); c.leave()
    }
    @Test func 收了以后什么都不留() {
        weak var face: AlertFace?; let feed = Fixture.busy.feed(); autoreleasepool { let c = card(Alert(.heat, since: Date()), feed); face = c.face; c.leave() }
        #expect(face == nil && feed.needs.isEmpty)
    }
}

/// 窗口真的会开，只是全透明，跑测试时屏幕上看不见
/// 大小说变就变的假屏。断言失败时测试库要打印它，系统自己的描述遇到假的会崩
private nonisolated final class Resized: NSScreen {
    var now = CGRect(x: 0, y: 0, width: 1234, height: 777)
    override var frame: NSRect { now }; override var visibleFrame: NSRect { now.insetBy(dx: 0, dy: 33) }; override var debugDescription: String { "假屏 \(now)" }
}

extension 上屏的 { @Suite struct 面板开合 {
    func make(_ feed: Feed = Fixture.idle.feed(), _ store: SettingsStore = SettingsStore(inMemory: Settings()), frame: @escaping (CGRect?) -> Void = { _ in }) -> PanelController {
        let p = PanelController(feed: feed, store: store); p.onFrame = { [unowned p] in p.page?.window?.alphaValue = 0; frame($0) }; return p
    }
    /// 从左边那条岛点开，不碰菜单栏图标
    func island(_ y: CGFloat = 500) -> Anchor? { NSScreen.main.map { Anchor(.island, CGRect(x: $0.frame.minX, y: $0.frame.minY + y, width: 30, height: 100), .left, $0) } }
    func ball() -> Anchor? { NSScreen.main.map { Anchor(.ball, CGRect(x: $0.frame.maxX - 56, y: $0.frame.minY + 300, width: 56, height: 56), .right, $0) } }

    @Test func 开合_换页_挪地方_收起后放掉() async throws {
        _ = NSApplication.shared; guard let island = island(), let ball = ball() else { return }
        var at: [CGRect?] = []; let feed = Fixture.idle.feed(), panel = make(feed) { at.append($0) }
        panel.toggle(from: island); #expect(panel.isOpen && at.last??.minX == island.rect.maxX + 10); #expect(feed.needs.contains(.procs)); #expect(!panel.icon.isOpen)
        weak let first = panel.page as? MainPage; first?.choose(.memory); first?.choose(.memory); #expect(!(panel.page is MainPage))
        // 从别处点：挪过去，还在那一页；细项里按 Esc 先回主页，还选着那一项，再按才收起
        panel.toggle(from: ball); #expect(panel.isOpen && at.last??.maxX == ball.rect.minX - 10 && !(panel.page is MainPage)); panel.escape(); #expect((panel.page as? MainPage)?.topic == .memory); panel.escape(); #expect(!panel.isOpen && at.last == .some(nil) && feed.needs.isEmpty)
        panel.show(.memory, from: island, hint: true); #expect((panel.page as? MainPage)?.topic == .memory); panel.toggle(from: island); #expect(!panel.isOpen)
        try await Task.sleep(for: .milliseconds(500)); #expect(first == nil)
    }
    @Test func 快捷键直接进细项_回得了主页_再按一次收起() {
        _ = NSApplication.shared; guard let island = island(), let ball = ball() else { return }
        var at: [CGRect?] = []; let panel = make { at.append($0) }; panel.toggle(.detail(.gpu), from: ball); #expect(panel.at == .detail(.gpu) && !(panel.page is MainPage)); panel.escape(); #expect((panel.page as? MainPage)?.topic == .gpu)
        // 已经从球那儿开着：就在那儿换过去。时钟回来，主页还选着刚才那一项
        panel.toggle(.clock, from: island); #expect(panel.at == .clock && at.last??.maxX == ball.rect.minX - 10); panel.page?.act.back(); #expect((panel.page as? MainPage)?.topic == .gpu); panel.toggle(.clock, from: island); panel.toggle(.clock, from: island); #expect(!panel.isOpen)
        // 点提醒进来的不会把它收起；细项里从别处点，挪过去还是这一张
        for _ in 0..<2 { panel.open(.detail(.disk), from: ball) }; #expect(panel.at == .detail(.disk)); panel.toggle(from: island); #expect(panel.at == .detail(.disk) && at.last??.minX == island.rect.maxX + 10); panel.toggle(from: island); #expect(!panel.isOpen); panel.toggle(from: island); #expect(panel.at == .main); panel.close()
    }
    @Test func 点城市那一行看时钟() {
        _ = NSApplication.shared; guard let island = island() else { return }; var v = Settings(); v.cities = [City("Asia/Tokyo")]; let feed = Fixture.idle.feed(), panel = make(feed, SettingsStore(inMemory: v))
        panel.toggle(from: island); let row = panel.page?.subviews.lazy.compactMap { $0 as? ClockRow }.first, was = row?.accessibilityLabel(); feed.turn(to: feed.now.time + 5400); #expect(row?.accessibilityLabel() != was)
        row?.onPress?(); #expect(panel.at == .clock); panel.escape(); #expect(panel.at == .main); panel.close()
    }
    /// 页自己还有要收的（月历里选着一天），第一下 Esc 归它，第二下才回主页
    @Test func 时钟里选着一天_Esc先归它() {
        final class Picked: PanelPage { var isPicked = true; override func dismiss() -> Bool { if super.dismiss() { return true }; defer { isPicked = false }; return isPicked } }
        _ = NSApplication.shared; guard let island = island() else { return }; let panel = make(); panel.makeClock = { feed, ink, act, _ in Picked(feed: feed, ink: ink, act: act) }
        panel.open(.clock, from: island); panel.escape(); #expect(panel.at == .clock && (panel.page as? Picked)?.isPicked == false); panel.escape(); #expect(panel.at == .main); panel.close()
    }
    /// 写着秒时每秒都拨一次钟，数没换，不值得整页再走一遍
    @Test func 只是钟走了_不刷整页() {
        _ = NSApplication.shared; guard let island = island() else { return }; let feed = Fixture.idle.feed(), panel = make(feed); var n = 0; panel.makeDetail = { let p = PanelPage(feed: $1, ink: $2, act: $3); p.live { _ in n += 1 }; return p }
        panel.open(.detail(.cpu), from: island); let was = n; feed.turn(to: feed.now.time + 1); #expect(n == was); feed.push(feed.now); #expect(n == was + 1); panel.close()
    }
    /// 最上面那一条上的按钮
    func strip(_ panel: PanelController) -> [Press] { panel.page?.enclosingScrollView?.superview?.subviews.lazy.compactMap { $0 as? Notice }.first?.buttons ?? [] }
    func banner(_ panel: PanelController) -> Banner? { (panel.page?.window as? Pane)?.banner }
    @Test func 暂停时最上面多一条_每页都有_点继续就收掉() throws {
        _ = NSApplication.shared; guard let island = island() else { return }; var v = Settings(), at: [CGRect?] = []; v.paused = true
        let feed = Fixture.idle.feed(), store = SettingsStore(inMemory: v), panel = make(feed, store) { at.append($0) }, still = Banner.paused("数停在 " + Format.clock(feed.now.time))
        panel.toggle(from: island); #expect(banner(panel) == still && at.last??.height == 725 && panel.page?.enclosingScrollView?.frame.minY == 50); panel.open(.detail(.cpu), from: island); #expect(banner(panel) == still && at.last??.height == 725)
        // 时钟照走，没有停住的数
        panel.open(.clock, from: island); #expect(banner(panel) == .paused("")); panel.escape(); #expect(banner(panel) == still)
        try #require(strip(panel).first).onPress?(); #expect(!store.value.paused && banner(panel) == nil && at.last??.height == 675 && panel.page?.enclosingScrollView?.frame.minY == 0)
        store.edit { $0.paused = true }; #expect(banner(panel) == still && at.last??.height == 725); panel.close()
    }
    @Test func 有新版_主页最上面多一条_细项不写也一样高_以后再说就收掉() throws {
        _ = NSApplication.shared; guard let island = island() else { return }; var at: [CGRect?] = [], opened = 0; let feed = Fixture.idle.feed(), store = SettingsStore(inMemory: Settings()), panel = make(feed, store) { at.append($0) }
        panel.onLater = { [unowned feed] in feed.fresh = nil }; panel.onUpdate = { opened += 1 }; let new = UpdateState.Found(version: "0.2.0", build: "2", notes: "", bytes: 1)
        // 开着时查到的，当场长出来；看着细项的也跟着高
        panel.toggle(from: island); feed.fresh = new; #expect(banner(panel) == .fresh("0.2.0") && at.last??.height == 725); panel.open(.detail(.cpu), from: island); #expect(banner(panel) == nil && at.last??.height == 725 && panel.page?.room == 725)
        feed.fresh = nil; #expect(at.last??.height == 675 && panel.page?.room == 675); feed.fresh = new; #expect(at.last??.height == 725); panel.escape(); #expect(banner(panel) == .fresh("0.2.0"))
        // 暂停着先说暂停；接着读了再提新版
        store.edit { $0.paused = true }; #expect(banner(panel) == .paused("数停在 " + Format.clock(feed.now.time)) && at.last??.height == 725); store.edit { $0.paused = false }; #expect(banner(panel) == .fresh("0.2.0"))
        try #require(strip(panel).first).onPress?(); #expect(feed.fresh == nil && banner(panel) == nil && at.last??.height == 675 && opened == 0)
        feed.fresh = new; try #require(strip(panel).last).onPress?(); #expect(opened == 1 && !panel.isOpen)
    }
    @Test func 刚换上新版_主页最上面多一条_点了看更新内容就收起_关掉也不再提() throws {
        _ = NSApplication.shared; guard let island = island() else { return }; var at: [CGRect?] = [], opened = 0; let feed = Fixture.idle.feed(), store = SettingsStore(inMemory: Settings()), panel = make(feed, store) { at.append($0) }
        panel.onLater = { [unowned panel] in panel.updated = nil }; panel.onLog = { opened += 1 }; panel.updated = "0.2.0"
        panel.toggle(from: island); #expect(banner(panel) == .updated("0.2.0") && at.last??.height == 725); try #require(strip(panel).last).onPress?(); #expect(banner(panel) == nil && at.last??.height == 675 && opened == 0 && panel.isOpen)
        // 又有更新的，先说那个；开着别的页时看过了，跟着矮下来
        panel.updated = "0.2.0"; feed.fresh = .init(version: "0.3.0", build: "3", notes: "", bytes: 1); #expect(banner(panel) == .fresh("0.3.0")); feed.fresh = nil; #expect(banner(panel) == .updated("0.2.0"))
        panel.open(.detail(.cpu), from: island); #expect(banner(panel) == nil && at.last??.height == 725); panel.updated = nil; #expect(at.last??.height == 675); panel.updated = "0.2.0"; panel.escape()
        try #require(strip(panel).first).onPress?(); #expect(opened == 1 && !panel.isOpen)
    }
    /// 主页和细项、时钟来回换，直接打开细项，图标上的数变宽变窄：外框四条边都不动
    @Test(arguments: [false, true]) func 点进点出外框不动_直接打开的也一样高(_ long: Bool) {
        _ = NSApplication.shared; guard let screen = NSScreen.main else { return }; var v = Settings(), at: [CGRect] = []; if long { v.cities = [City("Asia/Tokyo")]; v.panelRows = 8 }
        let feed = Fixture.idle.feed(), panel = make(feed, SettingsStore(inMemory: v)) { if let r = $0 { at.append(r) } }; if long { feed.fresh = .init(version: "0.2.0", build: "2", notes: "", bytes: 1) }
        func icon(_ x: CGFloat, _ w: CGFloat) -> Anchor { Anchor(.icon, CGRect(x: screen.frame.minX + x, y: screen.frame.maxY - 33, width: w, height: 33), .top, screen) }
        panel.toggle(from: icon(700, 60)); let one = at.last!; #expect(one.height == min(long ? 675 + 37 + 78 + 50 : 675, screen.frame.height - screen.menuBar - 18))
        panel.toggle(.detail(.cpu), from: icon(690, 90)); panel.escape(); panel.toggle(.clock, from: icon(700, 60)); panel.escape(); panel.open(.detail(.memory), from: icon(650, 120)); #expect(at.count >= 6 && at.allSatisfy { $0 == one }, "\(at)"); #expect(panel.page?.room == one.height)
        // 收起来再开，才重新对准
        panel.close(); at = []; panel.toggle(.detail(.cpu), from: icon(690, 90)); #expect(at.last == one.offsetBy(dx: 5, dy: 0)); panel.close()
    }
    @Test func 深浅听设置_当场换_外框和看着的那页不变() {
        _ = NSApplication.shared; guard let island = island() else { return }; var at: [CGRect?] = []; let store = SettingsStore(inMemory: Settings()), panel = make(Fixture.idle.feed(), store) { at.append($0) }, system = NSApp.effectiveAppearance.isDark
        panel.open(.detail(.gpu), from: island); #expect(panel.page?.ink.isDark == system); let one = at.last!
        for t in [Theme.dark, .light, .dark] { store.edit { $0.panelTheme = t }; #expect(panel.page?.ink.isDark == (t == .dark) && panel.at == .detail(.gpu) && at.last! == one) }
        // 面板写着跟随，就听整个软件的；岛和球的不管它
        store.edit { $0.panelTheme = .follow; $0.theme = .light }; #expect(panel.page?.ink.isDark == false); store.edit { $0.theme = .dark }; #expect(panel.page?.ink.isDark == true); store.edit { $0.islandTheme = .light; $0.ballTheme = .light }; #expect(panel.page?.ink.isDark == true); panel.close()
    }
    @Test func 开着时改设置当场换_拖岛拖球的不重画() {
        _ = NSApplication.shared; guard let island = island() else { return }; var at: [CGRect?] = []; let store = SettingsStore(inMemory: Settings()), panel = make(Fixture.idle.feed(), store) { at.append($0) }; panel.toggle(from: island); (panel.page as? MainPage)?.choose(.disk)
        store.edit { $0.panelRows = 8 }; #expect(at.last??.height == 753 && (panel.page as? MainPage)?.topic == .disk); let page = panel.page; store.edit { $0.ballSeats = ["1": .init(.left, 0.2)]; $0.islandForm.radius = 12 }; #expect(panel.page === page); panel.close()
    }
    @Test func 暂停时数和图灰一档_时钟照旧_选着的那项不变() {
        _ = NSApplication.shared; guard let island = island() else { return }; let store = SettingsStore(inMemory: Settings()), panel = make(Fixture.busy.feed(), store)
        let lit = Ink.panel(dark: NSApp.effectiveAppearance.isDark); func isGray() -> Bool? { panel.page.map { $0.ink.accent == lit.paused.accent && $0.ink.accent != lit.accent } }
        panel.toggle(from: island); (panel.page as? MainPage)?.choose(.gpu); #expect(isGray() == false)
        store.edit { $0.paused = true }; #expect(isGray() == true && (panel.page as? MainPage)?.topic == .gpu)
        panel.open(.detail(.cpu), from: island); #expect(isGray() == true); panel.open(.clock, from: island); #expect(isGray() == false)
        panel.escape(); #expect(isGray() == true); store.edit { $0.paused = false }; #expect(isGray() == false); panel.close()
    }
    /// 装作系统里开了键盘导航。用完要还原
    func pressTab() throws -> () -> Void {
        let m = try #require(class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.isFullKeyboardAccessEnabled))), old = method_getImplementation(m)
        method_setImplementation(m, imp_implementationWithBlock({ _ in true } as @convention(block) (AnyObject) -> Bool)); return { method_setImplementation(m, old) }
    }
    func buttons(_ v: NSView) -> [Press] { v.subviews.filter { !$0.isHidden }.flatMap { v in ((v as? Press).map { $0.acceptsFirstResponder ? [$0] : [] } ?? []) + buttons(v) } }
    /// 给打开了键盘导航的人：换项、换页、展开一块以后，从头按 Tab 都能走遍每个按钮
    @Test func 按Tab走得到每个按钮() throws {
        _ = NSApplication.shared; guard let island = island() else { return }; var v = Settings(); v.paused = true; v.cities = [City("Asia/Tokyo")]; let panel = make(Fixture.idle.feed(), SettingsStore(inMemory: v))
        panel.makeDetail = { let p = PanelPage(feed: $1, ink: $2, act: $3); p.setFrameSize(NSSize(width: PanelPage.width, height: 900)); for i in 0..<30 { p.add(Press(CGRect(x: 0, y: 0, width: 100, height: 20), label: "\(i)") {}, i % 2 == 0 ? 20 : 200, CGFloat(i / 2) * 30) }; return p }
        // 先打开再装作开了键盘导航，免得窗口去接键盘，抢走正在打的字
        panel.toggle(from: island); let back = try pressTab(), w = try #require(panel.page?.window); defer { back(); panel.close() }
        func walk() -> [NSResponder] { w.makeFirstResponder(nil); var out: [NSResponder] = []; repeat { w.selectNextKeyView(nil); guard let r = w.firstResponder, r !== w, !out.contains(r) else { break }; out.append(r) } while out.count < 500; return out }
        func isWhole() -> Bool { let a = buttons(w.contentView!), b = walk(); return a.count > 10 && b.count == a.count && Set(b.map(ObjectIdentifier.init)) == Set(a.map(ObjectIdentifier.init)) }
        #expect(isWhole()); (panel.page as? MainPage)?.choose(.cpu); #expect(isWhole()); (panel.page as? MainPage)?.choose(.cpu); #expect(!(panel.page is MainPage) && isWhole())
        for i in 0..<3 { panel.page?.add(Press(CGRect(x: 0, y: 0, width: 100, height: 20), label: "展开的 \(i)") {}, 20, 600 + CGFloat(i) * 30) }; #expect(isWhole()); panel.escape(); #expect(panel.page is MainPage && isWhole())
    }
    @Test func 放不下时_按Tab走到哪个就滚到哪个() throws {
        _ = NSApplication.shared; guard let island = island() else { return }; let panel = make()
        panel.makeDetail = { let p = PanelPage(feed: $1, ink: $2, act: $3); p.setFrameSize(NSSize(width: PanelPage.width, height: 9000)); for i in 0..<12 { p.add(Press(CGRect(x: 0, y: 0, width: 100, height: 20), label: "\(i)") {}, 20, CGFloat(i) * 750) }; return p }
        panel.open(.detail(.cpu), from: island); let back = try pressTab(), page = try #require(panel.page); defer { back(); panel.close() }
        // 露着的那一块比自己的边框大也算数，所以看包不包得住
        func isSeen(_ v: NSView) -> Bool { v.visibleRect.contains(v.bounds) }; let all = buttons(page); #expect(all.count == 12 && !isSeen(all[11]))
        for b in all { page.window?.selectNextKeyView(nil); #expect(page.window?.firstResponder === b && isSeen(b)) }
    }
    /// 点面板里暗下来的地方什么都不做；第一下 Esc 收弹窗，第二下才收面板；点面板外面，整个收起
    @Test func 正问着时_点暗的地方不算_Esc先收弹窗() throws {
        _ = NSApplication.shared; guard let island = island() else { return }; let feed = Fixture.idle.feed(), panel = make(feed); var p = Proc(id: 1, name: "示例工具"), q = Procs(); p.cpu = 9; p.children = [p, p]; q.all = [p]; feed.load(feed.now, trail: feed.trail, procs: q, day: feed.day)
        func ask() { func find(_ v: NSView) -> Press? { (v as? Press).flatMap { $0.accessibilityLabel() == "退出 示例工具" ? $0 : nil } ?? v.subviews.lazy.compactMap(find).first }; panel.page.flatMap(find)?.onPress?() }
        var card: Ask? { panel.page?.enclosingScrollView?.superview?.subviews.lazy.compactMap { $0 as? Ask }.first }
        func click(_ x: CGFloat, _ y: CGFloat, in v: NSView) { for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { v.window?.sendEvent(.mouseEvent(with: t, location: v.convert(NSPoint(x: x, y: y), to: nil), modifierFlags: [], timestamp: 0, windowNumber: v.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!) } }
        panel.show(.cpu, from: island); ask(); #expect(card != nil); panel.escape(); #expect(card == nil && panel.isOpen); ask(); let up = try #require(card); #expect(up.frame == up.superview?.bounds)
        click(20, 20, in: up.face); click(348, 48, in: try #require(panel.page)); #expect(card === up && (panel.page as? MainPage)?.topic == .cpu)
        // 有新版了，最上面多出来的那一条也在暗的底下
        feed.fresh = .init(version: "9.9.9", build: "9", notes: "", bytes: 1); #expect(up.superview?.subviews.last === up && up.frame == up.superview?.bounds)
        panel.escape(); #expect(card == nil && panel.isOpen); ask(); panel.open(.detail(.cpu), from: island); #expect(card == nil, "换页跟着收"); panel.escape(); panel.escape(); #expect(!panel.isOpen)
        panel.show(.cpu, from: island); ask(); #expect(card != nil); panel.clicked(CGPoint(x: -5000, y: -5000), on: nil); #expect(!panel.isOpen)
    }
    @Test func 岛被拿起来_只收从它那儿开的() { _ = NSApplication.shared; guard let island = island() else { return }; let panel = make(); panel.toggle(from: island); panel.close(from: .ball); #expect(panel.isOpen); panel.close(from: .island); #expect(!panel.isOpen) }
    @Test func 屏幕睡了就收起_屏幕还在就不管() async throws {
        _ = NSApplication.shared; guard let island = island() else { return }; let panel = make(); panel.toggle(from: island)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp); try await Task.sleep(for: .milliseconds(20)); #expect(panel.isOpen)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidSleepNotification, object: nil); try await Task.sleep(for: .milliseconds(20)); #expect(!panel.isOpen)
    }
    @Test func 换了桌面就收起_最前面的软件没换就不管() async throws {
        _ = NSApplication.shared; guard let island = island() else { return }; let panel = make(), system = NSWorkspace.shared.notificationCenter; panel.toggle(from: island)
        system.post(name: NSWorkspace.didActivateApplicationNotification, object: nil); try await Task.sleep(for: .milliseconds(20)); #expect(panel.isOpen)
        system.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil); try await Task.sleep(for: .milliseconds(20)); #expect(!panel.isOpen)
    }
    @Test func 点在面板的影子上算点别处() throws {
        _ = NSApplication.shared; guard let island = island() else { return }; var at = CGRect.zero; let panel = make { if let r = $0 { at = r } }; panel.toggle(from: island); let w = try #require(panel.page?.window)
        panel.clicked(CGPoint(x: at.midX, y: at.midY), on: w); #expect(panel.isOpen); panel.clicked(CGPoint(x: at.midX, y: at.minY - 20), on: w); #expect(!panel.isOpen)
    }
    /// 鼠标顶到屏幕最上面时，y 正好等于图标的上边。当成点了别处的话，面板先收起，图标接着又把它打开，怎么点都关不掉
    @Test func 点图标不算点别处_顶到最上面也是() async throws {
        _ = NSApplication.shared; guard NSScreen.main != nil else { return }; let panel = make()
        // 刚建好的图标窗口高是 0，有了高也可能还没顶到屏幕上边。没到位时它下面那一点在面板里，点了本来就不收，所以等它到位
        for _ in 0..<100 where panel.icon.anchor.map({ $0.rect.height == 0 || $0.rect.maxY < $0.screen.frame.maxY }) == true { try await Task.sleep(for: .milliseconds(50)) }
        guard let a = panel.icon.anchor, a.rect.height > 0 else { return }; panel.toggle(from: a)
        for y in [a.rect.maxY, a.rect.midY] { panel.clicked(CGPoint(x: a.rect.midX, y: y), on: nil); #expect(panel.isOpen) }
        panel.clicked(CGPoint(x: a.rect.midX, y: a.rect.minY - 1), on: nil); #expect(!panel.isOpen)
    }
    /// 改了分辨率，系统可能不换对象，就在手里这块 NSScreen 上改
    @Test func 挨着的那块屏改了分辨率就收起() async throws {
        _ = NSApplication.shared; guard let real = NSScreen.main else { return }; let s = Resized(), panel = make(); panel.toggle(from: Anchor(.island, CGRect(x: 0, y: 300, width: 30, height: 100), .left, s)); #expect(panel.isOpen)
        s.now = real.frame; NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp); try await Task.sleep(for: .milliseconds(20)); #expect(!panel.isOpen)
    }
    @Test func 点退出_那一行先拿掉_再告诉外面() {
        _ = NSApplication.shared; guard let island = island() else { return }
        let feed = Fixture.idle.feed(), panel = make(feed), top = feed.top(.memory, 2); var asked: [String] = []; panel.onQuit = { asked.append($0.name) }
        panel.show(.memory, from: island, hint: true); panel.page?.act.quit(top[0]); #expect(asked == [top[0].name] && feed.top(.memory, 1).map(\.name) == [top[1].name]); panel.close()
    }
    /// 图标要真的摆上菜单栏才弹得出来；跑的时候菜单栏藏着、图标被挤掉了，就只查它有没有老实说弹不了
    @Test func 图标下面的提醒_点开面板先收_又来一条就换_图标关了弹不了() async throws {
        _ = NSApplication.shared; guard let island = island() else { return }; let feed = Fixture.busy.feed(), store = SettingsStore(inMemory: Settings()), heat = Alert(.heat, since: feed.now.time); var at = CGRect.zero; let panel = make(feed, store) { at = $0 ?? .zero }
        try await Task.sleep(for: .milliseconds(600)); func say(_ a: Alert) -> Bool { let ok = panel.alert(a); panel.card?.alphaValue = 0; return ok }
        guard panel.icon.seen != nil else { #expect(!say(heat) && panel.card == nil); return }
        #expect(say(heat) && feed.needs == [.basics, .sensors]); let first = panel.card; #expect(say(Alert(.offline, since: feed.now.time)) && panel.card !== first && panel.card?.alert.kind == .offline && first?.left == nil)
        // 点它：小卡收掉，面板打开对应的一项；面板开着再弹，两样都在，不压着
        panel.card?.onOpen(); #expect(panel.card == nil && panel.isOpen && (panel.page as? MainPage)?.topic == .network); #expect(say(heat) && panel.isOpen && panel.card?.spot.intersects(at) == false)
        // 从别处点开也先收；单收面板时它还在，一起收才没有；关掉图标也没有
        panel.toggle(from: island); #expect(panel.card == nil && panel.isOpen); #expect(say(heat)); panel.close(); #expect(panel.card != nil); panel.closeAll(); #expect(panel.card == nil && feed.needs.isEmpty)
        #expect(say(heat)); store.edit { $0.islandOn = true; $0.iconOn = false }; #expect(panel.card == nil && !say(heat))
    }
    @Test func 减弱动态效果时一步到位() {
        _ = NSApplication.shared; guard let island = island() else { return }; Motion.forcedOff = true; defer { Motion.forcedOff = false }
        // 窗口没画之前，子视图的图层还没挂上去，要顺着视图找
        func has(_ l: CALayer) -> Bool { l.animationKeys()?.isEmpty == false || l.sublayers?.contains(where: has) == true }
        func isMoving(_ v: NSView) -> Bool { v.layer.map(has) == true || v.subviews.contains(where: isMoving) }
        let store = SettingsStore(inMemory: Settings()), panel = make(Fixture.busy.feed(), store); panel.toggle(from: island); let window = panel.page?.window
        for _ in 0..<3 { #expect(window?.contentView.map(isMoving) == false); (panel.page as? MainPage)?.choose(.gpu); store.edit { $0.paused.toggle() } }
        #expect(!(panel.page is MainPage) && window?.isVisible == true); panel.close(); #expect(window?.isVisible == false)
    }
    @Test func 放不下的页才有滚动条_而且知道内容有多长() {
        _ = NSApplication.shared; guard let island = island() else { return }
        let panel = make(); panel.makeDetail = { let p = PanelPage(feed: $1, ink: $2, act: $3); p.setFrameSize(NSSize(width: PanelPage.width, height: $0 == .cpu ? 9000 : 300)); return p }
        var scroll: NSScrollView? { panel.page?.enclosingScrollView }; func enter(_ t: Topic) { for _ in 0..<2 { (panel.page as? MainPage)?.choose(t) } }
        panel.toggle(from: island); #expect(scroll?.hasVerticalScroller == false)
        enter(.cpu); #expect((0.01..<0.5).contains(scroll?.verticalScroller?.knobProportion ?? 0) && scroll?.scrollerStyle == .overlay && scroll?.contentView.frame.width == PanelPage.width); panel.escape(); #expect(scroll?.hasVerticalScroller == false)
        enter(.gpu); #expect(scroll?.hasVerticalScroller == false); panel.close()
    }
} }
