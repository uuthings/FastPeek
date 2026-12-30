import AppKit
import Core
import Detail
import Kit
import PreviewHost

// 七张细项和时钟，和定稿并排比，也看定稿没画的情况：
//
//   preview-detail --view cpu --st busy --theme dark --shot 图.png
//   preview-detail --view cpu --off temp,batt --shot 图.png      当成在设置里关掉了这两类
//   preview-detail --view cpu --lang en --shot 图.png            英文界面，在仓库根目录跑
//   preview-detail --view temp --unit f --shot 图.png            温度写成华氏
//
// --view cpu gpu temp mem disk net batt clock；--case 见 Samples.swift；--room 面板给多高；--tab 分块的看第几块，从 0 数；--height 裁成这么高
// --from 从多高开始看；--press 按名字点一下，几个用逗号隔开；--hover 鼠标停在哪一点上，写成 x,y
// --cycle 开关多少次，看内存涨不涨，再看开着时每秒要花多少 CPU。也要带着 --shot 才会跑；量的时候用 -c release 编
// 时钟和定稿比：TZ=Asia/Shanghai preview-detail -AppleLocale zh-Hans_GB --view clock --shot 图.png（这个地区一周从星期一开始）
// --home 上海：主时区定在这座城市，也能写时区的名字；电脑在哪用 TZ=America/Los_Angeles 装。选月历里的一天：--press 下个月,下个月,下个月,3 月 18 日
let topics: [String: Topic] = ["cpu": .cpu, "gpu": .gpu, "temp": .temperature, "mem": .memory, "disk": .disk, "net": .network, "batt": .battery]
/// topic 是空的，就是时钟
func build(_ topic: Topic?, _ p: PreviewHost.Preview, _ kind: String) -> PanelPage {
    var h = help(p.fixture, kind); h.off = off(p); let page = topic.map { detailPage($0, feed: p.feed, ink: p["paused"] == nil ? p.ink : p.ink.paused, act: PanelActions(), help: h) } ?? clockPage(feed: p.feed, ink: p.ink, act: PanelActions(), settings: cities(kind, p["home"]))
    if let high = p["room"].flatMap(Double.init) { page.room = CGFloat(high) }
    return page
}

func off(_ p: PreviewHost.Preview) -> Set<Topic> { Set((p["off"] ?? "").split(separator: ",").compactMap { topics[String($0)] }) }

Preview.run { p in
    Units.fahrenheit = p["unit"] == "f"; HomeZone.use(cities("", p["home"])); load(p.feed, p.fixture, p["case"] ?? ""); turnOff(p.feed, off(p))
    if p["view"] == "parts" { return parts(p) }
    if let n = p["cycle"].flatMap(Int.init) { cycle(p, n) }
    let page = build(p["view"] == "clock" ? nil : topics[p["view"] ?? ""] ?? .cpu, p, p["case"] ?? "")
    if let i = p["tab"].flatMap(Int.init), i > 0 { turn(page, i) }
    // 和真的面板一样，外面有个会裁的框：问话的小卡要知道底下放不放得下
    let from = CGFloat(Double(p["from"] ?? "0") ?? 0), hole = Box(PanelPage.width, p["height"].flatMap(Double.init).map { CGFloat($0) } ?? page.frame.height - from)
    if p["shot"] != nil { hole.clipsToBounds = true; hole.add(page, 0, -from) }; let all = p["shot"] == nil ? page : hole
    for name in (p["press"] ?? "").split(separator: ",") { press(page, String(name)) }
    if let at = p["hover"]?.split(separator: ",").compactMap({ Double($0) }), at.count == 2 { hover(page, in: all, NSPoint(x: at[0], y: at[1])) }
    return all
}

/// 分几块就有几个钮，没分的一个都没有
func tabs(_ page: PanelPage) -> [Press] {
    func all(_ v: NSView) -> [Press] { v.subviews.flatMap { ($0 as? Press).map { [$0] } ?? all($0) } }
    return page.subviews.first { $0 is Segments }.map(all) ?? []
}
/// 换到第几块：切换条里的第几段
func turn(_ page: PanelPage, _ i: Int) { let s = tabs(page); if i < s.count { _ = s[i].accessibilityPerformPress() } }

