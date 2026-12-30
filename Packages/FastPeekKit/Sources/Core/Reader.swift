import Foundation
import os
import Probe

/// 在后台读数的那一头。手里一直留着最新的一份 Snapshot，哪样到点了就换哪样，每一下把整份送出去。
///
/// 除了 init，里面的东西都只在 queue 上碰，所以是 @unchecked Sendable。要等的几样（剩余空间、Wi‑Fi、ping、ps、top、软件叫什么）
/// 去别的队列上读，读完回到 queue 上合进来，不耽误每秒那一下。
final class Reader: @unchecked Sendable {
    /// 单位时间里的差都除以醒着的秒数：电脑睡了一觉，醒来第一次不会把睡着的时间也摊进去
    private static func clock() -> Double { probe_awake_seconds() }

    /// 不用 utility：电脑吃满的时候它轮不到核，数会停住几秒，而那正是人要看的时候。闲着时换哪种，CPU 和耗电都一样（2026-12-23 量的）
    private static let qos = DispatchQoS.userInitiated
    private static func line(_ name: String) -> DispatchQueue { DispatchQueue(label: "fastpeek.read" + name, qos: qos, autoreleaseFrequency: .workItem) }
    private let queue = line("")
    private let slow = line(".slow"), status = line(".status"), sorting = line(".sorting")
    private let from: Sources, send: @Sendable (Snapshot?, Procs?) -> Void

    private var plan: Schedule
    private var timer: DispatchSourceTimer?, beat: Double?
    /// 每样下一次该在什么时候读。不在里面的就是现在不读
    private var next: [Job: Double] = [:]
    private var now = Snapshot(), isFresh = false
    private var isUnplugged = false
    /// 正在别的队列上读的几样，没读完不再起一遍
    private var busy: Set<Job> = []

    init(_ plan: Schedule, from: Sources = Sources(), send: @escaping @Sendable (Snapshot?, Procs?) -> Void) {
        self.plan = Schedule(always: false); self.from = from; self.send = send; sorter = Sorter(from)
        now.memory.total = Double(ProcessInfo.processInfo.physicalMemory)
        follow(plan)
    }

    // MARK: 什么时候读什么

    func follow(_ new: Schedule) {
        queue.async { [self] in
            let old = plan, t = Self.clock(); plan = new
            // 刚关掉的、换掉的，以前读到的不能再留着
            if old.off != new.off { for x in new.off.subtracting(old.off) { forget(x) }; next[.status] = nil }
            if old.interface != new.interface { leave(); for j in [Job.status, .ping, .publicIP] { next[j] = nil } }
            // 上次是什么时候查的记着，没到点不会真的去问
            if old.publicIP != new.publicIP { next[.publicIP] = nil }
            if old.ping != new.ping { pings = PingLog(); show(pings) }
            if old.unnamedSensors != new.unnamedSensors { smc = Lazy(); hid = Lazy() }
            if new.needs.contains(.procs) && !old.needs.contains(.procs) { next[.procs] = nil }
            for job in Job.allCases {
                guard let every = new.every(job, unplugged: isUnplugged) else { if next.removeValue(forKey: job) != nil { drop(job) }; continue }
                // 屏幕刚亮：半秒后把放慢了的都读一遍，不让人先看几秒旧数
                if let n = next[job] { next[job] = min(n, t + (old.dark && every < 60 ? 0.5 : every)); continue }
                // 刚要的：现在就读一遍。要相减的这一遍只是起点，半秒后再读一遍才有数。先写下一次再读：读的时候可能自己另定一个
                next[job] = t + (job.isDifference ? 0.5 : every); run(job, t)
            }
            retime()
        }
    }
    func stop() {
        // 正问着的公网地址也不要了：回来时电脑可能已经睡过一觉，在另一个网络上
        queue.async { [self] in timer?.cancel(); timer = nil; beat = nil; plan = Schedule(always: false); next = [:]; moves += 1; for job in Job.allCases { drop(job) } }
    }

    private func retime() {
        let b = plan.beat(unplugged: isUnplugged); guard b != beat else { return }
        timer?.cancel(); timer = nil; beat = b
        guard let b else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        // 头一下对着最先到点的那样，快慢换了也不从头等一拍。早一点晚一点没关系，让系统把几个软件的闹钟凑到一起响，少醒几次
        let first = max(0, (next.values.min() ?? 0) - Self.clock())
        t.schedule(deadline: .now() + first, repeating: b, leeway: .milliseconds(Int(Self.late * b * 1000)))
        t.setEventHandler { [weak self] in self?.tick() }
        timer = t; t.activate()
    }
    /// 让系统最多晚响这么多，按一拍的几成算
    private static let late = 0.15
    /// 到点没有。这一次响晚了、下一次准时，中间就短了那么多，也得算到了；不然要再等一拍，5 秒一拍的会空出 10 秒，历史就当电脑睡着了
    static func isDue(_ at: Double, _ t: Double, beat: Double) -> Bool { t >= at - max(0.25, late * beat) }
    private func tick() {
        let t = Self.clock()
        for job in Job.allCases {
            guard let at = next[job], Self.isDue(at, t, beat: beat ?? 1), let every = plan.every(job, unplugged: isUnplugged) else { continue }
            next[job] = t + every; run(job, t)
        }
        flush()
    }
    private func flush() {
        guard isFresh else { return }; now.time = Date(); send(now, nil); isFresh = false
    }

