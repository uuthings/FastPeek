import AppKit
import Core
import Kit
import Stress

/// 压力测试：把选中的压满，算出几分，看升温后慢多少、温度和风扇顶到多少。每压完一次存一条，以后能叠在图上比。
/// 分数、慢了多少、能和哪一次比，都由 StressScore 算，这里只管取数和写出来。
///
/// 开始以后自己记数，窗口被盖住也接着记。到时间、点停下、离开这一页、关窗、睡眠都会停；
/// 到时间另有一个定时器管，读数停了也照样停。
final class StressPane: SettingsPane {
    /// 真正去压的。预览和测试换成假的，不去压
    struct Engine {
        var start: (Int) -> Bool, stop: () -> Void
        /// 这次开始以来各算完多少，照 StressPart 的先后；自己一共用掉多少 CPU，一个核占满一秒算一秒
        var done: () -> [Double] = { [] }, spent: () -> Double = { 0 }
        /// 性能核（有超级核的，算超级核）最快多少兆赫
        var top: Double?
        static let real: Engine = {
            let clocks = Machine.topClocks.cores
            // 写成 map(Double.init) 会选中按位转的那个，数全成了 0.000…
            return Engine(start: { stress_start(Int32($0)) }, stop: { stress_stop() }, done: { var n = [UInt64](repeating: 0, count: 3); stress_done(&n); return n.map { Double($0) } }, spent: { OwnUse.usage(getpid())?.cpu ?? 0 }, top: clocks[.superb] ?? clocks[.performance])
        }()
    }
    /// 一秒一格。done 是这一秒里各算完多少，others 是别的软件占了整台电脑百分之几，第 0 格都没有
    struct Point: Equatable { var heat, speed, watts, fan: Double?, done: [StressPart: Double] = [:], others: Double? }
    enum Phase { case idle, running, done }
    override var needs: Set<Feed.Need> { [.basics, .sensors] }
    override var isBusy: Bool { phase == .running }

    private(set) var phase = Phase.idle, log: [Point] = []
    /// 以前压过的，近的在前
    private(set) var past: [Past] = []
    /// 选了什么、刚压出来的是什么。换深浅色时整页重搭，去看别的页再回来，都还在
    struct Kept {
        var picked: Set<Int>?, length = 300, log: [Point] = [], before: Point?
        /// 刚压完的这次记成了哪一条；正拿哪一条来比
        var mine: Int?, rival: Int?
    }
    static var kept = Kept()
    private var length = kept.length, began = 0.0, start = Date(), before = kept.before, mine = kept.mine, rival = kept.rival, picked: Set<Int>
    private let engine: Engine, stress: StressLog, clock: () -> Double, bits: [Int], names: [String]
    /// 正在压哪几样，加起来。GPU 用不了的，里头就没有它
    private lazy var on = parts
    /// 上次取数是哪一刻，那时各算完多少、自己用掉多少 CPU
    private var seen: (at: Double, done: [Double], spent: Double) = (0, [], 0)
    private var timer: Timer?, tokens: [NSObjectProtocol] = []
    /// 压着的时候告诉系统：窗口被盖住也别放慢我们，放慢了压出来的就不准
    private(set) var awake: NSObjectProtocol?

    private let set: Card, asks: Line, doing = TextLine(), what: Segments, time: Choice, go: PushButton, main: Card, big = TextLine(), says = [TextLine(), TextLine(), TextLine()], why: IconButton
    private let voice = Voice(CGRect(x: 16, y: 16, width: 844, height: 80)), facts: [(name: TextLine, value: TextLine, note: TextLine)], lanes: [Lane], key: Legend, chart: HeatChart, hint: TextLine
    private let body = Box(876, 0), now: NowCard, old: RunCard
    static let lengths = [60, 300, 600]
    /// 不到这么多秒的不记
    static let least = 10

