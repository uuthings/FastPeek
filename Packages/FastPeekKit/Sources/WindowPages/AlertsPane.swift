import AppKit
import Core
import Kit

extension Settings {
    /// 这一种提醒开着没有，写 Alert.Kind 的名字
    subscript(alert k: String) -> Bool { get { !alertsOff.contains(k) } set { if newValue { alertsOff.remove(k) } else { alertsOff.insert(k) } } }
}
extension Watch.What {
    var name: String {
        switch self {
        case .cpu: L("CPU"); case .cpuTemperature: L("CPU 温度"); case .gpu: L("GPU"); case .gpuTemperature: L("GPU 温度"); case .neural: L("神经引擎"); case .memory: L("内存"); case .swap: L("交换区")
        case .power: L("整机功耗"); case .battery: L("电量", of: "提醒"); case .fan: L("风扇"); case .download: L("下载"); case .upload: L("上传"); case .latency: L("延迟"); case .loss: L("丢包")
        case .diskRead: L("磁盘读"); case .diskWrite: L("磁盘写"); case .diskFree: L("磁盘剩余"); case .sensor: L("传感器")
        }
    }
    /// 刚加、刚换成这一样时填多少，先选高于还是低于
    var usual: Double {
        switch self {
        case .cpu, .gpu, .neural: 90; case .memory: 85; case .cpuTemperature: 95; case .gpuTemperature, .power, .sensor: 80; case .fan: 3000; case .swap: 4; case .battery: 30; case .latency: 200; case .loss: 5
        case .download, .upload: 50; case .diskRead, .diskWrite: 500; case .diskFree: 100
        }
    }
    var isLow: Bool { self == .diskFree || self == .battery }
}
extension Watch {
    var unit: String {
        switch what {
        case .cpu, .gpu, .neural, .memory, .battery, .loss: "%"; case .cpuTemperature, .gpuTemperature: "°"; case .power: "W"; case .fan: L("转"); case .latency: L("毫秒")
        case .download, .upload, .diskRead, .diskWrite: "MB/s"; case .swap, .diskFree: "GB"; case .sensor: (kind ?? .temperature).amount(0).unit
        }
    }
    var isTemperature: Bool { what == .cpuTemperature || what == .gpuTemperature || kind == .temperature }
    /// 换成看这个
    mutating func look(at w: What) { if what != w { what = w; sensor = nil; value = w.usual; above = !w.isLow } }
    /// 温度填 80°，别处也从这里算偏高；别的各有各的大小，填比现在多两成，不会一加上就响
    mutating func look(at s: Sensor) { if sensor != s.id { what = .sensor; sensor = s.id; value = s.kind == .temperature ? Lines.heat.warn : max(1, ((s.value ?? 0) * 1.2).rounded(.up)); above = true } }
}

private extension Watch {
    /// “GPU 温度高于 80°，连续 3 分钟”。name 是看的那一样叫什么
    func sentence(_ name: String) -> String { above ? L("%@高于 %@，连续 %d 分钟", name, much, minutes) : L("%@低于 %@，连续 %d 分钟", name, much, minutes) }
    /// 不带连续几分钟：“GPU 温度高于 80°”
    func words(_ name: String) -> String { above ? L("%@高于 %@", name, much) : L("%@低于 %@", name, much) }
    private var much: String {
        let v = isTemperature && Units.fahrenheit ? (value * 1.8 + 32).rounded() : (value * 10).rounded() / 10, n = v == v.rounded() ? String(Int(v)) : String(v); return unit == "°" || unit == "%" ? n + unit : n + " " + unit
    }
}

/// 提醒：条件写成一句话，数直接在句子里改；下面能自己加
final class AlertsPane: SettingsPane {
    /// 传感器叫什么、有哪些，读到才知道
    override var needs: Set<Feed.Need> { [.sensors] }
    private let agent: AgentLink
    private var own: Flow!, shown: [Watch] = [], rows: [WatchRow] = []

