import Foundation

/// 一段时间里的一项读数
public struct HistorySpan: Sendable {
    /// 最高（电池是最低）的一刻，和它所在那一格的平均、另一头：看最高的是那一格的最低，电池是最高
    public struct Point: Sendable, Equatable {
        public var time: Date, value: Double, average: Double, other: Double
        public init(time: Date, value: Double, average: Double, other: Double? = nil) { self.time = time; self.value = value; self.average = average; self.other = other ?? value }
    }
    /// 从左到右每格一个。没有记录的格是 nil，画面上要断开
    public var points: [Point?] = []
    public var average: Double?, lowest: Double?, highest: Double?
    /// 有记录的一共多少秒；其中 CPU 过 95° 的多少秒。流量的总数是 average 乘 seconds
    public var seconds = 0.0, hot = 0.0
    public init() {}
    /// 整段里最高（最低）的那一格，一样高的说近的
    public func best(lowest: Bool) -> Point? { points.compactMap { $0 }.max { a, b in a.value == b.value ? a.time < b.time : lowest ? a.value > b.value : a.value < b.value } }
}

public extension History {
    /// 电池、磁盘剩余越低越要紧，别的都是越高越要紧
    nonisolated static func wantsLowest(_ m: Metric) -> Bool { m == .battery || m == .diskFree }
    /// 面板和细项里画“今天”用到的几项
    nonisolated static let daily: [Metric] = [.cpu, .cpuSystem, .cpuTemperature, .gpu, .gpuTemperature, .memory, .disk, .diskRead, .diskWrite, .netDown, .netUp, .power, .battery]
    /// 记过的全部读数，传感器也在里面
    var metrics: [Metric] { columns.sorted { $0.value < $1.value }.map(\.key) }

    /// 今天：从最近一次断了 3 小时以上之后的第一条算起，最多往前 24 小时。每分钟一个点，取那一分钟里最高的，电池取最低的
    func today(_ metrics: [Metric] = History.daily, now: Date = Date()) -> Day {
        if !readOnly { flush() }; ready()
        let end = Self.minute(now), from = end - 1440, rest = 180, at = metrics.map { (i: columns[$0] ?? -1, low: Self.wantsLowest($0), k: HistoryScale.of($0)) }
        var start = end, last = from - rest - 1, got = [0.0, 0.0], energy = (used: 0.0, secs: 0.0), lines = metrics.map { _ in [Float](repeating: .nan, count: end - from + 1) }
        let net = [Metric.netDown, .netUp].map { columns[$0] ?? -1 }, power = columns[.power] ?? -1
        file?.run("SELECT t, lo, av, hi, secs FROM minute WHERE t BETWEEN ? AND ? ORDER BY t", [.int(from), .int(end)]) { r in
            let t = r.int(0), lo = r.bytes(1), av = r.bytes(2), hi = r.bytes(3), secs = Double(r.int(4))
            if t - last > rest { start = t; got = [0, 0]; energy = (0, 0) }; last = t
            for (k, m) in at.enumerated() where m.i >= 0 { if let v = (m.low ? lo : hi).number(m.i) { lines[k][t - from] = Float(v * m.k) } }
            for k in 0..<2 where net[k] >= 0 { got[k] += (av.number(net[k]) ?? 0) * HistoryScale.bytes * secs }
            if power >= 0, let v = av.number(power) { energy.used += v * HistoryScale.of(Metric.power) * secs; energy.secs += secs }
        }
        if end - last > rest { start = end; got = [0, 0]; energy = (0, 0) }
        var d = Day(start: Self.date(start), end: now); d.downloaded = got[0]; d.uploaded = got[1]; d.energy = energy.used / 3600; d.energySeconds = energy.secs
        for (m, line) in zip(metrics, lines) { d.curves[m] = (start...end).map { t in let v = line[t - from]; return Sample(time: Self.date(t), value: v.isNaN ? nil : Double(v)) } }
        return d
    }

