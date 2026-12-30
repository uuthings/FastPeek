import AppKit
import Core

/// 接着的一块屏幕：在哪、多大，菜单栏、刘海、程序坞各占哪儿
struct Display {
    /// 屏幕的编号，拔了再插、重启以后都不变。设置里照它记每块屏停在哪
    let id: String
    /// 系统的屏幕坐标：从主屏左下角算起，y 朝上
    let frame: CGRect
    let field: Field
    let screen: NSScreen

    /// 换成从这块屏左上角算起，y 朝下
    func local(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - frame.minX, y: frame.maxY - p.y) }
    /// 这个点在不在这块屏上。鼠标顶到最上面时正好等于屏幕的上沿，也算
    func holds(_ p: CGPoint) -> Bool { p.x >= frame.minX && p.x < frame.maxX && p.y >= frame.minY && p.y <= frame.maxY }
    func global(_ r: CGRect) -> CGRect { CGRect(x: frame.minX + r.minX, y: frame.maxY - r.maxY, width: r.width, height: r.height) }

    /// 现在接着的几块，主屏排第一
    static func all() -> [Display] { NSScreen.screens.map(Display.init) }
}

extension Display {
    init(_ s: NSScreen) {
        let f = s.frame, v = s.visibleFrame, top = s.safeAreaInsets.top
        var notch: CGRect?
        if top > 0, let a = s.auxiliaryTopLeftArea, let b = s.auxiliaryTopRightArea {
            // 刘海两边常停在半个点上（开发机是 771.5 到 956.5），往外取整，两边一样宽
            let l = (a.maxX - f.minX).rounded(.down), r = (b.minX - f.minX).rounded(.up); notch = CGRect(x: l, y: 0, width: r - l, height: top)
        }
        self.init(id: s.id, frame: f, field: Field(size: f.size, notch: notch, menu: max(f.maxY - v.maxY, top), dock: Display.dock(f, v)), screen: s)
    }

    /// 可用的地方比屏幕少了一截的那条边上有程序坞；设了自动隐藏的只少几个点，不算。
    /// 它沿着边从哪到哪系统不说，只好拿点去问那儿是不是它的窗口，两头各夹几次
    private static func dock(_ f: CGRect, _ v: CGRect) -> Field.Dock? {
        guard let (e, depth) = ([(.bottom, v.minY - f.minY), (.left, v.minX - f.minX), (.right, f.maxX - v.maxX)] as [(Edge, Double)]).first(where: { $0.1 > 4 }) else { return nil }
        let all = e.isSide ? f.height : f.width, pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
        func hit(_ u: Double) -> Bool {
            let p = switch e { case .left: CGPoint(x: f.minX + depth / 2, y: f.maxY - u); case .right: CGPoint(x: f.maxX - depth / 2, y: f.maxY - u); default: CGPoint(x: f.minX + u, y: f.minY + depth / 2) }
            var n = 0
            // 盖在程序坞上面的窗口（岛、球、别的浮窗）先跳过
            for _ in 0..<8 {
                n = NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: n)
                guard n > 0, let w = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(n)) as? [[String: Any]])?.first, let level = w[kCGWindowLayer as String] as? Int else { return false }
                if level <= Int(CGWindowLevelForKey(.dockWindow)) { return w[kCGWindowOwnerPID as String] as? Int32 == pid }
            }
            return false
        }
        // 问不出来就当整条边都是它的
        guard hit(all / 2) else { return .init(edge: e, span: 0...all, depth: depth) }
        func end(_ out: Double) -> Double { var i = all / 2, o = out; while abs(i - o) > 2 { let m = (i + o) / 2; if hit(m) { i = m } else { o = m } }; return i }
        return .init(edge: e, span: end(0)...end(all), depth: depth)
    }

    /// 有软件不走系统的全屏、自己铺满了这块屏（有些播放器、游戏、放映）：
    /// 最前面的软件把菜单栏和程序坞都收了，又有一扇窗盖住整块屏。只看窗口大小不行：没有菜单栏的屏上，放到最大的普通窗口也是整块。
    /// 走系统全屏的不归这里，见 Shelf.full。o 是系统现在收没收菜单栏和程序坞
    func isCovered(_ o: NSApplication.PresentationOptions) -> Bool {
        guard !o.contains(.fullScreen), !o.isDisjoint(with: [.hideMenuBar, .autoHideMenuBar]), !o.isDisjoint(with: [.hideDock, .autoHideDock]), let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid() else { return false }
        // 窗口列表里的坐标从主屏左上角算起
        let top = NSScreen.screens.first?.frame.maxY ?? 0, mine = CGRect(x: frame.minX, y: top - frame.maxY + (field.notch?.height ?? 0), width: frame.width, height: frame.height - (field.notch?.height ?? 0)).insetBy(dx: 2, dy: 2)
        return (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).contains { w in
            w[kCGWindowOwnerPID as String] as? Int32 == pid && (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?.contains(mine) == true
        }
    }
}
