import AppKit
import Core
import Kit
@testable import ProcsPage
import Testing

let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

func app(_ id: Int32, _ name: String, cpu: Double? = 0, memory: Double? = 1e8, kids: [Proc] = [], system: Bool = false, path: String? = nil) -> Proc {
    var p = Proc(id: id, name: name); p.cpu = cpu; p.memory = memory; p.gpu = 0; p.children = kids; p.isSystem = system; p.path = path; p.started = start - 3600; return p
}
func list(_ all: [Proc], after seconds: Double = 0) -> Procs { var p = Procs(); p.all = all; p.count = all.reduce(0) { $0 + max(1, $1.children.count) }; p.time = start + seconds; return p }
/// 按进程号找那一行。child 是它下面的哪个进程
extension Roster {
    func line(_ id: Int32, child: Int32? = nil) -> Line { lines.first { $0.isChild == (child != nil) && $0.proc.id == child ?? id }! }
    mutating func toggle(pid: Int32) { toggle(line(pid).key.app) }
    mutating func quit(_ id: Int32, child: Int32? = nil, _ how: Leave = .asked) { quit(whole(line(id, child: child)), how, at: start) }
}
extension Sheet { func key(_ id: Int32, child: Int32? = nil) -> Roster.Key { roster.line(id, child: child).key } }
func names(_ r: Roster) -> [String] { r.lines.filter { $0.height > 0 }.map(\.proc.name) }
func roster(_ all: [Proc], _ change: (inout Roster) -> Void = { _ in }) -> Roster { var r = Roster(); change(&r); _ = r.take(list(all), hold: false, at: start); return r }

@Suite("排序") struct Sorting {
    @Test("数从大到小，再点从小到大；读不到的两头都在最后") func numbers() {
        let all = [app(1, "a", cpu: 1), app(2, "b", cpu: nil), app(3, "c", cpu: 30), app(4, "d", cpu: 5)]
        #expect(names(roster(all)) == ["c", "d", "a", "b"])
        #expect(names(roster(all) { $0.choice.up = true }) == ["a", "d", "c", "b"])
    }
    @Test("每一列都按自己的数排", arguments: Column.allCases.filter { $0.rank != nil }) func columns(_ c: Column) {
        var a = Proc(id: 1, name: "a"), b = Proc(id: 2, name: "b"); a.cpu = 9; a.gpu = 9; a.memory = 9e9; a.read = 9e6; a.write = 0; a.net = 9e6; a.watts = 9
        b.cpu = 1; b.gpu = 1; b.memory = 1e9; b.read = 1e6; b.write = 0; b.net = 1e6; b.watts = 1
        #expect(names(roster([b, a]) { $0.choice.by = c }) == ["a", "b"])
        #expect(names(roster([b, a]) { $0.choice.by = c; $0.choice.up = true }) == ["b", "a"])
    }
    @Test("开了多久：从久到新，再点反过来；读不到的两头都在最后，同时打开的按名字；过一会儿再看也不换位置") func byAge() {
        func one(_ id: Int32, _ name: String, _ ago: Double?) -> Proc { var p = app(id, name); p.started = ago.map { start - $0 }; return p }
        // 两个都写成“3 天”，照样分先后
        let all = [one(1, "a", 3600), one(2, "b", 86400 * 3 + 50), one(3, "c", nil), one(4, "d", 5), one(5, "f", 86400 * 3 + 7200), one(6, "e", 3600)]
        var r = roster(all) { $0.choice.by = .age }; #expect(names(r) == ["f", "b", "a", "e", "d", "c"] && r.lines.allSatisfy { r.share($0) == 0 })
        _ = r.take(list(all, after: 500), hold: false, at: start + 500); #expect(names(r) == ["f", "b", "a", "e", "d", "c"])
        #expect(names(roster(all) { $0.choice.by = .age; $0.choice.up = true }) == ["d", "a", "e", "b", "f", "c"])
    }
    @Test("名字照系统的排法：数字看大小，不看字面") func byName() {
        let all = [app(1, "示例软件 10"), app(2, "示例软件 9"), app(3, "Demo b"), app(4, "demo A")]
        #expect(names(roster(all) { $0.choice.by = .name }) == all.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        #expect(names(roster(all) { $0.choice.by = .name; $0.choice.up = true }).first == all.map(\.name).max { $0.localizedStandardCompare($1) == .orderedAscending })
    }
    @Test("写出来一样大的不抢位置，按名字排") func ties() {
        #expect(names(roster([app(1, "c", cpu: 0.031), app(2, "a", cpu: 0.012), app(3, "b", cpu: 0.049)])) == ["a", "b", "c"])
        #expect(names(roster([app(1, "b", cpu: 12.4), app(2, "a", cpu: 11.6)])) == ["a", "b"])
    }
    @Test("排的时候取整，和写在画面上的一样", arguments: Rank.allCases) func rounding(_ rank: Rank) {
        var last = -1.0, text = "", v = 0.0004
        while v < 5e11 {
            let shown = Roster.shown(v, rank), now = Format.by(rank, v).text
            #expect(shown >= last); if now == text { #expect(abs(shown - last) <= 1e-9 * shown, "\(v)：都写成 \(now)，却分了先后") }
            last = shown; text = now; v *= 1.0137
        }
    }
    @Test("小横条：照最大的那个画，占得太少的不画，按哪列排就看哪列") func bars() {
        var r = roster([app(1, "a", cpu: 40, memory: 1e9), app(2, "b", cpu: 10, memory: 4e9), app(3, "c", cpu: 1, memory: nil)]); #expect(r.lines.map(r.share) == [1, 0.25, 0])
        r.choice.by = .memory; r.arrange(); #expect(r.lines.map(r.share) == [1, 0.25, 0])
        // 就它一个，又几乎不占，不能画满
        r = roster([app(1, "a", cpu: 0.02)]); #expect(r.share(r.lines[0]) == 0)
    }
    @Test("按单个核算时乘核数") func perCore() {
        let r = roster([app(1, "a", cpu: 60), app(2, "b", cpu: 10)]) { $0.cores = 12 }
        #expect(r.value(r.lines[0].proc, .cpu) == 720 && r.most == 720 && r.value(r.lines[0].proc, .memory) == 1e8)
    }
}

