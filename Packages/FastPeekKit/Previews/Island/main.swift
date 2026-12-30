import AppKit
import Core
@testable import Island
import Kit
import PreviewHost

// 岛和球的每种样子，四周留 30 点：
//   --show compact|open|alert|rest|dock|near|warn   前三个是岛，后四个是球（warn 是球上的提醒）
//   --edge top|left|right|bottom   --wide 岛用全看   --notch 184 刘海多宽，不写就没有刘海   --items temperature,cpu 换放哪几样
//   --style band|apart|bare 贴着上边收着时的三种样式   --icon temperature 菜单栏图标上写着这几样，“只有字”会跳过；不写是图标关着
//   --shy、--out 左边、右边让着   --fresh 0.2 有新版   --dark、--light 岛用哪套颜色，不写是深的；球跟着 --theme
//   --kind memory|disk|runaway|offline|low|device|full|moved|watch 弹的是哪种提醒，不写就是过热
//   --free 停在菜单栏下面、程序坞上面时，没有底盘，四个角都圆
//   --rest temperature,time:Asia/Tokyo 定好平时显示哪几样（球只看头一样），不写是自动。时间写成 time、time:here、time:Asia/Tokyo，末尾加 ! 不写城市名
//   --home Asia/Shanghai 自己选了主时区   --h12 用 12 小时制   --f 用华氏
//   --paused 采集暂停着，后面可以写停在什么时候：--paused "12 月 20 日"
//   --lack 没有电池、一个软件都没列出来   --empty 什么都读不到   --long 名字特别长、数特别大
// 写 --live 就把真的岛和球放到桌面上，见 Live.swift
if CommandLine.arguments.contains("--live") { Live.run() }
Preview.run { p in
    if let odd = ["lack", "empty", "long"].first(where: { p[$0] != nil }) { bend(p.feed, odd) }
    var set = Settings(); set.hours = p["h12"] != nil ? .h12 : .h24; set.islandWidth = p["wide"] != nil ? .wide : .small
    if let r = p["rest"].map(rests) { set.islandRest = r; set.ballRest = r.first ?? set.ballRest }; if let z = p["home"] { set.homeCity = City(z); HomeZone.use(set) }
    if p["f"] != nil { set.fahrenheit = true; Units.use(set) }
    let halt = p["paused"].map { Halt($0.isEmpty ? Format.clock(p.feed.now.time) : $0) }, clocks = Clocks(set), rest = set.ballRest.kind, e = Edge(rawValue: p["edge"] ?? "top") ?? .top, hot = sample(p["kind"], p.feed.now.time.addingTimeInterval(-6 * 60)), looks: [String: BallFace.Look] = ["rest": .rest, "dock": .dock, "near": .near, "warn": .alert]
    if let l = looks[p.show] {
        let thin = l == .dock; return still(l.size(e, BallFace.cells(BallFace.others(rest), halt)), e, r: thin ? 8 : 22, k: p["free"] != nil ? (thin ? -8 : -22) : thin ? 14 : 26, ball: true, p.ink, paused: halt != nil, dot: thin && p["fresh"] != nil, topic: rest == .network ? nil : rest.topic) { BallFace(l, e, rest, clock: clocks.ball, alert: hot, halt: halt, fresh: p["fresh"], ink: p.ink) }
    }
    let m: Plan.Mode = p.show == "open" ? .open : p.show == "alert" ? .alert : .compact, thin = m == .compact, wide = p["wide"] != nil
    let items = p["items"].map { Set($0.split(separator: ",").compactMap { Item(rawValue: String($0)) }) } ?? (wide ? set.islandWide : set.islandSmall).subtracting(p["lack"] != nil ? [.battery] : [])
    let plan = Plan(items: items, wide: wide, edge: e, notch: e == .top ? p["notch"].flatMap(Double.init).map { CGSize(width: $0, height: 32) } : nil, style: p["style"].flatMap(IslandStyle.init) ?? .band, fresh: p["fresh"],
                    rests: set.islandRest?.map(\.kind), clock: clocks.island, home: clocks.home, icon: p["icon"].map { Set($0.split(separator: ",").compactMap { Item(rawValue: String($0)) }) } ?? [], bar: 33, halt: halt), ink = Ink.island(dark: p["light"] == nil)
    if thin, plan.isSplit { return split(plan, .init(left: p["shy"] == nil, right: p["out"] == nil), ink, bar: p.ink.isDark) }
    return still(plan.size(m), e, r: thin ? 14 : 22, k: p["free"] != nil ? (thin ? -14 : -22) : thin ? 16 : 26, ball: false, ink) { IslandFace(plan, m, ink: ink, alert: hot) }
}

