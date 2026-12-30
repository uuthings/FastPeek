import AppKit
import Core
import Kit

/// 选中的零件自己的几个数。CPU 是每个核的柱，内存是一条分成几段的横条，散热片是几根横条，别的零件是四个数。
final class Facts: Box {
    static let width: CGFloat = 320
    private let ink: Ink, title = TextLine(), note = LiveLine(), voice = Voice(CGRect(x: 0, y: 16, width: width, height: 24))
    private var body: Box?, shown: Part.ID?
    private var cores: CoreBoard? { body as? CoreBoard }

    init(ink: Ink) {
        self.ink = ink; super.init(CGRect(x: 0, y: 0, width: Self.width, height: 160)); add(title, 0, 32.5); add(note.line, Self.width, 32.5, .right); addSubview(voice)
    }

    func show(_ part: Part, _ s: Snapshot, look: Look, _ feed: Feed) {
        if part.id != shown {
            shown = part.id; body?.removeFromSuperview(); note.forget()
            let b: Box = switch part.id { case .cpu: CoreBoard(width: Self.width, bar: 36, gap: 6, ink: ink); case .memory: Keys(ink); case .sink: Bars(ink); default: Four(ink) }
            body = add(b, 0, part.id == .cpu ? 44 : 0); b.refresh(feed)
        }
        let full = L("上限 %@", Format.degree(110).text); var name = "", say: [TextLine.Run] = []
        switch part.id {
        case .cpu:
            // 颜色一直跟着这个核的温度走：核满了是在干活，热过头才是有事
            name = look == .use ? L("每个核的占用") : L("每个核的温度"); cores?.isHeat = look == .temperature; cores?.note = look == .use ? L("颜色表示温度") : full
            let load = s.cpu.load.map { String(format: "%.1f", $0) }
            say = [ink.small(L("功耗") + " ")] + (s.cpu.watts.map(Format.watts) ?? Snapshot.unknown).tiny(ink) + (load.isEmpty ? [] : [ink.small(L("负载") + " ", gap: 12), .init(load.joined(separator: " "), Fonts.number(Size.body), ink.ink)])
        case .memory: name = L("内存使用情况"); say = [ink.small(L("共 %@", Format.memory(s.memory.total).text))]; (body as? Keys)?.show(s)
        case .sink:
            name = L("散热情况"); say = [ink.small(full)]
            (body as? Bars)?.show([(L("芯片"), s.cpu.temperature), (L("散热片"), part.temperature?(s))] + (s.fans.isEmpty ? [] : [(L("左风道"), s[Part.air(0)]), (L("右风道"), s[Part.air(1)])]))
        default: let f = facts(part, s); name = f.name; say = f.say; (body as? Four)?.show(f.list)
        }
        title.set(name, Fonts.text(Size.body, .semibold), ink.ink)
        // 英文长，写不下就整句不写，不去压标题
        note.set(say); if note.line.width > Self.width - title.width - 12 { note.set([]) }; note.line.put(Self.width, 32.5, .right); voice.read(name, say.map(\.text).joined())
    }