@Suite("搜索和筛选") struct Finding {
    let all = [app(100, "示例聊天", path: "/Applications/DemoChat.app"), app(2345, "示例浏览器", kids: [app(2345, "示例浏览器"), app(2346, "网页：视频"), app(2347, "网页：文档")]), app(300, "示例系统进程", system: true)]

    @Test("名字、软件包的文件名、进程号都能搜", arguments: [("聊", ["示例聊天"]), ("demochat", ["示例聊天"]), ("applications", []), ("300", ["示例系统进程"]), ("23", []), ("234", ["示例浏览器"]), ("  聊天 ", ["示例聊天"]), ("", ["示例浏览器", "示例系统进程", "示例聊天"])])
    func words(_ q: String, _ want: [String]) { #expect(names(roster(all) { $0.choice.query = q; $0.choice.by = .name }).sorted() == want.sorted()) }

    @Test("搜到子进程：列出它的软件，只露出对得上的；收起来就一直收着，换个词又展开") func kids() {
        var r = roster(all) { $0.choice.query = "视频" }
        #expect(names(r) == ["示例浏览器", "网页：视频"] && r.lines[0].isOpen)
        r.toggle(pid: 2345); #expect(names(r) == ["示例浏览器"])
        _ = r.take(list(all, after: 2), hold: false, at: start + 2); #expect(names(r) == ["示例浏览器"])
        r.choice.query = "网页"; r.arrange(); #expect(names(r) == ["示例浏览器", "网页：视频", "网页：文档"] || names(r) == ["示例浏览器", "网页：文档", "网页：视频"])
    }
    @Test("我的软件、系统进程") func kinds() {
        #expect(names(roster(all) { $0.choice.kind = .system }) == ["示例系统进程"])
        #expect(!names(roster(all) { $0.choice.kind = .mine }).contains("示例系统进程"))
    }
}

@Suite("合并") struct Merging {
    let kids = [app(10, "主进程", cpu: 1), app(11, "甲", cpu: 5), app(12, "乙", cpu: 3)]
    var all: [Proc] { [app(10, "示例软件", cpu: 9, kids: kids), app(20, "其他", cpu: 1)] }