    init(feed: Feed, ink: Ink, store: SettingsStore, agent: AgentLink) {
        self.agent = agent; super.init(.alerts, feed: feed, ink: ink, store: store)
        let all = section(L("提醒条件"), L("依次通过灵动岛、吸附球、菜单栏图标提醒，均不可见时发送系统通知"), button: PushButton(L("预览提醒"), small: true, ink: ink) { [weak self] in self?.preview() })
        // 名字那一列，中文照稿子 80，英文长就放宽
        let column = [L("过热"), L("内存紧张"), L("空间不足"), L("占用异常"), L("断网"), L("电量低"), L("电量充足"), L("网络变化")].column(Fonts.text(Size.body, .medium), least: 80)
        func alert(_ kind: String, _ name: String, _ words: String, _ limits: [AlertLimit] = []) {
            let r = all.rows.put(AlertRow(kind, name, words, limits, column: column, store: store, ink: ink)); r.onTurn = { [weak self] in self?.lay() }
            onSync { [weak self, weak r] in r?.show($0); r?.tell(self?.tips(kind, $0) ?? []) }
        }
        alert("heat", L("过热"), L("系统因温度过高开始降速"))
        alert("memory", L("内存紧张"), L("内存压力为“紧张”"))
        alert("disk", L("空间不足"), L("剩余少于 %@ GB"), [.disk])
        alert("runaway", L("占用异常"), L("连续 %@ 分钟占满至少一个核"), [.runaway])
        alert("offline", L("断网"), L("连续 %@ 秒无法连接"), [.offline])
        alert("low", L("电量低"), L("电脑低于 %@ %%，蓝牙设备低于 %@ %%"), [.low, .lowDevice])
        alert("full", L("电量充足"), L("高于 %@ %%，可拔下电源"), [.full])
        alert("moved", L("网络变化"), L("本机 IP、公网 IP 或 Wi‑Fi 发生变化"))

        let mine = section(L("自定义提醒"), L("任意读数或传感器达到设定值时提醒")); own = mine.rows.put(Flow(CGRect(x: 0, y: 0, width: 626, height: 0)))
        let last = mine.row("", "", PushButton(L("添加"), icon: .plus, ink: ink) { [weak self] in self?.edit { $0.append(Watch(.gpuTemperature, above: true, Watch.What.gpuTemperature.usual, minutes: 3)) } })
        onSync { [weak self, weak last] in
            self?.show($0.watches); let none = $0.watches.isEmpty; last?.replaceName(none ? L("未添加") : "")
            last?.note = Remark(none ? L("例如 %@", Watch(.gpuTemperature, above: true, 80, minutes: 3).sentence(Watch.What.gpuTemperature.name)) : "")
        }

        let allow = PushButton(L("允许"), label: L("允许系统通知"), ink: ink) { [weak self] in self?.ask(agent, .notices) }, good = Tag(L("已开启"), .blue, ink: ink), notices = section(L("系统通知")).row("", "", allow)
        func state() {
            let s = agent.state.notices; notices.replace(s == .allowed ? good : allow); notices.replaceName([.unasked: L("未允许"), .denied: L("已在系统设置中关闭"), .allowed: L("已允许")][s]!)
            notices.note = Remark(L("灵动岛、吸附球和菜单栏图标均不可见时使用"))
        }
        state(); agent.onChange = { [weak self] in state(); self?.sync() }
        sync()
        var seen: [String] = []
        live { [weak self] f in let now = f.now.sensors.map(\.id) + [f.now.fans.isEmpty ? "" : "风扇"]; if now != seen { seen = now; self?.sync() } }
    }
    override func leave() { super.leave(); agent.onChange = nil }

    /// 弹一条示例。三处都看不到，系统通知又没允许，点了就什么也看不见，要说一声为什么。
    /// 图标关着、被刘海挡住都算看不到；没问过通知的，系统这时会自己弹窗来问
    private func preview() {
        ask(agent, .tryAlert); let s = store.value, now = agent.state
        if !s.islandOn, !s.ballOn, !s.iconOn || now.iconCut, now.notices != .allowed { say(L("灵动岛、吸附球和菜单栏图标均不可见，请允许系统通知"), icon: .info, seconds: 5) }
    }

    /// 开着也不会响的，说清楚差什么。关着的不用说
    private func tips(_ kind: String, _ s: Settings) -> [AlertLine.Tip] {
        guard s[alert: kind] else { return [] }
        let topics: [String: Topic] = ["memory": .memory, "disk": .disk, "offline": .network, "moved": .network, "low": .battery, "full": .battery]
        if let t = topics[kind], let off = off(t, s) { return [off] }
        // “电量低”还管着蓝牙设备，没有电池的电脑上照样有用
        if kind == "full" { return lacks(.battery).map { [$0] } ?? [] }
        guard kind == "moved" else { return [] }
        var out: [AlertLine.Tip] = []
        if s.publicIP == .onTap { out.append((L("公网 IP 为手动查询，无法发现变化；定时查询需连接外部网站"), L("改为每天查询"), { [store] in store.edit { $0.publicIP = .daily } })) }
        if agent.state.location != .allowed { out.append((L("读取 Wi‑Fi 名称需要“定位”权限"), L("允许"), { [weak self, agent] in self?.ask(agent, .location) })) }
        return out
    }
    /// 这台电脑没有的部件，盯着它也不会响。风扇要读过一次才知道有没有，那以前不说
    private func lacks(_ w: Watch.What) -> AlertLine.Tip? {
        let now = feed.now
        if w == .battery, !feed.machine.hasBattery { return (L("这台电脑没有电池"), "", {}) }
        if w == .fan, now.fans.isEmpty, !now.sensors.isEmpty { return (L("这台电脑没有风扇，或无法读取"), "", {}) }
        return nil
    }
    private func off(_ t: Topic, _ s: Settings) -> AlertLine.Tip? { s.off.contains(t) ? (L("“%@”已停用，此提醒不生效", ReadsPane.name(t)), L("启用"), { [store] in store.edit { $0.off.remove(t) } }) : nil }

