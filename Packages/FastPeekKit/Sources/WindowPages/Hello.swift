import AppKit
import Core
import Kit

/// 第一次打开时的小窗：想在外面放什么、登录时打开吗、有新版怎么办。
/// 点了“好了”才算答过；没答过之前不自己连网，下次打开还会问。
public final class Hello {
    public var onDone: (() -> Void)?
    public let window: NSWindow
    private let store: SettingsStore, agent: AgentLink, feed: Feed?

    /// 给了 feed，图里写的就是现在的读数；没给就写个样子
    public init(store: SettingsStore, agent: AgentLink, feed: Feed? = nil) {
        self.store = store; self.agent = agent; self.feed = feed; let w = Sheet(contentRect: CGRect(x: 0, y: 0, width: HelloCard.width, height: 490), styleMask: [.borderless], backing: .buffered, defer: true); window = w
        w.title = "FastPeek"; w.isReleasedWhenClosed = false; w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = true; w.isMovableByWindowBackground = true; w.appearance = store.value.theme.appearance
        build(login: true); w.center()
    }
    public func show() { window.makeKeyAndOrderFront(nil); NSApp.activate() }

    private func build(login: Bool) {
        let c = HelloCard(ink: .window(dark: window.effectiveAppearance.isDark), store: store, login: login, feed: feed)
        c.onDone = { [weak self, weak c] in
            guard let self, let c else { return }
            store.edit { $0.greeted = true }; if c.login { agent.ask(.login) }; feed?.need([], for: self); window.close(); onDone?()
        }
        // 系统叫的时候正在画，等这一轮画完再重建
        c.onAppearance = { [weak self, weak c] in DispatchQueue.main.async { if let self, let c { self.build(login: c.login) } } }
        feed?.need([.basics, .sensors], for: self); window.setContentSize(c.frame.size); window.contentView = c; window.invalidateShadow()
    }
    /// 没有标题栏的窗口，系统默认不给键盘。回车一直是“好了”，键盘走到别的上面也一样；点别的用空格
    private final class Sheet: NSWindow {
        override var canBecomeKey: Bool { true }
        override func sendEvent(_ e: NSEvent) { if e.type == .keyDown, e.keyCode == 36 || e.keyCode == 76 { (contentView as? HelloCard)?.onDone?() } else { super.sendEvent(e) } }
    }
}

/// 小窗里的内容。勾了哪样，外面马上就有哪样，看得见再决定
final class HelloCard: Box {
    static let width: CGFloat = 744
    var onDone: (() -> Void)?, onAppearance: (() -> Void)?
    private(set) var login: Bool
    private let ink: Ink, store: SettingsStore
    private var tiles: [(key: WritableKeyPath<Settings, Bool>, tile: Tile, words: String)] = [], pictures: [DeskPicture] = [], isLast: [Bool?] = [nil, nil, nil]