    @Test("平时一行，展开以后跟在它下面，也照这一列排") func open() {
        var r = roster(all); #expect(names(r) == ["示例软件", "其他"] && r.lines[0].kids == 3)
        r.toggle(pid: 10); #expect(names(r) == ["示例软件", "甲", "乙", "主进程", "其他"] && r.height == 34 * 2 + 26 * 3)
        // 主进程和整个软件是同一个进程号，两行不能混
        #expect(Set(r.lines.map(\.key)).count == 5)
        r.toggle(pid: 10); #expect(names(r) == ["示例软件", "其他"])
    }
    @Test("刷新、换名次以后还展开着") func kept() {
        var r = roster(all); r.toggle(pid: 10)
        _ = r.take(list([app(20, "其他", cpu: 50), app(10, "示例软件", cpu: 2, kids: kids)]), hold: false, at: start); #expect(names(r) == ["其他", "示例软件", "甲", "乙", "主进程"])
    }
    /// 同名的命令行工具：没有主进程，进程号是开得最早那个的
    private func tools(_ ids: [Int32]) -> Proc { app(ids[0], "示例工具", cpu: 9, kids: ids.count > 1 ? ids.map { app($0, "示例工具", cpu: Double($0)) } : [], path: "/usr/local/bin/demo") }
    @Test("命令行工具合成的一行：领头的退了、换了进程号，还是这一行", arguments: [true, false]) func leader(_ hold: Bool) {
        var r = roster([tools([1, 2, 3]), app(9, "其他", cpu: 1)]); r.toggle(pid: 1); let key = r.lines[0].key
        _ = r.take(list([tools([2, 3]), app(9, "其他", cpu: 1)]), hold: hold, at: start)
        #expect(r.lines[0].key == key && r.lines[0].isOpen && r.lines[0].state == .here && r.lines[0].proc.id == 2 && r.lines[0].kids == 2)
        #expect(r.lines.filter { $0.isChild && $0.state == .here }.map(\.proc.id) == [3, 2] && r.lines.count == (hold ? 5 : 4))
        // 只剩一个时名单里不再分着列，正停着的那一行不能写成“已退出”
        _ = r.take(list([tools([3]), app(9, "其他", cpu: 1)]), hold: true, at: start); #expect(r.line(3, child: 3).state == .here)
    }
    @Test("名字、位置都一样，一个是自己的，两个是系统里不同用户的：各是各的") func twins() {
        let all = [app(1, "a", path: "/x/a"), app(2, "a", system: true, path: "/x/a"), app(3, "a", system: true, path: "/x/a")]; #expect(Set(roster(all).lines.map(\.key)).count == 3)
    }
    @Test("在动的按进程数，不按行数") func counting() {
        let r = roster(all + [app(30, "静的"), app(31, "几乎不动", cpu: 0.04)]); #expect(r.active == 4 && r.total == 6)
    }
}

@Suite("刷新时谁留在原地") struct Holding {
    @Test("停着的时候只换数：不重排，新来的等着，退了的留着位置；松开以后才补上") func hold() {
        var r = roster([app(1, "a", cpu: 9), app(2, "b", cpu: 5), app(3, "c", cpu: 1)])
        let new = list([app(1, "a", cpu: 2), app(3, "c", cpu: 80), app(4, "d", cpu: 99)], after: 2)
        _ = r.take(new, hold: true, at: start + 2)
        #expect(names(r) == ["a", "b", "c"] && r.lines[0].proc.cpu == 2 && r.lines[1].state == .ended && r.lines[2].proc.cpu == 80 && r.most == 80)
        _ = r.take(new, hold: false, at: start + 4); #expect(names(r) == ["d", "c", "a"])
    }
    @Test("展开着的也一样：子进程退了留着，数照换") func children() {
        var r = roster([app(1, "a", cpu: 9, kids: [app(1, "a", cpu: 1), app(5, "甲", cpu: 8)]), app(2, "b", cpu: 5)]); r.toggle(pid: 1)
        _ = r.take(list([app(1, "a", cpu: 1, kids: [app(1, "a", cpu: 1), app(6, "乙", cpu: 3)]), app(2, "b", cpu: 5)]), hold: true, at: start)
        #expect(names(r) == ["a", "甲", "a", "b"] && r.lines[1].state == .ended && r.lines[2].proc.cpu == 1)
    }
    @Test("第一份来的时候手已经放上来了，也要列出来") func first() { var r = Roster(); _ = r.take(list([app(1, "a")]), hold: true, at: start); #expect(names(r) == ["a"]) }
}

@Suite("退出") struct Quitting {
    let all = [app(1, "a", cpu: 9, kids: [app(1, "a"), app(5, "甲")], path: "/x/a.app"), app(2, "b", cpu: 5)]
    private func next(_ r: inout Roster, _ all: [Proc], _ t: Double, hold: Bool = false) -> Roster.News { r.take(list(all, after: t), hold: hold, at: start + t) }