    /// 删一条、加一条。每行记着自己是第几条，条数一变就对不上了，正填着的那一格先收下
    private func edit(_ change: (inout [Watch]) -> Void) {
        if window?.firstResponder is NSText { window?.makeFirstResponder(nil) }
        store.edit { change(&$0.watches) }
    }
    /// 点了就删，不问；底下说一声删了哪条，能放回原来的地方
    private func drop(_ i: Int, _ name: String) {
        var gone: Watch?; edit { if $0.indices.contains(i) { gone = $0.remove(at: i) } }; guard let gone else { return }
        say(L("已删除“%@”", gone.words(name)), button: L("撤销"), seconds: 6) { [weak self] in self?.edit { $0.insert(gone, at: min(i, $0.count)) } }
    }
    /// 条数没变就只换里面的内容，不然正填着的那一格会丢掉
    private func show(_ list: [Watch]) {
        if list.count != rows.count {
            own.clear()
            rows = list.indices.map { i in
                let r = own.put(WatchRow(list[i], feed: feed, ink: ink,
                                         // 正填着的那一格被拆下来、被别人收了字，都会交数。条数对不上的不收：第几条已经不是原来那条
                                         change: { [weak self] w in if let self, rows.count == store.value.watches.count, rows.indices.contains(i) { store.edit { $0.watches[i] = w } } },
                                         remove: { [weak self] name in self?.drop(i, name) }))
                r.onTurn = { [weak self] in self?.lay() }; return r
            }
        }
        let all = feed.now.sensors, s = store.value
        for (r, w) in zip(rows, list) {
            r.show(w); let isLost = w.what == .sensor && !all.isEmpty && !all.contains { $0.id == w.sensor }
            r.tell((off(w.topic, s) ?? lacks(w.what) ?? (isLost ? (L("无法读取此传感器，此提醒不生效"), "", {}) : nil)).map { [$0] } ?? [])
        }
    }
}

/// 句子里填一个数的小框：比 NumberEntry 矮，数在正中间，数长了跟着变宽。别的都一样：上下键加减 1，超出范围，离开时改回最近的能用的数
final class SmallNumber: Entry {
    private let range: ClosedRange<Double>, change: (Double) -> Void, least: CGFloat
    private(set) var value: Double
    /// 填过了头，改成了多少。填对了给空的
    var onBad: ((String) -> Void)?
    init(_ name: String, _ value: Double, _ range: ClosedRange<Double>, width: CGFloat = 44, height: CGFloat = 24, ink: Ink, change: @escaping (Double) -> Void) {
        self.range = range; self.change = change; self.value = value; least = width
        super.init(name, align: .center, number: true, width: width, height: height, ink: ink); write()
        onKey = { [weak self] k in guard let self, k == .up || k == .down else { return false }; take((Double(text) ?? self.value) + (k == .up ? 1 : -1)); write(); return true }
    }
    func set(_ v: Double) { value = v; if !isEditing { write() } }
    private func show(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }
    private func write() { text = show(value); setFrameSize(NSSize(width: max(least, ceil(TextLine(text, Fonts.number(Size.row), CGColor(gray: 0, alpha: 1)).width) + 18), height: frame.height)) }
    private func take(_ v: Double) { let n = min(range.upperBound, max(range.lowerBound, v)); if n != value { value = n; change(n) } }
    override func finish() {
        guard let v = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) else { return write() }
        take(v); onBad?(range.contains(v) ? "" : L("可填 %@ 至 %@，已改为 %@", show(range.lowerBound), show(range.upperBound), show(value))); write()
    }
}

