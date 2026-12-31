import AppKit
import Core
import Fixture
@testable import Kit
@testable import Panel
import PreviewHost

// 图标和面板的样张，和定稿里对应的那一块一样大，好叠着比：
//
//   preview-panel --show main --sel memory --st busy --theme dark --shot 图.png      主页。--centre cpu：读不到温度；--lack：没有电池和风扇；--empty：什么都读不到；--city Asia/Tokyo,Europe/London：加几个城市，--home Asia/Shanghai：主时区定在哪（电脑在哪用 TZ=… 装），--sec：写秒；--off gpu,disk：关掉哪几类；--rows 8：列几个；--percore：按一个核算；--unit f：华氏；--over 2：鼠标停在名单第二行，--over disk：停在上半截的这一项；--ask 2：点了第二行的“退出”，再加 --force 是“强制退出”，加 --many 是好几个同名的工具合成的一行
//   preview-panel --show pane …                                                     连圆角、细边和阴影，四周多 40。--fresh 0.2.0：有新版时最上面多一条，--updated 0.2.0：刚换上新版；--paused：暂停时也多一条；再加 --empty：刚开起来就暂停着，还没有读过数
//   preview-panel --show alert --st busy --theme dark                               图标下面的提醒小卡，连影子，四周多 64。--kind 是哪一种：heat（不写就是它）、memory、disk、runaway、offline、low、full、moved，或者自己加的读数 fan、download……；--who 说的是谁，--value 响的时候是多少
//   preview-panel --show reel --sel cpu --rows 8 --height 165 [--down 30] [--over 2]    细项里自己滚的名单，给它 165 高；--down 往下滚了 30
//   preview-panel --show icon --style four --bar dark [--open 1] --shot 图.png       菜单栏图标，连垫底一起，24 高。--tint always：一直上色；--city Asia/Tokyo：时间那块写哪座城市（here 是本机），--named：前面写上名字；--h12：12 小时制；--sec：写秒；--paused：暂停；--fresh：后面跟一个有新版的小箭头
//   preview-panel --show icon --own cpu/cores/1/word+text//0///占用\ {CPU} …        自己拼的，几块用 + 连。一块依次写：看什么/画成什么/写不写数字/名字/下面那行/一段文字
//   preview-panel --live 1 [--style cores] [--st busy]                              真的放到菜单栏上，数会动；从标准输入收命令，见 Live
if CommandLine.arguments.contains("--live") { Live.run() }

Preview.run { p in
    Units.fahrenheit = p["unit"] == "f"; let feed = p.feed, topic = p["sel"].flatMap(Topic.init) ?? MainPage.worst(feed.now)
    var s = feed.now
    if p["centre"] == "cpu" || p["empty"] != nil { s.cpu.temperature = nil }
    if p["lack"] != nil { s.battery = nil; s.fans = [] }
    if p["empty"] != nil { let t = s.time, b = p["paused"] == nil ? s.battery : nil; s = Snapshot(); s.time = t; s.battery = b; feed.load(s, trail: Trail(), procs: Procs(), day: Day(start: t, end: t)) } else { feed.load(s, trail: feed.trail, procs: feed.procs, day: feed.day) }

    if p.show == "icon" {
        var v = Settings(); v.icon = p["style"].flatMap(Settings.IconStyle.init) ?? .temperature; v.iconTint = p["tint"].flatMap(IconTint.init) ?? .whenHot; v.paused = p["paused"] != nil; v.hours = p["h12"] != nil ? .h12 : .h24; v.clockSeconds = p["sec"] != nil
        if let own = p["own"] { v.icon = .custom; v.iconParts = own.split(separator: "+").map(part) }
        for i in v.iconParts.indices { if let z = p["city"] { v.iconParts[i].town = z == "here" ? .here : .city(City(z)) }; v.iconParts[i].isNamed = p["named"] != nil }
        return IconSample(v, feed, dark: p["bar"] == "dark", open: p["open"] != nil, isFresh: p["fresh"] != nil, scale: CGFloat(Double(p["scale"] ?? "2") ?? 2))
    }
    if p.show == "alert" {
        let card = AlertCard(alert(p["kind"] ?? "heat", who: p["who"] ?? "", value: p["value"].flatMap(Double.init) ?? 20, feed.now.time), feed, ink: p.ink), s = card.face.frame.size, m = Shell.around
        card.place(CGRect(x: m, y: m, width: s.width, height: s.height), on: CGRect(x: 0, y: 0, width: s.width + 2 * m, height: s.height + 2 * m)); return card.contentView as! Box
    }
    if p.show == "reel" {
        let list = ProcList(topic.rank, count: p["rows"].flatMap(Int.init) ?? 8, ink: p.ink), reel = Reel(list, ink: p.ink); reel.setFrameSize(NSSize(width: 400, height: Double(p["height"] ?? "") ?? 165)); reel.refresh(feed)
        if let y = p["down"].flatMap(Double.init) { reel.scroll.contentView.scroll(to: NSPoint(x: 0, y: y)) }; touch(reel, p["over"].flatMap(Int.init), nil, false); return reel
    }
    var v = Settings(); v.homeCity = p["home"].map { City($0) }; HomeZone.use(v); v.hours = p["h12"] != nil ? .h12 : .h24; v.clockSeconds = p["sec"] != nil; v.cities = (p["city"] ?? "").split(separator: ",").map { City(String($0)) }; v.off = Set((p["off"] ?? "").split(separator: ",").compactMap { Topic(rawValue: String($0)) })
    v.panelRows = p["rows"].flatMap(Int.init) ?? 5; v.perCoreCPU = p["percore"] != nil; v.paused = p["paused"] != nil
    let page = MainPage(feed: feed, ink: v.paused ? p.ink.paused : p.ink, lit: p.ink, act: PanelActions(), topic: topic, hint: p["hint"] != nil, settings: v)
    let ask = p["ask"].flatMap(Int.init), over = p["over"].flatMap(Int.init)
    if p["many"] != nil, let n = ask ?? over, let id = feed.top(topic.rank, n).last?.id, let i = feed.procs.all.firstIndex(where: { $0.id == id }) {
        var q = feed.procs, b = q.all[i]; b.name = "示例工具"; b.path = "/usr/local/bin/demo"; b.children = (0..<23).map { Proc(id: b.id + $0, name: b.name) }; q.all[i] = b; feed.load(feed.now, trail: feed.trail, procs: q, day: feed.day)
    }
    page.refresh(feed); if let t = p["over"].flatMap(Topic.init) { page.subviews.lazy.compactMap { $0 as? Press }.first { $0.accessibilityLabel()?.hasPrefix(t.name) == true }?.over(true) }
    if p.show != "pane" { touch(page, over, ask, p["force"] != nil); return page }
    let pane = Pane(ink: p.ink); pane.put(page, nil); if let b = p["paused"] != nil ? .paused(PanelController.halted(feed, .main)) : p["updated"].map({ Banner.updated($0.isEmpty ? "0.2.0" : $0) }) ?? p["fresh"].map({ .fresh($0.isEmpty ? "0.2.0" : $0) }) { pane.say(b) { $0.strip(p.ink) } }
    let h = CGFloat(Double(p["height"] ?? "") ?? Double(page.frame.height + pane.top))
    pane.place(CGRect(x: 40, y: 40, width: 400, height: h), on: CGRect(x: 0, y: 0, width: 480, height: h + 80)); touch(page, over, ask, p["force"] != nil); return pane.contentView as! Box
}

