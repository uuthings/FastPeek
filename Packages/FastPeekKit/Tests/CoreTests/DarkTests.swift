import Foundation
import Testing
@testable import Core

/// 真的在这台电脑上读
@MainActor @Suite struct 黑屏时的快慢 {
    @Test func 黑了就慢_亮了马上有新的() async {
        let feed = Feed(), s = Sampler(feed: feed, always: true), log = NSObject(); var n = 0, passes = 0; feed.on(.tick, log, inDark: true) { n += 1 }; feed.on(.procs, log, inDark: true) { passes += 1 }
        s.settings.slowOnBattery = false; s.start(); await until { n >= 3 }; #expect(n >= 3); var isSeen = false
        for _ in 0..<10 where !isSeen {
            // 刚读完一遍进程就黑下来：已经约好的那一次照读，再往后才是 5 秒一次；进程也读过了，下一遍要 20 秒以后
            await quiet(); var last = passes; await until { passes > last }
            feed.dark = true; let isFirst = await calm(2), before = n, isSecond = await calm(2.5), slow = n
            last = passes; await until { passes > last }; let old = (n, passes)
            feed.dark = false; guard await calm(1.5), isFirst, isSecond else { continue }
            #expect(slow == before, "每秒一次变成 5 秒一次"); #expect(n > old.0 && passes > old.1, "亮了半秒后都读一遍，不等下一次"); isSeen = true
        }
        #expect(isSeen, "一直没安静下来，没看成"); s.stop()
    }
}
