import AppKit
import Fixture
import Testing
@testable import Core
@testable import Island
import Kit

/// 种子定死的随机数：出了错，照着同一个种子重来，走的是同一条路
struct Dice: RandomNumberGenerator {
    var s: UInt64
    init(_ seed: Int) { s = UInt64(seed) }
    mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) }
    /// n 个里挑第几个；n 回里有没有轮到一回
    mutating func roll(_ n: Int) -> Int { .random(in: 0..<n, using: &self) }
    mutating func once(in n: Int) -> Bool { roll(n) == 0 }
    /// 一个读数：有时读不到，有时正好在头上
    mutating func value(_ most: Double, from least: Double = 0) -> Double? { switch roll(6) { case 0: nil; case 1: least; case 2: most; default: .random(in: least...most, using: &self) } }

    /// 岛和球用得上的读数乱改一通
    mutating func shake(_ base: Snapshot, at t: Date) -> Snapshot {
        var s = base; s.time = t
        s.cpu.user = value(100); s.cpu.system = value(100); s.cpu.temperature = value(119, from: 11); s.cpu.throttled = [nil, true, false][roll(3)]; s.gpu.use = value(100); s.gpu.temperature = value(119, from: 11); s.power.system = value(490)
        s.memory.use = value(100); s.memory.app = value(4e11); s.memory.wired = value(4e11); s.memory.compressed = value(4e11); s.memory.cache = value(4e11); s.memory.pressure = [nil, .normal, .warn, .critical][roll(4)]; if once(in: 20) { s.memory.total = 0 }
        s.network.down = value(1e10); s.network.up = value(1e10); s.network.ping = value(9000); s.network.isOnline = [nil, true, false][roll(3)]
        s.disk.volumes = (0..<roll(3)).map { n in let all = [1, 1e12, 3e13][roll(3)]; return .init(name: "盘 \(n)", path: "/Volumes/没有的\(n)", total: all, free: .random(in: 0...all, using: &self), isInternal: n == 0) }
        s.battery = once(in: 4) ? nil : Battery(percent: value(100) ?? 50, state: [.charging, .plugged, .unplugged][roll(3)], minutes: value(9000))
        return s
    }
    mutating func procs(at t: Date) -> Procs {
        var q = Procs(); q.time = t; q.all = (0..<roll(9)).map { n in var p = Proc(id: Int32(100 + n), name: ["甲", "", "一个名字特别特别长的软件"][roll(3)]); p.cpu = value(100); p.watts = value(300); p.memory = value(1e11); return p }; q.count = q.all.count; return q
    }
    mutating func day(to t: Date) -> Day {
        var d = Day(start: t - Double([0, 30, 3600, 86400][roll(4)]), end: t); if !once(in: 3) { d.curves[.cpuTemperature] = (0..<roll(200)).map { .init(time: d.start + Double($0) * 60, value: value(119)) } }; return d
    }
}

/// 画出来的有没有不是数的、负的大小。有就说是哪一层
@MainActor private func broken(_ v: NSView) -> String? {
    func bad(_ r: CGRect) -> Bool { ![r.minX, r.minY, r.width, r.height].allSatisfy(\.isFinite) || r.width < 0 || r.height < 0 }
    func look(_ l: CALayer) -> String? {
        if bad(l.bounds) || !l.position.x.isFinite || !l.position.y.isFinite { return "\(type(of: l)) \(l.frame)" }
        if let p = (l as? CAShapeLayer)?.path, !p.isEmpty, bad(p.boundingBoxOfPath) { return "路径 \(p.boundingBoxOfPath)" }
        return (l.sublayers ?? []).lazy.compactMap(look).first
    }
    return v.layer.flatMap(look) ?? v.subviews.lazy.compactMap(broken).first
}

