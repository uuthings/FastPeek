import AppKit
import Core
import Fixture
@testable import Island
import Kit
import Testing

extension Body {
    /// 这会儿画着的那块：贴着上边收着时是分在两边的字
    var now: Face? { wings ?? face }
}

/// 平时显示里的东京时间
private func tokyo(_ name: String = "某城") -> Rest { Rest(.time, town: .city(City("Asia/Tokyo", name: name))) }

/// 岛和球怎么跟着屏幕、设置、鼠标、面板变。屏幕列表是假的，不开窗口，动画直接到位
@MainActor @Suite(.serialized, .enabled(if: !NSScreen.screens.isEmpty)) struct 岛和球跟着变 {
    /// 一块带刘海的内建屏，右边接一块没有刘海、没有菜单栏的外接屏，和开发机一样
    final class Bench {
        let feed = Fixture.busy.feed(), store: SettingsStore, floats: Floats, box: Screens
        var opened: [Anchor] = [], shown: [Topic] = [], lifted: [Anchor.Kind] = [], mouse = CGPoint(x: -500, y: -500), isPressed = false
        final class Screens { var list: [Display], full: Set<String> = []; init(_ l: [Display]) { list = l } }
        static let inner = Display(id: "内建", frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), field: Field(size: CGSize(width: 1728, height: 1117), notch: CGRect(x: 771, y: 0, width: 186, height: 32), menu: 33, dock: .init(edge: .bottom, span: 220...1508, depth: 91)), screen: NSScreen.screens[0])
        static let outer = Display(id: "外接", frame: CGRect(x: 1728, y: 37, width: 1920, height: 1080), field: Field(size: CGSize(width: 1920, height: 1080), notch: nil, menu: 0, dock: nil), screen: NSScreen.screens[0])

        init(_ change: (inout Settings) -> Void = { _ in }) {
            _ = NSApplication.shared; var s = Settings(); s.islandOn = true; s.ballOn = true; s.islandScreens = []; s.ballScreens = []; change(&s); let box = Screens([Self.inner, Self.outer]); self.box = box
            store = SettingsStore(inMemory: s); floats = Floats(feed: feed, store: store, windowed: false, displays: { box.list }, full: { _ in box.full })
            floats.onOpen = { [unowned self] in opened.append($0) }; floats.onShow = { [unowned self] t, _ in shown.append(t) }; floats.onLift = { [unowned self] in lifted.append($0) }
            for p in [island, ball] as [Perch] { p.floater.mouse = { [weak self] in self?.mouse ?? .zero }; p.floater.isPressed = { [weak self] in self?.isPressed ?? false } }; floats.start()
        }
        var island: Island { floats.island }
        var ball: Ball { floats.ball }
        func plug(_ l: [Display]) { box.list = l; NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil) }
        /// 换桌面，换完这几块屏在全屏
        func turn(_ full: Set<String> = []) { box.full = full; NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil) }
        /// 拿到这块屏上的这一点，坐标从那块屏的左上角算起
        func carry(_ p: Perch, to x: Double, _ y: Double, on d: Display) { isPressed = true; p.floater.onCarry(CGPoint(x: d.frame.minX + x, y: d.frame.maxY - y)) }
        func letGo(_ p: Perch) { isPressed = false; p.floater.onDrop() }
        func drag(_ p: Perch, to x: Double, _ y: Double, on d: Display) { carry(p, to: x, y, on: d); letGo(p) }
        /// 鼠标停到它身上
        func hover(_ p: Perch) { guard let g = p.floater.goal, let d = p.floater.display else { return }; mouse = CGPoint(x: d.frame.minX + g.x + g.w / 2, y: d.frame.maxY - g.y - g.h / 2); p.floater.onLook() }
        func away() { mouse = CGPoint(x: -500, y: -500); for p in [island, ball] as [Perch] { p.floater.onLook() } }
        func whole(_ p: Perch) -> CGRect { p.floater.display!.global(p.floater.goal!.whole(p.floater.edge)) }

        /// 按下、挪动、松开，走的是画板自己接鼠标的那几个方法。control 是按着 ⌃ 的左键
        enum Button { case left, control, right }
        private func event(_ t: NSEvent.EventType, _ k: Button) -> NSEvent { .mouseEvent(with: t, location: .zero, modifierFlags: k == .control ? .control : [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        func press(_ p: Perch, _ k: Button = .left) { let v = p.floater.body!; if k == .right { v.rightMouseDown(with: event(.rightMouseDown, k)) } else { isPressed = true; v.mouseDown(with: event(.leftMouseDown, k)) } }
        func move(_ p: Perch, _ x: Double, _ y: Double) { mouse.x += x; mouse.y += y; if isPressed { p.floater.body!.mouseDragged(with: event(.leftMouseDragged, .left)) } }
        func release(_ p: Perch, _ k: Button = .left) { let v = p.floater.body!; if k == .right { v.rightMouseUp(with: event(.rightMouseUp, k)) } else { isPressed = false; v.mouseUp(with: event(.leftMouseUp, k)) } }
        func click(_ p: Perch, _ k: Button = .left) { press(p, k); release(p, k) }

        /// 弹过的菜单各占着哪儿；菜单开着时做什么，做完就算关了
        var popped: [CGRect] = [], meanwhile: () -> Void = {}
        /// 给一份假菜单，几行和图标上的一样。真弹出来会停在那儿等人点
        func serve() {
            floats.menu = { let m = NSMenu(); for t in ["进程…", "历史…", "设置…", "登录时打开", "退出 FastPeek"] { m.addItem(withTitle: t, action: nil, keyEquivalent: "") }; return m }
            floats.popUp = { [unowned self] m, at in popped.append(CGRect(x: at.x, y: at.y + 5 - m.size.height, width: m.size.width, height: m.size.height)); meanwhile() }
        }
    }
    func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
    /// 等到成了为止，最多五秒，而且至少看过一百遍。机器忙时计时会晚到；主线程还会被别的测试一占好几秒，只看几点的话，一醒来就算超时了
    func wait(_ ok: () -> Bool) async { let end = Date() + 5; var n = 0; while !ok(), n < 100 || Date() < end { n += 1; await pause(15) } }

    @Test func 一开始岛围着刘海球在左边() {
        let b = Bench(), g = b.island.floater.goal!
        #expect(b.island.floater.edge == .top && g.y == 0 && g.h == 32); #expect(g.x < 771 && g.x + g.w > 957 && abs(g.x + g.w / 2 - 864) <= 0.5, "刘海两边一样宽")
        #expect(b.ball.floater.edge == .left && b.ball.floater.goal!.x == 0); #expect(b.island.floater.display?.id == "内建")
    }
    @Test func 拔掉外接屏回内建插回来回原位() {
        let b = Bench(); b.drag(b.island, to: 1900, 300, on: Bench.outer); let there = b.whole(b.island)
        #expect(b.island.floater.display?.id == "外接" && b.island.floater.edge == .right)
        b.plug([Bench.inner]); #expect(b.island.floater.display?.id == "内建" && b.island.floater.edge == .top, "回到内建屏它自己的位置")
        b.plug([Bench.inner, Bench.outer]); #expect(b.whole(b.island) == there)
        // 拔掉以后在内建屏上挪过，插回来还是回外接屏，内建屏的新位置也记着
        b.plug([Bench.inner]); b.drag(b.island, to: 5, 500, on: Bench.inner); b.plug([Bench.outer, Bench.inner]); #expect(b.whole(b.island) == there)
        #expect(b.store.value.islandSeats["内建"]?.edge == .left)
    }
    @Test func 没插外接屏时挪了不影响它() {
        let b = Bench(); b.drag(b.ball, to: 1000, 1075, on: Bench.outer); #expect(b.ball.floater.edge == .bottom && b.ball.floater.display?.id == "外接")
        b.plug([]); #expect(!b.ball.floater.isShown, "一块屏都没有时收起来"); b.plug([Bench.inner, Bench.outer]); #expect(b.ball.floater.display?.id == "外接")
    }
    @Test func 拖到刘海边上就围着它() {
        let b = Bench(); b.drag(b.island, to: 3, 400, on: Bench.inner); #expect(b.island.floater.edge == .left)
        b.drag(b.island, to: 300, 4, on: Bench.inner); #expect(b.store.value.islandSeats["内建"] == .init(.top, 0.5)); #expect(abs(b.whole(b.island).midX - 864) <= 0.5)
        b.drag(b.island, to: 300, 4, on: Bench.outer); #expect(abs(b.whole(b.island).midX - 2688) <= 1, "没有刘海的屏，贴着上边也在正中间"); #expect(b.lifted == [.island, .island, .island])
    }
    @Test func 拖着时先收成一条鼠标到哪跟到哪() {
        let b = Bench(); b.island.floater.onCarry(CGPoint(x: 900, y: 500)); #expect(b.island.isHeld && b.island.mode == .compact)
        b.island.floater.onCarry(CGPoint(x: 1700, y: 600)); #expect(b.island.floater.edge == .right && b.island.floater.goal!.w == 46, "靠近右边就竖过来"); #expect(b.store.value.islandSeats.isEmpty, "没松手不记")
        b.island.floater.onDrop(); #expect(b.store.value.islandSeats["内建"]?.edge == .right && !b.island.isHeld)
    }
    @Test func 停一下才展开移开就收() async {
        let b = Bench(); b.hover(b.island); #expect(b.island.mode == .compact); await pause(40); b.away(); await pause(160); #expect(b.island.mode == .compact, "只是路过")
        b.hover(b.island); await wait { b.island.mode == .open }; #expect(b.island.mode == .open); b.away(); #expect(b.island.mode == .compact)
    }
    @Test func 点了告诉外面() {
        let b = Bench(); b.island.floater.onPress(); b.ball.floater.onPress(); #expect(b.opened.map(\.kind) == [.island, .ball])
        let r = b.opened[0].rect; #expect(b.opened[0].edge == .top && r.midX == 864 && r.width == 186 && r.maxY == 1117 && r.height == 32, "贴着上边时面板挨着刘海，两边的字不算")
    }
    /// 菜单栏图标关掉以后，快捷键和系统通知打开的面板靠着它，要和点了那个一样
    @Test func 面板能靠着看得见的那个() async {
        let b = Bench(); func at(_ p: Perch) -> Bool { p.floater.onPress(); let a = b.floats.anchor, o = b.opened.last!; return a?.kind == o.kind && a?.rect == o.rect && a?.edge == o.edge && a?.screen === o.screen }
        #expect(b.floats.anchor?.kind == .island && at(b.island), "两个都在，给岛"); b.hover(b.island); await wait { b.island.mode == .open }; #expect(b.island.mode == .open && at(b.island), "展开着也照收起时的身子算")
        b.away(); b.floats.panelFrame = CGRect(x: 664, y: 500, width: 400, height: 617); #expect(at(b.island), "被面板盖住了还是它，再按一次才收得起来"); b.floats.panelFrame = nil
        b.drag(b.island, to: 1900, 300, on: Bench.outer); #expect(b.floats.anchor?.edge == .right && at(b.island)); b.turn(["外接"]); #expect(b.floats.anchor?.kind == .ball && at(b.ball), "岛那块屏全屏了，给球")
        b.turn(["内建", "外接"]); #expect(b.floats.anchor == nil, "都藏起来了"); b.turn(); #expect(b.floats.anchor?.kind == .island)
        b.store.edit { $0.islandOn = false }; #expect(b.floats.anchor?.kind == .ball && at(b.ball)); b.store.edit { $0.ballOn = false }; #expect(b.floats.anchor == nil, "都没开")
        b.store.edit { $0.islandOn = true }; #expect(b.floats.anchor?.kind == .island); b.floats.stop(); #expect(b.floats.anchor == nil); b.floats.start(); #expect(b.floats.anchor?.kind == .island)
    }
    @Test func 会盖住面板就不展开() async {
        let b = Bench(); b.floats.panelFrame = CGRect(x: 664, y: 500, width: 400, height: 577); b.hover(b.island); await pause(180); #expect(b.island.mode == .compact)
        b.floats.panelFrame = nil; b.hover(b.island); await wait { b.island.mode == .open }; #expect(b.island.mode == .open)
        b.floats.panelFrame = CGRect(x: 664, y: 500, width: 400, height: 577); #expect(b.island.mode == .compact, "开着时面板来了，收回去")
        b.floats.panelFrame = CGRect(x: 62, y: 200, width: 400, height: 500); b.hover(b.ball); #expect(b.ball.state == .rest)
        b.floats.panelFrame = nil; b.hover(b.ball); #expect(b.ball.state == .near); b.away(); #expect(b.ball.state == .rest)
    }
    /// 面板开着时点岛上的“全看”、多放了一样、改了分辨率，展开着的都会变大、挪地方
    @Test func 展开着时变大了会盖住面板就收() async {
        let b = Bench(); b.hover(b.island); await wait { b.island.mode == .open }; #expect(b.island.mode == .open)
        func panel(beside p: Perch) -> CGRect { let r = b.whole(p); return CGRect(x: r.maxX + 4, y: r.midY - 300, width: 400, height: 280) }          // 只差一点没碰到
        let a = panel(beside: b.island); b.floats.panelFrame = a; #expect(b.island.mode == .open, "碰不到就开着"); b.store.edit { $0.islandWidth = .wide }; #expect(b.island.mode == .compact && !b.whole(b.island).intersects(a), "点了全看")
        b.floats.panelFrame = nil; b.hover(b.ball); #expect(b.ball.state == .near); var c = panel(beside: b.ball); c.origin.y += 150; b.floats.panelFrame = c; #expect(b.ball.state == .near)
        b.store.edit { $0.paused = true }; #expect(b.ball.state == .rest && !b.whole(b.ball).intersects(c), "暂停时多一格"); b.store.edit { $0.paused = false }
        b.floats.panelFrame = nil; b.away(); b.hover(b.island); await wait { b.island.mode == .open }; #expect(b.island.mode == .open); let d = CGRect(x: 100, y: 500, width: 300, height: 570); b.floats.panelFrame = d; #expect(b.island.mode == .open)
        let small = Field(size: CGSize(width: 1280, height: 1117), notch: CGRect(x: 547, y: 0, width: 186, height: 32), menu: 33); b.plug([Display(id: "内建", frame: CGRect(x: 0, y: 0, width: 1280, height: 1117), field: small, screen: NSScreen.screens[0])])
        #expect(b.island.mode == .compact && !b.whole(b.island).intersects(d), "改了分辨率")
    }
    @Test func 给面板让位的只有两侧的() {
        let b = Bench(); #expect(b.floats.frames == [b.whole(b.ball)]); b.drag(b.island, to: 1700, 300, on: Bench.inner); #expect(b.floats.frames.count == 2)
        b.floats.stop(); #expect(b.floats.frames.isEmpty && !b.island.floater.isShown)
    }
    @Test func 提醒先找岛再找球都没有就交给外面() {
        let hot = Alert(.heat, since: Date()), b = Bench(); #expect(b.floats.alert(hot) && b.island.mode == .alert && b.ball.state == .rest)
        b.island.floater.onPress(); #expect(b.shown == [.temperature] && b.island.mode == .compact && b.opened.isEmpty)
        b.floats.panelFrame = CGRect(x: 664, y: 500, width: 400, height: 577); #expect(b.floats.alert(hot) && b.ball.state == .alert, "岛那儿开着面板，用球")
        b.floats.panelFrame = nil; b.store.edit { $0.islandOn = false }; #expect(b.floats.alert(hot) && b.ball.state == .alert)
        b.store.edit { $0.ballOn = false }; #expect(!b.floats.alert(hot)); b.floats.stop(); #expect(!b.floats.alert(hot))
    }
    @Test func 哪块屏全屏就收起哪块屏上的() {
        let b = Bench(); b.drag(b.ball, to: 5, 500, on: Bench.outer); let i = b.whole(b.island), o = b.whole(b.ball), hot = Alert(.heat, since: Date())
        b.turn(["内建"]); #expect(!b.island.floater.isShown && b.ball.floater.isShown && b.floats.frames == [o]); #expect(b.floats.alert(hot) && b.ball.state == .alert, "岛收着，用球")
        b.turn(["内建", "外接"]); #expect(!b.ball.floater.isShown && !b.floats.alert(hot), "都收着，交给外面"); b.turn(["外接"]); #expect(b.island.floater.isShown && b.island.mode == .compact && !b.ball.floater.isShown)
        b.turn(); #expect(b.whole(b.island) == i && b.whole(b.ball) == o, "回来还在原处")
    }
    /// 岛和球在那儿本来就藏着。记下来再藏掉的话，刚放下去的东西当场不见，会以为丢了
    @Test func 拖进正全屏的屏松手弹回原来的地方() {
        for kind in [Anchor.Kind.island, .ball] {
            let b = Bench(), p: Perch = kind == .island ? b.island : b.ball, home = b.whole(p); func isInHand(on d: String) -> Bool { p.isHeld && p.floater.isShown && p.floater.body != nil && p.floater.display?.id == d }
            b.turn(["外接"]); b.carry(p, to: 960, 500, on: Bench.outer); #expect(isInHand(on: "外接"), "拿在手里一直画着")
            b.feed.push(b.feed.now); b.store.edit { $0.fahrenheit = true }; b.turn(["外接"]); #expect(isInHand(on: "外接"), "来了数、改了设置、换了桌面都不掉")
            b.carry(p, to: 900, 500, on: Bench.inner); #expect(isInHand(on: "内建") && b.lifted == [kind], "从那块屏上路过也不掉"); b.carry(p, to: 1900, 300, on: Bench.outer); b.letGo(p)
            #expect(!p.isHeld && p.floater.isShown && p.floater.display?.id == "内建" && b.whole(p) == home); #expect(b.store.value.islandSeats.isEmpty && b.store.value.ballSeats.isEmpty && b.store.value.islandScreens.isEmpty && b.store.value.ballScreens.isEmpty, "不记")
            b.turn(); #expect(b.whole(p) == home, "那边退出全屏了，也不自己过去"); b.drag(p, to: 1900, 300, on: Bench.outer); #expect(p.floater.display?.id == "外接" && p.floater.edge == .right, "这时再拖就放得下")
            // 拿着时原来那块屏进了全屏：手里的还在，松手才跟着藏起来
            b.carry(p, to: 960, 500, on: Bench.outer); b.turn(["外接"]); #expect(isInHand(on: "外接")); b.letGo(p); #expect(!p.floater.isShown); b.turn(); #expect(p.floater.isShown && p.floater.edge == .right)
        }
    }
    @Test func 全屏时也露着的照样拖得进去() {
        let b = Bench { $0.hideInFullScreen = false }; b.turn(["外接"]); for p in [b.island, b.ball] as [Perch] { b.drag(p, to: 1900, 300, on: Bench.outer); #expect(p.floater.isShown && p.floater.display?.id == "外接") }
        #expect(b.store.value.islandSeats["外接"]?.edge == .right && b.store.value.ballSeats["外接"]?.edge == .right)
    }
    @Test func 设成全屏时也露着就不收() {
        let b = Bench { $0.hideInFullScreen = false }; b.turn(["内建"]); #expect(b.island.floater.isShown && b.ball.floater.isShown)
        b.store.edit { $0.hideInFullScreen = true }; #expect(!b.island.floater.isShown && !b.ball.floater.isShown); b.store.edit { $0.hideInFullScreen = false }; #expect(b.island.floater.isShown && b.ball.floater.isShown)
    }
    @Test func 开起来时正在全屏就等着() {
        let b = Bench(); b.floats.stop(); b.box.full = ["内建"]; b.floats.start(); #expect(!b.island.floater.isShown); b.turn(); #expect(b.island.floater.isShown)
    }
    /// 系统给的格式：一块屏一份，现在的桌面是第 4 种就是全屏
    @Test func 从系统给的里读出哪块屏全屏() {
        func one(_ id: String, _ type: Int?) -> [String: Any] { ["Display Identifier": id, "Spaces": [["type": 4]], "Current Space": type.map { ["type": $0] } ?? [:]] }
        #expect(Shelf.full([one("甲", 0), one("乙", 4)], ["甲", "乙"]) == ["乙"]); #expect(Shelf.full([one("甲", 0), one("乙", nil)], ["甲", "乙"]).isEmpty, "别的桌面全屏、现在这个不是，不算")
        #expect(Shelf.full([one("Main", 4)], ["甲", "乙"]) == ["甲", "乙"], "显示器共用空间时，一块全屏别的都黑着"); #expect(Shelf.full([one("Main", 4), one("乙", 0)], ["甲", "乙"]) == ["甲"], "主屏不写编号")
        #expect(Shelf.full([], ["甲"]).isEmpty && Shelf.full([one("甲", 4)], []).isEmpty)
    }
    @Test func 点了球上的提醒去看那一样() {
        let b = Bench { $0.islandOn = false }; b.floats.alert(Alert(.heat, since: Date())); b.ball.floater.onPress(); #expect(b.shown == [.temperature] && b.opened.isEmpty && b.ball.state == .rest)
        b.ball.floater.onPress(); #expect(b.opened.map(\.kind) == [.ball], "看过了，再点就是开面板")
    }
    /// 贴两侧时提醒宽 250，展开宽 220：面板在两者中间时，能展开，弹不了提醒
    @Test func 提醒比展开还宽时照提醒的宽窄让面板() async {
        let b = Bench { $0.ballOn = false }; b.drag(b.island, to: 3, 500, on: Bench.inner); b.floats.panelFrame = CGRect(x: 235, y: 400, width: 400, height: 500)
        #expect(!b.floats.alert(Alert(.heat, since: Date())) && b.island.mode == .compact); b.hover(b.island); await wait { b.island.mode == .open }; #expect(b.island.mode == .open)
    }
    @Test func 读屏软件念平时显示的几样() {
        let b = Bench { $0.islandRest = [Rest(.memory), Rest(.network), tokyo()]; $0.ballRest = tokyo("名字特别特别长的一个城市"); $0.hours = .h12 }; b.feed.turn(to: Date(timeIntervalSince1970: 1_798_000_015)); let n = b.feed.now
        #expect(b.island.floater.say() == [L("内存") + " " + n[.memory].text, L("下载") + " " + n[.down].text, "某城 下午 1:26"].joined(separator: L("，")), "念的是一整句，上午、下午在前头")
        let ball = b.ball.floater.say(); #expect(ball.contains(" 下午 1:26") && ball.hasSuffix(Topic.memory.name + " " + n[.memory].text))
    }
    /// 真程序里先换好语言和单位，再轮到这里
    @Test func 换语言和单位马上重写() {
        func texts(_ v: NSView) -> [CGFloat] { (v.layer?.sublayers ?? []).compactMap { ($0 as? TextLine)?.width } + v.subviews.flatMap(texts) }
        defer { Tongue.use(.zh); Units.bits = false }; Tongue.use(.zh)
        let b = Bench { $0.language = .zh; $0.islandRest = [Rest(.network), Rest(.time, town: .city(City("Asia/Tokyo")))]; $0.homeCity = City("Asia/Tokyo") }; func isle() -> Box? { b.island.floater.body!.wings }
        let old = isle(), ball = b.ball.floater.body!.face; #expect(b.floats.clocks.island?.name == "东京")
        Tongue.use(.en); b.store.edit { $0.language = .en }
        #expect(b.floats.clocks.island?.name == "Tokyo" && b.floats.clocks.home?.name == "Tokyo" && isle() !== old && b.ball.floater.body!.face !== ball)
        let face = isle()!, was = texts(face); Units.bits = true; b.store.edit { $0.bits = true }
        #expect(isle() === face && texts(face) != was, "只换单位不用重搭，字当场就变")
        // 外面换好语言，停了再开，也全照新的写
        b.floats.stop(); Tongue.use(.zh); b.floats.start(); #expect(b.floats.clocks.island?.name == "东京" && isle() !== face)
    }
    /// 用到的颜色里有没有这几种。照视图往下找：没开窗口时，子视图的图层还没挂上来
    private func uses(_ list: [CGColor], _ v: NSView) -> Bool {
        func own(_ l: CALayer) -> [CGColor] { [l.backgroundColor, (l as? CAShapeLayer)?.strokeColor, (l as? CAShapeLayer)?.fillColor].compactMap { $0 } + (l.sublayers ?? []).filter { !($0.delegate is NSView) }.flatMap(own) }
        func all(_ v: NSView) -> [CGColor] { (v.layer.map(own) ?? []) + v.subviews.flatMap(all) }
        return (all(v) + runs(v).map(\.color)).contains { c in list.contains { CFEqual($0, c) } }
    }
    @Test func 暂停时灰着写已暂停恢复就变回来() async {
        let b = Bench { $0.islandRest = [Rest(.temperature), tokyo()] }, all = [b.island, b.ball] as [Perch], lit = [Ink.island.ink, Ink.light.ink, Ink.dark.ink]
        let hot = [Ink.island, .light, .dark].flatMap { [$0.warn, $0.hot, $0.warnFill, $0.hotFill] }; func words(_ p: Perch) -> [String] { runs(p.floater.body!).map(\.text) }
        for p in all { #expect(uses(hot, p.floater.body!), "一百多度，平时是红的") }; b.store.edit { $0.paused = true }
        for p in all { #expect(!uses(hot, p.floater.body!)); #expect(words(p).contains(b.feed.now[.temperature].number), "数还在"); #expect(p.floater.say().hasPrefix(L("已暂停"))) }
        #expect(!uses(lit, b.ball.floater.body!) && uses(lit, b.island.floater.body!), "岛收起时只有时间亮着")
        b.hover(b.island); await wait { b.island.mode == .open }; #expect(b.island.mode == .open); #expect(words(b.island).contains(L("已暂停")) && words(b.island).contains(Format.clock(b.feed.now.time)) && !uses(hot, b.island.floater.body!))
        b.hover(b.ball); #expect(b.ball.state == .near && words(b.ball).contains(L("已暂停")) && !uses(hot, b.ball.floater.body!)); b.ball.floater.onPress(); #expect(b.opened.map(\.kind) == [.ball], "照样点得动")
        b.store.edit { $0.paused = false }; b.hover(b.ball); for p in all { #expect(uses(hot, p.floater.body!) && !words(p).contains(L("已暂停"))) }
    }
    /// 暂停时没有新的数，常驻程序每分钟拨一次钟。岛、球、展开后的主时区都照走，大小、别的数和字摆在哪都不动
    @Test func 暂停时只有钟在走() async {
        let b = Bench { $0.islandRest = [Rest(.temperature), tokyo()]; $0.ballRest = tokyo(); $0.homeCity = City("Asia/Tokyo"); $0.hours = .h24; $0.paused = true }, was = b.feed.now.time; b.hover(b.ball)
        func words(_ p: Perch) -> [String] { runs(p.floater.body!).map(\.text) }
        func lines(_ v: NSView) -> [String] { (v.layer?.sublayers ?? []).compactMap { $0 as? TextLine }.map { "\($0.frame.origin) \($0.width)" } + v.subviews.flatMap { ["\($0.frame)"] + lines($0) } }
        let c = b.floats.clocks.island!, start = Date(timeIntervalSince1970: 1_798_000_000); b.feed.turn(to: start); let all = [b.island, b.ball] as [Perch]; var others = 0
        for p in all { #expect(words(p).contains("13:26") && p.floater.say().contains("某城 13:26")); p.floater.body!.now!.live { _ in others += 1 } }; others = 0
        for n in 1...12 {
            let t = start.addingTimeInterval(Double(n) * 60), now = all.map { p in (p.floater.goal!, lines(p.floater.body!)) }; b.feed.turn(to: t)
            for (p, (goal, at)) in zip(all, now) { #expect(words(p).contains(c.amount(t).number) && p.floater.say().contains(c.amount(t).number)); #expect(p.floater.goal! == goal && lines(p.floater.body!) == at, "第 \(n) 分") }
        }
        #expect(others == 0 && b.feed.now.time == was, "别的不用重写")
        // 过了半夜，几点停的说不清是哪天，改写日期
        b.feed.turn(to: was); #expect(b.floats.halt?.at == Format.clock(was)); b.feed.turn(to: was.addingTimeInterval(86400)); #expect(b.floats.halt?.at == Format.date(was) && words(b.ball).contains(Format.date(was)))
        // 展开着的主时区也一样。测试里没有真的换过时区，所以照现在的写
        b.away(); b.hover(b.island); await wait { b.island.mode == .open }; let home = b.floats.clocks.home!; #expect(b.island.mode == .open && home.name == "东京")
        for n in [0.0, 1] { let t = start.addingTimeInterval(n * 60); b.feed.turn(to: t); #expect(words(b.island).contains(home.amount(t).number) && words(b.island).contains("东京")) }
        b.store.edit { $0.homeCity = nil }; #expect(!words(b.island).contains("东京") && b.island.floater.body!.face!.hour == nil)
    }
    /// 开了“显示秒”，采集每个整秒拨一次钟。岛和球不写秒
    @Test func 显示秒不管岛和球() {
        let b = Bench { $0.islandRest = [tokyo()]; $0.ballRest = tokyo(); $0.hours = .h24; $0.clockSeconds = true }; b.feed.turn(to: Date(timeIntervalSince1970: 1_798_000_015)); for p in [b.island, b.ball] as [Perch] { #expect(runs(p.floater.body!).map(\.text).contains("13:26")) }
    }
    /// 设置里换一样，当场换；不亮着的那种宽窄换了，岛不动
    @Test func 换了平时显示哪几样当场换() {
        let b = Bench(); #expect(b.island.rests == [.temperature, .network] && b.ball.rests == [.temperature, .cpu, .gpu, .memory]); let face = b.island.floater.body!.wings; b.store.edit { $0.islandRestWide = [Rest(.disk)] }; #expect(b.island.floater.body!.wings === face)
        b.store.edit { $0.islandRest = [Rest(.disk), Rest(.time), Rest(.cpu)]; $0.ballRest = Rest(.gpu) }; #expect(b.island.rests == [.disk, .time, .cpu] && b.ball.rests == [.gpu, .cpu, .memory, .temperature])
        b.store.edit { $0.off = [.disk, .gpu, .temperature] }; #expect(b.island.rests == [.time, .cpu] && b.ball.rests == [.cpu, .memory], "关掉的跳过"); b.store.edit { $0.islandRest = [Rest(.disk)] }; #expect(b.island.rests == [.cpu, .network], "都关了就回到自动")
        b.store.edit { $0.off = []; $0.islandRest = [Rest(.battery), Rest(.cpu)]; $0.ballRest = Rest(.battery) }; #expect(b.island.rests == [.battery, .cpu] && b.ball.rests.first == .battery); b.feed.machine.hasBattery = false; b.floats.settle(); #expect(b.island.rests == [.cpu] && b.ball.rests.first == .temperature, "这台电脑没有电池")
    }
    /// 网速、时间没有百分比，不画弧；弹过热提醒时一直写温度，弧也回来
    @Test func 球放别的时弧和提醒() {
        for k in Rest.Kind.allCases {
            let b = Bench { $0.islandOn = false; $0.ballRest = Rest(k) }, v = b.ball.floater.body!; #expect(v.topic == (k == .network ? nil : k.topic), "\(k)")
            #expect(b.floats.alert(Alert(.heat, since: Date())) && v.topic == .temperature && runs(v).contains { $0.text == b.feed.now[.temperature].number }, "\(k)")
        }
    }
    /// 平时每秒看一眼，暂停了没有这一下，要自己看
    @Test func 暂停时鼠标悄悄走了也会收() async {
        let b = Bench { $0.paused = true }; b.hover(b.island); await wait { b.island.mode == .open }; #expect(b.island.mode == .open); b.island.floater.mouse = { CGPoint(x: 900, y: 300) }; #expect(b.island.mode == .open)
        b.carry(b.ball, to: 1900, 300, on: Bench.outer); b.isPressed = false; await wait { b.island.mode == .compact && !b.ball.isHeld }; #expect(b.island.mode == .compact); #expect(!b.ball.isHeld, "松手的消息丢了，也是这时候放下")
    }
    /// 拖着时锁屏、换用户、来电话，松手的消息会丢
    @Test func 松手的消息丢了也放得下() {
        let b = Bench(); b.carry(b.island, to: 1900, 300, on: Bench.outer); b.feed.push(b.feed.now); #expect(b.island.isHeld, "还按着")
        b.isPressed = false; b.feed.push(b.feed.now); #expect(!b.island.isHeld && b.island.floater.isShown && b.island.floater.edge == .right && b.store.value.islandSeats["外接"]?.edge == .right, "放在丢了消息的那个地方")
        let at = b.whole(b.island); b.island.floater.onDrop(); #expect(b.whole(b.island) == at, "消息晚到了也不再算一次")
        // 锁着屏没有新的数，亮回来补的那一下就放
        b.carry(b.ball, to: 5, 300, on: Bench.outer); b.feed.dark = true; b.isPressed = false; b.feed.push(b.feed.now); #expect(b.ball.isHeld); b.feed.dark = false; #expect(!b.ball.isHeld && b.ball.floater.edge == .left && b.ball.floater.display?.id == "外接")
        // 鼠标一动也看得出来，不用等下一次刷新
        b.carry(b.ball, to: 5, 700, on: Bench.inner); b.ball.floater.onLook(); #expect(b.ball.isHeld); b.isPressed = false; b.ball.floater.onLook(); #expect(!b.ball.isHeld && b.ball.floater.display?.id == "内建")
    }
    @Test func 停了再开每次来数只写一遍() {
        let b = Bench { $0.islandRest = [Rest(.temperature), tokyo()] }; for _ in 0..<3 { b.floats.stop(); b.floats.start() }; var all = 0, clock = 0
        let f = b.island.floater.body!.now!; f.live { _ in all += 1 }; f.hour!.live { _ in clock += 1 }; (all, clock) = (0, 0); b.feed.push(b.feed.now); #expect(all == 1 && clock == 1); b.feed.push(b.feed.procs); #expect(all == 2)
        clock = 0; b.feed.turn(to: b.feed.now.time.addingTimeInterval(60)); #expect(clock == 1)
        // 停着时来了数，一样都不做；拿着时停了，再开还在原来的地方
        var looked = 0; b.carry(b.ball, to: 1900, 300, on: Bench.outer); b.floats.stop(); for p in [b.island, b.ball] as [Perch] { p.floater.isPressed = { looked += 1; return false }; p.floater.mouse = { looked += 1; return .zero } }
        b.feed.push(b.feed.now); b.feed.push(b.feed.procs); b.feed.turn(to: b.feed.now.time); #expect(looked == 0 && !b.ball.floater.isShown); b.floats.start(); #expect(!b.ball.isHeld && b.ball.floater.isShown && b.ball.floater.display?.id == "内建" && b.store.value.ballSeats.isEmpty)
    }
    @Test func 一打开就停着没有数也不写几点() {
        var s = Settings(); let f = Feed(); #expect(Halt(s, f) == nil); s.paused = true; #expect(Halt(s, f)?.at == ""); #expect(Halt("").spoken == L("已暂停") && Halt("").width < Halt("9:05").width)
        f.push(Fixture.idle.snapshot); #expect(Halt(s, f)?.at == Format.clock(f.now.time))
    }
    @Test func 换宽窄自己展开给人看() {
        let b = Bench(); b.store.edit { $0.islandWidth = .wide }; #expect(b.island.mode == .open && b.island.floater.goal!.w > 700)
        b.store.edit { $0.islandForm.radius = 10 }; #expect(b.island.floater.goal!.r == 10); b.store.edit { $0.ballForm.base = 0 }; #expect(b.ball.floater.goal!.k == 0)
    }
    /// 盖在上面给读屏软件按的那块不能把点击截走
    @Test func 按钮点得到别处算点它自己() {
        let b = Bench(); b.store.edit { $0.islandWidth = .wide }; let stage = b.island.floater.body!, box = NSView(frame: stage.frame); box.addSubview(stage)
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        let keys = all(stage).compactMap { $0 as? Press }; #expect(!keys.isEmpty)
        for k in keys { #expect(box.hitTest(k.convert(NSPoint(x: k.bounds.midX, y: k.bounds.midY), to: box)) === k) }
        let g = b.island.floater.goal!; #expect(box.hitTest(stage.convert(NSPoint(x: stage.bounds.midX, y: g.h / 2), to: box)) === stage)
    }
    @Test func 关掉的模块不出现() {
        let b = Bench(); b.store.edit { $0.off = [.cpu, .gpu, .memory] }; b.hover(b.ball); #expect(b.ball.state == .rest, "没有可拉出来的")
        let w = b.island.floater.goal!.w; b.store.edit { $0.off = [.network, .cpu] }; #expect(b.island.floater.goal!.w != w)
        b.store.edit { $0.off = Set(Topic.allCases) }; #expect(b.island.floater.isShown && b.island.floater.goal!.w > 0, "全关了也不空着")
        // 没有电池的电脑不放那一格。只是还没读到，就先留着
        func width(_ has: Bool) -> Double { let b = Bench { $0.islandWidth = .wide; $0.islandWide = [.cpu, .gpu, .battery] }; b.feed.machine.hasBattery = has; var s = b.feed.now; s.battery = nil; b.feed.push(s); b.floats.settle(); return b.island.floater.goal!.w }
        #expect(width(false) < width(true))
    }
    @Test func 球和岛在一条边上时让开() {
        for (e, x, y) in [(Edge.top, 960.0, 3.0), (.bottom, 700, 1078), (.left, 3, 500), (.right, 1917, 500)] {
            let b = Bench(); b.drag(b.island, to: x, y, on: Bench.outer); b.drag(b.ball, to: x, y, on: Bench.outer)
            #expect(b.island.floater.edge == e && b.ball.floater.edge == e); #expect(!b.whole(b.island).intersects(b.whole(b.ball)), "贴\(e.rawValue)")
        }
    }
    /// 收着时让开了还不够，拉开、弹提醒时大一圈。暂停时多一格，球拉开得最宽
    @Test func 球挨着岛时拉开和弹提醒都碰不到它() async {
        let hot = Alert(.heat, since: Date())
        for (e, x, y) in [(Edge.top, 960.0, 3.0), (.bottom, 700, 1078), (.left, 3, 500), (.right, 1917, 500)] { for side in [-30.0, 30] {
            let b = Bench { $0.paused = true }; b.drag(b.island, to: x, y, on: Bench.outer); b.drag(b.ball, to: e.isSide ? x : x + side, e.isSide ? y + side : y, on: Bench.outer)
            func clear(_ what: String) { let i = b.whole(b.island), o = b.whole(b.ball); #expect(!i.intersects(o), "贴\(e.rawValue) \(what) 岛 \(i) 球 \(o)") }
            func middle() -> Double { let r = b.whole(b.ball); return e.isSide ? r.midY : r.midX }
            #expect(b.island.floater.edge == e && b.ball.floater.edge == e); clear("都收着"); let at = middle()
            b.hover(b.ball); #expect(b.ball.state == .near); clear("球拉开"); #expect(abs(middle() - at) <= 1, "拉开时球不挪"); b.away(); #expect(b.ball.show(hot) && b.ball.state == .alert); clear("球弹提醒"); #expect(abs(middle() - at) <= 1)
            b.store.edit { $0.islandWidth = .wide }; #expect(b.island.mode == .open && b.ball.state == .alert); clear("球弹着提醒，岛也展开了"); b.away(); b.ball.shrink(); clear("岛开着，球收了"); b.floats.panelFrame = nil; b.island.shrink(); clear("又都收着")
        } }
    }
    @Test func 边太短让不开就照旧() {
        func bench(_ w: Double) -> Bench { let b = Bench { $0.islandWidth = .wide }; b.plug([Display(id: "窄", frame: CGRect(x: 0, y: 0, width: w, height: 900), field: Field(size: CGSize(width: w, height: 900)), screen: NSScreen.screens[0])]); let d = b.floats.displays[0]; b.drag(b.island, to: w / 2, 897, on: d); b.drag(b.ball, to: w / 2, 897, on: d); return b }
        let a = bench(660); #expect(a.ball.floater.edge == .bottom && !a.whole(a.island).intersects(a.whole(a.ball)), "照拉开的大小让不开，收着时还是要让开"); let c = bench(400); #expect(abs(c.whole(c.ball).midX - 200) <= 1, "怎么都让不开，停在松手的地方")
    }
    /// 岛从角上一点一点往外挪，球一直放在角上。那一头收着放得下、拉开放不下时，不能跳到岛的另一边去：鼠标一停上来它就跑掉，缩回来又被停到，会来回闪
    @Test func 球留在他放的那一头停上去也不跑() {
        let b = Bench(), hot = Alert(.heat, since: Date()); b.drag(b.ball, to: 120, 1077, on: Bench.outer); func middle() -> Double { b.whole(b.ball).midX }; func side() -> Bool { middle() < b.whole(b.island).midX }
        for x in stride(from: 275.0, through: 700, by: 5) { for warns in [false, true] {
            b.drag(b.island, to: x, 1077, on: Bench.outer); if warns { #expect(b.floats.alert(hot) && b.island.mode == .alert) } else { #expect(side(), "岛在 \(x)") }; let was = side(), at = middle()
            b.hover(b.ball); #expect(b.ball.state == .near && b.ball.floater.isNear(14) && side() == was, "岛在 \(x)，弹着提醒 \(warns)"); if !warns { #expect(abs(middle() - at) <= 1, "岛在 \(x)，拉开时球不挪") }
            b.away(); #expect(b.ball.show(hot)); if !warns { #expect(side(), "弹提醒也在这一头") }; b.ball.shrink(); b.island.shrink()
        } }
    }
    /// 球在侧边的角上，岛在挨着的那条边上正展开着：球往里一拉就碰到岛，得躲到一头去，鼠标就落空了，缩回来又被停到，会来回闪。这时先不拉开，岛收了再拉
    @Test func 拉开了鼠标就够不着时先不拉开() {
        let b = Bench(), hot = Alert(.heat, since: Date()); var bad: [String] = [], kept = 0, out = 0, woke = 0; b.drag(b.island, to: 960, 1077, on: Bench.outer); b.drag(b.ball, to: 3, 500, on: Bench.outer)
        for (e, side) in [(Edge.top, Edge.left), (.top, .right), (.bottom, .left), (.bottom, .right)] { for x in stride(from: 0.02, through: 0.33, by: 0.1) { for y in stride(from: 0.02, through: 0.33, by: 0.04) { for warns in [false, true] {
            let at = "岛贴\(e.rawValue) \(x)，球贴\(side.rawValue) \(y)，弹着提醒 \(warns)"; b.store.edit { $0.islandSeats["外接"] = .init(e, side == .left ? x : 1 - x); $0.ballSeats["外接"] = .init(side, e == .top ? y : 1 - y) }
            if warns { _ = b.floats.alert(hot) } else { b.store.edit { $0.islandWidth = $0.islandWidth == .wide ? .small : .wide } }; if !b.island.isOut { bad.append("岛没展开，\(at)") }
            b.hover(b.ball); var seen = [b.ball.state]; for _ in 0..<4 { b.ball.floater.onLook(); seen.append(b.ball.state) }; if Set(seen).count > 1 { bad.append("来回闪 \(seen)，\(at)") }; if b.ball.isOut { out += 1 } else { kept += 1 }
            let was = b.ball.state
            // 岛一收，球挪回原处；鼠标还在它身上的，不用再动一下就拉开
            b.island.shrink(); if b.ball.floater.isNear(0), b.ball.state != .near { bad.append("岛收了，鼠标停着没动，球没拉开，\(at)") }; if was != .near, b.ball.state == .near { woke += 1 }
            b.hover(b.ball); if b.ball.state != .near || !b.ball.floater.isNear(14) { bad.append("岛收了，停上去也没拉开，\(at)") }; b.away()
        } } } }
        #expect(bad.isEmpty, "\(bad.count) 处：\(bad.prefix(3))"); #expect(kept > 0 && out > 0 && woke > 0, "三种都得碰上：\(kept)、\(out)、\(woke)")
    }
    /// 五秒没人理就缩成一条，鼠标到跟前再醒。鼠标正停在它旁边时不缩：一缩又醒，隔几秒就动一下
    @Test func 没人理就缩成一条鼠标停在旁边时不缩() {
        for (e, x, y) in [(Edge.top, 960.0, 3.0), (.bottom, 700, 1078), (.left, 3, 500), (.right, 1917, 500)] {
            let b = Bench { $0.islandOn = false }; b.drag(b.ball, to: x, y, on: Bench.outer); #expect(b.ball.floater.edge == e); let r = b.whole(b.ball); var bad: [String] = [], docked = 0
            b.away(); b.ball.nap(); #expect(b.ball.state == .dock); b.hover(b.ball); #expect(b.ball.state == .near); b.ball.nap(); #expect(b.ball.state == .near, "拉开着不缩"); b.away(); #expect(b.ball.state == .rest)
            b.isPressed = true; b.ball.nap(); #expect(b.ball.state == .rest, "正拖着设置里的滑杆"); b.isPressed = false; b.floats.panelFrame = b.whole(b.ball).insetBy(dx: -80, dy: -80); b.ball.nap(); #expect(b.ball.state == .rest || !b.ball.floater.isShown, "面板正从它这儿开着"); b.floats.panelFrame = nil
            for dx in stride(from: -75.0, through: 75, by: 6) { for dy in stride(from: -75.0, through: 75, by: 6) {
                if b.ball.state != .rest { b.hover(b.ball); b.away() }; b.mouse = CGPoint(x: r.midX + dx, y: r.midY + dy); guard Bench.outer.frame.contains(b.mouse), !b.ball.floater.isNear(0) else { continue }
                #expect(b.ball.state == .rest); b.ball.nap(); let was = b.ball.state; for _ in 0..<3 { b.ball.floater.onLook() }; if was == .dock { docked += 1; if b.ball.state != .dock { bad.append("鼠标离它正中 \(dx),\(dy)，刚缩又成了 \(b.ball.state)") } }
            } }
            #expect(bad.isEmpty, "贴\(e.rawValue)，\(bad.count) 处：\(bad.prefix(3))"); #expect(docked > 30, "\(docked)")
        }
    }
    /// 谁也不能反过来拿着总管不放
    @Test func 丢开以后都放得掉() {
        weak var f: Floats?, i: Island?, o: Ball?
        autoreleasepool { let b = Bench { $0.paused = true }; b.hover(b.ball); _ = b.ball.floater.say(); (f, i, o) = (b.floats, b.island, b.ball) }
        #expect(f == nil && i == nil && o == nil)
    }
    @Test func 关了再开还在原来的地方() {
        let b = Bench(); b.drag(b.ball, to: 1717, 700, on: Bench.inner); let r = b.whole(b.ball); b.store.edit { $0.ballOn = false }; #expect(!b.ball.floater.isShown && b.ball.floater.body == nil, "关了就都放掉")
        b.store.edit { $0.ballOn = true }; #expect(b.whole(b.ball) == r)
    }
}

/// 换的是整个进程的时区，别的测试会跟着歪。平时跳过，由 tests.sh 另起一趟
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["FP_ALONE"] == "1")) struct 岛和球换时区_单独跑 {
    /// 真程序里先换好时区，再拨一下钟
    @Test func 电脑带到别处_跟着系统的钟点和城市名当场换() {
        let t = Date(timeIntervalSince1970: 1_798_012_800); setenv("TZ", "America/Los_Angeles", 1); NSTimeZone.resetSystemTimeZone(); HomeZone.use(Settings())
        let b = 岛和球跟着变.Bench { $0.islandRest = [Rest(.temperature), Rest(.time)]; $0.ballRest = Rest(.time, town: .here); $0.hours = .h24; $0.paused = true }; b.feed.turn(to: t); defer { b.floats.stop() }
        func say(_ p: Perch) -> [String] { runs(p.floater.body!).map(\.text) }; func fly(_ z: String) { setenv("TZ", z, 1); NSTimeZone.resetSystemTimeZone(); HomeZone.use(b.store.value); b.feed.turn(to: t) }
        for p in [b.island, b.ball] as [Perch] { #expect(say(p).contains("0:00") && say(p).contains("洛杉矶")) }; fly("Asia/Tokyo"); for p in [b.island, b.ball] as [Perch] { #expect(say(p).contains("17:00") && say(p).contains("东京")) }
        var s = b.store.value; s.homeCity = City("Asia/Shanghai"); HomeZone.use(s); b.store.edit { $0.homeCity = s.homeCity }; #expect(say(b.island).contains("16:00") && say(b.island).contains("上海") && say(b.ball).contains("17:00"), "岛上是主时区，球上是本机")
        fly("America/Los_Angeles"); #expect(say(b.island).contains("16:00") && say(b.ball).contains("0:00") && say(b.ball).contains("洛杉矶"))
    }
}
