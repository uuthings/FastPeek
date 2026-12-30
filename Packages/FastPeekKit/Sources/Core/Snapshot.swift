import Foundation

// 某一刻的全部读数。采集填它，界面读它，历史存它。
//
// 规矩：
// - 读不到就是 nil，不写 0。画面上写“读不到”或“—”，由界面决定。
// - 这台机器没有的部件用空数组，或者整块是 nil（没有电池的台式机、没有风扇的 MacBook Air）。
// - 单位只用一种：字节、字节每秒、摄氏度、瓦、兆赫、0 到 100 的百分比。换算和取整都留给 Format。

public struct Snapshot: Sendable {
    public var time = Date()
    public var cpu = CPU()
    public var gpu = GPU()
    public var ane = ANE()
    public var memory = Memory()
    public var disk = Disk()
    public var network = Network()
    public var battery: Battery?
    public var power = Power()
    public var fans: [Fan] = []
    public var sensors: [Sensor] = []
    public var accessories: [Accessory] = []
    /// 上一份里各样是第几级，见 Level.swift
    public internal(set) var before = Levels()

    public init() {}
}

public struct CPU: Sendable {
    public enum Kind: Int, Sendable { case efficiency, performance, superb }
    public struct Core: Sendable {
        public var kind: Kind
        public var use: Double?
        /// 核闲着时系统给的是 5° 左右的假值，这时是 nil
        public var temperature: Double?
        public init(kind: Kind, use: Double? = nil, temperature: Double? = nil) { self.kind = kind; self.use = use; self.temperature = temperature }
    }
    public var user: Double?
    public var system: Double?
    public var cores: [Core] = []
    public var temperature: Double?
    public var efficiencyMHz: Double?
    public var performanceMHz: Double?
    public var superMHz: Double?
    /// 估算：整块芯片减去 GPU
    public var watts: Double?
    /// 1、5、15 分钟的负载
    public var load: [Double] = []
    public var bootTime: Date?
    /// 系统因为过热在降速。nil 是问不到
    public var throttled: Bool?

    public init() {}
    public var use: Double? { user.flatMap { u in system.map { u + $0 } } }
}

public struct GPU: Sendable {
    public var use: Double?
    public var renderer: Double?
    public var tiler: Double?
    public var temperature: Double?
    public var mhz: Double?
    public var maxMHz: Double?
    public var watts: Double?
    public var memory: Double?
    /// 屏幕每秒换了多少帧，几块屏取最多的那块
    public var framesPerSecond: Double?
    public init() {}
}

public struct ANE: Sendable {
    public var use: Double?
    public var read: Double?
    public var write: Double?
    public init() {}
}

public struct Memory: Sendable {
    public enum Pressure: Int, Sendable { case normal, warn, critical }
    public var total: Double = 0
    /// 已用比例，0 到 100
    public var use: Double?
    public var app: Double?
    public var wired: Double?
    public var compressed: Double?
    public var cache: Double?
    public var pressure: Pressure?
    public var swap: Double?
    /// 读写速度，读加写
    public var speed: Double?
    public init() {}
    public var used: Double? { use.map { $0 / 100 * total } }
}

public struct Disk: Sendable {
    public struct Volume: Sendable, Identifiable {
        public var id: String { path }
        public var name: String
        public var path: String
        public var total: Double
        public var free: Double
        public var purgeable: Double
        public var isInternal: Bool
        public var isEjectable: Bool
        public var fileSystem: String?
        /// 连接方式，例如 USB、Thunderbolt、Apple Fabric
        public var link: String?
        public var model: String?
        public var read: Double?
        public var write: Double?
        /// 它那块盘的健康。不给看的（多半是 USB 硬盘盒）是空的
        public var health: Health?
        public init(name: String, path: String, total: Double, free: Double, purgeable: Double = 0, isInternal: Bool = true, isEjectable: Bool = false) {
            self.name = name; self.path = path; self.total = total; self.free = free; self.purgeable = purgeable; self.isInternal = isInternal; self.isEjectable = isEjectable
        }
    }
    public struct Health: Sendable {
        /// 已经用掉的寿命，0 到 100
        public var lifeUsed: Double?
        public var spare: Double?
        public var temperature: Double?
        public var written: Double?
        public var read: Double?
        public var powerOnHours: Double?
        public var unsafeShutdowns: Int?
        public var errors: Int?
        public init() {}
    }
    /// 第一个是系统盘，后面是外接的
    public var volumes: [Volume] = []
    /// 设置里选了外面放哪块，写卷在哪。空的，或者那块没插着，就放系统盘
    public var chosen: String?
    /// 外面放的那块的读写速度
    public var read: Double?
    public var write: Double?
    /// 它开机以来累计的
    public var totalRead: Double?
    public var totalWritten: Double?
    /// 一直是系统盘的。外接盘的在各自的卷里
    public var health: Health?
    public init() {}
    /// 外面放的那块
    public var main: Volume? { volumes.first { $0.path == chosen } ?? system }
    /// 不管外面放哪块，讲这台电脑自己的地方都用它
    public var system: Volume? { volumes.first }
}

