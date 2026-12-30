import CoreGraphics
import Testing
@testable import Core
@testable import Island

/// 定稿那块屏：1440×858，菜单栏 33，程序坞宽 496、厚 66
private let desk = Field(size: CGSize(width: 1440, height: 858), menu: 33, dock: .init(edge: .bottom, span: 472...968, depth: 66))
private let laptop = Field(size: CGSize(width: 1728, height: 1117), notch: CGRect(x: 771, y: 0, width: 186, height: 32), menu: 33, dock: .init(edge: .bottom, span: 220...1508, depth: 91))
private let external = Field(size: CGSize(width: 1920, height: 1080))
private let small = Skin(w: 148, h: 30, r: 14, k: 16), open = Skin(w: 436, h: 158, r: 22, k: 26)
private let rest: [Edge: Skin] = [.left: Skin(w: 54, h: 64, r: 22, k: 26), .right: Skin(w: 54, h: 64, r: 22, k: 26), .top: Skin(w: 72, h: 48, r: 22, k: 26), .bottom: Skin(w: 72, h: 48, r: 22, k: 26)]

@Suite struct 停在哪 {
    /// 左边是停在沿着边的几成处，右边是定稿自己算出来的左、上、底盘（UI.seat）
    @Test(arguments: [(0.0, 65.0), (0.2, 140), (0.31, 234), (0.5, 397), (0.77, 629), (0.93, 762), (1, 762)])
    func 球贴两侧(_ at: Double, _ y: Double) {
        let l = desk.seat(.init(.left, at), Skin(w: 218, h: 64, r: 22, k: 26), rest: rest[.left], clear: true); #expect(l.x == 0 && l.y == y && l.k == 26)
        let r = desk.seat(.init(.right, at), Skin(w: 222, h: 64, r: 22, k: 26), rest: rest[.right], clear: true); #expect(r.x == 1218 && r.y == y)
    }
    @Test(arguments: [(0.0, 32.0), (0.08, 75), (0.31, 406), (0.93, 1299), (1, 1328)])
    func 球在菜单栏下面浮着(_ at: Double, _ x: Double) {
        let s = desk.seat(.init(.top, at), Skin(w: 80, h: 166, r: 22, k: 26), rest: rest[.top], clear: true); #expect(s.x == x && s.y == 41 && s.k == -22)
    }
    @Test func 这块屏没有菜单栏时球贴着顶边() {
        let s = external.seat(.init(.top, 0.3), rest[.top]!, clear: true); #expect(s.y == 0 && s.k == 26)
    }
    /// 底边中间是程序坞：压得到它就停在它上面，压不到才贴着屏幕边
    @Test(arguments: [(0.08, 32.0, 700.0, 26.0), (0.2, 70, 700, 26), (0.31, 228, 626, -22), (0.5, 502, 626, -22), (0.77, 891, 700, 26), (1, 972, 700, 26)])
    func 岛在底边躲着程序坞(_ at: Double, _ x: Double, _ y: Double, _ k: Double) {
        let s = desk.seat(.init(.bottom, at), open, rest: small); #expect(s.x == x && s.y == y && s.k == k)
    }
    @Test func 展开和收起是同一种停法() {
        // 收起时在程序坞旁边、贴着边，展开以后够得着程序坞，也不能跳上去
        let at = 0.24, a = desk.seat(.init(.bottom, at), small), b = desk.seat(.init(.bottom, at), open, rest: small)
        #expect(a.k > 0 && b.k > 0); #expect(b.x + b.w > 472)
    }
    @Test func 程序坞在旁边也躲得开() {
        var f = external; f.dock = .init(edge: .left, span: 300...800, depth: 70)
        let on = f.seat(.init(.left, 0.5), rest[.left]!, clear: true); #expect(on.x == 78 && on.k == -22)
        let off = f.seat(.init(.left, 0.1), rest[.left]!, clear: true); #expect(off.x == 0 && off.k == 26)
    }
    @Test func 岛贴顶边总在正中间() {
        for at in [0, 0.3, 1.0] { let s = laptop.seat(.init(.top, at), Skin(w: 358, h: 32, r: 14, k: 16)); #expect(s.x == 685 && s.y == 0 && s.rect.midX == 864); #expect(external.seat(.init(.top, at), small).rect.midX == 960) }
    }
    @Test func 停稳的位置都是整点() {
        for f in [desk, laptop, external] { for e in Edge.allCases { for i in 0...20 { let s = f.seat(.init(e, Double(i) / 20), Skin(w: 435, h: 151, r: 22, k: 26)); #expect(s.x == s.x.rounded() && s.y == s.y.rounded()) } } }
    }
    @Test func 就近找边() {
        #expect(external.nearest(CGPoint(x: 30, y: 540)) == .init(.left, 0.5)); #expect(external.nearest(CGPoint(x: 1900, y: 270)) == .init(.right, 0.25))
        #expect(external.nearest(CGPoint(x: 960, y: 20)) == .init(.top, 0.5)); #expect(external.nearest(CGPoint(x: 480, y: 1079)) == .init(.bottom, 0.25))
    }
}

@Suite struct 球让岛 {
    private let isle = Skin(x: 0, y: 371, w: 46, h: 116, r: 13, k: 16)
    @Test func 碰不到就不动() { #expect(desk.aside(.init(.left, 0.85), [rest[.left]!], from: isle.whole(.left)) == .init(.left, 0.85)); #expect(desk.aside(.init(.left, 0.5), [rest[.left]!], from: nil).at == 0.5) }
    @Test(arguments: [0.4, 0.45, 0.5, 0.55, 0.6]) func 叠住了就让到旁边(_ at: Double) {
        let s = desk.aside(.init(.left, at), [rest[.left]!], from: isle.whole(.left)), a = desk.seat(s, rest[.left]!, clear: true).whole(.left), b = isle.whole(.left)
        #expect(!a.intersects(b)); let apart = max(a.minY - b.maxY, b.minY - a.maxY); #expect(apart >= 7 && apart <= 9, "隔 \(apart)")
        if at != 0.5 { #expect((s.at > 0.5) == (at > 0.5), "往近的那头让") }
    }
    /// 贴上下边时，收起宽 72，弹提醒宽 200
    @Test func 先照大的让让不开再照收起的() {
        let big = Skin(w: 200, h: 166, r: 22, k: 26), small = rest[.bottom]!; func room(_ s: Settings.Seat, _ b: Skin) -> CGRect { external.seat(s, b, rest: small, clear: true).whole(.bottom) }
        /// 岛的中间在 at，球在 x 松手，球停下来的中间
        func stop(_ at: Double, _ x: Double) -> (s: Settings.Seat, x: Double, isle: CGRect) { let i = CGRect(x: at - 90, y: 1050, width: 180, height: 30), s = external.aside(.init(.bottom, x / 1920), [big, small], from: i); return (s, (s.at * 1920).rounded(), i) }
        let a = stop(960, 1000); #expect(a.x == 960 + 90 + 8 + 126 && !room(a.s, big).intersects(a.isle), "两头都宽，隔 8 点"); #expect(stop(960, 1300).x == 1300, "大的也碰不到，不动")
        #expect(stop(300, 80).x == 80, "收着时本来就碰不到，那一头又放不下大的：停在他松手的地方，不跳到岛的另一边去"); #expect(stop(1620, 1840).x == 1840)
        let b = stop(300, 280); #expect(b.x == 300 + 90 + 8 + 126, "正好放在岛上，哪头宽去哪头"); let c = external.aside(.init(.bottom, 0.5), [big, small], from: CGRect(x: 200, y: 1050, width: 1500, height: 30)); #expect(!room(c, small).intersects(CGRect(x: 200, y: 1050, width: 1500, height: 30)), "两头都放不下大的，照收起的让")
        #expect(external.aside(.init(.bottom, 0.4), [big, small], from: CGRect(x: 60, y: 1050, width: 1800, height: 30)).at == 0.4, "都让不开，不动")
    }
    /// 岛和球随便放，让完沿着边一点一点找着对：有地方（隔得出 8 点）就一定让得开，收着时本来碰不到就还在那一头，照放得下的最大的那个让
    @Test func 放在哪儿都让得对() {
        var beside = external; beside.dock = .init(edge: .left, span: 300...800, depth: 70); var bad: [String] = []
        for f in [desk, beside] { for e in Edge.allCases {
            let r = rest[e]!, balls = e.isSide ? [Skin(w: 218, h: 64, r: 22, k: 26), r] : [Skin(w: 200, h: 166, r: 22, k: 26), Skin(w: 118, h: 166, r: 22, k: 26), r]
            func rooms(_ at: Double) -> [CGRect] { balls.map { f.seat(.init(e, at), $0, rest: r, clear: true).whole(e) } }
            let all = (0...240).map { rooms(Double($0) / 240) }
            for on in Edge.allCases { for isle in [small, open] { let n = on == e ? 20.0 : 5; for i in 0...Int(n) {
                let taken = f.seat(.init(on, Double(i) / n), isle, rest: small).whole(on), free = all.map { $0.map { !$0.insetBy(dx: e.isSide ? 0 : -Field.air, dy: e.isSide ? -Field.air : 0).intersects(taken) } }; func after(_ q: CGRect) -> Bool { e.isSide ? q.midY > taken.midY : q.midX > taken.midX }
                for k in 0...30 {
                    let was = rooms(Double(k) / 30), stays = !was.last!.intersects(taken), s = f.aside(.init(e, Double(k) / 30), balls, from: taken), now = rooms(s.at); func say(_ w: String) { bad.append("\(w)：\(f.size) 岛贴\(on.rawValue) \(taken) 球贴\(e.rawValue) \(Double(k) / 30) → \(s.at) \(now)") }
                    if was.allSatisfy({ !$0.intersects(taken) }), s.at != Double(k) / 30 { say("碰不到却挪了") }; if stays, after(now.last!) != after(was.last!) { say("跳到另一边去了") }
                    if let best = balls.indices.first(where: { b in all.indices.contains { free[$0][b] && (!stays || after(all[$0][b]) == after(was.last!)) } }), now[best].intersects(taken) { say("有地方却没让开") }
                }
            } } }
        } }
        #expect(bad.isEmpty, "\(bad.count) 处，头几处：\(bad.prefix(4).joined(separator: "\n"))")
    }
    @Test func 近的那头没地方就让到另一头() {
        let top = Skin(x: 0, y: 70, w: 46, h: 116, r: 13, k: 16), s = desk.aside(.init(.left, 0.1), [rest[.left]!], from: top.whole(.left))
        #expect(desk.seat(s, rest[.left]!, clear: true).y > 186)
    }
}

@Suite struct 哪块屏 {
    @Test func 拔了外接屏回主屏再插回来还回去() {
        var wish = Home.moved([], to: "外接", ["内建", "外接"]); #expect(Home.pick(wish, ["内建", "外接"]) == "外接")
        #expect(Home.pick(wish, ["内建"]) == "内建")
        wish = Home.moved(wish, to: "内建", ["内建"]); #expect(Home.pick(wish, ["内建"]) == "内建")          // 拔着的时候在内建屏上挪了一下
        #expect(Home.pick(wish, ["内建", "外接"]) == "外接")
    }
    @Test func 两块都接着时拖回来就不再去外接屏() {
        let wish = Home.moved(["外接"], to: "内建", ["内建", "外接"]); #expect(wish == ["内建", "外接"]); #expect(Home.pick(wish, ["内建", "外接"]) == "内建")
    }
    @Test func 没拖过就在主屏() { #expect(Home.pick([], ["内建", "外接"]) == "内建"); #expect(Home.pick([], []) == nil) }
}
