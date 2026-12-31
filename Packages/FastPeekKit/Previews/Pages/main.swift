import AppKit
@testable import Core
import Kit
import PreviewHost
@testable import WindowPages

// 大窗口里设置和工具的九页。--show 写页名（general、display、reads、keys、alerts、clock、me、about、stress）；me 是“关于”，about 是“本机信息”；hello 是第一次打开的小窗。
// --over 鼠标停在哪一个上，也写读屏软件念的名字，写开头几个字就行；
// --tip 1 压力测试的问号停上去出的说明卡，照真的位置摆在页面上；
// --press 按读屏软件念的名字点几下，用逗号隔开，写开头几个字就行：
//
//     preview-pages --show alerts --press "添加" --st busy --theme dark --shot out.png
//     preview-pages --show display --set '{"icon":"custom"}' --shot out.png
//
// --st idle|busy|low 平时、干重活、快见底；
// --set 直接给一份设置，写 JSON，没写的照默认；--battery 0 当成没有电池的电脑；--fans 0 当成没有风扇的；--cut 1 当成图标被刘海挡住了；--login 0 小窗里“登录时自动打开”画成关着；--notch 0 当成没有刘海的屏；
// --home 主时区定在哪，写时区（Asia/Shanghai）或城市名（北京），auto 是跟着系统。写了它，示例的时刻就是北京那一刻的；要装成电脑在别处，起的时候前面加 TZ=America/Los_Angeles；
// --height 多高，默认照内容；--city 1 世界时钟加三个城市，--find 在加城市的框里打几个字，"" 是只点开；
// --rec year|y3|new|none 通用页里记着的数据：记了将近一年、三年（一直保留才看得到）、今天才开始、一条都没有；
// --stress running|done|early 压力测试压到一半、压完了、中途停了，--runs 0 以前压过几次，--crowd 1 压着时别的软件也在忙，--vs 2 拿第几条来比，--at 200 是鼠标停在曲线上从左数 200 点的地方；--update checking|found|loading|unpacking|installing|net|cut|bad|swapped 更新到哪一步，net 是没查成，cut 是下载断了，bad 是没通过校验。再写 --press 更新日志 就打开更新日志；--check 1 自检查完了，all 是再点开“看全部”，busy 是正在查

/// 先找名字一模一样的，没有再找这么开头的
func press(_ name: Substring, in v: NSView) -> Bool { press(in: v) { $0 == name } || press(in: v) { $0.hasPrefix(name) } }
func press(in v: NSView, _ fits: (String) -> Bool) -> Bool {
    if v.isHidden { return false }
    if v.isAccessibilityElement(), v.accessibilityLabel().map(fits) == true, v.accessibilityPerformPress() { return true }
    return v.subviews.contains { press(in: $0, fits) }
}
func all<V: NSView>(_ t: V.Type, in v: NSView) -> [V] { (v as? V).map { [$0] } ?? v.subviews.flatMap { all(t, in: $0) } }

/// 编一份记着的：每样从哪天开始记，照它放一条；压力测试六次。都在临时目录里，用完就删
@MainActor func past(_ rec: String, _ folder: URL) -> (History, StressLog) {
    let h = History(path: folder.appending(path: "h.sqlite").path, readOnly: false), log = StressLog(folder: folder.appending(path: "Stress")), cal = Calendar.current, now = Date(), today = cal.startOfDay(for: now)
    func put(_ days: Double, _ f: (inout Snapshot) -> Void) { var s = Snapshot(); s.time = rec == "new" ? now.addingTimeInterval(-600) : today.addingTimeInterval(43_200 - days * 86_400); f(&s); h.add(s); h.flush() }
    guard rec != "none" else { return (h, log) }
    if rec == "y3" { h.days = [:] }
    put(rec == "y3" ? 1104 : 361) { $0.cpu.temperature = 50; $0.cpu.user = 9; $0.cpu.system = 3; $0.memory.use = 40; $0.power.system = 8 }; put(300) { $0.gpu.use = 5; $0.disk.read = 1e6 }; put(210) { $0.battery = Battery(percent: 80, state: .plugged, minutes: nil) }; put(20) { $0.network.down = 1e6; $0.network.up = 1e5 }
    if rec != "new" { for d in [1.0, 3, 8, 12, 19, 27] { log.save(.init(start: today.addingTimeInterval(36_000 - d * 86_400), parts: 7, planned: 300, seconds: 300, heat: [90], speed: [3400], watts: [60], fan: [2000])) } }
    return (h, log)
}

