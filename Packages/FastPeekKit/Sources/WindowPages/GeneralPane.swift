import AppKit
import Core
import Kit

/// 通用：平时怎么写；记着的数据留多久、删哪几样，整份设置带走；自检
final class GeneralPane: SettingsPane {
    private let agent: AgentLink, stress: StressLog, openHistory: () -> History
    private var history: History?
    private var refreshAgent = {}, refreshCheck = {}, finder: CityFinder?

    /// history 要看从哪天记起时才打开。stress 是压力测试的记录，不在历史库里
    init(feed: Feed, ink: Ink, store: SettingsStore, agent: AgentLink, stress: StressLog, history: @escaping () -> History) {
        self.agent = agent; self.stress = stress; openHistory = history
        super.init(.general, feed: feed, ink: ink, store: store)
        usual(); data(); checks()
        agent.onChange = { [weak self] in self?.refreshAgent(); self?.refreshCheck() }; refreshAgent(); sync()
    }
    override func leave() { isGone = true; ticks?.close(); finder?.shut(); super.leave(); agent.onChange = nil; checking?.cancel(); history = nil }

    /// 今天 9:12、昨天 9:12、12 月 20 日
    static func when(_ t: Date, _ now: Date, _ cal: Calendar = .current) -> String {
        let clock = Format.clock(t, calendar: cal)
        if cal.isDate(t, inSameDayAs: now) { return L("今天 %@", clock) }
        if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(t, inSameDayAs: y) { return L("昨天 %@", clock) }
        return day(t, now: now, cal)
    }

    // MARK: 平时

    private func usual() {
        let s = section(L("常规")), agent = agent
        let login = Switch(L("登录时打开"), agent.state.login, ink: ink) { [weak self] on in self?.ask(agent, on ? .login : .noLogin) }, row = s.row(L("登录时打开"), "", login)
        refreshAgent = { [weak self, weak row] in login.set(agent.state.login); row?.note = Remark(agent.state.loginBlocked ? L("已在系统设置中关闭，请前往开启") : ""); self?.lay() }
        s.pick(L("语言"), [(.system, L("跟随系统")), (.zh, "中文"), (.en, "English")], \.language)
        homeZone(in: s)
        s.pick(L("温度单位"), [(false, L("摄氏 °C")), (true, L("华氏 °F"))], \.fahrenheit)
        s.pick(L("网速单位"), [(false, "MB/s"), (true, "Mbps")], \.bits) { $0.bits ? L("与宽带标称的单位一致") : L("与下载文件时显示的单位一致") }
    }

    /// 主时区：默认跟着系统，也能定在任意一座城市。按离电脑多远分组，每一组写那边现在几点，不在同一天的再写几号
    private func homeZone(in s: SettingSection) {
        let store = store, find = CityFinder(L("主时区"), hint: L("搜索城市"), asChoice: true, pane: self) { [weak self] words in
            guard let t = self?.feed.clock else { return [] }; let v = store.value, auto = L("跟随系统")
            return ([auto, "system"].contains { words.isEmpty || $0.localizedCaseInsensitiveContains(words) } ? [CityFinder.Item(town: .here, title: auto, head: "", isNow: v.homeCity == nil)] : [])
                + CityFinder.cities(words, from: HomeZone.system, at: t, also: v.homeCity).map { c in CityFinder.Item(town: .city(c), title: WorldClock.name(c), head: Self.head(c.timeZone, t, v.hours), isNow: c.id == v.homeCity?.id) }
        } take: { t in store.edit { if case let .city(c) = t { $0.homeCity = c } else { $0.homeCity = nil } } }
        s.row(L("主时区"), "", find, own: true) { $0.homeCity == nil ? L("当前为%@时间，用于时间、日期和流量统计", WorldClock.name(HomeZone.city($0))) : L("不随电脑时区变化，用于时间、日期和流量统计，并在面板和展开的灵动岛中显示") }
        onSync { [weak find] in find?.set($0.homeCity.map { WorldClock.name($0) } ?? L("跟随系统")) }; finder = find
    }
    /// 现在 17:42、现在 22 日 17:42
    static func head(_ z: TimeZone, _ t: Date, _ hours: HourStyle, from here: TimeZone = HomeZone.system) -> String {
        let clock = WorldClock.time(t, z, hours); guard WorldClock.day(z, from: here, at: t) != 0 else { return L("现在 %@", clock) }
        var c = Calendar(identifier: .gregorian); c.timeZone = z; return L("现在 %@ %@", Format.date(t, Tongue.isChinese ? "d" : "MMMd", calendar: c), clock)
    }

