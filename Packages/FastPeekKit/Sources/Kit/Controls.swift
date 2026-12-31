import AppKit
import Core

// 开关、分段切换、滑杆，和关掉时整组变淡的框。尺寸照定稿的部件样板。
//
// 控件自己不改样子，只说“想改成什么”；改了设置以后，由页面叫 set 换成新的。这样画面永远和设置一致，拒绝一次改动也不用回滚。
// 系统设置里开了“键盘导航”，按 Tab 就能走到它们：空格是点，方向键在一排里换、挪滑杆。读屏软件认得出各是哪种控件、现在是什么。

/// 一组设置。关掉时变淡，点不动，键盘也走不到
open class SettingGroup: Box {
    public var isOff = false {
        didSet {
            guard isOff != oldValue else { return }
            alphaValue = isOff ? 0.4 : 1; mark()
            if isOff, let v = window?.firstResponder as? NSView, v.isDescendant(of: self) { window?.makeFirstResponder(nil) }
        }
    }
    override public func didAddSubview(_ v: NSView) { super.didAddSubview(v); mark() }
    /// 里面的每一样都说清楚能不能点，没说过的，在程序里问默认是“不能”。加进来一行会自己叫；往某一行里加了东西，要再叫一次
    public func mark() {
        func tell(_ v: NSView, _ on: Bool) { for s in v.subviews { if s.isAccessibilityElement() { s.setAccessibilityEnabled(on) }; tell(s, on) } }
        tell(self, !isDimmed)
    }
    override open func hitTest(_ point: NSPoint) -> NSView? { isOff ? nil : super.hitTest(point) }
}
extension NSView {
    /// 在关掉的一组里
    var isDimmed: Bool { sequence(first: self, next: \.superview).contains { ($0 as? SettingGroup)?.isOff == true } }
    /// 告诉读屏软件现在是什么
    func say(_ value: Int) { setAccessibilityValue(value); NSAccessibility.post(element: self, notification: .valueChanged) }
}

/// 开关，32×18。开着蓝、关着灰，钮靠哪边也看得出；系统开了“增强对比度”，关着的加一圈深边
public final class Switch: Press {
    private let ink: Ink, back = Layer(), knob = Layer()
    private var isOn: Bool
    public init(_ name: String, _ on: Bool, ink: Ink, change: @escaping (Bool) -> Void) {
        self.ink = ink; isOn = on
        super.init(CGRect(x: 0, y: 0, width: 32, height: 18), label: name)
        back.frame = bounds; back.cornerRadius = 9; back.masksToBounds = true; add(back)
        // 钮是 18×14 的圆头，影子不出槽
        knob.bounds = CGRect(x: 0, y: 0, width: 18, height: 14); knob.cornerRadius = 7; knob.backgroundColor = Ink.hex(0xFFFFFF); knob.position = CGPoint(x: 11, y: 9)
        knob.shadowColor = Ink.hex(0x111827); knob.shadowOpacity = 0.2; knob.shadowRadius = 2; knob.shadowOffset = CGSize(width: 0, height: 2); knob.shadowPath = CGPath(roundedRect: knob.bounds, cornerWidth: 7, cornerHeight: 7, transform: nil); back.addSublayer(knob)
        onPress = { [weak self] in if let self, !isDimmed { change(!isOn) } }
        setAccessibilityRole(.checkBox); setAccessibilitySubrole(.switch); show(0)
        onHover = { [weak self] _ in self?.show(Motion.fast) }; onDown = { [weak self] _ in self?.show(0) }
    }
    /// 停上去、按下时换的是槽的颜色，钮一直是白的。浅色里越按越深，深色里越按越亮
    private var fill: CGColor {
        let step = isDown ? 2 : isOver ? 1 : 0; if step == 0 { return isOn ? ink.go : ink.off }
        let all: [Int] = ink.isDark ? (isOn ? [0x3A7CE2, 0x4A89EA] : [0x545C65, 0x5E6770]) : (isOn ? [0x1F5EC0, 0x1B54AD] : [0xBBC2CA, 0xADB5BE]); return Ink.hex(all[step - 1])
    }
    public func set(_ on: Bool) { if on != isOn { isOn = on; show(Motion.move) } }
    private func show(_ seconds: Double) {
        Motion.set(back, "backgroundColor", to: fill, seconds); Motion.set(knob, "position.x", to: isOn ? 21 : 11, seconds); say(isOn ? 1 : 0)
        back.borderWidth = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast && !isOn ? 2 : 0; back.borderColor = ink.ink2
    }
    override public var acceptsFirstResponder: Bool { super.acceptsFirstResponder && !isDimmed }
    override public func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill() }
}