    private func run(_ job: Job, _ t: Double) {
        switch job {
        case .use: readUse(t)
        case .speed: readSpeed()
        case .sensors: readSensors(t)
        case .status: readStatus()
        case .space: readSpace()
        case .health: away(.health, on: slow) { [disks = from.disks] in disks.ask(health: true) } _: { _, _ in }
        case .batteryHealth: readBatteryHealth()
        case .frames: now.gpu.framesPerSecond = frames(open: from.report(PROBE_FRAMES))?.read()?.frames.real; isFresh = true
        case .ping: readPing()
        case .publicIP: findAddress()
        case .procs: readProcs()
        case .top: readTop()
        }
    }
    /// 不读了，占着的东西放掉
    private func drop(_ job: Job) {
        switch job {
        case .use: cores = []; links = nil; drives = [:]; gpu = Lazy(); mountMark = nil
        case .speed: speed = Lazy()
        case .sensors: smc = Lazy(); hid = Lazy(); cpu = Lazy(); if next[.use] == nil { gpu = Lazy() }
        case .frames: frames = Lazy(); now.gpu.framesPerSecond = nil
        case .procs: traffic = Lazy(); sorter = Sorter(from)
        case .top: top = [:]
        default: break
        }
    }
    private func forget(_ t: Topic) {
        // 频率、功耗的两份订阅，CPU、GPU 都关了才放：CPU 的功耗要拿 GPU 的来减
        if !plan.isOn(.cpu, .gpu) { cpu = Lazy(); gpu = Lazy() }
        switch t {
        // 太热了没有、总温度是多少，关了这一类也照读，留着，不然要空上几秒
        case .cpu: let old = now.cpu; now.cpu = CPU(); now.cpu.throttled = old.throttled; now.cpu.temperature = old.temperature; cores = []
        case .gpu: let hot = now.gpu.temperature; now.gpu = GPU(); now.gpu.temperature = hot; now.ane = ANE()
        case .memory: now.memory = Memory(); now.memory.total = Double(ProcessInfo.processInfo.physicalMemory)
        case .disk: now.disk = Disk(); drives = [:]; from.disks.clear()
        // 每条连接的订阅也放掉，不然系统每开每断一条还要叫我们。再打开时从头订，头一遍只记起点
        case .network: leave(); traffic = Lazy()
        case .battery: now.battery = nil; now.accessories = []; now.power = Power()
        case .temperature:
            now.sensors = []; now.fans = []; now.cpu.temperature = nil; now.gpu.temperature = nil; hid = Lazy()
            for i in now.cpu.cores.indices { now.cpu.cores[i].temperature = nil }
        }
    }
    /// 去别的队列上读，读完回来合进去。上一回还没读完就不去，返回 false
    @discardableResult private func away<T: Sendable>(_ job: Job, on q: DispatchQueue, _ read: @escaping @Sendable () -> T, _ merge: @escaping @Sendable (Reader, T) -> Void) -> Bool {
        guard busy.insert(job).inserted else { return false }
        q.async { [self] in let v = read(); queue.async { [self] in busy.remove(job); if next[job] != nil { merge(self, v) } } }
        return true
    }

    // MARK: 每秒的几样

    private var cores: [probe_core_ticks] = [], coreKinds: [CPU.Kind] = []
    private var links: (time: Double, all: [String: probe_link])?
    private var drives: [UInt64: (time: Double, read: Double, written: Double)] = [:], mountMark: UInt64?
    private var gpu = Lazy<Report>(), speed = Lazy<Report>(), cpu = Lazy<Report>(), frames = Lazy<Report>()
    /// 从上一遍进程到现在，GPU 忙了多少：每次的占用乘以隔了多久
    private var gpuBusy = (time: 0.0, sum: 0.0, last: 0.0)

