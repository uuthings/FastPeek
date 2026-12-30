import AppKit
import Fixture
import Kit
import Testing
@testable import BigWindow
@testable import Core
@testable import Detail

extension 大窗口 {
/// docs/04：“细项里有的，这里一样都不少，改完有核对守着”。把七张细项每一块念出来的数都收上来，一个个去历史页右边那一栏里找
@Suite struct 细项里有的右栏都有 {
    /// 每一格都填上，数尽量各不相同，漏了哪个一眼看得出
    private static func sheet(_ f: Fixture) -> Snapshot {
        var s = Sheet.full(f), seen: [Sensor.Kind: Double] = [:]
        for i in s.sensors.indices { let k = s.sensors[i].kind, n = seen[k, default: 0]; seen[k] = n + 1; s.sensors[i].value = switch k { case .temperature: 48 + n; case .voltage: 12.3 + n; case .current: 1.1 + n; case .power: 20 + 3 * n } }
        // 整机、电源输入各有一个传感器编号，说的是同一样
        s.power.system = s.sensors.first { $0.id == "PSTR" }?.value; s.power.input = s.sensors.first { $0.id == "PDTR" }?.value
        s.cpu.efficiencyMHz = 1200; s.cpu.performanceMHz = 3300; s.cpu.watts = 6.6; s.gpu.watts = 5.5
        for (i, t) in zip(s.cpu.cores.indices, CPU.temperatures(s.cpu.cores.map(\.kind), s.sensors)) { s.cpu.cores[i].temperature = t }
        s.cpu.temperature = s.cpu.cores.compactMap(\.temperature).max(); s.gpu.temperature = s.sensors.filter { $0.name.hasPrefix("GPU") && !$0.name.contains("散热片") }.compactMap(\.value).max()
        s.cpu.load = [3.2, 4.5, 5.6]; s.cpu.bootTime = s.time - 6 * 86_400 - 4 * 3600 - 60; s.cpu.throttled = false
        s.gpu.renderer = 27; s.gpu.tiler = 13; s.gpu.memory = 1.7 * 1_073_741_824; s.gpu.framesPerSecond = 118; s.ane.use = 9; s.ane.read = 2.4e9; s.ane.write = 6.2e9
        var n = Network(), w = Network.WiFi(); n.down = 24e6; n.up = 310e3; n.isOnline = true; n.ping = 23; n.jitter = 7; n.loss = 3; n.kind = .wifi; n.interface = "en7"; n.address = "192.0.2.24"; n.router = "192.0.2.1"; n.routerPing = 4
        n.dns = ["192.0.2.53", "198.51.100.53"]; n.hardwareAddress = "00:00:5E:00:53:01"; n.publicAddress = "203.0.113.58"; n.country = "一个国家"
        w.name = "家里的无线网"; w.signal = -58; w.noise = -93; w.rate = 866; w.channel = 36; w.standard = "Wi‑Fi 6"; w.band = "5 GHz"; n.wifi = w; s.network = n
        var b = Battery(percent: 62, state: .unplugged, minutes: 95); b.volts = 11.62; b.amps = -1.47; b.adapterWatts = 140; b.health = 84; b.cycles = 552; b.capacity = 7180; b.designCapacity = 8579; b.temperature = s.sensors.first { $0.id == "TB2T" }?.value; s.battery = b
        var h = Disk.Health(); h.lifeUsed = 2; h.temperature = s.sensors.first { $0.id == "TH0x" }?.value; h.powerOnHours = 1555; h.written = 48.7e12; h.read = 61.3e12; h.unsafeShutdowns = 19; h.errors = 0; h.spare = 97; s.disk.health = h; s.disk.totalWritten = 512e9; s.disk.totalRead = 734e9
        var x = Disk.Volume(name: "剪片子的盘", path: "/Volumes/x", total: 4e12, free: 0.21e12, isInternal: false, isEjectable: true), worn = Disk.Health(); worn.lifeUsed = 94; worn.temperature = 63; x.health = worn; x.fileSystem = "APFS"; x.link = "Thunderbolt"; x.model = "一个型号"; x.write = 610e6; x.read = 1.5e9; s.disk.volumes.append(x)
        s.fans[0].rpm = 2675; s.fans[0].target = 3400; return s
    }

