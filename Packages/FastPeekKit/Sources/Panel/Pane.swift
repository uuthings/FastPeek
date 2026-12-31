import AppKit
import Core
import Kit

/// 页的上面多出来的一条：暂停着（数停在什么时候），有新版，或者刚换上新版、还没看过改了什么（是哪一版）
enum Banner: Equatable {
    case paused(String), fresh(String), updated(String)
    /// go 是要做的那件事：接着读、去更新、看更新内容；later 是先不管
    func strip(_ ink: Ink, later: @escaping () -> Void = {}, go: @escaping () -> Void = {}) -> Notice {
        let wide = PanelPage.width - 28
        return switch self {
        case let .paused(when): Notice(L("已暂停"), when, icon: .pause, width: wide, ink: ink, buttons: [PushButton(L("继续"), small: true, ink: ink, press: go)])
        case let .fresh(v): Notice(L("有新版 %@", v), icon: .fresh, .blue, width: wide, ink: ink, buttons: [PushButton(L("稍后"), .quiet, small: true, ink: ink, press: later), PushButton(L("更新"), .go, small: true, ink: ink, press: go)])
        case let .updated(v): Notice(L("已更新至 %@", v), icon: .fresh, .blue, width: wide, ink: ink, buttons: [PushButton(L("查看更新内容"), .quiet, small: true, ink: ink, press: go), IconButton(.close, L("关闭"), small: true, size: 14, ink: ink, press: later)])
        }
    }
}

/// 面板的窗口。滚动和动画在这里，底、圆角、细边、阴影在 Shell，页只管自己里面的东西。
///
/// 窗口上下占满整块屏：开合、换页变高都是图层在动，窗口自己不动，才不会抖。
final class Pane: FloatingPanel {
    enum Turn { case forward, back }
    let ink: Ink
    /// 系统的深浅变了
    var onLook: (() -> Void)?
    /// board 装着全部，开合时整块动；body 是圆角里面的
    private let board: Shell, body = Body(), scroll = ThinScroll()
    private var spot = CGRect.zero, strip: Notice?
    private(set) var banner: Banner?
    /// 最上面那一条占多高，页从它下面开始
    var top: CGFloat { strip.map(Self.room) ?? 0 }
    /// 那一条离面板的边 14，离下面的内容 16；页自己上面已经空了 20
    static func room(_ strip: Notice) -> CGFloat { 14 + strip.frame.height + 16 - PanelPage.margin }

    init(ink: Ink) {
        self.ink = ink; board = Shell(ink, body)
        // 在菜单栏上面一层、岛和球的下面；要接键盘的只有打开了全键盘控制和旁白的人
        super.init(level: .statusBar, takesKeys: true)
        // 换了页、展开了一块，按 Tab 走的次序要重新排
        becomesKeyOnlyIfNeeded = true; title = "FastPeek"; autorecalculatesKeyViewLoop = true
        let stage = Stage(); stage.onLook = { [weak self] in self?.onLook?() }; contentView = stage; stage.addSubview(board)
        scroll.autohidesScrollers = true; scroll.scrollerInsets = NSEdgeInsets(top: 12, left: 0, bottom: 12, right: 0)
        body.addSubview(scroll)
    }

    /// 换上一页。进细项从右边滑进来，回主页从左边
    func put(_ page: PanelPage, _ turn: Turn?) {
        scroll.documentView = page; page.scroll(.zero); if let turn, let l = page.layer { slide(l, turn) }
    }
    private func slide(_ l: CALayer, _ turn: Turn) { guard !Motion.isOff else { return }; l.move("opacity", from: 0, 0.2); l.move("transform.translation.x", from: turn == .forward ? 22 : -22, 0.2) }

