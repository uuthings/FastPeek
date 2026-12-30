import AppKit
import Fixture
import Testing
@testable import Core
@testable import Detail
@testable import Kit

// MARK: 各种情况

/// 开发机之外的几种样子
enum Kind: CaseIterable {
    case plain, six, seven, eight, ten, sixteen, twentyFour, superb, noFan, noBattery, nothing, empty, fresh, offline, wired, disks, huge

    func feed(_ x: Fixture) -> Feed {
        let f = x.feed(); var s = f.now, day = f.day, trail = f.trail, procs = f.procs
        func cores(_ e: Int, _ p: Int, _ u: Int = 0) {
            f.machine.efficiencyCores = e; f.machine.performanceCores = p; f.machine.superCores = u; let old = s.cpu.cores
            s.cpu.cores = [(CPU.Kind.efficiency, e), (.performance, p), (.superb, u)].flatMap { k, n in (0..<n).map { CPU.Core(kind: k, use: old[$0 % 12].use, temperature: old[$0 % 12].temperature) } }
        }
        switch self {
        case .plain: break
        case .six: cores(2, 6)
        case .seven: cores(2, 8)
        case .eight: cores(4, 4)
        case .ten: cores(6, 4)
        case .sixteen: cores(4, 12)
        case .twentyFour: cores(8, 16)
        case .superb: cores(0, 12, 6); s.cpu.superMHz = 4400
        case .noFan: s.fans = []
        case .noBattery: s.battery = nil; f.machine.hasBattery = false
        case .nothing: s = Snapshot(); s.time = x.now; s.memory.total = 32 * 1_073_741_824; trail = Trail(); day = Day(start: x.now, end: x.now); procs = Procs()
        case .empty: day = Day(start: x.now, end: x.now)
        case .fresh:
            day = Day(start: x.now.addingTimeInterval(-240), end: x.now)
            for m in [Metric.cpuTemperature, .memory, .battery] { day.curves[m] = (0..<4).map { Sample(time: day.start.addingTimeInterval(Double($0) * 60), value: 50) } }
        case .offline: s.network.isOnline = false; s.network.ping = nil; s.network.jitter = nil; s.network.loss = 100
        case .wired: s.network.kind = .ethernet; s.network.interface = "en7"; s.network.wifi = nil
        case .disks:
            for i in 1...3 { var v = Disk.Volume(name: "一块名字特别特别特别长的盘 \(i)", path: "/Volumes/示例\(i)", total: 8e12, free: 0.31e12, isInternal: false, isEjectable: true); v.fileSystem = "APFS（加密，区分大小写）"; v.model = "一个名字特别特别长的硬盘盒型号"; v.read = 2.8e9; v.write = 1.9e9; s.disk.volumes.append(v) }
        case .huge:
            s.cpu.load = [148.3, 96.2, 51.7]; s.cpu.bootTime = x.now.addingTimeInterval(-86400 * 213); s.memory.swap = 48e9; s.memory.speed = 398e9; s.network.down = 1.23e9; s.network.up = 987e6; s.network.wifi?.rate = 9608; s.network.ping = 1840
            s.disk.health?.written = 1823e12; s.disk.health?.powerOnHours = 61320; s.disk.volumes[0].total = 7995e9; s.battery?.cycles = 1312; s.battery?.minutes = 1093; s.battery?.state = .charging; day.downloaded = 1.4e12; procs.all[0].name = "一个名字特别特别特别特别长的软件"
        }
        f.load(s, trail: trail, procs: procs, day: day); return f
    }
}

/// 外面能帮的忙都接上
func helped() -> DetailHelp {
    var h = DetailHelp(); h.findAddress = { nil }; h.ask = { _ in }; h.traffic = { .init(since: Date(timeIntervalSince1970: 0), down: 84.2e9, up: 5.1e9) }; h.copy = { _ in }
    let now = Fixture.idle.now; h.outages = { [.init(start: now - 95, end: nil), .init(start: now - 7200, end: now - 7020), .init(start: now - 9 * 86400, end: now - 9 * 86400 + 60)] }
    h.highs = { Dictionary(uniqueKeysWithValues: $0.map { ($0, 50) }) }; return h
}
/// 打开一张。tab 是分块的看第几块，room 是面板给多高
func open(_ t: Topic, _ f: Feed, _ h: DetailHelp = helped(), _ act: PanelActions = PanelActions(), tab: Int = 0, room: CGFloat = PanelPage.usual) -> PanelPage {
    DetailPage.last[t] = tab; let p = detailPage(t, feed: f, ink: .light, act: act, help: h); p.room = room; return p
}
/// 分成几块看
func tabs(_ t: Topic) -> Range<Int> { switch t { case .temperature: 0..<3; case .disk, .network: 0..<2; default: 0..<1 } }

// MARK: 从画面里往外找

/// 看得见的每一层，和它在整张里的位置。图层要进了窗口才会接成一棵树，所以顺着视图一块块找
func each(_ v: NSView, _ at: CGPoint = .zero, deep: Bool = true, _ run: (CALayer, CGPoint) -> Void) { layers(v, at, .infinite, deep) { l, p, _ in run(l, p) } }
/// hole 是它外面的滚动框露着的那一截
private func layers(_ v: NSView, _ at: CGPoint, _ hole: CGRect, _ deep: Bool, _ run: (CALayer, CGPoint, CGRect) -> Void) {
    guard !v.isHidden, v.alphaValue > 0 else { return }; let hole = v is NSClipView ? hole.intersection(CGRect(origin: at, size: v.frame.size)) : hole
    func walk(_ l: CALayer, _ at: CGPoint) {
        guard !l.isHidden, l.opacity > 0 else { return }
        let here = CGPoint(x: at.x + l.frame.minX, y: at.y + l.frame.minY); run(l, here, hole); l.sublayers?.forEach { walk($0, here) }
    }
    for l in v.layer?.sublayers ?? [] where l.delegate == nil { walk(l, at) }
    if deep { for s in v.subviews { layers(s, CGPoint(x: at.x + s.frame.minX, y: at.y + s.frame.minY), hole, deep, run) } }
}

/// 一截看得见的字：写的什么、在整张里的哪一段、站在哪条基线上。isIn：没有滚到外面去
struct Seen { var text: String, left: CGFloat, right: CGFloat, base: CGFloat, height: CGFloat, isCut: Bool, isIn: Bool }

