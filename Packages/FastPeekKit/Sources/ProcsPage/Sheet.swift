import AppKit
import Core
import Kit

/// 表身，自己画的。只有露在外面的十几行有图层，几百行也一样；行按“是谁”对上原来的图层，挪了位置的只挪不重画。
///
/// 没用 NSTableView：同样的行放进去量过，内存差不多，刷新一次多花四成到两倍的指令（700 行、每两秒一份，M2 Max，2026-12-22）。
/// 这张表要的它又都不给：停着时谁都不挪、行有两种高、卡片贴着行走，用它也得一样样绕开。
final class Sheet: Box {
    /// 哪一格、小三角、哪个图标
    enum Part: Equatable { case cell(Column), twist, tool(Tool) }
    /// 鼠标在哪一行的哪儿
    struct Spot: Equatable { var key: Roster.Key; var part: Part }
    /// 从哪儿叫的：行尾的图标、按键、右键菜单、详情卡
    enum From { case icon, key, menu, card }
    /// 正问着的：哪一行、问的时候是谁（点头退的就是那几个）
    struct Question { let key: Roster.Key, proc: Proc, how: Roster.Leave, card: Ask }

    private(set) var roster = Roster()
    /// 选中的那一行，跟着软件走，不跟着位置走
    private(set) var picked: Roster.Key?
    private(set) var over: Spot?
    /// 同一时刻只有一样：弹窗问一句，或者选中那一行的详情
    private(set) var asking: Question?, info: InfoCard?
    /// 详情卡放在这上面，不放在表里：表会滚，卡片要露在它外面
    weak var stage: NSView?

    var onQuit: ((Proc) -> Void)?, onForceQuit: ((Proc) -> Void)?
    /// 叫它退了的那几个有了结果
    var onNews: ((Roster.News) -> Void)?
    /// 又叫它退了一回：先前说它还没退的那句不作数了
    var onLeave: ((Roster.Key) -> Void)?
    /// 没做成，要说一句
    var onSay: ((String) -> Void)?
    /// 重新摆过了：可能空了、从空变成有了
    var onShape: (() -> Void)?
    /// 按了 Esc，表里没有东西可以取消。返回 true 是外面用掉了
    var onEscape: (() -> Bool)?
    /// 在表里直接打字
    var onType: ((NSEvent) -> Void)?
    /// 详情卡里要另外读的几样
    var detail: (Proc) -> ProcDetail = { _ in ProcDetail() }
    /// 打开访达，点亮这个文件。测试换成记下来的
    var find: (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }

    private let ink: Ink
    private var scale: CGFloat, art: Art, shown: [Roster.Key: Row] = [:], spare: [Row] = []
    private var area: NSTrackingArea?, watch: Any?, pressed: Spot?, isAgain = false, isMenuOpen = false
    var hand = Hand()
    /// 最近一次用键盘是什么时候；刚才用的是不是键盘；选中的那一行刚才在第几行
    private var typed = Date.distantPast, byKeys = false, isRepeated = false, lastIndex = 0
    /// 键盘停在详情卡上的第几个按钮，描在它外面的一圈；谁也没选着时，沿着整张表描的一圈
    private var stop: Int?, ring: Shape, rim: Shape
    private var voices: [Roster.Key: RowVoice] = [:]
    /// 重新打开了，等它回来：哪个软件、等到什么时候
    private var expected: (app: Int, until: Date)?

    init(_ ink: Ink) {
        self.ink = ink; scale = Self.scale(of: nil); art = Art(ink, scale); ring = Shape(stroke: ink.accent, 2); rim = Shape(stroke: ink.accent, 2)
        super.init(CGRect(x: 0, y: 0, width: Grid.width, height: 100))
        setAccessibilityElement(true); setAccessibilityRole(.list); setAccessibilityLabel(L("进程"))
    }
    private static func scale(of w: NSWindow?) -> CGFloat { Box.forcedScale ?? w?.backingScaleFactor ?? 2 }

    // MARK: 接新的

    /// 有人正用着这张表：鼠标停在某一行上（停久了没动的不算，见 Hand）、开着弹窗、详情卡或者右键菜单、刚用键盘选过。这时谁在哪一行不变，只换数
    var isHeld: Bool { over != nil || asking != nil || info != nil || isMenuOpen || Date().timeIntervalSince(typed) < 4 }

