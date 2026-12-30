import AppKit
import Core

// 停上去冒出来的小字，全软件只有这一种，不用系统的黄底提示。
// 只有图标的按钮：写它叫什么、按哪个键，停 0.15 秒出，刚看过一个、挪到隔壁的马上出。
// 看数的（每个核）：一停就出，可以是几行，数变了跟着变。
// 按下去、按键就收，挪开再回来才再出；滚动时跟着东西一起走掉，停了以后还在上面就再出。
// 停着不动时字换了、数刷新了，原地跟着换，不收起来重来。
// 说明卡：名字后面的问号用，能装折行的正文。摆在下面，点它不收，键盘走到也出，走开就收。

/// 说明卡里写什么：开头一段，下面一样一行，左边名字、右边做什么
public struct TipNote {
    /// isOff：现在没有的，名字灰一档
    public struct Row { let name, text: String, isOff: Bool; public init(_ name: String, _ text: String, isOff: Bool = false) { self.name = name; self.text = text; self.isOff = isOff } }
    let lead: String, rows: [Row]
    public init(_ lead: String, _ rows: [Row]) { self.lead = lead; self.rows = rows }
    /// 全文，给读屏软件念
    var words: String { ([lead] + rows.map { $0.name + L("：") + $0.text }).joined(separator: "\n") }
}

public extension NSView {
    /// 写一句，key 是按哪个键，浅一档。空的就是不要了
    func tip(_ text: String, key: String = "", ink: Ink) {
        guard !text.isEmpty else { spot = nil; return }
        let s = spot.flatMap { $0.isQuick || $0.isTold || $0.note != nil ? nil : $0 } ?? { let s = TipSpot(self, ink, isQuick: false) { nil }; spot = s; return s }(); s.write(text, key, ink)
    }
    /// 一停就出的几行。say 每秒问一遍，返回 nil 是没什么可说
    func tip(ink: Ink, quick say: @escaping () -> [[TextLine.Run]]?) { spot = TipSpot(self, ink, isQuick: true, say) }
    /// 停一会儿出说明卡
    func tip(_ note: TipNote, ink: Ink) { spot = TipSpot(self, ink, isQuick: false, note: note) { [[.init(note.words, Fonts.text(Size.note), ink.ink)]] } }
    /// 键盘走到了、离开了：走到就出，不用鼠标停着
    internal func tip(isHeld on: Bool) { guard let spot else { return }; spot.isHeld = on; if on { Tips.again(asked: spot) } else { Tips.leave(spot) } }
    /// 按了一下，要再看一遍：收掉了的重新出，正写着的不动
    internal func tipAgain() { if let spot { Tips.again(asked: spot) } }
    /// 画出来的一格，不是单独的视图（进程表里的）：停在哪一格由画它的自己说，不靠系统报“进来了、出去了”。空的是走了。
    /// isNew：刚停到这一格，要冒出来；不是的话只是字换了、格子挪了，出来了的跟着换，收起来的不再冒
    func tip(_ text: String, key: String = "", at place: CGRect, isNew: Bool, ink: Ink) {
        guard !text.isEmpty else { if let spot { Tips.leave(spot) }; return }
        let s = spot.flatMap { $0.isTold ? $0 : nil } ?? { let s = TipSpot(self, ink, isQuick: false, isTold: true) { nil }; spot = s; return s }()
        if isNew { Tips.leave(s) }; s.place = place; s.write(text, key, ink); if isNew { Tips.enter(s) }
    }
    /// 冒出来的那张小卡。给预览出图用
    var tipView: Box? { spot?.card }
    /// 现在会写什么，几行接起来
    var tipText: String? { spot?.say()?.map { $0.map(\.text).joined(separator: " ") }.joined(separator: "\n") }

    private var spot: TipSpot? {
        get { objc_getAssociatedObject(self, &TipSpot.key) as? TipSpot }
        set { spot?.drop(); objc_setAssociatedObject(self, &TipSpot.key, newValue, .OBJC_ASSOCIATION_RETAIN) }
    }
}

