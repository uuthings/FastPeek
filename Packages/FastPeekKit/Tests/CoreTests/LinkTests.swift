import Foundation
import Testing
@testable import Core

@Suite @MainActor struct 两个程序说话 {
    /// 起个别处用不到的名字，设置存进临时目录，用完删
    private func scratch() -> (String, UserDefaults, () -> Void) {
        let id = "fastpeek.test.\(UUID().uuidString)", path = URL.temporaryDirectory.appending(path: id).path, d = UserDefaults(suiteName: path)!
        return (id, d, { d.removePersistentDomain(forName: path); try? FileManager.default.removeItem(atPath: path + ".plist") })
    }
    private func until(_ ok: () -> Bool) async throws { for _ in 0..<1000 where !ok() { try await Task.sleep(for: .milliseconds(20)) } }

    /// 他去系统设置里打开了通知，回到大窗口：要重新问一次，常驻程序看一眼再答
    @Test func 回到大窗口时再问一次() async throws {
        let (id, d, clean) = scratch(); defer { clean() }
        let agent = AgentLink(owner: true, id: id, defaults: d); var now = AgentState.Access.denied, asked = 0
        agent.onHello = { [weak agent] in asked += 1; agent?.set { $0.notices = now } }
        let window = AgentLink(owner: false, id: id, defaults: d); try await until { window.state.notices == .denied }; #expect(window.state.notices == .denied && asked == 1)
        now = .allowed; window.look(); try await until { window.state.notices == .allowed }; #expect(window.state.notices == .allowed && asked == 2)
        agent.look(); try await Task.sleep(for: .milliseconds(60)); #expect(asked == 2, "常驻程序自己不用问")
    }
    /// 状态没变也算答了；它没在跑，等够了要说得出来
    @Test func 请它做的事_有没有回音() async throws {
        let (id, d, clean) = scratch(); defer { clean() }; var heard: [AgentState.Ask] = [], said: [String] = []
        let window = AgentLink(owner: false, id: id, defaults: d); window.patience = 0.2
        window.ask(.tryAlert) { said.append("试 \($0)") }; window.look { said.append("看 \($0)") }; #expect(said.isEmpty); try await until { said.count == 2 }; #expect(said.sorted() == ["看 false", "试 false"])
        var agent: AgentLink? = AgentLink(owner: true, id: id, defaults: d); agent?.onAsk = { heard.append($0) }; let was = window.state; said = []
        // 电脑忙时回音要好几秒
        window.patience = 60; window.ask(.login) { said.append("\($0) \(heard)") }; try await until { !said.isEmpty }; #expect(said == ["true \([AgentState.Ask.login])"] && window.state == was, "它先做，再答")
        window.look { said.append("再问 \($0)") }; try await until { said.count > 1 }; #expect(said.dropFirst() == ["再问 true"], "答过的不再答")
        agent = nil; window.patience = 0.2; window.ask(.noLogin) { said.append("\($0)") }; try await until { said.count > 2 }; #expect(said.last == "false" && heard == [.login])
    }
    /// 听的人当场又改了一次，存下来的得是后一份
    @Test func 听的人又改了一次_存的是最后那份() {
        let (id, d, clean) = scratch(); defer { clean() }
        let agent = AgentLink(owner: true, id: id, defaults: d); agent.onChange = { [weak agent] in agent?.set { $0.localNetwork = .denied } }
        agent.set { $0.localNetwork = .allowed }; #expect(agent.state.localNetwork == .denied); #expect(AgentLink(owner: true, id: id, defaults: d).state.localNetwork == .denied)
    }
}
