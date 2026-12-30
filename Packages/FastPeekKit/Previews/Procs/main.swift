import AppKit
import Core
import Kit
import os
import PreviewHost
#if DEBUG
@testable import ProcsPage
#else
import ProcsPage
#endif

// 预览大窗口的“进程”页。
//
// 存图：    preview-procs --shot 图.png [--st idle|busy|low] [--theme dark] [--rows 700] [摆样子的开关]
//           名单和定稿里的一样，好并排比
// 真窗口：  preview-procs --live 700 [--theme dark] [--seconds 30] [--scroll]
//           每两秒换一份名单，点退出只是假装退（每三次有一次退不掉）。终端里写着进程号，拿它去量占用
// 摆样子（只在调试版里有。第几行从 0 数起）：
//   --sort memory  --up  --kind system  --q 词  --fold（带子进程的那个收起来）  --hover 2 [--on info|quit|kill|twist]（停在哪个图标上） [--down]（按着）
//   --select 3 [--keys]（用键盘选的）  --info 3（开着详情）  --ask 1 [--on quit|kill] [--from icon|key]（问着要不要退）  --stuck 1  --top 300（滚到哪）
//   --percore  --height 900  --wait（还没读好）  --say 一句话  --gone 1（退掉了）
//   --kind ports 看占着端口的 [--long]（换一批带写不下的） [--none]（一个都没有） [--unread]（读不到） [--freed 1]（鼠标停在表上时，第几行自己放开了）

if CommandLine.arguments.contains("--live") { Live.run() }