    private func readUse(_ t: Double) {
        isFresh = true
        // 关了“CPU”也问，“过热”提醒靠它。1 只是有点热、风扇转快些，从 2 起系统才真的压频率
        let level = probe_thermal_level(); now.cpu.throttled = level < 0 ? nil : level >= 2
        if plan.isOn(.cpu) { readCPU() }
        if plan.isOn(.gpu) { readGPU(t) }
        if plan.isOn(.memory) { readMemory() }
        if plan.isOn(.network) { readLinks(t) }
        if plan.isOn(.disk) { readDrives(t) }
    }
    private func readCPU() {
        if coreKinds.isEmpty { coreKinds = CPU.Kind.installed }
        let new = many(64) { probe_read_cores($0, $1) } ?? [probe_core_ticks](), old = cores; cores = new
        if now.cpu.cores.count != new.count { now.cpu.cores = new.indices.map { .init(kind: $0 < coreKinds.count ? coreKinds[$0] : .performance) } }
        var user = 0.0, system = 0.0, all = 0.0
        if old.count == new.count { for i in new.indices {
            let u = Double(new[i].user &- old[i].user), s = Double(new[i].system &- old[i].system), d = u + s + Double(new[i].idle &- old[i].idle)
            now.cpu.cores[i].use = d > 0 ? (u + s) / d * 100 : 0
            user += u; system += s; all += d
        } }
        now.cpu.user = all > 0 ? user / all * 100 : nil; now.cpu.system = all > 0 ? system / all * 100 : nil
        var load = [0.0, 0, 0]; now.cpu.load = probe_read_load(&load) ? load : []
        if now.cpu.bootTime == nil { now.cpu.bootTime = probe_boot_time().real.map(Date.init(timeIntervalSince1970:)) }
    }
    private func readGPU(_ t: Double) {
        var g = probe_gpu(); let ok = probe_read_gpu(&g), r = gpu(open: from.report(PROBE_GPU))?.read()
        now.gpu.use = (r?.gpu_busy.real ?? (ok ? g.use : .nan)).real.flatMap(Trust.percent)
        now.gpu.mhz = r?.gpu_mhz.real; now.gpu.maxMHz = r?.gpu_max_mhz.real; now.gpu.watts = r.flatMap { Trust.amount($0.gpu_watts, below: 500) }
        // 驱动的这两个数，谁读一次就从头算起。明明在忙它却说 0，是别的软件刚读过，留着上一次的
        if ok, g.use > 0 || (now.gpu.use ?? 0) < 3 { now.gpu.renderer = Trust.percent(g.renderer); now.gpu.tiler = Trust.percent(g.tiler) }
        now.gpu.memory = ok ? Trust.positive(g.memory, below: now.memory.total) : nil
        if let use = now.gpu.use, gpuBusy.last > 0 { gpuBusy.sum += use * (t - gpuBusy.last); gpuBusy.time += t - gpuBusy.last }
        gpuBusy.last = t
    }
    private func readMemory() {
        var m = probe_memory(); let ok = probe_read_memory(&m), used = m.app + m.wired + m.compressed, total = now.memory.total
        guard ok, let use = Trust.positive(used, below: total * 1.05) else { now.memory = Memory(); now.memory.total = total; return }
        now.memory.use = min(100, use / total * 100); now.memory.app = m.app; now.memory.wired = m.wired; now.memory.compressed = m.compressed; now.memory.cache = Trust.amount(m.cache, below: total)
        now.memory.swap = m.swap.real; now.memory.pressure = [1: .normal, 2: .warn, 4: .critical][m.pressure]
    }
    private func readLinks(_ t: Double) {
        let all = Dictionary((many(32) { probe_read_links(plan.interface, $0, $1) } ?? [probe_link]()).map { (text($0.name), $0) }) { a, _ in a }
        let speed = links.flatMap { Network.speed($0.all, all, over: t - $0.time) }
        links = (t, all); now.network.down = speed?.down; now.network.up = speed?.up
    }
    private func readDrives(_ t: Double) {
        // 插了、拔了盘，马上去认，不等那一分钟。上一份名单还没读完的话先不记，下一回再来
        let mark = from.disks.mark(); if mountMark == nil || mark == mountMark || readSpace() { mountMark = mark }
        var volumes = from.disks.volumes(t), rates: [UInt64: (read: Double, write: Double)] = [:]
        for drive in Set(volumes.map(\.drive)) {
            let before = drives[drive]; drives[drive] = total(drive, t); guard let old = before else { continue }
            // 刚才还有、现在没了，是拔掉了：新名单过一会儿才读回来，先去掉
            guard let new = drives[drive] else { from.disks.remove(drive); volumes.removeAll { $0.drive == drive }; continue }
            if t > old.time, new.read >= old.read, new.written >= old.written { rates[drive] = ((new.read - old.read) / (t - old.time), (new.written - old.written) / (t - old.time)) }
        }
        now.disk.volumes = volumes.map { var v = $0.volume; v.read = rates[$0.drive]?.read; v.write = rates[$0.drive]?.write; return v }
        now.disk.chosen = plan.disk; now.disk.health = from.disks.systemHealth
        let main = now.disk.main, total = volumes.first { $0.volume.path == main?.path }.flatMap { drives[$0.drive] }
        now.disk.read = main?.read; now.disk.write = main?.write; now.disk.totalRead = total?.read; now.disk.totalWritten = total?.written
    }
    private func total(_ drive: UInt64, _ t: Double) -> (time: Double, read: Double, written: Double)? { from.disks.total(drive).map { (t, $0.read, $0.written) } }
    private func readSpeed() {
        let r = speed(open: from.report(PROBE_MEMORY_SPEED))?.read(); isFresh = true
        if plan.isOn(.memory) { now.memory.speed = r.flatMap { Trust.positive($0.memory_read + $0.memory_write, below: 2e12) } }
        if plan.isOn(.gpu) { now.ane.read = r.flatMap { Trust.amount($0.ane_read) }; now.ane.write = r.flatMap { Trust.amount($0.ane_write) } }
    }

    // MARK: 传感器、风扇、频率、功耗

    private var smc = Lazy<SMC>(), hid = Lazy<HID>(), stuck = Stuck()

