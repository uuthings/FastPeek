import Foundation
import Stress
import Testing

/// 每样只压零点几秒，看有没有真的在算、停了是不是真停了
@Suite(.serialized) struct 压力测试 {
    /// 这个程序到现在一共用了多少秒 CPU
    func used() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec) + Double(r.ru_utime.tv_usec) / 1e6 }
    func nap(_ s: Double) { usleep(UInt32(s * 1e6)) }
    /// 压上，等它用掉这么多秒 CPU 就停，还回一共用了多少。平时零点几秒就够，别的程序也在抢核时要久一点，最多等 5 秒
    func burn(_ part: stress_parts, _ least: Double) -> Double {
        let from = used(), end = Date().addingTimeInterval(5); #expect(stress_start(Int32(part.rawValue)) && stress_running() == Int32(part.rawValue))
        repeat { nap(0.1) } while Date() < end && used() - from < least
        stress_stop(); return used() - from
    }
    /// 这一分钟里平均有几条线程在抢一个核
    var crowd: Double { var n = 0.0; getloadavg(&n, 1); return n / Double(ProcessInfo.processInfo.activeProcessorCount) }

    @Test func 性能核压上又停下() {
        let start = Date(), n = burn(STRESS_PERFORMANCE, 0.8), took = Date().timeIntervalSince(start), b = used(); #expect(n >= 0.8, "只用了 \(n) 秒 CPU"); #expect(stress_running() == 0)
        if crowd < 0.5 { #expect(n / took > 2, "只压上了 \(n / took) 个核") }
        nap(0.3); #expect(used() - b < 0.05, "停了以后还在算")
    }
    /// 核都让别的程序占满了，系统一点也不分给后台线程，这时候只看开得了、停得下
    @Test func 能效核压上又停下() { let n = burn(STRESS_EFFICIENCY, 0.2); #expect(n >= 0.2 || crowd > 1, "只用了 \(n) 秒 CPU"); #expect(stress_running() == 0) }
    @Test func GPU能开能停() { #expect(stress_start(Int32(STRESS_GPU.rawValue)) && stress_running() == 4); nap(0.4); stress_stop(); #expect(stress_running() == 0) }
    func done() -> [UInt64] { var n: [UInt64] = [9, 9, 9]; stress_done(&n); return n }
    /// 压哪样只数哪样；停了还在，重新开始才归零
    @Test func 数得出各算完多少() {
        _ = burn(STRESS_PERFORMANCE, 0.4); let a = done(); #expect(a[0] > 0 && a[1] == 0 && a[2] == 0, "\(a)"); nap(0.2); #expect(done() == a, "停了就不再涨")
        stress_start(4); #expect(done()[0] == 0); let end = Date().addingTimeInterval(5); var was: UInt64 = 0; repeat { nap(0.05); was = done()[2] } while was == 0 && Date() < end; nap(0.3); let b = done(); #expect(b[2] > was && b[0] == 0 && b[1] == 0, "\(b)")
        stress_stop(); let c = done(); #expect(c[2] >= b[2]); _ = burn(STRESS_EFFICIENCY, 0.2); let d = done(); #expect(d[0] == 0 && d[2] == 0 && (d[1] > 0 || crowd > 1), "\(d)")
    }
    /// 有的芯片没有能效核，两档是超级核和性能核：哪一档都不能落下
    @Test func 两样一起压时每个核都有一条线程() {
        func threads() -> Int { var list: thread_act_array_t?, n: mach_msg_type_number_t = 0; task_threads(mach_task_self_, &list, &n); vm_deallocate(mach_task_self_, vm_address_t(bitPattern: list), vm_size_t(n) * 4); return Int(n) }
        // 上一条测试收掉的线程要过一会儿才走干净，等到不再变了才数
        var n = threads(), was = -1; let end = Date().addingTimeInterval(3); while n != was && Date() < end { was = n; nap(0.05); n = threads() }
        stress_start(3); let all = threads(); stress_stop(); #expect(all - n == ProcessInfo.processInfo.processorCount)
    }
    @Test func 正在压时换一样() { stress_start(1); stress_start(2); #expect(stress_running() == 2); stress_stop(); stress_stop(); #expect(stress_running() == 0) }
}
