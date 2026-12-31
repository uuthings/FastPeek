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
    /// 查到的新版，也是更新清单里的一版
    public struct Found: Codable, Equatable, Sendable {
        public var version: String, build: String, notes: String, bytes: Double
        /// 清单里 pubDate 那一行，照原样留着。没写是空的
        public var date = ""
        /// 隔了几版没更新的，比正在用的新、又比这一版旧的那几版，从新到旧
        public var older: [Found] = []
        public init(version: String, build: String, notes: String, bytes: Double, date: String = "") { self.version = version; self.build = build; self.notes = notes; self.bytes = bytes; self.date = date }
        /// date 和 older 是 0.1.1 才有的。0.1.0 存下的里面没有，缺了照样读得出，不然“有新版”和“已更新”就丢了
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            version = try c.decode(String.self, forKey: .version); build = try c.decode(String.self, forKey: .build); notes = try c.decode(String.self, forKey: .notes); bytes = try c.decode(Double.self, forKey: .bytes)
            date = (try? c.decodeIfPresent(String.self, forKey: .date)) ?? ""; older = (try? c.decodeIfPresent([Found].self, forKey: .older)) ?? []
        }
        /// 连自己最多收几版。再早的不列，两个程序之间传的、存在本机的都不会太大
        static let most = 20
        /// 照更新清单把中间那几版补上。all 是清单里的每一版，先后不论；mine 是正在用的那一版；newer 说前一个是不是比后一个新
        public func with(_ all: [Found], since mine: String, newer: (String, String) -> Bool) -> Found {
            var f = self; f.older = []
            // 一版一版插到该在的地方。用系统的排序，为这一处要多带 3 KB 多的代码
            for x in all where newer(x.build, mine) && newer(build, x.build) { f.older.insert(x, at: f.older.firstIndex { newer(x.build, $0.build) } ?? f.older.count); if f.older.count == Self.most { f.older.removeLast() } }
            return f
        }
        /// 装好以后只要知道是哪一版。改了什么看软件自带的更新日志
        public var installed: Found { Found(version: version, build: build, notes: "", bytes: bytes) }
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