func seen(_ page: NSView, deep: Bool = true) -> [Seen] {
    var out: [Seen] = []
    layers(page, .zero, .infinite, deep) { l, at, hole in
        guard let t = l as? TextLine else { return }; let m = Swift.Mirror(reflecting: t).children
        let runs = m.first { $0.label == "runs" }!.value as! [TextLine.Run], lines = m.first { $0.label == "lines" }!.value as! [(line: CTLine, x: CGFloat)], ascent = m.first { $0.label == "ascent" }!.value as! CGFloat
        for (r, l) in zip(runs.filter { !$0.text.isEmpty }, lines) {
            let w = CTLineGetTypographicBounds(l.line, nil, nil, nil), full = (r.text as NSString).size(withAttributes: [.font: r.font]).width, x = at.x + 2 + l.x
            out.append(Seen(text: r.text, left: x, right: x + w, base: at.y + ascent, height: r.font.capHeight, isCut: full > r.limit + 0.5, isIn: (hole.minY...hole.maxY).contains(at.y + ascent)))
        }
    }
    return out
}
/// 字写在边框里，没有被截断的，也没有两截字叠在一起；名字特别长的允许截。滚到外面的也要查，只是不算出格
func fits(_ page: NSView, _ name: String) {
    let all = seen(page), (shown, rest) = (all.filter(\.isIn), all.filter { !$0.isIn }); #expect(page.frame.width == 400 && shown.count > 5, "\(name)")
    for s in all {
        #expect(s.left >= 8 && s.right <= 380.5 && (!s.isIn || s.base > 0 && s.base <= page.frame.height), "\(name) 出格：\(s)")
        #expect(!s.isCut || s.text.contains("特别"), "\(name) 截断：\(s)")
        #expect(!s.text.contains("nan") && !s.text.contains("inf") && !s.text.contains("Optional"), "\(name) \(s)")
    }
    // 度的圈本来就要贴进数里一点
    for part in [shown, rest] { for (i, a) in part.enumerated() { for b in part[(i + 1)...] where b.text != "°" && abs(a.base - b.base) < min(a.height, b.height) && min(a.right, b.right) - max(a.left, b.left) > 1 { Issue.record("\(name) 叠在一起：\(a.text) \(b.text)") } } }
}
/// 换成英文界面再做一遍，英文表用源码里那份
func inEnglish(_ run: () -> Void) {
    Tongue.use(.en, in: Bundle(path: URL(filePath: #filePath).appending(path: "../../../../../App/Shared").standardized.path)!); run(); Tongue.use(.zh)
}
/// 中文、英文各做一遍
func both(_ run: (String) -> Void) { run("中文"); inEnglish { run("英文") } }
func find<V: NSView>(_ v: NSView, _ type: V.Type) -> [V] { (v as? V).map { [$0] } ?? v.subviews.flatMap { find($0, type) } }
func button(_ v: NSView, _ name: String) -> Press? { if let b = v as? Press, b.accessibilityLabel()?.contains(name) == true { return b }; for s in v.subviews { if let b = button(s, name) { return b } }; return nil }
/// 这几个字是什么颜色
func color(_ page: NSView, _ text: String) -> CGColor? {
    var out: CGColor?; each(page) { l, _ in if let t = l as? TextLine, let r = (Swift.Mirror(reflecting: t).children.first { $0.label == "runs" }!.value as! [TextLine.Run]).first(where: { $0.text == text }) { out = r.color } }; return out
}
/// 每截字用的什么字体
func fonts(_ page: NSView) -> [(String, NSFont)] {
    var out: [(String, NSFont)] = []; each(page) { l, _ in if let t = l as? TextLine { out += (Swift.Mirror(reflecting: t).children.first { $0.label == "runs" }!.value as! [TextLine.Run]).map { ($0.text, $0.font) } } }; return out
}
func says(_ page: NSView, _ text: String) -> Bool { seen(page).contains { $0.text.contains(text) } }
/// 鼠标停上去会说的，一处一句
func tips(_ v: NSView) -> [String] { (v.tipText.map { [$0] } ?? []) + v.subviews.flatMap(tips) }

// MARK: 测试

@Suite(.serialized) struct 每一张 {
    @Test(arguments: Topic.allCases) func 各种情况都摆得下(_ t: Topic) {
        both { l in for k in Kind.allCases { for x in Fixture.allCases { for i in tabs(t) { for full in [true, false] { let p = open(t, k.feed(x), full ? helped() : DetailHelp(), tab: i); #expect(p.frame.height == 675); fits(p, "\(t) \(i) \(k) \(x) \(l)") } } } } }
    }
    /// 面板给多高就多高。放得下时名单垫到底，自己滚；放不下整块一起滚，名单全列出来
    @Test(arguments: Topic.allCases) func 给多高就多高(_ t: Topic) {
        for i in tabs(t) { for room in [360.0, 480, 540, 600, 640, 675, 712, 900] {
            let p = open(t, Fixture.busy.feed(), tab: i, room: room), floor = find(p, Floor.self)[0]; #expect(p.frame.height == room && floor.frame.maxY == room); fits(p, "\(t) \(i) \(room)")
            let who = find(p, Who.self).first; if let r = floor.reel { #expect(r.frame.height == floor.frame.height && who?.reel == nil && (who == nil || who!.frame.height == 20 + 26 * CGFloat(find(who!, ProcList.self)[0].lines))) }
            if floor.reel == nil, let who { #expect(floor.stack.frame.minY + who.frame.maxY == floor.frame.height && who.reel?.frame.maxY == who.frame.height && who.frame.height >= 20 + 26 * 4, "\(t) \(i) \(room)：名单自己滚时至少露得全四行") }
            #expect(room > 360 && room < 675 || (floor.reel != nil) == (room == 360), "\(t) \(i) \(room)")
            // 高回来，又变回直接摆着
            p.room = 900; #expect(floor.reel == nil && p.frame.height == 900, "\(t) \(i)")
        } }
    }
    /// 滚动框比内容宽，左右两条留白里也滚得动
    @Test func 两边留白里也滚得动() {
        for (t, i) in [(Topic.cpu, 0), (.temperature, 2), (.disk, 0)] { let p = open(t, Fixture.busy.feed(), tab: i), b = Box(400, 675); b.add(p, 0, 0); for x in [6.0, 200, 394] { let hit = p.hitTest(NSPoint(x: x, y: 640)); #expect(hit?.isDescendant(of: find(p, Who.self)[0]) == true && hit?.enclosingScrollView != nil, "\(t) \(x)") } }
    }
    @Test func 看过哪一块_下次还是它() throws {
        let f = Fixture.idle.feed(), p = open(.temperature, f); #expect(says(p, "每个零件") && !says(p, "GPU 散热片")); let was = p.subviews.count
        try #require(button(p, "全部传感器")).onPress?(); #expect(!says(p, "每个零件") && says(p, "GPU 散热片") && p.subviews.count == was && p.frame.height == 675)
        // 别的张不跟着换
        let q = detailPage(.temperature, feed: f, ink: .light, act: PanelActions(), help: helped()); #expect(says(q, "GPU 散热片")); #expect(says(open(.disk, f), "读写最高"))
        // 再点一次正看着的这块，什么都不换
        let floor = find(q, Floor.self)[0]; button(q, "全部传感器")?.onPress?(); #expect(find(q, Floor.self)[0] === floor); DetailPage.last = [:]
    }
    /// 设成华氏，每一处温度都换，没有写死的度数；都成了三位数，也要摆得下
    @Test func 华氏每一处都换() {
        defer { Units.fahrenheit = false }
        for t in [Topic.cpu, .gpu, .temperature, .disk, .battery] { for k in [Kind.plain, .six, .seven, .eight, .ten, .sixteen, .twentyFour, .superb] {
            /// 画面上和念出来的度数，按先后排
            func degrees(_ isF: Bool) -> [Double] {
                Units.fahrenheit = isF; var all = ""; for i in tabs(t) { let p = open(t, k.feed(.busy), tab: i); all += seen(p).map(\.text).joined(separator: " ").replacing(" °", with: "°") + find(p, Spoken.self).map(\.words).joined(separator: " ") + tips(p).joined(separator: " "); if isF { fits(p, "\(t) \(i) \(k) 华氏") } }
                return all.matches(of: #/([0-9]+)°/#).compactMap { Double($0.1) }
            }
            let c = degrees(false), f = degrees(true); #expect(!c.isEmpty && c.count == f.count && zip(c, f).allSatisfy { abs($0 * 1.8 + 32 - $1) < 1.5 }, "\(t) \(k) \(c) \(f)")
        } }
    }
    /// 鼠标停着时才露出来的字，也不能盖住别的
    @Test func 鼠标停着也不叠() throws {
        let e = try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        both { l in
            let disk = open(.disk, Kind.disks.feed(.busy), tab: 1), eject = l == "中文" ? "推出 一块" : "Eject 一块"; #expect(button(disk, eject) != nil); let row = button(disk, eject)!.superview!.superview!; row.mouseEntered(with: e)
            // 露出来的按钮压着型号那几行：底下垫着一层渐变，到第一个按钮的左边已经盖实了，右边一直盖到头
            let tail = button(disk, eject)!.superview!, veil = tail.layer!.sublayers!.compactMap { $0 as? Fade }[0], first = tail.subviews.map(\.frame.minX).min()!; #expect(tail.alphaValue == 1 && veil.frame == tail.bounds && veil.locations![1].doubleValue * veil.frame.width <= first && tail.frame.maxX == row.bounds.width && veil.colors!.last.map { ($0 as! CGColor).alpha } == 1)
            for v in tail.subviews { v.isHidden = true }; fits(disk, "磁盘 \(l)")
            let f = Fixture.busy.feed(); var s = f.now; s.network.wifi?.name = "家里的无线网"; s.network.dns = ["192.0.2.1", "2001:db8:85a3::8a2e:370:7334"]; s.network.publicAddress = "203.0.113.158"
            for c in ["CN", "AE", nil] { s.network.country = c; f.push(s); let p = open(.network, f, tab: 1); find(find(p, Items.self)[0], Press.self).forEach { $0.over(true) }; fits(p, "网络 \(c ?? "") \(l)") }
        }
    }
    @Test func 只有该读的才要读() {
        for t in Topic.allCases { let n = open(t, Fixture.idle.feed()).needs; #expect(n.contains(.basics) && n.contains(.procs) && n.contains(.frameRate) == (t == .gpu) && n.contains(.ping) == (t == .network)) }
    }
    /// 整张和里面的每一块都要放掉，漏一块的话，开关几百次就多出几十 MB
    @Test func 关掉就放掉() {
        struct Weak { weak var it: NSView? }
        for t in Topic.allCases { for i in tabs(t) {
            let f = Kind.disks.feed(.busy); var all: [Weak] = []; func note(_ v: NSView) { all.append(Weak(it: v)); v.subviews.forEach(note) }
            autoreleasepool { let p = open(t, f, tab: i); p.refresh(f); note(p) }; let left = all.compactMap(\.it); #expect(all.count > 10 && left.isEmpty, "\(t) \(i) 还留着 \(left)")
        } }
        // 换着看的，换下来的那块也要放掉
        let f = Kind.disks.feed(.busy); for t in [Topic.temperature, .disk, .network] { let p = autoreleasepool { open(t, f) }; weak var old: NSView?; autoreleasepool { old = find(p, Floor.self).first; find(p, Segments.self)[0].subviews.compactMap { $0 as? Press }.last?.onPress?() }; #expect(old == nil && find(p, Floor.self).count == 1, "\(t)") }
    }
    /// 数没变时再刷新一次，不重画、不加动画
    @Test(arguments: Topic.allCases) func 没变就不重画(_ t: Topic) {
        for i in tabs(t) {
            let f = Fixture.busy.feed(), page = open(t, f, tab: i), was = Motion.forcedOff; Motion.forcedOff = false; defer { Motion.forcedOff = was }
            for _ in 0..<2 { page.refresh(f) }; each(page) { l, _ in l.displayIfNeeded(); l.removeAllAnimations() }; page.refresh(f)
            var busy: [String] = []; each(page) { l, at in if l.needsDisplay() || !(l.animationKeys() ?? []).isEmpty { busy.append("\(type(of: l)) \(at) \(l.animationKeys() ?? [])") } }
            #expect(busy.isEmpty, "\(t) \(i)")
        }
    }
    /// 画上去的字，读屏软件都要念得到。共用的图和进程列表归 Kit 管，这里不查
    @Test func 读屏软件念得到() {
        for t in Topic.allCases { for i in tabs(t) { for k in [Kind.plain, .nothing, .offline, .disks, .noBattery] {
            func heard(_ v: NSView) -> String { (v is Spoken || v is Press ? [v.accessibilityLabel(), v.accessibilityValue() as? String].compactMap { $0 }.joined() : "") + v.subviews.map(heard).joined() }
            func walk(_ v: NSView) {
                guard !v.isHidden, type(of: v) == Box.self || v is Reel || v is NSScrollView || !String(reflecting: type(of: v)).hasPrefix("Kit.") else { return }
                // 会念的，里面的字都得念；不会念的，直接写在它身上的字得有别人替它念。横轴（高 14 的那条）不用念
                func plain(_ s: String) -> String { s.filter { !$0.isWhitespace && $0 != "，" } }
                let whole = v is Spoken || v is Press, all = plain(heard(v))
                for s in seen(v, deep: whole) where v.frame.height != 14 && !all.contains(plain(s.text)) { Issue.record("\(t) \(i) \(k) 念不到：\(s.text)") }
                if !whole { v.subviews.forEach(walk) }
            }
            walk(open(t, k.feed(.busy), tab: i))
        } } }
    }
    @Test func 左上回面板_右上看这一项的历史() {
        for t in Topic.allCases { for i in tabs(t) {
            var back = 0, went: (WindowPage, Metric?)?, act = PanelActions(); act.back = { back += 1 }; act.open = { went = ($0, $1) }
            let p = open(t, Fixture.idle.feed(), helped(), act, tab: i); button(p, "回面板")?.onPress?(); button(p, "查看")?.onPress?(); #expect(back == 1 && went?.0 == .history && went?.1 == (t == .temperature && i == 2 ? .power : t.metric))
        } }
    }
    @Test func 列几个照设置() {
        func rows(_ t: Topic, _ n: Int?) -> Int { var h = DetailHelp(); if let n { h.rows = n }; let names = Set(Fixture.busy.procs.all.map(\.name)); return seen(open(t, Fixture.busy.feed(), h, tab: t == .temperature ? 2 : 0)).count { names.contains($0.text) } }
        for t in Topic.allCases { let most = Fixture.busy.feed().top(t == .cpu ? .cpu : t == .gpu ? .gpu : t == .memory ? .memory : t == .disk ? .io : t == .network ? .net : .power, 99).count; #expect(rows(t, nil) == min(8, most) && rows(t, 3) == min(3, most) && rows(t, 15) == min(15, most) && most > 3, "\(t)") }
    }
    /// 设置里选了“按单个核算”，名单里的 CPU 乘上有几个核；别的名单不变，整台电脑的数也不变
    @Test func CPU能按单个核算() {
        func said(_ t: Topic, _ n: Int) -> [String] { var h = helped(); h.cores = n; let p = open(t, Fixture.busy.feed(), h, tab: t == .temperature ? 2 : 0); return find(p, ProcList.self)[0].rows.compactMap { $0.accessibilityLabel() } + [find(p, Lead.self).first?.words ?? ""] }
        let top = Fixture.busy.feed().top(.cpu, 1)[0].cpu ?? 0, all = said(.cpu, 12); #expect(top > 0 && all[0].contains(Format.by(.cpu, top * 12).text) && said(.cpu, 1)[0].contains(Format.by(.cpu, top).text) && all.last == said(.cpu, 1).last)
        for t in Topic.allCases where t != .cpu && t != .network { #expect(said(t, 12) == said(t, 1), "\(t)") }
    }
}

@Suite struct 缺东西的时候 {
    @Test func 一样都读不到() {
        for t in Topic.allCases where t != .battery { for i in tabs(t) { let p = open(t, Kind.nothing.feed(.idle), tab: i); #expect(says(p, "无法读取") || says(p, "正在读"), "\(t) \(i)"); #expect(!seen(p).contains { $0.text == "—" && $0.height > 12 }, "\(t) \(i) 大字号的横线像一根黑杠") } }
    }
    /// 设置里关掉的类，别的细项里借它的那几格跟着不见，不写“读不到”
    @Test func 关掉的类别处也不露着() {
        func page(_ t: Topic, off: Topic, tab: Int = 0) -> PanelPage {
            let f = Fixture.idle.feed(); var s = f.now, h = helped(); h.off = [off]
            switch off {
            case .temperature: s.sensors = []; s.fans = []; s.cpu.temperature = nil; s.gpu.temperature = nil
            case .battery: s.battery = nil; s.power = Power()
            default: let heat = s.cpu.temperature; s.sensors += s.cpu.cores.enumerated().map { Sensor(id: "c\($0)", kind: .temperature, name: "\($1.kind.name) \($0)", value: $1.temperature) }; s.cpu = CPU(); s.cpu.temperature = heat
            }
            f.load(s, trail: f.trail, procs: f.procs, day: f.day); return open(t, f, h, tab: tab)
        }
        let cpu = page(.cpu, off: .temperature), gpu = page(.gpu, off: .temperature)
        #expect(!seen(cpu).contains { $0.text.contains("°") } && !says(cpu, "颜色表示温度") && says(cpu, "高度表示占用"))
        func missing(_ p: PanelPage) -> Int { seen(p).count { $0.text == "无法读取" } }
        #expect(!says(gpu, "温度") && says(gpu, "功耗") && missing(gpu) == missing(open(.gpu, Fixture.idle.feed())))
        // 关了电池那一类就没有整机功耗，“功耗”那一块只剩名单，看历史也不去它那儿
        for i in 0..<3 { let p = page(.temperature, off: .battery, tab: i); #expect(!says(p, "整机功耗") && !says(p, "今天用电") && !says(p, "今天的功耗") && says(p, "耗电最高") == (i == 2), "\(i)") }
        // 关了 CPU，每个核的温度还算温度那一类，照写
        let part = page(.temperature, off: .cpu), all = page(.temperature, off: .cpu, tab: 1); #expect(says(part, "性能核") && says(part, "能效核") && says(all, "性能核 1") && says(all, "CPU 平均") && !says(all, "CPU 平均 —"))
    }
    @Test("帧数要读两次才有：刚打开先写“—”，过两秒还没有才说读不到") func framesComeLater() {
        let f = Fixture.idle.feed()
        func load(_ fps: Double?, after t: Double) { var s = f.now; s.gpu.framesPerSecond = fps; s.time = Date() + t; f.load(s, trail: f.trail, procs: f.procs, day: f.day) }
        load(nil, after: 0); let p = open(.gpu, f); func cell() -> String { find(p, Facts.self)[0].words.split(separator: "\n").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? "" }
        #expect(cell() == "屏幕 —"); load(77, after: 0.5); p.refresh(f); #expect(cell() == "屏幕 77 帧/秒"); load(nil, after: 3); p.refresh(f); #expect(cell() == "屏幕 无法读取")
    }
    @Test func 没有电池() { let p = open(.battery, Kind.noBattery.feed(.idle)); #expect(says(p, "这台电脑没有电池") && says(p, "耗电最高") && !says(p, "充电循环") && !says(p, "当前")) }
    /// 暂停着重开电脑，一份数都没有。也不能就说没有电池
    @Test func 有电池_还没读到() { let p = open(.battery, Kind.nothing.feed(.idle)); #expect(says(p, "充电循环") && says(p, "无法读取") && !says(p, "没有电池")) }
    @Test func 没有风扇() {
        for i in 0..<3 { #expect(!says(open(.temperature, Kind.noFan.feed(.busy), tab: i), "风扇"), "\(i)") }; let q = open(.temperature, Fixture.busy.feed()); #expect(says(q, "温度和风扇") && says(q, "零件和风扇") && says(q, "左风扇"))
        // 空出来的地方给曲线
        func high(_ k: Kind) -> CGFloat { find(open(.temperature, k.feed(.busy)), DayGraph.self)[0].frame.height }; #expect(high(.plain) == 140 && high(.noFan) > 200)
    }
    @Test func 刚装好还没有曲线() { #expect(says(open(.temperature, Kind.empty.feed(.idle)), "刚开始记")); #expect(!says(open(.temperature, Kind.fresh.feed(.idle)), "刚开始记")) }
    /// 走本地代理、本机里互相传时，一个软件能比总网速还快，要写明，不然像读错了
    @Test func 谁在用网络写明本机里的也算() { for t in Topic.allCases { let p = open(t, Fixture.busy.feed()); #expect(says(p, "包含本机内部传输") == (t == .network), "\(t)"); if t == .network { #expect(find(p, Head.self).contains { $0.words == "网络占用最高 包含本机内部传输" }) } } }
    @Test func 接网线时没有无线那几样() { let p = open(.network, Kind.wired.feed(.idle), tab: 1); #expect(says(p, "有线") && !says(p, "Wi‑Fi") && !says(p, "噪声") && !says(p, "信道")) }
    /// 断网满十秒才变橙，几秒就连回去的不吓人
    @Test func 断网满十秒才变橙() {
        let f = Fixture.idle.feed(), p = open(.network, f), q = open(.network, f, tab: 1); var s = f.now
        func look() -> [CGColor?] { f.push(s); p.refresh(f); q.refresh(f); return [color(p, "无网络"), color(q, "已断网")] + seen(q).filter { $0.text.hasPrefix("尚未恢复") }.map { color(q, $0.text) } }
        s.network.isOnline = false; s.time += 1; #expect(look() == [Ink.light.ink, Ink.light.ink2, Ink.light.ink]); s.time += 9; #expect(look()[0] == Ink.light.ink); s.time += 1; #expect(look() == [Ink.light.warn, Ink.light.warn, Ink.light.warn])
        s.network.isOnline = true; s.time += 1; #expect(look()[0] == nil && !says(p, "无网络"))
    }
    /// 以前断的不列，没断过就说一声上一次是哪天
    @Test func 今天断过网只列今天的() {
        let f = Fixture.idle.feed(), now = f.now.time; var h = helped(); let old = DetailHelp.Outage(start: now - 9 * 86400, end: now - 9 * 86400 + 60), p = open(.network, f, h, tab: 1); #expect(says(p, "2 次") && seen(p).count { $0.text.hasPrefix("断网 ") } == 1)
        h.outages = { [old] }; let q = open(.network, f, h, tab: 1); #expect(says(q, "未断网，上次为 12 月 13 日") && !says(q, "断网 "))
        // 昨天断的、过了零点还没好的，照样列着
        h.outages = { [.init(start: now - 86400, end: nil), old] }; let r = open(.network, f, h, tab: 1); #expect(says(r, "1 次") && says(r, "尚未恢复，已持续"))
    }
    @Test func 没接的忙不露出来() {
        let p = open(.network, Fixture.idle.feed(), DetailHelp()), q = open(.network, Fixture.idle.feed(), DetailHelp(), tab: 1); #expect(says(p, "流量") && !says(p, "日起") && !says(q, "公网 IP") && !says(q, "今天断网") && !says(q, "要允许"))
        // 累计的还没读出来，没有可清的
        var h = helped(); h.traffic = { nil }; #expect(says(open(.network, Fixture.idle.feed()), "日起") && !says(open(.network, Fixture.idle.feed(), h), "日起"))
        // 问不到今天最高的，提示里就不写那半句
        let c = open(.temperature, Fixture.idle.feed(), DetailHelp(), tab: 1), all = tips(c); #expect(all.count > 10 && !all.contains { $0.contains("今天最高") })
    }
}

@Suite struct 算出来的话 {
    @Test func 今天最高和最低() {
        let t = Date(timeIntervalSince1970: 0), f = Feed(); var s = Snapshot(), d = Day(start: t, end: t.addingTimeInterval(180)); s.time = d.end
        func with(_ use: Double?, _ curve: [Double?]) -> (value: Double, when: String)? { s.cpu.user = use; s.cpu.system = use.map { _ in 0 }; d.curves[.cpu] = curve.enumerated().map { Sample(time: t.addingTimeInterval(Double($0) * 60), value: $1) }; f.load(s, trail: Trail(), procs: Procs(), day: d); return f.best(.cpu) }
        #expect(with(20, [30, 90, nil, 40])?.value == 90 && with(20, [30, 90])?.when == Format.clock(t.addingTimeInterval(60))); #expect(with(95, [30, 90])?.value == 95 && with(95, [30, 90])?.when == "刚才"); #expect(with(20, [])?.value == 20 && with(nil, []) == nil)
        d.curves[.battery] = [Sample(time: t, value: 40), Sample(time: d.end, value: 80)]; s.battery = Battery(percent: 60, state: .unplugged); f.load(s, trail: Trail(), procs: Procs(), day: d); #expect(f.best(.battery, lowest: true)?.value == 40)
    }
    /// 磁盘的写和读、网络的上传和下载，各写今天最高多少、几点。就写在图的小标题那一行
    @Test func 读写和网速也写今天最高() throws {
        let x = Fixture.idle, f = x.feed(), at = x.now.addingTimeInterval(-3600); var d = Day(start: at, end: x.now); defer { Units.bits = false }
        func peak(_ m: Metric, _ v: Double, _ minute: Int) { d.curves[m] = (0...60).map { Sample(time: at.addingTimeInterval(Double($0) * 60), value: $0 == minute ? v : $0 == 30 ? nil : v / 50) } }
        peak(.diskWrite, 1.5e9, 3); peak(.diskRead, 2.4e9, 44); peak(.netUp, 3.2e6, 17); peak(.netDown, 41e6, 58); f.load(f.now, trail: Trail(), procs: Procs(), day: d)
        func when(_ minute: Int) -> String { Format.clock(at.addingTimeInterval(Double(minute) * 60)) }
        /// 一行小标题：写、最高多少，右边是今天最高、多少、几点
        func highs(_ t: Topic) -> [String] { let all = seen(find(open(t, f), DuoGraph.self)[0]).map(\.text); return all.indices.filter { all[$0] == "今天最高" }.map { all[$0 - 2] + " " + all[$0...($0 + 2)].joined(separator: " ") } }
        #expect(highs(.disk) == ["写 今天最高 1.5 GB/s \(when(3))", "读 今天最高 2.4 GB/s \(when(44))"]); #expect(highs(.network) == ["上传 今天最高 3.2 MB/s \(when(17))", "下载 今天最高 41 MB/s \(when(58))"])
        for t in [Topic.disk, .network] {
            // 和左边“最高”那截字站在同一条线上，靠着图的右边。读屏软件也念得到
            let g = find(open(t, f), DuoGraph.self)[0], all = seen(g), left = all.filter { $0.text.hasPrefix("最高 ") }; #expect(left.count == 2 && all.filter { $0.text == "今天最高" }.map(\.base) == left.map(\.base) && all.filter { $0.right > 357.5 }.count == 2)
            #expect(g.spoken.components(separatedBy: "今天最高 ").count == 3)
        }
        Units.bits = true; #expect(highs(.network)[1].contains("328 Mbps")); Units.bits = false
        // 刚刚这一秒比记下来的都高
        var s = f.now; s.disk.write = 6e9; f.push(s); #expect(highs(.disk)[0] == "写 今天最高 6 GB/s 刚才")
        // 一整天没连上网：0 不算最高。一分钟都没记、现在也读不到：什么都不写
        s.network.down = 0; s.network.up = 0; for m in [Metric.netUp, .netDown] { d.curves[m] = d.curves[m]?.map { Sample(time: $0.time, value: 0) } }; f.load(s, trail: Trail(), procs: Procs(), day: d); #expect(highs(.network).isEmpty && highs(.disk).count == 2)
        #expect(!says(find(open(.disk, Kind.nothing.feed(.idle)), DuoGraph.self)[0], "今天最高"))
    }
    /// 今天的流量、平均功耗是从哪一刻算起的。断开 3 小时以上才另起一天，所以半夜还开着时，那一刻在昨天
    @Test func 今天从几点算起() {
        let zero = Calendar.current.startOfDay(for: Fixture.idle.now)
        /// from、to 是起点和现在离 0 点多少分钟，负的是昨天。给出那一页上写着的几句，从上往下
        func say(_ from: Double, _ to: Double, _ t: Topic = .network, _ kind: Kind = .plain) -> [String] {
            let f = kind.feed(.idle); var d = f.day; d.start = zero + from * 60; d.end = zero + to * 60; f.load(f.now, trail: f.trail, procs: f.procs, day: d)
            let p = open(t, f, DetailHelp(), tab: t == .temperature ? 2 : 0); fits(p, "\(t) \(from)"); return seen(p).map(\.text).filter { $0.contains("起") || $0.lowercased().contains("since") || $0.contains("from") }
        }
        #expect(say(5, 146) == ["“今天”自 0:05 起"] && say(5, 146, .network, .wired) == ["“今天”自 0:05 起"] && say(5, 146, .temperature) == ["整机，自 0:05 起"])
        #expect(say(-175, 146) == ["“今天”自昨天 21:05 起"] && say(-175, 146, .temperature) == ["整机，自昨天 21:05 起"])
        // 刚装好，起点就是现在
        #expect(say(146, 146) == ["“今天”自 2:26 起"] && say(146, 146, .temperature) == ["整机，自 2:26 起"])
        inEnglish {
            #expect(say(5, 146) == ["Today counts from 0:05"] && say(5, 146, .temperature) == ["Whole Mac, since 0:05"])
            // “Whole Mac”和“yesterday”一起放不下，留后一个
            #expect(say(-662, 146) == ["Today counts from yesterday, 12:58"] && say(-662, 146, .temperature) == ["Since yesterday at 12:58"])
            // 世界时钟念出来的，照那一页设的小时制，上午下午跟在后面
            #expect(WorldClock.time(zero + 63_720, .current, .h12) == "5:42 PM")
        }
    }
    @Test func 开着细项过了零点_起点改口说昨天() {
        let zero = Calendar.current.startOfDay(for: Fixture.idle.now), f = Fixture.idle.feed(); var d = f.day; d.start = zero - 175 * 60
        func turn(_ end: Date) { d.end = end; f.load(f.now, trail: f.trail, procs: f.procs, day: d) }
        turn(zero - 60); let pages = [open(.network, f), open(.temperature, f, tab: 2)]; #expect(pages.allSatisfy { says($0, "自 21:05 起") })
        turn(zero + 60); for p in pages { p.refresh(f); #expect(says(p, "自昨天 21:05 起")) }
    }
    @Test func 位数变短先留十次() { var h = Held(); #expect(h.digits(Amount("100")) == 3); for _ in 0..<9 { #expect(h.digits(Amount("99")) == 3) }; #expect(h.digits(Amount("99")) == 2) }
    @Test func 电池还能用多久() {
        let f = Feed(); func say(_ m: Double?, _ s: Battery.State) -> String { var n = Snapshot(); n.battery = Battery(percent: 50, state: s, minutes: m); f.push(n); return BatteryPage.say(f).text }
        #expect(say(35, .unplugged) == "剩余 35 分钟" && say(150, .unplugged) == "剩余 2 小时 30 分钟" && say(120, .charging) == "再过 2 小时充满"); #expect(say(nil, .unplugged) == "使用电池" && say(nil, .charging) == "正在充电" && say(nil, .plugged) == "已接电源")
    }
    @Test func 充放电写方向不写负号() { var b = Battery(percent: 50, state: .unplugged); b.volts = 11.6; b.amps = -7.7; let r = BatteryPage.rest(b); #expect(r.map(\.name) == ["充放电", "电压", "电流"] && r[0].note == "正在放电" && r[0].values[0].text == "89 W" && r[2].values[0].text == "7.7 A") }
    @Test func 硬盘寿命() { #expect(DiskPage.life(nil) == "" && DiskPage.life(2).contains("98%") && DiskPage.life(95).contains("应备份") && DiskPage.life(130).contains("0%")) }
    @Test func 几块盘加得起来() { #expect(DiskPage.size(761e9).text == "761 GB" && DiskPage.size(0.4e9).text == "0 GB" && DiskPage.size(1.2e12).text == "1.2 TB") }
    @Test func 信号和国家() { #expect(NetworkPage.minus(-58.4) == "−58" && NetworkPage.minus(3) == "3"); #expect(NetworkPage.country(nil) == "" && NetworkPage.country("日本") == "日本" && NetworkPage.country("JP").count > 0 && NetworkPage.country("JP") != "JP") }
    /// 界面换成英文，国家和日期跟着换，不管系统是哪种语言
    @Test func 国家和日期跟着界面的语言() {
        func written() -> [String] { [NetworkPage.country("JP"), seen(open(.network, Fixture.idle.feed())).last { $0.text.hasSuffix("起") }?.text ?? ""] }
        defer { Tongue.use(.zh) }; Tongue.use(.zh); let zh = written(); Tongue.use(.en); let en = written()
        #expect(zh[0] == "日本" && en[0] == "Japan" && zh[1].contains(" 月 ") && en[1].hasSuffix("起") && !en[1].contains("月"))
    }
    @Test func 风扇能写转速也能写百分比() { var v = Fan(name: "左风扇", rpm: 1350, max: 5400); #expect(v.speed(false)?.text == "1350 转" && v.speed(true)?.text == "25%"); v.rpm = 0; #expect(v.speed(true)?.text == "停转"); v.rpm = nil; #expect(v.speed(true) == nil) }
}

@Suite struct 传感器 {
    @Test func 每个零件取最热的一处() {
        let l = Part.lines(Fixture.busy.snapshot); #expect(l.first?.name == "性能核" && l.first?.value.text == "101°" && l.first?.level == .hot); #expect(l.first { $0.name == "电池" }?.value.text == "33°" && !l.contains { $0.name == "超级核" })
    }
    @Test func 闲着写横线_读不到才写读不到() {
        var s = Snapshot(); s.cpu.cores = [.init(kind: .performance, use: 0)]; #expect(Part.lines(s).first?.value.text == "无法读取"); s.cpu.temperature = 40; #expect(Part.lines(s).first?.value.text == "—")
    }
    @Test func 每个都有名字和用途() {
        var s = Snapshot(); s.sensors = [Sensor(id: "Tp01", kind: .temperature, name: "性能核 1", value: 40), Sensor(id: "TZZZ", kind: .temperature, name: "TZZZ", value: 41), Sensor(id: "PSTR", kind: .power, name: "整机", value: 9), Sensor(id: "ID0R", kind: .current, name: "电源输入", value: 1.4), Sensor(id: "VD0R", kind: .voltage, name: "电源输入", value: 28)]
        s.fans = [Fan(name: "左风扇", rpm: 1350, max: 5400), Fan(name: "右风扇", rpm: 1400, max: 5400)]; s.fans[0].min = 1350; s.fans[1].min = 1350; s.fans[1].target = 3000
        func say(_ c: SensorClass) -> [String] { c.all(s).map { $0.name + " " + $0.note } }
        #expect(say(.temperature) == ["性能核 1 看哪个核最热", "TZZZ 苹果未公开用途"] && say(.power) == ["整机 整机功耗"] && say(.current) == ["电源输入 充电器当前供电"] && say(.voltage) == ["电源输入 怀疑充电器或供电有问题时"])
        #expect(say(.fan) == ["左风扇 转速范围 1350 到 5400", "右风扇 正在调至 3000 转"] && SensorClass.fan.all(s).map(\.metric) == [.fan(0), .fan(1)] && SensorClass.power.all(s)[0].metric == Metric("PSTR"))
    }
    /// 对照表里认得的每一种，写进一格都写得下，中文英文都是。写了短名字的，停上去有全名
    @Test func 认得的每一种都写得下() {
        let hot = ["CPU efficiency core 12", "CPU performance core 12", "CPU super core 12", "CPU core 12", "CPU package", "CPU heatsink", "CPU proximity", "GPU 12", "GPU heatsink", "GPU proximity", "Memory 12", "Airflow left", "Airflow right", "Airport", "NAND", "Battery 2", "Display", "Display backlight", "Thunderbolt left 1", "Thunderbolt right 2", "Mainboard", "Ambient", "Thermal zone 12", "Tp0x"]
        let flow = ["DC In", "12V rail", "Display", "Display backlight", "Thunderbolt left 1", "Thunderbolt right 2", "Battery", "System total", "Memory", "CPU core 2"]
        let f = Fixture.busy.feed(); var s = f.now; s.sensors = [(Sensor.Kind.temperature, hot), (.voltage, flow), (.current, flow), (.power, flow)].flatMap { k, l in l.enumerated().map { Sensor(id: "\(k)\($0)", kind: k, name: SensorNames.chinese($1).name, value: k == .temperature ? 104 : 12.5) } }
        both { l in
            f.push(s); let p = open(.temperature, f, tab: 1); fits(p, "全部传感器 \(l)"); let cells = find(p, SensorGrid.self)[0].subviews.compactMap { $0 as? Press }; #expect(cells.count == hot.count + flow.count * 3 + s.fans.count)
            for c in cells { let name = seen(c)[0].text, full = c.accessibilityLabel() ?? "", first = (c.tipText ?? "").split(separator: #/。|\. /#).first ?? ""; #expect(full.hasPrefix(name + " ") || full.hasPrefix(first + " "), "\(name)：\(full)，\(c.tipText ?? "")") }
        }
    }
    @Test func 停上去写用途和今天最高_点了去看历史() throws {
        var went: [(WindowPage, Metric?)] = [], act = PanelActions(), asked: [[Metric]] = [], h = helped(); act.open = { went.append(($0, $1)) }
        let f = Fixture.idle.feed(); var s = f.now; s.sensors = [Sensor(id: "Tp01", kind: .temperature, name: "性能核 1", value: 40), Sensor(id: "Tg05", kind: .temperature, name: "GPU 1", value: 70), Sensor(id: "PSTR", kind: .power, name: "整机", value: 9)]; f.push(s)
        h.highs = { asked.append($0); return [Metric("Tp01"): 96, Metric("Tg05"): 62, .fan(0): 4200] }; let p = open(.temperature, f, h, act, tab: 1)
        func tip(_ name: String) -> String { button(p, name)?.tipText ?? "" }
        // 现在比记下来的还高，今天最高就是现在；库里没有的不写
        #expect(tip("性能核 1") == "看哪个核最热。今天最高 96°" && tip("GPU 1").hasSuffix("。今天最高 70°") && tip("整机") == "整机功耗" && tip("左风扇").hasSuffix("。今天最高 4200 转"))
        // 停在小标题上：几个、最热的是谁、一共几个
        #expect(tips(p).contains("2 个，均正常，最热为GPU 1。共 3 个传感器"))
        for n in ["性能核 1", "整机", "右风扇"] { try #require(button(p, n)).onPress?() }; #expect(went.map(\.0) == [.history, .history, .history] && went.map(\.1) == [Metric("Tp01"), Metric("PSTR"), .fan(1)])
        // 一分钟里只问一次，问的是列着的这几样
        #expect(asked.count == 1 && Set(asked[0]) == [Metric("Tp01"), Metric("Tg05"), Metric("PSTR"), .fan(0), .fan(1)]); p.refresh(f); #expect(asked.count == 1); var d = f.day; d.end += 60; f.load(s, trail: f.trail, procs: f.procs, day: d); p.refresh(f); #expect(asked.count == 2)
        // 开着别的块不问
        let q = open(.temperature, f, h, act); d.end += 60; f.load(s, trail: f.trail, procs: f.procs, day: d); q.refresh(f); #expect(asked.count == 2)
    }
    @Test func 零写成0_负的用真正的减号() {
        #expect(SensorClass.current.amount(0).text == "0 A" && SensorClass.voltage.amount(-0.02).text == "0 V" && SensorClass.current.amount(-1.24).text == "−1.2 A" && SensorClass.power.amount(-3).text == "−3 W")
        #expect(SensorClass.current.amount(0.1).text == "0.1 A" && SensorClass.power.amount(0).text == "0 W" && SensorClass.fan.amount(1350).text == "1350 \(L("转"))")
    }
    /// 传感器少了几个、全没了、又回来，格子重新排，一个不多一个不少
    @Test func 名单变了重新排() {
        let f = Fixture.idle.feed(), p = open(.temperature, f, tab: 1), grid = find(p, SensorGrid.self)[0]; func names() -> [String] { grid.subviews.compactMap { ($0 as? Press).map { seen($0)[0].text } } }
        let was = names(), high = grid.frame.height; var s = f.now; let gone = s.sensors.removeFirst().title; f.push(s); p.refresh(f); #expect(was.contains(gone) && names().sorted() == was.filter { $0 != gone }.sorted()); fits(p, "少一个")
        s.sensors = []; s.fans = []; f.push(s); p.refresh(f); #expect(names().isEmpty && says(p, "无传感器读数") && grid.frame.height == 16); f.push(Fixture.idle.snapshot); p.refresh(f); #expect(names() == was && grid.frame.height == high && !says(p, "无传感器读数"))
    }
    @Test func 分成三列_不把一组拆开_最高的一列尽量矮() {
        #expect(SensorGrid.split([0, 8, 4, 3, 6]) == [8, 7, 6] && SensorGrid.split([6, 12, 0, 4, 6]) == [10, 10, 8]); #expect(SensorGrid.split([0, 0, 0, 0, 0]) == [0, 0, 0] && SensorGrid.split([0, 0, 0, 0, 1]).reduce(0, +) == 1)
        // 怎么来都一个不少，最高的一列不比平着分高出两个
        for a in 0...9 { for b in stride(from: 0, through: 30, by: 3) { for c in [0, 1, 5, 14] { let g = [a, b, c, a % 4, 6], n = g.reduce(0, +), r = SensorGrid.split(g); #expect(r.count == 3 && r.reduce(0, +) == n && r.max()! <= (n + 2) / 3 + 1 && r.allSatisfy { $0 >= 0 }, "\(g) \(r)") } } }
    }
    /// 同一个单位的横条要能比长短：满格是里面最高的往上取一档，开着的时候只会变大
    @Test func 一组横条用一把尺子() {
        var r = Ruler([15, 20, 30, 50]); func full(_ v: [Double]) -> Double { r.fit(v); return r.full }; #expect(full([12.5, 3]) == 15 && full([12.5, 27.8]) == 30 && full([1]) == 30 && full([-44]) == 50 && full([80]) == 80)
        var none = Ruler([]); none.fit([]); #expect(none.full == 0)
        // 画出来：满格写在组名后面，两条的长短和数成比例
        let f = Fixture.idle.feed(); var s = f.now; s.sensors = [Sensor(id: "a", kind: .voltage, name: "电源输入", value: 28), Sensor(id: "b", kind: .voltage, name: "12V 供电", value: 14)]; f.push(s); let p = open(.temperature, f, DetailHelp(), tab: 1); #expect(says(p, "上限 30 V"))
        s.sensors[0].value = 12; f.push(s); p.refresh(f); #expect(says(p, "上限 30 V")); #expect(says(open(.temperature, f, DetailHelp(), tab: 1), "上限 15 V"))
    }
    /// 没有能效核的机型，就算传感器里有叫这个名字的，也不列出来；关了 CPU 那一类才去传感器里找
    @Test func 有核的机型照核来列() {
        var s = Snapshot(); s.cpu.temperature = 50; s.cpu.cores = [.init(kind: .performance, use: 1, temperature: 50)]; s.sensors = [Sensor(id: "a", kind: .temperature, name: "能效核 1", value: 40)]
        #expect(Part.lines(s).map(\.name) == ["性能核"]); s.cpu.cores = []; #expect(Part.lines(s).map(\.name) == ["能效核"])
    }
}

@Suite(.serialized) struct 能点的 {
    @Test func 点一下复制() throws { var got: [String] = [], h = helped(); h.copy = { got.append($0) }; let p = open(.network, Fixture.idle.feed(), h, tab: 1), b = try #require(button(p, "本机 IP")); b.onPress?(); #expect(got == ["192.0.2.10"]); b.over(true); #expect(says(p, "已复制")) }
    @Test func 公网地址点了才查_没查到能再点() async throws {
        var asked = 0, h = helped(); h.findAddress = { asked += 1; return asked == 1 ? nil : ("203.0.113.58", "JP") }; let f = Fixture.idle.feed(), p = open(.network, f, h, tab: 1)
        func wait(_ text: String) async { for _ in 0..<200 where !says(p, text) { try? await Task.sleep(for: .milliseconds(5)) } }
        p.refresh(f); #expect(asked == 0 && says(p, "点击查询")); try #require(button(p, "公网 IP")).onPress?(); #expect(says(p, "正在查询…")); await wait("查询失败"); #expect(asked == 1 && says(p, "查询失败"))
        button(p, "公网 IP")?.onPress?(); await wait("203.0.113.58"); #expect(asked == 2 && says(p, "203.0.113.58"))
        // 采集把查到的写进读数，换了网就没有了
        var n = f.now; n.network.publicAddress = "203.0.113.58"; f.push(n); p.refresh(f); #expect(says(p, "203.0.113.58")); n.network.publicAddress = nil; n.network.address = "192.0.2.200"; f.push(n); p.refresh(f); #expect(!says(p, "203.0.113.58") && says(p, "点击查询"), "那是旧网络的")
    }
    /// 在 VPN 软件里换个出口，自己认不出来，要能再查一次
    @Test func 公网地址查到了还能再查一次() async throws {
        var next: (address: String, country: String?)? = ("203.0.113.77", "JP"), h = helped(); h.findAddress = { next }; let f = Fixture.idle.feed(), p = open(.network, f, h, tab: 1)
        func wait(_ text: String) async { for _ in 0..<200 where !says(p, text) { try? await Task.sleep(for: .milliseconds(5)) } }
        /// 读数里写着这个
        func read(_ a: String?) { var n = f.now; n.network.publicAddress = a; n.network.country = a.map { _ in "CN" }; f.push(n); p.refresh(f) }
        func arrows(_ v: NSView) -> [Press] { ((v as? Press).map { $0.accessibilityLabel() == "重新查询" && !$0.isHidden ? [$0] : [] } ?? []) + v.subviews.flatMap(arrows) }
        #expect(arrows(p).isEmpty, "还没查过"); read("203.0.113.58"); let b = try #require(arrows(p).first); #expect(arrows(p).count == 1 && b.alphaValue == 0); button(p, "公网 IP")?.over(true); #expect(b.alphaValue == 1, "鼠标停着才露出来"); button(p, "公网 IP")?.over(false); #expect(b.alphaValue == 0)
        // 读数要过一会儿才跟上，这中间写新的
        b.onPress?(); #expect(says(p, "正在查询…") && !says(p, "203.0.113.58") && arrows(p).isEmpty); await wait("203.0.113.77"); p.refresh(f); #expect(says(p, "203.0.113.77") && says(p, "日本") && !says(p, "203.0.113.58")); read("203.0.113.77"); #expect(says(p, "203.0.113.77") && says(p, "中国"))
        // 又查一次，还是它；后来换了网
        b.onPress?(); await wait("日本"); #expect(says(p, "203.0.113.77")); read(nil); #expect(says(p, "点击查询") && !says(p, "203.0.113.77"))
        // 这回没查到，读数里那个过一会儿才清掉。后来定时查的查到了
        read("203.0.113.77"); next = nil; b.onPress?(); await wait("查询失败"); p.refresh(f); #expect(says(p, "查询失败") && !says(p, "203.0.113.77")); read(nil); #expect(says(p, "查询失败")); read("203.0.113.99"); #expect(says(p, "203.0.113.99") && !says(p, "查询失败"))
    }
    /// 第二行从哪天算起，由设置里挑；一年多以前的写明是哪年
    @Test func 流量写从哪天算起() {
        let now = Fixture.idle.feed().now.time; var h = helped()
        for (days, year) in [(1.0, false), (28, false), (366, false), (367, true), (900, true)] {
            let t = now.addingTimeInterval(-days * 86_400), day = Calendar.current.dateComponents([.year, .month, .day], from: t); h.traffic = { .init(since: t, down: 84.2e9, up: 5.1e9) }
            let want = (year ? "\(day.year!) 年 " : "") + "\(day.month!) 月 \(day.day!) 日起", p = open(.network, Fixture.idle.feed(), h), all = seen(p).map(\.text)
            #expect(all.contains(want) && all.contains("今天") && button(p, "清零") == nil, "\(days) 天前：\(all.filter { $0.contains("起") })")
        }
    }
    /// 写成字的读数：停转、没有、读不到……一律 12 号、中等粗细，不照数字那么大。
    /// 两处“读不到”不是读数，是小字说明：读写图右上角写“最高多少”的地方，地址里和“要允许才有”一类的提示
    @Test func 写成字的读数一个样() {
        let words: Set = ["停转", "无", "无网络", "未连接", "无法读取"]; var met: Set<String> = []
        for t in Topic.allCases { for k in Kind.allCases { for x in Fixture.allCases { for i in tabs(t) {
            let p = open(t, k.feed(x), tab: i); find(p, DuoGraph.self).forEach { $0.isHidden = true }
            for (text, font) in fonts(p) where words.contains(text) && !(t == .network && i == 1) { met.insert(text); #expect(font == Fonts.text(12, .medium), "\(t) \(i) \(k) \(x)：\(text) \(font.pointSize)") }
        } } } }
        #expect(met.isSuperset(of: ["停转", "无", "无法读取"]), "\(met)")
    }
    @Test func 去要授权要点了才去() throws { var got: [DetailHelp.Permission] = [], h = helped(); h.ask = { got.append($0) }; let p = open(.network, Fixture.idle.feed(), h, tab: 1); button(p, "网络名 ")?.onPress?(); #expect(got.isEmpty && button(p, "网络名 ") != nil, "只有后面那几个字能点"); try #require(button(p, "网络名，")).onPress?(); try #require(button(p, "到路由器，")).onPress?(); #expect(got == [.location, .localNetwork]) }
    /// 名单装在滚动框里，弹窗要盖住整张，答了才叫外面去退
    @Test func 点退出先问一句_答了才叫外面去退() throws {
        func quit(_ p: PanelPage) -> Press? { find(p, Press.self).first { $0.accessibilityLabel()?.hasPrefix("退出 ") == true } }
        var got: [String] = [], act = PanelActions(); act.quit = { got.append($0.name) }; let p = open(.cpu, Fixture.busy.feed(), helped(), act), b = try #require(quit(p)); b.onPress?(); #expect(got.isEmpty)
        let card = try #require(p.subviews.compactMap { $0 as? Ask }.first); #expect(card.frame == p.bounds && card.face.frame.midX == 200 && card.face.frame.width == 336); card.yes(); #expect(got.count == 1 && !p.subviews.contains { $0 is Ask })
        // 换到另一块，问着的收起来
        let q = open(.temperature, Fixture.busy.feed(), helped(), act, tab: 2); try #require(quit(q)).onPress?(); #expect(q.subviews.contains { $0 is Ask }); button(q, "全部传感器")?.onPress?(); #expect(!q.subviews.contains { $0 is Ask } && got.count == 1)
    }
    /// 名单在最底下，屏幕矮时页自己滚。不管滚到哪、点哪一行，弹窗都在露着的那一块的正中间，整张露着
    @Test func 弹窗整张露得出来() throws {
        for (t, i) in [(Topic.cpu, 0), (.gpu, 0), (.memory, 0), (.battery, 0), (.temperature, 2), (.disk, 0), (.network, 0)] { for room in [675.0, 600, 420] {
            let p = open(t, Fixture.busy.feed(), tab: i, room: room), all = Box(400, room), roll = ThinScroll(), w = NSWindow(contentRect: all.frame, styleMask: .borderless, backing: .buffered, defer: true)
            w.isReleasedWhenClosed = false; w.contentView = all; roll.frame = all.bounds; all.addSubview(roll); roll.documentView = p; var asked = 0
            for r in find(p, ProcList.self)[0].rows { for b in r.buttons where b.convert(b.bounds, to: p).maxY <= room - 8 {
                b.onPress?(); let a = try #require(all.subviews.last as? Ask, "\(t) \(room)"); asked += 1; #expect(a.frame == all.bounds && a.face.frame.midX == 200 && a.face.frame.midY == (room / 2).rounded() && a.face.frame.minY > 60, "\(t) \(room)：\(a.face.frame)")
            } }
            #expect(asked > 1 || room < 600, "\(t) \(room)")
        } }
    }
    @Test func 外接盘能推出_自带的不能() { let p = open(.disk, Kind.disks.feed(.idle), tab: 1); #expect(button(p, "推出 一块名字") != nil && button(p, "推出 Macintosh HD") == nil && button(p, "在访达里打开 Macintosh HD") != nil) }
    /// 念得出来的那几句：共多少、什么盘、速度、健康
    private func told(_ p: PanelPage, _ name: String) -> String { button(p, "在访达里打开 " + name)?.accessibilityValue() as? String ?? "" }
    @Test func 速度写在上面那块以外的盘上() {
        let f = Kind.disks.feed(.idle); var s = f.now; s.disk.volumes[0].write = 321e6; s.disk.volumes[1].write = 654e6; f.push(s); let p = open(.disk, f, tab: 1), one = s.disk.volumes[1].name; #expect(told(p, one).contains("写 654 MB/s，读 2.8 GB/s") && says(p, "654") && !told(p, "Macintosh HD").contains("写 ") && !says(p, "321"))
        s.disk.chosen = s.disk.volumes[1].path; f.push(s); p.refresh(f); #expect(told(p, "Macintosh HD").contains("写 321 MB/s") && !told(p, one).contains("写 ") && says(p, "321") && !says(p, "654"))
    }
    @Test func 外接盘多写一行_读写和健康() throws {
        defer { Units.fahrenheit = false }
        /// 第几块读得到什么，0 是自带的那块
        func give(_ of: [Int: (life: Double?, heat: Double?)]) { var s = f.now; for i in s.disk.volumes.indices { s.disk.volumes[i].health = of[i].map { var h = Disk.Health(); h.lifeUsed = $0.life; h.temperature = $0.heat; return h } }; f.push(s) }
        /// 每一块占多高，右边写着什么健康
        func look(_ p: PanelPage) -> (rows: [CGFloat], says: [String]) { (blocks(p).map(\.height), seen(p).map(\.text).filter { $0.hasPrefix("已用寿命 ") || $0.hasPrefix("温度 ") }) }
        func blocks(_ p: PanelPage) -> [CGRect] { find(p, Press.self).filter { $0.accessibilityLabel()?.hasPrefix("在访达里打开") == true && !($0 is PushButton) }.compactMap { $0.superview?.frame } }
        let f = Kind.disks.feed(.idle), p = open(.disk, f, tab: 1); #expect(look(p) == ([52, 70, 70, 70], []))
        // 只有第二块读得到。自带的那块上面有一整节，不重复写
        give([0: (2, 35), 2: (3, 41)]); p.refresh(f); #expect(look(p) == ([52, 70, 70, 70], ["已用寿命 3%，41°"])); fits(p, "外接盘的健康"); #expect(told(p, "一块名字特别特别特别长的盘 2").hasSuffix("，已用寿命 3%，41°") && told(p, "一块名字特别特别特别长的盘 2").contains("型号"))
        // 只读得到一样就只写一样；两样都没有，和读不到一样
        give([1: (nil, 38), 2: (12, nil), 3: (nil, nil)]); p.refresh(f); #expect(look(p).says == ["温度 38°", "已用寿命 12%"])
        // 速度也读不到的，那一行就没有了，后面的跟着往上挪
        var s = f.now; s.disk.volumes[2].read = nil; s.disk.volumes[2].write = nil; f.push(s); give([1: (nil, 38)]); p.refresh(f); #expect(look(p) == ([52, 70, 52, 70], ["温度 38°"])); let y = blocks(p).dropFirst(); for (a, b) in zip(y, y.dropFirst()) { #expect(a.maxY + 18 == b.minY) }

        // 剩不到一成变红，多说一句。和上面“健康”那根条同一个界线
        give([1: (90, 41), 2: (91, 41)]); p.refresh(f); #expect(color(p, "已用寿命 90%，41°") == Ink.light.ink2 && color(p, "已用寿命 91%，41°，寿命将尽") == Ink.light.hot)
        // 最宽的时候也摆得下，型号长到写不下就截型号
        s = f.now; for i in s.disk.volumes.indices { s.disk.volumes[i].model = String(repeating: "特别长的型号", count: 10); s.disk.volumes[i].read = 28.8e9; s.disk.volumes[i].write = 18.8e9 }; f.push(s)
        give([1: (100, 100), 2: (100, 100), 3: (100, 100)]); Units.fahrenheit = true; p.refresh(f); #expect(says(p, "已用寿命 100%，212°")); both { l in fits(open(.disk, f, tab: 1), "外接盘的健康 \(l)") }
    }
    /// 选了外接盘，“硬盘健康”那一节写的是它；自带那块的写到自己那一行里。硬盘盒不给看的，说读不到
    @Test func 外面放外接盘时健康写它的() {
        let f = Kind.disks.feed(.idle); func health(_ life: Double, _ hours: Double) -> Disk.Health { var h = Disk.Health(); h.lifeUsed = life; h.powerOnHours = hours; return h }
        var s = f.now; s.disk.health = health(3, 1111); s.disk.volumes[0].health = s.disk.health; s.disk.volumes[1].health = health(45, 4321); f.push(s); let p = open(.disk, f, tab: 1); func has(_ t: String) -> Bool { seen(p).contains { $0.text.contains(t) } }
        p.refresh(f); #expect(has("剩余寿命 97%") && has("1111") && !has("4321") && has("已用寿命 45%") && !has("已用寿命 3%") && has("外接磁盘") && !has("其他磁盘"))
        s.disk.chosen = s.disk.volumes[1].path; f.push(s); p.refresh(f); #expect(has("剩余寿命 55%") && has("4321") && !has("1111") && has("已用寿命 3%") && !has("已用寿命 45%") && has("其他磁盘") && !has("外接磁盘")); both { l in fits(open(.disk, f, tab: 1), "外面放外接盘 \(l)") }
        s.disk.volumes[1].health = nil; f.push(s); p.refresh(f); #expect(!has("剩余寿命") && !has("1111") && has("无法读取"))
    }
    /// 拔掉一块少一块，全拔了还留着小标题，说插上以后列在这里
    @Test func 拔掉一块就少一块() {
        let f = Kind.disks.feed(.idle), p = open(.disk, f, tab: 1), all = f.now.disk.volumes; func rows() -> Int { find(p, Press.self).count { $0.accessibilityLabel()?.hasPrefix("在访达里打开") == true && !($0 is PushButton) } }
        func plug(_ n: Int) { var s = f.now; s.disk.volumes = Array(all.prefix(n)); f.push(s); p.refresh(f) }
        #expect(rows() == 4 && says(p, "鼠标悬停可打开或推出")); plug(3); #expect(rows() == 3); plug(1); #expect(rows() == 1 && says(p, "外接磁盘") && says(p, "连接后显示在此处") && !says(p, "鼠标悬停可打开或推出")); plug(4); #expect(rows() == 4 && says(p, "鼠标悬停可打开或推出")); fits(p, "又插回来")
    }
}
