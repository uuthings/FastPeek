import Core
import Foundation

/// 定稿的示例数据：平时，一边编译一边导出视频，和快见底（没插电、磁盘和内存都快满了，看到了线的颜色）。数和 design/sample 里的一样，
/// 由 design/tools/export-fixture.mjs 导出。只给预览和测试用，不进软件。
public enum Fixture: String, CaseIterable, Sendable {
    case idle, busy, low

    @MainActor public func feed() -> Feed { let f = Feed(machine: Self.machine); f.load(snapshot, trail: trail, procs: procs, day: day); return f }

    /// 只读一次，之后不改
    nonisolated(unsafe) private static let root: [String: Any] = {
        let url = Bundle.module.url(forResource: "fixture", withExtension: "json")!
        return try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }()
    private var json: [String: Any] { Self.root[rawValue] as! [String: Any] }
    private func part(_ k: String) -> [String: Any] { json[k] as! [String: Any] }

    /// 稿子里的时刻从 12 月 21 日 0 点算起，单位是分钟
    public static func date(_ minutes: Double) -> Date {
        var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 21
        return Calendar.current.date(from: c)!.addingTimeInterval(minutes * 60)
    }
    public var now: Date { Self.date(json["now"] as! Double) }

    public static var machine: Machine {
        let j = root["machine"] as! [String: Any]; var m = Machine()
        m.model = j["model"] as! String; m.identifier = j["modelID"] as! String; m.chip = j["chip"] as! String
        m.efficiencyCores = j["eCores"] as! Int; m.performanceCores = j["pCores"] as! Int; m.gpuCores = j["gpuCores"] as! Int
        m.memory = (j["memory"] as! Double) * 1_073_741_824; m.system = "27.0"
        return m
    }

    public var snapshot: Snapshot {
        var s = Snapshot(); s.time = now
        let c = part("cpu"), g = part("gpu"), m = part("memory"), d = part("disk"), n = part("net"), b = part("battery"), x = part("sense")
        s.cpu.user = c.num("user"); s.cpu.system = c.num("system"); s.cpu.temperature = c.num("temperature"); s.cpu.efficiencyMHz = c.num("eMHz"); s.cpu.performanceMHz = c.num("pMHz")
        s.cpu.watts = c.num("watts"); s.cpu.load = c["load"] as! [Double]; s.cpu.bootTime = now.addingTimeInterval(-c.num("uptime")!); s.cpu.throttled = c["throttled"] as? Bool
        s.cpu.cores = (json["cores"] as! [[Any]]).enumerated().map { i, v in .init(kind: i < 4 ? .efficiency : .performance, use: v[0] as? Double, temperature: v[1] as? Double) }
        s.gpu.use = g.num("use"); s.gpu.renderer = g.num("renderer"); s.gpu.tiler = g.num("tiler"); s.gpu.temperature = g.num("temperature"); s.gpu.mhz = g.num("mhz"); s.gpu.maxMHz = g.num("maxMHz")
        s.gpu.watts = g.num("watts"); s.gpu.memory = g.num("memory"); s.gpu.framesPerSecond = g.num("fps"); s.ane.use = json["ane"] as? Double
        s.memory.total = Self.machine.memory; s.memory.use = m.num("use"); s.memory.app = m.num("app"); s.memory.wired = m.num("wired"); s.memory.compressed = m.num("compressed"); s.memory.cache = m.num("cache")
        s.memory.pressure = Memory.Pressure(rawValue: m["pressure"] as! Int); s.memory.swap = m.num("swap"); s.memory.speed = m.num("speed")
        s.disk.volumes = [.init(name: "Macintosh HD", path: "/", total: d.num("total")!, free: d.num("free")!, purgeable: d.num("purgeable")!)]; s.disk.volumes[0].fileSystem = "APFS"; s.disk.volumes[0].link = "Apple Fabric"
        s.disk.read = d.num("read"); s.disk.write = d.num("write"); s.disk.totalRead = 1.2e12; s.disk.totalWritten = 0.9e12
        var h = Disk.Health(); h.lifeUsed = 2; h.spare = 100; h.temperature = d.num("temperature"); h.written = 48.7e12; h.read = 61.3e12; h.powerOnHours = 1555; h.unsafeShutdowns = 9; h.errors = 0; s.disk.health = h
        s.network.down = n.num("down"); s.network.up = n.num("up"); s.network.ping = n.num("ping"); s.network.jitter = 2; s.network.loss = 0; s.network.isOnline = true; s.network.kind = .wifi; s.network.interface = "en0"
        s.network.address = "192.0.2.10"; s.network.router = "192.0.2.1"; s.network.dns = ["192.0.2.1"]; s.network.hardwareAddress = "00:00:5E:00:53:01"        // 文档专用的假地址
        var w = Network.WiFi(); w.standard = "Wi‑Fi 6"; w.band = "5 GHz"; w.channel = 36; w.signal = -58; w.noise = -93; w.rate = n.num("rate"); s.network.wifi = w
        let plugged = b["plugged"] as! Bool; var v = Battery(percent: b.num("percent")!, state: plugged ? .plugged : .unplugged, minutes: b.num("minutes"))
        v.health = b.num("health"); v.cycles = Int(b.num("cycles")!); v.temperature = b.num("temperature"); v.capacity = 7180; v.designCapacity = 8579; (v.volts, v.amps) = plugged ? (12.9, 0) : self == .low ? (11.1, -1.6) : (11.6, -7.7); v.adapterWatts = plugged ? 140 : nil; s.battery = v
        s.power.system = json["power"] as? Double; s.power.input = plugged ? s.power.system : 0
        s.fans = zip(["左风扇", "右风扇"], json["fans"] as! [Double]).map { var f = Fan(name: $0, rpm: $1, max: json["fanMax"] as? Double); f.min = 1350; f.target = $1; return f }
        s.sensors = [("TG0H", "GPU 散热片", "heatsink"), ("TaLP", "左风道", "airL"), ("TaRF", "右风道", "airR"), ("TW0P", "无线网卡", "wifi"), ("TH0x", "硬盘", "ssd"), ("TB1T", "电池 1", "batt1"), ("TB2T", "电池 2", "batt2"), ("Tg0f", "GPU 1", "gpu1"), ("Tg0j", "GPU 2", "gpu2")]
            .map { Sensor(id: $0, kind: .temperature, name: $1, value: x.num($2)) }
        return s
    }

