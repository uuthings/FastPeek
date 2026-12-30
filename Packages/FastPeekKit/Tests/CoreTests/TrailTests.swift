import Foundation
import Testing
@testable import Core

@Suite struct 最近六十秒 {
    /// 隔几秒送一份，读到多少。nil 是读不到
    private struct Bench {
        var trail = Trail(), s = Snapshot()
        init() { s.time = Date(timeIntervalSince1970: 1_000_000); s.cpu.system = 0 }
        mutating func push(_ v: Double?, after gap: Double = 1) { s.time += gap; s.cpu.user = v; trail.push(s, [.cpu]) }
        /// 最近 n 格，没读到的写成 -1
        func tail(_ n: Int) -> [Double] { trail.known(.cpu).suffix(n).map { $0 ?? -1 } }
    }

    @Test func 读得慢时一份占几格() {
        var b = Bench(); b.push(10); b.push(20, after: 3); b.push(30, after: 5.4); #expect(b.tail(10) == [-1, 10, 20, 20, 20, 30, 30, 30, 30, 30])
        for _ in 0..<20 { b.push(40, after: 3) }; #expect(b.tail(60) == Array(repeating: 40, count: 60), "3 秒一次，20 次就画满 60 秒")
    }
    @Test func 早一点晚一点不多占也不少占() {
        var b = Bench(); for i in 1...60 { b.push(Double(i), after: i % 2 == 0 ? 1.14 : 0.86) }; #expect(b.tail(60) == (1...60).map(Double.init))
        b.push(61, after: 0.5); #expect(b.tail(2) == [60, 61]); b.push(62, after: -3600); #expect(b.tail(3) == [60, 61, 62], "把钟往回调了，照样接着记")
    }
    @Test func 睡着的那段空着() {
        var b = Bench(); for _ in 0..<60 { b.push(50) }; b.push(70, after: 30); b.push(71)
        #expect(b.tail(33) == [50, 50] + Array(repeating: -1, count: 29) + [70, 71]); #expect(b.trail[.cpu].suffix(33) == [50, 50] + Array(repeating: 0, count: 29) + [70, 71])
        b.push(80, after: 8 * 3600); #expect(b.tail(60) == Array(repeating: -1, count: 59) + [80])
    }
    @Test func 读不到的也空着() { var b = Bench(); b.push(0); b.push(nil); b.push(5); #expect(b.tail(3) == [0, -1, 5]); #expect(b.trail.columns(.cpu).suffix(3) == [0, 0, 5]) }
    @Test func 几秒一根时整根没读到才算空() {
        var b = Bench(); for _ in 0..<10 { b.push(50) }; b.push(nil); b.push(20, after: 21); for _ in 0..<8 { b.push(30) }
        // 一共四十格，十格一根。最后一根里前面空着，后面有数
        #expect(b.trail.known(.cpu, each: 10).suffix(4) == [50, nil, nil, 30])
    }
    @Test func 睡了很久也只留十分钟() { var b = Bench(); for _ in 0..<700 { b.push(10) }; b.push(20, after: 599); #expect(b.trail.known(.cpu, each: 10).compactMap { $0 } == [20]); b.push(30); #expect(b.trail.known(.cpu, each: 10).last == 30) }
}