    // MARK: 自检

    private var checking: Task<Void, Never>?
    /// 真读之前先让常驻程序看一眼最新的，它就在本机，半秒足够；没在跑也不用一直等。换掉它就不用真读，给预览和测试用
    static var runCheck: (Settings, AgentLink) async -> [SelfCheck.Row] = { s, agent in
        agent.look(); try? await Task.sleep(for: .milliseconds(500)); return await SelfCheck.run(s, agent: agent.state)
    }
    /// 上一遍查到的，和那时权限给了没有。换了深浅色整页要重搭，所以不跟着页走；话是照当时的语言和单位写的，这两样变了就不能再用
    static var last: (rows: [SelfCheck.Row], agent: AgentState, wording: String, isOpen: Bool, at: Date)?
    private var wording: String { let s = store.value; return "\(s.language.rawValue) \(s.fahrenheit) \(s.bits)" }
    /// 查到一半先别重搭，不然这一遍白查
    override var isBusy: Bool { checking != nil }

    private func checks() {
        let s = section(L("自检"), L("更新系统或更换电脑后，检查读数是否正常")), go = PushButton(L("检查"), ink: ink), gate = Gate(go), more = PushButton(L("查看全部"), .quiet, ink: ink)
        let row = s.row(L("检查全部读数"), "", Line([more, gate])), bad = s.group(), list = s.group()
        refreshCheck = { [weak self, weak row, weak bad, weak list] in
            guard let self, let row, let bad, let list else { return }
            let last = Self.last.flatMap { $0.wording == self.wording ? $0 : nil }, rows = last?.rows ?? [], n = SelfCheck.count(rows), isOpen = last?.isOpen == true
            row.replaceName(last == nil ? L("检查全部读数") : n.good == n.all ? L("%d 项读数，全部正常", n.all) : L("%d 项读数，%d 项正常", n.all, n.good))
            row.note = Remark(isBusy ? L("正在检查…") : last.map { L("检查于%@", Self.when($0.at, Date())) } ?? "")
            go.set(last == nil ? L("检查") : L("重新检查")); gate.isOff = isBusy; more.isHidden = last == nil || isBusy; more.set(isOpen ? L("收起") : L("查看全部")); row.lay()
            // 没读到的、差权限的单独列出来，说清为什么
            bad.clear(); for r in rows where r.state == .bad || r.lock != nil {
                let isDone = r.lock.map { self.agent.state.allows($0) && last?.agent.allows($0) == false } == true, allow = r.lock.flatMap { lock in isDone ? nil : PushButton(L("允许"), small: true, label: L("允许%@", r.name), ink: self.ink) { [weak self] in if let self { self.ask(self.agent, lock == .location ? .location : .localNetwork) } } }
                bad.row(r.full, isDone ? L("已允许，重新检查后显示结果") : r.text, allow)
            }
            // 七十来行，点开了才搭
            list.clear(); if isOpen { var group = ""; for r in rows { list.rows.put(CheckRow(r, title: r.group == group ? nil : r.group, ink: self.ink)); group = r.group }; list.rows.put(Box(626, 6)) }
            lay()
        }
        more.onPress = { [weak self] in Self.last?.isOpen.toggle(); self?.refreshCheck() }
        go.onPress = { [weak self] in
            guard let self, checking == nil else { return }
            checking = Task { [weak self, settings = store.value, agent] in
                let was = agent.state, rows = await Self.runCheck(settings, agent); guard let self, !Task.isCancelled else { return }
                checking = nil; Self.last = (rows, was, wording, Self.last?.isOpen == true, Date()); refreshCheck()
            }
            refreshCheck()
        }
        onSync { [weak self] _ in self?.refreshCheck() }
    }