/// 一句话里夹着能填的格子。格子的位置写成 %@
final class Sentence: Box, Lays {
    private let lines: [TextLine], boxes: [NSView], ink: Ink
    private var words: [String] = []
    init(_ text: String, _ boxes: [NSView], ink: Ink) {
        self.boxes = boxes; self.ink = ink; lines = (0...boxes.count).map { _ in TextLine() }
        super.init(CGRect(x: 0, y: 0, width: 0, height: 32)); lines.forEach { add($0, 0, 20.5) }; boxes.forEach(addSubview); say(text)
    }
    func say(_ text: String) { words = text.replacingOccurrences(of: "%%", with: "%").components(separatedBy: "%@").map { $0.trimmingCharacters(in: .whitespaces) }; lay() }
    /// 字和格子一个接一个排，中间隔 6。格子取整点，不然边会发虚
    func lay() {
        var x: CGFloat = 0
        for (i, line) in lines.enumerated() {
            line.set(words.indices.contains(i) ? words[i] : "", Fonts.text(), ink.ink2); if line.width > 0 { line.put(x, 20.5); x += line.width + 6 }
            if i < boxes.count { let b = boxes[i]; b.setFrameOrigin(NSPoint(x: x.rounded(), y: ((bounds.height - b.frame.height) / 2).rounded())); x = b.frame.maxX + 6 }
        }
        setFrameSize(NSSize(width: max(0, x - 6), height: bounds.height))
    }
}

/// 一条提醒占的那几行：第一行高 44，由下面两种自己排；下面可能还有几行小字：填过了头改成了多少、开着却不会响差什么，能在这里改的后面跟个小按钮
private class AlertLine: Box {
    typealias Tip = (text: String, word: String, run: () -> Void)
    let ink: Ink
    /// 高变了，外面要重新摆
    var onTurn: (() -> Void)?
    /// 小字从哪开始
    private let left: CGFloat
    private var tips: [Tip] = [], bad = "", under: [Box] = []
    init(left: CGFloat, _ ink: Ink) { self.left = left; self.ink = ink; super.init(CGRect(x: 0, y: 0, width: 626, height: 44)) }
    func tell(_ new: [Tip]) { guard tips.map(\.text) != new.map(\.text) else { return }; tips = new; pile() }
    /// 填过了头，改成了多少。填对了就收起来
    func scold(_ s: String) { guard s != bad else { return }; bad = s; pile(); onTurn?() }
    private func pile() {
        under.forEach { $0.removeFromSuperview() }; under = []; var y: CGFloat = 44; let wide = bounds.width - left, font = Fonts.text(Size.note)
        func line(_ text: String, _ color: CGColor, _ b: PushButton?) {
            let room = wide - (b.map { $0.frame.width + 8 } ?? 0), says = text.wrapped(font, room), h = max(b == nil ? 22 : 28, 17 * CGFloat(says.count) + 5), top = (h - 17 * CGFloat(says.count)) / 2, box = Box(wide, h); var end: CGFloat = 0
            for (i, s) in says.enumerated() { end = max(end, box.add(TextLine(s, font, color), 0, top + 13 + CGFloat(i) * 17).width) }
            box.add(Voice(CGRect(x: 0, y: 0, width: end, height: h)), 0, 0).read(text); if let b { box.add(b, ceil(end) + 8, ((h - 24) / 2).rounded()) }
            add(box, left, y); under.append(box); y += h
        }
        if !bad.isEmpty { line(bad, ink.hot, nil) }
        for t in tips { line(t.text, ink.ink2, t.word.isEmpty ? nil : PushButton(t.word, small: true, label: t.word + L("，") + t.text, ink: ink, press: t.run)) }
        setFrameSize(NSSize(width: bounds.width, height: y + (under.isEmpty ? 0 : 6))); (superview as? SettingGroup)?.mark()
    }
}

/// 一条现成的提醒：名字、一句话、开关。关着时左边那一截变淡，点不动
private final class AlertRow: AlertLine {
    private let kind: String, text: String, words: Sentence, limits: [AlertLimit], entries: [SmallNumber], toggle: Switch, left: Flow
    init(_ kind: String, _ name: String, _ text: String, _ limits: [AlertLimit], column: CGFloat, store: SettingsStore, ink: Ink) {
        self.kind = kind; self.text = text; self.limits = limits
        // 一句话里有两格的，读屏软件要分得清哪格是哪个
        let who = [AlertLimit.low: L("电量低，电脑"), .lowDevice: L("电量低，蓝牙设备")]
        entries = limits.map { l in SmallNumber(who[l] ?? name, store.value[l], l.range, ink: ink) { v in store.edit { $0[l] = v } } }
        words = Sentence(text, entries, ink: ink); toggle = Switch(name, store.value[alert: kind], ink: ink) { on in store.edit { $0[alert: kind] = on } }
        left = Flow(CGRect(x: 0, y: 6, width: 566, height: 32)); super.init(left: column, ink)
        addSubview(left); left.add(TextLine(name, Fonts.text(Size.body, .medium), ink.ink), 0, 20.5); left.add(words, column, 0); add(toggle, 594, 13)
        for e in entries { e.onBad = { [weak self] in self?.scold($0) } }; show(store.value)
    }
    func show(_ s: Settings) {
        let on = s[alert: kind]; toggle.set(on); left.dim(!on)
        for (e, l) in zip(entries, limits) { e.set(s[l]) }; words.lay()
        toggle.setAccessibilityHelp(String(format: text, arguments: entries.map(\.text)))
    }
}

