import AppKit
import Fixture
import Testing
@testable import Core
@testable import Island
import Kit

private let notch = CGSize(width: 184, height: 32)
@MainActor private func wings(_ s: IslandStyle, wide: Bool = false, _ n: CGSize? = notch, _ change: (inout Plan) -> Void = { _ in }) -> Wings { var p = Plan(items: wide ? Settings().islandWide : Settings().islandSmall, wide: wide, edge: .top, notch: n, style: s, bar: 33); change(&p); return p.wings }

/// 岛贴着上边收着时，分在刘海两边的两截。宽窄对的是 docs/04 和定稿
@MainActor @Suite struct 两截怎么摆 {
    @Test func 三种样子多宽() {
        for (wide, notched, flat) in [(false, 356.0, 148.0), (true, 488, 282)] { let a = wings(.band, wide: wide), b = wings(.band, wide: wide, nil); #expect(2 * a.reach == notched && a.left.w == a.right.w && a.left.x == -a.right.end); #expect(b.left.w == flat && b.right.w == 0 && b.left.x == -flat / 2, "没有刘海，中间不留空") }
        let a = wings(.apart), b = wings(.apart, nil); #expect(a.left.w == 82 && a.right.w == 82 && a.right.x == 92 + 8 && a.left.end == -100, "离刘海 8 点"); #expect(b.left.w == 82 && b.right.w == 82 && b.end - b.left.x == 172 && b.right.x - b.left.end == 8, "并排两小块")
        // 图标上写着温度，所以跳过它
        for (wide, w) in [(false, 130.0), (true, 264)] { let c = wings(.bare, wide: wide) { $0.icon = [.temperature] }; #expect(c.left.w == 0 && c.right.w == w && c.right.x == 92 + 12 && !c.right.bits.contains(.item(.temperature)), "都在刘海右边 \(c.right)") }
        #expect(wings(.bare).right.bits == [.item(.temperature), .item(.network)], "图标关着，不跳")
    }
    /// 离左沿 48 点以内算到了跟前，到刘海为止；没有刘海时是一整条。让没让开都是这一片
    @Test func 左边那截跟前是从哪到哪() {
        for w in [wings(.band), wings(.band, wide: true), wings(.apart)] { #expect(w.front == w.left.x - 48 ... -92) }; #expect(wings(.bare).front == nil, "左边没有字")
        for s in [IslandStyle.band, .apart, .bare] { let w = wings(s, nil); #expect(w.front == w.left.x - 48 ... w.end, "\(s)") }
    }
    @Test func 图标上全都有了就照旧() { let c = wings(.bare) { $0.icon = Set(Item.allCases) }; #expect(c.right.bits == [.item(.temperature), .item(.network)]); #expect(wings(.band) { $0.icon = [.temperature] }.left.bits == [.item(.temperature)], "别的样子不跳") }
    @Test func 新版的小箭头跟在最后不占名额() {
        for s in [IslandStyle.band, .apart, .bare] { for n in [notch, nil] { let a = wings(s, n), b = wings(s, n) { $0.fresh = "1.2" }; #expect((b.left.bits + b.right.bits) == (a.left.bits + a.right.bits) + [.fresh], "\(s)") } }
        let one = wings(.band) { $0.items = [.cpu]; $0.fresh = "1.2" }; #expect(one.left.bits == [.item(.cpu), .fresh] && one.right.w == 0, "只有一样时在左边，跟着它")
    }
    /// 围着刘海时对半分，单数时左边多一样；自己定的不跳过图标上有的
    @Test func 自己定的分在两边() {
        func set(_ s: IslandStyle, _ k: [Rest.Kind], _ n: CGSize? = notch) -> Wings { wings(s, n) { $0.rests = k; $0.clock = hour(); $0.icon = [.temperature] } }; let k: [Rest.Kind] = [.time, .temperature, .gpu, .network]
        for s in [IslandStyle.band, .apart] { for (n, left) in [(1, 1), (2, 1), (3, 2), (4, 2)] { let w = set(s, k.prefix(n).map { $0 }); #expect(w.left.bits == k.prefix(left).map(Bit.item) && w.right.bits == k[left..<n].map(Bit.item), "\(s) \(n) 样") } }
        #expect(set(.bare, k).right.bits == k.map(Bit.item) && set(.bare, k).left.w == 0); #expect(set(.band, k, nil).left.bits == k.map(Bit.item) && set(.band, k, nil).right.w == 0)
    }
    /// 名字特别长、12 小时制、屏幕又小时才少放
    @Test func 屏幕小写不下就少放一样() {
        func lay(_ half: Double) -> Wings { wings(.bare, wide: true) { $0.rests = [.temperature, .network, .cpu, .time]; $0.clock = hour(farTown, .h12); $0.half = half } }
        let all = lay(.infinity), few = lay(400); #expect(all.reach > 400 && all.right.bits.count == 4 && few.reach <= 400 && few.right.bits == Array(all.right.bits.dropLast()))
    }
    /// 随便挑哪几样、哪种样子、有没有刘海：停在整点上，不压着刘海，两截不叠，鼠标认的地方盖得住字，展开不比它窄
    @Test func 随便怎么挑都摆得对() {
        for mask in 1..<(1 << 7) { let items = Set((0..<7).filter { mask >> $0 & 1 == 1 }.map { Rest.first[$0] }); for s in [IslandStyle.band, .apart, .bare] { for n in [notch, CGSize(width: 186, height: 32), nil] { for wide in [false, true] { for fresh in [nil, "1.0"] {
            var p = Plan(items: items, wide: wide, edge: .top, notch: n, style: s, fresh: fresh, bar: 24); if mask % 3 == 0 { p.clock = hour(farTown, .h12); p.rests = [[.time], [.cpu, .time], [.time, .disk, .network], [.battery, .memory, .time, .gpu]][mask / 3 % 4] }; let w = p.wings, what: Comment = "\(items.map(\.rawValue)) \(s) 刘海 \(n != nil) \(wide)"
            for x in [w.left.x, w.left.w, w.right.x, w.right.w] { #expect(x == x.rounded(), what) }; #expect(w.left.w >= 0 && w.right.w >= 0 && w.left.w + w.right.w > 40, what); #expect(Double(p.open.width) >= 2 * w.reach, what)
            if let n { #expect(w.left.w == 0 || w.left.end <= -Double(n.width) / 2, what); #expect(w.right.w == 0 || w.right.x >= Double(n.width) / 2, what) } else { #expect(w.left.end <= w.right.x || w.right.w == 0, what); #expect(abs(w.left.x + w.end) < 0.01, "正中间 \(items) \(s)") }
            for shy in [false, true] { for out in [false, true] {
                let on = w.seen(shy: shy, out: out), z = w.zone(on), q = w.skin(14, 16, on); for (one, isOn) in [(w.left, on.left), (w.right, on.right)] where one.w > 0 { #expect(z.contains { $0.minX <= one.x && $0.maxX >= one.end } == isOn || !isOn, what) }
                #expect(!z.isEmpty && z.allSatisfy { $0.minY == 0 && $0.width > 0 && $0.height > 0 }, what); #expect(q.w > 0 && q.h > 0 && q.y == 0, what); if n == nil { #expect(on.isEmpty == (shy || out), "没有刘海，要让就一起让") } else { #expect(on.left == (w.left.w > 0 && !shy) && on.right == (w.right.w > 0 && !out), what) }
                // 让开的那头，皮和底盘都缩到刘海后面
                if let n, s == .band { let half = Double(n.width) / 2; if !on.left { #expect(q.x - q.k >= -half, what) }; if !on.right { #expect(q.x + q.w + q.k <= half, what) } }
            } }
        } } } } }
    }

    /// 浅色：连成一条、围着刘海收着时一直是黑的，字也是照黑底的颜色；展开才变浅。只有字的，字跟着菜单栏
    @Test func 收着时的深浅() {
        for (style, dark, bar, want) in [(IslandStyle.band, false, false, Ink.island), (.band, true, false, .island), (.apart, false, true, .island(dark: false)), (.apart, true, false, .island(dark: true)), (.bare, false, true, .bare(dark: true)), (.bare, true, false, .bare(dark: false))] {
            var s = Settings(); s.islandTheme = dark ? .dark : .light; s.islandStyle = style; let ink = Ink.island(dark: s.isDark(\.islandTheme, system: !dark)), p = Plan(items: [.cpu], wide: false, edge: .top, notch: notch, style: style), f = WingsFace(p, ink: style == .bare ? .bare(dark: bar) : style == .band ? .island : ink); f.refresh(Fixture.idle.feed())
            #expect(runs(f).contains { $0.color == want.ink2 } , "\(style) 深\(dark)")
        }
    }
}

/// 岛跟着鼠标、菜单让路。菜单栏那一层是假的
extension 岛和球跟着变 {
    /// 鼠标到了内建屏顶上的这一点，从左上角算起
    private func go(_ b: Bench, _ x: Double, _ y: Double = 10) { b.mouse = CGPoint(x: x, y: 1117 - y); b.island.floater.onLook() }
    private func shown(_ b: Bench) -> [Bool] { let z = b.island.floater.zone!; return [z.contains { $0.minX < 771 }, z.contains { $0.maxX > 957 }] }

    /// 左边那截的左沿，得在它没让开的时候问
    private func edge(_ b: Bench) -> Double { let z = b.island.floater.zone!; return z.reduce(1e9) { min($0, Double($1.minX)) } }
    private func isStill(_ b: Bench) -> Bool { !b.island.timers.contains(where: \.isOn) }

    @Test func 左边的菜单到了跟前才让开走了再回来() async {
        let b = Bench(), x = edge(b); #expect(shown(b) == [true, true]); for far in [2, 300, x - 49] as [Double] { go(b, far); #expect(shown(b) == [true, true] && isStill(b), "\(far) 还远，一动不动") }
        go(b, x - 47); #expect(shown(b) == [false, true] && b.island.mode == .compact); for at in [x - 47, x - 1, x + 30, 770] as [Double] { go(b, at); await pause(600); #expect(shown(b) == [false, true] && b.island.mode == .compact, "\(at) 远近照原来的位置算") }
        for i in 0..<40 { go(b, x - (i % 2 == 0 ? 49 : 47)); #expect(shown(b) == [false, true], "在边上来回不闪"); await pause(5) }
        go(b, x - 60); #expect(shown(b) == [false, true], "离开半秒才回来"); await wait { shown(b) == [true, true] }; #expect(shown(b) == [true, true] && isStill(b), "还在菜单栏里，离远了就回来")
        // 收到面板那边看的位置，让不让开都一样
        let was = b.floats.anchor?.rect; go(b, x - 20); #expect(shown(b) == [false, true] && b.floats.anchor?.rect == was && was?.width == 186)
    }
    /// 鼠标动得快，中间那一段一下都没看到
    @Test func 从远处一下跳到左边那截里让开不展开() async {
        let b = Bench(), x = edge(b) + 40; go(b, 300); go(b, x); #expect(shown(b) == [false, true]); await pause(600); #expect(shown(b) == [false, true] && b.island.mode == .compact)
        // 从下面直接上来的、从右边横着过来的、在远处离开过菜单栏的，照旧展开
        for from in [[CGPoint(x: x, y: 300)], [CGPoint(x: 1200, y: 10)], [CGPoint(x: 300, y: 10), CGPoint(x: 300, y: 300), CGPoint(x: x, y: 60)]] {
            go(b, x, 600); await wait { shown(b) == [true, true] }; for p in from { go(b, p.x, p.y) }; go(b, x); #expect(shown(b) == [true, true], "\(from)"); await wait { b.island.mode == .open }; #expect(b.island.mode == .open, "\(from)")
        }
        // 自己展开着给人看的时候，鼠标一下跳进来，碰到的是展开的岛
        go(b, 300, 600); b.island.shrink(); await wait { shown(b) == [true, true] }; b.island.peek(); go(b, 300); go(b, x); #expect(b.island.mode == .open && !b.island.yield.shy)
    }
    @Test func 菜单开着时左边也只看鼠标远近() async {
        let b = Bench(), x = edge(b); go(b, 300); b.island.menu(true); go(b, 300, 200); await pause(700); #expect(shown(b) == [true, true] && !b.island.yield.canOpen, "开着的是远处的菜单")
        // 开着菜单横着滑到跟前，没人告诉它鼠标动了，它自己看得到
        b.mouse = CGPoint(x: x - 20, y: 1107); await wait { shown(b) == [false, true] }; #expect(shown(b) == [false, true]); go(b, 500, 300); await pause(700); #expect(shown(b) == [false, true], "菜单没关，先不回来")
        b.island.menu(false); await wait { shown(b) == [true, true] }; #expect(shown(b) == [true, true] && isStill(b))
    }
    @Test func 右边的图标照归谁管让() async {
        let b = Bench(); b.island.arrow = { 1040...1064 }; go(b, 1200); #expect(shown(b) == [true, true]); b.island.take(.touch); go(b, 1050); #expect(shown(b) == [true, false]); go(b, 1010); await pause(700); #expect(shown(b) == [true, false] && b.island.mode == .compact, "停在回来的图标上，岛不展开"); go(b, 300); await pause(700); #expect(shown(b) == [true, false], "去了左边远处，右边照旧让到离开菜单栏，左边不动"); go(b, 1010, 400); await wait { shown(b) == [true, true] }; #expect(shown(b) == [true, true])
        b.island.take(.near); go(b, 1200); #expect(shown(b) == [true, false]); b.island.pop(true); go(b, 1200, 200); await pause(700); #expect(shown(b) == [true, false], "图标的小窗口开着"); b.island.pop(false); await wait { shown(b) == [true, true] }; #expect(shown(b) == [true, true])
        b.island.take(.system); go(b, 1050); b.island.tap(); #expect(shown(b) == [false, true], "左边先让，右边等系统的箭头真的点开"); b.island.spread(true); #expect(shown(b) == [false, false]); go(b, 864); await pause(500); #expect(b.island.mode == .compact && shown(b) == [false, false], "刘海左边摆着图标，不去盖它们"); go(b, 1050); b.island.tap(); b.island.spread(false); #expect(shown(b) == [true, true]); go(b, 864); await wait { b.island.mode == .open }; #expect(b.island.mode == .open)
    }
    @Test func 沿着菜单栏横着来的停久一点才展开() async {
        let b = Bench(); func time(_ from: CGPoint) async -> Double { go(b, from.x, from.y); go(b, 864); let t = Date(); await wait { b.island.mode == .open }; let s = Date().timeIntervalSince(t); #expect(b.island.mode == .open); go(b, 864, 600); #expect(b.island.mode == .compact); await wait { shown(b) == [true, true] }; return s }
        let below = await time(CGPoint(x: 864, y: 200)), across = await time(CGPoint(x: 300, y: 10)); #expect(below >= 0.09 && across >= 0.28 && across > below, "从下面 \(below) 横着 \(across)")
    }
    @Test func 按着键路过不展开有菜单开着也不展开() async {
        let b = Bench(); b.isPressed = true; go(b, 864, 200); go(b, 864); await pause(250); #expect(b.island.mode == .compact); b.isPressed = false; b.island.menu(true); go(b, 864); await pause(250); #expect(b.island.mode == .compact && shown(b) == [true, true])
        b.island.menu(false); await wait { b.island.mode == .open }; #expect(b.island.mode == .open, "菜单关了，鼠标还停在岛上"); b.island.menu(true); #expect(b.island.mode == .compact, "展开着有菜单打开就收"); b.island.menu(false)
    }
    /// 提醒刚弹出来的九秒里不因为开菜单就收，免得没看见；数完了，菜单还开着就收，鼠标停在上面也收
    @Test func 提醒弹着时开菜单先不收() { let b = Bench(); #expect(b.floats.alert(Alert(.heat, since: Date())) && b.island.mode == .alert); go(b, 864, 60); b.island.menu(true); #expect(b.island.mode == .alert); b.island.hold.cancel(); b.island.look(); #expect(b.island.mode == .compact && b.island.alert == nil) }
    @Test func 自己弹的菜单不算别人的() { let b = Bench(); b.serve(); b.hover(b.island); b.meanwhile = { [unowned b] in b.island.menu(true); #expect(!b.island.yield.menu && self.shown(b) == [true, true]) }; b.click(b.island, .right); #expect(b.popped.count == 1); b.island.menu(false); #expect(shown(b) == [true, true]) }
    @Test func 拖走或者关掉就不让了() {
        let b = Bench(), x = edge(b) - 20; go(b, x); #expect(b.island.yield.shy); b.drag(b.island, to: 3, 400, on: Bench.inner); #expect(!b.island.yield.shy && b.island.floater.zone == nil && b.island.floater.middle == nil && b.island.floater.strip == 0 && b.island.front == nil); go(b, x); #expect(!b.island.yield.shy, "不贴着上边，菜单不归它让")
        b.drag(b.island, to: 864, 3, on: Bench.inner); go(b, x); #expect(b.island.yield.shy); b.store.edit { $0.islandOn = false }; #expect(!b.island.yield.shy && b.island.yield.due == nil)
    }
    @Test func 没有刘海的屏整条一起让留一道细线() async {
        let b = Bench(); let flat = Display(id: "外接", frame: Bench.outer.frame, field: Field(size: CGSize(width: 1920, height: 1080), notch: nil, menu: 24, dock: nil), screen: NSScreen.screens[0]); b.plug([flat]); let d = b.island.floater
        #expect(d.zone?.count == 1 && d.zone![0].midX == 960 && d.goal?.w == 148); func go(_ x: Double) { b.mouse = CGPoint(x: 1728 + x, y: 1117 - 10); d.onLook() }; for x in [300, 960 - 74 - 49] as [Double] { go(x); #expect(d.goal?.h == 30, "\(x) 还远") }
        for x in [960 - 74 - 47, 960, 960 + 73] as [Double] { go(x); await pause(600); #expect(d.goal?.h == 4 && d.zone![0].height == 4 && b.island.mode == .compact, "\(x) 整条原来占的地方都算") }; go(960 + 90); await wait { d.goal?.h == 30 }; #expect(d.goal?.h == 30, "从右边出去了"); go(300); go(960); await pause(500); #expect(d.goal?.h == 4 && b.island.mode == .compact, "一下跳到中间，让开，不展开"); b.away(); await wait { d.goal?.h == 30 }; #expect(d.goal?.h == 30)
    }
    /// 从别的边放到顶上，身子一路上都在窗口里，连边上那圈；停下以后窗口钉在正中间
    @Test func 放到顶上时一路都看得见() {
        let b = Bench(), f = b.island.floater, size = Bench.inner.field.size; b.drag(b.island, to: 864, 3, on: Bench.inner); let end = f.goal!
        for from in [Skin(w: 46, h: 116, r: 14, k: 16), Skin(w: 356, h: 404, r: 22, k: 26)] { for (x, y) in [(0.0, 300.0), (1728 - from.w, 700), (600, 1117 - from.h), (1728 - from.w, 0)] { for n in 0...50 {
            let t = Double(n) / 50; func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }; let s = Skin(x: mix(x, end.x), y: mix(y, end.y), w: mix(from.w, end.w), h: mix(from.h, end.h), r: 14, k: 16), o = f.place(s, middle: 864, in: size), all = CGRect(origin: o, size: Island.room)
            #expect(CGRect(origin: .zero, size: size).contains(all) && all.insetBy(dx: -0.5, dy: -0.5).contains(s.rect), "从 \(x) \(y) 走到 \(t)")
        } } }
        #expect(f.place(end, middle: 864, in: size).x == 352.0); let far = f.place(Skin(x: 100, y: 0, w: 46, h: 116, r: 14, k: 16), middle: nil, in: size).x; #expect(far == 0)
    }
    @Test func 换样子当场换正展开着就先收() async {
        let b = Bench(); b.hover(b.island); await wait { b.island.mode == .open }; b.store.edit { $0.islandStyle = .apart }; #expect(b.island.mode == .compact && b.island.floater.body!.wings != nil && b.island.floater.goal?.w == 178, "皮缩在刘海后面"); b.store.edit { $0.islandStyle = .bare; $0.iconOn = true; $0.icon = .temperature }; #expect(shown(b) == [false, true] && b.island.rests == [.cpu, .network])
        b.store.edit { $0.iconOn = false }; #expect(b.island.rests == [.temperature, .network], "图标关着，不跳")
    }
    /// 字重写以后，底下的皮常常一点没变（“两边各一块”和“只有字”的一模一样），字也要照样对着屏幕正中间，不能留在窗口的左头
    @Test(arguments: [true, false]) func 字重写以后还对着正中间(_ notched: Bool) {
        _ = NSApplication.shared; let was = NSApp.appearance; defer { NSApp.appearance = was }; NSApp.appearance = NSAppearance(named: .aqua)
        let flat = Display(id: "外接", frame: Bench.outer.frame, field: Field(size: Bench.outer.field.size, notch: nil, menu: 30, dock: nil), screen: NSScreen.screens[0])
        let b = Bench { $0.iconOn = true; $0.icon = .temperature; $0.islandSmall = [.temperature, .cpu, .gpu, .memory, .network] }; b.plug([notched ? Bench.inner : flat]); defer { b.floats.stop() }
        func see(_ what: String) { let w = b.island.floater.body?.wings; #expect(w != nil && abs(w!.frame.minX + w!.half - Island.room.width / 2) < 0.01 && w!.frame.minY == 0, "\(what)：偏了 \(w.map { $0.frame.minX + $0.half - Island.room.width / 2 } ?? .nan)") }
        let all = [IslandStyle.band, .apart, .bare]; see("刚打开")
        for a in all { for c in all where a != c { b.store.edit { $0.islandStyle = a }; see("到 \(a)"); b.store.edit { $0.islandStyle = c }; see("\(a) 换到 \(c)") } }
        for a in all {
            b.store.edit { $0.islandStyle = a }
            for i in [Settings.IconStyle.numbers, .cores, .memory, .speed, .four, .temperature] { b.store.edit { $0.icon = i }; see("\(a)，菜单栏图标换成 \(i)") }
            for on in [false, true] { b.store.edit { $0.iconOn = on }; see("\(a)，菜单栏图标开着 \(on)") }
            for i in [Settings.Item.network, .cpu, .temperature, .cpu, .network, .temperature] { b.store.edit { $0.islandSmall.formSymmetricDifference([i]) }; b.island.shrink(); see("\(a)，换了放哪几样 \(i)") }
            for t in [Theme.dark, .light, .follow] { b.store.edit { $0.theme = t }; see("\(a)，换主题 \(t)") }
            // 软件的主题定死了，只有菜单栏自己变深变浅
            b.store.edit { $0.theme = .light }; for n in [NSAppearance.Name.darkAqua, .aqua] { NSApp.appearance = NSAppearance(named: n); b.floats.settle(); see("\(a)，菜单栏换了深浅") }; b.store.edit { $0.theme = .follow }
            b.floats.panelFrame = CGRect(x: 1200, y: 400, width: 400, height: 675); see("\(a)，面板开了"); b.floats.panelFrame = nil; see("\(a)，面板关了")
            b.store.edit { $0.paused = true }; see("\(a)，暂停"); b.store.edit { $0.paused = false }; see("\(a)，接着采集")
            b.feed.fresh = .init(version: "9.9", build: "99", notes: "", bytes: 1); b.floats.settle(); see("\(a)，有新版"); b.feed.fresh = nil; b.floats.settle(); see("\(a)，没有新版")
        }
    }
    /// 小箭头只画一处：图标开着在图标上，关了在岛上，岛也关了在球上
    @Test func 有新版的小箭头只画一处() {
        func has(_ v: NSView?) -> Bool { v.map { $0 is Mark || $0.subviews.contains { has($0) } } ?? false }; let b = Bench { $0.iconOn = true }; b.feed.fresh = .init(version: "9.9", build: "99", notes: "", bytes: 1); #expect(!has(b.island.floater.body) && !has(b.ball.floater.body))
        b.store.edit { $0.iconOn = false }; #expect(has(b.island.floater.body) && !has(b.ball.floater.body)); b.store.edit { $0.islandOn = false }; #expect(has(b.ball.floater.body)); b.feed.fresh = nil; #expect(!has(b.ball.floater.body))
    }
}