public struct Network: Sendable {
    public enum Kind: Sendable { case wifi, ethernet, other }
    public struct WiFi: Sendable {
        /// 要“定位”权限，没给就是 nil
        public var name: String?
        /// 例如 Wi‑Fi 6
        public var standard: String?
        /// 例如 5 GHz
        public var band: String?
        public var channel: Int?
        public var signal: Double?
        public var noise: Double?
        /// 连接速率，Mbps
        public var rate: Double?
        public init() {}
    }
    public var down: Double?
    public var up: Double?
    public var kind: Kind?
    /// 网卡，例如 en0
    public var interface: String?
    public var address: String?
    public var hardwareAddress: String?
    public var router: String?
    public var dns: [String] = []
    public var wifi: WiFi?
    /// 延迟、抖动，毫秒
    public var ping: Double?
    public var jitter: Double?
    /// 丢包，0 到 100
    public var loss: Double?
    /// 到路由器的延迟，要“本地网络”权限
    public var routerPing: Double?
    public var isOnline: Bool?
    /// 用户点了才查
    public var publicAddress: String?
    public var country: String?
    public init() {}
}

public struct Battery: Sendable {
    public enum State: Sendable { case charging, plugged, unplugged }
    public var percent: Double
    public var state: State
    /// 还能用多久，或者多久充满，分钟。系统还没算出来是 nil
    public var minutes: Double?
    public var health: Double?
    public var cycles: Int?
    /// 现在能充到多少、出厂设计多少，mAh
    public var capacity: Double?
    public var designCapacity: Double?
    public var temperature: Double?
    public var volts: Double?
    /// 正数是在充，负数是在放
    public var amps: Double?
    public var adapterWatts: Double?
    public init(percent: Double, state: State, minutes: Double? = nil) { self.percent = percent; self.state = state; self.minutes = minutes }
    public var watts: Double? { volts.flatMap { v in amps.map { v * $0 } } }
}

public struct Power: Sendable {
    /// 整机现在用多少
    public var system: Double?
    /// 从充电器进来多少
    public var input: Double?
    public init() {}
}

public struct Fan: Sendable {
    public var name: String
    /// 0 就是真的停着
    public var rpm: Double?
    public var target: Double?
    public var min: Double?
    public var max: Double?
    public init(name: String, rpm: Double?, max: Double?) { self.name = name; self.rpm = rpm; self.max = max }
}

public struct Sensor: Sendable, Identifiable {
    public enum Kind: Sendable { case temperature, voltage, current, power }
    /// SMC 编号，例如 Tp01
    public var id: String
    public var kind: Kind
    /// 对照表里的名字
    public var name: String
    public var value: Double?
    public init(id: String, kind: Kind, name: String, value: Double?) { self.id = id; self.kind = kind; self.name = name; self.value = value }
}

/// 键盘、鼠标、触控板、耳机
public struct Accessory: Sendable, Identifiable {
    public var id: String
    public var name: String
    public var percent: Double
    public init(id: String, name: String, percent: Double) { self.id = id; self.name = name; self.percent = percent }
}

/// 这台电脑，启动时读一次
public struct Machine: Sendable {
    public var model = ""          // MacBook Pro 16
    public var identifier = ""     // Mac14,6
    public var chip = ""           // M2 Max
    public var efficiencyCores = 0
    public var performanceCores = 0
    public var superCores = 0
    public var gpuCores = 0
    public var memory: Double = 0
    public var system = ""         // 27.0
    /// 有没有电池。“电池”模块关着、还没读到第一份数时，读数里也是空的，不能拿那个当没有
    public var hasBattery = true
    /// 系统从第 0 号起，每个核是哪一种
    public var kinds: [CPU.Kind] = []
    public init() {}
    public var cores: Int { efficiencyCores + performanceCores + superCores }
    /// 没在读占用的时候，照它摆每个核。先后要听系统的：两块芯片拼的 Ultra，两种核可能一段隔一段。系统没说，才按能效、性能、超级来
    public var layout: [CPU.Kind] { kinds.isEmpty ? [(CPU.Kind.efficiency, efficiencyCores), (.performance, performanceCores), (.superb, superCores)].flatMap { repeatElement($0, count: $1) } : kinds }
}
