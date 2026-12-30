import AppKit
import Probe

/// 一遍进程的原始数，都是从 Probe 直接拿来的
struct ProcRaw {
    /// 醒着的秒数
    var time = 0.0
    var list: [probe_process] = []
    /// 自己的进程才有
    var used: [Int32: probe_process_usage] = [:]
    /// ps 给的：每个进程累计用了几秒 CPU，系统进程靠它。没启动 ps 是 nil
    var seconds: [Int32: Double]?
    /// top 给的：系统进程的内存和几个线程，内核是 0 号
    var top: [Int32: probe_top_value] = [:]
    var ticks: [probe_core_ticks] = []
    var gpu: [probe_gpu_client] = []
    /// 从上一遍到这一遍，GPU 平均忙百分之多少
    var gpuBusy: Double?
    /// 每个进程收发了多少字节，是多少秒里的。上一遍没读成，这里就是两遍加起来的
    var traffic: Traffic.Took?
}

/// 两遍相减，算出谁占了多少，再把同一个软件的几个进程合成一个。
/// 各家加起来等于总占用：不给密码看不到的、一闪就没的，剩下多少都写成“系统”
struct ProcReader {
    static let me = getuid()

    /// 路径、名字、归哪个软件。一个进程只查一次。short 是系统记的短名字：它变了，是这个进程换成了别的程序
    /// （启动脚本准备好以后 exec 成真正的那个），要重新查
    private struct Known { let started: Double, short: String, path: String?, name: String, app: App }
    /// 这一遍的累计数，下一遍要减
    private struct Mark { let started: Double, parent: Int32, use: probe_process_usage }
    private var known: [Int32: Known] = [:], apps: [String: App] = [:]
    private var marks: [Int32: Mark] = [:], clients: [UInt64: Double] = [:], ticks: [probe_core_ticks] = []
    private var time = 0.0, sawSystem = false
    /// 系统登记的软件：显示的名字和编号
    typealias Listed = (name: String?, bundleID: String?)
    private let pathOf: (Int32) -> String?, ownerOf: (Int32) -> Int32, listed: (Int32) -> Listed?
    /// 我们自己在哪个软件包里；在命令行里跑的，就是那个文件
    private let ours: String?

    /// 查路径、查替谁干活、查是不是登记过的软件、自己的进程号，测试时换成假的
    init(path: @escaping (Int32) -> String? = Self.path, owner: @escaping (Int32) -> Int32 = probe_process_owner, listed: @escaping (Int32) -> Listed? = Self.listed, own: Int32 = getpid()) {
        pathOf = path; ownerOf = owner; self.listed = listed; ours = path(own).map { Self.app(in: $0) ?? $0 }
    }

    static func path(_ pid: Int32) -> String? {
        var s = [CChar](repeating: 0, count: 4096)
        return probe_process_path(pid, &s, 4096) ? text(chars: s) : nil
    }
    static func listed(_ pid: Int32) -> Listed? { NSRunningApplication(processIdentifier: pid).map { ($0.localizedName, $0.bundleIdentifier) } }

