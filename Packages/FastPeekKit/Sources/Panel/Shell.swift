import AppKit
import Kit

/// 面板和提醒小卡共同的一层壳：两层影子、一道细边、圆角里的底。
/// 窗口都比它大一圈，好画影子；没画东西的地方和影子不挡鼠标，后面的窗口照样点得到。
final class Shell: Box {
    static let around: CGFloat = 64, radius: CGFloat = 20
    /// 圆角里面的
    let body: Box
    private let far = Layer(), near = Layer(), edge = Layer()

    init(_ ink: Ink, _ body: Box) {
        self.body = body; super.init(); let dark = ink.isDark
        for (l, y, blur, strength) in [(far, 18.0, 48.0, dark ? 0.5 : 0.2), (near, 2, 6, dark ? 0.3 : 0.06)] {
            // 网页里写的模糊是这里的两倍
            l.shadowColor = dark ? Ink.hex(0) : Ink.hex(0x0F1720); l.shadowOffset = CGSize(width: 0, height: y); l.shadowRadius = blur / 2; l.shadowOpacity = Float(strength); add(l)
        }
        edge.borderWidth = 0.5; edge.borderColor = dark ? Ink.hex(0xFFFFFF, 0.16) : Ink.hex(0x0F1720, 0.16); edge.cornerRadius = Self.radius + 0.5; add(edge)
        body.layer?.backgroundColor = ink.paper; body.layer?.cornerRadius = Self.radius; body.layer?.masksToBounds = true; addSubview(body)
    }
    /// 摆在窗口里的这一块。glide 要把每一层的这一下挪动包起来加动画，说清动的是哪几样；不给就一步到位
    func lay(_ r: CGRect, _ glide: (_ layer: CALayer, _ keys: [String], _ change: () -> Void) -> Void = { $2() }) {
        for l in [far, near] { glide(l, ["position", "bounds", "shadowPath"]) { l.frame = r; l.shadowPath = CGPath(roundedRect: l.bounds, cornerWidth: Self.radius, cornerHeight: Self.radius, transform: nil) } }
        glide(edge, ["position", "bounds"]) { edge.frame = r.insetBy(dx: -0.5, dy: -0.5) }
        if let l = body.layer { glide(l, ["position", "bounds"]) { body.frame = r } }
    }
}

/// 窗口最底下那层，只管听系统的深浅变没变
final class Stage: Box {
    var onLook: (() -> Void)?
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); onLook?() }
}

extension CALayer {
    /// 出来、收起时动一下
    func move(_ key: String, from: Any, to: Any? = nil, _ seconds: Double, _ curve: CAMediaTimingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1)) {
        let a = CABasicAnimation(keyPath: key); a.fromValue = from; a.toValue = to; a.duration = seconds; a.timingFunction = curve; add(a, forKey: key)
    }
}
