import Foundation

/// 一个软件，或者它下面的一个进程。CPU 和 GPU 是占整台电脑的百分比，所有软件加起来等于总占用。
/// 系统进程的读写和耗电不给管理员密码读不到，是 nil。
public struct Proc: Sendable, Identifiable {
    public var id: Int32
    public var name: String
    /// 软件包或可执行文件在哪：取图标、在访达里找到它
    public var path: String?
    public var bundleID: String?
    public var cpu: Double?
    public var gpu: Double?
    public var memory: Double?
    public var read: Double?
    public var write: Double?
    /// 收加发
    public var net: Double?
    public var watts: Double?
    /// 别的用户的、系统自己的：只能看，不给退出按钮
    public var isSystem = false
    public var started: Date?
    /// 打开到现在一共用了几秒 CPU
    public var seconds: Double?
    /// 几个线程。只有系统的进程带着，是 top 顺便给的；自己的看详情时才问，见 ProcDetail
    public var threads: Int?
    /// 同一个软件的各个进程。只有一个时是空的
    public var children: [Proc] = []

    public init(id: Int32, name: String) { self.id = id; self.name = name }

    /// 是软件，还是光一个可执行文件
    public var isApp: Bool { path?.hasSuffix(".app") == true }
    public var io: Double? { read.flatMap { r in write.map { r + $0 } } }

    public subscript(_ rank: Rank) -> Double? {
        switch rank {
        case .cpu: cpu
        case .gpu: gpu
        case .memory: memory
        case .net: net
        case .io: io
        case .power: watts
        }
    }
}

/// 按什么排“谁占得最多”
public enum Rank: Int, Sendable, CaseIterable { case power, cpu, gpu, memory, net, io }

/// 一次读到的全部软件
public struct Procs: Sendable {
    public var time = Date()
    public var all: [Proc] = []
    /// 进程总数，含没列出来的
    public var count = 0
    public init() {}

    /// 占得最多的几个。没有用到的不列
    public func top(_ rank: Rank, _ n: Int) -> [Proc] {
        Array(all.filter { ($0[rank] ?? 0) > 0 }.sorted { ($0[rank] ?? 0) > ($1[rank] ?? 0) }.prefix(n))
    }
}
