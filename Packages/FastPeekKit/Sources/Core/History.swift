import Foundation

/// 谁占的：名字、在哪（取图标用）、占了多少
public struct HistoryTaker: Sendable, Equatable {
    public var name: String, path: String?, value: Double
    public init(name: String, path: String? = nil, value: Double) { self.name = name; self.path = path; self.value = value }
}

/// 历史库。每分钟一行最低、平均、最高，留 30 天；按小时合并的留多久看设置，默认一年，十样能分开设（见 Keep）。常驻程序写，大窗口只读。
///
/// 时间一律存绝对时间。哪天算“今天”、哪天算“昨天”是读的时候按当时的时区算的，所以换时区、改夏令时都不会乱。
/// 每次写盘都把碰到的那几个小时重新合一遍，所以小时表里总是有最新的，看 30 天和 1 年只读小时表。
///
/// 常驻程序要做的：每秒 add 一次 Snapshot，每读一遍进程 add 一次 Procs，睡眠前、退出前 flush。
/// 睡下以后到醒来之前别再 add：半夜系统自己醒一下会留下零星几分钟，“今天从几点开始”就算不准了。
@MainActor public final class History {
    /// 哪台电脑都记的，和看它时按什么列“是谁占的”。前八项在历史页上各有小图，别的在“更多”里挑，名单借离它最近的：延迟高，多半是有人把网占满了。
    /// 小时表里的名单照这个顺序存，只能往后加。超级核频率只有有超级核的电脑才记
    nonisolated public static let watched: [(metric: Metric, rank: Rank)] = [
        (.cpuTemperature, .power), (.cpu, .cpu), (.gpu, .gpu), (.memory, .memory), (.power, .power), (.netDown, .net), (.disk, .io), (.battery, .power),
        (.netUp, .net), (.ping, .net), (.loss, .net), (.swap, .memory), (.memorySpeed, .memory), (.ane, .power), (.cpuSystem, .cpu), (.gpuTemperature, .gpu), (.cpuWatts, .power), (.gpuWatts, .gpu),
        (.efficiencyMHz, .cpu), (.performanceMHz, .cpu), (.gpuMHz, .gpu), (.diskRead, .io), (.diskWrite, .io), (.diskFree, .io), (.powerInput, .power),
        (.superMHz, .cpu),
    ]
    nonisolated public static var place: String { Place.folder.appending(path: "history.sqlite").path }
    /// 一分钟一行的留多少天。再早的只剩一小时一行的
    static let minuteDays = 30
    /// 攒几分钟写一次盘。断电最多丢这么多
    static let batch = 5

    let path: String, readOnly: Bool
    private(set) var file: HistoryFile?
    /// 每项读数在一行里的第几个，和 metric 表里的编号一样
    private(set) var columns: [Metric: Int] = [:]

    /// 一分钟里的一项读数
    private struct Cell { var lo = Double.infinity, hi = -Double.infinity, sum = 0.0, secs = 0.0 }
    private struct Minute {
        var t: Int, list: [Metric] = [], cells: [Cell] = [], secs = 0.0, hot = 0.0
        var who = Array(repeating: [HistoryTaker](), count: Rank.allCases.count)
        /// 这几样当没记过
        mutating func wipe(_ kinds: Set<Keep>) {
            for (i, m) in list.enumerated() where kinds.contains(Keep(m)) { cells[i] = Cell() }
            if kinds.contains(.temperature) { hot = 0 }; if kinds.contains(.apps) { who = who.map { _ in [] } }
        }
    }
    /// 正在攒的这一分钟，和记完了还没写盘的几分钟。内存里只有这些
    private var now = Minute(t: 0), waiting: [Minute] = []
    private var last = Date.distantPast, tidied = 0

