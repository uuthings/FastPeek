import Core
import Detail
import Fixture
import Foundation

// 示例数据里没有、细项又要写的，先在这里写死。数都在 docs/03 记过的范围里，地址用文档专用的假地址。

/// 外接盘的已用寿命和温度
private func health(_ life: Double?, _ heat: Double) -> Disk.Health { var h = Disk.Health(); h.lifeUsed = life; h.temperature = heat; return h }

/// 换一种情况再画。什么都不写就是开发机的样子
func load(_ feed: Feed, _ x: Fixture, _ kind: String) {
    var s = feed.now, day = feed.day, trail = feed.trail, procs = feed.procs; let busy = x == .busy
    s.sensors = sensors(s, busy); s.ane.read = busy ? 2.4e9 : 0; s.ane.write = busy ? 6.2e9 : 0
    s.disk.volumes[0].model = "APPLE SSD AP1024Z"
    // 稿子里只有读写加起来的、和下载的一整天，照干重活时的比例分开
    for (m, whole, k) in [(Metric.diskRead, Metric.disk, 0.66), (.diskWrite, .disk, 0.34), (.netUp, .netDown, 0.06)] where day.curves[m] == nil { day.curves[m] = day.curves[whole]?.map { Sample(time: $0.time, value: $0.value.map { $0 * k }) } }
    s.accessories = [Accessory(id: "a", name: "妙控键盘", percent: 76), Accessory(id: "b", name: "妙控板", percent: x == .low ? 11 : 31)]
    if x == .low {
        s.network.jitter = 3
        for (id, v) in [("PSTR", 18.0), ("PDTR", 0), ("PPBR", 18), ("VD0R", 0), ("ID0R", 0)] { if let i = s.sensors.firstIndex(where: { $0.id == id }) { s.sensors[i].value = v } }
    }
    func cores(_ e: Int, _ p: Int, _ u: Int = 0) {
        let old = s.cpu.cores; feed.machine.efficiencyCores = e; feed.machine.performanceCores = p; feed.machine.superCores = u
        s.cpu.cores = (0..<e).map { CPU.Core(kind: .efficiency, use: old[$0 % 4].use, temperature: old[$0 % 4].temperature) } + (0..<p).map { CPU.Core(kind: .performance, use: old[4 + $0 % 8].use, temperature: old[4 + $0 % 8].temperature) } + (0..<u).map { CPU.Core(kind: .superb, use: old[4 + $0 % 8].use, temperature: old[4 + $0 % 8].temperature) }
    }
    switch kind {
    case "2e6p": cores(2, 6)
    case "2e8p": cores(2, 8)
    case "8core": cores(4, 4)
    case "10core": cores(6, 4)
    case "16core": cores(4, 12)
    case "24core": cores(8, 16)
    case "super": cores(0, 12, 6); s.cpu.superMHz = 4400
    case "nofan": s.fans = []; s.sensors.removeAll { $0.name.contains("风道") }
    case "nobattery": feed.machine.hasBattery = false; s.battery = nil; s.sensors.removeAll { $0.name.contains("电池") }
    case "external":
        var a = Disk.Volume(name: "移动硬盘", path: "/Volumes/示例一", total: 2e12, free: 1.24e12, isInternal: false, isEjectable: true); a.fileSystem = "exFAT"; a.link = "USB"; a.model = "Portable SSD"; a.read = 412e6; a.write = 0
        var b = Disk.Volume(name: "2019 到 2026 年全部照片和视频的备份", path: "/Volumes/示例二", total: 8e12, free: 0.31e12, isInternal: false, isEjectable: true); b.fileSystem = "APFS（加密，区分大小写）"; b.link = "Thunderbolt"; b.model = "一个名字特别特别长的硬盘盒型号"; b.read = 2.8e9; b.write = 1.9e9
        a.health = health(3, 41); s.disk.volumes += [a, b]      // 第二块读不到健康
    case "worn":        // 外接盘的健康：快写坏了的，和只读得到温度的
        var a = Disk.Volume(name: "剪片子的盘", path: "/Volumes/示例一", total: 4e12, free: 0.2e12, isInternal: false, isEjectable: true); a.fileSystem = "APFS（加密，区分大小写）"; a.link = "Thunderbolt"; a.model = "一个名字特别特别长的雷雳硬盘盒型号，长到这一行都写不下"; a.read = 2.8e9; a.write = 1.1e9
        var b = Disk.Volume(name: "备份", path: "/Volumes/示例二", total: 1e12, free: 0.6e12, isInternal: false, isEjectable: true); b.fileSystem = "exFAT"; b.link = "USB"; b.read = 0; b.write = 0
        a.health = health(94, 63); b.health = health(nil, 38); s.disk.volumes += [a, b]
    case "none":        // 一样都读不到
        s = Snapshot(); s.time = x.now; s.memory.total = 32 * 1_073_741_824; trail = Trail(); day = Day(start: x.now, end: x.now); procs = Procs()
    case "fresh":       // 刚装好，今天只记了四分钟
        day = Day(start: x.now.addingTimeInterval(-240), end: x.now); day.downloaded = 3.2e6; day.uploaded = 0.4e6
        for (m, v) in [(Metric.cpu, s.cpu.use), (.cpuTemperature, s.cpu.temperature), (.gpu, s.gpu.use), (.memory, s.memory.use), (.battery, s.battery?.percent), (.power, s.power.system)] { day.curves[m] = (0..<4).map { Sample(time: day.start.addingTimeInterval(Double($0) * 60), value: v.map { $0 - 2 }) } }
    case "empty":       // 刚装好，一分钟都没记
        day = Day(start: x.now, end: x.now)
    case "night":       // 通宵没关，今天从昨天 21:05 算起
        let back = -41_220.0; s.time += back; day.start += back; day.end += back; day.curves = day.curves.mapValues { $0.map { Sample(time: $0.time + back, value: $0.value) } }
    case "offline": s.network.isOnline = false; s.network.ping = nil; s.network.jitter = nil; s.network.loss = 100; s.network.down = 0; s.network.up = 0
    case "ethernet": s.network.kind = .ethernet; s.network.interface = "en7"; s.network.wifi = nil
    case "granted": s.network.wifi?.name = "家里的无线网"; s.network.routerPing = 2; s.network.publicAddress = "203.0.113.58"; s.network.country = "CN"; s.network.dns = ["192.0.2.1", "2001:db8:85a3::8a2e:370:7334"]
    case "big":         // 数特别大、名字特别长
        s.cpu.load = [148.3, 96.2, 51.7]; s.cpu.bootTime = x.now.addingTimeInterval(-86400 * 213); s.memory.swap = 48e9; s.memory.speed = 398e9; s.network.down = 1.23e9; s.network.up = 987e6; s.network.wifi?.rate = 9608; s.network.ping = 1840; s.disk.health?.written = 1823e12; s.disk.health?.powerOnHours = 61320; s.disk.volumes[0].total = 7995e9
        s.battery?.cycles = 1312; s.battery?.minutes = 1093; s.battery?.state = .charging; s.accessories[0].name = "一个名字特别特别特别长的键盘"; day.downloaded = 1.4e12
        procs.all[0].name = "一个名字特别特别特别特别长的软件"
    // 夏令时开始、结束那天，配着 TZ=America/New_York 用
    case "spring": s.time = Date(timeIntervalSince1970: 1_805_054_400)
    case "autumn": s.time = Date(timeIntervalSince1970: 1_793_566_800)
    case "leap": s.time = Date(timeIntervalSince1970: 1_753_436_520)       // 闰六月初一
    default: break
    }
    feed.load(s, trail: trail, procs: procs, day: day)
}

