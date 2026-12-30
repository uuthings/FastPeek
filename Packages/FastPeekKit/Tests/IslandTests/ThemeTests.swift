import AppKit
import Testing
@testable import Core
@testable import Island
import Kit

/// 系统是浅是深各来一遍，只改软件里的主题，看岛和球听谁的
extension 岛和球跟着变 {
    /// 底板现在什么颜色
    private static func paper(_ p: Perch) -> CGColor? {
        var m = p.floater.body.map { Swift.Mirror(reflecting: $0) }
        while let x = m { if let l = x.children.first(where: { $0.label == "skin" })?.value as? CAShapeLayer { return l.fillColor }; m = x.superclassMirror }; return nil
    }
    @Test(arguments: [false, true], [IslandStyle.band, .apart, .bare]) func 深浅听软件的_不听系统(_ system: Bool, _ style: IslandStyle) {
        _ = NSApplication.shared; let was = NSApp.appearance; defer { NSApp.appearance = was }; NSApp.appearance = NSAppearance(named: system ? .darkAqua : .aqua)
        // 有刘海、没刘海各一块
        for d in [Bench.inner, Bench.outer] {
            let b = Bench { $0.islandStyle = style }; b.plug([d]); defer { b.floats.stop() }
            func see(_ what: Comment, island: Bool, ball: Bool) {
                #expect(b.island.floater.body?.ink.isDark == island && b.ball.floater.body?.ink.isDark == ball, what)
                // 收着时：围着刘海连成一条的总是黑的，别的跟着软件；展开以后都跟着软件
                let black = style == .band && d.field.notch != nil, paper = Self.paper(b.island)
                #expect(paper == (black || island ? Ink.island : Ink.light).paper, what)
                b.island.peek(); #expect(b.island.mode == .open && Self.paper(b.island) == (island ? Ink.island : Ink.light).paper, what); b.island.shrink(); #expect(b.island.mode == .compact)
            }
            see("没选过，跟着系统", island: system, ball: system)
            for dark in [true, false, true, false] { b.store.edit { $0.theme = dark ? .dark : .light }; see("软件 \(dark ? "深" : "浅")", island: dark, ball: dark) }
            b.store.edit { $0.theme = .dark; $0.islandTheme = .light }; see("岛单独定成浅的", island: false, ball: true)
            b.store.edit { $0.islandTheme = .follow; $0.ballTheme = .light }; see("球单独定成浅的", island: true, ball: false)
        }
    }
}
