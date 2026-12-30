import AppKit
import Core
import Kit

/// 网络，分两块：上传和下载各一条柱、顺不顺、用了多少；连得怎么样、各种地址、断过没有
final class NetworkPage: DetailPage {
    /// 延迟、抖动、丢包，只有开着这一张才测
    override var needs: Set<Feed.Need> { [.basics, .procs, .ping] }
    private enum Lookup { case idle, busy, failed, found(address: String, country: String?) }
    private var lookup = Lookup.idle
    /// 上一眼读数里写着的公网地址
    private var known: String?

    init(_ s: Setup) {
        super.init(.network, L("网络"), s); let ink = s.ink
        let speeds = Box(360, 60); speeds.add(Speed(.up, L("上传"), .up, ink: ink), 0, 0); speeds.add(Speed(.down, L("下载"), .down, ink: ink), 180, 0)
        lay(speeds, tabs: [Tab(title: L("网速和流量"), metric: nil) { [weak self] in self?.flow($0) }, Tab(title: L("连接和地址"), metric: nil) { [weak self] in self?.link($0) }])
    }
    private func flow(_ b: Stack) {
        let s = setup, ink = s.ink
        let live = DuoGraph((.netUp, L("上传")), (.netDown, L("下载")), height: 126, ink: ink, show: { Format.net($0) }) { $0.high($1, ink) { Format.net($0) } }; live.tipsInside = true; b.put(live); b.put(Graphs.seconds(360, ink: ink), gap: 4)
        b.put(Facts(3, ink: ink) { Self.smooth($0) })
        b.put(Section(L("流量"), ink: ink, note: { f in
            let t = Format.clock(f.day.start) + (Tongue.isChinese ? " " : ""); return Remark(Calendar.current.isDate(f.day.start, inSameDayAs: f.day.end) ? L("“今天”自 %@起", t) : L("“今天”自昨天 %@起", t))
        }, Traffic(ink: ink) { f in [(L("今天"), f.day.downloaded, f.day.uploaded)] + (s.help.traffic?().map { [(L("%@起", Self.day($0.since, now: f.now.time)), $0.down, $0.up)] } ?? []) }))
        // 不写的话，这里的数比上面的总网速还大，看着像读错了
        b.put(Who(L("网络占用最高"), .net, note: L("包含本机内部传输"), empty: L("没有软件使用网络"), s))
    }
    /// 12 月 1 日；一年多以前的写明是哪年
    static func day(_ t: Date, now: Date) -> String { Format.date(t, now.timeIntervalSince(t) > 366 * 86_400 ? "yMMMd" : "MMMd") }
    private func link(_ b: Stack) {
        let s = setup, ink = s.ink
        b.put(Facts(3, ink: ink) { Self.wifi($0.now.network) })
        b.put(Section(L("地址"), ink: ink, note: { _ in Remark(L("点击复制")) }, Items(ink: ink, copy: s.help.copy) { [weak self] in self?.addresses($0) ?? [] }))
        guard let outages = s.help.outages else { return }
        b.put(Section(L("今天断网"), ink: ink, lone: true, note: { f in
            let all = outages(), today = Outages.today(all, f); if f.now.network.isOnline == false { return Remark(L("已断网"), f.now.level(.network)) }
            // 今天没断过，以前断过的说一声是哪天
            return Remark(!today.isEmpty ? L("%d 次", today.count) : all.first.map { L("未断网，上次为 %@", Format.date($0.start)) } ?? L("未断网"))
        }, Outages(ink: ink, outages)))
    }

    /// 顺不顺：延迟、抖动、丢包。断网满 10 秒才变色，几秒就连回去的不算
    static func smooth(_ f: Feed) -> [Fact] {
        let n = f.now.network, off = n.isOnline == false
        return [
            Fact(L("延迟"), off ? Amount(L("无网络")) : n.ping.map { Format.milliseconds($0) }, off ? L("无法连接互联网") : L("低于 50 为流畅"), f.now.level(.network)),
            Fact(L("抖动"), n.jitter.map { Format.milliseconds($0) }, L("越小越稳定")), Fact(L("丢包"), n.loss.map { .whole($0, "%") }, L("过高时会议容易卡顿")),
        ]
    }
    /// 信号、噪声、速率。没连 Wi‑Fi 就没有
    static func wifi(_ n: Network) -> [Fact] {
        guard let w = n.wifi else { return [] }
        let apart = w.noise.flatMap { b in w.signal.map { Int(($0 - b).rounded()) } }
        return [
            Fact(L("Wi‑Fi 信号"), w.signal.map { Amount(minus($0), "dBm") }, w.signal.map { $0 >= -60 ? L("信号良好") : $0 >= -70 ? L("信号一般") : L("信号偏弱") } ?? ""),
            Fact(L("噪声"), w.noise.map { Amount(minus($0), "dBm") }, apart.map { $0 >= 25 ? L("比信号低 %d，良好", $0) : L("比信号低 %d，偏小", $0) } ?? ""),
            Fact(L("速率"), w.rate.map { .whole($0, "Mbps") }, [w.standard, w.band].compactMap(\.self).joined(separator: L("，"))),
        ]
    }
    /// 负号用数学里的那个，和数一样宽
    static func minus(_ v: Double) -> String { let n = Int(v.rounded()); return n < 0 ? "−\(-n)" : String(n) }

