import Foundation
import Testing
@testable import Core

@Suite @MainActor struct 设置怎么改 {
    /// 存出去、发给另一个程序的那几份
    private final class Sent { var text = "", list: [(value: Settings, save: Bool)] = [] }
    private func rig(_ s: Settings = Settings()) -> (SettingsStore, Sent) {
        let sent = Sent(); return (SettingsStore(inMemory: s) { t, save in sent.list.append((SettingsStore.decode(t)!, save)) }, sent)
    }

    /// 点了一个按钮，画面跟着变时，正填着的那一格才把它的数交出来
    @Test func 叫到一半又改了一次_存出去的是最后那份() {
        let (store, sent) = rig(); store.watch { [weak store] _, new in if new.panelRows == 8 { store?.edit { $0.detailRows = 12 } } }
        store.edit { $0.panelRows = 8 }; #expect(store.value.panelRows == 8 && store.value.detailRows == 12); #expect(sent.list.last?.value == store.value && sent.list.allSatisfy(\.save))
    }
    /// 排在后面的人，不能先听到新的再听到旧的
    @Test func 叫到一半又改了一次_每个人最后听到的都是最新的() {
        let (store, _) = rig(); var heard: [(old: Settings, new: Settings)] = []
        store.watch { [weak store] _, new in if new.panelRows == 8, new.detailRows != 12 { store?.edit { $0.detailRows = 12 } } }; store.watch { heard.append(($0, $1)) }
        let first = store.value; store.edit { $0.panelRows = 8 }
        #expect(heard.last?.new == store.value); #expect(heard.first?.old == first); for (a, b) in zip(heard, heard.dropFirst()) { #expect(a.new == b.old, "一次接着一次，中间不跳") }
        heard = []; store.edit { $0.fanPercent = true }; #expect(heard.count == 1 && heard[0].old.fanPercent == false && heard[0].old.detailRows == 12)
    }
    /// 拖着滑杆时一路改、不存；松手时数已经是那个数了，这一下就为存
    @Test func 拖着时说了不存_松手存一次_没变的不叫人() {
        let (store, sent) = rig(); var n = 0; store.watch { _, _ in n += 1 }; store.edit(save: false) { $0.panelRows = $0.panelRows }; #expect(n == 0 && sent.list.isEmpty)
        store.edit(save: false) { $0.panelRows = 9 }; #expect(n == 1 && sent.list.map(\.save) == [false]); store.edit { $0.panelRows = 9 }; #expect(n == 1 && sent.list.map(\.save) == [false, true] && sent.list.last?.value.panelRows == 9)
    }
    @Test func 至少留一样_图标是真的把开关开回来() throws {
        let (store, _) = rig(); store.edit { $0.iconOn = false }; #expect(store.value.iconOn, "只有它一样，关不掉")
        store.edit { $0.islandOn = true }; #expect(store.value.iconOn, "开了岛也不替他关"); store.edit { $0.iconOn = false }; #expect(!store.value.iconOn)
        store.edit { $0.ballOn = true; $0.islandOn = false }; #expect(!store.value.iconOn); store.edit { $0.ballOn = false }; #expect(store.value.iconOn); store.edit { $0.islandOn = true }; #expect(store.value.iconOn, "再开岛，图标不会又没了")
        #expect(try #require(SettingsStore.decode(#"{"iconOn":false}"#)).iconOn && SettingsStore.decode(#"{"iconOn":false,"ballOn":true}"#)?.iconOn == false)
    }
    /// 0.0.3 以前叫“流量什么时候清零”。选过“不清”的，升上来还是全部，不能变成本月
    @Test func 流量多久清零的旧设置_换成从哪天算起() {
        for (old, new) in [("day", TrafficSince.day), ("week", .week), ("month", .month), ("never", .all), ("以后才有的", .month)] { #expect(SettingsStore.decode(#"{"trafficReset":"\#(old)"}"#)?.trafficSince == new, "\(old)") }
        #expect(SettingsStore.decode(#"{"trafficReset":"never","trafficSince":"week"}"#)?.trafficSince == .week, "两个都有，看新的"); let s = SettingsStore.decode(#"{"trafficReset":"never"}"#)!; #expect(SettingsStore.decode(SettingsStore.encode(s)!) == s)
    }
    /// 补上的默认一年不是人选的。当成人选的，一直留着的历史当场就清掉了
    @Test func 没读到留多久_不当成一年() throws {
        func open(_ text: String?) -> (SettingsStore, Sent) { let sent = Sent(); return (SettingsStore(saved: text) { t, save in sent.text = t; sent.list.append((SettingsStore.decode(t)!, save)) }, sent) }
        var s = Settings(); s.keep = KeepSpan(0); s.keepApart = ["cpu": KeepSpan(30)]; let good = try #require(SettingsStore.encode(s))
        #expect(open(good).0.knowsKeep && open(good).0.value == s && open(#"{"panelRows":9}"#).0.knowsKeep, "0.0.3 的存档里没有这一项，那时一律一年")
        for bad in [nil, "", "{", #"{"keep":"改过写法","keepApart":{}}"#, #"{"keep":{"days":0,"isOwn":false},"keepApart":{"cpu":"改过写法"}}"#] {
            let (lost, sent) = open(bad), other = open(good).0; #expect(!lost.knowsKeep, "\(bad ?? "没有")")
            // 没读到的那边改了别的，发给读得好好的那边
            lost.edit { $0.panelRows = 9 }; #expect(!lost.knowsKeep && !sent.text.contains("keep")); other.hear(sent.text); #expect(other.value.panelRows == 9 && other.value.keep == s.keep && other.value.keepApart == s.keepApart)
            // 真去选了，才算数
            lost.edit { $0.keep = KeepSpan(90) }; #expect(lost.knowsKeep); other.hear(sent.text); #expect(other.value.keep == KeepSpan(90))
        }
        // 反过来，好好的那边说了，没读到的那边就知道了
        let late = open(nil).0; late.hear(good); #expect(late.knowsKeep && late.value == s)
    }
    @Test func 不要了的人不再叫() {
        final class Owner {}; let (store, _) = rig(); var n = 0, owner: Owner? = Owner(); store.watch(owner!) { _, _ in n += 1 }; store.edit { $0.panelRows = 9 }; owner = nil; store.edit { $0.panelRows = 10 }; #expect(n == 1)
    }

    /// 旧存档里没有主时区，是跟着系统
    @Test func 主时区_跟着存档走() throws {
        #expect(try #require(SettingsStore.decode(#"{"panelRows":9}"#)).homeCity == nil); var s = Settings(); s.panelRows = 9; s.homeCity = City("Asia/Shanghai", name: "北京"); let text = try #require(SettingsStore.encode(s)); #expect(SettingsStore.decode(text) == s)
        // 导入带着它，恢复默认就回到跟着系统
        var new = Settings(); new.replace(with: s); #expect(new.homeCity == s.homeCity); new.replace(with: Settings()); #expect(new.homeCity == nil)
    }
    /// 没选过的按系统首选语言挑；选过的、存过的一律照旧。恢复默认也按语言挑
    @Test func 延迟测到哪_没选过才按语言() throws {
        #expect(PingTarget.usual(["zh-Hans-CN", "en-US"]) == .aliyun && PingTarget.usual(["zh-Hant-TW"]) == .aliyun && PingTarget.usual(["en-US", "zh-Hans"]) == .cloudflare && PingTarget.usual(["ja-JP"]) == .cloudflare && PingTarget.usual([]) == .cloudflare)
        #expect(Settings().ping == PingTarget.usual()); for t in PingTarget.allCases { var s = Settings(); s.ping = t; s.panelRows = 9; let text = try #require(SettingsStore.encode(s)); #expect(text.contains(#""ping":"\#(t.rawValue)""#) && SettingsStore.decode(text)?.ping == t); s.replace(with: Settings()); #expect(s.ping == PingTarget.usual()) }
    }
    /// 旧版软件读到新版的存档：不认得的那一项跳过，别的都在
    @Test func 多出来不认得的_别的一样不丢() throws {
        var s = Settings(); s.panelRows = 9; s.keep = KeepSpan(0); s.cities = [City("Asia/Tokyo")]; let text = String(try #require(SettingsStore.encode(s)).dropLast()) + #","以后的主时区":{"zone":"Asia/Shanghai"}}"#; #expect(SettingsStore.decode(text) == s)
        #expect(SettingsStore.decode(text.replacing(#""panelRows":9,"#, with: "")).map { $0.cities == s.cities && $0.keep == s.keep } == true, "还少了一项的，也一样")
    }
    /// 一到四样，同一种只留前面那个，空的就是自动。存档里、当场改的都收拾；小巧和全看各记一份
    @Test func 岛平时显示的_收拾成能用的() throws {
        func read(_ list: String) throws -> [Rest]? { try #require(SettingsStore.decode(#"{"islandRestSmall":[\#(list)]}"#)).islandRestSmall }; func k(_ s: String...) -> String { s.map { #"{"kind":"\#($0)"}"# }.joined(separator: ",") }
        #expect(try read("") == nil && read(k("以后才有的")) == nil && SettingsStore.decode("{}")?.islandRestSmall == nil); #expect(try read(k("gpu", "cpu", "gpu", "time")) == [Rest(.gpu), Rest(.cpu), Rest(.time)] && read(k("disk", "disk", "cpu", "gpu", "time", "battery"))?.map(\.kind) == [.disk, .cpu, .gpu, .time])
        let store = SettingsStore(inMemory: Settings()); store.edit { $0.islandRest = [Rest(.network)]; $0.islandWidth = .wide; $0.islandRest = Rest.Kind.allCases.map { Rest($0) } }
        #expect(store.value.islandRestSmall == [Rest(.network)] && store.value.islandRest?.count == Rest.most && store.value.islandRestWide == store.value.islandRest); store.edit { $0.islandRest = [] }; #expect(store.value.islandRest == nil && store.value.islandRestSmall != nil)
    }
    /// 没自己定过时：挑谁一个先后，挑好了怎么排又一个
    @Test func 平时显示自动放哪几样() {
        func auto(_ n: Int, _ items: Set<Settings.Item> = Set(Settings.Item.allCases), seen: Set<Settings.Item> = []) -> [Rest.Kind] { Rest.auto(n, from: items, seen: seen).map(\.kind) }
        #expect((0...4).map { auto($0) } == [[], [.temperature], [.temperature, .network], [.temperature, .cpu, .network], [.temperature, .cpu, .memory, .network]], "少放一样，去掉的是最不要紧的，不是排在最后的")
        #expect(auto(2, seen: [.temperature, .cpu]) == [.memory, .network], "图标上有的跳过，往后补一样"); #expect(auto(2, [.cpu, .who], seen: [.cpu]) == [.cpu], "图标上全都有就照旧，“谁在用”不算"); #expect(auto(4, [.disk]) == [.disk] && auto(2, [.who]).isEmpty && auto(2, []).isEmpty)
    }
    /// 0.0.5 以前能放一座城市到图标、岛和球上
    @Test func 放到外面的城市_换成平时显示的时间() throws {
        func read(_ more: String, _ outside: String = "旧金山") throws -> Settings { try #require(SettingsStore.decode(#"{"cities":[{"zone":"Asia/Tokyo"},{"zone":"America/Los_Angeles","name":"旧金山"}],"cityOutside":"\#(outside)"\#(more)}"#)) }
        let there = City("America/Los_Angeles", name: "旧金山"), time = Rest(.time, town: .city(there)), s = try read("")
        #expect(s.islandRestSmall == [Rest(.temperature), Rest(.network), time] && s.islandRestWide == [Rest(.temperature), Rest(.cpu), Rest(.network), time], "一共不超过四样，挤掉最不要紧的"); #expect(s.ballRest == Rest(.temperature) && s.iconParts.isEmpty)
        #expect(try read("", "Asia/Tokyo").islandRestSmall?.last?.town == .city(City("Asia/Tokyo")) && read("", "America/Los_Angeles").islandRestSmall?.last == time, "再早记的是时区"); #expect(try read("", "没有这座").islandRestSmall == nil && SettingsStore.decode(#"{"cities":[{"zone":"Asia/Tokyo"}]}"#)?.islandRestWide == nil)
        #expect(try read(#","off":["temperature","cpu"]"#).islandRestSmall == [Rest(.memory), Rest(.network), time]); #expect(try read(#","off":[\#(Topic.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ","))]"#).islandRestWide == [Rest(.temperature), time], "读数全关了写温度")
        // 同一个时区的两座分得开：先按 id 认，没起名字的那座 id 就是时区
        #expect(try #require(SettingsStore.decode(#"{"cities":[{"zone":"America/Los_Angeles","name":"旧金山"},{"zone":"America/Los_Angeles"}],"cityOutside":"America/Los_Angeles"}"#)).islandRestSmall?.last?.town == .city(City("America/Los_Angeles")))
        func icon(_ n: Int, _ style: String = "custom") throws -> [IconPart] { let parts = String(decoding: try JSONEncoder().encode(Array(repeating: IconPart(.cpu), count: n)), as: UTF8.self); return try read(#","icon":"\#(style)","iconParts":\#(parts)"#).iconParts }
        #expect(try icon(3) == Array(repeating: IconPart(.cpu), count: 3) + [IconPart(.time, town: .city(there), isNamed: true)]); #expect(try icon(4).count == 4 && icon(0).isEmpty && icon(2, "numbers").count == 2, "满了、没拼过、没在用的不加")
        // 存过再读，还是那几样；已经定过的不盖掉
        let kept = try #require(SettingsStore.encode(s)); #expect(SettingsStore.decode(kept) == s); #expect(try read(#","islandRestSmall":[{"kind":"gpu"}]"#).islandRestSmall == [Rest(.gpu)])
    }
    @Test func 以前的两个页名走读数() { #expect(WindowPage.called("modules") == .reads && WindowPage.called("refresh") == .reads && WindowPage.called("clock") == .clock && WindowPage.called("没有这页") == nil) }
}
