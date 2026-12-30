import AppKit
import Core

/// 一行字，由几截拼成，都站在同一条基线上：数用 DIN，单位小一号、浅一档，名字用系统字体。
/// 位置照基线定，不照行框定：put(x, 基线, 靠左 / 居中 / 靠右)。
nonisolated public final class TextLine: Layer {
    public enum Anchor: Sendable { case left, center, right }
    public struct Run {
        public var text: String
        public var font: NSFont
        public var color: CGColor
        /// 和前一截隔多远
        public var gap: CGFloat = 0
        /// 至少占多宽，靠右写：数在 9 和 10 之间跳时，后面的单位不跟着晃
        public var width: CGFloat = 0
        /// 最多占多宽，放不下就在末尾写省略号
        public var limit: CGFloat = .infinity
        public init(_ text: String, _ font: NSFont, _ color: CGColor, gap: CGFloat = 0, width: CGFloat = 0, limit: CGFloat = .infinity) { self.text = text; self.font = font; self.color = color; self.gap = gap; self.width = width; self.limit = limit }
        func same(as r: Run) -> Bool { text == r.text && font == r.font && color == r.color && gap == r.gap && width == r.width && limit == r.limit }
    }
    private var runs: [Run] = [], lines: [(line: CTLine, x: CGFloat)] = []
    private var ascent: CGFloat = 0, spot = CGPoint.zero, anchor = Anchor.left
    /// 这一行实际多宽
    public private(set) var width: CGFloat = 0
    /// 字形会伸出一点点，四周多留 2 点
    private let pad: CGFloat = 2

    public init(_ runs: [Run] = []) { super.init(); set(runs) }
    public convenience init(_ text: String, _ font: NSFont, _ color: CGColor, limit: CGFloat = .infinity) { self.init([Run(text, font, color, limit: limit)]) }
    override public init(layer: Any) { super.init(layer: layer) }
    @available(*, unavailable) public required init?(coder: NSCoder) { fatalError() }

    public func set(_ new: [Run]) {
        if new.count == runs.count, zip(new, runs).allSatisfy({ $0.same(as: $1) }) { return }
        runs = new; lines = []; var x: CGFloat = 0, up: CGFloat = 0, down: CGFloat = 0
        for r in new {
            let s = NSAttributedString(string: r.text, attributes: [.font: r.font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): r.color])
            var line = CTLineCreateWithAttributedString(s), w = CTLineGetTypographicBounds(line, nil, nil, nil)
            if w > r.limit, !r.text.isEmpty {
                // 窄得连省略号都放不下，就一个字都不写，免得压到别的东西上
                let dots = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: s.attributes(at: 0, effectiveRange: nil)))
                line = CTLineCreateTruncatedLine(line, r.limit, .end, dots) ?? CTLineCreateWithAttributedString(NSAttributedString()); w = CTLineGetTypographicBounds(line, nil, nil, nil)
            }
            x += r.gap; let room = max(w, r.width)
            if !r.text.isEmpty { lines.append((line, x + room - w)) }
            x += room; up = max(up, r.font.ascender); down = max(down, -r.font.descender)
        }
        width = x; ascent = ceil(up) + pad
        bounds.size = CGSize(width: ceil(x) + pad * 2, height: ascent + ceil(down) + pad)
        place(); setNeedsDisplay()
    }
    public func set(_ text: String, _ font: NSFont, _ color: CGColor, limit: CGFloat = .infinity) { set([Run(text, font, color, limit: limit)]) }
    public func put(_ x: CGFloat, _ baseline: CGFloat, _ a: Anchor = .left) { spot = CGPoint(x: x, y: baseline); anchor = a; place() }
    /// 换到另一种倍数的屏幕上，位置要重新取整，不然居中的字会落在半个像素上，看着发糊
    override public var contentsScale: CGFloat { didSet { if contentsScale != oldValue { place() } } }
    private func place() {
        let left = switch anchor { case .left: spot.x; case .center: spot.x - width / 2; case .right: spot.x - width }
        let k = max(1, contentsScale)
        anchorPoint = .zero; position = CGPoint(x: ((left - pad) * k).rounded() / k, y: ((spot.y - ascent) * k).rounded() / k)
    }
    override public func draw(in ctx: CGContext) {
        ctx.textMatrix = .identity; ctx.setShouldSmoothFonts(false)
        if contentsAreFlipped() { ctx.translateBy(x: 0, y: bounds.height); ctx.scaleBy(x: 1, y: -1) }
        for (line, x) in lines { ctx.textPosition = CGPoint(x: pad + x, y: bounds.height - ascent); CTLineDraw(line, ctx) }
    }
}

