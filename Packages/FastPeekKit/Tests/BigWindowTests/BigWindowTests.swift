import AppKit
import Fixture
import Kit
import Testing
@testable import BigWindow
@testable import Core

/// 换种语言，英文表用源码里那份。只拷了 Packages 去别处跑就没有它：英文的算不过，别把整套带崩
func speak(_ l: Language) throws { _ = l == .zh ? Tongue.use(l) : Tongue.use(l, in: try #require(Bundle(path: #filePath.components(separatedBy: "/Packages/")[0] + "/App/Shared"), "要带上 App/Shared")) }

/// 大窗口浅色的那套颜色
let light = Ink.window(dark: false)

/// 界面里的东西按读屏软件念的名字找
func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
func find(_ name: String, _ role: NSAccessibility.Role? = nil, in v: NSView) -> NSView? { all(v).first { $0.isAccessibilityElement() && $0.accessibilityLabel() == name && (role == nil || $0.accessibilityRole() == role) } }
func value(_ name: String, _ role: NSAccessibility.Role? = nil, in v: NSView) -> Int? { find(name, role, in: v)?.accessibilityValue() as? Int }
func press(_ name: String, _ role: NSAccessibility.Role? = nil, in v: NSView) { _ = find(name, role, in: v)?.accessibilityPerformPress() }
extension TextLine {
    /// 一行字由哪几截拼的。画上去的字不给别处读，只好这样掏
    var bits: [Run] { Swift.Mirror(reflecting: self).children.first { $0.label == "runs" }?.value as? [Run] ?? [] }
    var isBold: Bool { bits.contains { $0.font == Fonts.text(Size.note, .semibold) } }
}
/// 一行字写的什么，放不下截掉了的末尾是“…”
func text(_ l: TextLine) -> String { l.bits.map { ($0.text as NSString).size(withAttributes: [.font: $0.font]).width > $0.limit ? $0.text + "…" : $0.text }.joined() }
/// 画面上看得见的字
func words(_ v: NSView) -> [String] {
    func runs(_ l: CALayer) -> [String] {
        if l.isHidden || l.delegate is NSView { return [] }
        return (l as? TextLine).map { [text($0)] } ?? (l.sublayers ?? []).flatMap(runs)
    }
    return v.isHidden ? [] : (v.layer?.sublayers ?? []).flatMap(runs) + v.subviews.flatMap(words)
}
func key(_ code: UInt16, _ v: NSView, _ mods: NSEvent.ModifierFlags = []) { v.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!) }

/// 系统摆出窗口以前，要挑一个接键盘的。测试里不摆出来，单叫这一步。没公开的，不一定每版系统都有
nonisolated private let pick = NSSelectorFromString("_setUpFirstResponder"), hasPick = NSWindow.instancesRespond(to: pick)

/// 历史页看到哪一样、点了哪一刻是记在类型上的，几组都会改它，所以挨个跑
@Suite(.serialized) struct 大窗口 {}

extension 大窗口 {
@Suite struct 外框 {
    private final class Page: WindowPane {
        var want: Set<Feed.Need> = [], left = 0, drawn = 0, busy = false, pointed: [WindowPane.Spot] = []
        override var needs: Set<Feed.Need> { want }
        override var isBusy: Bool { busy }
        override func leave() { left += 1 }
        override func point(to spot: WindowPane.Spot) { pointed.append(spot) }
        override func refresh(_ feed: Feed) { super.refresh(feed); drawn += 1 }
    }
    private let feed = Fixture.idle.feed(), store = SettingsStore(inMemory: Settings())
    /// 给一个只有进程、机身、读数、关于四页的窗口，不显示出来
    private func open(history: @escaping () -> History = { History(path: "/dev/null/没有", readOnly: true) }, made: @escaping (Page) -> Void = { _ in }) -> WindowController {
        let c = WindowController(feed: feed, store: store, history: history()) { [feed, store] page in
            guard [.procs, .body, .reads, .me].contains(page) else { return nil }
            let p = Page(feed: feed, ink: light, store: store); p.want = page == .procs ? [.basics, .procs, .systemMemory] : [.sensors]; made(p); return p
        }
        c.window.setFrameAutosaveName(""); return c
    }

    @Test func 换页时要读的跟着换_关窗全停() {
        var made: [Page] = [], closed = 0; let c = open(made: { made.append($0) }); c.onClose = { closed += 1 }
        c.show(.procs); #expect(feed.needs == [.basics, .procs, .systemMemory] && c.window.title == WindowPage.procs.name && made[0].drawn == 1)
        c.show(.body); #expect(feed.needs == [.sensors] && made[0].left == 1 && made[0].superview == nil && made[1].left == 0)
        feed.push(feed.now); #expect(made[1].drawn == 2 && made[0].drawn == 1)
        c.window.close(); #expect(feed.needs.isEmpty && made[1].left == 1 && closed == 1)
        c.show(.procs); #expect(made.count == 3 && feed.needs.contains(.procs)); press(WindowPage.procs.name, in: c.window.contentView!); #expect(made.count == 3, "点已经在看的那页，不用重来"); c.window.close()
    }
    /// 页里点了“前往”：换到那一页，停在那一块。窗口还没开的也一样
    @Test func 前往别的页() {
        var made: [Page] = []; let c = open(made: { made.append($0) }); c.show(.me, to: .news); #expect(made.count == 1 && made[0].pointed == [.news]); made[0].onGo?(.reads, .pace)
        #expect(c.window.title == WindowPage.reads.name && made.count == 2 && made[0].left == 1 && made[1].pointed == [.pace] && made[0].pointed == [.news]); c.show(.reads); #expect(made.count == 3 && made[2].pointed.isEmpty, "没说停哪的，照旧从头打开"); c.window.close()
    }
    /// 要的几样都关着时，一份数也不来，等不到下一份再改
    @Test func 看着的换了_当场就去要() {
        var page: Page!; let c = open(made: { page = $0 }); c.show(.body); let n = page.drawn; page.want = [.basics]; #expect(feed.needs == [.sensors]); page.onNeeds?(); #expect(feed.needs == [.basics] && page.drawn == n + 1); c.window.close()
        let h = WindowController(feed: feed, store: store, history: History(path: "/dev/null/没有", readOnly: true)) { _ in nil }; h.window.setFrameAutosaveName(""); HistoryPane.look(.cpuTemperature); h.show(.history); #expect(feed.needs == [.sensors]); press("CPU", .radioButton, in: h.window.contentView!); #expect(HistoryPane.kept.metric == .cpu && feed.needs == [.basics, .sensors]); h.window.close()
    }
    /// 停在不用读数的页（世界时钟）时没有新的数，只有钟每分钟拨一次
    @Test func 有新的数_钟走了_都重画() {
        var page: Page!; let c = open(made: { page = $0 }); c.show(.procs); var n = page.drawn
        feed.push(feed.now); #expect(page.drawn == n + 1); n = page.drawn; feed.turn(to: feed.now.time + 60); #expect(page.drawn == n + 1); c.window.close()
    }
    @Test func 历史库看到历史页才打开_关窗就放掉() {
        weak var h: History?; var times = 0; let c = open(history: { times += 1; let x = History(path: "/dev/null/没有", readOnly: true); h = x; return x })
        c.show(.procs); #expect(times == 0); autoreleasepool { c.show(.history); c.show(.display); c.show(.history) }; #expect(times == 1 && h != nil)
        autoreleasepool { c.window.close() }; #expect(h == nil)
    }
    @Test func 关窗以后页都放掉了() {
        weak var page: NSView?, nav: NSView?; let c = open()
        autoreleasepool { for p in WindowPage.allCases { c.show(p) }; let root = c.window.contentView!; nav = root.subviews.first; page = root.subviews.last; #expect(root.subviews.count == 2); c.window.close() }
        #expect(page == nil && nav == nil)
    }
    /// 还开着提醒或欢迎的小窗时，关了大窗口程序不退，再打开用的是同一个窗口
    @Test func 关了再开_导航还点得动() throws {
        let c = open()
        for _ in 0..<2 {
            c.show(.procs); let root = try #require(c.window.contentView), b = try #require(find(WindowPage.body.name, in: root)), hit = root.hitTest(b.convert(NSPoint(x: b.bounds.midX, y: b.bounds.midY), to: root.superview))
            #expect(hit === b || hit?.isDescendant(of: b) == true); #expect(root.subviews.first?.frame.height == root.frame.height); c.window.close()
        }
    }
    /// 收进程序坞、⌘H 以后，窗口也说自己没显示，可那和刚打开还没露面不一样
    @Test func 露过面以后看不见了就停_露出来再接着() {
        var seen = false; let m = class_getInstanceMethod(NSWindow.self, #selector(getter: NSWindow.occlusionState))!, now: @convention(block) (AnyObject) -> UInt = { _ in seen ? NSWindow.OcclusionState.visible.rawValue : 0 }
        let was = method_setImplementation(m, imp_implementationWithBlock(now)); defer { method_setImplementation(m, was) }
        var page: Page!; let c = open(made: { page = $0 }); func look(_ s: Bool) { seen = s; c.windowDidChangeOcclusionState(Notification(name: NSWindow.didChangeOcclusionStateNotification)) }
        c.show(.procs); #expect(feed.needs.contains(.procs) && page.drawn == 1, "第一眼就要有数"); look(true); var n = page.drawn; feed.push(feed.now); #expect(page.drawn == n + 1)
        look(false); n = page.drawn; feed.push(feed.now); feed.turn(to: feed.now.time + 60); #expect(feed.needs.isEmpty && page.drawn == n)
        look(true); #expect(feed.needs.contains(.procs) && page.drawn == n + 1); look(false); c.window.close()
        c.show(.body); #expect(feed.needs == [.sensors] && page.drawn == 1, "关了再开，又是第一眼"); c.window.close()
    }
    @Test func 换深浅色整块重建_还在原来那页() async throws {
        var made: [Page] = []; let c = open(made: { made.append($0) }); c.window.appearance = NSAppearance(named: .aqua); c.show(.body); let light = c.window.contentView!
        c.window.appearance = NSAppearance(named: .darkAqua); try await Task.sleep(for: .milliseconds(50))
        #expect(c.window.contentView !== light && c.window.contentView!.subviews.count == 2 && c.window.backgroundColor.cgColor == Ink.window(dark: true).page); #expect(made.count == 2 && made[0].left == 1 && feed.needs == [.sensors] && c.window.title == WindowPage.body.name)
        c.window.appearance = NSAppearance(named: .aqua); try await Task.sleep(for: .milliseconds(50)); #expect(made.count == 3 && c.window.backgroundColor.cgColor == Ink.window(dark: false).page); c.window.close()
    }
    /// 设置里挑浅、深，不看系统；挑回“跟着系统”就又听系统的
    @Test func 设置里换了深浅_开着的窗口当场换() async throws {
        store.edit { $0.theme = .light }; let c = open(); #expect(c.window.appearance?.name == .aqua); c.show(.body); store.edit { $0.theme = .dark }; try await Task.sleep(for: .milliseconds(50))
        #expect(c.window.appearance?.name == .darkAqua && c.ink.isDark && c.window.backgroundColor.cgColor == Ink.window(dark: true).page && c.window.title == WindowPage.body.name); store.edit { $0.theme = .follow }; #expect(c.window.appearance == nil); c.window.close()
    }
    @Test func 换了语言重搭_还在原来那页_关着的窗口不动() {
        var made = 0; let c = open(made: { _ in made += 1 }); c.rebuild(); #expect(made == 0 && c.window.contentView?.subviews.isEmpty != false); c.show(.body); let old = c.window.contentView!
        c.rebuild(); #expect(made == 2 && c.window.contentView !== old && c.window.title == WindowPage.body.name && feed.needs == [.sensors]); c.window.close(); c.rebuild(); #expect(made == 2 && feed.needs.isEmpty)
    }
    /// 滚到一半、正打着字，这时换了语言或者天黑了
    @Test func 重搭以后接着_滚到哪_光标在哪() throws {
        let c = open(made: { p in
            let s = NSScrollView(frame: p.bounds), paper = NSView(frame: CGRect(x: 0, y: 0, width: 900, height: 3000)), f = NSTextField(frame: CGRect(x: 0, y: 1900, width: 90, height: 20))
            f.stringValue = "字打到一半"; paper.addSubview(NSButton(frame: CGRect(x: 0, y: 40, width: 90, height: 20))); paper.addSubview(f); s.documentView = paper; p.addSubview(s)
        })
        func box() throws -> NSScrollView { try #require(all(c.window.contentView!).compactMap { $0 as? NSScrollView }.first) }
        c.show(.procs); let old = try box(); old.contentView.scroll(to: CGPoint(x: 0, y: 1500)); #expect(c.window.makeFirstResponder(old.documentView!.subviews[1])); (c.window.firstResponder as? NSTextView)?.setSelectedRange(NSRange(location: 3, length: 0))
        c.rebuild(); let new = try box(), e = try #require(c.window.firstResponder as? NSTextView); #expect(new !== old && new.contentView.bounds.minY == 1500 && e.delegate as? NSView === new.documentView!.subviews[1] && e.selectedRange() == NSRange(location: 3, length: 0))
        // 换到别的页是从头看起，不带过去
        c.show(.body); #expect(try box().contentView.bounds.minY == 0); c.window.close()
    }
    /// 每一页只有一个能打字的框
    private func typing() -> WindowController { open(made: { $0.addSubview(NSTextField(frame: CGRect(x: 40, y: 80, width: 90, height: 20))) }) }
    @Test(.enabled(if: hasPick, "系统换了做法，要另想办法试")) func 打开和换页_光标不自己跑进填数框() throws {
        let c = typing(), w = c.window; func field() throws -> NSView { try #require(all(w.contentView!).first { $0 is NSTextField }) }
        c.show(.procs); w.perform(pick); #expect(w.firstResponder === w)
        // 正打着字换页、再摆出来一回、整块重搭、关了再开，都一样
        #expect(w.makeFirstResponder(try field()) && w.firstResponder is NSTextView); c.show(.body); #expect(w.firstResponder === w); w.perform(pick); #expect(w.firstResponder === w)
        c.rebuild(); w.perform(pick); #expect(w.firstResponder === w); w.close(); c.show(.procs); w.perform(pick); #expect(w.firstResponder === w)
        // 已经在打字的不抢
        #expect(w.makeFirstResponder(try field())); w.perform(pick); #expect(w.firstResponder is NSTextView); w.close()
    }
    /// 挡的只是系统自己挑的那一下，人按 Tab 还要走得进去。换了深浅、语言整块重搭过也一样：系统记着从哪走起，那一块跟着旧的没了
    @Test(.enabled(if: hasPick, "系统换了做法，要另想办法试")) func 露着时按Tab_走得进填数框_重搭过也走得动() {
        let c = typing(), w = c.window; c.show(.procs); w.perform(pick)
        let m = class_getInstanceMethod(NSWindow.self, #selector(getter: NSWindow.isVisible))!, yes: @convention(block) (AnyObject) -> Bool = { _ in true }, was = method_setImplementation(m, imp_implementationWithBlock(yes)); defer { method_setImplementation(m, was) }
        for k in ["刚打开", "重搭过"] { #expect(w.firstResponder === w); w.selectNextKeyView(nil); #expect(w.firstResponder is NSTextView, "\(k)"); w.makeFirstResponder(nil); c.rebuild() }; w.close()
    }
    /// 压力测试跑到一半，换深浅色不能把它打断
    @Test func 正忙着就先不重搭_停下再搭_换页也算停下() {
        var made: [Page] = []; let c = open(made: { made.append($0) }); c.show(.procs); let root = c.window.contentView!; made[0].busy = true
        c.rebuild(); feed.push(feed.now); #expect(made.count == 1 && made[0].left == 0 && c.window.contentView === root && made[0].drawn == 2)
        made[0].busy = false; feed.push(feed.now); #expect(made.count == 2 && made[0].left == 1 && c.window.contentView !== root); feed.push(feed.now); #expect(made.count == 2, "搭一次就够")
        let next = c.window.contentView!; made[1].busy = true; c.rebuild(); c.show(.body); #expect(made.count == 3 && made[1].left == 1 && c.window.contentView !== next && c.window.title == WindowPage.body.name && c.window.contentView!.subviews.count == 2); c.window.close()
    }

    /// 大窗口在暂停时照读，要写明历史停了
    @Test func 暂停时写明历史记到几点() async throws {
        let path = FileManager.default.temporaryDirectory.appending(path: "fastpeek-paused-\(UUID().uuidString).sqlite").path; defer { History.back.sync {}; for t in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + t) } }
        let h = History(path: path, readOnly: false), c = open(history: { History(path: path, readOnly: true) }), at = Calendar.current.startOfDay(for: Date()) - 60; var s = feed.now; s.time = at; h.add(s)
        func note(_ c: WindowController) -> String? { all(c.window.contentView!).first { $0.isAccessibilityElement() && $0.accessibilityLabel()?.hasPrefix(L("已暂停")) == true }?.accessibilityLabel() }
        c.show(.body); s.time = at + 120; feed.push(s); #expect(note(c) == nil)
        // 那一分钟还在常驻程序手里没写盘，先说期间没有记录，写下来就补上几点
        store.edit { $0.paused = true }; #expect(note(c) == L("已暂停") + L("，") + L("期间无历史记录"))
        let full = L("已暂停") + L("，") + L("历史记到 %@", L("昨天") + " " + Format.clock(at)); for _ in 0..<100 where note(c) != full { try await Task.sleep(for: .milliseconds(20)) }
        #expect(note(c) == full); c.rebuild(); #expect(note(c) == full)
        // 开窗口时就已经暂停着
        let d = open(history: { History(path: path, readOnly: true) }); d.show(.body); #expect(note(d) == full); d.window.close()
        s.time = at; feed.push(s); #expect(note(c) == L("已暂停") + L("，") + L("历史记到 %@", Format.clock(at)), "同一天的不写日子")
        // 点了去“读数”，停在刷新频率那一块；已经在那一页的不重搭
        let root = { c.window.contentView! }, pane = { root().subviews.last as? Page }; press(note(c) ?? "", in: root()); #expect(c.window.title == WindowPage.reads.name && pane()?.pointed == [.pace])
        let was = pane(); press(note(c) ?? "", in: root()); #expect(was?.pointed == [.pace, .pace] && pane() === was); store.edit { $0.paused = false }; #expect(note(c) == nil); c.window.close()
    }
    /// 侧栏窄，英文长
    @Test(arguments: [Language.zh, .en]) func 暂停那句放得下(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let n = Nav(height: 720, ink: light) { _ in }, now = Date(timeIntervalSince1970: 1_798_000_000)
        for t in [L("期间无历史记录"), L("历史记到 %@", "23:59")] + [1.0, 3, 200].map({ L("历史记到 %@", When.moment(now - $0 * 86_400, now: now)) }) {
            n.halt(t); let p = try #require(n.subviews.last); #expect(words(p) == [L("已暂停"), t] && p.layer!.sublayers!.allSatisfy { !($0 is TextLine) || $0.frame.insetBy(dx: 2, dy: 0).maxX <= p.bounds.width - 4 }, "\(t)")
            #expect(n.subviews.dropLast().allSatisfy { !$0.frame.intersects(p.frame) } && p.frame.maxY <= 720 - 12)
        }
        let count = n.subviews.count; n.halt(nil); #expect(n.subviews.count == count - 1)
    }
    /// 查到新版要是开着窗口时才来，也要当场挂上小标。别处点了去更新，开到“关于”页，停在更新那张卡片上
    @Test func 有新版_小标在关于上() throws {
        let c = open(), root = { c.window.contentView! }, me = WindowPage.me.name, mark = { all(root()).first { $0.accessibilityRole() == .radioButton && $0.accessibilityLabel()?.hasPrefix(me) == true }?.accessibilityLabel() }, pane = { root().subviews.last as? Page }; c.show(.procs); #expect(mark() == me)
        feed.fresh = .init(version: "0.2.0", build: "9", notes: "", bytes: 0); #expect(mark() == me + "，有新版"); #expect(all(root()).filter { $0 is Kit.Tag && words($0) == ["有新版"] }.count == 1)
        c.show(.me, to: .update); #expect(c.window.title == me && pane()?.pointed == [.update])
        // 已经在“关于”页了，再点只是再指一下，不重搭
        let page = pane(); c.show(.me, to: .news); #expect(page?.pointed == [.update, .news] && pane() === page); c.rebuild(); #expect(mark() == me + "，有新版")
        feed.fresh = nil; #expect(mark() == me); c.window.close()
    }
    /// 侧栏只有 196 宽：小标不压着名字，也不伸出去；选中变粗了也一样
    @Test(arguments: [Language.zh, .en]) func 小标放得下(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let n = Nav(height: 720, ink: light) { _ in }; n.offer("0.2.0")
        for p in [WindowPage.procs, .me] { n.show(p); let i = try #require(all(n).first { v in v.subviews.contains { $0 is Kit.Tag } }), t = try #require(i.subviews.first { $0 is Kit.Tag }).frame, name = try #require(i.layer!.sublayers!.compactMap { $0 as? TextLine }.first).frame; #expect(t.maxX == 162 && t.height == 20 && t.midY == 15 && name.maxX <= t.minX && words(i).contains(WindowPage.me.name)) }
    }
    @Test func 从面板的哪张细项来_就看哪一项() {
        let c = open(); func shown() -> String { all(c.window.contentView!).first { $0 is HistoryChart }?.accessibilityLabel() ?? "" }
        // 库是空的，图还没画过。落没落到，看这一页记着的
        for m in [Metric.netDown, .core(3), .fan(0), Metric("Tp0D"), .diskFree] { c.show(.history, at: m); #expect(HistoryPane.kept.metric == m && HistoryPane.kept.kind == Kind(m) && shown() == "", "\(m.rawValue)") }
        // 整机功耗、电源输入另有一个传感器编号，说的是同一样
        c.show(.history, at: Metric("PSTR")); #expect(HistoryPane.kept.metric == .power); c.window.close(); HistoryPane.look(.cpuTemperature)
    }
    /// 选中的那块白滑到点的那一项后面，大小不变
    @Test func 选中的那块白跟着走() throws {
        let n = Nav(height: 720, ink: light) { _ in }, thumb = try #require(n.layer!.sublayers!.compactMap { $0 as? Plate }.first); #expect(thumb.isHidden)
        for p in Nav.groups.joined() { n.show(p); let to = try #require(find(p.name, in: n)).frame; #expect(!thumb.isHidden && thumb.frame == to && to.size == CGSize(width: 172, height: 30)) }
        let tops = all(n).compactMap { $0.accessibilityRole() == .radioButton ? $0.frame.minY : nil }; #expect(tops[0] == 52 && zip(tops, tops.dropFirst()).map { $1 - $0 }.filter { $0 != 34 } == [62], "一项 30 隔 4，两组中间是组名：上面 12、下面 4")
    }
    @Test func 导航每一页都在_点了就换() {
        let n = Nav(height: 720, ink: light) { _ in }; #expect(all(n).filter { $0.accessibilityRole() == .radioButton }.compactMap { $0.accessibilityLabel() } == ["进程", "历史", "机身", "本机信息", "压力测试", "通用", "显示", "读数", "快捷键", "提醒", "世界时钟", "关于"])
        let c = open(); c.show(.procs); press(WindowPage.body.name, in: c.window.contentView!); #expect(c.window.title == WindowPage.body.name && value(WindowPage.body.name, in: c.window.contentView!) == 1 && value(WindowPage.procs.name, in: c.window.contentView!) == 0); c.window.close()
    }
}
}

@Suite struct 控件 {
    @Test func 滑杆_拖着连着说_松手说一次完() {
        var got: [(Double, Bool)] = []; let s = Slider("圆角", label: "圆角", 8...32, mark: 22, ink: light) { got.append(($0, $1)) }
        let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 240, height: 28), styleMask: .borderless, backing: .buffered, defer: true); w.isReleasedWhenClosed = false; w.contentView = s
        func mouse(_ t: NSEvent.EventType, _ x: CGFloat) -> NSEvent { NSEvent.mouseEvent(with: t, location: CGPoint(x: x, y: 11), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        // 轨道 36 到 196，滑块的中心走 44 到 188
        s.mouseDown(with: mouse(.leftMouseDown, 44)); s.mouseDragged(with: mouse(.leftMouseDragged, 116)); s.mouseDragged(with: mouse(.leftMouseDragged, 900)); s.mouseUp(with: mouse(.leftMouseUp, 188))
        #expect(got.map(\.0) == [8, 20, 32, 32] && got.map(\.1) == [false, false, false, true])
    }
    @Test func 滑杆_键盘不出界() {
        var v = 31.0; var s: Slider!; s = Slider("圆角", label: "圆角", 8...32, mark: 22, ink: light) { x, _ in v = x; s.set(x) }; s.set(v)
        // 老版本能存单数：头一下落到那个方向最近的一格，不跳过
        v = 23; s.set(v); key(124, s); #expect(v == 24); v = 23; s.set(v); key(123, s); #expect(v == 22); v = 31; s.set(v)
        key(123, s); #expect(v == 30); key(124, s); key(124, s); #expect(v == 32); key(123, s, .shift); #expect(v == 26); key(115, s); #expect(v == 8); key(123, s); #expect(v == 8); key(119, s); #expect(v == 32); #expect(s.accessibilityPerformDecrement() && v == 30)
        s.set(900); #expect(s.accessibilityValue() as? Int == 900)      // 存档里的数出了界，也不崩
    }
    @Test func 控件不自己改样子() {
        var asked: [Bool] = []; let s = Switch("开", false, ink: light) { asked.append($0) }; _ = s.accessibilityPerformPress(); _ = s.accessibilityPerformPress(); #expect(asked == [true, true] && s.accessibilityValue() as? Int == 0)
        s.set(true); key(49, s); #expect(asked.last == false && s.accessibilityValue() as? Int == 1)
        var picked: [Int] = []; let g = Segments("选", ["一", "二", "三"], ink: light) { picked.append($0) }; press("二", in: g); #expect(picked == [1] && value("二", in: g) == 0)
        g.set([1]); #expect(value("二", in: g) == 1); key(124, find("二", in: g)!); key(124, find("三", in: g)!); key(123, find("一", in: g)!); #expect(picked == [1, 2])
    }
    @Test func 多选的一排_方向键只挪不选() { var picked: [Int] = []; let g = Segments("选", ["一", "二"], many: true, ink: light) { picked.append($0) }; key(124, find("一", in: g)!); #expect(picked.isEmpty); key(49, find("二", in: g)!); #expect(picked == [1]) }
}
