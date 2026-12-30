import AppKit
import Core
import Kit

/// 设置里的“显示”页：外面放图标、岛还是球，各长什么样、平时显示哪几样、停在哪边。点“编辑”时，自定义图标就在那张卡下面展开。
/// 常驻程序那边改的（按住岛拖到了另一条边）也马上照着换。
final class DisplayPane: SettingsPane {
    private static var tints: [(IconTint, name: String, note: String)] { [(.whenHot, L("异常时变色", of: "选项"), L("平时与菜单栏同色，读数异常时变为橙色或红色")), (.never, L("不变色"), L("始终与菜单栏同色")), (.always, L("始终着色"), L("按数值高低着色"))] }
    private static var edges: [(Settings.Edge, String)] { [(.top, L("顶部")), (.left, L("左侧")), (.right, L("右侧")), (.bottom, L("底部"))] }
    /// 自定义图标正开着时换了深浅，整页会重搭：记着，搭好接着改。换到别的页就不算了
    private(set) static var kept: (store: SettingsStore, was: IconEditor.Was)?

    private let agent: AgentLink
    private var editor: IconEditor!, own: SettingRow!, spots: [Spot: SettingSection] = [:], icons: [IconTile] = [], styles: [(tile: Tile, picture: IslandPicture)] = []
    private var items: [Settings.Item] = [], itemLine: Segments?, shows: SettingRow!
    private var rests: [Rest.Kind] = [], restLine: Segments?, restBox = Box(626, 36)
    /// 时间去掉了再点回来，还是刚才那座城市：换先后就是这么换的
    private var lastTime = Rest(.time)
    override var needs: Set<Feed.Need> { [.basics, .sensors] }
    /// 菜单栏是深是浅：它跟着系统，不跟着软件自己定的外观
    private var isSkyDark: Bool { store.value.theme == .follow ? ink.isDark : NSApplication.shared.effectiveAppearance.isDark }
    /// 岛现在待的那块屏有没有刘海。图里照它画。测试和预览里换掉
    static var hasNotch: (Settings) -> Bool = { v in
        let all = NSScreen.screens; return all.first { $0.id == Home.pick(v.islandScreens, all.map(\.id)) }.map { $0.auxiliaryTopRightArea != nil } ?? false
    }