/// 换着看的一排，选一个，或者选几个。每段一样宽；选一个时白块滑过去，选几个时各亮各的。
/// 只用来“换着看”；设置里“几样选一样”用 Choice
public final class Segments: Box {
    /// 一排只有一个停得住 Tab：选一个的是选中的那个，选几个的是上次停的那个
    private final class Item: Press {
        let line = TextLine()
        var isOn = false, isStop = false, onArrow: ((Int) -> Void)?
        /// 排在第几个，和写着它的蓝圆圈。0 是没挑
        var place = 0, disc: Layer?, digit: TextLine?
        /// 挑满了，点不动
        var isShut = false
        override func accessibilityPerformPress() -> Bool { !isShut && super.accessibilityPerformPress() }
        override var acceptsFirstResponder: Bool { super.acceptsFirstResponder && isStop && !isDimmed }
        override func keyDown(with e: NSEvent) {
            switch e.keyCode { case 123, 126: onArrow?(-1); case 124, 125: onArrow?(1); default: super.keyDown(with: e) }
        }
    }
    private var items: [Item] = [], thumbs: [Plate] = [], on: Set<Int>?
    private let titles: [String], ink: Ink, many: Bool
    /// 圆圈 16，离字 6
    private static let disc: CGFloat = 22

    /// pad 是字左右各留多少，each 是一格定死多宽，整排比 limit 宽时收窄一点。says 是读屏软件念什么，格子里只放得下一个字时用。numbered 是前面要写第几个，用 set(order:) 选；占满 limit，有的字长就各照自己的宽。press 给的是点了第几个
    public init(_ name: String, _ titles: [String], pad: CGFloat = 12, each: CGFloat? = nil, says: [String] = [], limit: CGFloat = 640, many: Bool = false, numbered: Bool = false, ink: Ink, press: @escaping (Int) -> Void) {
        self.titles = titles; self.ink = ink; self.many = many; super.init(CGRect(x: 0, y: 0, width: 0, height: 28))
        let own = titles.map { ceil(TextLine($0, Fonts.text(Size.body, .medium), ink.ink).width) }, widest = own.max() ?? 0, n = CGFloat(titles.count), gap: CGFloat = many ? 2 : 0, room = limit - 4 - gap * (n - 1)
        let w = each ?? min((widest + pad * 2).rounded(.up), (room / n).rounded(.down)), needs = own.map { $0 + Self.disc + 8 }, isTight = numbered && needs.contains { $0 > w }, spare = max(0, (room - needs.reduce(0, +)) / n)
        let wides = isTight ? needs.map { ($0 + spare).rounded(.down) } : own.map { _ in w }; var x: CGFloat = 2
        setFrameSize(NSSize(width: wides.reduce(0, +) + gap * (n - 1) + 4, height: 28)); layer!.backgroundColor = ink.veil; layer!.cornerRadius = 8; clipsToBounds = false
        for i in 0..<(many ? titles.count : 1) { let t = Plate(ink, ink.thumb, radius: 6, lift: .control, edge: ink.hair); t.frame = CGRect(x: 2, y: 2, width: wides.indices.contains(i) ? wides[i] : w, height: 24); t.opacity = 0; add(t); thumbs.append(t) }
        for (i, t) in titles.enumerated() {
            let w = wides[i], b = add(Item(CGRect(x: 0, y: 0, width: w, height: 24), label: says.indices.contains(i) ? says[i] : t), x, 2); x += w + gap
            b.shade(ink.ink, radius: 6, over: 0, down: ink.isDark ? 0.14 : 0.1); b.add(b.line, w / 2, 17, .center); if many { thumbs[i].frame.origin.x = b.frame.minX }
            if numbered { let d = b.add(Layer()), s = b.add(TextLine(), 0, 0); d.frame = CGRect(x: 0, y: 4, width: 16, height: 16); d.cornerRadius = 8; d.backgroundColor = ink.go; b.disc = d; b.digit = s }
            b.onPress = { [weak b] in if let b, !b.isDimmed, !b.isShut { press(i) } }; b.onHover = { [weak self] _ in self?.paint(i) }
            b.onArrow = { [weak self] d in guard let self, self.titles.indices.contains(i + d) else { return }; if !many { press(i + d) }; focus(i + d) }
            b.setAccessibilityRole(many ? .checkBox : .radioButton); items.append(b)
        }
        items.first?.isStop = true; setAccessibilityElement(true); setAccessibilityRole(many ? .group : .radioGroup); setAccessibilityLabel(name); set([])
    }
    /// 挑了哪几个，照先后。挑够 most 个，没挑的变淡、点不动，停上去写为什么
    public func set(order: [Int], most: Int) {
        let isFull = order.count >= most, why = L("最多 %d 项", most)
        for (i, b) in items.enumerated() {
            b.place = (order.firstIndex(of: i) ?? -1) + 1; b.isShut = isFull && b.place == 0; b.alphaValue = b.isShut ? 0.4 : 1; b.tip(b.isShut ? why : "", ink: ink); b.setAccessibilityEnabled(!b.isShut)
            b.setAccessibilityLabel(titles[i] + (b.place > 0 ? L("，") + L("第 %d 项", b.place) : b.isShut ? L("，") + why : ""))
        }
        set(Set(order)); for i in items.indices { paint(i) }
    }
    public func set(_ on: Set<Int>) {
        guard on != self.on else { return }; let isFirst = self.on?.isEmpty != false; self.on = on
        for (i, b) in items.enumerated() { b.isOn = on.contains(i); b.say(b.isOn ? 1 : 0); paint(i); if !many, !on.isEmpty { b.isStop = b.isOn } }
        if many { for (i, t) in thumbs.enumerated() { Motion.set(t, "opacity", to: Float(on.contains(i) ? 1 : 0), Motion.move) } }
        else if let i = on.first, items.indices.contains(i) { thumbs[0].opacity = 1; Motion.set(thumbs[0], "position.x", to: items[i].frame.midX, isFirst ? 0 : Motion.move) } else { thumbs[0].opacity = 0 }
    }
    private func paint(_ i: Int) {
        let b = items[i], w = b.bounds.width, side: CGFloat = b.place > 0 ? Self.disc : 0; b.line.set(titles[i], Fonts.text(Size.body, .medium), b.isOn || b.isOver && !b.isShut ? ink.ink : ink.ink2, limit: w - 6 - side)
        guard let disc = b.disc, let digit = b.digit else { return }
        // 圆圈和字合起来在正中间
        let left = ((w - side - b.line.width) / 2).rounded(); disc.isHidden = side == 0; digit.isHidden = side == 0; disc.position = CGPoint(x: left + 8, y: 12); digit.set(String(b.place), Fonts.text(Size.note, .semibold), ink.on); digit.put(left + 8, 16.3, .center)
        if side > 0 { b.line.put(left + side, 17) } else { b.line.put(w / 2, 17, .center) }
    }
    private func focus(_ i: Int) { for (k, b) in items.enumerated() { b.isStop = k == i }; window?.makeFirstResponder(items[i]) }
}