    /// 四个数的那几样：标题，右头的说明，和一个个叫什么、多少
    private func facts(_ part: Part, _ s: Snapshot) -> (name: String, say: [TextLine.Run], list: [(String, Amount)]) {
        func n(_ v: Double?, _ f: (Double) -> Amount) -> Amount { v.map(f) ?? Snapshot.unknown }
        func percent(_ v: Double) -> Amount { Amount(String(Int(v.rounded())), "%") }
        func whole(_ v: Double, _ unit: String) -> Amount { Amount(String(Int(v.rounded())).replacing("-", with: "−"), unit) }
        func size(_ v: Double) -> Amount { v < 999.5e9 ? whole(v / 1e9, "GB") : Format.storage(v) }
        switch part.id {
        case .gpu:
            let g = s.gpu, say = g.renderer.map { r in [ink.small(L("渲染") + " ")] + percent(r).tiny(ink) + (g.tiler.map { [ink.small(L("，") + L("几何") + " ")] + percent($0).tiny(ink) } ?? []) } ?? []
            return (L("频率、功耗和显存"), say, [(L("频率"), n(g.mhz) { $0 >= 1000 ? Amount(String(format: "%.2f", $0 / 1000), "GHz") : whole($0, "MHz") }), (L("功耗"), n(g.watts, Format.watts)), (L("显存"), n(g.memory, Format.memory)), (L("神经引擎"), n(s.ane.use, Format.percent))])
        case .ane: return (L("占用和读写"), [], [(L("占用"), n(s.ane.use, Format.percent)), (L("读"), n(s.ane.read, Format.io)), (L("写"), n(s.ane.write, Format.io))])
        case .disk:
            let d = s.disk.system
            return (L("读写和空间"), d.map { [ink.small(L("共 %@", size($0.total).text))] } ?? [], [(L("读"), n(s.disk.read, Format.io)), (L("写"), n(s.disk.write, Format.io)), (L("剩余"), n(d?.free, size)), (L("可清除"), n(d?.purgeable, size))])
        case .wifi:
            let w = s.network.wifi, kind = [w?.standard, w?.band].compactMap(\.self).joined(separator: L("，"))
            return (L("网速和信号"), [ink.small(kind)], [(L("下载"), s[.down]), (L("上传"), s[.up]), (L("信号"), n(w?.signal) { whole($0, "dBm") }), (L("速率"), n(w?.rate) { whole($0, "Mbps") })])
        case .battery:
            let b = s.battery, out = b?.state == .unplugged, left = b?.minutes.map { Self.span($0) }
            let flow = b?.watts.map { abs($0) < 0.05 ? "" : $0 > 0 ? L("，充电") : L("，放电") } ?? ""
            return (L("健康和充放电"), out ? [] : [ink.small(s.batteryNow ?? "")], [out && left != nil ? (L("剩余时间"), left!) : (L("现在"), s[.battery]), (L("健康"), n(b?.health, percent)), (L("循环"), b?.cycles.map { Amount(String($0), L("次")) } ?? Snapshot.unknown), (L("功率") + flow, n(b?.watts) { Format.watts(abs($0)) })])
        case .fan(let i):
            let f = s.fans.indices.contains(i) ? s.fans[i] : nil, other = s[Part.air(1 - i)], mine = part.temperature?(s); func turns(_ v: Double) -> String { String(Int(v.rounded())) }
            var list = [(L("转速"), n(f?.rpm, Part.turns)), (L("目标"), n(f?.target, Part.turns))]
            if let low = f?.min, let high = f?.max { list.append((L("转速范围"), Amount(turns(low) + "–" + turns(high), L("转")))) }
            if s.fans.count > 1, let other { list.append((i == 0 ? L("右侧 %@，相差", Format.degree(other).text) : L("左侧 %@，相差", Format.degree(other).text), n(mine) { Format.degreeGap(abs($0.rounded() - other.rounded())) })) }
            return (L("转速和温差"), [ink.small(L("仅显示，不可调节"))], list)
        default: return (L("左右两侧"), [], Part.Side.allCases.map { ($0 == .left ? L("左侧") : L("右侧"), n(Part.Side.supply($0, s), Format.watts)) })
        }
    }
    /// 还能用多久：不到一小时写分钟，不然写小时，留一位小数
    static func span(_ minutes: Double) -> Amount { minutes.rounded() < 60 ? Amount(String(Int(minutes.rounded())), L("分钟")) : Amount(String(format: "%.1f", minutes / 60), L("小时")) }
}

private extension Amount {
    /// 说明里带的数：比字大一号、深一档，单位和字一样
    func tiny(_ ink: Ink) -> [TextLine.Run] { self == Snapshot.unknown ? [ink.small(number)] : runs(Size.body, ink.ink, unit: ink.ink2, unitSize: Size.note, gap: 2) }
}

