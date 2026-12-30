import AppKit
import Core
import Kit

extension HotKey.Action {
    public var name: String {
        switch self {
        case .panel: L("面板"); case .procs: L("进程"); case .history: L("历史")
        case .cpu: L("CPU"); case .gpu: L("GPU 和神经引擎"); case .temperature: L("温度和风扇"); case .memory: L("内存"); case .disk: L("磁盘"); case .network: L("网络"); case .battery: L("电池"); case .clock: L("时钟")
        }
    }
}

/// 快捷键：点一格，再按想用的键
final class KeysPane: SettingsPane {
    private let agent: AgentLink
    private var caps: [HotKey.Action: KeyCap] = [:], rows: [HotKey.Action: SettingRow] = [:]
    /// 正等着按键的那一格
    private var waiting: HotKey.Action?
    private var monitor: Any?, tokens: [NSObjectProtocol] = []
    /// 能不能登记。测试时换掉
    var isFree: @MainActor (HotKey) -> Bool = HotKeys.isFree

    init(feed: Feed, ink: Ink, store: SettingsStore, agent: AgentLink) {
        self.agent = agent; super.init(.keys, feed: feed, ink: ink, store: store)
        for (title, note, list) in [(L("打开"), L("点击右侧后按下组合键，在任意软件中均可使用"), [HotKey.Action.panel, .procs, .history]),
                                    (L("直接打开详情页"), L("打开面板并显示对应的详情页"), [.cpu, .gpu, .temperature, .memory, .disk, .network, .battery, .clock])] {
            let s = section(title, note)
            for a in list {
                let c = KeyCap(a.name, ink: ink) { [weak self] in self?.listen(self?.waiting == a ? nil : a) } remove: { [weak self] in self?.listen(nil); store.edit { $0.keys[a.rawValue] = nil } }
                caps[a] = c; rows[a] = s.row(a.name, "", c, own: true)
            }
        }
        onSync { [weak self] _ in self?.show() }; sync(); agent.onChange = { [weak self] in self?.show() }
    }
    override func leave() { super.leave(); listen(nil); agent.onChange = nil }

    private func show(_ clash: String? = nil) {
        for (a, c) in caps {
            let key = store.value.keys[a.rawValue]; c.show(key, waiting: a == waiting)
            // 设好以后被别的软件抢了，也在这里说
            let lost = key != nil && agent.state.refused.contains(a.rawValue) ? L("未生效，此快捷键已被其他软件占用") : nil
            rows[a]?.note = (a == waiting ? clash : lost).map { Remark($0, .hot) } ?? Remark("")
        }
        lay()
        if let clash, let window { NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [.announcement: clash, .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
    }

    /// 等着按键。常驻程序先把登记过的都松开：不然按到已经在用的，会直接触发，录不进来
    private func listen(_ a: HotKey.Action?) {
        guard a != waiting else { return }
        if waiting == nil { agent.ask(.freeKeys) } else if a == nil { agent.ask(.useKeys) }
        waiting = a; show()
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        tokens.forEach(NotificationCenter.default.removeObserver); tokens = []
        guard a != nil else { return }
        // 比菜单先拿到，⌘Q、⌘W 这些也能录
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] e in MainActor.assumeIsolated { self?.take(e) ?? false } ? nil : e }
        tokens = [NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.listen(nil) } }]
    }
    /// 返回 true 是这一下归我了
    private func take(_ e: NSEvent) -> Bool {
        guard let a = waiting else { return false }
        if e.type == .leftMouseDown { let c = caps[a]!; if !c.bounds.contains(c.convert(e.locationInWindow, from: nil)) { listen(nil) }; return false }
        if e.keyCode == 53 { listen(nil); return true }
        press(HotKeys.from(e)); return true
    }
    /// 按了一个键。没按着 ⌃⌥⌘ 里的任何一个、或者已经有人用了，就说为什么，接着等
    func press(_ k: HotKey?) {
        guard let a = waiting else { return }
        guard let k else { show(L("需包含 ⌃、⌥ 或 ⌘")); return }
        if let other = HotKey.Action.allCases.first(where: { $0 != a && store.value.keys[$0.rawValue].map { $0.code == k.code && $0.mods == k.mods } == true }) { show(L("已用于“%@”，请更换", other.name)); return }
        guard isFree(k) else { show(L("已被其他软件占用，请更换")); return }
        store.edit { $0.keys[a.rawValue] = k }; listen(nil)
    }
    func begin(_ a: HotKey.Action) { listen(a) }
}

/// 写着快捷键的一格，148×28：没设、设了、正等着按。设了的右头有个小叉
final class KeyCap: Box {
    private static let wide: CGFloat = 148
    private let ink: Ink, name: String, plate: Plate, halo = Shape(), main: Press, off: Press
    private var signs: [TextLine] = [], isWaiting = false, isFocused = false

    init(_ name: String, ink: Ink, press: @escaping () -> Void, remove: @escaping () -> Void) {
        self.ink = ink; self.name = name; plate = Plate(ink, ink.float, radius: 8, lift: .control, edge: ink.edge, inside: true)
        main = Press(CGRect(x: 0, y: 0, width: Self.wide, height: 28), label: name, press: press); off = Press(CGRect(x: 0, y: 0, width: 28, height: 28), label: L("移除“%@”的快捷键", name), press: remove)
        super.init(CGRect(x: 0, y: 0, width: Self.wide, height: 28)); let sign = Glyph(.close, 12, 1.5, ink.ink2)
        halo.fillColor = nil; halo.lineWidth = 4; halo.strokeColor = ink.accentWash; halo.path = CGPath(roundedRect: bounds.insetBy(dx: -2, dy: -2), cornerWidth: 10, cornerHeight: 10, transform: nil); add(halo); plate.frame = bounds; add(plate)
        add(main, 0, 0); add(off, Self.wide - 28, 0); off.add(sign, 8, 8); off.tip(L("移除"), ink: ink)
        main.onHover = { [weak self] _ in self?.paint() }; off.onHover = { sign.color = $0 ? ink.ink : ink.ink2 }; show(nil, waiting: false)
    }
    func show(_ k: HotKey?, waiting: Bool) {
        isWaiting = waiting; signs.forEach { $0.removeFromSuperlayer() }; let has = k != nil && !waiting
        off.isHidden = !has; main.setFrameSize(NSSize(width: has ? Self.wide - 28 : Self.wide, height: 28))
        let text = waiting ? [L("按下组合键")] : k?.signs ?? [L("未设置")], font = Fonts.text(Size.body, has ? .medium : .regular); var x: CGFloat = 10
        signs = text.map { let t = main.add(TextLine($0, font, has ? ink.ink : ink.ink2, limit: Self.wide - 20), x, 18.5); x += t.width + 4; return t }
        main.setAccessibilityLabel(L("%@的快捷键", name) + L("，") + text.joined(separator: " ")); paint()
    }
    private func paint() { halo.isHidden = !isWaiting; plate.edge = isWaiting ? ink.accent : main.isOver ? ink.edge2 : ink.edge }
}
