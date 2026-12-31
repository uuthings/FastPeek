import AppKit
import Core
import Kit

// 设置各页的骨架：页头不动，下面一块一块往下排，放不下就滚。
// 一块是左边一栏字、右边一张卡片；卡片里一行一行，行和行之间不画线。尺寸照网页定稿。

/// 里面变高、变矮、藏起来以后，自己重新摆一次
protocol Lays: NSView { func lay() }

/// 一样接一样往下排。哪样藏起来、变高了，下面的跟着挪，自己也跟着变高
class Flow: SettingGroup, Lays {
    private var items: [(view: NSView, gap: CGFloat)] = []

    /// gap 是离上一样多远。横着放在哪，用它自己的 x
    @discardableResult func put<V: NSView>(_ v: V, gap: CGFloat = 0) -> V { items.append((v, gap)); addSubview(v); return v }
    /// 清空，keep 那一样留着
    func clear(keep: NSView? = nil) { for i in items where i.view !== keep { i.view.removeFromSuperview() }; items.removeAll { $0.view !== keep } }
    /// 有东西藏起来、露出来、变高变宽以后叫一次
    func lay() {
        var y: CGFloat = 0
        for (v, gap) in items {
            if !v.isHidden { (v as? Lays)?.lay() }
            guard !v.isHidden, v.frame.height > 0 else { continue }
            if y > 0 { y += gap }
            if v.frame.minY != y { v.setFrameOrigin(NSPoint(x: v.frame.minX, y: y)) }
            y += v.frame.height
        }
        if frame.height != y { setFrameSize(NSSize(width: frame.width, height: y)) }
    }
    /// 上面关着，这几行打开才用得上：淡一半，点不动
    func dim(_ on: Bool) { isOff = on; alphaValue = on ? 0.5 : 1 }
    /// 有的行往两边伸出去几点，停上去垫的底才不贴着字。伸出去的那一点也点得到
    override func hitTest(_ point: NSPoint) -> NSView? {
        if isOff || isHidden { return nil }; if let v = super.hitTest(point) { return v }
        let p = convert(point, from: superview); return subviews.reversed().lazy.compactMap { $0.hitTest(p) }.first
    }
}

/// 一行设置：左边名字和一句说明，右边控件，靠右、上下居中。没有说明高 44，有说明高 52，说明折一行多 17。
/// 控件要占满一行的（isWide），或者和字挤不进一行的（英文多半这样），放到字的下面，这一行跟着变高
final class SettingRow: Box, Lays {
    private let ink: Ink, title = TextLine(), left: CGFloat, isWide: Bool, isOwn: Bool, sign: Glyph?
    private var name: String, lines: [TextLine] = [], control: NSView?, voice: Voice?
    var note = Remark("") { didSet { if note != oldValue { write() } } }
    /// 名字的颜色。会丢东西的写成偏红
    var tint: CGColor? { didSet { write() } }

