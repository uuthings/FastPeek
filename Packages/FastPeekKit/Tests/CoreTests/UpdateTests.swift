import Foundation
import Testing
@testable import Core

@Suite struct 什么时候查新版 {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }
    /// 问一次要不要查，顺便让它记下欠没欠着
    func ask(_ c: inout UpdateClock, _ minutes: Double, online: Bool = true, back: Bool = false) -> Bool { c.shouldCheck(at(minutes), online: online, back: back) }

    @Test func 从没查过就查_查成以后隔一天() {
        var c = UpdateClock(); #expect(c.due(t0)); c.succeeded(t0)
        #expect(!c.due(at(1)) && !c.due(at(24 * 60 - 1)) && c.due(at(24 * 60)))
    }
    @Test func 没查成越等越久_最多四小时() {
        var c = UpdateClock(), now = t0, gaps: [Double] = []
        for _ in 0..<5 { c.failed(now, network: false); gaps.append(c.retry!.timeIntervalSince(now) / 60); now = c.retry! }
        #expect(gaps == [15, 60, 240, 240, 240])
        c.succeeded(now); #expect(c.fails == 0 && c.retry == nil && c.good == now)
    }
    @Test func 每次打开都查一次_不管上次什么时候() {
        var c = UpdateClock(); c.succeeded(t0); func opened(_ online: Bool) -> Bool { c.shouldCheck(at(5), online: online, back: false, opened: true) }
        #expect(opened(true) && !c.waiting); #expect(!opened(false) && c.waiting, "没网就欠着"); let back = c.shouldCheck(at(6), online: true, back: true); #expect(back, "网一通就补上")
    }
    @Test func 以后再说的那一版不再提_再出新的才提() {
        var s = UpdateState(); #expect(s.fresh == nil); s.found = .init(version: "0.2.0", build: "20", notes: "", bytes: 0); #expect(s.fresh?.build == "20")
        let old = s; s.skipped = "20"; #expect(s.fresh == nil && s.kept(from: old)?.skipped == "20"); s.found = .init(version: "0.2.1", build: "21", notes: "", bytes: 0); #expect(s.fresh?.build == "21"); s.phase = .loading; #expect(s.fresh == nil, "已经在下了，不用再提")
    }
    @Test func 换好了的那句留到看过为止() {
        var s = UpdateState(); let old = s; s.swapped = .init(version: "0.2.0", build: "20", notes: "快了", bytes: 0); #expect(s.kept(from: old)?.swapped?.version == "0.2.0" && s.fresh == nil)
        let again = s; s.swapped = nil; let kept = s.kept(from: again); #expect(kept != nil && kept?.swapped == nil)
    }
    @Test func 刚换上的那一版_看过更新内容就不再提() {
        var s = UpdateState(); #expect(s.news == nil); s.skipped = "19"; #expect(s.news == nil); s.swapped = .init(version: "0.2.0", build: "20", notes: "快了", bytes: 0); #expect(s.news?.build == "20"); s.phase = .checking; #expect(s.news?.build == "20", "后台在查时不能闪没")
        s.skipped = "20"; #expect(s.news == nil && s.swapped?.build == "20", "“关于”页那句还在")
    }
    @Test func 没成的那句不存() { var s = UpdateState(); let old = s; s.trouble = .init("没查成，连不上网", "连上网以后再试一次", .check); #expect(s.kept(from: old) == nil && s.trouble?.title == "没查成，连不上网") }
    @Test @MainActor func 几处都能听() {
        final class Who {}; let l = UpdateLink(showing: UpdateState()); var a = 0, b = 0, who: Who? = Who(); l.onChange = { a += 1 }; l.on(who!) { b += 1 }
        l.set { $0.phase = .checking }; #expect(a == 1 && b == 1); who = nil; l.set { $0.phase = .idle }; #expect(a == 2 && b == 1)
    }
    @Test func 没查成不改上次成功的时间() { var c = UpdateClock(); c.succeeded(t0); c.failed(at(24 * 60), network: true); #expect(c.good == t0) }
    /// 服务器一整天都不通，常驻着每分钟问一次“要不要查”，一天里真去查的次数
    @Test func 服务器一天不通_只查八次() {
        var c = UpdateClock(), count = 0
        for m in 0..<(24 * 60) where c.shouldCheck(at(Double(m)), online: true, back: false) { count += 1; c.failed(at(Double(m)), network: true) }
        #expect(count == 8)
    }
    @Test func 退出重开接着等() throws {
        var c = UpdateClock(); c.failed(t0, network: true)
        var again = try JSONDecoder().decode(UpdateClock.self, from: JSONEncoder().encode(c))
        let early = ask(&again, 2), late = ask(&again, 16); #expect(!early && late)
    }
    @Test func 没网先欠着_网通了补查一次() {
        var c = UpdateClock(); c.succeeded(t0)
        let off = ask(&c, 25 * 60, online: false), owed = c.waiting, on = ask(&c, 25 * 60 + 1, back: true); #expect(!off && owed && on)
        c.succeeded(at(25 * 60 + 1)); let again = ask(&c, 25 * 60 + 2, back: true); #expect(!again)
    }
    @Test func 因为没网没查成的_网一通就补_签名不对的照样等() {
        var a = UpdateClock(); a.failed(t0, network: true); let first = ask(&a, 1, back: true); #expect(first)
        var b = UpdateClock(); b.failed(t0, network: false); let second = ask(&b, 1, back: true); #expect(!second)
    }
    @Test func 时间往回调过也查() {
        var c = UpdateClock(); c.succeeded(at(10_000)); #expect(c.due(t0))
        var d = UpdateClock(); d.failed(at(10_000), network: false); #expect(d.due(t0))
    }
}

@Suite(.serialized) @MainActor struct 两个程序说更新的事 {
    @Test func 大窗口说要查_常驻程序说查到了() async throws {
        // 名字写成路径，存到临时目录里，不在偏好设置里留东西
        let id = "com.uuthings.fastpeek.test.\(UUID().uuidString)", file = URL.temporaryDirectory.appending(path: id), d = UserDefaults(suiteName: file.path)!
        defer { d.removePersistentDomain(forName: file.path); try? FileManager.default.removeItem(atPath: file.path + ".plist") }
        let agent = UpdateLink(owner: true, id: id, defaults: d); var heard: [UpdateState.Ask] = []
        agent.onAsk = { heard.append($0) }
        let window = UpdateLink(owner: false, id: id, defaults: d); window.ask(.check)
        for _ in 0..<100 where heard.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(heard == [.check])
        agent.set { $0.phase = .loading; $0.done = 0.4; $0.found = .init(version: "0.2.0", build: "2", notes: "", bytes: 1e6) }
        for _ in 0..<100 where window.state.phase != .loading { try await Task.sleep(for: .milliseconds(20)) }
        #expect(window.state == agent.state && window.state.done == 0.4)
        // 下次开起来只记得查到了哪一版，不会以为还在下载
        #expect(UpdateLink(owner: true, id: id, defaults: d).state.found?.version == "0.2.0" && UpdateLink(owner: true, id: id, defaults: d).state.phase == .idle)
    }
}