/// 乱拖、乱改设置、乱插拔、数也乱变，每走一步都查一遍该是什么样
extension 岛和球跟着变 {
    private static func screen(_ id: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, menu: Double, _ dock: Field.Dock) -> Display {
        Display(id: id, frame: CGRect(x: x, y: y, width: w, height: h), field: Field(size: CGSize(width: w, height: h), menu: menu, dock: dock), screen: NSScreen.screens[0])
    }
    /// 除了开发机那两块，左上、正上、正下各接一块，程序坞在不同的边上
    static let five = [Bench.inner, Bench.outer, screen("左上", -2560, 300, 2560, 1440, menu: 25, .init(edge: .left, span: 300...1100, depth: 70)), screen("竖着", 200, 1117, 1080, 1920, menu: 0, .init(edge: .right, span: 500...1400, depth: 60)), screen("正下", 100, -900, 1440, 900, menu: 24, .init(edge: .bottom, span: 0...1440, depth: 80))]

    @Test(arguments: 1...12) func 乱来一通也不乱(_ seed: Int) async {
        var g = Dice(seed), log: [String] = [], isBad = false, time = Date(timeIntervalSince1970: 1_798_000_000); let b = Bench(), base = b.feed.now, all = Self.five; b.plug(all); b.serve(); defer { b.floats.stop() }
        func fail(_ s: String) { if !isBad { Issue.record("第 \(seed) 组，\(s)。最后几步：\(log.suffix(8).joined(separator: " → "))") }; isBad = true }
        func name(_ p: Perch) -> String { p.kind == .island ? "岛" : "球" }
        func edit(_ step: String, _ change: (inout Settings) -> Void) { b.store.edit { change(&$0) }; check(step) }
        /// 该露着的露着，停在该停的屏上，不出屏幕，展开着不盖面板，两个不叠
        func check(_ step: String) {
            log.append(step); let v = b.store.value, shown = ([b.island, b.ball] as [Perch]).filter(\.floater.isShown)
            for p in [b.island, b.ball] as [Perch] {
                let f = p.floater, d = p.display, isOn = p.kind == .island ? v.islandOn : v.ballOn, want = isOn && d.map { p.isHeld || !b.floats.covered.contains($0.id) } ?? false
                if f.isShown != want { fail("\(name(p))该露着 \(want)，露着 \(f.isShown)") }; if p.isHeld, !b.isPressed { fail("\(name(p))松了手还拿着") }
                guard f.isShown, let d, let s = f.goal else { if p.isOut { fail("\(name(p))没露着却展开着") }; continue }
                let all = s.whole(f.edge), room = p.kind == .island ? Island.room : Ball.room; if ![s.x, s.y, s.w, s.h, s.r, s.k].allSatisfy(\.isFinite) || s.w <= 0 || s.h <= 0 || all.width > room.width || all.height > room.height { fail("\(name(p))大小不对 \(s)") }
                if f.display?.id != d.id || f.body?.face == nil && f.body?.wings == nil { fail("\(name(p))停错了屏，或者里面是空的") }
                if !p.isHeld, !CGRect(origin: .zero, size: d.field.size).insetBy(dx: -0.5, dy: -0.5).contains(s.rect) { fail("\(name(p))出了屏幕 \(s.rect) \(d.id)") }
                if p.isOut, let r = b.floats.panelFrame, d.global(all).intersects(r) { fail("\(name(p))展开着盖住了面板") }
            }
            if b.floats.anchor?.kind != shown.first?.kind { fail("面板靠错了地方") }
            // 贴着上边收着的是分在两边的字，别的时候是一整块，只画一样；给别人的菜单、图标让着的时候不展开
            if let f = b.island.floater as Floater?, f.isShown, let v = f.body {
                let mode = b.island.mode; if (v.wings != nil) != (f.middle != nil) || (f.zone != nil) != (v.wings != nil && mode == .compact) || mode == .compact && (v.wings != nil) == (v.face != nil) || mode != .compact && v.face == nil { fail("岛的两种画面乱了 \(mode)") }
                if let w = v.wings, let m = f.middle, let g = f.goal, let d = f.display, abs(f.place(g, middle: m, in: d.field.size).x + w.frame.minX + w.half - m) > 0.01 || w.frame.minY != 0 { fail("字没对着正中间，偏了 \(f.place(g, middle: m, in: d.field.size).x + w.frame.minX + w.half - m)") }
                if let z = f.zone, z.isEmpty || !z.allSatisfy({ $0.width > 0 && $0.height > 0 }) { fail("鼠标认的地方是空的") }
                if mode != .compact, !b.island.yield.canOpen, !b.island.hold.isOn { fail("有菜单开着，岛还展开着") }
            }
            // 真没地方让的不算：沿着边一点一点找，球放哪都离岛不到 8 点。拉开和弹提醒时不跳到岛的另一边去，只在这一头找
            let i = b.island.floater, o = b.ball.floater; guard shown.count == 2, !b.island.isHeld, !b.ball.isHeld, let d = i.display, d.id == o.display?.id, let isle = b.island.taken(on: d), let s = o.goal, s.whole(o.edge).intersects(isle) else { return }
            let e = o.edge, r = BallFace.Look.rest.size(e, []), rest = Skin(w: r.width, h: r.height, r: v.ballForm.radius, k: v.ballForm.base); var now = rest; if b.ball.isOut { now.w = s.w; now.h = s.h }
            func after(_ q: CGRect) -> Bool { e.isSide ? q.midY > isle.midY : q.midX > isle.midX }; let here = after(s.whole(e))
            if (0...400).contains(where: { let q = d.field.seat(.init(e, Double($0) / 400), now, rest: rest, clear: true).whole(e); return !q.insetBy(dx: e.isSide ? 0 : -Field.air, dy: e.isSide ? -Field.air : 0).intersects(isle) && (!b.ball.isOut || after(q) == here) }) { fail("有地方让还是叠上了，\(d.id) 贴\(e.rawValue) 岛\(b.island.mode) \(isle) 球\(b.ball.state) \(s.whole(e))") }
        }
        func data(_ step: String) {
            time += [1, 1, 1, 60, 4000, -3000][g.roll(6)]; let s = g.shake(base, at: time); if g.once(in: 6) { b.feed.load(s, trail: g.once(in: 2) ? Trail() : b.feed.trail, procs: g.procs(at: time), day: g.day(to: time)) } else { b.feed.push(s) }; check(step)
            for p in [b.island, b.ball] as [Perch] { if let v = p.floater.body, let bad = broken(v) { fail("\(name(p))画坏了 \(bad)") } }
        }
        func alert() -> Alert { Alert([.heat, .memory, .disk, .runaway, .offline, .low, .full, .moved][g.roll(8)], who: ["", "一个名字特别特别长的软件"][g.roll(2)], value: [0, 0.4, 94, 1e6][g.roll(4)], since: time - Double(g.roll(90000))) }
        func some() -> [Display] { all.filter { _ in !g.once(in: 5) }.shuffled(using: &g) }

        for n in 0..<700 where !isBad {
            let p: Perch = g.once(in: 2) ? b.island : b.ball, it = name(p)
            switch g.roll(30) {
            case 0, 1, 2: data("来数")
            case 3: let full = Set(all.map(\.id).filter { _ in g.once(in: 4) }); b.turn(full); check("全屏 \(full.sorted())")
            case 4: let l = some(); b.plug(l); check("接着 \(l.map(\.id))")
            case 5: let on = !g.once(in: 4); edit("\(it)\(on ? "开" : "关")") { if p.kind == .island { $0.islandOn = on } else { $0.ballOn = on } }
            case 6: edit("宽度") { $0.islandWidth = $0.islandWidth == .wide ? .small : .wide }
            case 7: edit("放哪几样") { $0.islandItems = Set(Item.allCases.filter { _ in g.once(in: 2) }); $0.off = Set(Topic.allCases.filter { _ in g.once(in: 4) }) }
            case 8: edit("外形") { $0.islandForm = .init(radius: .random(in: 8...32, using: &g), base: .random(in: 0...40, using: &g)); $0.ballForm = .init(radius: .random(in: 8...32, using: &g), base: .random(in: 0...40, using: &g)) }
            case 9:
                let some = (0..<5).map { _ in Rest(Rest.Kind.allCases[g.roll(8)], town: [.home, .here, .city(City("Asia/Tokyo", name: ["东京", "某个名字特别长的城市"][g.roll(2)]))][g.roll(3)], isNamed: g.once(in: 2)) }
                edit("平时显示") { $0.islandRest = g.once(in: 3) ? nil : Array(some.prefix(g.roll(5))); $0.ballRest = some[4]; $0.homeCity = g.once(in: 2) ? nil : City("Asia/Tokyo"); $0.hours = g.once(in: 2) ? .h12 : .h24 }
            case 10: edit("暂停读取") { $0.paused.toggle() }
            case 11: edit("全屏时藏不藏") { $0.hideInFullScreen.toggle() }
            case 12, 13: guard p.floater.isShown else { continue }; b.hover(p); check("停到\(it)"); if n % 40 == 0 { await pause(125); check("停了一会儿") }; if p.isOut, !p.floater.isNear(14) { fail("\(it)一展开就跑到鼠标外面去了") }
            case 14: b.away(); check("移开")
            case 15, 16: _ = b.floats.alert(alert()); check("提醒"); if g.once(in: 2) { p.floater.onPress(); check("点\(it)") }
            case 17: let d = all[g.roll(5)].frame; b.floats.panelFrame = g.once(in: 3) ? nil : CGRect(x: d.minX + Double(g.roll(Int(d.width) - 400)), y: d.minY + Double(g.roll(Int(d.height) - 500)), width: 400, height: 500); check("面板 \(b.floats.panelFrame.map { "\($0)" } ?? "收了")")
            case 18 where g.once(in: 3): b.floats.stop(); quiet(); b.floats.start(); check("停了再开")
            case 19 where p.floater.isShown: menu(p)
            // 缩成一条以后，鼠标没动就不许醒
            case 20: b.ball.nap(); let was = b.ball.state; check("球没人理"); if was == .dock { b.ball.floater.onLook(); if b.ball.state != .dock { fail("球刚缩起来就醒了") } }
            case 21: edit("样式") { $0.islandStyle = [.band, .apart, .bare][g.roll(3)]; $0.iconOn = g.once(in: 2); $0.icon = Settings.IconStyle.allCases[g.roll(8)] }
            case 22: b.feed.fresh = g.once(in: 3) ? nil : .init(version: ["1.2", "10.20.300"][g.roll(2)], build: "9", notes: "", bytes: 1e6); check("新版")
            case 23: edit("深浅") { $0.theme = Theme.allCases[g.roll(3)]; $0.islandTheme = Theme.allCases[g.roll(3)]; $0.ballTheme = Theme.allCases[g.roll(3)] }
            case 24, 25: guard let d = b.island.display else { continue }; b.mouse = CGPoint(x: d.frame.minX + Double(g.roll(Int(d.frame.width))), y: d.frame.maxY - Double(1 + g.roll(28))); let was = b.island.yield.shy; b.island.floater.onLook(); check("鼠标到菜单栏里"); if !was, b.island.yield.shy, b.island.front?.contains(b.mouse.x - d.frame.minX) != true { fail("离得远也让开了 \(b.mouse) \(String(describing: b.island.front))") }
            case 26, 27:
                let i = b.island; switch g.roll(7) {
                case 0: let at = 960 + Double(g.roll(500)); i.arrow = { at...(at + 24) }; check("箭头在 \(at)")
                case 1: i.arrow = { nil }; check("没有箭头")
                case 2: i.take([.none, .touch, .click, .system, .near][g.roll(5)]); check("右边归 \(i.yield.way) 管")
                case 3: i.menu(g.once(in: 2)); check("别人的菜单 \(i.yield.menu)")
                case 4: i.pop(g.once(in: 2)); check("图标的小窗口 \(i.yield.pop)")
                default: i.tap(voice: g.once(in: 3)); check("点双箭头")
                }
            default:
                guard p.floater.isShown else { continue }
                for _ in 0..<(1 + g.roll(3)) {
                    guard let d = b.floats.displays.randomElement(using: &g) else { break }
                    b.carry(p, to: Double(g.roll(Int(d.frame.width))), Double(g.roll(Int(d.frame.height))), on: d); check("拿着\(it)到\(d.id)")
                    switch g.roll(12) { case 0, 1: data("拿着时来数"); case 2: _ = b.floats.alert(alert()); check("拿着时来提醒"); case 3: b.turn([d.id]); check("拿着时\(d.id)全屏了"); case 4: b.plug(some()); check("拿着时插拔"); case 5: b.store.edit { $0.islandWidth = $0.islandWidth == .wide ? .small : .wide }; check("拿着时换宽窄"); default: break }
                }
                guard p.isHeld, let there = p.display else { b.isPressed = false; continue }
                // 正常松手，或者松手的消息丢了、等下一次刷新才知道。放在正全屏的屏上，一个字都不记
                let was = b.store.value, isHidden = b.floats.covered.contains(there.id); if g.once(in: 3) { b.isPressed = false; data("松开\(it)没听见") } else { b.letGo(p); check("松开\(it)") }
                let v = b.store.value; if isHidden ? v != was : (p.kind == .island ? v.islandSeats : v.ballSeats)[there.id] == nil { fail("放在\(there.id)，全屏 \(isHidden)，记得不对") }
            }
        }
        // 都关了、都走了以后，两边一定都回来
        let i = b.island; i.menu(false); i.pop(false); if i.yield.over { i.tap() }; b.away(); await wait { !i.yield.shy && !i.yield.out }; if i.yield.shy || i.yield.out || i.timers.contains(where: { $0.isOn && $0 !== i.hold }) { fail("让开了回不来 \(i.yield)") }
        /// 停到它身上点右键，菜单开着时再乱来几步
        func menu(_ p: Perch) {
            b.hover(p); check("停到\(name(p))"); let n = b.popped.count, home = b.mouse, frame = p.floater.display!.frame, timers = b.island.timers + b.ball.timers
            b.meanwhile = {
                // 鼠标去了菜单里，数照来：两个都不许动
                let was = (b.island.mode, b.ball.state); b.away(); b.feed.push(b.feed.now); if (b.island.mode, b.ball.state) != was { fail("菜单开着，岛 \(was.0) → \(b.island.mode)，球 \(was.1) → \(b.ball.state)") }; if !timers.allSatisfy(\.isHalted) { fail("菜单开着，计时还在走") }
                for _ in 0..<g.roll(4) { switch g.roll(8) { case 0, 1: data("菜单开着时来数"); case 2: _ = b.floats.alert(alert()); check("菜单开着时来提醒"); case 3: b.turn(Set(all.map(\.id).filter { _ in g.once(in: 3) })); check("菜单开着时有屏全屏了"); case 4: b.plug(some()); check("菜单开着时插拔"); case 5: b.floats.stop(); quiet(); b.floats.start(); check("菜单开着时停了再开"); case 6: b.hover(g.once(in: 2) ? b.island : b.ball); check("菜单开着时又停回来"); default: edit("菜单开着时换宽窄") { $0.islandWidth = $0.islandWidth == .wide ? .small : .wide } } }
            }
            b.click(p, g.once(in: 2) ? .right : .control); check("关了菜单"); guard b.popped.count == n + 1, let r = b.popped.last else { return fail("没弹菜单") }
            if !frame.contains(r) || r.insetBy(dx: -3.9, dy: -3.9).contains(home) { fail("菜单摆错了，指针 \(home) 菜单 \(r)") }; if b.floats.isMenuOpen || timers.contains(where: \.isHalted) { fail("关了菜单，计时还停着") }
            for q in [b.island, b.ball] as [Perch] where q.isOut && !q.hold.isOn && !q.floater.isNear(14) { fail("关了菜单，鼠标不在了，\(name(q))还开着") }
        }
        /// 停着时什么都不露
        func quiet() { if b.island.floater.isShown || b.ball.floater.isShown || b.floats.anchor != nil || !b.floats.frames.isEmpty || !b.feed.needs.isEmpty { fail("停了还露着") } }
    }
}