Preview.run { p in
    let store = SettingsStore(inMemory: { var s = Settings(); s.perCoreCPU = p["percore"] != nil; return s }()), ink = Ink.window(dark: p.ink.isDark), feed = Feed(machine: p.feed.machine), now = p.feed.procs.time
    let sample = Sample(.init(rawValue: p["st"] ?? "idle") ?? .idle, p.feed.procs), holders = p["long"] == nil ? nil : Holders(now, busy: p.fixture == .busy, long: true)
    // 示例数据里那份是给面板用的，这里换成自己的，一份都不先推，才看得到还没读好的样子
    let pane = ProcsPane(feed: feed, ink: ink, store: store)
    if let h = p["height"].flatMap(Double.init) { pane.setFrameSize(NSSize(width: WindowPane.width, height: h)) }
    #if DEBUG
    let ports = p["unread"] != nil ? nil : p["none"] != nil ? [] : holders?.ports ?? sample.ports; ProcsPane.readPorts = { ports }
    ProcsPane.readDetail = { p, all in sample.details[p.id] ?? ProcDetail(p, in: all) }
    #endif
    if p["wait"] == nil {
        if let n = p["rows"].flatMap(Int.init) { feed.push(Crowd(n).procs(now)) }
        else if let holders { var l = sample.list; l.all += holders.procs; feed.push(l) }
        else { (sample.minute() + [sample.list]).forEach(feed.push) }
    }
    let page = Box(pane.frame.width, pane.frame.height); page.layer!.backgroundColor = ink.page; page.addSubview(pane)
    #if DEBUG
    // 键盘停在哪，要有窗口才描得出来。这个窗口从不显示
    let window = p["keys"].map { _ in let w = NSWindow(contentRect: page.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = page; return w }
    pose(pane, p, feed); _ = window
    if let t = p["say"] { pane.sheet.onSay?(t) }
    #endif
    return page
}

#if DEBUG
func pose(_ pane: ProcsPane, _ p: PreviewHost.Preview, _ feed: Feed) {
    let s = pane.sheet, names: [String: Column] = ["name": .name, "cpu": .cpu, "memory": .memory, "gpu": .gpu, "io": .io, "net": .net, "power": .power, "age": .age, "port": .port, "reach": .reach], tools: [String: Tool] = ["info": .info, "quit": .quit, "kill": .kill]
    func key(_ k: String) -> Roster.Key? { p[k].flatMap(Int.init).flatMap { s.roster.lines.indices.contains($0) ? s.roster.lines[$0].key : nil } }
    // 端口平时是在后台读的，存图等不到它回来，直接递过去
    if let k = p["kind"] { if k == "ports" { pane.show(.ports); pane.got(ProcsPane.readPorts()) } else { pane.show(k == "system" ? .system : k == "mine" ? .mine : .all) } }
    if p["sort"] != nil || p["up"] != nil { pane.sort(p["sort"].flatMap { names[$0] } ?? s.roster.choice.by, up: p["up"] != nil) }
    if let q = p["q"] { pane.search.text = q; pane.search.onChange?(q) }
    // 定稿里 Safari 一开始就是展开的
    if p["fold"] == nil, p["rows"] == nil, let l = s.roster.lines.first(where: { $0.proc.name == "Safari" && $0.kids > 0 && !$0.isOpen }) { s.toggle(l.key.app) }
    if let k = key("gone") { s.quit(k, .asked); var l = feed.procs; l.time += 2; l.all.removeAll { s.roster.whole(s.line(k)!).proc.id == $0.id }; s.take(l, cores: 1, at: Date() + 2) }
    if let k = key("stuck") { s.quit(k, .asked); var l = feed.procs; l.time += 8; s.take(l, cores: 1, at: Date() + 8) }
    if let k = key("freed") { s.hover(.init(key: s.roster.lines[0].key, part: .cell(.name))); pane.got(ProcsPane.readPorts()?.filter { $0.pid != k.child }) }
    if p["keys"] != nil { s.enter(); if p["select"] == nil, p["info"] == nil, p["ask"] == nil { s.pick(nil) } }
    if let k = key("select") { s.pick(k) }
    if let y = p["top"].flatMap(Double.init) { s.reflow(top: y) }
    if let k = key("info") { s.pick(k); s.peek() }
    if let k = key("ask") { s.act(tools[p["on"] ?? "quit"] ?? .quit, k, p["from"] == "key" ? .key : .icon) }
    if let k = key("hover") { s.hover(.init(key: k, part: p["on"] == "twist" ? .twist : tools[p["on"] ?? ""].map { .tool($0) } ?? .cell(.name))) }
}
#endif

/// 几百个假的软件：三成是系统的，两成带子进程，几个占得多、一大片几乎不占；有的名字特别长、数特别大、什么都读不到。
struct Crowd {
    private var all: [Proc] = [], seed: UInt64 = 7, next: Int32 = 1000
    /// 这些已经“退出”了
    var gone: Set<Int32> = []
    /// 再添几个占着端口的
    var holders: [Proc] = []

    init(_ n: Int, icons: [String] = Crowd.apps) {
        // 真名单里总有这一行：列不出来的都算在它头上
        var rest = Proc(id: 0, name: "系统"); rest.isSystem = true; rest.cpu = 1.3; rest.gpu = 0.6; rest.memory = 3e9; all.append(rest)
        for i in 0..<n {
            var p = Proc(id: next, name: i % 97 == 5 ? "名字特别特别长、一行怎么都写不下的示例软件 \(i + 1)" : "示例软件 \(i + 1)"); next += 7
            p.isSystem = i % 10 > 6; p.started = Date(timeIntervalSinceNow: -pow(10, 1 + 5 * roll()))
            p.path = i % 17 == 1 ? nil : p.isSystem ? "/usr/libexec/demo-\(i + 1)" : i % 3 == 0 && !icons.isEmpty ? icons[i % icons.count] : "/usr/local/bin/demo-\(i + 1)"
            if !p.isSystem, i % 5 == 0 {
                p.children = (0..<(i % 25 == 0 ? 24 : 3)).map { k in var c = Proc(id: k == 0 ? p.id : next, name: "示例子进程 \(k + 1)"); next += 3; c.started = p.started; c.path = "/usr/local/bin/demo-\(i + 1)-\(k + 1)"; return c }
            }
            all.append(p)
        }
    }
    static let apps: [String] = ((try? FileManager.default.contentsOfDirectory(atPath: "/System/Applications")) ?? []).filter { $0.hasSuffix(".app") }.sorted().map { "/System/Applications/" + $0 }

    /// 0 到 1，每次跑都一样
    private mutating func roll() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(UInt64(1) << 31) }

    mutating func step(_ time: Date) -> Procs {
        for i in all.indices where all[i].id > 0 {
            // 排在前面的占得多。大约六分之一在动，别的一直是 0
            let base = 60 / pow(Double(i % 211 + 1), 1.6), on = i % 6 < 1 || i < 30, k = on ? 0.6 + 0.8 * roll() : 0
            if i % 89 == 13 { continue }         // 这几个什么都读不到
            if all[i].children.isEmpty { fill(&all[i], base * k, i) } else {
                for c in all[i].children.indices { fill(&all[i].children[c], base * k / Double(c * c + 2), i + c) }
                let kids = all[i].children; func sum(_ f: (Proc) -> Double?) -> Double? { kids.reduce(0) { $0 + (f($1) ?? 0) } }
                all[i].cpu = sum(\.cpu); all[i].gpu = sum(\.gpu); all[i].memory = sum(\.memory); all[i].read = sum(\.read); all[i].write = sum(\.write); all[i].net = sum(\.net); all[i].watts = sum(\.watts)
            }
        }
        // 隔几次走一个、来一个
        if roll() < 0.3, let i = all.indices.dropFirst().randomElement() { all.remove(at: i); var p = Proc(id: next, name: "新来的示例软件 \(next)"); next += 7; p.started = time; p.cpu = 2; p.gpu = 0; p.memory = 5e7; p.path = "/usr/local/bin/new"; all.append(p) }
        return procs(time)
    }
    private func fill(_ p: inout Proc, _ v: Double, _ i: Int) {
        p.cpu = v; p.gpu = i % 4 == 0 ? v / 3 : 0; p.memory = i == 3 ? 180e9 : 2e7 + 9e8 / Double(i % 50 + 1) * (1 + v / 200)
        guard !p.isSystem else { return }
        p.read = v * 9e4; p.write = i == 2 ? 7.2e9 : v * 4e4; p.net = i % 3 == 0 ? v * 6e4 : 0; p.watts = v / 6
    }
    func procs(_ time: Date) -> Procs {
        var p = Procs(); p.time = time; p.all = (all + holders).compactMap(left); p.count = p.all.reduce(0) { $0 + max(1, $1.children.count) }
        if p.all.allSatisfy({ $0.cpu == nil || $0.id == 0 }) { var c = self; return c.step(time) }        // 第一份就要有数
        return p
    }
    /// 去掉退了的。软件的主进程一退，整个软件都没了；几个命令行工具合成的一行，只少那一个
    private func left(_ p: Proc) -> Proc? {
        if gone.contains(p.id), p.children.isEmpty || p.path?.hasSuffix(".app") == true { return nil }
        guard p.children.contains(where: { gone.contains($0.id) }) else { return p }
        var p = p; p.children.removeAll { gone.contains($0.id) }; guard let first = p.children.first else { return nil }
        p.id = first.id; if p.children.count == 1 { p.children = [] }; return p
    }
}

