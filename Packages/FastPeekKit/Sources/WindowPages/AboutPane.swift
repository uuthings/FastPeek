import AppKit
import Core
import IOKit
import Kit

/// 本机信息：最上面是这台电脑；下面左边是芯片，有几个核就画几个方块，右边一行一样，点一下就拷贝
final class AboutPane: SettingsPane {
    override var needs: Set<Feed.Need> { [.basics] }
    private let facts: Facts, body = Box(876, 0), chip: ChipCard, info: Card
    private var rows: [FactRow] = [], showsSerial = false

    init(feed: Feed, ink: Ink, store: SettingsStore, facts: Facts = .read()) {
        self.facts = facts; chip = ChipCard(facts.parts(feed.machine), ink: ink); info = Card(CGRect(x: 446, y: 112, width: 430, height: 0), ink: ink); super.init(.about, feed: feed, ink: ink, store: store)
        head.set(WindowPage.about.name, "", [PushButton(L("复制全部"), icon: .copy, ink: ink) { [weak self] in self?.copyAll() }])
        info.head(L("系统和硬件")); info.add(TextLine(L("点击复制"), Fonts.text(Size.note), ink.ink2), 414, 31, .right)
        list.put(body); body.add(MacCard(facts, feed.machine, ink: ink), 0, 0); body.add(chip, 0, 112); body.addSubview(info); show(); sync(); live { [weak self] _ in self?.show() }
    }

    private func show() {
        let all = facts.rows(feed)
        if all.count != rows.count {
            rows.forEach { $0.removeFromSuperview() }; let column = all.map(\.name).column(Fonts.text(Size.note), least: 48, gap: 0)
            rows = all.indices.map { i in info.add(FactRow(column, ink: ink) { [weak self] in self?.tap(i) }, 8, Card.top + CGFloat(i) * FactRow.high) }
            // 两张一样高，跟着高的那张
            let h = max(Card.top + CGFloat(all.count) * FactRow.high + 16, chip.least); info.setFrameSize(NSSize(width: 430, height: h)); chip.spread(h); body.setFrameSize(NSSize(width: 876, height: 112 + h)); lay()
        }
        var name = ""; for (r, f) in zip(rows, all) { if !f.name.isEmpty { name = f.name }; r.show(f, name, isShut: f.isSecret && !showsSerial) }
    }
    private func tap(_ i: Int) {
        let all = facts.rows(feed); guard all.indices.contains(i) else { return }
        // 离开这一页再回来是重新搭的，又遮上了
        if all[i].isSecret, !showsSerial { showsSerial = true; show(); return }
        copy(all[i].value); say(L("已复制 %@", all[i].value))
    }
    /// 序列号不带：多半是要贴到网上问问题
    private func copyAll() { copy(facts.text(feed)); say(L("已复制全部信息，不含序列号")) }
    private func copy(_ s: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string) }
}

/// 这台电脑：系统自己那张本机的图、叫什么，右边芯片、年份、型号
private final class MacCard: Card {
    init(_ f: Facts, _ m: Machine, ink: Ink) {
        super.init(CGRect(x: 0, y: 0, width: 876, height: 96), ink: ink); let isBook = m.model.contains("Book"), side: CGFloat = isBook ? 96 : 72, title = f.title(m)
        // 系统给的图是方的，笔记本上下空着一大截，放大些才和别的一样满
        if let image = NSImage(named: NSImage.computerName) {
            let l = add(Layer()), k = Box.forcedScale ?? NSScreen.main?.backingScaleFactor ?? 2; l.frame = CGRect(x: 64 - side / 2, y: 48 - side / 2, width: side, height: side); l.contentsGravity = .resizeAspect; l.contentsScale = k
            var box = CGRect(x: 0, y: 0, width: side * k, height: side * k); l.contents = image.cgImage(forProposedRect: &box, context: nil, hints: nil)
        }
        var x: CGFloat = 852; for (name, value) in f.about(m).reversed() {
            let n = TextLine(name, Fonts.text(Size.note), ink.ink2), v = TextLine(value, Fonts.text(Size.body, .medium), ink.ink); x -= ceil(max(n.width, v.width)); add(n, x, 42); add(v, x, 62.5); x -= 32
        }
        add(TextLine(title, Fonts.text(Size.head, .semibold), ink.ink, limit: x - 128), 128, 55.5); add(Voice(CGRect(x: 16, y: 16, width: 844, height: 64)), 16, 16).read(title, f.about(m).map { $0.name + " " + $0.value }.joined(separator: L("，")))
    }
}

