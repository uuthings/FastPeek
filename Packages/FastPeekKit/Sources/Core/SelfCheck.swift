import Foundation

/// 自检：每样读数读没读到，没读到是为什么。系统升级、换了电脑以后看一眼，就知道坏了哪几样
public enum SelfCheck {
    /// 要用户答应一项系统权限才读得到
    public enum Lock: Sendable { case location, localNetwork }
    public enum State: Sendable, Equatable {
        case good
        /// 这台电脑没有，或者现在用不上，不算坏，也不算进总数
        case absent
        case locked(Lock)
        case bad
    }
    public struct Row: Sendable {
        public var group: String, name: String, state: State
        /// 读到的写数，没读到的写原因
        public var text: String
    }

    /// 几次自检用同一份：有盘一直不回话的话，再点一次不能又搭进去一个线程
    private static let disks = Disks()

    /// 真的读一遍，五秒左右。里面要启动一次 top，近 1 秒 CPU，所以用户点了才跑。
    /// agent：常驻程序说的现状。要授权的两样，权限是给它的，大窗口自己读不到，它读到了就算
    @MainActor public static func run(_ settings: Settings = Settings(), agent: AgentState = AgentState()) async -> [Row] {
        disks.clear(); let feed = Feed(), sampler = Sampler(feed: feed, always: true, from: Sources(disks: disks)); sampler.settings = full(settings)
        feed.need([.basics, .sensors, .procs, .systemMemory, .frameRate, .ping], for: sampler)
        sampler.start(); defer { sampler.stop() }
        for i in 0..<48 {
            try? await Task.sleep(for: .milliseconds(250))
            // 有几样要相减，至少读两遍；最慢的是 top。机器闲着时，核的温度会一起变成假值，一阵 1 到 11 秒，碰上了就等它过去
            if i > 16, feed.procs.all.contains(where: { $0.id == 0 && $0.memory != nil }), feed.now.cpu.cores.contains(where: { $0.temperature != nil }) { break }
        }
        return rows(feed.now, feed.procs, feed.machine, year: Machine.year, hasSerial: Machine.serial != nil, top: Machine.topClocks.cores, agent: agent)
    }
    /// 常驻程序答大窗口用：现在读不读得到 Wi‑Fi 名称。当场读一次，不看手上那份读数：刚允许“定位”的、关了“网络”的、暂停着的，那里面都没有
    public static func readsWiFiName(_ s: Settings) async -> Bool { Network.read(s.interface)?.network.wifi?.name != nil }
    /// 自检时照什么设置读：关掉的、暂停的也查；第一次打开、没点“好了”时延迟也测，反正是用户点了才跑。
    /// 磁盘那几样说的是系统盘
    static func full(_ s: Settings) -> Settings {
        var s = s; s.off = []; s.paused = false; s.greeted = true; s.publicIP = .onTap; s.unnamedSensors = false; s.disk = nil; return s
    }

