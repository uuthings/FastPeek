import AppKit
import Core
import Kit

/// 写名字找城市的框，点开是一张单子：没写字时列常找的，写了就在所有城市里找，中文、英文名都行。
/// “通用”选主时区、“世界时钟”加城市、“显示”里时间写哪儿的，都用它
final class CityFinder: Entry {
    /// 单子上的一行。head 写在这一组上面，isNow 是现在选着的
    struct Item { let town: Town, title: String, head: String; var isNow = false }
    private unowned let pane: SettingsPane
    private let matches: Matches, more: Press, isChoice: Bool, list: (String) -> [Item]
    /// 挑了哪一座
    let take: (Town) -> Void
    /// 没在写字时框里写着的：选着的那座。加城市的框一直空着
    private var title = ""
    /// 单子开着时，点了别处就收起来
    private var watch: Any?, isBack = false

    /// asChoice 是当下拉用的：平时和别的下拉长得一样，写着选中的那座
    init(_ name: String, hint: String, width: CGFloat = 104, asChoice: Bool = false, pane: SettingsPane, list: @escaping (String) -> [Item], take: @escaping (Town) -> Void) {
        self.pane = pane; isChoice = asChoice; self.list = list; self.take = take; let ink = pane.ink; matches = Matches(ink: ink); more = Press(CGRect(x: 0, y: 2, width: 24, height: 24), label: L("显示城市列表"))
        super.init(name, hint: hint, width: width, trail: asChoice ? 18 : 24, asChoice: asChoice, ink: ink)
        more.add(Glyph(.chevron, 14, 1.6, ink.ink2), 5, 5); more.tip(L("显示城市列表"), ink: ink); addSubview(more); more.onPress = { [weak self] in self?.toggle() }; place()
        matches.isHidden = true; matches.onPick = { [weak self] in self?.pick($0) }
        onChange = { [weak self] _ in self?.find() }; onKey = { [weak self] in self?.key($0) ?? false }; onDone = { [weak self] _ in self?.shut() }
        // 点进来就列；用 Tab 走进来的，按向下再列
        onFocus = { [weak self] on in if on, let self, !isBack, NSApp.currentEvent?.type == .leftMouseDown { find() } }
    }
    private func place() { more.setFrameOrigin(NSPoint(x: bounds.width - (isChoice ? 27 : 32), y: 2)) }
    /// 选着的是哪座。名字太长就截，停上去看全名，和别的下拉一样
    func set(_ t: String) { title = t; if !isEditing || matches.isHidden { text = t }; tip(TextLine(t, Fonts.text(Size.body, .medium), .black).width > bounds.width - 38 ? t : "", ink: pane.ink) }

    /// 时间写哪儿的：先是主时区、本机，加过的城市，再是别的，离主时区近的排前面。组名写着那边现在几点。now 是现在选着的
    static func time(_ name: String, pane: SettingsPane, now: @escaping () -> Town?, take: @escaping (Town) -> Void) -> CityFinder {
        CityFinder(name, hint: L("搜索城市"), asChoice: true, pane: pane, list: { [weak pane] words in
            guard let pane else { return [] }; let t = pane.feed.clock, v = pane.store.value, on = now(), have = HomeZone.order(v), mine = Set(have.map { WorldClock.name($0) })
            func clock(_ z: TimeZone) -> String { WorldClock.time(t, z, v.hours) }; func fits(_ all: String...) -> Bool { words.isEmpty || all.contains { $0.localizedCaseInsensitiveContains(words) } }
            let two = [Town.home, .here].compactMap { w in let city = w.name(v); return fits(title(w), city) ? Item(town: w, title: title(w), head: city + L("，") + clock(w.zone()), isNow: w == on) : nil }
            let own = have.compactMap { c in let n = WorldClock.name(c); return fits(n) ? Item(town: .city(c), title: n, head: L("已添加"), isNow: on == .city(c)) : nil }
            var also: City?; if case let .city(c) = on { also = c }
            return two + own + cities(words, from: HomeZone.now, at: t, also: also).compactMap { c in
                let n = WorldClock.name(c), z = c.timeZone, d = WorldClock.day(z, at: t); return mine.contains(n) ? nil : Item(town: .city(c), title: n, head: d == 0 ? L("现在 %@", clock(z)) : WorldClock.dayName(d) + " " + clock(z), isNow: on == .city(c))
            }
        }, take: take)
    }
    /// 框里写什么：主时区、本机，或者城市名
    static func title(_ t: Town) -> String { switch t { case .home: L("主时区", of: "标记"); case .here: L("本机", of: "标记"); case let .city(c): WorldClock.name(c) } }