/// 芯片里有什么：有几个核画几个方块，越能干的越大、越深。几种之间匀着散开，和旁边那张卡一样高
private final class ChipCard: Card {
    private var parts: [Box] = []
    init(_ all: [Facts.Part], ink: Ink) {
        super.init(CGRect(x: 0, y: 0, width: 430, height: 0), ink: ink); head(L("芯片组成")); add(TextLine(L("每个方块代表一个核"), Fonts.text(Size.note), ink.ink2), 414, 31, .right)
        let small = Fonts.text(Size.note), x = all.map(\.name).column(small, least: 72, gap: 0) + 16, room = 398 - x
        for p in all {
            // 一行放不下就分成几行，每行一样多
            let step = p.size + 4, most = max(1, Int((room + 4) / step)), lines = (p.count + most - 1) / most, across = (p.count + lines - 1) / lines, high = CGFloat(lines) * step - 4, h = max(43.4, high + 25.4), b = Box(398, h), path = CGMutablePath(), r: CGFloat = p.size > 24 ? 6 : p.size > 16 ? 4 : 2
            let mid = (h - 43.4) / 2, top = (h - high - 25.4) / 2; b.add(TextLine(p.name, small, ink.ink2), 0, mid + 13); b.add(TextLine(Amount(String(p.count), L("个")).runs(Size.head, ink.ink, unit: ink.ink2, unitSize: Size.body, gap: 2)), 0, mid + 40.4)
            // 一样的方块一次画完，不用一个核一层
            for i in 0..<p.count { path.addRoundedRect(in: CGRect(x: x + CGFloat(i % across) * step, y: top + CGFloat(i / across) * step, width: p.size, height: p.size), cornerWidth: r, cornerHeight: r) }
            let s = b.add(Shape(fill: ink.mix(ink.accent, p.deep))); s.path = path; b.add(TextLine(p.note, small, ink.ink2, limit: room), x, top + high + 21); b.add(Voice(b.bounds), 0, 0).read(p.name, L("%d 个", p.count), p.note); parts.append(b); addSubview(b)
        }
    }
    /// 最少要多高
    var least: CGFloat { parts.reduce(Card.top + 4) { $0 + $1.frame.height + 12 } }
    func spread(_ h: CGFloat) {
        setFrameSize(NSSize(width: 430, height: h)); guard !parts.isEmpty else { return }; let gap = (h - Card.top - 16 - parts.reduce(0) { $0 + $1.frame.height }) / CGFloat(parts.count); var y = Card.top + gap / 2
        for p in parts { p.setFrameOrigin(NSPoint(x: Card.pad, y: y.rounded())); y += p.frame.height + gap }
    }
}

struct Fact: Equatable {
    var name: String, value: String, note: String, isSecret = false
    init(_ name: String, _ value: String, _ note: String = "", isSecret: Bool = false) { self.name = name; self.value = value; self.note = note; self.isSecret = isSecret }
}

/// 这一页自己读的几样，和怎么写成一行一行的字
struct Facts {
    /// 一种核：叫什么、几个、管什么；方块多大、多深
    struct Part { var name: String, count: Int, note: String, size: CGFloat, deep: CGFloat }
    var year: String?, serial: String?, build = "", neural = 0
    /// 每块屏：点数、是不是内建、每秒最多几帧
    var screens: [(width: Int, height: Int, isBuiltIn: Bool, hertz: Int)] = []
    /// 每种核最快多少兆赫
    var top: [CPU.Kind: Double] = [:], gpuTop: Double?

