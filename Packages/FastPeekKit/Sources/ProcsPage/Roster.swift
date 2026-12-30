import Core
import Foundation

/// 表里的一列。每种表用到其中几列，见 Kind.columns
nonisolated enum Column: Int, CaseIterable {
    case name, cpu, memory, gpu, io, net, power
    /// 开了多久。每种表都有，写在最右边，不算在 Kind.columns 里
    case age
    /// 只有“占着端口的”才有：占着哪几个、谁能连
    case port, reach

    var title: String {
        switch self {
        case .name: L("名称")
        case .cpu: "CPU"
        case .memory: L("内存")
        case .gpu: "GPU"
        case .io: L("读写")
        case .net: L("网速", of: "表头")
        case .power: L("耗电")
        case .age: L("运行时间")
        case .port: L("端口")
        case .reach: L("连接范围")
        }
    }
    /// 按哪样排。名称、开了多久、端口、谁能连，进程的读数里没有
    var rank: Rank? {
        switch self {
        case .name, .age, .port, .reach: nil
        case .cpu: .cpu
        case .memory: .memory
        case .gpu: .gpu
        case .io: .io
        case .net: .net
        case .power: .power
        }
    }
}

/// 一行能做的三件事。行尾的操作列、右键菜单、按键都是这一份，先后、图标、叫法、按键一样；详情卡里有后两样
nonisolated enum Tool: Int, CaseIterable {
    case info, quit, kill
    var title: String { switch self { case .info: L("详情"); case .quit: L("退出"); case .kill: L("强制退出") } }
    /// 写在名字后面的按键
    var key: String { switch self { case .info: HotKey.space; case .quit: "⌫"; case .kill: "⌥⌫" } }
}