/// 垫在最底下的那层灰，真的大窗口里由窗口垫
final class Stage: Box { init(_ v: NSView, _ color: CGColor) { super.init(CGRect(origin: .zero, size: v.frame.size)); layer!.backgroundColor = color; addSubview(v) } }

// 示例的时刻照这个程序的时区算，先放在北京造，造完再换
if CommandLine.arguments.contains("--home") { NSTimeZone.default = TimeZone(identifier: "Asia/Shanghai")! }

PreviewHost.Preview.run { p in
    let ink = Ink.window(dark: p.ink.isDark); DisplayPane.hasNotch = { _ in p["notch"] != "0" }
    var s = Settings(); s.watches = [Watch(.gpuTemperature, above: true, 70, minutes: 3)]; s.hours = .h24
    s.keys = ["panel": HotKey(49, .option, "空格"), "procs": HotKey(35, [.option, .command], "P")]
    if p["city"] != nil { s.cities = ["Asia/Tokyo", "Europe/London", "America/New_York"].map { City($0) } }
    if let t = p["set"] { guard let v = SettingsStore.decode(t) else { print("--set 不是一份设置"); exit(2) }; s = v }
    if let z = p["home"], z != "auto" { guard let c = TimeZone(identifier: z).map({ _ in City(z) }) ?? WorldClock.find(z).first else { print("--home 不是一个时区，也不是一座城市"); exit(2) }; s.homeCity = c }
    HomeZone.use(s)
    if p["battery"] == "0" { p.feed.machine.hasBattery = false; var n = p.feed.now; n.battery = nil; p.feed.push(n) }
    if p["fans"] == "0" { var n = p.feed.now; n.fans = []; p.feed.push(n) }
    let store = SettingsStore(inMemory: s), agent = AgentLink(showing: AgentState()); agent.set { $0.login = true; $0.iconCut = p["cut"] != nil }
    var u = UpdateState(); u.clock.good = Date().addingTimeInterval(-3600); SelfPane.version = "0.1.0"
    if let k = p["update"] {
        // 隔了一版没更新的：清单里两版，都比正在用的新。写法照发布流程，中英两份在一起
        func notes(_ zh: [String], _ en: [String]) -> String { "<ul lang=\"zh-Hans\">" + zh.map { "<li>\($0)</li>" }.joined() + "</ul><ul lang=\"en\">" + en.map { "<li>\($0)</li>" }.joined() + "</ul>" }
        var new = UpdateState.Found(version: "0.2.0", build: "4", notes: notes(["新增：历史页可自定义时间范围，保留的记录均可查看", "新增：菜单栏图标下方可显示提醒", "新增：历史卡片可显示最高、平均或最低值", "优化：灵动岛两侧宽度一致", "优化：点击柱形图中的一根柱，可进入那个月、那一周或那一天，再逐层返回；30 天以内精确到分钟"],
            ["New: Pick a custom range on the History page and browse everything that is kept", "New: Alerts can appear under the menu bar icon", "New: History cards can show the highest, average, or lowest value", "Improved: Both sides of the island are the same width", "Improved: Click a bar to open that month, week, or day, then step back out. Down to the minute within 30 days"]), bytes: 2_100_000, date: "Fri, 22 Jan 2027 20:00:00 +0800")
        new.older = [.init(version: "0.1.1", build: "3", notes: notes(["优化：进程页打开后立即显示内容", "修复：历史页为没有记录的时段留出空白的问题"], ["Improved: The Processes page shows its list right away", "Fixed: The History page left gaps where nothing was recorded"]), bytes: 0, date: "Wed, 20 Jan 2027 20:00:00 +0800")]; u.found = new
        switch k {
        case "loading": u.phase = .loading; u.done = 0.42
        case "unpacking": u.phase = .unpacking
        case "installing": u.phase = .installing
        case "checking": u.found = nil; u.phase = .checking
        case "net": u.found = nil; u.trouble = .init(L("检查失败"), L("网络未连接，无法获取版本信息"), .check)
        case "cut": u.trouble = .init(L("下载中断"), L("网络已断开，%@ 尚未安装", new.version), .install)
        case "bad": u.trouble = .init(L("%@ 未通过校验", new.version), L("下载的文件与发布版本不一致，已删除"), .install)
        case "swapped": u.found = nil; u.swapped = new.installed; SelfPane.version = new.version
        default: break
        }
    }
    if p.show == "hello" { let c = HelloCard(ink: ink, store: store, login: p["login"] != "0", feed: p.feed); for name in (p["press"] ?? "").split(separator: ",") { _ = press(name, in: c) }; return Stage(c, Ink.hex(p.ink.isDark ? 0x1D2833 : 0xA9BDCF)) }
    let isStuck = p["check"] == "busy"
    GeneralPane.runCheck = { _, _ in if isStuck { try? await Task.sleep(for: .seconds(60)) }; return SelfCheck.rows(p.feed.now, p.feed.procs, p.feed.machine) }
    let page = WindowPage(rawValue: p.show) ?? .reads, pane: WindowPane
    let folder = FileManager.default.temporaryDirectory.appending(path: "fastpeek-pages-\(getpid())"); try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let (kept, log) = past(p["rec"] ?? "year", folder); atexit { try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appending(path: "fastpeek-pages-\(getpid())")) }
    if page == .stress {
        let hasFan = p["fans"] != "0", isBusy = p["crowd"] != nil
        // 压一次，编的，不真的去压。走法照稿子。warm 是那天热几度，floor 是性能核降到哪儿，luck 是每次总会差的那一点
        func run(_ start: Date, _ parts: Int, _ seconds: Int, warm: Double, floor: Double, luck: Double = 0) -> StressRun {
            let p = parts & 1 != 0, e = parts & 2 != 0, g = parts & 4 != 0, rest = 42 + warm, idle = 9.0
            let goal = max(rest, p ? (g ? 104.4 : 101) : g ? 63 : e ? 71 : 43) + warm, load = max(idle, 8 + (p ? 41 : 0) + (e ? 6 : 0) + (g ? 29 : 0)) + warm
            var heat = [rest], speed = [3500.0], watts = [idle], fan = [0.0], flow = [1.0], rates: [StressPart: [Double?]] = [:]
            for t in 1...seconds {
                let x = Double(t), c = heat[t - 1] + (goal - heat[t - 1]) * 0.038 + sin(x / 7) * 0.25, f = c > 99 ? min(2600, fan[t - 1] + 45) : fan[t - 1]
                heat.append(min(104.4, c - (f > 1800 ? 0.2 : 0))); speed.append(c > 98 ? max(floor, speed[t - 1] - 15) : speed[t - 1]); watts.append(watts[t - 1] + (load - watts[t - 1]) * 0.3 + sin(x / 5) * 0.8); fan.append(f); flow.append(g && c > 98 ? max(0.98, flow[t - 1] - 0.001) : flow[t - 1])
            }
            // 性能核照频率走，GPU 热了略慢一点，能效核不慢。满分照稿子
            for (k, full, at) in [(StressPart.performance, 5400.0, speed.map { $0 / 3500 }), (.efficiency, 1000, speed.map { _ in 1 }), (.gpu, 4100, flow)] where parts & k.rawValue != 0 { rates[k] = [nil] + at.dropFirst().map { $0 * full * (1 + luck) / StressScore.scale(k) } }
            return StressRun(start: start, parts: parts, planned: seconds, seconds: seconds, heat: heat, speed: speed, watts: watts, fan: hasFan ? fan : [], rates: rates, isBusy: isBusy)
        }
        /// 第 t 秒里各算完多少
        func did(_ r: StressRun, _ t: Int) -> [StressPart: Double] { StressPart.allCases.reduce(into: [:]) { let v = r.rates($1); if v.indices.contains(t) { $0[$1] = v[t] } } }
        // 以前压过的几次，头六次照稿子，再多就往前重复。--runs 0 是一次都没压过
        let six: [(back: Int, h: Int, m: Int, parts: Int, long: Int, warm: Double, floor: Double, luck: Double)] = [(4, 20, 14, 7, 300, -1, 3200, 0.002), (20, 21, 36, 7, 300, -3, 3300, -0.003), (43, 10, 20, 3, 300, -2, 3400, 0.004), (86, 16, 5, 4, 600, 3, 3500, -0.002), (141, 15, 42, 7, 600, 1, 2900, 0.001), (254, 22, 8, 1, 60, 0, 3500, 0)]
        let book = StressLog(folder: folder.appending(path: "Runs")), c = Calendar.current; StressPane.kept = .init()
        for i in 0..<(p["runs"].flatMap(Int.init) ?? 6) {
            let x = six[i % 6], day = c.date(byAdding: .day, value: -(x.back + i / 6 * 260), to: p.feed.clock)!; book.save(run(c.date(bySettingHour: x.h, minute: x.m, second: 0, of: day)!, x.parts, x.long, warm: x.warm, floor: x.floor, luck: x.luck))
        }
        let t = StressPane(feed: p.feed, ink: ink, store: store, stress: book, engine: .init(start: { _ in true }, stop: {}, top: 3696)); pane = t
        if let k = p["stress"] {
            let n = 300, last = k == "done" ? n : 144, r = run(p.feed.clock, 7, n, warm: 0, floor: 3100), log = (0...last).map { StressPane.Point(heat: r.heat[$0], speed: r.speed[$0], watts: r.watts[$0], fan: r.fan.isEmpty ? nil : r.fan[$0], done: did(r, $0), others: isBusy ? 20 : 0) }
            var now = p.feed.now; now.cpu.temperature = log.last!.heat; now.cpu.performanceMHz = log.last!.speed; now.power.system = log.last!.watts; for i in now.fans.indices { now.fans[i].rpm = log.last!.fan }; p.feed.push(now)
            t.load(log, length: n, phase: k == "running" ? .running : .done)
        }
        if let i = p["vs"].flatMap(Int.init), t.past.indices.contains(i) { all(RunCard.self, in: t).first?.onPick?(t.past[i].id) }
        if let x = p["at"].flatMap(Double.init) { all(HeatChart.self, in: t).first?.point(CGFloat(x)) }
    } else { pane = settingsPage(page, feed: p.feed, ink: ink, store: store, agent: agent, update: UpdateLink(showing: u), stress: log, history: { kept })! }
    for name in (p["press"] ?? "").split(separator: ",") where !press(name, in: pane) { print("没找到：\(name)") }
    // 鼠标真停上去时，那一行也知道
    if let n = p["over"] { if let b = all(Press.self, in: pane).first(where: { $0.accessibilityLabel()?.hasPrefix(n) == true }) { b.over(true); b.superview?.mouseEntered(with: NSEvent()) } else { print("没找到：\(n)") } }
    if p["tip"] != nil, let b = all(IconButton.self, in: pane).first(where: { $0.accessibilityLabel() == $0.tipText }), let card = b.tipView { b.over(true); let at = b.convert(b.bounds, to: pane); card.setFrameOrigin(NSPoint(x: at.minX - 12, y: at.maxY + 8)); pane.addSubview(card) }
    if let k = p["check"] { _ = press(Substring(L("检查")), in: pane); RunLoop.main.run(until: Date().addingTimeInterval(0.3)); if k == "all" { _ = press(Substring(L("查看全部")), in: pane) } }
    @MainActor func size() { if let x = pane as? SettingsPane { pane.setFrameSize(NSSize(width: WindowPane.width, height: p["height"].flatMap(Double.init).map { CGFloat($0) } ?? max(720, x.full))) } }
    size(); if let t = p["find"], let e = all(Entry.self, in: pane).first(where: { !($0 is NumberEntry) }) { e.focus(); e.text = t; e.onChange?(t); size() }
    return Stage(pane, ink.page)
}