/// 四个数，两行两列：小字是叫什么，大字是多少
private final class Four: Box {
    private let ink: Ink, cells = (0..<4).map { _ in (name: TextLine(), number: LiveLine(), voice: Voice()) }
    init(_ ink: Ink) {
        self.ink = ink; super.init(CGRect(x: 0, y: 0, width: Facts.width, height: 160))
        for (i, c) in cells.enumerated() { let x = CGFloat(i % 2) * 168, y = CGFloat(i / 2) * 53.5; add(c.name, x, 61 + y); add(c.number.line, x, 88 + y); c.voice.frame = CGRect(x: x, y: 48 + y, width: 152, height: 44); addSubview(c.voice) }
    }
    func show(_ list: [(String, Amount)]) {
        for (i, c) in cells.enumerated() {
            let f = list.indices.contains(i) ? list[i] : ("", Amount("")); c.name.set(f.0, Fonts.text(Size.note), ink.ink2, limit: 152); c.voice.read(f.0, f.1.text)
            // 写成字的（停转）比数字小，往上提一点，看着才齐
            c.number.set(f.1.number.isEmpty ? [] : f.1.runs(Size.head, ink)); c.number.line.put(CGFloat(i % 2) * 168, 88 + CGFloat(i / 2) * 53.5 - (f.1.isWord ? 3 : 0))
        }
    }
}

/// 内存由哪几块组成：一条横条，底下写每块叫什么、多少
private final class Keys: Box {
    private let ink: Ink, lines = (0..<6).map { _ in (dot: Layer(), name: TextLine(), number: TextLine(), voice: Voice()) }
    private var parts: [Parts.Part] = []
    init(_ ink: Ink) {
        self.ink = ink; super.init(CGRect(x: 0, y: 0, width: Facts.width, height: 160))
        for (i, l) in lines.enumerated() {
            let x = CGFloat(i % 2) * 172, y = 80 + CGFloat(i / 2) * 25; l.dot.frame = CGRect(x: x, y: y - 8, width: 8, height: 8); l.dot.cornerRadius = 2; add(l.dot); add(l.name, x + 14, y); add(l.number, x + 148, y, .right)
            l.voice.frame = CGRect(x: x, y: y - 14, width: 148, height: 20); addSubview(l.voice)
        }
        live { [weak self] f in self?.parts = Parts.memory(f) }; add(Parts(width: Facts.width, height: 8, ink: ink, Parts.memory), 0, 48)
    }
    func show(_ s: Snapshot) {
        let list = parts.map { p in (p.name, s.memory.use == nil ? Snapshot.unknown : Format.memory(p.value), p.color(ink)) } + [(L("交换区"), s.memory.swap.map(Format.memory) ?? Snapshot.unknown, nil as CGColor?)]
        for (i, (l, f)) in zip(lines, list).enumerated() {
            l.dot.backgroundColor = f.2; l.name.set(f.0, Fonts.text(Size.note), ink.ink2, limit: 80); l.number.set(f.1.runs(Size.row, ink)); l.number.put(CGFloat(i % 2) * 172 + 148, 80 + CGFloat(i / 2) * 25, .right); l.voice.read(f.0, f.1.text)
        }
    }
}

/// 几处温度，各一根横条，满格 110°
private final class Bars: Box {
    private let ink: Ink, rows: [(name: TextLine, bar: Meter, number: TextLine, voice: Voice)]
    init(_ ink: Ink) {
        self.ink = ink; rows = (0..<4).map { _ in (TextLine(), Meter(width: 224, ink: ink), TextLine(), Voice(CGRect(x: 0, y: 0, width: Facts.width, height: 20))) }; super.init(CGRect(x: 0, y: 0, width: Facts.width, height: 160))
        for (i, r) in rows.enumerated() { let y = 62 + CGFloat(i) * 24; add(r.name, 0, y); add(r.bar, 56, y - 8); add(r.number); add(r.voice, 0, y - 14) }
    }
    func show(_ list: [(String, Double?)]) {
        for (i, r) in rows.enumerated() {
            let on = list.indices.contains(i), t = on ? list[i].1 : nil, l = Level.of(temperature: t?.rounded()), a = t.map(Format.degree) ?? Snapshot.unknown
            r.bar.isHidden = !on; r.name.set(on ? list[i].0 : "", Fonts.text(Size.body), ink.ink, limit: 52); r.bar.set((t ?? 0) / 110, l)
            r.number.set(on ? a.runs(Size.row, ink, l == .normal ? nil : ink.text(l)) : []); r.number.put(Facts.width, 62 + CGFloat(i) * 24, .right); r.voice.read(on ? list[i].0 : "", on ? a.text : "")
        }
    }
}