    private func readSensors(_ t: Double) {
        isFresh = true
        // 大窗口里有的页只看传感器，不看磁盘，硬盘的温度在健康里。关了“磁盘”，那边就是空的
        now.disk.health = from.disks.systemHealth
        let isOn = plan.isOn(.cpu), isHot = plan.isOn(.temperature), r = plan.isOn(.cpu, .gpu) ? cpu(open: from.report(PROBE_CPU))?.read() : nil
        now.cpu.efficiencyMHz = isOn ? r?.efficiency_mhz.real : nil; now.cpu.performanceMHz = isOn ? r?.performance_mhz.real : nil; now.cpu.superMHz = isOn ? r?.super_mhz.real : nil
        if plan.isOn(.gpu) { now.ane.use = r.flatMap { Trust.percent($0.ane_use) } }

        guard plan.isOn(.temperature, .cpu, .battery), let smc = smc(open: from.smc(plan.unnamedSensors)) else { return }
        // 关了“温度”就不一个个读了，别的类别要的那几个单独问
        let all = isHot ? readAll(smc, t) : []
        func one(_ id: String, _ kind: Sensor.Kind) -> Double? {
            if isHot { return all.first { $0.id == id }?.value }
            let v = Trust.sensor(smc.value(id), kind); return kind == .temperature ? v : stuck.pass(id, v, at: t)
        }
        if plan.isOn(.battery) {
            now.power.system = one("PSTR", .power).flatMap { Trust.positive($0, below: 500) }
            // 接着电源却是 0，不对；用着电池是 0，才对
            now.power.input = one("PDTR", .power).flatMap { isUnplugged ? 0 : Trust.positive($0, below: 500) }
            now.battery?.temperature = Battery.sensors.compactMap { one($0, .temperature) }.max()
        }
        if isOn { now.cpu.watts = r.flatMap { Trust.positive($0.cpu_watts, below: 500) } ?? restOfChip(smc, t) }
        guard isHot else { return }
        func hottest(_ name: String) -> Double? { all.lazy.filter { $0.kind == .temperature && $0.name.hasPrefix(name) && !$0.name.contains("散热片") }.compactMap(\.value).max() }
        if isOn {
            for (i, v) in zip(now.cpu.cores.indices, CPU.temperatures(now.cpu.cores.map(\.kind), all)) { now.cpu.cores[i].temperature = v }
        }
        now.sensors = all; now.fans = smc.fans()
        // 芯片里最热的地方。没有这个编号的机型，取最热的那个核
        now.cpu.temperature = stuck.pass("TCMb", Trust.sensor(smc.value("TCMb"), .temperature, isChip: true), at: t) ?? ["能效核", "性能核", "超级核", "CPU 核"].compactMap(hottest).max()
        now.gpu.temperature = hottest("GPU")
    }

    /// 每秒那几样里没有 GPU 的（关了“GPU”，或者只看传感器），这里自己问一次来减
    private func restOfChip(_ smc: SMC, _ t: Double) -> Double? {
        let chip = stuck.pass("PHPS", Trust.positive(smc.value("PHPS"), below: 500), at: t)
        let gpu = plan.isOn(.gpu) && next[.use] != nil ? now.gpu.watts : gpu(open: from.report(PROBE_GPU))?.read().flatMap { Trust.amount($0.gpu_watts, below: 500) }
        return CPU.watts(chip: chip, gpu: gpu)
    }
    /// 每个传感器。信不过的名字留着，数是空的
    private func readAll(_ smc: SMC, _ t: Double) -> [Sensor] {
        (smc.sensors() + (plan.unnamedSensors ? hid(open: .init())?.sensors() ?? [] : [])).map { s in
            var s = s; s.value = Trust.sensor(s.value ?? .nan, s.kind, isChip: s.isChip)
            if s.isRestless { s.value = stuck.pass(s.id, s.value, at: t) }
            return s
        }
    }

    // MARK: 电池、网络、磁盘

    /// road 是电脑真正在走的那个网络，延迟、公网地址都从它走。设置里能挑别的网卡看，那块只管写在画面上
    private struct Status: Sendable { var battery: Battery?, accessories: [Accessory] = [], network: Network?, road = NetworkID(), isOnline: Bool? }

