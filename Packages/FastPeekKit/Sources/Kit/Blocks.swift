import AppKit
import Core

// 摆东西的几样：卡片、选择卡、徽标、提示条、空状态。尺寸照定稿的部件样板。

/// 卡片：一件事一张，白底、圆角 14、内距 16。里面靠留白分开，不再垫底色
open class Card: Box {
    public static let pad: CGFloat = 16
    public let ink: Ink
    private let plate: Plate
    /// 里面能用多宽
    public var room: CGFloat { bounds.width - Card.pad * 2 }

    public init(_ frame: CGRect = .zero, ink: Ink) {
        self.ink = ink; plate = Plate(ink, ink.paper, radius: 14, lift: .card, edge: ink.hair); super.init(frame); add(plate); plate.frame = bounds
    }
    override open func setFrameSize(_ s: NSSize) { super.setFrameSize(s); plate.frame = bounds }
    /// 头上那一行，高 20：名字、挨着它的一句说明，右头再放一样。内容从 48 开始
    @discardableResult public func head(_ title: String, _ note: String = "", right: NSView? = nil) -> (title: TextLine, note: TextLine) {
        let t = add(TextLine(title, Fonts.text(Size.body, .semibold), ink.ink), Card.pad, 31), n = add(TextLine(note, Fonts.text(Size.note), ink.ink2), Card.pad + ceil(t.width) + 8, 31)
        if let right { add(right, bounds.width - Card.pad - right.frame.width, 26 - (right.frame.height / 2).rounded()) }
        return (t, n)
    }
    public static let top: CGFloat = 48
}

/// 选择卡：上面一块图铺到边，下面名字、一句说明和勾。选中的描一圈蓝。
/// 只能选一样的，勾是圆的；能勾几样的（many），勾是方的
open class Tile: Press {
    private let ink: Ink, plate: Plate, ring = Layer(), tick = Layer(), sign: Glyph, name = TextLine(), note: [TextLine], hasTick: Bool
    /// 放图的地方：铺到上、左、右三条边，圆角已经裁好
    public let picture = Box()
    public static let radius: CGFloat = 14

    /// high 是图多高。说明写不下就折成几行，高由 lines 定
    public init(_ title: String, _ words: String, width: CGFloat, picture high: CGFloat, lines: Int = 1, many: Bool = false, tick hasTick: Bool = true, ink: Ink, press: (() -> Void)? = nil) {
        self.ink = ink; self.hasTick = hasTick; plate = Plate(ink, ink.paper, radius: Tile.radius, lift: .none, edge: ink.edge); sign = Glyph(.check, 12, 1.8, ink.on)
        note = (0..<(words.isEmpty ? 0 : lines)).map { _ in TextLine() }
        super.init(CGRect(x: 0, y: 0, width: width, height: high + 41 + (words.isEmpty ? 0 : 2 + CGFloat(lines) * 17)), label: title, press: press)
        plate.frame = bounds; add(plate); shade(ink.ink, radius: Tile.radius, over: 0.03, down: 0.06)
        picture.frame = CGRect(x: 0, y: 0, width: width, height: high); addSubview(picture); picture.layer!.cornerRadius = Tile.radius; picture.layer!.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]; picture.layer!.masksToBounds = true
        add(name, 12, high + 24); for (i, l) in note.enumerated() { add(l, 12, high + 43 + CGFloat(i) * 17) }
        if hasTick {
            tick.frame = CGRect(x: width - 28, y: high + 11, width: 16, height: 16); tick.cornerRadius = many ? 4 : 8; add(tick); add(sign, width - 26, high + 13)
        }
        ring.frame = bounds.insetBy(dx: -1, dy: -1); ring.cornerRadius = Tile.radius + 1; ring.borderWidth = 2; ring.borderColor = ink.accent; ring.opacity = 0; ring.zPosition = 1; add(ring)
        setAccessibilityRole(many ? .checkBox : .radioButton); onHover = { [weak self] _ in self?.paint() }; say(title, words); paint()
    }
    public func say(_ title: String, _ words: String) {
        let w = bounds.width - 24; setAccessibilityLabel(title); setAccessibilityHelp(words)
        name.set(title, Fonts.text(Size.body, .medium), ink.ink, limit: hasTick ? w - 24 : w)
        for (l, t) in zip(note, words.folded(Fonts.text(Size.note), w, lines: note.count)) { l.set(t, Fonts.text(Size.note), ink.ink2, limit: w) }
    }
    public var isOn = false { didSet { if isOn != oldValue { paint() }; say(isOn ? 1 : 0) } }
    private func paint() {
        plate.edge = isOver ? ink.edge2 : ink.edge; Motion.set(ring, "opacity", to: Float(isOn ? 1 : 0), Motion.move)
        tick.backgroundColor = isOn ? ink.go : nil; tick.borderWidth = isOn ? 0 : 1; tick.borderColor = ink.tick2; sign.isHidden = !isOn
    }
}

