import AppKit

/// 鼠标搁在名单上，是有人正用着，还是碰巧停在那儿。
/// 正用着时名单谁都不能挪，不然点下去底下换了人；可一直不挪，次序就是老的，新冒出来的也进不来。
/// 所以停了好一会儿没动的，和窗口一开就在它底下、从来没动过的，都当它不在；再动一下就回来。
public struct Hand {
    /// 停多久算没人在用：够看完底下那行路径
    static let patience: TimeInterval = 10
    private let mouse: () -> NSPoint
    private var at: NSPoint?, screen: NSPoint, moved: Date?, isIdle = false
    /// 在窗口里的哪儿；不在名单上、当它不在，都是 nil
    public var point: NSPoint? { isIdle ? nil : at }

    /// mouse：现在在屏幕上的哪儿，和上一次比才知道动没动
    public init(_ mouse: @escaping () -> NSPoint = { NSEvent.mouseLocation }) { self.mouse = mouse; screen = mouse() }
    /// 进来了、动了。亮哪一行照事件里带的位置：现问系统要的会慢一拍，快划一下停住时会亮错一行。
    /// 动没动得现问：窗口在不动的鼠标底下打开，系统也会补“进来了”，那时窗口正从小放大，带的位置差着好几点
    public mutating func see(_ e: NSEvent) {
        at = e.locationInWindow; let now = mouse()
        if hypot(now.x - screen.x, now.y - screen.y) > 1 { screen = now; stir(at: at) }
    }
    /// 有人在用：动了、滚了、按了
    public mutating func stir(at p: NSPoint?, _ now: Date = Date()) { at = p; moved = now; isIdle = false }
    public mutating func leave() { at = nil }
    /// 每来一份新的看一眼。onButton：动过以后停在能点的按钮上，是正要点，停多久都算在用
    public mutating func rest(onButton: Bool, _ now: Date) { if moved.map({ !onButton && now.timeIntervalSince($0) >= Self.patience }) ?? true { isIdle = true } }
}
