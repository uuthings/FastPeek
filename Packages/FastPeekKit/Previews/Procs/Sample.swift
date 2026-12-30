import Core
import Foundation

/// 和定稿一样多、一样大、一样先后的一份名单，好并排比；详情里那几样也照它的算法编。系统的几个换了名字
struct Sample {
    enum State: String { case idle, busy, low }
    private(set) var list = Procs(), ports: [Core.Port] = [], details: [Int32: ProcDetail] = [:]

    private static let day = 1440.0
    private static let apps: [String: (id: Int32, minutes: Double)] = ["WindowServer": (388, 6 * day), "Safari": (1204, 6 * day), "Music": (5127, 2 * day), "Finder": (611, 6 * day), "Mail": (1198, 6 * day), "Photos": (8842, 300), "Notes": (6310, day), "Calendar": (1201, 3 * day), "Xcode": (9051, 180), "Final Cut Pro": (9377, 60)]
    /// 名字、进程号、平时和干重活时的 CPU、内存（GB）
    private static let services: [(String, Int32, (Double, Double), (Double, Double))] = [("mds_demo", 402, (0.3, 0.6), (0.4, 0.3)), ("audio_demo", 415, (0.2, 0.2), (0.1, 0.1)), ("blue_demo", 367, (0.1, 0.1), (0.1, 0.1)), ("Search Demo", 640, (0.1, 0.2), (0.3, 0.3)), ("Demo Dock", 609, (0.1, 0.1), (0.2, 0.2)), ("launch_demo", 1, (0.1, 0.1), (0.1, 0.1))]
    /// 名字，CPU、内存占软件的几成，进程号
    private static let kids: [String: [(String, Double, Double, Int32)]] = ["Safari": [("网页：视频", 0.55, 0.42, 1388), ("网页：文档", 0.2, 0.3, 1391), ("Safari 自己", 0.25, 0.28, 1204)], "Xcode": [("swift-frontend", 0.78, 0.55, 9120), ("Xcode 自己", 0.22, 0.45, 9051)]]
    private static let seats: [State: [(Int32, [Int], Set<Int>)]] = [.idle: [(5127, [3689], [3689]), (1391, [9229], []), (1198, [49167], []), (8842, [49210], [])], .busy: [(9051, [3000, 3001, 5173, 8080, 8081, 9000, 9230], [3000]), (5127, [3689], [3689]), (9120, [8080], []), (1391, [9229], []), (8842, [49210], []), (9377, [49211], [])]]