    /// 每写进新的就加一。画面看它变没变，决定要不要重读
    public private(set) var version = 0
    /// 人删掉了哪几样，不管是哪个程序叫的。Feed 里另存着一份今天的曲线，接上它才会跟着丢。过期清掉的不叫：今天的永远不会过期
    public var onClear: ((Set<Keep>) -> Void)?
    /// 每一样留多少天，没写的一直留着。常驻程序照设置填；改短了再叫 trim
    public var days = Settings().days
    /// 每小时清一遍过期的，不在库里的那几样（断网、压力测试）跟着清
    public var onTidy: ((Date) -> Void)?
    /// 大窗口来问，答之前先叫它：流量、断网记录也是常驻程序攒着的，一起写下去，大窗口才读得到新的
    public var onAsk: (() -> Void)?
    /// 请常驻程序做的事，做完了要接着叫的
    private var waits: [(what: String?, done: () -> Void)] = []
    /// 上次加出来的流量，见 traffic
    var flow: (version: Int, start: Date?, since: Date?, down: Double, up: Double)?

    public init(path: String = History.place, readOnly: Bool) {
        self.path = path; self.readOnly = readOnly
        connect(); listen()
    }

    // MARK: 往里记

    /// 每秒一次
    public func add(_ s: Snapshot) {
        let t = Self.minute(s.time)
        if t != now.t || !fits(s) { close(); now.t = t; now.list = Self.metrics(of: s); now.cells = Array(repeating: Cell(), count: now.list.count) }
        // 每次读到的数管到下一次为止。隔得太久的是睡着了、卡住了，只算一秒
        let gap = s.time.timeIntervalSince(last), dt = gap > 0 && gap < 10 ? gap : 1; last = s.time
        for (i, m) in now.list.enumerated() {
            guard let v = s[m], v.isFinite else { continue }
            now.cells[i].lo = min(now.cells[i].lo, v); now.cells[i].hi = max(now.cells[i].hi, v); now.cells[i].sum += v * dt; now.cells[i].secs += dt
        }
        now.secs += dt; if Level.of(temperature: s.cpu.temperature?.rounded()) == .hot { now.hot += dt }
    }
    /// 每读一遍进程一次。每份名单留这一分钟里最忙的那一遍
    public func add(_ p: Procs) {
        for r in Rank.allCases {
            var best: [(i: Int, v: Double)] = []        // 走一遍就挑出最高的三个，不给几百个进程排六次序
            for i in p.all.indices { if let v = p.all[i][r], v > 0, best.count < 3 || v > best[2].v { best.insert((i, v), at: best.firstIndex { v > $0.v } ?? best.count); if best.count > 3 { best.removeLast() } } }
            if best.reduce(0, { $0 + $1.v }) > now.who[r.rawValue].reduce(0, { $0 + $1.value }) { now.who[r.rawValue] = best.map { let q = p.all[$0.i]; return HistoryTaker(name: q.id == 0 ? Self.system : q.name, path: q.path, value: $0.v) } }
        }
    }
    /// 0 号是系统自己，名字跟着语言变。库里固定写这个，读出来再翻，不然换一次语言就成了两个
    nonisolated static let system = "系统"
    /// 把手里的全写下去，这一分钟记到一半的也写。睡眠前、退出前、有人要看时叫。同一分钟后面的会合进同一行
    public func flush() { close(); write() }

    /// 手里还没写盘的流量，从 start 那一分钟算起
    func pending(since start: Date?) -> (since: Date?, down: Double, up: Double) {
        var out: (since: Date?, down: Double, up: Double) = (nil, 0, 0); let from = start.map(Self.minute) ?? 0
        for m in waiting + (now.secs > 0 ? [now] : []) where m.t >= from {
            for (k, c) in zip(m.list, m.cells) where c.secs > 0 { if k == .netDown { out.down += c.sum; out.since = out.since ?? Self.date(m.t) } else if k == .netUp { out.up += c.sum } }
        }
        return out
    }

