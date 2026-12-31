import AppKit
import Core

/// 弹窗平时盖住整扇窗口。面板的窗口比面板大一圈，只该盖圆角里面那块，那一块就照它写
public protocol AskHost: NSView {}

/// 弹窗后面那一层：整扇暗下来，正中间一张卡。底下的点不到、滚不动，键盘也归它。确认弹窗和只给看的都从它来
public class Cover: Box {
    /// 正中间那张卡
    public let face: Box
    private let plate: Plate
    /// 自己接键盘，还是由别人替它管（进程表）。面板平时不拿键盘，两样都不是
    private var takesKeys = false
    /// 收起以后键盘回到哪：原来接着的那个；它不在了，就是叫出弹窗的那个
    fileprivate weak var was: NSView?, by: NSView?

    fileprivate init(_ size: CGSize, _ name: String, ink: Ink) {
        face = Box(CGRect(origin: .zero, size: size)); plate = Plate(ink, ink.float, radius: 16, lift: .float, edge: ink.hair); super.init(.zero); layer!.backgroundColor = ink.isDark ? Ink.hex(0x000000, 0.52) : Ink.hex(0x111827, 0.32); autoresizingMask = [.width, .height]; addSubview(face)
        plate.frame = face.bounds; face.add(plate)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilitySubrole(.dialog); setAccessibilityModal(true); setAccessibilityLabel(name)
    }

    // MARK: 开、收

    /// 键盘归谁：它自己接；别人接着、替它管；没有键盘
    public enum Keys { case own, host, none }
    /// 正开着的那一张
    fileprivate static weak var up: Cover?
    /// 盖上去。by 是在哪儿叫出来的
    public func open(by v: NSView, keys: Keys = .own) {
        let up = Array(sequence(first: v) { $0.superview }), host = up.first { $0 is AskHost } ?? v.window?.contentView ?? up[up.count - 1]
        Self.up = self; Tips.hide(); quiet(host); frame = host.bounds; host.addSubview(self); lay(); rise(); takesKeys = keys == .own
        NSAccessibility.post(element: host, notification: .layoutChanged, userInfo: [.uiElements: [self]])
        guard takesKeys, let window else { return }
        // 正打着字的，接着键盘的是系统借来的编辑器，输入框在它背后
        let now = window.firstResponder as? NSView; was = (now as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSView : nil } ?? now; by = v
        // 点到别处、离开一个框时叫出来的，系统这会儿正在换键盘归谁，换完会把它拿走，过后再要一次
        window.makeFirstResponder(self); DispatchQueue.main.async { [weak self] in if let self, superview != nil, self.window?.firstResponder !== self { self.window?.makeFirstResponder(self) } }
    }
    /// 收掉，不算答了哪一样
    public func close() {
        let w = window, had = w?.firstResponder === self; if Self.up === self { Self.up = nil }; if let superview { Wake.wait(on: superview) }; removeFromSuperview()
        if had, let to = [was, by].lazy.compactMap({ $0 }).first(where: { $0.window === w && $0.acceptsFirstResponder && !$0.isHiddenOrHasHiddenAncestor }) { w?.makeFirstResponder(to) }
    }
    /// 鼠标本来就停着的，暗回去
    private func quiet(_ v: NSView) { for s in v.subviews { (s as? Press)?.over(false); (s as? Chart)?.point(nil); quiet(s) } }
    private func rise() {
        guard !Motion.isOff, let l = face.layer else { return }
        func move(_ l: CALayer, _ key: String, _ from: Any, _ seconds: Double) { let a = CABasicAnimation(keyPath: key); a.fromValue = from; a.duration = seconds; a.timingFunction = Motion.ease; l.add(a, forKey: key) }
        // 视图的图层从左上角缩，要绕着正中间就得先挪过去
        let c = CGPoint(x: face.bounds.midX, y: face.bounds.midY); var t = CATransform3DMakeTranslation(c.x, c.y, 0); t = CATransform3DScale(t, 0.96, 0.96, 1); t = CATransform3DTranslate(t, -c.x, -c.y, 0)
        move(layer!, "opacity", 0, Motion.fast); move(l, "opacity", 0, Motion.move); move(l, "transform", t, Motion.move)
    }
    override public func setFrameSize(_ s: NSSize) { super.setFrameSize(s); lay() }
    /// 那张卡多大。底板跟着变
    fileprivate func size(_ s: CGSize) { if face.frame.size != s { face.setFrameSize(s); plate.frame = face.bounds } }
    fileprivate func lay() { face.setFrameOrigin(NSPoint(x: ((bounds.width - face.frame.width) / 2).rounded(), y: ((bounds.height - face.frame.height) / 2).rounded())) }

    // MARK: 鼠标