    private func readStatus() {
        away(.status, on: status) { [plan, from] in
            var s = Status(); s.battery = from.battery()
            if plan.isOn(.battery) { s.accessories = Accessory.all() }
            if plan.isOn(.network) {
                let n = from.network(plan.interface), road = plan.interface == nil ? n : from.network(nil); s.network = n?.network; s.isOnline = n != nil || road != nil
                if let (r, mark) = road { s.road = NetworkID(interface: r.interface, address: r.address, router: r.router, mark: mark) }
            }
            return s
        } _: { [plan] me, s in
            // 读着的时候关了、开了哪一类，或者换了网卡看：这一份是照旧的读的，不要，当场重读
            if me.plan.off == plan.off, me.plan.interface == plan.interface { me.take(s) } else { me.readStatus() }
        }
    }
    private func take(_ s: Status) {
        isFresh = true
        if plan.isOn(.battery) { let t = now.battery?.temperature; now.battery = s.battery; now.battery?.temperature = t; if let batteryHealth { now.battery?.health = batteryHealth }; now.accessories = s.accessories }
        if plan.isOn(.network) {
            var n = s.network ?? Network(), here = s.road; let old = now.network, was = network
            n.down = old.down; n.up = old.up
            // 换了网络，以前的延迟、公网地址都不作数了。第一次读到不算换
            if let was, !was.isSame(here) {
                pings = PingLog(); asked = Self.clock(); moves += 1
                if next[.ping] != nil { next[.ping] = 0 }; if next[.publicIP] != nil, here.address != nil { next[.publicIP] = 0; tries = 0 }
                // 断开了：重启路由器会换公网地址，连回来得重新问。刚睡醒时不算，那是 Wi‑Fi 正在连回去
                if was.address != nil, here.address == nil, Self.clock() - began > from.settle { from.last.withLock { $0 = nil } }
            } else {
                n.publicAddress = old.publicAddress; n.country = old.country; n.routerPing = old.routerPing
                if here.mark == 0 { here.mark = was?.mark ?? 0 }
                // 记号晚来一步，上次查到的那份也补上，不然下回说不准是不是这个网络，又得重新问
                else if was?.mark == 0 { from.last.withLock { [here] in if $0?.network.mark == 0, $0?.network.isSame(here) == true { $0?.network = here } } }
            }
            network = here; isOnline = s.isOnline; now.network = n; show(pings)
        }
        let unplugged = s.battery?.state == .unplugged
        if unplugged != isUnplugged { isUnplugged = unplugged; retime() }
    }
    /// 系统设置里写的那个健康，用户会拿来比。我们自己能算（Battery.read），可电池报的容量几小时里就能差出 3%，系统那个是抹平过的
    private var batteryHealth: Double?
    private func readBatteryHealth() {
        away(.batteryHealth, on: .global(qos: Self.qos.qosClass)) { () -> Double? in var b = probe_battery(); return probe_read_battery(&b) ? Trust.percent(probe_run_battery_health()) : nil } _: { me, v in
            me.batteryHealth = v; if let v, me.now.battery != nil { me.now.battery?.health = v; me.isFresh = true }
        }
    }
    /// 只等名单，盘回没回话不管：问到的由每秒那一下去拿。上一份名单还没读完时返回 false
    @discardableResult private func readSpace() -> Bool {
        away(.space, on: slow) { [disks = from.disks] in disks.ask(space: true) } _: { me, all in
            // 新来的先记个起点，下一次就有速度，外面换成它时不空一下。拔掉的不留着
            me.drives = me.drives.filter { all.contains($0.key) }; for d in all where me.drives[d] == nil { me.drives[d] = me.total(d, Self.clock()) }
        }
    }

    // MARK: 延迟、公网地址

    private var pings = PingLog(), isOnline: Bool?
    /// 上一个 ping 什么时候发的。公网地址连着几次没查到
    private var asked = 0.0, tries = 0
    /// 现在是哪个网络，还没读到是 nil。换过几回：问公网地址要几秒，回来时对不上，问到的就是旧网络的
    private var network: NetworkID?, moves = 0
    /// 到点去问的那一回，是换过几回的时候问的。没在问是 nil
    private var looking: Int?
    private let began = Reader.clock()

    /// 不看这个网络了：关了“网络”，或者换一块网卡看
    private func leave() { now.network = Network(); links = nil; pings = PingLog(); isOnline = nil; network = nil; moves += 1 }

    private func readPing() {
        guard let address = plan.ping, isOnline != false else { return }
        // 用域名的，断了网要先查上半分钟地址，这期间一直没有回音。过了 3 秒就当它没回来，“断网”不跟着晚
        if busy.contains(.ping) { if Self.clock() - asked > 3 { missed() }; return }
        let router = plan.pingsRouter ? now.network.router : nil; asked = Self.clock()
        away(.ping, on: .global(qos: Self.qos.qosClass)) { [from] in (from.ping(address), router.flatMap(from.ping)) } _: { me, r in
            me.now.network.routerPing = r.1; if r.0 == nil { return me.missed() }
            me.pings.add(r.0); me.show(me.pings); me.isFresh = true
        }
    }
    /// 没回来就快点再试，早些知道是丢了一次，还是真的断了
    private func missed() {
        pings.add(nil); show(pings); isFresh = true
        if let at = next[.ping] { next[.ping] = min(at, Self.clock() + 2) }
    }
    private func show(_ p: PingLog) {
        now.network.ping = p.ping; now.network.jitter = p.jitter; now.network.loss = p.loss
        now.network.isOnline = isOnline.map { $0 && !p.isDown }
    }
    /// 到点了，该查公网地址了
    private func findAddress() {
        let t = Self.clock()
        // 刚开起来、刚取消暂停，还不知道现在是哪个网络，下一拍再来
        guard let here = network, !busy.contains(.status) else { next[.publicIP] = t; return }
        // 断着网不去问，一分钟后再看；换了网络、重新连上，当场就会问
        guard now.network.isOnline != false else { next[.publicIP] = t + (from.retries.first ?? 60); return }
        // 睡醒、取消暂停、关了再开，都会到这里。还是那个网络，上次查到的也没过点，就接着用。那次没等到记号的，说不准是不是同一个，重新问
        if let last = from.last.withLock({ $0 }), last.network.isSame(here), here.mark == 0 || last.network.mark != 0, let every = plan.every(.publicIP), case let left = every - (ContinuousClock.now - last.at) / .seconds(1), left > 0 {
            next[.publicIP] = t + left; if here.mark == 0 { network?.mark = last.network.mark }; return show(last.found)
        }
        // 这个网络上正问着呢，等它
        guard looking != moves else { return }; looking = moves
        look { [self] found, isStale in if !isStale { looking = nil; if found == nil { retry() } } }
    }
    /// 没查到，过一会儿再试几次，还不行就等下一轮
    private func retry() {
        guard next[.publicIP] != nil else { return }
        if tries < from.retries.count { next[.publicIP] = Self.clock() + from.retries[tries]; tries += 1 } else { tries = 0 }
    }
    /// 用户点了“查”，或者已经写着一个，又点了“再查一次”。没查到，以前那个也不写了：信不过它才点的
    func findNow() async -> PublicIP.Found? {
        await withCheckedContinuation { c in queue.async { [self] in look { [self] found, isStale in
            if found == nil, !isStale { now.network.publicAddress = nil; now.network.country = nil; from.last.withLock { $0 = nil }; isFresh = true }
            c.resume(returning: isStale ? nil : found)
        } } }
    }
    /// 真的去问一次，问完在 queue 上叫 done。问着的时候换了网络，问到的就是旧网络的，不要，isStale 是真
    private func look(_ done: @escaping @Sendable (_ found: PublicIP.Found?, _ isStale: Bool) -> Void) {
        let before = moves
        Task { let found = await from.address(); queue.async { [self] in
            let isStale = moves != before; defer { done(found, isStale) }
            guard let found, !isStale else { return }; tries = 0; show(found)
            if let network, network.address != nil { from.last.withLock { $0 = LastAddress(found: found, network: network) } }
        } }
    }
    private func show(_ found: PublicIP.Found) { now.network.publicAddress = found.address; now.network.country = found.country; isFresh = true }

