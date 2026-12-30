import Foundation
import os
import SystemConfiguration
import Testing
@testable import Core

/// 公网地址要问外面的网站，多问一次都算多，可换了网络就得马上再问。答的都是写死的，不连外面
@MainActor @Suite struct 公网地址几时再问 {
    /// 连着哪个网络，问过几回，外面看到的最新一份。答的是“203.0.113.第几回”
    private final class Desk: Sendable {
        /// wired 是另一块网卡 en7 上的地址，没插着是 nil。电脑走的总是 en0。isHeld 时这一眼卡着，读不回来，stuck 是卡住过几回
        struct State { var address: String? = "192.0.2.5", mark: UInt64 = 7, wired: String?, looks = 0, isHeld = false, stuck = 0, asked = 0, isSlow = false, isAnswering = true, now = Snapshot(), first: [String: Date] = [:] }
        private let state = OSAllocatedUnfairLock(initialState: State())
        var now: Snapshot { state.withLock { $0.now } }
        var asked: Int { state.withLock { $0.asked } }
        var found: String? { now.network.publicAddress }
        var looks: Int { state.withLock { $0.looks } }
        var stuck: Int { state.withLock { $0.stuck } }
        /// 这个地址头一次写出来是几时。在采集那条队列上记的，主线程被别的测试占住也不受影响
        func first(_ address: String) -> Date? { state.withLock { $0.first[address] } }
        func change(_ f: @Sendable (inout State) -> Void) { state.withLock { f(&$0) } }
        /// 刚睡醒的那一阵，断着网不算断开过。真的是半分钟，这里放得很长：电脑忙的时候，一条测试能跑上一分多钟
        func sources(settle: Double = 3600) -> Sources {
            // 一眼里先看电池，再看网络，卡就卡在头上：关了“网络”，电池照样看
            Sources(battery: { [state] in state.withLock { if $0.isHeld { $0.stuck += 1 } }; while state.withLock({ $0.isHeld }) { Thread.sleep(forTimeInterval: 0.01) }; return nil }, network: { [state] only in
                // 选了网卡的一眼看两处，只数看“真正在走的”那一处
                if only == nil { state.withLock { $0.looks += 1 } }; return state.withLock { s in (only == "en7" ? s.wired : s.address).map { a in var n = Network(); n.interface = only ?? "en0"; n.address = a; n.router = "192.0.2.1"; return (n, only == "en7" ? 3 : s.mark) } }
            }, address: { [state] in
                let n = state.withLock { $0.asked += 1; return $0.asked }; while state.withLock({ $0.isSlow }) { try? await Task.sleep(for: .milliseconds(20)) }
                return state.withLock { $0.isAnswering } ? ("203.0.113.\(n)", "CN") : nil
            }, retries: [0.3, 100], settle: settle)
        }
        func start(_ plan: Schedule, _ from: Sources) -> Reader { Reader(plan, from: from) { [state] now, _ in if let now { state.withLock { $0.now = now; if let a = now.network.address, $0.first[a] == nil { $0.first[a] = Date() } } } } }
    }
    private var plan: Schedule { var p = Schedule(); p.ping = nil; p.pace = .live; p.slowOnBattery = false; p.publicIP = .daily; return p }
    /// 关一类、开一类别的，让它马上重新看一眼网络，“内存”和这里没关系。看了第二眼，头一眼的就合进去了
    private func look(_ desk: Desk, _ r: Reader, _ p: inout Schedule) async { for _ in 0..<2 { let n = desk.looks; p.off.formSymmetricDifference([.memory]); r.follow(p); await until { desk.looks > n } } }

