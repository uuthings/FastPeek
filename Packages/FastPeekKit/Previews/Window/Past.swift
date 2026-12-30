import Core
import Fixture
import Foundation
import JavaScriptCore
import SQLite3

/// 示例的历史和这一刻的读数：跑定稿的 past.js，把它能点出曲线的 69 样一笔笔记进一个真的历史库，画面和定稿比的就是同一份数，也顺带验证了库。
/// 头一次要算一阵，存在临时目录里，之后直接用。past.js 改过以后把那几个 fastpeek-past 开头的文件挪走，会重造。
enum Past {
    /// 哪种时候。快见底那一回示例数据里没有，这里照稿子补
    enum State: String { case idle, busy, low; var clock: Date { self == .busy ? Fixture.busy.now : Fixture.idle.now } }
    /// 记了多久：一年、断断续续三天、刚装好二十几分钟、一条都没有
    enum Record: String { case year, days, new, none }

    /// 稿子里的叫法和这里的编号。每个核先排能效核，和系统给的一样
    private static let slow = ["Tp1h", "Tp1t", "Tp1p", "Tp1l"], fast = ["Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j"]
    private static let sensors: [(key: String, id: String, kind: Sensor.Kind, name: String)] = (slow + fast).enumerated().map { ("heat\($0)", $1, .temperature, $0 < 4 ? "能效核 \($0 + 1)" : "性能核 \($0 - 3)") } + [
        ("gpu1", "Tg0f", .temperature, "GPU 1"), ("gpu2", "Tg0j", .temperature, "GPU 2"), ("sinkTemp", "TG0H", .temperature, "GPU 散热片"), ("airL", "TaLP", .temperature, "左风道"), ("airR", "TaRF", .temperature, "右风道"),
        ("wifiTemp", "TW0P", .temperature, "无线网卡"), ("ssdTemp", "TH0x", .temperature, "硬盘"), ("battTemp", "TB1T", .temperature, "电池 1"), ("battTemp2", "TB2T", .temperature, "电池 2"),
        ("inV", "VD0R", .voltage, "电源输入"), ("v12", "VP0R", .voltage, "12V 供电"), ("inA", "ID0R", .current, "电源输入"), ("light", "IDBR", .current, "屏幕背光"), ("leftA", "IU1R", .current, "左雷雳口"), ("rightA", "IU2R", .current, "右雷雳口"),
        ("power", "PSTR", .power, "整机"), ("inW", "PDTR", .power, "电源输入"), ("cellW", "PPBR", .power, "电池"), ("leftW", "PU1R", .power, "左雷雳口"), ("rightW", "PU2R", .power, "右雷雳口"),
    ]
    private static let keys: [String] = ["temp", "cpu", "gpu", "mem", "power", "net", "disk", "batt", "sys", "eHz", "pHz", "cpuW", "gHz", "gpuW", "ane", "read", "write", "loss", "memSpeed", "diskFree", "up", "ping", "swap", "fan", "fan2", "gpuTemp"]
        + (0..<12).map { "core\($0)" } + sensors.map(\.key).filter { $0 != "power" }
    /// 把一分钟的 69 个数填进读数里。稿子里网速是 KB/s，读写是 MB/s
    private static func fill(_ s: inout Snapshot, _ v: [String: Double]) {
        s.cpu.temperature = v["temp"]; s.cpu.system = v["sys"]; s.cpu.user = v["cpu"].map { max(0, $0 - (v["sys"] ?? 0)) }; s.cpu.watts = v["cpuW"]; s.cpu.efficiencyMHz = v["eHz"].map { $0 * 1000 }; s.cpu.performanceMHz = v["pHz"].map { $0 * 1000 }
        s.cpu.cores = (0..<12).map { CPU.Core(kind: $0 < 4 ? .efficiency : .performance, use: v["core\($0)"], temperature: v["heat\($0)"]) }
        s.gpu.use = v["gpu"]; s.gpu.temperature = v["gpuTemp"]; s.gpu.mhz = v["gHz"]; s.gpu.watts = v["gpuW"]; s.ane.use = v["ane"]
        s.memory.use = v["mem"]; s.memory.swap = v["swap"].map { $0 * 1_073_741_824 }; s.memory.speed = v["memSpeed"].map { $0 * 1e9 }
        s.power.system = v["power"]; s.power.input = v["inW"]; s.network.down = v["net"].map { $0 * 1e3 }; s.network.up = v["up"].map { $0 * 1e3 }; s.network.ping = v["ping"]; s.network.loss = v["loss"]
        // 读写一共按一分钟里的平均算，这里就按读和写怎么分的
        let both = (v["read"] ?? 0) + (v["write"] ?? 0), k = both > 0 ? (v["disk"] ?? both) / both : 1; s.disk.read = v["read"].map { $0 * k * 1e6 }; s.disk.write = v["write"].map { $0 * k * 1e6 }
        if let g = v["diskFree"], !s.disk.volumes.isEmpty { s.disk.volumes[0].free = g * 1e9 }
        if let p = v["batt"] { var b = s.battery ?? Battery(percent: p, state: .unplugged, minutes: nil); b.percent = p; s.battery = b }
        s.fans = ["左风扇", "右风扇"].enumerated().map { var f = Fan(name: $1, rpm: v[$0 == 0 ? "fan" : "fan2"], max: 5349); f.min = 1350; return f }
        s.sensors = sensors.map { x in Sensor(id: x.id, kind: x.kind, name: x.name, value: v[x.key]) }
    }

