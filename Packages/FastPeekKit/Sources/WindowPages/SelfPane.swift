import AppKit
import Core
import Kit

/// 关于：软件自己的事都在这一页。叫什么、哪一版、更新、更新日志、官网、源码、隐私说明和许可证在哪
final class SelfPane: SettingsPane {
    private let update: UpdateLink, card: Sheet, news: PushButton, foot: Box
    private var refreshUpdate = {}, soon: Timer?
    /// 更新日志底下那个“更新”。弹窗开着时后台又去查，这几秒按不动
    private weak var go: PushButton?
    /// 哪一版。预览里没有，出图前给一个
    static var version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    static var source: URL { URL(string: "https://github.com/uuthings/FastPeek")! }
    /// 用浏览器打开。测试里换掉
    static var visit: (URL) -> Void = { NSWorkspace.shared.open($0) }

    init(feed: Feed, ink: Ink, store: SettingsStore, update: UpdateLink) {
        self.update = update; news = PushButton(L("更新日志"), icon: .log, least: 80, ink: ink)
        // 隐私说明、用的哪种许可证：一年看不了一回，写成小灰字，在这一页最底下正中间
        let pad = CGSize(width: 8, height: 4); func file(_ name: String, _ path: String) -> TextButton { TextButton(name, gray: true, pad: pad, link: true, ink: ink) { Self.visit(Self.source.appending(path: "blob/main/" + path)) } }
        let a = file(L("隐私说明"), "PRIVACY.md"), b = file(L("Apache 2.0 许可证"), "LICENSE"), dot = Layer(); foot = Box(a.frame.width + 3 + b.frame.width, 24)
        foot.add(a, 0, 0); foot.add(b, a.frame.width + 3, 0); dot.frame = CGRect(x: a.frame.width, y: 10.5, width: 3, height: 3); dot.cornerRadius = 1.5; dot.backgroundColor = ink.tick2; foot.add(dot)
        card = Sheet(ink: ink); super.init(.me, feed: feed, ink: ink, store: store); paper.addSubview(foot); list.put(card)
        card.rows = card.put(SettingRows(self, width: Sheet.room), x: 16, top: 16, bottom: 16)
        let u = card.rows.put(UpdateCard(Self.version, ink: ink, width: Sheet.room)); u.onAsk = { [weak self] in self?.ask(update, $0) }; u.onSee = { [weak self] in self?.showNews(by: $0) }
        refreshUpdate = { [weak self, weak u] in
            let w = UpdateCard.Words(update.state, Date()); u?.show(w); self?.go?.isShut = !w.canInstall; self?.soon?.invalidate()
            // “刚刚”过一分钟就不对了，到时候换成几点查的
            if let good = update.state.clock.good, Date().timeIntervalSince(good) < 60 { self?.soon = .scheduledTimer(withTimeInterval: 61, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.refreshUpdate(); self?.lay() } } }
        }
        // 三个常去的地方。更新日志是弹窗，另外两个用浏览器打开
        news.onPress = { [weak self] in if let self { showNews(by: news) } }
        let site = PushButton(L("官方网站"), icon: .site, least: 80, ink: ink) { Self.visit(URL(string: "https://uuthings.com/products/fastpeek/")!) }
        let talk = PushButton(L("反馈问题"), icon: .talk, least: 80, ink: ink) { Self.visit(Self.source.appending(path: "issues")) }
        card.rows.put(Line([news, site, talk]), gap: 16)
        let auto = list.put(Sheet(ink: ink), gap: 16); auto.rows = auto.put(SettingRows(self, width: Sheet.room), x: 16, top: 6, bottom: 6)
        auto.rows.pick(L("软件更新"), [(.auto, L("自动更新")), (.off, L("不更新"))], \.update) {
            $0.update == .auto ? L("每次打开时检查，运行期间每 24 小时检查一次。有新版时在菜单栏提示，点击后安装") : L("不自动检查，也不提示，可手动点击“检查更新”")
        }
        // 请人点个 Star：普通的白卡片，只有星是黄的
        let star = list.put(Sheet(ink: ink), gap: 16), gold = Ink.hex(ink.isDark ? 0xF2C94C : 0xEAB308), sign = Glyph(.star, 20, 1.5, gold); (sign.layer?.sublayers?.first as? Shape)?.fillColor = gold; star.sign = star.add(sign, 16, 0)
        star.rows = star.put(SettingRows(self, width: SettingsPane.wide - 64), x: 48, top: 6, bottom: 6)
        star.rows.row(L("FastPeek 是开源软件，欢迎在 GitHub 点 Star"), "", PushButton("GitHub", label: L("在 GitHub 中打开 FastPeek"), ink: ink) { Self.visit(Self.source) })
        update.onChange = { [weak self] in self?.refreshUpdate(); self?.lay() }; refreshUpdate(); sync()
    }
    override func leave() { super.leave(); update.onChange = nil; soon?.invalidate() }
    /// 底下那行小字：和上面隔 16，离窗口底 16
    override var tail: CGFloat { 16 + foot.frame.height + 16 }
    /// 上面不够高时它沉在窗口底，长到放不下就跟在卡片后面
    override func lay() { super.lay(); foot.setFrameOrigin(NSPoint(x: ((paper.frame.width - foot.frame.width) / 2).rounded(), y: paper.frame.height - 16 - foot.frame.height)) }
    /// 从“去更新”点过来：滚到头，那张卡亮一圈。从面板的“查看更新内容”点过来：打开更新日志
    override func point(to spot: Spot) {
        switch spot { case .update: scroll(to: card); card.light(); case .news: showNews(by: news); default: break }
    }
    /// 打开更新日志。有新版还没装时，底下固定一排写大小和“更新”。by 是从哪儿点的，关掉以后键盘回到它
    private func showNews(by v: NSView) {
        let now = update.state, w = UpdateCard.Words(now, Date()); var foot: Reader.Foot?
        if w.ask == .install, let f = now.found {
            let b = PushButton(L("更新"), .go, least: 80, ink: ink); b.isShut = !w.canInstall; go = b; foot = (L("大小 %@，更新后自动重新打开", UpdateCard.Words.size(f.bytes)), b)
            b.onPress = { [weak self] in guard let self else { return }; dismiss(); ask(update, .install) }
        }
        read(by: v, L("更新日志"), News.page(News.list(now.found), now: Self.version, new: now.found?.version, ink: ink), foot: foot)
    }
}

