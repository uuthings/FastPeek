import AppKit
import Core
import Kit

/// 面板的主页。上半截是现在，下半截是你点的那一项：刚才怎么样、是谁占的。
/// 位置照网页定稿，从整页的左上角算起。
final class MainPage: PanelPage {
    /// 选中的那一项
    private(set) var topic: Topic
    var onPick: (Topic) -> Void = { _ in }, onClock: () -> Void = {}
    /// 从过热提醒过来：第一行直接露出“退出”。换到别的项就不用了
    private var hint: Bool
    /// 暂停时数和图灰一档，城市、选中的名字和按钮还用平时的颜色
    private let settings: Settings, lit: Ink, foot = Box(PanelPage.width, 40)
    let clock: ClockRow?
    private var picks: [Pick] = [], lower: Box?, none: TextLine?, plan: Plan?

    /// 上半截怎么排：中间一个大的，两边各一列小的，下面两块有进有出的。关掉的模块、这台电脑没有的都不出现
    struct Plan: Equatable {
        var centre: Topic?, left: [Topic], right: [Topic], flows: [Topic]
        var all: [Topic] { (centre.map { [$0] } ?? []) + left + right + flows }
        /// 上面没有圈，两块流量就顶上去
        var flowTop: CGFloat { centre == nil ? 20 : 240 }
        /// 上半截到哪儿为止。一类都没开时只有一句话
        var bottom: CGFloat { !flows.isEmpty ? flowTop + 79 : centre == nil ? 64 : 216 }
        /// 下半截从哪儿开始：中间可能夹着时钟那一行
        func low(_ v: Settings) -> CGFloat { bottom + (ClockRow.isShown(v) ? 63 : 26) }
        /// 整页多高。不用摆出来就算得出：细项、时钟照着它来，直接打开的也一样高
        func height(_ v: Settings) -> CGFloat { (all.isEmpty ? bottom + (ClockRow.isShown(v) ? 45 : 0) : low(v) + 152 + CGFloat(v.panelRows) * 26) + 48 }
        init(_ s: Snapshot, off: Set<Topic> = []) {
            let on = [Topic.temperature, .cpu, .gpu, .memory, .battery].filter { !off.contains($0) && ($0 != .battery || s.battery != nil) }
            // 中间放温度，读不到时换成 CPU
            let big = s.cpu.temperature == nil && on.contains(.cpu) ? .cpu : on.first, rest = on.filter { $0 != big }
            centre = big; left = rest.filter { $0 != .memory && $0 != .battery }; right = rest.filter { $0 == .memory || $0 == .battery }
            // 一边空了，从另一边匀一个过来
            if left.isEmpty, right.count > 1 { left = [right.removeFirst()] } else if right.isEmpty, left.count > 1 { right = [left.removeLast()] }
            flows = [.network, .disk].filter { !off.contains($0) }
        }
    }
    /// 刚打开时选哪一项：最要紧的，一样要紧的照这个先后；都没事就是中间那项
    static func worst(_ s: Snapshot, off: Set<Topic> = []) -> Topic {
        let on = [Topic.temperature, .memory, .battery, .disk, .cpu, .gpu].filter { !off.contains($0) }, top = on.map(s.level).max() ?? .normal
        return on.first { top > .normal && s.level($0) == top } ?? Plan(s, off: off).all.first ?? .temperature
    }

    init(feed: Feed, ink: Ink, lit: Ink? = nil, act: PanelActions, topic: Topic, hint: Bool = false, settings: Settings = Settings()) {
        self.topic = topic; self.hint = hint; self.settings = settings; self.lit = lit ?? ink; clock = ClockRow.isShown(settings) ? ClockRow(settings, lit ?? ink) : nil
        super.init(feed: feed, ink: ink, act: act)
        if let clock { add(clock, 12, 0); clock.onPress = { [weak self] in self?.onClock() } }
        add(foot, 0, 0); links()
    }
    /// 网络那一块写着延迟
    override var needs: Set<Feed.Need> { [.basics, .sensors, .procs, .ping] }