    @Test("先收起来；真的没了就划掉、报一次，帮手晚一步走也不冒出来") func gone() {
        var r = roster(all); r.quit(1); #expect(names(r) == ["b"] && r.height == 34)
        let half = next(&r, [app(5, "a", path: "/x/a.app"), all[1]], 2); #expect(half.gone.isEmpty && half.back.isEmpty && names(r) == ["b"])
        let done = next(&r, [all[1]], 4); #expect(done.gone.map(\.proc.id) == [1] && done.back.isEmpty && r.lines.count == 1); #expect(next(&r, [all[1]], 6).gone.isEmpty)
    }
    @Test("等够了还在，就放回来，只说一次；过一阵不再写“还没退”；写着的时候真退了，也报一声", arguments: [true, false]) func stuck(_ hold: Bool) {
        var r = roster(all); r.quit(1)
        #expect(next(&r, all, 4, hold: hold).back.isEmpty && names(r) == ["b"])
        let back = next(&r, all, 6, hold: hold).back; #expect(back.map(\.proc.id) == [1] && back[0].asks && back[0].how == .asked && names(r) == ["a", "b"] && r.lines[0].state == .stuck && r.lines[0].isAlive)
        var saved = r; #expect(next(&saved, [all[1]], 8, hold: hold).gone.map(\.proc.id) == [1])
        #expect(next(&r, all, 8, hold: hold).back.isEmpty)
        let last = next(&r, all, 40, hold: hold); #expect(r.lines[0].state == .here && last.gone.isEmpty); #expect(next(&r, [all[1]], 42, hold: hold).gone.isEmpty, "早就不算在退了")
    }
    @Test("退了又自己开起来的是新的，马上列出来；老的那个算退了") func again() {
        var r = roster(all); r.quit(1); let news = next(&r, [app(8, "a", cpu: 9, path: "/x/a.app"), all[1]], 7); #expect(news.back.isEmpty && news.gone.map(\.proc.id) == [1] && names(r) == ["a", "b"] && r.lines[0].state == .here)
    }
    @Test("强制退、命令行工具、主程序已经走了的，都不说“在问要不要保存”") func asks() {
        func back(_ id: Int32, _ how: Roster.Leave = .asked, _ left: [Proc]? = nil) -> Bool? { var r = roster(all); r.quit(id, how); return next(&r, left ?? all, 6).back.first?.asks }
        #expect(back(1) == true && back(1, .forced) == false && back(2) == false && back(1, .asked, [app(5, "a", path: "/x/a.app")]) == false)
    }
    @Test("只退一个子进程，软件还在；退软件的主进程，等于退整个软件") func child() {
        var r = roster(all); r.toggle(pid: 1); r.quit(1, child: 5); #expect(names(r) == ["a", "a", "b"])
        r = roster(all); r.toggle(pid: 1); r.quit(1, child: 1); #expect(names(r) == ["b"])
    }
    @Test("命令行工具合成的一行，退领头的那个，只退它一个") func bunch() {
        var r = roster([app(1, "a", kids: [app(1, "a"), app(5, "a")], path: "/x/a")]); #expect(r.lines[0].isBunch); r.toggle(pid: 1); r.quit(1, child: 1); #expect(names(r) == ["a", "a"] && r.whole(r.line(1, child: 5)).proc.id == 5)
    }
    @Test("系统的、我们自己的两个程序，都不给退，说得出为什么；详情照样能看") func refusals() {
        var r = Roster(); r.home = "/Applications/Demo.app/Contents/Helpers/Window.app"
        _ = r.take(list([app(1, "a", cpu: 3, kids: [app(1, "a"), app(7, "b")], path: "/Applications/Demo.app"), app(2, "b", cpu: 2, system: true), app(3, "c", cpu: 1, path: "/Applications/Demo 2.app")]), hold: false, at: start); r.toggle(pid: 1)
        #expect(r.lines.map(\.refusal) == ["本软件，无法退出", "本软件，无法退出", "本软件，无法退出", "系统进程，无法退出", nil])
        for t in Tool.allCases { #expect(r.lines.map { $0.can(t) } == [t == .info, t == .info, t == .info, t == .info, true]) }
    }
}

@Suite("最近一分钟") struct Minute {
    /// 一个软件带一个帮手，帮手用一半
    private func next(_ r: inout Roster, _ cpu: Double?, _ t: Double, born: Double = 0) {
        var kid = app(2, "甲", cpu: cpu.map { $0 / 2 }); kid.started = start - 3600 + born
        _ = r.take(list([app(1, "a", cpu: cpu, kids: [app(1, "a", cpu: 0), kid], path: "/x/a.app")], after: t), hold: false, at: start + t)
    }
    private func seen(_ r: Roster, kid: Bool = false) -> [Double?] { r.lastMinute(r.line(1, child: kid ? 2 : nil)) }