    @Test func 没换网没到点_接着用上次查到的() async {
        let desk = Desk(), from = desk.sources(); var p = plan, r = desk.start(p, from); await until { desk.found != nil }; #expect(desk.found == "203.0.113.1")
        // 睡一觉，醒来换了一个新的 Reader。刚醒时有的还写着连着，马上又断了；有的一上来就断着。连回去了，路由器要过一会儿才找到
        for isUp in [true, false] {
            r.stop(); desk.change { $0.now = Snapshot(); $0.address = isUp ? "192.0.2.5" : nil }; r = desk.start(p, from); if isUp { await until { desk.found != nil }; #expect(desk.found == "203.0.113.1"); desk.change { $0.address = nil } }
            await look(desk, r, &p); await until { desk.now.network.isOnline == false }; #expect(desk.found == nil)
            desk.change { $0.address = "192.0.2.5"; $0.mark = 0 }; await look(desk, r, &p); await until { desk.found != nil }; #expect(desk.found == "203.0.113.1"); desk.change { $0.mark = 7 }; await look(desk, r, &p); await wait(1.2)
        }
        for _ in 1...2 { p.paused = true; r.follow(p); await wait(0.1); p.paused = false; r.follow(p) }
        p.off = [.network]; r.follow(p); await until { desk.found == nil }; #expect(desk.found == nil, "关了就不写"); p.off = []; r.follow(p); await until { desk.found != nil }
        for c in [PublicIPCheck.hourly, .onTap, .daily] { p.publicIP = c; r.follow(p); await wait(0.1) }
        await wait(1.3); #expect(desk.found == "203.0.113.1" && desk.asked == 1); r.stop()
    }
    /// 上次是两小时前问的，中间电脑睡着也算在里面
    @Test func 过了点就再问() async {
        let desk = Desk(), from = desk.sources(); from.last.withLock { $0 = LastAddress(found: ("198.51.100.1", "JP"), network: NetworkID(interface: "en0", address: "192.0.2.5", router: "192.0.2.1", mark: 7), at: .now - .seconds(7200)) }
        var p = plan; let r = desk.start(p, from); await until { desk.found != nil }; await wait(1.3); #expect(desk.found == "198.51.100.1" && desk.now.network.country == "JP" && desk.asked == 0, "一天一次，还没到")
        p.publicIP = .hourly; r.follow(p); await until { desk.asked > 0 && desk.found != "198.51.100.1" }; await wait(1.3); #expect(desk.found == "203.0.113.1" && desk.asked == 1, "改成一小时一次，早过了"); r.stop()
    }
    /// 两个地方的内网地址可能一模一样，看系统给的记号才分得出
    @Test func 换了网当场就问_地址一样的也认得出() async {
        let desk = Desk(), from = desk.sources(); var p = plan, r = desk.start(p, from); await until { desk.found != nil }
        desk.change { $0.address = "192.0.2.6" }; await look(desk, r, &p); await until { desk.found == "203.0.113.2" }; #expect(desk.found == "203.0.113.2"); desk.change { $0.mark = 8 }; await look(desk, r, &p); await until { desk.found == "203.0.113.3" }; #expect(desk.found == "203.0.113.3")
        // 睡着的时候换的地方：刚醒时还不知道，先写着上次的，找到路由器就知道了
        r.stop(); desk.change { $0.now = Snapshot(); $0.mark = 0 }; r = desk.start(p, from); await until { desk.found != nil }; await look(desk, r, &p); #expect(desk.found == "203.0.113.3")
        desk.change { $0.mark = 9 }; await look(desk, r, &p); await until { desk.found == "203.0.113.4" }; #expect(desk.found == "203.0.113.4" && desk.asked == 4); r.stop()
    }
    /// 刚连上时系统还没找到路由器，记号是 0，这时就问到了。后来换到内网地址一样的地方（两部手机的热点），得认得出
    @Test(arguments: ["后来等到了", "没等到就睡了"]) func 记号晚来一步_换了地方照样认得出(_ how: String) async {
        let desk = Desk(), from = desk.sources(); desk.change { $0.mark = 0 }; var p = plan, r = desk.start(p, from); await until { desk.found != nil }
        if how == "后来等到了" {
            desk.change { $0.mark = 7 }; await look(desk, r, &p); #expect(desk.found == "203.0.113.1" && desk.asked == 1, "还是这个网络")
            r.stop(); desk.change { $0.now = Snapshot() }; p = plan; r = desk.start(p, from); await until { desk.found != nil }; await wait(1.3); #expect(desk.found == "203.0.113.1" && desk.asked == 1, "睡醒还在这个网络上，不再问")
        }
        r.stop(); desk.change { $0.now = Snapshot(); $0.mark = 9 }; r = desk.start(p, from); await until { desk.found == "203.0.113.2" }; await wait(1.3); #expect(desk.found == "203.0.113.2" && desk.asked == 2); r.stop()
    }
    /// 设置里能挑一块网卡来看，公网地址却是照电脑真正在走的那块来的
    @Test func 挑着看别的网卡_认的还是真正在走的网络() async {
        let desk = Desk(), from = desk.sources(); var p = plan; let r = desk.start(p, from); await until { desk.found != nil }
        // 换着看：头一次它没插着，后一次插着
        for wired in [nil, "192.0.2.77"] {
            desk.change { $0.wired = wired }; p.interface = "en7"; r.follow(p); await until { desk.found != nil && desk.now.network.address == wired }; #expect(desk.found == "203.0.113.1" && desk.now.network.address == wired)
            p.paused = true; r.follow(p); await wait(0.1); p.paused = false; r.follow(p); await wait(1.3); p.interface = nil; r.follow(p); await until { desk.found != nil && desk.now.network.address == "192.0.2.5" }
        }
        await wait(1.3); #expect(desk.found == "203.0.113.1" && desk.asked == 1, "网没换，不多问")
        p.interface = "en7"; r.follow(p); await until { desk.found != nil && desk.now.network.address == "192.0.2.77" }; desk.change { $0.address = "192.0.2.6"; $0.mark = 8 }; await look(desk, r, &p)
        await until { desk.found == "203.0.113.2" }; #expect(desk.found == "203.0.113.2" && desk.now.network.address == "192.0.2.77", "走的那块换了地方，看的这块没动")
        desk.change { $0.wired = nil; $0.address = "192.0.2.5"; $0.mark = 7 }; await look(desk, r, &p); await until { desk.found == "203.0.113.3" }; #expect(desk.found == "203.0.113.3" && desk.now.network.address == nil, "看的这块拔了，也一样"); r.stop()
    }
    /// 继续的那一刻，手里还是暂停以前的网络，不能拿它去问
    @Test func 暂停很久换了网_继续时只问一回() async {
        let desk = Desk(), from = desk.sources(); var p = plan; p.publicIP = .hourly; let r = desk.start(p, from); await until { desk.found != nil }
        p.paused = true; r.follow(p); await wait(0.2); from.last.withLock { $0?.at = .now - .seconds(7200) }; desk.change { $0.address = "192.0.2.6"; $0.mark = 8 }
        p.paused = false; r.follow(p); await until { desk.found == "203.0.113.2" }; await wait(1.3); #expect(desk.found == "203.0.113.2" && desk.asked == 2); r.stop()
    }
    @Test func 正问着的时候暂停再继续_不再起一问() async {
        let desk = Desk(), from = desk.sources(); desk.change { $0.isSlow = true; $0.isAnswering = false }; var p = plan; let r = desk.start(p, from); await until { desk.asked == 1 }
        for _ in 0..<3 { p.paused = true; r.follow(p); await wait(0.1); p.paused = false; r.follow(p); await wait(0.1) }; await wait(1.3); #expect(desk.asked == 1)
        // 答完了就不拦着：没查到的照样再试一次，改成每小时也当场再问
        desk.change { $0.isSlow = false }; await until { desk.asked == 2 }; #expect(desk.asked == 2); await wait(0.2)
        desk.change { $0.isAnswering = true }; p.publicIP = .hourly; r.follow(p); await until { desk.found != nil }; #expect(desk.found == "203.0.113.3" && desk.asked == 3); r.stop()
    }
    /// 电池、网络读到一半，设置换了：读回来的是照旧设置读的，不能当成新设置下的
    @Test func 读到一半换了设置_旧的那份不要() async {
        let desk = Desk(), from = desk.sources(); desk.change { $0.wired = "192.0.2.77" }; var p = plan; let r = desk.start(p, from); await until { desk.found != nil }
        // 卡住一眼，换设置，再放开
        func swap(_ change: (inout Schedule) -> Void) async { let n = desk.stuck; desk.change { $0.isHeld = true }; p.off.formSymmetricDifference([.memory]); r.follow(p); await until { desk.stuck > n }; #expect(desk.stuck == n + 1); change(&p); r.follow(p); await wait(0.1); desk.change { $0.isHeld = false } }
        await swap { $0.interface = "en7" }; let t = Date(); await until { desk.now.network.address == "192.0.2.77" }; #expect(desk.now.network.interface == "en7" && desk.found == "203.0.113.1"); #expect(desk.first("192.0.2.77").map { $0.timeIntervalSince(t) < 4 } == true, "当场重读，不等下一次")
        await swap { $0.off.insert(.network) }; await until { desk.now.network.address == nil }; await wait(1.3); #expect(desk.now.network.address == nil && desk.found == nil, "关了就不写")
        await swap { $0.off = [] }; await until { desk.found != nil }; await wait(1.3); #expect(desk.found == "203.0.113.1" && desk.asked == 1, "关着的时候读的那份里没有网络，不能当成断了网"); r.stop()
    }
    /// 查到以后又点了一次：信不过写着的那个才点的
    @Test func 再查一次没查到_以前那个不写了() async {
        let desk = Desk(), from = desk.sources(), r = desk.start(plan, from); await until { desk.found != nil }; desk.change { $0.isAnswering = false }
        #expect(await r.findNow() == nil); await until { desk.found == nil }; #expect(desk.found == nil && desk.now.network.country == nil && desk.now.network.address == "192.0.2.5" && from.last.withLock { $0 == nil })
        desk.change { $0.isAnswering = true }; #expect(await r.findNow()?.address == "203.0.113.3"); await until { desk.found != nil }; #expect(desk.found == "203.0.113.3"); r.stop()
    }
    /// 开没开 VPN，网卡、内网地址、路由器都看不出来，要看去外面会从自己的哪个地址出去。拿电脑现在的样子来试，开着没开着都得对
    @Test func 开着VPN或代理_网络的记号就不一样() throws {
        guard let (n, mark) = Network.read(nil), mark != 0, let store = SCDynamicStoreCreate(nil, "test" as CFString, nil, nil) else { return }
        func state(_ key: String) -> [String: Any] { SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any] ?? [:] }
        let all = (SCDynamicStoreCopyKeyList(store, "State:/Network/Service/.*/IPv[46]" as CFString) as? [String] ?? []).map(state), mine = try #require(all.first { $0["InterfaceName"] as? String == n.interface && ($0["Addresses"] as? [String])?.first == n.address })
        var to = sockaddr_in(), from = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size); to.sin_family = sa_family_t(AF_INET); to.sin_port = 443; to.sin_addr.s_addr = inet_addr("203.0.113.1"); let length = size
        let s = socket(AF_INET, SOCK_DGRAM, 0); defer { close(s) }; let ok = withUnsafeMutablePointer(to: &to) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, length) } } == 0 && withUnsafeMutablePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(s, $0, &size) } } == 0
        let proxy = state("State:/Network/Global/Proxies"), isPlain = (!ok || from.sin_addr.s_addr == inet_addr(n.address ?? "")) && !["HTTPSEnable", "SOCKSEnable", "ProxyAutoConfigEnable"].contains { proxy[$0] as? Int == 1 }
        #expect((mark == UInt64(bitPattern: Int64((mine["NetworkSignature"] as? NSString)?.hash ?? 0))) == isPlain); #expect(Network.read(nil)?.mark == mark, "没变就一直是它")
    }
    /// 重启路由器、重新拨号，内网地址不变，公网地址常常会变
    @Test(arguments: [nil, "en7"]) func 用着用着断开过_连回来重新问(_ card: String?) async {
        let desk = Desk(), from = desk.sources(settle: 0); desk.change { $0.wired = "192.0.2.77" }; var p = plan; p.interface = card; let r = desk.start(p, from); await until { desk.found != nil }
        // 挑着看的那块还插着，不算没断
        desk.change { $0.address = nil }; await look(desk, r, &p); await until { desk.found == nil }; #expect(desk.found == nil); desk.change { $0.address = "192.0.2.5" }; await look(desk, r, &p); await until { desk.found != nil }; #expect(desk.found == "203.0.113.2" && desk.asked == 2); r.stop()
    }
    /// 问一次要几秒，回来时对不上，问到的就是上一个网络的
    @Test func 问着的时候换了网_问到的不要() async {
        let desk = Desk(), from = desk.sources(); desk.change { $0.isSlow = true }; var p = plan; let r = desk.start(p, from); await until { desk.asked == 1 }
        let tapped = Task { await r.findNow()?.address }; await until { desk.asked == 2 }; desk.change { $0.address = "192.0.2.6" }; await look(desk, r, &p)
        // 问是这一拍中间问的，读数要等这一拍走完才送出来，两样都要等
        await until { desk.asked == 3 && desk.now.network.address == "192.0.2.6" }; #expect(desk.asked == 3 && desk.now.network.address == "192.0.2.6")
        // 前两回都是换网之前问的，点“查”的那一回也不给他看旧的
        desk.change { $0.isSlow = false }; #expect(await tapped.value == nil); await until { desk.found != nil }; await wait(1.3); #expect(desk.found == "203.0.113.3" && desk.asked == 3)
        #expect(await r.findNow()?.address == "203.0.113.4"); await until { desk.found == "203.0.113.4" }; #expect(desk.found == "203.0.113.4", "没换网的，点了就有"); r.stop()
    }
    /// 睡下时也一样：醒来答的可能已经是另一个地方的
    @Test(arguments: ["关了网络", "睡下了"]) func 不在看的时候答的_不要(_ how: String) async {
        let desk = Desk(), from = desk.sources(); desk.change { $0.isSlow = true }; var p = plan; let r = desk.start(p, from); await until { desk.asked == 1 }
        if how == "睡下了" { r.stop() } else { p.off = [.network]; r.follow(p) }; desk.change { $0.isSlow = false }; await wait(1.5); #expect(desk.found == nil && from.last.withLock { $0 } == nil && desk.asked == 1); r.stop()
    }
    /// 暂停着、还没开始读时点了也查得到，只是没有读数可留
    @Test func 点了查_查到的留在读数里() async {
        let desk = Desk(), feed = Feed(), page = NSObject(), s = Sampler(feed: feed, always: false, from: desk.sources()); feed.need([.basics], for: page); #expect(await s.findAddress()?.address == "203.0.113.1"); s.start(); await until { feed.now.network.address != nil }; #expect(feed.now.network.address != nil && feed.now.network.publicAddress == nil)
        #expect(await s.findAddress()?.address == "203.0.113.2"); await until { feed.now.network.publicAddress != nil }; #expect(feed.now.network.publicAddress == "203.0.113.2" && feed.now.network.country == "CN" && desk.asked == 2); s.stop()
    }
    /// 断着的时候才打开定时查：过一会儿再看，不是等到明天
    @Test func 断着网打开定时查_通了就问() async {
        let desk = Desk(), isUp = OSAllocatedUnfairLock(initialState: true); var from = desk.sources(), p = plan; from.ping = { _ in isUp.withLock { $0 } ? 10 : nil }; p.publicIP = .onTap; p.ping = "192.0.2.1"; p.needs = [.ping]
        let r = desk.start(p, from); await until { desk.now.network.ping != nil }; isUp.withLock { $0 = false }; await until { desk.now.network.isOnline == false }; #expect(desk.now.network.isOnline == false, "网卡还连着，外面不通")
        p.publicIP = .daily; r.follow(p); await wait(1.3); #expect(desk.asked == 0); isUp.withLock { $0 = true }; await until { desk.found != nil }; #expect(desk.found == "203.0.113.1" && desk.asked == 1); r.stop()
    }
}
