import Foundation

/// 全部设置。整份存成一段 JSON：好导出导入，也好一次发给另一个程序。
/// 加新的项时给默认值，旧的存档少了哪项就用默认值，不会读不出来。怎么补见 Archive。
public struct Settings: Codable, Equatable, Sendable {
    /// 现成的七种，最后一种是照 iconParts 自己拼的
    public enum IconStyle: String, Codable, Sendable, CaseIterable { case temperature, numbers, curve, cores, memory, speed, four, custom }
    public enum Edge: String, Codable, Sendable, CaseIterable { case top, left, right, bottom }
    public enum Width: String, Codable, Sendable { case small, wide }
    /// 岛上能放的八样
    public enum Item: String, Codable, Sendable, CaseIterable { case temperature, cpu, gpu, memory, disk, network, battery, who }

    /// 岛和球的外形，说的是展开以后：圆角多圆，底盘往两边各伸出多少
    public struct Form: Codable, Equatable, Sendable {
        public static let radiusRange = 8.0...32.0, baseRange = 0.0...40.0
        public var radius = 22.0
        public var base = 26.0
        public init(radius: Double = 22, base: Double = 26) { self.radius = radius; self.base = base }
    }
    /// 停在哪块屏、哪条边、沿着边的哪儿（0 到 1）。贴在有刘海的顶边时永远围着刘海
    public struct Seat: Codable, Equatable, Sendable {
        public var edge: Edge
        public var at: Double
        public init(_ edge: Edge, _ at: Double) { self.edge = edge; self.at = at }
    }

    // —— 外面放什么 —— 三样各开各的，至少留一样
    public var icon = IconStyle.temperature
    /// 岛和球都没开时图标关不掉，见 settle
    public var iconOn = true

    // —— 浅色还是深色 —— theme 是整个软件的，后三个是各自单独定
    public var theme = Theme.follow
    public var panelTheme = Theme.follow, islandTheme = Theme.follow, ballTheme = Theme.follow

    public var islandOn = false
    public var islandStyle = IslandStyle.band
    public var islandWidth = Width.small
    public var islandSmall: Set<Item> = [.temperature, .cpu, .gpu, .memory, .network, .who]
    public var islandWide: Set<Item> = Set(Item.allCases)
    /// 平时显示哪几样，按先后。空的是自动
    public var islandRestSmall: [Rest]?, islandRestWide: [Rest]?
    public var islandForm = Form()
    /// 每块屏幕各记一份，钥匙是屏幕的编号
    public var islandSeats: [String: Seat] = [:]
    /// 想停在哪几块屏上，最想的排前面，怎么挑见 Home
    public var islandScreens: [String] = []

    public var ballOn = false
    /// 平时显示哪一样。弹过热提醒时一直写温度
    public var ballRest = Rest(.temperature)
    public var ballForm = Form()
    public var ballSeats: [String: Seat] = [:]
    public var ballScreens: [String] = []

    /// 全屏时岛和球都藏起来
    public var hideInFullScreen = true

    /// 第一次打开时那个小窗选过了没有。没选过以前不自动连网
    public var greeted = false

    // —— 图标 ——
    /// 自己拼的几块，最多四块。空的就是没拼过
    public var iconParts: [IconPart] = []
    public var iconTint = IconTint.whenHot

    // —— 模块 ——
    /// 关掉的几类：不读、不占资源，外面和面板里都不出现
    public var off: Set<Topic> = []
    public var fanPercent = false
    /// 列出苹果没说是什么的传感器编号
    public var unnamedSensors = false
    public var panelRows = 5, detailRows = 8
    /// 外面放哪块盘，写卷在哪，例如 /Volumes/外接盘；空的是系统盘
    public var disk: String?
    /// 看哪个网卡，写 en0 这样的名字；空的是正在用的那个
    public var interface: String?
    public var ping = PingTarget.usual()
    public var pingAddress = ""
    public var trafficSince = TrafficSince.month
    public var publicIP = PublicIPCheck.onTap
    /// 进程的 CPU 按单个核算，能超过 100%，和活动监视器一样。默认按整台电脑算
    public var perCoreCPU = false
    /// 细项里的图画多少分钟；占用图是不是一直按 100% 画
    public var chartMinutes = 1
    public var chartFull = false

    // —— 统计数据留多久 —— 见 Keep
    public var keep = KeepSpan(365)
    /// 单独设了的，钥匙是 Keep 的名字。没有的跟着上面那个走
    public var keepApart: [String: KeepSpan] = [:]

    // —— 刷新 ——
    public var pace = Pace.standard
    public var slowOnBattery = true
    public var paused = false

    // —— 快捷键 —— 一开始都空着，自己设
    public var keys: [String: HotKey] = [:]

    // —— 提醒 —— 钥匙是 Alert.Kind 的名字
    public var alertsOff: Set<String> = ["full", "moved"]
    /// 改过的数，没改过的用默认的
    public var alertLimits: [String: Double] = [:]
    public var watches: [Watch] = []

    /// 主时区定在哪座城市；空的是跟着系统。时区认不出来的当没选，怎么用见 HomeZone
    public var homeCity: City?