    /// 第一遍只记下起点，返回 nil
    mutating func digest(_ raw: ProcRaw) -> Procs? {
        let old = self
        marks = [:]; marks.reserveCapacity(raw.list.count); known = [:]; known.reserveCapacity(old.known.count)
        time = raw.time; ticks = raw.ticks; sawSystem = raw.seconds != nil
        clients = Dictionary(raw.gpu.map { ($0.id, $0.seconds) }) { a, _ in a }
        for p in raw.list {
            // 系统进程只知道 CPU，别的都是 NAN，后面怎么减还是 NAN
            guard let use = raw.used[p.pid] ?? raw.seconds?[p.pid].map({ probe_process_usage(cpu: $0, children: 0, memory: raw.top[p.pid]?.memory ?? .nan, read: .nan, written: .nan, energy: .nan) }) else { continue }
            marks[p.pid] = Mark(started: p.started, parent: p.parent, use: use)
        }
        guard old.time > 0, time > old.time else { return nil }
        let span = time - old.time, whole = span * Double(max(1, ticks.count)), busy = Self.busy(old.ticks, ticks)

        let extra = late(old, room: busy.map { $0 * whole })
        // 客户关了再开是新的编号，新编号的全算这段时间里的
        var gpu: [Int32: Double] = [:], gpuAll = 0.0; let hasGPU = !old.clients.isEmpty && !clients.isEmpty
        if hasGPU { for c in raw.gpu { let d = max(0, c.seconds - (old.clients[c.id] ?? 0)) / span * 100; gpu[c.pid, default: 0] += d; gpuAll += d } }

        var groups: [(app: App, procs: [Proc])] = [], place: [ObjectIdentifier: Int] = [:], shown = (cpu: 0.0, gpu: 0.0)
        for p in raw.list {
            guard let m = marks[p.pid] else { continue }
            let isMine = p.user == Self.me, was = old.marks[p.pid].flatMap { $0.started == m.started ? $0.use : nil }
            // 上一遍没启动 ps，系统进程就没有可减的，下一遍再列
            if was == nil && !isMine && !old.sawSystem { continue }
            let k = look(p, old), u = m.use
            func per(_ new: Double, _ before: Double?) -> Double? { (max(0, new - (before ?? 0)) / span).real }
            var x = Proc(id: p.pid, name: k.name); x.path = k.path; x.started = Date(timeIntervalSince1970: p.started); x.isSystem = !isMine || k.app.isSystem
            x.cpu = (max(0, u.cpu - (was?.cpu ?? 0)) + (extra[p.pid] ?? 0)) / whole * 100
            if hasGPU { x.gpu = gpu[p.pid] ?? 0 }
            x.memory = u.memory.real; x.seconds = u.cpu; if !isMine { x.threads = raw.top[p.pid].map { Int($0.threads) } }
            if u.read.isFinite { x.read = per(u.read, was?.read); x.write = per(u.written, was?.written); x.watts = per(u.energy, was?.energy); x.net = raw.traffic.map { ($0.bytes[p.pid] ?? 0) / $0.seconds } }
            shown.cpu += x.cpu ?? 0; shown.gpu += x.gpu ?? 0
            let i = place[ObjectIdentifier(k.app)] ?? groups.count
            if i == groups.count { place[ObjectIdentifier(k.app)] = i; groups.append((k.app, [])) }
            groups[i].procs.append(x)
        }

        var out = Procs(); out.count = raw.list.count; out.all = groups.map { merge($0.app, $0.procs) }
        var rest = Proc(id: 0, name: L("系统")); rest.isSystem = true; rest.memory = raw.top[0]?.memory
        rest.cpu = busy.map { max(0, $0 * 100 - shown.cpu) }
        // 内核跟着开机，和 1 号进程同时起来
        rest.started = raw.list.first { $0.pid == 1 }.map { Date(timeIntervalSince1970: $0.started) }
        if hasGPU { rest.gpu = max(0, (raw.gpuBusy ?? gpuAll) - shown.gpu) }
        out.all.append(rest)
        // 退掉的软件不留着。都在用的话这两个数一样，不用整理
        if apps.count > groups.count { let inUse = Set(groups.map { ObjectIdentifier($0.app) }); apps = apps.filter { inUse.contains(ObjectIdentifier($0.value)) } }
        return out
    }

    /// 全部核里忙着的占几成
    private static func busy(_ old: [probe_core_ticks], _ new: [probe_core_ticks]) -> Double? {
        guard old.count == new.count else { return nil }
        var busy = 0.0, all = 0.0
        for (a, b) in zip(old, new) { let d = Double(b.user &- a.user) + Double(b.system &- a.system); busy += d; all += d + Double(b.idle &- a.idle) }
        return all > 0 ? busy / all : nil
    }

