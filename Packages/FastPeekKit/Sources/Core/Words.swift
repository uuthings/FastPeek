import Foundation
import os

/// 界面上的字都走这里：中文就是钥匙，英文版在两个程序各自的 Localizable.strings 里找，找不到就用中文。
public func L(_ zh: String) -> String { Tongue.table?.localizedString(forKey: zh, value: zh, table: nil) ?? zh }
/// 带数的句子：L("剩余 %@ GB", "234")
public func L(_ zh: String, _ args: CVarArg...) -> String { String(format: L(zh), arguments: args) }

/// 同一个中文在英文里要分成两个词时，说清是哪一处的：L("空闲", of: "内存")，英文表里的钥匙写成 "空闲｜内存"
public func L(_ zh: String, of place: String) -> String { Tongue.table?.localizedString(forKey: zh + "｜" + place, value: zh, table: nil) ?? zh }

/// 界面用哪种语言。两个程序开起来、改了设置时各设一次。
/// 换了以后已经画好的字不会自己变，要把界面重新建一遍，所以带字的不能存成 static let。
public enum Tongue {
    /// 换语言的是主线程，采集、历史那几条线程也在写字，所以锁着，三样一起换
    private struct Now: Sendable { var table: Bundle?, locale = Locale.current, isChinese = true }
    private static let now = OSAllocatedUnfairLock(initialState: Now())
    fileprivate static var table: Bundle? { now.withLock { $0.table } }
    /// 日期、国家、城市照它写：语言是界面这一种，地区和 24 小时制还是系统里设的
    public static var locale: Locale { now.withLock { $0.locale } }
    public static var isChinese: Bool { now.withLock { $0.isChinese } }

    /// home 是英文表在哪，预览时换成源码里那份。返回是不是真换了一种
    @discardableResult public static func use(_ l: Language, in home: Bundle = .main) -> Bool {
        let zh = (l == .system ? pick(Locale.preferredLanguages) : l) == .zh
        let table = zh ? nil : home.path(forResource: Language.en.rawValue, ofType: "lproj").flatMap(Bundle.init(path:)), new = Now(table: table, locale: speaking(zh ? .chinese : .english, .current), isChinese: zh)
        return now.withLock { old in defer { old = new }; return old.isChinese != zh }
    }
    /// 跟着系统时用哪种：用户排在最前的那一种；中英文都没排上的看英文。
    /// 不用系统自己的挑法：它会给看繁体的人挑英文
    static func pick(_ order: [String]) -> Language {
        order.lazy.compactMap { $0.hasPrefix("zh") || $0.hasPrefix("yue") ? .zh : $0.hasPrefix("en") ? .en : nil }.first ?? .en
    }
    /// 只换语言，别的照旧
    static func speaking(_ l: Locale.LanguageCode, _ now: Locale) -> Locale {
        var c = Locale.Components(locale: now); if c.languageComponents.languageCode == l { return now }
        c.languageComponents.languageCode = l; c.languageComponents.script = nil; return Locale(components: c)
    }
}

/// 数和单位分开放：单位要小一号、浅一档
public struct Amount: Sendable, Equatable {
    public var number: String
    public var unit: String
    public init(_ number: String, _ unit: String = "") { self.number = number; self.unit = unit }
    /// 连成一句：96%、101°、24 MB/s
    public var text: String { unit.isEmpty || unit == "%" || unit == "°" ? number + unit : number + " " + unit }
    /// 没有数的（停转、读不到）用系统字体写
    public var isWord: Bool { !(number.first.map { "0123456789<—.−-".contains($0) } ?? false) }
}

/// 数字怎么写。取整的规矩照定稿：大的不留小数，小的留一位，差不多是整数就不写小数
public enum Format {
    static func short(_ v: Double, _ digits: Int = 1) -> String {
        abs(v - v.rounded()) < 0.05 ? String(Int(v.rounded())) : String(format: "%.\(digits)f", v)
    }
    static func whole(_ v: Double) -> String { String(Int(v.rounded())) }

