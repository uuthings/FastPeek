import AppKit
import Core
import Kit

/// 细项的入口：面板里点了哪一样，就给哪一张。底色、圆角、换页的动画、给多高，都由面板管。
/// help 不给也能用，只是少几样要外面帮忙的。
public func detailPage(_ topic: Topic, feed: Feed, ink: Ink, act: PanelActions, help: DetailHelp = DetailHelp()) -> PanelPage {
    let s = Setup(feed: feed, ink: ink, act: act, help: help)
    let page: DetailPage = switch topic {
    case .cpu: CPUPage(s)
    case .gpu: GPUPage(s)
    case .temperature: HeatPage(s)
    case .memory: MemoryPage(s)
    case .disk: DiskPage(s)
    case .network: NetworkPage(s)
    case .battery: BatteryPage(s)
    }
    page.begin(); return page
}

/// 要外面帮忙的几件事，和 `Snapshot` 里还没有的几样数。哪样没接，画面上就没有哪样，不会点了没反应。
public struct DetailHelp {
    public enum Permission: Sendable {
        /// Wi‑Fi 名称要“定位”，到路由器的延迟要“本地网络”
        case location, localNetwork
    }
    /// 一段时间里用了多少流量，从哪天算起
    public struct Traffic: Sendable {
        public var since: Date, down: Double, up: Double
        public init(since: Date, down: Double, up: Double) { self.since = since; self.down = down; self.up = up }
    }
    /// 断过一次网。还没好时 end 是 nil
    public struct Outage: Sendable {
        public var start: Date, end: Date?
        public init(start: Date, end: Date?) { self.start = start; self.end = end }
    }

    /// 查公网地址和国家：用户点了才叫，查不到给 nil
    public var findAddress: (() async -> (address: String, country: String?)?)?
    /// 去要一项权限，用户点了才叫
    public var ask: ((Permission) -> Void)?
    /// 从设置里挑的那天加到现在的流量。那天就是今天、或者还没记到时给 nil，只写今天的一行
    public var traffic: (() -> Traffic?)?
    /// 断网记录，最近的在前
    public var outages: (() -> [Outage])?

    /// 点一下复制
    public var copy: (String) -> Void = { NSPasteboard.general.clearContents(); NSPasteboard.general.setString($0, forType: .string) }

    /// 占用最高的列几个
    public var rows = 8
    /// 风扇写成最高转速的百分之几
    public var fanPercent = false
    /// 名单里的 CPU 按单个核算（一个核满了是 100%）时有几个核，按整台电脑算是 1
    public var cores = 1
    /// 这几样读数今天到现在的最高，和“今天的曲线”同一个起点。一分钟问一次，只有开着“全部传感器”那一块才问
    public var highs: (([Metric]) -> [Metric: Double])?
    /// 设置里关掉的几类。别的细项里借它们的那几格跟着不见，不然会写成“读不到”，像是坏了
    public var off: Set<Topic> = []
    public init() {}
}

/// 造一张细项要用到的东西
struct Setup {
    let feed: Feed, ink: Ink, act: PanelActions, help: DetailHelp
    /// 内存、磁盘两张的图例用同一套列
    var legend: Rows.Slots { .legend((Parts.memory(feed) + Parts.disk(feed)).map(\.name)) }
}
