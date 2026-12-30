import AppKit
import Core
import Kit

/// 岛里面的东西：平时一小条、展开、提醒三种，换一种就整块换掉。位置照定稿量的数，从自己左上角算起
final class IslandFace: Face {
    struct Acts { var width: () -> Void = {}, see: () -> Void = {}, dismiss: () -> Void = {} }
    /// ink 是数和图形的颜色，暂停时灰一档；lit 一直是亮的：时间、“已暂停”、按钮
    private let plan: Plan, ink: Ink, lit: Ink, acts: Acts
    /// 数的宽窄变了以后重新摆一遍
    private var arrange: (() -> Void)?

    init(_ plan: Plan, _ mode: Plan.Mode, ink lit: Ink, alert: Alert? = nil, _ acts: Acts = Acts()) {
        self.plan = plan; self.acts = acts; self.lit = lit; ink = plan.halt == nil ? lit : lit.paused; super.init(CGRect(origin: .zero, size: plan.size(mode)))
        switch mode {
        case .compact: compact()
        case .open: if plan.wide { large() } else { small() }; widthKey()
        case .alert: if let alert { warn(alert) }
        }
    }
    override func refresh(_ feed: Feed) { super.refresh(feed); arrange?() }
    override func turn(_ feed: Feed) { super.turn(feed); arrange?() }

    // MARK: 平时。贴着上边时不是一整块，见 WingsFace

    private func compact() {
        let w = frame.width, h = frame.height
        if plan.edge.isSide { return column() }
        let all = plan.bits.compactMap { Tiny($0, plan.clock, height: h, ink: ink, lit: lit) }; for (b, t) in zip(plan.bits, all) { put(t, 0, 0); if b == .item(.time) { hour = t }; if b == .fresh { tell(t) } }
        arrange = { [unowned self] in
            let own = all.reduce(0) { $0 + $1.width }, gap = all.count > 1 ? (w - 28 - own) / CGFloat(all.count - 1) : 0; var x = all.count > 1 ? 14 : (w - own) / 2
            for t in all { move(t, x, 0); x += t.width + gap }
        }
    }
    /// 小箭头停上去写一句
    private func tell(_ v: NSView) { if let n = plan.fresh { v.tip(Mark.say(n), ink: lit) } }
    /// 贴两侧时竖着排，每样都是上面名字、下面数，一样高。有一样读数的名字长，就都小一号，免得大小不一；城市名长只小它自己
    private func column() {
        let x = frame.width / 2, small = plan.bits.contains { if case .item(let k) = $0, k != .time { k.brief.over(38) > 0 } else { false } }; var y: CGFloat = 12
        for b in plan.bits {
            switch b {
            case .item(let k): let v = put(Named(k, plan.clock, small: small, ink: ink, lit: lit), x, y); if k == .time { hour = v }; y += Plan.row + 12
            case .fresh: tell(put(Mark(lit), x - Mark.size / 2, y))
            }
        }
    }

    // MARK: 展开，小巧

