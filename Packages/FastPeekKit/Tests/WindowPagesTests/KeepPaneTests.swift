import AppKit
@testable import Core
import Fixture
@testable import Kit
import Testing
@testable import WindowPages

/// 通用页的“留多久”“删哪几样”。历史和压测记录都在临时目录里。分开设的那几行露没露是整个程序一份，不能同时跑
@Suite(.serialized) final class 留多久和删哪几样 {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "fastpeek-keep-\(UUID().uuidString)"), store = SettingsStore(inMemory: Settings()), history: History, stress: StressLog
    private let today = Calendar.current.startOfDay(for: Date())
    init() {
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); GeneralPane.isApart = false
        history = History(path: folder.appending(path: "h.sqlite").path, readOnly: false); stress = StressLog(folder: folder.appending(path: "Stress"))
    }
    deinit { History.back.sync {}; try? FileManager.default.removeItem(at: folder) }

    /// 几天前的中午
    private func noon(_ ago: Int) -> Date { today.addingTimeInterval(43_200 - Double(ago) * 86_400) }
    /// 照这几天放几条：CPU 从 200 天前，温度从 60 天前，网络从 5 天前，压力测试 100 天前和 3 天前各一次
    private func fill() {
        func put(_ ago: Int, _ f: (inout Snapshot) -> Void) { var s = Snapshot(); s.time = noon(ago); f(&s); history.add(s); history.flush() }
        put(200) { $0.cpu.user = 9; $0.cpu.system = 3 }; put(60) { $0.cpu.temperature = 50 }; put(5) { $0.network.down = 1e6 }
        for d in [100, 3] { stress.save(.init(start: noon(d), parts: 7, planned: 300, seconds: 300, heat: [90], speed: [3400], watts: [60], fan: [2000])) }
    }
    private func pane() -> GeneralPane { let path = history.path; return GeneralPane(feed: Fixture.idle.feed(), ink: .light, store: store, agent: AgentLink(showing: AgentState()), stress: stress) { History(path: path, readOnly: true) } }
    private func choice(_ name: String, _ p: NSView) throws -> Choice { try #require(all(Choice.self, in: p).first { $0.accessibilityLabel() == name + "保留时间" }) }
    private func box(_ name: String, _ p: NSView) throws -> NumberEntry { try #require(all(NumberEntry.self, in: p).first { $0.input.accessibilityLabel() == name + "保留天数" }) }
    private func asked(_ v: NSView) -> [String] { all(Ask.self, in: v).flatMap(words) }
    private func key(_ code: UInt16, _ w: NSWindow, _ flags: NSEvent.ModifierFlags = []) { w.firstResponder?.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!) }
    private func note(_ p: NSView, _ name: String) -> String { all(SettingRow.self, in: p).first { words($0).contains(name) }?.note.text ?? "" }

    /// 改短了、又真有更早的记录，先问，写明哪天以前的；取消就退回原来的，点了才算
    @Test func 改短先问_取消退回() throws {
        fill(); let p = pane(), w = host(p), all = try choice("统计数据", p); #expect(all.accessibilityValue() as? String == "1 年")
        all.take(1); #expect(asked(p) == ["保留时间改为 90 天", "将立即删除" + GeneralPane.day(Keep.start(90, now: Date())) + "以前的记录，无法恢复。", "取消", "删除旧记录"] && store.value.keep.days == 365)
        #expect(answer("取消", in: p) && store.value == Settings() && all.accessibilityValue() as? String == "1 年")
        all.take(1); #expect(answer("删除旧记录", in: p) && store.value.keep == KeepSpan(90) && all.accessibilityValue() as? String == "3 个月"); #expect(asked(p).isEmpty)
        // 改长不问，一直保留也不问
        all.take(3); #expect(asked(p).isEmpty && store.value.keep == KeepSpan(0) && note(p, "统计数据保留时间") == "不自动删除，每年约增加 7 MB" && all.accessibilityValue() as? String == "一直保留"); p.leave(); _ = w
    }
    /// 旧的由常驻程序删，删完占多大就变了：改短以后问它一声，等它回话再读一遍。改长的不用
    @Test func 改短以后等删完再看占多大() async throws {
        fill(); let p = pane(), w = host(p), all = try choice("统计数据", p); var heard = 0; history.onAsk = { heard += 1 }
        all.take(1); #expect(answer("删除旧记录", in: p)); for _ in 0..<100 where heard == 0 { try await Task.sleep(for: .milliseconds(30)) }; #expect(heard == 1)
        all.take(2); try await Task.sleep(for: .milliseconds(200)); #expect(heard == 1); p.leave(); _ = w
    }
    /// 一条更早的都没有，改短也不问
    @Test func 没有更早的就不问() throws {
        let p = pane(), w = host(p); try choice("统计数据", p).take(0); #expect(asked(p).isEmpty && store.value.keep == KeepSpan(30)); p.leave(); _ = w
    }
    /// 只有一样会丢也要问；总期限改短时，另外设了的不受影响
    @Test func 分开设的各管各的() throws {
        fill(); let p = pane(), w = host(p); #expect(!press("温度保留时间", in: p), "收着的时候没有"); #expect(press("分开设", in: p) && words(p).contains("默认跟随"))
        let heat = try choice("温度", p); heat.take(1); #expect(asked(p).first == "温度保留时间改为 30 天" && answer("取消", in: p) && store.value.keepApart.isEmpty && heat.accessibilityValue() as? String == "默认跟随")
        heat.take(3); #expect(asked(p).isEmpty && store.value.keepApart == ["temperature": KeepSpan(365)]); try choice("压力测试", p).take(4); try choice("CPU", p).take(4); #expect(asked(p).isEmpty)
        // 剩下跟着总的只有网络有记录，5 天前才开始
        try choice("统计数据", p).take(0); #expect(asked(p).isEmpty && store.value.keep == KeepSpan(30)); #expect(note(p, "统计数据保留时间") == "到期后自动删除"); press("分开设", in: p); #expect(note(p, "统计数据保留时间") == "到期后自动删除。温度、CPU、压力测试已单独设置")
        press("分开设", in: p); try choice("电池", p).take(1); press("分开设", in: p); #expect(note(p, "统计数据保留时间") == "到期后自动删除。4 项已单独设置"); press("分开设", in: p)
        // 改回默认跟随，跟着变短，一样要问
        try choice("压力测试", p).take(0); #expect(asked(p).first == "压力测试保留时间改为 30 天" && answer("删除旧记录", in: p) && store.value.keepApart["stress"] == nil); p.leave(); _ = w
    }
    @Test func 总期限改短_另外设了的不受影响() throws {
        fill(); store.edit { $0.keepApart = ["cpu": KeepSpan(0)] }; let p = pane(), w = host(p); try choice("统计数据", p).take(0); #expect(asked(p)[1...].joined().contains("以前的记录，无法恢复。单独设置的项目不受影响。")); p.leave(); #expect(asked(p).isEmpty && store.value.keep.days == 365); _ = w
    }
    /// 选“自定义天数”先照现在的填上，什么都不删；点到窗口别处就存好，说一声
    @Test func 点别处就存() throws {
        fill(); let p = pane(), w = host(p), pick = try choice("统计数据", p), days = try box("统计数据", p); #expect(days.isHidden); pick.take(4); #expect(!days.isHidden && days.text == "365" && store.value.keep == KeepSpan(365, isOwn: true) && asked(p).isEmpty)
        // 上下键只改框里写的，离开才算
        try type("1000", days); #expect(days.onKey?(.up) == true && days.text == "1001" && store.value.keep.days == 365); try type("1000", days)
        #expect(!days.left(at: p.convert(CGPoint(x: 10, y: 10), to: nil)) && !days.isEditing && store.value.keep == KeepSpan(1000, isOwn: true)); #expect(words(p).contains("统计数据保留时间已改为 1000 天"))
        // 点在框里不算离开
        try type("900", days); #expect(!days.left(at: days.convert(CGPoint(x: 20, y: 14), to: nil)) && days.isEditing && store.value.keep.days == 1000); days.back(to: 1000); w.makeFirstResponder(nil)
        p.leave()
    }
    /// 一天到四位数都能填，写得全。第五位、不是数字的打不进去，粘进来太长的只留前四位；在中间多打一位，原来的四位不动
    @Test func 天数最多四位() throws {
        store.edit { $0.keep = KeepSpan(365, isOwn: true) }; let p = pane(), w = host(p), days = try box("统计数据", p), at = p.convert(CGPoint(x: 10, y: 10), to: nil); #expect(KeepSpan.range == 1...9999)
        func add(_ t: String, at i: Int? = nil) throws { let v = try #require(w.fieldEditor(false, for: nil) as? NSTextView); if let i { v.setSelectedRange(NSRange(location: i, length: 0)) }; v.insertText(t, replacementRange: NSRange(location: NSNotFound, length: 0)) }
        try type("9", days); for t in ["9", "9", "8"] { try add(t) }; #expect(days.text == "9998"); for t in ["7", "x", "."] { try add(t) }; try add("1", at: 1); #expect(days.text == "9998", "打不进去")
        try type("天", days); #expect(!days.text.contains("天")); try type("12345", days); #expect(days.text == "1234"); try type("9999", days); #expect(days.onKey?(.up) == true && days.text == "9999")
        #expect(!days.left(at: at) && store.value.keep == KeepSpan(9999, isOwn: true) && words(p).contains("统计数据保留时间已改为 9999 天") && asked(p).isEmpty)
        #expect(days.frame.width == 60 && words(days) == ["9999", "天"] && cut(days).isEmpty, "\(words(days))"); p.leave()
    }
    /// 填小了，点别处：先问，点的那一下只当是离开。取消退回原来的天数，键盘不留在框里；答了才删
    @Test func 填小了先问() throws {
        fill(); store.edit { $0.keep = KeepSpan(365, isOwn: true) }; let p = pane(), w = host(p), days = try box("统计数据", p), at = p.convert(CGPoint(x: 10, y: 10), to: nil)
        try type("30", days); #expect(days.left(at: at) && asked(p).first == "保留时间改为 30 天" && store.value.keep.days == 365)
        #expect(answer("取消", in: p) && asked(p).isEmpty && days.text == "365" && !days.isEditing && store.value.keep.days == 365)
        try type("30", days); #expect(days.left(at: at) && answer("删除旧记录", in: p) && store.value.keep == KeepSpan(30, isOwn: true) && !days.isEditing && words(p).contains("统计数据保留时间已改为 30 天")); #expect(asked(p).isEmpty)
        // 一直留着的，选自定义先填两年
        store.edit { $0.keep = KeepSpan(0) }; try choice("统计数据", p).take(4); #expect(days.text == "730" && store.value.keep == KeepSpan(730, isOwn: true)); p.leave(); _ = w
    }
    /// 正填着就关了页：来不及问，会丢东西的不改，不会丢的照存
    @Test func 正填着关了页() throws {
        fill(); store.edit { $0.keep = KeepSpan(365, isOwn: true) }; for (t, n) in [("30", 365), ("500", 500)] { let p = pane(), w = host(p); try type(t, try box("统计数据", p)); p.leave(); w.makeFirstResponder(nil); #expect(store.value.keep.days == n && asked(p).isEmpty) }
    }
    /// 恢复默认、导入：留多久会变短的，那一块照旧，也说一声
    @Test func 整份换掉_留多久不改短() throws {
        store.edit { $0.keep = KeepSpan(0); $0.fahrenheit = true }; let p = pane(); press("恢复默认", in: p); press("再次点击确认", in: p); #expect(store.value.keep == KeepSpan(0) && !store.value.fahrenheit && words(p).contains("已恢复默认设置，数据保留时间不变"))
        var s = Settings(); s.bits = true; s.keep = KeepSpan(30); #expect(p.take(try #require(SettingsStore.encode(s))) && store.value.bits && store.value.keep == KeepSpan(0) && words(p).contains("已导入设置，数据保留时间不变"))
        store.edit { $0.keep = KeepSpan(30) }; press("恢复默认", in: p); press("再次点击确认", in: p); #expect(store.value.keep == KeepSpan(365) && words(p).contains("已恢复默认设置")); p.leave()
    }

    // MARK: 删

    /// 单子上写着从哪天记到现在；没有的勾不了。点掉几样再删，问的那句跟着变，取消了回到单子、勾的还在
    @Test func 勾选单() throws {
        fill(); let p = pane(), w = host(p); #expect(press("删除数据", in: p)); let t = ticks(p), said = words(t), boxes = { all(Press.self, in: ticks(p)).filter { $0.accessibilityRole() == .checkBox } }
        #expect(said[0] == "选择要删除的数据" && said.contains(GeneralPane.since(noon(200)) + "到现在") && said.contains("2 次，最早" + GeneralPane.spaced(GeneralPane.day(noon(100)))) && said.filter { $0 == "没有记录" }.count == 6 && said.filter { $0.contains("到现在") }.count == 3)
        func on() -> [String] { boxes().filter { $0.accessibilityValue() as? Int == 1 }.compactMap { $0.accessibilityLabel() } }
        #expect(boxes().map { $0.accessibilityLabel() ?? "" } == Keep.allCases.map(\.name) + ["全选"] && on() == ["温度", "CPU", "网络", "压力测试", "全选"] && !press("GPU", in: t) && all(Ask.self, in: p).isEmpty)
        #expect(press("删除", in: t) && all(Ticks.self, in: p).isEmpty && asked(p) == ["删除全部数据", "温度、CPU、网络、压力测试".replacingOccurrences(of: "压力测试", with: "压\u{2060}力\u{2060}测\u{2060}试"), "删除后无法恢复，将从现在重新记录。", "取消", "确认删除"]); answer("取消", in: p)
        // 勾了一部分，全选那格画一道横；再点它，先全勾上
        press("CPU", in: ticks(p)); #expect(boxes().last?.accessibilityValue() as? Int == 2 && press("删除", in: ticks(p)) && asked(p).first == "删除所选 3 项数据" && answer("取消", in: p) && on() == ["温度", "网络", "压力测试"], "勾的还在")
        press("网络", in: ticks(p)); press("压力测试", in: ticks(p)); #expect(press("删除", in: ticks(p)) && asked(p).prefix(2) == ["删除温度记录", "删除后无法恢复，将从现在重新记录。"] && answer("取消", in: p))
        press("全选", in: ticks(p)); #expect(on().count == 5); press("全选", in: ticks(p)); #expect(on().isEmpty && !press("删除", in: ticks(p)), "一样没勾，按不动"); #expect(press("取消", in: ticks(p)) && all(Ticks.self, in: p).isEmpty && history.firsts.count == 3); p.leave(); _ = w
    }
    /// 键盘：一开始停在“取消”。上下在勾之间走，空格勾，Tab 走一圈，Esc 收掉
    @Test func 勾选单用键盘() throws {
        fill(); let p = pane(), w = host(p); func open() { press("删除数据", in: p) }; func on() -> Int { (ticks(p) as? Ticks)?.picked.count ?? -1 }
        open(); #expect(w.firstResponder === ticks(p)); key(36, w); #expect(on() == -1, "回车是取消"); open(); key(53, w); #expect(on() == -1)
        // 没有记录的跳过去：温度、CPU、网络、压力测试、全选
        open(); key(125, w); key(49, w); #expect((ticks(p) as? Ticks)?.picked == [1, 5, 9]); key(125, w); key(125, w); key(49, w); #expect((ticks(p) as? Ticks)?.picked == [1, 9]); key(126, w); key(49, w); #expect((ticks(p) as? Ticks)?.picked == [9])
        for _ in 0..<5 { key(48, w) }; key(36, w); #expect(asked(p).first == "删除压力测试记录", "Tab 走到“删除”"); key(53, w); #expect((ticks(p) as? Ticks)?.picked == [9], "Esc 退回单子"); key(48, w, .shift); key(49, w); #expect(on() == 4, "倒着走，先到全选"); p.leave(); #expect(on() == -1); _ = w
    }
    /// 单子不出窗口：下面放不下就往上；点外面收掉
    @Test func 勾选单不出窗口() throws {
        fill(); for h in [1000.0, 720, 600] {
            let p = pane(); p.setFrameSize(NSSize(width: WindowPane.width, height: h)); let w = host(p); press("删除数据", in: p); let t = ticks(p), r = t.convert(t.bounds, to: p); #expect(r.width == 328 && p.bounds.insetBy(dx: 12, dy: 12).contains(r), "\(h) \(r)")
            t.superview?.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!); #expect(all(Ticks.self, in: p).isEmpty); p.leave(); _ = w
        }
    }
    /// 只删几样：别的还在。它说删完了才写删掉了
    @Test func 只删几样() async throws {
        fill(); let p = pane(), w = host(p); press("删除数据", in: p); press("网络", in: ticks(p)); press("压力测试", in: ticks(p)); #expect(press("删除", in: ticks(p)) && answer("确认删除", in: p) && note(p, "删除数据") == "正在删除…" && !press("删除数据", in: p) && history.firsts.count == 3)
        for _ in 0..<500 where !words(p).contains("已删除温度、CPU，从现在重新记录") { try await Task.sleep(for: .milliseconds(10)) }; #expect(words(p).contains("已删除温度、CPU，从现在重新记录"))
        #expect(Set(history.firsts.keys) == [.network] && stress.times.count == 2 && note(p, "删除数据").hasPrefix("记录始于" + GeneralPane.spaced(GeneralPane.since(noon(100))) + "，占用 ")); p.leave(); _ = w
    }
    /// 压测记录是一个个文件，不用请常驻程序
    @Test func 删压测记录() throws {
        fill(); let p = pane(), w = host(p); press("删除数据", in: p); for k in ["温度", "CPU", "网络"] { press(k, in: ticks(p)) }; #expect(press("删除", in: ticks(p)) && answer("确认删除", in: p) && stress.times.isEmpty && words(p).contains("已删除压力测试，从现在重新记录") && history.firsts.count == 3); p.leave(); _ = w
    }
    /// 全删了：写都删掉了，按钮按不动
    @Test func 全都删掉() async throws {
        fill(); let p = pane(), w = host(p), gone = "已全部删除，从现在重新记录"; press("删除数据", in: p); #expect(press("删除", in: ticks(p)) && answer("确认删除", in: p) && note(p, "删除数据") == "正在删除…")
        for _ in 0..<500 where note(p, "删除数据") != gone { try await Task.sleep(for: .milliseconds(10)) }; #expect(note(p, "删除数据") == gone && history.firsts.isEmpty && stress.times.isEmpty && !press("删除数据", in: p)); p.leave(); _ = w
    }
    /// 从哪天记起：今天写几点，今年写几月几日，去年和更早的写明哪年。过期还没清到的不算
    @Test func 从哪天记起() throws {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; func at(_ y: Int, _ m: Int, _ d: Int) -> Date { c.date(from: DateComponents(year: y, month: m, day: d, hour: 17, minute: 16))! }; let now = at(2026, 12, 29)
        let says = [at(2026, 12, 29), at(2026, 1, 1), at(2025, 12, 31), at(2023, 3, 28)].map { GeneralPane.since($0, now: now, c) }; #expect(says[0].hasPrefix("今天 ") && says[0].hasSuffix(" ") && says[1] == "1 月 1 日" && says[2] == "2025 年 12 月 31 日" && says[3] == "2023 年 3 月 28 日", "\(says)")
        // 跨年照主时区的日历分：东京已经是 2026 年 1 月 1 日，北京还是 2025 年的最后一天
        let edge = at(2026, 1, 1).addingTimeInterval(-17.75 * 3600); var tokyo = c; tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!; #expect(GeneralPane.day(edge, now: now, c) == "2025 年 12 月 31 日" && GeneralPane.day(edge, now: now, tokyo) == "1 月 1 日")
        fill(); store.edit { $0.keep = KeepSpan(30) }; let p = pane(); #expect(note(p, "删除数据").contains(GeneralPane.day(Keep.start(30, now: Date())))); p.leave()
    }
}