    /// 删掉这几样，不写就是全部。大窗口叫它，就转告常驻程序去做。真的删完了才叫 done
    public func clear(_ what: Set<Keep> = Keep.inHistory, _ done: @escaping () -> Void = {}) {
        let what = what.intersection(Keep.inHistory), word = Self.word("clear", what); guard !what.isEmpty else { return done() }
        guard !readOnly else { return ask(word, done) }
        for i in waiting.indices { waiting[i].wipe(what) }; now.wipe(what); ready()
        if what == Keep.inHistory { waiting = []; now = Minute(t: 0) }
        _ = file?.together { what == Keep.inHistory ? file?.script("DELETE FROM minute; DELETE FROM hour; DELETE FROM app; UPDATE kept SET hour = 0") == true : wipe(what, 0..<Int.max / 60) }
        // 坏了的库删不干净，这就重建，不留到下次写盘。坏过的那份也是历史，一起删
        if file?.isBroken == true { rebuild() }; pack(); try? FileManager.default.removeItem(atPath: path + ".bad")
        // 别处的（断网记录）先清好，再告诉大窗口：它一听到就去看
        version += 1; onClear?(what); tell(Self.told, word); done()
    }
    /// 这几样的期限改短了：过期的当场清干净
    public func trim(_ what: Set<Keep> = Keep.inHistory, now: Date = Date()) {
        guard !readOnly else { return }; asked.formUnion(what); flush(); ready(); drop(now)
    }
    /// 人刚改短的，还没清成的
    private var asked: Set<Keep> = []
    /// 空出来的地方还给硬盘。并回去以后，文件里才真的没有了
    private func pack() { file?.script("VACUUM"); merge() }
    /// 两个程序之间说的是哪几样：“clear:cpu,gpu”
    private static func word(_ what: String, _ kinds: Set<Keep>) -> String { what + ":" + kinds.map(\.rawValue).sorted().joined(separator: ",") }
    private static func kinds(_ word: String?) -> Set<Keep>? { word.flatMap { $0.split(separator: ":").dropFirst().first }.map { Set($0.split(separator: ",").compactMap { Keep(rawValue: String($0)) }) } }
    /// 把日志全并回库里，日志清成空的。先等后台那次并完：两个一起并，SQLite 不等，马上就答“忙”
    func merge() { Self.back.sync {}; file?.run("PRAGMA wal_checkpoint(TRUNCATE)") }

    /// 从 1970 年算起的第几分钟
    nonisolated static func minute(_ d: Date) -> Int { Int((d.timeIntervalSince1970 / 60).rounded(.down)) }
    nonisolated static func date(_ minute: Int) -> Date { Date(timeIntervalSince1970: Double(minute) * 60) }

    private static let every = watched.map(\.metric), plain = every.filter { $0 != .superMHz }
    /// 固定要记的几项。没有超级核的电脑少一项，不给它编号，也就不占地方
    private static func basic(_ s: Snapshot) -> [Metric] { s.cpu.cores.contains { $0.kind == .superb } ? every : plain }
    /// 这台电脑记哪些：固定的几项，加每个核、每个风扇、每个传感器
    private static func metrics(of s: Snapshot) -> [Metric] { basic(s) + s.cpu.cores.indices.map(Metric.core) + s.fans.indices.map(Metric.fan) + s.sensors.map { Metric($0.id) } }
    /// 核、风扇、传感器有没有变
    private func fits(_ s: Snapshot) -> Bool {
        let n = Self.basic(s).count + s.cpu.cores.count + s.fans.count
        return now.list.count == n + s.sensors.count && zip(now.list[n...], s.sensors).allSatisfy { $0.rawValue == $1.id }
    }

    /// 这一分钟记完了，等着写盘
    private func close() {
        if now.secs > 0 { waiting.append(now) }
        now = Minute(t: 0); if waiting.count >= Self.batch { write() }
    }

    // MARK: 写盘