    /// 这几样从 start 到现在的最高，电池、磁盘剩余是最低，没记过的不给。和“今天的曲线”一样读分钟表，两处说的今天最高才对得上
    func best(_ metrics: [Metric], since start: Date, now: Date = Date()) -> [Metric: Double] {
        ready()
        let at = metrics.map { (i: columns[$0] ?? -1, low: Self.wantsLowest($0), k: HistoryScale.of($0)) }; var top = [Double?](repeating: nil, count: at.count)
        file?.run("SELECT lo, hi FROM minute WHERE t BETWEEN ? AND ?", [.int(Self.minute(start)), .int(Self.minute(now))]) { r in
            let lo = r.bytes(0), hi = r.bytes(1)
            for (k, m) in at.enumerated() where m.i >= 0 { if let v = (m.low ? lo : hi).number(m.i) { top[k] = top[k].map { m.low ? min($0, v) : max($0, v) } ?? v } }
        }
        var out: [Metric: Double] = [:]; for (k, m) in metrics.enumerated() { if let v = top[k] { out[m] = v * at[k].k } }; return out
    }

    /// 最早的一条是什么时候记的。一条都没有是 nil
    var first: Date? {
        ready()
        var hour: Int?, minute: Int?
        file?.run("SELECT t FROM hour ORDER BY t LIMIT 1") { hour = $0.int(0) }; file?.run("SELECT t FROM minute ORDER BY t LIMIT 1") { minute = $0.int(0) }
        guard let hour else { return minute.map(Self.date) }
        return Self.date(minute.map { $0 / 60 <= hour ? $0 : hour * 60 } ?? hour * 60)
    }

    /// 每一样从什么时候记起，删过的从剩下的头一条算。一条都没有的不写。压力测试不在库里，不在这儿说
    var firsts: [Keep: Date] { firsts(Keep.inHistory) }
    internal func firsts(_ kinds: Set<Keep>) -> [Keep: Date] {
        ready()
        let at = places(kinds); var hours: [Keep: Int] = [:], last = -1, step = 1, more = true
        func found(_ kinds: some Sequence<Keep>, _ av: UnsafeRawBufferPointer, _ top: UnsafeRawBufferPointer) -> [Keep] { kinds.filter { Self.holds($0, at[$0]!, av, top) } }
        // 多半头一行就齐了；没有电池的电脑，电池那样一直找不到，要翻到底：一年的不到 10 毫秒
        while more, hours.count < at.count {
            more = false
            file?.run("SELECT t, av, top FROM hour WHERE t > ? ORDER BY t LIMIT ?", [.int(last), .int(step)]) { r in more = true; last = r.int(0); for k in found(at.keys.filter { hours[$0] == nil }, r.bytes(1), r.bytes(2)) { hours[k] = last } }
            step = 500
        }
        // 小时表只说得出是哪一个小时，再到分钟表里看是哪一分钟。过了 30 天的就只知道那一小时
        var out = hours.mapValues { Self.date($0 * 60) }
        for h in Set(hours.values) {
            var left = Set(hours.filter { $0.value == h }.keys)
            file?.run("SELECT t, av, top FROM minute WHERE t BETWEEN ? AND ? ORDER BY t", [.int(h * 60), .int(h * 60 + 59)]) { r in for k in found(left, r.bytes(1), r.bytes(2)) { out[k] = Self.date(r.int(0)); left.remove(k) } }
        }
        return out
    }

    /// 这几样各在一行里的哪几格。软件排名不在格子里，在名单里
    internal func places(_ kinds: Set<Keep>) -> [Keep: [Int]] {
        var at = Dictionary(uniqueKeysWithValues: kinds.map { ($0, [Int]()) }); for (m, i) in columns { at[Keep(m)]?.append(i) }; return at
    }
    /// 这一行里还有没有这一样。名单里一格都不是 0 的才算有
    internal nonisolated static func holds(_ k: Keep, _ at: [Int], _ av: UnsafeRawBufferPointer, _ top: UnsafeRawBufferPointer) -> Bool { k == .apps ? top.contains { $0 != 0 } : at.contains { av.number($0) != nil } }

