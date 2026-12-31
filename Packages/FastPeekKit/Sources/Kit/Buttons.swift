import AppKit
import Core

/// 字按钮。平常的白底细边，go 是蓝的，stop 是红的；quiet 没有底，blue 没有底写蓝字；red 是平常的样子写红字：会丢东西的，还没到点头那一步，不涂满
public final class PushButton: Press {
    public enum Look { case plain, go, stop, quiet, blue, red }
    private let ink: Ink, line = TextLine(), least: CGFloat, isSmall: Bool, icon: Glyph.Name?, key: String
    private var plate: Plate?, sign: Glyph?
    public private(set) var text: String, look: Look

    /// small 高 24，平常的高 28。least 是最窄多少，几个上下对齐时用。key 是按哪个键，写在字后面，浅一档
    public init(_ text: String, _ look: Look = .plain, small: Bool = false, icon: Glyph.Name? = nil, key: String = "", least: CGFloat = 0, label: String? = nil, ink: Ink, press: (() -> Void)? = nil) {
        self.ink = ink; self.text = text; self.look = look; self.least = least; self.icon = icon; self.key = key; isSmall = small
        super.init(CGRect(x: 0, y: 0, width: 0, height: small ? 24 : 28), label: label ?? text, press: press); dress()
    }
    public func set(_ text: String, _ look: Look) { guard text != self.text || look != self.look else { return }; self.text = text; self.look = look; setAccessibilityLabel(text); dress() }
    public func set(_ text: String) { set(text, look) }
    /// 现在按不动：变淡，鼠标、键盘、读屏软件都按不了
    public var isShut = false { didSet { alphaValue = isShut ? 0.4 : 1; setAccessibilityEnabled(!isShut) } }
    override public func hitTest(_ p: NSPoint) -> NSView? { isShut ? nil : super.hitTest(p) }
    override public var acceptsFirstResponder: Bool { super.acceptsFirstResponder && !isShut }
    override public func accessibilityPerformPress() -> Bool { !isShut && super.accessibilityPerformPress() }
    override public func keyDown(with e: NSEvent) { if isShut { nextResponder?.keyDown(with: e) } else { super.keyDown(with: e) } }

    private func dress() {
        let isFull = look == .go || look == .stop, h = bounds.height, pad: CGFloat = isSmall ? 10 : 12
        let color = isFull ? ink.on : look == .red ? ink.hot : look == .blue ? ink.accentText : ink.ink, font = Fonts.text(Size.body, .medium)
        line.set([.init(text, font, color)] + (key.isEmpty ? [] : [.init(key, Fonts.text(Size.note), isFull ? color : ink.ink2, gap: 8)]))
        let lead: CGFloat = icon == nil ? 0 : 20, w = max(least, (line.width + lead + pad * 2).rounded(.up)); setFrameSize(NSSize(width: w, height: h))
        plate?.removeFromSuperlayer(); plate = nil; sign?.removeFromSuperview()
        if look != .quiet, look != .blue { let p = Plate(ink, look == .go ? ink.go : look == .stop ? ink.stop : ink.float, radius: 8, lift: .control, edge: isFull ? nil : ink.edge, inside: true); p.frame = bounds; add(p); plate = p }
        shade(isFull ? Ink.hex(0x000000) : look == .red ? ink.hotFill : ink.ink, radius: 8)
        let x = ((w - line.width - lead) / 2).rounded(); line.removeFromSuperlayer(); add(line, x + lead, h / 2 + 5)
        sign = icon.map { add(Glyph($0, 14, 1.5, color), x, (h - 14) / 2) }
    }
}