/// 一处能停的地方
final class TipSpot: NSObject {
    nonisolated(unsafe) static var key = 0
    weak var view: NSView?
    /// isTold：停没停在上面由画它的自己说，不用系统报
    let isQuick: Bool, isTold: Bool; private(set) var ink: Ink, say: () -> [[TextLine.Run]]?
    /// 视图里的哪一块，nil 是整个
    var place: CGRect?
    /// 出的是说明卡，不是一行字
    let note: TipNote?
    /// 键盘正停在上面
    var isHeld = false
    private var area: NSTrackingArea?, words: [String] = []
    init(_ v: NSView, _ ink: Ink, isQuick: Bool, isTold: Bool = false, note: TipNote? = nil, _ say: @escaping () -> [[TextLine.Run]]?) {
        view = v; self.ink = ink; self.isQuick = isQuick; self.isTold = isTold; self.note = note; self.say = say; super.init(); if isTold { return }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self); v.addTrackingArea(a); area = a
    }
    func drop() { if let area { view?.removeTrackingArea(area) }; Tips.leave(self) }
    /// 换成这一句。正写着的原地换
    func write(_ text: String, _ key: String, _ ink: Ink) {
        let new = [text, key, "\(ink.tone.hashValue)"]; guard new != words else { return }
        words = new; self.ink = ink
        say = { [[.init(text, Fonts.text(Size.note), ink.ink)] + (key.isEmpty ? [] : [.init(key, Fonts.text(Size.note), ink.ink2, gap: 8)])] }; Tips.again(self)
    }
    /// 现在要出的那张卡，没什么可说是 nil
    var card: Box? { note.map { NoteCard($0, ink) } ?? say().flatMap { $0.isEmpty ? nil : TipCard($0, ink) } }
    /// 在屏幕上的哪儿。窗口收起来了、藏着的是 nil
    var rect: CGRect? {
        guard let v = view, let w = v.window, w.isVisible || Tips.onTrial != nil, !v.isHiddenOrHasHiddenAncestor else { return nil }
        return w.convertToScreen(v.convert(place ?? v.bounds, to: nil))
    }
    // 不是 NSResponder，名字得照系统叫的写明，不然真鼠标停上来它收不到
    @objc(mouseEntered:) func mouseEntered(with e: NSEvent) { if view?.isUnderAsk != true { Tips.enter(self) } }
    @objc(mouseExited:) func mouseExited(with e: NSEvent) { if !isHeld { Tips.leave(self) } }
}

/// 同一时刻只有一个，窗口也只有一个
public enum Tips {
    /// 停多久才出
    static let delay = 0.15
    /// 测试用：不真的弹出来，写了什么、收了（nil）都告诉它。换一个就从头算，不记得刚看过别的
    static var onTrial: ((String?) -> Void)? { didSet { last = -1 } }
    /// 鼠标在屏幕上的哪儿
    static var mouse: () -> CGPoint = { NSEvent.mouseLocation }
    private static var aim: TipSpot?, muted: TipSpot?, timer: Timer?, last = -1.0, watch: Any?, roll: Any?, gone: Any?
    private(set) static var window: FloatingPanel?
    /// 冒出来了没有；瞄上时它在屏幕上的哪儿；瞄上以后滚过没有，上次滚是什么时候
    private static var isOut = false, at: CGRect?, isMoved = false, rolled = -1.0, isLooking = false
    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    fileprivate static func enter(_ s: TipSpot) {
        if s !== muted { muted = nil }; guard s !== aim, s !== muted else { return }
        hide(); aim = s; at = s.rect; wait(s.isQuick || now - last < 0.3 ? 0 : delay)
        // 还没冒出来就按下去的，也不再冒
        watch = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { e in if !keeps(e) { muted = aim; hide() }; return e }
        // 看东西挪没挪，不看滚轮：滚轮转了、到头了滚不动，东西没走，这句话也不该走
        roll = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: nil, queue: nil) { _ in MainActor.assumeIsolated { look() } }
        // 键盘停着的，换到别的软件去时没有“出去”这一说：窗口不收按键了就收，不能盖在别的软件上
        if s.note != nil { gone = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: s.view?.window, queue: nil) { _ in MainActor.assumeIsolated { hide() } } }
    }
    /// 说明卡：点问号自己、键盘停在问号上按空格和回车，都不收
    private static func keeps(_ e: NSEvent) -> Bool {
        guard let s = aim, s.note != nil else { return false }
        return e.type == .keyDown ? s.isHeld && [36, 49].contains(e.keyCode) : e.type == .leftMouseDown && s.rect?.contains(mouse()) == true
    }
    fileprivate static func again(asked s: TipSpot) { muted = nil; enter(s) }
    fileprivate static func leave(_ s: TipSpot) { if s === muted { muted = nil }; if s === aim { hide() } }
    /// 字换了，出来了的原地换
    fileprivate static func again(_ s: TipSpot) { if s === aim, isOut, !draw(s) { hide() } }
    /// 收起来
    public static func hide() {
        away(); aim = nil; isMoved = false; if let watch { NSEvent.removeMonitor(watch) }; watch = nil; if let roll { NotificationCenter.default.removeObserver(roll) }; roll = nil; if let gone { NotificationCenter.default.removeObserver(gone) }; gone = nil
    }
    private static func away() {
        timer?.invalidate(); timer = nil; guard isOut else { return }
        isOut = false; last = now; onTrial?(nil); window?.orderOut(nil); window?.contentView = nil
    }
    private static func wait(_ t: TimeInterval, repeats: Bool = false, _ then: @escaping @MainActor () -> Void = show) {
        timer?.invalidate(); timer = .scheduledTimer(withTimeInterval: t, repeats: repeats) { _ in MainActor.assumeIsolated { then() } }
    }
    /// 有东西滚了。名单刷新时自己也会滚一点、把停着的那行留在原处，等它摆完再看挪没挪
    private static func look() {
        rolled = now; guard !isLooking else { return }; isLooking = true
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated {
            isLooking = false; guard let s = aim, let r = s.rect, r != at else { return }
            at = r; isMoved = true; away(); wait(delay)
        } }
    }
    private static func show() {
        // 还在滚，等停稳
        let rest = delay - (now - rolled); if rest > 0.001 { return wait(rest) }
        // 滚走了：系统这时不一定报过“出去了”
        guard let s = aim, let r = s.rect, s.isTold || s.isHeld || !isMoved || r.contains(mouse()), draw(s) else { return hide() }
        // 数跟着变；底下的东西没了，它也收
        wait(1, repeats: true) { if let s = aim, s.rect == nil || s.isQuick && !draw(s) { hide() } }
    }
    private static func draw(_ s: TipSpot) -> Bool {
        guard let at = s.rect, let card = s.card else { return false }
        self.at = at; isOut = true; let p = lay(card, by: at, under: s.note != nil, in: (s.view?.window?.screen ?? NSScreen.main)?.frame ?? at)
        if let onTrial { onTrial(s.view?.tipText); return true }
        if !p.isVisible { p.orderFrontRegardless(); if !Motion.isOff { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.duration = Motion.fast; p.contentView?.layer?.add(a, forKey: "in") } }
        return true
    }
    /// 算好摆好，还没排到前面，测试查的就是这一步：窗口多大、在哪儿，卡片在里头哪儿。摆在 at 上面 6，顶上放不下就翻到下面，左右不出屏幕。
    /// 说明卡（under）反过来，摆在下面 8，底下放不下才翻上去，左边比问号往左 12
    private static func lay(_ card: Box, by at: CGRect, under: Bool, in room: CGRect) -> FloatingPanel {
        let size = card.frame.size, m = TipCard.margin
        var x = under ? at.minX - 12 : (at.midX - size.width / 2).rounded(), y = under ? at.minY - 8 - size.height : at.maxY + 6
        x = min(max(x, room.minX + 8), room.maxX - 8 - size.width); if under { if y < room.minY + 8 { y = at.maxY + 8 } } else if y + size.height > room.maxY - 8 { y = at.minY - 6 - size.height }
        let p = window ?? { let p = FloatingPanel(level: .init(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)); p.ignoresMouseEvents = true; window = p; return p }()
        // 先定窗口多大，再放东西：放进去的那一刻，系统会把它压成窗口当时的大小，头一次是 0，照着它定窗口就一直是 0
        let all = CGRect(x: x - m, y: y - m, width: size.width + m * 2, height: size.height + m * 2), holder = Box(all.width, all.height); holder.add(card, m, m); p.setFrame(all, display: false); p.contentView = holder; return p
    }
}