    // 暗下来的地方和卡片上没有按钮的地方：什么都不做，也不漏给底下的
    override public func mouseDown(with event: NSEvent) {}
    override public func mouseUp(with event: NSEvent) {}
    override public func mouseDragged(with event: NSEvent) {}
    override public func rightMouseDown(with event: NSEvent) {}
    override public func rightMouseUp(with event: NSEvent) {}
    override public func otherMouseDown(with event: NSEvent) {}
    override public func scrollWheel(with event: NSEvent) {}
    // 底下打字的框不再把鼠标变成竖线
    override public func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

    override public var acceptsFirstResponder: Bool { takesKeys }
    // 点在它上面，面板也不去拿键盘
    override public var needsPanelToBecomeKey: Bool { false }
}

/// 只给看、没有要答的，比如更新日志：宽 520，最高 560，长了在里面滚，标题和叉不动。窗口矮就跟着矮。
///
/// 底下能再固定一排：左边一句话，右边一个按钮。没有这一排的，最下面的字淡出去，不硬切。
/// 点暗的地方、点叉、按 Esc 都关，键盘回到叫出它的那个按钮。打开时键盘停在正文上：上下键、空格直接能翻；按 Tab 到底下的按钮、到叉，这时才描圈
public final class Reader: Cover {
    /// 底下那一排。按钮点了做什么由给的那边写，收掉弹窗也由它做
    public typealias Foot = (note: String, button: PushButton)
    /// 正文多宽
    public static let room: CGFloat = 472
    private static let wide: CGFloat = 520, most: CGFloat = 560, top: CGFloat = 52, low: CGFloat = 63
    private let done: () -> Void, scroll: ThinScroll, tail: Box?, mist = Fade(), cross: IconButton, ring: Shape
    /// 按 Tab 依次走到的，正文在它们前面；停在第几个上，0 是正文；按过 Tab 没有，没按过就不描圈
    private let stops: [Press]
    private var at = 0, isWalked = false

    /// page 是正文，宽 472，高多少就多少。done 是要关了，收掉由它做
    public init(_ title: String, _ page: Box, foot: Foot? = nil, ink: Ink, done: @escaping () -> Void) {
        let paper = Box(Self.wide, page.frame.height + 32); paper.add(page, 24, 8)
        self.done = done; scroll = ThinScroll(paper); cross = IconButton(.close, L("关闭"), ink: ink, press: done); ring = Shape(stroke: ink.accent, 2); if let foot { stops = [foot.button, cross] } else { stops = [cross] }
        tail = foot == nil ? nil : Box(Self.wide, Self.low); super.init(.zero, title, ink: ink); ring.zPosition = 2
        scroll.wantsLayer = true; scroll.layer?.masksToBounds = true; if foot == nil { scroll.layer?.cornerRadius = 16; scroll.layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner] }
        // 滚上去的字在标题底下淡掉；没有底下那一排的，最下面也淡出去，左下角跟着弹窗圆
        let veil = Fade(), clear = ink.float.copy(alpha: 0) ?? ink.float; face.addSubview(scroll); for f in tail == nil ? [veil, mist] : [veil] { f.zPosition = 1; face.add(f) }
        veil.frame = CGRect(x: 0, y: Self.top, width: 510, height: 12); veil.colors = [ink.float, clear]; mist.frame.size = CGSize(width: 506, height: 28); mist.colors = [clear, ink.float]; mist.cornerRadius = 16; mist.maskedCorners = .layerMinXMaxYCorner
        face.add(TextLine(title, Fonts.text(Size.row, .semibold), ink.ink), 24, 35); face.add(cross, Self.wide - 44, 16)
        if let foot, let tail {
            face.addSubview(tail); let line = Layer(), b = foot.button; line.frame = CGRect(x: 0, y: 0, width: Self.wide, height: 1); line.backgroundColor = ink.hair; tail.add(line); tail.add(b, Self.wide - 24 - b.frame.width, 15)
            let room = b.frame.minX - 40; tail.add(TextLine(foot.note, Fonts.text(Size.note), ink.ink2, limit: room), 24, 33); tail.add(Voice(CGRect(x: 0, y: 0, width: room, height: 28)), 24, 15).read(foot.note)
        }
        lay()
    }
    override fileprivate func lay() {
        let foot = tail == nil ? 0 : Self.low, all = Self.top + (scroll.documentView?.frame.height ?? 0) + foot, high = min(Self.most, all, bounds.height > 0 ? bounds.height - 32 : .infinity)
        size(CGSize(width: Self.wide, height: high)); scroll.frame = CGRect(x: 0, y: Self.top, width: Self.wide, height: max(0, high - Self.top - foot)); tail?.setFrameOrigin(NSPoint(x: 0, y: high - foot)); mist.frame.origin.y = high - 28; draw(ring.superlayer != nil); super.lay()
    }
    override public func open(by v: NSView, keys: Keys = .own) { super.open(by: v, keys: keys); if v.acceptsFirstResponder { was = v } }
    override public func mouseDown(with event: NSEvent) { if !face.frame.contains(convert(event.locationInWindow, from: nil)) { done() } }

    /// 按了 Tab：往下一个走，按着 Shift 往回。这会儿按不动的跳过去
    private func step(_ back: Bool) {
        let n = stops.count + 1; repeat { at = (at + (back ? n - 1 : 1)) % n } while at > 0 && (stops[at - 1] as? PushButton)?.isShut == true
        isWalked = true; draw(true); NSAccessibility.post(element: at > 0 ? stops[at - 1] : self, notification: .focusedUIElementChanged)
    }
    private func draw(_ on: Bool) {
        guard on else { return ring.removeFromSuperlayer() }
        let box = at > 0 ? stops[at - 1].convert(stops[at - 1].bounds, to: face).insetBy(dx: -3, dy: -3) : scroll.frame.insetBy(dx: 2, dy: 2), r: CGFloat = at > 0 ? 11 : 14
        ring.path = CGPath(roundedRect: box, cornerWidth: r, cornerHeight: r, transform: nil); if ring.superlayer == nil { face.add(ring) }
    }
    override public func becomeFirstResponder() -> Bool { draw(isWalked); return super.becomeFirstResponder() }
    override public func resignFirstResponder() -> Bool { draw(false); return super.resignFirstResponder() }
    override public func keyDown(with event: NSEvent) {
        // 按住不放时直接翻，不滑
        let y = scroll.contentView.bounds.minY, page = scroll.contentView.bounds.height - 40, glide = event.isARepeat ? 0 : Motion.fast, isBack = event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case 53: done()
        case 48: step(isBack)
        case 36, 76, 49: if at > 0 { if !event.isARepeat { _ = stops[at - 1].accessibilityPerformPress() } } else if event.keyCode == 49 { scroll.go(to: y + (isBack ? -page : page), event.isARepeat ? 0 : Motion.move) }
        case 125: scroll.go(to: y + 40, glide)
        case 126: scroll.go(to: y - 40, glide)
        case 121: scroll.go(to: y + page, glide)
        case 116: scroll.go(to: y - page, glide)
        case 115: scroll.go(to: 0, glide)
        case 119: scroll.go(to: .greatestFiniteMagnitude, glide)
        default: break
        }
    }
}