/// 六分钟前响的一条。kind 不是现成那几种的，当成自己加的读数
func alert(_ kind: String, who: String = "", value: Double = 20, _ now: Date) -> Alert {
    let t = now.addingTimeInterval(-360); if let k = Alert.Kind(rawValue: kind) { return Alert(k, who: who, value: value, since: t) }
    return Alert(.watch, who: who, value: value, since: t, watch: Watch(Watch.What(rawValue: kind) ?? .fan, above: true, value, minutes: 0))
}

/// 名单里：鼠标停在第 over 行；点第 ask 行的“退出”或“强制退出”
@MainActor func touch(_ v: NSView, _ over: Int?, _ ask: Int?, _ force: Bool) {
    guard let l = v as? ProcList else { return v.subviews.forEach { touch($0, over, ask, force) } }
    if let i = over, l.rows.indices.contains(i - 1) { l.point(l.convert(NSPoint(x: 40, y: l.rows[i - 1].frame.midY), to: nil)) }
    if let i = ask, l.rows.indices.contains(i - 1), l.rows[i - 1].buttons.count == 2 { l.rows[i - 1].buttons[force ? 1 : 0].onPress?() }
}

func part(_ s: Substring) -> IconPart {
    let a = s.split(separator: "/", omittingEmptySubsequences: false).map(String.init), at = { a.indices.contains($0) ? a[$0] : "" }
    return IconPart(.init(rawValue: at(0)) ?? .cpu, .init(rawValue: at(1)), number: at(2) != "0", tag: .init(rawValue: at(3)) ?? .none, second: .init(rawValue: at(4)) ?? .cpu, text: at(5))
}

/// 一个图标，底是定稿里菜单栏的颜色
final class IconSample: Box {
    init(_ v: Settings, _ feed: Feed, dark: Bool, open: Bool, isFresh: Bool, scale: CGFloat) {
        var maker = IconMaker(), face = maker.make(v, feed); face.isOpen = open; face.isFresh = isFresh
        super.init(CGRect(x: 0, y: 0, width: face.width + 14, height: 24))
        layer?.backgroundColor = dark ? Ink.hex(0x1B232B) : Ink.hex(0xECEFF2)
        if open { let b = add(Layer()); b.frame = bounds; b.cornerRadius = 6; b.backgroundColor = BarInk.pad(dark: dark) }
        let w = Int(face.width * scale), h = Int(IconFace.height * scale)
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: scale, y: -scale); face.draw(c, dark: dark)
        let l = add(Layer()); l.frame = CGRect(x: 7, y: 1, width: face.width, height: IconFace.height); l.contents = c.makeImage()
    }
}
