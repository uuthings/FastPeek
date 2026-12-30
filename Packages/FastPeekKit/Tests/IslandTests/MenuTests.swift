import AppKit
import Testing
@testable import Core
@testable import Island
import Kit

/// 在岛或球上点右键、按着 ⌃ 点，或者读屏软件叫，弹和菜单栏图标一样的菜单。菜单栏图标关掉以后，只有这儿退得了
extension 岛和球跟着变 {
    private func both(_ b: Bench) -> [Perch] { [b.island, b.ball] }
    /// 身上所有的计时。照属性找，不看它自己列的那份：以后新加的忘了列，这儿会报
    private func clocks(_ p: Perch) -> [Later] { var m: Swift.Mirror? = Swift.Mirror(reflecting: p), all: [Later] = []; while let x = m { all += x.children.compactMap { $0.value as? Later }; m = x.superclassMirror }; return all }
    /// 菜单开着时主循环是套在里面转的，计时照样到点
    private func spin(_ s: Double) { let end = Date() + s; while Date() < end { RunLoop.main.run(mode: .default, before: end) } }

    @Test func 松开右键才弹左键的点拖双击都照旧() {
        for i in 0...1 {
            let b = Bench(), p = both(b)[i]; b.serve(); b.hover(p)
            b.press(p, .right); #expect(b.popped.isEmpty, "按下还不弹"); b.release(p, .right); #expect(b.popped.count == 1 && b.opened.isEmpty)
            b.press(p, .control); #expect(b.popped.count == 1); b.release(p, .control); #expect(b.popped.count == 2 && b.opened.isEmpty, "按着 ⌃ 点也是")
            b.click(p); #expect(b.opened.map(\.kind) == [p.kind]); b.click(p); b.click(p); #expect(b.opened.count == 3 && b.popped.count == 2)
            b.press(p); b.move(p, 3, 0); #expect(!p.isHeld); b.move(p, 60, -300); #expect(p.isHeld && b.lifted.last == p.kind); b.release(p); #expect(!p.isHeld && b.opened.count == 3 && b.popped.count == 2 && b.store.value.islandSeats.count + b.store.value.ballSeats.count == 1)
            // 按住挪开了再松手，就是不要了；手抖一下、还在它身上的不算
            b.hover(p); for k in [Bench.Button.right, .control] { let home = b.mouse, n = b.popped.count, was = b.whole(p); b.press(p, k); b.move(p, 300, -300); #expect(!p.isHeld && b.whole(p) == was, "按着 ⌃ 不拖"); b.release(p, k); #expect(b.popped.count == n); b.mouse = home; b.press(p, k); b.move(p, 3, 2); b.release(p, k); #expect(b.popped.count == n + 1); b.press(p, k); b.move(p, 9, 6); b.release(p, k); #expect(b.popped.count == n + 2 && !p.isHeld) }
            b.click(p); #expect(b.opened.count == 4, "弹过菜单，左键还是开面板")
        }
    }
    @Test func 没给菜单就什么都不弹() {
        let b = Bench(); var asked = 0; b.serve(); b.floats.menu = { asked += 1; return nil }
        for p in both(b) { b.hover(p); let was = b.whole(p); b.click(p, .right); b.click(p, .control); #expect(b.whole(p) == was) }; #expect(asked == 4 && b.popped.isEmpty && b.opened.isEmpty && b.lifted.isEmpty, "面板也不收")
    }
    @Test func 每次现做先收面板再弹() {
        let b = Bench(); b.serve(); var log: [String] = []; let make = b.floats.menu, pop = b.floats.popUp
        b.floats.menu = { log.append("做"); return make() }; b.floats.onLift = { [unowned b] in log.append("收 \($0)"); b.floats.panelFrame = nil }; b.floats.popUp = { [unowned b] in log.append(b.floats.panelFrame == nil ? "弹" : "面板还开着就弹了"); pop($0, $1) }
        for (p, r) in [(b.island as Perch, CGRect(x: 664, y: 500, width: 400, height: 577)), (b.ball, CGRect(x: 72, y: 200, width: 400, height: 500))] { for k in [Bench.Button.right, .control] { b.floats.panelFrame = r; b.hover(p); b.click(p, k); #expect(log == ["做", "收 \(p.kind)", "弹"]); log = [] } }
    }
    @Test func 正拖着时不弹() {
        for i in 0...1 {
            let b = Bench(), p = both(b)[i]; b.serve(); b.hover(p); b.press(p); b.click(p, .right); #expect(b.popped.isEmpty, "左键按着，还没动"); b.move(p, 40, -300); #expect(p.isHeld); b.click(p, .right); #expect(b.popped.isEmpty && p.isHeld, "拿在手里")
            b.move(p, 10, -20); b.release(p); #expect(!p.isHeld && b.opened.isEmpty && b.popped.isEmpty, "照样放得下"); b.hover(p); b.click(p, .right); #expect(b.popped.count == 1)
            b.press(p); b.move(p, 20, -40); b.isPressed = false; b.click(p, .right); #expect(p.isHeld && b.popped.count == 1, "松手的消息丢了，先等它放下"); b.feed.push(b.feed.now); b.hover(p); b.click(p, .right); #expect(!p.isHeld && b.popped.count == 2)
        }
    }

    @Test func 菜单开着时原样停着关了再看鼠标() async {
        let b = Bench(); b.serve(); var stays = false; let far = CGPoint(x: 900, y: 300)
        /// 鼠标去了菜单里，数照来，过了好一会儿
        func watch(_ p: Perch, _ s: Double, back: CGPoint? = nil) { b.meanwhile = { [unowned b] in let was = b.whole(p); #expect(b.floats.isMenuOpen && both(b).map { clocks($0).count } == [3, 2] && both(b).allSatisfy { clocks($0).allSatisfy(\.isHalted) }); b.mouse = far; for _ in 0..<3 { b.feed.push(b.feed.now); p.floater.onLook(); self.spin(s / 3) }; stays = b.whole(p) == was; if let back { b.mouse = back } } }
        b.hover(b.island); await wait { b.island.mode == .open }; #expect(b.island.mode == .open)
        let on = b.mouse; watch(b.island, 0.1, back: on); b.click(b.island, .right); #expect(stays && b.island.mode == .open, "关了菜单，鼠标还在它身上，开着"); stays = false
        watch(b.island, 0.1); b.click(b.island, .right); #expect(stays && b.island.mode == .compact, "鼠标不在了，这时才收")
        // 刚停上来，还没展开就点了：菜单开着时不展开，关了接着数
        b.hover(b.island); stays = false; watch(b.island, 0.4, back: b.mouse); b.click(b.island, .right); #expect(stays && b.island.mode == .compact); await wait { b.island.mode == .open }; #expect(b.island.mode == .open); b.away()
        b.hover(b.island); stays = false; b.meanwhile = { [unowned b] in self.spin(0.4); stays = b.island.mode == .compact }; b.click(b.island, .right); #expect(stays, "鼠标一直停在它身上也一样"); b.away()
        b.hover(b.ball); #expect(b.ball.state == .near); stays = false; watch(b.ball, 0.1); b.click(b.ball, .right); #expect(stays && b.ball.state == .rest)
        // 菜单开着时不再弹一个
        let n = b.popped.count; b.meanwhile = { [unowned b] in b.meanwhile = {}; b.click(b.ball, .right); b.click(b.island, .control) }; b.hover(b.island); b.click(b.island, .right); #expect(b.popped.count == n + 1 && b.opened.isEmpty)
        // 从一个上弹的，另一个也别动：鼠标只是从菜单里路过它
        b.meanwhile = { [unowned b] in b.hover(b.ball); b.feed.push(b.feed.now); stays = b.ball.state == .rest }; b.hover(b.island); stays = false; b.click(b.island, .right); #expect(stays && b.ball.state == .near, "关了菜单，鼠标正停在球上，拉开")
        #expect(!b.floats.isMenuOpen && both(b).allSatisfy { clocks($0).allSatisfy { !$0.isHalted } })
    }
    @Test func 提醒正弹着时也弹倒计时停住() {
        let hot = Alert(.heat, since: Date())
        for i in 0...1 {
            let b = Bench { if i == 1 { $0.islandOn = false } }, p = both(b)[i]; b.serve(); #expect(b.floats.alert(hot) && p.alert != nil); var left = [0.0, 1]
            b.meanwhile = { [unowned b] in b.mouse = CGPoint(x: 900, y: 300); left[0] = p.hold.left; self.spin(0.2); b.feed.push(b.feed.now); left[1] = p.hold.left }
            b.click(p, .right); #expect(b.popped.count == 1 && b.shown.isEmpty && p.alert == hot, "不当成去看它"); #expect(left[0] == left[1] && left[0] > 5 && left[0] <= 9, "\(left)"); #expect(p.hold.isOn && p.hold.left <= left[1] && p.hold.left > left[1] - 3, "关了接着数，不从头来")
            // 菜单开着时来了一条：照样弹，从关了菜单开始留够几秒
            p.shrink(); var ok = false; b.meanwhile = { [unowned b] in ok = b.floats.alert(hot) && p.alert == hot && p.hold.left == 9; self.spin(0.1); ok = ok && p.hold.left == 9 }; b.click(p, .right); #expect(ok && p.alert == hot && p.hold.isOn && !p.hold.isHalted)
        }
    }
    @Test func 停住的计时放开了接着数() async {
        let l = Later(); var n = 0; l.after(60) { n += 100 }; spin(0.3); l.isHalted = true; let left = l.left; spin(0.05); #expect(l.isOn && l.left == left && left > 50 && left <= 59.7); l.isHalted = false; #expect(l.isOn && l.left <= left && l.left > left - 5)
        l.after(0.05) { n += 1 }; l.isHalted = true; spin(0.2); #expect(n == 0 && l.isOn, "停着不到点"); l.isHalted = false; await wait { n == 1 }; #expect(n == 1 && !l.isOn && l.left == 0)
        // 停着时才叫的，放开了才开始；停着时取消了的，放开了也不来
        l.isHalted = true; l.after(0.01) { n += 1 }; spin(0.1); #expect(n == 1 && l.isOn && l.left == 0.01); l.isHalted = false; await wait { n == 2 }; #expect(n == 2); l.after(0.01) { n += 100 }; l.isHalted = true; l.cancel(); #expect(!l.isOn); l.isHalted = false; spin(0.05); #expect(n == 2 && !l.isOn)
    }

    @Test func 菜单挨着指针不出屏幕也不盖住它() {
        var bad: [String] = [], turned: Set<String> = []
        for d in Self.five { let f = d.field; for s in [CGSize(width: 178, height: 141), CGSize(width: 164, height: 176), CGSize(width: 330, height: 320)] {
            let dock = f.dock.map { [$0.edge: $0.depth] } ?? [:], low = f.size.height - (dock[.bottom] ?? 0) - 6, right = f.size.width - (dock[.right] ?? 0) - 6, left = (dock[.left] ?? 0) + 6, top = f.menu + 6
            for x in stride(from: 0.0, through: f.size.width, by: 21.5) { for y in stride(from: 0.0, through: f.size.height, by: 21.5) {
                let p = CGPoint(x: x, y: y), r = f.beside(p, s), dx = max(r.minX - x, x - r.maxX), dy = max(r.minY - y, y - r.maxY)
                if r.size != s || !CGRect(origin: .zero, size: f.size).contains(r) { bad.append("\(d.id) 点 \(p) 出了屏幕 \(r)") }
                // 离 4 点；点在菜单栏、程序坞那一条里，或者挨着屏幕边时，停在离它们 6 点的地方
                if (abs(dx - 4) > 0.01 && r.minX != left && r.maxX != right) || (abs(dy - 4) > 0.01 && r.minY != top && r.maxY != low) || min(dx, dy) < 4 { bad.append("\(d.id) 点 \(p) 离得不对 \(r)") }
                // 离菜单栏、程序坞那一整条和屏幕边都有 6 点，点在里面也是：再近会被系统截短
                if r.minY < top || r.maxY > low || r.minX < left || r.maxX > right { bad.append("\(d.id) 点 \(p) 占了菜单栏或者程序坞 \(r)") }
                turned.insert((r.minX > x ? "右" : "左") + (r.minY > y ? "下" : "上")); if r.maxX < x, max(x + 4, left) + s.width <= right { bad.append("右边放得下还翻到左边 \(p)") }; if r.maxY < y, max(y + 4, top) + s.height <= low { bad.append("下面放得下还翻到上面 \(p)") }
            } }
        } }
        #expect(bad.isEmpty, "\(bad.count) 处：\(bad.prefix(3))"); #expect(turned.count == 4)
    }
    /// 两块屏、四条边，停在哪都一样
    @Test func 停在哪条边上点右键菜单都在指针旁边() {
        for d in [Bench.inner, Bench.outer] { for (e, x, y) in [(Edge.top, 0.4, 0.001), (.bottom, 0.95, 0.999), (.left, 0.001, 0.6), (.right, 0.999, 0.9)] { for i in 0...1 {
            let b = Bench(), p = both(b)[i], w = d.frame.width, h = d.frame.height; b.serve(); b.drag(p, to: x * w, y * h, on: d); #expect(p.floater.edge == e); b.hover(p); b.click(p, .right)
            guard let r = b.popped.last else { Issue.record("没弹，\(d.id) 贴\(e.rawValue)"); continue }; let m = b.mouse
            #expect(d.frame.contains(r) && !r.insetBy(dx: -3.9, dy: -3.9).contains(m) && min(abs(r.minX - m.x), abs(r.maxX - m.x)) <= 4.01, "\(d.id) 贴\(e.rawValue) 指针 \(m) 菜单 \(r)")
            #expect(e == .right ? r.maxX < m.x : e == .left ? r.minX > m.x : e == .top ? r.maxY < m.y && r.maxY <= d.frame.maxY - d.field.menu : r.minY > m.y, "\(d.id) 贴\(e.rawValue) 指针 \(m) 菜单 \(r)")
        } } }
    }

    /// 菜单关了才回来，读屏软件等不了那么久：先答应，再弹。鼠标不一定在这儿，挨着它自己摆
    @Test func 读屏软件也叫得出菜单() async {
        let b = Bench(); b.serve(); var isBlocked = false
        // 开着时别的消息照样到得了：读数就是从主队列来的
        b.meanwhile = { var got = false; DispatchQueue.main.async { got = true }; for _ in 0..<100 where !got { self.spin(0.01) }; if !got { isBlocked = true } }
        for p in both(b) {
            let s = p.floater.body!, open = s.subviews.first { $0.accessibilityLabel() == L("打开面板") }
            for v in [s, open] { let n = b.popped.count; b.away(); #expect(v?.accessibilityPerformShowMenu() == true && b.popped.count == n); await wait { b.popped.count > n }; #expect(b.popped.count == n + 1 && b.opened.isEmpty); let g = p.floater.display!.global(p.floater.goal!.rect); #expect(b.popped.last.map { !$0.contains(CGPoint(x: g.midX, y: g.midY)) && $0.insetBy(dx: -4.1, dy: -40).contains(CGPoint(x: g.midX, y: g.midY)) } == true) }
        }
        #expect(!isBlocked)
    }
    /// 展开时岛上有按钮。按着 ⌃ 点在它上面是要菜单，不能当成按了它
    @Test func 按着控制键点在按钮上也是要菜单() {
        let b = Bench(); b.serve(); b.store.edit { $0.islandWidth = .wide }; let stage = b.island.floater.body!, box = NSView(frame: stage.frame); box.addSubview(stage)
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        guard let key = all(stage).compactMap({ $0 as? Press }).first else { Issue.record("没有按钮"); return }; let at = key.convert(NSPoint(x: key.bounds.midX, y: key.bounds.midY), to: box)
        func hit(_ t: NSEvent.EventType, _ k: NSEvent.ModifierFlags) -> NSView? { b.island.floater.event = { .mouseEvent(with: t, location: .zero, modifierFlags: k, timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) }; return box.hitTest(at) }
        #expect(hit(.leftMouseDown, .control) === stage && hit(.rightMouseDown, []) === stage); #expect(hit(.leftMouseDown, []) === key && hit(.leftMouseDown, .shift) === key, "平常点还是按它")
    }
}
