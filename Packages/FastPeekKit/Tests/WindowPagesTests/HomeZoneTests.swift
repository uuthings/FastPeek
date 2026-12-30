import AppKit
@testable import Core
import Fixture
import Kit
import Testing
@testable import WindowPages

/// 主时区：“通用”里那一行，和“世界时钟”里怎么标、怎么排
@Suite struct 主时区 {
    let store = SettingsStore(inMemory: Settings())
    private static let shanghai = City("Asia/Shanghai"), beijing = City("Asia/Shanghai", name: "北京"), la = "America/Los_Angeles", zones = ["Asia/Tokyo", "Europe/London", "Asia/Shanghai", "America/Los_Angeles"].map { City($0) }
    private func finder(_ p: SettingsPane) -> CityFinder { all(CityFinder.self, in: p)[0] }
    /// 点开的那张单子，看得见时一行一行念：名字，组名
    private func list(_ p: SettingsPane) -> [String] { box(p).map { all(Press.self, in: $0).compactMap { $0.accessibilityLabel() } } ?? [] }
    /// 那张单子。点开才放到纸上，收起就拿掉
    private func box(_ p: SettingsPane) -> NSView? { p.paper.subviews.first { String(describing: Swift.type(of: $0)) == "Matches" } }
    private func type(_ t: String, _ e: CityFinder) { e.text = t; e.onChange?(t) }
    private func names() -> [String] { store.value.cities.map { WorldClock.name($0) } }
    /// 第几座城那一行上写的字。最上面是第 0 行
    private func row(_ i: Int, _ p: SettingsPane) -> NSView { all(Choice.self, in: p).compactMap(\.superview).filter { $0.frame.size == CGSize(width: 648, height: 44) }.sorted { $0.frame.minY < $1.frame.minY }[i] }
    private func grips(_ v: NSView) -> [NSView] { all(NSView.self, in: v).filter { $0.accessibilityRole() == .handle && !$0.isHidden } }

    // MARK: 通用