    @Test("两秒记一个，记满 31 个丢最早的；没读到的空着；按单个核算时一起换") func grow() {
        var r = Roster(); next(&r, 1, 0); r.toggle(pid: 1); for i in 1...3 { next(&r, i == 2 ? nil : Double(i), Double(i) * 2) }
        #expect(seen(r) == [1, 1, nil, 3] && seen(r, kid: true) == [0.5, 0.5, nil, 1.5]); r.cores = 10; #expect(seen(r) == [10, 10, nil, 30]); r.cores = 1
        for i in 4...40 { next(&r, Double(i), Double(i) * 2) }; #expect(seen(r).count == Roster.points && seen(r).first == 10 && seen(r).last == 40)
    }
    @Test("同一份来两次只记一次；隔久了、钟往回拨了，从头记；底下的进程号给了别人，只有它从头记") func breaks() {
        var r = Roster(); next(&r, 1, 0); r.toggle(pid: 1); next(&r, 2, 2); next(&r, 2, 2); #expect(seen(r) == [1, 2])
        next(&r, 3, 4, born: 60); #expect(seen(r) == [1, 2, 3] && seen(r, kid: true) == [1.5]); next(&r, 4, 20); #expect(seen(r) == [4]); next(&r, 5, 10); #expect(seen(r) == [5])
    }
}

@Suite("位置") struct Places {
    @Test("高度上是第几行，露着的是哪几行；收起来的一行点不到") func rows() {
        var r = roster((1...20).map { app(Int32($0), "p\($0)", cpu: Double(100 - $0)) }); r.quit(2)
        #expect(r.index(at: 0) == 0 && r.index(at: 33.9) == 0 && r.index(at: 34) == 2 && r.index(at: 34 * 19) == nil && r.index(at: -1) == nil)
        #expect(r.indices(from: 34, to: 102).map { r.lines[$0].proc.id }.filter { $0 != 2 } == [3, 4])
    }
}

/// 跑真的视图，不开窗口
@Suite("表", .serialized) struct Views {
    let feed = Feed(), store = SettingsStore(inMemory: Settings())
    init() {
        Motion.forcedOff = true; ProcsPane.kept = nil; ProcsPane.readPorts = { nil }; ProcsPane.readDetail = { _, _ in ProcDetail() }
        ProcsPane.launch = { _, _ in Issue.record("不该打开什么") }
    }
    func many(_ n: Int, _ f: (Int) -> Double) -> [Proc] { (0..<n).map { app(Int32(1000 + $0), "示例软件 \($0 + 1)", cpu: f($0), path: "/usr/local/bin/demo") } }
    func pane(_ all: [Proc]) -> ProcsPane { feed.push(list(all)); return ProcsPane(feed: feed, ink: .light, store: store) }
    func rows(_ s: Sheet) -> Int { s.layer!.sublayers!.count { $0.bounds.width == Grid.right - Grid.left && !$0.isHidden } }

    @Test("七百行也只有露着的有图层，滚到哪跟到哪，行轮着用") func pooling() {
        let s = pane(many(700) { 700 - Double($0) }).sheet; #expect(rows(s) == 17)
        for y in stride(from: 0.0, through: 20000, by: 777) { s.reflow(top: y) }
        s.reflow(top: .infinity); #expect(rows(s) == 17 && s.layer!.sublayers!.count < 30 && s.top == 700 * 34 + 8 - 556)
    }
    @Test("刷新以后滚动位置、选中、展开都在；选中的退了就不选了") func kept() {
        let p = pane(many(100) { 100 - Double($0) }), s = p.sheet; s.reflow(top: 500); let key = s.key(1050); s.pick(key)
        feed.push(list(many(100) { Double($0) }, after: 2)); #expect(s.top == 500 && s.picked == key && s.roster.lines[0].proc.id == 1099)
        feed.push(list(many(50) { Double($0) }, after: 4)); #expect(s.picked == nil)
    }
    @Test("鼠标停着、开着问话或者详情时不重排") func held() {
        let p = pane(many(30) { 30 - Double($0) }), s = p.sheet; var t = 0.0
        /// 倒过来的一份。返回排在最上面的
        func top(_ up: Bool) -> Int32 { t += 2; feed.push(list(many(30) { up ? Double($0) : 30 - Double($0) }, after: t)); return s.roster.lines[0].proc.id }
        s.hover(.init(key: s.key(1003), part: .cell(.name))); #expect(s.isHeld); s.hover(nil); #expect(!s.isHeld)
        s.ask(s.key(1000), .forced, .icon); #expect(s.isHeld && top(true) == 1000); s.dismiss(); #expect(top(true) == 1029)
        s.pick(s.key(1029)); s.peek(); #expect(s.isHeld && top(false) == 1029); s.dismiss(); #expect(top(false) == 1000)
    }
    @Test("系统的退不了：图标点不动，按键的说一句为什么，停上去写为什么，菜单里灰着") func system() {
        let p = pane([app(1, "示例系统进程", system: true)]), s = p.sheet, k = s.key(1); var said: [String] = []; s.onSay = { said.append($0) }; p.onQuit = { _ in Issue.record("不该退") }; p.onForceQuit = p.onQuit
        for t in [Tool.quit, .kill] { for from in [Sheet.From.icon, .menu, .card] { s.act(t, k, from) } }; #expect(s.asking == nil && said.isEmpty)
        s.act(.quit, k, .key); s.act(.kill, k, .key); #expect(s.asking == nil && said == ["系统进程，无法退出", "系统进程，无法退出"])
        #expect(tip(s, .quit, 17) == .init(text: "系统进程，无法退出") && tip(s, .kill, 17) == .init(text: "系统进程，无法退出") && tip(s, .info, 17) == .init(text: "详情", key: "Space"))
        #expect(s.menu(s.roster.lines[0]).items.map(\.isEnabled) == [true, false, false, false]); s.act(.info, k, .icon); #expect(s.info != nil)
    }
    /// 停在这个图标上写什么。y 是表里的高度
    func tip(_ s: Sheet, _ t: Tool, _ y: CGFloat) -> Sheet.Hint? { s.spot(at: NSPoint(x: Grid.tools + Grid.step * CGFloat(t.rawValue) + 14, y: y)).flatMap(s.tip) }
    /// 这一块里看得见的图层。没进窗口的，底下那些视图的图层还没接上来，得一个个视图去找
    static func layers(_ v: NSView) -> [CALayer] {
        func under(_ l: CALayer) -> [CALayer] { l.isHidden || l.opacity == 0 ? [] : [l] + (l.sublayers ?? []).filter { !($0.delegate is NSView) }.flatMap(under) }
        guard !v.isHidden, v.layer?.opacity != 0 else { return [] }; return (v.layer.map(under) ?? []) + v.subviews.flatMap(layers)
    }
    /// 看得见的字
    func words(_ v: NSView) -> [String] {
        Self.layers(v).compactMap { $0 as? TextLine }.filter { $0.width > 0 }.map(Self.text)
    }
    static func text(_ t: TextLine) -> String { (Swift.Mirror(reflecting: t).children.first { $0.label == "runs" }!.value as! [TextLine.Run]).map(\.text).joined() }