    override func refresh(_ feed: Feed) {
        let now = Plan(feed.now, off: settings.off)
        if now != plan { plan = now; if !now.all.isEmpty, !now.all.contains(topic) { topic = Self.worst(feed.now, off: settings.off); onPick(topic) }; lay(now) }
        super.refresh(feed)
    }
    /// 从上到下摆一遍：上半截、时钟、下半截、底部。一类都没开就没有下半截
    private func lay(_ s: Plan) {
        upper(s); clock?.setFrameOrigin(NSPoint(x: 12, y: s.bottom + 16))
        none?.removeFromSuperlayer(); none = s.all.isEmpty ? add(TextLine(L("读数已全部停用，可在“设置”的“读数”中启用"), Fonts.text(), ink.ink2, limit: Self.content), 200, 46, .center) : nil
        if s.all.isEmpty { lower?.removeFromSuperview(); lower = nil } else { show() }
        let was = frame.height, h = s.height(settings); foot.setFrameOrigin(NSPoint(x: 0, y: h - 40)); setFrameSize(NSSize(width: Self.width, height: h)); if was > 0, was != h { onResize?() }
    }

    // MARK: 上半截

    private func upper(_ s: Plan) {
        picks.forEach { $0.removeFromSuperview() }; picks = s.centre.map { [big($0)] } ?? []
        // 只有一个的那列放在两排中间；两块流量只剩一块时也放中间
        for (column, x) in [(s.left, CGFloat(20)), (s.right, 316)] { for (i, t) in column.enumerated() { picks.append(small(t, x, column.count == 1 ? 72 : 20 + CGFloat(i) * 104)) } }
        for (i, t) in s.flows.enumerated() {
            let x: CGFloat = s.flows.count == 1 ? 114 : 20 + CGFloat(i) * 188
            picks.append(t == .network
                ? flow(t, x, s.flowTop, Mirror(.netUp, .netDown, width: 171, height: 36, ink: ink), (L("上传", of: "窄处"), .up), (L("下载", of: "窄处"), .down)) { $0.tint = $1 }
                : flow(t, x, s.flowTop, Parts(width: 172, height: 12, ink: ink, tint: ink.arc) { let p = Parts.disk($0); return p.isEmpty ? [.init("", 1, .rest)] : p }, (L("写"), .write), (L("读"), .read)) { $0.tint = $1 })
        }
        picks.forEach { $0.isOn = $0.topic == topic }
    }
    private func pick(_ t: Topic, _ frame: CGRect) -> Pick {
        let p = add(Pick(t, frame, feed, ink, on: lit.accentText), frame.minX, frame.minY)
        p.onPress = { [weak self] in self?.choose(t) }; return p
    }
    /// 中间那个大的。温度是表盘，整机功耗写在底下的缺口里
    private func big(_ t: Topic) -> Pick {
        let p = pick(t, CGRect(x: 120, y: 20, width: 160, height: 196)), open = t == .temperature, ink = ink
        let d = p.add(Dial(t, size: 160, stroke: 7, ticks: true, ink: ink), 0, 0); p.disc(d.frame.insetBy(dx: 7, dy: 7))
        // 功耗归电池那一类管，关了就没有这一行
        let alone = settings.off.contains(.battery); p.add(Centred(Self.figure(t), size: 52, unit: 22, shift: 4, ink: ink), 80, open || alone ? 98 : 86)
        if !alone { let whole = p.add(TextLine(), 80, open ? 135 : 113, .center); p.live { whole.set([.init(L("整机"), Fonts.text(Size.note), ink.ink2)] + $0.now[.power].runs(20, ink.ink, unit: ink.ink2, unitSize: Size.note, before: 4)) } }
        p.add(p.title, 80, 179, .center); p.add(Word(size: Size.note, ink: ink, anchor: .center, limit: 220) { $0.now.remark(t) }, 80, 193)
        p.tint = { d.tint = $0 }; return p
    }
    private func small(_ t: Topic, _ x: CGFloat, _ y: CGFloat) -> Pick {
        let p = pick(t, CGRect(x: x, y: y, width: 64, height: 92)), d = p.add(Dial(t, size: 56, stroke: 4, ink: ink), 4, 0); p.disc(d.frame.insetBy(dx: 7, dy: 7))
        p.add(Centred(Self.figure(t), size: 18, unit: Size.note, shift: 1, ink: ink), 32, 34)
        // 小的那句放不下风扇转速
        p.add(p.title, 32, 75, .center); p.add(Word(size: Size.note, ink: ink, anchor: .center, limit: 84) { t == .temperature ? $0.now.heat : $0.now.remark(t) }, 32, 89)
        p.tint = { d.tint = $0 }; return p
    }
    private static func figure(_ t: Topic) -> Figure { switch t { case .temperature: .temperature; case .gpu: .gpu; case .memory: .memory; case .battery: .battery; default: .cpu } }
    /// 有进有出的两样：名字和一句话，一张小图，下面两个速度
    private func flow<G: Box>(_ t: Topic, _ x: CGFloat, _ y: CGFloat, _ graph: G, _ a: (String, Figure), _ b: (String, Figure), tint: @escaping (G, CGColor) -> Void) -> Pick {
        let p = pick(t, CGRect(x: x, y: y, width: 172, height: 79)); p.hoverBack(ink.over, inset: -8, radius: 12)
        p.add(p.title, 0, 13); p.add(Word(size: Size.note, ink: ink, anchor: .right, limit: 172 - p.title.width - 8) { $0.now.network.isOnline != false && Self.isMissing(t, $0) ? Remark(L("无法读取")) : $0.now.remark(t) }, 172, 13)
        p.add(graph, 0, 22 + ((36 - graph.frame.height) / 2).rounded())
        // 第二格从 94 起。英文的标签长，照最宽的数（三位数加 MB/s）算出了边，就把它往左收，两格之间至少留 8
        let names = [a, b].map { p.add(TextLine($0.0, Fonts.text(Size.note), ink.ink2), 0, 76) }, most: CGFloat = 48
        let gap = min(5, ((172 - names[0].width - names[1].width - most * 2 - 8) / 2).rounded(.down)), x = [0, min(94, (172 - names[1].width - gap - most).rounded(.down))]
        for (i, figure) in [a.1, b.1].enumerated() { names[i].put(x[i], 76); p.add(Number(figure, size: Size.row, ink: ink), x[i] + names[i].width + gap, 76) }
        p.tint = { tint(graph, $0) }; return p
    }