/// 名单：从一份进程算出画面上一行行是谁、什么顺序、多高。只算，不碰界面。
///
/// 每两秒来一份新的，有两种接法：
/// - 平时：重新挑、重新排。
/// - 有人正用着这张表（hold）：谁在哪一行不变，只换数。新来的先不进；自己退了的留着位置写“已退出”。
///   不这样，鼠标底下那一行会突然换成别的软件，正要按的“退出”就按错了。
///
/// “占着端口的”是同一份进程换个列法：一行是一个进程，不按软件合，编辑器里跑着的那个服务才能单独退。
nonisolated struct Roster {
    enum Kind: Int, CaseIterable {
        case all, mine, system, ports
        var title: String {
            switch self {
            case .all: L("全部进程")
            case .mine: L("用户软件")
            case .system: L("系统进程")
            case .ports: L("占用端口")
            }
        }
        /// 名称后面的几列，从左到右
        var columns: [Column] { self == .ports ? [.port, .reach, .cpu, .memory] : [.cpu, .memory, .gpu, .io, .net, .power] }
    }
    /// 按哪一列排。up 是倒过来：数从小到大，名字从后往前
    struct Order: Equatable {
        var by: Column, up: Bool
        /// 从小到大（名字从前往后）
        var isRising: Bool { (by == .name) != up }
    }

    /// 怎么看这份名单
    struct Choice: Equatable {
        var kind = Kind.all
        /// 看进程、看端口，各记各的排法：进程先看占得多的，端口从小的看起
        private var procs = Order(by: .cpu, up: false), ports = Order(by: .port, up: true)
        var order: Order { get { kind == .ports ? ports : procs } set { if kind == .ports { ports = newValue } else { procs = newValue } } }
        var by: Column { get { order.by } set { order.by = newValue } }
        var up: Bool { get { order.up } set { order.up = newValue } }
        var query = "" { didSet { if query != oldValue { shut = [] } } }
        /// 展开着的软件
        var open: Set<Int> = []
        /// 搜到的是子进程时，软件自己展开给他看；他又收起来的记在这里，换个词去搜就不算了
        var shut: Set<Int> = []
    }

    /// 一行是谁。软件认它在哪、叫什么（见 who），不认进程号：几个同名的命令行工具会合成一行，
    /// 这一行的进程号是开得最早那个的，它一退就换成下一个的。底下的进程才认进程号
    struct Key: Hashable {
        var app: Int
        var child: Int32?
    }

    struct Line {
        enum State {
            case here
            /// 停着不重排的时候，它自己退了
            case ended
            /// 叫它退了，先收起来等几秒
            case leaving
            /// 等了几秒还在，放回来
            case stuck
        }
        let key: Key
        var proc: Proc
        var kids = 0
        var isOpen = false
        /// 软件的主进程，退它等于退整个软件。命令行工具合成的一行没有主进程，底下的各管各的
        var isMain = false
        /// 我们自己的两个程序
        var isOurs = false
        var state = State.here
        /// 它占着的几个端口，从小到大。只有“占着端口的”那张表才有
        var ports: [Port] = []
        /// 它属于哪个软件；自己就是软件的、不知道的，是 nil
        var owner: Proc?
        /// 名字后面写它属于谁。名字里已经带着的不再说一遍
        var whose: String? { owner.flatMap { proc.name.localizedCaseInsensitiveContains($0.name) ? nil : $0.name } }
        var y: CGFloat = 0
        /// 展开以后跟在软件底下的一行。占着端口的也按进程号认，可它自己占一整行
        var isChild: Bool { key.child != nil && ports.isEmpty }
        /// 好几个命令行工具合成的一行，一退就全退了
        var isBunch: Bool { kids > 0 && !proc.isApp }
        var height: CGFloat { state == .leaving ? 0 : isChild ? Roster.childHeight : Roster.rowHeight }
        var isAlive: Bool { state == .here || state == .stuck }
        /// 占着的端口里，有一个别的电脑也连得上就算
        var isExposed: Bool { ports.contains(where: \.isOpen) }
        /// 停着不重排时它没了，写哪一句
        var ending: String { ports.isEmpty ? L("已退出") : L("已释放") }
        /// 为什么不能退，能退是 nil
        var refusal: String? { isOurs ? L("本软件，无法退出") : proc.isSystem ? L("系统进程，无法退出") : nil }
        func can(_ t: Tool) -> Bool { isAlive && (t == .info || refusal == nil) }
    }

    /// 怎么叫它退的：请它退、强制退
    enum Leave { case asked, forced }
    /// 等着它退。proc 是当时的样子，pids 是当时那几个进程：要是退了又自己开起来，那是新的。
    /// ports 是退了会放开的几个；forPort：是在端口表里退的，看它放没放开端口，不看进程在不在：有的先放开端口，再慢慢收尾
    private struct Wait { var since: Date, how: Leave, proc: Proc, pids: Set<Int32>, ports: [Int], forPort: Bool, isBack = false }
    /// 叫它退了的那几个，有了结果
    struct News {
        /// 真退了的，和它放开了哪几个端口
        var gone: [(key: Key, proc: Proc, ports: [Int])] = []
        /// 等了几秒还没退、放回来的。asks：多半是在问他要不要保存
        var back: [(key: Key, proc: Proc, asks: Bool, how: Leave)] = []
    }
    /// 最近一分钟，两秒一个，每次用了百分之多少的 CPU（按整台电脑算），最新的在最后
    struct Past { var started: Date?, use: [Float] = [] }

    static let rowHeight: CGFloat = 34, childHeight: CGFloat = 26
    /// 叫它退了以后等几秒。一般软件一两秒就退完了，还在的多半是在问要不要保存
    static let patience: TimeInterval = 6
    /// “还没退”写多久。他要是点了取消，软件照常用着，不能一直写
    static let reminder: TimeInterval = 30
    /// 一分钟有几个点；隔了多久没数（去看别的页了、睡了一觉），就从头记
    static let points = 31, gap: TimeInterval = 6

    var choice = Choice()
    /// CPU 乘几：按单个核算时是核数，按整台电脑算时是 1
    var cores = 1.0
    private(set) var lines: [Line] = []
    /// 全部行加起来多高
    private(set) var height: CGFloat = 0
    /// 正在排的那一列里最大的，小横条照它画长短
    private(set) var most = 0.0
    /// 在动的几个、一共几个，都按进程数
    private(set) var active = 0
    private(set) var total = 0
    /// 这份名单是什么时候读的，开了多久照它算
    private(set) var time = Date()

    /// 我们自己装在哪。两个程序套在同一个软件包里，外面那个的路径是里面那个的开头
    var home = Bundle.main.bundlePath
    /// 每个进程占着哪几个端口，从小到大。看着“占着端口的”时才读，和进程一起换；nil 是读不到
    var held: [Int32: [Port]]? = [:]

    private var all: [Proc] = []
    /// 软件是谁：按领头的进程号查，和反过来查
    private var whos: [Int32: Int] = [:], apps: [Int: Proc] = [:]
    /// 自己的名字对不上、是子进程对得上的软件
    private var viaKids: Set<Int> = []
    private var names = NameOrder()
    private var waits: [Key: Wait] = [:], past: [Key: Past] = [:]

    // MARK: 接新的

    mutating func take(_ p: Procs, hold: Bool, at now: Date) -> News {
        let step = p.time.timeIntervalSince(time); all = p.all; total = p.count; time = p.time
        active = all.reduce(0) { n, a in n + (a.children.isEmpty ? Self.isActive(a) ? 1 : 0 : a.children.count(where: Self.isActive)) }
        whos = [:]; apps = [:]
        for a in all {
            // 别的用户也开着同一个，名字和位置都一样，就再加上进程号
            var who = Self.who(a); if apps[who] != nil { who = Self.who(a, a.id) }
            whos[a.id] = who; apps[who] = a
        }
        if step != 0 { remember(isNext: 0..<Self.gap ~= step) }
        let (gone, news) = settle(now)
        // 这一次没读到端口，不能当成都放开了，整张换成“读不到”
        if hold, !lines.isEmpty, choice.kind != .ports || held != nil { renew(without: gone) } else { arrange() }
        return news
    }
    private mutating func remember(isNext: Bool) {
        var old = past; past = [:]; past.reserveCapacity(total + all.count); if !isNext { old = [:] }
        for a in all {
            let who = whos[a.id]!; keep(a, Key(app: who), &old)
            for c in a.children { keep(c, Key(app: who, child: c.id), &old) }
        }
    }
    private mutating func keep(_ p: Proc, _ k: Key, _ old: inout [Key: Past]) {
        // 从旧的那份里拿走，不是抄一份。底下的进程号给了别人，从头记
        var one = old.removeValue(forKey: k) ?? Past(started: p.started); if k.child != nil, one.started != p.started { one = Past(started: p.started) }
        one.use.append(p.cpu.map(Float.init) ?? .nan); if one.use.count > Self.points { one.use.removeFirst() }; past[k] = one
    }
    /// 这一行最近一分钟的 CPU，照设置换算过；nil 是那一次没读到
    func lastMinute(_ l: Line) -> [Double?] { ((past[l.key] ?? past[Key(app: l.key.app)])?.use ?? []).map { $0.isNaN ? nil : Double($0) * cores } }
    static func who(_ p: Proc, _ more: Int32 = 0) -> Int { var h = Hasher(); h.combine(p.path); h.combine(p.name); h.combine(p.isSystem); h.combine(more); return h.finalize() }
    private static func isActive(_ p: Proc) -> Bool { max(p.cpu ?? 0, p.gpu ?? 0) >= 0.05 }

    /// 重新挑、重新排
    mutating func arrange() {
        // 开着一整天，见过的名字会越攒越多
        if names.count > 4 * all.count + 1000 { names = NameOrder() }
        if choice.kind == .ports { return arrangeHolders() }
        let q = word
        var list: [Proc] = []; viaKids = []
        for p in all where choice.kind == .all || (choice.kind == .system) == p.isSystem {
            if q.isEmpty || Self.matches(p, q) { list.append(p) } else if p.children.contains(where: { Self.matches($0, q) }) { list.append(p); viaKids.insert(whos[p.id]!) }
        }
        lines = []; lines.reserveCapacity(list.count + 32)
        for p in sorted(list) {
            let who = whos[p.id]!, isOpen = !p.children.isEmpty && (choice.open.contains(who) || viaKids.contains(who) && !choice.shut.contains(who))
            lines.append(Line(key: Key(app: who), proc: p, kids: p.children.count, isOpen: isOpen, isOurs: isOurs(p), state: state(Key(app: who))))
            if isOpen { lines += kids(of: p, who) }
        }
        place()
    }
    private var word: String { choice.query.trimmingCharacters(in: .whitespaces) }
    private func isOurs(_ p: Proc) -> Bool { p.isApp && (home + "/").hasPrefix(p.path! + "/") }

    /// 谁在哪一行不变，只换数
    private mutating func renew(without gone: Set<Key>) {
        if !gone.isEmpty { lines.removeAll { gone.contains($0.key) || gone.contains(Key(app: $0.key.app)) } }
        for i in lines.indices {
            let key = lines[i].key
            // 占着端口的那一行：进程退了、端口不占了，都算完了
            if !lines[i].ports.isEmpty, let l = holder(key), l.proc.started == lines[i].proc.started { lines[i] = l }
            else if lines[i].ports.isEmpty, let p = find(key), key.child == nil || p.started == lines[i].proc.started { lines[i].proc = p; lines[i].state = state(key); if key.child == nil { lines[i].kids = p.children.count } }
            // 叫它退了、收起来的几行，真退了也不用再露出来：一露就把底下的顶下去，正要点的换成了别的软件
            else if lines[i].state != .leaving { lines[i].state = .ended }
        }
        place()
    }
    private func find(_ k: Key) -> Proc? {
        guard let app = apps[k.app], let id = k.child else { return apps[k.app] }
        // 底下只剩一个时名单里就不分着列了，剩的那个就是软件自己
        return app.children.first { $0.id == id } ?? (app.id == id ? app : nil)
    }

    // MARK: 展开、退出

    /// 展开或收起一个软件，别的行不动
    mutating func toggle(_ app: Int) {
        guard let i = lines.firstIndex(where: { $0.key == Key(app: app) }), lines[i].kids > 0 else { return }
        lines.removeSubrange((i + 1)..<(lines[(i + 1)...].firstIndex { !$0.isChild } ?? lines.endIndex))
        lines[i].isOpen.toggle()
        if lines[i].isOpen { choice.open.insert(app); choice.shut.remove(app); lines.insert(contentsOf: kids(of: lines[i].proc, app), at: i + 1) } else { choice.open.remove(app); choice.shut.insert(app) }
        place()
    }

    /// 退这一行，实际退的是哪一行：点的是主进程，就是它那个软件
    func whole(_ l: Line) -> Line { l.isMain ? lines.first { $0.key == Key(app: l.key.app) } ?? l : l }
    /// 它在哪个软件底下
    func app(of l: Line) -> Proc? { apps[l.key.app] }

    /// 叫它退了：先收起来，几秒以后看它在不在
    mutating func quit(_ l: Line, _ how: Leave, at now: Date) {
        waits[l.key] = Wait(since: now, how: how, proc: l.proc, pids: Self.pids(l.proc), ports: l.ports.isEmpty ? [] : frees(l).ports, forPort: choice.kind == .ports)
        for i in lines.indices where lines[i].state != .ended { lines[i].state = state(lines[i].key) }
        place()
    }

    /// 等着退的：没了就划掉，等够了还在就放回来。gone 是要从表里拿走的几行
    private mutating func settle(_ now: Date) -> (gone: Set<Key>, news: News) {
        var gone: Set<Key> = [], news = News()
        for (key, w) in waits {
            var here = w.pids.intersection(apps[key.app].map(Self.pids) ?? []); let past = now.timeIntervalSince(w.since)
            if w.forPort, choice.kind == .ports, let held { here = here.filter { held[$0] != nil } }
            if here.isEmpty { waits[key] = nil; news.gone.append((key, w.proc, w.ports)); if !w.isBack { gone.insert(key) } }
            else if w.isBack { if past >= Self.reminder { waits[key] = nil } }
            else if past >= Self.patience, let p = w.forPort ? alone(key) : find(key) {
                waits[key]!.isBack = true; waits[key]!.since = now; news.back.append((key, p, w.how == .asked && p.isApp && here.contains(w.proc.id), w.how))
            }
        }
        return (gone, news)
    }
    private static func pids(_ p: Proc) -> Set<Int32> { Set(p.children.map(\.id) + [p.id]) }
    private func state(_ k: Key) -> Line.State {
        let own = waits[k], app = waits[Key(app: k.app)]
        return own?.isBack == false || app?.isBack == false ? .leaving : own != nil ? .stuck : .here
    }

    // MARK: 占着端口的

    private mutating func arrangeHolders() {
        let q = word; var list: [Int32: Line] = [:]
        for a in all { for p in a.children.isEmpty ? [a] : a.children where held?[p.id] != nil {
            if let l = holder(Key(app: whos[a.id]!, child: p.id)), q.isEmpty || Self.matches(l, q) { list[p.id] = l }
        } }
        lines = sorted(list.values.map(\.proc)).map { list[$0.id]! }
        place()
    }
    /// 占着端口的一个进程写成一行；没占着的是 nil
    private func holder(_ key: Key) -> Line? {
        guard let app = apps[key.app], let p = alone(key), let ports = held?[p.id] else { return nil }
        let owner = p.isApp ? nil : app.isApp ? app : ports[0].owner.flatMap { whos[$0] }.flatMap { apps[$0] }.flatMap { $0.isApp ? $0 : nil }
        // 搜到的那个排到前面：占着七个的一行只写得下三个，得让他看见搜的是哪个
        let hits = ports.filter { Self.isHit($0, word) }
        return Line(key: key, proc: p, isOurs: isOurs(app), state: state(key), ports: hits + ports.filter { !hits.contains($0) }, owner: owner)
    }
    /// 一个进程自己占一行时怎么写。软件的主进程就写成这个软件，请它退时软件才会先问要不要保存。
    /// 强制退出还是只动这一个：同一个软件开着好几份、各占各的端口时，不能一起带走
    private func alone(_ k: Key) -> Proc? {
        guard let app = apps[k.app], var p = find(k) else { return nil }
        if app.isApp, p.id == app.id { p.name = app.name; p.path = app.path; p.bundleID = app.bundleID; p.children = [] }
        return p
    }

    /// 退了它，哪几个端口会空出来；哪几个不会，因为别的进程也占着同一个（边改边重启的那种服务，看着它的和干活的各占一份）
    func frees(_ l: Line) -> (ports: [Int], shared: [Int]) {
        // 退软件的主进程，底下的几个跟着一起走，它们占着的也会放开
        let with = apps[l.key.app].map { l.proc.isApp && $0.id == l.proc.id ? Self.pids($0) : [l.proc.id] } ?? []
        let others = Set((held ?? [:]).lazy.filter { !with.contains($0.key) }.flatMap(\.value).map(\.number)), its = l.ports.map(\.number)
        return (its.filter { !others.contains($0) }, its.filter(others.contains))
    }
    /// 一共占着几个端口，其中几个别的电脑也连得上。几个进程占着同一个，只算一个
    var portCount: (all: Int, open: Int) {
        let all = (held ?? [:]).values.joined(); return (Set(all.map(\.number)).count, Set(all.filter(\.isOpen).map(\.number)).count)
    }

    // MARK: 排

    /// 这一列的数，照设置换算过
    func value(_ p: Proc, _ c: Column) -> Double? {
        guard let rank = c.rank, let v = p[rank] else { return nil }
        return rank == .cpu ? v * cores : v
    }

    /// 这一行的小横条多长：占最大那个的几分之几，0 是不画。不到二十分之一的不画：几百行全挂着一丁点，反而看不出谁占得多。
    /// 写成“<0.1%”的也不画，不然搜出来就它一个时，会是满满一条
    func share(_ l: Line) -> Double {
        guard !l.isChild, l.isAlive, let v = value(l.proc, choice.by), v >= 0.05, v >= most / 20 else { return 0 }
        return v / most
    }

    /// 从大到小，读不到的永远在最后。写出来一样大的按名字排：不然一屏“<0.1%”每两秒洗一次牌。
    /// 占着好几个端口的，按最小的那个算；名字也一样的几个服务，端口小的在前
    private mutating func sorted(_ list: [Proc]) -> [Proc] {
        let by = choice.by, up = choice.up, ports = choice.kind == .ports ? held : nil
        names.learn(list)
        let keys = list.enumerated().map { i, p in
            let port = ports?[p.id]?.first?.number ?? 0
            let v = switch by {
            case .port: Double(port)
            case .reach: ports?[p.id]?.contains(where: \.isOpen) == true ? 1.0 : 0
            // 按准确的时间排，不按写出来的“3 天”：打开的时刻是定的，不会来回换
            case .age: p.started.map { max(0, time.timeIntervalSince($0)) } ?? -1
            default: by.rank.map { r in value(p, by).map { Self.shown($0, r) } ?? -1 } ?? 0
            }
            return (i: i, v: v, n: names[p.name], port: port, id: p.id)
        }
        return keys.sorted { a, b in
            if a.v != b.v { return a.v < 0 || b.v < 0 ? a.v > b.v : (a.v > b.v) != up }
            if a.n != b.n { return (a.n < b.n) != (up && by == .name) }
            return (a.port, a.id) < (b.port, b.id)
        }.map { list[$0.i] }
    }
    /// 展开以后底下的几行。搜的是子进程的名字时，只露出对得上的
    private mutating func kids(of app: Proc, _ who: Int) -> [Line] {
        let ours = isOurs(app)
        return sorted(viaKids.contains(who) ? app.children.filter { Self.matches($0, word) } : app.children).map {
            let key = Key(app: who, child: $0.id); return Line(key: key, proc: $0, isMain: app.isApp && $0.id == app.id, isOurs: ours, state: state(key))
        }
    }

    /// 开了多久，只写最大的一级：几天就不写几小时
    static func age(_ seconds: TimeInterval) -> String {
        if seconds < 60 { return L("刚打开") }
        return Format.duration(seconds >= 86400 ? (seconds / 86400).rounded(.down) * 86400 : seconds)
    }
    /// 写在画面上是多大：和 Format 取整的规矩一样，是 0 就写灰的 0
    static func shown(_ v: Double, _ rank: Rank) -> Double {
        func to(_ step: Double) -> Double { (v / step).rounded() * step }
        switch rank {
        case .cpu, .gpu: return v < 0.05 ? (v > 0 ? 0.01 : 0) : to(v < 10 ? 0.1 : 1)
        case .power: return to(v < 10 ? 0.1 : 1)
        case .memory: return to(v < 1_073_741_824 ? 1_048_576 : 107_374_182.4)
        case .net: return to(v < 1e6 ? 1e3 : 1e5)
        case .io: return to(v < 1e6 ? 1e3 : v < 1e7 ? 1e5 : v < 1e9 ? 1e6 : 1e8)
        }
    }

    /// 搜名字，也认软件包的文件名（界面上写中文名、文件是英文名的很多）和进程号。进程号要对上三位才算，不然打个 1 出来一大片
    static func matches(_ p: Proc, _ q: String) -> Bool { isCalled(p.name, p.path, q) || String(p.id) == q || q.count > 2 && String(p.id).hasPrefix(q) }
    /// 占着端口的：认名字、它属于的软件、端口号。进程号不认，会和端口号混在一起
    static func matches(_ l: Line, _ q: String) -> Bool { isCalled(l.proc.name, l.proc.path, q) || l.owner.map { isCalled($0.name, $0.path, q) } ?? false || l.ports.contains { isHit($0, q) } }
    /// 端口从头几位对起，打到 51 就剩下 5173、5174 这些。从网址里抄来的 localhost:5173 也认
    private static func isHit(_ p: Port, _ q: String) -> Bool { q.split(separator: ":").last.map { String(p.number).hasPrefix($0) } ?? false }
    private static func isCalled(_ name: String, _ path: String?, _ q: String) -> Bool {
        if name.localizedStandardContains(q) { return true }
        guard let file = path?.split(separator: "/").last else { return false }
        return (file.hasSuffix(".app") ? file.dropLast(4) : file).localizedStandardContains(q)
    }

    // MARK: 摆

    private mutating func place() {
        var y: CGFloat = 0; most = 0
        for i in lines.indices {
            lines[i].y = y; y += lines[i].height
            if !lines[i].isChild, lines[i].isAlive, let v = value(lines[i].proc, choice.by) { most = max(most, v) }
        }
        height = y
    }
    /// 这个高度上是第几行
    func index(at y: CGFloat) -> Int? {
        let i = lines.border { $0.y > y } - 1
        return i >= 0 && y < lines[i].y + lines[i].height ? i : nil
    }
    /// 露在这一段里的几行
    func indices(from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
        let a = lines.border { $0.y + $0.height > top }, b = lines.border { $0.y >= bottom }
        return a..<max(a, b)
    }
}

/// 名字谁先谁后，照系统的排法（中文按拼音）。比一次要一两微秒，几百行刷新一次要比几千次，所以记下来，没见过的名字才比
nonisolated struct NameOrder {
    private var names: [String] = [], place: [String: Int] = [:]
    var count: Int { names.count }
    subscript(_ name: String) -> Int { place[name] ?? 0 }

    mutating func learn(_ list: [Proc]) {
        var new: Set<String> = []; for p in list where place[p.name] == nil { new.insert(p.name) }
        guard !new.isEmpty else { return }
        for n in new { names.insert(n, at: names.border { n.localizedStandardCompare($0) == .orderedAscending }) }
        place = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, $0) })
    }
}

private nonisolated extension Array {
    /// 前面的都不满足、后面的都满足，找第一个满足的
    func border(_ after: (Element) -> Bool) -> Int {
        var lo = 0, hi = count
        while lo < hi { let mid = (lo + hi) / 2; if after(self[mid]) { hi = mid } else { lo = mid + 1 } }
        return lo
    }
}
