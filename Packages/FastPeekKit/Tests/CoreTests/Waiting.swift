import Foundation

// 等。测试并着跑，又都在主线程上，别的测试能把它一占就是十几秒

/// 就等这么久
@MainActor func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

/// 等到那件事发生，约 15 秒还没有就不等了。数的是醒来几次，不看钟表：主线程被占住时，钟表早就过了，该来的消息却还排着队
@MainActor func until(_ done: () -> Bool) async { for _ in 0..<750 { if done() { return }; await wait(0.02) } }

/// 等这么久，主线程一直没被占住才是真。要看快慢的，只有这样的一段才作数，不然重来
@MainActor func calm(_ seconds: Double) async -> Bool {
    var last = ContinuousClock.now; let end = last + .seconds(seconds)
    while last < end { await wait(0.02); let t = ContinuousClock.now; if t - last > .milliseconds(100) { return false }; last = t }
    return true
}

/// 等到安静下来，最多等一分钟左右。欠着的消息、过了点的闹钟，到这时也都补上了
@MainActor func quiet() async { var n = 0; while n < 120, await !calm(0.5) { n += 1 } }
