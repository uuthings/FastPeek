import AppKit
@testable import Core
import Fixture
import Kit
@testable import ProcsPage
import Testing

/// 换一次页就建一页，漏一块就越用越大
@Suite struct 进程页关掉 {
    @Test func 页关了都放掉() {
        let feed = Fixture.busy.feed(), store = SettingsStore(inMemory: Settings()), left = NSHashTable<NSView>.weakObjects()
        func note(_ v: NSView) { left.add(v); v.subviews.forEach(note) }
        autoreleasepool {
            let p: WindowPane = ProcsPane(feed: feed, ink: .light, store: store); feed.need(p.needs, for: p); p.refresh(feed); feed.push(feed.procs); feed.push(feed.now); p.refresh(feed)
            store.edit { $0.perCoreCPU = true; $0.fahrenheit = true }; p.refresh(feed)
            // 开着详情、问着一句、冒着一句话时关的，也不能剩下
            let page = p as! ProcsPane, s = page.sheet, one = s.roster.lines.first { $0.can(.quit) }!; s.act(.info, one.key, .icon); note(p); s.act(.kill, one.key, .icon); note(p); s.onSay?("示例"); note(p); #expect(left.count > 30)
            let talks = { @MainActor in Views.layers(page.toast).contains { $0 is TextLine } }; #expect(talks() && s.asking != nil); feed.need([], for: p); p.leave(); #expect(s.asking == nil && !talks())
        }
        #expect(left.allObjects.isEmpty, "\(Set(left.allObjects.map { "\(type(of: $0))" }))")
    }
}