    // MARK: 数据

    private func data() {
        let s = section(L("数据"), L("仅保存在本机，不上传")); spans(s); wiping(s)
        let back = Twice(L("恢复默认"), L("再次点击确认"), ink: ink) { [weak self] in guard let self else { return }; var new = Settings(); new.greeted = store.value.greeted; swap(new, L("已恢复默认设置")) }
        back.onTurn = { [weak self] in self?.lay() }
        s.row(L("全部设置"), L("用于更换电脑时迁移"), Line([PushButton(L("导出"), label: L("导出全部设置"), ink: ink) { [weak self] in self?.export() }, PushButton(L("导入"), label: L("导入全部设置"), ink: ink) { [weak self] in self?.load() }, back]))
    }
    /// 页已经关了。关页时系统会让正填着的那一格收尾，那时没处问，会丢东西的就不改
    private var isGone = false
    private var past: History { let h = history ?? openHistory(); history = h; return h }
    /// 每一样从什么时候记起，没有记录的不写
    private var firsts: [Keep: Date] { var f = past.firsts; f[.stress] = stress.times.last; return f }
    /// 换成这份设置，哪几样会丢掉已经记着的
    private func losing(_ new: Settings) -> [Keep] {
        let old = store.value, short = Keep.allCases.filter { k in new.days(k).map { $0 < old.days(k) ?? .max } ?? false }; guard !short.isEmpty else { return [] }
        let first = firsts, now = Date(); return short.filter { k in first[k].map { $0 < Keep.start(new.days(k) ?? .max, now: now) } ?? false }
    }
    /// 整份设置换掉。留多久会变短的话那一块不动，也照实说一声
    private func swap(_ new: Settings, _ says: String) { var isKept = false; store.edit { isKept = $0.replace(with: new) }; say(isKept ? says + L("，数据保留时间不变") : says) }
    /// 温度、CPU；多于三样只写几样
    static func list(_ all: [Keep]) -> String { all.count > 3 ? L("%d 样", all.count) : all.map(\.name).joined(separator: L("、")) }
    /// 哪一天：今年的写 12 月 24 日，更早的写上是哪年
    static func day(_ t: Date, now: Date = Date(), _ cal: Calendar = .current) -> String {
        Format.date(t, cal.isDate(t, equalTo: now, toGranularity: .year) ? "MMMd" : "yMMMd", calendar: cal)
    }
    /// 从哪天记起，后面接着写。今天才开始的写几点
    static func since(_ t: Date, now: Date = Date(), _ cal: Calendar = .current) -> String { loose(cal.isDate(t, inSameDayAs: now) ? L("今天 %@", Format.clock(t, calendar: cal)) : day(t, now: now, cal)) }
    /// 中文里，它末尾是数，后面还要接字的
    static func loose(_ s: String) -> String { Tongue.isChinese && s.last?.isNumber == true ? s + " " : s }
    /// 它以数开头，前面接着字的
    static func spaced(_ s: String) -> String { Tongue.isChinese && s.first?.isNumber == true ? " " + s : s }

    // MARK: 留多久

    /// 十样分开设的那几行露着没有。换了深浅色整页要重搭，所以不跟着页走
    static var isApart = false