    /// own 是控件自己起了名字，和这一行写的不一样（写“主题”，念“灵动岛的主题”），说明仍然跟着它念
    init(_ name: String, _ note: String = "", _ control: NSView? = nil, icon: Glyph.Name? = nil, wide: Bool = false, own: Bool = false, width: CGFloat = 626, ink: Ink) {
        self.ink = ink; self.name = name; self.control = control; self.note = Remark(note); isWide = wide; isOwn = own
        left = icon == nil ? 0 : 32; sign = icon.map { Glyph($0, 18, 1.5, ink.ink2) }
        super.init(CGRect(x: 0, y: 0, width: width, height: 44))
        if let sign { addSubview(sign) }; add(title, 0, 0); if let control { addSubview(control) }; lay()
    }
    /// 控件在字的下面；说明写几行。只在摆的时候定：说明换了字、还没重新摆，字不能先写到控件底下去
    private var isBelow = false, count = 0
    private var room: CGFloat { bounds.width - left - (isBelow ? 0 : control.map { $0.frame.width + 16 } ?? 0) }
    /// 名字和几行说明一共多高
    private func high(_ n: Int) -> CGFloat { n == 0 ? 18.8 : 20.8 + 16.8 * CGFloat(n) }
    private func write() {
        let h = bounds.height, font = Fonts.text(Size.note), n = note.text.isEmpty ? 0 : max(1, count), top = isBelow ? 8 : (h - high(n)) / 2
        title.set(name, Fonts.text(Size.body), tint ?? ink.ink, limit: room); title.put(left, top + 14)
        while lines.count < n { lines.append(add(TextLine(), 0, 0)) }; while lines.count > n { lines.removeLast().removeFromSuperlayer() }
        for (i, t) in note.text.folded(font, room, lines: n).enumerated() { lines[i].set(t, font, ink.text(note.level), limit: room); lines[i].put(left, top + 32.8 + CGFloat(i) * 17) }
        speak()
    }
    /// 替这一行说话的控件：和这一行同名的，或者自己起了名字的（里面套着几样的，算头一样能念的）
    private var speaker: NSView? {
        guard let c = control else { return nil }; if c.isAccessibilityElement() { return isOwn || c.accessibilityLabel() == name ? c : nil }
        func first(_ v: NSView) -> NSView? { for s in v.subviews where !s.isHidden { if s.isAccessibilityElement() { return s }; if let f = first(s) { return f } }; return nil }
        return isOwn ? first(c) : nil
    }
    /// 有控件替它说话的，说明跟着控件念；没有的，连名字一起另念
    private func speak() {
        let who = speaker; who?.setAccessibilityHelp(note.text); if voice == nil, who != nil || name.isEmpty && note.text.isEmpty { return }
        let v = voice ?? add(Voice(), left, 0); voice = v; v.read(who == nil ? name : "", who == nil ? note.text : "")
        v.setFrameSize(NSSize(width: max(0, room), height: isBelow ? 8 + high(count) : bounds.height))
    }
    func replaceName(_ s: String) { if s != name { name = s; write() } }
    /// 换一个控件。垫在念字的那块下面，控件一直是第一个
    func replace(_ c: NSView?) { guard c !== control else { return }; control?.removeFromSuperview(); control = c; if let c { addSubview(c, positioned: .below, relativeTo: voice) }; lay(); (superview as? SettingGroup)?.mark() }
    /// 控件的字变长变短、说明换了以后，重新摆一次
    func lay() {
        (control as? Lays)?.lay(); let c = control?.frame.size ?? .zero, has = control != nil && control?.isHidden == false, font = Fonts.text(Size.note), all = bounds.width - left, beside = all - (has ? c.width + 16 : 0)
        func count(_ w: CGFloat) -> Int { note.text.isEmpty ? 0 : note.text.wrapped(font, w).count }
        isBelow = has && (isWide || TextLine(name, Fonts.text(Size.body), ink.ink).width > beside || count(beside) > 3); self.count = min(3, count(isBelow ? all : beside))
        let n = self.count, h = isBelow ? (high(n) + 24).rounded(.down) + c.height : max(n == 0 ? 44 : 35 + 17 * CGFloat(n), has ? c.height + 16 : 0)
        if bounds.height != h { setFrameSize(NSSize(width: frame.width, height: h)) }
        control?.setFrameOrigin(isBelow ? NSPoint(x: left, y: h - 8 - c.height) : NSPoint(x: bounds.width - c.width, y: ((h - c.height) / 2).rounded())); sign?.setFrameOrigin(NSPoint(x: 0, y: ((h - 18) / 2).rounded())); write()
    }
}

/// 几个控件排成一排，当一个用
final class Line: Box, Lays {
    private let gap: CGFloat
    init(_ list: [NSView], gap: CGFloat = 8) { self.gap = gap; super.init(.zero); list.forEach(addSubview); lay() }
    func lay() {
        subviews.forEach { ($0 as? Lays)?.lay() }; let h = subviews.map(\.frame.height).max() ?? 0; var x: CGFloat = 0
        for v in subviews where !v.isHidden { v.setFrameOrigin(NSPoint(x: x, y: ((h - v.frame.height) / 2).rounded())); x += v.frame.width + gap }
        setFrameSize(NSSize(width: max(0, x - gap), height: h))
    }
}

/// 套在一个控件外面，能整个变灰、点不动：现在还做不了的时候用
final class Gate: SettingGroup, Lays {
    private let inner: NSView
    init(_ v: NSView) { inner = v; super.init(CGRect(origin: .zero, size: v.frame.size)); addSubview(v) }
    func lay() { (inner as? Lays)?.lay(); if frame.size != inner.frame.size { setFrameSize(inner.frame.size) } }
}

/// 点两下才算的按钮：第一下变成红的问一句，3 秒不点就变回去
final class Twice: Box, Lays {
    private let button: PushButton, name: String, again: String
    private var timer: Timer?
    /// 字换了，宽跟着变，外面要重新摆
    var onTurn: (() -> Void)?
    init(_ name: String, _ again: String, ink: Ink, yes: @escaping () -> Void) {
        self.name = name; self.again = again; button = PushButton(name, ink: ink); super.init(button.bounds); addSubview(button)
        button.onPress = { [weak self] in guard let self else { return }; if timer == nil { turn(true) } else { turn(false); yes() } }
    }
    private func turn(_ on: Bool) {
        timer?.invalidate(); timer = nil; button.set(on ? again : name, on ? .stop : .plain); lay(); onTurn?()
        if on { timer = .scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.turn(false) } } }
    }
    func lay() { if frame.size != button.frame.size { setFrameSize(button.frame.size) } }
}

