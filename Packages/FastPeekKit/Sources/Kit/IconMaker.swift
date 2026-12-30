import AppKit
import Core

public extension Settings.IconStyle {
    /// 现成的七种各放哪几块。自己拼就从这儿改起；还没拼过的和第一种一样
    var parts: [IconPart] {
        switch self {
        case .temperature, .custom: [IconPart(.temperature, .ring)]
        case .numbers: [IconPart(.temperature), IconPart(.cpu)]
        case .curve: [IconPart(.temperature, .line)]
        case .cores: [IconPart(.cpu, .cores)]
        case .memory: [IconPart(.memory, .ring)]
        case .speed: [IconPart(.network, .speed)]
        case .four: [IconPart(.temperature, .ring), IconPart(.cpu, .cores), IconPart(.memory, .ring), IconPart(.network, .speed)]
        }
    }
}

public extension IconPart.Reading {
    var name: String {
        switch self {
        case .temperature: L("温度")
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: L("内存")
        case .disk: L("磁盘")
        case .io: L("磁盘读写")
        case .read: L("磁盘读")
        case .write: L("磁盘写")
        case .battery: L("电池")
        case .network: L("网速")
        case .power: L("整机功耗")
        case .fan: L("风扇")
        case .time: L("时间")
        case .text: L("自定义文字")
        }
    }
    /// 写在图标上的名字，短一点
    var short: String {
        switch self { case .temperature: L("温度", of: "窄处"); case .memory: L("内存", of: "窄处"); case .io: L("磁盘"); case .read: L("读"); case .write: L("写"); case .network: L("网速", of: "窄处"); case .power: L("功耗"); default: name }
    }
    /// 不写名字、放个小图标时用哪个
    var sign: Glyph.Name {
        switch self { case .temperature: .thermo; case .cpu: .gauge; case .gpu: .chip; case .memory: .layers; case .disk, .io, .read, .write: .drive; case .battery: .bolt; case .network: .globe; case .power: .plug; case .fan: .fan; case .time: .history; case .text: .list }
    }
    /// 归哪一类管。那一类在设置里关掉了，它就没有数
    var topic: Topic? {
        switch self { case .temperature, .fan: .temperature; case .cpu: .cpu; case .gpu: .gpu; case .memory: .memory; case .disk, .io, .read, .write: .disk; case .battery, .power: .battery; case .network: .network; case .time, .text: nil }
    }
    private static let zh: [String: Self] = ["温度": .temperature, "内存": .memory, "磁盘": .disk, "磁盘读": .read, "读": .read, "磁盘写": .write, "写": .write, "电池": .battery, "网速": .network, "整机功耗": .power, "功耗": .power, "风扇": .fan, "时间": .time]
    /// 能写在一段文字里：是一个数的都行
    var isNumber: Bool { self != .text && self != .io }
    /// 一段文字里，大括号中写的名字。中文的一直认，换了语言也不用重写
    internal static func typed(_ s: String) -> Self? {
        let k = s.trimmingCharacters(in: .whitespaces).lowercased()
        return zh[k] ?? allCases.first { $0.isNumber && [$0.rawValue, $0.name, $0.short].contains { $0.lowercased() == k } }
    }
}

public extension IconPart {
    /// 叠成两行时，下面那行看什么。存的和上面那行一样，就换一样
    var below: Reading { second != reading ? second : reading == .cpu ? .temperature : .cpu }
}

