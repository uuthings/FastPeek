import AppKit
#if DEBUG
@testable import BodyPage
#else
import BodyPage
#endif
import Core
import Fixture
import Kit
import PreviewHost

// 机身页的预览。除了共用的 --theme --scale --shot，还有：
//
//   --st low         快见底；平时是 idle，干重活是 busy
//   --view use       看占用，不写就是看温度
//   --pick GPU       选中哪个零件，写表里的中文名字
//   --hover 硬盘      鼠标停在哪一行
//   --over 100       鼠标停在今天的曲线上，从左数几点
//   --past 库.sqlite  今天的曲线从这份历史库里读。preview-window 出过图以后，临时目录里有它造的 fastpeek-past-*.sqlite
//   --mac air        换一台没画过底图的电脑：air、mini、studio、max
//   --lost           传感器都读不到
//   --blank          刚打开，什么都还没读到
//   --off            温度模块关着
//   --ports          左右雷雳口上接着用电的外设（调试版才有）；--ports right 是只有右边接着东西
//   --temps cpu=101,gpu=79,TW0P=64   换掉几处的温度，看圈怎么走
//   --live           数每秒都变，量占用用

Preview.run { p in
    #if DEBUG
    // 外设用多少瓦还没有信得过的读数，先写两个假的
    if let side = p["ports"] { Part.Side.supply = { s, _ in s == .right ? 14 : side == "right" ? nil : 2.5 } }
    #endif
    let feed = p.feed, ink = Ink.window(dark: p.ink.isDark); Samples.fill(feed, p.fixture, mac: p["mac"], lost: p["lost"] != nil, past: p["past"]); if p["off"] != nil { var s = feed.now; Samples.cool(&s); feed.load(s, trail: feed.trail, procs: Procs(), day: feed.day) }
    if let list = p["temps"] { var s = feed.now; Samples.heat(&s, list); feed.push(s) }
    if p["blank"] != nil { feed.load(Snapshot(), trail: Trail(), procs: Procs(), day: Day(start: Date(), end: Date())) }
    var set = Settings(); if p["off"] != nil { set.off = [.temperature] }
    let pane = BodyPane(feed: feed, ink: ink, store: SettingsStore(inMemory: set)); pane.layer!.backgroundColor = ink.page; pane.onHistory = { print("看历史：\($0.rawValue)") }
    pane.refresh(feed)
    // 名字都写中文的，换了语言也找得到
    if p["view"] == "use" { _ = pane.named(L("占用"))?.accessibilityPerformPress() }
    if let n = p["pick"] { _ = pane.named(L(n))?.accessibilityPerformPress() }
    if let n = p["hover"] { pane.named(L(n))?.over(true) }
    #if DEBUG
    // 只有调试版看得到库里面的东西
    if let x = p["over"].flatMap(Double.init) { pane.refresh(feed); pane.pointCurve(x) }
    #endif

    // 预览的壳每秒把原来的数再推一遍，这里接着推一份动过的
    var turning = false; if p["live"] != nil { feed.on(.tick, pane) { if !turning { turning = true; feed.push(Samples.shake(feed.now)); turning = false } } }
    return pane
}