    private func spans(_ s: SettingSection) {
        let more = Unfold(L("分开设"), ink: ink), row = s.row(L("统计数据保留时间"), "", Line([more] + span(nil))), each = s.rows.put(Flow(CGRect(x: 16, y: 0, width: 610, height: 0)))
        for k in Keep.allCases { each.put(Slim(k.name, Line(span(k)), width: 610, ink: ink)) }
        more.onPress = { [weak self] in Self.isApart.toggle(); self?.sync() }
        onSync { [weak row, weak each, weak more] s in
            let own = Keep.allCases.filter { s.keepApart[$0.rawValue] != nil }; more?.isOpen = Self.isApart; each?.isHidden = !Self.isApart
            // 收着时，另外设了哪几样也写出来，免得忘了
            let words = s.keep.days > 0 ? L("到期后自动删除") : L("不自动删除，每年约增加 7 MB")
            row?.note = Remark(own.isEmpty || Self.isApart ? words : words + (own.count > 3 ? L("。%d 项已单独设置", own.count) : L("。%@已单独设置", Self.list(own))))
        }
    }
    /// 一个下拉，挑了“自定义天数”的左边多一个填天数的框。k 空着是总的那个
    private func span(_ k: Keep?) -> [NSView] {
        let name = k?.name ?? L("统计数据"), usual = KeepSpan.usual + [0], first = k == nil ? 0 : 1, range = KeepSpan.range
        let names = (k == nil ? [] : [L("默认跟随")]) + [L("30 天"), L("3 个月"), L("1 年"), L("一直保留"), L("自定义天数")], own = names.count - 1
        func now(_ s: Settings) -> KeepSpan? { if let k { s.keepApart[k.rawValue] } else { s.keep } }
        weak var box: NumberEntry?, list: Choice?
        let days = NumberEntry(L("%@保留天数", name), 30, Double(range.lowerBound)...Double(range.upperBound), unit: L("天"), width: 60, late: true, ink: ink) { [weak self] v in if let box { self?.keep(k, KeepSpan(Int(v.rounded()), isOwn: true), by: box) } }
        let pick = Choice(L("%@保留时间", name), ink: ink, { names }) { [weak self] i in
            guard let self, let list else { return }; let s = store.value
            if i < first { keep(k, nil, by: list) } else if i < own { keep(k, KeepSpan(usual[i - first]), by: list) }
            // 先照现在的天数填上，什么都不删，填了更小的数再问。现在是一直留着的，先填两年
            else if now(s)?.isOwn != true { keep(k, KeepSpan(k.map { s.days($0) ?? 730 } ?? (s.keep.days > 0 ? s.keep.days : 730), isOwn: true), by: list) }
        }
        (days.input as? NSTextField)?.formatter = Digits(String(range.upperBound).count); box = days; list = pick; days.onBad = { [weak self] in if !$0.isEmpty { self?.say($0, icon: .info) } }
        onSync { [weak days, weak pick] s in
            // 不在现成那几档里的，都算自己填的
            let v = now(s), i = v.map { v in v.isOwn ? own : usual.firstIndex(of: v.days).map { $0 + first } ?? own } ?? 0
            pick?.set(i); days?.isHidden = i != own; if let v, v.days > 0 { days?.set(Double(v.days)) }
        }
        return [days, pick]
    }
    /// 改一样（k 空着是总的那个）留多久，new 空着是跟着总的。会丢掉已经记着的先问一句，写明哪天以前的；取消就退回原来的
    private func keep(_ k: Keep?, _ new: KeepSpan?, by v: NSView) {
        func put(_ s: inout Settings) { if let k { s.keepApart[k.rawValue] = new } else if let new { s.keep = new } }
        var next = store.value; put(&next); guard next != store.value else { return }
        let box = v as? NumberEntry, old = (k.map { store.value.keepApart[$0.rawValue] } ?? store.value.keep)?.days
        let go = { [weak self] in
            guard let self else { return }; let isShorter = !next.shortened(from: store.value).isEmpty; store.edit(put)
            // 旧的由常驻程序删。它一句一句地听，等它再回一声，就是删完了，占多大才读得准
            if isShorter { past.refresh { [weak self] in self?.tell() } }
            if box != nil, let new { say(L("%@保留时间已改为 %d 天", k?.name ?? L("统计数据"), new.days)) }
        }
        guard !losing(next).isEmpty, let n = k == nil ? next.keep.days : next.days(k!) else { return go() }
        // 弹窗收起来，键盘又回到那个框里。人已经离开它了，不留在里面
        let out = { [weak self, weak box] in if box != nil { self?.window?.makeFirstResponder(nil) } }, no = { [weak self, weak box] in if let old { box?.back(to: Double(old)) }; out(); self?.sync() }
        guard !isGone else { return }; let from = Self.day(Keep.start(n, now: Date()))
        ask(by: v, k.map { L("%@保留时间改为 %d 天", $0.name, n) } ?? L("保留时间改为 %d 天", n), k == nil && !next.keepApart.isEmpty ? L("将立即删除%@以前的记录，无法恢复。单独设置的项目不受影响。", from) : L("将立即删除%@以前的记录，无法恢复。", from), button: L("删除旧记录"), no: no, yes: { out(); go() })
    }

