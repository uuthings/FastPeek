import AppKit
@testable import Core
import Fixture
@testable import Kit
import Testing
@testable import WindowPages

@Suite struct 第一次打开的小窗 {
    private let store = SettingsStore(inMemory: Settings()), feed = Fixture.idle.feed()
    private func tile(_ name: String, _ c: HelloCard) -> Tile { all(Tile.self, in: c).first { $0.accessibilityLabel() == name }! }
    private func outside() -> [Bool] { [store.value.iconOn, store.value.islandOn, store.value.ballOn] }

    /// 一开始只有图标。勾了哪样，外面马上就有哪样；只剩一样时去不掉，停上去说为什么
    @Test func 三样随便勾_至少留一样() {
        let c = HelloCard(ink: .light, store: store, login: true), names = ["菜单栏图标", "灵动岛", "吸附球"], tiles = names.map { tile($0, c) }; func on() -> [Bool] { tiles.map(\.isOn) }; func last() -> [Bool] { tiles.map { $0.tipText == "至少选择一项" && $0.accessibilityHelp()?.hasSuffix("至少选择一项") == true } }
        #expect(on() == [true, false, false] && outside() == on() && last() == [true, false, false] && tiles.allSatisfy { $0.accessibilityRole() == .checkBox }); press("菜单栏图标", in: c); #expect(outside() == [true, false, false])
        press("灵动岛", in: c); press("吸附球", in: c); #expect(on() == [true, true, true] && outside() == on() && last() == [false, false, false]); press("菜单栏图标", in: c); press("灵动岛", in: c); #expect(on() == [false, false, true] && last() == on()); press("吸附球", in: c); #expect(outside() == [false, false, true])
        // 设置窗口里改了，这里也跟着
        store.edit { $0.islandOn = true }; #expect(on() == [false, true, true] && last() == [false, false, false])
    }
    /// 一句一句都写得全，卡片一样高，下面那张卡和按钮都在窗里
    @Test(arguments: [Language.zh, .en], [true, false]) func 摆得下(_ l: Language, _ notch: Bool) throws {
        try speak(l); let was = DisplayPane.hasNotch; defer { Tongue.use(.zh); DisplayPane.hasNotch = was }; DisplayPane.hasNotch = { _ in notch }; let c = HelloCard(ink: .light, store: store, login: true, feed: feed), tiles = all(Tile.self, in: c); #expect(cut(c).isEmpty, "\(cut(c))"); #expect(Set(tiles.map(\.frame.height)).count == 1 && tiles.count == 3)
        for r in all(SettingRow.self, in: c) { if let bad = squeezed(r) { Issue.record("\(bad)") } }; let at = c.subviews.map(\.frame); #expect(at.allSatisfy { c.bounds.insetBy(dx: 24, dy: 20).contains($0) }, "\(at)")
    }
    /// 回车一直是“好了”。答过才算数，登录时打开交给常驻程序去办
    @Test func 回车就是好了() {
        var asked: [AgentState.Ask] = [], done = 0; let agent = AgentLink(showing: AgentState()); agent.onAsk = { asked.append($0) }; func open() -> Hello { let h = Hello(store: store, agent: agent, feed: feed); h.onDone = { done += 1 }; return h }
        func enter(_ h: Hello) { h.window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!) }
        let a = open(); #expect(!feed.needs.isEmpty && !store.value.greeted); enter(a); #expect(store.value.greeted && asked == [.login] && done == 1 && feed.needs.isEmpty)
        // 关掉“登录时自动打开”的，就不去登记；有新版怎么办，选了马上记下
        let b = open(), c = b.window.contentView!; press("登录时打开", in: c); all(Choice.self, in: c)[0].take(1); #expect(store.value.update == .off && all(Choice.self, in: c)[0].accessibilityValue() as? String == "不更新" && all(Choice.self, in: c)[0].accessibilityHelp()?.hasPrefix("不自动检查") == true); press("完成", in: c); #expect(asked == [.login] && done == 2)
    }
}