/// 照设置和这一刻的数拼出图标。七种现成的和自己拼的走同一条路。
/// 它有记性：最近一分钟多宽、小曲线近两小时的数都记在里面，所以一个图标一直用同一个，别每次新建。
///
/// 做“自己拼”的编辑界面用得到这些：
/// - 设置里两项：`icon` 选 `.custom`，`iconParts` 从左到右是哪几块，最多四块，多的不画；空着就和第一种一样。从现成的样式改起，先抄它的 `icon.parts`。
/// - 一块看什么：`reading`，名字是 `IconPart.Reading.name`。画成什么：`picture`，只能从 `IconPart.pictures(reading)` 里挑，nil 是不画图、只写数；换了 `reading` 要跟着换，对不上的照第一种画。
/// - `number` 写不写数。用了和剩了、电池和还能用多久、两个速度的两行和图、两样叠两行，图上已经有数或者不用写，不看它；不画图的一定写。
/// - `tag` 前面放名字、小图标还是不放，两样叠两行的不看它；`second` 只有叠两行的看，是下面那行，读它用 `below`；`hush` 只有网速的看，单位 KB/s。
/// - `reading` 是一段文字的，只看 `text`，大括号里写读数的名字；里面的时间一直是主时区。
/// - `reading` 是时间的，`town` 是哪儿的时间，`isNamed` 前面写不写那座城市的名字。
/// - 小样：`var m = IconMaker(); let f = m.make(设置, feed)`，再 `f.draw(画布, dark: 菜单栏深不深)`，宽 `f.width`、高 `IconFace.height`，画布从左上角算起。
public struct IconMaker {
    /// 读屏软件念什么。只画了图、没写数的也念得出来
    public private(set) var spoken = ""
    private var parts: [IconPart] = [], holds: [Int: Hold] = [:], recents: [Metric: Recent] = [:], seen = Date.distantPast
    /// 时间那几块写的城市名。名字要问系统，不每秒问：主时区、加过的城市、电脑的时区都没变，就用问过的
    private var names: [Town: String] = [:], asked: Places?
    private struct Places: Equatable { let home: City?, cities: [City], system: TimeZone }
    public init() {}

    public mutating func make(_ v: Settings, _ f: Feed) -> IconFace {
        let new = v.icon == .custom && !v.iconParts.isEmpty ? Array(v.iconParts.prefix(4)) : v.icon.parts
        if new != parts { self = IconMaker(); parts = new }
        remember(f)
        var face = IconFace(), says: [String] = []; face.isPaused = v.paused; if v.icon == .numbers { face.gap = 8 }
        for (i, p) in parts.enumerated() where shows(p, i, v, f.now) { let b = block(p, i, v, f); face.blocks.append(b.parts); says.append(b.says) }
        // 一块都没剩，也得留个能点的地方
        if face.blocks.isEmpty { face.blocks = [[.sign(parts[0].reading.sign)]] }
        spoken = says.joined(separator: L("，")); return face
    }

    /// 关掉的模块、这台电脑没有的部件不出现。网速小的时候也能收起来：静了一分钟才收，一有动静马上出来
    private mutating func shows(_ p: IconPart, _ i: Int, _ v: Settings, _ s: Snapshot) -> Bool {
        if let t = p.reading.topic, v.off.contains(t) { return false }
        switch p.reading {
        case .battery: return s.battery != nil
        case .fan: return !s.fans.isEmpty
        case .text: return !p.text.trimmingCharacters(in: .whitespaces).isEmpty
        case .network where p.hush > 0: return hold(i * 4 + 3, max(s.network.up ?? .infinity, s.network.down ?? .infinity) >= p.hush * 1000 ? 1 : 0, s) > 0
        default: return true
        }
    }
    private mutating func hold(_ k: Int, _ v: CGFloat, _ s: Snapshot) -> CGFloat { holds[k, default: Hold()].take(v, s.time) }
    private mutating func name(_ t: Town, _ v: Settings) -> String {
        let now = Places(home: v.homeCity, cities: v.cities, system: HomeZone.system); if now != asked { asked = now; names = [:] }
        if let n = names[t] { return n }; let n = t.name(v); names[t] = n; return n
    }

    // MARK: 一块里放什么