    /// 换上新读的端口，nil 是没读到。只在看着“占着端口的”时有，接着就要叫 take 或 choose
    func know(_ ports: [Port]?) { roster.held = ports.map { Dictionary(grouping: $0, by: \.pid) } }
    func take(_ p: Procs, cores: Double, at now: Date = Date()) {
        roster.cores = cores; if asking == nil, info == nil, !isMenuOpen { hand.rest(onButton: over.map { if case .tool = $0.part { true } else { false } } ?? false, now); point() }
        // 停着一行、问着一行时，没退掉的几个放回来也不能把它顶走：鼠标没动，点下去就换了人。
        // 按名字、按开了多久排时先后是定的，上面多一行少一行，正看着的几行也不该跟着晃
        let first = line(over?.key ?? asking?.key).map { (key: $0.key, gap: top - $0.y) }
            ?? ([.name, .age].contains(roster.choice.by) && top > 0 ? roster.index(at: top).map { (key: roster.lines[$0].key, gap: top - roster.lines[$0].y) } : nil)
        // 刚叫它重新打开的回来了，这一次照常排，不然鼠标停着时它进不来
        let back = expected.flatMap { e in p.all.contains { Roster.who($0) == e.app } ? e.app : nil }, news = roster.take(p, hold: isHeld && back == nil, at: now)
        reflow(top: first.flatMap { f in line(f.key).map { $0.y + f.gap } })
        if let back, let l = roster.lines.first(where: { $0.key.app == back && !$0.isChild && $0.isAlive }) { expected = nil; pick(l.key, reveals: true) }
        if let e = expected, now > e.until { expected = nil }
        // 没退掉放回来的，接着选着它，一眼看得见说的是哪一行
        if picked == nil, let b = news.back.last { pick(b.key) }
        if !news.gone.isEmpty || !news.back.isEmpty { onNews?(news) }
    }
    /// 等这个软件回来，一出现就选中它
    func expect(_ app: Int, _ now: Date = Date()) { expected = (app, now + 30) }
    /// 换个排法、换个筛选、换个词去搜：从头排，回到最上面
    func choose(_ change: (inout Roster.Choice) -> Void) {
        let old = roster.choice; change(&roster.choice)
        guard roster.choice != old else { return }
        dismiss(); roster.arrange(); reflow(top: 0)
    }
    /// 接着上次的样子看
    func restore(_ c: Roster.Choice, picked k: Roster.Key?, held: [Int32: [Port]]?) { roster.choice = c; picked = k; roster.held = held }

    // MARK: 摆行

    /// 最后一行底下留多少
    private static let rest: CGFloat = 8
    /// 滚到哪儿了
    var top: CGFloat { enclosingScrollView?.contentView.bounds.minY ?? 0 }
    private var port: CGRect { enclosingScrollView?.contentView.bounds ?? bounds }
    func line(_ key: Roster.Key?) -> Roster.Line? { key.flatMap { k in roster.lines.first { $0.key == k } } }

