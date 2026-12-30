import AppKit
import Core
import Kit

/// 岛贴着上边收着时写出来的两截字。和底下那张皮分开画：让开时各自往刘海那边挪一点、淡掉，皮缩它自己的。
/// 从左头到屏幕正中间是 half，摆的时候照它对正
final class WingsFace: Face {
    private struct Part { let view: Box, all: [Tiny], isLeft: Bool, pad: Layer? }
    let half: CGFloat
    private let wings: Wings
    private var parts: [Part] = []
    private var now: Wings.Seen?

    /// lit 是没暂停时的颜色，时间和小箭头一直用它
    init(_ plan: Plan, ink lit: Ink) {
        let w = plan.wings, ink = plan.halt == nil ? lit : lit.paused; wings = w; half = ceil(w.reach); super.init(CGRect(x: 0, y: 0, width: half * 2, height: w.height))
        for (one, isLeft) in [(w.left, true), (w.right, false)] where one.w > 0 {
            let v = put(Box(CGRect(x: 0, y: 0, width: one.w, height: w.height)), half + one.x, 0); var pad: Layer?
            if w.style == .apart { board(v, ink) } else if w.style == .bare { let p = Layer(); p.frame = v.bounds; p.cornerRadius = 6; p.backgroundColor = Ink.hex(0x808890, WingsFace.grip); p.opacity = 0; v.add(p); pad = p }
            let all = one.bits.compactMap { Tiny($0, plan.clock, height: w.height, ink: ink, lit: lit) }; for (b, t) in zip(one.bits, all) { v.put(t, 0, 0); if b == .item(.time) { hour = t }; if b == .fresh, let n = plan.fresh { t.tip(Mark.say(n), ink: lit) } }
            parts.append(Part(view: v, all: all, isLeft: isLeft, pad: pad))
        }
    }
    /// “只有字”没有底板，字缝里的点击会漏到菜单栏上。鼠标过来时垫一层几乎看不见的，点击才归它；平时一点不垫
    static let grip: CGFloat = 0.06
    func hover(_ on: Bool) { for p in parts { if let l = p.pad, l.opacity != (on ? 1 : 0) { l.opacity = on ? 1 : 0 } } }

    /// “两边各一块”的底板：外面一圈半个点的细边，浅色的还有一点影子
    private func board(_ v: Box, _ ink: Ink) {
        let h = min(24, v.frame.height - 2), r = CGRect(x: 0, y: ((v.frame.height - h) / 2).rounded(), width: v.frame.width, height: h), ring = Layer(), plate = Layer(), dark = ink.isDark
        ring.frame = r.insetBy(dx: -0.5, dy: -0.5); ring.cornerRadius = h / 2 + 0.5; ring.backgroundColor = dark ? Ink.hex(0xFFFFFF, 0.14) : Ink.hex(0x0F1720, 0.16)
        if !dark { ring.shadowColor = Ink.hex(0x0F1720); ring.shadowOpacity = 0.1; ring.shadowRadius = 2; ring.shadowOffset = CGSize(width: 0, height: 2); ring.shadowPath = CGPath(roundedRect: CGRect(x: 0.5, y: 0.5, width: r.width, height: h), cornerWidth: h / 2, cornerHeight: h / 2, transform: nil) }
        plate.frame = r; plate.cornerRadius = h / 2; plate.backgroundColor = ink.paper; v.add(ring); v.add(plate)
    }

    override func refresh(_ feed: Feed) { super.refresh(feed); arrange() }
    override func turn(_ feed: Feed) { super.turn(feed); arrange() }
    /// 数的宽窄变了以后重新摆：连成一条的，左边靠左、右边靠右，没有刘海时均匀分开；另两种在自己那一截里居中
    private func arrange() {
        for p in parts {
            let w = p.view.frame.width, own = p.all.reduce(0) { $0 + $1.width }, n = CGFloat(p.all.count - 1), all = own + 14 * n; var x = (w - all) / 2, gap: CGFloat = 14
            if wings.style == .band { if wings.notch != nil { x = p.isLeft ? 14 : w - 14 - all } else if n > 0 { x = 14; gap = (w - 28 - own) / n } }
            for t in p.all { p.view.move(t, x, 0); x += t.width + gap }
        }
    }

    /// 哪几截看得见。让开时马上走；回来晚一点，等皮先长出来
    func show(_ new: Wings.Seen, jump: Bool = false) {
        guard new != now else { return }; let isFirst = now == nil; now = new
        for p in parts {
            let on = p.isLeft ? new.left : new.right, l = p.view.layer!, far: CGFloat = on || wings.notch == nil ? 0 : p.isLeft ? 12 : -12, still = jump || isFirst
            Motion.set(l, "opacity", to: Float(on ? 1 : 0), still ? 0 : on ? 0.16 : 0.1, late: on ? 0.12 : 0)
            Motion.set(l, "sublayerTransform.translation.x", to: far, still ? 0 : on ? 0.2 : 0.16, late: on ? 0.1 : 0)
        }
    }
}

extension Motion {
    /// 和 set 一样，只是先在原来的样子停 late 秒，走得也像网页那样两头都缓
    static func set(_ l: CALayer, _ key: String, to v: Any, _ seconds: Double, late: Double) {
        let was = l.value(forKeyPath: key); if let a = was as AnyObject?, a.isEqual(v as AnyObject) { return }
        let from = l.presentation()?.value(forKeyPath: key) ?? was; l.setValue(v, forKeyPath: key); l.removeAnimation(forKey: key); guard !isOff, seconds > 0 else { return }
        let a = CABasicAnimation(keyPath: key); a.fromValue = from; a.toValue = v; a.duration = seconds; a.beginTime = CACurrentMediaTime() + late; a.fillMode = .backwards; a.timingFunction = CAMediaTimingFunction(name: .default); l.add(a, forKey: key)
    }
}
