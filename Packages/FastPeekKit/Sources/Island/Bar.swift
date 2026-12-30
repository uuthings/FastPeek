import AppKit
import Core
import Kit

/// 真的菜单栏。空白图标和小记号都是自己的，不要权限；拿掉它们、退出或者崩了，别人的图标都回原处。
/// 位置照窗口算：接着两块屏时，图标的窗口可能在另一块上，不过每块屏都从右边排起，离右边一样远
final class Bar: NSObject, Slots {
    /// 岛在哪块屏上
    var display: Display?
    /// 自己的菜单栏图标；给它换个先后
    var icon: () -> NSStatusBarButton? = { nil }, shift: ((Double) -> Void)?
    /// 空白图标挪了；自己的图标变宽变窄了，它左边的都跟着挪；菜单栏换了深浅
    var onMove: () -> Void = {}, onWide: () -> Void = {}, onTone: () -> Void = {}
    private var blank: NSStatusItem?, probes: [NSStatusItem] = []
    /// 空白图标排在哪个先后；它在菜单栏上露过面没有
    private var at: Double?, isShown = false
    /// 上面画着的箭头朝哪边、多宽。一样就不重画
    private var drawn: (isOpen: Bool, width: CGFloat)?
    private let store = UserDefaults.standard
    private static let room = "FastPeekRoom", mark = "FastPeekMark"
    private static func key(_ name: String) -> String { "NSStatusItem Preferred Position \(name)" }

    var folds: Bool { if #available(macOS 27, *) { true } else { false } }
    /// Bartender、Ice、Thaw、Hidden Bar、Vanilla
    private static let others: Set = ["com.surteesstudios.Bartender", "com.jordanbaird.Ice", "com.stonerl.Thaw", "com.dwarvesv.minimalbar", "net.matthewpalmer.Vanilla"]
    var isFree: Bool { !NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier.map(Bar.others.contains) ?? false } }
    var isHere: Bool { NSScreen.screens.count < 2 || !NSScreen.screensHaveSeparateSpaces || NSScreen.main?.id == display?.id }
    /// 菜单栏现在深不深。跟着壁纸走，不一定和系统一样，只有在上面露过面的图标答得对。一个都没有时，照上回看到的
    var isDark: Bool? { witness?.effectiveAppearance.isDark ?? seen }
    private var seen: Bool?, isMarkShown = false
    private var witness: NSStatusBarButton? { icon() ?? (isShown ? blank?.button : isMarkShown ? probes.first?.button : nil) }
    /// 自己没有图标露在菜单栏上
    var isBlind: Bool { witness == nil }

    private func place(_ w: NSWindow?) -> (left: Double, right: Double)? {
        // 还没摆上去的，停在屏幕最左边，高是 0
        guard let w, w.frame.height > 0, let d = display, let s = w.screen ?? NSScreen.main, w.frame.minX > s.frame.minX else { return nil }; let r = d.frame.width - (s.frame.maxX - w.frame.maxX); return (r - w.frame.width, r)
    }
    var plug: (left: Double, right: Double)? { place(blank?.button?.window) }
    var own: (left: Double, right: Double)? { place(icon()?.window) }
    func tow(_ number: Double) -> Bool { shift?(number); return shift != nil }
    var marks: (right: Double, isAway: Bool)? {
        let all = probes.compactMap { place($0.button?.window)?.right }; guard let a = all.first, all.count == probes.count else { return nil }; let away = all.count > 1 && abs(a - all[1]) < 1
        if !away, !isMarkShown { isMarkShown = true; listen(); onTone() }; return (a, away)
    }

