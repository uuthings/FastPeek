import AppKit
import Core
import Kit
import PreviewHost

/// 共用部件的样张：一样一个名字，摆在哪、多大都打印出来，拿去和样板里的同一样摆在同一处，一个个比。
/// 名字后面的 :over、:down 是鼠标停着、按着；:dead 是不能点。
final class PartsSheet: Box {
    private var x: CGFloat = 24, y: CGFloat = 24, high: CGFloat = 0, list: [(String, CGRect)] = []
    private let ink: Ink, wide: CGFloat = 1160

    init(_ ink: Ink) {
        self.ink = ink; super.init(CGRect(x: 0, y: 0, width: wide, height: 100)); layer!.backgroundColor = ink.page
        let words = ["1 小时", "24 小时", "7 天", "30 天", "1 年"]
        for s in ["", ":over", ":down", ":dead"] {
            put("btn-go" + s, PushButton("更新", .go, ink: ink)); put("btn" + s, PushButton("检查新版本", ink: ink)); put("btn-quiet" + s, PushButton("稍后", .quiet, ink: ink))
            put("btn-red" + s, PushButton("删除…", .red, ink: ink)); put("btn-stop" + s, PushButton("删除", .stop, ink: ink)); put("btn-icon" + s, PushButton("在访达里打开", icon: .folder, ink: ink))
            put("btn-small" + s, PushButton("检查", small: true, ink: ink)); put("btn-key" + s, PushButton("退出", icon: .quit, key: "⌫", ink: ink)); put("icon" + s, IconButton(.info, "详情", ink: ink)); put("icon-red" + s, IconButton(.kill, "强制退出", red: true, ink: ink)); put("icon-small" + s, IconButton(.refresh, "重读", small: true, ink: ink)); row()
        }
        for s in ["", ":over", ":down", ":dead"] { put("sw-on" + s, Switch("已开启", true, ink: ink) { _ in }); put("sw-off" + s, Switch("关着", false, ink: ink) { _ in }) }
        let g = Segments("时间范围", words, ink: ink) { _ in }; g.set([1]); put("seg5", g)
        let t = Segments("开关", ["关", "开"], ink: ink) { _ in }; t.set([1]); put("seg2", t)
        let m = Segments("看哪几样", ["出风口", "机身", "供电"], many: true, ink: ink) { _ in }; m.set([0, 2]); put("seg-many", m); row()
        for s in ["", ":over", ":down", ":dead"] { let c = Choice("温度", ink: ink, list: { [Pick("摄氏 °C"), Pick("华氏 °F")] }, pick: { _ in }); c.set(0); put("pick" + s, c) }
        for (v, s) in [(22.0, ""), (28, ":over"), (12, ":dead")] { let l = Slider(label: "圆角", 8...32, mark: 22, ink: ink) { _, _ in }; l.set(v); put("slide-\(Int(v))" + s, l) }; row()
        put("search", Search("搜索名称", ink: ink)); let f = Search("搜索名称", ink: ink); f.text = "xco"; put("search-xco", f)
        put("num", NumberEntry("高于多少度", 90, 40...110, unit: "°", ink: ink) { _ in }); put("num-min", NumberEntry("几分钟", 5, 1...60, unit: "分钟", width: 64, ink: ink) { _ in }); row()
        for (n, k) in [("有新版 0.2.0", Tag.Tint.blue), ("已是最新", .plain), ("偏紧", .warn), ("很高", .hot)] { put("tag-" + n, Tag(n, k, ink: ink)) }; row()
        put("note-blue", Notice("有新版 0.2.0", icon: .fresh, .blue, width: 548, ink: ink, buttons: [PushButton("稍后", .quiet, small: true, ink: ink), PushButton("更新", .go, small: true, ink: ink)]))
        put("note", Notice("已暂停", "数停在 17:42", icon: .pause, width: 548, ink: ink, buttons: [PushButton("接着读", small: true, ink: ink)])); row()
        for (i, s) in ["", ":over", ":on", ":dead"].enumerated() {
            let c = Tile("灵动岛", "位于刘海两侧，鼠标靠近时展开", width: 190, picture: 96, lines: 2, many: i == 2, ink: ink); c.isOn = s == ":on"; c.picture.layer!.backgroundColor = ink.side; put("tile" + s, c)
        }
        for on in [false, true] { let c = Tile("圈和数", "", width: 120, picture: 64, ink: ink); c.isOn = on; put(on ? "tile-short:on" : "tile-short", c) }; row()
        let card = Card(CGRect(x: 0, y: 0, width: 360, height: 140), ink: ink); card.head("耗电最高", "今天 15:26", right: PushButton("看全部", small: true, ink: ink)); put("card", card)
        put("ask", Ask("强制退出“%@”？", "Final Cut Pro", "没存的东西会丢。", button: "强制退出", danger: true, ink: ink, no: {}, yes: {}).face)
        put("empty", Empty("没有叫“abcd”的", "换个名字，或者看全部", icon: .search, button: PushButton("清掉搜索", small: true, ink: ink), width: 300, ink: ink)); row()
        drop("drop", Choice("面板列几个进程", ink: ink, list: { ["3 个", "5 个", "8 个", "10 个"].map { Pick($0) } }, pick: { _ in }), 1)
        let city = Choice("城市", least: 200, hint: "搜城市", ink: ink, list: { [Pick("北京", group: "亚洲"), Pick("东京", group: "亚洲", also: "tokyo"), Pick("首尔", group: "亚洲"), Pick("伦敦", group: "欧洲"), Pick("巴黎", group: "欧洲")] }, pick: { _ in })
        drop("drop-find", city, 1); drop("drop-filter", city, 1, "京"); drop("drop-none", city, 1, "abcd")
        let b = Box(10, 10); b.tip("详情", key: "Space", ink: ink); put("tip-key", b.tipView!); b.tip("重读", ink: ink); put("tip", b.tipView!)
        b.tip(ink: ink) { [[.init("能效核 1", Fonts.text(Size.note, .semibold), ink.ink)], [.init("占用", Fonts.text(Size.note), ink.ink2), .init("38%", Fonts.text(Size.note), ink.ink, gap: 6)], [.init("温度", Fonts.text(Size.note), ink.ink2), .init("52°", Fonts.text(Size.note), ink.ink, gap: 6)]] }; put("tip-lines", b.tipView!)
        put("tip-card", IconButton(help: .init("让选中的部件满载运行，记录温度、频率、功耗和风扇转速的变化，用于了解散热能力。测试不评分。", [.init("性能核", "处理高负载任务，如视频导出、代码编译和游戏"), .init("神经引擎", "暂不支持。系统未提供单独调用神经引擎的方式，无法对其单独进行压力测试", isOff: true)]), ink: ink).tipView!); row()
        for (n, t, i, bad, go) in [("toast", "Safari 退出了", Glyph.Name.done, false, "重新打开"), ("toast-bad", "没退掉，它没有理会", .warn, true, "强制退出"), ("toast-plain", "拷好了", .done, false, "")] {
            let t0 = Toast(ink); t0.say(t, icon: i, bad: bad, button: go, press: go.isEmpty ? nil : {}); put(n, t0)
        }
        row(); setFrameSize(NSSize(width: wide, height: y))
    }
    /// 点开的单子：它自己带着影子的边，摆的时候把那圈边扣掉
    private func drop(_ name: String, _ from: Choice, _ now: Int, _ words: String? = nil) {
        from.set(now); from.open(); guard let d = Drop.open, let v = d.view, let card = v.subviews.first as? Box else { return }
        if let words { d.filter(words) }; d.close(); card.removeFromSuperview(); put(name, card)
    }
    private func put(_ name: String, _ v: Box) {
        if x + v.frame.width > wide - 24 { row() }
        if name.hasSuffix(":dead") { let g = SettingGroup(v.bounds); g.addSubview(v); g.isOff = true; add(g, x, y) } else { add(v, x, y) }
        list.append((name, CGRect(x: x, y: y, width: v.frame.width, height: v.frame.height))); x += v.frame.width + 16; high = max(high, v.frame.height)
        guard let b = v as? Press ?? v.subviews.compactMap({ $0 as? Press }).first else { return }
        if name.hasSuffix(":over") { b.over(true) }; if name.hasSuffix(":down") { b.over(true); b.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!) }
    }
    private func row() { x = 24; y += high + 24; high = 0 }
    /// 每一样叫什么、摆在哪、多大
    func say() { for (n, r) in list { print([n, r.minX, r.minY, r.width, r.height].map { "\($0)" }.joined(separator: "|")) } }
}