/// 能一行一行往里加的：卡片里那一列，和里面再套的一小组
protocol Rowed: NSView { var pane: SettingsPane { get }; var rows: Flow { get } }
extension Rowed {
    /// 跟着设置变的一句说明
    typealias Say = (Settings) -> String

    @discardableResult func row(_ name: String, _ note: String = "", _ control: NSView? = nil, icon: Glyph.Name? = nil, wide: Bool = false, own: Bool = false, say: Say? = nil) -> SettingRow {
        let r = SettingRow(name, note, control, icon: icon, wide: wide, own: own, width: rows.frame.width, ink: pane.ink)
        if let say { pane.onSync { [weak r] in r?.note = Remark(say($0)) } }
        return rows.put(r)
    }
    /// 开关。label 是读屏软件念的名字，不写就是这一行的名字
    @discardableResult func toggle(_ name: String, _ key: WritableKeyPath<Settings, Bool>, _ note: String = "", icon: Glyph.Name? = nil, label: String? = nil, say: Say? = nil) -> SettingRow {
        let store = pane.store, s = Switch(label ?? name, store.value[keyPath: key], ink: pane.ink) { on in store.edit { $0[keyPath: key] = on } }
        pane.onSync { [weak s] in s?.set($0[keyPath: key]) }
        return row(name, note, s, icon: icon, own: label != nil, say: say)
    }
    /// 几样选一样：点开一张单子。单子会变的，点开那一刻才列，照那一刻的算挑了谁
    /// 一律 104 宽，写不下的截断，停上去看全名；延迟测试服务器名字长，另给宽
    @discardableResult func pick<V: Equatable>(_ name: String, _ list: @autoclosure @escaping () -> [(V, String)], _ key: WritableKeyPath<Settings, V>, _ note: String = "", label: String? = nil, width: CGFloat = 104, say: Say? = nil) -> SettingRow {
        var open: [(V, String)] = []
        let store = pane.store, c = Choice(label ?? name, least: width, most: width, ink: pane.ink) { list().map(\.1) } pick: { i in if open.indices.contains(i) { store.edit { $0[keyPath: key] = open[i].0 } } }; c.onOpen = { open = list() }
        pane.onSync { [weak c] v in let all = list(); c?.set(all.firstIndex { $0.0 == v[keyPath: key] } ?? 0) }
        return row(name, note, c, own: label != nil, say: say)
    }
    /// 里面再套一小组，能整组变淡、藏起来
    func group() -> SettingRows { rows.put(SettingRows(pane, width: rows.frame.width)) }
}

/// 几行设置
final class SettingRows: Flow, Rowed {
    unowned let pane: SettingsPane
    var rows: Flow { self }
    init(_ pane: SettingsPane, width: CGFloat) { self.pane = pane; super.init(CGRect(x: 0, y: 0, width: width, height: 0)) }
}

/// 设置里的一块：左边写这块叫什么、一句说明，右边一张卡片。hasCard 是 false 的，东西直接放在右边那一栏
final class SettingSection: Box, Lays, Rowed {
    /// 左边那栏多宽、隔多远
    static let side: CGFloat = 196, gap: CGFloat = 24
    unowned let pane: SettingsPane
    let rows: Flow
    private let title: String, card: Card?, voice: Voice, ring = Layer()
    private var lines: [TextLine] = [], tools: NSView?, button: NSView?
    var note: String { didSet { if note != oldValue { write() } } }

