import Foundation
import Testing
@testable import Core

@Suite struct 压测计分 {
    private let t0 = Date(timeIntervalSince1970: 1_798_012_800)
    /// 一秒一格，前面加上刚开始那一刻的空格
    private func line(_ v: [Double]) -> [Double?] { [nil] + v.map { $0 } }
    private func flat(_ v: Double, _ n: Int) -> [Double] { Array(repeating: v, count: n) }
    private func score(_ rates: [StressPart: [Double]], _ day: Double = 0) -> StressScore? { StressScore(start: t0 + day * 86_400, seconds: rates.values.first?.count ?? 0, rates: rates.mapValues(line)) }
    /// 一直 1000 分上下的一次
    private func run(_ day: Double, _ seconds: Int, _ parts: [StressPart] = [.performance], of marks: Double = 1000) -> StressScore { score(Dictionary(uniqueKeysWithValues: parts.map { ($0, flat(marks / StressScore.scale($0), seconds)) }), day)! }

    @Test func 分数是整段平均乘系数_加起来是总分() throws {
        let k = StressScore.scale, s = try #require(score([.performance: flat(3000 / k(.performance), 30) + flat(1000 / k(.performance), 30), .gpu: flat(4100 / k(.gpu), 60)]))
        #expect(s.marks == [.performance: 2000, .gpu: 4100] && s.total == 6100 && s.seconds == 60)
        #expect(score([:]) == nil && score([.gpu: []]) == nil && score([.performance: flat(1, 60), .gpu: []]) == nil, "有一样没数出来，就不给分"); let empty = StressScore(start: t0, seconds: 0, rates: [.gpu: [nil]]); #expect(empty == nil, "刚开始那一刻还没有分")
        #expect(score([.gpu: flat(0, 60)])?.slow?[.gpu] == .init(by: 0, at: nil), "一点没算出来，也不能除以零")
    }
    /// 头一秒不算；第 2 到 11 秒是 100%；看最后 30 秒
    @Test func 升温后慢了多少_从几时开始() throws {
        func slow(_ v: [Double]) -> StressScore.Slow? { score([.performance: v])?.slow?[.performance] }
        #expect(slow([10] + flat(100, 299)) == .init(by: 0, at: nil) && slow(flat(100, 60)) == .init(by: 0, at: nil)); #expect(slow(flat(100, 59)) == nil, "不足 1 分钟分不出头尾"); #expect(slow(flat(100, 11) + flat(120, 100)) == .init(by: 0, at: nil), "快了不算慢")
        // 第 101 秒起降到 91%，第 103 秒时最近 10 秒的平均慢了 2.7%，四舍五入到 3%，凑成整十是 100
        #expect(slow(flat(100, 100) + flat(91, 200)) == .init(by: 9, at: 100)); #expect(slow(flat(100, 100) + flat(97, 200)) == .init(by: 3, at: 110) && slow(flat(100, 100) + flat(98, 200)) == .init(by: 2, at: nil)); #expect(slow(flat(100, 11) + flat(50, 100)) == .init(by: 50, at: 10), "一热就慢的，最早写第 10 秒")
        #expect(slow(flat(100, 60) + flat(50, 60) + flat(100, 60)) == .init(by: 0, at: 60), "中间慢过，最后又好了")
        let worse = [0.0, 40, 90].map { d in slow(flat(100, 270) + flat(100 - d, 30))?.by }; #expect(worse == [0, 40, 90]); #expect(StressScore.calm == 3 && StressScore.hard == 15)
    }
    @Test func 正在压时_看最近十秒() {
        func now(_ v: [Double]) -> Int? { StressScore.now(line(v)) }
        #expect(StressScore.now([]) == nil && StressScore.now([nil]) == nil && now(flat(100, 11)) == nil && now(flat(100, 12)) == 0); #expect(now(flat(100, 60) + flat(80, 10)) == 20 && now(flat(100, 60) + flat(80, 5)) == 10 && now(flat(100, 60) + flat(50, 30) + flat(100, 10)) == 0, "只看最近十秒")
        #expect(now([10] + flat(100, 11)) == 0 && now(flat(0, 20)) == 0 && now(flat(100, 11) + flat(130, 10)) == 0, "头一秒不算；一点没算出来的、快了的，都不算慢")
    }
    @Test func 说哪一样慢了() {
        func s(_ p: Double, _ e: Double?, _ g: Double?) -> StressScore? { var r: [StressPart: [Double]] = [.performance: flat(100, 60) + flat(p, 60)]; r[.efficiency] = e.map { flat(100, 60) + flat($0, 60) }; r[.gpu] = g.map { flat(100, 60) + flat($0, 60) }; return score(r) }
        #expect(s(90, 50, 95)?.worst?.part == .performance && s(90, 50, 80)?.worst?.part == .gpu && s(90, 50, 80)?.worst?.slow.by == 20); #expect(s(90, nil, 90)?.worst?.part == .performance, "一样慢的说性能核")
        #expect(score([.efficiency: flat(100, 60) + flat(80, 60)])?.worst?.part == .efficiency && run(0, 30).worst == nil)
    }
    @Test func 能不能直接比_和哪一次比() {
        let now = run(100, 300); #expect(now.isLike(run(0, 300)) && now.isLike(run(0, 270)) && !now.isLike(run(0, 269)) && now.isLike(run(0, 333)) && !now.isLike(run(0, 334))); #expect(!now.isLike(run(0, 300, [.performance, .gpu])) && !now.isLike(run(0, 300, [.gpu])))
        let all = [run(120, 300), now, run(90, 60), run(80, 300, [.gpu]), run(70, 290), run(60, 300)]; #expect(now.last(in: all) == all[4] && now.last(in: all.reversed()) == all[4] && all[5].last(in: all) == nil && all[2].last(in: all) == nil)
        #expect(run(1, 60, of: 1009).isClose(to: run(0, 60)) && run(1, 60, of: 991).isClose(to: run(0, 60)) && !run(1, 60, of: 1010).isClose(to: run(0, 60)) && !run(1, 60, of: 990).isClose(to: run(0, 60)))
    }
    @Test func 从记录里算的一样() {
        let v = flat(1200, 60) + flat(1100, 60), r = StressRun(start: t0, parts: 1, planned: 300, seconds: 120, heat: [], speed: [], watts: [], fan: [], rates: [.performance: line(v)]); #expect(StressScore(r) == score([.performance: v]) && StressScore(r) != nil)
        let gone = StressRun(start: t0, parts: 5, planned: 300, seconds: 120, heat: [], speed: [], watts: [], fan: [], rates: [.performance: line(v)]); #expect(StressScore(gone) == nil, "写着压了 GPU，却没记它")
    }
}