    // MARK: 进程

    private var sorter: Sorter, traffic = Lazy<Traffic>(), top: [Int32: probe_top_value] = [:]
    /// 还订着每条连接没有。只有测试才问
    var isTracing: Bool { queue.sync { traffic.isOpen } }

    private func readProcs() {
        // 系统进程要启动 ps 才看得到。等它跑完，再读自己的，两边是同一刻的数
        guard plan.needs.contains(.procs) else { return take(ps: nil) }
        away(.procs, on: .global(qos: Self.qos.qosClass)) { [from] in from.ps() } _: { me, all in me.take(ps: all) }
    }
    private func take(ps: [probe_process_value]?) {
        // 上一遍还没归完。流量和 GPU 读一次就从头算起，读了不用就丢了，所以先不读
        guard !busy.contains(.procs) else { return }
        var raw = ProcRaw(); raw.time = Self.clock(); raw.top = top
        // 名单没读成，这一遍整个不算；ps 没读成，当作没启动它。都不能当成“一个进程也没有”：下一遍会把每个进程从启动到现在用的，全算成刚才这一会儿的
        raw.list = from.processes() ?? []; if raw.list.isEmpty { return }
        raw.seconds = ps.flatMap { $0.isEmpty ? nil : Dictionary($0.map { ($0.pid, $0.value) }) { a, _ in a } }
        raw.ticks = many(64) { probe_read_cores($0, $1) } ?? []
        for p in raw.list where p.user == ProcReader.me { var u = probe_process_usage(); if probe_read_process(p.pid, &u) { raw.used[p.pid] = u } }
        if plan.isOn(.gpu) { raw.gpu = many(1024) { probe_read_gpu_clients($0, $1) } ?? []; raw.gpuBusy = gpuBusy.time > 0 ? gpuBusy.sum / gpuBusy.time : nil; gpuBusy.sum = 0; gpuBusy.time = 0 }
        if plan.isOn(.network) { raw.traffic = traffic(open: .init())?.read() }
        // 软件叫什么，要问系统的登记服务，还要翻软件包，快慢由不得我们，不让每秒那几样等着。
        // 归完了单独送，整份读数不跟着多送一遍：60 秒曲线是一次一格
        away(.procs, on: sorting) { [sorter, raw] in sorter.procs.digest(raw) } _: { me, p in if let p { me.send(nil, p) } }
    }
    private func readTop() {
        away(.top, on: .global(qos: Self.qos.qosClass)) { many(4096) { probe_run_top($0, $1) } ?? [probe_top_value]() } _: { me, all in
            me.top = Dictionary(all.map { ($0.pid, $0) }) { a, _ in a }
        }
    }
}

// MARK: 从 Probe 的样子换成 Snapshot 里的样子