    private func write() {
        guard !readOnly, let newest = waiting.last?.t else { return }
        ready()
        var done = file?.together(put) ?? false
        // 坏页多半是读“今天”时碰到的，写反而照样写得进：最新、最旧的几页都有缓存。所以写成了也要看一眼
        if file?.isBroken == true { rebuild(); done = file?.together(put) ?? false }
        // 写不进去（例如磁盘满了）就先留着，下次再试，最多留两小时。连接不放，以前的还读得到
        guard done else { prepare(); waiting.removeFirst(max(0, waiting.count - 120)); return }
        waiting = []; version += 1; if newest / 60 != tidied { tidied = newest / 60; tidy(newest) }
    }
    private func put() -> Bool {
        guard let file else { return false }
        let list = waiting.flatMap(\.list)
        for m in list where columns[m] == nil {
            let i = (columns.values.max() ?? -1) + 1; guard file.run("INSERT INTO metric VALUES(?,?)", [.int(i), .text(m.rawValue)]) else { return false }
            columns[m] = i
        }
        // 只写到这几分钟里最后面的那一项。编过号、现在不读的（关掉的两百多个没名字的传感器）不占地方
        let low = columns.filter { Self.wantsLowest($0.key) }.map(\.value), flow = [Metric.netDown, .netUp].compactMap { columns[$0] }, none = Array(repeating: Float16.nan, count: (list.compactMap { columns[$0] }.max() ?? -1) + 1)
        for w in waiting {
            var s = HistorySlot(t: w.t, lo: none, av: none, hi: none, secs: max(1, Int(w.secs.rounded())), hot: Int(w.hot.rounded()))
            for (m, c) in zip(w.list, w.cells) where c.secs > 0 { let i = columns[m]!, k = HistoryScale.of(m); s.lo[i] = HistoryScale.pack(c.lo, k); s.hi[i] = HistoryScale.pack(c.hi, k); s.av[i] = HistoryScale.pack(c.sum / (flow.contains(i) ? Double(s.secs) : c.secs), k) }
            for (r, l) in zip(Rank.allCases, w.who) { for k in 0..<3 { s.top += k < l.count ? [id(l[k], s.t), HistoryScale.pack(l[k].value, HistoryScale.of(r)).bitPattern] : [0, 0] } }
            // 重开过软件，或者中途写过一次：和这一分钟原来的那行合起来
            if let old = rows("minute", s.t...s.t).first {
                let both = [old, s]; s = HistorySlot.join(both, t: s.t, low: low, flow: flow).slot
                s.top = Rank.allCases.indices.flatMap { r in both.map { $0.who(r) }.max { HistorySlot.sum($0) < HistorySlot.sum($1) }! }
            }
            guard file.run("INSERT OR REPLACE INTO minute VALUES(?,?,?,?,?,?,?)", cells(of: s)) else { return false }
        }
        // 末尾这台电脑没有的（超级核频率）不存空名单
        let ours = Self.watched.prefix((Self.watched.lastIndex { columns[$0.metric] != nil } ?? -1) + 1)
        for h in Set(waiting.map { $0.t / 60 }) {
            let part = rows("minute", h * 60...h * 60 + 59); guard !part.isEmpty else { return false }
            var (s, best) = HistorySlot.join(part, t: h, low: low, flow: flow)
            // 分钟只留 30 天。钟拨回到更早，那一小时的分钟早没了，不能拿刚记的几分钟盖掉原来整小时的
            if let old = rows("hour", h...h).first, old.secs > s.secs { continue }
            s.at = best.map { UInt8(part[$0].t % 60) }
            s.top = ours.flatMap { m, r in columns[m].flatMap { best.indices.contains($0) ? Array(HistorySlot.who(part, best[$0], r.rawValue)) : nil } ?? Array(repeating: 0, count: HistorySlot.list) }
            guard file.run("INSERT OR REPLACE INTO hour VALUES(?,?,?,?,?,?,?,?)", cells(of: s) + [.bytes(s.at)]) else { return false }
            // 钟错到以前时记下的（电池放光以后，先停在好几年前）：清过期的要退回到这儿，不然永远轮不到它
            guard file.run("UPDATE kept SET hour = ? WHERE hour > ?", [.int(h), .int(h)]) else { return false }
        }
        return true
    }
    private func cells(of s: HistorySlot) -> [HistoryFile.Value] { [.int(s.t), .bytes(s.lo.raw), .bytes(s.av.raw), .bytes(s.hi.raw), .int(s.secs), .int(s.hot), .bytes(s.top.raw)] }
    /// most 是最多几行，不写就全要
    func rows(_ table: String, _ span: ClosedRange<Int>, most: Int = -1) -> [HistorySlot] {
        var out: [HistorySlot] = []
        file?.run("SELECT t, lo, av, hi, secs, hot, top FROM \(table) WHERE t BETWEEN ? AND ? ORDER BY t LIMIT ?", [.int(span.lowerBound), .int(span.upperBound), .int(most)]) {
            out.append(HistorySlot(t: $0.int(0), lo: .init(raw: $0.bytes(1)), av: .init(raw: $0.bytes(2)), hi: .init(raw: $0.bytes(3)), secs: $0.int(4), hot: $0.int(5), top: .init(raw: $0.bytes(6))))
        }
        return out
    }
    /// 软件的编号，头一次见的给它编一个最小的空号。一年里超过六万五千个不同的名字就不记了，写 0
    private func id(_ a: HistoryTaker, _ t: Int) -> UInt16 {
        // 只有软件包取得到图标。别的程序每次可能在不同的临时目录里，不存在哪，同名的算一个
        let path = a.path.flatMap { $0.hasSuffix(".app") ? $0 : nil } ?? "", key: [HistoryFile.Value] = [.text(a.name), .text(path)]; var id = 0, seen = 0
        file?.run("SELECT id, seen FROM app WHERE name=? AND path=?", key) { id = $0.int(0); seen = $0.int(1) }
        if id == 0 {
            file?.run("SELECT a.id + 1 FROM (SELECT 0 AS id UNION ALL SELECT id FROM app) a WHERE NOT EXISTS (SELECT 1 FROM app WHERE id = a.id + 1) ORDER BY a.id LIMIT 1") { id = $0.int(0) }
            guard (1...Int(UInt16.max)).contains(id) else { return 0 }
            file?.run("INSERT INTO app VALUES(?,?,?,?)", [.int(id)] + key + [.int(t)])
        } else if t - seen > 1440 { file?.run("UPDATE app SET seen=? WHERE id=?", [.int(t), .int(id)]) }
        return UInt16(id)
    }
    /// 每小时一次，删掉过期的
    private func tidy(_ t: Int) {
        file?.run("DELETE FROM minute WHERE t IN (SELECT t FROM minute WHERE t < ? ORDER BY t LIMIT 240)", [.int(t - Self.minuteDays * 1440)])
        drop(Self.date(t)); onTidy?(Self.date(t))
        // 名字不看现在几点，看最早的那条记录：比它还早就没再出现过的，才没人用了。seen 一天才更新一次，多留两天
        file?.run("DELETE FROM app WHERE id IN (SELECT id FROM app WHERE seen < (SELECT min(t) * 60 - 2880 FROM hour) LIMIT 240)")
        // 把日志并回库里要等硬盘真的写完，忙的时候要几十毫秒，所以另开一个连接，在后台做
        let path = path; Self.back.async { HistoryFile(path, .write)?.run("PRAGMA wal_checkpoint(PASSIVE)") }
    }
    /// 每一样都从上次清到的地方接着往前清，清到它的期限为止。
    /// 平时一样一次最多清 4 小时的记录，正常只过期 1 小时的：要是系统时间被人拨到了几年以后，也不会一下把历史删光。
    /// 期限比上次清的时候短，是人改短了，那一样一次清到底：刚改的，或者改的时候没清成、那会儿常驻程序没在跑。
    /// 没人来说改过，却变回了默认的一年，多半是设置丢了、读坏了补的：宁可不清，等人真去改
    private func drop(_ now: Date) {
        var gone: Set<Keep> = [], isDeep = false; let usual = Settings().keep.days
        let isDone = file?.together {
            var was: [Keep: (hour: Int, days: Int)] = [:], jobs: [Range<Int>: Set<Keep>] = [:], isGood = true; let at = places(Keep.inHistory)
            file?.run("SELECT kind, hour, days FROM kept") { if let k = Keep(rawValue: $0.text(0)) { was[k] = ($0.int(1), $0.int(2)) } }
            for k in Keep.inHistory {
                // 0 是一直留着。没有这一行的是 0.0.3 以前的库，那时一律留一年
                let n = days[k] ?? 0, old = was[k] ?? (0, usual), isCut = n > 0 && (old.days == 0 || n < old.days); var next = old.hour
                if isCut, n == usual, !asked.contains(k) { continue }
                if n > 0 {
                    let found = overdue(k, at[k]!, from: old.hour, to: Self.minute(Keep.edge(n, now: now)) / 60, most: isCut ? .max : 4); next = found.next
                    if found.isAny { jobs[old.hour..<next, default: []].insert(k); isDeep = isDeep || isCut }
                }
                if next != old.hour || n != old.days { isGood = file?.run("INSERT OR REPLACE INTO kept VALUES(?,?,?)", [.text(k.rawValue), .int(next), .int(n)]) == true && isGood }
            }
            for (span, kinds) in jobs where isGood { isGood = wipe(kinds, span) }
            gone = jobs.values.reduce(into: []) { $0.formUnion($1) }; return isGood
        }
        // 清到底的，把空出来的地方还给硬盘，大窗口也要重读
        if isDone == true { asked = [] }; if isDone == true, isDeep { pack(); version += 1; tell(Self.told, Self.word("trim", gone)) }
    }
    /// from 起、to 以前，还有这一样的头 most 个小时清掉以后，下次从哪接着清，这回有没有要清的。
    /// 早就抹掉了的几千行要跳过去，不能一次四行地数；一直没有的（没有电池的电脑）也记到 to，不然每小时都从头翻
    private func overdue(_ k: Keep, _ at: [Int], from: Int, to: Int, most: Int) -> (next: Int, isAny: Bool) {
        var next = from, left = most, isAny = false, step = min(most, 500), more = true
        while more, left > 0 {
            more = false
            file?.run("SELECT t, av, top FROM hour WHERE t >= ? AND t < ? ORDER BY t LIMIT ?", [.int(next), .int(to), .int(step)]) { r in
                guard left > 0 else { return }; more = true; next = r.int(0) + 1; if Self.holds(k, at, r.bytes(1), r.bytes(2)) { left -= 1; isAny = true }
            }
            step = 500
        }
        return (left > 0 ? max(from, to) : next, isAny)
    }
    /// 这几个小时里的这几样抹成没记过，一样都不剩的行整行删掉。一次拿一小段，不把一年的都读进内存。写不进去是 false，要整个退回去
    private func wipe(_ kinds: Set<Keep>, _ hours: Range<Int>) -> Bool {
        let at = columns.filter { kinds.contains(Keep($0.key)) }.map(\.value), heat = kinds.contains(.temperature), apps = kinds.contains(.apps); var isGood = true
        func edit(_ sql: String, _ args: [HistoryFile.Value]) { if isGood { isGood = file?.run(sql, args) == true } }
        for (table, unit) in [("hour", 1), ("minute", 60)] {
            var next = hours.lowerBound * unit; let end = hours.upperBound * unit - 1
            while next <= end, isGood {
                let part = rows(table, next...end, most: 500); guard let last = part.last?.t else { break }; next = last + 1
                for var s in part {
                    s.wipe(at, heat: heat, apps: apps)
                    // 空了的一分钟，它那个小时还在就先留着空的一行：合成小时的时候要数一共记了多少秒
                    if s.isBlank {
                        var isKept = false; if unit > 1 { file?.run("SELECT 1 FROM hour WHERE t=?", [.int(s.t / unit)]) { _ in isKept = true } }
                        guard isKept else { edit("DELETE FROM \(table) WHERE t=?", [.int(s.t)]); continue }
                    }
                    edit("UPDATE \(table) SET lo=?, av=?, hi=?, hot=?, top=? WHERE t=?", [.bytes(s.lo.raw), .bytes(s.av.raw), .bytes(s.hi.raw), .int(s.hot), .bytes(s.top.raw), .int(s.t)])
                }
            }
        }
        // 名单都抹掉了，那些名字就没人用了。seen 一天才更新一次，多留两天
        if apps { edit("DELETE FROM app WHERE seen < ?", [.int(hours.upperBound == Int.max / 60 ? Int.max : hours.upperBound * 60 - 2880)]) }
        return isGood && file?.isBroken == false
    }
    nonisolated static let back = DispatchQueue(label: Place.id + ".history", qos: .utility)