    // —— 世界时钟 ——
    public var cities: [City] = []
    public var hours = HourStyle.system
    public var clockSeconds = false
    /// 月历里写农历。没选过时，中文界面写，别的不写
    public var lunar: Bool?
    public var weekNumbers = true

    // —— 其他 ——
    public var language = Language.system
    public var fahrenheit = false
    /// 网速写成 Mbps
    public var bits = false
    public var update = UpdateMode.auto

    public init() {}

    /// 有新版时的小箭头画在哪，只画一处：图标开着画在图标后面；关了就画到岛上，岛也没开画到球上
    public var nudge: Outside { iconOn ? .icon : islandOn ? .island : .ball }
    /// 图标是不是只剩它一样，关不掉了
    public var isIconAlone: Bool { !(islandOn || ballOn) }
    /// 总得留一处能点：岛和球都关了，图标自己回来。是真的把开关开回来，以后再开岛，它也不会又没了
    /// 平时显示的顺便收拾好
    mutating func settle() { if isIconAlone { iconOn = true }; islandRestSmall = Rest.tidy(islandRestSmall); islandRestWide = Rest.tidy(islandRestWide) }
    /// 以前放到外面的城市，换成平时显示的时间：岛是自动的那几样加上它，小巧三样，全看四样；自己拼的图标有空位就在最后加一块。球只放一样，不带
    mutating func carry(_ c: City) {
        let t = Town.city(c), gone = Set(off.map(\.rawValue))
        // 读数全关了就写温度，和岛自动时一样
        func rest(_ n: Int, _ items: Set<Item>) -> [Rest] { let on = Rest.auto(n, from: items.filter { !gone.contains($0.rawValue) }); return (on.isEmpty ? [Rest(.temperature)] : on) + [Rest(.time, town: t)] }
        islandRestSmall = islandRestSmall ?? rest(2, islandSmall); islandRestWide = islandRestWide ?? rest(3, islandWide)
        if icon == .custom, (1...3).contains(iconParts.count) { iconParts.append(IconPart(.time, town: t, isNamed: true)) }
    }
    /// 某一处是不是深色。system 是系统现在是不是深色
    public func isDark(_ p: KeyPath<Settings, Theme>, system: Bool) -> Bool { self[keyPath: p].isDark(theme.isDark(system)) }
    /// 岛现在这种宽窄放哪几样
    public var islandItems: Set<Item> {
        get { islandWidth == .wide ? islandWide : islandSmall }
        set { if islandWidth == .wide { islandWide = newValue } else { islandSmall = newValue } }
    }
    /// 岛现在这种宽窄平时显示哪几样，空的是自动
    public var islandRest: [Rest]? {
        get { islandWidth == .wide ? islandRestWide : islandRestSmall }
        set { if islandWidth == .wide { islandRestWide = newValue } else { islandRestSmall = newValue } }
    }
}

/// 岛和球停在哪块屏上
public enum Home {
    /// 想去的里头第一块接着的；都没接，或者没拖到过别处，就是主屏（here 里主屏排第一）
    public static func pick(_ wish: [String], _ here: [String]) -> String? { wish.first(where: here.contains) ?? here.first }
    /// 拖到了这块屏：排到其他接着的屏前面。没接的不动，插回来还回原位
    public static func moved(_ wish: [String], to id: String, _ here: [String]) -> [String] {
        var out = wish.filter { $0 != id }
        out.insert(id, at: out.firstIndex(where: here.contains) ?? out.count)
        return out
    }
}

/// 设置放在哪、谁改了要告诉谁。常驻程序和大窗口程序各有一个，读写同一处，改完互相通知
@MainActor public final class SettingsStore {
    static let key = "settings", changed = Notification.Name(Place.id + ".settings")

    public private(set) var value: Settings
    /// “留多久”是存着的、人选的，不是没读到才补的默认。没读到的时候宁可先不清
    public private(set) var knowsKeep = true
    /// 听着设置的人。seen 是上次叫到它时的样子
    private final class Watcher {
        weak var owner: AnyObject?; var seen: Settings; let run: (Settings, Settings) -> Void
        init(_ owner: AnyObject, _ seen: Settings, _ run: @escaping (Settings, Settings) -> Void) { self.owner = owner; self.seen = seen; self.run = run }
    }
    private var watchers: [Watcher] = []
    /// 告诉另一个程序，要存的顺便存下来。只放在内存里的没有
    private var send: ((_ text: String, _ save: Bool) -> Void)?
    private var token: NSObjectProtocol?

    /// 只放在内存里，给预览和测试用
    public init(inMemory value: Settings) { self.value = value; self.value.settle() }
    /// 测试里看存出去的是什么
    init(inMemory value: Settings, send: @escaping (String, Bool) -> Void) { self.value = value; self.value.settle(); self.send = send }
    /// text 是上次存下来的
    init(saved text: String?, send: @escaping (String, Bool) -> Void) {
        let read = text.flatMap(Self.decode); value = read ?? Settings(); self.send = send
        // 0.0.3 的存档里没有这一项，那时一律一年，算读到了
        knowsKeep = read != nil && text.map { !$0.contains("\"keep\"") || Self.hasKeep($0) } == true
    }