/// 只有图标的按钮，28 见方，小的 24。停上去写它叫什么、按哪个键
public final class IconButton: Press {
    private let ink: Ink, glyph: Glyph
    /// red 是会丢东西的：停上去变红
    public convenience init(_ icon: Glyph.Name, _ label: String, key: String = "", small: Bool = false, size: CGFloat = 16, red: Bool = false, ink: Ink, press: (() -> Void)? = nil) {
        self.init(icon, label, tip: label, key: key, w: small ? 24 : 28, size: size, colors: (ink.ink2, red ? ink.hot : ink.ink), shade: (red ? ink.hotFill : ink.ink, red ? 0.1 : 0.055), ink: ink, press: press)
    }
    /// 删掉这一行：红色垃圾桶，不停上去也是红的，停上去垫一层淡红底。提示只写“删除”，读屏软件念 label，说清删的是哪个
    public convenience init(delete label: String, ink: Ink, press: (() -> Void)? = nil) {
        self.init(.trash, label, tip: L("删除"), key: "", w: 28, size: 16, colors: (ink.hot, ink.hot), shade: (ink.hotFill, 0.055), ink: ink, press: press)
    }
    /// 名字后面的问号：停上去、键盘走到，出一张说明卡，读屏软件念全文。点它不做别的，卡片收掉了的再出一次
    public convenience init(help note: TipNote, ink: Ink) {
        self.init(.help, note.words, tip: "", key: "", w: 24, size: 16, colors: (ink.ink2, ink.ink), shade: (ink.ink, 0.055), ink: ink, press: nil)
        tip(note, ink: ink); onPress = { [weak self] in self?.tipAgain() }; onFocus = { [weak self] in self?.tip(isHeld: $0) }
    }
    /// colors 是平时、停上去时图标的颜色；shade 是停上去垫什么颜色、多深
    private init(_ icon: Glyph.Name, _ label: String, tip says: String, key: String, w: CGFloat, size: CGFloat, colors: (rest: CGColor, over: CGColor), shade back: (CGColor, Float), ink: Ink, press: (() -> Void)?) {
        self.ink = ink; glyph = Glyph(icon, size, 1.5, colors.rest)
        super.init(CGRect(x: 0, y: 0, width: w, height: w), label: label, press: press)
        shade(back.0, radius: w == 24 ? 6 : 8, over: back.1); add(glyph, (w - size) / 2, (w - size) / 2)
        onHover = { [weak self] in self?.glyph.color = $0 ? colors.over : colors.rest }; tip(says, key: key, ink: ink)
    }
    public func turn(_ icon: Glyph.Name, _ label: String) { glyph.turn(icon); setAccessibilityLabel(label); tip(label, ink: ink) }
}

/// 说明里能点的几个字，停上去加下划线
public final class TextButton: Press {
    /// gray 是平时灰的，停上去变深。pad 是字的四周多留多少，也点得到。link 是去浏览器的，读屏软件念成链接
    public init(_ text: String, size: CGFloat = Size.note, gray: Bool = false, pad: CGSize = .zero, link: Bool = false, label: String? = nil, ink: Ink, press: (() -> Void)? = nil) {
        let font = Fonts.text(size), rest = gray ? ink.ink2 : ink.accentText, over = gray ? ink.ink : ink.accentText, t = TextLine(text, font, rest), line = Layer()
        super.init(CGRect(x: 0, y: 0, width: ceil(t.width) + pad.width * 2, height: 16 + pad.height * 2), label: label ?? text, press: press); if link { setAccessibilityRole(.link) }
        add(t, pad.width, 12 + pad.height); line.frame = CGRect(x: pad.width, y: 14 + pad.height, width: t.width, height: 1); line.backgroundColor = over; line.isHidden = true; add(line)
        onHover = { line.isHidden = !$0; if gray { t.set(text, font, $0 ? over : rest) } }
    }
}

/// 字都是画上去的，读屏软件看不见。盖一块能念的，鼠标点得穿
public final class Voice: Box {
    public override init(_ frame: CGRect = .zero) { super.init(frame); setAccessibilityElement(true); setAccessibilityRole(.staticText) }
    override public func hitTest(_ point: NSPoint) -> NSView? { nil }
    /// 空的就不占一站
    public func read(_ all: String...) { let s = all.filter { !$0.isEmpty }.joined(separator: L("，")); isHidden = s.isEmpty; setAccessibilityValue(s) }
}