    private mutating func block(_ p: IconPart, _ i: Int, _ v: Settings, _ f: Feed) -> (parts: [IconFace.Part], says: String) {
        let r = p.reading, s = f.now, zone = p.town.zone(), a = Self.amount(r, f, v, zone), color = tone(r, s, v), all = IconPart.pictures(r), picture = all.contains(p.picture) ? p.picture : all[0]
        if r == .text { let t = Self.fill(p.text, f, v); return ([.text(t, width: hold(i * 4 + 1, IconFace.room(t), s))], v.clockSeconds ? Self.fill(p.text, f, v, aloud: true) : t) }
        func rows(_ list: IconFace.Row...) -> IconFace.Part { .rows(list, width: hold(i * 4 + 1, IconFace.room(list), s)) }
        func named(_ r: IconPart.Reading) -> IconFace.Row { .init(head: .name(r.short), value: Self.amount(r, f, v), tone: tone(r, s, v)) }
        /// 没有线的几样（网速、读写、功耗），一直上色时图也是蓝的，数不变
        let shade: IconFace.Tone = color == .plain && v.iconTint == .always && !v.paused ? .calm : color
        /// 走到几成，换成多少个半点
        func half(_ full: Double) -> Int? { Self.share(r, s).map { Int(($0 * full).rounded()) } }

        func say(_ r: IconPart.Reading, _ name: String? = nil, _ z: TimeZone = HomeZone.now) -> String { (name ?? r.name) + " " + Self.text(r, f, v, z, aloud: true) }
        // 写的是别处的时间，图标上没写名字，念的时候也说清楚是哪儿
        let town = r == .time && (p.isNamed || p.town != .home) ? name(p.town, v) : nil
        var out: [IconFace.Part] = [], says = say(r, town, zone), number = p.number
        switch p.tag { case .word where picture != .two: out.append(.word(r.short)); case .sign where picture != .two: out.append(.sign(r.sign)); default: break }
        if p.isNamed, let town { out.append(.word(town)) }
        switch picture {
        case nil: number = true
        case .ring: out.append(.ring(Self.share(r, s), gauge: r == .temperature, color))
        case .cores where s.cpu.cores.isEmpty: out.append(.ring(Self.share(r, s), gauge: false, color))
        // 高矮是占用，颜色看这个核多热：一个核冲到 100% 是常事，照占用变色会一直闪
        case .cores:
            let c = s.cpu.cores, isPlain = v.iconTint == .never || v.paused || v.off.contains(.temperature)
            out.append(.cores(c.map { Int(((0.0...100).share($0.use ?? 0) * 28).rounded()) }, breaks: Set(c.indices.dropFirst().filter { c[$0].kind != c[$0 - 1].kind }), c.map { isPlain ? .plain : .init(.of(temperature: $0.temperature), calm: v.iconTint == .always) }))
        case .bar: out.append(.bar(half(28), color))
        // 读不到系统占多少，就是普通的一根；占了一点点也有一格
        case .split:
            let low = s.cpu.system?.rounded(); out.append(.bar(half(28), low: low.map { $0 > 0 ? max(1, Int((min($0, 100) * 0.28).rounded())) : 0 }, color))
            if let low { says += L("，") + L("系统") + " " + Format.percent(low).text }
        case .line: out.append(curve(r, f, v, shade))
        case .dot: out.append(.dot(color))
        case .cell: out.append(.cell(half(34), color))
        // 下面这几种自己就写着数，不再写一遍
        case .left:
            let b = s.battery, rest = Amount((b?.state == .unplugged ? b?.minutes : nil).map { Format.duration($0 * 60) } ?? s.remark(.battery).text)
            out += [.cell(half(34), color), rows(.init(value: a, tone: color), .init(value: rest))]; says += L("，") + rest.text; number = false
        case .used:
            let m = s.memory, isDisk = r == .disk, used = s[isDisk ? .diskUsed : .memoryUsed], d = s.disk.main
            let have = isDisk ? d.map { Amount(String(Int((($0.total - $0.free) / 1e9).rounded())), "GB") } ?? used : used
            let left = isDisk ? s[.diskFree] : m.used.map { Amount(String(format: "%.1f", (m.total - $0) / 1_073_741_824), "GB") } ?? used
            out.append(rows(.init(head: .name(L("用")), value: have, tone: color), .init(head: .name(L("剩")), value: left, tone: color))); says = L("%@已用 %@，剩余 %@", r.name, have.text, left.text); number = false
        // 和面板里一个次序：上传、写在上面，下载、读在下面
        case .speed where r == .io: out.append(rows(.init(head: .name(L("写", of: "窄处")), value: s[.write]), .init(head: .name(L("读", of: "窄处")), value: s[.read]))); says = speeds(r, s); number = false
        case .speed: out.append(rows(.init(head: .up, value: s[.up], tone: color), .init(head: .down, value: s[.down], tone: color))); says = speeds(r, s); number = false
        case .flow: out.append(r == .io ? flow(f.trail, .diskWrite, .diskRead, least: Self.quiet, shade) : flow(f.trail, .netUp, .netDown, shade)); says = speeds(r, s); number = false
        case .two: out.append(rows(named(r), named(p.below))); says += L("，") + say(p.below); number = false
        }
        // 时间和速度靠左写，宽是定的
        if number { out.append(.number(a, color, digits: [.time, .read, .write].contains(r) ? 0 : hold(i * 4, a.digits, s))) }
        return (out, says)
    }
    private func speeds(_ r: IconPart.Reading, _ s: Snapshot) -> String { r == .io ? L("磁盘写 %@，读 %@", s[.write].text, s[.read].text) : L("上传 %@，下载 %@", s[.up].text, s[.down].text) }

