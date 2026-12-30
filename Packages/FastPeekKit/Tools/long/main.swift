// 长开检查：把开几天才会遇到的事，在一分钟里反复做几百遍，看占用涨不涨。跑法见 Tools/long.sh。
//
//   long-run 哪一种 几秒 [历史库]
//
// 每一种先热身几圈，再比头尾：堆里多出来的超过上限，或者占用超过上限，退出码是 1。
// 窗口真的摆上去、真的画，不过全透明、点不着，只有一个点宽在屏幕右边沿里，不打扰用电脑的人。
import AppKit
import BigWindow
import BodyPage
@testable import Core
import Detail
@testable import Island
import Kit
import Panel
import Probe
import ProcsPage
import WindowPages

let arg = CommandLine.arguments
guard arg.count > 2, let secs = Double(arg[2]) else { print("long-run 哪一种 几秒 [历史库]"); exit(2) }
let mode = arg[1], began = Date()

// ———— 量 ————
struct Use { var foot = 0.0, heap = 0.0, blocks = 0.0 }
/// 占用和活动监视器里写的是同一个数；堆是程序自己要来、还没还的
func use() -> Use {
    var r = rusage_info_v4(), s = malloc_statistics_t()
    _ = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
    malloc_zone_statistics(nil, &s); return Use(foot: Double(r.ri_phys_footprint) / 1e6, heap: Double(s.size_in_use) / 1e6, blocks: Double(s.blocks_in_use))
}
func spin(_ t: Double) { let end = Date() + t; while Date() < end { autoreleasepool { _ = RunLoop.main.run(mode: .default, before: min(end, Date() + 0.05)) } } }
func isGoing() -> Bool { Date().timeIntervalSince(began) < secs }

/// 反复做一件事。warm 圈以后开始算，heap 是堆里最多能多出几 MB，cap 是占用最高能到几 MB（这是调试版，比发布版大）
func laps(_ name: String, warm: Int, heap: Double, cap: Double, _ f: (Int) -> Void) -> Never {
    var n = 0, a = Use(), top = 0.0
    while isGoing() || n < warm + 5 { autoreleasepool { f(n) }; n += 1; if n == warm { spin(0.5); a = use() }; if n % 5 == 0 { top = max(top, use().foot) } }
    spin(1); let b = use(), k = Double(n - warm), more = b.heap - a.heap, isBad = more > heap || max(top, b.foot) > cap
    print(String(format: "%@ %@：%d 遍，堆 %.1f → %.1f MB（每遍多 %.0f 字节、%.1f 块），占用 %.1f → %.1f，最高 %.1f MB", isBad ? "✘" : "✔", name, n, a.heap, b.heap, more * 1e6 / k, (b.blocks - a.blocks) / k, a.foot, b.foot, max(top, b.foot)))
    if more > heap { print("  堆里多了 \(String(format: "%.1f", more)) MB，上限 \(heap)") }; if max(top, b.foot) > cap { print("  占用超过了 \(cap) MB") }
    UserDefaults.standard.removePersistentDomain(forName: ProcessInfo.processInfo.processName); exit(isBad ? 1 : 0)
}