    // MARK: 删哪几样

    private var ticks: Ticks?
    private var tell = {}

    private func wiping(_ s: SettingSection) {
        let wipe = PushButton(L("删除"), .red, label: L("删除数据"), ink: ink), gate = Gate(wipe), row = s.row(L("删除数据"), "", gate); row.tint = ink.hot
        tell = { [weak self, weak row, weak gate] in
            guard let self, let row, let gate, !isWiping else { return }; let all = kept().values, size = OwnUse.historySize(stress).map { Format.storage($0).text } ?? "—"
            row.note = Remark(all.min().map { L("记录始于%@，占用 %@，删除后无法恢复", Self.spaced(Self.since($0)), size) } ?? L("已全部删除，从现在重新记录")); gate.isOff = all.isEmpty
        }
        onSync { [weak self] _ in self?.tell() }
        wipe.onPress = { [weak self, weak wipe] in if let wipe { self?.pick(by: wipe) } }
        wiping = { [weak self, weak row, weak gate] in row?.note = Remark(L("正在删除…")); gate?.isOff = true; self?.lay() }
    }
    private var wiping = {}, isWiping = false
    /// 每一样从哪天记起。过期的一小时清一回，还没清到的不算，所以最早到期限那天
    private func kept() -> [Keep: Date] { let s = store.value, now = Date(); return firsts.reduce(into: [:]) { out, x in out[x.key] = s.days(x.key).map { max(x.value, Keep.start($0, now: now)) } ?? x.value } }