/// 设置里关掉的几类，采集就不给它们的数了，清掉的和 Core 里的 Reader 一样
func turnOff(_ feed: Feed, _ off: Set<Topic>) {
    var s = feed.now
    for t in off {
        switch t {
        case .cpu: let heat = s.cpu.temperature; s.cpu = CPU(); s.cpu.temperature = heat
        case .gpu: let heat = s.gpu.temperature; s.gpu = GPU(); s.ane = ANE(); s.gpu.temperature = heat
        case .memory: let all = s.memory.total; s.memory = Memory(); s.memory.total = all
        case .disk: s.disk = Disk()
        case .network: s.network = Network()
        case .battery: s.battery = nil; s.accessories = []; s.power = Power()
        case .temperature: s.sensors = []; s.fans = []; s.cpu.temperature = nil; s.gpu.temperature = nil
        }
    }
    feed.load(s, trail: feed.trail, procs: feed.procs, day: feed.day)
}

/// 时钟那张的设置。不写就是定稿里的几个城市。home 是主时区定在哪，城市名或者时区的名字
func cities(_ kind: String, _ home: String?) -> Settings {
    var s = Settings(); s.hours = .h24; s.homeCity = home.flatMap { $0.contains("/") ? City($0) : WorldClock.find($0).first }; s.cities = [City("Asia/Shanghai", name: "北京"), City("Asia/Tokyo"), City("Europe/London"), City("America/New_York")]
    switch kind {
    case "nocity": s.cities = []
    case "trip": s.cities.removeFirst()          // 没加过北京，和定稿里的几个城市一样
    case "h12": s.hours = .h12; s.clockSeconds = true
    case "plain": s.lunar = false; s.weekNumbers = false
    case "leap": s.lunar = true         // 英文界面平时不写农历，也打开看
    case "far":         // 差半小时、45 分、整整一天的
        s.cities = ["Asia/Kolkata", "Asia/Kathmandu", "Australia/Lord_Howe", "Pacific/Kiritimati", "Pacific/Honolulu", "Asia/Singapore"].map { City($0) }
    case "long":        // 名字特别长
        s.hours = .h12; s.cities = [City("America/Argentina/Buenos_Aires", era: .islamic), City("America/Los_Angeles", name: "拉斯维加斯"), City("Europe/Berlin", name: "一个自己起的特别特别长的名字", era: .japanese)]
    case "eras": s.cities = zip(["Asia/Shanghai", "Asia/Hong_Kong", "Asia/Riyadh", "Asia/Jerusalem", "Asia/Bangkok", "Asia/Tokyo"], City.Era.allCases).map { City($0, era: $1) }
    default: break
    }
    return s
}

