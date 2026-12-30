import AppKit
@testable import Core
import Fixture
@testable import Kit
import Testing
@testable import WindowPages

/// 照读屏软件念的名字找，藏起来的不算
private func find(_ name: String, _ role: NSAccessibility.Role? = nil, in v: NSView) -> NSView? { seen(NSView.self, in: v).first { $0.isAccessibilityElement() && $0.accessibilityLabel() == name && (role == nil || $0.accessibilityRole() == role) } }
private func seen<V: NSView>(_ t: V.Type, in v: NSView) -> [V] { v.isHidden ? [] : ((v as? V).map { [$0] } ?? []) + v.subviews.flatMap { seen(t, in: $0) } }
private func value(_ name: String, _ role: NSAccessibility.Role? = nil, in v: NSView) -> Int? { find(name, role, in: v)?.accessibilityValue() as? Int }
@discardableResult private func tap(_ name: String, _ role: NSAccessibility.Role? = nil, in v: NSView) -> Bool { find(name, role, in: v)?.accessibilityPerformPress() ?? false }
private func key(_ code: UInt16, _ v: NSView) { v.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!) }
func speak(_ l: Language) throws { if l == .zh { Tongue.use(l) } else { Tongue.use(l, in: try #require(Bundle(path: #filePath.components(separatedBy: "/Packages/")[0] + "/App/Shared"), "要带上 App/Shared 一起测")) } }
/// 岛上那两排名字一样的块，照整排的名字分：“平时显示”“展开后显示”
private func row(_ name: String, in v: NSView) -> NSView { seen(Segments.self, in: v).first { $0.accessibilityLabel()?.hasPrefix(name) == true } ?? NSView() }
private func opened(_ v: NSView) -> NSView { row(L("灵动岛展开后显示"), in: v) }
private func resting(_ v: NSView) -> NSView { row(L("灵动岛平时显示"), in: v) }
/// 系统菜单弹不出来，直接当成点了单子里第几个
private func choose(_ name: String, _ i: Int, in v: NSView) { (find(name, .popUpButton, in: v) as! Choice).take(i) }
/// 单子上现在写着哪个
private func picked(_ name: String, in v: NSView) -> String? { find(name, .popUpButton, in: v)?.accessibilityValue() as? String }

@MainActor private func pane(battery: Bool = true, agent: AgentLink = AgentLink(showing: AgentState()), _ change: (inout Settings) -> Void = { _ in }) -> (DisplayPane, SettingsStore) {
    var v = Settings(); v.islandOn = true; v.ballOn = true; change(&v); let store = SettingsStore(inMemory: v), feed = Fixture.idle.feed()
    if !battery { feed.machine.hasBattery = false; var s = feed.now; s.battery = nil; feed.push(s) }
    let p = DisplayPane(feed: feed, ink: .light, store: store, agent: agent); p.refresh(feed); return (p, store)
}
/// 已经点了“编辑”、自定义图标展开着的
@MainActor private func maker(battery: Bool = true, _ change: (inout Settings) -> Void) -> (DisplayPane, SettingsStore) { let (p, s) = pane(battery: battery, change); tap(L("编辑"), in: p); return (p, s) }
/// 放进一个不上屏的窗口，要有人留着
@MainActor private func hidden(_ p: NSView) -> NSWindow { let w = NSWindow(contentRect: p.frame, styleMask: .borderless, backing: .buffered, defer: true); w.isReleasedWhenClosed = false; w.contentView = p; return w }

@Suite struct 显示页 {
    private func parts(_ p: DisplayPane) -> [SettingSection] { seen(SettingSection.self, in: p) }

    @Test func 点一下就改_画面照着设置走() {
        let (p, s) = pane(); tap(L("四项组合"), in: p); #expect(s.value.icon == .four && value(L("四项组合"), in: p) == 1 && value(L("温度"), .radioButton, in: p) == 0)
        choose(L("图标颜色"), 2, in: p); #expect(s.value.iconTint == .always); tap(L("全屏时隐藏"), in: p); #expect(!s.value.hideInFullScreen && value(L("全屏时隐藏"), in: p) == 0)
        tap(L("两边各一块"), in: p); #expect(s.value.islandStyle == .apart && value(L("两边各一块"), in: p) == 1 && value(L("连成一条"), in: p) == 0)
        // 常驻程序那边改的也一样
        s.edit { $0.icon = .speed; $0.islandWidth = .wide; $0.islandForm.radius = 12; $0.islandTheme = .dark }
        #expect(value(L("网速"), in: p) == 1 && picked(L("灵动岛宽度"), in: p) == L("全看") && value(L("灵动岛") + L("，") + L("圆角"), in: p) == 12 && picked(L("%@的主题", L("灵动岛")), in: p) == L("深色"))
    }
    /// 岛和球都没开时，图标是唯一能点的地方
    @Test func 图标的开关_别处都没得点时关不掉() {
        let (p, s) = pane { $0.islandOn = false; $0.ballOn = false }, name = L("菜单栏图标"), row = seen(SettingRow.self, in: p)[0]; func isOn(_ n: String) -> Bool? { find(n, .checkBox, in: p)?.isAccessibilityEnabled() }
        tap(name, in: p); #expect(s.value.iconOn && value(name, in: p) == 1 && isOn(name) == false && row.note.text == L("灵动岛和吸附球均已关闭，此项需保持启用") && row.alphaValue == 1)
        // 开了岛就能关。关掉以后，下面说图标的那一块整个不出
        tap(L("灵动岛"), in: p); #expect(isOn(name) == true && row.note.text.isEmpty && find(L("编辑"), in: p) != nil); tap(name, in: p); #expect(!s.value.iconOn && value(name, in: p) == 0 && row.note.text == L("已关闭，可从灵动岛或吸附球打开面板"))
        #expect(find(L("编辑"), in: p) == nil && picked(L("图标颜色"), in: p) == nil && find(L("温度曲线"), in: p) == nil)
        // 又把岛关了：图标自己回来
        tap(L("灵动岛"), in: p); #expect(s.value.iconOn && value(name, in: p) == 1 && isOn(name) == false && picked(L("图标颜色"), in: p) != nil)
    }
    /// 真挡住了，下面写一句，“可能放不下”就都不说；看得见了再换回来
    @Test(arguments: [Language.zh, .en]) func 图标被刘海挡住了(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let agent = AgentLink(showing: AgentState()), (p, s) = pane(agent: agent) { $0.icon = .custom; $0.iconParts = Settings.IconStyle.four.parts }
        let words = L("图标现在被刘海挡住了，菜单栏上看不到。选窄一点的，或者收起几个别的图标。"), short = L("较宽，带刘海的屏幕可能显示不全")
        func said() -> NSView? { seen(Told.self, in: p).first { heard($0) == [words] } }; func warned() -> Int { seen(IconTile.self, in: p).count { $0.accessibilityHelp() == short } }
        let was = p.list.frame.height; #expect(said() == nil && warned() == 2); agent.set { $0.iconCut = true }
        // 写得全，夹在小样和下面那行中间
        let v = try #require(said()), all = v.superview!.subviews.filter { !$0.isHidden }.map(\.frame); #expect(warned() == 0 && p.list.frame.height == was + v.frame.height && cut(v).isEmpty); #expect(zip(all, all.dropFirst()).allSatisfy { $0.maxY <= $1.minY } && all[1] == v.frame)
        // 自己把图标关掉了，没什么好提醒的
        tap(L("菜单栏图标"), in: p); #expect(!s.value.iconOn && said() == nil); tap(L("菜单栏图标"), in: p); #expect(said() != nil)
        agent.set { $0.iconCut = false }; #expect(said() == nil && warned() == 2 && p.list.frame.height == was)
    }
    /// 没开的那样，不出它的详细设置；开回来还是原来那样
    @Test func 没开的那样_下面不出() {
        let (p, s) = pane { $0.islandWidth = .wide }, high = p.list.frame.height; #expect(parts(p).count == 6 && picked(L("灵动岛宽度"), in: p) == L("全看"))
        tap(L("灵动岛"), in: p); #expect(!s.value.islandOn && parts(p).count == 5 && picked(L("灵动岛宽度"), in: p) == nil && opened(p) is Segments == false && resting(p) is Segments == false && p.list.frame.height < high)
        tap(L("吸附球"), in: p); #expect(parts(p).count == 3, "岛和球都没开，什么时候藏起来也不用问"); tap(L("灵动岛"), in: p); tap(L("吸附球"), in: p); #expect(p.list.frame.height == high && picked(L("灵动岛宽度"), in: p) == L("全看"))
    }
    @Test func 岛关着时又打开一个模块_开回来就有() {
        let (p, s) = pane { $0.islandOn = false; $0.off = [.battery] }; s.edit { $0.off = [] }; p.refresh(p.feed); tap(L("灵动岛"), in: p); for l in [opened(p), resting(p)] { #expect(find(L("电池"), .checkBox, in: l)?.isAccessibilityEnabled() == true) }
        s.edit { $0.off = [.battery] }; p.refresh(p.feed); #expect(find(L("电池"), .checkBox, in: opened(p)) == nil && find(L("电池"), .checkBox, in: resting(p)) == nil)
    }
    /// 一块挨一块隔 16，卡片里一行挨一行，谁变高了下面的都跟着挪
    @Test(arguments: [Language.zh, .en]) func 一块一块往下排(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let (p, s) = pane(); for change in [{ _ in }, { $0.icon = .custom; $0.iconParts = Settings.IconStyle.four.parts }, { $0.ballForm.radius = 10; $0.islandTheme = .light }, { $0.iconOn = false }] as [(inout Settings) -> Void] {
            s.edit(change); let at = parts(p).map { $0.convert($0.bounds, to: p.list) }; #expect(zip(at, at.dropFirst()).allSatisfy { $1.minY - $0.maxY == 16 } && at.last!.maxY == p.list.frame.height)
            for part in parts(p) { let rows = part.rows.subviews.filter { !$0.isHidden && $0.frame.height > 0 }.map(\.frame); #expect(rows[0].minY == 0 && zip(rows, rows.dropFirst()).allSatisfy { $0.maxY == $1.minY } && rows.last!.maxY == part.rows.frame.height && part.rows.frame.maxY + 6 <= part.bounds.maxY, "\(rows) \(part.rows.frame) \(part.bounds)") }
        }
        // 自定义图标展开着，几块夹在中间，也是隔 16
        s.edit { $0.iconOn = true }; let low = p.list.frame.height; tap(L("编辑"), in: p); let at = parts(p).map { $0.convert($0.bounds, to: p.list) }; #expect(at.count == 6 + 4 + 1 && zip(at, at.dropFirst()).allSatisfy { $1.minY - $0.maxY == 16 } && at.last!.maxY == p.list.frame.height && p.list.frame.height > low)
        tap(L("取消"), in: p); #expect(parts(p).count == 6 && p.list.frame.height == low)
    }
    @Test func 岛上至少留一样读数() {
        let (p, s) = pane(); for t in [L("温度"), "CPU", "GPU", L("内存"), L("网络")] { tap(t, .checkBox, in: opened(p)) }
        #expect(s.value.islandItems == [.network, .who]); tap(L("耗电最高"), .checkBox, in: opened(p)); #expect(s.value.islandItems == [.network])
        tap(L("磁盘"), .checkBox, in: opened(p)); tap(L("网络"), .checkBox, in: opened(p)); #expect(s.value.islandItems == [.disk] && value(L("网络"), .checkBox, in: opened(p)) == 0)
    }
    @Test func 没有的部件和关掉的模块不列() {
        let (p, s) = pane(battery: false) { $0.off = [.network]; $0.islandSmall = [.network, .battery, .cpu] }
        #expect(find(L("电池"), .checkBox, in: opened(p)) == nil && find(L("网络"), .checkBox, in: opened(p)) == nil && find(L("磁盘"), .checkBox, in: opened(p)) != nil)
        // 剩下看得见的只有 CPU 一样，不能再去掉；看不见的那两样留着，开回来还在
        tap("CPU", .checkBox, in: opened(p)); #expect(s.value.islandItems == [.network, .battery, .cpu])
    }
    @Test func 球的外形_一键改成和岛一样() {
        let (p, s) = pane { $0.islandForm = .init(radius: 30, base: 10) }, name = L("与灵动岛同步"); #expect(tap(name, in: p) && s.value.ballForm == s.value.islandForm && find(name, in: p) == nil && words(p).contains(L("与灵动岛相同")))
        s.edit { $0.islandForm.base = 20 }; #expect(find(name, in: p) != nil && !words(p).contains(L("与灵动岛相同")))
    }
    /// 圆角、底盘一格是 2，按键也是；到头就停
    @Test func 滑杆一格是二() {
        let (p, s) = pane(), k = find(L("灵动岛") + L("，") + L("圆角"), .slider, in: p)!, range = Settings.Form.radiusRange, was = s.value.islandForm.radius; key(124, k); #expect(s.value.islandForm.radius == was + 2 && k.accessibilityValue() as? Int == Int(was) + 2); key(123, k); key(123, k); #expect(s.value.islandForm.radius == was - 2)
        for _ in 0..<40 { key(124, k) }; #expect(s.value.islandForm.radius == range.upperBound); for _ in 0..<60 { key(123, k) }; #expect(s.value.islandForm.radius == range.lowerBound && s.value.ballForm.radius == was)
    }
    @Test func 放在哪边_记在主屏名下() throws {
        guard !NSScreen.screens.isEmpty else { return }
        let (p, s) = pane(); choose(L("灵动岛停靠位置"), 1, in: p); #expect(s.value.islandSeats.count == 1 && s.value.islandSeats.values.first == .init(.left, 0.5) && picked(L("灵动岛停靠位置"), in: p) == L("左侧"))
    }
    /// 三种样式的图：温度到了三位数，字还是一样大，不出图，谁也不压着谁
    @Test(arguments: IslandStyle.allCases, [true, false]) func 岛的图_三位数也不缩(_ style: IslandStyle, _ notch: Bool) {
        func lines(_ heat: String, _ down: String) -> [CGRect] {
            let p = IslandPicture(style, width: 200); var n = SceneNumbers(); n.temperature = heat; n.down = down; p.show(.init(numbers: n, hasNotch: notch))
            return (p.layer!.sublayers ?? []).flatMap { $0.sublayers ?? [] }.compactMap { ($0 as? TextLine)?.frame }
        }
        let two = lines("43°", "40"), three = lines("101°", "310"); #expect(two.count == 2 && three.count == 2 && two[0].height == three[0].height && three[0].height == three[1].height && three[0].width > two[0].width)
        #expect(!three[0].intersects(three[1]) && three.allSatisfy { $0.minX >= 0 && $0.maxX <= 200 && !(notch && $0.insetBy(dx: 1, dy: 0).intersects(CGRect(x: 70, y: 0, width: 60, height: 25))) }, "\(three)")
    }
    /// 图和说明都照岛现在在的那块屏：有刘海画刘海，没有就不说
    @Test func 有没有刘海_照岛在的那块屏() {
        let was = DisplayPane.hasNotch; defer { DisplayPane.hasNotch = was }; DisplayPane.hasNotch = { !$0.paused }; let (p, s) = pane(); func says() -> String? { find(L("连成一条"), in: p)?.accessibilityHelp() }
        #expect(says() == L("收起时为黑色，与刘海相连")); s.edit { $0.paused = true }; #expect(says() == L("顶部居中，单条"))
    }
}

/// 岛和球平时放哪几样
@Suite struct 平时显示 {
    private func on(_ p: DisplayPane) -> [String] {
        seen(NSView.self, in: resting(p)).compactMap { v -> (Int, String)? in guard v.isAccessibilityElement(), v.accessibilityRole() == .checkBox, v.accessibilityValue() as? Int == 1, let all = v.accessibilityLabel()?.components(separatedBy: L("，")), all.count == 2, let n = Int(all[1].filter(\.isNumber)) else { return nil }; return (n, all[0]) }.sorted { $0.0 < $1.0 }.map(\.1)
    }
    /// 挑中的名字后面带着“第几项”
    @discardableResult private func click(_ name: String, _ p: DisplayPane) -> Bool { seen(NSView.self, in: resting(p)).first { $0.isAccessibilityElement() && $0.accessibilityLabel()?.components(separatedBy: L("，"))[0] == name }?.accessibilityPerformPress() ?? false }

    @Test func 点一遍() {
        let (p, s) = pane { $0.islandWidth = .wide }, was = s.value.islandItems, back = { seen(PushButton.self, in: p).first { $0.accessibilityLabel() == L("恢复默认") } }; #expect(s.value.islandRest == nil && on(p).count == s.value.autoRest(battery: true, onTop: true).count && back()?.isAccessibilityEnabled() == false)
        s.edit { $0.islandRest = [Rest(.cpu)] }; #expect(on(p) == ["CPU"] && back()?.isAccessibilityEnabled() == true)
        // 剩一样的去不掉；再点的排到后头
        click("CPU", p); #expect(on(p) == ["CPU"]); click(L("内存"), p); click(L("温度"), p); #expect(on(p) == ["CPU", L("内存"), L("温度")] && s.value.islandRest?.map(\.kind) == [.cpu, .memory, .temperature])
        // 满四样，没挑的点不动；去掉中间一个，后面的往前补
        click("GPU", p); click(L("下载"), p); #expect(s.value.islandRest?.map(\.kind) == [.cpu, .memory, .temperature, .gpu]); click(L("内存"), p); #expect(on(p) == ["CPU", L("温度"), "GPU"]); click(L("下载"), p); #expect(on(p).last == L("下载"))
        _ = back()?.accessibilityPerformPress(); #expect(s.value.islandRest == nil && s.value.islandItems == was, "展开后显示的不受影响")
    }
    /// 小巧、全看各记各的
    @Test func 两种宽窄各一份() {
        let (p, s) = pane { $0.islandWidth = .wide; $0.islandRest = [Rest(.disk)] }; choose(L("灵动岛宽度"), 0, in: p); #expect(s.value.islandWidth == .small && s.value.islandRest == nil && on(p) != [L("磁盘")]); s.edit { $0.islandRest = [Rest(.gpu), Rest(.cpu)] }; #expect(on(p) == ["GPU", "CPU"])
        choose(L("灵动岛宽度"), 1, in: p); #expect(on(p) == [L("磁盘")] && s.value.islandRestSmall?.map(\.kind) == [.gpu, .cpu])
    }
    @Test func 贴在两侧_先后是从上到下() throws {
        guard !NSScreen.screens.isEmpty else { return }
        let (p, _) = pane(); #expect(words(p).contains { $0.contains(L("按点击顺序从左到右显示")) }); for (i, isDown) in [(1, true), (2, true), (3, false), (0, false)] { choose(L("灵动岛停靠位置"), i, in: p); #expect(words(p).contains { $0.contains(L("按点击顺序从上到下显示")) } == isDown, "\(i)") }
    }
    /// 放了时间才问哪座城市、写不写名字；去掉再放回来，还是刚才那座
    @Test func 时间写哪座城市() throws {
        let tokyo = City("Asia/Tokyo"), (p, s) = pane { $0.islandRest = [Rest(.cpu)]; $0.cities = [tokyo] }; func finder() -> CityFinder? { seen(CityFinder.self, in: p).first { $0.accessibilityLabel()?.hasPrefix(L("时间的城市")) == true || seen(NSView.self, in: $0).contains { $0.accessibilityLabel()?.hasPrefix(L("时间的城市")) == true } } }
        #expect(finder() == nil); click(L("时间"), p); #expect(s.value.islandRest?.last == Rest(.time)); let f = try #require(finder()); f.take(.city(tokyo)); tap(L("显示城市名"), .checkBox, in: p); #expect(s.value.islandRest?.last == Rest(.time, town: .city(tokyo), isNamed: false))
        click(L("时间"), p); #expect(finder() == nil && s.value.islandRest == [Rest(.cpu)]); click(L("时间"), p); #expect(s.value.islandRest?.last == Rest(.time, town: .city(tokyo), isNamed: false))
    }
    @Test func 没有的部件和关掉的模块不列_挑着的留着() {
        let (p, s) = pane(battery: false) { $0.off = [.network]; $0.islandRest = [Rest(.network), Rest(.cpu)] }; #expect(on(p) == [L("下载"), "CPU"] && !click(L("电池"), p)); click(L("下载"), p); #expect(on(p) == ["CPU"] && !click(L("下载"), p) && s.value.islandRest == [Rest(.cpu)])
    }
    /// 球上一样；时间才多出城市和写不写名字
    @Test func 球上放一样() throws {
        let (p, s) = pane { $0.islandOn = false }, name = L("吸附球平时显示"), town = L("显示城市名"); #expect(picked(name, in: p) == s.value.ballRest.kind.name && find(town, .checkBox, in: p) == nil && seen(CityFinder.self, in: p).isEmpty)
        let c = find(name, .popUpButton, in: p) as! Choice, i = try #require(c.picks.firstIndex { $0.title == L("时间") }); c.take(i); #expect(s.value.ballRest == Rest(.time) && find(town, .checkBox, in: p) != nil); let f = try #require(seen(CityFinder.self, in: p).first); f.take(.here); tap(town, .checkBox, in: p); #expect(s.value.ballRest == Rest(.time, town: .here, isNamed: false))
        c.take(0); #expect(s.value.ballRest.kind == .temperature && seen(CityFinder.self, in: p).isEmpty && c.frame.width == 104)
    }
    /// 中文、英文，八样全列着、满四样，字都写得全
    @Test(arguments: [Language.zh, .en]) func 放得下(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let (p, _) = pane { $0.islandRest = [Rest(.time), Rest(.temperature), Rest(.network), Rest(.memory)]; $0.ballRest = Rest(.time) }; let r = resting(p); #expect(r.frame.width <= 626 && r.frame.width > 610 && on(p).count == 4 && cut(p).isEmpty, "\(r.frame) \(on(p)) \(cut(p))")
        for x in seen(SettingRow.self, in: p) { if let s = squeezed(x) { Issue.record("\(s)") } }
    }
}

@Suite struct 自己拼图标 {
    private func own(_ parts: IconPart...) -> (inout Settings) -> Void { { $0.icon = .custom; $0.iconParts = parts } }
    /// 一块一张卡片，头一行是“看什么”
    private func blocks(_ p: DisplayPane) -> [SettingSection] { seen(SettingSection.self, in: p).filter { reading($0) != nil } }
    /// 展开的那几块。上面的图标样式也还在，两边有同名的
    private func mine(_ p: DisplayPane) -> NSView { seen(IconEditor.self, in: p).first ?? NSView() }
    private func reading(_ b: NSView) -> String? { picked(L("读数"), in: b) }
    /// 第几块左边那几个小按钮：往左、往右、去掉
    private func tool(_ name: String, _ n: Int) -> String { L(name) + L("，") + L("第 %d 项", n) }

    /// “算了”回到进来以前，“用这个”留下
    @Test func 从正用着的那种改起_动过的一直留着() {
        let (p, s) = pane { $0.icon = .cores }; #expect(blocks(p).isEmpty && find(L("自定义"), in: p) == nil)
        tap(L("编辑"), in: p); #expect(s.value.icon == .custom && s.value.iconParts == Settings.IconStyle.cores.parts && blocks(p).count == 1 && value(L("自定义"), in: p) == 1 && find(L("编辑"), in: p) == nil, "图标样式还看得见，选着自定义")
        tap(L("取消"), in: p); #expect(s.value.icon == .cores && blocks(p).isEmpty && value(L("每个核"), in: p) == 1)
        // 没动过，换了种样式再点开，就从新的那种起
        tap(L("内存"), .radioButton, in: p); tap(L("编辑"), in: p); #expect(s.value.iconParts == Settings.IconStyle.memory.parts)
        // 动过了，绕一圈回来还是那几块
        tap(L("添加"), in: p); let mine = s.value.iconParts; #expect(mine.count == 2); tap(L("完成"), in: p); #expect(s.value.icon == .custom && value(L("自定义"), in: p) == 1 && blocks(p).isEmpty); tap(L("网速"), .radioButton, in: p); #expect(s.value.icon == .speed && find(L("自定义"), in: p) == nil)
        tap(L("编辑"), in: p); #expect(s.value.icon == .custom && s.value.iconParts == mine && blocks(p).count == 2); tap(L("移除") + L("，") + L("第 %d 项", 1), in: p); tap(L("取消"), in: p); #expect(s.value.icon == .speed && s.value.iconParts == mine)
    }
    /// 展开着又挑了别的样式，就收起来，动过的那几块留着；图标的开关关了，跟着卡片一起藏，开回来还展开着
    @Test func 换了图标就收起来() {
        let (p, s) = maker(own(IconPart(.cpu), IconPart(.gpu))); #expect(blocks(p).count == 2); tap(L("网速"), .radioButton, in: p); #expect(s.value.icon == .speed && blocks(p).isEmpty && find(L("完成"), in: p) == nil && find(L("编辑"), in: p) != nil && s.value.iconParts.count == 2)
        tap(L("编辑"), in: p); #expect(blocks(p).count == 2); tap(L("菜单栏图标"), .checkBox, in: p); #expect(blocks(p).isEmpty && find(L("完成"), in: p) == nil); tap(L("菜单栏图标"), .checkBox, in: p); #expect(blocks(p).count == 2 && find(L("完成"), in: p) != nil)
    }
    /// 预览条里按住一块往旁边拖：越过人家的中线、松了手才换；没越过就回去；只有一块时拖不动
    @Test func 拖着换位置() throws {
        let (p, s) = maker(own(IconPart(.cpu, .ring), IconPart(.gpu, .ring), IconPart(.memory, .ring))), w = hidden(p), strip = try #require(seen(IconStrip.self, in: p).first)
        func faces() -> [NSView] { seen(FaceView.self, in: strip).compactMap(\.superview).sorted { $0.frame.minX < $1.frame.minX } }
        func mouse(_ t: NSEvent.EventType, _ x: CGFloat) -> NSEvent { NSEvent.mouseEvent(with: t, location: CGPoint(x: x, y: 0), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        func pull(_ i: Int, _ dx: CGFloat) { let v = faces()[i]; v.mouseDown(with: mouse(.leftMouseDown, 100)); v.mouseDragged(with: mouse(.leftMouseDragged, 100 + dx / 2)); v.mouseDragged(with: mouse(.leftMouseDragged, 100 + dx)); v.mouseUp(with: mouse(.leftMouseUp, 100 + dx)) }
        func now() -> [IconPart.Reading] { s.value.iconParts.map(\.reading) }; let at = faces().map(\.frame); #expect(at.count == 3 && zip(at, at.dropFirst()).allSatisfy { $0.maxX < $1.minX })
        pull(0, 6); #expect(now() == [.cpu, .gpu, .memory]); pull(0, at[1].midX - at[0].minX); #expect(now() == [.gpu, .cpu, .memory] && blocks(p).map(reading) == ["GPU", "CPU", L("内存")]); pull(2, -900); #expect(now() == [.memory, .gpu, .cpu]); pull(0, 900); #expect(now() == [.gpu, .cpu, .memory])
        // 松手以后各回各位，一块不缺，也不叠着
        let end = faces().map(\.frame); #expect(end.count == 3 && zip(end, end.dropFirst()).allSatisfy { $0.maxX < $1.minX } && end.last!.maxX == at.last!.maxX); s.edit { $0.iconParts = [IconPart(.cpu)] }; pull(0, 300); #expect(now() == [.cpu] && seen(FaceView.self, in: strip).count == 1 && !words(p).contains(L("拖动可调整顺序")))
    }
    /// 时间能写别的城市
    @Test func 时间那一块的城市() throws {
        let (p, s) = maker { $0.icon = .custom; $0.iconParts = [IconPart(.time)]; $0.cities = [City("Asia/Tokyo")] }; let f = try #require(seen(CityFinder.self, in: blocks(p)[0]).first); #expect(tap(L("显示城市名"), .checkBox, in: p) && s.value.iconParts[0].isNamed)
        f.take(.city(City("Asia/Tokyo"))); #expect(s.value.iconParts[0].town == .city(City("Asia/Tokyo"))); choose(L("读数"), 0, in: p); #expect(seen(CityFinder.self, in: p).filter { $0.isDescendant(of: blocks(p)[0]) }.isEmpty && find(L("显示城市名"), .checkBox, in: blocks(p)[0]) == nil)
    }
    /// 正拼着，又点了导航里的“显示”：回到这一页，拼的留着；没在拼的时候再点，什么都不动
    @Test func 正拼着又点了导航里的显示_就回来() {
        let (p, s) = pane { $0.icon = .cores }; p.revisit(); #expect(blocks(p).isEmpty && s.value.icon == .cores)
        tap(L("编辑"), in: p); #expect(blocks(p).count == 1); p.revisit(); #expect(blocks(p).isEmpty && s.value.icon == .custom && value(L("自定义"), in: p) == 1)
    }
    /// 拼到一半换了深浅、换了语言，整页重搭：接着拼，“算了”还是回到进来以前。换到别的页就不算了
    @Test func 拼到一半重搭_接着拼() async throws {
        let (p, s) = pane { $0.icon = .cores }; tap(L("编辑"), in: p); tap(L("添加"), in: p); p.leave()
        let q = DisplayPane(feed: p.feed, ink: .dark, store: s, agent: AgentLink(showing: AgentState())); #expect(blocks(q).count == 2); tap(L("取消"), in: q); #expect(s.value.icon == .cores && blocks(q).isEmpty)
        tap(L("编辑"), in: q); q.leave(); for _ in 0..<200 where DisplayPane.kept?.store === s { try await Task.sleep(for: .milliseconds(5)) }; let x = DisplayPane(feed: p.feed, ink: .light, store: s, agent: AgentLink(showing: AgentState())); #expect(blocks(x).isEmpty && find(L("编辑"), in: x) != nil)
    }
    @Test func 最多四块_至少一块() {
        let (p, s) = pane { $0.icon = .temperature }; tap(L("编辑"), in: p); #expect(find(tool("移除", 1), in: p) == nil)
        for n in 2...4 { #expect(tap(L("添加"), in: p) && blocks(p).count == n) }; #expect(find(L("添加"), in: p) == nil && !tap(L("添加"), in: p) && words(p).contains(L("最多四项")))
        // 每次放一样没用过的
        #expect(s.value.iconParts.map(\.reading) == [.temperature, .cpu, .gpu, .memory] && blocks(p).map(reading) == [L("温度"), "CPU", "GPU", L("内存")])
        tap(tool("移除", 1), in: p); #expect(s.value.iconParts.map(\.reading) == [.cpu, .gpu, .memory] && blocks(p).map(reading) == ["CPU", "GPU", L("内存")]); #expect(find(L("添加"), in: p) != nil)
        // 换先后。最左的不能再往左，最右的不能再往右
        #expect(!tap(tool("左移", 1), in: p) && !tap(tool("右移", 3), in: p) && tap(tool("右移", 1), in: p) && tap(tool("左移", 3), in: p)); #expect(s.value.iconParts.map(\.reading) == [.gpu, .memory, .cpu] && blocks(p).map(reading) == ["GPU", L("内存"), "CPU"])
        tap(tool("移除", 3), in: p); tap(tool("移除", 2), in: p); #expect(s.value.iconParts.map(\.reading) == [.gpu] && find(tool("移除", 1), in: p) == nil)
    }
    /// 往左、往右、去掉那一排往左伸出去 10 点，边上也要点得到
    @Test func 伸到外面的也点得到() throws {
        let (p, _) = maker(own(IconPart(.cpu), IconPart(.gpu))), desk = Box(WindowPane.width, 1400); desk.addSubview(p); p.setFrameSize(desk.frame.size)
        for n in [tool("左移", 2), tool("移除", 1), tool("移除", 2)] { let b = try #require(find(n, in: p)); for x in [1, b.bounds.midX, b.bounds.maxX - 1] { let hit = p.hitTest(b.convert(CGPoint(x: x, y: 12), to: desk))?.isDescendant(of: b) == true; #expect(hit, "“\(n)”从左数第 \(x) 点点不到") } }
    }
    @Test func 改一块_图标上的数和名字() {
        let (p, s) = maker(own(IconPart(.cpu, .ring))); func part() -> IconPart { s.value.iconParts[0] }
        tap(L("每个核"), in: mine(p)); #expect(part().picture == .cores && value(L("每个核"), in: mine(p)) == 1 && value(L("环"), in: mine(p)) == 0 && words(p).contains(L("每个核对应一根柱"))); tap(L("双色柱"), in: mine(p)); #expect(part().picture == .split && words(p).contains(L("分别显示系统和用户占用")))
        tap(L("显示数值"), in: mine(p)); #expect(!part().number && value(L("显示数值"), in: mine(p)) == 0)
        for (i, t) in [IconPart.Tag.none, .word, .sign].enumerated() { choose(L("标签"), i, in: mine(p)); #expect(part().tag == t) }
        // 不画图就一定写着数，不用问
        tap(L("仅数值"), in: mine(p)); #expect(part().picture == nil && find(L("显示数值"), in: mine(p)) == nil); choose(L("标签"), 1, in: mine(p)); #expect(part().tag == .word)
    }
    /// 选了“一直不变”，圆点也不变色，说一声，不然看着像坏了
    @Test func 圆点的说明跟着变色设置换() {
        let (p, s) = maker(own(IconPart(.cpu, .dot))), often = L("异常时变色"), never = L("图标颜色为“不变色”，圆点不会变色"); #expect(words(p).contains(often)); s.edit { $0.iconTint = .never }; #expect(words(p).contains(never) && !words(p).contains(often)); s.edit { $0.iconTint = .always }; #expect(words(p).contains(often))
    }
    /// 换了看什么、换了画法，后来才放上去的那些也要说自己能点，不然读屏软件会当成灰的
    @Test func 后来放上去的也说能点() {
        let (p, s) = maker(own(IconPart(.cpu, .ring), IconPart(.time))); s.edit { $0.iconParts = [IconPart(.memory, .two), IconPart(.network, .speed)] }; s.edit { $0.iconParts[1] = IconPart(.gpu, .bar) }
        let off = [tool("左移", 1), tool("右移", 2)], all = seen(Press.self, in: mine(p)).filter { $0.isAccessibilityElement() }; #expect(all.count > 20); for b in all { #expect(b.isAccessibilityEnabled() != off.contains(b.accessibilityLabel()!), "\(b.accessibilityLabel()!)") }
    }
    @Test func 两样叠成两行() {
        let (p, s) = maker(own(IconPart(.cpu, .ring))), second = L("第二行读数"); func part() -> IconPart { s.value.iconParts[0] }; tap(L("两项叠放"), in: mine(p)); #expect(part().picture == .two && picked(L("标签"), in: mine(p)) == nil && picked(second, in: mine(p)) == L("温度")); s.edit { $0.iconParts[0].second = .fan }; #expect(picked(second, in: mine(p)) == L("风扇"))
        // 单子里没有上面那行自己；单子开着时变短了，点到外面去的不算
        var got: [IconPart.Reading] = []; for i in 0..<11 { choose(second, i, in: mine(p)); if got.last != part().second { got.append(part().second) } }; #expect(got == [.temperature, .gpu, .memory, .read, .write, .power, .fan, .time])
        s.edit { $0.off = [.gpu, .temperature] }; choose(second, 0, in: mine(p)); #expect(part().second == .memory)
    }
    @Test func 看什么从单子里挑() {
        let (p, s) = maker(battery: false) { $0.icon = .custom; $0.iconParts = [IconPart(.cpu, .bar, tag: .word)]; $0.off = [.disk] }; var got: [IconPart.Reading] = []
        for i in 0..<12 { choose(L("读数"), i, in: p); let r = s.value.iconParts[0]; if got.last != r.reading { got.append(r.reading) }; #expect(r.tag == .word && reading(blocks(p)[0]) == r.reading.name) }
        #expect(got == [.temperature, .cpu, .gpu, .memory, .network, .power, .fan, .time, .text])
        // 单子开着时少了一样：点的是哪样就得是哪样
        let c = find(L("读数"), .popUpButton, in: p) as! Choice; c.onOpen?(); s.edit { $0.off = [.disk, .gpu] }; c.choose(3); #expect(s.value.iconParts[0].reading == .memory)
    }
    @Test func 换看什么_画法能留就留() {
        var a = IconPart(.cpu, .bar, number: false, tag: .word); a = a.turned(to: .memory); #expect(a.reading == .memory && a.picture == .bar && !a.number == false && a.tag == .word)
        #expect(IconPart(.cpu, .cores).turned(to: .gpu).picture == .ring && IconPart(.temperature, .ring).turned(to: .network) .picture == .speed && IconPart(.network, .speed, number: false).turned(to: .cpu).number)
        // 时间和文字只有一种画法，不是他挑的，换走以后从头一种起
        #expect(IconPart(.time).turned(to: .cpu).picture == .ring); let t = IconPart(.cpu).turned(to: .text); #expect(t.text.contains("{CPU}")); #expect(IconPart(.text, text: "我写的").turned(to: .cpu).turned(to: .text).text == "我写的")
        for r in IconPart.Reading.allCases { for q in IconPart.Reading.allCases { for k in IconPart.pictures(r) { let n = IconPart(r, k).turned(to: q); #expect(IconPart.pictures(q).contains(n.picture) && n.below != q) } } }
    }
    @Test func 一段文字() throws {
        let (p, s) = maker(own(IconPart(.text, text: "a"))), e = try #require(seen(Entry.self, in: p).first), w = hidden(p)
        #expect(e.text == "a"); tap(L("插入%@", "CPU"), in: p); #expect(s.value.iconParts[0].text == "a{CPU}" && e.text == "a{CPU}")
        // 正打着字：放在光标那儿；改别的设置、来新的数，这一格都不能丢
        e.focus(); let editor = try #require(w.fieldEditor(false, for: nil) as? NSTextView); editor.setSelectedRange(NSRange(location: 1, length: 0)); tap(L("插入%@", L("温度")), in: p); #expect(s.value.iconParts[0].text == "a{温度}{CPU}")
        s.edit { $0.iconTint = .always }; p.refresh(p.feed); #expect(e.isEditing && e.window === w && e.text == "a{温度}{CPU}")
        editor.insertText("b", replacementRange: NSRange(location: NSNotFound, length: 0)); #expect(s.value.iconParts[0].text == "a{温度}b{CPU}")
    }
    /// 去掉前面一块，后面的都往前挪一个：没收尾的字不能记到顶上来的那一块上
    @Test func 正打着字去掉前面一块_字不会跑到别处() throws {
        let (p, s) = maker(own(IconPart(.cpu), IconPart(.text, text: "甲"), IconPart(.text, text: "乙"))), w = hidden(p)
        let e = try #require(seen(Entry.self, in: p).first); e.focus(); try #require(w.fieldEditor(false, for: nil) as? NSTextView).insertText("丙", replacementRange: NSRange(location: NSNotFound, length: 0)); let typed = s.value.iconParts[1].text; #expect(typed.contains("丙"))
        tap(tool("移除", 1), in: p); #expect(s.value.iconParts.map(\.text) == [typed, "乙"] && seen(Entry.self, in: p).map(\.text) == [typed, "乙"])
    }
    /// 填了数没离开那一格，就去点别的：那一行被换掉时它才交数，设置跟着又变一次。行不能摆两遍，数不能丢
    @Test func 填到一半去点别的_行不重影() throws {
        let (p, s) = maker(own(IconPart(.network, .speed), IconPart(.cpu, .ring))), w = hidden(p), old = s.value.iconParts
        func fill(_ t: String) throws { let n = try #require(seen(NumberEntry.self, in: p).first); n.focus(); let v = try #require(w.fieldEditor(false, for: nil) as? NSTextView); v.selectAll(nil); v.insertText(t, replacementRange: NSRange(location: NSNotFound, length: 0)) }
        /// 每块里的东西各一份，一块挨着一块
        func tidy(_ n: Int) { let b = blocks(p); #expect(b.count == n && b.allSatisfy { seen(TileGroup.self, in: $0).count == 1 && seen(SettingRow.self, in: $0).count <= 4 }); #expect(zip(b, b.dropFirst()).allSatisfy { $1.frame.minY - $0.frame.maxY == 16 } && b.last!.superview!.frame.height == b.last!.frame.maxY) }
        try fill("50"); tap(L("添加"), in: p); #expect(s.value.iconParts.count == 3 && s.value.iconParts[0].hush == 50); tidy(3)
        try fill("70"); choose(L("读数"), 1, in: p); #expect(s.value.iconParts[0].reading == .cpu && s.value.iconParts[0].hush == 70 && s.value.iconParts.count == 3); tidy(3)
        s.edit { $0.iconParts[0] = IconPart(.network, .speed) }; try fill("90"); tap(L("完成"), in: p); #expect(s.value.iconParts[0].hush == 90 && s.value.iconParts.count == 3 && blocks(p).isEmpty); tap(L("编辑"), in: p); tidy(3)
        try fill("30"); s.edit { $0.off = [.network] }; #expect(s.value.iconParts[0].hush == 90, "还没离开那一格"); tidy(3)
        // 填到一半点“算了”，连这个数也不算
        try fill("20"); tap(L("取消"), in: p); #expect(s.value.iconParts[0].hush == 90 && s.value.iconParts.count == 3 && old.count == 2)
    }
    /// 打着字的时候只通知、不存盘，离开那一格才存。关窗、换页、退出程序也算离开
    @Test func 打到一半就关窗_也算打完了() throws {
        var done: [String] = [], got = 0.0; let e = Entry("文字内容", width: 200, ink: .light), n = NumberEntry("数值", 5, 0...99, ink: .light) { got = $0 }, page = Box(300, 100); e.onDone = { done.append($0) }
        let w = NSWindow(contentRect: page.frame, styleMask: .borderless, backing: .buffered, defer: true); w.isReleasedWhenClosed = false; w.contentView = page; page.add(e, 0, 0); page.add(n, 0, 40)
        func type(_ t: String) throws { let v = try #require(w.fieldEditor(false, for: nil) as? NSTextView); v.selectAll(nil); v.insertText(t, replacementRange: NSRange(location: NSNotFound, length: 0)) }
        e.focus(); try type("ab"); #expect(done.isEmpty); page.removeFromSuperview(); #expect(done == ["ab"])
        w.contentView = page; n.focus(); try type("42"); w.contentView = Box(300, 100); #expect(got == 42)
        func quit() { NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil) }
        done = []; quit(); #expect(done.isEmpty); w.contentView = page; e.focus(); try type("cd"); #expect(done.isEmpty); quit(); #expect(done == ["cd"])
    }
    @Test func 网速低于多少就藏起来() throws {
        let (p, s) = maker(own(IconPart(.network, .speed, number: false))), n = try #require(seen(NumberEntry.self, in: mine(p)).first); n.text = "50"; n.finish(); #expect(s.value.iconParts[0].hush == 50)
        #expect(find(L("显示数值"), in: mine(p)) == nil); tap(L("走势图"), in: mine(p)); #expect(s.value.iconParts[0].picture == .flow && seen(NumberEntry.self, in: mine(p)).first?.value == 50)
    }
    @Test func 磁盘读写() {
        let (p, s) = maker(own(IconPart(.cpu, .ring), IconPart(.text, text: ""))); func part() -> IconPart { s.value.iconParts[0] }; choose(L("读数"), 5, in: mine(p)); #expect(part().reading == .io && part().picture == .speed && !IconPart(first: .io).number)
        // 图上自己写着两个数，不用问写不写数字；也没有“低于多少就藏起来”
        #expect(find(L("显示数值"), in: mine(p)) == nil && picked(L("标签"), in: mine(p)) != nil && seen(NumberEntry.self, in: mine(p)).isEmpty && words(p).contains(L("上方写入，下方读取"))); tap(L("走势图"), in: mine(p)); #expect(part().picture == .flow && words(p).contains(L("写入向上，读取向下")))
        choose(L("读数"), 6, in: mine(p)); #expect(part().reading == .read && part().number && find(L("显示数值"), in: mine(p)) != nil)
        // 文字里要写明是读还是写
        #expect(find(L("插入%@", L("磁盘读写")), in: mine(p)) == nil); tap(L("插入%@", L("磁盘写")), in: mine(p)); #expect(s.value.iconParts[1].text == "{写}")
    }
    /// 没选它，先说一声；选上了还在，只是变橙
    @Test func 太宽才提醒() {
        let (p, s) = pane(own(IconPart(.temperature, .ring))); func warned(_ n: String) -> Bool { find(n, .radioButton, in: p)?.accessibilityHelp()?.isEmpty == false }
        #expect(!warned(L("自定义"))); s.edit { $0.iconParts = Settings.IconStyle.four.parts }; #expect(warned(L("自定义")))
        #expect(warned(L("四项组合"))); s.edit { $0.icon = .four }; #expect(warned(L("四项组合"))); s.edit { $0.icon = .curve }; #expect(!warned(L("温度曲线")) && !warned(L("温度和 CPU")))
    }
    /// 顶上那条画的和菜单栏上一样宽，太宽也在那儿说
    @Test func 顶上那条() {
        let (p, s) = maker(own(IconPart(.temperature, .ring))), strip = seen(IconStrip.self, in: p)[0], long = L("较宽，带刘海的屏幕可能显示不全"); #expect(words(strip).contains(L("实际大小，数值为当前读数")) && !words(strip).contains(long)); s.edit { $0.iconParts = Settings.IconStyle.four.parts }; #expect(words(strip).contains(long))
        // 不会出现的那块变淡，看得出排在哪
        func pale() -> [Bool] { seen(FaceView.self, in: strip).map { $0.alphaValue < 1 } }; #expect(pale().allSatisfy { !$0 }); let off = Topic.memory, n = s.value.iconParts.firstIndex { $0.reading == .memory }!; s.edit { $0.off = [off] }; #expect(pale().enumerated().filter(\.element).map(\.offset).contains { $0 == n || $0 == n + 1 })
    }
    /// 刚打开“电池”模块，头一份还没读来：照样能选，不说没有
    @Test func 有电池的电脑_还没读到时照样能选() {
        let feed = Fixture.idle.feed(); var v = Settings(); v.islandOn = true; v.icon = .custom; v.iconParts = [IconPart(.battery, .cell)]; var s = feed.now; s.battery = nil; feed.push(s)
        let p = DisplayPane(feed: feed, ink: .light, store: SettingsStore(inMemory: v), agent: AgentLink(showing: AgentState())); p.refresh(feed); #expect(find(L("电池"), .checkBox, in: opened(p)) != nil); tap(L("编辑"), in: p); #expect(seen(TileGroup.self, in: blocks(p)[0]).count == 1 && !words(p).contains(L("这台电脑没有电池")))
    }
    /// 这台电脑没有的，下面几行都不问；模块关着的照样能改，打开就有
    @Test func 画不出来的说为什么() {
        let (p, s) = maker(battery: false) { $0.icon = .custom; $0.iconParts = [IconPart(.battery, .cell), IconPart(.network, .speed), IconPart(.temperature, .ring)]; $0.off = [.network, .cpu, .gpu] }
        let b = blocks(p), off = L("“%@”已停用，图标中不显示", L("网络")); #expect(b.map(reading) == [L("电池"), L("网速"), L("温度")] && b.map { seen(TileGroup.self, in: $0).count } == [0, 1, 1]); #expect(words(b[0]).contains(L("这台电脑没有电池")) && words(b[1]).contains(off) && !words(b[2]).contains(off))
        // 再放一块也不挑关掉的
        tap(L("添加"), in: p); #expect(s.value.iconParts.last?.reading == .memory); s.edit { $0.off = [] }; #expect(!words(p).contains(off))
    }
    @Test func 存档里的怪样子() {
        let (p, s) = maker { $0.icon = .custom; $0.iconParts = [] }; #expect(blocks(p).map(reading) == [L("温度")]); choose(L("标签"), 1, in: p); #expect(s.value.iconParts == [IconPart(.temperature, .ring, tag: .word)])
        s.edit { $0.iconParts = Array(repeating: IconPart(.cpu, .speed, second: .cpu), count: 6) }; #expect(blocks(p).count == 4 && find(L("添加"), in: p) == nil); tap(tool("移除", 1), in: p); #expect(s.value.iconParts.count == 3)
    }
    /// 每样读数、每种画法都摆一遍：字写得全，不压着、不出界；每个小样都有名字，同一排里不重名
    @Test(arguments: [Language.zh, .en]) func 怎么拼都不挤(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let (p, s) = maker { $0.icon = .custom }
        for r in IconPart.Reading.allCases { for k in IconPart.pictures(r) {
            s.edit { $0.iconParts = Array(repeating: IconPart(r, k, text: "{CPU}"), count: 2) }; let all = blocks(p), what = "\(l) \(r) \(String(describing: k))"; #expect(all.count == 2 && all[1].frame.minY == all[0].frame.maxY + 16 && cut(mine(p)).isEmpty, "\(what)：\(cut(mine(p)))")
            for row in seen(SettingRow.self, in: all[0]) { if let s = squeezed(row) { Issue.record("\(what)：\(s)") } }
            for g in seen(TileGroup.self, in: all[0]) { let names = g.list.map { $0.accessibilityLabel() ?? "" }; #expect(!names.contains("") && Set(names).count == names.count && g.list.count(where: \.isOn) == 1, "\(what)"); #expect(g.list.allSatisfy { g.bounds.insetBy(dx: -0.01, dy: 0).contains($0.frame) }, "\(what)") }
        } }
    }
    @Test func 键盘在一排里换() throws {
        let (p, s) = maker(own(IconPart(.gpu, .ring))), g = try #require(seen(TileGroup.self, in: blocks(p)[0]).first); key(124, g.list[0]); #expect(s.value.iconParts[0].picture == .bar && g.list[1].isOn); key(123, g.list[1]); key(123, g.list[0]); #expect(s.value.iconParts[0].picture == .ring)
    }
    @Test func 页关了就放掉() {
        weak var gone: DisplayPane?; var v = Settings(); v.icon = .custom; v.iconParts = [IconPart(.text, text: "{CPU}"), IconPart(.network, .speed), IconPart(.cpu, .two)]; let store = SettingsStore(inMemory: v), feed = Fixture.idle.feed(), agent = AgentLink(showing: AgentState())
        autoreleasepool { let p = DisplayPane(feed: feed, ink: .light, store: store, agent: agent); p.refresh(feed); tap(L("编辑"), in: p); store.edit { $0.iconParts.append(IconPart(.time)) }; p.leave(); gone = p }; #expect(gone == nil && agent.onChange == nil); store.edit { $0.icon = .four }
    }
}