    @Test("一格里写什么：没在用写 0，底下的进程没在用空着；太小写 <0.1；1 写成 1.0，上下对得齐；读不到写“—”") func figures() {
        func said(_ v: Double?, _ r: Rank = .cpu, kid: Bool = false) -> String { Row.figure(v, r, Ink.light.ink, .light, isChild: kid).map(\.text).joined() }
        #expect([said(0), said(0, kid: true), said(0.01), said(0.01, kid: true), said(1), said(12.4), said(nil), said(nil, kid: true)] == ["0", "", "<0.1%", "<0.1%", "1.0%", "12%", "—", "—"])
        #expect(said(5 * 1_048_576, .memory) == "5MB" && said(2 * 1_073_741_824, .memory) == "2.0GB")
    }
    @Test("三个图标：退不了的，后两个一直是淡的，停着也不变深、不变红") func signs() {
        let art = Art(.light, 2)
        /// 这一格里最深的一笔有多深、是不是红的
        func ink(_ i: CGImage, _ t: Tool) -> (dark: Int, red: Bool) {
            var out = [UInt8](repeating: 0, count: 56 * 56 * 4), all = (dark: 0, red: false)
            CGContext(data: &out, width: 56, height: 56, bitsPerComponent: 8, bytesPerRow: 224, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: -64 * t.rawValue, y: 0, width: i.width, height: i.height))
            for k in stride(from: 0, to: out.count, by: 4) where Int(out[k + 3]) > all.dark { all = (Int(out[k + 3]), Int(out[k]) > Int(out[k + 2]) + 60) }; return all
        }
        for lit in [false, true] {
            let can = art.tools(isLit: lit, canQuit: true), not = art.tools(isLit: lit, canQuit: false)
            #expect(ink(can, .info) == ink(not, .info) && Tool.allCases.allSatisfy { ink(can, $0).dark > 200 } && ink(can, .kill).red == lit && !ink(can, .quit).red)
            for t in [Tool.quit, .kill] { #expect((60...130).contains(ink(not, t).dark) && !ink(not, t).red) }
        }
    }
    @Test("按开了多久排，从新到久看着中间时，上面来了新的，正看着的几行不晃") func calm() {
        func all(_ n: Int) -> [Proc] { (0..<n).map { var a = app(Int32(1000 + $0), "示例 \($0)", path: "/x/demo"); a.started = start - 9000 + Double($0) * 10; return a } }
        let p = pane(all(100)), s = p.sheet; p.sort(.age, up: true); s.reflow(top: 500); let i = s.roster.index(at: 500)!, id = s.roster.lines[i].proc.id, gap = 500 - s.roster.lines[i].y
        feed.push(list(all(107), after: 2)); #expect(s.top == s.roster.line(id).y + gap && s.top == 500 + 7 * 34)
    }
    @Test("换页、换深浅色重建以后，接着上次的样子") func reopened() {
        let a = pane(many(100) { 100 - Double($0) }); a.sort(.name, up: true); a.sheet.pick(a.sheet.key(1070)); a.sheet.reflow(top: 340); a.leave()
        let b = ProcsPane(feed: feed, ink: .dark, store: store); #expect(b.sheet.roster.choice.by == .name && b.sheet.roster.choice.up && b.sheet.picked == b.sheet.key(1070) && b.sheet.top == 340)
        // 离开了的那一份不再跟着更新
        feed.push(list(many(3) { Double($0) }, after: 2)); #expect(a.sheet.roster.lines.count == 100 && b.sheet.roster.lines.count == 3)
    }
    @Test("设置里换成按单个核算，名单没换也跟着变；窗口拉高，表跟着高") func settings() {
        feed.machine.efficiencyCores = 4; feed.machine.performanceCores = 8
        let p = pane(many(100) { 50 - Double($0) / 10 }); #expect(p.sheet.roster.most == 50); store.edit { $0.perCoreCPU = true }; p.refresh(feed); #expect(p.sheet.roster.most == 600)
        p.setFrameSize(NSSize(width: 924, height: 1000)); #expect(p.sheet.enclosingScrollView!.frame.height == 836 && rows(p.sheet) == 25)
    }
    @Test("读屏软件能读每一行，三件事都能做，退出先问") func voices() {
        let p = pane([app(1, "示例软件", cpu: 12, path: "/x/a.app"), app(2, "示例系统进程", cpu: nil, system: true)]), s = p.sheet, all = s.accessibilityChildren() as! [RowVoice]
        #expect(all.map { $0.accessibilityValue() as! String } == ["示例软件，CPU 12%，内存 95 MB，GPU 0%，读写 无法读取，网速 无法读取，耗电 无法读取，已运行 1 小时", "示例系统进程，CPU 无法读取，内存 95 MB，GPU 0%，读写 无法读取，网速 无法读取，耗电 无法读取，已运行 1 小时，系统进程，无法退出"])
        #expect(all[0].accessibilityCustomActions()?.map(\.name) == ["详情", "退出", "强制退出"] && all[1].accessibilityCustomActions()?.map(\.name) == ["详情"])
        p.onQuit = { _ in Issue.record("没问就退了") }; _ = all[0].accessibilityCustomActions()![1].handler?(); #expect(s.asking?.how == .asked && s.picked == s.key(1)); s.dismiss()
        _ = all[1].accessibilityPerformPress(); #expect(s.picked == s.key(2) && all[1].isAccessibilitySelected())
    }
    @Test("小横条：窄了圆角跟着收，两头还是圆的；数变了一起走，滚过来的新一行不接着走上一行的") func roundBars() {
        let was = Motion.forcedOff; Motion.forcedOff = false; defer { Motion.forcedOff = was }
        func bars(_ s: Sheet) -> [CALayer] { Views.layers(s).filter { $0.backgroundColor == Ink.light.accentWash && $0.bounds.height == 22 } }
        func isRound(_ l: CALayer) -> Bool { l.cornerRadius == min(6, l.bounds.width / 2) }
        // 从最大的到它的十几分之一，宽的窄的都有
        let s = pane(many(40) { max(6, 100 - Double($0) * 6) }).sheet, first = bars(s)
        #expect(first.contains { $0.bounds.width > 60 } && first.contains { $0.bounds.width < 12 } && first.allSatisfy(isRound) && first.allSatisfy { $0.animationKeys() == nil })
        feed.push(list(many(40) { max(6, 100 - Double($0) * 5.5) }, after: 2)); #expect(bars(s).allSatisfy(isRound)); if Motion.isOff { return }
        let moving = bars(s).filter { $0.animation(forKey: "cornerRadius") != nil }; #expect(!moving.isEmpty && moving.allSatisfy { $0.animation(forKey: "cornerRadius")!.duration == $0.animation(forKey: "bounds")?.duration })
        s.reflow(top: .infinity); #expect(bars(s).count > 10 && bars(s).allSatisfy { $0.animationKeys() == nil })
    }
    @Test("表下面左边那句，页面一搭好就写全了，不压着右边那排按键；窗口拉高、换个排法、换成看端口的，都在", arguments: [Language.zh, .en]) func footnote(_ tongue: Language) async throws {
        Tongue.use(tongue, in: Bundle(path: URL(filePath: #filePath).appending(path: "../../../../../App/Shared").standardized.path)!); defer { Tongue.use(.zh) }
        let p = pane([app(1, "示例软件")]), hints = p.subviews.compactMap { $0 as? Hints }.first!
        func check(_ want: String) {
            guard let t = Views.layers(p).compactMap({ $0 as? TextLine }).first(where: { Self.text($0) == want }) else { Issue.record("没写出来：\(want)"); return }
            #expect(abs(t.width - ProcsPane.width(want, Fonts.text(Size.note))) < 1, "写全了，没截短"); #expect(28 + t.width + 16 <= hints.frame.minX, "不压着右边的")
        }
        let first = L("“—”表示无法读取，系统进程的读写、网速和耗电需要管理员权限"); check(first); p.setFrameSize(NSSize(width: 924, height: 900)); check(first); p.sort(.age, up: true); check(first)
        ProcsPane.readPorts = { [] }; p.show(.ports); try await settle(p); check(L("部分系统进程的端口需要管理员权限才能显示"))
    }
    @Test("停着时的说明：图标叫什么、按哪个键，“—”是什么意思，没写完的名字") func tips() {
        let long = String(repeating: "很长的名字", count: 9), s = pane([app(1, long, cpu: 3, kids: [app(1, "a"), app(3, "b")], path: "/x/a.app"), app(2, "短的", cpu: nil)]).sheet
        func say(_ x: CGFloat, _ y: CGFloat) -> String? { s.spot(at: NSPoint(x: x, y: y)).flatMap(s.tip)?.text }; func at(_ c: Column) -> CGFloat { Grid.x(c, .all) + 4 }
        #expect(Tool.allCases.map { tip(s, $0, 51) } == [.init(text: "详情", key: "Space"), .init(text: "退出", key: "⌫"), .init(text: "强制退出", key: "⌥⌫")])
        #expect(say(80, 17) == long && say(80, 51) == nil && say(at(.cpu), 17) == nil && say(at(.cpu), 51) == "短的：CPU 无法读取" && say(at(.age), 51) == nil && say(5, 17) == nil)
        #expect(s.tip(.init(key: s.key(1), part: .twist)) == .init(text: "展开", key: "→")); s.toggle(s.key(1).app); #expect(s.tip(.init(key: s.key(1), part: .twist)) == .init(text: "收起", key: "←"))
        // 点得着的地方：小三角只有带着子进程的才有，图标之间的空隙不算
        func part(_ x: CGFloat, _ y: CGFloat) -> Sheet.Part? { s.spot(at: NSPoint(x: x, y: y))?.part }
        #expect(part(22, 17) == .twist && part(22, 34 + 52 + 17) == .cell(.name) && part(Grid.tools + 30, 17) == .cell(.age) && part(Grid.right, 17) == nil)
        var p = app(1, "a"); p.started = nil; #expect({ let s = pane([p]).sheet; return s.spot(at: NSPoint(x: at(.age), y: 17)).flatMap(s.tip)?.text }() == "a：运行时间 无法读取")
    }
    @Test("名单是空的、什么都读不到、名字特别长，都不出错") func odd() {
        let p = pane([]); #expect(p.sheet.roster.lines.isEmpty); feed.push(list([app(1, String(repeating: "很长的名字", count: 60), cpu: nil, memory: nil), app(2, "", cpu: 1e12, memory: 1e18)], after: 2)); #expect(p.sheet.roster.lines.count == 2)
        p.sheet.ask(p.sheet.key(1), .forced, .icon); let f = p.sheet.asking!.card.face; #expect(f.frame.size == CGSize(width: 360, height: 132) && (f.layer!.sublayers ?? []).compactMap { $0 as? TextLine }.allSatisfy { $0.width <= 320 })
        p.sheet.pick(p.sheet.key(2)); p.sheet.peek(); #expect(p.sheet.info!.frame.maxX <= 24 + Grid.tools)
    }
    @Test("还没读好时放灰条，读好了换成表；没找到、清空搜索；标题后面那句跟着变") func empties() throws {
        let p = pane([]); #expect(p.filler?.view is Bones && p.total == ""); let bones = p.filler!.view, scroll = p.sheet.enclosingScrollView!.frame; #expect(bones.superview === p && scroll.contains(bones.frame))
        // 灰条还在的时候换一种表、拉高窗口，照新的摆
        p.setFrameSize(NSSize(width: 924, height: 1000)); #expect(p.filler!.view !== bones && p.filler!.view.frame.height > bones.frame.height); p.setFrameSize(NSSize(width: 924, height: 720))
        feed.push(list(many(5) { Double($0) }, after: 2)); #expect(p.filler == nil && p.total == "活跃 4 个，另有 1 个占用极低" && names(p.sheet.roster).count == 5)
        p.search.text = "没有这个"; p.search.onChange?("没有这个"); #expect(p.filler?.text.hasPrefix("无搜索结果可尝试其他名称") == true)
        let clear = try #require(p.filler!.view.subviews.compactMap { $0 as? PushButton }.first); #expect(clear.text == "清空搜索"); clear.onPress?(); #expect(p.filler == nil && p.search.text.isEmpty && names(p.sheet.roster).count == 5)
        // 睡醒、断了一阵，名单又空了
        feed.push(list([], after: 4)); #expect(p.filler?.view is Bones)
    }
    @Test("底下的路径写不下就掐中间，中文英文都不超出去", arguments: ["长", "ab"]) func paths(_ word: String) {
        let font = Fonts.text(11), long = "/Applications/" + String(repeating: word, count: 100) + ".app", s = ProcsPane.short(long, font, 400)
        #expect(s.hasPrefix("/Applications/") && s.hasSuffix(".app") && s.contains("…") && (300...400).contains(ProcsPane.width(s, font)))
        #expect(ProcsPane.short("/Applications/Demo.app", font, 400) == "/Applications/Demo.app" && ProcsPane.short(long, font, 0).count <= 2)
    }
    @Test("开了多久只写最大的一级") func ages() { #expect([-3, 5, 720, 11000, 6.2 * 86400].map(Roster.age) == ["刚打开", "刚打开", "12 分钟", "3 小时", "6 天"]) }
}
