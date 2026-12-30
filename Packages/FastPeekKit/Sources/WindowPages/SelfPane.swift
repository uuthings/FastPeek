import AppKit
import Core
import Kit

/// 关于：软件自己的事都在这一页。叫什么、哪一版，更新，源码、官网、隐私说明和许可在哪
final class SelfPane: SettingsPane {
    private let update: UpdateLink, card: Sheet, news: PushButton
    private var refreshUpdate = {}, soon: Timer?
    /// 哪一版。预览里没有，出图前给一个
    static var version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    static var source: URL { URL(string: "https://github.com/uuthings/FastPeek")! }
    /// 用浏览器打开。测试里换掉
    static var visit: (URL) -> Void = { NSWorkspace.shared.open($0) }

    init(feed: Feed, ink: Ink, store: SettingsStore, update: UpdateLink) {
        self.update = update; news = PushButton(L("更新日志"), least: 80, ink: ink)
        card = Sheet(ink: ink); super.init(.me, feed: feed, ink: ink, store: store); list.put(card)
        card.rows = card.put(SettingRows(self, width: Sheet.room), x: 16, top: 16, bottom: 16)
        let u = card.rows.put(UpdateCard(Self.version, ink: ink, width: Sheet.room)); u.onAsk = { [weak self] in self?.ask(update, $0) }
        refreshUpdate = { [weak self, weak u] in
            u?.show(.init(update.state, Date())); self?.soon?.invalidate()
            // “刚刚”过一分钟就不对了，到时候换成几点查的
            if let good = update.state.clock.good, Date().timeIntervalSince(good) < 60 { self?.soon = .scheduledTimer(withTimeInterval: 61, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.refreshUpdate(); self?.lay() } } }
        }
        card.rows.pick(L("软件更新"), [(.auto, L("自动更新")), (.off, L("不更新"))], \.update) {
            $0.update == .auto ? L("每次打开时检查，运行期间每 24 小时检查一次。有新版时在菜单栏提示，点击后安装") : L("不自动检查，也不提示，可手动点击“检查更新”")
        }
        card.rows.put(news); news.onPress = { [weak self] in self?.showNews() }
        // 请人点个 Star：普通的白卡片，只有星是黄的
        let star = list.put(Sheet(ink: ink), gap: 16), gold = Ink.hex(ink.isDark ? 0xF2C94C : 0xEAB308), sign = Glyph(.star, 20, 1.5, gold); (sign.layer?.sublayers?.first as? Shape)?.fillColor = gold; star.sign = star.add(sign, 16, 0)
        star.rows = star.put(SettingRows(self, width: SettingsPane.wide - 64), x: 48, top: 6, bottom: 6)
        star.rows.row(L("FastPeek 是开源软件，欢迎在 GitHub 点 Star"), "", PushButton("GitHub", label: L("在 GitHub 中打开 FastPeek"), ink: ink) { Self.visit(Self.source) })
        // 软件之外的去处。按钮念这一行的名字
        let more = list.put(Sheet(ink: ink), gap: 16); more.rows = more.put(SettingRows(self, width: Sheet.room), x: 16, top: 6, bottom: 6)
        @discardableResult func row(_ name: String, _ button: String, note: String = "", go: @escaping () -> Void) -> PushButton { let b = PushButton(button, least: 80, label: name, ink: ink, press: go); more.rows.row(name, note, b); return b }
        row(L("官方网站"), L("打开")) { Self.visit(URL(string: "https://uuthings.com/products/fastpeek/")!) }
        row(L("反馈问题"), L("打开")) { Self.visit(Self.source.appending(path: "issues")) }
        row(L("隐私说明"), L("查看", of: "关于"), note: L("读数和历史仅保存在本机")) { Self.visit(Self.source.appending(path: "blob/main/PRIVACY.md")) }
        let terms = row(L("开源许可"), L("查看", of: "关于")) {}; terms.onPress = { [weak self, weak terms] in if let self, let terms { read(by: terms, L("开源许可"), Licenses(Licenses.text(), ink: ink)) } }
        update.onChange = { [weak self] in self?.refreshUpdate(); self?.lay() }; refreshUpdate(); sync()
    }
    override func leave() { super.leave(); update.onChange = nil; soon?.invalidate() }
    /// 从“去更新”点过来：滚到头，那张卡亮一圈。从“查看更新内容”点过来：打开更新日志
    override func point(to spot: Spot) {
        switch spot { case .update: scroll(to: card); card.light(); case .news: showNews(); default: break }
    }
    /// 不管从哪儿来的，关掉以后键盘都停在这个按钮上
    private func showNews() { read(by: news, L("更新日志"), News.page(Self.version, ink: ink)) }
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
/// 长一点的话、下了多少、改了什么写在这一排下面
final class UpdateCard: Box, Lays {
    /// 写什么话，按钮叫什么、点了做什么
    struct Words: Equatable {
        /// 走到了哪一步，写在版本后面；右边那一句；下面那一句
        var title = "", note = "", tip = "", button = "", look = PushButton.Look.plain, ask: UpdateState.Ask?
        /// 没成的，状态偏红；还不能点的按钮淡着，不拿走，字才不会左右跳
        var isBad = false, isWaiting = false
        /// 这一版改了什么；下了多少，0 到 1
        var what: [String] = [], done: Double?