    /// stress 是记录放在哪
    init(feed: Feed, ink: Ink, store: SettingsStore, stress: StressLog = StressLog(), engine: Engine = .real, clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.engine = engine; self.stress = stress; self.clock = clock; let m = feed.machine; weak var me: StressPane?
        // 有超级核的芯片，超级核和性能核是一起压的
        let fast = m.superCores + m.performanceCores, all: [(Int, String)] = [(1, m.superCores > 0 && m.performanceCores > 0 ? L("超级核和性能核 %d 个", fast) : m.superCores > 0 ? L("超级核 %d 个", fast) : L("性能核 %d 个", fast)), (2, L("能效核 %d 个", m.efficiencyCores)), (4, L("GPU %d 核", m.gpuCores))]
        let has = all.filter { $0.0 == 2 ? m.efficiencyCores > 0 : true }; bits = has.map(\.0); names = has.map(\.1); picked = Self.kept.picked ?? Set(has.indices)
        time = Choice(L("压测时长"), ink: ink) { Self.lengths.map(Self.words) } pick: { me?.length(Self.lengths[$0]) }
        // 问号离名字 6，离分段按钮 16（中间那个空的多隔出一份 8）。英文字长，分段按钮收窄一点，时长才不会伸到“开始”底下
        let title = Line([Label(L("压测项目"), ink), IconButton(help: Self.help(m), ink: ink)], gap: 6), last = Label(L("压测时长"), ink, before: 16)
        what = Segments(L("压测项目"), names, limit: 744 - title.frame.width - 16 - 8 - last.frame.width - 8 - time.frame.width, many: true, ink: ink) { me?.pick($0) }
        go = PushButton(L("开始"), .go, least: 84, ink: ink) { me?.press() }; asks = Line([title, Box(0, 0), what, last, time])
        set = Card(CGRect(x: 0, y: 0, width: 876, height: 60), ink: ink); main = Card(CGRect(x: 0, y: 76, width: 876, height: 360), ink: ink); why = IconButton(help: Self.how, ink: ink); facts = (0..<3).map { _ in (TextLine(), TextLine(), TextLine()) }
        // 三样平分；没有能效核的只有两样
        let n = CGFloat(bits.count), wide = ((844 - 24 * (n - 1)) / n / 2).rounded(.down) * 2, step = wide + (844 - wide * n) / (n - 1)
        // 英文的名字长：有一样写不下，就都换成短的
        let kinds = bits.compactMap(StressPart.init), isTight = kinds.contains { !Lane.fits(RunLine.name($0, m), Self.job($0), wide) }
        lanes = kinds.map { Lane(RunLine.name($0, m, short: isTight), full: RunLine.name($0, m), Self.job($0), width: wide, ink: ink) }
        key = Legend(ink: ink); chart = HeatChart(ink: ink); hint = TextLine(L("开始后显示温度曲线"), Fonts.text(), ink.ink2); now = NowCard(ink: ink); old = RunCard(machine: m, ink: ink)
        super.init(.stress, L("测试长时间满载时的速度和温度"), feed: feed, ink: ink, store: store); me = self

        list.put(body); for (v, x, y) in [(set, 0, 0), (main, 0, 76), (now, 0, Self.low), (old, 288, Self.low)] as [(Card, CGFloat, CGFloat)] { body.add(v, x, y) }
        set.add(asks, 16, 16); set.add(doing, 16, 34.5); set.add(go, 776, 16)
        main.add(big); says.forEach { main.add($0) }; for f in facts { main.add(f.name); main.add(f.value); main.add(f.note) }; main.add(voice, 16, 16); main.add(why, 0, 22)
        for (i, l) in lanes.enumerated() { main.add(l, 16 + step * CGFloat(i), 112) }; main.add(key, 16, 176); main.add(chart, 16, 208); main.add(hint, 420, 278.5, .center)
        chart.words = { [weak self] in self?.words(at: $0) }; key.onClose = { [weak self] in self?.against(nil) }; old.onPick = { [weak self] in self?.against($0) }
        past = stress.runs.map(Past.init)
        // 刚压完的那条在“通用”里被删掉了，图上也不留
        if let mine, !past.contains(where: { $0.id == mine }) { Self.kept.log = []; self.mine = nil }
        log = Self.kept.log; if !log.isEmpty { phase = .done }
        feed.on(.tick, self, inDark: true) { [weak self] in self?.tick() }
        lay(); onSync { [weak self] _ in self?.show() }; sync()
        // 窗口叫这一页重画，比上面那句早：先记再画，不然“最高”和曲线一直慢一秒。同一份读数记两遍不会多出一格
        live { [weak self] _ in self?.tick(); self?.show() }
    }
    /// 压测项目后面的问号：这一页测什么，每样平时干什么。第一行的名字和按钮一样，没有能效核的不列
    static func help(_ m: Machine) -> TipNote {
        TipNote(L("让选中的部件满载运行，记录温度、频率、功耗和风扇转速的变化，用于了解散热能力和持续性能。分数越高，速度越快。"),
                [.init(RunLine.name(.performance, m), L("处理高负载任务，如视频导出、代码编译和游戏"))] + (m.efficiencyCores > 0 ? [.init(L("能效核"), L("处理后台任务和日常轻量任务，功耗较低"))] : [])
                + [.init(L("GPU"), L("处理图形渲染、游戏画面，以及图像和视频运算")), .init(L("神经引擎"), L("暂不支持。系统未提供单独调用神经引擎的方式，无法对其单独进行压力测试"), isOff: true)])
    }
    /// 分数后面的问号：分数怎么来的，和谁比，“慢百分之几”又是和谁比
    static var how: TipNote {
        TipNote(L("让选中的部件反复做同一种计算，相同时间内完成得越多，分数越高。"),
                [.init(L("分数"), L("每个部件单独计分，相加得到总分。M2 Max 的 MacBook Pro 测试全部项目约 10000 分")), .init(L("与上次比较"), L("自动与上一次项目相同、时长相近的测试比较。也可在历史记录中选择一次进行比较")),
                 .init(L("升温后变慢"), L("与本次测试刚开始时的速度比较。慢 9% 表示原来 1 小时的任务，约需 1 小时 6 分钟"))])
    }
    private static func job(_ p: StressPart) -> String { switch p { case .performance: L("视频导出、游戏"); case .efficiency: L("后台、日常任务"); case .gpu: L("画面、图形处理") } }
    /// 下面那两张卡从多高开始。窗口拉高了，它们跟着变高
    private static let low: CGFloat = 452
    override func lay() {
        let h = max(180, bounds.height - PageHead.high - 36 - Self.low); body.setFrameSize(NSSize(width: 876, height: Self.low + h))
        if now.frame.height != h { now.setFrameSize(NSSize(width: 272, height: h)); old.setFrameSize(NSSize(width: 588, height: h)) }; super.lay()
    }

