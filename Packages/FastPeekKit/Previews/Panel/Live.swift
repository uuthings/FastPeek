import AppKit
import Core
import Fixture
import Kit
@testable import Panel

/// 真的放一个图标到菜单栏上，点开就是真的面板，数每秒动一动，细项先放一张空白页。
/// 从标准输入收命令，一行一个，做了什么、面板占着哪儿都打印出来：
///
///     toggle [2]        开或合，2 是当作从第二块屏点的      show memory     像从提醒过来那样打开      close
///     pick memory       点主页上的这一项；已经选中的再点一次就进细项                back            细项里点返回
///     alert heat        弹一条提醒，挂在图标下面；种类写法和 --kind 一样
///     cycle 50          连开连关这么多次，每次开着 0.4 秒
///     style four        换图标样式  st busy         换成干重活的数            where / quit
///     look dark         只给这个程序换深色，不动系统设置；auto 跟回系统
///     own cpu/cores/1/word+disk/ring     换成自己拼的图标，写法和 --own 一样      paused     暂停，再来一次是继续
///     off               当作开着岛，把图标关掉，这时面板开在右上角；再来一次是打开      sec     写不写秒
///     city Asia/Tokyo   加一个城市      updated 0.2.0     当作刚换上新版      bunch     CPU 名单第一行换成 23 个同名的命令行工具，点它的“退出”会先问一句
enum Live {
    private static let begun = Date()
    private static var obey: (String) -> Void = { _ in }
    static func say(_ s: String) { print(String(format: "%.3f", Date().timeIntervalSince(begun)), s); fflush(stdout) }
    private static func option(_ k: String) -> String? { let a = CommandLine.arguments; return a.firstIndex(of: "--" + k).flatMap { a.indices.contains($0 + 1) ? a[$0 + 1] : nil } }