/// 一张占满整页宽的卡片，里面一行一行往下排
private final class Sheet: Card, Lays {
    /// 里面能用多宽
    static let room = SettingsPane.wide - Card.pad * 2
    var rows: SettingRows!
    /// 左边单独一个图标，对着正中间
    var sign: NSView?
    private var top: CGFloat = 0, bottom: CGFloat = 0
    private let ring = Layer()
    init(ink: Ink) { super.init(CGRect(x: 0, y: 0, width: SettingsPane.wide, height: 0), ink: ink) }
    func put(_ r: SettingRows, x: CGFloat, top: CGFloat, bottom: CGFloat) -> SettingRows { self.top = top; self.bottom = bottom; return add(r, x, top) }
    func lay() {
        rows.lay(); let h = top + rows.frame.height + bottom; if frame.height != h { setFrameSize(NSSize(width: frame.width, height: h)); ring.frame = bounds }
        if let sign { sign.setFrameOrigin(NSPoint(x: sign.frame.minX, y: ((h - sign.frame.height) / 2).rounded())) }
    }
    /// 亮一圈，让人看见说的是哪一块
    func light() {
        guard !Motion.forcedOff else { return }
        if ring.superlayer == nil { ring.borderWidth = 2; ring.borderColor = ink.accent; ring.cornerRadius = 14; ring.opacity = 0; ring.zPosition = 1; ring.frame = bounds; add(ring) }
        let a = CAKeyframeAnimation(keyPath: "opacity"); a.values = [1, 1, 0]; a.keyTimes = [0, 0.55, 1]; a.duration = 1.4; ring.add(a, forKey: "light")
    }
}

/// 最上面一排：左边是图标、名字、哪一版，版本后面跟着更新走到了哪一步；右边一句时间、大小或进度，和能点的那个按钮。
/// 长一点的话、下了多少写在这一排下面。改了什么不写在这儿，点“查看更新内容”去更新日志里看，再长也不会把这一页撑开
final class UpdateCard: Box, Lays {
    /// 写什么话，按钮叫什么、点了做什么
    struct Words: Equatable {
        /// 走到了哪一步，写在版本后面；右边那一句；下面那一句
        var title = "", note = "", tip = "", button = "", look = PushButton.Look.plain, ask: UpdateState.Ask?
        /// 没成的，状态偏红；还不能点的按钮淡着，不拿走，字才不会左右跳
        var isBad = false, isWaiting = false
        /// 状态后面跟着“查看更新内容”；下了多少，0 到 1
        var hasNews = false, done: Double?
        /// 有新版等着装，这会儿就能点“更新”
        var canInstall: Bool { ask == .install && !isWaiting }

        static func size(_ b: Double) -> String { b >= 1e9 ? Format.storage(b).text : String(format: "%.1f MB", b / 1e6) }