    /// 不到 1 GB 的，稿子里写成几百 MB 整
    private static func bytes(_ gigabytes: Double) -> Double { gigabytes < 1 ? (gigabytes * 1000).rounded() * 1_048_576 : gigabytes * 1_073_741_824 }
    /// base 是示例数据里的那几个软件
    init(_ s: State, _ base: Procs) {
        let isBusy = s == .busy; list.time = base.time
        for p in base.all {
            var p = p; let a = Self.apps[p.name]!; p.id = a.id; p.memory = p.memory.map { Self.bytes($0 / 1_073_741_824) }; p.started = base.time - a.minutes * 60; if p.isSystem { p.path = "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer" }; p.path = p.path ?? "/Applications/\(p.name).app"; list.all.append(p)
        }
        // “系统”是 0 号：总占用减掉列出来的，剩下的都算在它头上
        let rest: (Double, Double, Double) = switch s { case .idle: (1, 11.7, 0.3); case .busy: (2.2, 3.7, 0.2); case .low: (1.4, 4.6, 0.4) }
        for (name, id, cpu, memory) in Self.services.map({ ($0.0, $0.1, isBusy ? $0.2.1 : $0.2.0, isBusy ? $0.3.1 : $0.3.0) }) + [("系统", 0, rest.0, rest.1)] {
            var p = Proc(id: id, name: name); p.isSystem = true; p.cpu = cpu; p.memory = Self.bytes(memory); p.gpu = id == 0 ? rest.2 : 0; p.started = base.time - 6 * Self.day * 60; p.path = id == 0 ? nil : "/usr/libexec/\(name)"; list.all.append(p)
        }
        // 系统进程的网速，稿子写 0，真的读不到
        for i in list.all.indices where list.all[i].isSystem { list.all[i].net = nil }
        for i in list.all.indices {
            let app = list.all[i]
            list.all[i].children = (Self.kids[app.name] ?? []).map { k in
                var c = app; c.id = k.3; c.name = k.0; if k.3 != app.id { c.path = app.path.map { $0 + "/Contents/MacOS/helper" } }; c.cpu = app.cpu.map { $0 * k.1 }; c.gpu = app.gpu.map { $0 * k.1 }; c.memory = app.memory.map { m in Self.bytes((m * k.2 / 1_073_741_824 * 1000).rounded() / 1000) }; c.read = app.read.map { $0 * k.1 }; c.write = app.write.map { $0 * k.1 }; c.net = app.net.map { $0 * k.1 }; c.watts = app.watts.map { $0 * k.1 }; return c
            }
            add(app, 1, nil); for (k, c) in zip(Self.kids[app.name] ?? [], list.all[i].children) where c.id != app.id { add(c, k.1, app.name) }
        }
        // 一共用掉多少 CPU、几个线程，名单里就带着
        for i in list.all.indices { fill(&list.all[i]); for k in list.all[i].children.indices { fill(&list.all[i].children[k]) } }
        list.count = 741 + (isBusy ? 8 : 0)
        ports = (Self.seats[s] ?? Self.seats[.idle]!).flatMap { id, all, open in all.map { Core.Port(number: $0, pid: id, isOpen: open.contains($0)) } }.sorted { ($0.number, $0.pid) < ($1.number, $1.pid) }
        for (id, all, _) in Self.seats[s] ?? Self.seats[.idle]! { details[id]?.ports = all }
    }
    nonisolated private static func luck(_ n: Double) -> Double { let x = sin(n * 127.1 + 311.7) * 43758.5453; return x - floor(x) }
    private func fill(_ p: inout Proc) { let k = 0.7 + Self.luck(Double(p.id)) * 0.5; p.seconds = p.id == 0 ? nil : list.time.timeIntervalSince(p.started ?? list.time) * (p.cpu ?? 0) / 100 * 12 * 0.4 * k; if p.isSystem { p.threads = Int((8 + Self.luck(Double(p.id) + 7) * 30 + (p.cpu ?? 0) * 2).rounded()) } }
    private mutating func add(_ p: Proc, _ share: Double, _ app: String?) {
        let id = Double(p.id), up = list.time.timeIntervalSince(p.started ?? list.time) / 60, k = 0.7 + Self.luck(id) * 0.5, read = p.read.map { $0 / share }, write = p.write.map { $0 / share }
        var d = ProcDetail(); d.peak = p.isSystem || Self.kids[p.name] != nil ? nil : p.memory.map { $0 * (1.15 + Self.luck(id + 3) * 0.3) }
        if let read, let write { d.read = max(read, write * 0.35) * up * 6 * k; d.written = write * up * 5 * k; d.threads = Int((8 + Self.luck(id + 7) * 30 + (p.cpu ?? 0) / share * 2).rounded()) } else { d.threads = Int((8 + Self.luck(id + 7) * 30 + (p.cpu ?? 0) * 2).rounded()) }
        d.opener = p.id == 1 ? .kernel : app.map { .app($0) } ?? .system; d.user = p.isSystem ? .system : .me; details[p.id] = d
    }
    /// 前一分钟：每个的 CPU 各抖各的
    func minute() -> [Procs] {
        (0..<30).map { i in
            var l = list; l.time = list.time - Double(60 - i * 2)
            func shake(_ p: inout Proc) { p.cpu = p.cpu.map { $0 * (0.75 + 0.5 * Self.luck(Double(p.id) + Double(i) * 2)) } }
            for k in l.all.indices { shake(&l.all[k]); for c in l.all[k].children.indices { shake(&l.all[k].children[c]) } }
            return l
        }
    }
}