    /// 从什么时候到现在下载、上传了多少字节。记着的比它晚，就从头一条算起。
    /// 一条都没有，或者就是从今天算起的（和“今天”那一行是一回事），是 nil
    func traffic(_ from: TrafficSince, now: Date = Date(), calendar: Calendar = .current) -> (since: Date, down: Double, up: Double)? {
        ready(); let start = from.start(now, calendar), net = [Metric.netDown, .netUp].map { columns[$0] ?? -1 }
        // 细项开着时每秒都来问。库里的五分钟才变一次，记住上次加出来的；手里还没写盘的每次现加
        if flow?.version != version || flow?.start != start {
            var since = firsts([.network])[.network], got = [0.0, 0.0]; if let s = since, let start, s < start { since = start }
            if let since {
                let a = Self.minute(since), h = (a + 59) / 60, end = Self.minute(now)
                /// 每一行的平均乘上记了多少秒
                func add(_ table: String, _ span: ClosedRange<Int>) {
                    file?.run("SELECT av, secs FROM \(table) WHERE t BETWEEN ? AND ?", [.int(span.lowerBound), .int(span.upperBound)]) { r in let av = r.bytes(0), secs = Double(r.int(1)); for k in 0..<2 where net[k] >= 0 { got[k] += (av.number(net[k]) ?? 0) * HistoryScale.bytes * secs } }
                }
                // 不是从整点开始的，头一小时看分钟表
                if a < h * 60 { add("minute", a...h * 60 - 1) }; if h <= end / 60 { add("hour", h...end / 60) }
            }
            flow = (version, start, since, got[0], got[1])
        }
        guard let flow else { return nil }; let live = pending(since: start); guard let since = flow.since ?? live.since, !calendar.isDate(since, inSameDayAs: now) else { return nil }
        return (since, flow.down + live.down, flow.up + live.up)
    }

    /// 最近一条记在哪一分钟。电脑的时间被人拨到过以后，那几条不算
    var newest: Date? {
        ready(); var t: Int?; file?.run("SELECT t FROM minute WHERE t <= ? ORDER BY t DESC LIMIT 1", [.int(Self.minute(Date()))]) { t = $0.int(0) }
        return t.map(Self.date)
    }