    /// 连成一句的：念的，和夹在他自己写的文字里的。z 是写哪儿的时间。aloud：给读屏软件念的，时间不带秒，念完早过了
    private static func text(_ r: IconPart.Reading, _ f: Feed, _ v: Settings, _ z: TimeZone = HomeZone.now, aloud: Bool = false) -> String {
        r == .time ? WorldClock.time(f.clock, z, v.hours, seconds: v.clockSeconds && !aloud) : amount(r, f, v).text
    }
    /// 现在是多少
    private static func amount(_ r: IconPart.Reading, _ f: Feed, _ v: Settings, _ z: TimeZone = HomeZone.now) -> Amount {
        let s = f.now
        switch r {
        case .temperature: return s[.temperature]
        case .cpu: return s[.cpu]
        case .gpu: return s[.gpu]
        case .memory: return s[.memory]
        case .disk: return s[.diskUsed]
        case .io, .read: return s[.read]
        case .write: return s[.write]
        case .battery: return s[.battery]
        case .network: return s[.down]
        case .power: return s[.power]
        case .fan:
            guard v.fanPercent, let f = s.fans.max(by: { ($0.rpm ?? -1) < ($1.rpm ?? -1) }), let now = f.rpm, now > 0, let top = f.max, top > 0 else { return s[.fan] }
            return Amount(String(Int((now / top * 100).rounded())), "%")
        case .time: return WorldClock.amount(f.clock, z, v.hours, seconds: v.clockSeconds)
        case .text: return Amount("")
        }
    }
    /// 大括号里写的是读数的名字，换成现在的数；认不出来的照原样留着。中文输入法打出来的全角括号也认
    private static func fill(_ t: String, _ f: Feed, _ v: Settings, aloud: Bool = false) -> String {
        t.replacing(#/[{｛]([^{}｛｝]+)[}｝]/#) { m in IconPart.Reading.typed(String(m.1)).map { text($0, f, v, aloud: aloud) } ?? String(m.0) }
    }
    /// 圈和柱走到几成。跟着取整后的数走：写出来的数没变，图也不动，就不用重画
    private static func share(_ r: IconPart.Reading, _ s: Snapshot) -> Double? {
        let v: Double? = switch r {
        case .temperature: s.cpu.temperature
        case .cpu: s.cpu.use
        case .gpu: s.gpu.use
        case .memory: s.memory.use
        case .disk: s.fraction(.disk).map { $0 * 100 }
        case .battery: s.battery?.percent
        default: nil
        }
        return v.map { (r == .temperature ? Snapshot.dial : 0...100).share($0.rounded()) }
    }
    /// 什么颜色：到了线变橙、变红，几时算到线只问 Level。设成一直上色的，有高低的几样平时是蓝的；读不到、没有线的（功耗、风扇、读写）不变
    private func tone(_ r: IconPart.Reading, _ s: Snapshot, _ v: Settings) -> IconFace.Tone {
        guard v.iconTint != .never, !v.paused else { return .plain }
        return switch r {
        case .temperature, .cpu, .gpu, .memory, .disk, .battery: Self.share(r, s) == nil ? .plain : .init(s.level(r.topic!), calm: v.iconTint == .always)
        // 断网了，两个速度变橙
        case .network: .init(s.level(.network), calm: false)
        default: .plain
        }
    }

    // MARK: 小图

    /// 变得慢的几样，曲线画近两小时；一秒一变的，画最近半分钟
    private static let slow: [IconPart.Reading: Metric] = [.temperature: .cpuTemperature, .memory: .memory, .power: .power]
    private static let fast: [IconPart.Reading: Metric] = [.cpu: .cpu, .gpu: .gpu, .read: .diskRead, .write: .diskWrite]
    /// 磁盘平时一直有零星的读写。图至少照每秒 10 MB 算满，闲着时才贴着底
    private static let quiet = 1e7
    private mutating func remember(_ f: Feed) {
        let list = Set(parts.filter { $0.picture == .line }.compactMap { Self.slow[$0.reading] }), s = f.now; guard !list.isEmpty else { return }
        // 刚换成这种样子，或者黑屏、合着盖子时有一阵没叫：漏掉的从今天的曲线里补
        if s.time.timeIntervalSince(seen) > 60 { let d = f.day; for m in list { recents[m, default: Recent()].add(d.curves[m] ?? []) }; f.forgetDay() }
        for m in list { recents[m, default: Recent()].add(s.time, s[m]) }; seen = s.time
    }
    private func curve(_ r: IconPart.Reading, _ f: Feed, _ v: Settings, _ color: IconFace.Tone) -> IconFace.Part {
        let s = f.now, all: [Double?] = Self.slow[r].map { recents[$0]?.values(s.time, s[$0]?.rounded()) ?? [] } ?? f.trail.known(Self.fast[r] ?? .cpu).suffix(34), known = all.compactMap { $0 }
        let range = switch r { case .temperature: IconFace.heat; case .power: 0...max(20, known.max() ?? 0) * 1.1; case .read, .write: 0...max(Self.quiet, known.max() ?? 0) * 1.1; default: 0...UseGraph.cap(known) }
        // 温度过了线的几截自己会变色，下面那截照平时的颜色
        let heat = r == .temperature, plain = v.iconTint == .never || v.paused
        return .curve(all.map { $0.map(range.share) }, width: v.icon == .curve ? 34 : 30, heat && color != .plain ? (v.iconTint == .always ? .calm : .plain) : color, heat: heat && !plain)
    }
    /// 两个速度的图：一根管 5 秒，跟着时间一根一根往左挪，不会每秒换一个样。上下同一把尺子，谁多谁少一眼看得出。least：至少照多快算满
    private func flow(_ t: Trail, _ a: Metric, _ b: Metric, least: Double = 0, _ tone: IconFace.Tone) -> IconFace.Part {
        let up = t.columns(a, each: 5).suffix(11), down = t.columns(b, each: 5).suffix(11), k = max((up.max() ?? 0) / 6, (down.max() ?? 0) / 8, least / 8, 1e-6)
        func tall(_ v: Double) -> Int { v > 0 ? max(1, Int((v / k).rounded())) : 0 }
        return .flow(up: up.map(tall), down: down.map(tall), tone)
    }
}

/// 最近一分钟里最大的一次。图标照它留宽，数变短了不马上跟着缩，旁边的图标才不会老是挪来挪去
struct Hold {
    private var top: CGFloat = 0, since = Date.distantPast
    mutating func take(_ v: CGFloat, _ t: Date) -> CGFloat { if v >= top || !(0..<60).contains(t.timeIntervalSince(since)) { top = v; since = t }; return top }
}

/// 图标上那条小曲线的数：近两小时，每 4 分钟一格，每格记最高的一刻，冲高不会漏。
/// 自己留一小份，不用一直占着整天的曲线。
struct Recent {
    static let count = 30, step = 240.0
    /// 第几格（从 1970 年算起）→ 那一格最高多少
    private var slots: [Int: Double] = [:]
    private static func slot(_ t: Date) -> Int { Int((t.timeIntervalSince1970 / step).rounded(.down)) }

    /// 从今天的曲线里补，一分钟一个
    mutating func add(_ day: [Sample]) { day.suffix(180).forEach { add($0.time, $0.value) } }
    mutating func add(_ t: Date, _ v: Double?) {
        let now = Recent.slot(t); if let v { slots[now] = max(slots[now] ?? -.infinity, v) }
        if slots.count > Recent.count + 1 { slots = slots.filter { $0.key >= now - Recent.count } }
    }
    /// 31 个：前 30 格，最后一个是现在。合着盖子的那段是空的，线在那里断开
    func values(_ t: Date, _ v: Double?) -> [Double?] { let now = Recent.slot(t); return (0..<Recent.count).map { slots[now - Recent.count + $0] } + [v] }
}
