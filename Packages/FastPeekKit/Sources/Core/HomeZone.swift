import Foundation
import os

/// 主时区：写几点、哪一天，一天、一周、一个月从哪儿分，全软件都按它。
/// 换的是这个程序默认的时区，Calendar.current 和 DateFormatter 跟着它走；TimeZone.current 不跟，还是电脑的
public enum HomeZone {
    /// 电脑现在的时区
    public static var system: TimeZone { .current }
    /// 主时区，和 Calendar.current.timeZone 是同一个
    public static var now: TimeZone { NSTimeZone.default }
    /// 两边现在的钟不一样。北京和新加坡时区不同、钟一样，不算。这里和下面几个里的 home、system 是给测试、预览装成在别处用的
    public static func isApart(at t: Date = Date(), home: TimeZone = HomeZone.now, system: TimeZone = HomeZone.system) -> Bool { WorldClock.minutes(system, from: home, at: t) != 0 }

    /// 上次照着换的是哪座城市
    private static let last = OSAllocatedUnfairLock<String?>(initialState: nil)
    /// 照设置换过去。程序一启动、每次设置变了、电脑换了时区时都要叫，不然跟着系统的会停在原来那个。
    /// 真的变了返回 true：时区换了，或者时区没换、叫法换了（上海改选北京）
    @discardableResult public static func use(_ s: Settings) -> Bool {
        let old = now, new = s.homeCity.flatMap { TimeZone(identifier: $0.zone) } ?? system, id = s.homeCity?.id; NSTimeZone.default = new
        return last.withLock { was in defer { was = id }; return was != id } || new != old
    }
    /// 电脑换了时区就叫你，一直叫。系统记着的那份时区先清掉，接着读到的一定是新的
    @MainActor public static func onMove(_ run: @escaping @MainActor () -> Void) {
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { _ in NSTimeZone.resetSystemTimeZone(); MainActor.assumeIsolated(run) }
    }

    /// 主时区叫哪座城市：选定了就是选的那座；跟着系统时，叫法和下面一样
    public static func city(_ s: Settings, home: TimeZone = HomeZone.now) -> City { s.homeCity.map { added($0, s) } ?? here(s, system: home) }
    /// 电脑在哪座城市。同一个时区里有好几座，主时区选的、加过的先用，都没有就是系统给的名字
    public static func here(_ s: Settings, system z: TimeZone = HomeZone.system) -> City {
        let at = City(z.identifier)
        // 同一个时区有新旧两个名字（Asia/Kolkata、Asia/Calcutta），写出来是同一座城市
        func isHere(_ c: City) -> Bool { c.zone == at.zone || WorldClock.minutes(c.timeZone, from: z, at: Date()) == 0 && WorldClock.name(City(c.zone)) == WorldClock.name(at) }
        return s.homeCity.flatMap { isHere($0) ? added($0, s) : nil } ?? s.cities.first(where: isHere) ?? at
    }
    /// 加过的城市，主时区那座排第一。存着的先后不动，换了主时区还照原来的排
    public static func order(_ s: Settings, home: TimeZone = HomeZone.now) -> [City] { let main = city(s, home: home).id; return s.cities.filter { $0.id == main } + s.cities.filter { $0.id != main } }
    /// 加过同一座的用加的那份，它挑过历法
    private static func added(_ c: City, _ s: Settings) -> City { s.cities.first { $0.id == c.id } ?? c }
}