    /// 已经退出的子进程用了几秒 CPU，记在还活着的那个父进程头上。编译时大半的 CPU 花在活不到两秒的进程上，不补就全成了“系统”。
    /// 系统把子进程的累计加到父进程名下，那里面上一遍已经算过的要减掉。room 是总占用里最多还能分多少
    private func late(_ old: Self, room: Double?) -> [Int32: Double] {
        func isAlive(_ pid: Int32, _ m: Mark) -> Bool { marks[pid]?.started == m.started }
        var counted: [Int32: Double] = [:], direct = 0.0, extra: [Int32: Double] = [:]
        for (pid, m) in old.marks where !isAlive(pid, m) {
            var up = m.parent, steps = 0
            while steps < 64, let p = old.marks[up], !isAlive(up, p) { up = p.parent; steps += 1 }
            counted[up, default: 0] += m.use.cpu + m.use.children
        }
        for (pid, m) in marks {
            let was = old.marks[pid].flatMap { $0.started == m.started ? $0.use : nil }
            direct += max(0, m.use.cpu - (was?.cpu ?? 0))
            let d = m.use.children - (was?.children ?? 0) - (counted[pid] ?? 0); if d > 0 { extra[pid] = d }
        }
        // 开了很久的子进程要是别的用户的，退出时会一下子冒出它一辈子的 CPU，不能超过这段时间里真的忙过的
        let sum = extra.values.reduce(0, +), left = max(0, (room ?? 0) - direct)
        return sum > left ? extra.mapValues { $0 / sum * left } : extra
    }

    // MARK: 归到哪个软件

    private mutating func look(_ p: probe_process, _ old: Self) -> Known {
        let short = text(p.name); if let k = old.known[p.pid], k.started == p.started, k.short == short { known[p.pid] = k; return k }
        // 我们启动的 ps、top 花的是我们的，别单独占一行。常驻和大窗口套在同一个包里，谁启动的都一样
        let path = pathOf(p.pid), isOurs = ours != nil && p.parent > 1 && pathOf(p.parent).map { Self.app(in: $0) ?? $0 } == ours
        let home = isOurs ? ours : path.map { Self.home($0) { [ownerOf, pathOf] in pathOf(ownerOf(p.pid)) } }
        // 同一个命令行工具，自己开的和系统开的分开；软件里带的帮手不管是谁的，都算这个软件
        let key = home.map { isOurs || $0.hasSuffix(".app") || p.user == Self.me ? $0 : "\(p.user)#\($0)" } ?? "?" + short
        let app = apps[key] ?? App(home, short: short); apps[key] = app
        let k = Known(started: p.started, short: short, path: path, name: path.map(Self.fileName) ?? short, app: app)
        // 正在换程序的那一下查不到路径，下一遍再查
        if path != nil { known[p.pid] = k }
        return k
    }

    /// 最外面那个软件包。自己就是软件、只是放在别的软件里面的（Xcode 里的模拟器），算它自己：它在里面那个 Applications 文件夹里
    static func app(in path: String) -> String? {
        let from = path.range(of: "/Applications/", options: .backwards)?.lowerBound ?? path.startIndex
        return (path.range(of: ".app/", range: from..<path.endIndex) ?? path.range(of: ".app/")).map { String(path[..<$0.lowerBound]) + ".app" }
    }
    /// 归到哪：软件包，或者可执行文件自己
    static func home(_ path: String, owner: () -> String?) -> String {
        let app = app(in: path)
        // 系统自带的服务归用着它的软件，网页的内容进程就是这样
        if app == nil, path.contains(".xpc/") || path.contains(".appex/") { return owner().flatMap(Self.app) ?? path }
        // Xcode 带的编译器，在终端里用的时候不算 Xcode 的
        if let app, path.hasPrefix(app + "/Contents/Developer/") { return owner().flatMap(Self.app) == app ? app : path }
        return app ?? path
    }
    /// 有的工具把版本号当文件名（…/versions/2.1.0），那不是名字，往上一层找
    static func fileName(_ path: String) -> String {
        let parts = path.split(separator: "/")
        return String(parts.last { $0 != "versions" && !$0.allSatisfy { $0.isNumber || $0 == "." } } ?? parts.last ?? "")
    }