    /// 什么都没写时列的几座，常找的
    private static let usual: [City] = [("Asia/Shanghai", "北京"), ("Asia/Shanghai", ""), ("Asia/Hong_Kong", ""), ("Asia/Taipei", ""), ("Asia/Singapore", ""), ("Asia/Tokyo", ""), ("Asia/Tokyo", "大阪"), ("Asia/Seoul", ""), ("Asia/Bangkok", ""), ("Asia/Bangkok", "河内"), ("Australia/Sydney", ""), ("Australia/Melbourne", ""), ("Asia/Dubai", ""), ("Pacific/Auckland", ""), ("Europe/Moscow", ""), ("Africa/Cairo", ""), ("Europe/Paris", ""), ("Europe/Berlin", ""), ("Europe/Rome", ""), ("Europe/Madrid", ""), ("Europe/Zurich", ""), ("Europe/London", ""), ("Europe/Lisbon", ""), ("America/Sao_Paulo", ""), ("America/New_York", ""), ("America/Toronto", ""), ("America/Chicago", ""), ("America/Los_Angeles", ""), ("America/Los_Angeles", "旧金山"), ("America/Los_Angeles", "西雅图"), ("America/Vancouver", ""), ("Pacific/Honolulu", "夏威夷")].map { City($0, name: $1.isEmpty ? nil : $1) }
    /// 该列哪些。没写字的，离 home 近的排前面；写了的，对得最上的排前面。差得一样多的都挨在一起。also 是不管常不常找都要列的
    static func cities(_ words: String, from home: TimeZone, at t: Date, also: City? = nil) -> [City] {
        func far(_ c: City) -> Int { WorldClock.minutes(c.timeZone, from: home, at: t) }
        let all = usual + (also.map { c in usual.contains { $0.id == c.id } ? [] : [c] } ?? [])
        let list = words.isEmpty ? all.enumerated().sorted { a, b in let x = far(a.element), y = far(b.element); return (abs(x), -x, a.offset) < (abs(y), -y, b.offset) }.map(\.element) : Array(WorldClock.find(words).prefix(40))
        return list.map(far).reduce(into: [Int]()) { if !$0.contains($1) { $0.append($1) } }.flatMap { m in list.filter { far($0) == m } }
    }

    private func find() {
        // 框里还是选着的那座，就是还没写
        let words = text == title ? "" : text.trimmingCharacters(in: .whitespaces); if matches.superview == nil { pane.paper.addSubview(matches) }; matches.show(list(words), words, least: bounds.width)
        // 靠右摆的，单子和它的右边对齐
        let paper = pane.paper, r = convert(bounds, to: paper); matches.setFrameOrigin(NSPoint(x: isChoice ? r.maxX - matches.frame.width : r.minX, y: r.maxY + 4))
        // 单子可能伸到纸外面，纸跟着长一截
        if matches.frame.maxY + 24 > paper.frame.height { paper.setFrameSize(NSSize(width: paper.frame.width, height: matches.frame.maxY + 24)) }; pane.reveal(matches)
        if watch == nil {
            watch = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
                MainActor.assumeIsolated { self?.away(e) }; return e
            }
        }
    }
    private func away(_ e: NSEvent) { let isIn = [matches, self].contains { $0.bounds.contains($0.convert(e.locationInWindow, from: nil)) }; if !isIn || e.window !== window { shut() } }
    /// 收起单子。没挑的，写回选着的那座
    func shut() {
        guard matches.superview != nil else { if isChoice, text != title { text = title }; return }
        matches.isHidden = true; matches.removeFromSuperview(); if let watch { NSEvent.removeMonitor(watch) }; watch = nil; if pane.list.frame.maxY + 24 < pane.paper.frame.height { pane.lay() }
        if isChoice, text != title { text = title }
    }
    private func back() { isBack = true; focus(); isBack = false }
    private func toggle() { if matches.isHidden { find(); back() } else { shut() } }
    private func key(_ k: Key) -> Bool {
        switch k {
        case .up: matches.move(-1); return true
        case .down: if matches.isHidden { find() } else { matches.move(1) }; return true
        case .enter: if let i = matches.current { pick(i.town) }; return true
        case .escape: if matches.isHidden, text == title { return false }; text = title; shut(); return true
        }
    }
    /// 挑好以后键盘还留在框里。加城市的清空，接着写下一个。存放在最后：主时区一换，整页都会重搭
    private func pick(_ t: Town) { text = title; shut(); back(); take(t) }
    /// 这一行没了，单子不留在纸上
    override func viewWillMove(toWindow w: NSWindow?) { super.viewWillMove(toWindow: w); if w == nil, matches.superview != nil { shut() } }
    // 当下拉用的，单子收着时点哪儿都是点开，字全选上，直接打就换掉。这一下得由自己接：让里面的文本框接到了，它松手时会再摆一次光标，把全选盖掉
    override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return isChoice && matches.isHidden && v?.isDescendant(of: more) == false ? self : v }
    override func mouseDown(with e: NSEvent) { super.mouseDown(with: e); if isChoice, matches.isHidden { find() }; if isChoice { selectAll() } }
}