/// 找到念这个名字的那一块，点一下
@discardableResult func press(_ v: NSView, _ name: String) -> Bool {
    if let b = v as? Press, b.accessibilityLabel()?.contains(name) == true { return b.accessibilityPerformPress() }
    return v.subviews.contains { press($0, name) }
}

/// 当鼠标停在这一点上，把经过的每一层都叫一遍。放进一个从不显示的窗口里，坐标才算得对
func hover(_ page: PanelPage, in all: Box, _ at: NSPoint) {
    let w = NSWindow(contentRect: all.bounds, styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = all
    let e = NSEvent.enterExitEvent(with: .mouseEntered, location: page.convert(at, to: nil), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
    func pass(_ v: NSView, _ at: NSPoint) {
        if v is Box, v !== page { v.mouseEntered(with: e) }
        for s in v.subviews where !s.isHidden && s.frame.contains(at) { pass(s, NSPoint(x: at.x - s.frame.minX, y: at.y - s.frame.minY)) }
    }
    pass(page, at)
}

/// 每张都打开、刷新、关掉，来回很多次。前几次系统要建缓存，看后面还涨不涨
func cycle(_ p: PreviewHost.Preview, _ n: Int) -> Never {
    func used() -> Double {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return Double(info.phys_footprint) / 1_048_576
    }
    let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 800), styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false
    for i in 0...n {
        if i % max(1, n / 10) == 0 { print("第 \(i) 次：\(String(format: "%.1f", used())) MB") }
        autoreleasepool {
            for t in Topic.allCases + [nil] {
                let page = build(t, p, "")
                w.contentView = page
                for k in 0..<max(1, tabs(page).count) { turn(page, k); for _ in 0..<3 { page.refresh(p.feed); w.displayIfNeeded(); CATransaction.flush() } }; w.contentView = nil
            }
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
    }
    for t in Topic.allCases + [nil] {
        let page = build(t, p, "h12"); w.contentView = page
        for k in 0..<max(1, tabs(page).count) {
            turn(page, k); w.displayIfNeeded(); CATransaction.flush(); let from = clock()
            for i in 0..<200 { p.feed.push(moved(p.feed.now, i)); page.refresh(p.feed); w.displayIfNeeded(); CATransaction.flush() }
            print("\(t.map { "\($0)" } ?? "clock") \(k) 开着时每秒 \(String(format: "%.2f", Double(clock() - from) / 1000 / 200)) 毫秒 CPU")
        }
        w.contentView = nil
    }
    exit(0)
}

/// 过了一秒：会动的数都变一点
func moved(_ old: Snapshot, _ i: Int) -> Snapshot {
    var s = old; let d = sin(Double(i)) * 3; func shift(_ v: inout Double?, _ k: Double = 1) { if let x = v { v = max(0, x + d * k) } }
    s.time += 1; shift(&s.cpu.user, 0.3); shift(&s.cpu.temperature); shift(&s.cpu.watts); shift(&s.gpu.use); shift(&s.gpu.mhz, 40); shift(&s.memory.use, 0.1); shift(&s.memory.app, 3e7); shift(&s.disk.read, 1e6); shift(&s.disk.write, 1e6); shift(&s.network.down, 1e5); shift(&s.network.up, 1e4); shift(&s.network.ping); shift(&s.power.system)
    for n in s.cpu.cores.indices { shift(&s.cpu.cores[n].use, 2); shift(&s.cpu.cores[n].temperature) }
    for n in s.sensors.indices { shift(&s.sensors[n].value, 0.3) }
    for n in s.fans.indices { shift(&s.fans[n].rpm, 10) }
    return s
}

/// 数是写死的，不跟着示例数据走
final class Frozen: Box { let inner: Box; init(_ b: Box) { inner = b; super.init(b.bounds); add(b, 0, 0) }; override func refresh(_ feed: Feed) {} }
/// 这一块管的几样图，和部件样板第 16、17、18 项比着看：--view parts
func parts(_ p: PreviewHost.Preview) -> Box {
    let ink = Ink.window(dark: p.ink.isDark), b = Box(720, 700), page = Layer(); page.frame = b.bounds; page.backgroundColor = ink.page; b.add(page)
    func card(_ y: CGFloat, _ h: CGFloat) { let l = Layer(); l.frame = CGRect(x: 0, y: y, width: 720, height: h); l.backgroundColor = ink.paper; b.add(l) }
    func cpu(_ list: [(Double?, Double?)], _ e: Int, _ sup: Int = 0) -> CPU { var c = CPU(); c.efficiencyMHz = 1300; c.performanceMHz = 2400; c.superMHz = 4400; c.cores = list.enumerated().map { .init(kind: $0 < e ? .efficiency : $0 >= list.count - sup ? .superb : .performance, use: $1.0, temperature: $1.1) }; return c }
    card(0, 700); let calm: [(Double?, Double?)] = [(38, 41), (31, 41), (22, 40), (12, 40), (24, 43), (15, 42), (9, 42), (6, 41), (4, 41), (3, 40), (0, 40), (1, nil)], hard: [(Double?, Double?)] = [(100, 81), (98, 80), (96, 80), (92, 79), (100, 96), (100, 98), (99, 95), (100, 93), (97, 92), (98, 94), (96, 90), (nil, nil)]
    for (i, c) in [cpu(calm, 4), cpu(hard, 4), cpu((0..<32).map { (Double($0 * 37 % 101), 60 + Double($0)) }, 8), cpu((0..<18).map { (Double($0 * 53 % 101), 70 + Double($0)) }, 0, 6)].enumerated() {
        let v = Frozen(CoreBoard(width: 340, bar: 36, ink: ink)), k = v.inner as! CoreBoard; b.add(v, CGFloat(i % 2) * 360 + 10, CGFloat(i / 2) * 110 + 10); k.set(c); if i == 3 { k.isHeat = true; k.note = "点一下看历史" }
    }
    // 一条有两处空档的曲线：窄的直接连过去，宽的贴着底边
    func curve(_ i: Int) -> Double? { i > 60 && i < 96 || i == 150 ? nil : 55 + 40 * sin(Double(i) / 14) + 14 * sin(Double(i) / 3) }
    let v = (0..<240).map(curve)
    b.add(Wave(width: 340, height: 120, line: 2, dot: 5, cuts: .heat, ink: ink), 10, 240).set(v, min: 0, max: 110); b.add(Wave(width: 340, height: 120, line: 2, cuts: .juice, ink: ink), 370, 240).set(v, min: 0, max: 110)
    b.add(Wave(width: 160, height: 32, ink: ink), 10, 375).set(v, min: 0, max: 110); b.add(Wave(width: 160, height: 32, cuts: .heat, ink: ink), 190, 375).set(v, min: 0, max: 110)
    b.add(Wave(width: 160, height: 32, ink: ink), 370, 375).set([nil, nil, 40, 50, nil, nil, nil], min: 0, max: 110); b.add(Wave(width: 160, height: 32, ink: ink), 550, 375).set([nil, 40, nil], min: 0, max: 110)
    let days = (0..<30).map { i -> Double? in i < 4 ? nil : 62 + 40 * abs(sin(Double(i) * 1.7)) }, week = (0..<42).map { i -> Double? in i % 6 == 0 || i > 38 ? nil : 45 + 58 * abs(sin(Double(i) * 0.9)) }
    b.add(Posts(width: 340, height: 120, cuts: .heat, ink: ink), 10, 430).set(days, max: 110); b.add(Posts(width: 340, height: 120, cuts: .heat, ink: ink), 370, 430).set(week, max: 110, gap: 0.24, wide: 14)
    b.add(Posts(width: 340, height: 120, cuts: .juice, ink: ink), 10, 565).set(days.map { $0.map { 110 - $0 } }, max: 100); b.add(Posts(width: 340, height: 120, ink: ink), 370, 565).set(week, max: 110)
    return b
}