        init(_ u: UpdateState, _ now: Date) {
            func size(_ b: Double) -> String { b >= 1e9 ? Format.storage(b).text : String(format: "%.1f MB", b / 1e6) }
            let new = u.found?.version ?? "", all = u.found?.bytes ?? 0, last = u.clock.good.map { L("上次检查：%@", now.timeIntervalSince($0) < 60 ? L("刚刚") : GeneralPane.when($0, now)) } ?? ""
            switch u.phase {
            case .loading: title = L("正在下载 %@", new); note = L("%@，共 %@", size(all * u.done), size(all)); button = L("取消"); ask = .cancel; done = u.done
            // 解开也只要几秒，停不下来，和换上当成一步说
            case .unpacking, .installing: title = L("正在安装"); note = L("即将重新打开"); button = L("取消"); isWaiting = true; done = 1
            case .checking, .idle:
                isWaiting = u.phase == .checking
                // 后台自己去查的时候，已经查到的新版、刚换上的那句照写，不闪一下
                if let f = u.found, u.trouble == nil { title = L("有新版 %@", f.version); note = L("大小 %@", size(f.bytes)); tip = L("更新后自动重新打开，设置和历史保持不变"); button = L("更新"); look = .go; ask = .install; what = Self.items(f.notes) }
                else if let f = u.swapped, u.trouble == nil { title = L("已更新"); note = L("刚刚完成"); button = L("关闭"); ask = .seen; what = Self.items(f.notes); isWaiting = false }
                else if isWaiting { title = L("正在检查"); note = last; button = L("检查更新"); ask = .check }
                else if let t = u.trouble { title = t.title; tip = t.note; note = t.again == .install ? L("大小 %@", size(all)) : last; button = L("重试"); ask = t.again; isBad = true }
                else { button = L("检查更新"); ask = .check; note = last; if last.isEmpty { title = L("尚未检查"); tip = L("仅查询版本，不发送电脑信息") } else { title = L("已是最新版本") } }
            }
        }
        /// 更新说明可能带网页标签，只留字，一条一行。中英两份写在一起：<ul lang="zh-Hans">…</ul><ul lang="en">…</ul>，照界面的语言挑一份。
        /// 清单里另有按语言分开写的办法，但 Sparkle 只看系统的语言，软件里换过就不对了
        static func items(_ all: String, isChinese: Bool = Tongue.isChinese) -> [String] {
            let s = all.matches(of: #/<ul lang="([^"]+)">(.*?)</ul>/#.dotMatchesNewlines()).first { $0.1.hasPrefix("zh") == isChinese }.map { String($0.2) } ?? all
            func plain(_ s: String) -> String {
                s.replacing(#/<[^>]+>/#, with: "").replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&amp;", with: "&")
                    .replacing(#/^\s*(?:[-*•·]\s+)?/#, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let list = s.matches(of: #/<li[^>]*>(.*?)</li>/#.dotMatchesNewlines()).map { plain(String($0.1)).replacing(#/\s*\n\s*/#, with: " ") }
            return (list.isEmpty ? s.replacing(#/<br[^>]*>|</p>|</h\d>/#, with: "\n").split(separator: "\n").map { plain(String($0)) } : list).filter { !$0.isEmpty }
        }
    }
    var onAsk: ((UpdateState.Ask) -> Void)?
    private(set) var now: Words?
    private let ink: Ink, version: String, button: PushButton, gate: Gate, bar: Meter, voice = Voice(), more = Voice()
    private var lines: [CALayer] = []

    init(_ version: String, ink: Ink, width: CGFloat) {
        self.ink = ink; self.version = version; button = PushButton(L("检查更新"), least: 80, ink: ink); gate = Gate(button); bar = Meter(width: width, ink: ink)
        super.init(CGRect(x: 0, y: 0, width: width, height: 64)); add(OwnIcon(64), 0, 0); add(TextLine("FastPeek", Fonts.text(Size.head, .semibold), ink.ink), 80, 27.5); addSubview(voice); addSubview(more); addSubview(gate); add(bar, 0, 80)
        button.onPress = { [weak self] in if let a = self?.now?.ask { self?.onAsk?(a) } }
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
        put(TextLine(w.title, bold, w.isBad ? ink.hot : ink.ink, limit: right - says.width - 16 - x), x, 50.5)
        var y: CGFloat = 64; if w.done != nil { bar.setFrameOrigin(NSPoint(x: 0, y: y + 16)); y += 22 }
        if !w.what.isEmpty || !w.tip.isEmpty { y += 16 }
        if !w.what.isEmpty { put(TextLine(L("更新内容"), bold, ink.ink), 0, y + 14.5); y = Dots.put(Array(w.what.prefix(12)), in: self, at: y + 20, width: wide, ink: ink) { lines.append($0) }; if !w.tip.isEmpty { y += 8 } }
        for s in w.tip.wrapped(font, wide) { put(TextLine(s, font, ink.ink2), 0, y + 13); y += 18 }
        voice.frame = CGRect(x: 0, y: 0, width: right, height: 64); voice.read(["FastPeek", own, w.title].filter { !$0.isEmpty }.joined(separator: L("，")), w.note)
        more.isHidden = w.what.isEmpty && w.tip.isEmpty; more.frame = CGRect(x: 0, y: 64, width: wide, height: max(0, y - 64)); more.read(w.what.isEmpty ? "" : L("更新内容"), w.what.prefix(12).joined(separator: L("；")), w.tip)
        // 下面那一行“软件更新”离这儿 12
        if frame.height != y + 12 { setFrameSize(NSSize(width: wide, height: y + 12)) }
    }
}
