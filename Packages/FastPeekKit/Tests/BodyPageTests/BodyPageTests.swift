import AppKit
import Fixture
import Testing
@testable import BodyPage
@testable import Core
@testable import Kit

/// 每个编号的数都不一样：对错了号，一眼就看得出
private func marked(_ change: (inout Snapshot) -> Void = { _ in }) -> Snapshot {
    var s = Snapshot(); let ids = ["TH0x", "TW0P", "TB1T", "TB2T", "TaLP", "TaRF", "TG0H", "PU1R", "PU2R"]
    s.sensors = ids.enumerated().map { Sensor(id: $1, kind: .temperature, name: "", value: 21 + Double($0)) }; change(&s); return s
}
/// 假装读得到口子上接的东西用多少瓦。同步跑完就放回去
private func supplied(_ left: Double?, _ right: Double?, _ run: () -> Void) { let was = Part.Side.supply; defer { Part.Side.supply = was }; Part.Side.supply = { p, _ in p == .left ? left : right }; run() }
private let pro16 = Plan.macBookPro16(Fixture.machine), k = MapView.width / pro16.size.width, light = Ink.window(dark: false)
/// 界面里从外面看不到的那部分
private func inside(_ x: Any, _ name: String) -> Any { Swift.Mirror(reflecting: x).children.first { $0.label == name }!.value }