    static func read() -> Facts {
        var f = Facts(year: Machine.year, serial: Machine.serial); var s = [CChar](repeating: 0, count: 32), n = 32
        if sysctlbyname("kern.osversion", &s, &n, nil, 0) == 0 { f.build = String(decoding: s.prefix { $0 != 0 }.map(UInt8.init), as: UTF8.self) }
        // 系统没有公开的办法问神经引擎有几个核，驱动自己写着
        let ane = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("H11ANEIn"))
        if ane != 0 { let p = IORegistryEntryCreateCFProperty(ane, "DeviceProperties" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any]; f.neural = p?["ANEDevicePropertyNumANECores"] as? Int ?? 0; IOObjectRelease(ane) }
        (f.top, f.gpuTop) = Machine.topClocks
        f.lookAtScreens(); return f
    }
    mutating func lookAtScreens() {
        screens = NSScreen.screens.map { s in
            let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
            return (Int(s.frame.width), Int(s.frame.height), CGDisplayIsBuiltin(id) != 0, s.maximumFramesPerSecond)
        }
    }

    /// 名字最后是数的（MacBook Pro 16）是屏幕多大
    func title(_ m: Machine) -> String { m.model.last?.isNumber == true && m.model.contains("Book") ? L("%@ 英寸", m.model) : m.model }
    /// 芯片、年份、型号，读不到的不列
    func about(_ m: Machine) -> [(name: String, value: String)] { [(L("芯片"), m.chip.isEmpty ? "" : "Apple " + m.chip), (L("年份"), year.map { L("%@ 年", $0) } ?? ""), (L("型号"), m.identifier)].filter { !$0.1.isEmpty } }
    func parts(_ m: Machine) -> [Part] {
        func fast(_ v: Double?, _ note: String) -> String { v.map { String(format: L("最高 %@，%@", of: "频率"), Format.ghz($0).text, note) } ?? note }
        // 四排从深到浅：100、82、66、50，都是同一个蓝。超级核和性能核都有的，性能核排第二，小一号、浅一档
        let isSecond = m.superCores > 0 && m.performanceCores > 0
        return [
            Part(name: L("超级核"), count: m.superCores, note: fast(top[.superb], L("优先处理高负载任务")), size: 32, deep: 1),
            Part(name: L("性能核"), count: m.performanceCores, note: fast(top[.performance], L("处理高负载任务")), size: isSecond ? 24 : 32, deep: isSecond ? 0.82 : 1),
            Part(name: L("能效核"), count: m.efficiencyCores, note: fast(top[.efficiency], L("处理后台任务，功耗较低")), size: 20, deep: isSecond ? 0.66 : 0.82),
            // 核一多就小一点点，一行排得下 20 个，40、60、80 个的才整齐
            Part(name: L("GPU"), count: m.gpuCores, note: fast(gpuTop, L("处理图形、视频和模型运算")), size: m.gpuCores > 38 ? 11.5 : 12, deep: 0.66),
            Part(name: L("神经引擎"), count: neural, note: L("用于听写、抠图等智能功能"), size: 12, deep: 0.5),
        ].filter { $0.count > 0 }
    }
    @MainActor func rows(_ feed: Feed) -> [Fact] {
        let s = feed.now, m = feed.machine; var out: [Fact] = []
        if !m.system.isEmpty { out.append(Fact(L("系统"), "macOS " + m.system, build)) }
        if let t = s.cpu.bootTime { out.append(Fact(L("开机"), Format.duration(s.time.timeIntervalSince(t)), L("自上次重启起"))) }
        if m.memory > 0 { out.append(Fact(L("内存"), Format.memory(m.memory).text, L("集成在芯片中，不可扩展"))) }
        if let d = s.disk.system { out.append(Fact(L("硬盘"), Format.storage(d.total).text, L("内置固态硬盘"))) }
        for (i, x) in screens.enumerated() { out.append(Fact(i == 0 ? L("屏幕") : "", "\(x.width) × \(x.height)", (x.isBuiltIn ? L("内建") : L("外接")) + (x.hertz > 0 ? L("，") + "\(x.hertz) Hz" : ""))) }
        if let b = s.battery { out.append(Fact(L("电池"), b.health.map { L("健康 %@", Format.percent($0).text) } ?? Snapshot.unknown.text, b.cycles.map { L("已充电 %d 次", $0) } ?? "")) }
        if let serial { out.append(Fact(L("序列号"), serial, "", isSecret: true)) }
        return out
    }
    /// 拷贝全部时的一段字
    @MainActor func text(_ feed: Feed) -> String {
        var name = L("屏幕")
        let lines = rows(feed).filter { !$0.isSecret }.map { f in if !f.name.isEmpty { name = f.name }; return name + L("：") + f.value + (f.note.isEmpty ? "" : L("（%@）", f.note)) }
        return ([title(feed.machine), about(feed.machine).map { $0.name + L("：") + $0.value }.joined(separator: L("，")), parts(feed.machine).map { L("%@ %d 个", $0.name, $0.count) }.joined(separator: L("，"))] + lines).joined(separator: "\n")
    }
}

/// 一行：名字、内容、一句说明，停上去露出拷贝的记号。遮着的那一行点一下才显示
private final class FactRow: Press {
    static let high: CGFloat = 48
    private let name = TextLine(), value = TextLine(), note = TextLine(), ink: Ink, sign: Glyph, column: CGFloat
    private var last: Fact?, isShut = false
    init(_ column: CGFloat, ink: Ink, press: @escaping () -> Void) {
        self.ink = ink; self.column = column; sign = Glyph(.copy, 14, 1.5, ink.ink2); super.init(CGRect(x: 0, y: 0, width: 414, height: Self.high), label: "", press: press); shade(ink.ink, radius: 8)
        add(name); add(value); add(note); add(sign, 0, 17); sign.alphaValue = 0; onHover = { [weak self] _ in self?.paint() }; onFocus = { [weak self] _ in self?.paint() }
    }
    private func paint() { let on = !isShut && (isOver || window?.firstResponder === self); Motion.set(sign.layer!, "opacity", to: Float(on ? 1 : 0), Motion.fast) }
    /// who 是念的名字：第二块屏幕前面不再写“屏幕”，念的时候要说
    func show(_ f: Fact, _ who: String, isShut: Bool) {
        guard f != last || isShut != self.isShut else { return }; last = f; self.isShut = isShut; let small = Fonts.text(Size.note), says = isShut ? L("点击显示") : f.note, x = 8 + column + 10
        name.set(f.name, small, ink.ink2); name.put(8, 28.5); note.set(says, small, ink.ink2); note.put(406, 28.5, .right); value.set(isShut ? "••••••••••••" : f.value, Fonts.text(Size.row, .medium), ink.ink, limit: 406 - x - note.width - 34); value.put(x, 29)
        sign.setFrameOrigin(NSPoint(x: (x + value.width + 10).rounded(), y: 17)); paint()
        setAccessibilityLabel([who, isShut ? "" : f.value, says].filter { !$0.isEmpty }.joined(separator: L("，"))); setAccessibilityHelp(isShut ? "" : L("点击复制"))
    }
}