/// 确认弹窗，全软件只有这一种：后面整扇暗下来，正中间一张卡，只有标题、说明和右下角两个按钮。
///
/// 答了才能做别的：点暗的地方不算，滚轮不动，底下的点不到，只有按钮、Esc 和回车算。
/// danger 是会丢东西的，确认是红的，直接按回车是“取消”；只是怕手滑才问的，确认是蓝的，回车就算。
/// 打开时哪个按钮都不描圈，按了 Tab、左右键才描出停在哪。
public final class Ask: Cover {
    /// 答了要做的事。收掉弹窗也由它们做，这里不自己收
    public let yes: () -> Void, no: () -> Void
    /// 先“取消”，后确认
    public let buttons: [PushButton]
    /// 键盘停在第几个按钮上
    public private(set) var at: Int
    private let ring: Shape
    /// 按过 Tab、左右键没有。没按过就不描圈
    private var isWalked = false

    /// title 里的 %@ 换成名字，太长只截名字，问号留着。width 是卡多宽，面板里窄一点
    public init(_ title: String, _ name: String, _ note: String, button: String, danger: Bool = false, width: CGFloat = 360, ink: Ink, no: @escaping () -> Void, yes: @escaping () -> Void) {
        let room = width - 40, bold = Fonts.text(Size.row, .semibold), plain = Fonts.text(Size.body)
        let heads = name.isEmpty ? Self.lines(title, bold, room).map { [TextLine.Run($0, bold, ink.ink)] } : [Self.sentence(title, name, bold, ink.ink, room)], notes = Self.lines(note, plain, room)
        let y = 20 + CGFloat(heads.count) * 20, low = y + (notes.isEmpty ? 0 : 4 + CGFloat(notes.count) * 20) + 20
        self.yes = yes; self.no = no; at = danger ? 0 : 1; ring = Shape(stroke: ink.accent, 2)
        buttons = [PushButton(L("取消"), ink: ink, press: no), PushButton(button, danger ? .stop : .go, ink: ink, press: yes)]
        super.init(CGSize(width: width, height: low + 28 + 20), title.replacingOccurrences(of: "%@", with: name) + (note.isEmpty ? "" : " " + note), ink: ink)
        for (i, h) in heads.enumerated() { face.add(TextLine(h), 20, 35 + CGFloat(i) * 20) }
        for (i, n) in notes.enumerated() { face.add(TextLine(n, plain, ink.ink2, limit: room), 20, y + 18.5 + CGFloat(i) * 20) }
        var x = width - 20; for b in buttons.reversed() { x -= b.frame.width; b.setFrameOrigin(NSPoint(x: x, y: low)); x -= 8 }; buttons.forEach(face.addSubview)
        // 连着点的第二下不算：头一下点的是叫出弹窗的那个按钮，这会儿鼠标底下正好是它
        for b in buttons { let act = b.onPress; b.onPress = { [weak b] in if b.map({ $0.clicks < 2 }) != false { act?() } } }
    }
    /// 自己写了换行的在那儿断开，写不下的往下折
    private static func lines(_ s: String, _ font: NSFont, _ width: CGFloat) -> [String] { s.split(separator: "\n").flatMap { String($0).folded(font, width, lines: 9) }.filter { !$0.isEmpty } }
    /// 一句话里夹着名字：名字太长时只截名字，问号留着
    static func sentence(_ format: String, _ name: String, _ font: NSFont, _ color: CGColor, _ width: CGFloat) -> [TextLine.Run] {
        let part = format.components(separatedBy: "%@"), rest = part.dropFirst().joined()
        return [.init(part[0], font, color), .init(name, font, color, limit: width - TextLine(part[0] + rest, font, color).width), .init(rest, font, color)]
    }