// ———— 后台 ————
/// “改期限、删几样”那一种用的文件，完了就删
let keepAt = FileManager.default.temporaryDirectory.appending(path: "fastpeek-long-keep-\(getpid())")
/// 开一个马上就完的进程
@Sendable nonisolated func spawn() {
    var p: pid_t = 0, s: Int32 = 0; var a: [UnsafeMutablePointer<CChar>?] = [strdup("/usr/bin/true"), nil]
    posix_spawn(&p, "/usr/bin/true", nil, nil, &a, environ); free(a[0]); waitpid(p, &s, 0)
}
/// 本机自己连自己：连上、发几个字节、马上断
final class Door {
    private let door = socket(AF_INET, SOCK_STREAM, 0); private var at = sockaddr_in()
    init() {
        at.sin_family = sa_family_t(AF_INET); at.sin_addr.s_addr = inet_addr("127.0.0.1"); at.sin_len = 16; var len: socklen_t = 16
        _ = with { bind(door, $0, 16) }; listen(door, 128); _ = withUnsafeMutablePointer(to: &at) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(door, $0, &len) } }
    }
    private func with(_ f: (UnsafePointer<sockaddr>) -> Int32) -> Int32 { withUnsafePointer(to: &at) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { f($0) } } }
    func knock() {
        let c = socket(AF_INET, SOCK_STREAM, 0), u = socket(AF_INET, SOCK_DGRAM, 0); var b: [UInt8] = [1, 2, 3], now = linger(l_onoff: 1, l_linger: 0); setsockopt(c, SOL_SOCKET, SO_LINGER, &now, 8)
        if with({ connect(c, $0, 16) }) == 0 { let s = accept(door, nil, nil); write(c, &b, 3); setsockopt(s, SOL_SOCKET, SO_LINGER, &now, 8); close(s) }
        _ = with { Int32(sendto(u, &b, 1, 0, $0, 16)) }; close(c); close(u)
    }
}
/// 图标一直藏着，不在用电脑的人的菜单栏上动来动去。系统留不留下它的窗口，和露没露面没关系
func hideMarks() {
    let set = NSSelectorFromString("setVisible:"), m = class_getInstanceMethod(NSStatusItem.self, set)!, was = method_getImplementation(m)
    typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Void
    let hide: @convention(block) (AnyObject, Bool) -> Void = { i, _ in unsafeBitCast(was, to: Set.self)(i, set, false) }; method_setImplementation(m, imp_implementationWithBlock(hide))
}
func app() { let a = NSApplication.shared; a.setActivationPolicy(.prohibited); a.finishLaunching() }
func settings() -> SettingsStore { SettingsStore(inMemory: { var v = Settings(); v.greeted = true; v.theme = .light; return v }()) }
func clear(_ w: NSWindow) { w.alphaValue = 0.004; w.ignoresMouseEvents = true }

