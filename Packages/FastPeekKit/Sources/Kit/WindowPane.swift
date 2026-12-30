import AppKit
import Core

/// 大窗口右边的一页，左上角就是 (0, 0)。窗口宽固定 1120，导航占 196，剩 924；高最少 720，能拉高，进程表跟着变高，别的页贴着上边放。
open class WindowPane: Box {
    public static let width: CGFloat = 924, height: CGFloat = 720
    public let feed: Feed, ink: Ink, store: SettingsStore
    /// 开着这一页时要读哪几样。大窗口程序只读这里写的
    open var needs: Set<Feed.Need> { [] }
    /// 换着看别的，要读的跟着变了，叫一下。不叫也会在下一份数来时改过来，可是要的几样都关着的话，一份也不来
    public var onNeeds: (() -> Void)?
    public init(feed: Feed, ink: Ink, store: SettingsStore) { self.feed = feed; self.ink = ink; self.store = store; super.init(CGRect(x: 0, y: 0, width: Self.width, height: Self.height)) }
    /// 页里点了“前往”：请窗口换到那一页，换过去以后叫它的 point(to:)
    public var onGo: ((WindowPage, Spot) -> Void)?
    /// 从别处点过来时要停在哪一块：更新、更新日志、刷新频率；显示页里的灵动岛、吸附球、菜单栏图标
    public enum Spot: Sendable { case update, news, pace, island, ball, icon }
    /// 页打开以后叫：把那一块指出来。这一页没有的不管
    open func point(to spot: Spot) {}
    /// 正忙着，别重搭：压力测试跑到一半。换深浅色、换语言都等它停了再说
    open var isBusy: Bool { false }
    /// 已经在这一页，又点了它的名字。页里开着小页的，回到这一页本来的样子
    open func revisit() {}
    /// 换页、关窗时叫一次，停下自己开的东西
    open func leave() {}
}

/// 只有名字的空白页
public final class BlankPane: WindowPane {
    public init(_ page: WindowPage, feed: Feed, ink: Ink, store: SettingsStore) {
        super.init(feed: feed, ink: ink, store: store)
        add(TextLine(page.name, Fonts.text(13, .semibold), ink.ink), Self.width / 2, 340, .center)
    }
}