/// 真窗口。不碰示例数据：那份 JSON 读进来要占好几 MB，会算到这一页头上
enum Live {
    static func option(_ k: String) -> String? { let a = CommandLine.arguments; return a.firstIndex(of: k).flatMap { a.indices.contains($0 + 1) ? a[$0 + 1] : "" } }

    static func run() -> Never {
        setbuf(stdout, nil)
        let app = NSApplication.shared, dark = option("--theme") == "dark"; app.setActivationPolicy(.accessory); app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        var machine = Machine(); machine.efficiencyCores = 4; machine.performanceCores = 8
        let feed = Feed(machine: machine), ink = Ink.window(dark: dark)
        var crowd = Crowd(option("--live").flatMap(Int.init) ?? 700), tries = 0
        // 占着端口的也是编的，退掉了端口跟着放开
        let holders = Holders(Date(), busy: false, long: true), seats = OSAllocatedUnfairLock(initialState: holders.ports)
        crowd.holders = holders.procs
        #if DEBUG
        ProcsPane.readPorts = { seats.withLock { $0 } }
        #endif
        let pane = ProcsPane(feed: feed, ink: ink, store: SettingsStore(inMemory: Settings()))
        pane.onQuit = { p in tries += 1; let ok = tries % 3 != 0; print("退出 \(p.name)（进程号 \(p.id)）\(ok ? "" : "，这次假装退不掉")"); if ok { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { crowd.gone.insert(p.id); seats.withLock { $0.removeAll { $0.pid == p.id } } } } }
        pane.onForceQuit = { p in print("强制退出 \(p.name)（进程号 \(p.id)）"); crowd.gone.insert(p.id); seats.withLock { $0.removeAll { $0.pid == p.id } } }

        let w = NSWindow(contentRect: pane.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = "进程页预览"; w.backgroundColor = NSColor(cgColor: ink.page); w.contentView = pane; w.contentMinSize = pane.frame.size; w.contentMaxSize = NSSize(width: WindowPane.width, height: 4000); w.isReleasedWhenClosed = false
        if let at = option("--at")?.split(separator: ",").compactMap({ Double($0) }), at.count == 2 { w.setFrameOrigin(NSPoint(x: at[0], y: at[1])) } else { w.center() }
        w.orderFrontRegardless()

        feed.push(crowd.step(Date()))
        RunLoop.main.add(Timer(timeInterval: 2, repeats: true) { _ in MainActor.assumeIsolated { feed.push(crowd.step(Date())) } }, forMode: .common)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in exit(0) }
        if let s = option("--seconds").flatMap(Double.init) { DispatchQueue.main.asyncAfter(deadline: .now() + s) { exit(0) } }
        if option("--scroll") != nil { roll(pane) }
        print("进程号 \(getpid())")
        app.run(); exit(0)
    }

    /// 自己来回滚，记每一帧主线程花多久。120 赫兹的屏一帧只有 8.3 毫秒
    private static func roll(_ pane: NSView) {
        guard let scroll = pane.subviews.lazy.compactMap({ $0 as? NSScrollView }).first else { return }
        var y: CGFloat = 0, step: CGFloat = 40, cost: [Double] = []
        RunLoop.main.add(Timer(timeInterval: 1 / 120, repeats: true) { _ in MainActor.assumeIsolated {
            let end = (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height
            if y + step > end || y + step < 0 { step = -step }; y += step
            let t = CACurrentMediaTime(); scroll.contentView.scroll(to: NSPoint(x: 0, y: y)); scroll.reflectScrolledClipView(scroll.contentView); CATransaction.flush(); cost.append((CACurrentMediaTime() - t) * 1000)
            if cost.count == 600 { cost.sort(); print(String(format: "滚 600 步，每步主线程：中间 %.2f 毫秒，99%% 在 %.2f 以内，最慢 %.2f", cost[300], cost[594], cost[599])); cost = [] }
        } }, forMode: .common)
    }
}
