import Foundation

/// 要读的几样，各有各的快慢。写在前面的先读
enum Job: CaseIterable, Sendable {
    /// 占用、网速、磁盘读写
    case use
    /// 内存读写速度
    case speed
    /// 传感器、风扇、频率、功耗
    case sensors
    /// 电池、配件、走哪块网卡、Wi‑Fi
    case status
    /// 有哪些盘、各剩多少
    case space
    case health, batteryHealth, frames, ping, publicIP, procs
    /// 系统进程的内存
    case top

    /// 要读两次、相减才有数的
    var isDifference: Bool { switch self { case .use, .speed, .sensors, .frames, .procs: true; default: false } }
}

/// 哪样多久读一次：由画面要什么、设置怎么选算出来，别处不再判断
struct Schedule: Equatable, Sendable {
    var always = true
    var needs: Set<Feed.Need> = []
    var pace = Pace.standard, slowOnBattery = true, paused = false
    var off: Set<Topic> = []
    var publicIP = PublicIPCheck.onTap
    /// 第一次打开、还没点“好了”时是假的：外面的地址一个也不连
    var greeted = true
    // 下面几样不管快慢，只说读哪个
    var disk: String?, interface: String?, ping: String?, pingsRouter = false, unnamedSensors = false
    /// 黑屏、锁屏了，没人看，只剩历史和提醒要用
    var dark = false
    /// 占用不能更慢：历史把隔了 10 秒的当成电脑睡着了
    private static let inDark = (use: 5.0, sensors: 10.0, procs: 20.0, status: 15.0, ping: 30.0)

    init(always: Bool = true, needs: Set<Feed.Need> = []) { self.always = always; self.needs = needs; ping = PingTarget.aliyun.address }
    init(_ s: Settings, needs: Set<Feed.Need>, always: Bool, pingsRouter: Bool = false, dark: Bool = false) {
        // 锁屏时面板可能还开着，它要的先不管
        self.always = always; self.needs = dark ? [] : needs; self.pingsRouter = pingsRouter; self.dark = dark
        pace = s.pace; slowOnBattery = s.slowOnBattery; paused = s.paused; off = s.off; publicIP = s.publicIP; greeted = s.greeted; unnamedSensors = s.unnamedSensors
        disk = s.disk; interface = s.interface; ping = s.ping.address ?? (s.pingAddress.isEmpty ? nil : s.pingAddress)
    }

    func isOn(_ t: Topic...) -> Bool { !off.isSuperset(of: t) }

    /// 秒。nil 是不读
    func every(_ job: Job, unplugged: Bool = false) -> Double? {
        // 暂停的是后台一直在读的那一份；大窗口只在有人看着时才读，没有可暂停的
        if paused && always { return nil }
        let p = dark ? Self.inDark : (slowOnBattery && unplugged ? pace.lower : pace).seconds
        /// 画面正看着就读得勤；没人看，常驻程序照设置里的快慢读，大窗口程序不读
        func pick(_ usual: Double, seen fast: Double, _ want: Feed.Need...) -> Double? { needs.isDisjoint(with: want) ? always ? usual : nil : min(usual, fast) }
        return switch job {
        case .use: pick(p.use, seen: 1, .basics)
        // 内存读写多快、神经引擎读写多少，一次读出来
        case .speed: isOn(.memory, .gpu) ? pick(p.sensors, seen: 1, .basics, .sensors) : nil
        case .sensors: isOn(.temperature, .cpu, .gpu, .battery) ? pick(p.sensors, seen: 1, .sensors) : nil
        case .status: pick(p.status, seen: 5, .basics)
        case .space: isOn(.disk) ? pick(dark ? 300 : 60, seen: 60, .basics) : nil
        case .health: isOn(.disk) ? pick(600, seen: 600, .basics, .sensors) : nil
        case .batteryHealth: isOn(.battery) ? pick(21600, seen: 21600, .basics) : nil
        case .frames: isOn(.gpu) && needs.contains(.frameRate) ? 1 : nil
        case .ping: greeted && isOn(.network) && ping != nil ? pick(p.ping, seen: 1, .ping) : nil
        case .publicIP: greeted && isOn(.network) && always ? [.hourly: 3600, .daily: 86400][publicIP] : nil
        case .procs: pick(p.procs, seen: 2, .procs)
        // 一次要花将近 1 秒的 CPU，内存变得也慢
        case .top: needs.contains(.systemMemory) ? 60 : nil
        }
    }
    /// 多久醒一次：最勤的那一样说了算，不快于每秒。什么都不读就一次也不醒
    func beat(unplugged: Bool = false) -> Double? { Job.allCases.compactMap { every($0, unplugged: unplugged) }.min().map { max(1, $0) } }
}