    /// 这一刻的读数：示例数据，再照稿子补上它没有的
    static func now(_ st: State, _ base: Snapshot) -> Snapshot {
        let js = script(st, .year), state = js.evaluateScript("FP.state['\(st.rawValue)']")!, num = { (path: String) in js.evaluateScript("parseFloat(FP.state['\(st.rawValue)'].\(path))")!.toDouble() }
        var s = base; s.time = st.clock; let v = js.evaluateScript("row(FP.now['\(st.rawValue)'])")!.toArray()!
        fill(&s, Dictionary(uniqueKeysWithValues: zip(keys, v).compactMap { k, x in (x as? Double).map { (k, $0) } })); s.cpu.user = num("cpu.user"); s.cpu.system = num("cpu.sys")
        // 闲着的核读不到温度
        let cores = state.objectForKeyedSubscript("cores")!.toArray() as! [[Any]]; for i in cores.indices where !(cores[i][1] is Double) { s.cpu.cores[i].temperature = nil; s.sensors[i].value = nil }
        s.gpu.renderer = num("gpu.render"); s.gpu.tiler = num("gpu.tiler"); s.gpu.framesPerSecond = num("gpu.fps"); s.gpu.memory = num("gpu.vram") * 1_073_741_824; s.cpu.throttled = st == .busy
        s.memory.app = num("mem.app") * 1_073_741_824; s.memory.wired = num("mem.wired") * 1_073_741_824; s.memory.compressed = num("mem.compressed") * 1_073_741_824; s.memory.cache = num("mem.cache") * 1_073_741_824
        s.memory.pressure = st == .idle ? .normal : st == .busy ? .warn : .critical; s.cpu.load = (state.objectForKeyedSubscript("cpu")!.objectForKeyedSubscript("load")!.toArray() as! [String]).compactMap(Double.init)
        s.ane.read = st == .busy ? 2.4e9 : 0; s.ane.write = st == .busy ? 6.2e9 : 0; s.disk.volumes[0].purgeable = num("disk.purgeable") * 1e9; s.disk.volumes[0].model = "APPLE SSD AP1024Z"
        // 刚才那一秒的读写，不是一分钟的平均
        let io: (Double, Double) = switch st { case .idle: (0.3, 1.1); case .busy: (1800, 920); case .low: (40, 62) }; s.disk.read = io.0 * 1e6; s.disk.write = io.1 * 1e6
        s.network.jitter = st == .idle ? 2 : st == .busy ? 6 : 3; s.network.loss = 0; s.network.address = "192.0.2.24"; s.accessories = [Accessory(id: "a", name: "妙控键盘", percent: 76), Accessory(id: "b", name: "妙控板", percent: st == .low ? 11 : 31)]
        s.battery?.state = st == .idle ? .plugged : .unplugged; s.battery?.minutes = st == .low ? 40 : st == .busy ? 35 : nil; s.battery?.adapterWatts = st == .idle ? 140 : nil; s.battery?.volts = st == .idle ? 12.9 : st == .busy ? 11.6 : 11.1; s.battery?.amps = st == .idle ? 0 : st == .busy ? -7.8 : -1.6
        s.battery?.health = 84; s.battery?.temperature = num("batt.temp")
        func disk(_ name: String, _ total: Double, _ free: Double, _ system: String, _ link: String, _ model: String?, _ life: Double?, _ heat: Double, _ io: (Double, Double)) -> Disk.Volume {
            var d = Disk.Volume(name: name, path: "/Volumes/\(name)", total: total, free: free, isInternal: false, isEjectable: true), h = Disk.Health(); h.lifeUsed = life; h.temperature = heat; d.fileSystem = system; d.link = link; d.model = model; d.health = h; d.write = io.0; d.read = io.1; return d
        }
        if st == .idle { s.disk.volumes += [disk("移动硬盘", 2e12, 1.24e12, "exFAT", "USB", "Portable SSD", 3, 41, (0, 0))] }
        if st == .busy { s.disk.volumes += [disk("剪片子的盘", 4e12, 0.2e12, "APFS", "Thunderbolt", "一个名字特别长的硬盘盒型号", 94, 63, (610e6, 1.5e9)), disk("2019 到 2026 年全部照片和视频的备份", 8e12, 5.1e12, "exFAT", "USB", nil, nil, 38, (0, 0))] }
        return s
    }
    static func outages(_ st: State) -> [(from: Date, secs: Double?)] {
        func at(_ h: Double, _ m: Double, _ secs: Double?) -> (Date, Double?) { (Fixture.date(1440 + h * 60 + m), secs) }
        return switch st { case .idle: []; case .busy: [at(10, 5, 180), at(8, 41, 40)]; case .low: [at(17, 40, nil), at(15, 32, 720), at(13, 7, 40), at(10, 5, 180), at(9, 12, 60)] }
    }

