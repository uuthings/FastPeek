import AppKit
import Core
import Kit
import SystemConfiguration

extension Settings {
    /// 这一类开着没有
    subscript(on t: Topic) -> Bool { get { !off.contains(t) } set { if newValue { off.remove(t) } else { off.insert(t) } } }
}

/// 读数：读哪几样、多久读一次；温度、磁盘、网络各自的选项；进程、图怎么列；自己占了多少
final class ReadsPane: SettingsPane {
    /// 占多少 CPU 要隔一会儿看两眼才算得出，basics 是每秒一次；ping 是现在多少毫秒
    override var needs: Set<Feed.Need> { [.basics, .sensors, .ping] }
    /// 刷新频率那一块，左下角“已暂停”点过来就停在这儿
    private var pace: SettingSection?

    init(feed: Feed, ink: Ink, store: SettingsStore) {
        super.init(.reads, feed: feed, ink: ink, store: store)
        let what = section(L("读取项目"), L("停用后不再读取和显示"))
        for t in [Topic.cpu, .gpu, .temperature, .memory, .disk, .network, .battery] {
            let (icon, note): (Glyph.Name, String) = switch t {
            case .cpu: (.gauge, L("占用、每个核、频率、负载"))
            case .gpu: (.chip, L("占用、显存、帧率"))
            case .temperature: (.thermo, "")
            case .memory: (.layers, L("已用、压力、交换区"))
            case .disk: (.drive, L("剩余、读写、硬盘健康"))
            case .network: (.globe, L("网速、延迟、信号、流量"))
            case .battery: (.bolt, L("电量、健康、充放电"))
            }
            what.toggle(Self.name(t), \.[on: t], note, icon: icon, say: t == .temperature ? { _ in Self.sensors(feed) } : nil)
        }

        let gear = section(L("刷新频率"), L("频率越高，占用越高") + "\n" + L("黑屏或锁屏时自动降低")), table = PaceTable(ink: ink) { p in store.edit { $0.pace = p } }, held = gear.group()
        pace = gear; held.put(table); onSync { [weak held] in table.set($0.pace); held?.dim($0.paused) }
        gear.toggle(L("使用电池时降低一档"), \.slowOnBattery, L("接通电源后恢复"))
        gear.toggle(L("暂停读取"), \.paused) { $0.paused ? L("已暂停，图标为灰色，期间无历史记录") : L("停止读取和记录，图标变为灰色") }

        /// 一类自己的几个选项。上面关着时变淡，说一声为什么
        func more(_ t: Topic) -> SettingSection {
            let s = section(Self.name(t), say: { $0[on: t] ? "" : L("已停用，启用后生效") }); onSync { [weak s] in s?.rows.dim(!$0[on: t]) }; return s
        }
        let warm = more(.temperature)
        warm.pick(L("风扇转速显示"), [(false, L("转数")), (true, L("百分比"))], \.fanPercent)
        warm.toggle(L("未命名的传感器"), \.unnamedSensors, L("另有两百多个传感器，苹果未公开用途"))

        more(.disk).pick(L("显示的磁盘"), Self.disks(feed, store.value.disk), \.disk) { Self.isGone($0.disk, feed) ? L("外接盘未连接，暂时显示系统盘") : L("用于图标、灵动岛和面板") }

        let net = more(.network)
        net.pick(L("网卡"), Self.cards(store.value.interface), \.interface) { v in v.interface == nil || Self.cards.contains { $0.0 == v.interface } ? "" : L("有线网络未连接，无法读取网速") }
        let server = net.pick(L("延迟测试服务器"), [(.aliyun, L("阿里云公共 DNS")), (.cloudflare, L("Cloudflare 公共 DNS")), (.google, L("谷歌公共 DNS")), (.custom, L("自定义地址"))], \.ping, width: 134) { Self.delay($0, feed) }
        let address = Entry(L("延迟测试地址"), hint: L("IP 或域名"), width: 200, ink: ink); address.onDone = { t in store.edit { $0.pingAddress = t.trimmingCharacters(in: .whitespaces) } }
        let own = net.row(L("地址"), "", address, own: true)
        onSync { [weak own, weak address] in own?.isHidden = $0.ping != .custom; if address?.isEditing == false { address?.text = $0.pingAddress } }
        net.pick(L("累计流量起点"), [(.day, L("今天")), (.week, L("本周", of: "选项")), (.month, L("本月", of: "选项")), (.all, L("全部"))], \.trafficSince, L("用于网络详情页，更改后已有记录不变"))
        net.pick(L("公网 IP 查询频率"), [(.onTap, L("手动查询")), (.hourly, L("每小时")), (.daily, L("每天"))], \.publicIP, L("查询时需连接外部网站"))

        func few(_ n: [Int]) -> [(Int, String)] { n.map { ($0, L("%d 个", $0)) } }
        let procs = section(L("进程"))
        procs.pick(L("面板显示数量"), few([3, 5, 8]), \.panelRows)
        procs.pick(L("详情页显示数量"), few([5, 8, 15]), \.detailRows, L("超出部分可滚动查看"))
        procs.pick(L("CPU 占用计算方式"), [(false, L("按整机")), (true, L("按单核"))], \.perCoreCPU) { $0.perCoreCPU ? L("单核满载为 100%，合计可超过 100%，与活动监视器一致") : L("整机为 100%，各进程之和等于总占用") }
        let charts = section(L("详情页图表"))
        charts.pick(L("时间范围"), [1, 5, 10].map { ($0, L("%d 分钟", $0)) }, \.chartMinutes)
        charts.pick(L("纵向刻度"), [(false, L("自动")), (true, L("固定 100%"))], \.chartFull) { $0.chartFull ? L("始终以 100% 为上限，便于对比") : L("随近期最高值自动调整") }

        let cost = section(L("FastPeek 占用")), use = cost.rows.put(OwnUse(ink: ink, store: store))
        use.onWindow = { [weak self, weak cost] in guard let cost, cost.note != $0 else { return }; cost.note = $0; self?.lay() }
        sync()
        // 传感器和盘是读到才知道的，变了再照着换。选过的网卡插上了，也会读到。延迟每秒在变，只换那一句
        var seen = ""
        live { [weak self, weak server] f in
            server?.note = Remark(Self.delay(store.value, f))
            let now = Self.sensors(f) + Self.disks(f, store.value.disk).map(\.1).joined() + (f.now.network.interface ?? ""); if now != seen { seen = now; self?.sync() }
        }
    }
    override func point(to spot: Spot) { if spot == .pace, let pace { go(to: pace) } }
    /// 延迟测试服务器下面那句：现在多少毫秒，选哪家好。自己填的地址，好不好自己知道
    private static func delay(_ s: Settings, _ f: Feed) -> String {
        s.ping == .custom ? "" : f.now.network.ping.map { L("当前延迟 %@ 毫秒。国内网络建议使用阿里云", String(Int($0.rounded()))) } ?? L("国内网络建议使用阿里云")
    }
    /// 七类叫什么。提醒那一页说“某某已停用”也用
    static func name(_ t: Topic) -> String {
        switch t { case .cpu: L("CPU"); case .gpu: L("GPU 和神经引擎"); case .temperature: L("温度和风扇"); case .memory: L("内存"); case .disk: L("磁盘"); case .network: L("网络"); case .battery: L("电池") }
    }

