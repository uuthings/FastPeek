import AppKit
import Core
import Kit

/// 大窗口里的“进程”页：看谁在占，直接退出它。
///
/// 数从 Feed 的 procs 来，每来一份（约两秒）刷新一次。真的去结束进程由外面做，接 onQuit、onForceQuit；打开访达、重新打开软件它自己做。
/// 端口别处用不着，这一页自己读：看着“占着端口的”那张表时，每来一份进程在后台读一遍，换走、看不见就不读。
/// 换页、换深浅色时这一页会整个重建，排法、筛选、展开、选中和滚动位置留着。
public final class ProcsPane: WindowPane {
    /// 请它退出。它可能会问要不要保存，几秒后还在，这一页会把它放回来
    public var onQuit: ((Proc) -> Void)?
    /// 强制退出，已经在页面上确认过了
    public var onForceQuit: ((Proc) -> Void)?
    override public var needs: Set<Feed.Need> { [.basics, .procs, .systemMemory] }

    let sheet: Sheet, search: Search, toast: Toast
    private let scroll: ThinScroll, heads: Heads, pick: Choice, card: Card, stage = Stage(), hints: Hints
    private let count = TextLine(), note = TextLine()
    /// 表里没东西时占着位置的：还没读好的灰条，或者一句为什么空着
    private(set) var filler: (text: String, view: NSView)?
    /// 画着的是哪一刻的名单、CPU 是不是按单个核算的
    private var drawn: (time: Date, perCore: Bool)?, isAway = false
    /// 正在后台读端口；读到了就换到“占着端口的”
    private(set) var isReading = false, isOpening = false
    /// 换页、换深浅色时留着的
    static var kept: (choice: Roster.Choice, picked: Roster.Key?, top: CGFloat, held: [Int32: [Port]]?)?
    /// 怎么读端口、怎么读详情里那几样、怎么重新打开一个软件。预览和测试换成编的
    static var readPorts: @Sendable () -> [Port]? = { Port.all() }
    static var readDetail: (Proc, Procs) -> ProcDetail = { ProcDetail($0, in: $1) }
    static var launch: (URL, @escaping @MainActor @Sendable (Bool) -> Void) -> Void = { url, done in
        // 他还在看这张表，不抢到前面去
        let c = NSWorkspace.OpenConfiguration(); c.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: c) { app, _ in let ok = app != nil; DispatchQueue.main.async { done(ok) } }
    }

    override public init(feed: Feed, ink: Ink, store: SettingsStore) {
        var picked: (Int) -> Void = { _ in }
        sheet = Sheet(ink); scroll = ThinScroll(sheet); heads = Heads(ink); card = Card(ink: ink); search = Search(L("搜索名称"), width: 200, ink: ink); toast = Toast(ink)
        pick = Choice(L("进程范围"), ink: ink, { Roster.Kind.allCases.map(\.title) }) { picked($0) }
        hints = Hints([("↑↓", L("选择")), (Tool.info.key, Tool.info.title), (Tool.quit.key, Tool.quit.title), (Tool.kill.key, Tool.kill.title), ("⌘F", L("搜索"))], ink)
        super.init(feed: feed, ink: ink, store: store)
        let title = add(TextLine(L("进程"), Fonts.text(Size.head, .semibold), ink.ink), Self.side, 41)
        add(count, Self.side + ceil(title.width) + 12, 38); add(search, Self.side + Grid.width - 200, 20); add(pick, 0, 20)
        addSubview(card); add(heads, Self.side, Self.top + 12); addSubview(scroll); add(note, 28, 0); addSubview(hints); addSubview(stage); add(toast, Self.width / 2, 0)
        scroll.contentView.postsBoundsChangedNotifications = true; sheet.stage = stage

        picked = { [weak self] in self?.show(Roster.Kind.allCases[$0]) }
        // 端口从小的看起，别的先看大的
        heads.onSort = { [weak self] c in guard let self else { return }; let now = sheet.roster.choice; sort(c, up: now.by == c ? !now.up : c == .port) }
        search.onChange = { [weak self] q in self?.sheet.choose { $0.query = q } }
        search.onDown = { [weak self] in self?.sheet.enter() }
        search.onLeave = { [weak self] in guard let self else { return }; window?.makeFirstResponder(sheet) }
        sheet.onEscape = { [weak self] in self?.search.clear() ?? false }
        sheet.onType = { [weak self] in self?.type($0) }
        sheet.onSay = { [weak self] in self?.late = nil; self?.toast.say($0, icon: .warn, bad: true) }
        sheet.onLeave = { [weak self] k in guard let self, late == k else { return }; late = nil; toast.stop() }
        sheet.onNews = { [weak self] in self?.tell($0) }
        sheet.onShape = { [weak self] in self?.fill() }
        sheet.detail = { [feed] in Self.readDetail($0, feed.procs) }
        sheet.onQuit = { [weak self] in self?.onQuit?($0) }
        sheet.onForceQuit = { [weak self] in self?.onForceQuit?($0) }
        search.input.nextKeyView = sheet; sheet.nextKeyView = search.input

        if let kept = Self.kept { sheet.restore(kept.choice, picked: kept.picked, held: kept.held); search.text = kept.choice.query }
        head(); layOut(); draw(); if kind == .ports { read() }; if let kept = Self.kept { sheet.reflow(top: kept.top) }
        feed.on(.procs, self) { [weak self] in self?.take() }
    }

    // MARK: 接新的

    override public func refresh(_ feed: Feed) { super.refresh(feed); take() }
    private func take() {
        let new = (time: feed.procs.time, perCore: store.value.perCoreCPU)
        guard isSeen, drawn.map({ $0 != new }) ?? true else { return }
        // 看端口时，等端口也读到了再一起画，两边是同一刻的
        if kind == .ports { read() } else { draw() }
    }
    private func draw() {
        let perCore = store.value.perCoreCPU
        drawn = (feed.procs.time, perCore); sheet.take(feed.procs, cores: perCore ? Double(max(1, feed.machine.cores)) : 1); tally()
    }
    private func tally() { count.set(total, Fonts.text(Size.note), ink.ink2, limit: pick.frame.minX - 16 - count.frame.minX) }
    /// 标题后面那句：一共多少，要留意的几个
    var total: String {
        let r = sheet.roster, p = r.portCount
        if kind != .ports { return r.total == 0 ? "" : L("活跃 %d 个，另有 %d 个占用极低", r.active, max(0, r.total - r.active)) }
        return p.all == 0 ? "" : p.open > 0 ? L("占用 %d 个端口，其中 %d 个允许其他电脑连接", p.all, p.open) : L("占用 %d 个端口，均仅限本机连接", p.all)
    }

    /// 一行都没有的时候：还没读好就放和表一样高的灰条，读好了淡进来；真的没有，说为什么
    private func fill() {
        let r = sheet.roster, isAsking = !r.choice.query.isEmpty
        let new: (title: String, note: String, icon: Glyph.Name)? = r.height > 0 || r.total == 0 ? nil
            : kind == .ports && r.held == nil ? (L("无法读取"), "", .plug)
            : kind == .ports && !isAsking ? (L("没有软件占用端口"), L("有软件等待连接时显示在此处"), .plug)
            : (L("无搜索结果"), kind == .ports ? L("可尝试其他名称或端口") : L("可尝试其他名称"), .search)
        // 换了表、拉高了窗口，灰条照新的摆
        let text = r.total == 0 ? "\(kind.rawValue) \(Int(scroll.frame.height))" : new.map { $0.title + $0.note + ($0.icon == .search ? r.choice.query : "") } ?? ""
        if text == filler?.text ?? "" { return seatFiller() }
        let wasBones = filler?.view is Bones; filler?.view.removeFromSuperview(); filler = nil
        if let new {
            let clear = isAsking ? PushButton(L("清空搜索"), small: true, ink: ink) { [weak self] in self?.search.clear(); self?.search.focus() } : nil
            filler = (text, Empty(new.title, new.note, icon: new.icon, button: clear, width: 400, ink: ink))
        } else if r.total == 0 { filler = (text, Bones(Self.bones(kind, scroll.frame.height), ink: ink)) }
        if let v = filler?.view { addSubview(v, positioned: .above, relativeTo: scroll); seatFiller() }
        if wasBones, r.total > 0, !Motion.isOff, window != nil { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.duration = Motion.move; a.timingFunction = Motion.ease; sheet.layer!.add(a, forKey: "come") }
    }
    private func seatFiller() {
        guard let v = filler?.view else { return }; let f = scroll.frame
        v.setFrameOrigin(v is Bones ? NSPoint(x: f.minX + Grid.icon(kind), y: f.minY + 7) : NSPoint(x: (f.midX - v.frame.width / 2).rounded(), y: (f.midY - 4 - v.frame.height / 2).rounded()))
    }
    /// 和真的行一样高、一样多，名字有长有短
    private static func bones(_ k: Roster.Kind, _ height: CGFloat) -> [CGRect] {
        let names: [CGFloat] = [92, 56, 48, 72, 40, 64, 104, 52, 80, 60, 44, 88, 68, 50, 76], cells: [CGFloat] = [44, 52, 36, 58, 50, 40, 46], left = Grid.icon(k)
        return (0..<max(1, Int(height / Roster.rowHeight) - 1)).flatMap { i in
            let y = CGFloat(i) * Roster.rowHeight, bar = { (x: CGFloat, w: CGFloat) in CGRect(x: x - left, y: y + 5, width: w, height: 10) }
            return [CGRect(x: 0, y: y, width: 20, height: 20), bar(Grid.name(k), names[i % 15])] + (k.columns + [.age]).enumerated().map { bar(Grid.x($1, k), cells[(i + $0 * 3) % 7]) } + [bar(Grid.words, 72)]
        }
    }

    // MARK: 端口

    private var kind: Roster.Kind { sheet.roster.choice.kind }
    /// 一遍要几毫秒，放在后台。上一遍还没回来就不再叫
    private func read() {
        guard !isReading else { return }
        isReading = true; let ports = Self.readPorts
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let all = ports(); DispatchQueue.main.async { MainActor.assumeIsolated { self?.got(all) } }
        }
    }
    func got(_ ports: [Port]?) {
        isReading = false; guard !isAway else { return }
        if isOpening { isOpening = false; sheet.know(ports); turn(.ports) } else if kind == .ports { sheet.know(ports) } else { return }
        if isSeen { draw() }
    }

    // MARK: 退了以后

    /// 底下那句正说着谁还没退
    private var late: Roster.Key?
    /// 退了说一声，手滑退错的能马上重新打开；没退掉的说为什么，能接着强制退出。press 是 nil 的，那句话后面就没有按钮
    private func tell(_ n: Roster.News) {
        late = n.back.last?.key
        if let b = n.back.last {
            toast.say(b.asks ? L("%@ 尚未退出，可能正在提示保存", Sheet.brief(b.proc)) : L("%@ 尚未退出", Sheet.brief(b.proc)), icon: .warn, bad: true, button: Tool.kill.title, seconds: 8, press: b.how == .asked ? { [weak self] in self?.sheet.act(.kill, b.key, .key) } : nil)
        } else if let g = n.gone.last {
            let url = g.proc.isApp ? g.proc.path.map { URL(filePath: $0) } : nil
            toast.say(L("已退出 %@", Sheet.brief(g.proc)) + (g.ports.isEmpty ? "" : L("，已释放 %@", Ports.names(g.ports))), icon: .done, button: L("重新打开"), press: url.map { url in { [weak self] in self?.reopen(url, g.key.app, g.proc) } })
        }
    }
    private func reopen(_ url: URL, _ app: Int, _ p: Proc) {
        sheet.expect(app)
        Self.launch(url) { [weak self] ok in if !ok { self?.toast.say(L("无法打开 %@", Sheet.brief(p)), icon: .warn, bad: true) } }
    }

    // MARK: 换个看法

    /// 换到别的页、窗口收进程序坞、被别的窗口整个盖住时不画，露出来再补。从没显示过的窗口照画，存图用
    private var isSeen: Bool { !isAway && window.map { !$0.isMiniaturized && (!$0.isVisible || $0.occlusionState.contains(.visible)) } ?? true }

    func sort(_ c: Column, up: Bool) { sheet.choose { $0.by = c; $0.up = up }; head() }
    /// 端口先读到了再换过去，不然会闪一下空的
    func show(_ k: Roster.Kind) { isOpening = k == .ports; if isOpening { read() } else { turn(k) } }
    private func turn(_ k: Roster.Kind) { sheet.choose { $0.kind = k }; head(); tally() }
    private func head() {
        let c = sheet.roster.choice; heads.show(c); search.show(c.kind)
        pick.set(c.kind.rawValue); pick.setFrameOrigin(NSPoint(x: search.frame.minX - 12 - pick.frame.width, y: 20))
        note.set(c.kind == .ports ? L("部分系统进程的端口需要管理员权限才能显示") : L("“—”表示无法读取，系统进程的读写、网速和耗电需要管理员权限"), Fonts.text(Size.note), ink.ink2, limit: 896 - hints.frame.width - 16 - 28)
    }
    /// 自己的文件夹写成 ~；写不下的掐中间，两头最有用
    static func short(_ path: String, _ font: NSFont, _ room: CGFloat) -> String {
        let all = Array((path as NSString).abbreviatingWithTildeInPath); var text = String(all), keep = all.count
        while keep > 1, width(text, font) > room { keep = keep * 15 / 16; text = String(all.prefix(keep * 2 / 5)) + "…" + String(all.suffix(keep - keep * 2 / 5)) }
        return text
    }
    static func width(_ s: String, _ font: NSFont) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }

    // MARK: 大小、键盘、收尾

    /// 内容从哪儿开始，照网页定稿
    private static let side: CGFloat = 24, top: CGFloat = 64
    override public func setFrameSize(_ s: NSSize) { let old = frame.size; super.setFrameSize(s); if old != s, scroll.superview != nil { layOut() } }
    private func layOut() {
        let h = bounds.height; card.frame = CGRect(x: Self.side, y: Self.top, width: Grid.width, height: h - 120); stage.frame = bounds
        scroll.frame = CGRect(x: Self.side, y: Self.top + Grid.head, width: Grid.width, height: h - 120 - Grid.head); scroll.scrollerInsets = NSEdgeInsets(top: 0, left: 0, bottom: 8, right: 0)
        note.put(28, h - 30); hints.setFrameOrigin(NSPoint(x: 896 - hints.frame.width, y: h - 44)); toast.setFrameOrigin(NSPoint(x: toast.frame.minX, y: h - 108)); sheet.reflow()
    }
    override public func performKeyEquivalent(with event: NSEvent) -> Bool {
        let key = event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command ? event.charactersIgnoringModifiers?.lowercased() : nil
        // 弹窗开着，先答了再说；⌘W 照旧关窗
        if sheet.asking != nil, key == "f" || key == "i" { return true }
        if key == "f" { sheet.dismiss(); search.focus(); search.selectAll(); return true }
        if key == "i", let p = sheet.picked { sheet.act(.info, p, .key); return true }
        return super.performKeyEquivalent(with: event)
    }
    /// 在表里直接打字就是搜。这一下原样交给搜索框，输入法才接得上
    private func type(_ e: NSEvent) {
        sheet.dismiss(); search.focus(); guard let editor = window?.firstResponder as? NSTextView else { return }
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0)); editor.keyDown(with: e)
    }
    override public func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); let center = NotificationCenter.default; center.removeObserver(self)
        guard let window else { return }
        isAway = false; take()
        for n in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didDeminiaturizeNotification] { center.addObserver(self, selector: #selector(seen), name: n, object: window) }
        // 没有别的东西等着按键时才接过来，上下键马上能用
        if window.firstResponder === window { window.makeFirstResponder(sheet) }
    }
    @objc private func seen() { take() }

    override public func leave() {
        Self.kept = (sheet.roster.choice, sheet.picked, sheet.top, sheet.roster.held)
        isAway = true; sheet.dismiss(); toast.stop(); AppIcon.forget()
    }
}

/// 放卡片的一层，盖在整页上。没有卡片的地方点得穿
private final class Stage: Box {
    override func hitTest(_ point: NSPoint) -> NSView? { let v = super.hitTest(point); return v === self ? nil : v }
}