    private static let keys: [(String, Metric)] = [("cpu", .cpu), ("sys", .cpuSystem), ("temp", .cpuTemperature), ("gpu", .gpu), ("gpuTemp", .gpuTemperature), ("mem", .memory), ("read", .diskRead), ("write", .diskWrite), ("net", .netDown), ("up", .netUp), ("power", .power), ("batt", .battery), ("disk", .disk)]
    public var trail: Trail {
        var t = Trail(); let m = part("minute"); for (k, x) in Self.keys { if let v = m[k] as? [Double] { t[x] = v } }
        for (i, v) in (json["coreMinute"] as! [[Double]]).enumerated() { t[.core(i)] = v }
        return t
    }
    public var day: Day {
        let start = json["start"] as! Double, all = part("days"); var d = Day(start: Self.date(start), end: now)
        for (k, x) in Self.keys { if let v = all[k] as? [Any] { d.curves[x] = v.enumerated().map { Sample(time: Self.date(start + Double($0)), value: $1 as? Double) } } }
        d.downloaded = (d.curves[.netDown] ?? []).reduce(0) { $0 + ($1.value ?? 0) * 60 }; d.uploaded = d.downloaded * 0.06
        let watts = (d.curves[.power] ?? []).compactMap(\.value); d.energy = watts.reduce(0, +) / 60; d.energySeconds = Double(watts.count) * 60
        return d
    }
    public var procs: Procs {
        var p = Procs(); p.time = now; p.count = 743
        p.all = (json["procs"] as! [[String: Any]]).enumerated().map { i, j in
            var x = Proc(id: Int32(500 + i), name: j["name"] as! String); x.cpu = j.num("cpu"); x.gpu = j.num("gpu"); x.memory = j.num("memory"); x.read = j.num("read"); x.write = j.num("write"); x.net = j.num("net"); x.watts = j.num("watts")
            x.isSystem = j["system"] as! Bool; x.path = Self.paths[x.name]; x.started = now.addingTimeInterval(-3600 * Double(3 + i * 20)); return x
        }
        return p
    }
    private static let paths = ["Safari": "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app", "Music": "/System/Applications/Music.app", "Finder": "/System/Library/CoreServices/Finder.app", "Mail": "/System/Applications/Mail.app", "Photos": "/System/Applications/Photos.app", "Notes": "/System/Applications/Notes.app", "Calendar": "/System/Applications/Calendar.app", "Xcode": "/Applications/Xcode.app"]
}

private extension [String: Any] { func num(_ k: String) -> Double? { self[k] as? Double } }