    static func sensors(_ f: Feed) -> String {
        let n = f.now.sensors.count { $0.kind == .temperature }, fans = f.now.fans.count
        if n == 0 { return L("每个部件的温度、风扇") }
        return fans > 0 ? L("%d 个温度传感器，%d 个风扇", n, fans) : L("%d 个温度传感器", n)
    }
    /// 选过的盘拔掉了也留在单子里，写清楚没连着
    static func disks(_ f: Feed, _ chosen: String?) -> [(String?, String)] {
        let all = [(nil, L("系统盘", of: "选项"))] + f.now.disk.volumes.dropFirst().map { ($0.path as String?, $0.name) }
        guard let chosen, !all.contains(where: { $0.0 == chosen }) else { return all }
        let name = URL(filePath: chosen).lastPathComponent; return all + [(chosen, isGone(chosen, f) ? L("%@，未连接", name) : name)]
    }
    /// 盘还没读到时不下结论
    private static func isGone(_ disk: String?, _ f: Feed) -> Bool { let all = f.now.disk.volumes; return disk != nil && !all.isEmpty && !all.contains { $0.path == disk } }

    /// 选过的网卡拔掉了也留着，不然会写成“自动选择”，其实不是
    private static func cards(_ chosen: String?) -> [(String?, String)] {
        let all = cards; guard let chosen, !all.contains(where: { $0.0 == chosen }) else { return all }; return all + [(chosen, L("%@，未连接", chosen))]
    }
    /// 有哪些网卡，名字用系统的叫法。系统的单子里还会有调制解调器这类，它们不是网卡，没有流量可读，不列
    private static var cards: [(String?, String)] {
        let all = (SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []).compactMap { i -> (String?, String)? in
            guard let id = SCNetworkInterfaceGetBSDName(i) as String?, if_nametoindex(id) != 0, let name = SCNetworkInterfaceGetLocalizedDisplayName(i) as String? else { return nil }
            return (id, name)
        }
        return [(nil, L("自动选择"))] + all
    }
}