    /// 从一份读数里看。地址、序列号、网络名、配件名都不写出来，只说读到了：用户会把自检的结果截图发给别人
    static func rows(_ s: Snapshot, _ p: Procs, _ m: Machine, year: String? = nil, hasSerial: Bool = false, top: [CPU.Kind: Double] = [:], agent: AgentState = AgentState()) -> [Row] {
        var out: [Row] = [], group = ""
        func add(_ name: String, _ v: String?, _ why: String = L("系统未提供"), _ state: State = .bad) { out.append(Row(group: group, name: name, state: v == nil ? state : .good, text: v ?? why)) }
        func all(_ parts: [String?]) -> String? { let p = parts.compactMap { $0 }; return p.isEmpty ? nil : p.joined(separator: L("，")) }
        func clocks(_ e: Double?, _ p: Double?, _ s: Double?) -> String? { all([e.map { L("能效核 %@", Format.ghz($0).text) }, p.map { L("性能核 %@", Format.ghz($0).text) }, s.map { L("超级核 %@", Format.ghz($0).text) }]) }
        let moved = L("系统未提供，可能因更换芯片或升级系统后编号变化"), got = L("已读取")

        group = L("这台电脑")
        add(L("型号"), m.model.isEmpty ? nil : all([m.model, year]))
        add(L("芯片"), m.chip.isEmpty ? nil : L("%@，CPU %d 核，GPU %d 核", m.chip, m.cores, m.gpuCores))
        add(L("最高频率"), clocks(top[.efficiency], top[.performance], top[.superb]), moved)
        add(L("内存"), m.memory > 0 ? Format.memory(m.memory).text : nil)
        add(L("系统版本"), m.system.isEmpty ? nil : m.system)
        add(L("序列号"), hasSerial ? got : nil)

        group = "CPU"; let c = s.cpu
        add(L("总占用"), c.use.map { Format.percent($0).text })
        add(L("每个核的占用"), c.cores.isEmpty || c.cores.contains { $0.use == nil } ? nil : L("全部 %d 个核", c.cores.count))
        add(L("温度"), c.temperature.map { Format.degree($0).text }, moved)
        let warm = c.cores.count { $0.temperature != nil }, probes = s.sensors.filter { $0.isChip && !$0.name.hasPrefix("GPU") }
        // 传感器都在、只是这会儿都是假值，不算坏
        let isIdle = !probes.isEmpty && probes.allSatisfy { $0.value == nil }
        add(L("每个核的温度"), warm == 0 && !isIdle ? nil : warm == c.cores.count ? L("全部 %d 个核", warm) : L("%d 个核已读取，%d 个空闲无温度", warm, c.cores.count - warm), moved)
        add(L("频率"), clocks(c.efficiencyMHz, c.performanceMHz, c.superMHz))
        add(L("功耗"), c.watts.map { Format.watts($0).text }, moved)
        add(L("过热降速"), c.throttled.map { $0 ? L("正在降速", of: "自检") : L("无") })
        add(L("负载"), c.load.isEmpty ? nil : c.load.map { String(format: "%.1f", $0) }.joined(separator: L("、")))
        add(L("开机时长"), c.bootTime.map { Format.duration(s.time.timeIntervalSince($0)) })

        group = "GPU"; let g = s.gpu
        add(L("总占用"), g.use.map { Format.percent($0).text })
        add(L("渲染和几何"), all([g.renderer.map { Format.percent($0).text }, g.tiler.map { Format.percent($0).text }]))
        add(L("温度"), g.temperature.map { Format.degree($0).text }, moved)
        add(L("频率"), g.mhz.map { L("%@，最高 %@", Format.ghz($0).text, g.maxMHz.map { Format.ghz($0).text } ?? "—") } ?? (g.use == 0 ? L("空闲，无频率") : nil))
        add(L("功耗"), g.watts.map { Format.watts($0).text })
        add(L("占用内存"), g.memory.map { Format.memory($0).text })
        add(L("屏幕帧率"), g.framesPerSecond.map { L("%@ 帧", Format.whole($0)) })
        group = L("神经引擎")
        add(L("占用"), s.ane.use.map { Format.percent($0).text })
        add(L("读写内存"), s.ane.read.flatMap { r in s.ane.write.map { Format.io(r + $0).text } })

        group = L("内存"); let r = s.memory
        add(L("已用"), r.use.map { Format.percent($0).text })
        add(L("压力"), r.pressure.map { [L("正常"), L("偏紧"), L("紧张")][$0.rawValue] })
        for (name, v) in [(L("应用"), r.app), (L("联动"), r.wired), (L("压缩"), r.compressed), (L("缓存"), r.cache), (L("交换区"), r.swap)] { add(name, v.map { Format.memory($0).text }) }
        add(L("读写速度"), r.speed.map { Format.io($0).text })

        group = L("磁盘"); let d = s.disk, h = d.health
        add(L("剩余空间"), d.main.map { L("%@，共 %@", Format.storage($0.free).text, Format.storage($0.total).text) })
        add(L("可清除的"), d.main.map { Format.storage($0.purgeable).text })
        add(L("读写速度"), d.read.flatMap { r in d.write.map { L("读 %@，写 %@", Format.io(r).text, Format.io($0).text) } })
        add(L("开机后读写"), d.totalRead.flatMap { r in d.totalWritten.map { L("读 %@，写 %@", Format.storage(r).text, Format.storage($0).text) } })
        let mute = L("此硬盘不提供健康数据")
        add(L("已用寿命"), h?.lifeUsed.map { Format.percent($0).text }, mute)
        add(L("备用块"), h?.spare.map { Format.percent($0).text }, mute)
        add(L("硬盘温度"), h?.temperature.map { Format.degree($0).text }, mute)
        add(L("累计写入"), h?.written.map { Format.storage($0).text }, mute)
        add(L("通电时间"), h?.powerOnHours.map { Format.duration($0 * 3600) }, mute)
        add(L("异常断电"), h?.unsafeShutdowns.map { L("%d 次", $0) }, mute)
        add(L("错误"), h?.errors.map { L("%d 个", $0) }, mute)
        add(L("外接盘"), d.volumes.count > 1 ? L("%d 个", d.volumes.count - 1) : nil, L("未连接"), .absent)

        group = L("网络"); let n = s.network, w = n.wifi, isOff = n.interface == nil, off = L("未连接网络")
        add(L("上传和下载"), n.down.flatMap { d in n.up.map { L("上传 %@，下载 %@", Format.net($0).text, Format.net(d).text) } })
        add(L("连接方式"), n.kind.map { [.wifi: "Wi‑Fi", .ethernet: L("有线"), .other: L("其他")][$0]! }, off, .absent)
        // 没连着网时，下面几样本来就没有
        for (name, v) in [(L("本机 IP"), n.address), (L("物理地址"), n.hardwareAddress), (L("路由器"), n.router), ("DNS", n.dns.first)] { add(name, v == nil ? nil : got, isOff ? off : L("系统未提供"), isOff ? .absent : .bad) }
        let noWiFi = L("未使用 Wi‑Fi"), wifiState = w == nil ? State.absent : .bad
        func wifi(_ name: String, _ v: String?) { add(name, v, w == nil ? noWiFi : L("系统未提供"), wifiState) }
        wifi(L("Wi‑Fi 制式和信道"), all([w?.standard, w?.band, w?.channel.map { L("%d 信道", $0) }]))
        wifi(L("Wi‑Fi 信号和噪声"), w?.signal.flatMap { a in w?.noise.map { L("信号 %@，噪声 %@", Format.whole(a), Format.whole($0)) } })
        wifi(L("Wi‑Fi 速率"), w?.rate.map { "\(Format.whole($0)) Mbps" })
        // “定位”给了还是没有，就不是差权限
        let lacks = agent.location != .allowed
        add(L("Wi‑Fi 名称"), w?.name != nil || w != nil && agent.hasWiFiName ? got : nil, w == nil ? noWiFi : lacks ? L("需要“定位”权限") : L("系统未提供"), w == nil ? .absent : lacks ? .locked(.location) : .bad)
        add(L("延迟"), n.ping.map { Format.milliseconds($0).text }, isOff ? off : L("延迟测试服务器无响应"), isOff ? .absent : .bad)
        add(L("抖动和丢包"), n.jitter.flatMap { j in n.loss.map { L("抖动 %@，丢包 %@", Format.milliseconds(j).text, Format.percent($0).text) } }, isOff ? off : L("延迟测试服务器无响应"), isOff ? .absent : .bad)
        add(L("外部网站"), n.isOnline.map { $0 ? L("可以连接") : L("无法连接") })
        add(L("到路由器的延迟"), n.routerPing.map { Format.milliseconds($0).text } ?? (!isOff && agent.localNetwork == .allowed ? got : nil), isOff ? off : L("需要“本地网络”权限"), isOff ? .absent : .locked(.localNetwork))
        add(L("公网 IP"), n.publicAddress == nil ? nil : got, L("需连接外部网站，点击后查询"), .absent)

        group = L("供电"); let b = s.battery, noBattery = L("这台电脑没有电池")
        add(L("整机功耗"), s.power.system.map { Format.watts($0).text }, moved)
        func battery(_ name: String, _ v: String?, _ why: String = L("系统未提供"), _ state: State = .bad) { add(name, v, b == nil ? noBattery : why, b == nil ? .absent : state) }
        battery(L("电源输入"), s.power.input.map { Format.watts($0).text }, moved)
        battery(L("电量"), b.map { L("%@，%@", Format.percent($0.percent).text, [.charging: L("正在充电"), .plugged: L("已接电源"), .unplugged: L("使用电池")][$0.state]!) })
        battery(b?.state == .unplugged ? L("剩余时间") : L("充满时间"), b?.minutes.map { Format.duration($0 * 60) }, b?.state == .plugged ? L("已接电源，未充电") : L("系统正在计算"), .absent)
        battery(L("电池健康"), b?.health.map { Format.percent($0).text })
        battery(L("循环次数"), b?.cycles.map { L("%d 次", $0) })
        battery(L("容量"), b?.capacity.flatMap { c in b?.designCapacity.map { L("%@ mAh，出厂 %@ mAh", Format.whole(c), Format.whole($0)) } })
        battery(L("电池温度"), b?.temperature.map { Format.degree($0).text }, moved)
        battery(L("电压和电流"), b?.volts.flatMap { v in b?.amps.map { L("%@，%@", String(format: "%.1f V", v), String(format: "%.2f A", $0)) } })
        battery(L("充电器"), b?.adapterWatts.map { Format.watts($0).text }, L("未连接"), b?.state == .unplugged ? .absent : .bad)
        add(L("键盘、鼠标、耳机"), s.accessories.isEmpty ? nil : L("%d 个有电量", s.accessories.count), L("未连接"), .absent)

        group = L("风扇")
        for f in s.fans { add(f.title, f.rpm.map { $0 > 0 ? L("%@ 转，最高 %@", Format.whole($0), f.max.map(Format.whole) ?? "—") : L("停转") }) }
        if s.fans.isEmpty { add(L("风扇"), nil, L("这台电脑没有风扇，或无法读取"), .absent) }

        group = L("传感器")
        for x in s.sensors where x.name != x.id {
            // 中文里数字后面空一格：性能核 3 温度、左风道温度
            let n = x.title + (Tongue.isChinese && x.name.last?.isNumber == true ? " " : "")
            let (name, form) = switch x.kind { case .temperature: (L("%@温度", n), ""); case .voltage: (L("%@电压", n), "%.1f V"); case .current: (L("%@电流", n), "%.2f A"); case .power: (L("%@功率", n), "%.1f W") }
            let v = x.value.map { x.kind == .temperature ? Format.degree($0).text : String(format: form, $0) }
            add(name, v ?? (x.isChip ? L("空闲，无温度") : nil), L("数值异常：超出合理范围，或始终不变"))
        }
        if s.sensors.isEmpty { add(L("传感器"), nil, moved) }

        group = L("进程")
        let mine = p.all.filter { !$0.isSystem }
        // 读到了、只是这几秒没人用，也是正常的
        func who(_ name: String, _ rank: Rank, _ nobody: String? = nil) { let all = mine.compactMap { $0[rank] }, k = all.count { $0 > 0 }; add(name, k > 0 ? L("%d 个软件", k) : all.isEmpty ? nil : nobody) }
        add(L("合计"), p.count > 0 ? L("%d 个进程", p.count) : nil)
        who(L("CPU 占用最高"), .cpu); who(L("GPU 占用最高"), .gpu, L("没有软件使用 GPU")); who(L("内存占用最高"), .memory); who(L("网络占用最高"), .net, L("没有软件使用网络")); who(L("读写最高"), .io, L("没有软件读写磁盘")); who(L("耗电最高"), .power)
        let system = p.all.filter(\.isSystem)
        add(L("系统进程的 CPU"), system.isEmpty ? nil : L("%d 个，共 %@", system.count, Format.percent(system.reduce(0) { $0 + ($1.cpu ?? 0) }).text))
        add(L("系统进程的内存"), p.all.first { $0.id == 0 }?.memory.map { L("内核 %@", Format.memory($0).text) }, L("top 未返回结果"))
        return out
    }

    /// 70 样里 68 样正常：没有的部件不算在总数里
    public static func count(_ rows: [Row]) -> (all: Int, good: Int) { (rows.count { $0.state != .absent }, rows.count { $0.state == .good }) }
}