    /// 开勾选单。had 是问了一遍又取消的，勾的还在
    private func pick(by v: NSView, had: Set<Keep>? = nil) {
        let all = kept(), kinds = Keep.allCases, items = kinds.map { k -> Ticks.Item in
            guard let t = all[k] else { return .init(name: k.name, note: L("没有记录"), has: false) }
            return .init(name: k.name, note: k == .stress ? L("%d 次，最早%@", stress.times.count, Self.spaced(Self.day(t))) : L("%@到现在", Self.since(t)))
        }
        ticks?.close(); ticks = .open(by: v, in: self, L("选择要删除的数据"), L("未选择的数据和设置不受影响。"), items, picked: had.map { h in Set(kinds.indices.filter { h.contains(kinds[$0]) }) }, button: L("删除"), ink: ink) { [weak self, weak v] n in
            guard let self, let v else { return }; let what = kinds.indices.filter(n.contains).map { kinds[$0] }
            // 一样的名字不从中间断开：字和字之间夹一个看不见、不许断的
            let names = what.map { Tongue.isChinese && $0.name.count > 3 ? $0.name.map(String.init).joined(separator: "\u{2060}") : $0.name }.joined(separator: L("、")), sorry = L("删除后无法恢复，将从现在重新记录。")
            ask(by: v, what.count == all.count ? L("删除全部数据") : what.count > 1 ? L("删除所选 %d 项数据", what.count) : L("删除%@记录", what[0].name), what.count > 1 ? names + "\n" + sorry : sorry, button: L("确认删除"),
                no: { [weak self, weak v] in if let v { self?.pick(by: v, had: Set(what)) } }, yes: { [weak self] in self?.wipe(what) })
        }
    }
    /// 历史是常驻程序删，等它说删完了再说；压力测试的记录是一个个文件，自己删
    private func wipe(_ what: [Keep]) {
        let began = Date().addingTimeInterval(-60), base = Keep.inHistory.intersection(what); isWiping = true; wiping()
        let end = { [weak self, stress] (isDone: Bool) in
            // 页关了也接着删完
            if isDone, what.contains(.stress) { stress.clear() }; guard let self, isWiping else { return }; isWiping = false
            // 真没了才说删掉了。删完又接着记，头一条是刚刚的
            let left = firsts, bad = what.filter { k in left[k].map { $0 < began } ?? false }; tell(); lay(); guard isDone else { return lost() }
            if !bad.isEmpty { say(L("%@未能删除，请重试", Self.list(bad)), bad: true, seconds: 5) } else { say(what.count == Keep.allCases.count || left.isEmpty ? L("已全部删除，从现在重新记录") : L("已删除%@，从现在重新记录", Self.list(what))) }
        }
        guard !base.isEmpty else { return end(true) }
        past.clear(base) { end(true) }; agent.look { if !$0 { end(false) } }
    }

    // MARK: 整份设置

    private func export() {
        let p = NSSavePanel(); p.nameFieldStringValue = L("FastPeek 设置") + ".json"; p.allowedContentTypes = [.json]
        guard let window else { return }
        p.beginSheetModal(for: window) { [weak self] r in
            guard let self, r == .OK, let u = p.url, let text = SettingsStore.encode(store.value) else { return }
            do { try text.write(to: u, atomically: true, encoding: .utf8); say(L("已保存")) } catch { say(L("保存失败：%@", error.localizedDescription), bad: true) }
        }
    }
    private func load() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.json]; guard let window else { return }
        p.beginSheetModal(for: window) { [weak self] r in
            guard let self, r == .OK, let u = p.url else { return }
            if !take((try? String(contentsOf: u, encoding: .utf8)) ?? "") { say(L("此文件不是 FastPeek 的设置"), bad: true) }
        }
    }
    /// 认得出至少一项才算我们的文件
    func take(_ text: String) -> Bool {
        guard var new = SettingsStore.decode(text), let has = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], has["icon"] != nil else { return false }
        new.greeted = true; swap(new, L("已导入设置")); return true
    }
}

extension SettingsPane {
    /// 请常驻程序做一件事。它没在跑就没人做，等不到回音要说一声
    func ask<S>(_ link: Link<S>, _ a: S.Ask) { link.ask(a) { [weak self] in if !$0 { self?.lost() } } }
    func lost() { say(L("FastPeek 后台程序未运行，无法执行"), bad: true, seconds: 5) }
}

private extension AgentState { func allows(_ l: SelfCheck.Lock) -> Bool { (l == .location ? location : localNetwork) == .allowed } }
private extension SelfCheck.Row {
    var lock: SelfCheck.Lock? { if case .locked(let l) = state { l } else { nil } }
    /// 单独拿出来说时，要带上是哪一类的
    var full: String { group == name || lock != nil ? name : group + " " + name }
}

