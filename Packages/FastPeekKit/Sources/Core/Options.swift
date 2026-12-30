import Foundation
import os

// 设置里各页的选项。只放“选了什么”，怎么用在各自的地方。存成 JSON 的一部分，见 Settings.swift。

/// 时间写哪儿的：主时区、电脑所在的、某座城市。城市从全部城市里挑，不必先加进世界时钟
public enum Town: Codable, Equatable, Hashable, Sendable {
    case home, here, city(City)
    /// 存成一个词，或者直接存那座城市
    public init(from d: Decoder) throws {
        let c = try d.singleValueContainer(); if let s = try? c.decode(String.self) { self = s == "here" ? .here : .home } else { self = .city(try c.decode(City.self)) }
    }
    public func encode(to e: Encoder) throws {
        var c = e.singleValueContainer(); switch self { case .home: try c.encode("home"); case .here: try c.encode("here"); case let .city(v): try c.encode(v) }
    }
    /// 现在是哪个时区。认不出来的按主时区
    public func zone(home: TimeZone = HomeZone.now, system: TimeZone = HomeZone.system) -> TimeZone {
        switch self { case .home: home; case .here: system; case let .city(c): TimeZone(identifier: c.zone) ?? home }
    }
    /// 叫什么名字，例如北京。要问系统，别每秒问
    public func name(_ s: Settings, home: TimeZone = HomeZone.now, system: TimeZone = HomeZone.system) -> String {
        if case let .city(c) = self, TimeZone(identifier: c.zone) != nil { return WorldClock.name(c) }
        return WorldClock.name(self == .here ? HomeZone.here(s, system: system) : HomeZone.city(s, home: home))
    }
}

/// 岛和球平时显示的一样
public struct Rest: Codable, Equatable, Hashable, Sendable {
    /// 先后就是界面上的先后。network 只写下载
    public enum Kind: String, Codable, Sendable, CaseIterable { case temperature, cpu, gpu, memory, disk, battery, network, time }
    /// 岛上最多放几样
    public static let most = 4
    public var kind: Kind
    /// 写哪儿的时间、写不写城市名，只有时间看这两项
    public var town = Town.home
    public var isNamed = true
    public init(_ kind: Kind, town: Town = .home, isNamed: Bool = true) { self.kind = kind; self.town = town; self.isNamed = isNamed }
    /// 没定过时先放谁
    public static let first: [Settings.Item] = [.temperature, .network, .cpu, .memory, .gpu, .battery, .disk]
    /// 没定过时自动放的 n 样：从挑中的里先放要紧的，再摆成 Kind 的先后。seen 是图标上已经写着的，跳过；全都写着就照旧
    public static func auto(_ n: Int, from items: Set<Settings.Item>, seen: Set<Settings.Item> = []) -> [Rest] {
        let left = items.subtracting(seen), from = first.contains(where: left.contains) ? left : items, on = first.filter(from.contains).prefix(n).map(\.rawValue)
        return Kind.allCases.filter { on.contains($0.rawValue) }.map { Rest($0) }
    }
    /// 收拾成能用的：同一种只留前面那个，最多四样，一样都没有的当自动
    static func tidy(_ l: [Rest]?) -> [Rest]? {
        var seen = Set<Kind>(); let all = (l ?? []).filter { seen.insert($0.kind).inserted }.prefix(most); return all.isEmpty ? nil : Array(all)
    }
}