    /// 点一项：下半截换成它；再点一次就进细项
    func choose(_ t: Topic) {
        guard t != topic else { return act.detail(t) }
        topic = t; hint = false; onPick(t); picks.forEach { $0.isOn = $0.topic == t }; show(); lower?.refresh(feed)
        guard !Motion.isOff, let l = lower?.subviews.last?.layer else { return }
        for (key, from) in [("opacity", 0), ("transform.translation.y", 5)] { let a = CABasicAnimation(keyPath: key); a.fromValue = from; a.duration = 0.2; a.timingFunction = CAMediaTimingFunction(name: .easeOut); l.add(a, forKey: key) }
    }

    // MARK: 下半截：每一项用最合适它的图

    private func show() {
        dismiss(); lower?.removeFromSuperview(); let n = settings.panelRows, tall = CGFloat(n) * 26
        let b = add(Box(360, 152 + tall), 20, plan?.low(settings) ?? 0), t = topic, ink = ink; lower = b
        let title = b.add(TextLine(t.name, Fonts.text(Size.body, .semibold), ink.ink), 0, 13), when = b.add(TextLine(), title.width + 7, 13)
        b.live { when.set(Self.when(t, $0.now), Fonts.text(Size.note), ink.ink2) }
        b.addSubview(link(t))
        // 换一项时，标题立刻换，下面这些淡入
        let rest = b.add(Box(360, 128 + tall), 0, 24), picture = rest.add(Box(360, 96), 0, 0), list = rest.add(ProcList(t.rank, count: n, ink: ink, cores: settings.perCoreCPU ? max(1, feed.machine.cores) : 1), 0, 128)
        graph(t, in: picture); rest.live { picture.isHidden = Self.isMissing(t, $0) }
        rest.add(TextLine(Self.who(t), Fonts.text(Size.body, .semibold), ink.ink), 0, 121)
        list.onQuit = act.quit; list.onKill = act.kill; list.hint = hint
        note(rest, 50) { Self.isMissing(t, $0) ? L("无法读取") : nil }
        // 刚开起来，名单要过一会儿才有：先占着位置。暂停着就等不来了，写明白
        if feed.procs.all.isEmpty, !settings.paused {
            let bones = rest.add(Self.bones(n, ink), 0, 131); rest.live { [weak bones] in if !$0.procs.all.isEmpty { bones?.removeFromSuperview() } }
        }
        let paused = settings.paused
        note(rest, 133 + (tall / 2).rounded()) { $0.procs.all.isEmpty ? paused ? L("暂无读数") : nil : $0.top(t.rank, 1).isEmpty ? Self.nobody(t.rank) : nil }
    }
    /// 名单占位的灰条：图标、名字、横条、数，n 行
    private static func bones(_ n: Int, _ ink: Ink) -> Bones {
        let names: [CGFloat] = [92, 56, 72, 40, 64]; var all: [CGRect] = []
        for i in 0..<n {
            let y = CGFloat(i) * 26, bar = max(12, 128 - CGFloat(i) * 32); all.append(CGRect(x: 0, y: y, width: 20, height: 20))
            for (x, w) in [(CGFloat(28), names[i % 5]), (168, bar), (304, 28)] { all.append(CGRect(x: x, y: y + 5, width: w, height: 10)) }
        }
        return Bones(all, ink: ink)
    }
    private func link(_ t: Topic) -> Press {
        let ink = lit, text = TextLine(L("详情页"), Fonts.text(), ink.ink2), w = 6 + ceil(text.width) + 2 + 11 + 4
        let p = Press(CGRect(x: 364 - w, y: -4, width: w, height: 24), label: L("%@的详情页", t.name)) { [weak self] in self?.act.detail(t) }, arrow = Glyph(.next, 11, 1.7, ink.ink2)
        p.add(text, w - 17, 17, .right); p.add(arrow, w - 15, 6.5)
        p.onHover = { let c = $0 ? ink.ink : ink.ink2; text.set(L("详情页"), Fonts.text(), c); arrow.color = c }; return p
    }
    /// 占用一秒一变，看最近一两分钟；温度和电量变得慢，看今天；内存和磁盘看由哪几块组成
    private func graph(_ t: Topic, in b: Box) {
        let w = Self.content
        switch t {
        case .temperature: b.add(DayGraph(.cpuTemperature, width: w, height: 74, max: Snapshot.dial.upperBound, cuts: .heat, ink: ink, show: Format.degree), 0, 0); b.add(Graphs.hours(w, ink: ink), 0, 78)
        case .battery: b.add(DayGraph(.battery, width: w, height: 74, cuts: .juice, peak: false, ink: ink), 0, 0); b.add(Graphs.hours(w, ink: ink), 0, 78)
        case .cpu, .gpu: b.add(UseGraph(t == .cpu ? .cpu : .gpu, height: 74, ink: ink), 0, 0); b.add(Graphs.seconds(w, ink: ink), 0, 78)
        case .network: b.add(DuoGraph((.netUp, L("上传")), (.netDown, L("下载")), height: 92, ink: ink, show: Format.net), 0, 0)
        case .memory, .disk:
            let parts = t == .memory ? Parts.memory : Parts.disk
            b.add(Parts(width: w, height: 22, ink: ink, parts), 0, 13)
            b.add(Graphs.legend(w, ink: ink, parts) { t == .memory ? String(format: "%.1f", $0 / 1_073_741_824) : String(Int(($0 / 1e9).rounded())) }, 0, 47)
        }
    }
    /// 没东西可画时在正中写一句，不留一块空白
    private func note(_ b: Box, _ baseline: CGFloat, _ say: @escaping (Feed) -> String?) { b.add(Word(size: Size.note, ink: ink, anchor: .center, limit: 340) { Remark(say($0) ?? "") }, 180, baseline) }

