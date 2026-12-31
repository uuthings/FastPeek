import Foundation
import Testing
@testable import Core

/// 开了“显示秒”，钟对着写出来的每个整秒拨，不跟着采集的节拍
@MainActor @Suite struct 显示秒 {
    /// 一个程序：什么数都不读，只看它的钟
    @MainActor private final class Program {
        let feed = Feed(), sampler: Sampler, name: String
        /// 每拨一次，写着的那个钟是几点几秒
        var at: [Double] = []
        init(_ name: String, always: Bool = true, needs: Set<Feed.Need> = [], _ change: (inout Settings) -> Void) {
            self.name = name; sampler = Sampler(feed: feed, always: always); var x = Settings(); x.clockSeconds = true; x.slowOnBattery = false; x.off = Set(Topic.allCases); change(&x); sampler.settings = x
            feed.need(needs, for: self); feed.on(.clock, self) { [unowned self] in at.append(feed.clock.timeIntervalSince1970) }
        }
        /// 刚过整秒、多了不到 0.15 秒的有几次
        var good: Int { at.count { $0 - $0.rounded(.down) < 0.15 } }
    }

    /// 几种情形同时跑，只等一回
    @Test func 该对着整秒拨的拨_别的不多醒() async {
        func own(_ p: IconPart...) -> (inout Settings) -> Void { { $0.icon = .custom; $0.iconParts = p } }; let panel: Set<Feed.Need> = [.basics, .sensors, .procs, .ping], time = IconPart(.time, town: .here)
        let yes = [Program("图标里有时间块", own(IconPart(.cpu), time)), Program("暂停了") { own(time)(&$0); $0.paused = true }, Program("大窗口开着世界时钟页", always: false, needs: [.seconds]) { _ in }, Program("图标的文字里写着", own(IconPart(.cpu), IconPart(.text, text: "现在 {时间}")))]
        let no = [Program("没开显示秒", needs: [.seconds]) { own(time)(&$0); $0.clockSeconds = false }, Program("面板主页", needs: panel) { _ in }, Program("岛和球写着时间") { $0.islandOn = true; $0.ballOn = true; $0.islandRest = [Rest(.time)]; $0.ballRest = Rest(.time) }, Program("拼过，没在用") { $0.icon = .numbers; $0.iconParts = [time] }, Program("拼了，图标关着") { own(time)(&$0); $0.iconOn = false; $0.islandOn = true }, Program("大窗口的别的页", always: false, needs: panel, own(time))]
        for p in yes + no { p.sampler.start() }; #expect(yes.allSatisfy { $0.at.count == 1 }, "一开始就拨一次"); for p in no { p.at = [] }
        for _ in 0..<10 { await quiet(); for p in yes { p.at = [] }; if await calm(3.3) { break } }
        for p in yes { #expect(p.good >= 2 && p.at.count <= 4 && zip(p.at, p.at.dropFirst()).allSatisfy { $1 > $0 }, "\(p.name)：\(p.at)") }; for p in no { #expect(p.at.isEmpty, "\(p.name)：\(p.at)") }
        // 黑屏了没人看；那一块拿掉了；离开那一页了；停了：都不再走。亮回来、刚打开这一项，马上补一次，不等下一秒
        yes[0].feed.dark = true; yes[1].sampler.settings.iconParts = [IconPart(.cpu)]; yes[2].feed.need([], for: yes[2]); yes[3].sampler.stop(); for p in yes { p.at = [] }; await wait(1.2)
        // 拿掉了、离开了的，不读数，钟一分钟拨一次：正好跨过整分的那一下不算
        for (i, p) in yes.enumerated() { #expect(p.at.allSatisfy { [1, 2].contains(i) && $0.truncatingRemainder(dividingBy: 60) < 1 }, "\(p.name)：\(p.at)") }; yes[0].feed.dark = false; #expect(yes[0].at.count == 1); no[0].sampler.settings.clockSeconds = true; #expect(no[0].at.count == 1)
        for p in yes + no { p.sampler.stop() }
    }
}