    init(feed: Feed, ink: Ink, store: SettingsStore, agent: AgentLink) {
        self.agent = agent; super.init(.display, feed: feed, ink: ink, store: store); out(); look(); icon(); island(); ball()
        let hide = section(L("自动隐藏"), L("适用于灵动岛和吸附球")); hide.toggle(L("全屏时隐藏"), \.hideInFullScreen); onSync { [weak hide] in hide?.isHidden = $0.isIconAlone }
        onSync { [weak self] _ in self?.draw() }
        if let k = Self.kept, k.store === store { Self.kept = nil; editor.resume(k.was); turn(open: true) } else { turn(open: false) }
        fill(); sync(); agent.onChange = { [weak self] in self?.sync() }
        // 插拔显示器，岛会换一块屏待着，“放在哪边”和图里的刘海也要跟着换
        NotificationCenter.default.addObserver(self, selector: #selector(screens), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }
    @objc private func screens() { sync() }
    override func leave() {
        super.leave(); agent.onChange = nil; finders.forEach { $0.shut() }; editor.shut()
        // 重搭是放掉这一页马上搭新的，轮到下面这句时新的已经拿走了
        if isEditing { Self.kept = editor.was.map { (store, $0) }; DispatchQueue.main.async { Self.kept = nil } }
    }
    override func refresh(_ feed: Feed) { super.refresh(feed); if fill() { sync() } else { draw() } }
    /// 图标、岛的小样都照现在的设置和数画一遍
    private func draw() {
        let v = store.value, isDark = isSkyDark
        // 展开着又挑了别的图标，就收起来。图标的开关关了，只是跟着那张卡一起藏
        if isEditing, v.icon != .custom { turn(open: false) }; if editor.isHidden != !(isEditing && v.iconOn) { editor.isHidden.toggle() }; if !editor.isHidden { editor.show(v, isDark) }
        for t in icons { t.isHidden = t.style == .custom && v.icon != .custom; if !t.isHidden { t.show(v, feed, isDark, isCut: isCut) } }
        let look = IslandPicture.Look(numbers: SceneNumbers(feed.now), isDark: v.isDark(\.islandTheme, system: ink.isDark), isSkyDark: isDark, hasNotch: Self.hasNotch(v)); for s in styles { s.picture.show(look) }
    }
    /// 自定义图标正展开着
    private var isEditing = false
    /// 正改着图标又点了导航里的“显示”：和“完成”一样，收起来
    override func revisit() { if isEditing { turn(open: false); sync() } }
    private func turn(open: Bool) { isEditing = open; own.replace(open ? editor.buttons : editor.start); editor.top.isHidden = !open; if !open { editor.isHidden = true } }
    override func point(to spot: Spot) { if let s = spots[spot], !s.isHidden { go(to: s) } }

    // MARK: 一组一组

    /// 外面放什么。只剩图标时它关不掉，不然没地方点。只把开关变淡，说明还要看得清
    private func out() {
        let s = section(L("显示位置"), L("至少启用一项，点击任意一项均可打开面板")), store = store
        let turn = Switch(L("菜单栏图标"), true, ink: ink) { on in store.edit { $0.iconOn = on } }, lock = Gate(turn); onSync { turn.set($0.iconOn); lock.isOff = $0.isIconAlone }
        s.row(L("菜单栏图标"), "", lock, own: true) { $0.isIconAlone ? L("灵动岛和吸附球均已关闭，此项需保持启用") : $0.iconOn ? "" : L("已关闭，可从灵动岛或吸附球打开面板") }
        s.toggle(L("灵动岛"), \.islandOn, L("鼠标靠近时展开")); s.toggle(L("吸附球"), \.ballOn, L("停靠在屏幕边缘，闲置时收起"))
    }
    /// 几样选一样，每样画出来给人看
    private func tiles<V: Equatable>(_ name: String, _ all: [(V, PickTile)], _ key: WritableKeyPath<Settings, V>, top: CGFloat, bottom: CGFloat) -> TileGroup {
        let store = store, g = TileGroup(name, all.map(\.1), top: top, bottom: bottom); for (v, t) in all { t.onPress = { store.edit { $0[keyPath: key] = v } } }
        onSync { [weak g] s in g?.set(all.firstIndex { $0.0 == s[keyPath: key] }) }; return g
    }
    private func theme(_ s: SettingSection, _ name: String, _ who: String, _ key: WritableKeyPath<Settings, Theme>, _ note: String = "", say: ((Settings) -> String)? = nil) {
        s.pick(name, [(.follow, L("跟随软件")), (.light, L("浅色")), (.dark, L("深色"))], key, note, label: L("%@的主题", who), say: say)
    }
    private func look() {
        let s = section(L("外观"), say: { v in
            let own = [(v.panelTheme, L("面板")), (v.islandTheme, L("灵动岛")), (v.ballTheme, L("吸附球"))].filter { $0.0 != .follow }.map(\.1)
            return own.isEmpty ? L("应用于整个软件，面板、灵动岛和吸附球可单独设置") : L("%@已单独设置主题", own.joined(separator: L("、")))
        }), w = TileGroup.width(626, 3)
        let all = [(Theme.follow, L("跟随系统")), (.light, L("浅色")), (.dark, L("深色"))].map { t, name in let c = PickTile(name, "", width: w, picture: w * 0.56, ink: ink); c.picture.add(LookPicture(t, width: w), 0, 0); return (t, c) }
        s.rows.put(tiles(L("外观"), all, \.theme, top: 10, bottom: 10)); theme(s, L("面板主题"), L("面板"), \.panelTheme, L("菜单栏图标始终跟随菜单栏"))
    }
    private func icon() {
        let s = section(L("菜单栏图标"), L("选择预设样式，或自定义")); spots[.icon] = s; onSync { [weak s] in s?.isHidden = !$0.iconOn }
        let all: [(Settings.IconStyle, String, CGFloat)] = [(.temperature, L("温度"), 1), (.numbers, L("温度和 CPU"), 1), (.curve, L("温度曲线"), 1), (.cores, L("每个核"), 1), (.memory, L("内存"), 1), (.speed, L("网速"), 1), (.four, L("四项组合"), 2), (.custom, L("自定义"), 4)]
        icons = all.map { IconTile($0, $1, width: TileGroup.width(626, 4, span: $2), ink: ink) }; let grid = tiles(L("图标样式"), icons.map { ($0.style, $0) }, \.icon, top: 6, bottom: 8); s.rows.put(grid)
        let cut = s.rows.put(Told(L("图标现在被刘海挡住了，菜单栏上看不到。选窄一点的，或者收起几个别的图标。"), top: 0, .warn, ink: ink)); onSync { [weak self, weak cut] _ in cut?.isHidden = self?.isCut != true }
        s.pick(L("图标颜色"), Self.tints.map { ($0.0, $0.name) }, \.iconTint) { v in Self.tints.first { $0.0 == v.iconTint }?.note ?? "" }
        let e = IconEditor(self) { [weak self] in self?.turn(open: $0); self?.sync() }; editor = e; own = s.row(L("自定义图标"), L("最多四项，可选择读数和图形")); s.rows.put(e.top); list.put(e, gap: 16)
        // 点开以后把这一行提到上面，下面几块才看得见
        e.onOpen = { [weak self] in if let self { scroll(to: own, gap: 24, slides: true) } }
    }
    private func island() {
        let s = section(L("灵动岛"), L("停靠在屏幕边缘的信息条")); spots[.island] = s; let who = L("灵动岛"), w = TileGroup.width(626, 3); onSync { [weak s] in s?.isHidden = !$0.islandOn }
        let all: [(IslandStyle, String, yes: String, no: String)] = [(.band, L("连成一条"), L("收起时为黑色，与刘海相连"), L("顶部居中，单条")), (.apart, L("两边各一块"), L("收起时使用所选主题"), L("顶部居中，两块并排")), (.bare, L("只有字"), L("无底板，位于刘海右侧"), L("顶部居中，仅文字"))]
        // 英文说明长，折成两行，三张一样高
        let font = Fonts.text(Size.note), lines = all.flatMap { [$0.yes, $0.no] }.map { $0.wrapped(font, w - 24).count }.max() ?? 1
        let cards = all.map { v, name, yes, no in
            let t = PickTile(name, yes, width: w, picture: w * 0.36, lines: min(2, lines), ink: ink), p = t.picture.add(IslandPicture(v, width: w), 0, 0); styles.append((t, p)); onSync { [weak t] in t?.say(name, Self.hasNotch($0) ? yes : no) }; return (v, t)
        }
        s.rows.put(tiles(L("灵动岛样式"), cards, \.islandStyle, top: 6, bottom: 0)); s.rows.put(Told(L("仅影响停靠在顶部时的收起状态"), top: 8, ink: ink))
        rest(s)
        s.pick(L("宽度"), [(.small, L("小巧")), (.wide, L("全看"))], \.islandWidth, label: L("灵动岛宽度")) { $0.islandWidth == .wide ? L("全看：内容完整，含走势图") : L("小巧：内容精简") }
        shows = s.row(L("展开后显示"), L("宽度随内容增减"), wide: true, own: true); onSync { [weak self] in self?.mark($0) }
        let edges = Self.edges, store = store, edge = Choice(L("灵动岛停靠位置"), ink: ink) { edges.map(\.1) } pick: { i in if let id = Self.screen(store.value) { store.edit { $0.islandSeats[id] = .init(edges[i].0, 0.5) } } }
        s.row(L("停靠位置"), L("也可直接拖动灵动岛"), edge, own: true); onSync { [weak edge] in edge?.set(Self.edge($0)) }
        // 收着时不一定用这个主题，先说清楚
        let isDark = ink.isDark
        theme(s, L("主题"), who, \.islandTheme) { v in
            if Self.edge(v) != 0 { return "" }; if v.islandStyle == .bare { return L("展开时生效，收起时跟随菜单栏") }
            return v.islandStyle == .apart || !Self.hasNotch(v) ? L("收起和展开时均生效") : v.isDark(\.islandTheme, system: isDark) ? L("深色为纯黑，与刘海相连") : L("收起时为黑色，展开后为浅色")
        }
        shape(s, who, \.islandForm)
    }
    private func ball() {
        let s = section(L("吸附球"), L("可拖动，松开后吸附到最近的屏幕边缘")), who = L("吸附球"), store = store; spots[.ball] = s; onSync { [weak s] in s?.isHidden = !$0.ballOn }; ballRest(s); theme(s, L("主题"), who, \.ballTheme)
        let same = Tag(L("与灵动岛相同"), ink: ink), alike = PushButton(L("与灵动岛同步"), small: true, ink: ink) { store.edit { $0.ballForm = $0.islandForm } }, row = s.row(L("外形"), "", same)
        onSync { [weak row] in row?.replace($0.ballForm == $0.islandForm ? same : alike) }; shape(s, who, \.ballForm)
    }

    // MARK: 平时显示

    /// 能放的几样：关掉的读数、没有的部件不列，已经挑着的留着
    private func kinds(_ on: [Rest.Kind]) -> [Rest.Kind] { Rest.Kind.allCases.filter { on.contains($0) || !($0.topic.map(store.value.off.contains) ?? false) && ($0 != .battery || feed.machine.hasBattery) } }
    /// 块上、下拉里写的，温度的英文写短的
    private static func title(_ k: Rest.Kind) -> String { k == .temperature ? L("温度", of: "岛上放的") : k.name }
    /// 岛上现在是哪几样。没改过的，就是自动放的那几样
    private func resting(_ v: Settings) -> [Rest] { v.islandRest ?? v.autoRest(battery: feed.machine.hasBattery, onTop: Self.edge(v) == 0) }
    /// 岛平时显示：照点的先后排，写着第几个。改的是现在这种宽窄的那一份
    private func rest(_ s: SettingSection) {
        let store = store, back = PushButton(L("恢复默认"), ink: ink) { [weak self] in self?.lastTime = Rest(.time); store.edit { $0.islandRest = nil } }, gate = Gate(back)
        s.row(L("平时显示"), "", gate) { v in
            let i = Self.edge(v); return i == 1 || i == 2 ? L("按点击顺序从上到下显示，最多 %d 项，小巧和全看分别设置", Rest.most) : L("按点击顺序从左到右显示，最多 %d 项，小巧和全看分别设置", Rest.most)
        }
        s.rows.put(restBox)
        let town = town(L("时间的城市")) { [weak self] v in self?.resting(v).first { $0.kind == .time } } put: { [weak self] in self?.time($0) }
        let named = Switch(L("显示城市名"), true, ink: ink) { [weak self] on in self?.time { $0.isNamed = on } }, row = s.row(L("时间"), "", Line([town, Told(L("城市名"), side: ink), named]), own: true)
        onSync { [weak self, weak gate, weak named, weak row] v in
            guard let self else { return }; gate?.isOff = v.islandRest == nil; mark(resting(v))
            let time = resting(v).first { $0.kind == .time }; row?.isHidden = time == nil; if let time { named?.set(time.isNamed) }
        }
    }
    /// 挑了哪几样写到那一排上。能放的变了，整排换一个
    private func mark(_ on: [Rest]) {
        let on = on.map(\.kind), all = kinds(on)
        if all != rests || restLine == nil {
            rests = all; restLine?.removeFromSuperview()
            let s = Segments(L("灵动岛平时显示") + L("，") + L("最多 %d 项", Rest.most), all.map(Self.title), limit: 626, many: true, numbered: true, ink: ink) { [weak self] i in self?.turn(all[i]) }; restLine = restBox.add(s, 0, 0)
        }
        restLine?.set(order: on.compactMap(all.firstIndex), most: Rest.most)
    }
    /// 点一下：没挑的排到最后，挑了的去掉。至少留一样，满了的点不动
    private func turn(_ k: Rest.Kind) {
        var l = resting(store.value)
        if let i = l.firstIndex(where: { $0.kind == k }) { if l.count < 2 { return }; if k == .time { lastTime = l[i] }; l.remove(at: i) } else { if l.count >= Rest.most { return }; l.append(k == .time ? lastTime : Rest(k)) }
        store.edit { $0.islandRest = l }
    }
    /// 岛上那一样时间，改城市、改写不写名字
    private func time(_ change: (inout Rest) -> Void) { var l = resting(store.value); if let i = l.firstIndex(where: { $0.kind == .time }) { change(&l[i]); store.edit { $0.islandRest = l } } }
    /// 时间写哪儿的
    private func town(_ name: String, now: @escaping (Settings) -> Rest?, put: @escaping ((inout Rest) -> Void) -> Void) -> CityFinder {
        let store = store, f = CityFinder.time(name, pane: self) { now(store.value)?.town } take: { t in put { $0.town = t } }; onSync { [weak f] in if let t = now($0)?.town { f?.set(CityFinder.title(t)) } }; finders.append(f); return f
    }
    private var finders: [CityFinder] = []
    /// 球上只放一样
    private func ballRest(_ s: SettingSection) {
        let store = store, change: ((inout Rest) -> Void) -> Void = { c in store.edit { c(&$0.ballRest) } }, town = town(L("吸附球的城市"), now: { $0.ballRest }, put: change); var open: [Rest.Kind] = []
        let c = Choice(L("吸附球平时显示"), least: 104, most: 104, ink: ink) { [weak self] in self?.kinds([store.value.ballRest.kind]).map(Self.title) ?? [] } pick: { i in if open.indices.contains(i), open[i] != store.value.ballRest.kind { store.edit { $0.ballRest = Rest(open[i]) } } }
        c.onOpen = { [weak self] in open = self?.kinds([store.value.ballRest.kind]) ?? [] }; s.row(L("平时显示"), "", Line([town, c]), own: true)
        let named = s.toggle(L("显示城市名"), \.ballRest.isNamed)
        onSync { [weak self, weak c, weak town, weak named] v in let k = v.ballRest.kind; c?.set(self?.kinds([k]).firstIndex(of: k) ?? 0); town?.isHidden = k != .time; named?.isHidden = k != .time }
    }

    // MARK: 岛和球

    /// 岛现在停在哪块屏。每块屏停在哪边各记一份
    private static func screen(_ v: Settings) -> String? { Home.pick(v.islandScreens, NSScreen.screens.map(\.id)) }
    private static func edge(_ v: Settings) -> Int { let now = screen(v).flatMap { v.islandSeats[$0]?.edge } ?? .top; return edges.firstIndex { $0.0 == now } ?? 0 }

    /// 外形的两根滑杆，一格 2。拖着的时候只通知、不存，岛和球跟着变给人看；松手存一次
    private func shape(_ s: SettingSection, _ who: String, _ key: WritableKeyPath<Settings, Settings.Form>) {
        let store = store, usual = Settings.Form()
        for (name, note, range, part) in [(L("圆角"), "", Settings.Form.radiusRange, \Settings.Form.radius), (L("底盘"), L("贴边一侧向两端延伸的宽度"), Settings.Form.baseRange, \Settings.Form.base)] {
            let one = Slider(label: who + L("，") + name, range, mark: usual[keyPath: part], ink: ink) { v, done in store.edit(save: done) { $0[keyPath: key][keyPath: part] = v } }
            onSync { [weak one] in one?.set($0[keyPath: key][keyPath: part]) }; s.row(name, note, one, own: true)
        }
    }
    /// 岛上能放哪几样。没有的部件、关掉了的模块不列。返回列的换了没有
    @discardableResult private func fill() -> Bool {
        let store = store, off = store.value.off, all = Settings.Item.allCases.filter { ($0 != .battery || feed.machine.hasBattery) && !(Topic(rawValue: $0.rawValue).map(off.contains) ?? false) }
        guard all != items else { return false }; items = all
        let s = Segments(L("灵动岛展开后显示"), all.map { $0 == .temperature ? L("温度", of: "岛上放的") : Topic(rawValue: $0.rawValue)?.name ?? L("耗电最高", of: "岛上放的") }, pad: 60, limit: 626, many: true, ink: ink) { i in
            // 至少留一样读数，只剩“耗电最高”不算
            store.edit { v in var new = v.islandItems.symmetricDifference([all[i]]); if !all.contains(where: { $0 != .who && new.contains($0) }) { new.insert(all[i]) }; v.islandItems = new }
        }
        itemLine = s; shows.replace(s); return true
    }
    private func mark(_ v: Settings) { itemLine?.set(Set(items.indices.filter { v.islandItems.contains(items[$0]) })) }
    /// 图标开着，菜单栏上却看不到
    private var isCut: Bool { agent.state.iconCut && store.value.iconOn }
}

/// 选择卡下面的一句小字，占满一行
final class Told: Box {
    init(_ text: String, top: CGFloat, _ level: Level = .normal, width: CGFloat = 626, ink: Ink) {
        let font = Fonts.text(Size.note), says = text.wrapped(font, width); super.init(CGRect(x: 0, y: 0, width: width, height: top + 16 * CGFloat(says.count) + 4))
        for (i, s) in says.enumerated() { add(TextLine(s, font, ink.text(level)), 0, top + 12 + CGFloat(i) * 16) }; add(Voice(bounds), 0, 0).read(text)
    }
    /// 夹在一排控件里的一个词。旁边的控件自己念，这里不念
    init(_ word: String, side ink: Ink) { let t = TextLine(word, Fonts.text(Size.note), ink.ink2); super.init(CGRect(x: 0, y: 0, width: ceil(t.width), height: 16)); add(t, 0, 12.4) }
}

/// 一种图标：上面是它现在的样子，和真的一样大，画在菜单栏那样的底上
final class IconTile: PickTile {
    let style: Settings.IconStyle
    private let ink: Ink, title: String, face = FaceView(), note = TextLine(), high: CGFloat = 44
    private var isCut = false
    init(_ style: Settings.IconStyle, _ title: String, width: CGFloat, ink: Ink) {
        self.style = style; self.title = title; self.ink = ink; super.init(title, "", width: width, picture: high, ink: ink); face.room = width - 16; picture.addSubview(face); add(note)
    }
    func show(_ v: Settings, _ feed: Feed, _ isDark: Bool, isCut: Bool) {
        // 小样只看样式和颜色，暂停时也不变灰
        var v = v; v.icon = style; v.paused = false; self.isCut = isCut; picture.layer!.backgroundColor = FaceView.sky(isDark); face.show(v, feed, dark: isDark)
        face.setFrameOrigin(NSPoint(x: ((bounds.width - face.frame.width) / 2).rounded(), y: (high - IconFace.height) / 2)); warn()
    }
    /// 没选它，只是先说一声；选上了才是真要留意的。真的被刘海挡住了，下面另有一句，这里就不说了
    private func warn() {
        let says = FaceView.isTooWide(face.face.width) && !isCut ? L("较宽，带刘海的屏幕可能显示不全") : "", x = 12 + ceil((title as NSString).size(withAttributes: [.font: Fonts.text(Size.body, .medium)]).width) + 8
        setAccessibilityHelp(says); note.set(says, Fonts.text(Size.note), isOn ? ink.text(.warn) : ink.ink2, limit: bounds.width - x - 36); note.put(x, high + 24)
    }
}
