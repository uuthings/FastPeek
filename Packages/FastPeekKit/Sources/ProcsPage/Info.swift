import AppKit
import Core
import Kit

/// 详情卡里写的：表里放不下的那些。只挑字，不碰界面
nonisolated struct Facts: Equatable {
    struct Item: Equatable { var name: String, value: String, note = "", isUnknown = false }
    /// 名字下面那一句
    var note = "", items: [Item] = []

    init(_ l: Roster.Line, _ r: Roster, _ d: ProcDetail, version: String?) {
        let p = l.proc, memory = p.memory.map { Format.memory($0).text }
        // 0 号是“系统”那一行：总占用减掉列出来的，剩下的都算在它头上
        if p.id == 0 { note = L("多个进程合计"); add(L("内存"), memory); add(L("包含内容"), L("包含无法读取和短时运行的进程")); return }

        let whose = l.owner ?? (l.key.child == nil ? nil : r.app(of: l))
        note = whose.flatMap { $0.name == p.name ? nil : L("属于 %@", $0.name) } ?? l.refusal ?? [version.map { L("版本 %@", $0) }, p.children.count > 1 ? L("%d 个进程", p.children.count) : L("1 个进程")].compactMap { $0 }.joined(separator: L("，"))
        add(L("内存"), memory, d.peak.map { L("最高 %@", Format.memory($0).text) })
        add(L("累计读写"), d.read.flatMap { a in d.written.map { L("读 %@，写 %@", Format.storage(a).text, Format.storage($0).text) } })
        add(L("CPU 用时"), p.seconds.map(Self.span))
        add(L("运行时间"), p.started.map { Roster.age(r.time.timeIntervalSince($0)) }, p.started.map { Self.opened($0, r.time) })
        add(L("进程号"), l.isBunch ? L("%@ 起", String(p.id)) : String(p.id), d.threads.map { $0 == 1 ? L("1 个线程") : L("%d 个线程", $0) })
        if let who = d.opener {
            let name = switch who { case .app(let n): n; case .system: L("系统"); case .kernel: L("系统内核") }
            add(L("打开来源"), name, d.user.map { switch $0 { case .me: L("当前用户"); case .system: L("系统用户"); case .other: L("其他用户") } })
        }
        let ports = d.ports.isEmpty ? l.ports.map(\.number).sorted() : d.ports
        if !ports.isEmpty { add(L("占用端口"), ports.prefix(6).map { String($0) }.joined(separator: L("、")), ports.count > 6 ? L("等 %d 个", ports.count) : nil) }
        // 自己的文件夹写成 ~
        if let path = p.place { add(L("文件位置"), (path as NSString).abbreviatingWithTildeInPath) }
    }
    private mutating func add(_ name: String, _ value: String?, _ note: String? = nil) {
        items.append(Item(name: name, value: value ?? L("无法读取"), note: value == nil ? "" : note ?? "", isUnknown: value == nil))
    }

    /// 一共用了多少 CPU
    static func span(_ seconds: Double) -> String {
        let m = Int(seconds / 60), h = m / 60
        if m < 1 { return L("不到 1 分") }
        return h < 1 ? L("%d 分", m) : h < 48 ? L("%d 小时 %d 分", h, m % 60) : L("%d 天 %d 小时", h / 24, h % 24)
    }
    /// 打开于今天 14:20；打开于 12 月 19 日 8:30
    static func opened(_ t: Date, _ now: Date, _ c: Calendar = .current) -> String {
        let back = c.dateComponents([.day], from: c.startOfDay(for: t), to: c.startOfDay(for: now)).day ?? 0
        return L("打开于%@ %@", back < 1 ? L("今天", of: "句中") : back < 2 ? L("昨天", of: "句中") : (Tongue.isChinese ? " " : "") + Format.date(t, calendar: c), Format.clock(t, calendar: c))
    }
}

/// 详情卡：浮在那一行旁边，宽 344，有几行就多高。开着时每来一份数就跟着换
final class InfoCard: Box {
    static let width: CGFloat = 344
    /// 底下那几个按钮、右上角的叉
    var onTool: ((Tool) -> Void)?, onFind: (() -> Void)?, onClose: (() -> Void)?
    /// 按 Tab 依次走到的
    var stops: [Press] { (find.map { [$0] } ?? []) + tools + [close] }
    private let ink: Ink, plate: Plate, icon = Layer(), title = TextLine(), note = TextLine(), use = TextLine(), wave: Wave, close: IconButton, voice = Voice()
    private var lines: [TextLine] = [], find: PushButton?, tools: [PushButton] = [], who: (key: Roster.Key, path: String?, can: Bool)?, version: String?
    private(set) var facts: Facts?

