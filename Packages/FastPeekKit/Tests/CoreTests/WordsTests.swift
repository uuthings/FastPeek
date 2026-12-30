import Foundation
import Testing
@testable import Core

@Suite struct 数字怎么写 {
    @Test func 百分比() {
        #expect(Format.percent(0.03).text == "<0.1%")
        #expect(Format.percent(0).text == "0%")
        #expect(Format.percent(2.8).text == "2.8%")
        #expect(Format.percent(3.02).text == "3%")
        #expect(Format.percent(61.2).text == "61%")
    }
    @Test func 速度自己换单位() {
        #expect(Format.net(40_000).text == "40 KB/s")
        #expect(Format.net(23_800_000).text == "23.8 MB/s")
        #expect(Format.net(24_000_000).text == "24 MB/s")
        #expect(Format.io(300_000).text == "300 KB/s")
        #expect(Format.io(1_100_000).text == "1.1 MB/s")
        #expect(Format.io(920_000_000).text == "920 MB/s")
        #expect(Format.io(1_800_000_000).text == "1.8 GB/s")
    }
    @Test func 内存和时长() {
        #expect(Format.memory(0.3 * 1_073_741_824).text == "307 MB")
        #expect(Format.memory(9.8 * 1_073_741_824).text == "9.8 GB")
        #expect(Format.duration(6 * 86400 + 4 * 3600).description == "6 天 4 小时")
        #expect(Format.duration(35 * 60) == "35 分钟")
    }
}

@Suite struct 会变的话 {
    @Test func 三个加起来正好一百() {
        var s = Snapshot(); s.cpu.user = 6.4; s.cpu.system = 2.7
        let n = [Figure.user, .system, .free].compactMap { Int(s[$0].number) }
        #expect(n.reduce(0, +) == 100)
    }
    @Test func 读不到就说读不到() {
        let s = Snapshot()
        #expect(s[.temperature].number == "—")
        #expect(s.remark(.temperature).text == "无法读取")
        #expect(s.remark(.battery).text == "无法读取")
        #expect(s.fraction(.cpu) == nil)
    }
    @Test func 温度带着风扇写() {
        var s = Snapshot()
        s.cpu.temperature = 101; s.fans = [Fan(name: "左", rpm: 1350, max: 5349)]
        #expect(s.remark(.temperature) == Remark("很高，风扇 1350 转", .hot))
        s.cpu.throttled = true
        #expect(s.remark(.temperature) == Remark("正在降速，风扇 1350 转", .hot))
    }
}

@Suite struct 语言 {
    @Test func 跟着系统时挑排在最前的那种() {
        #expect(Tongue.pick(["zh-Hans-CN", "en-CN"]) == .zh && Tongue.pick(["zh-Hant-TW"]) == .zh && Tongue.pick(["en-US", "zh-Hans"]) == .en)
        #expect(Tongue.pick(["ja-JP", "zh-Hans-JP"]) == .zh && Tongue.pick(["fr-FR"]) == .en && Tongue.pick([]) == .en)
    }
    @Test func 只换语言_地区和小时制不变() {
        var c = Locale.Components(identifier: "zh-Hans_JP"); c.hourCycle = .zeroToTwentyThree
        let en = Tongue.speaking(.english, Locale(components: c)), noon = Date(timeIntervalSince1970: 1_798_000_000)
        #expect(en.region == .japan && en.hourCycle == .zeroToTwentyThree && en.localizedString(forRegionCode: "JP") == "Japan")
        #expect(Format.date(noon, locale: en).contains("Dec")); #expect(Tongue.speaking(.english, en) == en)
        #expect(Tongue.speaking(.chinese, en).localizedString(forRegionCode: "JP") == "日本")
        #expect(WorldClock.name(City("Asia/Shanghai", name: "北京"), en) == "Beijing")
    }
}

@Suite struct 设置 {
    @Test func 存了再读一样() {
        var s = Settings(); s.islandForm.radius = 30; s.islandSeats["a"] = .init(.left, 0.4); s.icon = .four
        #expect(SettingsStore.encode(s).flatMap(SettingsStore.decode) == s)
    }
    @Test func 旧存档少了几项也读得出来() {
        #expect(SettingsStore.decode("{\"ballOn\":true,\"新加的\":1}")?.ballOn == true)
        #expect(SettingsStore.decode("{}") == Settings())
        // 以前有“告诉我”“自动装”“不查”三样，现在前两样是一回事
        #expect(["tell", "auto", "off"].map { SettingsStore.decode("{\"ballOn\":true,\"update\":\"\($0)\"}")?.update } == [.auto, .auto, .off])
    }
    @Test func 浅色深色一层听一层() {
        var s = Settings(); func dark(_ p: KeyPath<Settings, Theme>) -> [Bool] { [false, true].map { s.isDark(p, system: $0) } }
        #expect(dark(\.islandTheme) == [false, true]); s.theme = .dark; #expect(dark(\.islandTheme) == [true, true]); s.islandTheme = .light; #expect(dark(\.islandTheme) == [false, false] && dark(\.ballTheme) == [true, true])
    }
}
