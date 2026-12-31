import AppKit
@testable import BigWindow
@testable import Core
import Fixture
import Kit
import PreviewHost
import SQLite3

// 整个大窗口，存成图片。--show 写页名（history、display……）；--press 按读屏软件念的名字点几下，用逗号隔开，写开头几个字就行，“柱12”是点大图上从左数第 12 根（从 0 数起）：
//
//     preview-window --show history --press "CPU,7 天" --st busy --theme dark --shot out.png
//
// --st 平时、干重活、快见底：idle|busy|low；--rec 记了多久：long|year|days|new|none，long 是两年九个月；--keep 留多少天，0 是一直留着，long 平时就是；--own 自定义里填的：3d、24h、90m；--clear 删掉哪几类（temperature,apps……），--again 删完又记了多少分钟；--at 从别处点进来看哪一样（core.3、Tp01、fan.0……）；
// --over 鼠标停在图上从左数几点的地方；--scroll 右边那一栏滚到多高；--fresh 有新版；--height 窗口多高；--off 关掉哪几类；--offline 断着网；--paused 暂停着；--bare 哪样忙都不帮。
// --home 主时区选哪座城市（上海、Asia/Shanghai），auto 是跟着系统；电脑在哪用 TZ=America/Los_Angeles 起。写了它，示例的数就是北京那一刻的，和稿子的“电脑带到”一样；
// 写 --window 就开一个真的窗口，数每秒变一次。

func press(_ name: Substring, in v: NSView) -> Bool {
    // 大图上从左数第几根柱
    if name.hasPrefix("柱"), let i = Int(name.dropFirst()), let c = every(HistoryChart.self, in: v).first, let n = c.record?.points.count, let w = c.subviews[0].layer!.sublayers!.first(where: { !($0 is TextLine) && $0.frame.height == 1 })?.frame.width { c.choose(w * (CGFloat(i) + 0.5) / CGFloat(n)); return true }
    if !v.isHidden, v.isAccessibilityElement(), v.accessibilityLabel()?.hasPrefix(name) == true, v.accessibilityPerformPress() { return true }
    return v.subviews.contains { press(name, in: $0) }
}
func every<T: NSView>(_ kind: T.Type, in v: NSView) -> [T] { (v as? T).map { [$0] } ?? v.subviews.flatMap { every(kind, in: $0) } }

/// 另抄一份库来改，原来那份别的预览还要用
@MainActor func copied(_ h: History, _ name: String) -> String {
    let path = FileManager.default.temporaryDirectory.appending(path: "fastpeek-past-\(name).sqlite").path, fm = FileManager.default
    for x in ["", "-wal", "-shm"] { try? fm.removeItem(atPath: path + x) }; try! fm.copyItem(atPath: h.path, toPath: path); return path
}
/// 记了两年九个月的：把一年的按小时记的，往前再抄两遍，隔 364 天，星期几还对得上；头上去掉三个月，从月中间开始
@MainActor func long(_ h: History, _ st: Past.State) -> History {
    let path = copied(h, "\(st.rawValue)-long"); var db: OpaquePointer?; sqlite3_open(path, &db)
    for i in 1...2 { sqlite3_exec(db, "INSERT OR IGNORE INTO hour SELECT t - \(364 * 24 * i), lo, av, hi, secs, hot, top, at FROM hour WHERE t > (SELECT max(t) FROM hour) - \(364 * 24)", nil, nil, nil) }
    sqlite3_exec(db, "DELETE FROM hour WHERE t < (SELECT min(t) FROM hour) + \(97 * 24 + 9)", nil, nil, nil); sqlite3_close(db); return History(path: path, readOnly: true)
}
/// 真的删一次，再接着记几分钟
@MainActor func cleared(_ h: History, _ what: String, _ st: Past.State, again: Int, now: Snapshot) -> History {
    let h = History(path: copied(h, "\(st.rawValue)-without-\(what.replacing(",", with: "-"))"), readOnly: false); h.days = [:]; h.clear(Set(what.split(separator: ",").compactMap { Keep(rawValue: String($0)) }))
    for m in (0..<again).reversed() { var s = now; s.time -= Double(m) * 60; s.cpu.temperature = 50 + 20 * sin(Double(m) / 25); h.add(s) }; h.flush(); return h
}

// 示例的时刻照这个程序的时区算，先放在北京造数，造完再换。库另放一处，别和平时那份混了：临时目录是问系统要的，改 TMPDIR 不管用，要改后面接的那一截
let isAway = CommandLine.arguments.contains("--home")
if isAway { setenv("DIRHELPER_USER_DIR_SUFFIX", "fastpeek-past-beijing", 1); try! FileManager.default.createDirectory(at: FileManager.default.temporaryDirectory, withIntermediateDirectories: true); NSTimeZone.default = TimeZone(identifier: "Asia/Shanghai")! }