/// 自己加的一条：看哪样、高于还是低于、多少、持续几分钟，都能改
private final class WatchRow: AlertLine {
    private var watch: Watch
    private let feed: Feed, words: Sentence, what: Choice, side: Choice, value: SmallNumber, minutes: SmallNumber, gone: IconButton
    /// 平铺在单子里的那些。传感器几十上百个，归在组里接着往下排
    private static let plain = Watch.What.allCases.filter { $0 != .sensor }
    init(_ w: Watch, feed: Feed, ink: Ink, change: @escaping (Watch) -> Void, remove: @escaping (String) -> Void) {
        watch = w; self.feed = feed
        weak var me: WatchRow?
        func edit(_ f: @escaping (inout Watch) -> Void) { if var n = me?.watch { f(&n); change(n) } }
        var all: [Sensor] = []
        what = Choice(L("读数"), least: 148, most: 148, ink: ink, more: { (Watch.What.sensor.name, feed.now.sensorGroups.map { ($0.kind.name, $0.all.map(\.title)) }) }) { Self.plain.map(\.name) } pick: { i in
            let n = i - Self.plain.count; edit { if n < 0 { $0.look(at: Self.plain[i]) } else if n < all.count { $0.look(at: all[n]) } }
        }
        what.onOpen = { all = feed.now.sensorGroups.flatMap(\.all) }
        side = Choice(L("条件"), least: 64, ink: ink) { [L("高于"), L("低于")] } pick: { i in edit { $0.above = i == 0 } }
        // 温度存的是摄氏，照设置里的写法填
        value = SmallNumber(L("数值"), 0, 0...99999, width: 56, height: 28, ink: ink) { v in edit { $0.value = $0.isTemperature && Units.fahrenheit ? (v - 32) / 1.8 : v } }
        minutes = SmallNumber(L("持续分钟数"), 0, 1...120, height: 28, ink: ink) { v in edit { $0.minutes = Int(v) } }
        words = Sentence("%@%@%@", [side, value, minutes], ink: ink)
        gone = IconButton(delete: "", ink: ink); super.init(left: 0, ink); me = self
        gone.onPress = { [weak self] in if let self { remove(name) } }
        add(what, 0, 8); add(words, 158, 6); add(gone, 606, 8); for e in [value, minutes] { e.onBad = { [weak self] in self?.scold($0) } }; show(w)
    }
    func show(_ w: Watch) {
        watch = w; side.set(w.above ? 0 : 1); minutes.set(Double(w.minutes))
        if w.what == .sensor {
            // 刚打开还没读到时不知道它叫什么，先写“传感器”；读过了还是没有，写编号
            let all = feed.now.sensorGroups.flatMap(\.all), i = all.firstIndex { $0.id == w.sensor }
            what.set(i.map { Self.plain.count + $0 } ?? -1, i.map { all[$0].title } ?? (all.isEmpty ? w.what.name : w.sensor ?? w.what.name))
        } else { what.set(Self.plain.firstIndex(of: w.what)!) }
        // 用华氏填的，换回摄氏有一长串小数
        value.set(w.isTemperature && Units.fahrenheit ? (w.value * 1.8 + 32).rounded() : (w.value * 10).rounded() / 10)
        words.say(L("%@ %@ {unit}，连续 %@ 分钟").replacingOccurrences(of: "{unit}", with: w.unit)); gone.setAccessibilityLabel(L("删除提醒“%@”", w.words(name)))
    }
    /// 看的那一样叫什么
    private var name: String { what.accessibilityValue() as? String ?? "" }
    /// 垃圾桶的图标和上面开关的右边对齐，按钮就往右伸出去 8 点，伸出去的那一截也点得到
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) ?? (isHidden ? nil : gone.hitTest(convert(point, from: superview))) }
}
