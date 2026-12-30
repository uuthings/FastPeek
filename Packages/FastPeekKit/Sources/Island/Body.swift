import AppKit
import Core
import Kit

/// 画出来的那一块：皮、里面的东西、岛分在刘海两边的字、球上的弧。照给的外形摆好就行，不管窗口，也不管动到哪了。真窗口和预览都用它
class Body: Box {
    /// 自己的颜色。围着刘海收着时皮是黑的，不管这个，见 dye
    let ink: Ink
    /// 皮、影子、细边放在一层里，要藏一起藏
    private let ball: Bool, coat = Layer(), skin: Shape, shade: Shape?, edge: Shape?
    private let rim: (track: Shape, walked: Shape)?
    /// 球缩成一条时，有新版就在弧上露一个蓝点，外面一圈底色把它和弧隔开
    private let dot: [Shape]
    var hasDot = false { didSet { for l in dot { l.isHidden = !hasDot } } }
    /// 装内容的一层。动的时候照外形裁，停稳了不裁，少一道合成
    private let clip = Box(), mask = Shape(fill: CGColor(gray: 0, alpha: 1))
    private(set) var face: Face?
    /// 岛贴着上边收着时，分在刘海两边的字。它不跟着皮走，停在屏幕上的原处
    private(set) var wings: WingsFace?
    /// 屏幕正中间、最上边在画板的哪儿，那两截字照它摆
    private var axis = CGPoint.zero
    private var spot = (Edge.top, CGSize.zero)
    /// 球上的弧走的是哪一样。没有百分比的（下载、时间）是空的，不画弧
    var topic: Topic? = .temperature { didSet { if let rim { for l in [rim.track, rim.walked] { l.isHidden = topic == nil } } } }
    /// 采集暂停着，弧灰一档
    var isPaused = false
    private var fraction = 0.0
    /// 弧的圆头占这道弧的几成。外形变时弧的长短跟着变，它也变
    private var cap = 0.0