    init(ink: Ink, store: SettingsStore, login: Bool, feed: Feed? = nil) {
        self.login = login; self.ink = ink; self.store = store; super.init(CGRect(x: 0, y: 0, width: Self.width, height: 490))
        let back = Layer(); back.backgroundColor = ink.page; back.cornerRadius = 20; back.borderWidth = 1; back.borderColor = ink.hair; add(back)
        add(OwnIcon(44), 24, 24); add(TextLine(L("选择显示位置"), Fonts.text(Size.head, .semibold), ink.ink), 82, 44); add(TextLine(L("可多选，点击任意一项均可打开面板，查看全部读数"), Fonts.text(), ink.ink2, limit: 638), 82, 64)

        // 三样随便勾，至少留一样，和设置里“显示”那三个开关是同一份。每样的图都是同一整块屏幕，只差放了什么
        let hasNotch = DisplayPane.hasNotch(store.value), kinds: [(WritableKeyPath<Settings, Bool>, DeskPicture.What, String, String)] = [
            (\.iconOn, .icon, L("菜单栏图标"), L("位于屏幕右上角，占用空间最小")),
            (\.islandOn, .island, L("灵动岛"), hasNotch ? L("位于刘海两侧，鼠标靠近时展开") : L("位于屏幕顶部，鼠标靠近时展开")),
            (\.ballOn, .ball, L("吸附球"), L("停靠在屏幕边缘，闲置数秒后收起"))]
        let group = Box(CGRect(x: 24, y: 89, width: 696, height: 0)), lines = kinds.map { $0.3.wrapped(Fonts.text(Size.note), 200).count }.max() ?? 1; group.setAccessibilityElement(true); group.setAccessibilityRole(.group); group.setAccessibilityLabel(L("显示位置")); addSubview(group)
        for (i, (key, what, name, words)) in kinds.enumerated() {
            let t = Tile(name, words, width: 224, picture: 140, lines: min(3, lines), many: true, ink: ink) { [weak self] in self?.turn(i) }
            pictures.append(t.picture.add(DeskPicture(what, width: 224, notch: hasNotch, ink: ink), 0, 0)); group.add(t, CGFloat(i) * 236, 0); tiles.append((key, t, words))
        }
        group.setFrameSize(NSSize(width: 696, height: tiles[0].tile.frame.height)); var y = group.frame.maxY + 16

        var night: Switch!, news: Choice!; let rows = Flow(CGRect(x: 0, y: 0, width: 664, height: 0)), card = Card(CGRect(x: 24, y: y, width: 696, height: 0), ink: ink)
        night = Switch(L("登录时打开"), login, ink: ink) { [weak self] in self?.login = $0; night.set($0) }
        news = Choice(L("软件更新"), ink: ink) { [L("自动更新"), L("不更新")] } pick: { i in store.edit { $0.update = i == 0 ? .auto : .off } }
        let said = { (v: Settings) in v.update == .off ? L("不自动检查，也不提示，可手动点击“检查更新”") : L("每次打开时检查，运行期间每 24 小时检查一次，不发送任何电脑信息") }, way = SettingRow(L("软件更新"), said(store.value), news, width: 664, ink: ink)
        rows.put(SettingRow(L("登录时打开"), "", night, width: 664, ink: ink)); rows.put(way)
        rows.lay(); card.add(rows, Card.pad, 4); card.setFrameSize(NSSize(width: 696, height: rows.frame.height + 8)); addSubview(card); y = card.frame.maxY + 16

        let go = PushButton(L("完成"), .go, least: 84, ink: ink) { [weak self] in self?.onDone?() }; add(go, 720 - go.frame.width, y)
        add(TextLine(L("以上均可在设置中修改"), Fonts.text(Size.note), ink.ink2), 24, y + 18.5); setFrameSize(NSSize(width: Self.width, height: y + 48)); back.frame = bounds

        let sync = { [weak self] (v: Settings) in self?.mark(v); news.set(v.update == .off ? 1 : 0); way.note = Remark(said(v)) }; sync(store.value); store.watch(self) { sync($1) }
        // 头一份读数还没到，先写个样子
        let show = { [weak self] in if let self, let now = feed?.now, now.cpu.temperature != nil { for p in pictures { p.show(SceneNumbers(now)) } } }; show(); feed?.on(.tick, self, show)
    }
    /// 只剩它一样时去不掉，不然没地方点
    private func turn(_ i: Int) { let k = tiles[i].key; if isLast[i] != true { store.edit { $0[keyPath: k].toggle() } } }
    private func mark(_ v: Settings) {
        let on = tiles.map { v[keyPath: $0.key] }
        for (i, t) in tiles.enumerated() {
            let last = on[i] && on.count { $0 } == 1; t.tile.isOn = on[i]; if last == isLast[i] { continue }
            isLast[i] = last; t.tile.tip(last ? L("至少选择一项") : "", ink: ink); t.tile.setAccessibilityHelp(last ? t.words + L("；") + L("至少选择一项") : t.words)
        }
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); if effectiveAppearance.isDark != ink.isDark { onAppearance?() } }
}

/// 软件自己的图标。系统给的那张四周留着一圈空，画大一点，看得见的那块正好 size 这么大
final class OwnIcon: Box {
    init(_ size: CGFloat) {
        super.init(CGRect(x: 0, y: 0, width: size, height: size)); let l = Layer(), room = size * (1024 / 824 - 1) / 2
        l.frame = bounds.insetBy(dx: -room, dy: -room); l.contentsGravity = .resizeAspect; l.contents = NSApp?.applicationIconImage; add(l)
    }
}
