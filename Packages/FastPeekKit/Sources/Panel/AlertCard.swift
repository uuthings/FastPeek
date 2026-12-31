import AppKit
import Core
import Kit

/// 从菜单栏图标下面落下来的提醒，岛和球都不在画面里时用它。什么时候弹、点了去哪由 PanelController 定。
/// 弹的时候才建，收了整个放掉；不接键盘，正在打字的窗口不受影响
final class AlertCard: FloatingPanel {
    /// 留几秒；鼠标停在上面不收，移开以后再等几秒
    static let stay = 9.0, after = 2.5
    let alert: Alert
    /// 点了它，去看那一样；该收了：到点了，或者点了叉；系统的深浅变了
    var onOpen: () -> Void = {}, onDone: () -> Void = {}, onLook: () -> Void = {}
    /// 鼠标在屏幕上的哪儿。测试时换掉
    var mouse: () -> CGPoint = { NSEvent.mouseLocation }
    private(set) var ink: Ink, face: AlertFace
    /// 小卡在屏幕上的哪儿，不算影子
    private(set) var spot = CGRect.zero
    private let feed: Feed
    private var board: Shell!, timer: Timer?
    /// 还要几秒去看该不该收
    var left: Double? { timer.map { $0.fireDate.timeIntervalSinceNow } }

    init(_ a: Alert, _ feed: Feed, ink: Ink) {
        alert = a; self.feed = feed; self.ink = ink; face = AlertFace(a, ink: ink)
        // 比面板高一层：两边都放不下时要压在它上面
        super.init(level: .init(NSWindow.Level.statusBar.rawValue + 1)); fill()
        for e in [Feed.Event.tick, .procs] { feed.on(e, self) { [weak self] in guard let self else { return }; face.refresh(feed) } }
    }
    /// 换深浅：里面的整个重做，还在原处，接着数
    func turn(_ new: Ink) { ink = new; face = AlertFace(alert, ink: new); fill(); lay() }
    private func fill() {
        let ink = ink, stage = Stage(), body = Box(), x = Press(CGRect(x: 0, y: 0, width: 24, height: 24), label: L("关闭")) { [weak self] in self?.onDone() }, cross = Glyph(.close, 14, 1.8, ink.ink2)
        board = Shell(ink, body); stage.onLook = { [weak self] in self?.onLook() }; contentView = stage; stage.addSubview(board)
        face.onPress = { [weak self] in self?.onOpen() }; face.onHover = { [weak self] in if !$0 { self?.wait(Self.after) } }; body.add(face, 0, 0)
        x.hoverBack(ink.track, inset: 0, radius: 12); x.add(cross, 5, 5); x.onHover = { cross.color = $0 ? ink.ink : ink.ink2 }; x.tip(L("关闭"), ink: ink); body.add(x, face.frame.width - 32, 8)
        face.refresh(feed)
    }

    /// 摆到屏幕上的这块地方
    func place(_ r: CGRect, on screen: CGRect) { spot = r; setFrame(r.insetBy(dx: -Shell.around, dy: -Shell.around).intersection(screen), display: false); lay() }
    private func lay() { board.frame = CGRect(origin: .zero, size: frame.size); board.lay(CGRect(x: spot.minX - frame.minX, y: frame.maxY - spot.maxY, width: spot.width, height: spot.height)) }

    /// 落下来，开始数
    func appear() {
        // 温度那几样平时 3 秒读一次，它在时每秒读
        feed.need([.basics, .sensors], for: self); orderFrontRegardless(); wait(Self.stay)
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: face.said, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        guard !Motion.isOff, let l = board.layer else { return }
        l.move("opacity", from: 0, 0.22); l.move("transform.translation.y", from: -14, 0.22)
    }
    /// 淡一下，收完把里面的东西全放掉
    func leave() {
        timer?.invalidate(); timer = nil; feed.need([], for: self); ignoresMouseEvents = true
        guard isVisible, !Motion.isOff, let l = board.layer else { return drop() }
        let soft = CAMediaTimingFunction(name: .default)
        l.opacity = 0; l.move("opacity", from: 1, 0.13, soft); l.move("transform.translation.y", from: 0, to: -6, 0.13, soft)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { self.drop() }
    }
    private func drop() { orderOut(nil); contentView = nil; close() }