    // MARK: 打开、坏了重建

    /// 用之前看一眼：还没有库、库被删了或者换走了，就重新打开
    func ready() {
        if file?.isGone ?? true { return connect() }
        // 窗口开着的时候，常驻程序记了新的读数：头一次写盘，或者多了个传感器
        if readOnly { var n = 0; file?.run("SELECT count(*) FROM metric") { n = $0.int(0) }; if n != columns.count { learn() } }
    }
    /// 哪项读数排在第几个
    private func learn() { columns = [:]; file?.run("SELECT id, name FROM metric") { columns[Metric($0.text(1))] = $0.int(0) } }
    func connect() {
        let old = file?.files; file = nil       // 先放掉旧的再开新的，不然新旧两个会抢同一份日志
        if !readOnly {
            let fm = FileManager.default; try? fm.createDirectory(at: URL(filePath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
            // 库和日志是一套。-wal 没了，或者库换了一份、-wal 还是原来那份，旁边剩下的就对不上了，接着用会把库弄坏
            let now = HistoryFile.look(path)
            if now[1] == 0 || (now[0] != old?[0] && now[1] == old?[1]) { for tail in ["-wal", "-shm"] { try? fm.removeItem(atPath: path + tail) } }
        }
        file = HistoryFile(path, readOnly ? .read : .create); prepare(); file?.mark(); if !readOnly, file?.isBroken == true { rebuild() }
    }
    /// 没有表就建，再读一遍每项读数的编号。建不成（磁盘满了）的，下次写盘时再来
    private func prepare() {
        if !readOnly {
            // 一行 500 多字节，默认 4 KB 的页放 7 行还剩一大截；8 KB 的页一年少占 2 MB
            file?.script("""
            PRAGMA page_size=8192; PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA cache_size=-256; PRAGMA wal_autocheckpoint=0;
            CREATE TABLE IF NOT EXISTS metric(id INTEGER PRIMARY KEY, name TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS app(id INTEGER PRIMARY KEY, name TEXT NOT NULL, path TEXT NOT NULL, seen INTEGER NOT NULL, UNIQUE(name, path));
            CREATE TABLE IF NOT EXISTS minute(t INTEGER PRIMARY KEY, lo BLOB, av BLOB, hi BLOB, secs INTEGER, hot INTEGER, top BLOB);
            CREATE TABLE IF NOT EXISTS hour(t INTEGER PRIMARY KEY, lo BLOB, av BLOB, hi BLOB, secs INTEGER, hot INTEGER, top BLOB, at BLOB);
            CREATE TABLE IF NOT EXISTS kept(kind TEXT PRIMARY KEY, hour INTEGER NOT NULL, days INTEGER NOT NULL);
            """)
        }
        learn()
    }
    /// 坏了的挪到一边留着（只留最近一份），重新建一个空的
    private func rebuild() {
        let fm = FileManager.default; file = nil
        try? fm.removeItem(atPath: path + ".bad"); try? fm.moveItem(atPath: path, toPath: path + ".bad")
        guard !fm.fileExists(atPath: path) else { return }      // 挪不动就先不记，下次写盘再试
        connect()
    }

    // MARK: 两个程序之间

    private static let asked = Notification.Name(Place.id + ".history.ask"), told = Notification.Name(Place.id + ".history.told")
    /// 大窗口打开历史页、过了一分钟时叫：请常驻程序把手里的写下去。写好了 version 会变，再叫 done。
    /// 读到了坏的一页也靠它：常驻程序只碰最新的几页，自己发现不了
    public func refresh(_ done: @escaping () -> Void = {}) { if readOnly { ask(file?.isBroken == true ? "mend" : nil, done) } else { flush(); done() } }
    private func ask(_ what: String?, _ done: @escaping () -> Void) { waits.append((what, done)); tell(Self.asked, what) }
    private func listen() {
        _ = DistributedNotificationCenter.default().addObserver(forName: readOnly ? Self.told : Self.asked, object: path, queue: .main) { [weak self] n in
            let what = n.userInfo?["do"] as? String
            MainActor.assumeIsolated { self?.heard(what) }
        }
    }
    private func heard(_ what: String?) {
        if readOnly {
            connect(); version += 1; if let gone = Self.kinds(what), what?.hasPrefix("clear") == true { onClear?(gone) }
            let mine = waits.filter { $0.what == what }; waits.removeAll { $0.what == what }; mine.forEach { $0.done() }; return
        }
        ready(); if what == "mend" { var ok = false; file?.run("PRAGMA quick_check(1)") { ok = $0.text(0) == "ok" }; if !ok { rebuild() } }       // 一年的库查一遍 17 毫秒
        if let kinds = Self.kinds(what) { clear(kinds) } else { onAsk?(); flush(); tell(Self.told, what) }
    }
    private func tell(_ name: Notification.Name, _ what: String?) { DistributedNotificationCenter.default().postNotificationName(name, object: path, userInfo: what.map { ["do": $0] }, deliverImmediately: true) }
}
