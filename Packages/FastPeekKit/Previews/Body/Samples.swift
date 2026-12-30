import AppKit
import BodyPage
import Core
import Fixture
import Kit

extension NSView {
    /// 和读屏软件一样，照名字找到能按的那一块
    func named(_ name: String) -> Press? {
        for v in subviews { if let p = v as? Press, p.accessibilityLabel() == name { return p }; if let p = v.named(name) { return p } }
        return nil
    }
}

/// 示例数据里没有、机身页又要用到的：各个传感器今天的曲线、别的机型
@MainActor enum Samples {
    /// past 是一份造好的历史库，今天的曲线从那里读，和定稿的一模一样
    static func fill(_ feed: Feed, _ f: Fixture, mac: String?, lost: Bool, past: String?) {
        var s = f.snapshot, m = Fixture.machine
        switch mac {
        case "air": change(&m, &s, "MacBook Air 13", "Mac15,12", "M3", e: 4, p: 4, gpu: 10, fans: 0)
        case "mini": change(&m, &s, "Mac mini", "Mac16,11", "M4 Pro", e: 4, p: 10, gpu: 20, fans: 1, battery: false)
        case "studio": change(&m, &s, "Mac Studio", "Mac15,14", "M3 Ultra", e: 8, p: 24, gpu: 80, fans: 2, battery: false)
        case "max": change(&m, &s, "MacBook Pro 14", "Mac17,9", "M5 Max", e: 0, p: 12, su: 6, gpu: 40, fans: 2)
        default: break
        }
        if lost { let all = s.sensors; cool(&s); s.sensors = all.map { Sensor(id: $0.id, kind: $0.kind, name: $0.name, value: nil) }; s.disk.health = nil; s.memory.pressure = nil; s.fans = s.fans.map { Fan(name: $0.name, rpm: nil, max: nil) } }
        let today = past.map { History(path: $0, readOnly: true).today(BodyPane.curves, now: s.time) }; feed.machine = m; feed.load(s, trail: f.trail, procs: Procs(), day: today ?? day(f, s, empty: lost))
    }

    private static func change(_ m: inout Machine, _ s: inout Snapshot, _ model: String, _ id: String, _ chip: String, e: Int, p: Int, su: Int = 0, gpu: Int, fans: Int, battery: Bool = true) {
        m.model = model; m.identifier = id; m.chip = chip; m.efficiencyCores = e; m.performanceCores = p; m.superCores = su; m.gpuCores = gpu
        let slow = s.cpu.cores.filter { $0.kind == .efficiency }, fast = s.cpu.cores.filter { $0.kind == .performance }
        s.cpu.cores = (0..<e).map { slow[$0 % slow.count] } + (0..<p).map { fast[$0 % fast.count] } + (0..<su).map { var c = fast[($0 + 2) % fast.count]; c.kind = .superb; return c }
        s.fans = Array(s.fans.prefix(fans)); if !battery { m.hasBattery = false; s.battery = nil }
        // 别的机型不一定有散热片和右风道的编号
        s.sensors.removeAll { $0.id == "TG0H" || (fans == 0 && $0.id.hasPrefix("Ta")) || (!battery && $0.id.hasPrefix("TB")) }
    }

    /// 示例数据里只有 CPU 有全天的温度。别的零件照定稿的办法补：比 CPU 慢半拍，平时和干重活那两刻正好是给的数
    private static func day(_ f: Fixture, _ s: Snapshot, empty: Bool) -> Day {
        var d = f.day; if empty { d.curves = [:]; return d }
        let whole = Fixture.idle.day.curves[.cpuTemperature] ?? [], n = d.curves[.cpuTemperature]?.count ?? 0; var x = whole.first?.value ?? 0, late: [Double] = []
        for v in whole { x += ((v.value ?? x) - x) * 0.07; late.append(x) }
        let calm = Fixture.idle.snapshot, hard = Fixture.busy.snapshot, end = late[late.count - 1], peak = late[Fixture.busy.day.curves[.cpuTemperature]!.count - 1]
        for m in ["TH0x", "TW0P", "TB1T", "TB2T", "TaLP", "TaRF", "TG0H"].map({ Metric($0) }) + [.gpuTemperature] {
            guard let a = calm[m], let b = hard[m], s[m] != nil else { continue }
            d.curves[m] = (0..<n).map { Sample(time: whole[$0].time, value: a + (b - a) * (late[$0] - end) / (peak - end)) }
        }
        return d
    }

    /// 温度都没有了
    static func cool(_ s: inout Snapshot) { s.sensors = []; for i in s.cpu.cores.indices { s.cpu.cores[i].temperature = nil }; s.cpu.temperature = nil; s.gpu.temperature = nil; s.battery?.temperature = nil }

    /// “cpu=101,gpu=79,TW0P=64”：别的写传感器的编号。换 CPU 的，每个核跟着升降
    static func heat(_ s: inout Snapshot, _ list: String) {
        for one in list.split(separator: ",") {
            let a = one.split(separator: "="); guard a.count == 2, let v = Double(a[1]) else { continue }
            switch a[0] { case "cpu": for i in s.cpu.cores.indices { s.cpu.cores[i].temperature = s.cpu.cores[i].temperature.map { $0 + v - (s.cpu.temperature ?? v) } }; s.cpu.temperature = v; case "gpu": s.gpu.temperature = v; default: for i in s.sensors.indices where s.sensors[i].id == a[0] { s.sensors[i].value = v } }
        }
    }

    /// 让每个数都动一点，像真的在用
    static func shake(_ s: Snapshot) -> Snapshot {
        var s = s; func near(_ v: Double, _ by: Double, _ r: ClosedRange<Double>) -> Double { min(r.upperBound, max(r.lowerBound, v + .random(in: -by...by))) }
        for i in s.cpu.cores.indices { s.cpu.cores[i].use = s.cpu.cores[i].use.map { near($0, 8, 0...100) }; s.cpu.cores[i].temperature = s.cpu.cores[i].temperature.map { near($0, 2, 35...104) } }
        s.cpu.user = s.cpu.user.map { near($0, 5, 1...88) }; s.cpu.temperature = s.cpu.cores.compactMap(\.temperature).max(); s.gpu.use = s.gpu.use.map { near($0, 6, 0...100) }; s.gpu.temperature = s.gpu.temperature.map { near($0, 0.6, 38...70) }
        s.memory.use = s.memory.use.map { near($0, 0.4, 40...95) }; s.network.down = s.network.down.map { near($0, $0 * 0.3 + 2000, 0...6e7) }; s.network.up = s.network.up.map { near($0, $0 * 0.3 + 2000, 0...6e6) }; s.disk.read = s.disk.read.map { near($0, $0 * 0.3 + 1e5, 0...3e9) }
        s.sensors = s.sensors.map { var x = $0; x.value = x.value.map { near($0, 0.3, 20...70) }; return x }
        return s
    }
}
