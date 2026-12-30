import Foundation

/// 压过一次得几分、热起来以后慢了多少、能和哪一次比。只给数，不写字。
/// 分数是整段时间里平均每秒算完多少，乘一个写死的数。只和自己以前比，所以系数、算什么都不能再改；怎么算见 docs/03
public struct StressScore: Equatable, Sendable {
    /// 慢了百分之几；从第几秒起慢了 3%，凑成整十，没到过是空的
    public struct Slow: Equatable, Sendable { public var by: Int, at: Int? }
    /// 慢不到这么多，当没有变慢；到了这么多，横条变橙
    public static let calm = 3, hard = 15

    public let start: Date, seconds: Int
    /// 压了的每样几分
    public let marks: [StressPart: Int]
    /// 压了的每样慢了多少。不足 1 分钟分不出头尾，是空的
    public let slow: [StressPart: Slow]?
    public var total: Int { marks.values.reduce(0, +) }

    /// 以前没记速度的，没有分
    public init?(_ r: StressRun) {
        let on = StressPart.allCases.filter { r.parts & $0.rawValue != 0 }; self.init(start: r.start, seconds: r.seconds, rates: Dictionary(uniqueKeysWithValues: on.map { ($0, r.rates($0)) }))
    }
    /// 正在压的也能算。rates 和 StressRun 里的一样，压了哪几样就有哪几样，第 0 格是刚开始那一刻
    public init?(start: Date, seconds: Int, rates: [StressPart: [Double?]]) {
        let all = rates.mapValues { $0.dropFirst().compactMap { $0 } }; guard !all.isEmpty, all.values.allSatisfy({ !$0.isEmpty }) else { return nil }
        self.start = start; self.seconds = seconds; marks = Dictionary(uniqueKeysWithValues: all.map { ($0, Int((Self.mean($1[...]) * Self.scale($0)).rounded())) })
        slow = all.values.allSatisfy { $0.count >= 60 } ? all.mapValues(Self.slow) : nil
    }

    /// 写死的，不能再改：改了新旧分数就没法比。两种核算的是同一段，用同一个数：别的软件占去性能核时，能效核会多分到一点，合起来才稳。
    /// 2026-12-30 在开发机（M2 Max）上三样一起压 5 分钟定的，合起来约 10000 分，量到的数在 docs/03
    static func scale(_ p: StressPart) -> Double { switch p { case .performance, .efficiency: 0.11; case .gpu: 3e-5 } }
    private static func mean(_ v: ArraySlice<Double>) -> Double { v.reduce(0, +) / Double(v.count) }
    /// 其中一段慢了百分之几。整次里第 2 到 11 秒的平均当 100%：头一秒还在起步
    private static func lost(_ part: ArraySlice<Double>, in all: [Double]) -> Int { let full = mean(all[1..<11]); return full > 0 ? max(0, Int(((1 - mean(part) / full) * 100).rounded())) : 0 }
    /// 正在压：最近 10 秒比刚开始慢了百分之几。rates 和 StressRun 里的一样；不到 12 秒还看不出来，是空的
    public static func now(_ rates: [Double?]) -> Int? { let v = rates.dropFirst().compactMap { $0 }; return v.count < 12 ? nil : lost(v.suffix(10), in: v) }
    /// 压完了看最后 30 秒
    private static func slow(_ v: [Double]) -> Slow {
        let from = (11..<v.count).first { lost(v[($0 - 9)...$0], in: v) >= calm }
        return Slow(by: lost(v.suffix(30), in: v), at: from.map { max(10, Int((Double($0 + 1) / 10).rounded()) * 10) })
    }

    /// 说哪一样慢了：性能核和 GPU 里慢得多的那个，只压了能效核才说能效核
    public var worst: (part: StressPart, slow: Slow)? {
        let all = StressPart.allCases.compactMap { p in slow?[p].map { (part: p, slow: $0) } }.filter { $0.part != .efficiency || marks.count == 1 }
        return all.max { ($0.slow.by, $1.part.rawValue) < ($1.slow.by, $0.part.rawValue) }
    }
    /// 能不能直接比：压的几样一样，时长差不到一成（中途停下的，难得一秒不差）
    public func isLike(_ o: Self) -> Bool { marks.keys == o.marks.keys && Double(abs(seconds - o.seconds)) <= Double(max(seconds, o.seconds)) * 0.1 }
    /// 比这一次早的里头，最近的、能直接比的那次
    public func last(in all: [Self]) -> Self? { all.filter { $0.start < start && isLike($0) }.max { $0.start < $1.start } }
    /// 总分差不到 1%，是每次都会有的出入，算基本相同
    public func isClose(to o: Self) -> Bool { Double(abs(total - o.total)) < Double(o.total) * 0.01 }
}
