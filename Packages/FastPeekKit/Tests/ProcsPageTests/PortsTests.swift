import AppKit
import Core
import Kit
@testable import ProcsPage
import Testing

/// 谁占着哪几个端口。open 是别的电脑也连得上的；owner 是哪个软件开起来的
private func seats(_ who: [Int32: [Int]], open: Set<Int> = [], owner: [Int32: Int32] = [:]) -> [Core.Port] {
    who.flatMap { id, numbers in numbers.map { Core.Port(number: $0, pid: id, isOpen: open.contains($0), owner: owner[id]) } }.sorted { ($0.number, $0.pid) < ($1.number, $1.pid) }
}
private func table(_ all: [Proc], _ ports: [Core.Port]?, _ change: (inout Roster) -> Void = { _ in }) -> Roster {
    roster(all) { r in r.choice.kind = .ports; r.know(ports); change(&r) }
}
private extension Roster {
    mutating func know(_ ports: [Core.Port]?) { held = ports.map { Dictionary(grouping: $0, by: \.pid) } }
    /// 接一份新的，返回没退掉、放回来的
    mutating func next(_ all: [Proc], _ ports: [Core.Port]?, after t: Double, hold: Bool = false) -> [Proc] { know(ports); return take(list(all, after: t), hold: hold, at: start + t).back.map(\.proc) }
    func at(_ id: Int32) -> Line { lines.first { $0.proc.id == id }! }
    var numbers: [[Int]] { lines.filter { $0.height > 0 }.map { $0.ports.map(\.number) } }
}

/// 一个编辑器带一个帮手，编辑器里开着两个同名的服务，另有一个开机就在的
private let editor = app(10, "示例编辑器", cpu: 6, memory: 9e8, kids: [app(10, "editor", cpu: 5), app(11, "示例帮手", cpu: 1)], path: "/x/DemoEditor.app")
private let services = app(20, "demo-web", cpu: 9, kids: [app(20, "demo-web", cpu: 2, memory: 3e8), app(21, "demo-web", cpu: 7, memory: 1e8)], path: "/usr/local/bin/demo-web")
private let base = app(30, "demo-db", cpu: 4, memory: 2e8, path: "/usr/local/bin/demo-db")
private let all = [editor, services, base], owner: [Int32: Int32] = [20: 10, 21: 10, 30: 30]

@Suite("占用端口") struct PortTable {
    let usual = seats([11: [49210], 20: [5173, 9229], 21: [3000], 30: [5432]], open: [9229], owner: owner)

