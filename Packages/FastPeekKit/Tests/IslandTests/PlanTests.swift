import Foundation
import Testing
@testable import Core
@testable import Island
import Kit

private let notch = CGSize(width: 184, height: 32)
private func plan(_ e: Edge, wide: Bool = false, notch n: CGSize? = nil, _ items: Set<Item>? = nil) -> Plan { Plan(items: items ?? (wide ? Settings().islandWide : Settings().islandSmall), wide: wide, edge: e, notch: n) }

/// 尺寸对的是 docs/04 的两张表，那是从定稿里量的
@Suite struct 岛多大 {
    @Test func 小巧() {
        let t = plan(.top, notch: notch); #expect(2 * t.wings.reach == 356 && t.wings.height == 32); #expect(t.open == CGSize(width: 436, height: 168)); #expect(t.alert == CGSize(width: 472, height: 136))
        for e in [Edge.left, .right] { let s = plan(e); #expect(s.compact == CGSize(width: 46, height: 96)); #expect(s.open == CGSize(width: 220, height: 224)); #expect(s.alert == CGSize(width: 250, height: 138)) }
        let b = plan(.bottom); #expect(b.compact == CGSize(width: 148, height: 30)); #expect(b.open == CGSize(width: 436, height: 158)); #expect(b.alert == CGSize(width: 472, height: 116))
    }
    @Test func 全看() {
        let t = plan(.top, wide: true, notch: notch); #expect(2 * t.wings.reach == 488 && t.wings.height == 32); #expect(t.open == CGSize(width: 840, height: 188)); #expect(t.alert == CGSize(width: 488, height: 136))
        let s = plan(.left, wide: true); #expect(s.compact == CGSize(width: 46, height: 180)); #expect(s.open == CGSize(width: 356, height: 404))
        let b = plan(.bottom, wide: true); #expect(b.compact == CGSize(width: 282, height: 30)); #expect(b.open == CGSize(width: 840, height: 188))
    }
    @Test func 没有刘海时顶边和底边一样大() { for wide in [false, true] { let t = plan(.top, wide: wide), b = plan(.bottom, wide: wide); #expect(t.open == b.open && CGSize(width: 2 * t.wings.reach, height: t.wings.height) == b.compact) } }
    /// “只有字”的字伸得远，展开以后不比它窄
    @Test func 只有字的小巧展开宽一截() {
        var p = plan(.top, notch: notch); p.style = .bare; p.icon = [.temperature]; #expect(p.open.width == 468); p.wide = true; p.items = Settings().islandWide; #expect(p.open.width == 840); p.notch = nil; p.wide = false; p.items = Settings().islandSmall; #expect(p.open.width == 436, "没有刘海，字就在正中间")
        p.edge = .bottom; #expect(p.open.width == 436 && p.compact.width == 148, "贴在别的边上，三种一个样")
    }
    /// 全看只挑一两样：左上角写不下整句时短写，再少也有 372 宽
    @Test func 全看挑得少时左上角短写() {
        for (items, w, isLong) in [([Item.cpu], 372.0, false), ([.temperature], 372, false), ([.cpu, .gpu], 372, false), ([.temperature, .who], 372, false), ([.temperature, .cpu, .gpu, .who], 508, true), ([.temperature, .cpu, .memory, .disk], 506, true)] as [(Set<Item>, Double, Bool)] { let p = plan(.top, wide: true, notch: notch, items); #expect(p.open.width == w && p.isLong == isLong, "\(items) \(p.open.width)") }
        #expect(plan(.bottom, wide: true, [.temperature]).isLong, "上面没有刘海，不用短写"); #expect(!plan(.top, wide: true, notch: notch, [.temperature, .cpu, .who]).isLong == (plan(.top, wide: true, notch: notch, [.temperature, .cpu, .who]).open.width < 492))
    }
    @Test func 自动时按顺序取() {
        #expect(plan(.bottom).bits == [.item(.temperature), .item(.network)]); #expect(plan(.bottom, wide: true).bits == [.item(.temperature), .item(.cpu), .item(.memory), .item(.network)])
        #expect(plan(.bottom, [.disk, .gpu, .who, .battery]).bits == [.item(.gpu), .item(.battery)])
    }
    @Test func 全看的格子放在定稿的位置() {
        func at(_ p: Plan) -> [Item: CGPoint] { Dictionary(uniqueKeysWithValues: p.spots.map { ($0.0, $0.1) }) }
        let t = at(plan(.top, wide: true, notch: notch))
        #expect(t[.temperature] == CGPoint(x: 26, y: 44)); #expect(t[.cpu] == CGPoint(x: 176, y: 44)); #expect(t[.gpu] == CGPoint(x: 176, y: 116)); #expect(t[.battery] == CGPoint(x: 508, y: 116)); #expect(t[.who] == CGPoint(x: 674, y: 44))
        let s = at(plan(.left, wide: true))
        #expect(s[.who] == CGPoint(x: 192, y: 44)); #expect(s[.cpu] == CGPoint(x: 26, y: 188)); #expect(s[.battery] == CGPoint(x: 192, y: 332))
    }
    /// 八样随便挑，只要还有一样读数：不重叠、不出界、刘海两边够宽
    @Test func 随便怎么挑都放得下() {
        let all = Item.allCases
        for mask in 1..<(1 << all.count) {
            let items = Set(all.indices.filter { mask >> $0 & 1 == 1 }.map { all[$0] }); if items == [.who] { continue }
            for e in Edge.allCases { for wide in [false, true] {
                let p = plan(e, wide: wide, notch: e == .top ? notch : nil, items), box = CGRect(origin: .zero, size: p.open)
                #expect(e.isSide || p.open.width >= (e == .top ? 2 * p.wings.reach : p.compact.width)); #expect(!p.bits.isEmpty); #expect(p.compact.width >= 46 && p.open.width.truncatingRemainder(dividingBy: 2) == 0)
                if e == .top, wide { #expect((p.open.width - notch.width) / 2 >= (p.isLong ? 154 : 93), "左上角那句放不下") }
                guard wide else { #expect(p.rowWidth <= p.open.width - 48 || e.isSide); continue }
                let rects = p.spots.map { i, o in CGRect(origin: o, size: i == .temperature ? CGSize(width: 122, height: 122) : i == .who ? CGSize(width: e.isSide ? 138 : 140, height: 122) : Plan.cell) }
                #expect(rects.count == items.count); #expect(rects.map(\.maxY).max()! + 22 == p.open.height, "\(items) \(e)")
                for (n, a) in rects.enumerated() { #expect(box.insetBy(dx: 24, dy: 0).contains(a), "\(items) \(e) \(a)"); for b in rects[(n + 1)...] { #expect(!a.intersects(b)) } }
            } }
        }
    }
}

/// 某座城市的一处时间
func hour(_ name: String = "某城", _ hours: HourStyle = .h24, isNamed: Bool = true, zone: String = "Asia/Tokyo") -> Clock { var s = Settings(); s.hours = hours; return Clock(.city(City(zone, name: name)), isNamed: isNamed, s) }
let farTown = "名字特别长的一个城市"

@Suite struct 写出来的时间 {
    @Test func 哪几处要写() {
        var s = Settings(); #expect(Clocks(s) == Clocks(Settings()) && Clocks(s).island == nil && Clocks(s).ball == nil && Clocks(s).home == nil)
        s.islandRest = [Rest(.cpu), Rest(.time, town: .city(City("Asia/Tokyo")))]; s.ballRest = Rest(.time, town: .here, isNamed: false); var c = Clocks(s)
        #expect(c.island?.zone.identifier == "Asia/Tokyo" && c.island?.name == "东京" && c.ball?.name == "" && c.ball?.zone == HomeZone.system && c.home == nil, "跟着系统时不写主时区")
        s.homeCity = City("Asia/Tokyo"); s.islandWidth = s.islandWidth == .wide ? .small : .wide; c = Clocks(s); #expect(c.home?.name == "东京" && c.island == nil, "小巧和全看各定各的")
    }
    @Test func 十二小时制多一截上午下午() {
        let t = Date(timeIntervalSince1970: 1_798_000_000), a = hour(), b = hour("某城", .h12)         // 东京 2026-12-23 13:26
        #expect(a.amount(t) == Amount("13:26") && b.amount(t) == Amount("1:26", L("下午"))); #expect(b.width > a.width && hour(farTown).width < 150 && hour(isNamed: false).width < a.width)
        #expect(a.spoken(t) == "某城 13:26" && hour("某城", .h12, isNamed: false).spoken(t) == L("时间") + " 下午 1:26")
    }
    /// 一天里每个钟点写出来的都不超过留的宽度；钟点没换时宽窄一点不差，数字就不会晃
    @Test func 钟在走时宽窄不变() {
        let day = Date(timeIntervalSince1970: 1_798_000_000 - 1_798_000_000.truncatingRemainder(dividingBy: 86400))
        for hours in [HourStyle.h24, .h12] { for name in ["某城", "Los Angeles", farTown] { for isNamed in [true, false] {
            let c = hour(name, hours, isNamed: isNamed)
            for h in 0..<24 { let all = (0..<60).map { TextLine(c.line(day.addingTimeInterval(Double(h * 3600 + $0 * 60)), .island)).width }; #expect(all.allSatisfy { $0 == all[0] } && all[0] <= c.width, "\(name) \(h) 点 \(all[0])，留了 \(c.width)") }
        } } }
    }
}

/// 自己定了平时显示哪几样。没定过的在上面和《两截怎么摆》里
@Suite struct 自己定的平时显示 {
    @Test func 照他的先后不照自动的() {
        var p = plan(.bottom, notch: nil); p.rests = [.network, .time, .disk]; p.clock = hour(); p.fresh = "1.2"; #expect(p.bits == [.item(.network), .item(.time), .item(.disk), .fresh], "小巧也能放三样，展开后没挑的也照放")
        #expect(p.compact.width == 14 * 5 + 62 + p.clock!.width + 52 + 12); p.edge = .left; #expect(p.compact == CGSize(width: 46, height: 12 + 42 * 3 + 24))
        for n in 1...4 { p.fresh = nil; p.rests = Array([.time, .cpu, .gpu, .memory].prefix(n)); #expect(p.compact == CGSize(width: 46, height: 12 + 42 * n)) }
    }
    /// 设置里没动过时，设置页亮着的、岛上放着的是同一份
    @Test func 自动放的和设置页亮着的一样() {
        var s = Settings(); s.iconOn = true; s.icon = .temperature; func auto(_ onTop: Bool, _ battery: Bool = true) -> [Rest.Kind] { s.autoRest(battery: battery, onTop: onTop).map(\.kind) }
        s.islandWidth = .small; #expect(auto(true) == [.temperature, .network] && auto(false) == auto(true)); s.islandStyle = .bare; #expect(auto(true) == [.cpu, .network] && auto(false) == [.temperature, .network], "“只有字”贴着上边时跳过图标上有的")
        s.iconOn = false; #expect(auto(true) == [.temperature, .network]); s.islandWidth = .wide; #expect(auto(true) == [.temperature, .cpu, .memory, .network]); s.off = [.cpu, .network]; #expect(auto(true) == [.temperature, .gpu, .memory, .battery] && auto(true, false) == [.temperature, .gpu, .memory, .disk], "没有电池就轮到磁盘")
        s.off = Set(Topic.allCases); #expect(auto(true) == [.temperature], "全关了也留一样"); #expect(Rest.Kind.allCases.allSatisfy { !$0.name.isEmpty } && Rest.Kind.time.topic == nil)
    }
    @Test func 图标上一直写着哪几样() {
        var s = Settings(); s.icon = .temperature; #expect(s.iconItems == [.temperature]); s.icon = .custom; s.iconParts = [IconPart(.cpu), IconPart(.network)]; s.iconParts[1].hush = 1; #expect(s.iconItems == [.cpu], "网速低了会藏起来的不算")
        s.iconParts[1].hush = 0; #expect(s.iconItems == [.cpu, .network]); s.iconOn = false; #expect(s.iconItems.isEmpty)
    }
    /// 贴两侧那一小条只有 46 宽：下载省掉 B，满 100 不带小数
    @Test func 窄处的下载() {
        func say(_ v: Double?) -> String { var s = Snapshot(); s.network.down = v; let a = s.brisk; return a.number + a.unit }; defer { Units.bits = false }
        #expect([0, 40_400, 999_400, 999_600, 2_000_000, 24_300_000, 99_960_000, 1.23e9].map(say) == ["0K/s", "40K/s", "999K/s", "1M/s", "2M/s", "24.3M/s", "100M/s", "1.2G/s"]); #expect(say(nil) == Snapshot.unknown.number)
        Units.bits = true; #expect([40_000, 3_000_000].map(say) == ["320Kb", "24Mb"])
    }
}

/// 自己选了主时区，展开后写那边几点
@Suite struct 展开后的主时区 {
    private func home(_ p: Plan, _ hours: HourStyle = .h12, _ name: String = "北京") -> Plan { var p = p; p.home = hour(name, hours); return p }
    @Test func 没选就不写收着也不写() { let p = plan(.top, notch: notch); #expect(!p.showsHome); for e in Edge.allCases { #expect(home(plan(e)).compact == plan(e).compact && home(plan(e)).bits == plan(e).bits) } }
    @Test func 小巧写在整机左边窄了就宽一截() {
        for e in [Edge.top, .bottom] { let p = plan(e, notch: e == .top ? notch : nil), q = home(p); #expect(q.showsHome && q.open == p.open, "默认几样时本来就写得下"); #expect(home(plan(e, [.cpu]), .h12, farTown).showsHome && home(plan(e, [.cpu]), .h12, farTown).open.width >= 48 + q.note) }
        let few = plan(.bottom, [.temperature, .who]); #expect(home(few, .h12, farTown).open.width > few.open.width)
        for e in [Edge.left, .right] { #expect(!home(plan(e)).showsHome, "写着最费电的，没地方了"); let p = plan(e, [.temperature, .cpu]); #expect(home(p, .h24).showsHome && !home(p, .h12, farTown).showsHome && home(p).open == p.open) }
    }
    /// 围着 184 宽的刘海，492 是最窄写得下“今天最高”的；窄一点的都不写
    @Test func 全看不到四百九十二宽不写() {
        for (items, w, on) in [([.temperature, .cpu, .gpu, .who], 508.0, true), ([.temperature, .cpu, .memory, .disk], 506, true), ([.temperature], 372, false), ([.cpu, .gpu], 372, false), ([.temperature, .who], 372, false)] as [(Set<Item>, Double, Bool)] { let p = home(plan(.top, wide: true, notch: notch, items), .h24); #expect(p.open.width == w && p.showsHome == on, "\(items) \(p.open.width)") }
        #expect(home(plan(.top, wide: true, notch: notch)).showsHome && home(plan(.top, wide: true)).showsHome && home(plan(.left, wide: true)).showsHome)
        for e in Edge.allCases { for i in Item.allCases where i != .who { let p = plan(e, wide: true, notch: e == .top ? notch : nil, [i]); #expect(home(p, .h12, farTown).open == p.open, "不为它变宽") } }
    }
}