    static func run() -> Never {
        let app = NSApplication.shared; app.setActivationPolicy(.accessory)
        var fixture = option("st").flatMap(Fixture.init) ?? .idle, base = fixture.snapshot
        let feed = fixture.feed(), store = SettingsStore(inMemory: Settings())
        // 今天的曲线要跟着钟走。停在原处的话，过一分钟就每次都重新取一整天，量出来的占用是假的
        feed.loadDay = { var d = fixture.day; let late = feed.now.time.timeIntervalSince(d.end); d.start += late; d.end += late; d.curves = d.curves.mapValues { $0.map { Sample(time: $0.time + late, value: $0.value) } }; return d }
        if let s = option("style").flatMap(Settings.IconStyle.init) { store.edit { $0.icon = s } }

        let panel = PanelController(feed: feed, store: store)
        panel.icon.menu = { let m = NSMenu(); m.addItem(withTitle: "右键菜单", action: nil, keyEquivalent: ""); return m }
        panel.makeDetail = { Blank($0, feed: $1, ink: $2, act: $3) }
        panel.onFrame = { say("面板 " + ($0.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))×\(Int($0.height))" } ?? "收起")) }
        panel.icon.onCut = { say($0 ? "图标被刘海挡住了" : "图标又看得见了") }
        panel.onOpenWindow = { say("打开大窗口 \($0.rawValue) \($1?.rawValue ?? "")") }; panel.onLater = { [unowned panel] in panel.updated = nil }; panel.onLog = { say("看更新内容") }; panel.onQuit = { say("退出 \($0.name)") }; feed.onNeeds = { say("要读 \($0.map { "\($0)" }.sorted().joined(separator: " "))") }

        /// 图标关掉时没有位置，和真的程序一样开在右上角
        func here() -> Anchor { panel.icon.anchor ?? Anchor(.icon, CGRect(x: NSScreen.screens[0].frame.maxX - 48, y: NSScreen.screens[0].frame.maxY - 24, width: 24, height: 24), .top, NSScreen.screens[0]) }
        let tick = Timer(timeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { base.time += 1; feed.push(stir(base)) } }; RunLoop.main.add(tick, forMode: .common)
        func cycle(_ n: Int) { guard n > 0 else { return say("转完了") }; panel.toggle(from: here()); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { panel.close(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { cycle(n - 1) } } }
        obey = { line in
            let w = line.split(separator: " ").map(String.init), arg = w.dropFirst().first ?? ""
            switch w.first {
            case "toggle":
                let a = here(), two = NSScreen.screens.last!.frame
                panel.toggle(from: arg == "2" ? Anchor(.icon, CGRect(x: two.maxX - 640, y: two.maxY - 32, width: a.rect.width, height: 32), .top, NSScreen.screens.last!) : a)
            case "pick": (panel.page as? MainPage)?.choose(Topic(rawValue: arg) ?? .cpu)
            case "back": panel.page?.act.back()
            case "show": panel.show(Topic(rawValue: arg) ?? .temperature, from: here(), hint: true)
            case "close": panel.close()
            case "alert": say(panel.alert(alert(arg.isEmpty ? "heat" : arg, feed.now.time)) ? "小卡在 \(panel.card.map { "\(Int($0.spot.minX)),\(Int($0.spot.minY)) \(Int($0.spot.width))×\(Int($0.spot.height))" } ?? "")" : "图标看不见，该发系统通知")
            case "cycle": cycle(Int(arg) ?? 50)
            case "style": if let s = Settings.IconStyle(rawValue: arg) { store.edit { $0.icon = s } }
            case "st": if let f = Fixture(rawValue: arg) { fixture = f; base = f.snapshot; feed.load(base, trail: f.trail, procs: f.procs, day: f.day) }
            case "look": NSApp.appearance = arg == "auto" ? nil : NSAppearance(named: arg == "dark" ? .darkAqua : .aqua)
            case "own": store.edit { $0.icon = .custom; $0.iconParts = arg.split(separator: "+").map(part) }
            case "paused": store.edit { $0.paused.toggle() }
            case "off": store.edit { $0.islandOn = true; $0.iconOn.toggle() }
            case "sec": store.edit { $0.clockSeconds.toggle() }
            case "city": store.edit { $0.cities.append(City(arg)) }
            case "updated": panel.updated = arg.isEmpty ? nil : arg
            case "bunch":
                var q = feed.procs, b = Proc(id: 90_000, name: "示例工具"); b.cpu = 99; b.path = "/usr/local/bin/demo"; b.children = (1...23).map { Proc(id: 90_000 + $0, name: b.name) }; q.all.removeAll { $0.id == b.id }; q.all.append(b); feed.push(q)
            case "where": say("图标在 \(panel.icon.anchor.map { "\(Int($0.rect.midX)) \(Int($0.rect.midY))，宽 \(Int($0.rect.width))，屏 \(Int($0.screen.frame.minX))" } ?? "没有")")
            case "quit": exit(0)
            default: break
            }
        }
        FileHandle.standardInput.readabilityHandler = { h in
            let d = h.availableData; guard !d.isEmpty else { h.readabilityHandler = nil; return }
            for line in String(decoding: d, as: UTF8.self).split(separator: "\n") { DispatchQueue.main.async { obey(String(line)) } }
        }
        say("完成"); app.run(); exit(0)
    }
    /// 数在示例数据附近晃一晃
    private static func stir(_ s: Snapshot) -> Snapshot {
        var s = s
        func shake(_ v: Double?, _ by: Double) -> Double? { v.map { max(0, $0 * Double.random(in: 1 - by...1 + by)) } }
        s.cpu.user = shake(s.cpu.user, 0.3); s.cpu.system = shake(s.cpu.system, 0.3); s.cpu.temperature = shake(s.cpu.temperature, 0.04); s.gpu.use = shake(s.gpu.use, 0.3); s.memory.use = shake(s.memory.use, 0.01)
        s.network.down = shake(s.network.down, 0.8); s.network.up = shake(s.network.up, 0.8); s.disk.read = shake(s.disk.read, 0.8); s.disk.write = shake(s.disk.write, 0.8); s.power.system = shake(s.power.system, 0.1)
        for i in s.cpu.cores.indices { s.cpu.cores[i].use = shake(s.cpu.cores[i].use, 0.5).map { min(100, $0) } }
        return s
    }
}

/// 细项的占位：只有名字和返回，一张比一张高，好看换页时高度怎么变
private final class Blank: PanelPage {
    init(_ t: Topic, feed: Feed, ink: Ink, act: PanelActions) {
        super.init(feed: feed, ink: ink, act: act); setFrameSize(NSSize(width: Self.width, height: 420 + CGFloat(Topic.allCases.firstIndex(of: t)!) * 130))
        let back = add(Press(CGRect(x: 0, y: 0, width: 80, height: 28), label: "返回") { act.back() }, 14, 14)
        back.add(TextLine("‹ 面板", Fonts.text(), ink.ink2), 6, 18); add(TextLine("\(t.name)的细项还没接上", Fonts.text(), ink.ink), 200, 80, .center)
        for y in stride(from: CGFloat(120), to: frame.height, by: 60) { add(TextLine("\(Int(y))", Fonts.number(13), ink.ink2), 20, y) }
    }
}
