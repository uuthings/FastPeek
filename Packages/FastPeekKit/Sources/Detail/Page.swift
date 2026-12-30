import AppKit
import Core
import Kit

/// 能伸缩的一块：剩多高就占多高，最少要 least。给 nil 是外面自己会滚，要多少占多少
protocol Elastic: Box {
    var least: CGFloat { get }
    func stretch(_ height: CGFloat?)
}

/// 里面的滚动框比它宽，左右各伸出一条页边：滚轮、滚动条在那儿也要管用
class Loose: Box {
    var reel: Reel?
    /// b 放不下就装进滚动框里，放得下再拿出来直接摆着。x、y 是它直接摆着时在哪
    func roll(_ b: Box, _ on: Bool, _ x: CGFloat, _ y: CGFloat, _ ink: Ink) {
        if on, reel == nil { reel = add(Reel(b, ink: ink), x - PanelPage.margin, y) } else if !on, let r = reel { reel = nil; add(b, x, y); r.removeFromSuperview() }
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) ?? superview.flatMap { s in let p = convert(point, from: s); return subviews.lazy.compactMap { $0.isHidden ? nil : $0.hitTest(p) }.first }
    }
}

/// 一块接一块往下排。哪块变高变矮，下面的跟着挪；高是 0 的当它不在
class Stack: Loose {
    private var items: [(box: Box, gap: CGFloat)] = []
    /// 能伸缩的那一块，一摞里最多一个
    private var soft: (any Elastic)?
    init() { super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 0)) }

    /// gap 是离上一块多远
    @discardableResult func put<B: Box>(_ b: B, gap: CGFloat = 20) -> B { items.append((b, gap)); if let e = b as? any Elastic { soft = e }; return add(b, 0, 0) }
    override func refresh(_ feed: Feed) { super.refresh(feed); lay() }

    /// 重新排。给了 room，能伸缩的那块就把它撑满；撑不满（剩的不到它要的）返回 false
    @discardableResult func lay(_ room: CGFloat? = nil) -> Bool {
        for (b, _) in items { (b as? Stack)?.lay() }
        var fits = true
        if let soft, let room {
            var used: CGFloat = 0; for (i, (b, gap)) in items.filter({ $0.box === soft || $0.box.frame.height > 0 }).enumerated() { used += (i > 0 ? gap : 0) + (b === soft ? 0 : b.frame.height) }
            fits = room - used >= soft.least; soft.stretch(fits ? room - used : nil)
        }
        var y: CGFloat = 0
        for (b, gap) in items {
            let h = b.frame.height; if b.isHidden != (h == 0) { b.isHidden = h == 0 }
            guard h > 0 else { continue }
            if y > 0 { y += gap }
            if b.frame.minY != y { b.setFrameOrigin(NSPoint(x: 0, y: y)) }
            y += h
        }
        tall(y); return fits
    }
}

extension Box {
    func tall(_ h: CGFloat) { if frame.height != h { setFrameSize(NSSize(width: frame.width, height: h)) } }
}

/// 一节：小标题，旁边一句说明，下面是内容。内容一样都没有时，整节不出现
final class Section: Stack {
    private let content: Box
    /// 标题最右边能放一行字。lone：内容空着也留着标题。title 是会变的标题
    init(_ fixed: String, ink: Ink, gap: CGFloat = 8, lone: Bool = false, title change: ((Feed) -> String)? = nil, note: ((Feed) -> Remark)? = nil, right: ((Feed) -> [TextLine.Run])? = nil, _ content: Box) {
        self.content = content; self.lone = lone; super.init()
        let head = put(Head(PanelPage.content, 16)), line = head.add(TextLine(), 0, 13), side = right.map { _ in head.add(TextLine(), PanelPage.content, 13, .right) }
        head.live { [unowned head] f in
            let title = change?(f) ?? fixed, n = note?(f), r = right?(f) ?? []; head.shown = title + " " + (n?.text ?? "") + "\n" + r.words; line.set([ink.title(title)] + (n.map { [ink.note($0.text, gap: 7, $0.level)] } ?? []))
            side?.set(r)
        }
        put(content, gap: gap)
    }
    private let lone: Bool
    override func lay(_ room: CGFloat? = nil) -> Bool { let fits = super.lay(room); if content.frame.height == 0, !lone { tall(0) }; return fits }
}