    static func isMissing(_ t: Topic, _ f: Feed) -> Bool {
        let s = f.now
        return switch t {
        case .temperature: s.cpu.temperature == nil && f.day.curves[.cpuTemperature]?.contains { $0.value != nil } != true
        case .cpu: s.cpu.use == nil
        case .gpu: s.gpu.use == nil
        case .memory: s.memory.use == nil
        case .battery: s.battery == nil
        case .network: s.network.down == nil && s.network.up == nil
        case .disk: s.disk.main == nil
        }
    }
    static func when(_ t: Topic, _ s: Snapshot) -> String {
        switch t {
        case .temperature, .battery: L("今天")
        case .cpu, .gpu, .network: Graphs.span()
        case .memory: s.memory.total > 0 ? L("共 %@", Format.memory(s.memory.total).text) : ""
        case .disk: s.disk.main.map { L("共 %@", Format.storage($0.total).text) } ?? ""
        }
    }
    static func who(_ t: Topic) -> String {
        switch t {
        case .temperature, .battery: L("耗电最高")
        case .cpu: L("CPU 占用最高")
        case .gpu: L("GPU 占用最高")
        case .memory: L("内存占用最高")
        case .network: L("网络占用最高")
        case .disk: L("读写最高")
        }
    }
    /// 名单是空的时候写什么
    static func nobody(_ r: Rank) -> String {
        switch r {
        case .power: L("暂无耗电数据")
        case .cpu: L("没有软件占用 CPU")
        case .gpu: L("没有软件使用 GPU")
        case .memory: L("暂无内存数据")
        case .net: L("没有软件使用网络")
        case .io: L("没有软件读写磁盘")
        }
    }

