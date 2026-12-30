import Foundation

/// 两个程序之间说一件事：现在怎样，和能叫常驻程序做什么
public protocol LinkState: Codable, Equatable, Sendable {
    associatedtype Ask: RawRepresentable, Sendable where Ask.RawValue == String
    /// 通知的名字，也是存盘的钥匙
    static var channel: String { get }
    init()
    /// 比 old 变了的里面，有下次开起来还要用的，就给出该存的那份
    func kept(from old: Self) -> Self?
}
public extension LinkState { func kept(from old: Self) -> Self? { nil } }

/// 大窗口一开就问一句“现在怎样”
private let tellMe = "state"

/// 大窗口说要做什么，常驻程序做，再说现在怎样。和设置一样，靠系统通知带着内容传。
@MainActor public final class Link<State: LinkState> {
    private let said: Notification.Name, asked: Notification.Name
    public private(set) var state = State()
    /// 大窗口要做什么，常驻程序听这个
    public var onAsk: ((State.Ask) -> Void)?
    /// 现状变了，大窗口听这个
    public var onChange: (() -> Void)?
    private var ears: [() -> Void] = []
    /// 几处都要听的写这里。who 没了就不再叫
    public func on(_ who: AnyObject, _ run: @escaping () -> Void) { ears.append { [weak who] in if who != nil { run() } } }
    private func changed() { onChange?(); for e in ears { e() } }
    /// 大窗口刚打开，来问现在怎样。答之前先看一眼的，写在这里
    public var onHello: (() -> Void)?
    private let owner: Bool, defaults: UserDefaults?
    private var token: NSObjectProtocol?
    /// 问过了、在等回音的，和问过几次
    private var waits: [Int: (Bool) -> Void] = [:], count = 0
    /// 最多等几秒。它就在本机，5 秒还没有回音就是没在跑。只有测试才换
    public var patience = 5.0

    /// owner 是常驻程序那边。id 和 defaults 只有测试才换
    public init(owner: Bool, id: String = Place.id, defaults: UserDefaults? = nil) {
        self.owner = owner; said = .init(id + "." + State.channel); asked = .init(id + "." + State.channel + ".ask")
        self.defaults = defaults ?? (Bundle.main.bundleIdentifier == id ? .standard : UserDefaults(suiteName: id))
        if let old = self.defaults?.string(forKey: State.channel).flatMap(Self.decode) { state = old }
        token = DistributedNotificationCenter.default().addObserver(forName: owner ? asked : said, object: nil, queue: .main) { [weak self] n in
            let text = n.userInfo?["value"] as? String ?? ""
            MainActor.assumeIsolated { self?.hear(text) }
        }
        if !owner { post(asked, tellMe) }
    }
    /// 只在本机里放着，不传也不存。给预览和测试用
    public init(showing state: State) { self.state = state; owner = true; said = .init(""); asked = said; defaults = nil }
    isolated deinit { if let token { DistributedNotificationCenter.default().removeObserver(token) } }

    private func hear(_ text: String) {
        guard owner else {
            guard let s = Self.decode(text) else { return }; if s != state { state = s; changed() }
            let all = waits.values; waits = [:]; return all.forEach { $0(true) }
        }
        if text == tellMe { onHello?(); tell() } else if let a = State.Ask(rawValue: text) { onAsk?(a) }
    }
    /// 常驻程序改现状
    public func set(_ change: (inout State) -> Void) {
        var new = state; change(&new); guard new != state else { return }
        // 先存再说：听的人可能当场又改一次
        if let keep = new.kept(from: state) { defaults?.set(Self.encode(keep), forKey: State.channel) }
        state = new; tell(); changed()
    }
    /// 大窗口再问一次现在怎样：他可能刚从系统设置里回来，权限变了。done 说有没有回音
    public func look(_ done: ((Bool) -> Void)? = nil) {
        guard !owner else { return }; post(asked, tellMe); guard let done else { return }
        count += 1; waits[count] = done
        Task { [weak self, patience, n = count] in try? await Task.sleep(for: .seconds(patience)); self?.waits.removeValue(forKey: n)?(false) }
    }
    /// 请常驻程序做一件事。要知道它听没听到的，紧跟着问一句现在怎样：做的事不一定改得了现状，光等它变等不到
    public func ask(_ a: State.Ask, _ done: ((Bool) -> Void)? = nil) { if owner { onAsk?(a) } else { post(asked, a.rawValue); if let done { look(done) } } }

    private func tell() { if let t = Self.encode(state) { post(said, t) } }
    private func post(_ name: Notification.Name, _ text: String) {
        guard token != nil else { return }
        DistributedNotificationCenter.default().postNotificationName(name, object: nil, userInfo: ["value": text], deliverImmediately: true)
    }
    private static func encode(_ s: State) -> String? { (try? JSONEncoder().encode(s)).map { String(decoding: $0, as: UTF8.self) } }
    private static func decode(_ s: String) -> State? { Archive.read(Data(s.utf8), usual: State()) }
}

/// 只有常驻程序做得了的几件事：登录时打开、向系统要权限、试一次提醒。权限是给哪个程序就归哪个程序，读数的是它，所以得它去要
public struct AgentState: LinkState {
    public enum Ask: String, Sendable {
        /// 登录时打开：开和关
        case login, noLogin
        /// 要“定位”（Wi‑Fi 名称）、“本地网络”（到路由器的延迟）、系统通知
        case location, localNetwork, notices
        case tryAlert
        /// 设置页正等着按新的快捷键：先把登记过的都松开，不然按了会直接触发；录完再登记回来
        case freeKeys, useKeys
    }
    /// 还没问过、给了、没给
    public enum Access: String, Codable, Sendable { case unasked, allowed, denied }
    public var login = false
    /// 用户在系统设置里关过，要他自己去打开
    public var loginBlocked = false
    public var location = Access.unasked, localNetwork = Access.unasked, notices = Access.unasked
    /// 常驻程序读到了 Wi‑Fi 名称。大窗口自己读不到，自检要靠它说
    public var hasWiFiName = false
    /// 登记不上的快捷键，多半是别的软件先占了。写 HotKey.Action 的名字
    public var refused: Set<String> = []
    /// 图标被刘海挡住了，菜单栏上看不到
    public var iconCut = false
    public static let channel = "agent"
    public init() {}
    /// 登录、定位、通知问系统就知道；“本地网络”系统不给查，只能记着问过没有。
    /// 图标挡没挡住只说眼下，不带进存档：下次开起来没挡住，就不会有人来改它
    public func kept(from old: AgentState) -> AgentState? { if localNetwork == old.localNetwork { return nil }; var s = self; s.iconCut = false; return s }
}
public typealias AgentLink = Link<AgentState>