/// 平时显示的几样，写法见上面的 --rest
@MainActor func rests(_ s: String) -> [Rest] {
    s.split(separator: ",").compactMap { w in
        let isNamed = !w.hasSuffix("!"), t = w.trimmingCharacters(in: ["!"]).split(separator: ":", maxSplits: 1).map(String.init)
        return Rest.Kind(rawValue: t[0]).map { Rest($0, town: t.count < 2 ? .home : t[1] == "here" ? .here : .city(City(t[1])), isNamed: isNamed) }
    }
}

/// 贴着上边收着：两边的字和底下的皮。左右各留 30，上面贴着顶。bar 是菜单栏深不深
@MainActor func split(_ plan: Plan, _ on: Wings.Seen, _ ink: Ink, bar: Bool) -> Box {
    let w = plan.wings, half = ceil(w.reach) + 30, seen = w.seen(shy: !on.left, out: !on.right), b = Body(CGSize(width: half * 2, height: w.height + 30), ball: false, ink: ink), black = w.style == .band && w.notch != nil
    b.wear(scale: Box.forcedScale ?? 2) { WingsFace(plan, ink: w.style == .bare ? .bare(dark: bar) : black ? .island : ink) }; b.wings?.show(seen, jump: true); b.dye(black: black, bare: w.isBare(seen), jump: true)
    let s = w.skin(14, 16, seen); b.lay(s, .top, base: s.k, from: CGPoint(x: -half, y: 0), moving: false, middle: 0); return b
}

/// 每种提醒一条
@MainActor func sample(_ kind: String?, _ t: Date) -> Alert {
    switch kind {
    case "memory": Alert(.memory, value: 2, since: t)
    case "disk": Alert(.disk, value: 49.6, since: t)
    case "runaway": Alert(.runaway, who: "Final Cut Pro", value: 1.4, since: t)
    case "offline": Alert(.offline, value: 1, since: t)
    case "low": Alert(.low, value: 19, since: t)
    case "device": Alert(.low, who: "妙控鼠标", value: 14, since: t)
    case "full": Alert(.full, value: 80, since: t)
    case "moved": Alert(.moved, who: L("本机 IP 换成 %@", "192.0.2.44"), since: t)
    case "watch": Alert(.watch, value: 74, since: t, watch: Watch(.gpuTemperature, above: true, 70, minutes: 3))
    default: Alert(.heat, value: 1, since: t)
    }
}

/// 把示例数据改成少见的样子
@MainActor func bend(_ f: Feed, _ odd: String) {
    var s = f.now, procs = f.procs
    switch odd {
    case "lack": f.machine.hasBattery = false; s.battery = nil; procs = Procs()
    case "empty": s = Snapshot(); s.time = f.now.time; procs = Procs()
    default:
        s.cpu.temperature = 118; s.network.up = 1.23e9; s.network.down = 9.87e9; s.power.system = 214; for i in s.disk.volumes.indices { s.disk.volumes[i].free = 42e9 }
        for i in procs.all.indices { procs.all[i].name = "一个名字特别特别长的软件 With A Very Long Name"; procs.all[i].watts = 188.8 }
    }
    f.load(s, trail: odd == "empty" ? Trail() : f.trail, procs: procs, day: odd == "empty" ? Day(start: f.day.start, end: f.day.end) : f.day)
}

@MainActor func still(_ s: CGSize, _ e: Edge, r: Double, k: Double, ball: Bool, _ ink: Ink, paused: Bool = false, dot: Bool = false, topic: Topic? = .temperature, _ make: () -> Face) -> Box {
    let b = Body(CGSize(width: s.width + 60, height: s.height + 60), ball: ball, ink: ink); b.topic = topic; b.isPaused = paused; b.hasDot = dot; b.put(scale: Box.forcedScale ?? 2, fade: false, make)
    b.lay(Skin(w: s.width, h: s.height, r: r, k: k), e, base: k, from: CGPoint(x: -30, y: -30), moving: false); return b
}
