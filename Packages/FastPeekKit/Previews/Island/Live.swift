import AppKit
import Core
import Fixture
@testable import Island
import Kit

/// 真的把岛和球放到桌面上，数每秒动一动。从标准输入收命令，一行一个；做了什么都打印出来。
/// 位置从主屏左上角算起，能直接拿去截屏、模拟鼠标：
///
///     island on|off   ball on|off   wide on|off   hide on|off（全屏时藏不藏）   items temperature,cpu
///     seat island left 0.3 [2]      放到哪条边的哪儿，2 是外接屏，没接就还在主屏
///     form ball 22 26               圆角和底盘
///     style band|apart|bare         贴着上边收着时的样式
///     theme island dark             岛、球各自的主题：light、dark、follow
///     icon on|off                   菜单栏图标开不开：关了，有新版的小箭头画到岛上，“只有字”也不跳过
///     own on|off                    真放一个假的“自己的图标”，和新装时一样排在最左边；岛要收图标时会把它挪过来
///     fresh 0.2                     有新版，不写就是没有
///     rest island temperature,time  平时显示哪几样，写法见 main.swift 的 --rest；rest ball cpu 是球的。岛不写哪几样就是自动
///     home Asia/Shanghai            选主时区，不写就是跟着系统
///     pause on|off                  暂停采集：数不来了，只有钟在走
///     alert                         弹过热提醒
///     panel 100 80 420 500          当作面板占着这一块，不写数就是收了
///     menu island | off | on | close  像读屏软件那样叫菜单；off 是不给菜单；close 关掉开着的。点右键、按着 ⌃ 点也出来，选了只打印
///     st busy | look dark           换成干重活的数；只给这个程序换深色，不动系统设置，auto 跟回系统
///     still on|off                  当作系统开了“减弱动态效果”
///     state | quit
///
/// 加 --unseen 就照样算、照样排，但不开窗口，菜单也不真弹：不方便上屏时量占用用。
/// 加 --plain 不用系统没公开的那一层（Shelf），看退回公开设法时是什么样。加 --lang en 看英文，在仓库根目录跑
enum Live {
    private static let begun = Date()
    private static var obey: (String) -> Void = { _ in }
    private static func say(_ s: String) { print(String(format: "%.3f", Date().timeIntervalSince(begun)), s); fflush(stdout) }
    /// 系统的坐标 y 朝上，换成从主屏左上角往下算
    private static func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: NSScreen.screens[0].frame.maxY - r.maxY, width: r.width, height: r.height) }
    private static func text(_ r: CGRect) -> String { let r = flip(r); return "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height))" }
    /// 开过的窗口还有几扇没放掉。都关了应该是 0
    private static let panels = NSHashTable<NSWindow>.weakObjects()
    private static func count() -> Int { for w in NSApp.windows where w is FloatingPanel { panels.add(w) }; return panels.allObjects.count }
    private static func shake(_ v: Double?, _ by: Double) -> Double? { v.map { max(0, $0 * Double.random(in: 1 - by...1 + by)) } }
    /// 开着的菜单真的占着哪儿，问的是系统的窗口列表
    private static func menus() -> [CGRect] {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).filter { $0[kCGWindowOwnerPID as String] as? Int32 == getpid() && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow)) }.compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
    }
    /// 和图标上的菜单一样几行，选了只打印
    private final class Rows: NSObject {
        let menu = NSMenu()
        override init() {
            super.init()
            for (t, k) in [("进程…", ""), ("历史…", ""), ("设置…", ","), ("", ""), ("登录时打开", ""), ("退出 FastPeek", "q")] { if t.isEmpty { menu.addItem(.separator()) } else { menu.addItem(withTitle: t, action: #selector(pick), keyEquivalent: k).target = self } }
        }
        @objc private func pick(_ i: NSMenuItem) { say("选了 \(i.title)") }
    }
    /// 假的自己的图标。换先后和真的一样：藏、写数、露面
    private static var own: NSStatusItem?
    private static let place = "NSStatusItem Preferred Position FastPeekTryOwn"
    private static func put(_ on: Bool) {
        if let i = own { NSStatusBar.system.removeStatusItem(i); own = nil }; UserDefaults.standard.removeObject(forKey: place)
        if on { let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); i.autosaveName = "FastPeekTryOwn"; i.button?.title = "42°"; own = i }
    }
    private static func move(_ n: Double) { guard let i = own else { return }; i.isVisible = false; UserDefaults.standard.set(n, forKey: place); i.isVisible = true; say("自己的图标挪到 \(n)") }
    private static func text(_ a: Anchor) -> String { "\(a.kind) \(text(a.rect)) 贴\(a.edge.rawValue)" }

    static func run() -> Never {
        let app = NSApplication.shared, arguments = CommandLine.arguments; app.setActivationPolicy(.accessory)
        var fixture = Fixture.idle, base = fixture.snapshot, settings = Settings()
        settings.islandOn = arguments.contains("--island"); settings.ballOn = arguments.contains("--ball"); if arguments.contains("--wide") { settings.islandWidth = .wide }
        if arguments.contains("--plain") { Shelf.isAble = false }
        if let i = arguments.firstIndex(of: "--lang"), arguments.dropFirst(i + 1).first == "en" { settings.language = .en }; Tongue.use(settings.language == .en ? .en : .zh, in: Bundle(path: "App/Shared") ?? .main)
        let feed = fixture.feed(), store = SettingsStore(inMemory: settings), floats = Floats(feed: feed, store: store, windowed: !arguments.contains("--unseen"), displays: Display.all); feed.loadDay = { fixture.day }
        floats.onOpen = { say("点了 " + text($0)) }; floats.onShow = { say("看\($0.name) " + text($1)) }; floats.onLift = { say("该收面板 \($0)") }; feed.onNeeds = { say("要读 \($0.map { "\($0)" }.sorted().joined(separator: " "))") }
        floats.icon = { own?.button }; floats.moveIcon = { move($0) }
        let rows = Rows(), pop = floats.popUp, unseen = arguments.contains("--unseen"); var hasMenu = true; floats.menu = { hasMenu ? rows.menu : nil }
        floats.popUp = { m, at in say("弹菜单 \(text(CGRect(x: at.x, y: at.y + 5 - m.size.height, width: m.size.width, height: m.size.height)))"); if !unseen { pop(m, at) }; say("菜单关了") }
        // 和真程序一样，等主循环转起来再开。run 之前建的窗口进的是最外面那个从来不清的池子，关了也放不掉
        DispatchQueue.main.async { MainActor.assumeIsolated { floats.start(); _ = count() } }

        // 每秒的数在示例左右晃一点，走势、弧、竖条都跟着动
        let tick = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                base.time += 1; if store.value.paused { return feed.turn(to: base.time) }; var s = base
                s.cpu.temperature = shake(s.cpu.temperature, 0.04); s.cpu.system = shake(s.cpu.system, 0.3); s.cpu.user = shake(s.cpu.user, 0.3).map { min(100 - (s.cpu.system ?? 0), $0) }; s.gpu.use = shake(s.gpu.use, 0.3).map { min(100, $0) }; s.memory.use = shake(s.memory.use, 0.01)
                s.network.down = shake(s.network.down, 0.8); s.network.up = shake(s.network.up, 0.8); s.power.system = shake(s.power.system, 0.1); feed.push(s)
            }
        }
        RunLoop.main.add(tick, forMode: .common)
        obey = { line in
            let w = line.split(separator: " ").map(String.init), a = w.count > 1 ? w[1] : "", on = a == "on", n = w.dropFirst().compactMap(Double.init)
            switch w.first {
            case "island": store.edit { $0.islandOn = on }
            case "ball": store.edit { $0.ballOn = on }
            case "wide": store.edit { $0.islandWidth = on ? .wide : .small }
            case "hide": store.edit { $0.hideInFullScreen = on }
            case "pause": store.edit { $0.paused = on }
            case "items": store.edit { $0.islandItems = Set(a.split(separator: ",").compactMap { Item(rawValue: String($0)) }) }
            case "form": let f = Settings.Form(radius: n[0], base: n[1]); store.edit { if a == "ball" { $0.ballForm = f } else { $0.islandForm = f } }
            case "style": if let s = IslandStyle(rawValue: a) { store.edit { $0.islandStyle = s } }
            case "theme": if let t = Theme(rawValue: w.last ?? "") { store.edit { if a == "ball" { $0.ballTheme = t } else { $0.islandTheme = t } } }
            case "icon": store.edit { $0.iconOn = on }
            case "own": put(on); floats.island.rail?.check()
            case "fresh": feed.fresh = a.isEmpty ? nil : .init(version: a, build: "2", notes: "", bytes: 2e6)
            case "rest": let r = w.count > 2 ? rests(w[2]) : []; store.edit { if a == "ball" { $0.ballRest = r.first ?? $0.ballRest } else { $0.islandRest = r.isEmpty ? nil : r } }
            case "home": var s = store.value; s.homeCity = a.isEmpty ? nil : City(a); HomeZone.use(s); store.edit { $0.homeCity = s.homeCity }
            case "seat":
                let id = NSScreen.screens[w.count > 4 ? NSScreen.screens.count - 1 : 0].id, s = Settings.Seat(Edge(rawValue: w[2]) ?? .top, Double(w[3]) ?? 0.5)
                store.edit { if a == "ball" { $0.ballSeats[id] = s; $0.ballScreens = [id] } else { $0.islandSeats[id] = s; $0.islandScreens = [id] } }
            case "alert": say("接住 \(floats.alert(Alert(.heat, since: feed.now.time.addingTimeInterval(-360))))")
            case "panel": floats.panelFrame = n.count == 4 ? flip(CGRect(x: n[0], y: n[1], width: n[2], height: n[3])) : nil
            case "menu": if a == "close" { rows.menu.cancelTracking() } else if a == "on" || a == "off" { hasMenu = on } else { _ = (a == "ball" ? floats.ball as Perch : floats.island).floater.body?.accessibilityPerformShowMenu() }
            case "st": if let f = Fixture(rawValue: a) { fixture = f; base = f.snapshot; feed.load(base, trail: f.trail, procs: f.procs, day: f.day) }
            case "look": app.appearance = a == "auto" ? nil : NSAppearance(named: a == "dark" ? .darkAqua : .aqua)
            case "still": Motion.forcedOff = on
            case "state":
                for (p, look) in [(floats.island!, "\(floats.island.mode)"), (floats.ball!, "\(floats.ball.state)")] as [(Perch, String)] {
                    let f = p.floater; guard let g = f.goal, let d = f.display else { say("\(p.kind) 收着"); continue }
                    say("\(p.kind) \(look) 贴\(f.edge.rawValue) 屏\(NSScreen.screens.firstIndex { $0.id == d.id }.map { $0 + 1 } ?? 0) 身子 \(text(d.global(g.rect))) 圆角\(Int(g.r)) 底盘\(Int(g.k)) \(f.isStill ? "停稳" : "在走") \(f.isVisible ? "看得见" : "看不见") \(f.shelf != nil ? "单开的一层" : "在桌面上")")
                }
                if let r = floats.island.rail { let y = floats.island.yield; say("右边归 \(r.way)，双箭头 \(r.arrow.map { "\(Int($0.lowerBound))～\(Int($0.upperBound))" } ?? "没有")，左边\(y.shy ? "让着" : "没让")，右边\(y.out ? "让着" : "没让")\(own?.button?.window.map { "，自己的图标 \(text($0.frame))" } ?? "")") }
                for r in menus() { say("菜单开着 \(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height))") }
                say("给面板让位 \(floats.frames.map(text).joined(separator: "；"))，活着的窗口 \(count())")
            case "quit": put(false); exit(0)
            default: break
            }
        }
        FileHandle.standardInput.readabilityHandler = { h in
            let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil; return }
            let lines = String(decoding: d, as: UTF8.self).split(separator: "\n").map(String.init)
            DispatchQueue.main.async { MainActor.assumeIsolated { lines.forEach { obey($0) } } }
        }
        say("起来了，进程 \(getpid())"); app.run(); exit(0)
    }
}