/// 找到的城市，浮在框底下，样子和别处点开的单子一样。上下键挑，回车选
private final class Matches: Box {
    var onPick: ((Town) -> Void)?
    private let ink: Ink, plate: Plate, page = Box(), scroll: ThinScroll, back = Layer()
    private var rows: [(item: CityFinder.Item, y: CGFloat)] = [], on = 0
    var current: CityFinder.Item? { !isHidden && rows.indices.contains(on) ? rows[on].item : nil }

    init(ink: Ink) {
        self.ink = ink; plate = Plate(ink, ink.float, radius: 8, lift: .float, edge: ink.hair); scroll = ThinScroll(page); super.init(CGRect(x: 0, y: 0, width: 240, height: 0)); add(plate); addSubview(scroll); back.cornerRadius = 6; back.backgroundColor = ink.press
    }
    /// 同一组的已经挨在一起，每一组上面写一行。一座都没找到的，说一声。点开时停在选着的那一行
    func show(_ list: [CityFinder.Item], _ words: String, least: CGFloat) {
        page.subviews.forEach { $0.removeFromSuperview() }; page.layer!.sublayers?.forEach { $0.removeFromSuperlayer() }; page.add(back); rows = []; var y: CGFloat = 0, group = "", wide = least
        for c in list {
            if c.head != group { group = c.head; let l = page.add(TextLine(group, Fonts.text(Size.note, .medium), ink.ink2), 8, y + 18.5); wide = max(wide, ceil(l.width) + 24); y += 26 }
            let i = rows.count, p = Press(CGRect(x: 0, y: y, width: 0, height: 28), label: c.head.isEmpty ? c.title : c.title + L("，") + c.head) { [weak self] in self?.onPick?(c.town) }, line = TextLine(); p.onHover = { [weak self] in if $0 { self?.on = i; self?.paint() } }
            line.set(c.isNow ? [.init(c.title, Fonts.text(Size.body, .semibold), ink.ink)] : marked(c.title, words)); p.add(line, 8, 18.5); page.addSubview(p); wide = max(wide, ceil(line.width) + (list.contains(where: \.isNow) ? 54 : 32)); rows.append((c, y)); y += 28
        }
        if list.isEmpty { let none = L("未找到，请尝试附近较大的城市"), l = TextLine(none, Fonts.text(), ink.ink2); page.add(l, 8, 21.5); page.add(Voice(CGRect(x: 0, y: 0, width: 200, height: 36)), 0, 0).read(none); wide = max(wide, ceil(l.width) + 24); y = 36 }
        on = words.isEmpty ? list.firstIndex(where: \.isNow) ?? 0 : 0; if let i = list.firstIndex(where: \.isNow) { page.add(Glyph(.check, 14, 2, ink.accentText), wide - 30, rows[i].y + 7) }
        let h = min(y, 280); setFrameSize(NSSize(width: wide, height: h + 8)); plate.frame = bounds; scroll.frame = CGRect(x: 4, y: 4, width: wide - 8, height: h); page.setFrameSize(NSSize(width: wide - 8, height: y))
        for p in page.subviews where p is Press { p.setFrameSize(NSSize(width: wide - 8, height: 28)) }; back.isHidden = rows.isEmpty; paint()
        let top = on == 0 ? 0 : min(max(0, rows[on].y + 14 - h / 2), y - h); scroll.contentView.scroll(to: NSPoint(x: 0, y: top)); scroll.reflectScrolledClipView(scroll.contentView)
        if isHidden, !Motion.isOff { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.duration = Motion.fast; layer!.add(a, forKey: "in") }; isHidden = false
    }
    func move(_ d: Int) { guard !isHidden, !rows.isEmpty else { return }; on = min(max(on + d, 0), rows.count - 1); paint(); page.scrollToVisible(CGRect(x: 0, y: on == 0 ? 0 : rows[on].y - 4, width: 10, height: on == 0 ? rows[0].y + 28 : 36)) }
    private func paint() { if rows.indices.contains(on) { back.frame = CGRect(x: 0, y: rows[on].y, width: page.frame.width, height: 28) } }
    /// 对上的那几个字写成蓝的
    private func marked(_ t: String, _ words: String) -> [TextLine.Run] {
        guard !words.isEmpty, let r = t.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) else { return [.init(t, Fonts.text(), ink.ink)] }
        return [.init(String(t[..<r.lowerBound]), Fonts.text(), ink.ink), .init(String(t[r]), Fonts.text(Size.body, .semibold), ink.accentText), .init(String(t[r.upperBound...]), Fonts.text(), ink.ink)]
    }
}