        init(_ u: UpdateState, _ now: Date) {
            let new = u.found?.version ?? "", all = u.found?.bytes ?? 0, last = u.clock.good.map { L("上次检查：%@", now.timeIntervalSince($0) < 60 ? L("刚刚") : GeneralPane.when($0, now)) } ?? ""
            switch u.phase {
            case .loading: title = L("正在下载 %@", new); note = L("%@，共 %@", Self.size(all * u.done), Self.size(all)); button = L("取消"); ask = .cancel; done = u.done
            // 解开也只要几秒，停不下来，和换上当成一步说
            case .unpacking, .installing: title = L("正在安装"); note = L("即将重新打开"); button = L("取消"); isWaiting = true; done = 1
            case .checking, .idle:
                isWaiting = u.phase == .checking
                // 后台自己去查的时候，已经查到的新版、刚换上的那句照写，不闪一下
                if let f = u.found, u.trouble == nil { title = L("有新版 %@", f.version); note = L("大小 %@", Self.size(f.bytes)); button = L("更新"); look = .go; ask = .install; hasNews = true }
                else if u.swapped != nil, u.trouble == nil { title = L("已更新"); note = L("刚刚完成"); button = L("关闭"); ask = .seen; hasNews = true; isWaiting = false }
                else if isWaiting { title = L("正在检查"); note = last; button = L("检查更新"); ask = .check }
                else if let t = u.trouble { title = t.title; tip = t.note; note = t.again == .install ? L("大小 %@", Self.size(all)) : last; button = L("重试"); ask = t.again; isBad = true }
                else { button = L("检查更新"); ask = .check; note = last; if last.isEmpty { title = L("尚未检查"); tip = L("仅查询版本，不发送电脑信息") } else { title = L("已是最新版本") } }
            }
        }
    }
    var onAsk: ((UpdateState.Ask) -> Void)?
    /// 点了“查看更新内容”。给的是那几个字，弹窗关了键盘好回到它
    var onSee: ((NSView) -> Void)?
    private(set) var now: Words?
    private let ink: Ink, version: String, button: PushButton, gate: Gate, see: TextButton, bar: Meter, voice = Voice(), more = Voice()
    private var lines: [CALayer] = []

    init(_ version: String, ink: Ink, width: CGFloat) {
        self.ink = ink; self.version = version; button = PushButton(L("检查更新"), least: 80, ink: ink); gate = Gate(button); see = TextButton(L("查看更新内容"), pad: CGSize(width: 8, height: 4), ink: ink); bar = Meter(width: width, ink: ink)
        super.init(CGRect(x: 0, y: 0, width: width, height: 64)); add(OwnIcon(64), 0, 0); add(TextLine("FastPeek", Fonts.text(Size.head, .semibold), ink.ink), 80, 27.5); addSubview(voice); addSubview(see); addSubview(more); addSubview(gate); add(bar, 0, 80)
        button.onPress = { [weak self] in if let a = self?.now?.ask { self?.onAsk?(a) } }; see.onPress = { [weak self] in if let self { onSee?(see) } }
    }
    func show(_ w: Words) { guard w != now else { return }; now = w; button.set(w.button, w.look); gate.isOff = w.isWaiting; bar.isHidden = w.done == nil; bar.set(w.done ?? 0); lay() }
    func lay() {
        guard let w = now else { return }; gate.lay(); lines.forEach { $0.removeFromSuperlayer() }; lines = []
        let font = Fonts.text(Size.note), bold = Fonts.text(Size.body, .medium), wide = bounds.width; func put(_ t: TextLine, _ x: CGFloat, _ y: CGFloat, _ a: TextLine.Anchor = .left) { lines.append(add(t, x, y, a)) }
        // 右边：按钮一样宽，换状态时字的右边不动
        gate.setFrameOrigin(NSPoint(x: wide - gate.frame.width, y: 18)); let says = TextLine(w.note, font, ink.ink2), right = gate.frame.minX - 14; put(says, right, 36.3, .right)
        // 左边：版本是灰字，状态是正文的颜色，中间隔一个小点。预览里没有版本，就只写状态
        var x: CGFloat = 80, own = ""
        if !version.isEmpty { own = L("版本 %@", version); let v = TextLine(own, Fonts.text(), ink.ink2), dot = Layer(); put(v, x, 50.5); x += ceil(v.width) + 8; dot.frame = CGRect(x: x, y: 44, width: 4, height: 4); dot.cornerRadius = 2; dot.backgroundColor = ink.tick2; lines.append(add(dot)); x += 12 }
        let title = TextLine(w.title, bold, w.isBad ? ink.hot : ink.ink, limit: right - says.width - 16 - x - (w.hasNews ? 4 + see.frame.width : 0)); put(title, x, 50.5)
        see.isHidden = !w.hasNews; see.setFrameOrigin(NSPoint(x: (x + title.width + 4).rounded(), y: 34))
        var y: CGFloat = 64; if w.done != nil { bar.setFrameOrigin(NSPoint(x: 0, y: y + 16)); y += 22 }
        if !w.tip.isEmpty { y += 16 }
        for s in w.tip.wrapped(font, wide) { put(TextLine(s, font, ink.ink2), 0, y + 13); y += 18 }
        voice.frame = CGRect(x: 0, y: 0, width: right, height: 64); voice.read(["FastPeek", own, w.title].filter { !$0.isEmpty }.joined(separator: L("，")), w.note)
        more.frame = CGRect(x: 0, y: 64, width: wide, height: max(0, y - 64)); more.read(w.tip)
        if frame.height != y { setFrameSize(NSSize(width: wide, height: y)) }
    }
}