    /// 页的上面多一条，给 nil 就收掉。页不知道有它，跟着让开、补上去；换页时新冒出来的，跟着页一起滑进来
    func say(_ b: Banner?, _ make: (Banner) -> Notice, along turn: Turn? = nil) {
        guard banner != b else { return }
        let was = top; banner = b; strip?.removeFromSuperview(); strip = b.map { let n = make($0); n.layer?.cornerRadius = 10; n.setFrameOrigin(NSPoint(x: 14, y: 14)); body.addSubview(n, positioned: .above, relativeTo: scroll); return n }
        guard isVisible, !Motion.isOff else { return }
        if let turn { if was == 0, let l = strip?.layer { slide(l, turn) }; return }
        if top != was { scroll.layer?.move("transform.translation.y", from: was - top, 0.22, Motion.ease) }
        strip?.layer?.move("opacity", from: 0, 0.22)
    }

    /// 摆到屏幕上的这块地方。seconds 大于 0 时，高和上沿慢慢过去
    func place(_ r: CGRect, on screen: CGRect, _ seconds: Double = 0) {
        let room = CGRect(x: r.minX - Shell.around, y: screen.minY, width: r.width + 2 * Shell.around, height: screen.height).intersection(screen)
        if frame != room { setFrame(room, display: false) }
        board.frame = CGRect(origin: .zero, size: room.size)
        let new = CGRect(x: r.minX - room.minX, y: room.maxY - r.maxY, width: r.width, height: r.height), time = Motion.isOff ? 0 : seconds; spot = new
        board.lay(new) { l, keys, change in
            let was = keys.map { (l.presentation() ?? l).value(forKey: $0) }; change()
            guard time > 0 else { return keys.forEach(l.removeAnimation) }
            for (k, from) in zip(keys, was) { let a = CABasicAnimation(keyPath: k); a.fromValue = from; a.duration = time; a.timingFunction = Motion.ease; l.add(a, forKey: k) }
        }
        scroll.frame = CGRect(x: 0, y: top, width: new.width, height: new.height - top)
        // 屏幕放得下就一点都不滚，也不回弹。滚动条用得着时才建，光有它就多占 0.7 MB
        let tall = (scroll.documentView?.frame.height ?? 0) > new.height - top
        scroll.hasVerticalScroller = tall; scroll.verticalScrollElasticity = tall ? .allowed : .none
        // 刚建出来的不知道内容有多长，要告诉它；再露一下，好知道下面还有
        if tall { scroll.reflectScrolledClipView(scroll.contentView); scroll.flashScrollers() }
    }

    /// 屏幕矮，面板要滚的时候，按 Tab 走到了没露出来的按钮，把它滚进来
    override func makeFirstResponder(_ r: NSResponder?) -> Bool {
        let ok = super.makeFirstResponder(r)
        if ok, let v = r as? NSView, let page = scroll.documentView, v !== page, v.isDescendant(of: page) { v.scrollToVisible(v.bounds.insetBy(dx: 0, dy: -12)) }
        return ok
    }

    /// 从稍高、稍小、看不见的样子出来，往上沿的正中间缩
    func appear() {
        orderFrontRegardless()
        if NSApp.isFullKeyboardAccessEnabled || NSWorkspace.shared.isVoiceOverEnabled { makeKey() }
        guard !Motion.isOff, let l = board.layer else { return }
        var t = CATransform3DMakeTranslation(spot.midX, spot.minY - 6, 0); t = CATransform3DScale(t, 0.985, 0.985, 1); t = CATransform3DTranslate(t, -spot.midX, -spot.minY, 0)
        l.move("opacity", from: 0, 0.16); l.move("transform", from: t, 0.16)
    }
    /// 淡出，收完把里面的东西全放掉
    func leave(animated: Bool = true) {
        ignoresMouseEvents = true
        guard animated, !Motion.isOff, let l = board.layer else { return drop() }
        let soft = CAMediaTimingFunction(name: .default)
        l.opacity = 0; l.move("opacity", from: 1, 0.13, soft); l.move("transform.translation.y", from: 0, to: -4, 0.13, soft)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { self.drop() }
    }
    private func drop() { orderOut(nil); scroll.documentView = nil; contentView = nil; close() }
}

/// 圆角里面的那块。确认弹窗盖住它，连最上面那一条
private final class Body: Box, AskHost {}