    // MARK: 开始和停下

    private func pick(_ i: Int) { if picked.contains(i) { if picked.count > 1 { picked.remove(i) } } else { picked.insert(i) }; again() }
    private func length(_ s: Int) { length = s; again() }
    /// 压完再换选项，就回到没开始的样子
    private func again() { if phase == .done { phase = .idle; log = []; mine = nil }; show() }
    private func press() { if phase == .running { finish() } else { begin() } }
    /// 拿哪一条来比，再点一下就不比了
    private func against(_ id: Int?) { rival = id == rival ? nil : id; show() }
    /// 选中的几样，加起来
    private var parts: Int { picked.reduce(0) { $0 | bits[$1] } }

    func begin() {
        Tips.hide()      // 这一行要换成“正在测试”，问号的说明卡跟着收
        on = engine.start(parts) ? parts : parts & ~StressPart.gpu.rawValue
        guard on != 0 else { return say(L("GPU 不可用，无法测试"), bad: true) }; if on != parts { say(L("GPU 不可用，仅测试其他项目")) }
        before = point(); log = []; mine = nil; phase = .running; began = clock(); start = feed.clock; seen = (began, engine.done(), engine.spent()); awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Stress test")
        // 自己说要读什么：窗口被盖住时，大窗口会把别的都停掉
        feed.need([.basics, .sensors], for: self)
        let t = Timer(timeInterval: Double(length), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.end() } }; RunLoop.main.add(t, forMode: .common); timer = t
        let center = NSWorkspace.shared.notificationCenter
        tokens = [center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.finish() } }]
        tick(); show()
    }
    /// 压到点了。定时器总比最后一秒的读数早到一点，先把那一格补上，才算压完
    private func end() { if phase == .running { fill(to: length) }; finish() }
    func finish() {
        guard phase == .running else { return }
        engine.stop(); phase = .done; if let awake { ProcessInfo.processInfo.endActivity(awake) }; awake = nil; timer?.invalidate(); timer = nil; tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver); tokens = []
        save(); feed.need([], for: self); show()
    }
    /// 半路停下的也记，照真的压了多久
    private func save() {
        let seconds = log.count - 1; guard seconds >= Self.least else { return }
        let r = StressRun(start: start, parts: on, planned: length, seconds: seconds, heat: log.map(\.heat), speed: log.map(\.speed), watts: log.map(\.watts), fan: log.map(\.fan), rates: rates, isBusy: isCrowded)
        guard stress.save(r) else { return say(L("保存失败"), bad: true) }
        let p = Past(r); past.removeAll { $0.id == p.id }; past.append(p); past.sort { $0.id > $1.id }; mine = p.id
    }
    override func leave() { super.leave(); finish(); Self.kept = Kept(picked: picked, length: length, log: log, before: before, mine: mine, rival: rival) }

    // MARK: 记

    private func point() -> Point {
        let s = feed.now; return Point(heat: s.cpu.temperature, speed: s.cpu.superMHz ?? s.cpu.performanceMHz, watts: s.power.system, fan: s.fans.compactMap(\.rpm).max())
    }
    /// 一秒一格，离哪一秒近就记在哪一格。同一格来了两份，记热的那份，不然大字会比“最高”还高
    func tick() {
        guard phase == .running else { return }
        let past = clock() - began, at = min(Int(past.rounded()), length)
        if at < log.count, case let p = point(), (p.heat ?? 0) > (log[at].heat ?? 0) { log[at] = Point(heat: p.heat, speed: p.speed, watts: p.watts, fan: p.fan, done: log[at].done, others: log[at].others) }
        fill(to: at); if past >= Double(length) { finish() }
    }
    /// 一直记到第几格。读数晚到了几秒，空着的几格都用这次的补上
    private func fill(to at: Int) {
        guard log.count <= at else { return }; var p = point(); if !log.isEmpty { work(&p) }
        while log.count <= at { log.append(p) }
    }
    /// 从上次取数到现在，平均每秒算完多少、别的软件占了多少。窗口被盖住时读数会晚到，所以除以真的隔了几秒
    private func work(_ p: inout Point) {
        let t = clock(), n = engine.done(), used = engine.spent(), gap = t - seen.at, was = seen; guard gap > 0 else { return }; seen = (t, n, used)
        for (i, k) in StressPart.allCases.enumerated() where on & k.rawValue != 0 && n.indices.contains(i) && was.done.indices.contains(i) { p.done[k] = (n[i] - was.done[i]) / gap }
        let m = feed.machine, cores = max(1, m.superCores + m.performanceCores + m.efficiencyCores); p.others = feed.now.cpu.use.map { max(0, $0 - (used - was.spent) / gap / Double(cores) * 100) }
    }
    /// 压着的每样每秒算完多少。第 0 格是空的
    private var rates: [StressPart: [Double?]] { Dictionary(uniqueKeysWithValues: StressPart.allCases.filter { on & $0.rawValue != 0 }.map { k in (k, log.map { $0.done[k] }) }) }
    /// 别的软件平均占了整台电脑一成以上，分数会偏低
    private var isCrowded: Bool { let v = log.compactMap(\.others); return !v.isEmpty && v.reduce(0, +) >= 10 * Double(v.count) }

    // MARK: 画

    static func clock(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }
    static func words(_ s: Int) -> String { s < 60 ? L("%d 秒", s) : s % 60 == 0 ? L("%d 分钟", s / 60) : L("%d 分 %d 秒", s / 60, s % 60) }
    /// 今天 20:14、昨天 20:14、12 月 18 日 20:14。一年多以前的写哪年，几点就不写了
    static func when(_ t: Date, now: Date, _ hours: HourStyle, _ c: Calendar = .current) -> String {
        let clock = WorldClock.time(t, c.timeZone, hours), and = Tongue.isChinese ? " " : ", "
        if c.isDate(t, inSameDayAs: now) { return L("今天 %@", clock) }
        if let y = c.date(byAdding: .day, value: -1, to: now), c.isDate(t, inSameDayAs: y) { return L("昨天 %@", clock) }
        return now.timeIntervalSince(t) <= 366 * 86_400 ? Format.date(t, calendar: c) + and + clock : Format.date(t, "yMMMd", calendar: c)
    }
    /// 单独写的时候：英文“today at 20:14”开头大写。中文、数字开头的不变
    static func alone(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    /// 蓝线：正在压、刚压完的是这次；都没有，就是最近的那次。刚压完的照存下来的算，和名单里那一行写的才一模一样
    private var blue: Shown? {
        if let p = mine.flatMap({ id in past.first { $0.id == id } }) { return Shown(p) }
        if log.isEmpty { return past.first.map(Shown.init) }
        let heat = log.map(\.heat), watts = log.map(\.watts), used = log.count - 1
        return Shown(id: nil, parts: on, seconds: phase == .running ? length : used, heat: heat, watts: watts, sum: Sum(heat: heat, watts: watts, fan: log.map(\.fan), score: StressScore(start: start, seconds: used, rates: rates), isBusy: isCrowded))
    }

    private func show() {
        let isOn = phase == .running, isNow = !log.isEmpty, p = point(), used = max(0, log.count - 1), tiny = Fonts.text(Size.note), hours = store.value.hours, today = feed.clock
        what.set(picked); time.set(Self.lengths.firstIndex(of: length) ?? 1); asks.lay(); asks.isHidden = isOn; doing.isHidden = !isOn
        doing.set([.init(L("正在测试"), tiny, ink.ink2), .init(zip(bits, names).filter { on & $0.0 != 0 }.map(\.1).joined(separator: L("、")), Fonts.text(Size.body, .semibold), ink.ink, gap: 8), .init(L("共 %@", Self.words(length)), tiny, ink.ink2, gap: 24)])
        go.set(isOn ? L("停止") : phase == .done ? L("重新测试") : L("开始"), isOn ? .plain : .go); go.setFrameOrigin(NSPoint(x: 860 - go.frame.width, y: 16))

        func day(_ s: Shown) -> String { s.id.map { Self.when(Date(timeIntervalSince1970: Double($0)), now: today, hours) } ?? "" }
        let b = blue, g = rival.flatMap { id in id == b?.id ? nil : past.first { $0.id == id } }.map(Shown.init), score = b?.sum.score
        // 和谁比：点了名单里哪条就和哪条，没点就和上一次一样的。压着的时候不比
        let to = isOn ? nil : score.flatMap { s in g.map { $0.sum.score.flatMap { s.isLike($0) ? $0 : nil } } ?? s.last(in: past.compactMap(\.sum.score)) }

        // 右头三个数，靠右。没有风扇的没有第三个。刚开窗口时风扇还没读到，记录里有转速的也算有，不然三个数会跳一下
        let hasFan = !feed.now.fans.isEmpty || b?.sum.fan != nil, three = facts(b?.sum, g?.sum), wide: [CGFloat] = hasFan ? [96, 108, 126] : [96, 108]; let left = 860 - wide.reduce(0, +) - 16 * CGFloat(wide.count - 1); var x = left
        for (i, (f, t)) in zip(facts, three).enumerated() {
            for l in [f.name, f.value, f.note] { l.isHidden = i >= wide.count }; guard i < wide.count else { continue }
            f.name.set(t.name, tiny, ink.ink2); f.name.put(x, 37.4); f.value.set(t.value); f.value.put(x, 63); f.note.set(t.note, tiny, ink.ink2, limit: wide[i] + 12); f.note.put(x, 82.8); x += wide[i] + 16
        }

        // 左边一个大字，旁边几行，上下对着正中间
        var title = "", lines: [(text: String, font: NSFont, color: CGColor, y: CGFloat)] = []; let strong = Fonts.text(Size.row, .semibold)
        if isOn {
            let a = p.heat.map(Format.degree) ?? Snapshot.unknown; title = L("当前温度") + " " + a.text; big.set(a.text, Fonts.number(Size.dial), color(Level.of(temperature: p.heat?.rounded())))
            lines = [(L("当前温度"), Fonts.text(), ink.ink, 49.8), (L("已进行 %@，剩余 %@", Self.words(used), Self.words(length - used)), tiny, ink.ink2, 71.6)]
        } else if let b {
            let a = score.map { Amount(String($0.total), L("分", of: "分数")) } ?? Snapshot.unknown; title = a.text; big.set(a.runs(Size.dial, score == nil ? ink.ink2 : ink.ink, unit: ink.ink2, unitSize: Size.head, gap: 2)); let room = left - 64 - ceil(big.width)
            lines = [(!isNow ? L("最近一次，%@", day(b)) : used < length ? L("提前停止，共 %@", Self.words(used)) : L("本次得分"), tiny, ink.ink2, 38.2), (Self.versus(b, g, to, day: g.map(day) ?? ""), strong, ink.ink, 61), (after(b.sum, isNow: isNow, room), tiny, ink.ink2, 82.2)]
        } else { big.set([]); lines = [(L("尚未测试"), strong, ink.ink, 61), (L("选中的部件满载运行几分钟，测出速度和最高温度"), tiny, ink.ink2, 82.2)] }
        big.put(16, 77); let at = big.width > 0 ? 48 + ceil(big.width) : 16; why.isHidden = isOn || b == nil
        for (i, l) in says.enumerated() { l.isHidden = i >= lines.count; if i < lines.count { l.set(lines[i].text, lines[i].font, lines[i].color, limit: left - 16 - at - (i == 0 && !why.isHidden ? 26 : 0)); l.put(at, lines[i].y) } }
        why.setFrameOrigin(NSPoint(x: (at + says[0].width + 2).rounded(), y: 22))
        voice.read(([title] + lines.map(\.text).filter { $0 != L("当前温度") } + (b == nil ? [] : three.prefix(wide.count).map { ([$0.name] + $0.value.map(\.text) + [$0.note]).joined(separator: " ") })).filter { !$0.isEmpty }.joined(separator: L("，")))
        for (bit, l) in zip(bits, lanes) { draw(l, StressPart(rawValue: bit)!, b, to, isPicked: g != nil) }

        let mineName = isNow ? L("本次") : L("最近一次"), other = g.map { Self.alone(day($0)) } ?? ""
        key.set(mineName, other, b.flatMap { b in g.flatMap { Self.unlike(b, $0) } } ?? "")
        hint.isHidden = b != nil; chart.set(b?.heat ?? [], of: max(isNow || b == nil ? length : b!.seconds, g?.seconds ?? 0), against: g?.heat ?? [], isNow: isNow, names: (mineName, other))
        old.set(past, blue: b?.id, gray: g?.id, now: today, hours)

        let fans = feed.now.fans, isIdle = !isNow, watts = log.compactMap(\.watts).max() ?? p.watts ?? 0, spin = log.compactMap(\.fan).max() ?? p.fan ?? 0
        let top = max(engine.top ?? 0, log.compactMap(\.speed).max() ?? p.speed ?? 0), slow = on & 1 != 0 ? Self.fell(log.map(\.speed)) : nil
        now.set([
            .init(feed.machine.superCores > 0 ? L("超级核频率", of: "压力测试") : L("性能核频率", of: "压力测试"), p.speed.map(Format.ghz), slow.map { L("从 %@ 下降", Format.ghz($0).text) } ?? engine.top.map { L("最高 %@", Format.ghz($0).text) } ?? "", isBad: slow != nil, line(\.speed, p), top * 0.7, top),
            .init(L("整机功耗"), p.watts.map(Format.watts), isIdle ? "" : before?.watts.map { L("开始前 %@", Format.watts($0).text) } ?? "", line(\.watts, p), 0, max(100, watts))
        ] + (fans.isEmpty ? [] : [
            .init(L("风扇"), p.fan.map { $0 > 0 ? Self.turns($0) : Amount(L("停转")) }, fans.compactMap(\.max).max().map { L("最高 %d 转", Int($0)) } ?? "", line(\.fan, p), 0, max(3000, spin))
        ]), isIdle: isIdle)
    }
    /// 一样一条。横条填满是和刚开始一样快，短了多少就是慢了多少；压着的时候看最近 10 秒
    private func draw(_ l: Lane, _ part: StressPart, _ b: Shown?, _ to: StressScore?, isPicked: Bool) {
        guard let b, b.parts & part.rawValue != 0 else { return l.set(nil) }
        let isOn = phase == .running, score = b.sum.score, by = isOn ? StressScore.now(log.map { $0.done[part] }) : score?.slow?[part]?.by, isSame = by.map { $0 < StressScore.calm } ?? isOn, mark = score?.marks[part]
        let slow = by == nil ? (isOn ? L("正在测试") : score == nil ? "" : L("时间过短")) : isSame ? (isOn ? L("目前没有变慢") : L("升温后没有变慢")) : isOn ? L("目前慢 %d%%", by!) : L("升温后慢 %d%%", by!)
        let d = mark.flatMap { m in to?.marks[part].map { m - $0 } }, diff = d.map { d in d == 0 ? L("分数相同") : isPicked ? (d > 0 ? L("比所选高 %d", d) : L("比所选低 %d", -d)) : d > 0 ? L("比上次高 %d", d) : L("比上次低 %d", -d) } ?? ""
        l.set(.init(mark: mark.map { Amount(String($0), L("分", of: "分数")) }, fill: isSame ? 1 : by.map { 1 - Double($0) / 100 } ?? 0, isHard: (by ?? 0) >= StressScore.hard, slow: slow, diff: diff))
    }
    private func color(_ l: Level) -> CGColor { l == .normal ? ink.ink : ink.text(l) }
    /// 右上那三个数。正比着的时候，下面换成那次是多少、差多少
    private func facts(_ b: Sum?, _ g: Sum?) -> [(name: String, value: [TextLine.Run], note: String)] {
        let none = [TextLine.Run("—", Fonts.number(Size.head), ink.ink2)], yet = L("未测试"); func runs(_ a: Amount) -> [TextLine.Run] { a.runs(Size.head, ink.ink, unit: ink.ink2, unitSize: Size.body, gap: 2) }
        func note(_ k: (Sum) -> Double?, _ write: (Double) -> Amount, _ plain: (Double) -> String) -> String { guard let b else { return yet }; guard let a = k(b) else { return "" }; return g.flatMap(k).map { Self.gap(write(a), write($0)) } ?? (g == nil ? plain(a) : "") }
        let hot = b?.hot.map { [TextLine.Run(Format.degree($0).text, Fonts.number(Size.head), color(Level.of(temperature: $0.rounded())))] }
        return [(L("最高温度"), hot ?? none, note(\.hot, Format.degree) { _ in L("第 %@", Self.clock(b!.when)) }), (L("最高功耗"), b?.watts.map { runs(Format.watts($0)) } ?? none, note(\.watts, Format.watts) { _ in L("整机") }),
                (L("最高转速"), b?.fan.map { $0 > 0 ? runs(Self.turns($0)) : [.init(L("停转"), Fonts.text(Size.row, .semibold), ink.ink)] } ?? none, note(\.fan, Self.turns) { $0 > 0 ? L("风扇，每分钟") : L("风扇未转") })]
    }
    private static func turns(_ v: Double) -> Amount { Amount(String(Int((v / 10).rounded()) * 10), L("转")) }
    /// 总分比那次高还是低。day 是点了名单里哪一条，空的是和上一次比
    static func versus(_ b: Shown, _ g: Shown?, _ to: StressScore?, day: String) -> String {
        guard let s = b.sum.score else { return L("没有分数") }
        guard let to else { return g == nil ? L("暂无相同项目和时长的记录") : g!.sum.score == nil ? L("所选记录没有分数") : L("项目或时长不同，不能直接比较") }
        let who = g == nil ? L("上次") : Tongue.isChinese ? " \(day) " : day, d = s.total - to.total; if d == 0 { return L("与%@分数相同", who) }
        return (d > 0 ? L("比%@高 %d 分", who, d) : L("比%@低 %d 分", who, -d)) + (s.isClose(to: to) ? L("，基本相同") : "")
    }
    /// 升温后怎么样。分数靠不住的，换成为什么。核的名字太长、写不下的换短的
    private func after(_ b: Sum, isNow: Bool, _ room: CGFloat) -> String {
        guard let s = b.score else { return isNow ? L("时间过短") : L("旧版本的记录不含速度，重新测试后显示分数") }
        if b.isBusy { return L("其他软件占用较高，分数仅供参考") }; guard let w = s.worst else { return L("不足 1 分钟，分数仅供参考") }
        if w.slow.by < StressScore.calm { return L("升温后速度没有下降") }
        let all = [false, true].map { L("升温后%@慢 %d%%", w.part == .gpu && Tongue.isChinese ? " GPU " : RunLine.name(w.part, feed.machine, short: $0), w.slow.by) }; return all.first { TextLine($0, Fonts.text(Size.note), ink.ink).width <= room } ?? all[1]
    }
    /// 和那次差多少。照写出来的两个数减，不然会出现 103° 比 103° 高 1
    static func gap(_ a: Amount, _ was: Amount) -> String {
        guard let x = Double(a.number), let y = Double(was.number) else { return L("对比 %@", was.text) }
        let d = x - y, n = max(a.number.digits, was.number.digits), by = String(format: "%.\(n)f", abs(d)); return Double(by) == 0 ? L("对比 %@，相同", was.text) : d > 0 ? L("对比 %@，高 %@", was.text, by) : L("对比 %@，低 %@", was.text, by)
    }
    /// 压的不是同样几样、压得不一样久，比出来的只能当个大概。时长差不到一成的算一样久，和分数能不能比是同一条线
    static func unlike(_ a: Shown, _ b: Shown) -> String? {
        switch (a.parts != b.parts, abs(a.seconds - b.seconds) * 10 > max(a.seconds, b.seconds)) { case (true, true): L("压测项目和时长不同，结果仅供参考"); case (true, false): L("压测项目不同，结果仅供参考"); case (false, true): L("压测时长不同，结果仅供参考"); default: nil }
    }
    /// 频率是不是热得掉下来了，是的话，最快到过多少。拿连着五秒的中间那个数比，一两秒的起伏不算；刚开始那几秒还在往上爬，所以从最快的那一下往后找最低的。少了百分之四以上才算，频率自己也会晃一点
    static func fell(_ speed: [Double?]) -> Double? {
        let v = speed.compactMap { $0 }; guard v.count >= 10 else { return nil }; var top = 0.0, low = 0.0
        for i in 0...(v.count - 5) { let a = v[i..<(i + 5)].sorted()[2]; if a > top { top = a; low = a } else { low = min(low, a) } }; return low < top * 0.96 ? top : nil
    }
    /// 小图画什么：没开始时，现在是多少就平平画一条；开始以后画记下来的，两个点宽一笔。(在从左数几成的地方, 多少)
    private func line(_ k: KeyPath<Point, Double?>, _ now: Point) -> [(at: Double, value: Double?)] {
        if log.isEmpty { return [(0, now[keyPath: k]), (1, now[keyPath: k])] }
        return stride(from: 0, to: log.count, by: max(1, length / 80)).map { (Double($0) / Double(length), log[$0][keyPath: k]) }
    }
    /// 停在大图上的那一刻：多少度、第几分几秒、整机多少瓦，正比着的那次是多少度
    private func words(at i: Int) -> (heat: Double, notes: [String])? {
        guard let b = blue, b.heat.indices.contains(i), let h = b.heat[i] else { return nil }; let g = rival.flatMap { id in id == b.id ? nil : past.first { $0.id == id } }?.run.heat ?? []
        return (h, [L("第 %@", Self.clock(i)) + ((b.watts.indices.contains(i) ? b.watts[i] : nil).map { L("，") + L("整机 %@", Format.watts($0).text) } ?? "")] + (g.indices.contains(i) ? g[i].map { [L("对比 %@", Format.degree($0).text)] } ?? [] : []))
    }

    /// 预览用：直接给一段记好的
    func load(_ log: [Point], length: Int, phase: Phase) { self.log = log; self.length = length; self.phase = phase; on = parts; before = log.first; mine = nil; start = feed.clock; began = clock() - Double(log.count - 1); seen = (clock(), engine.done(), engine.spent()); if phase == .done { save() }; show() }
}