/// 三档各多久读一遍。一档一个框，整个框都能点，选中的描一圈蓝
final class PaceTable: Box {
    private static let left: CGFloat = 230, gap: CGFloat = 8, row: CGFloat = 36
    private final class Column: Press {
        let pace: Pace; private let ink: Ink, plate: Plate, ring = Layer(), tick = Layer(), sign: Glyph; private var cells: [(TextLine, Double)] = []
        init(_ p: Pace, _ title: String, _ every: [Double], width: CGFloat, label: String, ink: Ink) {
            pace = p; self.ink = ink; plate = Plate(ink, ink.paper, radius: 14, lift: .none, edge: ink.edge); sign = Glyph(.check, 12, 1.8, ink.on)
            super.init(CGRect(x: 0, y: 0, width: width, height: 8 + PaceTable.row * CGFloat(every.count + 1)), label: label); setAccessibilityRole(.radioButton)
            plate.frame = bounds; add(plate); shade(ink.ink, radius: 14, over: 0.03, down: 0.06); add(TextLine(title, Fonts.text(Size.body, .medium), ink.ink), 16, 26.5)
            tick.frame = CGRect(x: width - 32, y: 14, width: 16, height: 16); tick.cornerRadius = 8; add(tick); add(sign, width - 30, 16)
            for (i, v) in every.enumerated() { cells.append((add(TextLine(), 16, 63 + CGFloat(i) * PaceTable.row), v)) }
            ring.frame = bounds.insetBy(dx: -1, dy: -1); ring.cornerRadius = 15; ring.borderWidth = 2; ring.borderColor = ink.accent; ring.opacity = 0; ring.zPosition = 1; add(ring); onHover = { [weak self] _ in self?.paint() }; paint()
        }
        var isOn = false { didSet { paint(); setAccessibilityValue(isOn ? 1 : 0) } }
        private func paint() {
            plate.edge = isOver ? ink.edge2 : ink.edge; Motion.set(ring, "opacity", to: Float(isOn ? 1 : 0), Motion.move); tick.backgroundColor = isOn ? ink.go : nil; tick.borderWidth = isOn ? 0 : 1; tick.borderColor = ink.tick2; sign.isHidden = !isOn
            for (line, v) in cells { line.set(Amount(String(Int(v)), L("秒")).runs(Size.row, isOn ? ink.ink : ink.ink2, unit: ink.ink2, unitSize: Size.note, gap: 2)) }
        }
        override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).fill() }
    }
    private var columns: [Column] = []

    init(ink: Ink, pick: @escaping (Pace) -> Void) {
        let names = [L("占用、网速、读写"), L("温度、风扇、频率、功耗"), L("占用排名"), L("电池、Wi‑Fi")], wide = (626 - Self.left - Self.gap * 2) / 3
        super.init(CGRect(x: 0, y: 0, width: 626, height: 20 + 8 + Self.row * 5))
        for (i, n) in names.enumerated() { add(TextLine(n, Fonts.text(), ink.ink, limit: Self.left - 12), 0, 72.5 + CGFloat(i) * Self.row) }
        for (k, p) in Pace.allCases.enumerated() {
            let title = switch p { case .save: L("省电"); case .standard: L("标准"); case .live: L("实时") }, s = p.seconds, every = [s.use, s.sensors, s.procs, s.status]
            let c = Column(p, title, every, width: wide, label: title + L("：") + zip(names, every).map { L("%@ %@ 秒一次", $0, String(Int($1))) }.joined(separator: L("，")), ink: ink); c.onPress = { pick(p) }
            columns.append(add(c, Self.left + CGFloat(k) * (wide + Self.gap), 10))
        }
        set(.standard); setAccessibilityElement(true); setAccessibilityRole(.radioGroup); setAccessibilityLabel(L("刷新频率"))
    }
    func set(_ p: Pace) { for c in columns { c.isOn = c.pace == p } }
}

