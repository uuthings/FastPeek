import AppKit
import Core

/// 能打字的一格，高 28。每打一个字叫一次 onChange；回车或离开叫 onDone。
open class Entry: Box, NSTextFieldDelegate {
    public var onChange: ((String) -> Void)?, onDone: ((String) -> Void)?
    /// 上下键、回车和 Esc 归谁管，返回 true 是用掉了
    public var onKey: ((Key) -> Bool)?
    public enum Key { case up, down, enter, escape }
    /// 点进来了、离开了
    public var onFocus: ((Bool) -> Void)?
    private let field = Field(), hint = TextLine(), shown = TextLine(), unit = TextLine(), plate: Plate, halo = Shape(), ink: Ink, anchor: NSTextAlignment, font: NSFont, isPlain: Bool
    private var color: CGColor, isOver = false, area: NSTrackingArea?
    /// 正填着数，盯着鼠标点在哪，见 left(at:)
    private var watch: Any?
    /// 外面知道的是哪几个字；正由外面换字，不用再告诉它
    private var told = "", isWriting = false
    /// 字从哪开始、右边留多少
    private let left: CGFloat, right: CGFloat, base: CGFloat

    /// icon 是最左边的小图标。plain 是没有框、只垫一点灰的（单子里找东西那一格）。unit 写在最右边，浅一档。size 是数字的字号。trail 是右边另留多少，放别的按钮。asChoice 是能打字的下拉：字的粗细、从哪开始都和 Choice 一样
    public init(_ name: String, hint: String = "", icon: Glyph.Name? = nil, align: NSTextAlignment = .left, unit: String = "", number: Bool = false, size: CGFloat = Size.row, width: CGFloat, height: CGFloat = 28, trail: CGFloat = 0, plain: Bool = false, asChoice: Bool = false, ink: Ink) {
        self.ink = ink; anchor = align; color = ink.ink; font = number ? Fonts.number(size) : Fonts.text(Size.body, asChoice ? .medium : .regular); isPlain = plain
        plate = Plate(ink, plain ? ink.veil : ink.float, radius: plain ? 6 : 8, lift: plain ? .none : .control, edge: plain ? nil : ink.edge, inside: true); base = height / 2 + 5
        self.unit.set(unit, Fonts.text(Size.note), ink.ink2); left = asChoice ? 12 : icon == nil ? 8 : 28; right = 8 + trail + (unit.isEmpty ? 0 : ceil(self.unit.width) + 2)
        super.init(CGRect(x: 0, y: 0, width: width, height: height))
        halo.fillColor = nil; halo.lineWidth = 4; halo.strokeColor = ink.accentWash; halo.isHidden = true; add(halo); add(plate)
        if let icon { add(Glyph(icon, 14, 1.5, ink.ink2), 8, (height - 14) / 2) }
        add(self.hint); add(shown); if !unit.isEmpty { add(self.unit) }
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none; field.usesSingleLineMode = true; field.cell?.isScrollable = true
        field.font = font; field.textColor = NSColor(cgColor: ink.ink); field.alignment = align; field.setAccessibilityLabel(name)
        field.takesAll = number; field.delegate = self; field.onFocus = { [weak self] in self?.focused($0) }; addSubview(field); say(hint); lay()
        // 关窗、换页时系统会让这一格收尾，直接退出程序时不会，自己收
        NotificationCenter.default.addObserver(self, selector: #selector(quit), name: NSApplication.willTerminateNotification, object: nil)
    }
    @objc private func quit() { if isEditing { finish() } }
    /// 空着时写的
    public func say(_ hint: String) { self.hint.set(hint, Fonts.text(Size.body), ink.ink2); if field.accessibilityLabel()?.isEmpty != false { field.setAccessibilityLabel(hint) } }
    private func lay() {
        let w = bounds.width, h = bounds.height, high = ceil(font.ascender - font.descender) + 1; plate.frame = bounds
        halo.path = CGPath(roundedRect: bounds.insetBy(dx: -2, dy: -2), cornerWidth: 10, cornerHeight: 10, transform: nil)
        // 文本框自己在左右各留了 2 点；它的第一行基线在 ascender 那么高
        field.frame = CGRect(x: left - 2, y: (base - font.ascender).rounded(.down), width: max(0, w - left - right + 4), height: max(high, h - (base - font.ascender)))
        hint.put(left, base); unit.put(w - 8, base, .right); look()
    }
    override open func setFrameSize(_ s: NSSize) { let was = frame.size; super.setFrameSize(s); if s != was { lay() } }
    /// 正拼着、还没选定的也算在里面
    public var text: String {
        get { field.stringValue }
        set {
            isWriting = true; defer { isWriting = false; told = newValue; look() }
            // 正拼着的不要了，也跟输入法说一声；不说的话，系统会先把拼音当成选定的字
            if isSpelling { editor?.inputContext?.discardMarkedText() }
            if field.stringValue != newValue { field.stringValue = newValue }
        }
    }
    public var isEditing: Bool { field.currentEditor() != nil }
    /// 光标在第几个字前面。没在打字时是末尾
    public var caret: Int {
        get { editor?.selectedRange().location ?? text.utf16.count }
        set { editor?.setSelectedRange(NSRange(location: min(max(0, newValue), text.utf16.count), length: 0)) }
    }
    private var editor: NSTextView? { field.currentEditor() as? NSTextView }
    /// 输入法里拼着，还没选定
    private var isSpelling: Bool { editor?.hasMarkedText() == true }
    public var input: NSView { field }
    public func tint(_ c: CGColor) { color = c; field.textColor = NSColor(cgColor: c); look() }
    public func focus() { window?.makeFirstResponder(field) }
    public func selectAll() { field.currentEditor()?.selectAll(nil) }
    /// 放进几个字：正在打字就放在光标那儿，没在打就接在后面
    public func insert(_ s: String) {
        if let e = editor { e.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) } else { text += s; onDone?(text) }
    }
    /// 离开了这一格
    open func finish() { onDone?(text) }
    private func focused(_ on: Bool) {
        // 拼音没选定时系统不叫 controlTextDidChange，每拼一下只有“光标动了”这一声，占位字靠它让开、回来
        let center = NotificationCenter.default, name = NSTextView.didChangeSelectionNotification; center.removeObserver(self, name: name, object: nil)
        if on, let editor { center.addObserver(self, selector: #selector(spelled), name: name, object: editor) }
        halo.isHidden = !on || isPlain; edge(); follow(on); if !on { finish() }; onFocus?(on); look()
    }
    /// 填数的点到窗口别处就算填好。我们的按钮不抢键盘，空白处也不接，点了它们这一格自己不会知道，所以填着的时候盯着鼠标
    private func follow(_ on: Bool) {
        if let watch { NSEvent.removeMonitor(watch) }; watch = nil; guard on, field.takesAll else { return }
        watch = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in guard let self, e.window === window, left(at: e.locationInWindow) else { return e }; return nil }
    }
    /// 点在窗口的这一处：在格子外面就先收下填的数，再办点的那件事。收的时候要是问起话来，那儿已经换成了别的，这一下就只当是离开，返回 true 是不往下传
    func left(at p: NSPoint) -> Bool {
        guard let window, isEditing, !bounds.contains(convert(p, from: nil)) else { return false }
        func under() -> NSView? { window.contentView.flatMap { $0.hitTest($0.superview?.convert(p, from: nil) ?? p) } }
        let was = under(); window.makeFirstResponder(nil); return under() !== was
    }
    @objc private func spelled() {
        look(); guard isSpelling, text != told else { return }
        // 选中几个字再拼，又取消了：原来那几个字也没了，系统同样不说，等它弄完再看一眼
        RunLoop.main.perform(inModes: [.common]) { [weak self] in MainActor.assumeIsolated { self?.tell() } }
    }
    /// 字变了就告诉外面，没选定的先不算
    private func tell() { guard !isWriting, !isSpelling, text != told else { return }; told = text; onChange?(told) }
    /// 填得不对，框变红
    public var isBad = false { didSet { if isBad != oldValue { edge() } } }
    private func edge() {
        guard !isPlain else { return }; let on = !halo.isHidden
        plate.edge = isBad ? ink.hotFill : on ? ink.accent : isOver ? ink.edge2 : ink.edge; halo.strokeColor = isBad ? ink.hotWash : ink.accentWash
    }
    /// 不在打字时，字由我们自己画：系统的文本框画出来比别处的字粗一点
    private func look() {
        let typing = isEditing; hint.isHidden = !text.isEmpty; filled(!text.isEmpty); field.alphaValue = typing ? 1 : 0
        shown.isHidden = typing; shown.set(text, font, color, limit: max(0, bounds.width - left - right))
        switch anchor { case .center: shown.put((left + bounds.width - right) / 2, base, .center); case .right: shown.put(bounds.width - right, base, .right); default: shown.put(left, base) }
    }

    /// 里面有字了、空了。右头放着叉的跟着变
    func filled(_ on: Bool) {}

    public func controlTextDidChange(_ n: Notification) { look(); tell() }
    public func control(_ control: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        switch s {
        case #selector(NSResponder.insertNewline(_:)): if onKey?(.enter) != true { window?.makeFirstResponder(nil) }
        case #selector(NSResponder.cancelOperation(_:)): if onKey?(.escape) != true { window?.makeFirstResponder(nil) }
        case #selector(NSResponder.moveUp(_:)): return onKey?(.up) ?? false
        case #selector(NSResponder.moveDown(_:)): return onKey?(.down) ?? false
        default: return false
        }
        return true
    }
    // 点在旁边的空处也算点进去
    override open func mouseDown(with event: NSEvent) { focus() }
    override open func updateTrackingAreas() {
        super.updateTrackingAreas(); if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a
    }
    override open func mouseEntered(with e: NSEvent) { guard !isUnderAsk else { return }; isOver = true; edge() }
    override open func mouseExited(with e: NSEvent) { isOver = false; edge() }

    private final class Field: NSTextField {
        var onFocus: ((Bool) -> Void)?
        override func becomeFirstResponder() -> Bool { let ok = super.becomeFirstResponder(); if ok { onFocus?(true) }; return ok }
        override func textDidEndEditing(_ n: Notification) { super.textDidEndEditing(n); onFocus?(false) }
        /// 头一下点进来就全选，直接打就换掉；已经在打字的照旧。这一下由外面那一格接：让系统接到了，它松手以后还会再摆一次光标，把全选盖掉
        var takesAll = false
        override func hitTest(_ p: NSPoint) -> NSView? { takesAll && currentEditor() == nil ? nil : super.hitTest(p) }
    }
}

/// 填一个数，数靠右写，单位跟在后面。上下键加减 1；超出范围，离开时改回最近的能用的数
public final class NumberEntry: Entry {
    private let range: ClosedRange<Double>, change: (Double) -> Void
    public private(set) var value: Double
    /// 填过了头，改成了多少。要在下面写一句的接着它
    public var onBad: ((String) -> Void)?
    /// 上下键只改框里写的，离开这一格才算数。改小了会丢东西的用它：不能按一下问一次
    private let isLate: Bool
    public init(_ name: String, _ value: Double, _ range: ClosedRange<Double>, unit: String = "", width: CGFloat = 52, late: Bool = false, ink: Ink, change: @escaping (Double) -> Void) {
        self.range = range; self.change = change; self.value = value; isLate = late
        super.init(name, align: .right, unit: unit, number: true, width: width, ink: ink); write()
        onKey = { [weak self] in
            guard let self else { return false }
            switch $0 { case .up: step(1); case .down: step(-1); default: return false }
            return true
        }
    }
    public func set(_ v: Double) { value = v; if !isEditing { write() } }
    /// 填的不要了，退回 v，正填着也退
    public func back(to v: Double) { value = v; write() }
    private func show(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }
    private func write() { text = show(value) }
    private func fit(_ v: Double) -> Double { min(range.upperBound, max(range.lowerBound, v)) }
    private func step(_ d: Double) { let v = (Double(text) ?? value) + d; if isLate { text = show(fit(v)) } else { take(v); write() } }
    private func take(_ v: Double) { let n = fit(v); if n != value { value = n; change(n) } }
    override public func finish() {
        guard let v = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) else { return write() }
        take(v); onBad?(range.contains(v) ? "" : L("可填 %@ 至 %@，已改为 %@", show(range.lowerBound), show(range.upperBound), show(value))); write()
    }
}

