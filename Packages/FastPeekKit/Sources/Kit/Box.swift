import AppKit
import Core

/// 不带默认动画的图层：数一秒变一次，系统默认的四分之一秒渐变会让字发虚
nonisolated open class Layer: CALayer { override open func action(forKey event: String) -> (any CAAction)? { nil } }
nonisolated public final class Shape: CAShapeLayer {
    override public func action(forKey event: String) -> (any CAAction)? { nil }
    public convenience init(fill: CGColor) { self.init(); fillColor = fill }
    public convenience init(stroke: CGColor, _ width: CGFloat) { self.init(); fillColor = nil; strokeColor = stroke; lineWidth = width }
}

/// 界面的一块。坐标从左上角算起，和定稿的网页一样。
/// 会动的东西写成 live { feed in … }，每秒叫一次；父块刷新时，里面的块跟着刷新。
open class Box: NSView {
    private var lives: [(Feed) -> Void] = []

    public init(_ frame: CGRect = .zero) {
        super.init(frame: frame)
        wantsLayer = true; layerContentsRedrawPolicy = .never; clipsToBounds = false
    }
    public convenience init(_ w: CGFloat, _ h: CGFloat) { self.init(CGRect(x: 0, y: 0, width: w, height: h)) }
    @available(*, unavailable) public required init?(coder: NSCoder) { fatalError() }

    override open var isFlipped: Bool { true }
    /// 不用先点一下把窗口点到前面
    override open func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @discardableResult public func add<V: NSView>(_ v: V, _ x: CGFloat, _ y: CGFloat) -> V { v.setFrameOrigin(NSPoint(x: x, y: y)); addSubview(v); return v }
    @discardableResult public func add<T: CALayer>(_ l: T) -> T { l.contentsScale = scale; layer!.addSublayer(l); return l }
    /// 一行字，写在这条基线上
    @discardableResult public func add(_ t: TextLine, _ x: CGFloat, _ baseline: CGFloat, _ anchor: TextLine.Anchor = .left) -> TextLine { t.contentsScale = scale; t.put(x, baseline, anchor); layer!.addSublayer(t); return t }

    public func live(_ f: @escaping (Feed) -> Void) { lives.append(f) }
    open func refresh(_ feed: Feed) { lives.forEach { $0(feed) }; for case let b as Box in subviews { b.refresh(feed) } }

    var scale: CGFloat { Box.forcedScale ?? window?.backingScaleFactor ?? 2 }
    /// 存图时定死按几倍画，不看是哪块屏幕
    public static var forcedScale: CGFloat?
    override open func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); if let l = layer { Box.rescale(l, scale) } }
    private static func rescale(_ l: CALayer, _ s: CGFloat) {
        for x in l.sublayers ?? [] where x.delegate == nil {
            // 直接放图片的图层不能重画，一重画就成了空的
            if x.contentsScale != s { x.contentsScale = s; if x.contents.map({ CFGetTypeID($0 as CFTypeRef) != CGImage.typeID }) ?? true { x.setNeedsDisplay() } }
            rescale(x, s)
        }
    }
}

/// 能点的一块。鼠标停上去、按下、键盘选中都在这里管
open class Press: Box {
    public var onPress: (() -> Void)?
    public var onHover: ((Bool) -> Void)?
    public private(set) var isOver = false
    /// 正按着
    public private(set) var isDown = false
    /// 鼠标停着时垫的底，往外扩多少、圆角多少
    private var back: Layer?
    private var shade: Layer?, shades: (over: Float, down: Float) = (0, 0)
    private var area: NSTrackingArea?

    /// 读屏软件念的名字
    public init(_ frame: CGRect, label: String, press: (() -> Void)? = nil) {
        super.init(frame); onPress = press
        // 不说能点，读屏软件就当它点不了
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(label); setAccessibilityEnabled(true)
    }
    public func hoverBack(_ color: CGColor, inset: CGFloat, radius: CGFloat) {
        let b = Layer(); b.backgroundColor = color; b.cornerRadius = radius; b.frame = bounds.insetBy(dx: inset, dy: inset); b.opacity = 0; b.zPosition = -1
        layer!.insertSublayer(b, at: 0); back = b
    }
    /// 停上去、按下时盖一层很淡的灰。先放底板、再叫它、再放字，灰才盖在底板上、垫在字下面
    @discardableResult public func shade(_ color: CGColor, radius: CGFloat, over: Float = 0.055, down: Float = 0.11) -> Layer {
        let b = Layer(); b.backgroundColor = color; b.cornerRadius = radius; b.frame = bounds; b.opacity = 0; add(b); shade?.removeFromSuperlayer(); shade = b; shades = (over, down); return b
    }
    private func paintShade() { if let shade { shade.frame = bounds; Motion.set(shade, "opacity", to: isDown ? shades.down : isOver ? shades.over : 0, isDown ? 0 : Motion.fast) } }
    override open func updateTrackingAreas() {
        super.updateTrackingAreas(); if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a
    }
    override open func mouseEntered(with event: NSEvent) { if !isUnderAsk { over(true) } }
    override open func mouseExited(with event: NSEvent) { over(false) }
    public func over(_ on: Bool) { guard on != isOver else { return }; isOver = on; if let back { Motion.set(back, "opacity", to: on ? 1 : 0, Motion.fast) }; paintShade(); onHover?(on) }
    /// 鼠标正按着的这一下，是连着点的第几下；没按着是 0。看按下的那一刻：按住久了再松开，系统把松开记成第 0 下
    public private(set) var clicks = 0
    override open func mouseDown(with event: NSEvent) { clicks = event.clickCount; press(true) }
    override open func mouseUp(with event: NSEvent) { press(false); defer { clicks = 0 }; if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress?() } }
    private func press(_ on: Bool) { isDown = on; paintShade(); onDown?(on) }
    /// 按下、松开
    public var onDown: ((Bool) -> Void)?
    // 变灰的那一组，鼠标点不到，键盘和读屏软件也不能替它点
    override open func accessibilityPerformPress() -> Bool { guard let onPress, !isDimmed else { return false }; onPress(); return true }
    /// 只有键盘走得到它。用鼠标点不把键盘抢过来，和系统的按钮一样：不然正打着字的框当场收掉，搜出来的那一行也跟着没了
    override open var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled && onPress != nil && !isDimmed && NSApp.currentEvent?.type != .leftMouseDown }
    /// 键盘走到了它、离开了它。平时看不见的按钮靠它露出来
    public var onFocus: ((Bool) -> Void)?
    override open func becomeFirstResponder() -> Bool { let ok = super.becomeFirstResponder(); if ok { onFocus?(true) }; return ok }
    override open func resignFirstResponder() -> Bool { let ok = super.resignFirstResponder(); if ok { onFocus?(false) }; return ok }
    override open func keyDown(with event: NSEvent) { if event.keyCode == 49 || event.keyCode == 36 { if !isDimmed { onPress?() } } else { super.keyDown(with: event) } }
    override open var focusRingMaskBounds: NSRect { bounds }
    override open func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill() }
}
