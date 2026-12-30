import AppKit

/// 滚动框。滚动条一律用系统的细条：平时藏着，滚的时候才露。
/// 接着鼠标时系统会换成一直在的粗条，还要占掉右边一条，这里不跟着换
open class ThinScroll: NSScrollView {
    public init(_ page: NSView? = nil) {
        super.init(frame: .zero)
        drawsBackground = false; borderType = .noBorder; hasVerticalScroller = page != nil; scrollerStyle = .overlay; automaticallyAdjustsContentInsets = false; documentView = page
    }
    @available(*, unavailable) public required init?(coder: NSCoder) { fatalError() }
    /// 滚到离顶多远，到头就停。seconds 是滑多久，0 是直接到
    public func go(to y: CGFloat, _ seconds: Double = 0) {
        let clip = contentView, at = NSPoint(x: 0, y: max(0, min((documentView?.frame.height ?? 0) - clip.bounds.height, y)))
        if seconds == 0 || Motion.isOff || window == nil { clip.scroll(to: at) } else { NSAnimationContext.runAnimationGroup { $0.duration = seconds; $0.timingFunction = Motion.ease; clip.animator().setBoundsOrigin(at) } }
        reflectScrolledClipView(clip)
    }
    override public var scrollerStyle: NSScroller.Style { get { .overlay } set { super.scrollerStyle = .overlay } }
}