    @Test("一行是一个进程，不按软件合；属于哪个软件写在后面，端口从小到大") func rows() {
        let r = table(all, usual)
        #expect(names(r) == ["demo-web", "demo-web", "demo-db", "示例帮手"] && r.numbers == [[3000], [5173, 9229], [5432], [49210]])
        #expect(r.lines.map(\.whose) == ["示例编辑器", "示例编辑器", nil, "示例编辑器"] && r.lines.map(\.isExposed) == [false, true, false, false])
        #expect(r.lines.allSatisfy { !$0.isChild && $0.kids == 0 && $0.can(.quit) } && r.portCount == (5, 1))
        // 两个同名的各是各的，退一个不带走另一个
        #expect(r.whole(r.lines[1]).proc.id == 20 && r.whole(r.lines[1]).proc.children.isEmpty)
    }
    @Test("软件的主进程占着的，写成这个软件；退的还是它这一个，不带上别的") func main() {
        let r = table(all, seats([10: [7000], 11: [49210]])), l = r.lines[0], it = r.whole(l).proc
        #expect(l.owner == nil && it.id == 10 && it.name == "示例编辑器" && it.path == "/x/DemoEditor.app" && it.children.isEmpty && it.cpu == 5)
        #expect(r.frees(l) == ([7000], []) && r.frees(r.lines[1]) == ([49210], []))
    }
    @Test("名字里已经带着软件名的，后面不再说一遍，可还是归它") func twice() {
        let r = table([app(1, "Demo", kids: [app(1, "demo"), app(2, "demo"), app(3, "Demo Helper"), app(4, "helper")], path: "/x/Demo.app")], seats([1: [1], 2: [2], 3: [3], 4: [4]]))
        #expect(r.lines.map(\.whose) == [nil, nil, nil, "Demo"] && r.lines.map { $0.owner?.name } == [nil, "Demo", "Demo", "Demo"])
    }
    @Test("开它的不是正经软件、已经不在了，就不写属于谁") func orphans() {
        #expect(table(all, seats([20: [1], 21: [2]], owner: [20: 30, 21: 999])).lines.allSatisfy { $0.owner == nil })
    }
    @Test("别的进程也占着同一个端口的，退了也放不开") func shared() {
        let r = table(all, seats([20: [8787, 9229], 21: [8787]])); #expect(r.frees(r.lines[0]) == ([9229], [8787]) && r.frees(r.lines[1]) == ([], [8787]) && r.portCount == (2, 0))
    }
    @Test("看进程、看端口，各记各的排法") func orders() {
        var r = table(all, usual); #expect(r.choice.by == .port && r.choice.up)
        r.choice.up = false; r.arrange(); #expect(r.numbers == [[49210], [5432], [5173, 9229], [3000]])
        r.choice.by = .cpu; r.arrange(); #expect(r.lines.map(\.proc.id) == [21, 30, 20, 11] && r.share(r.lines[0]) == 1)
        r.choice.by = .memory; r.arrange(); #expect(r.lines.map(\.proc.id).prefix(2) == [20, 30])
        r.choice.by = .name; r.choice.up = false; r.arrange(); #expect(r.lines.map(\.proc.id).filter { $0 != 11 } == [30, 21, 20], "名字一样的，端口小的在前")
        // 别的电脑也能连的在前，一样的按名字
        r.choice.by = .reach; r.choice.up = false; r.arrange(); #expect(r.lines.map(\.isExposed) == [true, false, false, false]); r.choice.up = true; r.arrange(); #expect(r.lines.last?.isExposed == true); r.choice.by = .name; r.choice.up = false
        r.choice.kind = .all; #expect(r.choice.by == .cpu && !r.choice.up); r.arrange(); #expect(names(r) == ["demo-web", "示例编辑器", "demo-db"])
        r.choice.kind = .ports; #expect(r.choice.by == .name)
    }
    @Test("搜名字、软件名、文件名、端口号都行；端口从头几位对起；进程号不认", arguments: [
        ("5173", [20]), ("51", [20]), ("localhost:5173", [20]), (":3000", [21]), ("173", []), ("4", [11]), ("30", [21]), ("demo-db", [30]), ("编辑器", [21, 20, 11]), ("demoeditor", [21, 20, 11]), ("帮手", [11]), ("localhost:", []), (":", []),
    ] as [(String, [Int32])]) func finding(_ q: String, _ want: [Int32]) { #expect(table(all, usual) { $0.choice.query = q }.lines.map(\.proc.id) == want) }
    @Test("搜到的端口排到前面，写不下时也看得见") func hit() { #expect(table(all, usual) { $0.choice.query = "92" }.numbers == [[9229, 5173]]) }

    @Test("停着的时候谁都不挪，只换数；放开了的留着位置写“已放开”，新来的等着") func holding() {
        var r = table(all, usual), more = all; more[2].cpu = 50
        _ = r.next(more, seats([20: [5173, 9229, 9230], 21: [2999], 40: [1]], owner: owner), after: 2, hold: true)
        #expect(r.lines.map(\.proc.id) == [21, 20, 30, 11] && r.numbers == [[2999], [5173, 9229, 9230], [5432], [49210]] && r.lines.map(\.state) == [.here, .here, .ended, .ended])
        #expect(r.lines[2].ending == "已释放" && r.lines[2].proc.cpu == 4 && !Tool.allCases.contains(where: r.lines[2].can))
        _ = r.next(more, seats([20: [5173]]), after: 4); #expect(r.numbers == [[5173]])
        // 没读到不等于都放开了
        _ = r.next(more, nil, after: 6, hold: true); #expect(r.lines.isEmpty)
    }
    @Test("端口真的没了才划掉，进程还在收尾也算退完") func freed() {
        var r = table(all, usual); r.quit(r.at(30), .asked, at: start); #expect(r.numbers == [[3000], [5173, 9229], [49210]])
        _ = r.next(all, usual, after: 2); #expect(r.at(30).state == .leaving)
        #expect(r.next(all, seats([20: [5173]]), after: 4).isEmpty && r.numbers == [[5173]])
        // 划掉以后又占上了，是新的
        _ = r.next(all, seats([30: [5432]]), after: 6); #expect(r.at(30).state == .here)
    }
    @Test("退了报一声放开了哪几个；别的进程也占着的不算放开") func freedWhich() {
        var r = table(all, seats([20: [8787, 9229], 21: [8787]])); r.quit(r.at(20), .asked, at: start); r.know(seats([21: [8787]]))
        let news = r.take(list(all, after: 2), hold: false, at: start + 2); #expect(news.gone.map(\.ports) == [[9229]] && news.gone.map(\.proc.id) == [20])
    }
    @Test("几秒以后还占着，放回来写“还没退”；进程退了、端口归了别人，不算没退") func stuck() {
        var r = table(all, usual); r.quit(r.at(20), .asked, at: start); #expect(r.next(all, usual, after: 6).map(\.id) == [20] && r.at(20).state == .stuck && r.at(20).can(.quit))
        r = table(all, usual); r.quit(r.at(20), .asked, at: start)
        #expect(r.next([editor, app(21, "demo-web", path: "/usr/local/bin/demo-web"), base], seats([21: [3000, 5173]]), after: 6).isEmpty && r.numbers == [[3000, 5173]])
    }
    @Test("退哪个收哪个，软件的别的行还在；软件没退掉，多半是在问要不要保存") func together() {
        let mixed = seats([10: [7000], 11: [49210], 30: [5432]])
        var r = table(all, mixed); r.quit(r.at(11), .asked, at: start); #expect(r.numbers == [[5432], [7000]])
        r = table(all, mixed); r.quit(r.at(10), .asked, at: start); #expect(r.numbers == [[5432], [49210]])
        r.know(mixed); let back = r.take(list(all, after: 6), hold: false, at: start + 6).back; #expect(back.map(\.proc.name) == ["示例编辑器"] && back[0].asks && r.at(10).state == .stuck && r.at(11).state == .here)
    }
    @Test("在这儿退的，换去看全部进程，还是等进程真的没了；读不到端口时也看进程") func elsewhere() {
        var r = table(all, usual); r.quit(r.at(30), .asked, at: start); r.choice.kind = .all; #expect(r.next(all, seats([:]), after: 6).map(\.id) == [30])
        r = table(all, usual); r.quit(r.at(30), .asked, at: start); #expect(r.next(all, nil, after: 6).map(\.id) == [30] && r.lines.isEmpty)
    }
    @Test("系统的、我们自己的，端口也不给放") func refusals() {
        var r = Roster(); r.home = "/x/DemoEditor.app"; r.choice.kind = .ports; r.know(seats([10: [1], 11: [2], 50: [3]]))
        _ = r.take(list(all + [app(50, "示例系统进程", system: true)]), hold: false, at: start); #expect(r.lines.map { $0.can(.quit) } == [false, false, false] && r.lines.allSatisfy { $0.can(.info) })
    }

    @Test("一行写得下几个：全写得下就全写，写不下要给“等几个”留位置，再挤也写一个") func fitting() {
        func n(_ numbers: [Int], _ room: CGFloat, _ tail: CGFloat = 40) -> Int { Ports.fit(numbers.map { Core.Port(number: $0, pid: 1, isOpen: false) }, room: room, tail: tail) }
        let one = ProcsPane.width("8080", Fonts.number(Size.row)), four = [8080, 8081, 8082, 8083], room = one * 4 + 10 * 3 + 0.5
        #expect(n(four, room) == 4 && n(four, room - 1) == 2 && n(four, room - 1, 20) == 3 && n(four, 10) == 1 && n([80], 10) == 1 && n([80, 443], 200) == 2 && n([], 10) == 0)
        // 真的那一格：四个四位数正好写下，五个就要省
        #expect(Ports.shown(seats([1: four])) == 4 && Ports.shown(seats([1: four + [8084]])) == 3 && (2...4).contains(Ports.shown(seats([1: [60000, 60001, 60002, 60003]]))))
    }
    @Test("夹在话里怎么说") func words() {
        #expect([[80], [80, 443], [1, 2, 3], [1, 2, 3, 4, 5]].map { Ports.names($0) } == ["80 端口", "端口 80、443", "端口 1、2、3", "1、2、3 等 5 个端口"])
    }
}

/// 跑真的视图，不开窗口。和别的视图测试排着队跑，它们共用“上次的样子”
extension Views {
    private nonisolated final class Reads: @unchecked Sendable {
        private let lock = NSLock(); private var n = 0, now: [Core.Port]?
        init(_ now: [Core.Port]?) { self.now = now }
        var count: Int { lock.withLock { n } }
        func set(_ p: [Core.Port]?) { lock.withLock { now = p } }
        func read() -> [Core.Port]? { #expect(!Thread.isMainThread); return lock.withLock { n += 1; return now } }
    }
    private func ports(_ all: [Proc], _ ports: [Core.Port]?) -> (ProcsPane, Reads) {
        let reads = Reads(ports); ProcsPane.readPorts = { reads.read() }; return (pane(all), reads)
    }
    /// 等后台那一遍读完、画上
    func settle(_ p: ProcsPane) async throws { var n = 0; while p.isReading, n < 1000 { try await Task.sleep(for: .milliseconds(2)); n += 1 }; try #require(!p.isReading) }
    private func opened(_ all: [Proc], _ seats: [Core.Port]?) async throws -> (ProcsPane, Reads) { let (p, r) = ports(all, seats); p.show(.ports); try await settle(p); return (p, r) }

    @Test("只在看着这张表时读，每来一份进程读一次；先读到了再换过去；离开就停") func reading() async throws {
        let (p, reads) = ports(all, seats([20: [5173]])); feed.push(list(all, after: 2)); #expect(reads.count == 0 && !p.isReading)
        p.show(.ports); #expect(p.sheet.roster.choice.kind == .all && names(p.sheet.roster).count == 3)
        try await settle(p); #expect(reads.count == 1 && p.sheet.roster.numbers == [[5173]])
        reads.set(seats([20: [5173, 5174]])); p.refresh(feed); #expect(!p.isReading, "名单没换，不用再读")
        feed.push(list(all, after: 4)); #expect(p.isReading); feed.push(list(all, after: 5)); try await settle(p); #expect(reads.count == 2 && p.sheet.roster.numbers == [[5173, 5174]])
        p.show(.mine); feed.push(list(all, after: 6)); #expect(!p.isReading && reads.count == 2)
        // 还没读到就又换走了，读回来的不能把表换回去
        p.show(.ports); p.show(.system); try await settle(p); #expect(p.sheet.roster.choice.kind == .system)
        p.show(.ports); try await settle(p); p.leave(); let n = reads.count; feed.push(list(all, after: 8)); #expect(!p.isReading && reads.count == n)
    }
    @Test("换页、换深浅色回来，马上就有上次的，不闪空的") func portsReopened() async throws {
        let (a, _) = try await opened(all, seats([20: [5173], 30: [5432]])); a.sort(.memory, up: false); a.sheet.pick(a.sheet.roster.lines[1].key); a.leave()
        let b = ProcsPane(feed: feed, ink: .dark, store: store); #expect(b.sheet.roster.choice.kind == .ports && b.sheet.roster.choice.by == .memory && names(b.sheet.roster) == ["demo-web", "demo-db"] && b.sheet.picked == b.sheet.roster.lines[1].key)
        #expect(b.isReading); try await settle(b)
    }
    @Test("表头：点“端口”先从小到大，别的先从大到小，再点反过来；每一列都能排，只有“操作”是写着的") func portHead() async throws {
        let (p, _) = try await opened(all, seats([20: [5173]])), h = p.subviews.compactMap { $0 as? Heads }.first!, c = { p.sheet.roster.choice }
        func heads() -> [Press] { h.subviews.compactMap { $0 as? Press } }
        h.onSort?(.cpu); #expect(c().by == .cpu && !c().up); h.onSort?(.port); #expect(c().by == .port && c().up); h.onSort?(.port); #expect(!c().up)
        #expect(heads().map { $0.accessibilityLabel() } == ["按名称排序", "按端口排序", "按连接范围排序", "按CPU排序", "按内存排序", "按运行时间排序"])
        for ports in [true, false] {
            if !ports { p.show(.all); #expect(heads().count == 8) }
            let age = heads().last!; #expect(age.frame.minX + 4 == Grid.x(.age, ports ? .ports : .all) && age.frame.maxX <= Grid.tools + 4 && age.accessibilityValue() == nil)
            age.onPress?(); #expect(c().by == .age && !c().up && age.accessibilityValue() as? String == "从大到小"); age.onPress?(); #expect(c().up && age.accessibilityValue() as? String == "从小到大")
        }
    }
    @Test("空的时候说清是没有、没找到，还是读不到") func portsEmpty() async throws {
        func said(_ p: ProcsPane) -> [String] { p.filler.map { words($0.view) } ?? [] }
        var (p, _) = try await opened(all, []); #expect(said(p) == ["没有软件占用端口", "有软件等待连接时显示在此处"] && p.total == "")
        p.leave(); ProcsPane.kept = nil; (p, _) = try await opened(all, nil); #expect(said(p) == ["无法读取"])
        p.leave(); ProcsPane.kept = nil; (p, _) = try await opened(all, seats([20: [5173]], open: [5173])); #expect(p.filler == nil && p.total == "占用 1 个端口，其中 1 个允许其他电脑连接"); p.search.onChange?("9")
        #expect(p.sheet.roster.lines.isEmpty && said(p) == ["无搜索结果", "可尝试其他名称或端口", "清空搜索"] && p.search.input.accessibilityLabel() == "搜索名称或端口")
    }
    @Test("退出：交出去的是对的那个；提示和问话说清放开哪个端口；放开了说一声") func freeing() async throws {
        let (p, _) = try await opened(all, seats([10: [7000], 11: [49210], 20: [8787, 9229], 21: [8787], 30: [80, 443, 3306, 6379]])), s = p.sheet; var asked: [Proc] = [], forced: [Proc] = []
        p.onQuit = { asked.append($0) }; p.onForceQuit = { forced.append($0) }
        func key(_ id: Int32) -> Roster.Key { s.roster.at(id).key }
        func tip(_ id: Int32, _ t: Tool) -> String? { s.tip(.init(key: key(id), part: .tool(t)))?.text }
        #expect(tip(30, .quit) == "退出并释放 4 个端口" && tip(11, .quit) == "退出并释放 49210 端口" && tip(20, .quit) == "退出并释放 9229 端口" && tip(21, .quit) == "退出" && tip(11, .kill) == "强制退出" && tip(30, .info) == "详情")
        func card(_ id: Int32, _ how: Roster.Leave) -> String? { s.ask(key(id), how, .icon); return s.asking?.card.accessibilityLabel() }
        #expect(card(20, .forced) == "强制退出 demo-web 将释放 9229 端口。未保存的内容将丢失。" && card(21, .forced) == "强制退出 demo-web 未保存的内容将丢失。8787 端口仍被其他进程占用，无法释放。")
        #expect(card(30, .asked) == "退出 demo-db 将释放 80、443、3306 等 4 个端口。软件会先完成收尾再退出。" && card(10, .asked) == "退出 示例编辑器 将释放 7000 端口。如有未保存的内容，软件会先提示。")
        s.dismiss(); s.act(.quit, key(20), .menu); #expect(asked.map(\.id) == [20] && asked[0].children.isEmpty)
        s.act(.kill, key(10), .menu); #expect(forced.isEmpty); s.asking?.card.yes(); #expect(forced.map(\.id) == [10] && forced[0].children.isEmpty && s.roster.numbers == [[80, 443, 3306, 6379], [8787], [49210]])
        s.know(seats([11: [49210], 21: [8787], 30: [80, 443, 3306, 6379]])); s.take(list(all, after: 2), cores: 1); #expect(["已退出 demo-web，已释放 9229 端口", "已退出 示例编辑器，已释放 7000 端口"].contains(words(p.toast).first))
        // 详情卡里也写着占的哪几个；按钮上只写“退出”
        s.act(.info, key(30), .icon); #expect(s.info?.facts?.items.first { $0.name == "占用端口" }?.value == "80、443、3306、6379" && s.info!.stops.compactMap { ($0 as? PushButton)?.text } == ["在访达里打开", "退出", "强制退出"])
    }
    @Test("键盘和看进程时一样：上下选，删除先问，回车点头，Esc 收起来") func portKeys() async throws {
        let (p, _) = try await opened(all, seats([20: [5173], 30: [5432]])), s = p.sheet, web = s.roster.at(20).key, db = s.roster.at(30).key; var asked: [Int32] = []; p.onQuit = { asked.append($0.id) }
        s.moveDown(nil); s.moveDown(nil); #expect(s.picked == db); s.insertNewline(nil); s.moveLeft(nil); s.moveRight(nil); #expect(s.roster.lines.count == 2 && s.picked == db && s.asking == nil)
        s.deleteBackward(nil); #expect(asked.isEmpty && s.asking?.card.accessibilityLabel()?.contains("将释放 5432 端口。") == true); s.cancelOperation(nil); #expect(s.asking == nil)
        s.deleteBackward(nil); s.insertNewline(nil); #expect(asked == [30] && s.picked == web && s.roster.numbers == [[5173]])
    }
    @Test("读屏软件：念名字、属于谁、哪些端口、谁能连；停着时把没写全的写全") func portVoices() async throws {
        let long = String(repeating: "很长的名字", count: 9), many = Array(8000...8011)
        let (p, _) = try await opened([editor, app(20, "demo-web", cpu: 2, memory: 3e8, path: "/usr/local/bin/demo-web"), app(40, long, path: "/usr/local/bin/x")], seats([20: [5173, 9229], 40: many], open: [9229], owner: [20: 10, 40: 10])), s = p.sheet
        let voices = s.accessibilityChildren() as! [RowVoice]
        #expect(voices[0].accessibilityValue() as? String == "demo-web，属于 示例编辑器，端口 5173、9229，连接范围 允许其他电脑，CPU 2%，内存 286 MB，已运行 1 小时")
        #expect(voices[0].accessibilityCustomActions()?.map(\.name) == ["详情", "退出并释放 2 个端口", "强制退出"])
        func tip(_ x: CGFloat, _ row: CGFloat) -> String? { s.spot(at: NSPoint(x: x, y: row * 34 + 17)).flatMap(s.tip)?.text }; func x(_ c: Column) -> CGFloat { Grid.x(c, .ports) + 4 }
        #expect(tip(80, 0) == nil && tip(x(.port), 0) == nil && tip(x(.reach), 0) == "允许其他电脑连接 9229 端口" && tip(x(.cpu), 0) == nil)
        #expect(tip(80, 1) == long + "，属于 示例编辑器" && tip(x(.port), 1) == "端口 " + many.map { String($0) }.joined(separator: "、") && tip(x(.reach), 1) == nil)
    }
}