private extension String { /// 小数点后面几位
    var digits: Int { split(separator: ".").dropFirst().first?.count ?? 0 } }

/// 控件前面的一两个字
private final class Label: Box {
    init(_ text: String, _ ink: Ink, before: CGFloat = 0) { let t = TextLine(text, Fonts.text(Size.note), ink.ink2); super.init(CGRect(x: 0, y: 0, width: before + ceil(t.width), height: 28)); add(t, before, 18.5) }
}

// MARK: 一次的小结

/// 压过一次的几个数：最高多少度、在第几秒，最多几瓦，风扇最快几转，得几分
struct Sum: Equatable {
    private(set) var hot: Double?, when = 0, watts: Double?, fan: Double?, score: StressScore?, isBusy: Bool
    init(heat: [Double?], watts: [Double?], fan: [Double?] = [], score: StressScore? = nil, isBusy: Bool = false) {
        self.watts = watts.compactMap { $0 }.max(); self.fan = fan.compactMap { $0 }.max(); self.score = score; self.isBusy = isBusy
        for (i, h) in heat.enumerated() { if let h, h > hot ?? -.infinity { hot = h; when = i } }
    }
}

/// 记下来的一条
struct Past {
    let run: StressRun, sum: Sum
    /// 开始的那一秒，文件名也是它
    var id: Int { Int(run.start.timeIntervalSince1970.rounded(.down)) }
    init(_ r: StressRun) { run = r; sum = Sum(heat: r.heat, watts: r.watts, fan: r.fan, score: StressScore(r), isBusy: r.isBusy) }
}

/// 画在图上的一次。还没存的没有 id；正压着的，seconds 是打算压多久
struct Shown {
    let id: Int?, parts: Int, seconds: Int, heat: [Double?], watts: [Double?], sum: Sum
    init(id: Int?, parts: Int, seconds: Int, heat: [Double?], watts: [Double?], sum: Sum) { self.id = id; self.parts = parts; self.seconds = seconds; self.heat = heat; self.watts = watts; self.sum = sum }
    init(_ p: Past) { self.init(id: p.id, parts: p.run.parts, seconds: p.run.seconds, heat: p.run.heat, watts: p.run.watts, sum: p.sum) }
}