    private func small() {
        let w = frame.width; var y = plan.top
        if let h = plan.halt { add(h.line(lit), plan.edge.isSide ? 18 : 24, plan.notch != nil ? 20 : 24) }
        if plan.edge.isSide {
            if plan.has(.temperature) { dial(at: (w - 96) / 2, y); y += 88 }
            for from in stride(from: 0, to: plan.bars.count, by: Plan.across) {
                let row = plan.bars[from..<min(from + Plan.across, plan.bars.count)]
                for (n, i) in row.enumerated() { put(Upright(i, width: 56, ink: ink), (w - CGFloat(row.count) * 56) / 2 + CGFloat(n) * 56, y) }
                y += from + Plan.across < plan.bars.count ? 82 : 84
            }
            if plan.showsNet { net(at: (w - 116) / 2, y); y += 72 }
            // 窄，只写最费电的那个；没挑它才写整机
            if plan.has(.who) { put(Eater(.power, width: w - 36, ink: ink, pale: plan.halt != nil), 18, y + 1) } else { foot(w / 2, y + 14, .center) }
            return
        }
        var x = ((w - plan.rowWidth) / 2).rounded(.down)
        if plan.has(.temperature) { dial(at: x, y); x += 122 }
        for i in plan.bars { put(Upright(i, width: i.column, ink: ink), x, y + plan.rowHeight - 72); x += i.column }
        if !plan.bars.isEmpty { x += 26 }
        if plan.showsNet { net(at: x, y) }
        y += plan.rowHeight + 12
        if plan.has(.who) { put(Eater(.power, width: w - 140 - plan.note, ink: ink, pale: plan.halt != nil), 24, y + 1) }
        foot(w - 24, y + 14, .right)
    }
    /// 整机多少瓦，左边是主时区几点
    private func foot(_ x: CGFloat, _ y: CGFloat, _ a: TextLine.Anchor) {
        let ink = ink, lit = lit, c = plan.showsHome ? plan.home : nil, b = put(Box(), 0, 0); if c != nil { hour = b }
        b.line(x, y, a) { f in var all = whole(f, ink); guard let c else { return all }; all[0].gap = 16; return c.note(f.clock, lit) + all }
    }
    private func dial(at x: CGFloat, _ y: CGFloat) {
        put(Dial(.temperature, size: 96, stroke: 5, ticks: true, ink: ink), x, y)
        put(Number(.temperature, size: 26, ink: ink, anchor: .center), x + 48, y + 57); let ink = ink
        // 写在表盘的开口里，两边是刻度，长了小一号
        line(x + 48, y + 73, .center) { let h = $0.now.heat; return [.init(h.text, Fonts.text(h.text.over(56) > 0 ? 10 : Size.note), h.level == .normal ? ink.ink2 : ink.text(h.level))] }
    }
    /// 上传靠左、下载靠右，上面是最近一分钟
    private func net(at x: CGFloat, _ y: CGFloat) {
        put(Mirror(.netUp, .netDown, width: 116, height: 40, faint: 0.55, ink: ink, tint: ink.arc), x, y)
        let rise = put(Glyph(.up, 10, 1.5, ink.ink), x, y + 48.5), up = put(Number(.up, size: 13, ink: ink), x + 12, y + 58)
        let fall = put(Glyph(.down, 10, 1.5, ink.ink), x, y + 48.5), down = put(Number(.down, size: 13, ink: ink, anchor: .right), x + 116, y + 58)
        arrange = { [unowned self] in
            // 两个都是四位数时一行放不下。上传先往左让，让到离左边那样 6 点为止，还不够，下载再往右
            let over = max(0, up.width + 32 + down.width - 116), from = x - min(over, 20), to = over > 0 ? from + 20 + up.width : x + 104 - down.width
            move(rise, from, y + 48.5); move(up, from + 12, y + 58); move(fall, to, y + 48.5); move(down, to + 12 + down.width, y + 58)
        }
    }

    // MARK: 展开，全看