public extension [String] {
    /// 这些名字排成一列要多宽。中文照定稿是 least；英文长，就放宽到最长的那个再隔开 gap，后面的字才不会压上来
    func column(_ font: NSFont = Fonts.text(), least: CGFloat, gap: CGFloat = 12) -> CGFloat {
        Swift.max(least, ((map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0) + gap).rounded(.up))
    }
}

/// 一个数加它的单位，照定稿的写法拼
public extension Amount {
    /// size 是数的字号，unit 是单位的字号。digits 给了就按那么多位留宽
    func runs(_ size: CGFloat, _ color: CGColor, unit unitColor: CGColor, unitSize: CGFloat = Size.note, gap: CGFloat = 1.5, digits: CGFloat = 0, before: CGFloat = 0) -> [TextLine.Run] {
        if isWord { return [.init(number, Fonts.text(min(13, size), .semibold), color, gap: before)] }
        let font = Fonts.number(size), one = ("0" as NSString).size(withAttributes: [.font: font]).width
        let n = TextLine.Run(number, font, color, gap: before, width: digits * one)
        if unit.isEmpty { return [n] }
        // 度的圈和数一样大、一样深，紧挨着
        return [n, unit == "°" ? .init(unit, font, color, gap: -0.05 * size) : .init(unit, Fonts.number(unitSize), unitColor, gap: gap)]
    }
    /// 占几位：小数点算半位
    var digits: CGFloat { CGFloat(number.filter { $0 != "." }.count) + (number.contains(".") ? 0.5 : 0) }
}

/// 几点了。面板里和大窗口里的时钟页一个写法
public extension WorldClock {
    /// 17:42。12 小时制的“上午”“下午”跟在后面，小一号、浅一档
    static func runs(_ t: Date, _ z: TimeZone, _ s: HourStyle, seconds: Bool = false, size: CGFloat, _ ink: Ink) -> [TextLine.Run] {
        let a = amount(t, z, s, seconds: seconds), isBig = size > 20, n = TextLine.Run(a.number, Fonts.number(size), ink.ink)
        return a.unit.isEmpty ? [n] : [n, .init(a.unit, Fonts.text(isBig ? 18 : Size.note), ink.ink2, gap: isBig ? 6 : 4)]
    }
}

/// 会动的数。最近 10 秒里最长是几位，就一直留着那么宽，后面的单位不跟着晃；居中的不留，留了就偏到一边
public final class Number: Box {
    private let figure: Figure, size: CGFloat, ink: Ink, unitSize: CGFloat, line = TextLine()
    private var seen: [CGFloat] = []
    public var color: CGColor? { didSet { if let last { show(last) } } }
    private var last: Amount?
    private let anchor: TextLine.Anchor

    /// 放在这条基线上。unitGap 是单位和数隔多远
    public init(_ figure: Figure, size: CGFloat, ink: Ink, unitSize: CGFloat = Size.note, unitGap: CGFloat = 1.5, anchor: TextLine.Anchor = .left) {
        self.figure = figure; self.size = size; self.ink = ink; self.unitSize = unitSize; self.unitGap = unitGap; self.anchor = anchor
        super.init(.zero); add(line, 0, 0, anchor); live { [weak self] f in self?.take(f.now[figure]) }
    }
    private let unitGap: CGFloat
    public var width: CGFloat { line.width }
    private func take(_ a: Amount) { seen.append(a.digits); if seen.count > 10 { seen.removeFirst() }; show(a) }
    private func show(_ a: Amount) { last = a; line.set(a.runs(size, color ?? ink.ink, unit: ink.ink2, unitSize: unitSize, gap: unitGap, digits: anchor == .center ? 0 : seen.max() ?? 0)) }
}

/// 会变的话：“开始降速，风扇 1350 转”，有事时变橙变红
public final class Word: Box {
    private let line = TextLine()
    public init(size: CGFloat = Size.note, ink: Ink, color: CGColor? = nil, anchor: TextLine.Anchor = .left, limit: CGFloat = .infinity, _ say: @escaping (Feed) -> Remark) {
        super.init(.zero); add(line, 0, 0, anchor)
        live { [weak self] f in let r = say(f); self?.line.set(r.text, Fonts.text(size), r.level == .normal ? color ?? ink.ink2 : ink.text(r.level), limit: limit) }
    }
    public var width: CGFloat { line.width }
}