    // MARK: 地址
    private func addresses(_ f: Feed) -> [Item] {
        let n = f.now.network, help = setup.help; var out: [Item] = []
        if let k = n.kind { out.append(Item(name: L("连接方式"), text: [k.name, n.interface].compactMap(\.self).joined(separator: L("，")), note: n.wifi?.channel.map { L("%d 信道", $0) } ?? "", act: .none)) }
        if n.kind == .wifi {
            if let name = n.wifi?.name { out.append(Item(name: L("网络名"), text: name)) }
            else if let ask = help.ask { out.append(Item(name: L("网络名"), text: L("需要“定位”权限"), act: .ask(word: L("允许")) { ask(.location) }, isHint: true)) }
        }
        out.append(Item(name: L("本机 IP"), text: n.address ?? L("无法读取"), act: n.address == nil ? .none : .copy, isHint: n.address == nil))
        if let p = publicAddress(n) { out.append(p) }
        if let r = n.router { out.append(Item(name: L("路由器"), text: r)) }
        if let v = n.routerPing { out.append(Item(name: L("到路由器"), text: Format.milliseconds(v).text, note: n.wifi == nil ? L("仅本地网络") : L("仅本地网络，偏高时应检查 Wi‑Fi"), act: .none)) }
        else if n.router != nil, let ask = help.ask { out.append(Item(name: L("到路由器"), text: L("需要“本地网络”权限"), act: .ask(word: L("允许")) { ask(.localNetwork) }, isHint: true)) }
        for (i, d) in n.dns.prefix(3).enumerated() { out.append(Item(name: i == 0 ? "DNS" : "", text: d)) }
        if let h = n.hardwareAddress { out.append(Item(name: L("物理地址"), text: h)) }
        return out
    }
    /// 公网地址要连外面的网站才知道，所以点了才查；设置里开了定时查的，采集会直接写进读数里。
    /// 换网、开关 VPN 认得出，在 VPN 软件里换个出口认不出，所以查到以后还能再查一次
    private func publicAddress(_ n: Network) -> Item? {
        let name = L("公网 IP")
        // 查完要过一会儿，读数里才写上。它一变就照它的：换了网它没有了，不能还写着旧网络的
        if n.publicAddress != known {
            known = n.publicAddress
            switch lookup { case .found: lookup = .idle; case .failed where known != nil: lookup = .idle; default: break }
        }
        let go = setup.help.findAddress.map { find in { [weak self] in
            guard let self else { return }; lookup = .busy; again()
            Task { [weak self] in let r = await find(); guard let self else { return }; lookup = r.map { .found(address: $0.address, country: $0.country) } ?? .failed; again() }
        } }
        func item(_ a: String, _ c: String?) -> Item { Item(name: name, text: a, note: Self.country(c), again: go) }
        return switch lookup {
        case .busy: Item(name: name, text: L("正在查询…"), act: .none, isHint: true)
        case .found(let a, let c): item(a, c)
        case .failed: go.map { Item(name: name, text: L("查询失败，点击重试"), act: .run(word: L("重新查询"), $0), isHint: true) }
        case .idle: if let known { item(known, n.country) } else { go.map { Item(name: name, text: L("点击查询"), act: .run(word: L("将访问一次外部网站"), $0), isHint: true) } }
        }
    }
    /// 查到的常常是两个字母的代号，写成国家的名字
    static func country(_ c: String?) -> String { c.map { $0.count == 2 ? Tongue.locale.localizedString(forRegionCode: $0) ?? $0 : $0 } ?? "" }
}

extension Network.Kind { var name: String { switch self { case .wifi: "Wi‑Fi"; case .ethernet: L("有线"); case .other: L("其他") } } }

