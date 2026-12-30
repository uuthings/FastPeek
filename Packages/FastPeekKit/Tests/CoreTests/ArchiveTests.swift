import Foundation
import Testing
@testable import Core

/// 存的和读的不是同一版软件：少一项、多一种没见过的写法，都只影响那一处
@MainActor @Suite struct 读旧存档 {
    private typealias Object = [String: Any]
    /// 把设置存成 JSON，改几处再读回来
    private func reread(_ s: Settings, _ change: (inout Object) -> Void) throws -> Settings {
        let kept = try #require(SettingsStore.encode(s)); var d = try #require(JSONSerialization.jsonObject(with: Data(kept.utf8)) as? Object); change(&d)
        return try #require(SettingsStore.decode(String(decoding: JSONSerialization.data(withJSONObject: d), as: UTF8.self)))
    }
    private func each(_ d: inout Object, _ key: String, _ f: (Int, inout Object) -> Void) { d[key] = (d[key] as! [Object]).enumerated().map { var o = $1; f($0, &o); return o } }

    private var full: Settings {
        var s = Settings(); s.ballOn = true; s.off = [.gpu, .disk]
        s.cities = [City("Asia/Tokyo"), City("Europe/London", era: .hebrew)]; s.watches = [Watch(.cpu, above: true, 80, minutes: 3), Watch(.diskFree, above: false, 100, minutes: 1)]
        s.iconParts = [IconPart(.memory, .ring), IconPart(.network, .speed, hush: 20)]; s.islandRestSmall = [Rest(.cpu), Rest(.time, town: .here, isNamed: false)]; s.ballRest = Rest(.time, town: .city(City("Asia/Tokyo"))); s.keys = ["panel": HotKey(35, .option, "P"), "cpu": HotKey(8, .command, "C")]
        s.islandSeats = ["甲": .init(.left, 0.3), "乙": .init(.top, 0.6)]
        return s
    }

    @Test func 列表里一个读不懂_只丢那一个() throws {
        let s = full, r = try reread(s) { d in
            each(&d, "cities") { i, o in if i == 1 { o["era"] = "以后才有的历法" } }
            each(&d, "watches") { i, o in if i == 0 { o["what"] = "以后才有的读数" } }
            each(&d, "iconParts") { i, o in if i == 0 { o["picture"] = "以后才有的画法" } }
            each(&d, "islandRestSmall") { i, o in if i == 0 { o["kind"] = "以后才有的一样" } }; d["ballRest"] = ["kind": "以后才有的一样"]
            d["off"] = ["gpu", "以后才有的一类", "disk"]
            var k = d["keys"] as! Object; k["cpu"] = ["code": "不是数"]; d["keys"] = k
            var seats = d["islandSeats"] as! Object; seats["甲"] = ["edge": "角上", "at": 0.2]; d["islandSeats"] = seats
        }
        #expect(r.cities == [s.cities[0]] && r.watches == [s.watches[1]] && r.iconParts == [s.iconParts[1]] && r.off == s.off && r.ballOn)
        #expect(r.islandRestSmall == [s.islandRestSmall![1]] && r.ballRest == Rest(.temperature))
        #expect(r.keys == ["panel": s.keys["panel"]!] && r.islandSeats == ["乙": s.islandSeats["乙"]!])
    }
    @Test func 元素里少了后来加的项_照默认的补() throws {
        let s = full, r = try reread(s) { d in
            each(&d, "cities") { _, o in o["era"] = nil }; each(&d, "iconParts") { _, o in o["hush"] = nil; o["second"] = nil; o["town"] = nil; o["isNamed"] = nil }; each(&d, "islandRestSmall") { _, o in o["town"] = nil; o["isNamed"] = nil }; d["ballRest"] = ["kind": "gpu"]; each(&d, "watches") { _, o in o["minutes"] = nil }
            d["islandForm"] = ["radius": 30]; d["ballForm"] = ["radius": "不是数", "base": 9]
        }
        #expect(r.cities.map(\.zone) == s.cities.map(\.zone) && r.cities[1].era == .gregorian && r.watches.map(\.what) == s.watches.map(\.what))
        #expect(r.iconParts.map(\.picture) == s.iconParts.map(\.picture) && r.iconParts[1].hush == 0 && r.keys == s.keys)
        #expect(r.iconParts.allSatisfy { $0.town == .home && !$0.isNamed } && r.islandRestSmall == [Rest(.cpu), Rest(.time)] && r.ballRest == Rest(.gpu))
        #expect(r.islandForm == .init(radius: 30, base: 26) && r.ballForm == .init(radius: 22, base: 9))
    }
    /// 主时区平时空着，没有默认的可补。没有的时区、写法变了的，都回到跟着系统，别的一样不动
    @Test func 主时区读不懂_只丢它() throws {
        var s = full; s.homeCity = City("Asia/Tokyo", era: .japanese); #expect(try reread(s) { $0["off"] = ["gpu", "以后才有的一类", "disk"] } == s, "读得懂的留着")
        let bad: [Any] = [["zone": "没有/这儿", "era": "gregorian"], ["zone": "Asia/Tokyo", "era": "以后才有的历法"], ["place": [35.7, 139.7]], Object(), [Any](), "Asia/Tokyo", 7]
        for b in bad { #expect(try reread(s) { $0["homeCity"] = b } == full, "\(b)") }
        // 哪一项都一样：原来是一个数的，以后写成了别的样子
        for b in [Object(), [Any](), "九"] as [Any] { #expect(try reread(s) { $0["panelRows"] = b } == s, "\(b)") }
    }
    @Test func 同一版存的原样读回来() throws { #expect(try reread(full) { _ in } == full); #expect(SettingsStore.decode("不是 JSON") == nil) }

    @Test func 两个程序之间记着的_少一项也照读() {
        let id = "com.uuthings.fastpeek.test.\(UUID().uuidString)", file = URL.temporaryDirectory.appending(path: id), d = UserDefaults(suiteName: file.path)!
        defer { d.removePersistentDomain(forName: file.path); try? FileManager.default.removeItem(atPath: file.path + ".plist") }
        d.set(#"{"localNetwork":"allowed"}"#, forKey: AgentState.channel)
        let old = AgentLink(owner: true, id: id, defaults: d).state; #expect(old.localNetwork == .allowed && !old.iconCut)
    }
    /// 图标挡没挡住只说眼下。带进存档的话，下次开起来明明看得见，也说挡住了
    @Test func 图标被挡住了不存盘() {
        var cut = AgentState(); cut.iconCut = true; #expect(cut.kept(from: AgentState()) == nil)
        var new = cut; new.localNetwork = .allowed; let kept = new.kept(from: cut); #expect(kept?.localNetwork == .allowed && kept?.iconCut == false)
    }
}