public extension String {
    /// 折成几行，一行最宽 width；中文哪儿都能断，英文在空格断。最后一行放不下的由写的那边截
    func folded(_ font: NSFont, _ width: CGFloat, lines: Int) -> [String] {
        guard lines > 0 else { return [] }
        let all = NSAttributedString(string: self, attributes: [.font: font]), setter = CTTypesetterCreateWithAttributedString(all), end = all.length; var at = 0, out: [String] = []
        while at < end, out.count < lines {
            let n = out.count == lines - 1 ? end - at : max(1, CTTypesetterSuggestLineBreak(setter, at, width))
            out.append(all.attributedSubstring(from: NSRange(location: at, length: n)).string.trimmingCharacters(in: .whitespaces)); at += n
        }
        return out + Array(repeating: "", count: lines - out.count)
    }
    /// 照宽度折成几行，要几行就几行。自己写了换行的，在那儿也断开
    func wrapped(_ font: NSFont, _ width: CGFloat) -> [String] {
        split(separator: "\n").flatMap { p -> [String] in
            let all = NSAttributedString(string: String(p), attributes: [.font: font]), setter = CTTypesetterCreateWithAttributedString(all); var at = 0, out: [String] = []
            while at < all.length { let n = max(1, CTTypesetterSuggestLineBreak(setter, at, width)); out.append(all.attributedSubstring(from: NSRange(location: at, length: n)).string.trimmingCharacters(in: .whitespaces)); at += n }
            return out
        }
    }
}

/// 徽标：说一个词，不能点
public final class Tag: Box {
    public enum Tint { case plain, blue, warn, hot }
    private let ink: Ink, line = TextLine(), isMini: Bool
    /// mini 跟在弹窗里 13 的字后面，高 18、字 10。只给更新日志用，只有灰的和蓝的
    public init(_ text: String, _ tint: Tint = .plain, mini: Bool = false, ink: Ink) {
        self.ink = ink; isMini = mini; super.init(CGRect(x: 0, y: 0, width: 0, height: mini ? 18 : 20)); layer!.cornerRadius = mini ? 6 : 10; add(line, mini ? 6 : 8, mini ? 12.5 : 14); set(text, tint)
    }
    public func set(_ text: String, _ tint: Tint = .plain) {
        let (back, color): (CGColor, CGColor) = switch tint { case .plain: (ink.veil, isMini ? ink.tagText : ink.ink2); case .blue: (ink.accentWash, isMini ? ink.tagBlue : ink.accentText); case .warn: (ink.warnWash, ink.warn); case .hot: (ink.hotWash, ink.hot) }
        line.set(text, Fonts.text(isMini ? Size.mini : Size.note, .medium), color); layer!.backgroundColor = back; setFrameSize(NSSize(width: ceil(line.width) + (isMini ? 12 : 16), height: bounds.height))
    }
}