    private func wait(_ s: Double) {
        timer?.invalidate(); let t = Timer(timeInterval: s, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    /// 到点了。鼠标还停在上面就过一会儿再看：不靠“进来了”“出去了”那两声，它在不动的鼠标底下冒出来时，系统不一定说
    func look() { if spot.contains(mouse()) { wait(Self.after) } else { onDone() } }
}

/// 小卡里面的东西：左边是表盘，右边两行字。整块能点，叉另放在它上面
final class AlertFace: Press {
    /// 读屏软件念的：两行字接起来
    private(set) var said = ""
    init(_ a: Alert, ink: Ink) {
        // 表盘 56 见方。温度的缺口在底下，那 10 点不算高，和字才上下居中；断网、网速、转速这些没有满格的，换成一个小图标
        let hasDial = a.dial(Snapshot()) != nil, side: CGFloat = hasDial ? 56 : 46, h: CGFloat = 28 + (hasDial && a.topic == .temperature ? 46 : side), x = 14 + side + 12
        super.init(CGRect(x: 0, y: 0, width: 280, height: h), label: ""); hoverBack(ink.over, inset: 0, radius: Shell.radius); setAccessibilityHelp(L("打开面板"))
        if hasDial {
            add(Dial(a.topic, size: side, stroke: 4.5, ink: ink) { let v = a.dial($0); return (v?.share, v?.level ?? .normal) }, 14, 14)
            let n = add(TextLine(), 42, 48.5, .center); live { n.set((a.dial($0.now)?.amount ?? Snapshot.unknown).runs(18, ink.ink, unit: ink.ink2)) }
        } else {
            let disc = add(Layer()); disc.frame = CGRect(x: 14, y: 14, width: side, height: side); disc.cornerRadius = side / 2; disc.backgroundColor = ink.track; add(Glyph(Self.sign(a), 24, 1.6, ink.ink), 25, 25)
        }
        // 第一行要让开右上角的叉，整句放不下就写短的那句。标题里写了是谁的，下面一行就不再写一遍
        let bold = Fonts.text(Size.body, .semibold), plain = Fonts.text(Size.note), room = frame.width - 40 - x, isShort = a.title.width(bold) > room
        let title = add(TextLine(isShort ? a.short : a.title, bold, ink.ink, limit: room), x, 0), more = add(TextLine(), x, 0), icon = add(Layer()); var id: Int32?
        live { [weak self] f in
            guard let self else { return }
            // 和哪个软件有关，前面放它的图标
            let p = a.rank.flatMap { r in a.who.isEmpty ? f.top(r, 1).first : f.procs.all.first { $0.name == a.who } }, lead: CGFloat = p == nil ? 0 : 22, room = frame.width - 14 - x - lead
            if p?.id != id { id = p?.id; icon.contents = p.map(AppIcon.image) }
            // 名字太长只截名字，后面那句留着
            let words = !isShort && !a.who.isEmpty ? a.note(f.now) : a.most(f) { $0.cut(plain, room - a.most(f) { _ in "" }.width(plain)) }
            more.set(words, plain, ink.ink2, limit: room); let y = h / 2 - 5 + (words.isEmpty ? 10 : 0)
            title.put(x, y); more.put(x + lead, y + 20.5); icon.frame = CGRect(x: x, y: y + 8, width: 16, height: 16)
            said = [isShort ? a.short : a.title, words].filter { !$0.isEmpty }.joined(separator: L("，")); setAccessibilityLabel(said)
        }
    }
    private static func sign(_ a: Alert) -> Glyph.Name {
        switch a.watch?.what {
        case .fan: .fan
        case .power, .sensor: .plug
        default: switch a.topic { case .memory: .layers; case .disk: .drive; default: .globe }
        }
    }
}

private extension String {
    func width(_ font: NSFont) -> CGFloat { (self as NSString).size(withAttributes: [.font: font]).width }
    /// 截到放得下，末尾写省略号
    func cut(_ font: NSFont, _ room: CGFloat) -> String { var s = self; while !s.isEmpty, (s.count < count ? s + "…" : s).width(font) > room { s.removeLast() }; return s.count < count ? s + "…" : s }
}