    /// button 和名字在同一行，靠着左边那栏的右边
    init(_ title: String, _ note: String, _ pane: SettingsPane, hasCard: Bool = true, button: NSView? = nil) {
        let x = Self.side + Self.gap, w = SettingsPane.wide - x
        self.pane = pane; self.button = button; self.title = title; self.note = note; card = hasCard ? Card(CGRect(x: x, y: 0, width: w, height: 0), ink: pane.ink) : nil; voice = Voice()
        rows = SettingRows(pane, width: hasCard ? w - Card.pad * 2 : w); super.init(CGRect(x: 0, y: 0, width: SettingsPane.wide, height: 0))
        addSubview(voice); if let button { add(button, Self.side - button.frame.width, 24 - (button.frame.height / 2).rounded()) }; if let card { addSubview(card); card.add(rows, Card.pad, 6) } else { add(rows, x, 0) }
        write()
    }
    /// 字的下面再放几个小按钮
    func put(tools v: NSView) { tools?.removeFromSuperview(); tools = v; addSubview(v) }
    /// 小按钮往左伸出去 10 点，图标才和上面的字对齐。那一截也点得到
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) ?? (isHidden ? nil : tools?.hitTest(convert(point, from: superview))) }
    private var high: CGFloat = 0
    private func write() {
        lines.forEach { $0.removeFromSuperlayer() }; lines = []; let ink = pane.ink, bold = Fonts.text(Size.body, .semibold), plain = Fonts.text(Size.note); var y: CGFloat = 14
        for t in title.wrapped(bold, Self.side - (button.map { $0.frame.width + 8 } ?? 0)) { lines.append(add(TextLine(t, bold, ink.ink), 0, y + 15)); y += 20 }
        for (i, t) in note.wrapped(plain, Self.side).enumerated() { if i == 0 { y += button == nil ? 2 : 6 }; lines.append(add(TextLine(t, plain, ink.ink2), 0, y + 13)); y += 18.6 }
        voice.frame = CGRect(x: 0, y: 0, width: Self.side, height: y.rounded()); voice.read(title, note); high = y
    }
    func lay() {
        rows.lay(); let h = card == nil ? rows.frame.height : rows.frame.height + 12
        if let card, card.frame.height != h { card.setFrameSize(NSSize(width: card.frame.width, height: h)); ring.frame = card.bounds }
        var side = high; if let tools, !tools.isHidden { tools.setFrameOrigin(NSPoint(x: -10, y: (side + 4).rounded())); side = tools.frame.maxY - 12 }
        let all = max(h, (side + 12).rounded()); if frame.height != all { setFrameSize(NSSize(width: frame.width, height: all)) }
    }
    /// 从别处点过来时亮一圈，让人看见说的是哪一块
    func light() {
        guard let card, !Motion.forcedOff else { return }
        if ring.superlayer == nil { ring.borderWidth = 2; ring.borderColor = pane.ink.accent; ring.cornerRadius = 14; ring.opacity = 0; ring.zPosition = 1; ring.frame = card.bounds; card.add(ring) }
        let a = CAKeyframeAnimation(keyPath: "opacity"); a.values = [1, 1, 0]; a.keyTimes = [0, 0.55, 1]; a.duration = 1.4; ring.add(a, forKey: "light")
    }
}

/// 一页最上面那一条，高 52，不跟着滚：这一页叫什么、旁边一句说明，右头放按钮
final class PageHead: Box {
    static let high: CGFloat = 52
    private let ink: Ink, title = TextLine(), note = TextLine(), voice = Voice()
    private var tools: [NSView] = []
    init(_ name: String, _ words: String = "", _ tools: [NSView] = [], ink: Ink) {
        self.ink = ink; super.init(CGRect(x: 0, y: 0, width: WindowPane.width, height: Self.high)); add(title, 24, 41); add(note, 0, 0); addSubview(voice); set(name, words, tools)
    }
    func set(_ name: String, _ words: String = "", _ new: [NSView] = []) {
        tools.forEach { $0.removeFromSuperview() }; tools = new; var x = bounds.width - 24
        for v in new.reversed() { x -= v.frame.width; add(v, x, 34 - (v.frame.height / 2).rounded()); x -= 12 }
        title.set(name, Fonts.text(Size.head, .semibold), ink.ink); let at = 24 + ceil(title.width) + 12
        note.set(words, Fonts.text(Size.note), ink.ink2, limit: max(0, x - at)); note.put(at, 38.5)
        voice.frame = CGRect(x: 24, y: 20, width: max(0, at - 24 + note.width), height: 28); voice.read(name, words)
    }
}

/// 大窗口里的一页设置。控件都照设置写：设置一变，不管是在这儿改的还是常驻程序改的，整页照着换一遍，所以画面永远和设置一致。
class SettingsPane: WindowPane {
    /// 一块多宽
    static let wide: CGFloat = 878
    let head: PageHead, list: Flow
    /// 装 list 的那张纸。要盖在别的行上面的小卡片加在它上面
    let paper: Box
    private let scroll: ThinScroll, veil: Veil
    private var syncs: [(Settings) -> Void] = []
    private lazy var toast: Toast = { let t = Toast(ink); addSubview(t); return t }()