    private func large() {
        let ink = ink, hot = plan.has(.temperature), long = plan.isLong, lit = lit
        if plan.showsHome, let c = plan.home { let b = put(Box(), 0, 0); hour = b; b.line(frame.width - 46 - (plan.fresh == nil ? 0 : Mark.size + 4), plan.notch != nil ? 20 : 27, .right) { c.note($0.clock, lit) } }
        if let h = plan.halt { add(h.line(lit), 26, plan.notch != nil ? 20 : 27) } else { line(26, plan.notch != nil ? 20 : 27) { f in
            guard hot else { return whole(f, ink) }
            guard let best = f.day.best(.cpuTemperature) else { return [] }
            let a = Format.degree(best.value ?? 0)
            return [.init(long ? L("今天最高") : L("最高"), Fonts.text(Size.note), ink.ink2), .init(a.text, Fonts.text(Size.note, .semibold), ink.ink, gap: 3)] + (long ? [.init(Format.clock(best.time), Fonts.text(Size.note), ink.ink2, gap: 3)] : [])
        } }
        for (i, o) in plan.spots {
            switch i {
            case .temperature:
                put(Dial(.temperature, size: 108, stroke: 5.5, ticks: true, ink: ink), o.x + 7, o.y); put(Number(.temperature, size: 26, ink: ink, anchor: .center), o.x + 61, o.y + 63)
                line(o.x + 61, o.y + 95, .center) { whole($0, ink) }; under(o)
            case .who: list(o)
            default: cell(i, o)
            }
        }
    }
    /// 全看的表盘底下那句：热、要不要紧、风扇多快。平时居中，比表盘宽了就从表盘的左头写起，往右伸
    private func under(_ o: CGPoint) {
        let t = add(TextLine(), o.x + 61, o.y + 119, .center), ink = ink, f = Fonts.text(Size.note)
        live { let r = $0.now.remark(.temperature); t.set(r.text, f, r.level == .normal ? ink.ink2 : ink.text(r.level), limit: Plan.dial + Plan.gap.width - 8); if t.width > Plan.dial { t.put(o.x, o.y + 119) } else { t.put(o.x + 61, o.y + 119, .center) } }
    }
    /// 一样一格：上面名字和一句话，下面数和图
    private func cell(_ i: Item, _ o: CGPoint) {
        let t = i.topic, x = o.x, y = o.y, end = x + Plan.cell.width, name = add(TextLine(t.name, Fonts.text(13, .semibold), ink.ink), x, y + 13), gx = end - 89, ink = ink
        // 磁盘快满时那句连着“空间不足”，这一格写不下，只写剩多少，颜色照变
        put(Word(ink: ink, anchor: .right, limit: Plan.cell.width - 8 - name.width) { let s = $0.now, r = s.remark(t); return i == .disk && s.disk.main != nil ? Remark(L("剩余 %@ GB", s[.diskFree].number), r.level) : r }, end, y + 13)
        if i == .network {
            for (g, f, dy) in [(Glyph.Name.up, Figure.up, CGFloat(0)), (.down, .down, 16)] { put(Glyph(g, 10, 1.5, ink.ink), x, y + 23 + dy); put(Number(f, size: 13, ink: ink), x + 12, y + 32.5 + dy) }
            put(Mirror(.netUp, .netDown, width: 71, height: 28, faint: 0.55, ink: ink, tint: ink.arc), end - 71, y + 22); return
        }
        put(Number(t.figure, size: Size.head, ink: ink), x, y + 43)
        switch i {
        case .cpu, .gpu:
            let g = put(Columns(count: 30, height: 28, bar: 2, gap: 1, ink: ink, tint: ink.arc), gx, y + 22), m: Metric = i == .cpu ? .cpu : .gpu
            live { [plan] in let v = Array($0.trail[m].suffix(30)); g.set(v, max: UseGraph.cap(v), low: i == .cpu ? Array($0.trail[.cpuSystem].suffix(30)) : nil, level: plan.halt == nil ? { Lines.busy.level($0.rounded()) } : nil) }
        case .battery: let b = put(Meter(width: 89, height: 10, radius: 4, gap: 0, ink: ink, tint: ink.arc), gx, y + 31); live { b.set($0.now.fraction(.battery) ?? 0, $0.now.level(.battery)) }
        default: put(Parts(width: 89, height: 10, radius: 4, ink: ink, tint: ink.arc) { $0.now.fraction(t) == nil ? [.init("", 1, .rest)] : i == .memory ? Parts.memory($0) : Parts.disk($0) }, gx, y + 31)
        }
    }
    /// 谁最费电，四个
    private func list(_ o: CGPoint) {
        add(TextLine(L("耗电最高"), Fonts.text(13, .semibold), ink.ink), o.x, o.y + 14); let ink = ink
        let none = add(TextLine(), o.x, o.y + 40)
        let rows = (0..<4).map { n in let y = o.y + 24 + CGFloat(n) * 25, i = Layer(); i.frame = CGRect(x: o.x, y: y + 5, width: 16, height: 16); i.opacity = plan.halt == nil ? 1 : 0.5; return (icon: add(i), name: add(TextLine(), o.x + 23, y + 16), value: add(TextLine(), o.x + 106, y + 17)) }
        live { f in
            let top = f.top(.power, 4); none.set(top.isEmpty ? L("暂无读数") : "", Fonts.text(Size.note), ink.ink2)
            for (n, r) in rows.enumerated() {
                guard n < top.count else { r.icon.contents = nil; r.name.set([]); r.value.set([]); continue }
                let p = top[n], image = AppIcon.image(p); if r.icon.contents as AnyObject? !== image { r.icon.contents = image }
                r.name.set(p.name, Fonts.text(Size.note), ink.ink, limit: 76); r.value.set((p.watts.map(Format.watts) ?? Snapshot.unknown).runs(13, ink.ink, unit: ink.ink2))
            }
        }
    }

