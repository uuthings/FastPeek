import AppKit
import Core

/// 浮在别的窗口上面的小窗：面板、岛、球都用它。点它、拖它都不抢正在打字的窗口，每个桌面都在，全屏时也能露面
open class FloatingPanel: NSPanel {
    /// 要不要接键盘：面板要（Esc 收起），岛和球不要
    private let takesKeys: Bool
    public init(_ frame: CGRect = .zero, level: NSWindow.Level, takesKeys: Bool = false, shadow: Bool = false) {
        self.takesKeys = takesKeys
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        self.level = level; isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = shadow
        isMovable = false; hidesOnDeactivate = false; animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }
    override open var canBecomeKey: Bool { takesKeys }
    override open var canBecomeMain: Bool { false }
}

/// 从哪点开面板的，面板要挨着它摆。rect 是屏幕坐标，y 朝上
public struct Anchor {
    /// 菜单栏图标、岛、球。在同一处再点一下是收起，从别处点是挪过去
    public enum Kind { case icon, island, ball }
    public var kind: Kind
    public var rect: CGRect
    /// 岛和球贴着哪条边；图标是 top
    public var edge: Settings.Edge
    public var screen: NSScreen
    public init(_ kind: Kind, _ rect: CGRect, _ edge: Settings.Edge, _ screen: NSScreen) { self.kind = kind; self.rect = rect; self.edge = edge; self.screen = screen }
}