/// 上传或下载：大数单独一行，单位挪到上面的名字后面，位数怎么变旁边都不跟着动
private final class Speed: Spoken {
    private var shown = ""
    override var words: String { shown }
    init(_ figure: Figure, _ name: String, _ glyph: Glyph.Name, ink: Ink) {
        super.init(CGRect(x: 0, y: 0, width: 180, height: 60)); add(Glyph(glyph, 12, 1.6, ink.ink2), 0, 2)
        let t = add(TextLine(name, Fonts.text(), ink.ink2), 15, 13), unit = add(TextLine(), 22 + t.width, 12), number = add(TextLine(), 0, 54)
        live { [weak self] f in
            let a = f.now[figure]; self?.shown = name + " " + (a.isBlank ? Amount.missing : a).text; unit.set(a.unit, Fonts.text(Size.note), ink.ink2)
            if a.isBlank { number.set(Amount.missing.text, Fonts.word, ink.ink2) } else { number.set(a.number, Fonts.number(40), ink.ink) }
        }
    }
}

/// 用了多少流量：今天的一行，从哪天加到现在的一行
private final class Traffic: Spoken {
    private struct Row { let name = TextLine(), down = TextLine(), up = TextLine(), arrows: [Glyph] }
    private var rows: [Row] = [], shown: [String] = []
    override var words: String { shown.joined(separator: "\n") }
    init(ink: Ink, _ list: @escaping (Feed) -> [(name: String, down: Double, up: Double)]) {
        super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 0))
        live { [weak self] f in
            guard let self else { return }; let all = list(f), x = all.map(\.name).column(least: 84, gap: 8)
            while rows.count > all.count { let r = rows.removeLast(); [r.name, r.down, r.up].forEach { $0.removeFromSuperlayer() }; r.arrows.forEach { $0.removeFromSuperview() } }
            while rows.count < all.count { let r = Row(arrows: [add(Glyph(.down, 11, 1.7, ink.ink2), 0, 0), add(Glyph(.up, 11, 1.7, ink.ink2), 0, 0)]); for t in [r.name, r.down, r.up] { add(t) }; rows.append(r) }
            shown = zip(rows, all).enumerated().map { i, x2 in
                let (r, v) = x2, y = CGFloat(i) * 24; r.name.set(v.name, Fonts.text(), ink.ink); r.name.put(0, y + 17)
                for (k, (t, n)) in zip([r.down, r.up], [v.down, v.up]).enumerated() { let at = x + CGFloat(k) * 92; r.arrows[k].setFrameOrigin(NSPoint(x: at, y: y + 6.5)); t.set(Format.storage(n).runs(Size.row, ink)); t.put(at + 15, y + 17) }
                return v.name + " " + L("下载") + " " + Format.storage(v.down).text + L("，") + L("上传") + " " + Format.storage(v.up).text
            }
            tall(CGFloat(all.count) * 24)
        }
    }
}

/// 今天断过几次网：几点、断了多久。最多列最近的五次
private final class Outages: Spoken {
    private var rows: [(TextLine, TextLine)] = [], shown: [String] = []
    override var words: String { shown.joined(separator: "\n") }
    /// 今天的，加上现在还没好的
    static func today(_ all: [DetailHelp.Outage], _ f: Feed) -> [DetailHelp.Outage] { all.filter { $0.end == nil || $0.start >= f.day.start || Calendar.current.isDate($0.start, inSameDayAs: f.now.time) } }
    init(ink: Ink, _ list: @escaping () -> [DetailHelp.Outage]) {
        super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 0))
        live { [weak self] f in
            guard let self else { return }; let all = Self.today(list(), f).prefix(5)
            while rows.count > all.count { let r = rows.removeLast(); r.0.removeFromSuperlayer(); r.1.removeFromSuperlayer() }
            while rows.count < all.count { let y = CGFloat(rows.count) * 22; rows.append((add(TextLine(), 0, y + 15.5), add(TextLine(), 52, y + 15.5))) }
            shown = zip(rows, all).map { r, o in
                let at = Format.clock(o.start), say = o.end.map { L("断网 %@", Self.long($0.timeIntervalSince(o.start))) } ?? L("尚未恢复，已持续 %@", Self.long(f.now.time.timeIntervalSince(o.start)))
                r.0.set(at, Fonts.number(Size.body), ink.ink); r.1.set(say, Fonts.text(), o.end == nil && f.now.level(.network) == .warn ? ink.warn : ink.ink); return at + " " + say
            }
            tall(CGFloat(all.count) * 22)
        }
    }
    static func long(_ s: Double) -> String { s < 60 ? L("%d 秒", max(1, Int(s))) : Format.duration(s) }
}