    // MARK: 底部：去大窗口的四页，和版本号

    private func links() {
        var x: CGFloat = 18; let ink = lit
        for (glyph, name, page) in [(Glyph.Name.list, L("进程"), WindowPage.procs), (.history, L("历史"), .history), (.deck, L("机身"), .body), (.gear, L("设置"), .general)] {
            let text = TextLine(name, Fonts.text(Size.note), ink.ink2), icon = Glyph(glyph, 14, 1.4, ink.ink2), w = 18 + ceil(text.width)
            // 能点的地方比字大一圈，正好接着旁边那个
            let p = foot.add(Press(CGRect(x: 0, y: 0, width: w + 16, height: 32), label: name) { [weak self] in self?.act.open(page, nil) }, x - 8, 0)
            p.add(icon, 8, 9); p.add(text, 26, 20); p.onHover = { let c = $0 ? ink.ink : ink.ink2; text.set(name, Fonts.text(Size.note), c); icon.color = c }
            x += w + 16
        }
        foot.add(TextLine(Self.version, Fonts.text(Size.note), ink.ink2), 380, 20, .right)
    }
    /// 预览程序没有版本号
    private static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
}

/// 上半截能点的一项。选中时图形和名字换成强调色，过线了还是橙和红
private final class Pick: Press {
    let topic: Topic, title: TextLine
    var tint: (CGColor) -> Void = { _ in }
    private let feed: Feed, ink: Ink, on: CGColor
    init(_ t: Topic, _ frame: CGRect, _ feed: Feed, _ ink: Ink, on: CGColor) {
        topic = t; self.feed = feed; self.ink = ink; self.on = on; title = TextLine(t.name, Fonts.text(Size.body, .semibold), ink.ink)
        super.init(CGRect(origin: .zero, size: frame.size), label: t.name)
    }
    /// 鼠标停着时垫一块圆的底，在圈和字的下面
    func disc(_ r: CGRect) { let b = add(Layer()); b.backgroundColor = ink.over; b.frame = r; b.cornerRadius = r.width / 2; b.opacity = 0; b.zPosition = -1; onHover = { Motion.set(b, "opacity", to: $0 ? 1 : 0, Motion.fast) } }
    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            title.set(topic.name, Fonts.text(Size.body, .semibold), isOn ? on : ink.ink); tint(isOn ? ink.accent : ink.arc); setAccessibilitySelected(isOn)
        }
    }
    /// 名字后面接上现在是多少，念的时候才取
    override func accessibilityLabel() -> String? {
        let s = feed.now, numbers: [Figure] = switch topic { case .temperature: [.temperature]; case .cpu: [.cpu]; case .gpu: [.gpu]; case .memory: [.memory]; case .battery: [.battery]; case .network: [.up, .down]; case .disk: [.write, .read] }
        return ([topic.name] + numbers.map { s[$0].text } + [s.remark(topic).text]).filter { !$0.isEmpty }.joined(separator: L("，"))
    }
}