    /// 把一段时间分成几格，几项一起读。edges 是每一格从哪开始，最后再加一个结尾。
    /// 每格都保住最高（越低越要紧的是最低）的那一刻，格子再粗也不会漏掉冲高。一格不到一小时的读分钟表，再长的读小时表；
    /// 头一格可能不满，看它的宽窄说不准的，用 hourly 写明
    func read(_ metrics: [Metric], _ edges: [Date], hourly: Bool? = nil) -> [HistorySpan] {
        ready()
        struct Sum { var v = -Double.infinity, t = 0, other = Double.infinity, sum = 0.0, secs = 0.0 }        // v 和 other 都翻成“越大越要紧”
        let n = edges.count - 1, cut = edges.map(Self.minute)
        let at = metrics.map { (i: columns[$0] ?? -1, sign: Self.wantsLowest($0) ? -1.0 : 1, k: HistoryScale.of($0)) }
        var grid = metrics.map { _ in [Sum](repeating: Sum(), count: n) }, hot = 0.0, i = 0
        /// 从这一分钟到那一分钟以前。照先后叫
        func add(_ hourly: Bool, _ from: Int, _ to: Int) {
            guard from < to else { return }; let unit = hourly ? 60 : 1
            file?.run("SELECT t, lo, av, hi, secs, hot\(hourly ? ", at" : "") FROM \(hourly ? "hour" : "minute") WHERE t BETWEEN ? AND ? ORDER BY t", [.int(from / unit), .int((to - 1) / unit)]) { r in
                let t = r.int(0) * unit, lo = r.bytes(1), av = r.bytes(2), hi = r.bytes(3), secs = Double(r.int(4)), when = hourly ? r.bytes(6) : nil
                while i < n - 1, t >= cut[i + 1] { i += 1 }
                hot += Double(r.int(5))
                for (k, m) in at.enumerated() where m.i >= 0 {
                    guard let a = av.number(m.i), let l = lo.number(m.i), let h = hi.number(m.i) else { continue }
                    if grid[k][i].secs == 0, grid[k][i].v == -.infinity { grid[k][i].t = max(t, cut[i]) }
                    grid[k][i].sum += a * secs; grid[k][i].secs += secs; grid[k][i].other = min(grid[k][i].other, m.sign > 0 ? l : -h)
                    // 有的时区差半小时，一天从某个小时的中间开始：最高的那一刻落在哪天就算哪天的，落在这一段外面的不算
                    let time = t + (when.map { m.i < $0.count ? Int($0[m.i]) : 0 } ?? 0), j = i < n - 1 && time >= cut[i + 1] ? i + 1 : i, v = m.sign > 0 ? h : -l
                    if v >= grid[k][j].v, time >= cut[0], time < cut[n] { grid[k][j].v = v; grid[k][j].t = time }
                }
            }
        }
        if hourly ?? Self.isHourly(edges[1].timeIntervalSince(edges[0])) {
            // 头尾不在整点上的那一小时，分钟表里还有的，只要该算的那几分钟；已经清掉的，只好整个小时算进来
            var fine = Int.max; file?.run("SELECT t FROM minute ORDER BY t LIMIT 1") { fine = $0.int(0) }
            let from = cut[0], to = cut[n], head = min((from + 59) / 60 * 60, to), tail = max(to / 60 * 60, head), isHead = from < head && fine <= from, isTail = tail < to && fine <= tail
            if isHead { add(false, from, head) }; add(true, isHead ? head : from, isTail ? tail : to); if isTail { add(false, tail, to) }
        } else { add(false, cut[0], cut[n]) }
        return zip(grid, at).map { g, m in
            var s = HistorySpan(), top = -Double.infinity, low = Double.infinity; s.hot = hot; s.seconds = g.reduce(0) { $0 + $1.secs }
            s.points = g.map { c in
                guard c.secs > 0 || c.v > -.infinity else { return nil }
                // 有记录、可是最高的那一刻算给了旁边的，写平均：不能画成没有记录
                let mean = c.secs > 0 ? c.sum / c.secs : c.v * m.sign, v = c.v > -.infinity ? c.v : mean * m.sign, other = min(c.other, v); top = max(top, v); low = min(low, other)
                return .init(time: Self.date(c.t), value: v * m.sign * m.k, average: mean * m.k, other: other * m.sign * m.k)
            }
            if s.seconds > 0 { s.average = g.reduce(0) { $0 + $1.sum } / s.seconds * m.k; s.lowest = (m.sign > 0 ? low : -top) * m.k; s.highest = (m.sign > 0 ? top : -low) * m.k }
            return s
        }
    }
    private nonisolated static func isHourly(_ step: Double) -> Bool { step >= 3600 }

