import AppKit
import Core
import Fixture
@testable import Island
import Kit
import Testing

/// 一块里每一行字由哪几截拼成。TextLine 自己不说，只好这样看
@MainActor func runs(_ v: NSView) -> [TextLine.Run] {
    if v.isHidden { return [] }; let own: [CALayer] = v.layer?.sublayers ?? []; var out: [TextLine.Run] = []
    for l in own where !l.isHidden {
        guard let t = l as? TextLine else { continue }; var has: [TextLine.Run]?
        for (name, value) in Swift.Mirror(reflecting: t).children where name == "runs" { has = value as? [TextLine.Run] }
        #expect(has != nil, "TextLine 里的 runs 改名了，这里跟着改"); out += has ?? []
    }
    return out + v.subviews.flatMap(runs)
}

/// 里面的字不叠在一起、不压着图、不出界：名字特别长、数特别大、挑得多挑得少、写着城市和时间，都要放得下。
/// 换成英文、华氏、比特再来一遍。英文表在真程序那边，没有的字写中文
@MainActor @Suite struct 里面放得下 {
    private static let shared = Bundle(url: (0..<5).reduce(URL(filePath: #filePath)) { u, _ in u.deletingLastPathComponent() }.appending(path: "App/Shared")) ?? .main
    private func speak(english: Bool, _ run: () -> Void) {
        Tongue.use(english ? .en : .zh, in: Self.shared); Units.fahrenheit = english; Units.bits = english; run()
        Tongue.use(.zh); Units.fahrenheit = false; Units.bits = false
    }
    /// 名字特别长、数特别大的一份
    private let feed: Feed = {
        let f = Fixture.busy.feed(); var s = f.now, p = f.procs; s.cpu.temperature = 118; s.network.up = 1.23e9; s.network.down = 9.87e9; s.power.system = 214
        for i in p.all.indices { p.all[i].name = "一个名字特别特别长的软件 With A Very Long Name"; p.all[i].watts = 188.8 }
        f.load(s, trail: f.trail, procs: p, day: f.day); return f
    }()
    /// 名字长的、短的、不写名字的。那边正好晚上十点多，12 小时制的小时也是两位，写出来最宽
    private var late: String { TimeZone(secondsFromGMT: TimeZone.current.secondsFromGMT(for: feed.now.time) + 5 * 3600)!.identifier }
    private var hours: [Clock] { [(farTown, HourStyle.h12, true), ("Los Angeles", .h12, true), ("某城", .h24, true), ("某城", .h12, false), ("某城", .h24, false)].map { hour($0, $1, isNamed: $2, zone: late) } }
    private func tag(_ c: Clock?) -> String { c.map { "\($0.name) \($0.isHalf ? "12" : "24") 小时" } ?? "无" }
    /// 每一行字、每个小图标占着哪儿。行框比字高，上下各收掉一截
    private func lines(_ v: NSView, in root: NSView) -> [CGRect] {
        if v.isHidden { return [] }; if v is Glyph { return [v.convert(v.bounds.insetBy(dx: 1.5, dy: 1.5), to: root)] }
        let own = (v.layer?.sublayers ?? []).compactMap { $0 as? TextLine }.filter { $0.width > 0 && !$0.isHidden }.map { t in let f = t.frame; return v.convert(CGRect(x: f.minX + 2, y: f.minY + f.height * 0.32, width: t.width, height: f.height * 0.42), to: root) }
        return own + v.subviews.flatMap { lines($0, in: root) }
    }
    /// 表盘和各种柱、条占着哪儿
    private func graphs(_ v: NSView, in root: NSView) -> [(at: CGRect, isRound: Bool)] {
        if v.isHidden { return [] }; let round = v is Dial || v is Ring; if round || v is Pillar || v is Kit.Mirror || v is Columns || v is Meter || v is Parts { return [(v.convert(v.bounds, to: root), round)] }
        return v.subviews.flatMap { graphs($0, in: root) }
    }
    /// 字压没压着图。表盘是圆的、开口朝下，里面、角上、开口下面本来就能写字
    private func hits(_ r: CGRect, _ g: (at: CGRect, isRound: Bool)) -> Bool {
        guard g.isRound else { return g.at.insetBy(dx: 0.5, dy: 0.5).intersects(r) }
        let c = CGPoint(x: g.at.midX, y: g.at.midY), q = g.at.width / 2, low = min(r.maxY, c.y + q / 2); if g.at.contains(r) || r.minY >= low { return false }
        return hypot(max(r.minX - c.x, 0, c.x - r.maxX), max(r.minY - c.y, 0, c.y - low)) < q - 0.5
    }
    /// 岛在这个样子时画的那一块。贴着上边收着时是分在两边的字
    private func isle(_ p: Plan, _ m: Plan.Mode, _ a: Alert? = nil) -> Box { let ink = Ink.island(dark: p.notch != nil); return m == .compact && p.isSplit ? WingsFace(p, ink: p.style == .bare ? .bare(dark: true) : ink) : IslandFace(p, m, ink: ink, alert: a) }
    private func check(_ b: Box, _ what: String, spare: CGFloat = -1) {
        b.refresh(feed); let all = lines(b, in: b), room = b.bounds.insetBy(dx: -spare, dy: 1); #expect(!all.isEmpty, "\(what)")
        for g in graphs(b, in: b) { for r in all { #expect(!hits(r, g), "\(what)：字压着图 \(r) \(g.at)") } }
        for (n, r) in all.enumerated() { #expect(room.contains(r), "\(what)：出界 \(r)"); for q in all[(n + 1)...] { #expect(!r.insetBy(dx: 0.5, dy: 0).intersects(q), "\(what)：叠了 \(r) \(q)") } }
    }

    /// 放不下、写成省略号的有哪几截。它自己不说，只好看它要写的字和给它的宽度
    private func cuts(_ v: NSView) -> [String] { runs(v).filter { $0.text.hasSuffix("…") || $0.text.width($0.font) > $0.limit + 0.5 }.map(\.text) }
    /// 软件名可以截，我们自己写的话和常见的城市名不能截
    @Test(arguments: [false, true]) func 自己写的话都写得全(_ english: Bool) {
        let f = Fixture.busy.feed(), hot = Alert(.heat, since: f.now.time.addingTimeInterval(-360)); var s = f.now; s.network.ping = 888; f.load(s, trail: f.trail, procs: f.procs, day: f.day); let apps = Set(f.procs.all.map(\.name))
        func whole(_ b: Box, _ what: String) { b.refresh(f); let c = cuts(b).filter { !apps.contains($0) }; #expect(c.isEmpty, "\(what)：\(c)") }
        speak(english: english) {
            for city in ["America/Los_Angeles", "America/New_York", "Asia/Singapore", "Australia/Melbourne", "Europe/Amsterdam", "Asia/Hong_Kong"] {
                var set = Settings(); set.homeCity = City(city); set.hours = .h12; let c = Clock(.city(City(city)), set)
                for e in Edge.allCases {
                    for wide in [false, true] { for notch in e == .top ? [nil, CGSize(width: 186, height: 32)] : [nil] {
                        let p = Plan(items: Set(Item.allCases), wide: wide, edge: e, notch: notch, rests: e.isSide ? nil : [.time, .cpu, .memory, .battery], clock: c, home: Clocks(set).home); for m in [Plan.Mode.compact, .open, .alert] { whole(isle(p, m, hot), "\(m) 贴\(e.rawValue) 全看\(wide) 刘海\(notch != nil) \(city)") }
                        var q = p; q.halt = Halt(Format.date(f.now.time)); whole(isle(q, .open), "暂停 贴\(e.rawValue) 全看\(wide) 刘海\(notch != nil) \(city)")
                    } }
                    for l in [BallFace.Look.near, .alert] { whole(BallFace(l, e, alert: hot, ink: .light), "球 \(l) 贴\(e.rawValue)") }
                }
            }
            for k in Rest.Kind.allCases { let c = Clock(.city(City("Asia/Tokyo")), Settings()); for e in Edge.allCases { whole(BallFace(.rest, e, k, clock: c, ink: .light), "球 \(k)"); if e.isSide { whole(isle(Plan(items: [.cpu], wide: true, edge: e, rests: [k], clock: c), .compact), "贴两侧 \(k)") } } }
        }
    }

    /// 全看一格只有 138 宽，名字和一句话挤一行。各样最长的那句都写得下，磁盘快满时剩多少也看得全
    @Test(arguments: [false, true]) func 全看一格里的话写得全(_ english: Bool) {
        speak(english: english) { for free in [42, 5] { for state in [Battery.State.charging, .unplugged] {
            let f = Fixture.busy.feed(); var s = f.now; s.disk.volumes[0].free = Double(free) * 1e9; s.battery?.state = state; s.battery?.minutes = 599; s.memory.pressure = .critical; s.network.ping = 888; f.load(s, trail: f.trail, procs: f.procs, day: f.day)
            let b = isle(Plan(items: Set(Item.allCases).subtracting([.who]), wide: true, edge: .bottom), .open); b.refresh(f); #expect(s.level(.disk) > .normal && cuts(b).isEmpty, "\(cuts(b))"); #expect(runs(b).map(\.text).contains(L("剩余 %@ GB", "\(free)")))
        } } }
    }

    /// 窗口的大小是定死的，装不下的会被裁掉：挑得最多、名字最长、又暂停着、底盘调到头，外面还要有一圈留意鼠标
    @Test func 窗口装得下最大的样子() {
        for en in [false, true] { speak(english: en) {
            let clock = hour(en ? "San Francisco Bay" : farTown, .h12), halt = Halt(Format.date(feed.now.time)), k = Settings.Form.baseRange.upperBound
            for e in Edge.allCases {
                @MainActor func fits(_ s: CGSize, _ room: CGSize, _ margin: CGFloat, _ what: String) {
                    let b = Skin(w: s.width, h: s.height, r: 32, k: k), all = b.whole(e).union(b.rect.insetBy(dx: -margin, dy: -margin)), w = all.width - (e.isSide ? margin : 0), h = all.height - (e.isSide ? 0 : margin)          // 贴着屏幕边的那头不用留
                    #expect(w <= room.width && h <= room.height, "\(what) 贴\(e.rawValue) 英文\(en) 要 \(w)×\(h)")
                }
                for k in Rest.Kind.allCases { for l in [BallFace.Look.near, .alert] { fits(l.size(e, BallFace.cells(BallFace.others(k), halt)), Ball.room, Ball.margin, "球 \(k) \(l)") } }
                for wide in [false, true] { for notch in e == .top ? [nil, CGSize(width: 186, height: 32)] : [nil] {
                    let p = Plan(items: Set(Item.allCases), wide: wide, edge: e, notch: notch, rests: [.time, .memory, .battery, .network], clock: clock, home: clock, halt: halt); for m in [Plan.Mode.compact, .open, .alert] { fits(m == .compact && p.isSplit ? CGSize(width: 2 * p.wings.reach, height: p.wings.height) : p.size(m), Island.room, Island.margin, "岛 \(m) 全看\(wide)") }
                } }
            }
        } }
    }

    /// 别的几种提醒：不叠、不出界，我们自己写的话不截，名字太长只截名字
    @Test(arguments: [false, true]) func 每种提醒都放得下(_ english: Bool) {
        let t = feed.now.time.addingTimeInterval(-36000), long = "一个名字特别特别长的软件 With A Very Long Name"
        func all(_ name: String) -> [Alert] {
            [Alert(.heat, since: t), Alert(.memory, value: 2, since: t), Alert(.disk, value: 49.6, since: t), Alert(.runaway, who: name, value: 11.4, since: t), Alert(.offline, value: 1, since: t), Alert(.low, value: 19, since: t), Alert(.low, who: name, value: 14, since: t),
             Alert(.full, value: 80, since: t), Alert(.moved, who: L("本机 IP 换成 %@", "192.0.2.144"), since: t)] + Watch.What.allCases.map { Alert(.watch, value: 3200, since: t, watch: Watch($0, above: $0 != .diskFree, $0 == .fan ? 3000 : 100, minutes: 120)) }
        }
        func faces(_ a: Alert, _ see: (Box, String) -> Void) {
            for e in Edge.allCases {
                for notch in e == .top ? [nil, CGSize(width: 186, height: 32)] : [nil] { see(isle(Plan(items: [.temperature, .cpu], wide: false, edge: e, notch: notch), .alert, a), "岛 \(a.kind) \(a.watch?.what.rawValue ?? "") 贴\(e.rawValue) 刘海\(notch != nil)") }
                see(BallFace(.alert, e, alert: a, ink: .light), "球 \(a.kind) \(a.watch?.what.rawValue ?? "") 贴\(e.rawValue)")
            }
        }
        let f = Fixture.busy.feed(), apps = Set(f.procs.all.map(\.name))
        speak(english: english) {
            for a in all(long) { faces(a) { check($0, $1) } }
            for a in all("Safari") { faces(a) { b, what in b.refresh(f); let c = cuts(b).filter { !apps.contains($0) }; #expect(c.isEmpty, "\(what)：\(c)") } }
        }
    }

    @Test(arguments: Edge.allCases, [false, true]) func 岛(_ e: Edge, _ wide: Bool) { for en in [false, true] { speak(english: en) { island(e, wide, en ? "英文 " : "") } } }
    private func island(_ e: Edge, _ wide: Bool, _ tag: String) {
        // 全挑上、每样单挑、每两样挑一对
        let all = Item.allCases; var sets: [Set<Item>] = [Set(all)]; for (n, a) in all.enumerated() { sets.append([a]); for b in all[(n + 1)...] { sets.append([a, b]) } }
        for items in sets where items != [.who] { for home in [nil] + hours.prefix(items.count == 2 ? 1 : 3).map(Optional.some) { for notch in e == .top ? [nil, CGSize(width: 186, height: 32)] : [nil] {
            let p = Plan(items: items, wide: wide, edge: e, notch: notch, home: home), what = tag + "\(items.map(\.rawValue).sorted()) 贴\(e.rawValue) 全看\(wide) 刘海\(notch != nil) 主时区 \(self.tag(home))"
            for m in [Plan.Mode.compact, .open] { check(isle(p, m), "\(m) \(what)") }
            var q = p; q.halt = Halt(Format.date(feed.now.time)); check(isle(q, .open), "暂停 \(what)"); q.fresh = "1.2"; check(isle(q, .open), "暂停又有新版 \(what)")
            check(isle(p, .alert, Alert(.heat, since: feed.now.time.addingTimeInterval(-36000))), "提醒 \(what)")
        } } }
    }
    /// 自己定的平时显示：八种里随便挑一到四样，每种边、每种样式。时间排在头一个和最后一个
    @Test(arguments: Edge.allCases, [false, true]) func 定了平时显示的岛(_ e: Edge, _ en: Bool) { speak(english: en) {
        let all = Rest.Kind.allCases
        for mask in 1..<(1 << all.count) where mask.nonzeroBitCount <= Rest.most {
            let some = all.indices.filter { mask >> $0 & 1 == 1 }.map { all[$0] }, last = some.last == .time
            for clock in last ? hours : [hours[0]] { for rests in last && some.count > 1 ? [some, some.reversed()] : [some] { for notch in e == .top ? [nil, CGSize(width: 186, height: 32)] : [nil] { for style in e == .top ? IslandStyle.allCases : [.band] {
                var p = Plan(items: [.cpu], wide: some.count > 2, edge: e, notch: notch, style: style, rests: rests, clock: clock, bar: 33); let what = "\(rests) 贴\(e.rawValue) \(style) 刘海\(notch != nil) \(tag(clock)) 英文\(en)"
                // “只有字”的字顶着两头写，数大得少见时会伸出去几点，那儿是空的菜单栏
                let spare: CGFloat = style == .bare ? 8 : -1; check(isle(p, .compact), what, spare: spare)
                // 城市名不是特别长的，窗口最宽也就这么宽，四样都写得下
                var q = p; q.half = Island.room.width / 2 - Island.margin; if q.isSplit, !clock.name.hasSuffix("…") { #expect(q.wings.left.bits + q.wings.right.bits == rests.map(Bit.item), "少放了 \(what)") }
                p.fresh = "1.2"; check(isle(p, .compact), "有新版 \(what)", spare: spare)
            } } } }
        }
    } }
    @Test(arguments: Edge.allCases) func 球(_ e: Edge) { for en in [false, true] { speak(english: en) { ball(e, en ? "英文 " : "") } } }
    private func ball(_ e: Edge, _ tag: String) {
        let hot = Alert(.heat, since: feed.now.time)
        for k in Rest.Kind.allCases { for clock in k == .time ? hours : [hours[0]] { for fresh in [nil, "1.2"] {
            let what = tag + "\(k) 贴\(e.rawValue) \(self.tag(clock)) 新版\(fresh != nil)"; for l in [BallFace.Look.rest, .near, .alert] { check(BallFace(l, e, k, clock: clock, alert: hot, fresh: fresh, ink: .light), "\(l) \(what)") }
            for at in ["", "9:05", Format.date(feed.now.time)] { check(BallFace(.near, e, k, clock: clock, halt: Halt(at), fresh: fresh, ink: .light), "暂停 \(at) \(what)") }
        } } }
    }
    @Test func 球拉开后跟出来哪几样() {
        #expect(BallFace.others(.temperature) == [.cpu, .gpu, .memory] && BallFace.others(.cpu) == [.gpu, .memory, .temperature] && BallFace.others(.memory) == [.cpu, .gpu, .temperature])
        for k in [Rest.Kind.disk, .battery, .network, .time] { #expect(BallFace.others(k) == [.cpu, .gpu, .memory]) }; #expect(BallFace.others(.time, off: [.cpu, .memory]) == [.gpu, .temperature])
    }
}