    /// 右上角换宽窄，有新版时左边再放一个小箭头
    private func widthKey() {
        let say = plan.wide ? L("切换为小巧") : L("切换为全看"), ink = lit, wraps = plan.notch != nil
        let b = Press(CGRect(x: 0, y: 0, width: 24, height: 20), label: say, press: acts.width), g = b.put(Glyph(plan.wide ? .slim : .widen, 15, 1.5, ink.ink2), 4.5, 2.5)
        b.tip(say, ink: lit); b.hoverBack(ink.track, inset: 0, radius: 6); b.onHover = { g.color = $0 ? ink.ink : ink.ink2 }
        put(b, frame.width - (wraps ? 38 : 34), wraps ? 6 : 10); if plan.fresh != nil { tell(put(Mark(ink), frame.width - (wraps ? 56 : 52), wraps ? 10 : 14)) }
    }

    // MARK: 提醒

    private func warn(_ a: Alert) {
        let w = frame.width, side = plan.edge.isSide, round = !side && a.dial(Snapshot()) != nil, y = side ? 16 : frame.height - 94, x: CGFloat = side ? 18 : round ? 128 : 24, ink = ink
        if round {
            put(Dial(a.topic, size: 84, stroke: 5, ink: ink) { let v = a.dial($0); return (v?.share, v?.level ?? .normal) }, 24, y)
            line(66, y + 51, .center) { (a.dial($0.now)?.amount ?? Snapshot.unknown).runs(26, ink.ink, unit: ink.ink2) }
        }
        let see = Press(L("查看"), ink: Ink.hex(0xFFFFFF), base: Ink.hex(0x2368D2), over: Ink.hex(0x2878F2), press: acts.see), ok = Press(L("关闭"), ink: lit.ink, base: Ink.hex(lit.isDark ? 0x2B3036 : 0xE6EAED), over: Ink.hex(lit.isDark ? 0x31373E : 0xDCE1E6), press: acts.dismiss)
        let keys = see.frame.width + 6 + ok.frame.width, at = side ? x : w - 24 - keys
        // 贴两侧时窄，整句放不下就写短的那句
        let f = Fonts.text(Size.row, .semibold), room = w - x - 18; add(TextLine(a.title.width(f) > room ? a.short : a.title, f, ink.ink, limit: room), x, y + 15)
        line(x, y + 33) { [.init(a.lasted($0.now.time), Fonts.text(Size.note), ink.ink2)] }
        // 和哪个软件有关就写它，没关系的写一句话
        let wide = side ? w - 36 : at - 12 - x
        if let r = a.rank { put(Eater(r, only: a.who.isEmpty ? nil : a.who, width: wide, ink: ink, pale: plan.halt != nil), x, y + 50) } else { line(x, y + 64) { [.init(a.note($0.now), Fonts.text(), ink.ink, limit: wide)] } }
        put(see, at, y + (side ? 82 : 47)); put(ok, at + see.frame.width + 6, y + (side ? 82 : 47))
    }
}