    init(_ ink: Ink) {
        self.ink = ink; plate = Plate(ink, ink.float, radius: 14, lift: .float, edge: ink.hair); wave = Wave(width: Self.width - 32, height: 40, ink: ink); close = IconButton(.close, L("收起"), small: true, ink: ink)
        super.init(CGRect(x: 0, y: 0, width: Self.width, height: 0)); add(plate)
        icon.frame = CGRect(x: 16, y: 18, width: 32, height: 32); add(icon); add(title, 60, 31); add(note, 60, 48.5); add(close, 310, 12)
        add(TextLine(L("CPU，最近一分钟"), Fonts.text(Size.note), ink.ink2), 16, 82); add(use, Self.width - 16, 82, .right); add(wave, 16, 92); addSubview(voice)
        close.onPress = { [weak self] in self?.onClose?() }; setAccessibilityElement(true); setAccessibilityRole(.group)
    }
    // 点在卡片上不能漏给底下的行
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}

    func show(_ l: Roster.Line, _ r: Roster, _ d: ProcDetail) {
        let p = l.proc, now = (key: l.key, path: p.path, can: l.can(.quit)), isNew = who.map { $0 != now } ?? true
        if isNew { who = now; version = ProcDetail.version(of: p); icon.contents = AppIcon.big(l.owner ?? (l.isChild ? r.app(of: l) : nil) ?? p); build(l) }
        title.set(p.name, Fonts.text(Size.row, .semibold), ink.ink, limit: 238); use.set(Row.figure(r.value(p, .cpu), .cpu, ink.ink, ink))
        let past = r.lastMinute(l), first = Roster.points - past.count
        wave.set(past, at: past.indices.map { Double(first + $0) / Double(Roster.points - 1) }, min: 0, max: max(past.compactMap { $0 }.max() ?? 0, 0.01))
        let new = Facts(l, r, d, version: version); guard isNew || new != facts else { return }; facts = new
        write(new); setAccessibilityLabel(L("%@ 的详情", p.name)); voice.read(([p.name, new.note] + new.items.map { $0.name + " " + $0.value + " " + $0.note }).joined(separator: L("，")))
    }

    private func write(_ f: Facts) {
        let small = Fonts.text(Size.note), body = Fonts.text(Size.body), x: CGFloat = 96, room = Self.width - 16 - x; var n = 0, y: CGFloat = 148
        func put(_ runs: [TextLine.Run], _ x: CGFloat) { if n == lines.count { lines.append(add(TextLine())) }; lines[n].set(runs); lines[n].put(x, y + 14); n += 1 }
        note.set(f.note, small, ink.ink2, limit: 238)
        for i in f.items {
            put([.init(i.name, small, ink.ink2, limit: x - 24)], 16)
            // 写不下就折行，路径特别长的掐中间。后面那句小字放得下就跟着，放不下另起一行
            let all = ProcsPane.width(i.value, body) <= room ? [i.value] : ProcsPane.short(i.value, body, room * 4 - 60).folded(body, room, lines: 4).filter { !$0.isEmpty }
            let tail = i.note.isEmpty ? 0 : ProcsPane.width(i.note, small) + 6, fits = ProcsPane.width(all.last!, body) + tail <= room
            for (k, s) in all.enumerated() {
                if k > 0 { y += 19 }
                put([.init(s, body, i.isUnknown ? ink.ink2 : ink.ink, limit: room)] + (k == all.count - 1 && fits && tail > 0 ? [.init(i.note, small, ink.ink2, gap: 6)] : []), x)
            }
            if !fits { y += 19; put([.init(i.note, small, ink.ink2, limit: room)], x) }
            y += 25
        }
        for l in lines.dropFirst(n) { l.set([]) }
        voice.frame = CGRect(x: 16, y: 12, width: 288, height: y - 18); y += 10
        if find != nil || !tools.isEmpty {
            // 退出和强制退出靠右，在访达里打开靠左；字长了一排放不下，它自己占上面一排
            var right = Self.width - 16
            if let find { find.setFrameOrigin(NSPoint(x: 16, y: y)); if find.frame.width + tools.reduce(0, { $0 + $1.frame.width + 8 }) > right - 16 { y += 36 } }
            for b in tools.reversed() { right -= b.frame.width; b.setFrameOrigin(NSPoint(x: right, y: y)); right -= 8 }
            y += 44
        }
        setFrameSize(NSSize(width: Self.width, height: y)); plate.frame = bounds
    }
    /// 底下的按钮。退不了的只剩“在访达里打开”，文件在哪也不知道就都没有
    private func build(_ l: Roster.Line) {
        ([find].compactMap { $0 } + tools).forEach { $0.removeFromSuperview() }
        find = l.proc.path.map { _ in PushButton(L("在访达里打开", of: "软件"), icon: .folder, ink: ink) { [weak self] in self?.onFind?() } }
        tools = !l.can(.quit) ? [] : [Tool.quit, .kill].map { t in PushButton(t.title, t == .kill ? .red : .plain, icon: t.icon, ink: ink) { [weak self] in self?.onTool?(t) } }
        ([find].compactMap { $0 } + tools).forEach(addSubview)
    }
    /// 冒出来，和问一句的那张一样
    func appear() {
        guard !Motion.isOff else { return }
        for (k, from, to) in [("opacity", 0.0, 1.0), ("transform.translation.y", -4, 0)] {
            let a = CABasicAnimation(keyPath: k); a.fromValue = from; a.toValue = to; a.duration = Motion.fast; a.timingFunction = Motion.ease; layer!.add(a, forKey: k)
        }
    }
}

private extension AppIcon {
    /// 32 点的。平时那份只有 20 点，放大了发虚
    static func big(_ p: Proc) -> CGImage {
        let small = image(p); guard let path = p.path, p.isApp, small !== system, stand[p.name] == nil else { return small }
        var r = CGRect(x: 0, y: 0, width: 64, height: 64); return NSWorkspace.shared.icon(forFile: path).cgImage(forProposedRect: &r, context: nil, hints: nil) ?? small
    }
}