    public static func percent(_ v: Double) -> Amount { v > 0 && v < 0.05 ? Amount("<0.1", "%") : Amount(v >= 10 ? whole(v) : short(v), "%") }
    /// 温度都按摄氏存，写的时候才换
    public static func degree(_ v: Double) -> Amount { degree(v, fahrenheit: Units.fahrenheit) }
    static func degree(_ v: Double, fahrenheit: Bool) -> Amount { Amount(whole(fahrenheit ? v * 1.8 + 32 : v), "°") }
    /// 两处差几度。只乘 1.8，不加 32
    public static func degreeGap(_ v: Double) -> Amount { Amount(whole(Units.fahrenheit ? v * 1.8 : v), "°") }
    public static func watts(_ v: Double) -> Amount { Amount(v >= 10 ? whole(v) : short(v), "W") }
    /// 内存：1 GB = 1024³ 字节
    public static func memory(_ bytes: Double) -> Amount {
        bytes < 1_073_741_824 ? Amount(whole(bytes / 1_048_576), "MB") : Amount(short(bytes / 1_073_741_824), "GB")
    }
    /// 磁盘、流量：1 GB = 1000³ 字节，和访达一致
    public static func storage(_ bytes: Double) -> Amount {
        if bytes >= 1e12 { return Amount(short(bytes / 1e12), "TB") }
        if bytes >= 1e9 { return Amount(short(bytes / 1e9), "GB") }
        // 有一点就不写成 0
        return bytes >= 1e6 || bytes < 1000 ? Amount(whole(bytes / 1e6), "MB") : Amount(whole(bytes / 1000), "KB")
    }
    /// 网速
    public static func net(_ bytesPerSecond: Double) -> Amount { net(bytesPerSecond, bits: Units.bits) }
    static func net(_ bytesPerSecond: Double, bits: Bool) -> Amount {
        if bits { let k = bytesPerSecond * 8 / 1000; return k >= 1000 ? Amount(short(k / 1000), "Mbps") : Amount(whole(k), "Kbps") }
        let kb = bytesPerSecond / 1000
        return kb >= 1000 ? Amount(short(kb / 1000), "MB/s") : Amount(whole(kb), "KB/s")
    }
    /// 磁盘和内存的读写速度
    public static func io(_ bytesPerSecond: Double) -> Amount {
        let mb = bytesPerSecond / 1e6
        if mb >= 1000 { return Amount(short(mb / 1000), "GB/s") }
        if mb >= 10 { return Amount(whole(mb), "MB/s") }
        return mb >= 1 ? Amount(short(mb), "MB/s") : Amount(whole(mb * 1000), "KB/s")
    }
    public static func ghz(_ mhz: Double) -> Amount { Amount(String(format: "%.1f", mhz / 1000), "GHz") }
    public static func milliseconds(_ v: Double) -> Amount { Amount(whole(v), L("毫秒")) }