    func mark(_ count: Int) {
        while probes.count < count { probes.append(make(Bar.mark + "\(probes.count)", Tuck.mark - 2 * Tuck.side, 9000 + Double(probes.count))) }
        if count == 0 { if let b = witness { seen = b.effectiveAppearance.isDark }; isMarkShown = false }
        while probes.count > count { stow(probes.removeLast()) }; listen()
    }
    func plug(_ number: Double?) {
        guard number != at else { return }; at = number
        if let number {
            // 藏一下再露面，系统才照新的数重排。藏的那一下会把数清掉，所以夹在中间写
            if let b = blank { b.isVisible = false; store.set(number, forKey: Bar.key(Bar.room)); b.isVisible = true } else { blank = make(Bar.room, 0, number) }
        } else if let b = blank { if isShown { seen = b.button?.effectiveAppearance.isDark }; stow(b); blank = nil; drawn = nil; isShown = false }
        listen()
    }
    /// 盯着菜单栏换不换深浅，自己的图标变不变宽，我们放的挪没挪。换过地方，窗口不一定还是那一个，所以每回对一遍
    func listen() {
        if witness !== asked { asked = witness; tone = asked?.observe(\.effectiveAppearance) { [weak self] _, _ in MainActor.assumeIsolated { self?.onTone() } } }
        watch(icon()?.window, &mine, [NSWindow.didResizeNotification], #selector(widened)); let moves = [NSWindow.didMoveNotification, NSWindow.didResizeNotification]
        watch(blank?.button?.window, &ours, moves, #selector(shifted)); watch(probes.first?.button?.window, &his, moves, #selector(shifted))
    }
    private weak var asked: NSStatusBarButton?, mine: NSWindow?, ours: NSWindow?, his: NSWindow?
    private var tone: NSKeyValueObservation?
    private func watch(_ w: NSWindow?, _ was: inout NSWindow?, _ names: [Notification.Name], _ run: Selector) {
        guard w !== was else { return }; let c = NotificationCenter.default; if let was { for n in names { c.removeObserver(self, name: n, object: was) } }; was = w; if let w { for n in names { c.addObserver(self, selector: run, name: n, object: w) } }
    }
    @objc private func widened() { onWide() }
    /// 拿掉的不拆，藏着，下回再用。macOS 27 上拆掉一个，系统还留着它的窗口：多占 60 KB，以后每画一下都多发一条消息。
    /// 每有软件打开、退出都要放一回小记号，拆一天就攒几百个，见 docs/03
    private var spare: [String: NSStatusItem] = [:]
    private func stow(_ i: NSStatusItem) { i.isVisible = false; i.button?.image = nil; spare[i.autosaveName] = i }
    /// 先写好排在哪再露面。没写过的，别的图标一换地方，它会从最左边跳到最右边；藏的那一下会把数清掉，所以再用时也要重写
    private func make(_ name: String, _ length: CGFloat, _ number: Double) -> NSStatusItem {
        let old = spare.removeValue(forKey: name); store.set(number, forKey: Bar.key(name)); let i = old ?? NSStatusBar.system.statusItem(withLength: length); i.autosaveName = name; i.length = length; i.isVisible = true
        if let b = i.button { b.title = ""; b.imagePosition = .imageOnly; b.imageScaling = .scaleNone; (b.cell as? NSButtonCell)?.highlightsBy = []; b.setAccessibilityElement(false) }; return i
    }
    @objc private func shifted() { NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(settled), object: nil); perform(#selector(settled), with: nil, afterDelay: 0.06) }
    @objc private func settled() { onMove() }

    func stretch(_ length: Double, isOpen: Bool?) {
        guard let b = blank else { return }; if !folds || length <= Tuck.cell { isShown = true }; let new = isOpen.map { (isOpen: $0, width: folds ? 20 : CGFloat(length)) }
        if new?.isOpen != drawn?.isOpen || new?.width != drawn?.width { drawn = new; b.button?.image = new.map { Bar.arrow(isOpen: $0.isOpen, width: $0.width, atRight: !folds) } }; if b.length != length { b.length = length }
    }
    /// 双箭头，照系统的样子和位置：两道，线粗 1.5。收着朝左，开着掉头。更早的系统上画在撑宽的空白图标右头
    static func arrow(isOpen: Bool, width: CGFloat, atRight: Bool) -> NSImage {
        let i = NSImage(size: NSSize(width: max(width, 20), height: 18), flipped: true) { r in
            // 尖和尾，连线粗一共 11.85 宽
            let p = NSBezierPath(), x = (atRight ? r.width - 20 : 0) + Tuck.cell - Tuck.side - Tuck.glyph.upperBound - 1; p.lineWidth = 1.5; p.lineCapStyle = .round; p.lineJoinStyle = .round
            for o in [6.5, 12.1] { let u = [o, o - 4.75, o].map { x + (isOpen ? 13.85 - $0 : $0) }; p.move(to: NSPoint(x: u[0], y: 4)); p.line(to: NSPoint(x: u[1], y: 9)); p.line(to: NSPoint(x: u[2], y: 14)) }
            NSColor.black.setStroke(); p.stroke(); return true
        }
        i.isTemplate = true; return i
    }

    /// macOS 26 和更早，每个图标在窗口列表里各是一扇小窗口。27 上只有整条菜单栏一扇，问不到
    func isClear(_ r: ClosedRange<Double>) -> Bool {
        guard !folds, let s = blank?.button?.window?.screen, let d = display else { return true }; let shift = s.frame.maxX - d.frame.width, me = getpid()
        return !Bar.windows(25).contains { w in w.pid != me && w.frame.height < 45 && r.contains(w.frame.minX - shift) && r.contains(w.frame.maxX - shift) }
    }
    /// 露在屏幕上的、放在这一层的窗口。位置、层级、归谁都不要权限
    static func windows(_ level: Int) -> [(id: Int, pid: Int32, frame: CGRect)] {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == level, let id = w[kCGWindowNumber as String] as? Int, let pid = w[kCGWindowOwnerPID as String] as? Int32, let r = (w[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return nil }; return (id, pid, r)
        }
    }
    /// 上回试出来的先后
    var number: Double? { get { store.object(forKey: "islandRoom") as? Double } set { store.set(newValue, forKey: "islandRoom") } }
}
