import Foundation

/// 界面从这里取数。采集每秒往里送一次；预览和测试送的是示例数据。界面不管数从哪来。
@MainActor public final class Feed {
    public enum Event: Sendable {
        /// 每秒一次：now 和 trail 换了
        case tick
        /// 进程读完一遍：procs 换了
        case procs
        /// 查到了新版，或者点了“以后再说”：fresh 换了
        case fresh
        /// 没有新的数，只是钟走了：没在读数时每分钟一次，真有地方写着秒时每个整秒一次
        case clock
    }
    /// 画面用到了哪几样。常驻程序不管画面开没开，都照慢的节奏读全部，因为图标、岛和历史要用；
    /// 这里写的是要读得更勤，或者平时根本不读的。大窗口程序只读这里写了的，一样都没写就什么也不读。
    public enum Need: Hashable, Sendable {
        /// CPU、内存、GPU、网速、读写：每秒
        case basics
        /// 传感器、风扇、频率、功耗：平时 3 秒一次，要了就每秒
        case sensors
        /// 进程：平时 5 秒一次、不管系统进程；要了就 2 秒一次，系统进程也读，那要启动 ps
        case procs
        /// 系统进程的内存也要准：要启动 top，一次约 0.9 秒，只有进程表要
        case systemMemory
        /// 屏幕每秒换了多少帧
        case frameRate
        /// 延迟、抖动、丢包
        case ping
        /// 画面上的钟写到秒：不用读什么，开了“显示秒”就对着每个整秒拨
        case seconds
    }

    public var machine: Machine
    public private(set) var now = Snapshot()
    /// 现在几点，写时间的地方用它。平时就是读到数的那一刻；没在读数时（暂停了，或者大窗口停在不用数的页），由采集每分钟拨一次；
    /// 真有地方写着秒，就由采集对着每个整秒拨
    public var clock: Date { turned ?? now.time }
    private var turned: Date?
    public private(set) var trail = Trail()
    public private(set) var procs = Procs()
    /// 今天的曲线：用到时才去历史里取，一分钟内再用就用上次的
    public var day: Day {
        if let today, let loadDay, now.time.timeIntervalSince(today.end) >= 60 || now.time < today.start { let d = loadDay(); self.today = d; return d }
        if let today { return today }
        let d = loadDay?() ?? Day(start: now.time, end: now.time); today = d; return d
    }
    /// 去哪取今天的曲线。常驻程序接到历史库上
    public var loadDay: (() -> Day)?
    private var today: Day?
    /// 面板收起后不留着
    public func forgetDay() { if loadDay != nil { today = nil } }
    /// 叫它退了的软件，先不显示。几秒后还在，就是没退掉（多半在问要不要保存），放回名单里
    public var gone: Set<Int32> { Set(quits.keys) }
    private var quits: [Int32: Date] = [:]
    static let patience: TimeInterval = 6

    /// 谁要了什么。采集看它决定多读哪几样
    public private(set) var needs: Set<Need> = []
    /// 要的变了，或者黑屏了、亮回来了
    public var onNeeds: ((Set<Need>) -> Void)?
    private var wanted: [ObjectIdentifier: Set<Need>] = [:]
    private var watchers: [(owner: () -> AnyObject?, event: Event, inDark: Bool, run: () -> Void)] = []

    /// 黑屏或锁屏了：画面都不用更新，数照样进来，记历史的照叫。亮回来时补画一次
    public var dark = false {
        didSet { guard dark != oldValue else { return }; onNeeds?(needs); if !dark { fire(.tick, missed: true); fire(.procs, missed: true) } }
    }

    /// 查到的新版，要提一句的。点了“以后再说”、已经在下了，就是 nil。常驻程序写；小箭头画在哪看 Settings.nudge
    public var fresh: UpdateState.Found? { didSet { if fresh != oldValue { fire(.fresh) } } }

    public init(machine: Machine = Machine()) { self.machine = machine }

    // MARK: 采集往里送
    public func push(_ new: Snapshot) {
        var s = new; s.follow(now); now = s
        // 整秒刚拨过，早一点读的这份才送到：钟不往回走。早出一大截的，是有人把电脑的时间往回调了，跟过去
        if let turned, !(0..<5).contains(turned.timeIntervalSince(s.time)) { self.turned = nil }
        trail.push(s, Trail.kept); fire(.tick)
    }
    /// 只拨钟，别的数停在原处
    public func turn(to t: Date) { turned = t; fire(.clock) }
    public func push(_ p: Procs) {
        procs = p; quits = quits.filter { id, at in p.time.timeIntervalSince(at) < Self.patience && p.all.contains { $0.id == id } }; fire(.procs)
    }
    /// 一次换掉全部：示例数据用
    public func load(_ s: Snapshot, trail t: Trail, procs p: Procs, day d: Day) {
        now = s; turned = nil; trail = t; procs = p; today = d; quits = [:]
        fire(.tick); fire(.procs)
    }

    // MARK: 界面从里取
    /// 占得最多的几个，去掉刚退出的
    public func top(_ rank: Rank, _ n: Int) -> [Proc] { Array(procs.top(rank, n + gone.count).filter { !gone.contains($0.id) }.prefix(n)) }
    /// 点了退出，马上从名单里拿掉
    public func quitting(_ id: Int32, at now: Date = Date()) { quits[id] = now; fire(.procs) }

    /// owner 没了就自动不再叫。黑屏时也要叫的（记历史）写 inDark
    public func on(_ event: Event, _ owner: AnyObject, inDark: Bool = false, _ run: @escaping () -> Void) {
        watchers.removeAll { $0.owner() == nil }
        watchers.append((owner: { [weak owner] in owner }, event: event, inDark: inDark, run: run))
    }
    /// 画面打开时说要什么，关掉时给空的
    public func need(_ list: Set<Need>, for owner: AnyObject) {
        wanted[ObjectIdentifier(owner)] = list.isEmpty ? nil : list
        let all = wanted.values.reduce(into: Set<Need>()) { $0.formUnion($1) }
        if all != needs { needs = all; onNeeds?(all) }
    }

    /// missed：只叫黑屏时漏掉的那些
    private func fire(_ e: Event, missed: Bool = false) {
        for w in watchers where w.event == e && w.owner() != nil && (missed ? !w.inDark : w.inDark || !dark) { w.run() }
    }
}