    /// 按哪样排，就用哪样的写法
    public static func by(_ rank: Rank, _ v: Double) -> Amount {
        switch rank {
        case .cpu, .gpu: percent(v)
        case .memory: memory(v)
        case .net: net(v)
        case .io: io(v)
        case .power: watts(v)
        }
    }
    /// 17:42
    public static func clock(_ t: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: t)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    /// 12 月 22 日。template 说要写哪几样，先后照界面的语言排：MMMdEEEE 带星期，yMMMM 是哪年哪月，GyMMMd 连纪年一起写
    public static func date(_ t: Date, _ template: String = "MMMd", calendar: Calendar = .current, locale: Locale = Tongue.locale) -> String {
        let f = DateFormatter(); f.locale = locale; f.calendar = calendar; f.timeZone = calendar.timeZone; f.setLocalizedDateFormatFromTemplate(template); return spaced(f.string(from: t))
    }
    /// 系统写的“12月22日”数和字挨着，界面上别处都隔开一点，这里补上。只认 0 到 9：写成 \d 的话“星期二”也会被拆开
    static func spaced(_ s: String) -> String { s.replacing(#/([0-9])(\p{Han})/#) { "\($0.1) \($0.2)" }.replacing(#/(\p{Han})([0-9])/#) { "\($0.1) \($0.2)" } }

    /// 6 天 4 小时、3 小时、12 分钟。whole：零头的分钟也写上，2 小时 30 分钟
    public static func duration(_ seconds: Double, whole: Bool = false) -> String {
        let m = Int(seconds / 60), h = m / 60, d = h / 24
        if d > 0 { return h % 24 > 0 ? L("%d 天 %d 小时", d, h % 24) : L("%d 天", d) }
        if whole, h > 0, m % 60 > 0 { return L("%d 小时 %d 分钟", h, m % 60) }
        return h > 0 ? L("%d 小时", h) : L("%d 分钟", m)
    }
}

/// 传感器分四类，每一类叫什么、数怎么写
public extension Sensor.Kind {
    static let all: [Sensor.Kind] = [.temperature, .voltage, .current, .power]

    /// 编号的头一个字母就是哪一类：Tp01、VP0R、ID0R、PSTR。没有名字的那些全是温度，里面有的编号是一串英文，不是四个字
    init(id: String) {
        switch id.count == 4 ? id.first : nil { case "V": self = .voltage; case "I": self = .current; case "P": self = .power; default: self = .temperature }
    }
    var name: String { switch self { case .temperature: L("温度"); case .voltage: L("电压"); case .current: L("电流"); case .power: L("功率") } }
    func amount(_ v: Double) -> Amount {
        switch self {
        case .temperature: Format.degree(v)
        case .voltage: Amount(String(format: "%.1f", v), "V")
        case .current: Amount(String(format: "%.1f", v), "A")
        case .power: Format.watts(v)
        }
    }
}

public extension Snapshot {
    /// 传感器按类分开，挑一个的时候用。一个都没有的那类不列
    var sensorGroups: [(kind: Sensor.Kind, all: [Sensor])] { Sensor.Kind.all.compactMap { k in let s = sensors.filter { $0.kind == k }; return s.isEmpty ? nil : (k, s) } }
}

/// 界面上会动的数
public enum Figure: Sendable, CaseIterable {
    case cpu, system, user, free, temperature, gpu, gpuTemperature, memory, memoryUsed, power, down, up, read, write, battery, diskUsed, diskFree, fan
}

public extension Snapshot {
    static let unknown = Amount("—")

    subscript(_ f: Figure) -> Amount {
        func whole(_ v: Double?, _ unit: String) -> Amount { v.map { Amount(Format.whole($0), unit) } ?? Self.unknown }
        switch f {
        case .cpu: return whole(cpu.use, "%")
        // 系统、用户、空闲都从取整后的总数里分，三个加起来才正好是 100
        case .system: return whole(cpu.use.flatMap { u in cpu.system.map { min($0.rounded(), u.rounded()) } }, "%")
        case .user: return whole(cpu.use.flatMap { u in cpu.system.map { max(0, u.rounded() - $0.rounded()) } }, "%")
        case .free: return whole(cpu.use.map { 100 - $0.rounded() }, "%")
        case .temperature: return cpu.temperature.map(Format.degree) ?? Self.unknown
        case .gpu: return whole(gpu.use, "%")
        case .gpuTemperature: return gpu.temperature.map(Format.degree) ?? Self.unknown
        case .memory: return whole(memory.use, "%")
        case .memoryUsed: return memory.used.map { Amount(String(format: "%.1f", $0 / 1_073_741_824), "GB") } ?? Self.unknown
        case .power: return whole(power.system, "W")
        case .down: return network.down.map(Format.net) ?? Self.unknown
        case .up: return network.up.map(Format.net) ?? Self.unknown
        case .read: return disk.read.map(Format.io) ?? Self.unknown
        case .write: return disk.write.map(Format.io) ?? Self.unknown
        case .battery: return whole(battery?.percent, "%")
        case .diskUsed: return whole(disk.main.map { ($0.total - $0.free) / $0.total * 100 }, "%")
        case .diskFree: return whole(disk.main.map { $0.free / 1e9 }, "GB")
        case .fan: return fans.compactMap(\.rpm).max().map { $0 > 0 ? Amount(Format.whole($0), L("转")) : Amount(L("停转")) } ?? Self.unknown
        }
    }

    /// 圈、表盘、横条走到哪，0 到 1。温度的表盘从 20° 到 110°
    func fraction(_ t: Topic) -> Double? {
        let v: Double? = switch t {
        case .temperature: cpu.temperature.map { ($0 - Snapshot.dial.lowerBound) / (Snapshot.dial.upperBound - Snapshot.dial.lowerBound) }
        case .cpu: cpu.use.map { $0 / 100 }
        case .gpu: gpu.use.map { $0 / 100 }
        case .memory: memory.use.map { $0 / 100 }
        case .battery: battery.map { $0.percent / 100 }
        case .disk: disk.main.map { ($0.total - $0.free) / $0.total }
        case .network: nil
        }
        return v.map { min(1, max(0, $0)) }
    }
    static let dial = 20.0...110.0
}