/// 找东西的框，200 宽：打一个字就筛一次，有字时右头有个叉
public final class Search: Entry {
    /// 按了向下或回车：去表里选
    public var onDown: (() -> Void)?
    /// 空着的时候又按了 Esc：不搜了，回到表里
    public var onLeave: (() -> Void)?
    private let wipe: Press
    public init(_ hint: String, width: CGFloat = 200, ink: Ink) {
        wipe = Press(CGRect(x: 0, y: 0, width: 18, height: 18), label: L("清空搜索"))
        super.init(hint, hint: hint, icon: .search, width: width, trail: 18, ink: ink)
        input.setAccessibilitySubrole(.searchField); wipe.hoverBack(ink.veil, inset: 0, radius: 9); wipe.add(Glyph(.close, 12, 1.5, ink.ink2), 3, 3); add(wipe, width - 24, 5); wipe.tip(L("清空搜索"), key: "Esc", ink: ink)
        wipe.onPress = { [weak self] in self?.clear() }; wipe.isHidden = true
        onKey = { [weak self] in
            guard let self else { return false }
            switch $0 { case .escape: if !clear() { onLeave?() }; case .down, .enter: onDown?(); case .up: return false }
            return true
        }
    }
    override func filled(_ on: Bool) { wipe.isHidden = !on }
    @discardableResult public func clear() -> Bool { guard !text.isEmpty else { return false }; text = ""; onChange?(""); return true }
    override public func finish() {}
}
