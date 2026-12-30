import AppKit
import Fixture
import Testing
@testable import Core
@testable import Kit

@Suite struct 菜单栏图标 {
    let feed = Fixture.idle.feed()
    func set(_ s: Snapshot) { feed.load(s, trail: feed.trail, procs: feed.procs, day: feed.day) }
    func own(_ parts: IconPart..., change: (inout Settings) -> Void = { _ in }) -> Settings { var v = Settings(); v.icon = .custom; v.iconParts = parts; change(&v); return v }
    /// 新拼一个，看它的样子和念什么
    func make(_ v: Settings, _ s: Snapshot = Fixture.idle.snapshot) -> (face: IconFace, says: String) { set(s); var m = IconMaker(); let f = m.make(v, feed); return (f, m.spoken) }
    /// 真的画一遍，数有几个像素不是空的
    func ink(_ f: IconFace, _ k: CGFloat = 1) -> Int {
        let w = Int(f.width * k), h = Int(IconFace.height * k), c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: k, y: -k); f.draw(c, dark: true); let p = c.data!.assumingMemoryBound(to: UInt8.self); return (0..<w * h).filter { p[$0 * 4 + 3] > 0 }.count
    }
    /// 四周多留 6 点再画一遍，框外面最浓的一个像素有多浓。菜单栏上图标只有框这么大，画出去的会被切平
    func spill(_ f: IconFace, _ k: CGFloat) -> UInt8 {
        let m: CGFloat = 6, w = Int((f.width + m * 2) * k), h = Int((IconFace.height + m * 2) * k), c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: k, y: -k); c.translateBy(x: m, y: m); f.draw(c, dark: true)
        let p = c.data!.assumingMemoryBound(to: UInt8.self), e = Int(m * k), inside = CGRect(x: e, y: e, width: w - e * 2, height: h - e * 2)
        return (0..<w * h).filter { !inside.contains(CGPoint(x: $0 % w, y: $0 / w)) }.map { p[$0 * 4 + 3] }.max() ?? 0
    }
    func tones(_ f: IconFace) -> [IconFace.Tone] { f.blocks.flatMap { $0 }.compactMap { switch $0 { case let .ring(_, _, t), let .number(_, t, _), let .curve(_, _, t, _), let .bar(_, _, t), let .dot(t), let .cell(_, t), let .flow(_, _, t): t; default: nil } } }
    /// 平时、忙、什么都读不到、核多数大全满
    var odd: [Snapshot] { var s = Fixture.busy.snapshot; s.cpu.cores = (0..<32).map { .init(kind: $0 < 8 ? .efficiency : .performance, use: 100) }; s.network.down = 9.99e11; s.network.up = 9.99e11; s.disk.read = 9.99e11; s.disk.write = 9.99e11; return [Fixture.idle.snapshot, Fixture.busy.snapshot, Snapshot(), s] }

    @Test(arguments: Settings.IconStyle.allCases) func 现成的_什么数都画得出(_ style: Settings.IconStyle) {
        for s in odd { var v = Settings(); v.icon = style; let f = make(v, s).face; #expect((20...320).contains(f.width) && f.width == ceil(f.width)); #expect(ink(f) > 20 && ink(f, 2) > 80) }
    }
    @Test(arguments: IconPart.Reading.allCases) func 自己拼的_每种画法什么数都画得出(_ r: IconPart.Reading) {
        for s in odd { for p in IconPart.pictures(r) { for t in IconPart.Tag.allCases {
            let f = make(own(IconPart(r, p, tag: t, second: .fan, text: "{CPU}，{温度}")), s).face; #expect((14...220).contains(f.width) && f.width == ceil(f.width)); #expect(ink(f) > 10 && ink(f, 2) > 40)
        } } }
    }
    @Test(arguments: IconPart.Reading.allCases) func 每种画法都不画到框外面(_ r: IconPart.Reading) {
        // 字的边会虚出去一丝，不算
        for s in odd { for p in IconPart.pictures(r) { for number in [true, false] { let f = make(own(IconPart(r, p, number: number)), s).face; #expect(spill(f, 1) < 8 && spill(f, 2) < 8, "\(String(describing: p)) \(number)") } } }
    }
    /// 只画一个圈，放大 32 倍。返回的函数看一个点有多浓，点用半径和从头走过几度来说：255 是走过的，60 上下是轨道，0 是空的
    func ring(_ f: Double?, gauge: Bool) -> (_ r: CGFloat, _ deg: CGFloat) -> UInt8 {
        let k: CGFloat = 32, w = Int(16 * k), h = Int(IconFace.height * k), c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var face = IconFace(); face.blocks = [[.ring(f, gauge: gauge, .plain)]]; c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: k, y: -k); face.draw(c, dark: true)
        let p = [UInt8](UnsafeBufferPointer(start: c.data!.assumingMemoryBound(to: UInt8.self), count: w * h * 4))
        return { r, deg in let a = ((gauge ? -210 : -90) + deg) * .pi / 180; return p[(Int((11 + r * sin(a)) * k) * w + Int((8 + r * cos(a)) * k)) * 4 + 3] }
    }
    @Test func 圈的轨道和走过的一样宽_两头是圆的_长短不变() {
        for gauge in [true, false] { for f in [0.12, 0.3, 0.62, 0.9] {
            let at = ring(f, gauge: gauge), end = (gauge ? 240 : 360) * f, why: Comment = "\(gauge) \(f)"
            #expect(at(6.75, 0.6) == 255 && at(6.75, end - 0.6) == 255 && at(6.75, end + 0.9) < 120, why); #expect(at(7.9, 0.6) < 120 && at(7.9, end - 0.6) < 120 && at(5.6, end - 0.6) < 120, why)
            // 走过的中间、剩下的轨道中间，里外两条边都在同一个地方
            for deg in [end / 2, (end + (gauge ? 240 : 360)) / 2] { let (inner, outer) = (at(5.6, deg), at(7.9, deg)); #expect(inner == outer && (deg < end ? 255...255 : 60...68).contains(inner) && at(5.4, deg) == 0 && at(8.1, deg) == 0, why) }
            // 轨道的两头也是圆的，开头藏在走过的下面
            if gauge { #expect(at(7.9, 0.6) == 0 && at(7.5, 1.9) == 0 && at(7, 239.4) > 0 && at(7.9, 239.4) == 0, why) }
        } }
        let dot = ring(0.01, gauge: false), none = ring(nil, gauge: true), full = ring(1, gauge: false); #expect(dot(6.75, 10.6) == 255 && dot(6.75, 23) < 120)
        #expect(none(7, 0.6) > 0 && none(7, 239.4) > 0 && none(7.9, 0.6) == 0 && (0..<240).allSatisfy { none(7, CGFloat($0) + 0.5) < 120 }); #expect((0..<360).allSatisfy { full(6.75, CGFloat($0)) == 255 })
    }
    @Test func 从没电到充满都画得出() { for n in 0...100 { var s = Fixture.idle.snapshot; s.battery?.percent = Double(n); let f = make(own(IconPart(.battery, .cell)), s).face; #expect(ink(f) > 20 && ink(f, 2) > 80) } }
    @Test func 九和十之间跳宽度不变_变短了先留一分钟() {
        var m = IconMaker(), v = Settings(), s = Fixture.idle.snapshot; v.icon = .cores; s.cpu.system = 0
        func wide(_ use: Double) -> CGFloat { s.time += 1; s.cpu.user = use; set(s); return m.make(v, feed).width }
        let two = wide(9), more = wide(10), three = wide(100); #expect(two == more && three > two); for _ in 0..<59 { #expect(wide(9) == three) }; #expect(wide(9) == two)
    }
    @Test func 现成的两个数挨得近一点_和稿子一样() {
        var v = Settings(); v.icon = .numbers; let near = make(v).face, far = make(own(IconPart(.temperature), IconPart(.cpu))).face; #expect(near.blocks == far.blocks && near.width == far.width - 2)
    }
    @Test func 写出来一样就不用重画() {
        func face(_ t: Double) -> IconFace { var s = Fixture.idle.snapshot; s.cpu.temperature = t; return make(Settings(), s).face }; #expect(face(43.1) == face(43.4) && face(43.1) != face(44))
    }
    @Test func 小曲线每格记最高的一刻_合着盖子的那段断开() {
        let t = Date(timeIntervalSince1970: 240 * 1000); var r = Recent()
        for i in 0...7200 where !(3000..<3600).contains(i) { r.add(t.addingTimeInterval(Double(i)), i == 1300 ? 99 : 45) }
        let v = r.values(t.addingTimeInterval(7200), 50); #expect(v.count == 31 && v.last == 50); #expect(v.compactMap { $0 }.max() == 99); #expect(v[13] == nil && v[14] == nil && v[12] != nil && v[15] != nil)
    }
    @Test func 变不变色() {
        func all(_ t: IconTint, _ f: Fixture, paused: Bool = false) -> [IconFace.Tone] { tones(make(own(IconPart(.temperature, .ring), IconPart(.memory), IconPart(.cpu, .bar), IconPart(.disk)) { $0.iconTint = t; $0.paused = paused }, f.snapshot).face) }
        // 依次是温度的圈和数、内存、CPU 的柱和数、磁盘
        #expect(all(.whenHot, .idle) == .init(repeating: .plain, count: 6) && all(.whenHot, .busy) == [.hot, .hot, .warn, .hot, .hot, .plain])
        #expect(all(.always, .idle) == .init(repeating: .calm, count: 6) && all(.always, .busy) == [.hot, .hot, .warn, .hot, .hot, .calm])
        // 没有线的几样：一直上色时只有图是蓝的
        func free(_ t: IconTint, paused: Bool = false) -> [IconFace.Tone] { tones(make(own(IconPart(.power, .line), IconPart(.write, .line), IconPart(.network, .flow), IconPart(.fan)) { $0.iconTint = t; $0.paused = paused }, Fixture.busy.snapshot).face) }
        #expect(free(.always) == [.calm, .plain, .calm, .plain, .calm, .plain]); #expect([free(.whenHot), free(.never), free(.always, paused: true)].allSatisfy { $0 == .init(repeating: .plain, count: 6) })
        #expect(all(.never, .busy) == .init(repeating: .plain, count: 6) && all(.always, .busy, paused: true) == all(.never, .busy)); #expect(make(own(IconPart(.cpu)) { $0.paused = true }).face.isPaused)
    }
    /// 菜单栏的底照稿子那张桌面算，面板开着时再垫一层
    @Test func 图标上的字和底至少四点五比一() {
        func light(_ c: [CGFloat]) -> CGFloat { zip([0.2126, 0.7152, 0.0722], c).reduce(0) { $0 + $1.0 * ($1.1 <= 0.04045 ? $1.1 / 12.92 : pow(($1.1 + 0.055) / 1.055, 2.4)) } }
        for isDark in [false, true] { for isOpen in [false, true] {
            let ink = BarInk.of(dark: isDark, open: isOpen), bar = Ink.hex(isDark ? 0x14191F : 0xE5EAEE).components!, pad = BarInk.pad(dark: isDark).components!, back = light((0..<3).map { bar[$0] + (isOpen ? (pad[$0] - bar[$0]) * pad[3] : 0) })
            for (n, c) in zip(["数", "单位", "蓝", "橙", "红"], [ink.ink, ink.ink2, ink.calm, ink.warn, ink.hot]) { let l = light(c.components!), k = (max(l, back) + 0.05) / (min(l, back) + 0.05); #expect(k >= 4.5, "\(n) \(isDark ? "深" : "浅")\(isOpen ? "，面板开着" : "")") }
        } }
    }
    @Test func 电量剩得少才算要紧_插着电的不算() {
        func tone(_ n: Double, _ state: Battery.State = .unplugged) -> IconFace.Tone? { var s = Fixture.idle.snapshot; s.battery?.percent = n; s.battery?.state = state; return tones(make(own(IconPart(.battery, .cell)), s).face).first }
        #expect([100, 40, 39, 20, 19, 0].map { tone($0) } == [.plain, .plain, .warn, .warn, .hot, .hot]); #expect(tone(5, .charging) == .plain)
    }
    /// 高矮是占用，颜色看这个核自己多热：满了不热的不变，闲着热的变
    @Test func 每个核照自己的温度上色_两种核中间隔开() throws {
        var s = Fixture.idle.snapshot; s.cpu.cores = [.init(kind: .efficiency, use: 100, temperature: 60), .init(kind: .efficiency, use: 0, temperature: 80), .init(kind: .performance, use: 50, temperature: 95), .init(kind: .performance, use: 100)]
        func cores(_ change: (inout Settings) -> Void = { _ in }) throws -> [IconFace.Tone] {
            guard case let .cores(high, breaks, tones)? = make(own(IconPart(.cpu, .cores), change: change), s).face.blocks[0].first else { Issue.record("没画每个核"); return [] }
            #expect(high == [28, 0, 14, 28] && breaks == [2]); return tones
        }
        #expect(try cores() == [.plain, .warn, .hot, .plain]); #expect(try cores { $0.iconTint = .always } == [.calm, .warn, .hot, .calm])
        for change in [{ $0.iconTint = .never }, { $0.paused = true }, { $0.off = [.temperature] }] as [(inout Settings) -> Void] { #expect(try cores(change) == .init(repeating: .plain, count: 4)) }
        func wide(_ breaks: Set<Int>) -> CGFloat { var f = IconFace(); f.blocks = [[.cores([9, 9, 9, 9], breaks: breaks, .init(repeating: .plain, count: 4))]]; return f.width }; #expect(wide([2]) == wide([]) + 2)
    }
    @Test func 断网满十秒_两个速度和图变橙() {
        var s = Fixture.idle.snapshot; s.network.isOnline = false; s.network.up = 0; s.network.down = 0
        func tones(_ tint: IconTint = .whenHot) -> [IconFace.Tone] { if case let .rows(rows, _)? = make(own(IconPart(.network, .speed)) { $0.iconTint = tint }, s).face.blocks[0].first { rows.map(\.tone) } else { [] } }
        #expect(tones() == [.warn, .warn] && tones(.always) == [.warn, .warn] && tones(.never) == [.plain, .plain]); let flow = own(IconPart(.network, .flow)); #expect(self.tones(make(flow, s).face) == [.warn]); s.network.isOnline = true; #expect(tones() == [.plain, .plain] && tones(.always) == [.plain, .plain] && self.tones(make(flow, s).face) == [.plain])
    }
    @Test func 用和剩_到了线两个数一起变() {
        var s = Fixture.busy.snapshot; s.disk.volumes[0].free = 30e9
        for r in [IconPart.Reading.memory, .disk] { guard case let .rows(rows, _)? = make(own(IconPart(r, .used)), s).face.blocks[0].first else { Issue.record("不是两行"); return }; #expect(rows.map(\.tone) == (r == .memory ? [.warn, .warn] : [.hot, .hot])) }
    }
    /// 小箭头只有蓝和白，别的地方一点不变；暂停着整个图标灰一档，它不灰
    @Test func 有新版_后面多一个蓝底小箭头() {
        for isPaused in [false, true] {
            var f = make(own(IconPart(.cpu)) { $0.paused = isPaused }).face; let was = f.width, plain = shot(f, was); f.isFresh = true; let all = shot(f, was); #expect(f.width == was + 18)
            #expect(all.icon == plain.icon && plain.rest.isEmpty); let mark = all.rest; #expect(mark.contains([61, 132, 236, 255]) && mark.contains([255, 255, 255, 255]) && !mark.contains { $0[3] == 255 && $0[0] > $0[2] })
        }
    }
    /// 画在深色菜单栏上，2 倍。前 w 宽是图标自己，后面有颜色的都算小箭头
    func shot(_ f: IconFace, _ wide: CGFloat) -> (icon: [UInt8], rest: Set<[UInt8]>) {
        let w = Int(f.width) * 2, h = Int(IconFace.height) * 2, c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 2, y: -2); f.draw(c, dark: true); let p = c.data!.assumingMemoryBound(to: UInt8.self); var icon: [UInt8] = [], rest: Set<[UInt8]> = []
        for i in 0..<w * h { let dot = (0..<4).map { p[i * 4 + $0] }; if i % w < Int(wide) * 2 { icon += dot } else if dot[3] > 0 { rest.insert(dot) } }
        return (icon, rest)
    }
    /// 柱子从上到下是哪几截、各高几个像素。底是垫的，浅的是用户，深的是系统
    func column(system: Double?, user: Double, _ k: CGFloat = 1) -> [String] {
        var s = Fixture.idle.snapshot; s.cpu.system = system; s.cpu.user = user; let f = make(own(IconPart(.cpu, .split, number: false)), s).face, w = Int(f.width * k), h = Int(IconFace.height * k)
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: k, y: -k); f.draw(c, dark: true); let p = c.data!.assumingMemoryBound(to: UInt8.self); var out: [(name: String, high: Int)] = []
        for y in 0..<h { let a = p[(y * w + w / 2) * 4 + 3], n = a == 0 ? "空" : a < 100 ? "底" : a < 255 ? "浅" : "深"; if out.last?.name == n { out[out.count - 1].high += 1 } else { out.append((n, 1)) } }
        return out.dropFirst().dropLast().map { "\($0.name)\($0.high)" }
    }
    @Test func 柱分两截_下面深的是系统_再少也各露一个像素() {
        // 高 14 点：系统 25% 是 3.5 点，用户 50% 是 7 点。1 倍屏上取整
        #expect(column(system: 25, user: 50, 2) == ["底7", "浅14", "深7"]); #expect(column(system: 25, user: 50) == ["底3", "浅7", "深4"])
        #expect(column(system: 1, user: 9, 2) == ["底25", "浅1", "深2"]); #expect(column(system: 1, user: 9) == ["底12", "浅1", "深1"]); #expect(column(system: 12, user: 1) == ["底12", "浅1", "深1"])
        // 一共只有一格就都算系统的；一边是 0 就只有另一边
        #expect(column(system: 1, user: 3) == ["底13", "深1"]); #expect(column(system: 0, user: 50) == ["底7", "浅7"]); #expect(column(system: 50, user: 0) == ["底7", "深7"])
    }
    @Test func 柱分两截_念得出系统占多少_读不到就是普通的一根() {
        var s = Fixture.idle.snapshot; let two = own(IconPart(.cpu, .split)); #expect(make(two, s).says == "CPU 9%，系统 3%")
        s.cpu.system = nil; let one = make(own(IconPart(.cpu, .bar)), s); #expect(make(two, s) == one)
    }
    @Test func 画法对不上读数就用头一种_最多四块_一块没有就放温度() {
        #expect(make(own(IconPart(.battery, .cores))).face == make(own(IconPart(.battery, .cell))).face); var v = own(); #expect(make(v).face == make(Settings()).face); v.iconParts = .init(repeating: IconPart(.cpu), count: 6); #expect(make(v).face.blocks.count == 4)
    }
    @Test func 这台电脑没有的和关掉的不出现_全没了也留个能点的() {
        var s = Fixture.idle.snapshot; s.battery = nil; s.fans = []; var v = own(IconPart(.battery), IconPart(.fan), IconPart(.text, text: " "), IconPart(.gpu)); #expect(make(v, s).says == "GPU 3%"); v.off = [.gpu]; #expect(make(v, s).face.blocks == [[.sign(.bolt)]])
    }
    @Test func 网速小的时候静一分钟才藏_一有动静马上出来() {
        var m = IconMaker(), s = Fixture.idle.snapshot; let v = own(IconPart(.cpu), IconPart(.network, .speed, hush: 100))
        func blocks(_ down: Double) -> Int { s.time += 1; s.network.down = down; set(s); return m.make(v, feed).blocks.count }
        #expect(blocks(5e3) == 1 && blocks(2e5) == 2); for _ in 0..<59 { #expect(blocks(5e3) == 2) }; #expect(blocks(5e3) == 1 && blocks(2e5) == 2)
    }
    @Test func 磁盘读写_写在上面读在下面_关掉磁盘就没有() throws {
        let v = own(IconPart(.io, .speed)), one = make(v), part = try #require(one.face.blocks[0].first); #expect(one.says == "磁盘写 1.1 MB/s，读 300 KB/s" && one.face.blocks == [[part]])
        guard case let .rows(rows, width) = part else { Issue.record("不是两行"); return }; #expect(rows.map(\.head) == [.name("写"), .name("读")] && rows.map(\.value.text) == ["1.1 MB/s", "300 KB/s"] && width == 52)
        #expect(make(own(IconPart(.read, tag: .word), IconPart(.write, .two, second: .read))).says == "磁盘读 300 KB/s，磁盘写 1.1 MB/s，磁盘读 300 KB/s")
        #expect(make(own(IconPart(.cpu), IconPart(.io, .flow), IconPart(.read), IconPart(.write)) { $0.off = [.disk] }).says == "CPU 9%")
    }
    /// 读写一秒一个样，从几 KB 到几 GB
    @Test(arguments: [IconPart(.read), IconPart(.read, .line, tag: .word), IconPart(.write, .two, second: .read), IconPart(.io, .speed), IconPart(.io, .flow)]) func 读写怎么跳_图标都一样宽(_ p: IconPart) {
        #expect(Set([0, 3e3, 45e3, 300e3, 1.2e6, 12e6, 888e6, 1.8e9, 12e9].map { n in var s = Fixture.idle.snapshot; s.disk.read = n; s.disk.write = n; return make(own(p), s).face.width }).count == 1)
    }
    @Test func 磁盘闲着时图贴着底_忙了才高() {
        /// 一直读写这么多，图上最高到哪
        func top(_ n: Double, _ p: IconPart) -> [Double] {
            let f = Feed(); var s = Fixture.idle.snapshot, m = IconMaker(); s.disk.read = n; s.disk.write = n; for _ in 0..<70 { s.time += 1; f.push(s) }
            switch m.make(own(p), f).blocks[0].first { case let .flow(up, down, _): return [Double(up.max()!), Double(down.max()!)]; case let .curve(v, _, _, _): return [v.compactMap { $0 }.max()!]; default: return [] }
        }
        #expect(top(3e5, IconPart(.io, .flow)) == [1, 1] && top(1e9, IconPart(.io, .flow)) == [6, 6]); #expect(top(3e5, IconPart(.write, .line))[0] < 0.05 && top(1e9, IconPart(.read, .line))[0] > 0.9)
    }
    @Test func 叠两行_下面那行不和上面一样() {
        #expect(IconPart(.cpu, .two, second: .cpu).below == .temperature && IconPart(.fan, .two, second: .fan).below == .cpu && IconPart(.cpu, .two, second: .time).below == .time)
        #expect(make(own(IconPart(.cpu, .two, second: .cpu))).says.contains(L("温度")))
    }
    /// 中文输入法打出来的大括号是全角的
    @Test func 全角的大括号也认() { #expect(make(own(IconPart(.text, text: "｛CPU｝ ｛温度}"))).says == "9% 43°") }
    @Test func 大括号里的名字换成数_认不出来的留着() { #expect(make(own(IconPart(.text, text: "{CPU} { 内存 }{temperature} {没这个} {"))).says == "9% 62%43° {没这个} {") }
    /// 读写两个数，得说清楚要哪个
    @Test func 大括号里能写读和写() { #expect(make(own(IconPart(.text, text: "{读} {磁盘写} {Write} {磁盘读写}"))).says == "300 KB/s 1.1 MB/s 1.1 MB/s {磁盘读写}") }
    /// 主时区、本机、别的城市三种，前面写不写名字
    @Test(arguments: [HourStyle.h24, .h12]) func 时间块写哪座城市的钟点_名字写了才画_念的说清是哪儿(_ h: HourStyle) {
        let t = Fixture.idle.now, tokyo = City("Asia/Tokyo"), mine = City("Asia/Tokyo", name: "办公室")
        func make(_ p: IconPart) -> (face: IconFace, says: String) { self.make(own(p) { $0.hours = h; $0.homeCity = City(HomeZone.now.identifier, name: "家"); $0.cities = [mine] }) }
        func clock(_ z: TimeZone) -> IconFace.Part { .number(WorldClock.amount(t, z, h), .plain, digits: 0) }; func said(_ z: TimeZone) -> String { WorldClock.time(t, z, h) }
        let plain = make(IconPart(.time)); #expect(plain.face.blocks == [[clock(HomeZone.now)]] && plain.says == "时间 " + said(HomeZone.now))
        let home = make(IconPart(.time, tag: .word, isNamed: true)); #expect(home.face.blocks == [[.word(IconPart.Reading.time.short), .word("家"), clock(HomeZone.now)]] && home.says == "家 " + said(HomeZone.now))
        let here = make(IconPart(.time, town: .here, isNamed: true)); #expect(here.face.blocks[0].last == clock(HomeZone.system) && here.face.blocks[0].count == 2)
        #expect(make(IconPart(.time, town: .city(tokyo), isNamed: true)).face.blocks == [[.word("东京"), clock(tokyo.timeZone)]]); #expect(make(IconPart(.time, town: .city(mine), isNamed: true)).face.blocks[0].first == .word("办公室"))
        let quiet = make(IconPart(.time, town: .city(tokyo))); #expect(quiet.face.blocks == [[clock(tokyo.timeZone)]] && quiet.says == "东京 " + said(tokyo.timeZone))
        if case let .number(a, _, _)? = quiet.face.blocks[0].last, h == .h12 { #expect(["上午", "下午"].contains(a.unit) && !a.number.contains(" ")) }
        // 自己写的文字里一直是主时区；换成别的读数，挑过的城市不算
        #expect(make(IconPart(.text, text: "{时间}", town: .city(tokyo), isNamed: true)).says == said(HomeZone.now) && make(IconPart(.cpu, town: .city(tokyo), isNamed: true)).face == make(IconPart(.cpu)).face)
    }
    @Test func 主时区改了叫法_图标上的名字跟着换() {
        var m = IconMaker(), v = own(IconPart(.time, isNamed: true)); func word(_ n: String) -> Bool { v.homeCity = City(HomeZone.now.identifier, name: n); return m.make(v, feed).blocks[0].first == .word(n) }; #expect(word("家") && word("老家"))
    }
    @Test(arguments: [HourStyle.h24, .h12]) func 写秒_城市和时间都写_跳秒时不变宽_念的不带秒(_ h: HourStyle) {
        let tokyo = City("Asia/Tokyo"), v = own(IconPart(.time), IconPart(.text, text: "{时间}"), IconPart(.time, town: .city(tokyo), isNamed: true)) { $0.clockSeconds = true; $0.hours = h }, t = feed.now.time; var m = IconMaker()
        let all = (0..<60).map { n in feed.turn(to: t + Double(n)); return (face: m.make(v, feed), says: m.spoken) }; #expect(Set(all.map(\.face.width)).count == 1 && Set(all.map(\.says)).count == 1); for (a, b) in zip(all, all.dropFirst()) { #expect(zip(a.face.blocks, b.face.blocks).allSatisfy { $0 != $1 }) }
        let here = WorldClock.time(t, HomeZone.now, h); #expect(all[0].says == "时间 \(here)，\(here)，东京 " + WorldClock.time(t, tokyo.timeZone, h))
    }
    /// 采集靠它决定要不要对着整秒拨钟。拿真画出来的对：只有钟走了一秒，图标变了没有
    @Test func 哪一块写着几点_说的和画的一样() {
        let t = feed.now.time; func moves(_ p: IconPart) -> Bool { let v = own(p) { $0.clockSeconds = true }; var m = IconMaker(); feed.turn(to: t); let a = m.make(v, feed); feed.turn(to: t + 1); return m.make(v, feed) != a }
        var all = ["{时间}", "｛ time }", "现在 {Time}", "时间", "{CPU}", "{时间", ""].map { IconPart(.text, text: $0) }
        for r in IconPart.Reading.allCases where r != .text { for k in IconPart.pictures(r) { all += [.time, .fan].map { IconPart(r, k, second: $0) } } }
        for p in all { #expect(p.showsTime == moves(p), "\(p)") }; #expect(all.count(where: \.showsTime) == 3 + 2 + 8)
    }
    @Test func 读屏软件念得出每个数() {
        var v = Settings(); v.icon = .four; #expect(make(v).says == "温度 43°，CPU 9%，内存 62%，上传 12 KB/s，下载 40 KB/s")
        #expect(make(own(IconPart(.memory, .used), IconPart(.battery, .left), IconPart(.cpu, .two, second: .fan))).says == "内存已用 19.8 GB，剩余 12.2 GB，电池 90%，已接电源，CPU 9%，风扇 停转")
    }
}

/// 换的是整个进程的时区，别的测试会跟着歪。平时跳过，另起一趟才跑
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["FP_ALONE"] == "1")) struct 图标上的时间_单独跑 {
    /// 菜单栏上的那张和上次一样就不重画，所以钟没走、只换了时区，样子也得跟着变
    @Test func 按主时区_换了马上变() {
        let feed = Fixture.idle.feed(), t = feed.clock; var v = Settings(), m = IconMaker(); v.icon = .custom; v.hours = .h24; v.iconParts = [IconPart(.time), IconPart(.text, text: "{时间}")]
        func see(_ home: City?) -> IconFace { v.homeCity = home; HomeZone.use(v); return m.make(v, feed) }
        /// 画出来的和念的
        func isRight(_ f: IconFace, _ z: String) -> Bool { f.blocks[0].contains(.number(WorldClock.amount(t, TimeZone(identifier: z)!, .h24), .plain, digits: 0)) && m.spoken == clock(z) }
        func clock(_ z: String) -> String { let s = WorldClock.time(t, TimeZone(identifier: z)!, .h24); return IconPart.Reading.time.name + " " + s + L("，") + s }
        let tokyo = see(City("Asia/Tokyo")); #expect(isRight(tokyo, "Asia/Tokyo")); let paris = see(City("Europe/Paris")); #expect(isRight(paris, "Europe/Paris") && tokyo != paris)
        setenv("TZ", "America/Los_Angeles", 1); NSTimeZone.resetSystemTimeZone(); #expect(isRight(see(nil), "America/Los_Angeles"))
    }
}