switch mode {
case "marks":
    // 每有软件打开、退出，岛都放两个小记号量一回菜单栏
    app(); hideMarks(); let bar = Bar(); laps("小记号放了收", warm: 10, heap: 1, cap: 30) { _ in bar.mark(2); spin(0.03); bar.mark(1); spin(0.02); bar.mark(0); spin(0.02) }
case "marks-old":
    // 照改以前的写法，收的时候拆掉。这一种必须报错，不报错就是这套检查不灵了
    app(); hideMarks(); laps("小记号放了拆", warm: 10, heap: 1, cap: 30) { _ in for _ in 0..<2 { let i = NSStatusBar.system.statusItem(withLength: 2); i.isVisible = true; spin(0.03); NSStatusBar.system.removeStatusItem(i) }; spin(0.02) }
case "sockets":
    // 网络连接不停地开、断，照样读每个软件的流量
    guard let t = probe_traffic_open() else { print("读不到连接"); exit(1) }; let door = Door(); var out = [probe_traffic_user](repeating: .init(), count: 512), s = 0.0
    laps("开断连接，一遍 200 条", warm: 40, heap: 1, cap: 20) { _ in for _ in 0..<100 { door.knock() }; usleep(60000); probe_traffic_read(t, &out, 512, &s) }
case "procs":
    // 进程不停地开、关，照样读进程和传感器
    let feed = Feed(), s = Sampler(feed: feed, always: true); s.start(); feed.need([.procs, .basics, .sensors], for: feed)
    laps("开关进程，一遍 40 个", warm: 60, heap: 1.5, cap: 30) { _ in DispatchQueue.concurrentPerform(iterations: 4) { _ in for _ in 0..<10 { spawn() } }; spin(0.05) }
case "keep":
    // 改期限、删几样：常驻程序和大窗口各开一份，记三个小时的，换一遍期限，删两样，两边都看一眼
    try? FileManager.default.createDirectory(at: keepAt, withIntermediateDirectories: true); atexit { try? FileManager.default.removeItem(at: keepAt) }
    let path = keepAt.appending(path: "history.sqlite").path, mine = History(path: path, readOnly: false), theirs = History(path: path, readOnly: true), net = NetLog(defaults: nil), stress = StressLog(folder: keepAt.appending(path: "stress"))
    let kinds = Keep.inHistory.sorted { $0.rawValue < $1.rawValue }, spans = [30, 7, 0, 3, 1], start = Date(timeIntervalSince1970: 1_798_012_800); var seen = 0; mine.onClear = { if $0.contains(.network) { net.clear() } }; theirs.onClear = { _ in seen += 1 }
    let line = (0..<300).map { Double?(40 + Double($0 % 50)) }
    // 四十圈全删一回，库长到那么大就不再长了
    laps("改期限、删几样，一遍记三小时", warm: 41, heap: 1, cap: 30) { n in
        if n == 20, seen == 0 { print("大窗口那边一回也没听到"); exit(1) }
        for m in 0..<180 {
            var s = Snapshot(); s.time = start + Double(n * 180 + m) * 60; let v = Double((n + m) % 90) + 5; s.cpu.user = v; s.cpu.system = 3; s.cpu.temperature = v; s.gpu.use = v; s.memory.use = v; s.power.system = v; s.disk.read = v * 1e6; s.battery = Battery(percent: v, state: .unplugged)
            s.cpu.cores = (0..<12).map { _ in .init(kind: .performance, use: v) }; s.sensors = (0..<40).map { Sensor(id: "Ts\($0)", kind: .temperature, name: "", value: v) }; if m > 20 { s.network.down = v * 1e5; s.network.up = v * 1e4 }
            var p = Procs(); p.time = s.time; p.all = (0..<5).map { var q = Proc(id: Int32($0 + 1), name: "软件 \((n + $0) % 60)"); q.cpu = v + Double($0); q.memory = 1e8; return q }; mine.add(s); mine.add(p); net.take(s)
        }
        let now = start + Double(n * 180 + 179) * 60; for (i, k) in kinds.enumerated() { mine.days[k] = spans[(n + i) % spans.count] }; net.days = mine.days[.network]; mine.trim(now: now); net.trim(now)
        stress.save(StressRun(start: now, parts: 7, planned: 300, seconds: 300, heat: line, speed: line, watts: line, fan: line)); stress.trim(1, now: now); _ = stress.runs
        if n % 2 == 0 { mine.clear([kinds[n % kinds.count], kinds[(n / 2 + 1) % kinds.count]]) } else { theirs.clear([kinds[n % kinds.count]]) }; if n % 40 == 39 { mine.clear() }
        spin(0.01); _ = theirs.firsts; _ = theirs.traffic(.all, now: now); _ = theirs.read([.cpu, .netDown], History.days(30, now: now)); _ = mine.today(now: now)
    }
case "panel":
    // 面板：主页、七张细项和时钟，挨个打开再关上
    app(); let feed = Feed(), store = settings(), sampler = Sampler(feed: feed, always: true); sampler.settings = store.value; sampler.start(); spin(4)
    let panel = PanelController(feed: feed, store: store), s = NSScreen.main!, at = Anchor(.island, CGRect(x: s.frame.maxX - 30, y: s.frame.minY + 500, width: 30, height: 100), .right, s)
    panel.makeDetail = { detailPage($0, feed: $1, ink: $2, act: $3, help: DetailHelp()) }; panel.makeClock = { clockPage(feed: $0, ink: $1, act: $2, settings: $3) }
    panel.onFrame = { _ in for w in NSApp.windows where w.level.rawValue > 0 { clear(w) } }
    laps("面板九页开合", warm: 4, heap: 2, cap: 45) { _ in for p in [.main] + Topic.allCases.map(PanelController.Page.detail) + [.clock] { autoreleasepool { panel.open(p, from: at) }; spin(0.12) }; autoreleasepool { panel.close() }; spin(0.4) }
case let m where m.hasPrefix("win-"):
    window(String(m.dropFirst(4)))
default: print("没有“\(mode)”这一种"); exit(2)
}