/// 提示条：一直留着，直到你处理。左边图标和话，右边按钮。高 40，放不下时按钮换到下一行
public final class Notice: Box {
    public enum Tint { case plain, blue }
    private let buttons: [NSView]
    public init(_ text: String, _ note: String = "", icon: Glyph.Name? = nil, _ tint: Tint = .plain, width: CGFloat, ink: Ink, buttons: [NSView] = []) {
        self.buttons = buttons; let lead: CGFloat = icon == nil ? 12 : 38, right = buttons.reduce(0) { $0 + $1.frame.width } + CGFloat(max(0, buttons.count - 1)) * 4
        let t = TextLine(text, Fonts.text(Size.body), ink.ink), n = TextLine(note, Fonts.text(Size.note), ink.ink2), need = lead + t.width + (note.isEmpty ? 0 : n.width + 6), isTight = need + 8 + right + 8 > width && !buttons.isEmpty
        super.init(CGRect(x: 0, y: 0, width: width, height: isTight ? 72 : 40))
        layer!.cornerRadius = 8; layer!.backgroundColor = tint == .blue ? ink.accentWash : ink.veil
        if let icon { add(Glyph(icon, 18, 1.5, tint == .blue ? ink.accentText : ink.ink), 12, 11) }
        let limit = isTight ? width - lead - 12 : width - lead - right - 16
        t.set(text, Fonts.text(Size.body), ink.ink, limit: limit); add(t, lead, 25)
        if !note.isEmpty { n.set(note, Fonts.text(Size.note), ink.ink2, limit: max(0, limit - t.width - 6)); add(n, lead + t.width + 6, 25) }
        var x = width - 8; for b in buttons.reversed() { x -= b.frame.width; add(b, x, (isTight ? 54 : 20) - (b.frame.height / 2).rounded()); x -= 4 }
        add(Voice(CGRect(x: 0, y: 0, width: max(0, width - right - 16), height: 40)), 0, 0).read(text, note)
    }
}

/// 空状态：为什么空着、能做什么
public final class Empty: Box {
    public init(_ title: String, _ note: String = "", icon: Glyph.Name? = nil, button: NSView? = nil, width: CGFloat, ink: Ink) {
        super.init(.zero); var y: CGFloat = 16; let mid = width / 2
        if let icon { add(Glyph(icon, 24, 1.5, ink.tick2), mid - 12, y); y += 32 }
        add(TextLine(title, Fonts.text(Size.body, .medium), ink.ink), mid, y + 14, .center); y += note.isEmpty ? 19 : 21
        for l in note.folded(Fonts.text(Size.note), min(360, width - 32), lines: note.isEmpty ? 0 : max(1, Int((TextLine(note, Fonts.text(Size.note), ink.ink2).width / min(360, width - 32)).rounded(.up)))) { add(TextLine(l, Fonts.text(Size.note), ink.ink2), mid, y + 13, .center); y += 17 }
        if let button { y += 14; add(button, (mid - button.frame.width / 2).rounded(), y); y += button.frame.height }
        setFrameSize(NSSize(width: width, height: y + 16)); add(Voice(bounds), 0, 0).read(title, note)
    }
}

/// 数到之前先占着位置的几条灰，一明一暗
public final class Bones: Box {
    /// 每一条摆在哪、多宽、多高
    public init(_ bars: [CGRect], ink: Ink) {
        super.init(bars.reduce(CGRect.null) { $0.union($1) })
        for b in bars { let l = Layer(); l.backgroundColor = ink.track; l.cornerRadius = min(6, b.height / 2); l.frame = b.offsetBy(dx: -frame.minX, dy: -frame.minY); add(l) }
        guard !Motion.isOff else { return }
        let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 1; a.toValue = 0.5; a.duration = 1; a.autoreverses = true; a.repeatCount = .infinity; a.timingFunction = .init(name: .easeInEaseOut); layer!.add(a, forKey: "breathe")
    }
}