    /// 主程序打头，没有主程序的按先后
    private func merge(_ app: App, _ all: [Proc]) -> Proc {
        var all = all.count > 1 ? all.sorted { ($0.started!, $0.id) < ($1.started!, $1.id) } : all
        if let i = app.main(in: all, listed), i > 0 { all.insert(all.remove(at: i), at: 0) }
        var x = all[0]; x.name = app.name; x.path = app.path; x.bundleID = app.bundleID
        for p in all.dropFirst() {
            x.cpu = add(x.cpu, p.cpu); x.gpu = add(x.gpu, p.gpu); x.memory = add(x.memory, p.memory); x.read = add(x.read, p.read); x.write = add(x.write, p.write)
            x.net = add(x.net, p.net); x.watts = add(x.watts, p.watts); x.seconds = add(x.seconds, p.seconds); if let n = p.threads { x.threads = (x.threads ?? 0) + n }
        }
        x.children = all.count > 1 ? all : []
        return x
    }
    /// 有一边读不到就只算另一边
    private func add(_ a: Double?, _ b: Double?) -> Double? { a.map { $0 + (b ?? 0) } ?? b }
}

/// 一个软件；不是软件的，就是一个可执行文件
private final class App {
    /// 这几处放的是系统自己的东西，里面正经的软件（邮件、访达）除外
    private static let systemPlaces = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"]
    let path: String?, isSystem: Bool
    private(set) var name: String, bundleID: String?
    /// 主程序的进程号，找到一次就记着
    private var main: Int32?

    init(_ home: String?, short: String) {
        path = home
        let inSystem = home.map { h in Self.systemPlaces.contains { h.hasPrefix($0) } } ?? false
        guard let home, home.hasSuffix(".app") else { name = home.map(ProcReader.fileName) ?? short; isSystem = inSystem; return }
        name = String(home[home.index(after: home.lastIndex(of: "/")!)...].dropLast(4))
        // 没有窗口、没有程序坞图标的（程序坞自己、控制中心），退了系统就缺一块。
        // 只翻系统自己的软件包。别的可能放在“下载”“文稿”或外接盘里，打开里面的文件，系统会弹授权窗
        let info = inSystem ? CFBundleCopyInfoDictionaryInDirectory(URL(filePath: home) as CFURL) as? [String: Any] : nil
        func says(_ k: String) -> Bool { (info?[k] as? NSNumber)?.boolValue ?? (info?[k] as? NSString)?.boolValue ?? false }
        isSystem = says("LSUIElement") || says("LSBackgroundOnly"); bundleID = info?["CFBundleIdentifier"] as? String
    }
    /// 主程序在 all 里排第几：直接放在 Contents/MacOS 里、系统也登记成软件的；开了两份，先开的算。
    /// 有的软件把没登记的帮手也放在那里，认错了，点“退出”就退不对。
    /// 顺便问到显示的名字，它跟着系统的语言走。不用 FileManager.displayName：要多占 1.4 MB（2026-12-22 量的）
    func main(in all: [Proc], _ listed: (Int32) -> ProcReader.Listed?) -> Int? {
        guard let path, path.hasSuffix(".app") else { return nil }
        if let main, let i = all.firstIndex(where: { $0.id == main }) { return i }
        main = nil
        for (i, p) in all.enumerated() {
            // 再往里一层的，是套在里面的帮手
            guard let exe = p.path, exe.hasPrefix(path + "/Contents/MacOS/"), !exe.dropFirst(path.count + 16).contains("/"), let a = listed(p.id) else { continue }
            main = p.id; name = a.name ?? name; bundleID = a.bundleID ?? bundleID; return i
        }
        return nil
    }
}
