import Foundation
import Probe

public extension Machine {
    /// 启动时读一次，不到 1 毫秒。读不到的留空，画面上不写
    static func read() -> Machine {
        var p = probe_machine(); probe_read_machine(&p)
        var m = Machine()
        m.identifier = text(p.identifier); m.model = short(text(p.name)); m.chip = text(p.chip).replacing("Apple ", with: "")
        m.efficiencyCores = Int(p.efficiency_cores); m.performanceCores = Int(p.performance_cores); m.superCores = Int(p.super_cores); m.gpuCores = Int(p.gpu_cores)
        m.memory = p.memory; m.hasBattery = Battery.read() != nil; m.kinds = CPU.Kind.installed
        let v = ProcessInfo.processInfo.operatingSystemVersion
        m.system = "\(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
        return m
    }
    /// 序列号和哪年的款：只有“本机信息”那一页要，现读现看，不跟着 Machine 到处走
    static var serial: String? {
        var s = [CChar](repeating: 0, count: 64)
        return probe_read_serial(&s, 64) ? text(chars: s) : nil
    }
    static var year: String? { var p = probe_machine(); probe_read_machine(&p); return year(text(p.name)) }
    /// 每种核和 GPU 最快能到多少兆赫。也只有那一页要。读不到的不在里面
    static var topClocks: (cores: [CPU.Kind: Double], gpu: Double?) {
        var c = probe_top_clocks(); probe_read_top_clocks(&c)
        return ([CPU.Kind.efficiency: c.efficiency, .performance: c.performance, .superb: c.superb].compactMapValues(\.real), c.gpu.real)
    }

    /// MacBook Pro (16-inch, 2023) → MacBook Pro 16；Mac mini (2024) → Mac mini
    internal static func short(_ full: String) -> String {
        let part = full.split(separator: "(", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let name = part.first else { return "" }
        return part.count > 1 && part[1].contains("-inch") ? name + " " + part[1].prefix { $0 != "-" } : name
    }
    internal static func year(_ full: String) -> String? { full.split { !$0.isNumber }.last { $0.count == 4 }.map(String.init) }
}

extension CPU.Kind {
    /// 这台电脑的每个核，从第 0 号起。读不到是空的
    static var installed: [Self] { (many(64) { probe_core_kinds($0, $1) } ?? [CChar]()).map { $0 == 0x45 ? .efficiency : $0 == 0x53 ? .superb : .performance } }
}

// MARK: 和 Probe 打交道的几样小工具

/// C 里定长的一串字，到 Swift 里是个很长的元组
func text<T>(_ s: T) -> String { withUnsafeBytes(of: s) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
func text(chars s: [CChar]) -> String { s.withUnsafeBytes { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
/// 叫一个“写进 out、返回个数”的函数，拿回数组。没读成是 nil
func many<T>(_ cap: Int, _ read: (UnsafeMutablePointer<T>, Int32) -> Int32) -> [T]? {
    var n: Int32 = -1
    let all = [T](unsafeUninitializedCapacity: cap) { b, count in n = read(b.baseAddress!, Int32(cap)); count = Int(max(0, n)) }
    return n < 0 ? nil : all
}
extension Double {
    /// Probe 用 NAN 说读不到
    var real: Double? { isFinite ? self : nil }
}
