import AppKit
import UniformTypeIdentifiers
import Core

/// 软件图标，缩成小图再留着，不留原来的大图。没有图标的系统进程用一个自己画的
public enum AppIcon {
    private static var cache: [String: CGImage] = [:]
    /// 预览时给没装的软件配一个
    public static var stand: [String: CGImage] = [:]
    public static func image(_ p: Proc) -> CGImage {
        if let i = stand[p.name] { return i }
        guard let path = p.path, path.hasSuffix(".app") else { return system }
        if let i = cache[path] { return i }
        var i = shrink(NSWorkspace.shared.icon(forFile: path)); if bytes(i) == blank { i = system }
        cache[path] = i; return i
    }
    /// 没有自己图标的软件，系统给的是一张很淡的格子图，浅色里几乎看不见。认出来就换成我们画的
    private static let blank = bytes(shrink(NSWorkspace.shared.icon(for: .applicationBundle)))
    private static func bytes(_ i: CGImage) -> Data? { i.dataProvider?.data as Data? }
    /// 面板关了就清掉
    public static func forget() { cache = [:] }
    static func shrink(_ src: NSImage, _ px: Int = 40) -> CGImage { draw(px) { src.draw(in: NSRect(x: 0, y: 0, width: px, height: px)) } }
    static func draw(_ px: Int, _ f: () -> Void) -> CGImage {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep); NSGraphicsContext.current?.imageInterpolation = .high; f(); NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage!
    }
    /// 灰底一块屏幕
    public static let system: CGImage = draw(40) {
        let k = 40.0 / 48; let t = NSAffineTransform(); t.scale(by: k); t.concat()
        NSColor(srgbRed: 0x8A / 255.0, green: 0x93 / 255.0, blue: 0x9C / 255.0, alpha: 1).setFill(); NSBezierPath(roundedRect: NSRect(x: 5, y: 5, width: 38, height: 38), xRadius: 9, yRadius: 9).fill()
        NSColor.white.setStroke(); let s = NSBezierPath(roundedRect: NSRect(x: 12.5, y: 18, width: 23, height: 16), xRadius: 2.5, yRadius: 2.5); s.lineWidth = 2.4; s.stroke()
        let f = NSBezierPath(); f.move(to: NSPoint(x: 19, y: 13)); f.line(to: NSPoint(x: 29, y: 13)); f.lineWidth = 2.4; f.lineCapStyle = .round; f.stroke()
    }
}