extension CPU {
    /// 整块芯片减去 GPU，就是 CPU 的。GPU 也满载时会偏高几瓦，里面还有内存控制器这些。有一样读不到就不写，不把 GPU 的算到 CPU 头上
    static func watts(chip: Double?, gpu: Double?) -> Double? { chip.flatMap { c in gpu.map { max(0, c - $0) } } }
    /// 每个核多热：是这一种里的第几个，对照表里就叫第几个
    static func temperatures(_ kinds: [Kind], _ all: [Sensor]) -> [Double?] {
        let words: [Kind: String] = [.efficiency: "能效核", .performance: "性能核", .superb: "超级核"], other: [Kind: Kind] = [.performance: .superb, .superb: .performance]; var count: [Kind: Int] = [:]
        func find(_ k: Kind, _ n: Int) -> Sensor? { all.first { $0.kind == .temperature && $0.name == "\(words[k]!) \(n)" } }
        return kinds.map { k in
            let n = count[k, default: 0] + 1; count[k] = n
            // 普通 M5 的快核，系统和对照表里都叫超级核；有的系统还报性能核，和对照表对不上，就按另一个名字找。
            // 两种快核都有的（M5 Max）不借，那是别的核。没有机器试过
            return (find(k, n) ?? other[k].flatMap { kinds.contains($0) ? nil : find($0, n) })?.value
        }
    }
}
extension Battery {
    /// 对照表里量电池温度的两个
    static let sensors = ["TB1T", "TB2T"]
    static func read() -> Battery? {
        var b = probe_battery(); guard probe_read_battery(&b), let percent = Trust.percent(b.percent) else { return nil }
        var x = Battery(percent: percent, state: b.charging ? .charging : b.plugged ? .plugged : .unplugged, minutes: b.minutes.real)
        x.capacity = Trust.positive(b.capacity, below: 50000); x.designCapacity = Trust.positive(b.design_capacity, below: 50000)
        x.health = x.capacity.flatMap { c in x.designCapacity.map { min(100, c / $0 * 100) } }
        x.cycles = b.cycles < 0 ? nil : Int(b.cycles); x.volts = Trust.positive(b.volts, below: 30); x.amps = Trust.sensor(b.amps, .current); x.adapterWatts = Trust.positive(b.adapter_watts, below: 500)
        return x
    }
}
extension Disk.Health {
    /// 有的硬盘盒答应了，给的却全是 0。真的硬盘不会是绝对零度，这样的当没读到
    init?(_ h: probe_drive_health) {
        guard h.temperature > -273 else { return nil }
        self.init(); lifeUsed = Trust.amount(h.life_used, below: 256); spare = Trust.percent(h.spare); temperature = Trust.sensor(h.temperature, .temperature)
        read = Trust.amount(h.read); written = Trust.amount(h.written); powerOnHours = Trust.amount(h.power_on_hours); unsafeShutdowns = Int(h.unsafe_shutdowns); errors = Int(h.errors)
    }
}
extension Accessory {
    /// 耳机左右两只各报各的，写电少的那只；盒子的不写
    static func all() -> [Accessory] {
        var out: [Accessory] = []
        for a in many(16, { probe_read_accessories($0, $1) }) ?? [probe_accessory]() where a.part != 0x43 {
            let id = text(a.id); guard let percent = Trust.percent(a.percent) else { continue }
            if let i = out.firstIndex(where: { $0.id == id }) { out[i].percent = min(out[i].percent, percent) } else { out.append(Accessory(id: id, name: text(a.name), percent: percent)) }
        }
        return out
    }
}
extension Network {
    /// 每秒收发多少字节。一块网卡也没对上（没插着，或者头一次见到）是 nil，不是 0
    static func speed(_ old: [String: probe_link], _ new: [String: probe_link], over seconds: Double) -> (down: Double, up: Double)? {
        guard seconds > 0 else { return nil }
        var sum: (down: Double, up: Double)?
        for (name, now) in new {
            guard let was = old[name], let got = Trust.gone(now.received, was.received), let sent = Trust.gone(now.sent, was.sent) else { continue }
            // 数变小了，多半是绕了一圈，也可能是网卡重置过，那样算出来快得离谱。连接速率一直在变，留四倍的余地。
            // 没变小的不拿这个卡：雷雳网桥说不出自己多快，真的能一秒几个 GB
            if now.received < was.received || now.sent < was.sent, max(got, sent) / seconds > max(now.speed * 4, 125e6) { continue }
            sum = ((sum?.down ?? 0) + got / seconds, (sum?.up ?? 0) + sent / seconds)
        }
        return sum
    }
    /// mark 是认网络用的记号，见 NetworkID
    static func read(_ only: String?) -> (network: Network, mark: UInt64)? {
        var r = probe_route(); guard probe_read_route(only, &r) else { return nil }
        var n = Network(); n.interface = text(r.interface).filled; n.address = text(r.address).filled; n.hardwareAddress = Trust.hardwareAddress(text(r.hardware_address)); n.router = text(r.router).filled
        n.kind = r.kind == 0x77 ? .wifi : r.kind == 0x65 ? .ethernet : .other; n.dns = [text(r.dns.0), text(r.dns.1), text(r.dns.2), text(r.dns.3)].filter { !$0.isEmpty }
        var w = probe_wifi(); guard n.kind == .wifi, probe_read_wifi(&w) else { return (n, r.mark) }
        var x = WiFi(); x.name = text(w.name).filled; x.channel = Int(w.channel)
        x.standard = w.generation > 3 ? "Wi‑Fi \(w.generation)" + (w.generation == 6 && w.band == 6 ? "E" : "") : nil; x.band = w.band.real.map { $0 == 2.4 ? "2.4 GHz" : "\(Int($0)) GHz" }
        // 刚连上时会给 0
        x.signal = w.signal < 0 ? w.signal : nil; x.noise = w.noise < 0 ? w.noise : nil; x.rate = Trust.positive(w.rate, below: 1e5)
        n.wifi = x; return (n, r.mark)
    }
}
extension String {
    /// 空的当没有
    var filled: String? { isEmpty ? nil : self }
}

// MARK: Probe 里要开、要关的几样

