import Foundation

/// 什么时候去查新版。每次打开查一次；一直开着的，查成功以后隔 24 小时；没查成按 15 分钟、1 小时、4 小时往后等。
/// 不用 Sparkle 自己的定时：它查之前就记时间，没查成也算查过。
public struct UpdateClock: Codable, Equatable, Sendable {
    /// 上次查成功是什么时候：拿到了清单、验过签名、知道有没有新版。“已经是最新”也算
    public var good: Date?
    /// 连着几次没查成
    public var fails = 0
    /// 没查成的，最早什么时候再试
    public var retry: Date?
    /// 因为没网才没查成。网一通就补查，不用等到上面那个时间
    public var waiting = false

    static let day = 86400.0, steps = [900.0, 3600, 14400]
    public init() {}

    /// 到时候了没有。电脑的时间被往回调过也算到了，不然可能几个月都不查
    public func due(_ now: Date) -> Bool {
        if fails > 0, let retry { return now >= retry || retry.timeIntervalSince(now) > Self.steps.last! }
        guard let good else { return true }
        return good > now || now.timeIntervalSince(good) >= Self.day
    }
    /// 现在要不要查。opened 是软件刚打开，上次什么时候查过都再查一次；back 是网络刚通：只有欠着没查的才补，刚查过的换个网不再查
    public mutating func shouldCheck(_ now: Date, online: Bool, back: Bool, opened: Bool = false) -> Bool {
        let due = opened || due(now)
        guard online else { if due { waiting = true }; return false }
        return due || (back && waiting)
    }
    public mutating func succeeded(_ now: Date) { self = UpdateClock(); good = now }
    /// 签名不对这类不是网络的毛病，网络通了也不提前重试
    public mutating func failed(_ now: Date, network: Bool) {
        fails += 1; retry = now.addingTimeInterval(Self.steps[min(fails, Self.steps.count) - 1]); waiting = network
    }
}

/// 更新做到哪一步。常驻程序写，大窗口照着显示
public struct UpdateState: LinkState {
    /// 查、下载并装上、停下不装了、这一版不再提（点过“稍后”，或者看过更新内容）、换好了的那句看过了
    public enum Ask: String, Codable, Sendable { case check, install, cancel, later, seen }
    /// 没在做、在查、在下、在解开、在装
    public enum Phase: String, Codable, Sendable { case idle, checking, loading, unpacking, installing }
    /// 查到的新版
    public struct Found: Codable, Equatable, Sendable {
        public var version: String, build: String, notes: String, bytes: Double
        public init(version: String, build: String, notes: String, bytes: Double) { self.version = version; self.build = build; self.notes = notes; self.bytes = bytes }
    }
    /// 没成：出了什么事、现在怎么样，再试一次是试哪一样
    public struct Trouble: Codable, Equatable, Sendable {
        public var title: String, note: String, again: Ask
        public init(_ title: String, _ note: String, _ again: Ask) { self.title = title; self.note = note; self.again = again }
    }
    public var phase = Phase.idle
    public var found: Found?
    /// 下了多少，0 到 1
    public var done = 0.0
    /// 自己点了以后没成。后台没查成的不写，免得平白吓人
    public var trouble: Trouble?
    /// 刚换上的那一版，看过“知道了”就没了
    public var swapped: Found?
    public var clock = UpdateClock()
    /// 这一版不再提：点过“稍后”“更新”，或者看过更新内容。再出更新的版本才又提
    public var skipped: String?
    /// 要提一句的新版
    public var fresh: Found? { phase == .idle && found?.build != skipped ? found : nil }
    /// 刚换上、还没看过改了什么的那一版，面板最上面说一声。不看 phase：后台每次查更新的那几秒，它会闪没再回来
    public var news: Found? { swapped?.build != skipped ? swapped : nil }
    public static let channel = "update"
    public init() {}
    /// 只存下次开起来还有用的：什么时候查过、查到了哪一版
    public func kept(from old: UpdateState) -> UpdateState? {
        guard clock != old.clock || found != old.found || skipped != old.skipped || swapped != old.swapped else { return nil }
        var s = UpdateState(); s.clock = clock; s.found = found; s.skipped = skipped; s.swapped = swapped; return s
    }
}
public typealias UpdateLink = Link<UpdateState>