PreviewHost.Preview.run { p in
    let st = Past.State(rawValue: p["st"] ?? "") ?? .idle; var history = Past.history(st, Past.Record(rawValue: p["rec"] ?? "") ?? .year); if p["rec"] == "long" { history = long(history, st) }
    if let what = p["clear"] { history = cleared(history, what, st, again: p["again"].flatMap(Int.init) ?? 0, now: Past.now(st, p.feed.now)) }
    let off = Set((p["off"] ?? "").split(separator: ",").compactMap { Topic(rawValue: String($0)) })
    var s = Settings(); s.islandOn = true; s.ballOn = true; s.paused = p["paused"] != nil; s.off = off; s.theme = p["theme"] == "dark" ? .dark : .light
    s.keep = KeepSpan(p["keep"].flatMap(Int.init) ?? (p["rec"] == "long" ? 0 : 365)); if let x = p["own"].flatMap(Own.init(saved:)) { HistoryPane.kept.own = x }
    var now = Past.now(st, p.feed.now)
    // 关掉的模块，真的软件不读，这里也空着
    if off.contains(.temperature) { now.sensors = []; now.fans = []; now.cpu.temperature = nil; now.gpu.temperature = nil; for i in now.cpu.cores.indices { now.cpu.cores[i].temperature = nil } }
    if off.contains(.cpu) { let t = now.cpu.temperature; now.cpu = CPU(); now.cpu.temperature = t }; if off.contains(.gpu) { let t = now.gpu.temperature; now.gpu = GPU(); now.gpu.temperature = t }
    if off.contains(.disk) { now.disk = Disk() }; if off.contains(.network) { now.network = Network() }; if off.contains(.battery) { now.battery = nil; now.accessories = []; now.power = Power() }; if off.contains(.memory) { now.memory = Memory() }
    if p["offline"] != nil { now.network.isOnline = false; now.network.ping = nil }
    p.feed.load(now, trail: p.feed.trail, procs: p.feed.procs, day: history.today(now: st.clock)); if p["fresh"] != nil { p.feed.fresh = .init(version: "0.2.0", build: "9", notes: "", bytes: 0) }
    let traffic = HistoryHelp.Traffic(since: Fixture.date(-20 * 1440), down: 84.2e9, up: 5.1e9), outages = Past.outages(st).map { o in HistoryHelp.Outage(start: o.from, end: o.secs.map { o.from + $0 }) }
    if isAway { if let h = p["home"], h != "auto" { s.homeCity = h.contains("/") ? City(h) : WorldClock.find(h).first }; HomeZone.use(s) }
    let c = WindowController(feed: p.feed, store: SettingsStore(inMemory: s), history: history) { _ in nil }
    if p["bare"] == nil {
        c.help.findAddress = { try? await Task.sleep(for: .seconds(1)); return ("203.0.113.58", "CN") }; c.help.ask = { _ in }; c.help.copy = { _ in }       // 出图时点“复制”，别动这台电脑的剪贴板
        c.help.traffic = { traffic }; c.help.outages = { outages }
    }
    // 预览不记上次的大小，不然存出来的图时高时矮
    c.window.setFrameAutosaveName(""); c.window.setContentSize(CGSize(width: 1120, height: p["height"].flatMap(Double.init) ?? 720))
    c.show(WindowPage(rawValue: p.show) ?? .history, at: p["at"].map { Metric($0) }); let root = c.window.contentView as! Box
    for name in (p["press"] ?? "").split(separator: ",") { root.refresh(p.feed); if !press(name, in: root) { print("没找到：\(name)") } }
    root.refresh(p.feed)
    if let x = p["over"].flatMap(Double.init) { every(HistoryChart.self, in: root).first?.point(x) }
    if let y = p["scroll"].flatMap(Double.init) { every(HistorySide.self, in: root).first?.top = y }
    if p["shot"] != nil { return root }

    // 真的窗口：自己跑起来，不往下走，那边就不会再开一个小窗口
    c.onClose = { exit(0) }; c.window.orderFrontRegardless()
    let t = Timer(timeInterval: 1, repeats: true) { _ in
        MainActor.assumeIsolated {
            var s = p.feed.now; s.time += 1; s.cpu.temperature = 60 + 20 * sin(s.time.timeIntervalSince1970 / 7); s.cpu.user = 40 + 30 * sin(s.time.timeIntervalSince1970 / 5); p.feed.push(s)
        }
    }
    RunLoop.main.add(t, forMode: .common); NSApp.run(); exit(0)
}