/// 谁占得最多：图标、名字、横条、多少。横条没有底槽：它只比高低，没有满格。
/// 鼠标停在哪一行，横条还在，右头盖上一层，露出“退出”“强制退出”；系统的进程写一句不能退。
/// 横条那一栏窄过 220（面板里）就只留图标，点了先问一句，免得点错；带字的“退出”点了就退；强制退出怎么都问。
/// 有几行就几行高。细项里剩下多高给多高、列不下自己滚的，放进 Reel。
public final class ProcList: Box {
    private let rank: Rank, count: Int, ink: Ink, cores: Double
    private(set) var rows: [Row] = []
    /// 列着几行。停着时自己退了的，位置还留着，也算
    public var lines: Int { rows.count }
    private var area: NSTrackingArea?
    /// 鼠标；正问着的是哪一行、问的时候是谁
    private var hand = Hand(), asking: (row: Row, proc: Proc)?
    /// 点了退出、点了强制退出，该问的已经问过。真的结束进程由用它的地方做
    public var onQuit: ((Proc) -> Void)?, onKill: ((Proc) -> Void)?
    /// 从提醒过来时，第一行直接露出“退出”，鼠标一进列表就换成真的那一行
    public var hint = false { didSet { light() } }
    /// cores：CPU 按单个核算（一个核满了是 100%）时有几个核，按整台电脑算是 1
    public init(_ rank: Rank, count: Int, width: CGFloat = PanelPage.content, ink: Ink, cores: Int = 1) {
        self.rank = rank; self.count = count; self.ink = ink; self.cores = rank == .cpu ? Double(cores) : 1; super.init(CGRect(x: 0, y: 0, width: width, height: 0))
        live { [weak self] f in self?.show(f) }
    }
    private func show(_ f: Feed) {
        if asking == nil { hand.rest(onButton: under.map { p in rows.contains { $0.hasButton(at: p) } } ?? false, f.procs.time) }
        // 每一行现在是名单里的谁。先认进程号，对不上的再认名字和位置：几个命令行工具合成的一行，领头的退了，进程号就换成下一个的
        let all = f.procs.all.filter { !f.gone.contains($0.id) }; var now = [Proc?](repeating: nil, count: rows.count), taken: Set<Int32> = []
        for exact in [true, false] {
            for (i, r) in rows.enumerated() where now[i] == nil && !f.gone.contains(r.id) { if let p = all.first(where: { !taken.contains($0.id) && r.isSame($0, exact: exact) }) { now[i] = p; taken.insert(p.id) } }
        }
        if let a = asking, let i = rows.firstIndex(where: { $0 === a.row }), now[i]?.left(of: a.proc) == nil { page?.dismiss() }
        let top = f.top(rank, count); var list: [(proc: Proc, row: Row?, isEnded: Bool)]
        if hand.point != nil || asking != nil {
            // 鼠标停着、问着的时候谁都不挪，只换数：正要点退出，底下换成了别的软件就糟了。停久了没动的不算，见 Hand。
            // 他叫退的那个拿掉，下面的顶上来；自己退了的留着位置，写一句“已退出”
            list = zip(rows, now).filter { r, p in p != nil || !f.gone.contains(r.id) }.map { r, p in (p ?? r.proc, r, p == nil) }
            list = Array((list + top.filter { !taken.contains($0.id) }.map { ($0, nil, false) }).prefix(count))
        } else {
            let mine = Dictionary(uniqueKeysWithValues: zip(now, rows).compactMap { p, r in p.map { ($0.id, r) } }); list = top.map { ($0, mine[$0.id], false) }
        }
        let most = list.compactMap { $0.isEnded ? nil : $0.proc[rank] }.max() ?? 1
        let new = list.enumerated().map { i, x in
            let r = x.row ?? { let r = Row(x.proc, bounds.width, ink); r.onTap = { [weak self, weak r] b, force in if let r { self?.tap(r, b, force: force) } }; r.onFocus = { [weak self] in self?.light() }; add(r, 0, CGFloat(i) * Row.high); r.enter(); return r }()
            if x.isEnded { r.end() } else { r.show(x.proc, x.proc[rank].map { Format.by(rank, $0 * cores) } ?? Snapshot.unknown, CGFloat((x.proc[rank] ?? 0) / max(most, 1e-9))) }
            r.move(CGFloat(i) * Row.high); return r
        }
        for r in rows where !new.contains(where: { $0 === r }) { r.leave() }
        rows = new; setFrameSize(NSSize(width: bounds.width, height: CGFloat(new.count) * Row.high)); light()
    }

    // MARK: 退出

    private var page: PanelPage? { sequence(first: self as NSView) { $0.superview }.lazy.compactMap { $0 as? PanelPage }.first }
    /// 按了一行右头的按钮
    private func tap(_ r: Row, _ button: Press, force: Bool) {
        // 连着点的第二下不算：头一下已经退掉了一个，或者刚在弹窗上点了头，这会儿鼠标底下的是别人
        guard button.clicks < 2 else { return }
        // 好几个同名的命令行工具合成的一行，一退就全退了，带字的也得问
        let was = r.proc; if !force, r.hasWords, !was.isBunch { onQuit?(was); return }
        guard let page else { return }
        let all = was.isBunch ? L("其下 %d 个进程将一同退出。", was.children.count) : was.path?.hasSuffix(".app") == true ? L("如有未保存的内容，软件会先提示。") : L("软件会先完成收尾再退出。"), lose = L("未保存的内容将丢失。")
        // 暂停着，这一页的字都灰一档；弹窗不是数，照平时的颜色
        let card = Ask(force ? L("强制退出 %@") : L("退出 %@"), was.name, !force ? all : was.isBunch ? all + (Tongue.isChinese ? "" : " ") + lose : lose, button: force ? L("强制退出") : L("退出"), danger: force, width: 336, ink: .panel(dark: ink.isDark), no: { [weak page] in page?.dismiss() }, yes: { [weak self, weak page, weak r] in
            page?.dismiss(); if let self, let p = r?.proc.left(of: was) { (force ? onKill : onQuit)?(p) }
        })
        page.ask(card, by: button) { [weak self] in self?.asking = nil; self?.light() }; asking = (r, was); light()
    }

