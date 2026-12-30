import AppKit
import Core
import Kit

/// 面板摆在哪。从哪点开就挨着哪：从菜单栏图标、顶边的岛点开就往下掉，岛在底下或两侧、还有球，都贴着它；不出屏。
/// 里面从屏幕左上角算起，和定稿一样；进来的、出去的都是系统的屏幕坐标，y 朝上。
enum Placing {
    /// 离菜单栏多远；离屏幕边、离岛和球多远
    static let gap: CGFloat = 8, side: CGFloat = 10

    /// bar 是这块屏的菜单栏多高；avoid 是岛和球占着的地方。keep 是已经摆在左边多少：开着时只换了页、高了一截，左右就不动，图标上的数多一位少一位，面板不跟着挪
    static func frame(height: CGFloat, at anchor: CGRect, _ edge: Settings.Edge, keeping keep: CGFloat? = nil, on screen: CGRect, bar: CGFloat, avoid: [CGRect] = []) -> CGRect {
        let w = PanelPage.width, top = bar + gap, h = min(height, screen.height - top - side).rounded()
        func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX - screen.minX, y: screen.maxY - r.maxY, width: r.width, height: r.height) }
        let a = flip(anchor)
        var x = keep.map { $0 - screen.minX } ?? { switch edge { case .left: a.maxX + side; case .right: a.minX - w - side; case .top, .bottom: a.midX - w / 2 } }()
        var y = switch edge { case .left, .right: a.midY - h / 2; case .top: top; case .bottom: a.maxY - h }
        x = min(max(x, side), max(side, screen.width - w - side)); y = min(max(y, top), max(top, screen.height - h - side))
        // 贴在左右两侧的正好在旁边，就往里让。贴上下两边的不用管，被盖住时它们自己先藏起来
        for r in avoid where screen.intersects(r) && !r.intersects(anchor) {
            let r = flip(r); guard r.minX <= 1 || r.maxX >= screen.width - 1 else { continue }
            if y < r.maxY, y + h > r.minY, x < r.maxX + gap, x + w > r.minX - gap { x = r.minX > 1 ? r.minX - w - side : r.maxX + side }
        }
        return CGRect(x: screen.minX + max(side, x).rounded(), y: screen.maxY - y.rounded() - h, width: w, height: h)
    }
}

extension NSScreen {
    /// 菜单栏多高。设了自动隐藏时系统给的是 0，按刘海或者平常的高度算
    var menuBar: CGFloat { let h = frame.maxY - visibleFrame.maxY; return h >= 20 ? h : max(safeAreaInsets.top, NSStatusBar.system.thickness + 8) }
}