    /// 黑的岛和刘海连成一片，没有影子；浅色的岛和球有一圈细边、一层影子；球还有绕着它的弧
    init(_ size: CGSize, ball: Bool, ink: Ink) {
        self.ink = ink; self.ball = ball; skin = Shape(fill: ink.paper); dot = ball ? [(5.0, ink.paper), (3, Mark.blue(ink))].map { r, c in let s = Shape(fill: c); s.path = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), transform: nil); return s } : []
        if ink.tone != .island {
            let s = Shape(fill: ink.paper), deep = Ink.hex(0x0F1720); s.shadowRadius = 8; s.shadowOffset = CGSize(width: 0, height: 3)
            s.shadowColor = ink.isDark ? Ink.hex(0) : deep; s.shadowOpacity = ink.isDark ? 0.5 : 0.2; shade = s
            // 外面看得见的是半个点。定稿用半个点的模糊影子画，系统画不出那么小的影子，换成描一道线，深浅照定稿量的
            edge = Shape(stroke: ink.isDark ? Ink.hex(0xFFFFFF, 0.165) : Ink.hex(0x0F1720, 0.146), 1)
        } else { shade = nil; edge = nil }
        rim = ball ? (Shape(stroke: ink.track, 3.5), Shape(stroke: ink.arc, 3.5)) : nil
        super.init(CGRect(origin: .zero, size: size))
        coat.zPosition = -1; add(coat); for l in [shade, edge, skin] { if let l { l.contentsScale = density; coat.addSublayer(l) } }
        addSubview(clip); for l in dot { l.zPosition = 2; l.isHidden = true; add(l) }
        guard let rim else { return }
        rim.walked.strokeEnd = 0; for l in [rim.track, rim.walked] { l.lineCap = .round; l.zPosition = 1; add(l) }
        live { [weak self] f in
            guard let self, let topic else { return }; let v = f.now.fraction(topic) ?? 0
            // 平时一度两度地变，直接到位；差得多才走过去。它一直在屏幕上，每秒跑一段动画不值
            if v != fraction { let s = abs(v - fraction) > 0.05 ? 0.45 : 0; fraction = v; Motion.set(rim.walked, "strokeEnd", to: roundSpan(v, cap: cap).to, s) }
            let ink = isPaused ? ink.paused : ink; rim.walked.strokeColor = ink.fill(f.now.level(topic), ink.arc)
        }
    }

    /// 换上新的内容，旧的马上拿掉；给空的就只拿掉。k 是这块屏一个点几个像素，里面建的东西都照它对齐
    func put(scale k: CGFloat, fade: Bool, _ make: () -> Face?) {
        let new = build(k, make); face?.removeFromSuperview(); face = new; guard let new else { return }; clip.addSubview(new); seatFace()
        guard fade, !Motion.isOff else { return }
        let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.duration = 0.24; a.beginTime = CACurrentMediaTime() + 0.05; a.fillMode = .backwards; a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        new.layer!.add(a, forKey: "in")
    }

    /// 换上分在刘海两边的字。当场摆好，不等下一次 lay：字换了，皮常常一点没变，那就没有下一次
    func wear(scale k: CGFloat, _ make: () -> WingsFace?) { let new = build(k, make); wings?.removeFromSuperview(); wings = new; if let new { addSubview(new, positioned: .above, relativeTo: clip); seatWings() } }
    private func seatWings() { if let wings { wings.setFrameOrigin(NSPoint(x: axis.x - wings.half, y: axis.y)) } }
    private func build<T>(_ k: CGFloat, _ make: () -> T) -> T { let old = Box.forcedScale; Box.forcedScale = k; defer { Box.forcedScale = old }; return make() }

    /// 皮现在是什么样：black 是围着刘海收着，和刘海一样黑；bare 是没托着字，藏起来等着展开。
    /// 浅色的岛展开时马上变浅，收起来先缩回去再变黑，中间那一下灰只落在一小条上；藏也等它缩完
    func dye(black: Bool, bare: Bool, jump: Bool) {
        let late = black ? 0.14 : 0, s = jump ? 0 : Motion.fast
        Motion.set(skin, "fillColor", to: black ? Ink.island.paper : ink.paper, s, late: late); for l in [shade, edge] { if let l { Motion.set(l, "opacity", to: Float(black ? 0 : 1), s, late: late) } }
        Motion.set(coat, "opacity", to: Float(bare ? 0 : 1), jump ? 0 : bare ? 0.06 : 0.16, late: bare ? 0.3 : 0)
    }

    /// 数没有换，只有钟走了
    func turn(_ feed: Feed) { face?.turn(feed); wings?.turn(feed) }

    /// o 是这块画板的左上角在屏幕上的位置，base 是底盘这时候张开多少，middle 是屏幕正中间，分在两边的字照它摆
    func lay(_ s: Skin, _ e: Edge, base: Double, from o: CGPoint, moving: Bool, middle: Double? = nil) {
        let path = s.outline(e, base: base), p = CGPoint(x: s.x - o.x, y: s.y - o.y)
        for l in [shade, edge, skin] { l?.path = path; l?.position = p }
        shade?.shadowPath = path; if let middle { axis = CGPoint(x: middle - o.x, y: -o.y); seatWings() }
        if hasDot { let c = switch e { case .left: CGPoint(x: s.w - 5, y: s.h / 2); case .right: CGPoint(x: 5, y: s.h / 2); case .top: CGPoint(x: s.w / 2, y: s.h - 5); case .bottom: CGPoint(x: s.w / 2, y: 5) }; for l in dot { l.position = CGPoint(x: p.x + c.x, y: p.y + c.y) } }
        if let rim {
            let r = s.rim(e, inset: 5); for l in [rim.track, rim.walked] { l.path = r; l.position = p }
            let c = 1.75 / max(r.length, 4); if c != cap { cap = c; rim.track.strokeStart = c; rim.track.strokeEnd = 1 - c; rim.walked.strokeStart = c; rim.walked.strokeEnd = roundSpan(fraction, cap: c).to }
        }
        clip.frame = CGRect(origin: p, size: CGSize(width: s.w, height: s.h)); spot = (e, clip.frame.size); seatFace()
        mask.path = path; let cut = moving ? mask : nil; if clip.layer!.mask !== cut { clip.layer!.mask = cut }
    }
    /// 里面的东西沿着边居中。岛的贴着屏幕边，外形张开时露出来；球的贴着伸出来的那头，跟着往外拉
    private func seatFace() {
        guard let face else { return }
        let (e, all) = spot, own = face.frame.size, near = ball ? e == .right || e == .bottom : e == .left || e == .top
        func at(_ all: CGFloat, _ own: CGFloat, _ across: Bool) -> CGFloat { across ? (near ? 0 : all - own) : (all - own) / 2 }
        face.setFrameOrigin(NSPoint(x: at(all.width, own.width, e.isSide), y: at(all.height, own.height, !e.isSide)))
    }
}
