import AppKit
import Core
import Kit
@testable import ProcsPage
import Testing

/// 详情卡里写哪几样、怎么写。只挑字，不碰界面
@Suite("详情卡里写的") struct Written {
    /// 挑出这一行的字。每样写成“名字 数 小字”
    private func facts(_ all: [Proc], _ id: Int32, child: Int32? = nil, _ d: ProcDetail = ProcDetail(), version: String? = nil, ports: [Core.Port]? = nil) -> (note: String, items: [String], unknown: [String]) {
        var r = roster(all) { if let ports { $0.choice.kind = .ports; $0.held = Dictionary(grouping: ports, by: \.pid) } }; if child != nil { r.toggle(pid: id) }
        let f = Facts(ports == nil ? r.line(id, child: child) : r.lines[0], r, d, version: version)
        return (f.note, f.items.map { [$0.name, $0.value, $0.note].filter { !$0.isEmpty }.joined(separator: " ") }, f.items.filter(\.isUnknown).map(\.name))
    }
    private func detail(_ f: (inout ProcDetail) -> Void) -> ProcDetail { var d = ProcDetail(); f(&d); return d }

    @Test("一个软件：八样，先后和定稿一样；几个进程合成一行的不写最高到过多少") func whole() {
        var p = app(20, "示例软件", cpu: 2, memory: 3.4 * 1_073_741_824, kids: [app(20, "示例软件"), app(21, "帮手")], path: "/Applications/Demo.app"); p.seconds = 54_420
        let d = detail { $0.read = 3.8e9; $0.written = 9.1e9; $0.threads = 42; $0.user = .me; $0.opener = .system; $0.ports = [3000] }, f = facts([p], 20, d, version: "27.0")
        #expect(f.note == "版本 27.0，2 个进程" && f.unknown.isEmpty)
        #expect(f.items == ["内存 3.4 GB", "累计读写 读 3.8 GB，写 9.1 GB", "CPU 用时 15 小时 7 分", "运行时间 1 小时 " + Facts.opened(start - 3600, start), "进程号 20 42 个线程", "打开来源 系统 当前用户", "占用端口 3000", "文件位置 /Applications/Demo.app"])
    }
    @Test("只有一个进程的写最高到过多少；底下的一个写属于谁，名字一样的不说两遍") func one() {
        let kid = app(21, "帮手", memory: 1e9), all = [app(20, "示例软件", kids: [app(20, "示例软件"), kid], path: "/x/Demo.app")], d = detail { $0.peak = 2 * 1_073_741_824; $0.threads = 1; $0.opener = .app("示例软件"); $0.user = .other }
        let f = facts(all, 20, child: 21, d); #expect(f.note == "属于 示例软件" && f.items.first == "内存 954 MB 最高 2 GB" && f.items.contains("进程号 21 1 个线程") && f.items.contains("打开来源 示例软件 其他用户"))
        #expect(facts(all, 20, child: 20, d).note == "1 个进程" && facts([app(5, "demo", path: "/x/demo")], 5).note == "1 个进程")
    }
    @Test("系统的：说不能退，读不到的写“读不到”；“系统”那一行说清里面有什么；合成一行的命令行工具，进程号写从哪个起") func system() {
        var p = app(9, "示例系统进程", system: true, path: "/usr/libexec/demo"); p.seconds = 90; let f = facts([p], 9, detail { $0.threads = 5; $0.opener = .kernel; $0.user = .system })
        #expect(f.note == "系统进程，无法退出" && f.unknown == ["累计读写"] && f.items.contains("累计读写 无法读取") && f.items.contains("CPU 用时 1 分") && f.items.contains("进程号 9 5 个线程") && f.items.contains("打开来源 系统内核 系统用户"))
        let rest = facts([app(0, "系统", memory: 12 * 1_073_741_824, system: true)], 0); #expect(rest.note == "多个进程合计" && rest.items == ["内存 12 GB", "包含内容 包含无法读取和短时运行的进程"])
        #expect(facts([app(7, "demo", kids: [app(7, "demo"), app(8, "demo")], path: "/x/demo")], 7).items.contains("进程号 7 起"))
    }
    @Test("什么都没读到、没有位置，也写得出来；名单里读不到的不写成 0") func nothing() {
        var p = app(3, "a", cpu: nil, memory: nil); p.started = nil; let f = facts([p], 3); #expect(f.items == ["内存 无法读取", "累计读写 无法读取", "CPU 用时 无法读取", "运行时间 无法读取", "进程号 3"] && f.unknown.count == 4)
    }
    @Test("端口写前六个，再多说一共几个；没问到时用表里带来的") func ports() {
        let d = detail { $0.ports = Array(8000...8007) }; #expect(facts([app(3, "a")], 3, d).items.last == "占用端口 8000、8001、8002、8003、8004、8005 等 8 个")
        #expect(facts([app(3, "a")], 3, ports: [9229, 5173].map { Core.Port(number: $0, pid: 3, isOpen: false) }).items.last == "占用端口 5173、9229")
    }
    @Test("自己的文件夹写成 ~") func place() { #expect(facts([app(3, "a", path: NSHomeDirectory() + "/Demo.app")], 3).items.last == "文件位置 ~/Demo.app") }
    @Test("一共用了多少 CPU：只写最大的两级") func spans() { #expect([0, 59, 60, 3599, 3600, 54_420, 172_799, 172_800, 1e7].map(Facts.span) == ["不到 1 分", "不到 1 分", "1 分", "59 分", "1 小时 0 分", "15 小时 7 分", "47 小时 59 分", "2 天 0 小时", "115 天 17 小时"]) }
    @Test("几时打开的：看日子不看隔了几小时；钟往回拨过，也不写成将来") func opened() {
        var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; let now = Date(timeIntervalSince1970: 1_778_307_200) // 2026-05-09 06:13:20
        func said(_ ago: Double) -> String { Facts.opened(now - ago, now, c) }; func clock(_ ago: Double) -> String { Format.clock(now - ago, calendar: c) }
        #expect(said(3600) == "打开于今天 \(clock(3600))" && said(-600) == "打开于今天 \(clock(-600))" && said(-86400) == "打开于今天 \(clock(-86400))" && said(6.5 * 3600) == "打开于昨天 \(clock(6.5 * 3600))" && said(30 * 3600) == "打开于昨天 \(clock(30 * 3600))" && said(7 * 86400) == "打开于 5 月 2 日 \(clock(7 * 86400))")
    }
}

/// 真的卡片
extension Views {
    /// 一个软件带一个帮手，一个命令行工具，一个系统的，一个不知道在哪的系统的
    private var mixed: [Proc] {
        [app(10, "示例软件", cpu: 9, kids: [app(10, "主进程", cpu: 5), app(11, "帮手", cpu: 4)], path: "/bin/ls.app"), app(20, "示例工具", cpu: 7, path: "/bin/ls"), app(30, "示例系统进程", cpu: 5, system: true, path: "/bin/ls"), app(40, "没位置的", cpu: 3, system: true)]
    }
    private func said(_ s: Sheet) -> String { s.info?.accessibilityLabel() ?? "没开" }
    private func value(_ s: Sheet, _ name: String) -> String? { s.info?.facts?.items.first { $0.name == name }?.value }

    @Test("详情：再叫一次收起；开着时点别的行、点别的行的图标，它跟着换；谁也没选着就收掉") func details() {
        let s = pane(mixed).sheet; s.act(.info, s.key(10), .icon); #expect(said(s) == "示例软件 的详情" && s.picked == s.key(10)); let card = s.info
        s.act(.info, s.key(20), .icon); #expect(said(s) == "示例工具 的详情" && s.info === card && s.picked == s.key(20)); s.pick(s.key(30)); #expect(said(s) == "示例系统进程 的详情")
        s.act(.info, s.key(30), .key); #expect(s.info == nil && s.picked == s.key(30)); s.peek(opens: true); s.peek(opens: true); #expect(s.info != nil); s.pick(nil); #expect(s.info == nil)
        // 问一句和详情同一时刻只有一张
        s.act(.info, s.key(10), .menu); s.act(.kill, s.key(10), .card); #expect(s.info == nil && s.asking != nil); s.act(.info, s.key(10), .icon); #expect(s.info != nil && s.asking == nil)
        #expect(s.stage!.subviews.count == 1); s.info?.onClose?(); #expect(s.info == nil && s.stage!.subviews.isEmpty)
    }
    @Test("开着时数跟着走；它退了又打开，说的是新的那个；没了，卡自己收，也不再选着谁") func follows() {
        var asked: [Int32] = []; ProcsPane.readDetail = { p, all in asked.append(p.id); var d = ProcDetail(); d.threads = Int(all.time.timeIntervalSince(start)) + 1; return d }
        func one(_ id: Int32, memory: Double, _ ago: Double) -> Proc { var p = app(id, "示例软件", cpu: 9, memory: memory, path: "/x/Demo.app"); p.started = start - ago; return p }; func next(_ all: [Proc], _ t: Double) { feed.push(list(all + many(3) { Double($0) }, after: t)) }
        let p = pane([one(7, memory: 1_048_576 * 100, 3600)] + many(3) { Double($0) }), s = p.sheet; #expect(asked.isEmpty, "没开卡就不问"); s.act(.info, s.key(7), .icon)
        #expect(value(s, "内存") == "100 MB"); next([one(7, memory: 1_048_576 * 200, 3600)], 2); #expect(value(s, "内存") == "200 MB" && s.info?.facts?.items.first { $0.name == "进程号" }?.note == "3 个线程")
        next([one(88, memory: 1_048_576 * 50, -3)], 4); #expect(value(s, "进程号") == "88" && value(s, "运行时间") == "刚打开"); #expect(asked == [7, 7, 88])
        next([], 6); #expect(s.info == nil && s.picked == nil && s.stage!.subviews.isEmpty); next([], 8); #expect(asked.count == 3)
    }
    @Test("最近一分钟的曲线从右头长起：刚看见它时只有右头一小截，记满了才从左头画起") func grows() {
        let p = pane([app(7, "示例软件", cpu: 9, path: "/x/Demo.app")]), s = p.sheet; s.pick(s.key(7)); s.peek()
        /// 线从左数几点的地方画起。线画在遮罩上
        func from() -> CGFloat? { let w = s.info!.subviews.compactMap { $0 as? Wave }.first!; return Views.layers(w).compactMap { ($0.mask as? CAShapeLayer)?.path?.boundingBox.minX }.min() }
        func next(_ i: Int) { feed.push(list([app(7, "示例软件", cpu: Double(9 + i % 3), path: "/x/Demo.app")], after: Double(i) * 2)) }
        for i in 1...3 { next(i) }; #expect(from().map { $0 > 250 } == true); for i in 4...40 { next(i) }; #expect(from().map { $0 < 1 } == true)
    }
    @Test("底下的按钮：访达靠左，退出和强制退出靠右；系统的只剩访达，不知道在哪的一个都没有；子进程的也能找") func buttons() {
        let p = pane(mixed), s = p.sheet; var found: [String] = [], quits: [Int32] = [], notes: [String] = []; s.find = { found.append($0.path) }; s.onSay = { notes.append($0) }; p.onQuit = { quits.append($0.id) }
        func open(_ id: Int32, child: Int32? = nil) -> [PushButton] { s.pick(s.key(id, child: child)); s.peek(opens: true); return s.info!.subviews.compactMap { $0 as? PushButton } }
        let all = open(10); #expect(all.map(\.text) == ["在访达里打开", "退出", "强制退出"] && all[0].frame.minX == 16 && all[2].frame.maxX == InfoCard.width - 16 && Set(all.map(\.frame.minY)).count == 1 && all[0].frame.maxX < all[1].frame.minX)
        #expect(s.info!.frame.height == all[0].frame.maxY + 16); all[0].onPress?(); #expect(found.isEmpty && notes == ["找不到 示例软件 的文件"], "文件没了说一句")
        #expect(open(30).map(\.text) == ["在访达里打开"]); open(30)[0].onPress?(); #expect(found == ["/bin/ls"]); #expect(open(40).isEmpty && s.info!.stops.count == 1)
        s.dismiss(); s.toggle(s.key(10).app); #expect(open(10, child: 11).isEmpty == false || s.roster.line(10, child: 11).proc.path == nil)
        // 退出不再问，强制退出还要问
        open(10)[2].onPress?(); #expect(s.asking?.how == .forced && quits.isEmpty); s.dismiss(); open(10)[1].onPress?(); #expect(quits == [10] && s.info == nil && s.picked == nil)
    }
    @Test("卡片贴着那一行，不出表的上下边；滚走了留在边上，滚回来跟回来") func places() {
        let p = pane(many(60) { 60 - Double($0) }), s = p.sheet, scroll = s.enclosingScrollView!; func at() -> CGFloat { s.info!.frame.minY }
        let low = scroll.frame.minY - Grid.head + 8, high = scroll.frame.maxY - 8
        s.pick(s.key(1000)); s.peek(); #expect(at() == scroll.frame.minY - 12 && s.info!.frame.maxX == 24 + Grid.tools - 10); s.pick(s.key(1005)); #expect(at() == scroll.frame.minY + 5 * 34 - 12)
        s.pick(s.key(1015)); #expect(s.info!.frame.maxY == high); s.reflow(top: 1200); #expect(at() == low); s.reflow(top: 0); #expect(s.info!.frame.maxY == high)
        p.setFrameSize(NSSize(width: 924, height: 1000)); #expect(at() == min(scroll.frame.minY + 15 * 34 - 12, scroll.frame.maxY - 8 - s.info!.frame.height)); s.reflow(top: 1200); #expect(s.info != nil && s.picked == s.key(1015))
    }
    @Test("路径、名字特别长，端口特别多，中文英文都不出卡片，也不压着别的", arguments: [Language.zh, .en]) func longCard(_ tongue: Language) {
        Tongue.use(tongue, in: Bundle(path: URL(filePath: #filePath).appending(path: "../../../../../App/Shared").standardized.path)!); defer { Tongue.use(.zh) }
        ProcsPane.readDetail = { _, _ in var d = ProcDetail(); d.peak = 9e11; d.read = 9e14; d.written = 9e14; d.threads = 12345; d.user = .other; d.opener = .app(String(repeating: "很长的名字", count: 20)); d.ports = Array(60000...60040); return d }
        var long = app(99999, String(repeating: "很长的名字", count: 20), memory: 9e11, path: "/Applications/" + String(repeating: "很长的文件夹 long folder/", count: 20) + "Demo.app"); long.seconds = 1e9
        let s = pane([long]).sheet; s.pick(s.key(99999)); s.peek(); let card = s.info!; #expect(card.frame.height > 400)
        // 左边那一列名字要写全
        for i in card.facts!.items { #expect(ProcsPane.width(i.name, Fonts.text(Size.note)) <= 72, "\(i.name)") }
        // 每一样占一块，谁也不压着谁：字按行量，按钮按框量
        var boxes: [CGRect] = card.subviews.compactMap { $0 as? Press }.map(\.frame)
        for case let t as TextLine in card.layer!.sublayers! where t.width > 0 { boxes.append(CGRect(x: t.frame.minX + 2, y: t.frame.midY - 6, width: t.width, height: 12)) }
        #expect(boxes.count > 20); for (i, a) in boxes.enumerated() { #expect(card.bounds.insetBy(dx: 10, dy: 10).contains(a), "\(a)"); for b in boxes[(i + 1)...] { #expect(!a.insetBy(dx: 0.5, dy: 0.5).intersects(b), "\(a) 压着 \(b)") } }
    }
}