/// 从哪儿读。平时就是这台电脑，测试里换成写死的。Sampler 一直留着同一份：睡醒会换一个新的 Reader，disks 和 last 里记着的要接着用
struct Sources: Sendable {
    var battery: @Sendable () -> Battery? = { .read() }
    /// 走哪块网卡、地址是什么。给了名字就只看那一块
    var network: @Sendable (String?) -> (network: Network, mark: UInt64)? = { Network.read($0) }
    var ping: @Sendable (String) -> Double? = { probe_ping($0, 1).real }
    var address: @Sendable () async -> PublicIP.Found? = { await PublicIP.find() }
    /// 公网地址没查到，隔多少秒再试
    var retries = [60.0, 300, 900]
    let last = OSAllocatedUnfairLock<LastAddress?>(initialState: nil)
    /// 刚开起来、刚睡醒，多少秒里 Wi‑Fi 可能还在连回去
    var settle = 30.0
    var smc: @Sendable (Bool) -> SMC? = { SMC(unnamed: $0) }
    var report: @Sendable (probe_report_kind) -> Report? = { Report($0) }
    var disks = Disks()
    var processes: @Sendable () -> [probe_process]? = { many(4096) { probe_list_processes($0, $1) } }
    var listed: @Sendable (Int32) -> ProcReader.Listed? = { ProcReader.listed($0) }
    var ps: @Sendable () -> [probe_process_value]? = { many(4096) { probe_run_ps($0, $1) } }
}

/// 归类要记着的：上一遍的数、查过的名字。只在 sorting 上碰
private final class Sorter: @unchecked Sendable {
    var procs: ProcReader
    init(_ from: Sources) { procs = ProcReader(listed: from.listed) }
}

/// 第一次用到才开；开不了就是这台电脑没有，不再试
struct Lazy<T> {
    private var value: T?, isTried = false
    var isOpen: Bool { value != nil }
    mutating func callAsFunction(open make: @autoclosure () -> T?) -> T? { if !isTried { isTried = true; value = make() }; return value }
}

class Report {
    private let raw: OpaquePointer
    init?(_ kind: probe_report_kind) { guard let r = probe_report_open(kind) else { return nil }; raw = r }
    deinit { probe_report_close(raw) }
    func read() -> probe_report_values? { var v = probe_report_values(); return probe_report_read(raw, &v) ? v : nil }
}

final class Traffic {
    private let raw: OpaquePointer
    init?() { guard let r = probe_traffic_open() else { return nil }; raw = r }
    deinit { probe_traffic_close(raw) }
    typealias Took = (bytes: [Int32: Double], seconds: Double)
    /// 从上次读成到这次，每个进程收发的字节，和中间隔了多少秒。第一次没有
    func read() -> Took? {
        var seconds = 0.0; let all: [probe_traffic_user]? = many(1024) { probe_traffic_read(raw, $0, $1, &seconds) }
        return all.map { (Dictionary($0.map { ($0.pid, $0.bytes) }, uniquingKeysWith: +), seconds) }
    }
}

final class HID {
    private let raw: OpaquePointer
    init?() { guard let r = probe_hid_open() else { return nil }; raw = r }
    deinit { probe_hid_close(raw) }
    /// 只有代号，编号和名字写一样的，画面上就知道是“苹果没说是什么”。重名的后面加个数
    func sensors() -> [Sensor] {
        var seen: [String: Int] = [:]
        return (many(256) { probe_hid_read(raw, $0, $1) } ?? [probe_hid_sensor]()).map { s in
            let name = text(s.name), n = seen[name, default: 0] + 1; seen[name] = n; let id = n > 1 ? "\(name) \(n)" : name
            return Sensor(id: id, kind: .temperature, name: id, value: s.value)
        }
    }
}

class SMC {
    private let raw: OpaquePointer
    /// 名字是一直不变的，只换一次中文
    private var names: [UnsafePointer<CChar>: (order: Int, name: String)] = [:]
    init?(unnamed: Bool) { guard let r = probe_smc_open(unnamed) else { return nil }; raw = r }
    deinit { probe_smc_close(raw) }

    func value(_ id: String) -> Double { probe_smc_value(raw, id) }
    func sensors() -> [Sensor] {
        let all = (many(1024) { probe_smc_sensors(raw, $0, $1) } ?? [probe_sensor]()).map { s in
            let id = text(s.id), kind: Sensor.Kind = switch UInt8(bitPattern: s.kind) { case UInt8(ascii: "V"): .voltage; case UInt8(ascii: "I"): .current; case UInt8(ascii: "P"): .power; default: .temperature }
            guard let p = s.name else { return (order: Int.max, sensor: Sensor(id: id, kind: kind, name: id, value: s.value)) }
            let n = names[p] ?? SensorNames.chinese(String(cString: p)); names[p] = n
            return (order: n.order, sensor: Sensor(id: id, kind: kind, name: n.name, value: s.value))
        }
        return all.enumerated().sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }.map(\.element.sensor)
    }
    /// 左边的先。只有一个的不分左右
    func fans() -> [Fan] {
        let all = many(8) { probe_smc_fans(raw, $0, $1) } ?? [probe_fan]()
        let names = all.count == 2 ? ["左风扇", "右风扇"] : ["风扇"] // L
        return all.enumerated().map { i, f in
            var x = Fan(name: all.count > 2 ? "\(names[0]) \(i + 1)" : names[i], rpm: Trust.amount(f.rpm, below: 20000), max: Trust.positive(f.max, below: 20000))
            x.target = Trust.amount(f.target, below: 20000); x.min = Trust.amount(f.min, below: 20000); return x
        }
    }
}
