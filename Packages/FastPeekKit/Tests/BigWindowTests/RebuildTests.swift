import AppKit
import Fixture
import Kit
import Testing
@testable import BigWindow
@testable import Core
@testable import WindowPages

/// 在“通用”里换语言、换主时区，整页重搭。系统会往滚动框里多塞自己的视图，刚搭好的那份还没有，照第几个去找就找错了
extension 大窗口 { @Suite struct 设置页重搭 {
    @Test func 选完重搭_键盘和滚动还在() throws {
        let feed = Fixture.idle.feed(), store = SettingsStore(inMemory: Settings()), agent = AgentLink(showing: AgentState()), log = StressLog(folder: URL(filePath: "/dev/null/x"))
        let c = WindowController(feed: feed, store: store, history: History(path: "/dev/null/没有", readOnly: true)) { page in
            settingsPage(page, feed: feed, ink: light, store: store, agent: agent, update: UpdateLink(showing: UpdateState()), stress: log, history: { History(path: "/dev/null/x", readOnly: true) })
        }
        c.window.setFrameAutosaveName(""); c.show(.general); c.window.setContentSize(NSSize(width: c.window.contentView!.frame.width, height: 480))
        func field() throws -> CityFinder { try #require(all(c.window.contentView!).compactMap { $0 as? CityFinder }.first) }
        func scroll() throws -> NSScrollView { let f = try field(); return try #require(all(c.window.contentView!).compactMap { $0 as? NSScrollView }.first { f.isDescendant(of: $0) }) }
        for (words, name) in [("首尔", "首尔"), ("", ""), ("旧金山", "旧金山"), ("system", "跟随系统")] {
            let old = try field(), box = try scroll(); old.focus(); _ = old.onKey?(.down)
            if words.isEmpty { _ = old.onKey?(.down) } else { old.text = words; old.onChange?(words) }
            box.contentView.scroll(to: CGPoint(x: 0, y: 40)); let top = box.contentView.bounds.minY; #expect(top > 0, "这一页要滚得动")
            #expect(old.onKey?(.enter) == true); let said = old.text; #expect(name.isEmpty || said == name); c.rebuild()
            let new = try field(); #expect(new !== old && new.isEditing && new.text == said, "\(words) \(new.isEditing) \(new.text)"); let now = try scroll().contentView.bounds.minY; #expect(now == top, "\(now) \(top)")
            // 单子点开时才挂到纸上：没有自己又点开；接着按向下还能用
            let paper = try #require(new.enclosingScrollView?.documentView); #expect(paper.subviews.count == 1); _ = new.onKey?(.down); #expect(paper.subviews.count == 2 && new.onKey?(.escape) == true && paper.subviews.count == 1)
        }
        c.window.close()
    }
} }