/// 那张小卡：一行的高 26，几行的上下各留 8
final class TipCard: Box {
    /// 四周留给影子的
    static let margin: CGFloat = 40
    init(_ lines: [[TextLine.Run]], _ ink: Ink) {
        let all = lines.map { TextLine($0) }, isOne = all.count == 1, step: CGFloat = 18, w = (all.map(\.width).max() ?? 0).rounded(.up) + 20
        super.init(CGRect(x: 0, y: 0, width: w, height: isOne ? 26 : CGFloat(all.count) * step + 13))
        let p = Plate(ink, ink.float, radius: 8, lift: .float, edge: ink.hair); p.frame = bounds; add(p)
        for (i, l) in all.enumerated() { add(l, 10, isOne ? 17 : 19 + CGFloat(i) * step) }
    }
}

/// 说明卡：宽 372，名字栏照最长的那个名字算，正文折行，卡片跟着长高。名字长到正文只剩不到 232 时，卡片放宽
final class NoteCard: Box {
    init(_ note: TipNote, _ ink: Ink) {
        let plain = Fonts.text(Size.note), bold = Fonts.text(Size.body, .semibold), pad: CGFloat = 16, step: CGFloat = 18
        let left = note.rows.map(\.name).column(bold, least: 0, gap: 16), w = max(372, ((pad * 2 + left + 232) / 2).rounded(.up) * 2)
        super.init(CGRect(x: 0, y: 0, width: w, height: 0)); let p = Plate(ink, ink.float, radius: 14, lift: .float, edge: ink.hair); add(p)
        var y = pad; func write(_ text: String, _ x: CGFloat) -> CGFloat { let all = text.wrapped(plain, w - pad - x); for (i, t) in all.enumerated() { add(TextLine(t, plain, ink.ink2), x, y + 13 + CGFloat(i) * step) }; return CGFloat(all.count) * step }
        y += write(note.lead, pad) + 2
        for r in note.rows { y += 10; add(TextLine(r.name, bold, r.isOff ? ink.ink2 : ink.ink), pad, y + 13); y += write(r.text, pad + left) }
        setFrameSize(NSSize(width: w, height: y + pad)); p.frame = bounds
    }
}