    @Test func 选一座就定住_跟着系统固定在最上面() throws {
        let p = try page(.general, Fixture.idle.feed(), store), e = finder(p), here = WorldClock.name(HomeZone.here(store.value)), auto = "当前为\(here)时间，用于时间、日期和流量统计"
        #expect(e.text == "跟随系统" && words(p).contains(auto) && list(p) == []); #expect(e.onKey?(.down) == true); let l = list(p)
        #expect(l.count == 33 && l[0] == "跟随系统" && l.dropFirst().allSatisfy { $0.contains("，现在 ") } && Set(l).count == l.count)
        // 一组一组的，组名不重复出现
        let heads = l.dropFirst().map { $0.components(separatedBy: "，")[1] }; #expect(heads.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }.count == Set(heads).count)
        #expect(press("东京", in: try #require(box(p))) && store.value.homeCity == City("Asia/Tokyo") && e.text == "东京" && list(p) == [] && words(p).contains("不随电脑时区变化，用于时间、日期和流量统计，并在面板和展开的灵动岛中显示"))
        // 再点开，停在选着的那座；往上走到头是跟着系统
        _ = e.onKey?(.down); #expect(e.onKey?(.enter) == true && store.value.homeCity == City("Asia/Tokyo")); _ = e.onKey?(.down); for _ in 0..<40 { _ = e.onKey?(.up) }; #expect(e.onKey?(.enter) == true && store.value.homeCity == nil && e.text == "跟随系统" && words(p).contains(auto)); p.leave()
    }
    /// 中文、英文名都找得到，不常找的也在；没挑就走开，写回原来的
    @Test func 打字就找() throws {
        store.edit { $0.homeCity = Self.shanghai }; let p = try page(.general, Fixture.idle.feed(), store), e = finder(p)
        for (t, n) in [("首尔", "首尔"), ("seoul", "首尔"), ("San Fr", "旧金山"), ("雷克雅未克", "雷克雅未克"), ("system", "跟随系统"), ("跟随", "跟随系统")] { type(t, e); #expect(list(p).first?.hasPrefix(n) == true, "\(t) \(list(p).prefix(3))") }
        type("没有这座城", e); #expect(list(p) == [] && box(p).map(words) == ["未找到，请尝试附近较大的城市"] && e.onKey?(.enter) == true && store.value.homeCity == Self.shanghai)
        #expect(e.onKey?(.escape) == true && e.text == "上海" && box(p) == nil && e.onKey?(.escape) == false)
        type("东", e); e.onDone?(e.text); #expect(e.text == "上海" && box(p) == nil); type("旧金山", e); #expect(e.onKey?(.enter) == true && store.value.homeCity == City(Self.la, name: "旧金山") && e.text == "旧金山"); p.leave()
    }
    /// 真的点进去：字全选上、单子点开，打字就换掉；挑过以后键盘还在框里，再点一下又开
    @Test func 点进来全选_挑过再点还开() throws {
        let p = try page(.general, Fixture.idle.feed(), store), e = finder(p), w = host(p), at = e.convert(CGPoint(x: 20, y: 14), to: nil), down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: at, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        func click() { p.hitTest(p.superview!.convert(at, from: nil))?.mouseDown(with: down) }; func picked() -> String { (w.fieldEditor(false, for: nil) as? NSTextView).map { ($0.string as NSString).substring(with: $0.selectedRange()) } ?? "" }
        click(); #expect(e.isEditing && picked() == "跟随系统" && list(p).count == 33); try WindowPagesTests.type("首尔", e); #expect(list(p) == ["首尔，" + GeneralPane.head(TimeZone(identifier: "Asia/Seoul")!, p.feed.clock, .system)])
        #expect(e.onKey?(.enter) == true && e.isEditing && e.text == "首尔" && list(p) == []); click(); #expect(picked() == "首尔" && list(p).count == 33); p.leave()
    }
    /// 框和上下几个下拉一样宽、右边对齐；名字长的截掉，停上去看全名；单子不伸到页外面
    @Test(arguments: [Language.zh, .en]) func 和上下几个对齐(_ l: Language) throws {
        try speak(l); defer { Tongue.use(.zh) }; let p = try page(.general, Fixture.idle.feed(), store), e = finder(p), like = all(Choice.self, in: p)[0]; func edge(_ v: NSView) -> CGFloat { v.convert(v.bounds, to: p).maxX }
        let long = TimeZone.knownTimeZoneIdentifiers.map { City($0) }.max { WorldClock.name($0).count < WorldClock.name($1).count }!
        // 都写着“跟着系统”时，两行字从同一处起、一样高、一样粗
        func line(_ v: NSView) -> CGRect? { (v.layer?.sublayers ?? []).first { $0 is TextLine && !$0.isHidden && $0.frame.width > 4 }?.frame }; #expect(line(e) != nil && line(e) == line(like) && e.frame.size == like.frame.size, "\(String(describing: line(e))) \(String(describing: line(like)))")
        for c in [nil, Self.shanghai, City(Self.la, name: "旧金山"), long] { store.edit { $0.homeCity = c }; #expect(edge(e) == edge(like) && e.frame.width == 104 && cut(p) == cut(e) && cut(e).isEmpty == (e.tipText ?? "").isEmpty, "\(cut(p))"); #expect(all(SettingRow.self, in: p).compactMap(squeezed) == []) }
        store.edit { $0.homeCity = Self.shanghai }; #expect(e.frame.width == 104); _ = e.onKey?(.down); let open = try #require(box(p)); #expect(edge(open) == edge(e) && cut(open).isEmpty); p.leave()
    }

    // MARK: 世界时钟

    /// 左边那句折成几行，接起来看
    private func said(_ p: SettingsPane) -> String { heard(p).first { $0.hasPrefix("添加城市后") } ?? words(p).joined() }

    /// 主时区那座不动，它原来排第几也留着；别的挪不到它上面
    @Test func 换顺序不碰主时区那座() throws {
        store.edit { $0.homeCity = Self.shanghai; $0.cities = Self.zones }; let p = ClockPane(feed: Fixture.idle.feed(), ink: .light, store: store); func top() -> [String] { (0..<trash(p).count).map { words(row($0, p))[0] } }
        #expect(top() == ["上海", "东京", "伦敦", "洛杉矶"] && grips(p).count == 3 && grips(row(0, p)).isEmpty); func move(_ i: Int, down: Bool) { let a = grips(row(i, p))[0].accessibilityCustomActions(); _ = (down ? a?.last : a?.first)?.handler?() }
        move(1, down: false); #expect(names() == ["东京", "伦敦", "上海", "洛杉矶"], "到头了"); move(1, down: true); #expect(names() == ["伦敦", "东京", "上海", "洛杉矶"] && top() == ["上海", "伦敦", "东京", "洛杉矶"])
        move(2, down: true); #expect(names() == ["伦敦", "洛杉矶", "上海", "东京"]); let g = grips(row(3, p))[0]; try drag(g, -400); #expect(names() == ["东京", "伦敦", "上海", "洛杉矶"] && top() == ["上海", "东京", "伦敦", "洛杉矶"], "拖过头也只到它下面 \(names())")
        // 名字都从同一处起
        let starts = Set((0..<4).map { i in (row(i, p).layer?.sublayers ?? []).filter { $0 is TextLine && $0.frame.width > 4 }.map(\.frame.minX).min()! }); #expect(starts.count == 1, "\(starts)")
        // 改历法、删掉、放回去，认的都是这一座
        let era = try #require(all(Choice.self, in: row(0, p)).first); era.take(1); #expect(store.value.cities[2] == City("Asia/Shanghai", era: .chinese) && store.value.cities.filter { $0.era != .gregorian }.count == 1)
        #expect(press("删除上海", in: p) && names() == ["东京", "伦敦", "洛杉矶"] && grips(p).count == 3); #expect(press("撤销", in: p) && names() == ["东京", "伦敦", "上海", "洛杉矶"] && top()[0] == "上海")
        // 除了主时区只剩一座，没有顺序可换
        store.edit { $0.cities = [Self.zones[0], Self.shanghai] }; #expect(grips(p).isEmpty && !said(p).contains("排序")); p.leave()
    }
    private func drag(_ g: NSView, _ dy: CGFloat) throws {
        func e(_ t: NSEvent.EventType, _ y: CGFloat) throws -> NSEvent { try #require(NSEvent.mouseEvent(with: t, location: CGPoint(x: 0, y: y), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)) }
        g.mouseDown(with: try e(.leftMouseDown, 0)); g.mouseDragged(with: try e(.leftMouseDragged, -dy / 2)); g.mouseDragged(with: try e(.leftMouseDragged, -dy)); g.mouseUp(with: try e(.leftMouseUp, -dy))
    }

    // MARK: 单独跑

    /// 换的是整个进程的时区，别的测试会跟着歪，所以平时跳过，另起一趟才跑
    @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["FP_ALONE"] == "1")) struct 单独跑 {
        /// 装成电脑在洛杉矶、那一刻北京是 12 月 22 日 17:42，主时区选了 home，空的是跟着系统。换的是整个进程的时区，只能放在单独的进程里
        private func away(_ home: City?, _ here: String = 主时区.la) -> Feed {
            move("Asia/Shanghai", nil); let f = Fixture.idle.feed(); move(here, home); return f
        }
        private func move(_ here: String, _ home: City?) { setenv("TZ", here, 1); NSTimeZone.resetSystemTimeZone(); var s = Settings(); s.homeCity = home; HomeZone.use(s) }

        /// 电脑在洛杉矶：按离它多远分组，近的在前；和它不在同一天的写上几日
        @Test func 单子按离电脑多远排() throws {
            let t = 主时区(), feed = away(nil); let p = try page(.general, feed, t.store); #expect(words(p).contains("当前为洛杉矶时间，用于时间、日期和流量统计")); _ = t.finder(p).onKey?(.down); let l = t.list(p)
            // 哪座城现在差几小时，各版系统的时区表会改（温哥华 2026 年起不再换冬令时），所以只写死洛杉矶这一组
            #expect(l.starts(with: ["跟随系统", "洛杉矶，现在 1:42", "旧金山，现在 1:42", "西雅图，现在 1:42"]) && l.contains("夏威夷，现在 21 日 23:42") && !l.contains { $0.contains("22 日") }, "\(l)")
            let far = CityFinder.cities("", from: HomeZone.system, at: feed.clock).map { abs(WorldClock.minutes($0.timeZone, from: HomeZone.system, at: feed.clock)) }; #expect(far == far.sorted() && far.last! > 600)
            #expect(l.contains("上海，现在 17:42")); t.store.edit { $0.hours = .h12; $0.homeCity = City("Pacific/Kiritimati") }; _ = t.finder(p).onKey?(.escape); _ = t.finder(p).onKey?(.down); #expect(t.list(p).contains("上海，现在 下午 5:42") && t.list(p).contains("基里地马地岛，现在 下午 11:42"), "\(t.list(p))")
        }
        @Test func 主时区排第一_标出来_电脑在的标本机() throws {
            let t = 主时区(), feed = away(shanghai); t.store.edit { $0.homeCity = shanghai; $0.cities = zones; $0.hours = .h24 }; let p = ClockPane(feed: feed, ink: .light, store: t.store); p.refresh(feed)
            func say(_ i: Int) -> [String] { words(t.row(i, p)).filter { $0 != "公历" } }
            #expect(say(0) == ["上海", "17:42", "今天 12 月 22 日", "主时区"] && say(1) == ["东京", "18:42", "快 1 小时，今天 12 月 22 日"] && say(3) == ["洛杉矶", "1:42", "慢 16 小时，今天 12 月 22 日", "本机"], "\((0..<4).map(say))")
            #expect(["上海，主时区，17:42", "洛杉矶，本机，1:42", "东京，18:42"].allSatisfy { x in heard(p).contains { $0.hasPrefix(x) } }, "读屏软件也念标记"); #expect(t.names() == ["东京", "伦敦", "上海", "洛杉矶"], "存着的先后不动"); #expect(t.said(p).contains("可拖动排序") && !t.said(p).contains("时差以主时区"))
            // 换成跟着系统：上海回到原来第三个，洛杉矶到最上面，两边一样了就不标本机
            move(la, nil); t.store.edit { $0.homeCity = nil }; p.refresh(feed); #expect((0..<4).map { say($0)[0] } == ["洛杉矶", "东京", "伦敦", "上海"] && say(0).last == "主时区" && say(3) == ["上海", "17:42", "快 16 小时，今天 12 月 22 日"] && !words(p).contains("本机"), "\((0..<4).map(say))")
            // 没加过主时区那座：不另外加一行，说一声是和谁比
            move(la, beijing); t.store.edit { $0.homeCity = beijing }; p.refresh(feed); #expect((0..<4).map { say($0)[0] } == ["东京", "伦敦", "上海", "洛杉矶"] && say(2) == ["上海", "17:42", "时间相同，今天 12 月 22 日"] && say(3).last == "本机" && !words(p).contains("主时区"), "\((0..<4).map(say))"); #expect(t.said(p).contains("可拖动排序。时差以主时区北京为准"))
            // 两边时区不同、钟一样：不标本机
            move("Asia/Shanghai", City("Asia/Singapore")); t.store.edit { $0.homeCity = City("Asia/Singapore") }; p.refresh(feed); #expect(!words(p).contains("本机") && t.grips(p).count == 4); t.store.edit { $0.cities = [] }; #expect(!t.said(p).contains("时差以")); p.leave()
        }
        /// 标记、时差、几号都写得全，谁也不压谁
        @Test func 标记不挤掉别的字() throws {
            for l in [Language.zh, .en] {
                try speak(l); let t = 主时区(), feed = away(shanghai); for era in City.Era.allCases {
                    t.store.edit { $0.homeCity = shanghai; $0.cities = [City("Asia/Shanghai", era: era), City(la, era: era), City(la, name: "旧金山", era: era), City("Asia/Kolkata", era: era)] }; let p = ClockPane(feed: feed, ink: .light, store: t.store); p.refresh(feed); #expect(cut(p) == [], "\(l) \(era)")
                    for i in 0..<4 {
                    let r = t.row(i, p), lines = (r.layer?.sublayers ?? []).filter { $0 is TextLine && $0.frame.width > 4 }.map(\.frame), blocks = r.subviews.filter { $0 is Kit.Tag || $0 is Choice }.map(\.frame)
                    // 字的框上下都留了空，往里收一点再比
                    let all: [CGRect] = (lines + blocks).map { $0.insetBy(dx: 2, dy: 3) }
                    for (k, a) in all.enumerated() { for b in all.dropFirst(k + 1) { #expect(!a.intersects(b), "\(l) \(era) 第 \(i) 行 \(a) \(b)") } }
                }
                }
            }
        }
    }
}
