import AppKit
import Core

/// 从底下冒出来的一句话，几秒后自己收。高 40；能再放一个按钮（撤销、再试一次）
public final class Toast: Box {
    private let ink: Ink, body = Box(), plate: Plate, line = TextLine()
    private var timer: Timer?, sign: Glyph?, button: PushButton?, mid: CGFloat?
    public init(_ ink: Ink) {
        self.ink = ink; plate = Plate(ink, ink.float, radius: 14, lift: .float, edge: ink.hair); super.init(CGRect(x: 0, y: 0, width: 0, height: 40))
        addSubview(body); body.add(plate); body.add(line, 16, 25); body.alphaValue = 0; body.layer!.opacity = 0; body.isHidden = true
        body.setAccessibilityElement(true); body.setAccessibilityRole(.group)
    }
    /// 没有按钮时点不到它，底下的照样能点
    override public func hitTest(_ point: NSPoint) -> NSView? { button == nil || body.layer!.opacity == 0 ? nil : super.hitTest(point).flatMap { $0.isDescendant(of: button!) ? $0 : nil } }

    /// bad 是没办成，图标是红的
    public func say(_ text: String, icon: Glyph.Name? = nil, bad: Bool = false, button name: String = "", seconds: Double = 5, press: (() -> Void)? = nil) {
        sign?.removeFromSuperview(); button?.removeFromSuperview(); sign = nil; button = nil
        let lead: CGFloat = icon == nil ? 16 : 40; if let icon { sign = body.add(Glyph(icon, 16, 1.5, bad ? ink.hot : ink.accentText), 16, 12) }
        line.set(text, Fonts.text(Size.body), ink.ink, limit: 600); line.put(lead, 25); var w = lead + ceil(line.width) + 16
        if let press { let b = PushButton(name, .blue, small: true, ink: ink) { [weak self] in self?.stop(); press() }; body.add(b, w - 8, 8); w += b.frame.width; button = b }
        let c = frame.midX; setFrameSize(NSSize(width: w, height: 40)); setFrameOrigin(NSPoint(x: (c - w / 2).rounded(), y: frame.minY)); body.frame = bounds; plate.frame = bounds; body.alphaValue = 1; body.isHidden = false; body.setAccessibilityLabel(text)
        if body.layer!.opacity == 0 { body.layer!.transform = CATransform3DMakeTranslation(0, 8, 0) }; fade(true)
        timer?.invalidate(); timer = .scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.fade(false) } }
        if let window { NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
    }
    public func stop() { timer?.invalidate(); timer = nil; body.layer!.opacity = 0; body.isHidden = true }
    private func fade(_ on: Bool) {
        Motion.set(body.layer!, "opacity", to: Float(on ? 1 : 0), Motion.move); Motion.set(body.layer!, "transform.translation.y", to: on ? 0 : 8, Motion.move)
        // 淡完了真的藏起来：只是看不见的话，读屏软件还走得到上面的按钮
        if !on { timer = .scheduledTimer(withTimeInterval: Motion.move, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } } }
    }
}