// ———— 大窗口 ————
func window(_ what: String) -> Never {
    app(); let feed = Feed(), store = settings(), sampler = Sampler(feed: feed, always: false), past = arg.count > 3 ? History(path: arg[3], readOnly: true) : History(path: ":memory:", readOnly: true); sampler.settings = store.value
    let c = WindowController(feed: feed, store: store, history: past) { page in
        let ink = Ink.window(dark: store.value.theme == .dark)
        switch page {
        case .procs: return ProcsPane(feed: feed, ink: ink, store: store)
        case .body: return BodyPane(feed: feed, ink: ink, store: store)
        default: return settingsPage(page, feed: feed, ink: ink, store: store, agent: AgentLink(showing: .init()), update: UpdateLink(showing: .init()), history: { past })
        }
    }
    let w = c.window; w.setFrameAutosaveName(""); clear(w); w.collectionBehavior = [.transient, .ignoresCycle, .fullScreenNone]; sampler.start()
    func edge() { let r = NSScreen.main!.frame; for _ in 0..<2 { w.setFrameOrigin(CGPoint(x: r.maxX - 1, y: r.minY + 60)); w.orderFrontRegardless() } }
    func go(_ p: WindowPage) { autoreleasepool { c.show(p) } }
    func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
    /// 鼠标从这一页每一样上扫过：进、停、出。事件是造的，不动真鼠标
    func sweep() {
        for v in all(w.contentView!) { for t in v.trackingAreas { autoreleasepool {
            guard let o = t.owner as? NSObject else { return }; let r = t.rect.isEmpty ? v.bounds : t.rect, at = v.convert(CGPoint(x: r.midX, y: r.midY), to: nil), n = w.windowNumber
            func send(_ e: NSEvent?, _ s: Selector) { if let e, o.responds(to: s) { o.perform(s, with: e) } }
            func side(_ k: NSEvent.EventType) -> NSEvent? { NSEvent.enterExitEvent(with: k, location: at, modifierFlags: [], timestamp: 0, windowNumber: n, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) }
            let crosses = t.options.contains(.mouseEnteredAndExited); if crosses { send(side(.mouseEntered), #selector(NSResponder.mouseEntered)) }
            if t.options.contains(.mouseMoved) { send(NSEvent.mouseEvent(with: .mouseMoved, location: at, modifierFlags: [], timestamp: 0, windowNumber: n, context: nil, eventNumber: 0, clickCount: 0, pressure: 0), #selector(NSResponder.mouseMoved)) }
            spin(0.004); if crosses { send(side(.mouseExited), #selector(NSResponder.mouseExited)) }
        } } }
    }
    let page = what.split(separator: ":").last.flatMap { WindowPage(rawValue: String($0)) }; go(page ?? (what == "churn" ? .procs : .history)); edge(); spin(3)
    if !w.isVisible { print("窗口没摆上去"); exit(1) }
    switch what.split(separator: ":").first.map(String.init) {
    // 后面写了页名，就只在这一页和快捷键页之间来回，查是哪一页在涨：win-turn:stress
    case "turn": laps(page.map { "来回换 \($0.rawValue)" } ?? "每一页挨个换", warm: 5, heap: 1.5, cap: 65) { _ in for p in page.map({ [$0, .keys] }) ?? WindowPage.allCases { go(p); spin(0.06) } }
    case "theme": laps("换深浅", warm: 10, heap: 1.5, cap: 65) { n in store.edit { $0.theme = n % 2 == 0 ? .dark : .light }; spin(0.12) }
    case "seen": laps("收起再露出", warm: 10, heap: 1.5, cap: 65) { _ in w.orderOut(nil); spin(0.1); edge(); spin(0.1) }
    case "hover": laps("鼠标扫过 \(page?.rawValue ?? "")", warm: 5, heap: 1.5, cap: 65) { _ in sweep() }
    case "open": laps("开着 \(page?.rawValue ?? "")，一遍 1 秒", warm: 20, heap: 1.5, cap: 65) { _ in spin(1) }
    case "churn":
        // 进程名单：每遍换掉三成的进程，别的数全变，先后打乱
        sampler.stop(); laps("名单换人", warm: 10, heap: 1.5, cap: 65) { n in
            var q = feed.procs; q.time += 2
            for i in q.all.indices { if Double.random(in: 0...1) < 0.3 { q.all[i].id = Int32(200_000 + n * 1000 + i) }; q.all[i].cpu = .random(in: 0...1) < 0.2 ? .random(in: 0...2) : 0; q.all[i].memory = .random(in: 1e6...2e9) }
            q.all.shuffle(); feed.push(q); spin(0.06)
        }
    default: print("没有“\(mode)”这一种"); exit(2)
    }
}