    // MARK: 键盘

    /// 按了 Tab、左右键：头一下只描出停在哪，再按才换到另一个。一共两个，往哪边走都一样
    public func step() { if isWalked { at = 1 - at }; isWalked = true; draw(true); NSAccessibility.post(element: buttons[at], notification: .focusedUIElementChanged) }
    /// 按下停着的那个
    public func press() { buttons[at].onPress?() }
    private func draw(_ on: Bool) {
        guard on else { return ring.removeFromSuperlayer() }
        ring.path = CGPath(roundedRect: buttons[at].frame.insetBy(dx: -3, dy: -3), cornerWidth: 11, cornerHeight: 11, transform: nil); if ring.superlayer == nil { face.add(ring) }
    }
    override public func becomeFirstResponder() -> Bool { draw(isWalked); return super.becomeFirstResponder() }
    override public func resignFirstResponder() -> Bool { draw(false); return super.resignFirstResponder() }
    override public func keyDown(with event: NSEvent) {
        // 按住不放的不算：叫出弹窗的那一下回车还没松开，不能接着就答了
        switch event.keyCode {
        case 53: no()
        case 36, 76, 49: if !event.isARepeat { press() }
        case 48, 123, 124: step()
        default: break
        }
    }
    override public nonisolated var accessibilityFocusedUIElement: Any? {
        nonisolated(unsafe) var it: Any = self; MainActor.assumeIsolated { it = buttons[at] }; return it
    }
}

extension NSView {
    /// 被弹窗盖在底下。盖住了，系统照样报“鼠标进来了”，要亮、要冒提示的先问一声；弹窗自己的按钮不算
    public var isUnderAsk: Bool { guard let a = Ask.up, let host = a.superview else { return false }; return isDescendant(of: host) && !isDescendant(of: a) }
}

/// 弹窗收了，鼠标还停在原处：系统早报过“进来了”，不会再报，底下的就一直不亮。等鼠标动一下，替系统补一遍，只补这一次
private final class Wake: NSObject {
    private weak var host: NSView?, area: NSTrackingArea?
    static func wait(on v: NSView) {
        for a in v.trackingAreas where a.owner is Wake { v.removeTrackingArea(a) }
        // 系统不替我们留着 owner，放进 userInfo 里才留得住
        let w = Wake(), a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: w, userInfo: ["": w]); w.host = v; w.area = a; v.addTrackingArea(a)
    }
    // 不是 NSResponder，名字得照系统叫的写明
    @objc(mouseMoved:) func mouseMoved(with e: NSEvent) { guard let host, let area else { return }; host.removeTrackingArea(area); tell(host, e) }
    private func tell(_ v: NSView, _ e: NSEvent) {
        guard !v.isHidden else { return }
        // visibleRect 会比自己还大（没让它裁在自己的框里），要和 bounds 一起算
        if v.bounds.intersection(v.visibleRect).contains(v.convert(e.locationInWindow, from: nil)) {
            // 只叫自己写的：系统的滚动条、输入框要的是真的那种“进来了”
            for a in v.trackingAreas where a.options.contains(.mouseEnteredAndExited) { if let b = a.owner as? Box { b.mouseEntered(with: e) } else { (a.owner as? TipSpot)?.mouseEntered(with: e) } }
        }
        v.subviews.forEach { tell($0, e) }
    }
}