/// 大数下面的那一块。放得下就直接摆着，能伸缩的那块占满剩下的；屏幕矮到放不下，就整块自己滚
final class Floor: Loose {
    let stack = Stack(); private let ink: Ink
    /// 底下没有名单垫着的，留多少
    private let foot: CGFloat
    init(ink: Ink, foot: CGFloat = 15) { self.ink = ink; self.foot = foot; super.init(CGRect(x: 0, y: 0, width: PanelPage.width, height: 0)); add(stack, PanelPage.margin, 0) }
    override func refresh(_ feed: Feed) { super.refresh(feed); lay() }
    func lay() {
        let room = bounds.height - (stack.isFilled ? 0 : foot), fits = stack.lay(room) && stack.frame.height <= room
        roll(stack, !fits, PanelPage.margin, 0, ink); reel?.setFrameSize(bounds.size)
    }
}
private extension Stack {
    /// 名单一直垫到底，它自己会留空
    var isFilled: Bool { subviews.contains { $0 is Who } }
}

/// 一张细项。页头和大数一直在上面；下面那块照面板给的高排满，三张东西多的分成几块换着看
class DetailPage: PanelPage {
    /// 换着看的一块：叫什么、它的历史从哪一项看起、往里放什么
    struct Tab { var title: String, metric: Metric?, fill: (Stack) -> Void }
    let setup: Setup
    private let topic: Topic; private var tabs: [Tab] = [], switcher: Segments?, floor: Floor!, top: CGFloat = 0
    /// 每一张看过哪一块，下次进来还是它
    static var last: [Topic: Int] = [:]
    private var at = 0

    init(_ topic: Topic, _ title: String, _ s: Setup) {
        setup = s; self.topic = topic; super.init(feed: s.feed, ink: s.ink, act: s.act)
        header(title, L("查看历史"), label: L("查看%@历史", topic.name)) { [weak self] in guard let self else { return }; act.open(.history, tabs.isEmpty ? topic.metric : tabs[at].metric ?? topic.metric) }
    }

    /// 只有一块的
    func lay(_ lead: Box, _ fill: @escaping (Stack) -> Void) { lay(lead, tabs: [Tab(title: "", metric: nil, fill: fill)]) }
    func lay(_ lead: Box, tabs: [Tab]) {
        self.tabs = tabs; at = min(Self.last[topic] ?? 0, tabs.count - 1); add(lead, Self.margin, 52); top = lead.frame.maxY + 10
        if tabs.count > 1 {
            let s = Segments(L("分类"), tabs.map(\.title), pad: Self.content, limit: Self.content, ink: ink) { [weak self] in self?.turn($0) }
            add(s, (Self.width - s.frame.width) / 2, top + 4); s.set([at]); switcher = s; top += 48
        }
        fill()
    }
    private func fill() { floor?.removeFromSuperview(); floor = add(Floor(ink: ink), 0, top); tabs[at].fill(floor.stack) }
    private func turn(_ i: Int) {
        guard i != at else { return }
        at = i; Self.last[topic] = i; switcher?.set([i]); fill(); begin()
        if !Motion.isOff, let l = floor.layer { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.duration = 0.2; a.timingFunction = CAMediaTimingFunction(name: .easeOut); l.add(a, forKey: "come") }
    }

    /// 面板给多高就多高，不跟着内容长短变
    override func fit() { tall(room); floor.setFrameSize(NSSize(width: Self.width, height: max(0, room - top))); floor.lay() }
    /// 第一次直接画到位，条和柱不从 0 长出来
    func begin() { let was = Motion.forcedOff; Motion.forcedOff = true; fit(); refresh(feed); Motion.forcedOff = was }
    /// 点了以后、查到了结果：马上重排一遍，不等下一秒
    func again() { refresh(feed) }
}

extension PanelPage {
    /// 页头：左上回面板，中间写这一张叫什么，右上再去一个地方
    func header(_ title: String, _ next: String, label: String, go: @escaping () -> Void) {
        let name = add(Head(160, 24), 120, 14), act = act; name.shown = title; name.add(TextLine(title, Fonts.text(Size.body, .semibold), ink.ink), 80, 17, .center)
        add(link(L("面板"), .back, label: L("回面板")) { act.back() }, 12, 14)
        let past = link(next, .next, label: label, go); add(past, Self.width - 12 - past.frame.width, 14)
    }
    /// 页头上的按钮：字加一个尖角，鼠标停上去变深
    private func link(_ text: String, _ glyph: Glyph.Name, label: String, _ press: @escaping () -> Void) -> Press {
        let t = TextLine(text, Fonts.text(), ink.ink2), g = Glyph(glyph, 13, 1.7, ink.ink2), ink = ink
        let b = Press(CGRect(x: 0, y: 0, width: 4 + 13 + 2 + t.width.rounded() + 4, height: 24), label: label, press: press), isBack = glyph == .back
        b.add(t, isBack ? 19 : 4, 17); b.add(g, isBack ? 4 : 6 + t.width.rounded(), 5.5)
        b.onHover = { on in let c = on ? ink.ink : ink.ink2; t.set(text, Fonts.text(), c); g.color = c }
        return b
    }
}
