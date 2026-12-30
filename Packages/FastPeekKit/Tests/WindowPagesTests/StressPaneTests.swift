import AppKit
@testable import Core
import Fixture
import Kit
import Testing
@testable import WindowPages

@Suite struct 本机信息页 {
    @Test func 拷贝全部不带序列号() {
        var f = Facts.read(); f.serial = "FP2026EXAMPLE"; let feed = Fixture.idle.feed(), t = f.text(feed)
        #expect(!t.contains("FP2026EXAMPLE") && t.contains("MacBook Pro 16") && t.contains("性能核 8 个") && f.rows(feed).last?.isSecret == true)
    }
    @Test func 最高频率读得到就写() {
        let m = Fixture.idle.feed().machine; #expect(Facts.read().parts(m).filter { $0.name != L("神经引擎") }.allSatisfy { $0.note.hasPrefix("最高") }); #expect(Facts().parts(m)[0].note == "处理高负载任务")
        var f = Facts(); f.top = [.performance: 3696]; f.gpuTop = 1398; #expect(f.parts(m).map(\.note) == ["最高 3.7 GHz，处理高负载任务", "处理后台任务，功耗较低", "最高 1.4 GHz，处理图形、视频和模型运算"])
    }
    @Test func 没有的不写() {
        let f = Facts(); var m = Machine(); m.model = "Mac mini"; m.chip = "M4"; m.performanceCores = 4; m.efficiencyCores = 6; m.gpuCores = 10
        #expect(f.title(m) == "Mac mini" && f.about(m).map(\.value) == ["Apple M4"] && f.parts(m).map(\.count) == [4, 6, 10]); #expect(f.rows(Feed(machine: m)).isEmpty)
    }
    /// 序列号先遮着，点一下才显示。只点一下：再点就是拷贝，会换掉剪贴板里的东西
    @Test func 序列号点一下才显示() {
        var f = Facts.read(); f.serial = "FP2026EXAMPLE"; let feed = Fixture.idle.feed(), p = AboutPane(feed: feed, ink: .light, store: SettingsStore(inMemory: Settings()), facts: f); p.refresh(feed); func shows() -> Bool { (words(p) + heard(p)).contains { $0.contains("FP2026EXAMPLE") } }
        #expect(!shows() && press("序列号", in: p) && shows())
    }
    /// 四排从深到浅，都是同一个蓝。超级核和性能核都有的，性能核排第二，小一号
    @Test func 方块多大_多深() {
        var m = Machine(); m.performanceCores = 8; m.efficiencyCores = 4; m.gpuCores = 38; var f = Facts(); f.neural = 16; #expect(f.parts(m).map(\.deep) == [1, 0.82, 0.66, 0.5] && f.parts(m).map(\.size) == [32, 20, 12, 12])
        m.superCores = 6; m.performanceCores = 12; m.efficiencyCores = 0; m.gpuCores = 40; #expect(f.parts(m).map(\.deep) == [1, 0.82, 0.66, 0.5] && f.parts(m).map(\.size) == [32, 24, 11.5, 12] && f.parts(m)[1].name == "性能核")
        m.superCores = 4; m.performanceCores = 0; m.efficiencyCores = 6; m.gpuCores = 10; #expect(f.parts(m).map(\.deep) == [1, 0.82, 0.66, 0.5] && f.parts(m).map(\.size) == [32, 20, 12, 12] && f.parts(m)[0].name == "超级核", "普通 M5 也是四排")
    }
    /// 核再多，方块也不伸到卡片外面，两张卡一样高
    @Test(arguments: [(0, 4, 4, 8), (0, 12, 4, 40), (6, 12, 0, 40), (0, 24, 8, 80)]) func 核再多也摆得下(_ n: (superb: Int, fast: Int, small: Int, gpu: Int)) {
        var m = Fixture.idle.feed().machine; m.superCores = n.superb; m.performanceCores = n.fast; m.efficiencyCores = n.small; m.gpuCores = n.gpu; let p = AboutPane(feed: Feed(machine: m), ink: .light, store: SettingsStore(inMemory: Settings())), cards = all(Card.self, in: p); #expect(cards.count == 3 && cards[1].frame.height == cards[2].frame.height)
        let parts = cards[1].subviews.map(\.frame); #expect(zip(parts, parts.dropFirst()).allSatisfy { $0.maxY <= $1.minY } && parts.last!.maxY <= cards[1].bounds.maxY)
        for v in cards[1].subviews { for l in v.layer!.sublayers! where l is Shape { #expect((l as! Shape).path!.boundingBox.maxX <= v.bounds.maxX + 0.01) } }
    }
}

@Suite(.serialized) struct 压力测试页 {
    /// 假的引擎，记录放在自己的临时文件夹里：不真压，也不碰正用着的那份
    private final class Rig {
        var asked: [Int] = [], stops = 0, now = 100.0, hasGPU = true
        /// 各算完多少、自己用掉多少 CPU、从什么时候算到什么时候；每样现在一秒算多少分的活，别的软件占了百分之几
        var done = [0.0, 0, 0], spent = 0.0, speed: [StressPart: Double] = [.performance: 5000, .efficiency: 1000, .gpu: 4000], others = 0.0
        let feed: Feed, log = StressLog(folder: FileManager.default.temporaryDirectory.appending(path: "fastpeek-stress-\(UUID().uuidString)")), store = SettingsStore(inMemory: { var s = Settings(); s.hours = .h24; return s }())
        init(_ feed: Feed = Fixture.busy.feed()) { self.feed = feed }
        deinit { try? FileManager.default.removeItem(at: log.folder) }
        /// 过了几秒，读数变成多少度、多少兆赫、多少瓦、多少转
        @MainActor func go(_ t: Double, _ heat: Double? = nil, mhz: Double? = nil, watts: Double? = nil, rpm: Double? = nil) {
            work(t); var s = feed.now; s.time = s.time.addingTimeInterval(t); if let heat { s.cpu.temperature = heat }; if let mhz { s.cpu.performanceMHz = mhz }; if let watts { s.power.system = watts }
            if let rpm { for i in s.fans.indices { s.fans[i].rpm = rpm } }; feed.push(s)
        }
        /// 只过时间、只干活，读数还没来
        @MainActor func work(_ t: Double) {
            now += t; for (i, k) in StressPart.allCases.enumerated() { done[i] += t * (speed[k] ?? 0) / StressScore.scale(k) }
            let m = feed.machine; spent += t * Double(m.superCores + m.performanceCores + m.efficiencyCores) * ((feed.now.cpu.use ?? 0) - others) / 100
        }
        /// 一秒一份读数，过这么多秒
        @MainActor func run(_ seconds: Int, _ heat: Double? = nil) { for _ in 0..<seconds { go(1, heat) } }
        /// 一条编的记录：几天前、几点、压哪几样、几秒、最高多少度、最多几瓦、几转；每样几分，空的是旧版本记的、没有分数；最后 30 秒慢了百分之几
        @MainActor @discardableResult func old(_ days: Int, _ hour: Int = 20, parts: Int = 7, _ seconds: Int = 300, heat: Double = 98, watts: Double = 83, fan: Double? = 0, marks: [Double]? = [5000, 1000, 4000], slow: [Double] = [0, 0, 0], busy: Bool = false) -> StressRun {
            let c = Calendar.current, day = c.date(byAdding: .day, value: -days, to: feed.clock)!, n = seconds + 1, warm = (0..<n).map { min(heat, 40 + Double($0)) as Double? }; var rates: [StressPart: [Double?]] = [:]
            if let marks { for (i, k) in StressPart.allCases.enumerated() where parts & k.rawValue != 0 { let s = slow[i] / 100, full = marks[i] / StressScore.scale(k) / (1 - s * 30 / Double(seconds)); rates[k] = [nil] + (1...seconds).map { full * ($0 > seconds - 30 ? 1 - s : 1) } } }
            let r = StressRun(start: c.date(bySettingHour: hour, minute: 14, second: 0, of: day)!, parts: parts, planned: seconds, seconds: seconds, heat: warm, speed: Array(repeating: 3400, count: n), watts: Array(repeating: watts, count: n), fan: Array(repeating: fan, count: n), rates: rates, isBusy: busy)
            log.save(r); return r
        }
    }
    /// fresh：头一次打开。不写就是换过深浅色、去过别的页又回来
    private func pane(_ r: Rig, fresh: Bool = true) -> StressPane {
        if fresh { StressPane.kept = .init() }
        return StressPane(feed: r.feed, ink: .light, store: r.store, stress: r.log, engine: .init(start: { r.asked.append($0); r.done = [0, 0, 0]; return r.hasGPU }, stop: { r.stops += 1 }, done: { r.done }, spent: { r.spent }, top: 3696), clock: { r.now })
    }
    private func bye(_ p: StressPane) { p.leave(); StressPane.kept = .init() }
    /// 压测时长：从单子里挑第几个，1、5、10 分钟
    private func long(_ i: Int, _ p: StressPane) { all(Choice.self, in: p).first { $0.accessibilityLabel() == L("压测时长") }!.take(i) }
    private func list(_ p: StressPane) -> RunCard { all(RunCard.self, in: p)[0] }
    private func rows(_ p: StressPane) -> [Press] { all(ThinScroll.self, in: list(p)).flatMap { $0.documentView!.subviews }.compactMap { $0 as? Press } }
    /// 点名单里的第几条
    private func tap(_ i: Int, _ p: StressPane) { rows(p)[i].onPress?() }
    /// 最上面那张大卡，和里面三样各写了什么
    private func main(_ p: StressPane) -> NSView { all(HeatChart.self, in: p)[0].superview! }
    private func top(_ p: StressPane) -> [String] { (main(p).layer!.sublayers ?? []).filter { !$0.isHidden && $0 is TextLine }.map { words(one($0)).joined() }.filter { !$0.isEmpty } }
    private func one(_ l: CALayer) -> NSView { let v = NSView(); v.wantsLayer = true; let t = TextLine((Swift.Mirror(reflecting: l).children.first { $0.label == "runs" }?.value as? [TextLine.Run]) ?? []); v.layer!.addSublayer(t); return v }
    private func lanes(_ p: StressPane) -> [[String]] { all(Lane.self, in: p).map { words($0).filter { !$0.isEmpty } } }

    // MARK: 开始和停下

    @Test func 压到时间自己停() {
        let r = Rig(), p = pane(r); long(0, p); press("开始", in: p)
        #expect(r.asked == [7] && p.phase == .running && p.log.count == 1 && r.feed.needs == [.basics, .sensors])
        r.go(3); #expect(p.log.count == 4); r.now = 159.6; r.feed.push(r.feed.now); #expect(p.log.count == 61 && p.phase == .running, "还差 0.4 秒"); r.go(80); #expect(p.log.count == 61 && p.phase == .done && r.stops == 1 && r.feed.needs.isEmpty)
        r.go(1); #expect(p.log.count == 61 && r.log.runs.count == 1, "只记一条"); bye(p)
    }
    /// 读数一秒来一份，和这边的秒对不齐：有时一格里来两份，有时跳过一格。大字写着多少，“最高”就不能比它低
    @Test func 读数来得不齐_最高也不比大字低() {
        let r = Rig(), p = pane(r); func heat(_ t: Double, _ v: Double) { r.now = 100 + t; r.go(0, v) }
        heat(0, 60); p.begin(); for (i, t) in [0.98, 1.99, 3.01, 3.97, 5.02, 5.4, 6.6].enumerated() { heat(t, 70 + Double(i)); #expect(p.log.compactMap(\.heat).max() == 70 + Double(i), "第 \(t) 秒") }
        #expect(p.log.map(\.heat) == [60, 70, 71, 72, 73, 75, 76, 76]); heat(7.4, 50); #expect(p.log.count == 8 && p.log[7].heat == 76, "凉下来的不顶替"); bye(p)
    }
    /// 真的窗口比这一页先听到新读数，先叫它重画：画出来的“最高”也得是刚到的这一份
    @Test func 窗口先叫重画_最高不慢一秒() {
        let r = Rig(), window = NSObject(); weak var shown: StressPane?; r.feed.on(.tick, window) { [feed = r.feed] in shown?.refresh(feed) }
        r.go(0, 60); let p = pane(r); shown = p; p.begin(); for t in 1...4 { r.go(1, 60 + Double(t)); #expect(words(p).filter { $0 == "\(60 + t)°" }.count == 2 && p.log.count == t + 1, "第 \(t) 秒") }; bye(p)
    }
    /// 到点的那个定时器，总比最后一秒的读数早到一点
    @Test func 没有新读数也压得完() async throws {
        let r = Rig(), p = pane(r); p.load([], length: 1, phase: .idle); p.begin(); r.now += 0.99; for _ in 0..<100 where p.phase == .running { try await Task.sleep(for: .milliseconds(30)) }
        #expect(p.phase == .done && p.log.count == 2 && r.stops == 1 && top(p).contains("本次得分")); bye(p)
    }
    /// 问号里的说明：第一行的名字跟着按钮走，没有能效核的不列；中英文都一个字不截，这一行也不碰到“开始”
    @Test(arguments: [(0, 8, 4, ["性能核", "能效核"], Language.zh), (4, 0, 6, ["超级核", "能效核"], .zh), (6, 12, 0, ["超级核和性能核"], .zh),
                      (0, 8, 4, ["Performance cores", "Efficiency cores"], .en), (4, 0, 6, ["Super cores", "Efficiency cores"], .en), (6, 12, 0, ["Super and performance cores"], .en)] as [(Int, Int, Int, [String], Language)])
    func 问号里写什么(_ n: (superb: Int, fast: Int, small: Int, names: [String], l: Language)) throws {
        try speak(n.l); defer { Tongue.use(.zh) }; var m = Fixture.idle.feed().machine; m.superCores = n.superb; m.performanceCores = n.fast; m.efficiencyCores = n.small; let r = Rig(Feed(machine: m)), p = pane(r); defer { bye(p) }
        let b = try #require(all(IconButton.self, in: p).first { $0.accessibilityLabel() == $0.tipText }), full = try #require(b.tipText).split(separator: "\n").map(String.init), card = try #require(b.tipView), shown = words(card), isZh = n.l == .zh
        #expect(full.count == n.names.count + 3 && zip(full.dropFirst(), n.names + ["GPU", isZh ? "神经引擎" : "Neural Engine"]).allSatisfy { $0.hasPrefix($1 + (isZh ? "：" : ": ")) }, "\(full)")
        if isZh { #expect(full[0] == "让选中的部件满载运行，记录温度、频率、功耗和风扇转速的变化，用于了解散热能力和持续性能。分数越高，速度越快。" && full[1].hasSuffix("：处理高负载任务，如视频导出、代码编译和游戏") && full.last == "神经引擎：暂不支持。系统未提供单独调用神经引擎的方式，无法对其单独进行压力测试") } else { #expect(!full.joined().contains { $0 >= "\u{4E00}" && $0 <= "\u{9FFF}" }) }
        // 卡上的字接起来，和全文一样多；没有省略号，都在卡片里头，离边 16；名字各占一行
        func bare(_ s: String) -> String { s.filter { !$0.isWhitespace && $0 != "：" && $0 != ":" } }; #expect(bare(shown.joined()) == bare(full.joined()) && !shown.joined().contains("…")); #expect(n.names.allSatisfy(shown.contains))
        let lines = card.layer!.sublayers!.compactMap { $0 as? TextLine }, room = card.bounds.insetBy(dx: 14, dy: 12); #expect(lines.count == shown.count && lines.allSatisfy { room.contains($0.frame) }, "\(card.frame.size)"); #expect(!isZh || card.frame.width == 372)
        // 名字、问号、分段按钮挨着排，不碰到右边的“开始”
        func x(_ v: NSView) -> CGRect { v.convert(v.bounds, to: p) }; let what = try #require(all(Segments.self, in: p).first), time = try #require(all(Choice.self, in: p).first), go = try #require(all(PushButton.self, in: p).first); #expect(x(what).minX - x(b).maxX == 16 && x(time).maxX + 8 <= x(go).minX, "\(x(time).maxX) \(x(go).minX)")
        for c in what.subviews { let l = try #require(c.layer?.sublayers?.compactMap { $0 as? TextLine }.first); #expect(l.width + 12 <= c.frame.width, "分段按钮里的字左右至少留 6") }
        p.begin(); #expect(b.isHiddenOrHasHiddenAncestor, "压着的时候没有问号"); p.finish(); #expect(!b.isHiddenOrHasHiddenAncestor && x(time).maxX + 8 <= x(go).minX, "“重新测试”宽一点，也不碰到")
    }
    @Test func 选哪几样压哪几样() {
        let r = Rig(), p = pane(r); press("能效核", in: p); press("GPU", in: p); press("性能核", in: p)      // 最后一样去不掉
        press("开始", in: p); #expect(r.asked == [1]); press("GPU", in: p); press("停止", in: p); #expect(r.stops == 1 && p.phase == .done); press("重新测试", in: p); #expect(r.asked == [1, 1]); p.leave(); #expect(r.stops == 2); StressPane.kept = .init()
    }
    /// 天黑了、换了语言，整页会重搭
    @Test func 重搭以后_选的和压出来的都还在() {
        let r = Rig(), p = pane(r); press("GPU", in: p); long(2, p); #expect(!p.isBusy); press("开始", in: p); #expect(p.isBusy); r.go(30); press("停止", in: p); #expect(!p.isBusy && p.log.count == 31)
        p.leave(); let q = pane(r, fresh: false); #expect(q.phase == .done && q.log == p.log && top(q).contains("提前停止，共 30 秒") && top(q).contains("6000分")); press("重新测试", in: q); #expect(r.asked == [3, 3]); r.go(90); #expect(q.phase == .running && q.log.count == 91); q.leave()
        // 换了多久就是要重新压，上一次的画成最近一次
        let x = pane(r, fresh: false); long(1, x); #expect(x.phase == .idle && words(x).contains { $0.hasPrefix("最近一次，今天 ") }); x.leave(); let y = pane(r, fresh: false); #expect(y.phase == .idle && y.log.isEmpty); bye(y)
    }
    @Test func 黑屏时也接着记() { let r = Rig(), p = pane(r); p.begin(); r.feed.dark = true; r.go(5); #expect(p.log.count == 6); bye(p) }
    @Test func 压着的时候不让系统放慢_停了就还给它() {
        let r = Rig(), x = pane(r); #expect(x.awake == nil); x.begin(); #expect(x.awake != nil); x.finish(); #expect(x.awake == nil); x.begin(); x.leave(); #expect(x.awake == nil); StressPane.kept = .init()
    }
    /// GPU 用不了的，照压别的，记的、算分的也没有它；只选了它就压不了
    @Test func GPU用不了() throws {
        let r = Rig(), p = pane(r); r.hasGPU = false; p.begin(); #expect(p.phase == .running && words(p).contains("GPU 不可用，仅测试其他项目") && words(p)[0] == "正在测试性能核 8 个、能效核 4 个共 5 分钟" && lanes(p)[2] == ["GPU画面、图形处理", "未测试"], "\(words(p))"); r.run(60); p.finish()
        #expect(r.log.runs.first?.parts == 3 && top(p).contains("6000分") && words(rows(p)[0])[1] == "性能核、能效核"); long(0, p); press("性能核", in: p); press("能效核", in: p); p.begin(); #expect(p.phase == .idle && words(p).contains("GPU 不可用，无法测试") && p.awake == nil); bye(p)
    }

    // MARK: 存

    /// 半路停下的照真压了多久记，不到 10 秒的不记
    @Test func 压完一次存一条() throws {
        let r = Rig(), p = pane(r); press("GPU", in: p); press("开始", in: p); let from = r.feed.clock; r.go(9); press("停止", in: p); #expect(r.log.times.isEmpty && p.past.isEmpty && top(p).contains("提前停止，共 9 秒"))
        r.go(1, 60, mhz: 3600, watts: 30); press("重新测试", in: p); #expect(p.log.count == 1); let start = r.feed.clock; r.go(4, 90, mhz: 3500, watts: 80); r.go(6, 97.5, mhz: 3400, watts: 85); press("停止", in: p)
        let x = try #require(r.log.runs.first); #expect(r.log.runs.count == 1 && from < start && Int(x.start.timeIntervalSince1970) == Int(start.timeIntervalSince1970) && x.parts == 3 && x.planned == 300 && x.seconds == 10)
        #expect(x.heat == [60, 90, 90, 90, 90] + Array(repeating: 97.5, count: 6) && x.speed[0] == 3600 && x.speed[10] == 3400 && x.watts[10] == 85 && x.fan.count == 11)
        // 关窗、去别的页也算停下，一样记
        p.begin(); r.go(12); p.leave(); #expect(r.log.runs.map(\.seconds) == [12, 10]); StressPane.kept = .init()
    }
    /// 每秒算完多少照真的隔了几秒算：窗口被盖住时读数几秒才来一份，两份挨得近、隔得远，速度都一样
    @Test func 读数来得慢_速度也不变() throws {
        let r = Rig(), p = pane(r); p.begin(); for t in [1.0, 1, 1.4, 0.3, 1.3, 4, 0.98, 10, 1.02, 7] { r.go(t) }; r.work(0.4); p.finish(); let x = try #require(r.log.runs.first), n = x.seconds; #expect(n == 28 && !x.isBusy)
        for (k, v) in r.speed { let a = x.rates(k); #expect(a.count == n + 1 && a[0] == nil && a.dropFirst().allSatisfy { abs(($0 ?? 0) * StressScore.scale(k) - v) < 0.01 }, "\(k)") }; #expect(StressScore(x)?.total == 10_000); bye(p)
    }
    /// 别的软件平均占了一成以上才算忙。自己用掉的不算
    @Test(arguments: [(0.0, false), (9, false), (11, true)]) func 别的软件在忙(_ n: (others: Double, isBusy: Bool)) {
        let r = Rig(), p = pane(r); r.others = n.others; p.begin(); r.run(70); p.finish(); #expect(r.log.runs.first?.isBusy == n.isBusy && top(p).contains("其他软件占用较高，分数仅供参考") == n.isBusy && top(p).contains("升温后速度没有下降") != n.isBusy, "\(top(p))"); bye(p)
        // 读不到占用的不乱说
        var s = r.feed.now; s.cpu.user = nil; r.feed.push(s); let q = pane(r); q.begin(); r.run(12); #expect(q.log.last?.others == nil); q.finish(); #expect(r.log.runs.first?.isBusy == false); bye(q)
    }
    /// 存不进去的说一声，压出来的还在图上
    @Test func 存不下来_说一声() throws {
        let r = Rig(); try Data().write(to: r.log.folder); let p = pane(r); p.begin(); r.go(20); p.finish(); #expect(p.past.isEmpty && words(p).contains("保存失败") && top(p).contains("10000分") && top(p).contains("提前停止，共 20 秒")); bye(p)
    }
    /// 在“通用”里把记录删了，再回来不能还画着
    @Test func 记录删了_图上也不留() {
        let r = Rig(), p = pane(r); p.begin(); r.go(20); p.finish(); #expect(rows(p).count == 1); p.leave(); r.log.clear()
        let q = pane(r, fresh: false); #expect(q.phase == .idle && q.log.isEmpty && words(q).contains("开始后显示温度曲线") && words(q).contains("没有记录")); bye(q)
    }

    // MARK: 分数和那几行字

    /// 一次都没压过：大字不写，三样都是未测试
    @Test func 还没有记录() {
        let r = Rig(), p = pane(r), w = words(p); #expect(top(p) == ["尚未测试", "选中的部件满载运行几分钟，测出速度和最高温度", "最高温度", "—", "未测试", "最高功耗", "—", "未测试", "最高转速", "—", "未测试", "开始后显示温度曲线"], "\(top(p))")
        #expect(lanes(p) == [["性能核视频导出、游戏", "未测试"], ["能效核后台、日常任务", "未测试"], ["GPU画面、图形处理", "未测试"]] && w.contains("没有记录") && w.contains("每次测试自动保存，可叠加对比") && w.contains("温度")); #expect(!w.contains("时间") && !w.contains("选择记录后叠加对比") && !w.contains("取消对比"))
        #expect(all(IconButton.self, in: main(p)).allSatisfy { $0.isHidden }, "没有分数，也就没有它后面的问号"); bye(p)
    }
    /// 没在压的时候，写最近压的那次，和更早的、一样的那次比
    @Test func 没在压_写最近一次的() {
        let r = Rig(); r.old(4, heat: 103, watts: 85, fan: 2596, marks: [5040, 1000, 4000], slow: [9, 1, 2]); r.old(12, parts: 3, marks: [6000, 1000, 0]); r.old(20, 21, marks: [5000, 1005, 4000]); let p = pane(r), day = Format.date(p.past[0].run.start)
        #expect(top(p) == ["10040分", "最近一次，\(day) 20:14", "比上次高 35 分，基本相同", "升温后性能核慢 9%", "最高温度", "103°", "第 1:03", "最高功耗", "85W", "整机", "最高转速", "2600转", "风扇，每分钟"], "\(top(p))")
        #expect(lanes(p) == [["性能核视频导出、游戏", "5040分", "升温后慢 9%", "比上次高 40"], ["能效核后台、日常任务", "1000分", "升温后没有变慢", "比上次低 5"], ["GPU画面、图形处理", "4000分", "升温后没有变慢", "分数相同"]], "\(lanes(p))")
        #expect(p.past.count == 3 && rows(p)[0].onPress == nil && rows(p)[0].tipText == "当前显示的记录" && rows(p)[1].onPress != nil); bye(p)
    }
    /// 分数后面的问号：三件事，中英文一个字不截
    @Test(arguments: [Language.zh, .en]) func 分数的问号(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let r = Rig(); r.old(4); let p = pane(r); defer { bye(p) }; let b = try #require(all(IconButton.self, in: main(p)).first { !$0.isHidden }), card = try #require(b.tipView), full = try #require(b.accessibilityLabel()).split(separator: "\n").map(String.init)
        #expect(full.count == 4 && !words(card).joined().contains("…")); if l == .zh { #expect(["分数：", "与上次比较：", "升温后变慢："] == zip(full.dropFirst(), [3, 6, 6]).map { String($0.prefix($1)) }) } else { #expect(!full.joined().contains { $0 >= "\u{4E00}" && $0 <= "\u{9FFF}" }) }
        let line = try #require((main(p).layer!.sublayers ?? []).compactMap { $0 as? TextLine }.first { words(one($0)).first?.hasPrefix(L("最近一次")) == true }).frame; #expect(b.frame.minX >= line.maxX - 4 && b.frame.midY == 34, "紧跟在头一行后面")
        p.begin(); #expect(b.isHidden, "压着的时候没有分数"); r.run(12); p.finish(); #expect(!b.isHidden)
    }
    @Test func 比上次怎么说() {
        func s(_ v: [Double]?, _ parts: Int = 7, _ n: Int = 300, slow: [Double] = [0, 0, 0]) -> Shown { let r = Rig(); return Shown(Past(r.old(4, parts: parts, n, marks: v, slow: slow))) }
        func say(_ a: [Double], _ b: [Double], _ day: String = "") -> String { let x = s(a), y = s(b); return StressPane.versus(x, day.isEmpty ? nil : y, y.sum.score, day: day) }
        #expect(say([5000, 1000, 4000], [5000, 1000, 3000]) == "比上次高 1000 分" && say([5000, 1000, 3000], [5000, 1000, 4000]) == "比上次低 1000 分" && say([5000, 1000, 4000], [4000, 1000, 5000]) == "与上次分数相同")
        #expect(say([5000, 1000, 4099], [5000, 1000, 4000]) == "比上次高 99 分，基本相同" && say([5000, 1000, 4100], [5000, 1000, 4000]) == "比上次高 100 分" && say([5000, 1000, 4000], [5000, 1000, 4050], "12月2日 21:36") == "比 12月2日 21:36 低 50 分，基本相同")
        let a = s([5000, 1000, 4000]); #expect(StressPane.versus(a, nil, nil, day: "") == "暂无相同项目和时长的记录" && StressPane.versus(a, s([5000, 0, 0], 1), nil, day: "昨天") == "项目或时长不同，不能直接比较" && StressPane.versus(a, s(nil), nil, day: "昨天") == "所选记录没有分数" && StressPane.versus(s(nil), a, nil, day: "昨天") == "没有分数")
    }
    /// 慢了 15% 以上，横条换橙色；说的是性能核和 GPU 里慢得多的那个
    @Test func 慢得多的变橙() throws {
        let r = Rig(); r.old(4, slow: [14, 40, 15]); let p = pane(r); func bar(_ i: Int) throws -> CGColor { try #require(all(Meter.self, in: all(Lane.self, in: p)[i])[0].layer!.sublayers![0].sublayers!.last!.sublayers!.last!.backgroundColor) }
        let colors = try (0...2).map(bar); #expect(colors == [Ink.light.accent, Ink.light.warnFill, Ink.light.warnFill] && top(p).contains("升温后 GPU 慢 15%"), "\(top(p))"); bye(p)
        // 只压了能效核的，才说能效核
        let q = Rig(); q.old(4, parts: 2, slow: [0, 20, 0]); let x = pane(q); #expect(top(x).contains("升温后能效核慢 20%") && top(x).contains("1000分") && lanes(x)[0] == ["性能核视频导出、游戏", "未测试"]); bye(x)
    }
    /// 以前的记录没记速度，没有分数，也不拿来和新的比
    @Test func 旧记录没有分数() {
        let r = Rig(); r.old(4, heat: 101, marks: nil); let p = pane(r); #expect(top(p).prefix(4) == ["—", "最近一次，\(Format.date(p.past[0].run.start)) 20:14", "没有分数", "旧版本的记录不含速度，重新测试后显示分数"] && top(p).contains("101°"), "\(top(p))")
        #expect(lanes(p) == [["性能核视频导出、游戏", "—"], ["能效核后台、日常任务", "—"], ["GPU画面、图形处理", "—"]] && words(rows(p)[0]).suffix(3) == ["—", "98°", "83W"].map { $0 == "98°" ? "101°" : $0 }, "\(lanes(p))")
        #expect(rows(p)[0].accessibilityValue() as? String == "\(Format.date(p.past[0].run.start)) 20:14，全部项目，5 分钟，分数 —，最高温度 101°，最高功耗 83 W"); p.begin(); r.run(70); p.finish(); #expect(top(p).contains("暂无相同项目和时长的记录")); tap(1, p); #expect(top(p).contains("所选记录没有分数") && words(p).contains("压测时长不同，结果仅供参考")); bye(p)
    }
    /// 正在压：大字是现在的温度，三样边压边出分，头 12 秒看不出慢没慢
    @Test func 正在压() {
        let r = Rig(); r.old(4); let p = pane(r); r.go(0, 60, watts: 12); p.begin(); #expect(lanes(p) == [["性能核视频导出、游戏", "—", "正在测试"], ["能效核后台、日常任务", "—", "正在测试"], ["GPU画面、图形处理", "—", "正在测试"]], "\(lanes(p))")
        r.run(11, 90); p.refresh(r.feed); #expect(lanes(p)[0] == ["性能核视频导出、游戏", "5000分", "正在测试"] && Array(top(p).prefix(3)) == ["90°", "当前温度", "已进行 11 秒，剩余 4 分 49 秒"], "\(top(p))"); r.run(1); p.refresh(r.feed); #expect(lanes(p)[0].last == "目前没有变慢", "\(lanes(p))")
        r.speed[.performance] = 4000; r.run(10, 96); p.refresh(r.feed); #expect(lanes(p)[0].last == "目前慢 20%" && lanes(p)[2].last == "目前没有变慢" && !top(p).contains { $0.contains("上次") } && all(Lane.self, in: p).allSatisfy { !words($0).contains { $0.contains("上次") } }, "\(lanes(p))"); p.finish(); #expect(top(p).contains("不足 1 分钟，分数仅供参考") && lanes(p)[0].contains("时间过短")); bye(p)
    }
    /// 压到一半停下的，和时长差不到一成的那次比；差得多的不比
    @Test func 停早了和谁比() {
        let r = Rig(); r.old(2, 20, 70, marks: [5000, 1000, 3900]); r.old(4); let p = pane(r); p.begin(); r.run(66); p.finish(); #expect(top(p).contains("提前停止，共 1 分 6 秒") && top(p).contains("比上次高 100 分"), "\(top(p))")
        long(0, p); p.begin(); r.run(60); #expect(p.phase == .done && top(p).contains("本次得分") && top(p).contains("与上次分数相同") && lanes(p).allSatisfy { $0.last == "分数相同" }, "\(top(p))"); bye(p)
    }
    /// 没有风扇的：不写转速，另外两个数靠右；下面那张也只有两样
    @Test func 没有风扇() {
        let r = Rig(); var s = r.feed.now; s.fans = []; r.feed.push(s); r.old(4, fan: nil); let p = pane(r); #expect(!words(p).contains { $0.contains("转") } && all(Wave.self, in: all(NowCard.self, in: p)[0]).count == 2 && !heard(p).contains { $0.contains("转速 ") }, "\(words(p))")
        func x(_ t: String) -> CGFloat { (main(p).layer!.sublayers ?? []).first { $0 is TextLine && words(one($0)) == [t] }?.frame.minX ?? 0 }; #expect(x("最高功耗") > 740 && x("最高温度") > 630); bye(p)
    }
    /// 没有能效核的只有两样，平分这一行；有超级核的写超级核
    @Test(arguments: [(0, 8, 4, ["性能核", "能效核", "GPU"]), (4, 0, 6, ["超级核", "能效核", "GPU"]), (6, 12, 0, ["超级核和性能核", "GPU"])] as [(Int, Int, Int, [String])]) func 三样叫什么(_ n: (superb: Int, fast: Int, small: Int, names: [String])) {
        var m = Fixture.idle.feed().machine; m.superCores = n.superb; m.performanceCores = n.fast; m.efficiencyCores = n.small; let feed = Feed(machine: m); feed.push(Fixture.busy.feed().now); let r = Rig(feed); r.old(4, parts: n.small > 0 ? 7 : 5, slow: [9, 0, 0]); let p = pane(r), three = all(Lane.self, in: p)
        #expect(zip(lanes(p), n.names).allSatisfy { $0[0].hasPrefix($1) } && three.count == n.names.count && top(p).contains("升温后\(n.names[0])慢 9%") && cut(p).isEmpty, "\(lanes(p))"); #expect(three[0].frame.minX == 16 && three.last!.frame.maxX == 860 && zip(three, three.dropFirst()).allSatisfy { $1.frame.minX - $0.frame.maxX >= 24 })
        #expect(words(all(NowCard.self, in: p)[0]).contains(n.superb > 0 ? "超级核频率" : "性能核频率")); bye(p)
    }
    @Test func 差多少怎么说() {
        #expect(StressPane.gap(.init("102", "°"), .init("103", "°")) == "对比 103°，低 1" && StressPane.gap(.init("103", "°"), .init("68", "°")) == "对比 68°，高 35" && StressPane.gap(.init("103", "°"), .init("103", "°")) == "对比 103°，相同")
        #expect(StressPane.gap(.init("3.2", "GHz"), .init("3.3", "GHz")) == "对比 3.3 GHz，低 0.1" && StressPane.gap(.init("12", "W"), .init("8.5", "W")) == "对比 8.5 W，高 3.5" && StressPane.gap(.init("12", "W"), .init("—")) == "对比 —")
    }

    // MARK: 比

    @Test func 点一条叠上去比_再点一下不比了() {
        let r = Rig(); r.old(4, heat: 98, watts: 85, fan: 2600, marks: [5000, 1000, 4000]); r.old(20, 21, heat: 96, watts: 83, fan: 2400, marks: [5100, 990, 4000]); r.old(86, 16, parts: 4, 600, heat: 68, watts: 42, marks: [0, 0, 4100]); let p = pane(r), chart = all(HeatChart.self, in: p)[0]; #expect(!words(p).contains("取消对比") && !words(p).contains("最近一次"))
        tap(1, p); let day = { (i: Int) in "\(Format.date(p.past[i].run.start)) \([20, 21, 16][i]):14" }; var w = words(p)
        #expect(["对比 96°，高 2", "对比 83 W，高 2", "对比 2400 转，高 200", "取消对比", "最近一次", day(1), "比 \(day(1)) 低 90 分，基本相同", "比所选低 100", "比所选高 10", "分数相同"].allSatisfy(w.contains) && !w.contains { $0.contains("结果仅供参考") } && rows(p)[1].isAccessibilitySelected(), "\(w)"); #expect(words(chart).contains("5:00"))
        // 换一条：压的东西、时长都不一样，横轴到长的那次；分数不比
        tap(2, p); w = words(p); #expect(["压测项目和时长不同，结果仅供参考", "对比 68°，高 30", "对比 0 转，高 2600", "项目或时长不同，不能直接比较"].allSatisfy(w.contains) && !w.contains { $0.contains("所选") } && words(chart).contains("10:00") && !rows(p)[1].isAccessibilitySelected() && rows(p)[2].isAccessibilitySelected(), "\(w)")
        tap(2, p); #expect(!words(p).contains("取消对比") && words(chart).contains("5:00") && top(p).contains("比上次低 90 分，基本相同")); tap(1, p); press("取消对比", in: p); #expect(!words(p).contains("取消对比") && !rows(p)[1].isAccessibilitySelected())
        // 正比着的，去别的页再回来还比着；又压一次，还是和它比
        tap(1, p); p.leave(); let q = pane(r, fresh: false); #expect(words(q).contains("对比 96°，高 2")); long(1, q); r.go(0, 60); q.begin(); r.go(20, 99); q.refresh(r.feed); #expect(words(q).contains("本次") && words(q).contains("对比 96°，高 3")); bye(q)
    }
    /// 时长差不到一成的算一样久，和分数能不能比是同一条线
    @Test func 不一样的地方照实说() {
        func s(_ parts: Int, _ n: Int) -> Shown { Shown(id: nil, parts: parts, seconds: n, heat: [], watts: [], sum: Sum(heat: [], watts: [])) }
        #expect(StressPane.unlike(s(7, 300), s(7, 300)) == nil && StressPane.unlike(s(7, 300), s(7, 270)) == nil && StressPane.unlike(s(7, 300), s(3, 300)) == "压测项目不同，结果仅供参考" && StressPane.unlike(s(7, 300), s(7, 269)) == "压测时长不同，结果仅供参考" && StressPane.unlike(s(7, 300), s(3, 60)) == "压测项目和时长不同，结果仅供参考")
    }
    /// 停在图上哪儿，写那一刻的；数接着来，还停在那一刻
    @Test func 停在图上看那一刻() {
        let r = Rig(); r.old(20, heat: 98); let p = pane(r); p.load((0...300).map { .init(heat: $0 == 150 ? 96 : 70, speed: 3400, watts: 50, fan: 2000) }, length: 300, phase: .done); let g = all(HeatChart.self, in: p)[0]
        g.point(404); #expect(words(g).contains("96°很高") && words(g).contains("第 2:30，整机 50 W") && !words(g).contains { $0.hasPrefix("对比") }, "\(words(g))"); p.refresh(p.feed); #expect(words(g).contains("96°很高")); g.point(10); #expect(words(g).contains("70°") && !words(g).contains("96°很高"))
        tap(1, p); g.point(404); #expect(words(g).contains("96°很高") && words(g).contains("对比 98°")); bye(p)
    }

    /// 灰线夹在那片颜色和线中间。没给的，图层一层都不多
    @Test func 灰线夹在颜色和线中间_没给就不多图层() throws {
        let w = Wave(width: 100, height: 40, ink: .light), g = CAShapeLayer(); w.set([1, 5, 2], min: 0, max: 9); let coat = try #require(w.layer?.sublayers?.first), plain = coat.sublayers ?? []; #expect(w.layer?.sublayers?.count == 1 && plain.count == 2)
        w.between = g; w.set([1, 5, 2], min: 0, max: 9); w.set([2, 4], min: 0, max: 9); #expect(coat.sublayers?.map(ObjectIdentifier.init) == [plain[0], g, plain[1]].map(ObjectIdentifier.init), "再画几次也只有一层"); w.between = nil; w.set([1, 5, 2], min: 0, max: 9); #expect(coat.sublayers?.count == 2)
    }

    // MARK: 名单

    @Test func 名单一行写什么() {
        let r = Rig(); r.old(0, 0, 100); r.old(1); r.old(4, parts: 3, marks: nil); r.old(500, 9, parts: 1, 60); let p = pane(r), day = { (i: Int) in p.past[i].run.start }
        #expect(rows(p).map { words($0)[0] } == ["今天 0:14", "昨天 20:14", "\(Format.date(day(2))) 20:14", Format.date(day(3), "yMMMd")] && rows(p).map { words($0)[1] } == ["全部项目", "全部项目", "性能核、能效核", "性能核"] && rows(p).map { words($0)[2] } == ["1 分 40 秒", "5 分钟", "5 分钟", "1 分钟"])
        #expect(rows(p).map { words($0)[3] } == ["10000分", "10000分", "—", "5000分"] && ["时间", "项目", "时长", "分数", "最高温度", "最高功耗"].allSatisfy(words(list(p)).contains))
        #expect(words(rows(p)[1]).suffix(3) == ["10000分", "98°", "83W"] && rows(p)[1].accessibilityLabel() == "昨天 20:14，全部项目，5 分钟，分数 10000 分，最高温度 98°，最高功耗 83 W"); bye(p)
        var m = r.feed.machine; m.superCores = 6; #expect(RunLine.what(1, m) == "超级核和性能核"); m.performanceCores = 0; #expect(RunLine.what(5, m) == "超级核、GPU")
    }
    /// 英文的核名字长，写不下就换短的，不留省略号
    @Test func 英文名单_写不下的换短的() throws {
        let r = Rig(); r.old(1, parts: 3); r.old(2, parts: 1); try speak(.en); defer { Tongue.use(.zh) }; let p = pane(r)
        #expect(rows(p).map { words($0)[1] } == ["P-cores, E-cores", "Performance cores"], "\(rows(p).map(words))"); #expect((rows(p)[0].accessibilityValue() as? String)?.contains("Performance cores, Efficiency cores") == true, "念的还是全名"); bye(p)
    }
    /// 名单再长也只上下滚：没有横着的滚动条，一行也不比框宽
    @Test(arguments: [720.0, 1100]) func 名单长了自己滚_不横着滚(_ high: Double) throws {
        let r = Rig(); for i in 0..<40 { r.old(i, 9 + i % 12, 599) }; let p = pane(r); p.setFrameSize(NSSize(width: 924, height: high)); let card = list(p), s = try #require(all(ThinScroll.self, in: card).first), page = s.documentView!
        #expect(!s.hasHorizontalScroller && s.horizontalScrollElasticity == .none && page.frame.width <= s.contentView.bounds.width && page.frame.height > s.frame.height && rows(p).count == 40)
        for x in rows(p) { #expect(x.frame.maxX <= page.frame.width); let t = lines(x); #expect(t.allSatisfy { $0.frame.minX >= 0 && $0.frame.maxX <= x.bounds.maxX }); for (a, b) in zip(t, t.dropFirst()) { #expect(a.frame.maxX - 2 <= b.frame.minX + 2, "一列压着一列：\(words(x))") } }
        // 底下淡掉的那截盖在最后一行上面，不能把点击挡了
        #expect(card.hitTest(NSPoint(x: card.frame.midX, y: card.frame.maxY - 6)) is Press, "\(String(describing: card.hitTest(NSPoint(x: card.frame.midX, y: card.frame.maxY - 6))))")
        // 两张卡一样高，正好到这一页的底边留白
        let low = card.convert(card.bounds, to: p); #expect(low.maxY == high - 24 && all(NowCard.self, in: p)[0].frame.height == card.frame.height); bye(p)
    }
    private func lines(_ v: NSView) -> [CALayer] { (v.layer?.sublayers ?? []).filter { $0 is TextLine } }
    /// 压完一次，新的那条在最上面，名单滚回头上
    @Test func 压完一次_名单多一条() {
        let r = Rig(); for i in 1..<30 { r.old(i) }; let p = pane(r), s = all(ThinScroll.self, in: list(p))[0]; s.contentView.scroll(to: NSPoint(x: 0, y: 200)); p.begin(); #expect(rows(p).allSatisfy { $0.onPress != nil }, "正压着的还没记，哪条都能点"); r.go(15); p.finish()
        #expect(rows(p).count == 30 && words(rows(p)[0])[2] == "15 秒" && rows(p)[0].onPress == nil && s.contentView.bounds.minY == 0); bye(p)
    }

    // MARK: 别的

    /// 没有风扇的只有两样
    @Test func 左下那张_几样() {
        let r = Rig(), p = pane(r); func card() -> [String] { words(all(NowCard.self, in: p)[0]) }; #expect(card().contains("性能核频率") && card().contains("最高 3.7 GHz") && card().contains("整机功耗") && card().contains("风扇"))
        r.go(0, 60, mhz: 3600, watts: 12); p.begin(); r.go(10, mhz: 3600, watts: 80); r.go(20, mhz: 3200); p.refresh(r.feed); #expect(card().contains("开始前 12 W") && card().contains("从 3.6 GHz 下降"), "\(card())"); p.finish()
        var s = r.feed.now; s.fans = []; r.feed.push(s); p.refresh(r.feed); #expect(!card().contains("风扇") && all(Wave.self, in: all(NowCard.self, in: p)[0]).count == 2)
        // 窗口拉高了，曲线跟着高
        func high() -> CGFloat { all(Wave.self, in: all(NowCard.self, in: p)[0])[0].frame.height }; let was = high(); p.setFrameSize(NSSize(width: 924, height: 1100)); #expect(high() > was + 20); bye(p)
    }
    /// 频率刚开始那几秒还在往上爬，不算掉下来；一两秒的起伏也不算
    @Test func 频率掉没掉() {
        let up = stride(from: 1200.0, through: 3400, by: 200).map { $0 as Double? }, flat = [Double?](repeating: 3400, count: 30), dip = [Double?](repeating: 3200, count: 8)
        #expect(StressPane.fell(up + flat) == nil && StressPane.fell(up + flat + [2600] + flat) == nil && StressPane.fell(up + flat + dip + flat) == 3400); #expect(StressPane.fell(up + flat + [Double?](repeating: 3300, count: 8)) == nil, "晃一点不算")
        #expect(StressPane.fell([]) == nil && StressPane.fell([Double?](repeating: nil, count: 40)) == nil && StressPane.fell([Double?](repeating: 1200, count: 8)) == nil); let hot = Sum(heat: [40, nil, 97, 97, 60], watts: [nil, 20, 31], fan: [0, nil, 900]); #expect(hot.hot == 97 && hot.when == 2 && hot.watts == 31 && hot.fan == 900)
    }
    @Test func 时间怎么写() { #expect(StressPane.words(40) == "40 秒" && StressPane.words(60) == "1 分钟" && StressPane.words(100) == "1 分 40 秒" && StressPane.clock(259) == "4:19") }
    /// 读屏软件听得到的
    @Test func 压力测试的状态() {
        let r = Rig(), p = pane(r); defer { bye(p) }; r.go(0, 70, mhz: 3600, watts: 60, rpm: 2000); p.refresh(r.feed); #expect(heard(p).contains("尚未测试，选中的部件满载运行几分钟，测出速度和最高温度") && heard(p).contains("性能核 未测试"), "\(heard(p))")
        p.begin(); r.run(60); p.refresh(r.feed); #expect(heard(p).contains("当前温度 70°，已进行 1 分钟，剩余 4 分钟，最高温度 70° 第 0:00，最高功耗 60 W 整机，最高转速 2000 转 风扇，每分钟"), "\(heard(p))")
        p.finish(); #expect(heard(p).contains { $0.hasPrefix("10000 分，提前停止，共 1 分钟，暂无相同项目和时长的记录，升温后速度没有下降，最高温度 70°") } && heard(p).contains("性能核 5000 分，升温后没有变慢")); #expect(heard(p).contains { $0.hasPrefix("性能核频率 ") } && heard(p).contains { $0.hasPrefix("整机功耗 ") } && heard(p).contains("本次，最高 70°"), "\(heard(p))")
    }
    /// 中英文每一种样子，字都写得下，左边那几行碰不到右头的三个数，三样各自的两头也不碰着
    @Test(arguments: [Language.zh, .en]) func 字都放得下(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }
        func look(_ p: StressPane, _ what: String) {
            #expect(cut(p).isEmpty, "\(what)：\(cut(p))"); let t = lines(main(p)).filter { !$0.isHidden && $0.frame.width > 4 }.map { $0.frame.insetBy(dx: 2, dy: 3) }
            for (i, a) in t.enumerated() { #expect(a.maxX <= 862, "\(what)"); for b in t[(i + 1)...] { #expect(!a.intersects(b), "\(what)：两行字压着了 \(a) \(b)") } }
            for x in all(Lane.self, in: p) { let t = lines(x).map(\.frame); #expect(t[0].maxX - 2 <= t[1].minX + 2 && t[2].maxX + 4 <= t[3].minX, "\(what)：\(words(x))") }
            if l == .en { #expect(!(words(p) + heard(p)).joined().contains { $0 >= "\u{4E00}" && $0 <= "\u{9FFF}" }, "\(what)：\((words(p) + heard(p)).filter { $0.contains { $0 >= "\u{4E00}" && $0 <= "\u{9FFF}" } })") }
        }
        for (superb, fast, small) in [(0, 8, 4), (4, 0, 6), (6, 12, 0)] {
            var m = Fixture.idle.feed().machine; m.superCores = superb; m.performanceCores = fast; m.efficiencyCores = small; let feed = Feed(machine: m), all = small > 0 ? 7 : 5; feed.push(Fixture.busy.feed().now); let r = Rig(feed), who = "\(l) \(superb)+\(fast)+\(small)"; look(pane(r), who + " 没压过")
            r.old(300, 23, parts: all, heat: 104, watts: 121, fan: 4900, marks: [11_020, 1980, 9870], slow: [9, 0, 0]); r.old(280, 23, parts: 1, 60, heat: 99, watts: 45, fan: 0, marks: nil); r.old(31, 23, parts: all, heat: 99, watts: 118, fan: 5340, marks: [11_000, 1990, 9860], slow: [22, 11, 19]); let p = pane(r); look(p, who + " 最近一次")
            for i in 1...2 { tap(i, p); look(p, who + " 比第 \(i) 条"); tap(i, p) }; r.go(0, 60, mhz: 3600, watts: 12, rpm: 0); p.begin(); look(p, who + " 刚开始"); r.run(12, 101); r.speed = [.performance: 4000, .efficiency: 600, .gpu: 3000]; r.go(45, 101, mhz: 3000, watts: 121, rpm: 5340); p.refresh(feed); look(p, who + " 正在压"); p.finish(); look(p, who + " 停早了"); r.others = 50; p.begin(); r.run(100); p.finish(); look(p, who + " 别的在忙"); bye(p)
        }
    }
    /// 英文的名字长，三样要短一起短；读屏软件照念全名
    @Test func 英文三样的名字一起变短() throws {
        try speak(.en); defer { Tongue.use(.zh) }; let r = Rig(); r.old(4); let p = pane(r); #expect(lanes(p).map { $0[0] } == ["P-coresvideo export, games", "E-coreseveryday tasks", "GPUgraphics, images"], "\(lanes(p))"); #expect(heard(p).contains { $0.hasPrefix("Performance cores 5000 pts") }); bye(p)
    }
    /// 真压 3 秒性能核：数得出来，存得下来。平时不跑，要看真的再开
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FP_BURN"] == "1")) func 真的压三秒() async throws {
        let e = StressPane.Engine.real, was = e.spent(); #expect(e.start(1)); try await Task.sleep(for: .seconds(3)); let n = e.done(), used = e.spent() - was; e.stop(); print("真压 3 秒：", n, "自己用了", used, "秒"); let mark = n[0] / 3 * StressScore.scale(.performance); print("性能核", Int(mark), "分"); #expect(n.count == 3 && mark > 100 && mark < 100_000 && n[1] == 0 && n[2] == 0 && used > 3, "累计要照整数换成小数，不能按位当成小数")
    }
}