    /// 名单或者窗口高矮变了：整张多高、露着哪几行、卡片在哪，都照新的来
    func reflow(top y: CGFloat? = nil, slides: Bool = false) {
        guard let scroll = enclosingScrollView else { return }
        // 表太短滚不动时，底下先垫一截，停着的那一行才留得住；松开了再收
        let want = y ?? top; setFrameSize(NSSize(width: Grid.width, height: max(roster.height + Self.rest, port.height, isHeld ? want + port.height : 0)))
        let to = min(max(0, want), frame.height - port.height)
        if to != top { scroll.contentView.scroll(to: NSPoint(x: 0, y: to)) }
        scroll.reflectScrolledClipView(scroll.contentView)
        if line(picked)?.isAlive != true, roster.total > 0 { picked = nil }
        // 问着的那个自己退了，就收掉；退了又打开的也算
        if let q = asking, line(q.key).flatMap({ $0.isAlive ? roster.whole($0).proc.left(of: q.proc) : nil }) == nil { dismiss() }
        if info != nil { if let l = line(picked) { fill(l) } else { dismiss() } }
        if !voices.isEmpty { let here = Set(roster.lines.map(\.key)); voices = voices.filter { here.contains($0.key) } }
        tile(isNew: true, slides: slides); point(); seat(); hint(isNew: false); if byKeys, picked == nil { paintFocus() }; onShape?()
    }
    /// 露在外面的几行各要一个 Row。isNew 是数换了，原来就在的几行也要重写；只是滚动时，它们不用动
    private func tile(isNew: Bool, slides: Bool = false) {
        var left = shown, fresh: [Roster.Line] = []; shown = [:]
        for l in roster.lines[roster.indices(from: port.minY, to: port.maxY)] where l.height > 0 {
            guard let r = left.removeValue(forKey: l.key) else { fresh.append(l); continue }
            shown[l.key] = r; if isNew { r.show(l, roster); paint(r) }
            if r.layer.position.y != l.y { Motion.set(r.layer, "position", to: CGPoint(x: Grid.left, y: l.y), slides ? 0.25 : 0) }
        }
        for r in left.values { retire(r, slides) }
        for l in fresh {
            let r = spare.popLast() ?? { let r = Row(ink, art, scale: scale); layer!.insertSublayer(r.layer, at: 0); return r }()
            shown[l.key] = r; r.layer.removeAllAnimations(); r.show(l, roster); paint(r); r.layer.position = CGPoint(x: Grid.left, y: l.y); r.layer.isHidden = false
            if slides { let to = r.layer.opacity; r.layer.opacity = 0; Motion.set(r.layer, "opacity", to: to, 0.25) }
        }
    }
    private func retire(_ r: Row, _ fades: Bool) {
        guard fades, !Motion.isOff else { r.layer.isHidden = true; spare.append(r); return }
        Motion.set(r.layer, "opacity", to: Float(0), 0.2)
        // 淡出的这一会儿里要是换了屏，它已经被拆掉，不能再拿去用
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in r.layer.isHidden = true; if r.layer.superlayer != nil { self?.spare.append(r) } }
    }
    private func paint(_ r: Row) {
        let isOver = r.key == over?.key
        r.paint(isPicked: r.key == picked, part: isOver ? over?.part : nil, isDown: isOver && pressed == over, ring: byKeys && isHome && window?.firstResponder === self)
    }
    /// 键盘停在表里，没走到弹窗、详情卡的按钮上
    private var isHome: Bool { stop == nil && asking == nil }
    private func paint(_ k: Roster.Key?) { if let k, let r = shown[k] { paint(r) } }
    /// 键盘停在哪，同一时刻只描一处：弹窗、详情卡上的按钮，选中的那一行；谁也没选着就描整张表
    private func paintFocus() {
        paint(picked)
        // 一行都没有时不描：没有东西可挑，大半个窗口描一圈反而碍眼
        guard byKeys, isHome, picked == nil, roster.height > 0, window?.firstResponder === self, let stage, let scroll = enclosingScrollView else { rim.removeFromSuperlayer(); return }
        // 底下两个角跟着卡片的圆
        let f = scroll.frame.insetBy(dx: 1, dy: 1), p = CGMutablePath(); p.move(to: CGPoint(x: f.minX, y: f.minY)); p.addLine(to: CGPoint(x: f.maxX, y: f.minY))
        p.addArc(tangent1End: CGPoint(x: f.maxX, y: f.maxY), tangent2End: CGPoint(x: f.midX, y: f.maxY), radius: 13); p.addArc(tangent1End: CGPoint(x: f.minX, y: f.maxY), tangent2End: CGPoint(x: f.minX, y: f.midY), radius: 13); p.closeSubpath()
        rim.path = p; rim.contentsScale = scale; stage.layer!.insertSublayer(rim, at: 0)
    }

    /// 换到另一块屏：小图标照新的倍数重画，行全部重来
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let k = Self.scale(of: window); guard k != scale else { return }
        scale = k; art = Art(ink, k); (Array(shown.values) + spare).forEach { $0.layer.removeFromSuperlayer() }; shown = [:]; spare = []
        reflow()
    }
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview(); NotificationCenter.default.removeObserver(self)
        if let clip = superview as? NSClipView { NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: clip) }
        // 只有人滚的才发这个，名单自己挪的不发
        if let enclosingScrollView { NotificationCenter.default.addObserver(self, selector: #selector(stirred), name: NSScrollView.didLiveScrollNotification, object: enclosingScrollView) }
    }
    @objc private func scrolled() { tile(isNew: false); point(); seat() }
    @objc private func stirred() { hand.stir(at: window?.mouseLocationOutsideOfEventStream); point() }

    // MARK: 鼠标

    func spot(at p: NSPoint) -> Spot? {
        guard p.x >= Grid.left, p.x < Grid.right, let i = roster.index(at: p.y) else { return nil }
        let l = roster.lines[i], k = roster.choice.kind, inside = NSPoint(x: p.x, y: p.y - l.y)
        if l.kids > 0, p.x < Grid.icon(k) { return Spot(key: l.key, part: .twist) }
        if l.isAlive, let t = Tool.allCases.first(where: { Row.spot($0, l.height).contains(inside) }) { return Spot(key: l.key, part: .tool(t)) }
        return Spot(key: l.key, part: .cell(([.name] + k.columns + [.age]).last { p.x >= Grid.x($0, k) - 4 } ?? .name))
    }
    /// 停着的那一格在表里的哪儿
    private func place(of s: Spot, _ l: Roster.Line) -> CGRect {
        let k = roster.choice.kind
        let r = switch s.part {
        case .twist: Row.fold
        case .tool(let t): Row.spot(t, l.height)
        case .cell(.name): CGRect(x: Grid.name(k), y: 0, width: Grid.room(k), height: l.height)
        case .cell(let c): CGRect(x: Grid.x(c, k) - 4, y: 0, width: Grid.width(c, k), height: l.height)
        }
        return r.offsetBy(dx: 0, dy: l.y)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas(); if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a
    }
    override func mouseEntered(with event: NSEvent) { hand.see(event); point() }
    override func mouseMoved(with event: NSEvent) { hand.see(event); point() }
    override func mouseExited(with event: NSEvent) { hand.leave(); point() }
    /// 鼠标底下是谁。滚动、名单变了也要重看：鼠标没动，底下的行动了。弹窗、详情卡、冒出来的那句话盖住的不算
    private func point() { hover(hand.point.flatMap { isMine($0) ? spot(at: convert($0, from: nil)) : nil }) }
    /// 窗口里的这一点，点下去归不归这张表
    private func isMine(_ p: NSPoint) -> Bool {
        guard let root = window?.contentView, let hit = root.hitTest(root.superview?.convert(p, from: nil) ?? p) else { return false }
        return hit.isDescendant(of: self)
    }
    func hover(_ s: Spot?) {
        guard s != over else { return }
        let old = over; over = s; paint(old?.key); if old?.key != s?.key { paint(s?.key) }
        hint()
    }

    override func mouseDown(with event: NSEvent) {
        let s = spot(at: convert(event.locationInWindow, from: nil)); isAgain = event.clickCount > 1
        window?.makeFirstResponder(self); use(keys: false)
        hand.stir(at: event.locationInWindow); point(); pressed = s; paint(s?.key)
        switch s?.part {
        case .cell: pick(s?.key); if event.clickCount == 2 { peek(opens: true) }
        case .twist, .tool: break
        case nil: pick(nil)
        }
    }
    override func mouseUp(with event: NSEvent) {
        guard let s = pressed else { return }
        pressed = nil; paint(s.key); hand.stir(at: event.locationInWindow); point()
        guard spot(at: convert(event.locationInWindow, from: nil)) == s else { return }
        switch s.part {
        case .cell: break
        case .twist: pick(s.key); toggle(s.key.app)
        // 退掉以后下面一行会顶上来，正好在鼠标底下：连着点两下时，第二下不能算在它头上。
        // 看按下的那一刻是第几下：按住久了再松开，系统把松开记成第 0 下
        case .tool(let t): if !isAgain { act(t, s.key, .icon) }
        }
    }

    // MARK: 提示

    struct Hint: Equatable { var text: String, key = "" }

    /// 停一会儿冒出来的那句：图标叫什么、按哪个键，做不了的说为什么；没写全的写全；“—”是什么意思
    func tip(_ s: Spot) -> Hint? {
        guard let l = line(s.key) else { return nil }
        switch s.part {
        case .twist: return l.isOpen ? Hint(text: L("收起", of: "子进程"), key: "←") : Hint(text: L("展开"), key: "→")
        case .tool(let t): return l.can(t) ? Hint(text: title(t, l), key: t.key) : l.refusal.map { Hint(text: $0) }
        case .cell(.name): return Row.isCut(l, roster.choice.kind, ink) ? Hint(text: l.whose.map { L("%@，属于 %@", l.proc.name, $0) } ?? l.proc.name) : nil
        case .cell(.port): return Ports.shown(l.ports) < l.ports.count ? Hint(text: Ports.names(l.ports.map(\.number).sorted(), most: 24)) : nil
        // 有的只有本机能连，有的别的电脑也能连：说清是哪几个
        case .cell(.reach): let open = l.ports.filter(\.isOpen).map(\.number); return l.isAlive && !open.isEmpty && open.count < l.ports.count ? Hint(text: L("允许其他电脑连接 %@", Ports.names(open, most: 24))) : nil
        case .cell(let c): return l.isAlive && (c == .age ? l.proc.started == nil : roster.value(l.proc, c) == nil) ? Hint(text: L("%@：%@ 无法读取", l.proc.name, c.title)) : nil
        }
    }
    /// isNew：刚停到这儿，要冒出来。不是的话只是数换了，已经收起来的不再冒
    private func hint(isNew: Bool = true) {
        guard let s = over, let l = line(s.key), let t = tip(s) else { return tip("", at: .zero, isNew: false, ink: ink) }
        tip(t.text, key: t.key, at: place(of: s, l), isNew: isNew, ink: ink)
    }

    // MARK: 做事

    /// 这一行的这件事叫什么。占着端口的，“退出”后面说清会放开哪个
    func title(_ t: Tool, _ l: Roster.Line) -> String {
        guard t == .quit, !l.ports.isEmpty, l.can(t) else { return t.title }
        let free = roster.frees(l).ports; return free.isEmpty ? t.title : free.count > 1 ? L("退出并释放 %d 个端口", free.count) : L("退出并释放 %@", Ports.names(free))
    }
    /// 做一件事。只有图标的、按键的“退出”先问一句，免得点错、手滑；菜单和详情卡里带着字，不问，除非一退就是好几个。强制退出一定问
    func act(_ t: Tool, _ key: Roster.Key, _ from: From) {
        // 正问着的时候别的键都不管，先答了再说
        guard let l = line(key), l.isAlive, from != .key || asking == nil else { return }
        // 按键的先滚到看得见，不然问的是哪一行都不知道
        let isSame = key == picked; pick(key, reveals: from == .key)
        guard l.can(t) else { if from == .key, let why = l.refusal { onSay?(why) }; return }
        switch t {
        // 开着时点别的行的，卡片已经跟过去了，不收
        case .info: if isSame || info == nil { peek() }
        case .quit: if from == .icon || from == .key || l.isBunch { ask(key, .asked, from) } else { quit(key, .asked) }
        case .kill: ask(key, .forced, from)
        }
    }
    func toggle(_ app: Int) { if asking != nil { dismiss() }; roster.toggle(app); reflow(slides: true) }
    /// 先把这一行收起来，再叫外面去退。退不掉时名单自己会放回来。
    /// 按键退的，选中的换到挨着的那一行，能接着按；点出来退的谁也不选，免得多点一下把下一个也退了
    func quit(_ key: Roster.Key, _ how: Roster.Leave, asked: Proc? = nil, byKey: Bool = false) {
        guard let l = line(key), l.can(how.tool), let i = roster.lines.firstIndex(where: { $0.key == key }) else { return }
        var it = roster.whole(l); if let asked { guard let p = it.proc.left(of: asked) else { dismiss(); return }; it.proc = p }
        dismiss(); roster.quit(it, how, at: Date())
        pick(byKey ? (nearest(i, 1) ?? nearest(i, -1)).map { roster.lines[$0].key } : nil)
        reflow(slides: true); onLeave?(key); (how == .forced ? onForceQuit : onQuit)?(it.proc)
    }
    func reveal(_ p: Proc) {
        guard let path = p.place, FileManager.default.fileExists(atPath: path) else { onSay?(L("找不到 %@ 的文件", Self.brief(p))); return }
        find(URL(fileURLWithPath: path))
    }
    /// 夹在一句话里的名字。太长的截短，不然后面要说的会被挤没
    static func brief(_ p: Proc) -> String { p.name.count > 24 ? p.name.prefix(23) + "…" : p.name }

    /// 右键菜单和操作列是同样三样，做不了的灰着
    override func menu(for event: NSEvent) -> NSMenu? {
        guard isMine(event.locationInWindow), let key = spot(at: convert(event.locationInWindow, from: nil))?.key, let l = line(key), l.isAlive else { return nil }
        window?.makeFirstResponder(self); use(keys: false); dismiss(); pick(key); return menu(l)
    }
    func menu(_ l: Roster.Line) -> NSMenu {
        let m = NSMenu(); m.autoenablesItems = false
        for t in Tool.allCases {
            let i = m.addItem(withTitle: title(t, l), action: #selector(chosen), keyEquivalent: t == .info ? " " : "\u{8}")
            i.keyEquivalentModifierMask = t == .kill ? .option : []; i.image = Art.sign(t, ink); i.target = self; i.tag = t.rawValue; i.representedObject = l.key
            i.isEnabled = l.can(t); if !i.isEnabled { i.toolTip = l.refusal }; if t == .info { m.addItem(.separator()) }
        }
        return m
    }
    @objc private func chosen(_ i: NSMenuItem) { if let key = i.representedObject as? Roster.Key, let t = Tool(rawValue: i.tag) { act(t, key, .menu) } }
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) { isMenuOpen = true }
    override func didCloseMenu(_ menu: NSMenu, with event: NSEvent?) { isMenuOpen = false; stirred() }

    // MARK: 浮着的卡片

    func ask(_ key: Roster.Key, _ how: Roster.Leave, _ from: From) {
        dismiss(); guard let l = line(key), l.can(how.tool) else { return }
        let it = roster.whole(l), card = Ask(it, how, l.ports.isEmpty ? nil : roster.frees(l), ink, no: { [weak self] in self?.dismiss() }, yes: { [weak self] in self?.quit(key, how, asked: it.proc, byKey: from == .key) })
        asking = Question(key: key, proc: it.proc, how: how, card: card); paintFocus()
        // 键盘在表里就一直留在表里，左右、Tab、回车都由表转给它。从底下那句话里点来的，键盘可能还在搜索框里，它自己接
        card.open(by: self, keys: window?.firstResponder === self ? .host : .own); point()
    }
    /// 选中那一行的详情。已经开着的收起来；opens 是只开不收
    func peek(opens: Bool = false) {
        if info != nil { if !opens { dismiss() }; return }
        guard let l = line(picked), l.isAlive else { return }
        dismiss(); let c = InfoCard(ink); info = c; fill(l); show(c); c.appear()
        c.onClose = { [weak self] in self?.dismiss() }; c.onFind = { [weak self] in if let self, let l = line(picked) { reveal(l.proc) } }
        c.onTool = { [weak self] t in if let self, let picked { act(t, picked, .card) } }
    }
    private func fill(_ l: Roster.Line) { info?.show(l, roster, detail(l.proc)); drawRing() }
    private func show(_ card: InfoCard) {
        Tips.hide(); stage?.addSubview(card); seat(); point()
        // 点在卡片和表以外的地方就收
        watch = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak card] e in
            if let self, let card, e.window === window, !isMine(e.locationInWindow), !card.bounds.contains(card.convert(e.locationInWindow, from: nil)) { dismiss() }; return e
        }
        NSAccessibility.post(element: self, notification: .layoutChanged, userInfo: [.uiElements: [card]])
    }
    /// 详情卡跟着那一行走。行滚出去了，它留在表的边上，行回来它也回来
    private func seat() {
        guard let stage, let scroll = enclosingScrollView, let info, let l = line(picked) else { return }
        let y = stage.convert(NSPoint(x: 0, y: l.y), from: self).y - 12, low = scroll.frame.minY - Grid.head + 8, high = scroll.frame.maxY - 8 - info.frame.height
        info.setFrameOrigin(NSPoint(x: scroll.frame.minX + Grid.tools - 10 - InfoCard.width, y: max(low, min(y, high))))
    }
    @discardableResult func dismiss() -> Bool {
        guard asking != nil || info != nil else { return false }
        let card = asking?.card; asking = nil; card?.close(); info?.removeFromSuperview(); info = nil; stop = nil; paintFocus()
        if let watch { NSEvent.removeMonitor(watch) }; watch = nil; point(); return true
    }

    /// 键盘能走到的按钮。键盘一直在表里，由表替详情卡管着，走到哪个描哪个
    private var stops: [Press] { info?.stops ?? [] }
    private func drawRing() {
        paintFocus()
        guard let stop, stops.indices.contains(stop), byKeys, let on = stops[stop].superview?.layer else { ring.removeFromSuperlayer(); return }
        ring.path = CGPath(roundedRect: stops[stop].frame.insetBy(dx: -3, dy: -3), cornerWidth: 11, cornerHeight: 11, transform: nil); ring.contentsScale = scale; on.addSublayer(ring)
    }
    /// 详情卡里走完一圈回到表里；问着的时候在两个按钮之间来回
    private func step(_ by: Int) -> Bool {
        if let asking { asking.card.step(); return true }; guard info != nil else { return false }
        let n = stops.count, to = (stop ?? (by > 0 ? -1 : n)) + by; stop = (0..<n).contains(to) ? to : nil; drawRing(); return true
    }
    /// 按下停着的那个。叫出弹窗的那一下还没松开，不能接着就答了
    private func press() -> Bool {
        if let asking { if !isRepeated { asking.card.press() }; return true }
        guard let stop, stops.indices.contains(stop) else { return false }; stops[stop].onPress?(); return true
    }

    // MARK: 键盘

    override var acceptsFirstResponder: Bool { true }
    /// 按 Tab 走过来的，也算在用键盘
    override func becomeFirstResponder() -> Bool { byKeys = NSApp.currentEvent?.type == .keyDown; DispatchQueue.main.async { [weak self] in self?.paintFocus() }; return super.becomeFirstResponder() }
    override func resignFirstResponder() -> Bool { DispatchQueue.main.async { [weak self] in self?.paintFocus() }; return super.resignFirstResponder() }
    /// 刚才用的是键盘还是鼠标：用键盘时才描那一圈
    private func use(keys: Bool) { guard byKeys != keys else { return }; byKeys = keys; drawRing() }

    /// 选中一行，详情开着就跟过去。reveals：滚到看得见
    func pick(_ key: Roster.Key?, reveals: Bool = false) {
        if key != picked {
            let old = picked, i = roster.lines.firstIndex { $0.key == key }; picked = key; paint(old); paintFocus(); lastIndex = i ?? lastIndex
            if info != nil { stop = nil; if let i { fill(roster.lines[i]) } else { dismiss() } }
            if let i { NSAccessibility.post(element: voice(roster.lines[i].key), notification: .focusedUIElementChanged) }
        }
        if reveals, let l = line(key) { scrollToVisible(CGRect(x: 0, y: l.y, width: 1, height: l.height + (l.y + l.height >= roster.height ? Self.rest : 0))) }
        seat()
    }
    /// 从第 i 行往下、或者从它上面一行往上，最近一个能选的
    private func nearest(_ i: Int, _ step: Int) -> Int? {
        var i = step > 0 ? i : i - 1
        while roster.lines.indices.contains(i) { if roster.lines[i].isAlive { return i }; i += step }
        return nil
    }
    /// 往上往下走几行，走到头为止
    private func move(_ by: Int) {
        let last = roster.lines.count - 1; guard asking == nil, last >= 0 else { return }; var to: Int
        if let i = roster.lines.firstIndex(where: { $0.key == picked }) { to = min(last, max(0, i + by)) } else {
            // 还没选过，从露着的第一行开始；刚才选着的那个退了，从它原来的位置接着走
            to = lastIndex > 0 && lastIndex <= last ? lastIndex : roster.index(at: top + Roster.rowHeight / 2) ?? 0
        }
        if !roster.lines[to].isAlive { guard let n = by > 0 ? nearest(to, 1) ?? nearest(to, -1) : nearest(to, -1) ?? nearest(to, 1) else { return }; to = n }
        pick(roster.lines[to].key, reveals: true)
    }
    /// 从搜索框过来：没选着谁，就选第一个
    func enter() { window?.makeFirstResponder(self); typed = Date(); use(keys: true); if line(picked) == nil, let i = nearest(0, 1) { pick(roster.lines[i].key, reveals: true) } else { pick(picked, reveals: true) } }
    /// 按键做的，按住不放的不算
    private func act(_ t: Tool) { if !isRepeated, let picked { act(t, picked, .key) } }

    override func keyDown(with event: NSEvent) {
        typed = Date(); use(keys: true); isRepeated = event.isARepeat
        if !event.isWord { interpretKeyEvents([event]) } else if asking == nil { onType?(event) }
    }
    override func moveDown(_ sender: Any?) { move(1) }
    override func moveUp(_ sender: Any?) { move(-1) }
    override func scrollPageDown(_ sender: Any?) { move(8) }
    override func scrollPageUp(_ sender: Any?) { move(-8) }
    override func scrollToBeginningOfDocument(_ sender: Any?) { move(-roster.lines.count) }
    override func scrollToEndOfDocument(_ sender: Any?) { move(roster.lines.count) }
    override func moveToBeginningOfDocument(_ sender: Any?) { move(-roster.lines.count) }
    override func moveToEndOfDocument(_ sender: Any?) { move(roster.lines.count) }
    override func moveRight(_ sender: Any?) { if asking != nil { _ = step(1) } else if let l = line(picked), l.kids > 0, !l.isOpen { toggle(l.key.app) } }
    override func moveLeft(_ sender: Any?) {
        if asking != nil { _ = step(-1); return }
        guard let l = line(picked), l.isChild || l.isOpen else { return }
        if l.isChild { pick(Roster.Key(app: l.key.app), reveals: true) }; toggle(l.key.app)
    }
    override func insertNewline(_ sender: Any?) { _ = press() }
    override func insertText(_ s: Any) { if s as? String == " ", !press() { act(.info) } }
    override func deleteBackward(_ sender: Any?) { act(.quit) }
    override func deleteForward(_ sender: Any?) { act(.quit) }
    override func deleteWordBackward(_ sender: Any?) { act(.kill) }
    override func deleteWordForward(_ sender: Any?) { act(.kill) }
    override func cancelOperation(_ sender: Any?) {
        if dismiss() { return }; if picked != nil { pick(nil); return }; if onEscape?() == true { return }
        nextResponder?.tryToPerform(#selector(cancelOperation(_:)), with: sender)
    }
    override func insertTab(_ sender: Any?) { if !step(1) { window?.selectNextKeyView(self) } }
    override func insertBacktab(_ sender: Any?) { if !step(-1) { window?.selectPreviousKeyView(self) } }

    // MARK: 读屏软件

    private func voice(_ k: Roster.Key) -> RowVoice { voices[k] ?? { let v = RowVoice(k, self); voices[k] = v; return v }() }
    override func accessibilityChildren() -> [Any]? { roster.lines.filter { $0.height > 0 }.map { voice($0.key) } }
    override func accessibilitySelectedChildren() -> [Any]? { line(picked).map { [voice($0.key)] } }
    override nonisolated var accessibilityFocusedUIElement: Any? {
        nonisolated(unsafe) var it: Any = self
        MainActor.assumeIsolated { if let l = line(picked) { it = voice(l.key) } }
        return it
    }
}

private extension NSEvent {
    /// 是在打字，不是在按功能键
    var isWord: Bool {
        guard modifierFlags.isDisjoint(with: [.command, .control, .option]), let c = characters?.unicodeScalars.first?.value else { return false }
        return c > 0x20 && c != 0x7F && !(0xF700...0xF8FF).contains(c)
    }
}

private extension NSView {
    /// 提示要等系统报“鼠标进来了”才出，刚挪到鼠标底下的这一块它不报，替它报一次
    func enter(_ p: NSPoint) {
        guard let w = window, let e = NSEvent.enterExitEvent(with: .mouseEntered, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) else { return }
        for a in trackingAreas { (a.owner as? NSObject)?.perform(#selector(NSResponder.mouseEntered(with:)), with: e) }
    }
}