/// 一张画好的机身图。读屏软件只念图的一句话，写了什么、有哪些线、折角套在哪，要从图层里看
private struct Drawn {
    typealias Row = (text: String, box: CGRect)
    let map: MapView
    init(_ map: MapView) { self.map = map }
    /// watts 是左右雷雳口各接着多少瓦。不写就照平时的来
    init(_ s: Snapshot, _ look: Look = .temperature, pick: Part.ID = .cpu, plan: Plan = pro16, watts: (Double?, Double?)? = nil) {
        _ = NSApplication.shared; Motion.forcedOff = true; let m = MapView(plan, ink: light); map = m
        if let watts { supplied(watts.0, watts.1) { m.show(s, look: look, pick: pick, hover: nil) } } else { m.show(s, look: look, pick: pick, hover: nil) }
    }
    /// 每处字：哪个零件的，占了哪几块（线要让开的地方），一行行写着什么。gap 是每块左右多留的空
    var words: [(part: Part.ID, holes: [CGRect], gap: CGFloat, rows: [Row])] {
        Swift.Mirror(reflecting: inside(map, "captions")).children.map(\.value).map { c in
            let label = inside(c, "label") as! Plan.Label
            return (label.part, inside(c, "holes") as! [CGRect], label.gap, (inside(c, "rows") as! [LiveLine]).map { ((inside($0.line, "runs") as! [TextLine.Run]).map(\.text).joined(separator: " "), $0.line.frame.insetBy(dx: 2, dy: 0)) }.filter { !$0.text.isEmpty })
        }.filter { !$0.holes.isEmpty }
    }
    /// 口子旁边写着的瓦数
    var watts: [Row] { words.filter { $0.part == .ports }.flatMap(\.rows) }
    var lines: [CGPath] { paths(map.layer!) }
    /// 只要等温线
    var rings: [CGPath] { paths(inside(inside(map, "rings"), "layer") as! CALayer) }
    private func paths(_ l: CALayer) -> [CGPath] { ((l as? CAShapeLayer)?.path.map { [$0] } ?? []) + (l.sublayers ?? []).flatMap(paths) }
    var nook: CGRect { (inside(map, "pick") as! CAShapeLayer).path!.boundingBoxOfPath }
}
/// 选中这个零件时，折角的线占的地方
private func nook(_ id: Part.ID) -> CGPath { Nooks.path(pro16.places[id]!.map { $0.scaled(k).insetBy(dx: -6, dy: -6) }).thick(1.25) }
private extension CGPath { func thick(_ w: CGFloat) -> CGPath { copy(strokingWithWidth: w, lineCap: .butt, lineJoin: .miter, miterLimit: 10) } }
/// 中文、英文各跑一遍。同步跑完就换回来，别的测试看不见
private func bothTongues(_ run: (String) -> Void) {
    defer { Tongue.use(.zh) }; run("中文"); Tongue.use(.en, in: Bundle(path: URL(filePath: #filePath).appending(path: "../../../../../App/Shared").standardized.path)!); run("英文")
}

@Suite struct 零件和读数 {
    @Test func 编号对得上零件() {
        let s = marked()
        for (id, part) in [("TH0x", Part.ID.disk), ("TW0P", .wifi), ("TB1T", .battery), ("TaLP", .fan(0)), ("TaRF", .fan(1)), ("TG0H", .sink)] {
            let p = Part.make(part, fans: 2); #expect(p.temperature?(s) == s[Metric(id)], "\(p.name)"); #expect(p.heat?.metric == Metric(id), "\(p.name)的曲线")
        }
    }
    @Test func 左右风扇不能反() {
        let s = marked { $0.fans = [Fan(name: "左", rpm: 1350, max: nil), Fan(name: "右", rpm: 0, max: nil)] }
        #expect(Part.make(.fan(0), fans: 2).name == L("左风扇和风道") && Part.make(.fan(0), fans: 2).use?(s).text == "1350 转"); #expect(Part.make(.fan(1), fans: 2).name == L("右风扇和风道") && Part.make(.fan(1), fans: 2).use?(s) == Amount("停转"))
    }
    @Test func 换成华氏() {
        Units.fahrenheit = true; defer { Units.fahrenheit = false }
        var s = Snapshot(); s.cpu.temperature = 101; s.gpu.temperature = 75; #expect(s[.temperature].text == "214°" && s[.gpuTemperature].text == "167°")
        // 差几度只乘 1.8，不加 32
        #expect(Format.degreeGap(5).text == "9°" && pro16.note(.temperature).contains("每圈相差 9°"))
    }
    @Test func 没有就空着_读不到写一道横() {
        let s = Snapshot(); #expect(Part.make(.memory, fans: 2).temperature == nil && Part.make(.sink, fans: 2).use == nil)
        for id in Part.every { let p = Part.make(id, fans: 2); if let t = p.temperature { #expect(t(s) == nil, "\(p.name)") }; if let u = p.use { #expect(u(s) == Snapshot.unknown, "\(p.name)") } }
    }
    @Test func 雷雳口两边加起来_有一边没接就算另一边() {
        func say(_ l: Double?, _ r: Double?) -> String { var t = ""; supplied(l, r) { t = Part.make(.ports, fans: 2).use!(marked()).text }; return t }
        #expect(say(2.5, 14) == Format.watts(16.5).text && say(nil, 14) == "14 W" && say(nil, nil) == Snapshot.unknown.text)
    }
    /// 平时说它是什么，到了线说怎么了
    @Test func 大数旁边那句话() {
        func say(_ id: Part.ID, _ look: Look = .temperature, _ change: (inout Snapshot) -> Void = { _ in }) -> Remark { Part.make(id, fans: 2).remark(marked(change), look) }
        for (t, now) in [(79.4, Remark("正常")), (80, Remark("偏高", .warn)), (94.4, Remark("偏高", .warn)), (95, Remark("很高", .hot))] { #expect(say(.cpu) { $0.cpu.temperature = t } == now); #expect(say(.gpu) { $0.gpu.temperature = t } == now) }
        for (use, now) in [(79.4, Remark("占用")), (80, Remark("占用高", .warn)), (95, Remark("满载", .hot))] { #expect(say(.cpu, .use) { $0.cpu.user = use; $0.cpu.system = 0 } == now); #expect(say(.gpu, .use) { $0.gpu.use = use } == now) }
        for look in [Look.temperature, .use] { for (p, now) in [(Memory.Pressure.normal, Remark("正常")), (.warn, Remark("偏紧", .warn)), (.critical, Remark("紧张", .hot))] { #expect(say(.memory, look) { $0.memory = Fixture.idle.snapshot.memory; $0.memory.pressure = p } == now, "内存看哪样都是这句") } }
        func power(_ pct: Double) -> Battery { var b = Fixture.busy.snapshot.battery!; b.percent = pct; b.state = .unplugged; return b }
        for (pct, now) in [(41.0, Remark("电量")), (39, Remark("偏低", .warn)), (19, Remark("电量低", .hot))] { #expect(say(.battery, .use) { $0.battery = power(pct) } == now) }
        // 散热片没有占用，切过去说的还是温度
        #expect(say(.sink, .use) == Remark("正常") && say(.wifi, .use) { $0.network.down = 1 } == Remark("下载"))
    }
    @Test func 读不到就说读不到_还没开始读的不说() {
        func say(_ id: Part.ID, _ s: Snapshot, _ look: Look = .temperature) -> String { Part.make(id, fans: 2).remark(s, look).text }
        let some = marked(); #expect(say(.cpu, some) == "无法读取" && say(.cpu, some, .use) == "无法读取" && say(.memory, some) == "无法读取" && say(.disk, some) == "正常")
        // 一个传感器都没有：刚打开，或者温度模块关着。写“读不到”会先闪一下
        for id in Part.every { for look in [Look.temperature, .use] { #expect(say(id, Snapshot(), look) == "", "\(id)") } }
    }
    @Test func 图上变色只看这一刻() { var s = Snapshot(); let p = Part.make(.memory, fans: 2); for (now, l) in [(Memory.Pressure.normal, Level.normal), (.warn, .warn), (.critical, .hot)] { s.memory.pressure = now; #expect(p.level(s) == l) } }
    @Test func 热的排前面_差一两度不换() {
        func order(_ temps: [Double?], slack: Double) -> [Part.ID] {
            var s = Snapshot(); s.cpu.temperature = temps[0]; s.gpu.temperature = temps[1]; if let t = temps[2] { s.sensors = [Sensor(id: "TH0x", kind: .temperature, name: "", value: t)] }
            return Part.sorted([Part.ID.cpu, .gpu, .memory, .disk].map { Part.make($0, fans: 2) }, s, slack: slack).map(\.id)
        }
        #expect(order([50, 50, 31], slack: 0) == [.cpu, .gpu, .disk, .memory], "一样热的照原来的先后，没有温度的排最后"); #expect(order([40, 41, nil], slack: 0) == [.gpu, .cpu, .memory, .disk])
        // 差两度还不换，差三度才换，换就整个重排
        #expect(order([40, 42, nil], slack: 2) == [.cpu, .gpu, .memory, .disk] && order([40, 43, nil], slack: 2) == [.gpu, .cpu, .memory, .disk])
    }
    @Test func 还能用多久() { #expect(Facts.span(35).text == "35 分钟" && Facts.span(59.4).text == "59 分钟" && Facts.span(59.6).text == "1.0 小时" && Facts.span(415).text == "6.9 小时") }
    @Test func 电池现在怎么样() {
        var s = Snapshot(); #expect(s.batteryNow == nil); var b = Fixture.busy.snapshot.battery!; b.state = .unplugged
        for (m, say) in [(35.0, "剩余 35 分钟"), (nil, "使用电池")] as [(Double?, String)] { b.minutes = m; s.battery = b; #expect(s.batteryNow == say) }
    }

    @Test func 各种机型有哪些零件() {
        let all = Fixture.idle.snapshot; #expect(Part.list(pro16, all) == [.cpu, .gpu, .memory, .disk, .wifi, .battery, .fan(0), .fan(1), .sink])
        // 雷雳口的编号空着时也有数，不算；真读得到外设用多少，才多一行
        #expect(Part.list(pro16, marked()).last == .sink && Part.list(pro16, Snapshot()).last == .sink); supplied(nil, 14) { #expect(Part.list(pro16, marked()).last == .ports) }
        func other(_ change: (inout Snapshot) -> Void) -> [Part.ID] { var s = all; s.sensors = []; change(&s); return Part.list(.chipOnly(Machine()), s) }
        #expect(other { $0.fans = [] } == [.cpu, .gpu, .ane, .memory, .disk, .wifi, .battery]); #expect(other { $0.battery = nil; $0.fans.removeLast() } == [.cpu, .gpu, .ane, .memory, .disk, .wifi, .fan(0)])
        #expect(Part.make(.fan(0), fans: 1).name == L("风扇和风道"))
    }
    @Test func 曲线用到的读数都报给了外面() {
        for m in ["TH0x", "TW0P", "TB1T", "TaLP", "TaRF", "TG0H"].map({ Metric($0) }) + [.cpuTemperature, .cpu, .gpuTemperature, .gpu, .ane, .memory, .disk, .netDown, .battery] { #expect(BodyPane.curves.contains(m), "\(m.rawValue)") }
        #expect(Set(BodyPane.curves).count == BodyPane.curves.count, "同一项读两遍")
    }
    /// 用途最多写两行，在逗号后面断开，不把一个词掰成两半
    @Test func 用途写得下_断在逗号后面() {
        let small = Fonts.text(Size.note); func wide(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: small]).width }
        #expect(PartCard.fold("长时间拷大文件时", small, 176) == ["长时间拷大文件时", ""]); #expect(PartCard.fold("电脑变卡时，看是不是快满了，再看看别的", small, 176) == ["电脑变卡时，看是不是快满了，", "再看看别的"])
        #expect(PartCard.fold("When it lags, see if it is nearly full", small, 176) == ["When it lags,", "see if it is nearly full"]); let long = PartCard.fold(String(repeating: "长", count: 40), small, 176); #expect(long.count == 2 && wide(long[0]) <= 176)
        bothTongues { t in for id in Part.every { for fans in [1, 2] { for l in PartCard.fold(Part.make(id, fans: fans).when, small, 176) { #expect(wide(l) <= 188, "\(t)：\(l)") } } } }
    }
}

/// 照 2021 款同外壳的拆机照片量的，单位毫米，误差一两毫米。以后改图，别又摆错了边、错了高低
@Suite struct 零件的位置 {
    let p = pro16.places, w = pro16.size.width
    @Test func 和照片对得上() {
        let photo: [(Part.ID, [CGRect])] = [
            (.sink, [CGRect(41, 18, 69, 31), CGRect(245.7, 18, 69, 31)]), (.disk, [CGRect(40.5, 128, 32.5, 17)]), (.battery, [CGRect(28, 149, 299.7, 92)]),
            (.ports, [CGRect(0.6, 46.5, 7.4, 28), CGRect(347.7, 47.5, 7.4, 9)]),
        ]
        for (id, boxes) in photo { #expect(p[id]!.count == boxes.count); for (a, b) in zip(p[id]!, boxes) { #expect(max(abs(a.minX - b.minX), abs(a.maxX - b.maxX), abs(a.minY - b.minY), abs(a.maxY - b.maxY)) <= 2, "\(id)：\(a)") } }
        // 网卡是斜着焊的，风扇的圆口画大了，芯片也是，只比正中间
        for (id, at) in [(Part.ID.wifi, CGPoint(x: 138.2, y: 43.8)), (.fan(0), CGPoint(x: 66, y: 80)), (.fan(1), CGPoint(x: 289.7, y: 80))] { let c = p[id]![0].centre; #expect(hypot(c.x - at.x, c.y - at.y) <= 2, "\(id)：\(c)") }
        #expect(abs(p[.cpu]![0].midX - w / 2) < 0.1 && abs(p[.memory]![0].union(p[.memory]![1]).midY - 88) < 3)
    }
    @Test func 芯片放大了也不盖住别的() {
        let all = p.flatMap { id, boxes in boxes.map { (id, $0) } }; #expect(all.count == 13)
        for (i, a) in all.enumerated() { #expect(CGRect(origin: .zero, size: pro16.size).contains(a.1)); for b in all[(i + 1)...] where a.0 != b.0 { #expect(!a.1.insetBy(dx: 0.1, dy: 0.1).intersects(b.1), "\(a.0) 和 \(b.0) 叠着") } }
        #expect(p[.wifi]![0].maxX < p[.memory]![0].minX && p[.wifi]![0].midY < p[.gpu]![0].minY, "无线网卡在芯片左上方")
    }
}

@Suite struct 今天的曲线 {
    let heat = Part.make(.cpu, fans: 2).heat!, disk = Part.make(.disk, fans: 2).work!, juice = Part.make(.battery, fans: 2).work!
    @Test func 都从零画起_温度的图顶留到下一档() {
        for (most, high, marks) in [(37.0, 40.0, [0.0, 20]), (39.5, 60, [0, 20, 40]), (60, 80, [0, 20, 40, 60]), (61, 80, [0, 40]), (79.5, 120, [0, 40, 80]), (104, 120, [0, 40, 80])] { let t = heat.top(most); #expect(t.high == high && t.marks.map(\.at) == marks, "\(most)") }
        #expect(heat.top(104).marks.map(\.text) == ["0°", "40°", "80°"]); let p = juice.top(62); #expect(p.high == 100 && p.marks.map(\.text) == ["0", "50", "100%"])
    }
    @Test func 单位只写一次_从上到下同一个单位() {
        func marks(_ most: Double) -> [String] { let t = disk.top(most); #expect(t.marks.first!.at == 0 && t.high >= most); return t.marks.map(\.text) }
        #expect(marks(3e9) == ["0", "1.5", "3 GB/s"]); #expect(marks(1.2e9) == ["0", "0.6", "1.2 GB/s"]); #expect(marks(3.1e5) == ["0", "155", "310 KB/s"]); #expect(marks(0) == ["0"])
    }
    @Test func 过线照屏幕上写着的那个数看() {
        #expect([79.4, 79.5, 94.4, 94.5].map(heat.level) == [.normal, .warn, .warn, .hot]); #expect(juice.isLow && !heat.isLow && [40.4, 39.4, 20.4, 19.4].map(juice.level) == [.normal, .warn, .warn, .hot])
        // 内存、读写、网速没有线
        for c in [disk, Part.make(.memory, fans: 2).work!, Part.make(.wifi, fans: 2).work!] { #expect(c.level(1e12) == .normal) }
    }
    @Test func 横轴落在整点上_不压两头的字() {
        var utc = Calendar(identifier: .gregorian); utc.timeZone = .gmt; let day = Date(timeIntervalSince1970: 1_798_156_800); func at(_ h: Double) -> Date { day.addingTimeInterval(h * 3600) }
        func ticks(_ a: Double, _ b: Double, _ c: Calendar? = nil, _ w: CGFloat = 252) -> [(x: CGFloat, text: String)] { DayCurve.ticks(from: at(a), to: at(b), width: w, calendar: c ?? utc) { CGFloat($0.count) * 7 } }
        #expect(ticks(8.53, 17.7).map(\.text) == ["12:00", "15:00"]); #expect(ticks(8.53, 8.7).map(\.text) == ["8:35", "8:40"]); #expect(ticks(22.5, 28).map(\.text) == ["0:00", "2:00"], "过了半夜接着往下写")
        for (a, b) in [(8.53, 17.7), (8, 15.2), (0, 24), (3, 3.05), (6.2, 9.9), (20, 31)] {
            let all = ticks(a, b), k = 252 / CGFloat(max(60, (b - a) * 3600)); var edge = CGFloat(Format.clock(at(a), calendar: utc).count) * 7
            for t in all { let half = CGFloat(t.text.count) * 3.5; #expect(t.x - half >= edge + 9.9 && t.x + half <= 252 - 14 - 16, "\(a)–\(b) \(t.text)"); edge = t.x + half; #expect(Format.clock(at(a).addingTimeInterval(Double(t.x / k)), calendar: utc) == t.text, "写的不是那一刻") }
        }
        // 改夏令时那天（纽约 2026-03-08 两点变三点）写的也得是真的那一刻，还落在整点上
        var ny = utc; ny.timeZone = TimeZone(identifier: "America/New_York")!; let start = ny.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 0, minute: 30))!
        let jump = DayCurve.ticks(from: start, to: start.addingTimeInterval(36000), width: 252, calendar: ny) { CGFloat($0.count) * 7 }; #expect(!jump.isEmpty && jump.allSatisfy { t in t.text.hasSuffix(":00") && Format.clock(start.addingTimeInterval(Double(t.x) / 252 * 36000), calendar: ny) == t.text })
    }
}

@Suite struct 温度场 {
    func temps(_ s: Snapshot) -> [Double?] { pro16.sources.map { $0.read(s) } }
    func empty() -> Heat { Heat(size: pro16.size, conduct: pro16.conduct, spots: pro16.sources.map { .init(box: $0.box, round: $0.round) }) }
    func solved(_ t: [Double?], passes: Int = 120) -> Heat { var h = empty(); h.solve(t, passes: passes); return h }
    func gap(_ a: Heat, _ b: Heat) -> Float { zip(a.field, b.field).map { abs($0 - $1) }.max()! }
    func at(_ h: Heat, _ p: CGPoint) -> Float { h.field[Int((p.y / h.dy).rounded()) * Heat.columns + Int((p.x / h.dx).rounded())] }
    func most(_ h: Heat, in b: CGRect) -> Float { h.field.indices.filter { b.contains(CGPoint(x: CGFloat($0 % Heat.columns) * h.dx, y: CGFloat($0 / Heat.columns) * h.dy)) }.map { h.field[$0] }.max()! }

    @Test func 推得够准() {
        let calm = temps(Fixture.idle.snapshot), hard = temps(Fixture.busy.snapshot), good = solved(hard, passes: 500)
        #expect(gap(solved(hard), good) < 0.05); var h = solved(calm); h.solve(hard); #expect(gap(h, good) < 0.05)
        // 只变一点时推一半
        let more = hard.map { $0.map { $0 + 4 } }; h.solve(more, passes: 60); #expect(gap(h, solved(more, passes: 500)) < 0.3)
    }
    @Test func 每个读数都落在自己的零件上() {
        for (id, part) in [("TH0x", Part.ID.disk), ("TW0P", .wifi), ("TB1T", .battery), ("TB2T", .battery), ("TaLP", .fan(0)), ("TaRF", .fan(1)), ("TG0H", .sink)] {
            // 只让这一个热，各个零件的正中间就该数它最热
            let h = solved(temps(marked { s in s.sensors = s.sensors.map { Sensor(id: $0.id, kind: .temperature, name: "", value: $0.id == id ? 80 : 30) } }))
            let hottest = pro16.places.max { a, b in a.value.map { at(h, $0.centre) }.max()! < b.value.map { at(h, $0.centre) }.max()! }; #expect(hottest?.key == part, "\(id)")
            #expect(pro16.places[part]!.contains { most(h, in: $0) > 75 }, "\(id) 没贴在零件上")
        }
        // 核：第一排是四个能效核，从左到右
        func hottest(_ n: Int) -> Int { let h = solved(temps(marked { $0.cpu.cores = (0..<12).map { .init(kind: $0 < 4 ? .efficiency : .performance, use: 0, temperature: $0 == n ? 100 : 40) } })); return h.field.indices.max { h.field[$0] < h.field[$1] }! }
        #expect(hottest(0) % Heat.columns < hottest(3) % Heat.columns && hottest(0) / Heat.columns < hottest(4) / Heat.columns && hottest(4) / Heat.columns < hottest(8) / Heat.columns)
    }
    @Test func 热顺着热管往散热片走() {
        // 只有芯片热，电池凉着：离 CPU 一样远的两处，左上方热管弯过去的地方，比左边主板上热得多
        let h = solved(temps(marked { s in s.cpu.cores = (0..<12).map { .init(kind: $0 < 4 ? .efficiency : .performance, use: 0, temperature: 100) }; s.sensors = ["TB1T", "TB2T"].map { Sensor(id: $0, kind: .temperature, name: "", value: 30) } }))
        #expect(at(h, CGPoint(x: 127, y: 47)) > at(h, CGPoint(x: 111.8, y: 100)) + 5)
    }
    @Test func 读不到的不参与() {
        var s = Fixture.busy.snapshot; let whole = solved(temps(s)); for i in s.cpu.cores.indices { s.cpu.cores[i].temperature = nil }
        let h = solved(temps(s)), cpu = pro16.places[.cpu]![0].centre; #expect(at(whole, cpu) > 90 && at(h, cpu) < 56, "CPU 无法读取时只剩旁边的 GPU 在热")
        var none = empty(); none.solve([nil, nil]); #expect(none.field.allSatisfy { $0 == 0 })
    }
    @Test func 圈里都比圈外热() { let h = solved(temps(Fixture.busy.snapshot)); let l = h.contour(80); #expect(l.count == 1 && l[0].closed); for p in l[0].points { #expect(abs(at(h, p) - 79.55) < 6) } }
}

@Suite struct 圈和字 {
    func rings(_ s: Snapshot, _ holes: [Hole] = [], corners: [Hole] = []) -> Rings {
        var h = Heat(size: pro16.size, conduct: pro16.conduct, spots: pro16.sources.map { .init(box: $0.box, round: $0.round) }); h.solve(pro16.sources.map { $0.read(s) })
        return Rings(h, scale: k, holes: holes, corners: corners, outline: Hole(CGRect(0, 0, 620, 432), radius: 19), centre: CGPoint(x: pro16.centre.x * k, y: pro16.centre.y * k), few: pro16.few, many: pro16.many, width: { _ in 20 })
    }
    @Test func 打开时是旧数_新的一到就重推_以后三秒一次() {
        // 四种粗细和颜色，第三种是 80° 以上的橙圈
        let d = Drawn(Fixture.idle.snapshot); #expect(d.rings.count >= 4 && !d.rings[0].isEmpty && d.rings[2].isEmpty && d.rings[3].isEmpty); var s = Fixture.busy.snapshot
        d.map.show(s, look: .temperature, pick: .cpu, hover: nil); let new = d.rings; #expect(!new[2].isEmpty && !new[3].isEmpty, "101° 时贴着字的那圈红的也得在")
        for i in s.cpu.cores.indices { s.cpu.cores[i].temperature = 60 }; d.map.show(s, look: .temperature, pick: .cpu, hover: nil); #expect(d.rings == new, "刚推过，不到 3 秒")
    }
    @Test func 圈少每圈都写度数_多了只写加粗的() { #expect(rings(Fixture.idle.snapshot).marks.map(\.degrees) == [30, 35, 40]); #expect(rings(Fixture.busy.snapshot).marks.map(\.degrees) == [40, 60, 80]) }
    /// 挡着的是一大块，或者只有一两个字那么小：小的两头都露得出线，也不能压在上面。折角会落的地方一样让开，只是线照画
    @Test func 度数不压着字_也不压着折角() {
        let s = Fixture.busy.snapshot, first = rings(s).marks; #expect(first.count == 3)
        for size in [CGSize(width: 40, height: 14), CGSize(width: 6, height: 5)] {
            let wall = first.map { Hole($0.at, size.width, size.height) }, bare = rings(s, corners: wall)
            for (r, what) in [(rings(s, wall), "字"), (bare, "折角")] { #expect(!r.marks.isEmpty); for m in r.marks { #expect(!Hole(m.at, 13, 5, degrees: m.angle).samples.contains { p in wall.contains { $0.covers(p) } }, "\(m.degrees)° 压着\(what) \(size)") } }
            for m in first { #expect(bare.paths.contains { $0.degrees == m.degrees && $0.path.thick(6).contains(m.at) }, "\(m.degrees)° 的线在折角那里断了") }
        }
    }
    @Test func 每个度数都挂在自己的线上() {
        // 2026-12-23 这台电脑上的真读数：70° 那圈压在字底下不画，度数却剩在那里
        let cores = [72.0, 67, 70, 67, 75, 69, 76, 70, 70, 66, 69, 65], now = ["TH0x": 34.9, "TW0P": 51.5, "TB1T": 34.1, "TB2T": 34.7, "TaLP": 50.8, "TaRF": 50.3, "TG0H": 34]
        let s = marked { s in s.cpu.cores = cores.enumerated().map { .init(kind: $0 < 4 ? .efficiency : .performance, use: 40, temperature: $1) }; s.cpu.temperature = 76.1; s.gpu.temperature = 60.7; s.battery?.temperature = 34.7; s.sensors = now.map { Sensor(id: $0, kind: .temperature, name: "", value: $1) } }
        let r = rings(s, Drawn(s).words.flatMap(\.holes).map { Hole($0) }); #expect(r.marks.count >= 3)
        for m in r.marks { #expect(r.paths.contains { $0.degrees == m.degrees && $0.path.thick(1).intersects(CGPath(ellipseIn: CGRect(m.at.x - 20, m.at.y - 20, 40, 40), transform: nil)) }, "\(m.degrees)° 旁边没有线") }
    }
    @Test func 压在字底下三分之一以上的圈不画() {
        // 一百个点的一圈，挡住头上几个
        let ring = Heat.Line(closed: true, points: (0..<100).map { CGPoint(x: CGFloat($0) * 2, y: 50) }), room = Hole(CGRect(-10, 0, 300, 100)); func hid(_ n: Int, _ l: Heat.Line? = nil) -> Bool { (l ?? ring).isBuried(outside: room, [Hole(CGRect(-5, 40, 4 + CGFloat(n) * 2, 20))]) }
        #expect(!hid(1) && !hid(34) && hid(35) && !hid(60, Heat.Line(closed: false, points: ring.points)), "没封口的只断开，不整条去掉")
        #expect(ring.isBuried(outside: Hole(CGRect(-10, 0, 100, 100)), []), "出了机身的也算挡住")
    }
    @Test func 线到字跟前断开() {
        let line = Heat.Line(closed: false, points: (0...100).map { CGPoint(x: CGFloat($0) * 2, y: 50) }), box = Hole(CGRect(80, 40, 40, 20)), room = Hole(CGRect(-10, 0, 300, 100)), out = line.broken(outside: room, [box])
        #expect(out.count == 2); #expect(abs(out[0].points.last!.x - 80) < 0.5 && abs(out[1].points.first!.x - 120) < 0.5); #expect(line.broken(outside: room, []).count == 1)
        // 出了机身的不画，不到 14 个像素的碎头不留
        #expect(line.broken(outside: Hole(CGRect(-10, 0, 110, 100)), []).first!.points.last!.x < 101); #expect(line.broken(outside: room, [Hole(CGRect(10, 40, 180, 20))]).isEmpty)
    }
    /// 传感器偶尔给出几千度：当没读到，不然要画上百圈
    @Test func 离谱的读数不拿去推() {
        func rings(_ t: Double?) -> [CGPath] { var s = Fixture.busy.snapshot; s.cpu.cores[3].temperature = t; return Drawn(s).rings }
        let none = rings(nil); #expect(none.count >= 4 && rings(5000) == none && rings(-273) == none && rings(60) != none)
    }
    /// 9 和 10 之间来回跳时，后面的单位不跟着晃；十次没再变长才收回去。改写另一样了马上收
    @Test func 数短了一位_后面的单位不挪() {
        let l = LiveLine(), r = Runs(ink: light); func set(_ v: Int) -> CGFloat { l.set(r.amount(Amount(String(v), "W"), Size.row)); return l.line.width }
        let one = set(9), two = set(10); #expect(two > one + 4); for i in 1...9 { #expect(set(9) == two, "第 \(i) 次") }; #expect(set(9) == one); #expect(set(10) == two); l.forget(); #expect(set(9) == one)
    }
    /// 一条路径总共多长，曲线拆成小段加起来
    func length(_ p: CGPath) -> CGFloat {
        var at = CGPoint.zero, from = CGPoint.zero, sum: CGFloat = 0; func go(_ to: CGPoint) { sum += hypot(to.x - at.x, to.y - at.y); at = to }
        p.applyWithBlock { e in let q = e.pointee.points; switch e.pointee.type { case .moveToPoint: at = q[0]; from = at; case .addLineToPoint: go(q[0]); case .closeSubpath: go(from); case .addQuadCurveToPoint: go(q[1]); default: go(q[2]) } }; return sum
    }
    @Test func 底图挖字不丢线() {
        // 开口、又不止一段的折线：系统自己的 lineSubtracting 会丢掉最后一段
        let p = CGMutablePath(); p.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)]); p.addRect(CGRect(200, 0, 50, 50))
        let s = Strokes(p); #expect(abs(length(s.cut([CGRect(40, -5, 20, 10)])) - 480) < 0.5); #expect(abs(length(s.cut([])) - 500) < 0.01); #expect(abs(length(s.cut([CGRect(190, -10, 20, 80)])) - 430) < 0.5)
        // 横线比要挖的每一块都高：不垫一下，头一段会整根不见
        #expect(abs(length(s.cut([CGRect(90, 40, 20, 20)])) - 480) < 0.5)
    }
}

/// 每处字都在零件旁边的空处：不压别的字、别的零件，选中谁都碰不到折角，也没有线从字上穿过去
@Suite struct 图上的字 {
    /// 平时、忙时、读不到，温度和占用，中文和英文，两边口子都接着东西，各画一张。三条测试共用这些图
    private static let every = { var all: [(Drawn, String)] = []
        bothTongues { t in for (name, s) in [("常规", Fixture.idle.snapshot), ("忙时", Fixture.busy.snapshot), ("无法读取", Snapshot())] { for look in [Look.temperature, .use] { all.append((Drawn(s, look, watts: (2.5, 14)), "\(t)，\(name)，\(look)")) } } }; return all
    }()
    @Test func 不压别的字和零件() {
        for (d, when) in Self.every {
            let all = d.words; #expect(all.count == 11, "\(when)")
            for (i, a) in all.enumerated() {
                #expect(a.holes.allSatisfy { CGRect(0, 0, 620, 432).contains($0) }, "\(when)：\(a.part) 出了机身")
                for b in all[(i + 1)...] { #expect(!a.holes.contains { h in b.holes.contains { $0.intersects(h) } }, "\(when)：\(a.part) 和 \(b.part) 的字挨着") }
                for (id, boxes) in pro16.places where id != a.part { #expect(!a.holes.contains { h in boxes.contains { $0.scaled(k).intersects(h) } }, "\(when)：\(a.part) 的字压着 \(id)") }
            }
        }
    }
    @Test func 选中谁都碰不到折角() {
        let nooks = pro16.places.keys.map { ($0, nook($0)) }
        for (d, when) in Self.every { for w in d.words { for (id, n) in nooks { for h in w.holes { #expect(!n.intersects(CGPath(rect: h.insetBy(dx: w.gap - 1, dy: 1), transform: nil)), "\(when)，选中 \(id)：碰着 \(w.part) 的字") } } } }
    }
    @Test func 没有线穿过去() {
        for (d, when) in Self.every { let lines = d.lines.map { $0.thick(1) }; for w in d.words { for h in w.holes { let word = CGPath(rect: h.insetBy(dx: w.gap, dy: 3), transform: nil); #expect(!lines.contains { $0.intersects(word) }, "\(when)：\(w.part)") } } }
    }
}

/// 图上口子旁边的瓦数
@Suite struct 雷雳口的瓦数 {
    let ports = pro16.places[.ports]!
    /// 左右各接着多少瓦时的图
    private func map(_ left: Double?, _ right: Double?, _ plan: Plan = pro16, look: Look = .temperature, pick: Part.ID = .cpu, now s: Snapshot = Fixture.busy.snapshot) -> Drawn { Drawn(s, look, pick: pick, plan: plan, watts: (left, right)) }
    /// 有几条线穿过写着字的那一条
    private func crossing(_ w: Drawn.Row, _ port: CGRect, _ lines: [CGPath]) -> Int {
        let band = CGPath(rect: CGRect(w.box.minX, port.midY * k - 5, w.box.width, 10), transform: nil); return lines.count { $0.thick(1).intersects(band) }
    }

    @Test func 各写各的_挨着自己的口子() {
        for look in [Look.temperature, .use] {
            let w = map(2.5, 14, look: look).watts; #expect(w.map(\.text) == ["2.5 W", "14 W"]); guard w.count == 2 else { return }
            #expect((2...6).contains(w[0].box.minX - ports[0].maxX * k) && (2...10).contains(ports[1].minX * k - w[1].box.maxX)); for (w, p) in zip(w, ports) { #expect(abs(w.box.midY - p.midY * k) < 3) }
        }
    }
    @Test func 没接就不写() {
        #expect(map(nil, nil).watts.isEmpty && map(0, 0.03).watts.isEmpty); #expect(map(nil, 14).watts.map(\.text) == ["14 W"] && map(2.5, nil).watts.map(\.text) == ["2.5 W"])
        // 不写的时候图上也不留缺口：和根本没有这两处字的图，线一条不差
        var bare = pro16; bare.labels.removeAll { $0.part == .ports }; #expect(bare.labels.count == pro16.labels.count - 2 && map(nil, nil).lines == map(nil, nil, bare).lines)
        #expect(map(2.5, 14, .chipOnly(Machine())).watts.isEmpty)
    }
    @Test func 口子空着时编号里也有数_不能当外设的() { #expect(Drawn(marked { $0.sensors = [Sensor(id: "PU1R", kind: .power, name: "", value: 2.7), Sensor(id: "PU2R", kind: .power, name: "", value: 14.6)] }).watts.isEmpty) }
    @Test func 线都给字让开() {
        // 风道热起来，圈才从口子旁边过
        var hot = Fixture.busy.snapshot; for i in hot.sensors.indices where ["TaLP", "TaRF"].contains(hot.sensors[i].id) { hot.sensors[i].value = 100 }
        let none = map(nil, nil, now: hot)
        for pick in [Part.ID.cpu, .ports] { let d = map(2.5, 14, pick: pick, now: hot); for (w, p) in zip(d.watts, ports) {
            #expect(crossing(w, p, d.lines) == 0, "\(w.text)"); let rings = crossing(w, p, none.rings); #expect(rings > 0 && crossing(w, p, none.lines) > rings, "这里本来就没有圈、没有底图的线，等于没查")
        } }
        // 右边选中时，折角套在口子外面 6 点，字还在它外面
        #expect(map(nil, 14).watts[0].box.maxX < ports[1].minX * k - 7)
    }
}

@Suite struct 只画芯片 {
    func machine(_ chip: String, _ e: Int, _ p: Int, _ s: Int, _ gpu: Int) -> Machine { var m = Machine(); m.chip = chip; m.efficiencyCores = e; m.performanceCores = p; m.superCores = s; m.gpuCores = gpu; return m }
    @Test func 每种核数都放得下() {
        for m in [machine("M1", 4, 4, 0, 7), machine("M1 Pro", 2, 6, 0, 14), machine("M1 Ultra", 4, 16, 0, 64), machine("M2 Pro", 4, 8, 0, 19), machine("M3 Pro", 6, 5, 0, 14), machine("M3 Ultra", 8, 24, 0, 80), machine("M4 Max", 4, 12, 0, 40), machine("M5", 6, 0, 4, 10), machine("M5 Max", 0, 12, 6, 40), machine("以后的", 12, 40, 12, 160), machine("", 0, 0, 0, 0)] {
            let p = Plan.chipOnly(m), cpu = p.places[.cpu]![0]; #expect(p.cores.count == m.cores, "\(m.chip)"); #expect(p.cores.allSatisfy { cpu.contains($0) }, "\(m.chip)")
            // 现有的芯片最多 32 个核，一格里都要写得下“100°”
            if m.cores <= 32 { #expect(p.cores.allSatisfy { $0.width >= 36 && $0.height >= 18 }, "\(m.chip) \(p.cores[0].size)") }
            for (i, a) in p.cores.enumerated() { #expect(!p.cores[(i + 1)...].contains { $0.insetBy(dx: 0.5, dy: 0.5).intersects(a) }, "\(m.chip) 有两格叠在一起") }
        }
    }
    @Test func 核先按种类排好队() { var c = CPU(); c.cores = [.init(kind: .superb), .init(kind: .performance, use: 1), .init(kind: .efficiency), .init(kind: .performance, use: 2)]; #expect(c.inOrder.map(\.kind) == [.efficiency, .performance, .performance, .superb]); #expect(c.inOrder[1].use == 1 && c.inOrder[2].use == 2) }
    @Test func 只有画过的机型用底图() { var m = Fixture.machine; #expect(Plan.of(m).places[.disk] != nil); m.identifier = "Mac15,12"; #expect(Plan.of(m).places[.disk] == nil) }
}

@Suite(.serialized) struct 整页 {
    func pane(_ f: Fixture, _ change: (inout Snapshot) -> Void = { _ in }) -> (BodyPane, Feed) {
        _ = NSApplication.shared; Motion.forcedOff = true; BodyPane.look = .temperature; BodyPane.chosen = nil
        let feed = f.feed(); var s = f.snapshot; change(&s); feed.push(s); let p = BodyPane(feed: feed, ink: light, store: SettingsStore(inMemory: Settings())); p.refresh(feed); return (p, feed)
    }
    func card(_ p: BodyPane) -> PartCard { p.subviews.compactMap { $0 as? PartCard }[0] }
    /// 读屏软件念得到的一段段字。藏着的不算
    func said(_ v: NSView) -> [String] { v.isHidden ? [] : ((v as? Voice)?.accessibilityValue() as? String).map { [$0] } ?? v.subviews.flatMap(said) }
    func plot(_ p: BodyPane) -> NSView { inside(card(p).curve, "plot") as! NSView }
    func buttons(_ v: NSView) -> [Press] { v.subviews.flatMap { ($0 as? Press).map { [$0] } ?? buttons($0) } }
    func table(_ p: BodyPane) -> PartTable { p.subviews.compactMap { $0 as? PartTable }[0] }
    func picked(_ p: BodyPane) -> [String] { buttons(table(p)).filter { $0.isAccessibilitySelected() }.compactMap { $0.accessibilityLabel() } }
    /// 每截字用的什么字体
    func fonts(_ v: NSView) -> [(String, NSFont)] {
        func texts(_ l: CALayer) -> [(String, NSFont)] { l.isHidden ? [] : ((l as? TextLine).map { (inside($0, "runs") as! [TextLine.Run]).map { ($0.text, $0.font) } } ?? []) + (l.sublayers ?? []).flatMap(texts) }
        return v.isHidden ? [] : (v.layer?.sublayers ?? []).filter { $0.delegate == nil }.flatMap(texts) + v.subviews.flatMap(fonts)
    }
    func press(_ p: BodyPane, _ code: UInt16) { table(p).keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!) }

    /// 停转不照数字那么大：表、图、下面那张卡里都是 12 号、中等粗细
    @Test func 停转在哪都一样大() {
        for look in [Look.temperature, .use] { for id in [Part.ID.fan(0), .cpu, .sink] {
            let (p, feed) = pane(.idle) { $0.fans = $0.fans.map { var f = $0; f.rpm = 0; return f } }; defer { BodyPane.look = .temperature; BodyPane.chosen = nil }
            BodyPane.look = look; BodyPane.chosen = id; p.refresh(feed); let all = fonts(p).filter { $0.0 == "停转" }
            #expect(all.count > 1 && all.allSatisfy { $0.1 == Fonts.text(12, .medium) }, "\(look) \(id)：\(all.map(\.1.pointSize))")
        } }
    }
    @Test func 平时看硬盘_太热看CPU_凉下来不跳回去() {
        #expect(picked(pane(.busy).0) == ["CPU"]); let (p, feed) = pane(.idle); #expect(picked(p) == [L("硬盘")])
        var s = Fixture.idle.snapshot; s.cpu.temperature = 85; feed.push(s); p.refresh(feed); #expect(picked(p) == ["CPU"]); feed.push(Fixture.idle.snapshot); p.refresh(feed); #expect(picked(p) == ["CPU"])
    }
    @Test func 点过就不自己跳_重建也接着看() {
        let (p, feed) = pane(.idle); _ = buttons(table(p)).first { $0.accessibilityLabel() == L("电池") }?.accessibilityPerformPress(); #expect(picked(p) == [L("电池")]); feed.push(Fixture.busy.snapshot); p.refresh(feed); #expect(picked(p) == [L("电池")])
        let again = BodyPane(feed: feed, ink: .window(dark: true), store: SettingsStore(inMemory: Settings())); again.refresh(feed); #expect(picked(again) == [L("电池")])
    }
    @Test func 点图上的零件和字都选得中() {
        supplied(2.5, 14) { let (p, _) = pane(.busy); clicks(p) }
    }
    private func clicks(_ p: BodyPane) {
        let map = inside(p, "map") as! MapView, d = Drawn(map)
        func click(_ at: CGPoint, _ id: Part.ID, _ what: String) { _ = (map.hitTest(map.convert(at, to: map.superview!)) as? Press)?.accessibilityPerformPress(); #expect(picked(p) == [Part.make(id, fans: 2).name], "\(what)"); #expect(d.nook == nook(id).boundingBoxOfPath.insetBy(dx: 0.625, dy: 0.625), "折角没套过去") }
        for (id, boxes) in pro16.places { for b in boxes { click(b.scaled(k).centre, id, "\(id)") } }
        #expect(d.words.count == 11); for w in d.words { for h in w.holes { click(h.centre, w.part, "\(w.part) 的字") } }
    }
    /// 口子一直画着。没有读数时表里没有它，点了、停着都不该换掉正看着的
    @Test func 没有读数的雷雳口_点不中也不亮() {
        let (p, feed) = pane(.idle), map = inside(p, "map") as! MapView, d = Drawn(map), port = pro16.places[.ports]![0].scaled(k).centre
        func spot() -> Press? { map.hitTest(map.convert(port, to: map.superview!)) as? Press }
        _ = buttons(table(p)).first { $0.accessibilityLabel() == L("电池") }?.accessibilityPerformPress(); let ghost = inside(map, "ghost") as! CAShapeLayer; spot()?.over(true); #expect(ghost.opacity == 0); spot()?.over(false)
        #expect(spot() != nil); _ = spot()?.accessibilityPerformPress(); p.refresh(feed); #expect(picked(p) == [L("电池")] && d.nook == nook(.battery).boundingBoxOfPath.insetBy(dx: 0.625, dy: 0.625))
    }
    @Test func 键盘走到哪_图上的折角跟到哪() {
        let (p, feed) = pane(.busy), d = Drawn(inside(p, "map") as! MapView), all = Part.sorted(Part.list(pro16, feed.now).map { Part.make($0, fans: 2) }, feed.now, slack: 0)
        #expect(all.map(\.name) == buttons(table(p)).compactMap { $0.accessibilityLabel() }); for id in all.dropFirst().map(\.id) { press(p, 125); #expect(d.nook == nook(id).boundingBoxOfPath.insetBy(dx: 0.625, dy: 0.625), "\(id)") }
    }
    /// 正要点下去的时候换了先后，点中的就是另一行
    @Test func 鼠标在零件表上时不重排() {
        let (p, feed) = pane(.busy); func names() -> [String] { buttons(table(p)).compactMap { $0.accessibilityLabel() } }; let was = names(), row = buttons(table(p))[0]; #expect(was.prefix(2) == ["CPU", "GPU"])
        var s = feed.now; s.time += 1; s.gpu.temperature = 108; row.over(true); feed.push(s); p.refresh(feed); #expect(names() == was); row.over(false); p.refresh(feed); #expect(names().prefix(2) == ["GPU", "CPU"])
    }
    /// 从一行移到旁边那行，新的“进来”可能比旧的“出去”先到
    @Test func 移到旁边那行_图上亮的是新的() {
        let (p, _) = pane(.busy), ghost = inside(inside(p, "map"), "ghost") as! CAShapeLayer, rows = buttons(table(p)); #expect(rows[1].accessibilityLabel() == "GPU" && rows[8].accessibilityLabel() == "内存")
        rows[1].over(true); rows[8].over(true); rows[1].over(false); #expect(ghost.opacity == 1 && ghost.path!.boundingBoxOfPath == nook(.memory).boundingBoxOfPath.insetBy(dx: 0.625, dy: 0.625)); rows[8].over(false); #expect(ghost.opacity == 0)
    }
    /// 两列都变色，就一大片都是颜色
    @Test func 零件表里_正在看的那列才变色() {
        let (p, _) = pane(.busy); defer { BodyPane.look = .temperature }; func colors() -> [CGColor] { buttons(table(p))[0].layer!.sublayers!.compactMap { $0 as? TextLine }.dropFirst().map { (inside($0, "runs") as! [TextLine.Run])[0].color } }
        #expect(colors() == [light.text(.hot), light.ink2]); press(p, 124); #expect(colors() == [light.ink2, light.text(.hot)], "CPU 101°，96%")
    }
    @Test func 图上方那句话写得下() {
        // 和机型的名字写在一行，最多写到图的右边
        _ = pane(.idle); defer { BodyPane.look = .temperature }
        bothTongues { t in for mac in ["MacBook Pro 16", "MacBook Pro 14", "MacBook Air 13"] { for look in [Look.temperature, .use] {
            var m = Fixture.machine; m.model = mac; if mac != "MacBook Pro 16" { m.identifier = "" }; BodyPane.look = look
            let feed = Feed(machine: m), p = BodyPane(feed: feed, ink: light, store: SettingsStore(inMemory: Settings())); p.refresh(feed)
            let r = (inside(inside(p, "note"), "runs") as! [TextLine.Run])[0]; #expect(TextLine(r.text, r.font, r.color).width <= r.limit, "\(t)，\(mac)：\(r.text)")
        } } }
    }
    @Test func 键盘能走() {
        // 热的排前面：干重活时是 CPU、GPU、右边、左边……没有温度的内存在最后
        let (p, _) = pane(.busy); press(p, 125); press(p, 125); #expect(picked(p) == ["右风扇和风道"]); press(p, 126); #expect(picked(p) == ["GPU"]); for _ in 0..<20 { press(p, 126) }; #expect(picked(p) == ["CPU"]); for _ in 0..<20 { press(p, 125) }; #expect(picked(p) == ["内存"])
        press(p, 124); #expect(BodyPane.look == .use); press(p, 123); #expect(BodyPane.look == .temperature)
    }
    @Test func 读屏念得全() {
        func row(_ p: BodyPane, _ name: String) -> Press { buttons(table(p)).first { $0.accessibilityLabel() == name }! }
        let (p, _) = pane(.busy); #expect(buttons(table(p)).count == 9); #expect(row(p, "CPU").accessibilityValue() as? String == "温度 101°，96%" && row(p, "CPU").accessibilityHelp() == "干重活时，看哪个核最热"); #expect(row(p, "内存").accessibilityValue() as? String == "88%")
        let (q, _) = pane(.idle) { $0.sensors = $0.sensors.map { Sensor(id: $0.id, kind: $0.kind, name: $0.name, value: nil) } }; #expect(row(q, "无线网卡").accessibilityValue() as? String == "温度无法读取，40 KB/s")
    }
    @Test func 外面放外接盘时_这页还是里面的那块() {
        func words(_ change: (inout Snapshot) -> Void) -> [String] { let (p, _) = pane(.idle, change); return [table(p)].map { buttons($0)[3].accessibilityValue() as? String ?? "" } + said(card(p)) }
        let usual = words { $0.disk.read = 123e6 }, outer = words { s in
            s.disk.volumes[0].read = 123e6; s.disk.volumes[0].write = s.disk.write; s.disk.volumes.append(.init(name: "外接盘", path: "/Volumes/外接盘", total: 4e12, free: 4e10, isInternal: false)); s.disk.chosen = "/Volumes/外接盘"; s.disk.read = 987e6; s.disk.write = 987e6
        }
        #expect(usual.contains { $0.contains("123") } && outer == usual)
        // 历史里的读写是外面那块的，这时不画，免得当成里面的
        let (p, feed) = pane(.idle); BodyPane.look = .use; defer { BodyPane.look = .temperature }
        func isDrawn() -> Bool { p.refresh(feed); return !plot(p).isHidden && plot(p).accessibilityLabel()!.contains("今天的读写，最高") }
        #expect(isDrawn()); var s = feed.now; s.disk.volumes.append(.init(name: "外接盘", path: "/Volumes/外接盘", total: 4e12, free: 4e10, isInternal: false)); s.disk.chosen = "/Volumes/外接盘"; feed.push(s); #expect(!isDrawn())
        s.disk.chosen = nil; feed.push(s); #expect(isDrawn())
    }
    @Test func 看历史去的就是正画着的那一项() {
        let (p, feed) = pane(.idle), curve = card(p).curve; func more() -> Press { buttons(p).first { $0.accessibilityLabel() == L("查看历史") }! }
        #expect(more().isHidden, "没接上时不给按钮"); var asked: [Metric] = []; p.onHistory = { asked.append($0) }; #expect(!more().isHidden)
        // 硬盘：看温度去看温度，看占用去看读写。风扇没有占用的曲线，两样都去看风道的温度
        for (id, look, m) in [(Part.ID.disk, Look.temperature, Metric("TH0x")), (.disk, .use, .disk), (.fan(1), .temperature, Metric("TaRF")), (.fan(1), .use, Metric("TaRF")), (.memory, .temperature, .memory), (.ane, .use, .ane)] {
            curve.show(Part.make(id, fans: 2), look: look, feed); _ = more().accessibilityPerformPress(); #expect(asked.last == m, "\(id) \(look)")
        }
        // 雷雳口连曲线都没有：整块收起来，不留着上一个零件的
        curve.show(Part.make(.ports, fans: 2), look: .use, feed); #expect(curve.isHidden); curve.show(Part.make(.cpu, fans: 2), look: .use, feed); #expect(!curve.isHidden)
    }
    @Test func 下面那张卡说的是选中的零件() {
        let (p, feed) = pane(.busy); func now() -> String { p.refresh(feed); return said(card(p)).joined(separator: " / ") }; defer { BodyPane.look = .temperature }
        #expect(now().contains("CPU，当前温度过高，正在降速，101°，很高，占用 96%") && now().contains("每个核的温度") && now().contains("最热的 ") && !now().contains("平均占用 ")); BodyPane.look = .use; #expect(now().contains("96%，满载，温度 101°") && now().contains("每个核的占用，") && now().contains("平均占用 ") && !now().contains("最热的 "))
        for (name, look, say) in [("GPU", Look.temperature, "55°，正常，占用 88%"), ("内存", .temperature, "88%，偏紧，无温度读数"), ("左风扇和风道", .use, "1350转，转速，温度 47°"), ("散热片", .use, "32°，正常"), ("电池", .use, "62%，电量，温度 33°")] {
            BodyPane.look = look; _ = buttons(table(p)).first { $0.accessibilityLabel() == name }?.accessibilityPerformPress(); #expect(now().contains(say) || now().contains(say.replacing("转，", with: " 转，")), "\(name)：\(now())")
        }
    }
    @Test func 内存六格加上交换区_读不到写横() {
        let (p, feed) = pane(.idle); _ = buttons(table(p)).first { $0.accessibilityLabel() == "内存" }?.accessibilityPerformPress(); let all = said(card(p)); for w in ["应用", "系统", "压缩", "缓存", "空闲", "交换区"] { #expect(all.contains { $0.hasPrefix(w + "，") && $0.last != "—" }, "\(w)") }
        var s = feed.now; s.memory = Memory(); feed.push(s); p.refresh(feed); for w in ["应用", "系统", "压缩", "缓存", "空闲", "交换区"] { #expect(said(card(p)).contains(w + "，—"), "\(w)") }
    }
    @Test func 刚打开没有曲线_写还没有记录() {
        let (p, feed) = pane(.idle), none = inside(card(p).curve, "none") as! NSView; _ = buttons(table(p)).first { $0.accessibilityLabel() == "CPU" }?.accessibilityPerformPress(); #expect(none.isHidden && !plot(p).isHidden)
        var d = Day(start: feed.now.time, end: feed.now.time); func today() { feed.load(feed.now, trail: feed.trail, procs: feed.procs, day: d); p.refresh(feed) }
        today(); #expect(!none.isHidden && plot(p).isHidden)
        // 只有一条画不成线。末尾总要接上现在这个数，所以记过两条就有得画
        d.start -= 120; d.end = d.start + 121; d.curves[.cpuTemperature] = [0, 60].map { Sample(time: d.start + $0, value: 30) }; today(); #expect(none.isHidden && !plot(p).isHidden)
    }
    @Test func 温度模块关着时说清楚() {
        var set = Settings(); set.off = [.temperature]; let (_, feed) = pane(.idle) { s in s.sensors = []; s.fans = []; s.cpu.temperature = nil; s.gpu.temperature = nil }
        let p = BodyPane(feed: feed, ink: light, store: SettingsStore(inMemory: set)); p.refresh(feed)
        #expect((inside(inside(p, "note"), "runs") as! [TextLine.Run])[0].text == "“温度”已停用，不读取传感器" && !said(card(p)).contains { $0.contains("无法读取") })
    }
    @Test func 关掉就放掉() {
        // 连里面的每一块、每个图层一起查：有互相抓着的，只查整页查不出来
        func open() -> [() -> AnyObject?] {
            var all: [() -> AnyObject?] = []
            func see(_ l: CALayer) { all.append { [weak l] in l }; l.sublayers?.forEach(see) }
            func see(_ v: NSView) { all.append { [weak v] in v }; if let l = v.layer { see(l) }; v.subviews.forEach(see) }
            autoreleasepool {
                let (p, feed) = pane(.busy); p.onHistory = { _ in }; for look in [Look.use, .temperature] { BodyPane.look = look; p.refresh(feed) }
                _ = buttons(table(p))[3].accessibilityPerformPress(); buttons(table(p))[5].over(true); see(p)
            }
            autoreleasepool { CATransaction.flush() }; return all
        }
        // 最后一次的几个图层，系统要到下次提交才放，所以开两次，查头一次的
        let first = open(); _ = open(); #expect(first.count > 150 && first.compactMap { $0() }.isEmpty)
    }
    @Test func 刚打开还没读到() {
        // 大窗口打开以后才开始读，头一回画时什么都没有。零件一个不少，也不说“没有电池”
        let (p, feed) = pane(.idle) { $0 = Snapshot() }; #expect(buttons(table(p)).count == 9 && feed.now.batteryNow == nil); #expect(buttons(table(p))[6].accessibilityValue() as? String == "温度无法读取，占用无法读取")
        feed.push(Fixture.idle.snapshot); p.refresh(feed); #expect(buttons(table(p)).count == 9 && feed.now.batteryNow == "已接电源")
    }
    @Test func 要读的只有两样() { #expect(pane(.idle).0.needs == [.basics, .sensors]) }
}