/// 自己拼的图标里的一块：看什么、画成什么、写不写数字和名字
public struct IconPart: Codable, Equatable, Sendable {
    /// disk 是用了多少；io 是读写两个速度一起放，read、write 只放一个
    public enum Reading: String, Codable, Sendable, CaseIterable { case temperature, cpu, gpu, memory, disk, io, read, write, battery, network, power, fan, time, text }
    /// 环、每个核一根柱、一根柱、一根柱分成系统和用户两截、曲线、圆点、用了多少和剩多少、电池、电池和还能用多久、两个速度各一行、两个速度的图、两样叠成两行
    public enum Picture: String, Codable, Sendable, CaseIterable { case ring, cores, bar, split, line, dot, used, cell, left, speed, flow, two }
    public enum Tag: String, Codable, Sendable, CaseIterable { case none, word, sign }
    public var reading: Reading
    /// 空的就是不画图，只写数
    public var picture: Picture?
    public var number: Bool
    public var tag: Tag
    /// 叠成两行时，下面那行看什么
    public var second: Reading
    /// 一段文字。大括号里写读数的名字，例如 CPU {CPU}
    public var text: String
    /// 上传下载都低于这个数（KB/s）时藏起来，0 是一直显示
    public var hush: Double
    /// 写哪儿的时间、写不写城市名，只有时间看这两项
    public var town: Town, isNamed: Bool
    public init(_ reading: Reading, _ picture: Picture? = nil, number: Bool = true, tag: Tag = .none, second: Reading = .cpu, text: String = "", hush: Double = 0, town: Town = .home, isNamed: Bool = false) {
        self.reading = reading; self.picture = picture; self.number = number; self.tag = tag; self.second = second; self.text = text; self.hush = hush; self.town = town; self.isNamed = isNamed
    }
    /// 上面写着几点。写秒时钟得对着每个整秒走，不然会跳着走
    public var showsTime: Bool {
        switch reading { case .time: true; case .text: text.contains(#/[{｛]\s*(时间|time)\s*[}｝]/#.ignoresCase()); default: picture == .two && second == .time }
    }
    /// 每样读数能画成什么，照定稿“自己拼”里的顺序。空的是不画图
    public static func pictures(_ r: Reading) -> [Picture?] {
        switch r {
        case .temperature: [.ring, .line, .dot, nil, .two]
        case .cpu: [.ring, .cores, .bar, .split, .line, .dot, nil, .two]
        case .gpu: [.ring, .bar, .line, .dot, nil, .two]
        case .memory: [.ring, .bar, .line, .used, .dot, nil, .two]
        case .disk: [.ring, .bar, .used, nil]
        case .battery: [.cell, .left, .ring, nil]
        case .network, .io: [.speed, .flow]
        case .power, .read, .write: [.line, nil, .two]
        case .fan: [nil, .two]
        case .time, .text: [nil]
        }
    }
}

/// 图标变不变色：出事才变、一直和菜单栏一个颜色、按高低一直上色
public enum IconTint: String, Codable, Sendable, CaseIterable { case whenHot, never, always }

/// 累计流量从什么时候算起。只换起点，记着的不会少
public enum TrafficSince: String, Codable, Sendable, CaseIterable {
    case day, week, month, all
    /// 这一天、这一周、这个月从什么时候算起。全部是 nil
    public func start(_ now: Date, _ c: Calendar = .current) -> Date? {
        let unit: Calendar.Component? = switch self { case .day: .day; case .week: .weekOfYear; case .month: .month; case .all: nil }
        return unit.flatMap { c.dateInterval(of: $0, for: now)?.start }
    }
}
/// 公网 IP 多久查一次。查一次要连外面的网站，默认点了才查
public enum PublicIPCheck: String, Codable, Sendable, CaseIterable { case onTap, hourly, daily }
/// 延迟测到哪里
public enum PingTarget: String, Codable, Sendable, CaseIterable {
    case aliyun, cloudflare, google, custom
    /// 三家对外公开的地址
    public var address: String? { switch self { case .aliyun: "223.5.5.5"; case .cloudflare: "1.1.1.1"; case .google: "8.8.8.8"; case .custom: nil } }
    /// 没选过时测哪家：系统首选语言是中文的用阿里云，国内到 Cloudflare 常常不通；别的用 Cloudflare
    public static func usual(_ order: [String] = Locale.preferredLanguages) -> PingTarget { Tongue.pick(order) == .zh ? .aliyun : .cloudflare }
}

/// 多久读一遍
public enum Pace: String, Codable, Sendable, CaseIterable {
    case save, standard, live
    /// 秒：占用、网速、读写；温度、风扇、频率、功耗；谁在占；电池和 Wi‑Fi（插上电源不该等上十秒才看见）；延迟。前四样照着写在“刷新”页上。
    /// 都要是第一样的整数倍：按它一拍一拍地醒，凑不上的要多等到下一拍
    public var seconds: (use: Double, sensors: Double, procs: Double, status: Double, ping: Double) {
        switch self { case .save: (3, 9, 9, 15, 30); case .standard: (1, 3, 5, 5, 10); case .live: (1, 1, 2, 3, 5) }
    }
    /// 用电池时降的那一档
    public var lower: Pace { switch self { case .live: .standard; default: .save } }
}

/// 一个快捷键：键盘上第几个键，连着按哪几个修饰键
public struct HotKey: Codable, Equatable, Hashable, Sendable {
    public struct Mods: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Mods(rawValue: 1), option = Mods(rawValue: 2), shift = Mods(rawValue: 4), command = Mods(rawValue: 8)
        /// ⌃⌥⇧⌘，苹果菜单里的顺序
        public var signs: [String] { [contains(.control) ? "⌃" : nil, contains(.option) ? "⌥" : nil, contains(.shift) ? "⇧" : nil, contains(.command) ? "⌘" : nil].compactMap { $0 } }
    }
    public var code: Int
    public var mods: Mods
    /// 录的时候键盘上写的是什么，只用来显示
    public var name: String
    public init(_ code: Int, _ mods: Mods, _ name: String) { self.code = code; self.mods = mods; self.name = name }
    /// 空格键照键盘上印的写 Space，哪种语言都一样。以前录的存着“空格”，所以不看存着的那个
    public var signs: [String] { mods.signs + [code == 49 ? Self.space : name] }
    public static let space = "Space"
    /// 按了做什么
    public enum Action: String, Codable, Sendable, CaseIterable { case panel, procs, history, cpu, gpu, temperature, memory, disk, network, battery, clock }
}

/// 自己加的一条提醒：哪样、高于还是低于多少、连着几分钟
public struct Watch: Codable, Equatable, Sendable {
    public enum What: String, Codable, Sendable, CaseIterable {
        case cpu, cpuTemperature, gpu, gpuTemperature, neural, memory, swap, power, battery, fan, download, upload, latency, loss, diskRead, diskWrite, diskFree
        /// 某一个传感器，是哪个写在 Watch.sensor 里
        case sensor
    }
    public var what: What
    /// 传感器的编号，例如 Tp01。看别的时是空的
    public var sensor: String?
    public var above: Bool
    /// 温度是摄氏，延迟是毫秒，网速和读写是 MB/s，交换区和磁盘是 GB，电压、电流、功率是伏、安、瓦
    public var value: Double
    public var minutes: Int
    public init(_ what: What, sensor: String? = nil, above: Bool, _ value: Double, minutes: Int) { self.what = what; self.sensor = sensor; self.above = above; self.value = value; self.minutes = minutes }
}

/// 提醒里自己能改的数。名字是设置里 alertLimits 的钥匙
public enum AlertLimit: String, Sendable, CaseIterable {
    /// 磁盘剩多少 GB、一个软件连着几分钟占满一个核、几秒连不上网、电脑和蓝牙设备剩百分之几、充到百分之几
    case disk, runaway, offline, low, lowDevice, full
    public var usual: Double { switch self { case .disk: 50; case .runaway: 5; case .offline: 10; case .low: 20; case .lowDevice: 15; case .full: 80 } }
    public var range: ClosedRange<Double> { switch self { case .disk: 1...9999; case .runaway: 1...120; case .offline: 3...600; case .low, .lowDevice: 1...99; case .full: 20...100 } }
}
public extension Settings {
    subscript(_ l: AlertLimit) -> Double {
        get { alertLimits[l.rawValue] ?? l.usual }
        set { alertLimits[l.rawValue] = newValue == l.usual ? nil : newValue }
    }
}

/// 时间按几小时写。跟着系统是默认
public enum HourStyle: String, Codable, Sendable, CaseIterable { case system, h24, h12 }
public extension Settings {
    /// 月历里写不写农历。没选过时，中文界面写，别的不写
    var showsLunar: Bool { get { lunar ?? Tongue.isChinese } set { lunar = newValue } }
}
/// 界面用哪种字
public enum Language: String, Codable, Sendable, CaseIterable { case system, zh = "zh-Hans", en }
/// 自己去查新版，还是不查。查到了都是先告诉你，点了才装
public enum UpdateMode: String, Codable, Sendable, CaseIterable { case auto, off }

/// 用浅色还是深色。整个软件的 follow 是跟着系统；面板、岛、球各自的 follow 是跟着整个软件
public enum Theme: String, Codable, Sendable, CaseIterable {
    case follow, light, dark
    /// 上一层是不是深的，给出这一层是不是深的
    public func isDark(_ above: Bool) -> Bool { self == .follow ? above : self == .dark }
}
/// 面板外面能放的三样
public enum Outside: Sendable, CaseIterable { case icon, island, ball }
/// 岛围着刘海收起来时的样子：和刘海连成一条、两边各一块、没有底板只写字
public enum IslandStyle: String, Codable, Sendable, CaseIterable { case band, apart, bare }

/// 温度和网速写成哪种单位。常驻程序和大窗口开起来、改了设置时各设一次，Format 照它写。别的线程也在写，所以锁着
public enum Units {
    private static let now = OSAllocatedUnfairLock(initialState: (fahrenheit: false, bits: false))
    public static var fahrenheit: Bool { get { now.withLock { $0.fahrenheit } } set { now.withLock { $0.fahrenheit = newValue } } }
    /// 网速写成 Mbps（宽带说的“多少兆”），不开就是 MB/s
    public static var bits: Bool { get { now.withLock { $0.bits } } set { now.withLock { $0.bits = newValue } } }
    public static func use(_ s: Settings) { now.withLock { $0 = (s.fahrenheit, s.bits) } }
}