/// 常驻程序占多少内存、CPU，历史文件多大，三样一样宽。大窗口自己另算，写在旁边：它关了就没了
final class OwnUse: Box {
    private let store: SettingsStore, ink: Ink, names = [L("内存"), L("CPU"), L("历史文件")]
    private var cells: [TextLine] = [], shown = [Amount](repeating: Snapshot.unknown, count: 3), last: (at: Double, cpu: Double, pid: pid_t)?, turn = 0
    /// 常驻程序是哪个进程。测试里换成自己
    var find: () -> pid_t? = { NSRunningApplication.runningApplications(withBundleIdentifier: Place.id).first?.processIdentifier }
    /// 大窗口自己占多少，写成一句
    var onWindow: ((String) -> Void)?

    init(ink: Ink, store: SettingsStore) {
        self.ink = ink; self.store = store; super.init(CGRect(x: 0, y: 0, width: 626, height: 72))
        for (i, name) in names.enumerated() { let x = 626 / 3 * CGFloat(i); add(TextLine(name, Fonts.text(Size.note), ink.ink2), x, 27); cells.append(add(TextLine(), x, 54.5)) }
        setAccessibilityElement(true); setAccessibilityRole(.staticText); live { [weak self] _ in self?.look() }
    }
    private func look() {
        let pid = find(), now = pid.flatMap(Self.usage), t = ProcessInfo.processInfo.systemUptime
        show(0, now.map { Format.memory($0.memory) })
        // 和进程列表同一种算法，不然同一个软件两处写的数不一样
        let share = store.value.perCoreCPU ? 100 : 100 / Double(ProcessInfo.processInfo.activeProcessorCount); var use: Amount?
        if let now, let pid { if let l = last, l.pid == pid, t > l.at { use = Format.percent(max(0, now.cpu - l.cpu) / (t - l.at) * share) }; last = (t, now.cpu, pid) } else { last = nil }
        show(1, use)
        // 文件大小变得慢，半分钟看一次
        if turn % 30 == 0 { show(2, Self.historySize().map(Format.storage)) }; turn += 1
        onWindow?(Self.usage(getpid()).map { L("此窗口另占用 %@，关闭后释放", Format.memory($0.memory).text) } ?? "")
        setAccessibilityValue(zip(names, shown).map { $0 + " " + $1.text }.joined(separator: L("，")))
    }
    private func show(_ i: Int, _ a: Amount?) { shown[i] = a ?? Snapshot.unknown; cells[i].set(shown[i].runs(Size.head, ink.ink, unit: ink.ink2, unitSize: 13, gap: 2)) }

    /// 和活动监视器的“内存”一样的算法；cpu 是累计的秒，一个核占满一秒算一秒
    static func usage(_ pid: pid_t) -> (memory: Double, cpu: Double)? {
        var r = rusage_info_current()
        let ok = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, $0) } }
        guard ok == 0 else { return nil }
        // 苹果芯片上这两个数是 1/24000000 秒一格，不是纳秒
        var b = mach_timebase_info(); mach_timebase_info(&b)
        return (Double(r.ri_phys_footprint), Double(r.ri_user_time + r.ri_system_time) * Double(b.numer) / Double(b.denom) / 1e9)
    }
    /// 历史库，加上压力测试的记录
    static func historySize(_ stress: StressLog = StressLog()) -> Double? {
        let all = ["", "-wal", "-shm"].compactMap { try? FileManager.default.attributesOfItem(atPath: History.place + $0)[.size] as? Double } + [stress.size].filter { $0 > 0 }
        return all.isEmpty ? nil : all.reduce(0, +)
    }
}
