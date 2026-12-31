import AppKit
import Fixture
import Kit
import Testing
@testable import BigWindow
@testable import Core

// 历史页：自定义看多长一段、点柱进去看某月某周某天、小卡换着看三样数

extension 大窗口 {
@Suite struct 自定义多长 {
    private func keep(_ days: Int, _ apart: [Keep: Int] = [:]) -> Settings { var s = Settings(); s.keep = KeepSpan(days); s.keepApart = Dictionary(uniqueKeysWithValues: apart.map { ($0.key.rawValue, KeepSpan($0.value)) }); return s }

    /// 照能画成曲线的八类里留得最长的那一类。软件排名、压力测试留多久不算
    @Test func 最多填到几() {
        func most(_ s: Settings) -> [Int] { Own.Unit.allCases.map { Own.most($0, s) } }
        #expect(most(keep(365)) == [365, 8760, 9999] && most(keep(30)) == [30, 720, 9999] && most(keep(1)) == [1, 24, 1440] && most(keep(0)) == [9999, 9999, 9999] && most(keep(9999)) == [9999, 9999, 9999])
        #expect(most(keep(30, [.battery: 90]))[0] == 90 && most(keep(30, [.gpu: 0]))[0] == 9999 && most(keep(30, [.apps: 365]))[0] == 30 && most(keep(30, [.stress: 0]))[0] == 30, "分开设的也算，软件排名和压力测试不算")
        #expect(most(keep(365, Dictionary(uniqueKeysWithValues: Kind.allCases.map { ($0.keep, 7) })))[0] == 7, "八类都单独改短了，总的那个不算")
        #expect(Own(400).fit(keep(365)) == Own(365) && Own(9999, .hour).fit(keep(30)) == Own(720, .hour) && Own(3).fit(keep(365)) == Own(3) && Own(9999).fit(keep(0)) == Own(9999))
    }
    @Test func 怎么说() {
        #expect([Own(1), Own(3), Own(1, .hour), Own(24, .hour), Own(1, .minute), Own(90, .minute)].map(\.text) == ["1 天", "3 天", "1 小时", "24 小时", "1 分钟", "90 分钟"]); #expect(Reach.last(Own(3)).best(low: false) == "近 3 天最高" && Period.day.reach(Own()).best(low: true) == "近 24 小时最低" && Reach.all.best(low: false) == "历史最高")
        #expect(Period.allCases.map(\.name) == ["6 小时", "24 小时", "7 天", "30 天", "全部", "自定义"] && HistoryPane.Kept().period == .day)
    }
    /// 大窗口一关，这个程序就退了，填过的得写下来。被人改坏了的当没填过
    @Test func 填过的下次还在() {
        #expect(Own.memory == nil && Own.load() == Own(3), "测试里不许真的存"); var saved: String?; Own.memory = ({ saved }, { saved = $0 }); defer { Own.memory = nil }; #expect(Own.load() == Own(3))
        for x in [Own(400), Own(9999, .hour), Own(1, .minute)] { x.save(); #expect(Own.load() == x && HistoryPane.Kept().own == x) }; #expect(saved == "1m")
        for bad in ["", "d", "3", "3y", "0d", "-2d", "99999d", "1.5h", "三d"] { saved = bad; #expect(Own.load() == Own(3), "\(bad)") }
    }

    // MARK: 那一格

    private func box(_ n: Int = 3) -> (CountEntry, NSWindow, () -> [String]) {
        var got: [String] = []; let e = CountEntry(ink: light); e.value = n; e.take = { [unowned e] n, many in got.append("\(n)" + (many ? "多" : "")); e.value = n }
        let w = NSWindow(contentRect: e.frame, styleMask: .borderless, backing: .buffered, defer: true); w.isReleasedWhenClosed = false; w.contentView = e; return (e, w, { got })
    }
    /// 真的放进窗口，用系统那块打字的地方打
    @Test func 只收数字_第五位打不进去() throws {
        let (e, w, got) = box(); e.focus(); let t = try #require(w.fieldEditor(false, for: e.input) as? NSTextView); func type(_ s: String) { for c in s { t.insertText(String(c), replacementRange: NSRange(location: NSNotFound, length: 0)) } }
        t.selectAll(nil); type("1a2天.3-4"); #expect(e.text == "1234"); type("5"); #expect(e.text == "1234" && e.caret == 4); e.caret = 2; type("9"); #expect(e.text == "1234" && e.caret == 2, "中间也插不进，光标留在原处")
        t.selectAll(nil); type("７０"); #expect(e.text == "70", "全角的收成半角"); w.makeFirstResponder(nil); #expect(got() == ["70"] && e.text == "70")
        // 没打字的点进来又离开，不算换
        e.focus(); w.makeFirstResponder(nil); #expect(e.text == "70")
        for blank in ["", "0", "00"] { e.focus(); t.selectAll(nil); if blank.isEmpty { t.deleteBackward(nil) } else { type(blank) }; #expect(e.text == blank); let n = got().count; w.makeFirstResponder(nil); #expect(e.text == "70" && got().count == n, "留空、填 0 回到上次的数") }
    }
    @Test func 粘贴来的超过四位_当成填多了_上下键加减一() throws {
        let (e, w, got) = box(); e.focus(); let t = try #require(w.fieldEditor(false, for: e.input) as? NSTextView); t.selectAll(nil); t.insertText("123456", replacementRange: NSRange(location: NSNotFound, length: 0)); #expect(e.text == "9999"); w.makeFirstResponder(nil); #expect(got() == ["9999多"])
        e.value = 2; #expect(e.text == "2"); #expect(e.onKey?(.up) == true && e.text == "3"); for _ in 0..<5 { _ = e.onKey?(.down) }; #expect(e.text == "1"); e.value = 9999; _ = e.onKey?(.up); #expect(e.text == "9999" && got().count == 1, "离开才算数"); #expect(e.onKey?(.enter) == false)
    }
}
}

extension 大窗口.历史页 {
    fileprivate var c: Calendar { .current }
    /// 几天前的几点
    fileprivate func day(_ back: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date { c.date(bySettingHour: hour, minute: minute, second: 0, of: c.date(byAdding: .day, value: -back, to: now)!)! }
    fileprivate func name(_ kind: Part.Kind, _ t: Date, _ z: Date? = nil, year: Bool = true) -> String { Part(kind, t, z ?? t).name(now: now, year: year) }
    fileprivate func field(_ p: NSView) -> CountEntry? { all(p).compactMap { $0 as? CountEntry }.first }
    fileprivate func back(_ p: NSView) -> NSView? { find(L("返回"), in: p).flatMap { $0.isHiddenOrHasHiddenAncestor ? nil : $0 } }
    /// “查看……”那个按钮。曲线上没有
    fileprivate func look(_ p: NSView) -> PushButton? { all(p).compactMap { $0 as? PushButton }.first { $0.text.hasPrefix(L("查看%@", "").trimmingCharacters(in: .whitespaces)) && !$0.isHiddenOrHasHiddenAncestor } }
    fileprivate func enter(_ p: NSView) { _ = look(p)?.accessibilityPerformPress() }
    fileprivate func leave(_ p: NSView) { _ = back(p)?.accessibilityPerformPress() }
    fileprivate var into: Int { HistoryPane.kept.into.count }
    /// 点第 i 根柱
    fileprivate func tap(_ i: Int, of n: Int, _ p: NSView) { let h = chart(p), w = h.subviews[0].layer!.sublayers!.first { !($0 is TextLine) && $0.frame.height == 1 }!.frame.width; h.choose(w * (CGFloat(i) + 0.5) / CGFloat(n)) }
    /// 八百天，每天中午一笔 45°；五百天前那天多几笔，八点最热
    func years(with: (inout Snapshot) -> Void = { _ in }) -> HistoryPane {
        library((0..<800).reversed().flatMap { d -> [(time: Date, temperature: Double)] in d == 500 ? [(day(d, 3, 10), 50), (day(d, 4, 10), 55), (day(d, 5, 10), 60), (day(d), 45), (day(d, 20, 10), 70)] : [(day(d), 45)] }, with: with)
    }

    // MARK: 点柱进去看

    @Test func 点柱看那个月_再看那一天_一层层退回来() throws {
        let p = years(), hot = day(500, 20, 10); press("全部", .radioButton, in: p); let first = said(chart(p)); #expect(first == "70°，" + When.moment(hot, now: now) && back(p) == nil && look(p)?.text == "查看 " + name(.month, hot), "\(first) \(look(p)?.text ?? "")")
        #expect(big(p).contains("，历史最高，")); enter(p); #expect(into == 1 && value("全部", .radioButton, in: p) == 1 && back(p) != nil && words(p).contains(name(.month, hot)) && words(p).contains("每天一柱，取最高值") && !words(p).contains { $0.contains("记录始于") }, "\(words(p))")
        #expect(said(chart(p)) == "70°，" + When.moment(hot, now: now, in: .inside) && big(p).hasPrefix("70°，\(When.moment(hot, now: now))，当月最高，") && tiles(p)[0].accessibilityHelp() == "最高 70°" && look(p)?.text == "查看 " + name(.day, hot, year: false), "\(said(chart(p))) \(big(p)) \(look(p)?.text ?? "")")
        // 那一天早过三十天了，一小时一个点，从 0 点画到 24 点
        enter(p); #expect(into == 2 && look(p) == nil && words(p).contains(name(.day, hot)) && words(p).contains("每小时一个点，取最高值") && said(chart(p)) == "70°，20:10" && big(p).contains("，当天最高，") && words(p).contains("0:00") && words(p).contains("24:00"), "\(words(p))")
        #expect(words(p).contains("最热的两次") || words(p).contains("最热的三次"), "从这一天的点里挑：\(words(p))"); #expect(texts(p).contains("甲，9 W")); let w = chart(p); w.point(2); #expect(words(w).contains("没有记录") && words(w).contains("0:00 到 3:00"), "\(words(w))"); w.point(492 * 9 / 24); #expect(words(w).contains("6:00 到 12:00"), "\(words(w))"); w.point(490); #expect(words(w).contains("21:00 到 24:00"), "\(words(w))")
        leave(p); #expect(into == 1 && said(chart(p)) == "70°，" + When.moment(hot, now: now, in: .inside)); leave(p); #expect(into == 0 && back(p) == nil && said(chart(p)) == first && words(p).contains { $0.hasPrefix("每月一柱") })
        // 点右上角哪个都离开，点正亮着的也是
        for t in ["全部", "7 天"] { press("全部", .radioButton, in: p); enter(p); enter(p); #expect(into == 2); press(t, .radioButton, in: p); #expect(into == 0 && HistoryPane.kept.pin == nil && back(p) == nil && value(t, .radioButton, in: p) == 1) }
    }
    /// 退回来还选着原来那根，不管在里面点过什么。在里面换过读数的，选那个月里这一样最高的
    @Test func 退回来还选着原来那一根() throws {
        let busy = day(c.component(.day, from: day(500)) > 15 ? 505 : 495), p = years { s in if s.time == busy { s.cpu.user = 80 } }; press("全部", .radioButton, in: p); for _ in 0..<4 { key(123, chart(p)) }; let picked = said(chart(p)), pin = try #require(HistoryPane.kept.pin); #expect(picked.hasPrefix("45°")); enter(p); for _ in 0..<3 { key(123, chart(p)) }; leave(p); #expect(said(chart(p)) == picked && HistoryPane.kept.pin == pin)
        press("全部", .radioButton, in: p); press("7 天", .radioButton, in: p); press("全部", .radioButton, in: p); enter(p); press("CPU", .radioButton, in: p); #expect(into == 1 && HistoryPane.kept.pin == nil && title(p) == "CPU"); leave(p)
        let month = c.dateInterval(of: .month, for: day(500))!, t = try #require(HistoryPane.kept.pin?.point?.time); #expect(into == 0 && title(p) == "CPU" && month.contains(t) && t == busy && said(chart(p)).hasPrefix("8"), "\(said(chart(p)))")
    }
    /// 没有记录的柱：大数写横，写是哪一段，按钮按不动
    @Test func 点中没有记录的一根() throws {
        let p = library((0..<60).reversed().filter { !(20..<27).contains($0) }.map { (day($0), 45) }); press("30 天", .radioButton, in: p); tap(29 - 23, of: 30, p); #expect(HistoryPane.kept.pin == .void(c.startOfDay(for: day(23))))
        #expect(big(p).hasPrefix("—，\(name(.day, day(23)))，没有记录，平均 45°") && said(chart(p)) == "没有记录，" + name(.day, day(23), year: false) && words(p).filter { $0 == "没有记录" }.count == 2 && !words(p).contains("无占用记录"), "大数后面一句，耗电最高那张一句：\(big(p)) \(words(p))")
        let dash = try #require(all(p).flatMap { ($0.layer?.sublayers ?? []).compactMap { $0 as? TextLine } }.first { text($0) == "—" && !$0.isHidden }); #expect(dash.width > 25, "“—”和大数一样大：\(dash.width)")
        let b = try #require(look(p)); #expect(b.text.hasPrefix("查看") && b.isShut && !b.accessibilityPerformPress() && into == 0 && !b.isAccessibilityEnabled()); #expect(HistoryPane.kept.pin == .void(c.startOfDay(for: day(23))) && big(again(大窗口.历史页.forever)).hasPrefix("—，"), "重搭还选着")
        tap(29 - 5, of: 30, p); #expect(look(p)?.isShut == false); enter(p); #expect(into == 1 && said(chart(p)) == "45°，12:00" && !words(p).contains { $0.contains("一个点") }, "三十天以内的一分钟一个点")
    }
    /// 四小时一柱：那几个小时没有，那一天别的时候有，看的是一整天，按得动
    @Test func 四小时一柱_看的是那一整天() {
        let p = library((0..<7).reversed().flatMap { d in [(day(d, 9), 45), (day(d, 14), 50)] }); press("7 天", .radioButton, in: p); let n = 6 * 6 + 4 - 2; tap(4 + 6, of: n, p)        // 头一天前两格没开始记，不画
        #expect(big(p).hasPrefix("—，\(When.till(day(4, 0), day(4, 4), now: now))，没有记录") && look(p)?.isShut == false && look(p)?.text.hasSuffix(name(.day, day(4))) == true, "\(big(p)) \(look(p)?.text ?? "")"); enter(p); #expect(into == 1 && said(chart(p)) == "50°，14:00" && words(p).contains(name(.day, day(4))))
        leave(p); #expect(HistoryPane.kept.pin == .void(day(4, 0))); key(119, chart(p)); #expect(look(p)?.text == "查看今天"); enter(p); #expect(words(p).contains("现在") && !words(p).contains("24:00") && words(p).contains("今天"))
    }
    /// 看完一天，那一千多个点就不留着了；在最里面关窗口，也都放掉
    @Test func 看完的旧数放掉() {
        let left = NSHashTable<NSView>.weakObjects()
        autoreleasepool {
            let p = library([(day(3), 50)] + (0..<1200).reversed().map { (now - Double($0) * 60, 45) }); press("30 天", .radioButton, in: p); key(119, chart(p)); enter(p); #expect(into == 1 && chart(p).record!.points.count > 600)
            leave(p); #expect(chart(p).record!.points.count < 40); enter(p); all(p).forEach(left.add); #expect(into == 1 && left.count > 40); p.leave()
        }
        #expect(left.allObjects.isEmpty, "\(Set(left.allObjects.map { "\(type(of: $0))" }))")
    }
    /// 只有这一类没有的留在里面说一声；八类都没有了才退出来
    @Test func 里面没有这一类的留着_都没有了才退() {
        let p = years { s in if s.time < self.day(400) { s.battery = nil } }; press("全部", .radioButton, in: p); enter(p); press("电池", .radioButton, in: p)
        #expect(into == 1 && back(p) != nil && words(p).contains("没有记录") && !words(p).contains { $0.contains("已删除") || $0.contains("有记录后显示") } && chart(p).isHiddenOrHasHiddenAncestor && tiles(p).last?.accessibilityHelp() == "没有记录" && tiles(p)[0].accessibilityHelp() == "最高 70°" && look(p) == nil, "\(words(p))"); leave(p); #expect(into == 0 && !said(chart(p)).contains("没有记录"))
        press("温度", .radioButton, in: p); while !said(chart(p)).hasPrefix("70°") { key(123, chart(p)) }; enter(p); enter(p); #expect(into == 2); book.clear(Set(Keep.inHistory).subtracting([.apps])); for m in (0..<3).reversed() { var s = feed.now; s.time = now - Double(m) * 60; book.add(s) }; book.flush(); p.refresh(feed); #expect(into == 0 && back(p) == nil && said(chart(p)).hasPrefix("45°") && value("全部", .radioButton, in: p) == 1)
    }
    /// 保留时间改短了，点着的那一段没了：退到还有的那一层；填着的数跟着变短
    @Test func 保留时间改短了_退到外面_填的数跟着短() {
        let p = years(); press("全部", .radioButton, in: p); enter(p); enter(p); #expect(into == 2); let q = again(Settings()); #expect(into == 0 && said(chart(q)).hasPrefix("45°") && back(q) == nil && words(q).contains { $0.hasPrefix("每周一柱") })
        HistoryPane.kept.own = Own(800); press("自定义", .radioButton, in: q); #expect(HistoryPane.kept.own == Own(365) && field(q)?.text == "365"); var s = Settings(); s.keep = KeepSpan(30); #expect(field(again(s))?.text == "30" && HistoryPane.kept.own == Own(30))
    }
    /// 换页、换深浅色会重建：还在里面。从别处点“看历史”进来的，和关了窗口再打开的，在外面
    @Test func 重搭还在里面_从别处进来在外面() {
        let p = years(); press("全部", .radioButton, in: p); enter(p); enter(p); let was = words(chart(p)); let q = again(大窗口.历史页.forever); #expect(into == 2 && words(chart(q)) == was); leave(q); leave(q); #expect(into == 0 && said(chart(q)).hasPrefix("70°")); enter(q)
        HistoryPane.look(.gpu); let r = again(大窗口.历史页.forever); #expect(into == 0 && back(r) == nil && title(r) == "GPU" && value("全部", .radioButton, in: r) == 1); enter(r); #expect(into == 1); HistoryPane.forget(); #expect(into == 0 && HistoryPane.kept.period == .day && HistoryPane.kept.stat == .high)
    }
    /// 一周的柱看那七天；头一根只有一天的，直接看那天
    @Test func 一周一柱_看那七天() {
        let p = library((0..<64).reversed().map { (day($0), $0 == 10 ? 80 : $0 == 63 ? 90 : 45) }); press("全部", .radioButton, in: p); #expect(words(p).contains { $0.hasPrefix("每周一柱") } && look(p)?.text.hasSuffix(name(.day, day(63))) == true, "\(look(p)?.text ?? "")"); key(119, chart(p)); key(123, chart(p)); #expect(said(chart(p)).hasPrefix("80°")); let week = name(.week, day(13), day(7)); #expect(look(p)?.text.hasSuffix(week) == true, "\(look(p)?.text ?? "") \(week)")
        enter(p); #expect(into == 1 && words(p).contains(week) && words(p).contains("每 4 小时一柱，取最高值") && big(p).contains("，当周最高，"), "\(words(p))"); enter(p); #expect(into == 2 && words(p).contains(name(.day, day(10))) && big(p).contains("，当天最高，"))
    }

    // MARK: 小卡写哪个数

    @Test func 小卡换着写最高平均最低_大图不动() {
        let p = pane(300) { $0 == 100 ? 99 : 45 } with: { s, m in s.battery?.percent = m == 50 ? 20 : 80 }; func say(_ i: Int, _ p: NSView) -> String { tiles(p)[i].accessibilityHelp() ?? "" }; let was = (said(chart(p)), big(p)); #expect(say(0, p) == "最高 99°" && say(7, p) == "最高 80%")
        press("平均", .radioButton, in: p); #expect(say(0, p) == "平均 45°" && say(7, p) == "平均 80%" && words(tiles(p)[0]).contains("平均") && value("平均", .radioButton, in: p) == 1); press("最低", .radioButton, in: p); #expect(say(0, p) == "最低 45°" && say(7, p) == "最低 20%"); #expect(said(chart(p)) == was.0 && big(p) == was.1)
        // 换了页再回来还是它；关了窗口再打开是最高
        #expect(say(7, again()) == "最低 20%"); press("7 天", .radioButton, in: p); #expect(say(7, p) == "最低 20%"); HistoryPane.forget(); #expect(say(0, again()) == "最高 99°")
    }

    /// 那天九点才开机、十一点就关了：小卡上的曲线从 0 点画到 24 点，没有记录的贴着底边。大图也是
    @Test func 小卡的曲线_头上尾上没有记录的也画出来() throws {
        let p = library([(day(4), 45)] + (0...120).map { (day(3, 9, 0) + Double($0) * 60, 50) } + [(now, 45)]); press("30 天", .radioButton, in: p); tap(1, of: 5, p); enter(p); #expect(into == 1 && words(p).contains(name(.day, day(3))))
        func ends(_ v: NSView) -> CGRect? { all(v).compactMap { $0 as? Wave }.first.flatMap { w in lines(w.layer!).map(\.boundingBox).max { $0.width < $1.width } } }
        func lines(_ l: CALayer) -> [CGPath] { ((l as? CAShapeLayer).flatMap { $0.strokeColor == nil ? nil : $0.path }.map { [$0] } ?? []) + (l.mask.map(lines) ?? []) + (l.sublayers ?? []).flatMap(lines) }
        for v in tiles(p) as [NSView] + [chart(p)] { let e = try #require(ends(v)), w = try #require(all(v).compactMap { $0 as? Wave }.first).bounds.width; #expect(e.minX < 1 && e.maxX > w - 1, "\(v.accessibilityLabel() ?? "大图") \(e) 宽 \(w)") }
    }

    // MARK: 自定义

    @Test func 选中自定义_左边出来填几的() throws {
        let p = pane(3000); #expect(field(p) == nil); press("自定义", .radioButton, in: p); let f = try #require(field(p)), box = try #require(f.superview); #expect(f.text == "3" && f.frame.width == 52 && f.frame.height == 28 && value("天", .radioButton, in: box) == 1 && box.frame.height == 28 && words(box).contains("最近"))
        func fill(_ s: String) { f.text = s; f.finish() }; func toast() -> [String] { all(p).compactMap { $0 as? Toast }.flatMap(words) }
        #expect(words(p).contains { $0.contains("小时一柱") }); fill("1"); #expect(HistoryPane.kept.own == Own(1) && !words(p).contains { $0.contains("小时一柱") } && big(p).contains("近 1 天最高") && toast().isEmpty)
        press("小时", .radioButton, in: box); #expect(HistoryPane.kept.own == Own(1, .hour) && f.text == "1" && big(p).contains("近 1 小时最高"), "换单位数不变")
        fill("9000"); #expect(HistoryPane.kept.own == Own(8760, .hour) && f.text == "8760" && toast() == ["已改为 8760 小时，与保留时间一致"], "\(toast())"); press("天", .radioButton, in: box); #expect(HistoryPane.kept.own == Own(365) && f.text == "365" && toast() == ["已改为 365 天，与保留时间一致"], "换了单位装不下的也改成最长")
        fill(""); #expect(f.text == "365"); fill("0"); #expect(f.text == "365"); press("7 天", .radioButton, in: p); #expect(field(p) == nil); press("自定义", .radioButton, in: p); #expect(field(p)?.text == "365")
        // 一直保留的，到顶是四位
        let q = again(大窗口.历史页.forever), g = try #require(field(q)); g.text = "9999"; g.take?(9999, true); #expect(all(q).compactMap { $0 as? Toast }.flatMap(words) == ["最长 9999 天"] && HistoryPane.kept.own == Own(9999))
    }
    /// 换了读数、换了类，填着的不动；填的数真变了，才从点进去的地方出来
    @Test func 填的数没变_还在里面() throws {
        let p = years(); press("自定义", .radioButton, in: p); let f = try #require(field(p)); f.text = "600"; f.finish(); enter(p); #expect(into == 1 && field(p) != nil); f.finish(); #expect(into == 1); press("CPU", .radioButton, in: p); #expect(into == 1 && field(p)?.text == "600"); f.text = "700"; f.finish(); #expect(into == 0)
        enter(p); press("自定义", .radioButton, in: p); #expect(into == 0, "点正亮着的也是离开")
    }
}

extension 大窗口.历史页.主时区_单独跑 {
    /// 一块地方里看得见的字和按钮，各在哪儿
    private func pieces(_ v: NSView) -> [(name: String, at: CGRect)] {
        all(v).filter { !$0.isHiddenOrHasHiddenAncestor && !($0 is HistoryChart) && !($0.superview is HistoryChart) && !($0.superview?.superview is HistoryChart) }.flatMap { x -> [(name: String, at: CGRect)] in
            if x is PushButton { return [("［" + (x.accessibilityLabel() ?? "") + "］", x.convert(x.bounds, to: v))] }; if x.superview is PushButton { return [] }
            return (x.layer?.sublayers ?? []).compactMap { $0 as? TextLine }.filter { !$0.isHidden && $0.width > 0 }.map { (text($0), x.convert($0.frame.insetBy(dx: 2, dy: 3), to: v)) }
        }
    }
    /// 折了、截了、压着别的、出了边的
    private func bad(_ v: NSView) -> [String] {
        let l = pieces(v); return l.filter { $0.name.contains("…") || $0.at.minX < 0 || $0.at.maxX > v.bounds.width - 8 }.map { "\($0.name) \($0.at)" } + l.indices.flatMap { i in l.indices.dropFirst(i + 1).filter { l[i].at.intersects(l[$0].at) }.map { "\(l[i].name) 压着 \(l[$0].name)" } }
    }
    /// 页头最挤的是自定义填着四位，大数那一行最挤的是写着年份、又写着哪儿的时间。两种语言、每一样读数都放得下
    @Test(arguments: [Language.zh, .en]) func 最挤的时候_谁也不压着谁(_ l: Language) throws {
        var s = move(la, beijing); s.keep = KeepSpan(0); let t = 大窗口.历史页(); _ = t.years(); try speak(l); defer { Tongue.use(.zh) }; HistoryPane.kept.period = .own; HistoryPane.kept.own = Own(9999)
        let p = t.again(s), head = p.subviews.filter { ($0 is Segments || $0 is SpanBox) && !$0.isHidden }.map(\.frame).sorted { $0.minX < $1.minX }, name = try #require(p.layer!.sublayers!.compactMap { $0 as? TextLine }.first { text($0) == WindowPage.history.name })
        let edges = [name.frame.insetBy(dx: 2, dy: 0)] + head; print("@@页头 \(l) " + edges.map { String(format: "%.0f–%.0f", $0.minX, $0.maxX) }.joined(separator: " ")); #expect(edges.count == 4 && zip(edges, edges.dropFirst()).allSatisfy { $1.minX - $0.maxX >= 11.5 } && edges.last!.maxX == 900, "\(l) \(edges)"); #expect(!all(p).filter { $0 is Segments || $0 is SpanBox }.flatMap(words).contains { $0.contains("…") })
        var most: CGFloat = 0; let cards = t.chart(p).superview!.superview!.subviews.filter { $0 is Card && $0.frame.minY > 100 }; #expect(cards.count >= 3)
        for m in Sheet.all where History.watched.contains(where: { $0.metric == m }) || m == .fan(0) || m == Metric("VP0R") {
            HistoryPane.kept.into = []; HistoryPane.kept.kind = Kind(m); HistoryPane.kept.metric = m; HistoryPane.kept.pin = nil
            for deep in 0..<3 {
                let q = t.again(s); for card in t.chart(q).superview!.superview!.subviews where card is Card && card.frame.minX < 500 { #expect(bad(card).isEmpty, "\(l) \(m.rawValue) 第 \(deep) 层：\(bad(card))"); if card === t.chart(q).superview { most = max(most, pieces(card).filter { $0.name.hasSuffix(L("%@时间", WorldClock.name(HomeZone.city(s)))) }.map(\.at.maxX).max() ?? 0) } }
                t.enter(q); #expect(t.into == min(2, deep + 1), "\(l) \(m.rawValue)")
            }
        }
        print("@@大数那行 \(l) 时刻最右写到 \(most)")
    }
    /// 换了主时区，点进去的那天还是那天；退回来的柱照新的零点分过了，选管着那一刻的那根
    @Test func 点进去以后换了主时区() throws {
        var s = move(la, nil); s.keep = KeepSpan(0); let t = 大窗口.历史页(), p = t.years(); press("全部", .radioButton, in: p); t.enter(p); t.enter(p); let was = try #require(HistoryPane.kept.into.last?.part), name = was.name(now: t.now); #expect(words(p).contains(name))
        var away = move(la, shanghai); away.keep = KeepSpan(0); let q = t.again(away); #expect(t.into == 2 && HistoryPane.kept.into.last?.part == was && words(q).contains(name) && !t.said(t.chart(q)).isEmpty, "\(words(q))"); t.leave(q); t.leave(q); let pin = try #require(HistoryPane.kept.pin); #expect(t.into == 0 && abs(pin.time.timeIntervalSince(t.day(500, 20, 10))) < 32 * 86_400 && !t.said(t.chart(q)).contains("没有记录"))
    }
}