func help(_ x: Fixture, _ kind: String) -> DetailHelp {
    var h = DetailHelp(); let now = x.now
    h.findAddress = { try? await Task.sleep(for: .seconds(1)); return ("203.0.113.58", "CN") }
    h.ask = { _ in }
    h.traffic = { .init(since: Fixture.date(-20 * 1440), down: 84.2e9, up: 5.1e9) }
    h.outages = { kind == "offline" ? [.init(start: now.addingTimeInterval(-95), end: nil), .init(start: now.addingTimeInterval(-7200), end: now.addingTimeInterval(-7020)), .init(start: now.addingTimeInterval(-17000), end: now.addingTimeInterval(-16960))] : [] }
    if x == .low { h.outages = { [(-2, nil), (-130, 12.0), (-275, 0.7), (-457, 3), (-510, 1)].map { a, n in .init(start: now.addingTimeInterval(a * 60), end: n.map { now.addingTimeInterval((a + $0) * 60) }) } } }
    // 今天三次干重活时，各样最高到过多少
    let most: [String: Double] = ["Tp01": 104, "Tp05": 103, "Tp1h": 92, "Tg0f": 88, "TaLP": 52, "TaRF": 54, "TB1T": 36, "VD0R": 28.1, "ID0R": 5.1, "PSTR": 93, "PDTR": 128, "PPBR": 90, "PU2R": 15]
    h.highs = { ids in Dictionary(uniqueKeysWithValues: ids.compactMap { m in most[m.rawValue].map { (m, $0) } }) }
    if kind == "percent" { h.fanPercent = true; h.rows = 15 }
    if kind == "bare" { h = DetailHelp() }
    h.copy = { _ in }       // 出图时点“复制”，别动这台电脑的剪贴板
    return h
}

/// 开发机的 32 个传感器，编号和见过的范围在 docs/03
private func sensors(_ s: Snapshot, _ busy: Bool) -> [Sensor] {
    func t(_ id: String, _ name: String, _ v: Double?) -> Sensor { Sensor(id: id, kind: .temperature, name: name, value: v) }
    let cores = s.cpu.cores.map(\.temperature)
    var out = zip(["Tp1h", "Tp1t", "Tp1p", "Tp1l"], 0...).map { t($0, "能效核 \($1 + 1)", cores[$1]) } + zip(["Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j"], 0...).map { t($0, "性能核 \($1 + 1)", cores[4 + $1]) }
    out += ["Tg0f", "Tg0j", "TG0H", "TaLP", "TaRF", "TW0P", "TH0x", "TB1T", "TB2T"].compactMap { id in s.sensors.first { $0.id == id } }
    out += [("VD0R", "电源输入", busy ? 0.0 : 27.8), ("VP0R", "12V 供电", 12.5)].map { Sensor(id: $0, kind: .voltage, name: $1, value: $2) }
    out += [("ID0R", "电源输入", busy ? 0.0 : 1.4), ("IDBR", "屏幕背光", 0.1), ("IU1R", "左雷雳口", 0.2), ("IU2R", "右雷雳口", 1.1)].map { Sensor(id: $0, kind: .current, name: $1, value: $2) }
    out += [("PSTR", "整机", s.power.system ?? 0), ("PDTR", "电源输入", s.power.input ?? 0), ("PPBR", "电池", busy ? 90 : 0.3), ("PU1R", "左雷雳口", 2.5), ("PU2R", "右雷雳口", 14)].map { Sensor(id: $0, kind: .power, name: $1, value: $2) }
    return out
}