    // MARK: 鼠标

    override public func updateTrackingAreas() {
        super.updateTrackingAreas(); if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a
    }
    override public func mouseEntered(with event: NSEvent) { hint = false; hand.see(event); light() }
    override public func mouseMoved(with event: NSEvent) { hand.see(event); light() }
    override public func mouseExited(with event: NSEvent) { point(nil) }
    override public func scrollWheel(with event: NSEvent) { hand.stir(at: event.locationInWindow); super.scrollWheel(with: event) }
    func point(_ p: NSPoint?) { if let p { hand.stir(at: p) } else { hand.leave() }; light() }
    /// 鼠标在名单里的哪儿。弹窗开着时整页都盖住了，不算停在谁上面
    private var under: NSPoint? { page?.isAsking == true ? nil : hand.point.map { convert($0, from: nil) } }
    /// 亮着的是鼠标底下那一行、正问着的那一行、键盘走到的那一行
    private func light() {
        let p = under
        for r in rows { r.isOn = r === asking?.row || r.isFocused || p.map(r.frame.contains) ?? (hint && r === rows.first) }
    }
    override public func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); let center = NotificationCenter.default, moved = NSView.boundsDidChangeNotification; center.removeObserver(self, name: moved, object: nil)
        if window != nil, let clip = enclosingScrollView?.contentView { clip.postsBoundsChangedNotifications = true; center.addObserver(self, selector: #selector(rolled), name: moved, object: clip) }
    }
    /// 滚了：鼠标没动，底下换了一行
    @objc private func rolled() { light() }

    final class Row: Box {
        static let high: CGFloat = 26
        private(set) var proc: Proc
        var id: Int32 { proc.id }
        /// 横条那一栏多宽；够宽时按钮带字
        private let long: CGFloat; var hasWords: Bool { long >= 220 }
        private let ink: Ink, back = Layer(), icon = Layer(), name = TextLine(), bar = Layer(), value = TextLine()
        /// 停上去盖在横条右头的那一层：退出、强制退出；系统的只有一句话
        let tail = Box(); private(set) var buttons: [Press] = []
        var onTap: ((Press, _ force: Bool) -> Void)?, onFocus: (() -> Void)?
        /// 垫上底，露出右头那一层
        var isOn = false { didSet { if isOn != oldValue { paint(Motion.fast) } } }
        /// 键盘走到了它的按钮上
        private(set) var isFocused = false
        /// 停着的时候它自己退了
        private(set) var isEnded = false { didSet { if isEnded != oldValue { paint(0) } } }
        private func paint(_ seconds: Double) {
            let l = tail.layer!, was = (l.presentation() ?? l).opacity; back.opacity = isOn ? 1 : 0; bar.opacity = isEnded ? 0 : 1; tail.alphaValue = isOn ? 1 : 0
            if seconds > 0, window != nil, !Motion.isOff { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = was; a.duration = seconds; l.add(a, forKey: "opacity") }
            // 键盘还停在上面就藏起来的话，系统会替它挪到下一行的“退出”上，再按空格就退错了
            if isEnded, let v = window?.firstResponder as? NSView, v.isDescendant(of: tail) { window?.makeFirstResponder(nil) }; tail.isHidden = isEnded
        }
        init(_ p: Proc, _ width: CGFloat, _ ink: Ink) {
            proc = p; self.ink = ink; long = width - 232
            super.init(CGRect(x: 0, y: 0, width: width, height: Self.high)); setAccessibilityElement(true); setAccessibilityRole(.group)
            back.frame = bounds.insetBy(dx: -8, dy: 0); back.cornerRadius = 8; back.backgroundColor = ink.over; back.opacity = 0; add(back)
            icon.frame = CGRect(x: 0, y: 3, width: 20, height: 20); icon.contents = AppIcon.image(p); add(icon)
            add(name, 28, 18); bar.backgroundColor = ink.tick2; bar.cornerRadius = 2; bar.anchorPoint = CGPoint(x: 0, y: 0.5); bar.position = CGPoint(x: 168, y: 13); add(bar); add(value, width - 56, 17.5)
            tail.setFrameSize(NSSize(width: long, height: Self.high)); tail.alphaValue = 0; add(tail, 168, 0)
            let veil = tail.add(Fade()); veil.frame = tail.bounds; veil.startPoint = CGPoint(x: 0, y: 0.5); veil.endPoint = CGPoint(x: 1, y: 0.5)
            // 窗口里垫的底是半透明的，盖不住横条，先和纸的颜色调在一起
            let over = ink.over.alpha < 1 ? ink.mix(ink.over, ink.over.alpha) : ink.over; veil.colors = [over.copy(alpha: 0)!, over]
            func cover(_ from: CGFloat, _ to: CGFloat) { veil.locations = [from / long, to / long].map { NSNumber(value: Double($0)) } }
            if p.isSystem {
                cover(0, 26); tail.add(TextLine(L("系统进程，无法退出", of: "窄处"), Fonts.text(Size.note), ink.ink2, limit: long - 8), long - 4, 17.5, .right)
            } else {
                buttons = [button(.quit, L("退出"), force: false), button(.kill, L("强制退出"), force: true)]
                var x = long - 4; for b in buttons.reversed() { x -= b.frame.width; tail.addSubview(b); b.setFrameOrigin(NSPoint(x: x, y: 1)); x -= 4 }
                if hasWords { cover(x - 70, x) } else { cover(31, 69) }
            }
        }
        private func button(_ icon: Glyph.Name, _ what: String, force: Bool) -> Press {
            let b: Press
            if hasWords { b = PushButton(what, force ? .red : .plain, small: true, icon: icon, ink: ink) } else {
                b = Press(CGRect(x: 0, y: 0, width: 24, height: 24), label: what); b.shade(force ? ink.hotFill : ink.ink, radius: 8); b.add(Glyph(icon, 14, 1.5, force ? ink.hot : ink.ink), 5, 5); b.tip(what, ink: ink)
            }
            b.setAccessibilityLabel(force ? L("强制退出 %@", proc.name) : L("退出 %@", proc.name))
            b.onFocus = { [weak self] in self?.isFocused = $0; self?.onFocus?() }; b.onPress = { [weak self, weak b] in if let b { self?.onTap?(b, force) } }; return b
        }
        /// 面板正好在不动的鼠标底下打开时，按钮还没露出来：画着的是横条，按下去不能退。键盘和读屏软件照样按得到
        override func hitTest(_ point: NSPoint) -> NSView? { let v = super.hitTest(point); return isOn || v?.isDescendant(of: tail) != true ? v : self }
        /// p 在名单里的位置，正好在露着的按钮上
        func hasButton(at p: NSPoint) -> Bool { isOn && !isEnded && buttons.contains { $0.frame.offsetBy(dx: frame.minX + tail.frame.minX, dy: frame.minY).contains(p) } }
        /// 光看进程号不够：命令行里一个接着一个跑，同一个号会换成别的程序。别人也开着同一个，那是另一行
        func isSame(_ p: Proc, exact: Bool) -> Bool { p.name == proc.name && p.isSystem == proc.isSystem && (exact ? p.id == id : p.path == proc.path) }
        func end() { isEnded = true; value.set(L("已退出"), Fonts.text(Size.note), ink.ink2); setAccessibilityLabel(proc.name + " " + L("已退出")) }
        func show(_ p: Proc, _ v: Amount, _ share: CGFloat) {
            isEnded = false; proc = p; name.set(p.name, Fonts.text(), ink.ink, limit: 132); value.set(v.runs(Size.body, ink.ink, unit: ink.ink2, unitSize: Size.note)); setAccessibilityLabel(p.name + " " + v.text)
            let w = max(2, long * share); bar.cornerRadius = min(2, w / 2)
            Motion.set(bar, "bounds", to: CGRect(x: 0, y: 0, width: w, height: 6), bar.bounds.width == 0 ? 0 : 0.45)
        }
        func move(_ y: CGFloat) { guard frame.minY != y else { return }; if Motion.isOff || window == nil { setFrameOrigin(NSPoint(x: 0, y: y)) } else { NSAnimationContext.runAnimationGroup { $0.duration = 0.25; animator().setFrameOrigin(NSPoint(x: 0, y: y)) } } }
        /// 换人：走的那行先淡完，来的再露出来。一起变的话，两个名字会叠在一块
        private static let fade = 0.15
        func enter() {
            guard !Motion.isOff, window != nil, let layer else { return }
            let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + Self.fade; a.duration = Self.fade; a.fillMode = .backwards; layer.add(a, forKey: "enter")
        }
        func leave() { guard !Motion.isOff, window != nil else { return removeFromSuperview() }; NSAnimationContext.runAnimationGroup({ $0.duration = Self.fade; animator().alphaValue = 0 }, completionHandler: { [weak self] in MainActor.assumeIsolated { self?.removeFromSuperview() } }) }
    }
}

