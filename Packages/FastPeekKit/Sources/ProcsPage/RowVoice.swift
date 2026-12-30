import AppKit
import Core
import Kit

/// 给读屏软件的一行。表是自己画的，系统看不见行，得一行一个告诉它；没有读屏软件来问，一个都不建。
/// 系统没标明这些方法在哪个线程叫，实际都在主线程。
nonisolated final class RowVoice: NSAccessibilityElement {
    private let key: Roster.Key
    private nonisolated(unsafe) weak var sheet: Sheet?
    init(_ key: Roster.Key, _ sheet: Sheet) { self.key = key; self.sheet = sheet; super.init() }
    private func ask<T: Sendable>(_ f: @MainActor (Sheet, Roster.Line) -> T?) -> T? {
        guard let sheet else { return nil }
        return MainActor.assumeIsolated { [key] in sheet.line(key).flatMap { f(sheet, $0) } }
    }

    override func accessibilityParent() -> Any? { sheet }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    private var sentence: String? { ask { RowVoice.words($1, $0.roster) } }
    override func accessibilityValue() -> Any? { sentence }
    override func isAccessibilitySelected() -> Bool { ask { $0.picked == $1.key } ?? false }
    override func accessibilityFrame() -> NSRect {
        ask { s, l in s.window?.convertToScreen(s.convert(CGRect(x: Grid.left, y: l.y, width: Grid.right - Grid.left, height: l.height), to: nil)) } ?? .zero
    }
    override func accessibilityPerformPress() -> Bool {
        ask { s, l in if l.kids > 0 { s.toggle(l.key.app) } else { s.pick(l.key, reveals: true) }; return true } ?? false
    }
    /// 和操作列是同一份，都先问一句
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        (ask { s, l in Tool.allCases.filter(l.can).map { ($0, s.title($0, l)) } } ?? []).map { t, name in
            NSAccessibilityCustomAction(name: name) { [weak self] in self?.ask { s, l in s.act(t, l.key, .key); return true } ?? false }
        }
    }

    /// 一行念成一句：名字，各列的数，开了多久
    @MainActor static func words(_ l: Roster.Line, _ r: Roster) -> String {
        var s = [l.whose.map { L("%@，属于 %@", l.proc.name, $0) } ?? l.proc.name]
        if l.kids > 0 { s.append(l.isOpen ? L("%d 个进程，已展开", l.kids) : L("%d 个进程", l.kids)) }
        if !l.ports.isEmpty { s.append(Ports.names(l.ports.map(\.number), most: 8)) }
        if l.state == .ended { return (s + [l.ending]).joined(separator: L("，")) }
        if l.state == .stuck { s.append(L("未退出")) }
        if !l.ports.isEmpty { s.append(Column.reach.title + " " + Ports.reach(l.isExposed)) }
        for c in r.choice.kind.columns { if let k = c.rank { s.append(c.title + " " + (r.value(l.proc, c).map { Format.by(k, $0).text } ?? L("无法读取"))) } }
        if let t = l.proc.started { s.append(L("已运行 %@", Roster.age(r.time.timeIntervalSince(t)))) }
        if let why = l.refusal { s.append(why) }
        return s.joined(separator: L("，"))
    }
}