/// 圈中间的数。居中的只是数字：度的圈挂在它右上角，不算进去；百分号小一号，和数字一起居中，再往右挪一点（shift），看着才在正中。
/// 不给位数多的时候留地方，留了平时就偏到一边
private final class Centred: Box {
    init(_ figure: Figure, size: CGFloat, unit: CGFloat, shift: CGFloat, ink: Ink) {
        super.init(.zero); let line = add(TextLine(), 0, 0)
        live { f in
            let a = f.now[figure], r = a.runs(size, ink.ink, unit: ink.ink2, unitSize: unit); line.set(r)
            if a.unit == "°" { line.put(-(a.number as NSString).size(withAttributes: [.font: r[0].font]).width / 2, 0) } else { line.put(a.unit.isEmpty ? 0 : shift, 0, .center) }
        }
    }
}

/// 自己选了主时区，或者加了城市，才有这一行：各是几点，最多三个，靠左、居中、靠右。主时区排第一，选过的没加进城市也写；只有它一个时，右头写那边几月几日。
/// 地方窄，“主时区”“本机”写成字。开了“显示秒”也不写秒，点进去的大钟上才写
final class ClockRow: Press {
    typealias Place = (name: String, mark: String, day: String, time: Amount)
    static func isShown(_ s: Settings) -> Bool { s.homeCity != nil || !s.cities.isEmpty }
    private let settings: Settings, ink: Ink, home: TimeZone, system: TimeZone
    private var cities: [(zone: TimeZone, name: String, mark: String)] = [], lines: [TextLine] = [], date: TextLine?, isApart: Bool?, minute = 0
    /// 两个之间至少隔多远
    private static let gap: CGFloat = 9
    init(_ s: Settings, _ ink: Ink, home: TimeZone = HomeZone.now, system: TimeZone = HomeZone.system) {
        settings = s; self.ink = ink; self.home = home; self.system = system
        super.init(CGRect(x: 0, y: 0, width: 376, height: 29), label: L("时钟")); hoverBack(ink.over, inset: 0, radius: 10); live { [weak self] in self?.show($0.clock) }
    }
    /// 写哪几座。夏令时开始、结束时，两边的钟会从一样变成不一样，“本机”要跟着写上、去掉
    private func choose(_ t: Date) {
        let apart = HomeZone.isApart(at: t, home: home, system: system); guard apart != isApart else { return }; isApart = apart
        let own = HomeZone.city(settings, home: home), here = apart ? HomeZone.here(settings, system: system).id : nil, all = HomeZone.order(settings, home: home)
        cities = ((settings.homeCity != nil && all.first?.id != own.id ? [own] : []) + all).prefix(3).map { ($0.timeZone, WorldClock.name($0), $0.id == own.id ? L("主时区", of: "标记") : $0.id == here ? L("本机", of: "标记") : "") }
        for l in lines + [date].compactMap({ $0 }) { l.removeFromSuperlayer() }; lines = cities.map { _ in add(TextLine(), 8, 19) }
        date = all.allSatisfy { $0.id == own.id } ? add(TextLine(), 368, 19, .right) : nil
    }
    private func show(_ t: Date) {
        let now = Int(t.timeIntervalSince1970) / 60; guard now != minute else { return }; minute = now
        choose(t); var c = Calendar(identifier: .gregorian); c.timeZone = home
        let list = cities.map { c -> Place in let d = WorldClock.day(c.zone, from: home, at: t); return (c.name, c.mark, d == 0 ? "" : d < 0 ? L("昨天", of: "窄处") : L("明天", of: "窄处"), WorldClock.amount(t, c.zone, settings.hours)) }, day = date.map { _ in Format.date(t, "MMMdEEEE", calendar: c) }
        setAccessibilityLabel(([L("时钟")] + zip(cities, list).map { c, n in [n.name, n.mark, n.day, WorldClock.time(t, c.zone, settings.hours)].filter { !$0.isEmpty }.joined(separator: " ") } + [day].compactMap { $0 }).joined(separator: L("，")))
        if let day { date?.set(day, Fonts.text(Size.note), ink.ink2) }
        for (l, r) in zip(lines, Self.runs(list, ink, room: 360 - (date.map { $0.width + Self.gap } ?? 0))) { l.set(r) }; place()
    }
    /// 中间那个平时在正中，两边的伸过来了就让一让
    private func place() {
        let w = lines.map(\.width); if w.count > 2 { lines[2].put(368, 19, .right) }; guard w.count > 1 else { return }
        let left = 8 + w[0] + Self.gap + w[1] / 2, right = (w.count > 2 ? 368 - w[2] - Self.gap : 368) - w[1] / 2; lines[1].put(min(max(188, left), right), 19, .center)
    }
    /// 名字、标记、昨天或者明天、几点，几个合起来一共占这么宽。放不下时依次省：“本机”让给昨天、明天；标记都不写；昨天、明天都不写（只省一个，会以为那边是今天）；最后把长的名字截短
    static func runs(_ list: [Place], _ ink: Ink, room: CGFloat) -> [[TextLine.Run]] {
        let font = Fonts.text(Size.note), room = room - gap * CGFloat(list.count - 1); func wide(_ r: [[TextLine.Run]]) -> CGFloat { r.reduce(0) { $0 + TextLine($1).width } }
        func write(_ words: (Place) -> [String]) -> [[TextLine.Run]] { list.map { c in ([c.name] + words(c).filter { !$0.isEmpty }.map { " " + $0 }).map { .init($0, font, ink.ink2) } + c.time.runs(Size.row, ink.ink, unit: ink.ink2, unitSize: Size.note, before: 6) } }
        var out: [[TextLine.Run]] = []; for words: (Place) -> [String] in [{ [$0.mark, $0.day] }, { [$0.day.isEmpty ? $0.mark : $0.day] }, { [$0.day] }, { _ in [] }] { out = write(words); if wide(out) <= room { return out } }
        let over = wide(out) - room; guard over > 0 else { return out }
        // 短的名字照写，长的平分剩下的
        let names = out.map { wide([[$0[0]]]) }.sorted(); var left = names.reduce(0, +) - over, most = CGFloat.infinity
        for (i, w) in names.enumerated() { let share = left / CGFloat(names.count - i); if w > share { most = share; break }; left -= w }
        for i in out.indices { out[i][0].limit = max(0, most) }; return out
    }
}