/// 自检全部列出来时的一条，高 28：左边叫什么，右边读到的数，没读到的写原因。一类的头一条上面写类名
private final class CheckRow: Box {
    init(_ r: SelfCheck.Row, title: String?, ink: Ink) {
        let y: CGFloat = title == nil ? 0 : 30; super.init(CGRect(x: 0, y: 0, width: 626, height: y + 28))
        if let title { add(TextLine(title, Fonts.text(Size.note, .medium), ink.ink2), 0, 22) }
        let name = add(TextLine(r.name, Fonts.text(), r.state == .absent ? ink.ink2 : ink.ink, limit: 300), 0, y + 18), isGood = r.state == .good
        add(TextLine(r.text, Fonts.text(isGood ? Size.body : Size.note), isGood ? ink.ink : r.state == .bad ? ink.warn : ink.ink2, limit: 610 - name.width), 626, y + 18, .right)
        add(Voice(CGRect(x: 0, y: y, width: 626, height: 28)), 0, y).read(r.full, r.text)
    }
}

/// 只收数字，最多 most 位。多打的那一位进不去，光标不动；粘进来的先去掉不是数字的，再截到放得下为止
private nonisolated final class Digits: Formatter {
    private let most: Int
    init(_ most: Int) { self.most = most; super.init() }
    required init?(coder: NSCoder) { nil }
    override func string(for x: Any?) -> String? { x as? String }
    override func getObjectValue(_ x: AutoreleasingUnsafeMutablePointer<AnyObject?>?, for s: String, errorDescription: AutoreleasingUnsafeMutablePointer<NSString?>?) -> Bool { x?.pointee = s as NSString; return true }
    override func isPartialStringValid(_ new: AutoreleasingUnsafeMutablePointer<NSString>, proposedSelectedRange at: NSRangePointer?, originalString old: String, originalSelectedRange was: NSRange, errorDescription: AutoreleasingUnsafeMutablePointer<NSString?>?) -> Bool {
        let isGood = { (s: String) in s.allSatisfy { ("0"..."9").contains($0) } }, all = new.pointee, kept = old.utf16.count - was.length, count = all.length - kept
        if all.length <= most, isGood(all as String) { return true }; guard count > 0, all.length >= was.location + count else { return false }
        let fresh = all.substring(with: NSRange(location: was.location, length: count)).filter { isGood(String($0)) }.prefix(max(0, most - kept))
        if !fresh.isEmpty { new.pointee = (old as NSString).replacingCharacters(in: was, with: String(fresh)) as NSString; at?.pointee = NSRange(location: was.location + fresh.count, length: 0) }
        return false
    }
}

/// 点一下，底下多出几行；再点收起来。字后面的箭头朝着要去的那边
private final class Unfold: Press {
    private let sign: Glyph
    init(_ name: String, ink: Ink) {
        let t = TextLine(name, Fonts.text(Size.body, .medium), ink.ink2); sign = Glyph(.chevron, 14, 1.6, ink.ink2)
        super.init(CGRect(x: 0, y: 0, width: ceil(t.width) + 44, height: 28), label: name); shade(ink.ink, radius: 8); add(t, 12, 19); add(sign, bounds.width - 26, 7); setAccessibilityExpanded(false)
    }
    var isOpen = false { didSet {
        guard isOpen != oldValue else { return }; setAccessibilityExpanded(isOpen)
        // 翻里面画的那一笔：视图自己的图层归系统摆，翻了会被它改回去
        (sign.layer?.sublayers?.first as? Shape)?.setAffineTransform(isOpen ? CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 14) : .identity)
    } }
}

/// 归在上面那一行底下的一行，矮一点：左边名字，右边控件
private final class Slim: Box, Lays {
    private let control: NSView & Lays
    init(_ name: String, _ control: NSView & Lays, width: CGFloat, ink: Ink) { self.control = control; super.init(CGRect(x: 0, y: 0, width: width, height: 40)); add(TextLine(name, Fonts.text(), ink.ink), 0, 25); addSubview(control); lay() }
    func lay() { control.lay(); control.setFrameOrigin(NSPoint(x: bounds.width - control.frame.width, y: ((bounds.height - control.frame.height) / 2).rounded())) }
}