    init(_ page: WindowPage, _ note: String = "", feed: Feed, ink: Ink, store: SettingsStore) {
        list = Flow(CGRect(x: 24, y: 12, width: Self.wide, height: 0)); paper = Box(WindowPane.width, 0); scroll = ThinScroll(paper); head = PageHead(page.name, note, ink: ink); veil = Veil(ink)
        super.init(feed: feed, ink: ink, store: store)
        addSubview(scroll); addSubview(veil); addSubview(head); paper.addSubview(list)
        store.watch(self) { [weak self] _, _ in self?.sync() }
    }
    /// 一块
    func section(_ title: String, _ note: String = "", hasCard: Bool = true, button: NSView? = nil, say: ((Settings) -> String)? = nil) -> SettingSection {
        let s = SettingSection(title, note, self, hasCard: hasCard, button: button); if let say { onSync { [weak s] in s?.note = say($0) } }
        return list.put(s, gap: 16)
    }
    /// 设置变了要跟着做的事。登记时先不做，页搭好以后 sync 一次
    func onSync(_ f: @escaping (Settings) -> Void) { syncs.append(f) }
    /// 滚动框不是 Box，里面的要自己接着叫
    override func refresh(_ feed: Feed) { super.refresh(feed); paper.refresh(feed) }
    /// 照现在的设置把整页换一遍，再重新排
    func sync() { let s = store.value; syncs.forEach { $0(s) }; lay() }
    func lay() {
        list.lay(); let view = CGRect(x: 0, y: PageHead.high, width: bounds.width, height: max(0, bounds.height - PageHead.high)); if scroll.frame != view { scroll.frame = view }; veil.setFrameOrigin(NSPoint(x: 0, y: PageHead.high))
        let h = max(list.frame.maxY + tail, view.height); if paper.frame.height != h { paper.setFrameSize(NSSize(width: bounds.width, height: h)) }
    }
    /// 最后一块下面至少留多高
    var tail: CGFloat { 24 }
    /// 里面一共要多高，给预览出图用
    var full: CGFloat { PageHead.high + list.frame.maxY + tail }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); lay() }
    /// 底下冒出来的一句话，一会儿自己收。能再带一个按钮
    func say(_ text: String, icon: Glyph.Name = .done, bad: Bool = false, button: String = "", seconds: Double = 3, press: (() -> Void)? = nil) {
        toast.setFrameOrigin(NSPoint(x: bounds.midX - toast.frame.width / 2, y: bounds.height - 68)); toast.say(text, icon: bad ? .warn : icon, bad: bad, button: button, seconds: seconds, press: press)
    }
    private var asking: Cover?
    /// 会丢东西的，先弹窗问一句，盖住整扇窗口。no 是点了“取消”、按了 Esc 以后还要做的；换页、关窗收掉的不叫它
    func ask(by v: NSView, _ title: String, _ note: String, button: String, no: (() -> Void)? = nil, yes: @escaping () -> Void) {
        dismiss(); let card = Ask(title, "", note, button: button, danger: true, ink: ink, no: { [weak self] in self?.dismiss(); no?() }, yes: { [weak self] in self?.dismiss(); yes() })
        asking = card; card.open(by: v.isDescendant(of: self) ? v : self)
    }
    /// 只给看的弹窗。by 是叫出它的按钮，关了键盘回到它。foot 是底下固定的一排
    func read(by v: NSView, _ title: String, _ page: Box, foot: Reader.Foot? = nil) { dismiss(); let card = Reader(title, page, foot: foot, ink: ink) { [weak self] in self?.dismiss() }; asking = card; card.open(by: v) }
    func dismiss() { let a = asking; asking = nil; a?.close() }
    override func leave() { dismiss() }
    /// 把某一处滚到看得见
    func reveal(_ v: NSView) { v.scrollToVisible(v.bounds.insetBy(dx: 0, dy: -12)) }
    /// 从别处点过来：把这一块滚到最上面，亮一圈
    func go(to s: SettingSection) { scroll(to: s); s.light() }
    /// 滚到这一块在最上面，上面留 gap。slides 是滑过去
    func scroll(to v: NSView, gap: CGFloat = 12, slides: Bool = false) { scroll.go(to: v.convert(v.bounds, to: paper).minY - gap, slides ? Motion.glide : 0) }
}

/// 滚上去的字在页头底下淡掉，不是齐刷刷切断
private final class Veil: Box {
    init(_ ink: Ink) {
        super.init(CGRect(x: 0, y: 0, width: WindowPane.width - 12, height: 12)); let g = CAGradientLayer()
        g.colors = [ink.page, ink.page.copy(alpha: 0) ?? ink.page]; g.startPoint = CGPoint(x: 0.5, y: 0); g.endPoint = CGPoint(x: 0.5, y: 1); g.frame = bounds; add(g)
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