    /// 最高（电池、磁盘剩余是最低）的几次，从最高的说起，一样高的先说近的。同一波只算一次，两次之间至少隔一个半小时，看最低的隔 6 小时。
    /// 电池只算低到 95% 以下的，看最高的停着（0）不算；一次都没有时，给整段里最高（最低）的那一刻
    func peaks(_ m: Metric, _ edges: [Date], most: Int = 3) -> [HistorySpan.Point] {
        ready()
        guard let i = columns[m], let from = edges.first, let to = edges.last else { return [] }
        struct Entry { var row: Int, t: Int, v: Double, av: Double }        // v 和 av 都翻成“越大越要紧”
        let hourly = Self.isHourly(edges[1].timeIntervalSince(edges[0])), unit = hourly ? 60 : 1, k = HistoryScale.of(m), sign = Self.wantsLowest(m) ? -1.0 : 1, a = Self.minute(from), b = Self.minute(to) - 1
        var all: [Entry] = [], sum = 0.0, secs = 0.0
        file?.run("SELECT t, \(sign > 0 ? "hi" : "lo"), av, secs\(hourly ? ", at" : "") FROM \(hourly ? "hour" : "minute") WHERE t BETWEEN ? AND ? ORDER BY t", [.int(a / unit), .int(b / unit)]) { r in
            guard let v = r.bytes(1).number(i), let av = r.bytes(2).number(i) else { return }
            let t = r.int(0) * unit + (hourly && i < r.bytes(4).count ? Int(r.bytes(4)[i]) : 0), s = Double(r.int(3)); guard t >= a, t <= b else { return }
            all.append(Entry(row: r.int(0), t: t, v: v * sign, av: av * sign)); sum += av * sign * s; secs += s
        }
        let mean = sum / max(secs, 1)
        // 从头走一遍切成一波一波：从最高处往平时的样子掉回一半，或者中间断了（合上盖子），这一波就过去了。
        // 之后要重新涨起来同样的一截才算新的一波，不然下坡路上抖一下也会被当成一次
        var waves: [Entry] = [], top: Entry?, low = -Double.infinity, before = Int.min / 2
        for e in all {
            if e.row - before > (hourly ? 1 : 30) { if let t = top { waves.append(t) }; top = nil; low = -.infinity }
            before = e.row
            if let t = top {
                if e.v >= t.v { top = e } else if e.av < (t.v + mean) / 2 { waves.append(t); top = nil; low = e.av }
            } else if e.v - low >= (e.v - mean) / 2 { top = e } else { low = min(low, e.av) }
        }
        if let t = top { waves.append(t) }
        let gap = sign < 0 ? 360 : 90; var out: [Entry] = []
        waves.sort { $0.v == $1.v ? $0.t > $1.t : $0.v > $1.v }
        for w in waves where m == .battery ? w.v > -95 : sign < 0 || w.v != 0 { if out.allSatisfy({ abs($0.t - w.t) >= gap }) { out.append(w) }; if out.count == most { break } }
        if out.isEmpty, let w = waves.first { out = [w] }
        return out.map { .init(time: Self.date($0.t), value: $0.v * sign * k, average: $0.av * sign * k) }
    }

    /// 某一刻是谁占的，最多三个。看的是哪项读数，就按它对应的那样排；没记到是空的
    func who(_ m: Metric, at time: Date) -> [HistoryTaker] {
        ready()
        guard let rank = Self.watched.first(where: { $0.metric == m })?.rank else { return [] }
        let t = Self.minute(time), near = rows("minute", t - 1...t + 1)
        var list = near.firstIndex { $0.t == t }.map { HistorySlot.who(near, $0, rank.rawValue) }
        // 分钟表只有 30 天。再早的看小时表，那里只记了每一项最高的那一分钟是谁：同一份名单正好记过这一分钟的才能用，别的时刻就是没有
        if list == nil {
            file?.run("SELECT top, at FROM hour WHERE t=?", [.int(t / 60)]) { r in
                let old = HistorySlot(t: 0, lo: [], av: [], hi: [], top: .init(raw: r.bytes(0))), at = r.bytes(1)
                for (k, w) in Self.watched.enumerated() where w.rank == rank { if let i = columns[w.metric], i < at.count, Int(at[i]) == t % 60, old.top.count >= (k + 1) * HistorySlot.list { list = old.who(k) } }
            }
        }
        guard let list else { return [] }
        return stride(from: list.startIndex, to: list.endIndex, by: 2).compactMap { i in
            var a: HistoryTaker?
            file?.run("SELECT name, path FROM app WHERE id=?", [.int(Int(list[i]))]) { let name = $0.text(0), path = $0.text(1); a = HistoryTaker(name: name == Self.system && path.isEmpty ? L("系统") : name, path: path.isEmpty ? nil : path, value: Double(Float16(bitPattern: list[i + 1])) * HistoryScale.of(rank)) }
            return a
        }
    }

    // MARK: 怎么分格

    /// 到现在为止的 n 格，每格 step 分钟，最后一格只有现在这一分钟：1 小时 61 格，24 小时两分钟一格 721 格
    nonisolated static func steps(_ n: Int, each step: Int, now: Date) -> [Date] {
        let end = minute(now), from = end - (n - 1) * step
        return (0..<n).map { date(from + $0 * step) } + [date(end + 1)]
    }
    /// 到今天为止的 n 格，每格几天，从当地的 0 点分
    nonisolated static func days(_ n: Int, each: Int = 1, now: Date, calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0..<n).map { calendar.startOfDay(for: calendar.date(byAdding: .day, value: ($0 - n + 1) * each - each + 1, to: today)!) } + [date(minute(now) + 1)]
    }
}