    static func history(_ st: State, _ rec: Record) -> History {
        let path = FileManager.default.temporaryDirectory.appending(path: "fastpeek-past-\(st.rawValue)-\(rec.rawValue).sqlite").path
        guard rec != .none, access(path, F_OK) != 0 else { return History(path: path, readOnly: true) }
        // 没有才造。几个预览可能同时头一次跑，各造各的，先造好的算数
        let part = path + ".\(getpid())"; make(st, rec, part); _ = renamex_np(part, path, UInt32(RENAME_EXCL)); for x in ["", "-wal", "-shm"] { unlink(part + x) }
        return History(path: path, readOnly: true)
    }

    private static func script(_ st: State, _ rec: Record) -> JSContext {
        let js = JSContext()!, design = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../design").standardized
        js.exceptionHandler = { _, e in fatalError("past.js：\(e?.toString() ?? "")") }; js.evaluateScript("var window = this, console = { log() {} }, S = { st: '\(st.rawValue)', rec: '\(rec.rawValue)' }")
        for name in ["sample/data.js", "sample/past.js"] { js.evaluateScript(try! String(contentsOf: design.appending(path: name), encoding: .utf8)) }
        js.evaluateScript("FP.mode = S.st; window.keys = \(keys); window.row = (t) => keys.map((k) => FP.past.val(k, t) ?? null); window.names = [];"); return js
    }
    /// 昨天到现在一分钟一笔，更早的五分钟一笔，再加上每天、每周最高的那几分钟：定稿也是这么算的，两边的平均、最高才对得上
    private static func make(_ st: State, _ rec: Record, _ path: String) {
        let js = script(st, rec), width = keys.count + 36
        let times = js.evaluateScript("""
            (() => {
              const now = FP.now[S.st], all = new Set(), have = (t) => FP.past.val('cpu', t) != null;
              for (let t = now - 365 * 1440; t < 0; t += 5) if (have(t)) all.add(t);
              for (let t = 0; t <= now; t++) if (have(t)) all.add(t);
              for (const k of keys.slice(0, 8)) for (const r of ['d7', 'd30', 'y1']) { const c = FP.past.calc(S.st, k, r); for (const p of [...c.tops, ...(c.bars ?? [])]) if (p.t != null) all.add(p.t); }
              return new Float64Array([...all].sort((a, b) => a - b));
            })()
            """)!
        let some = js.evaluateScript("""
            (list) => {
              const ranks = ['watt', 'cpu', 'gpu', 'mem', 'net', 'io'], w = \(width), out = new Float64Array(list.length * w).fill(NaN), id = (s) => { let i = names.indexOf(s); if (i < 0) i = names.push(s) - 1; return i; };
              for (let i = 0; i < list.length; i++) {
                keys.forEach((k, j) => { const v = FP.past.val(k, list[i]); if (v != null) out[i * w + j] = v; });
                ranks.forEach((r, j) => FP.past.who(r, list[i]).forEach(([name, v], k) => { out[i * w + keys.length + j * 6 + k * 2] = id(name); out[i * w + keys.length + 1 + j * 6 + k * 2] = v; }));
              }
              return out;
            }
            """)!
        func doubles(_ v: JSValue) -> UnsafeBufferPointer<Double> { let c = js.jsGlobalContextRef; return UnsafeBufferPointer(start: JSObjectGetTypedArrayBytesPtr(c, v.jsValueRef, nil)!.assumingMemoryBound(to: Double.self), count: JSObjectGetTypedArrayLength(c, v.jsValueRef, nil)) }
        let all = Array(doubles(times)), out = doubles(some.call(withArguments: [times])!), names = js.objectForKeyedSubscript("names")!.toArray() as! [String], paths = Dictionary([Fixture.idle, .busy].flatMap { $0.feed().procs.all }.map { ($0.name, $0.path) }) { a, _ in a }
        let h = History(path: path, readOnly: false), base = Fixture.idle.snapshot
        for (i, t) in all.enumerated() {
            let row = out.baseAddress! + i * width; var s = Snapshot(); s.time = Fixture.date(t); s.memory.total = base.memory.total; s.disk.volumes = base.disk.volumes
            fill(&s, Dictionary(uniqueKeysWithValues: keys.enumerated().compactMap { row[$0].isNaN ? nil : ($1, row[$0]) })); h.add(s)
            var procs: [Int: Proc] = [:]
            for (j, r) in Rank.allCases.enumerated() {
                for k in 0..<3 where !row[keys.count + j * 6 + k * 2].isNaN {
                    let n = Int(row[keys.count + j * 6 + k * 2]), x = row[keys.count + 1 + j * 6 + k * 2]; var p = procs[n] ?? Proc(id: Int32(n + 1), name: names[n]); p.path = paths[names[n]] ?? nil
                    switch r { case .power: p.watts = x; case .cpu: p.cpu = x; case .gpu: p.gpu = x; case .memory: p.memory = x * 1_073_741_824; case .net: p.net = x * 1e3; case .io: p.read = x * 1e6; p.write = 0 }
                    procs[n] = p
                }
            }
            var list = Procs(); list.all = Array(procs.values); h.add(list)
        }
        h.flush()
        // 一分钟只喂了一次，库里就只记了一秒，补成一分钟；五分钟一笔的，过线的时间算五分钟。改完收成单独一个文件，好改名
        let day = Int(Fixture.date(0).timeIntervalSince1970 / 60); var db: OpaquePointer?; sqlite3_open(path, &db); sqlite3_busy_timeout(db, 5000)
        sqlite3_exec(db, "UPDATE minute SET secs = secs * 60, hot = hot * CASE WHEN t < \(day) THEN 300 ELSE 60 END; UPDATE hour SET secs = secs * 60, hot = hot * CASE WHEN t < \(day / 60) THEN 300 ELSE 60 END; PRAGMA journal_mode=DELETE", nil, nil, nil); sqlite3_close(db)
    }
}
