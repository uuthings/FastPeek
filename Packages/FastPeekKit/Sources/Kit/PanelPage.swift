import AppKit
import Core

/// 面板里的一页：主页，或者一张细项。宽 400，内容从 20 到 380。主页的高自己定，把 frame 的高设好就行；
/// 细项和主页一样高，高是面板给的（room），点进点出外框一动不动。面板负责底色、圆角、换页的动画，页自己不管这些。
open class PanelPage: Box {
    public static let width: CGFloat = 400, content: CGFloat = 360, margin: CGFloat = 20
    public let feed: Feed, ink: Ink
    public let act: PanelActions
    /// 开着这一页时要多读哪几样
    open var needs: Set<Feed.Need> { [.basics, .sensors, .procs] }
    /// 主页平时多高
    public static let usual: CGFloat = 675
    /// 面板给多高。细项照它排满：名单列不下自己滚；屏幕矮到上面的也放不下，大数下面那一块自己滚。换城市、来了新版都会变
    public var room: CGFloat = PanelPage.usual { didSet { if room != oldValue { fit() } } }
    /// room 变了，重新排
    open func fit() {}
    /// 主页自己的高变了（例如外接盘插上多出一行），叫一声，面板跟着变高
    public var onResize: (() -> Void)?
    public init(feed: Feed, ink: Ink, act: PanelActions) { self.feed = feed; self.ink = ink; self.act = act; super.init(CGRect(x: 0, y: 0, width: Self.width, height: 0)) }

    // MARK: 问一句

    private var asking: (card: Ask, by: NSView, done: () -> Void)?
    public var isAsking: Bool { asking != nil }
    /// 弹窗问一句，盖住整个面板。by 是哪一处叫出来的，它没了就不用问了。done：弹窗收了就叫，不管答的是什么
    public func ask(_ card: Ask, by row: NSView, done: @escaping () -> Void) {
        dismiss(); asking = (card, row, done)
        // 面板平时不拿键盘；开着“键盘导航”、旁白的人，键盘才在这里
        card.open(by: row, keys: window?.isKeyWindow == true || window?.firstResponder === row ? .own : .none)
    }
    /// 正问着就收起来
    @discardableResult open func dismiss() -> Bool {
        guard let a = asking else { return false }
        asking = nil; a.card.close(); a.done(); return true
    }
    override open func refresh(_ feed: Feed) { super.refresh(feed); if let asking, !asking.by.isDescendant(of: self) { dismiss() } }
    // 弹窗不在页里，在外面那一块上：换页时跟着收
    override open func viewWillMove(toSuperview new: NSView?) { super.viewWillMove(toSuperview: new); if new == nil { dismiss() } }
}

/// 页里的按钮能叫外面做的事
public struct PanelActions {
    /// 回主页
    public var back: () -> Void = {}
    /// 进某一张细项
    public var detail: (Topic) -> Void = { _ in }
    /// 退出一个软件：先让它自己收尾，不强制
    public var quit: (Proc) -> Void = { _ in }
    /// 强制退出：没保存的就没了，叫之前一定问过
    public var kill: (Proc) -> Void = { _ in }
    /// 打开大窗口的某一页。看历史时带上先画哪一项读数，按类看写 Topic.metric
    public var open: (WindowPage, Metric?) -> Void = { _, _ in }
    /// 去更新：打开“关于”页，指着更新那张卡片
    public var update: () -> Void = {}
    /// 这一版先不管，不再提
    public var later: () -> Void = {}
    public init() {}
}