/// 滑杆，一格一格走：名字、轨道、数。名字可以不写。轨道下面有一道小竖线，是一开始的位置
public final class Slider: Box {
    private let range: ClosedRange<Double>, step: Double, ink: Ink, change: (Double, Bool) -> Void
    private let run = Layer(), knob = Layer(), halo = Layer(), number = TextLine()
    private var value: Double, isHeld = false
    /// 轨道从哪开始、多宽。滑块 16 点宽，走到头时它的中心离两头各 8 点
    private let left: CGFloat, wide: CGFloat

    /// name 是写出来的，label 是读屏软件念的。mark 是一开始的数。step 是一格多少：长相里的数只取双数，所以不写就是 2。
    /// change 的第二个参数：还在拖是 false，松手、按键是 true
    public init(_ name: String = "", label: String, _ range: ClosedRange<Double>, mark: Double, step: Double = 2, width: CGFloat = 160, ink: Ink, change: @escaping (_ value: Double, _ done: Bool) -> Void) {
        let title = TextLine(name, Fonts.text(Size.note), ink.ink2)
        self.range = range; self.step = step; self.ink = ink; self.change = change; value = mark; left = name.isEmpty ? 0 : max(36, (title.width + 12).rounded()); wide = width
        super.init(CGRect(x: 0, y: 0, width: left + width + 32, height: 28))
        add(title, 0, 18); add(number, left + width + 12, 19)
        let line = add(Layer()), tick = add(Layer()); line.frame = CGRect(x: left, y: 12, width: width, height: 4); line.cornerRadius = 2; line.backgroundColor = ink.track
        run.anchorPoint = .zero; run.position = line.frame.origin; run.cornerRadius = 2; run.backgroundColor = ink.accent; add(run)
        tick.frame = CGRect(x: x(mark) - 1, y: 24, width: 2, height: 4); tick.backgroundColor = ink.tick2
        halo.bounds = CGRect(x: 0, y: 0, width: 24, height: 24); halo.cornerRadius = 12; halo.backgroundColor = ink.accentWash; halo.opacity = 0; add(halo)
        knob.bounds = CGRect(x: 0, y: 0, width: 16, height: 16); knob.cornerRadius = 8; knob.backgroundColor = Ink.hex(0xFFFFFF); add(knob)
        knob.shadowOpacity = 0.18; knob.shadowRadius = 2; knob.shadowOffset = CGSize(width: 0, height: 2); knob.shadowPath = CGPath(ellipseIn: knob.bounds, transform: nil)
        let edge = Shape(stroke: ink.isDark ? Ink.hex(0x000000, 0.3) : Ink.hex(0x111827, 0.12), 1); edge.path = CGPath(ellipseIn: knob.bounds.insetBy(dx: -0.5, dy: -0.5), transform: nil); knob.addSublayer(edge)
        for l in [knob, halo] { l.position.y = 14 }
        setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(label); setAccessibilityMinValue(range.lowerBound); setAccessibilityMaxValue(range.upperBound); show()
    }
    public func set(_ v: Double) { if v != value { value = v; show() } }
    private func x(_ v: Double) -> CGFloat { left + 8 + CGFloat((min(max(v, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound)) * (wide - 16) }
    private func show() {
        knob.position.x = x(value); halo.position.x = x(value); run.bounds = CGRect(x: 0, y: 0, width: x(value) - left, height: 4)
        number.set(String(Int(value.rounded())), Fonts.number(Size.row), ink.ink); say(Int(value.rounded()))
    }

    private func drag(_ e: NSEvent, done: Bool) {
        isHeld = !done; Motion.set(halo, "opacity", to: Float(done ? 0 : 1), Motion.fast)
        let f = (convert(e.locationInWindow, from: nil).x - left - 8) / (wide - 16)
        change(at((Double(min(1, max(0, f))) * (range.upperBound - range.lowerBound) / step).rounded()), done)
    }
    override public func mouseDown(with e: NSEvent) { drag(e, done: false) }
    override public func mouseDragged(with e: NSEvent) { drag(e, done: false) }
    override public func mouseUp(with e: NSEvent) { drag(e, done: true) }

    /// 第几格是多少，不出界
    private func at(_ n: Double) -> Double { min(range.upperBound, max(range.lowerBound, range.lowerBound + n * step)) }
    /// 往哪边走几格。存着的数不在格子上的，先落到那个方向最近的一格
    private func go(_ n: Double) { if !isDimmed { let now = (value - range.lowerBound) / step; change(at((n > 0 ? now.rounded(.down) : now.rounded(.up)) + n), true) } }
    override public var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled && !isDimmed }
    /// 左右键走一格，按着 ⇧ 走三格；Home、End 到头
    override public func keyDown(with e: NSEvent) {
        let n: Double = e.modifierFlags.contains(.shift) ? 3 : 1
        switch e.keyCode { case 123, 125: go(-n); case 124, 126: go(n); case 115: go(-.infinity); case 119: go(.infinity); default: super.keyDown(with: e) }
    }
    override public func accessibilityPerformIncrement() -> Bool { go(1); return true }
    override public func accessibilityPerformDecrement() -> Bool { go(-1); return true }
    override public var focusRingMaskBounds: NSRect { knob.frame }
    override public func drawFocusRingMask() { NSBezierPath(ovalIn: knob.frame).fill() }
}