/// 能点的几样，开着窗口用真鼠标试。点了什么都打印出来
final class PartsTry: Box {
    init(_ ink: Ink) {
        super.init(CGRect(x: 0, y: 0, width: 420, height: 300)); layer!.backgroundColor = ink.page; setvbuf(stdout, nil, _IOLBF, 0)
        var few: Choice!, many: Choice!; let cities = (1...60).map { Pick("城市 \($0)", group: $0 <= 30 ? "前三十" : "后三十", also: "city\($0)") }
        few = Choice("几个进程", ink: ink, list: { ["3 个", "5 个", "8 个", "10 个"].map { Pick($0) } }) { few.set($0); print("少的选了 \($0)") }; few.set(2); add(few, 24, 24)
        many = Choice("城市", least: 160, hint: "搜城市", ink: ink, list: { cities }) { many.set($0); print("多的选了 \($0)") }; many.set(44); add(many, 150, 24)
        add(IconButton(.info, "详情", key: "Space", ink: ink) { print("点了详情") }, 330, 24); add(IconButton(.kill, "强制退出", key: "⌥⌫", red: true, ink: ink) { print("点了强制退出") }, 362, 24)
        var s: Slider!; s = Slider(label: "圆角", 8...32, mark: 22, ink: ink) { v, done in s.set(v); print("滑到 \(v) \(done)") }; s.set(22); add(s, 24, 80)
        var on = false; var w: Switch!; w = Switch("开关", false, ink: ink) { on = $0; w.set(on); print("开关 \(on)") }; add(w, 260, 85)
        let n = NumberEntry("几分钟", 5, 1...60, unit: "分钟", width: 64, ink: ink) { print("填了 \($0)") }; add(n, 24, 130)
        n.onChange = { print("打成了 \($0)") }; n.onFocus = { [weak n] on in print("进来 \(on)，选中 \((n?.input as? NSTextField)?.currentEditor()?.selectedRange.length ?? -1)") }
        let toast = Toast(ink); toast.setFrameOrigin(NSPoint(x: 210, y: 240)); addSubview(toast)
        var up: Ask?
        for (x, name, bad) in [(150.0, "强制退出", true), (240, "退出", false)] {
            let b = add(PushButton(name, bad ? .red : .plain, ink: ink), x, 130)
            b.onPress = { up = Ask(name + "“%@”？", "测试", bad ? "没存的东西会丢。" : "有没存的东西，它会先问你。", button: name, danger: bad, ink: ink, no: { up?.close(); print("取消了") }, yes: { up?.close(); print("确定了"); toast.say("测试退出了", icon: .done, button: "重新打开") { print("重新打开") } }); up?.open(by: b) }
        }
    }
}