/// 自己滚的一块：给多高就多高，放不下就滚；上面、下面还有没露出来的，那一边就淡掉一截，看得出还能滚。
/// 从页的左边摆到右边（宽 400），里面的还是从 20 到 380：滚动条画在右边的留白里，有没有它里面都一样宽，滚轮在两边也管用。
/// 里面那块变高变矮了（多一行、少一行），下一次刷新时跟上。
public final class Reel: Box {
    let scroll = ThinScroll(), top = Fade(), bottom = Fade()
    private let body: Box, page = Box(), edges = Edges()
    /// 滚到头时，最后一行下面留多少
    private static let rest: CGFloat = 14
    private final class Edges: Box { override func hitTest(_ point: NSPoint) -> NSView? { nil } }

    public init(_ body: Box, ink: Ink) {
        self.body = body; super.init(CGRect(x: 0, y: 0, width: PanelPage.width, height: 0))
        page.add(body, PanelPage.margin, 0); scroll.documentView = page; scroll.contentView.postsBoundsChangedNotifications = true; addSubview(scroll); addSubview(edges)
        // 底下挨着面板的圆角，滚动条到那儿以前就停
        scroll.scrollerInsets = NSEdgeInsets(top: 0, left: 0, bottom: Self.rest, right: 0)
        for f in [top, bottom] { f.colors = [ink.paper, ink.paper.copy(alpha: 0)!]; f.opacity = 0; edges.add(f) }; bottom.startPoint = CGPoint(x: 0.5, y: 1); bottom.endPoint = CGPoint(x: 0.5, y: 0)
        NotificationCenter.default.addObserver(self, selector: #selector(dim), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }
    override public func setFrameSize(_ s: NSSize) { super.setFrameSize(s); lay() }
    override public func refresh(_ feed: Feed) { super.refresh(feed); body.refresh(feed); lay() }

    private func lay() {
        let high = body.frame.maxY + Self.rest, isTall = high > bounds.height
        page.setFrameSize(NSSize(width: bounds.width, height: max(high, bounds.height))); scroll.frame = bounds; edges.frame = bounds
        // 滚动条用得着时才建，光有它就多占 0.7 MB。淡掉的两截都不盖着它
        if scroll.hasVerticalScroller != isTall { scroll.hasVerticalScroller = isTall }; scroll.verticalScrollElasticity = isTall ? .allowed : .none
        top.frame = CGRect(x: 0, y: 0, width: bounds.width - 10, height: 12); bottom.frame = CGRect(x: 0, y: bounds.height - 32, width: bounds.width - 10, height: 32); dim()
    }
    @objc private func dim() {
        let seen = scroll.contentView.bounds; top.opacity = seen.minY > 2 ? 1 : 0; Motion.set(bottom, "opacity", to: Float(page.frame.height - seen.maxY > Self.rest ? 1 : 0), 0.16)
    }
}

extension Proc {
    /// 好几个同名的命令行工具合成的一行，没有主进程，一退就全退了
    var isBunch: Bool { !children.isEmpty && path?.hasSuffix(".app") != true }
}