    /// 从系统的设置里读，并且听着另一个程序的改动
    public convenience init() {
        let defaults = Bundle.main.bundleIdentifier == Place.id ? .standard : UserDefaults(suiteName: Place.id), me = String(ProcessInfo.processInfo.processIdentifier)
        self.init(saved: defaults?.string(forKey: Self.key)) { text, save in
            if save { defaults?.set(text, forKey: Self.key) }
            DistributedNotificationCenter.default().postNotificationName(Self.changed, object: nil, userInfo: ["from": me, "value": text], deliverImmediately: true)
        }
        token = DistributedNotificationCenter.default().addObserver(forName: Self.changed, object: nil, queue: .main) { [weak self] n in
            guard let from = n.userInfo?["from"] as? String, let text = n.userInfo?["value"] as? String else { return }
            MainActor.assumeIsolated { if from != me { self?.hear(text) } }
        }
    }
    /// 另一个程序改了。它那边没读到“留多久”，或者版本不一样，这一项就是缺的、读不懂的，照手里的不动：
    /// 换成补上的一年，一直留着的历史当场就清掉了
    func hear(_ text: String) {
        guard var new = Self.decode(text) else { return }
        if Self.hasKeep(text) { knowsKeep = true } else { (new.keep, new.keepApart) = (value.keep, value.keepApart) }; apply(new)
    }
    private struct Kept: Decodable { let keep: KeepSpan, keepApart: [String: KeepSpan] }
    /// 这份存档里“留多久”是全的，每一样都读得懂
    private static func hasKeep(_ text: String) -> Bool { (try? JSONDecoder().decode(Kept.self, from: Data(text.utf8))) != nil }
    /// 存出去的样子。没读到的“留多久”不写，免得补上的默认被当成人选的
    private var text: String? {
        guard let s = Self.encode(value) else { return nil }; if knowsKeep { return s }
        guard var d = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] else { return nil }; d["keep"] = nil; d["keepApart"] = nil
        return (try? JSONSerialization.data(withJSONObject: d, options: .sortedKeys)).map { String(decoding: $0, as: UTF8.self) }
    }

    /// 改设置都走这里。持续拖着滑杆时 save 写 false，只通知不落盘，松手再存一次
    public func edit(save: Bool = true, _ change: (inout Settings) -> Void) {
        var new = value; change(&new); new.settle()
        guard new != value || save else { return }; if new.keep != value.keep || new.keepApart != value.keepApart { knowsKeep = true }
        apply(new)
        // 送出去的是现在手里的，不是刚才那份 new：画面跟着变时，正填着的那一格会把它的数交出来，里面已经又改过一次
        if let send, let text { send(text, save) }
    }

    /// 改了就叫你，给旧的和新的。owner 没了就自动不再叫；不写 owner 就一直叫
    public func watch(_ owner: AnyObject? = nil, _ f: @escaping (_ old: Settings, _ new: Settings) -> Void) {
        watchers.removeAll { $0.owner == nil }; watchers.append(Watcher(owner ?? self, value, f))
    }

    /// 叫到一半又改了一次时，里面那次已经把每个人都叫到最新的了，外面接着叫的不能再拿旧的去盖
    private func apply(_ new: Settings) {
        guard new != value else { return }; value = new
        for w in watchers where w.owner != nil && w.seen != value { let old = w.seen; w.seen = value; w.run(old, value) }
    }
    nonisolated public static func encode(_ s: Settings) -> String? {
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        return (try? e.encode(s)).map { String(decoding: $0, as: UTF8.self) }
    }
    /// 旧存档少了几项，用默认的补；哪一项读不懂（改过写法），只丢那一项。列表里也一样：一个城市读不懂，别的城市还在
    nonisolated public static func decode(_ s: String) -> Settings? {
        var v = Archive.read(Data(s.utf8), usual: Settings(), samples: ["iconParts": IconPart(.temperature), "keepApart": KeepSpan(365), "cities": City("Asia/Shanghai"), "watches": Watch(.cpu, above: true, 90, minutes: 5), "keys": HotKey(0, [], ""), "islandRestSmall": Rest(.time), "islandRestWide": Rest(.time), "islandSeats": Settings.Seat(.top, 0.5), "ballSeats": Settings.Seat(.right, 0.5)])
        if s.contains("\"trafficReset\"") || s.contains("\"cityOutside\""), let old = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] {
            // 0.0.3 以前叫“流量什么时候清零”，“不清”就是全部
            if old["trafficSince"] == nil, let was = old["trafficReset"] as? String, let since = was == "never" ? .all : TrafficSince(rawValue: was) { v?.trafficSince = since }
            // 0.0.5 以前能放一座城市到外面，记的是它的 id，再早记的是时区
            if let was = old["cityOutside"] as? String, let all = v?.cities, let c = all.first(where: { $0.id == was }) ?? all.first(where: { $0.zone == was }) { v?.carry(c) }
        }
        if let c = v?.homeCity, TimeZone(identifier: c.zone) == nil { v?.homeCity = nil }
        v?.settle(); return v
    }
}