    @Test(arguments: [false, true]) func 细项里写着的每一个数_右栏里都找得到(isBusy: Bool) {
        let feed = (isBusy ? Fixture.busy : .idle).feed(); feed.load(Self.sheet(isBusy ? .busy : .idle), trail: feed.trail, procs: feed.procs, day: feed.day)
        let now = feed.now, since = now.time - 20 * 86_400, cuts = [(now.time - 7200, now.time - 7020), (now.time - 9 * 86_400, now.time - 9 * 86_400 + 60)]
        var list = FactList(now: now, day: feed.day, machine: feed.machine, settings: Settings()), help = DetailHelp()
        for m in Sheet.all { list.best[m] = feed.best(m, lowest: History.wantsLowest(m))?.value }
        list.traffic = .init(since: since, down: 84.2e9, up: 5.1e9); list.outages = cuts.map { .init(start: $0.0, end: $0.1) }; list.canAsk = true; list.canFind = true
        help.traffic = { .init(since: since, down: 84.2e9, up: 5.1e9) }; help.outages = { cuts.map { .init(start: $0.0, end: $0.1) } }; help.ask = { _ in }; help.findAddress = { nil }; help.copy = { _ in }

        // 每个核多少度在温度那一类；温度那张的“功耗”一块，在历史里单独一类
        let pages: [(Topic, blocks: Int, [Kind])] = [(.cpu, 1, [.cpu, .temperature]), (.gpu, 1, [.gpu]), (.memory, 1, [.memory]), (.battery, 1, [.battery]), (.temperature, 3, [.temperature, .power]), (.network, 2, [.network]), (.disk, 2, [.disk])]
        let was = DetailPage.last; defer { DetailPage.last = was }; var lost: [String] = [], count = 0
        for (topic, blocks, kinds) in pages {
            let have = kinds.flatMap(list.groups).flatMap { g in [g.name, g.note] + g.rows.flatMap { [$0.name, $0.note] + $0.values.map(\.text) } }.joined(separator: "\n").filter { $0 != " " }
            for block in 0..<blocks {
                DetailPage.last[topic] = block; let page = detailPage(topic, feed: feed, ink: .panel(dark: false), act: PanelActions(), help: help); page.room = 2000
                for line in Self.said(page) {
                    // 几点几分是今天最高的那一刻，左边的图上有；“最近 60 秒”说的是那张图多长
                    for t in line.replacing(#/[0-9]+:[0-9]{2}(?![:0-9])/#, with: "").replacing(Graphs.span(), with: "").matches(of: #/[−-]?[0-9]+(?:[.,:][0-9A-F]+)*\s*(?:°|%|[A-Za-z\/]+|毫秒|小时|分钟|[天次转帧])?/#).map({ $0.output.filter { $0 != " " } }) {
                        count += 1; let found = have.ranges(of: t).contains { r in r.lowerBound == have.startIndex || !"0123456789.".contains(have[have.index(before: r.lowerBound)]) }
                        if !found { lost.append("\(topic.name)第 \(block + 1) 块：\(t)（\(line)）") }
                    }
                }
            }
        }
        #expect(lost.isEmpty, "\(lost.joined(separator: "\n"))"); #expect(count > 150, "只收上来 \(count) 个，多半是细项换了写法，没收到")
    }
    /// 一张细项念出来的每一行。进程名单、图、“一共几个、满格多少”不算读数
    private static func said(_ v: NSView) -> [String] {
        let kind = String(describing: type(of: v)); if ["Who", "Caption"].contains(kind) || kind.hasSuffix("Graph") { return [] }
        let mine = v.isAccessibilityElement() ? [v.accessibilityLabel(), v.accessibilityValue() as? String].compactMap(\.self).joined(separator: "\n").split(separator: "\n").map(String.init) : []; return mine + v.subviews.flatMap(said)
    }
}
}
