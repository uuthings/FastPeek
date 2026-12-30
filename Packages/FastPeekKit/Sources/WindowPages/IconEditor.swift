import AppKit
import Core
import Kit

/// 自定义图标：在显示页“菜单栏图标”那张卡下面展开。预览条在卡里，一块一张卡片接在下面：看什么、画成什么、前面放什么。最多四块，至少留一块。
/// 改了菜单栏上马上变。“完成”留下，“取消”回到打开以前；没点按钮就走开的，照现在的样子留下
final class IconEditor: Flow {
    /// 打开以前是什么样，“取消”回到它
    struct Was { var icon: Settings.IconStyle, parts: [IconPart] }
    private(set) var was: Was?
    /// 那一行右头放的：平时一个“编辑”，展开时“取消、完成”。卡片里的预览条
    let start: PushButton, buttons: Line, top: IconStrip
    /// 刚点了“编辑”，已经摆好了
    var onOpen: (() -> Void)?
    fileprivate unowned let pane: SettingsPane
    fileprivate var store: SettingsStore { pane.store }
    fileprivate var feed: Feed { pane.feed }
    private let blocks = Flow(CGRect(x: 0, y: 0, width: SettingsPane.wide, height: 0)), more: PushButton, full = Box(200, 28)
    private var list: [PartBlock] = [], isShowing = false, isLate = false, isDark = false

    init(_ pane: SettingsPane, turn: @escaping (Bool) -> Void) {
        self.pane = pane; let ink = pane.ink, no = PushButton(L("取消"), ink: ink), yes = PushButton(L("完成"), .go, ink: ink); start = PushButton(L("编辑"), ink: ink); buttons = Line([no, yes]); top = IconStrip(ink: ink); more = PushButton(L("添加"), icon: .plus, ink: ink)
        super.init(CGRect(x: 0, y: 0, width: SettingsPane.wide, height: 0)); put(blocks)
        let last = put(SettingSection("", "", pane, hasCard: false), gap: 16); last.rows.put(more); last.rows.put(full); full.add(TextLine(L("最多四项"), Fonts.text(Size.note), ink.ink2), 0, 18); full.add(Voice(CGRect(x: 0, y: 0, width: 80, height: 28)), 0, 0).read(L("最多四项"))
        more.onPress = { [weak self] in self?.grow() }; top.onMove = { [weak self] in self?.move($0, to: $1) }
        // 按钮换掉了，键盘跟到换上来的那个
        func focus(_ old: NSView, _ new: NSView) { if (old.window?.firstResponder as? NSView)?.isDescendant(of: old) == true { DispatchQueue.main.async { new.window?.makeFirstResponder(new) } } }
        start.onPress = { [weak self] in guard let self else { return }; focus(start, yes); begin(); turn(true); onOpen?() }
        yes.onPress = { [weak self] in guard let self else { return }; settle(); focus(buttons, start); turn(false) }
        // 正填着的那一格先交数，再回到以前，不然它交的数会盖回去
        no.onPress = { [weak self] in guard let self else { return }; settle(); focus(buttons, start); if let was { store.edit { $0.icon = was.icon; $0.iconParts = was.parts } }; turn(false) }
    }
    /// 没拼过，或者拼过但没动过，就从正用着的那种改起；动过的一直留着，再点开还是那几块
    private func begin() {
        was = Was(icon: store.value.icon, parts: store.value.iconParts)
        store.edit { v in
            guard v.icon != .custom else { return }
            if v.iconParts.isEmpty || Settings.IconStyle.allCases.contains(where: { $0.parts == v.iconParts }) { v.iconParts = v.icon.parts }; v.icon = .custom
        }
    }
    /// 整页重搭以后接着改
    func resume(_ was: Was) { self.was = was }

    /// 现在是哪几块。存档里空着的，和第一种样式一样
    private static func parts(_ v: Settings) -> [IconPart] { v.iconParts.isEmpty ? v.icon.parts : Array(v.iconParts.prefix(4)) }
    fileprivate func edit(_ i: Int, save: Bool = true, _ change: (inout IconPart) -> Void) {
        store.edit(save: save) { v in var all = Self.parts(v); if all.indices.contains(i) { change(&all[i]); v.iconParts = all } }
    }
    /// 正填着的那一格先收尾：它记着自己是第几块，去掉一块、换了先后以后就对不上了
    private func settle() { if window?.firstResponder is NSText { window?.makeFirstResponder(nil) } }
    /// 再放一块，看头一样还没用过的
    private func grow() {
        settle(); let used = Self.parts(store.value).map(\.reading), r = IconPart.Reading.allCases.first { !used.contains($0) && $0.missing(store.value, feed) == nil } ?? .time
        store.edit { $0.iconParts = Self.parts($0) + [IconPart(first: r)] }; if let b = list.last?.box { pane.reveal(b) }
    }
    fileprivate func cut(_ i: Int) { settle(); store.edit { v in var all = Self.parts(v); if all.count > 1, all.indices.contains(i) { all.remove(at: i); v.iconParts = all } } }
    fileprivate func move(_ i: Int, to n: Int) { settle(); store.edit { v in var all = Self.parts(v); if all.indices.contains(i), all.indices.contains(n) { all.insert(all.remove(at: i), at: n); v.iconParts = all } } }
    /// 找城市的单子还开着的，收起来
    func shut() { list.forEach { $0.shut() } }

    /// 照设置和现在的数换一遍。
    /// 正填着的那一格被换掉时才交数，设置又变一次，换到一半会再叫到这里：先记着，换完照新的再来一遍
    func show(_ v: Settings, _ isDark: Bool) {
        self.isDark = isDark; isLate = isShowing; if isShowing { return }
        isShowing = true; change(to: v); while isLate { isLate = false; change(to: store.value) }; isShowing = false
    }
    private func change(to v: Settings) {
        let parts = Self.parts(v); var isNew = false
        // 块数没变就只换每块里面的，不然正打着字的那一格会丢掉
        if parts.count != list.count {
            blocks.clear(); list = parts.indices.map { i in i < list.count ? list[i] : PartBlock(i, self) }; for b in list { blocks.put(b.box, gap: 16) }; isNew = true
        }
        for (b, p) in zip(list, parts) where b.show(p, v, count: parts.count, isDark) { isNew = true }
        more.isHidden = parts.count >= 4; full.isHidden = !more.isHidden; top.show(v, parts, feed, isDark); if isNew { pane.lay() }
    }
}

extension IconPart {
    /// 刚放上来时的样子：第一种画法，写着数
    init(first r: Reading) { self.init(r, IconPart.pictures(r)[0], number: ![.network, .io, .text].contains(r), text: r == .text ? L("CPU {CPU}，{温度}") : "") }
    /// 改成看别的。画法那边也有就留着；名字、小图标照旧
    func turned(to r: Reading) -> IconPart {
        var p = IconPart(first: r); p.tag = tag; p.second = second; p.hush = hush; p.town = town; p.isNamed = isNamed; if number { p.number = true }; if !text.isEmpty { p.text = text }
        if IconPart.pictures(reading).count > 1, IconPart.pictures(r).contains(picture) { p.picture = picture }
        return p
    }
    /// 一种画法叫什么
    static func name(_ p: Picture?) -> String {
        switch p {
        case nil: L("仅数值"); case .ring: L("环"); case .cores: L("每个核"); case .bar: L("单柱"); case .split: L("双色柱"); case .line: L("曲线"); case .dot: L("圆点")
        case .used: L("已用和剩余"); case .cell: L("电池", of: "图"); case .left: L("剩余时间"); case .speed: L("两行"); case .flow: L("走势图"); case .two: L("两项叠放")
        }
    }
    /// 画成这样是什么意思
    func about(_ tint: IconTint) -> String {
        switch picture {
        case nil: L("仅显示数值")
        case .ring: L("弧长表示比例")
        case .cores: L("每个核对应一根柱")
        case .bar: L("柱高表示比例")
        case .split: L("分别显示系统和用户占用")
        // 变得慢的几样画得长，一秒一变的只画眼前这一会儿
        case .line: [.temperature, .memory, .power].contains(reading) ? L("近两小时的走势") : L("最近半分钟的走势")
        case .dot: tint == .never ? L("图标颜色为“不变色”，圆点不会变色") : L("异常时变色")
        case .used: L("已用和剩余空间")
        case .cell: L("与系统电池图标一致")
        case .left: L("电量和剩余时间")
        case .speed: reading == .io ? L("上方写入，下方读取") : L("上方上传，下方下载")
        case .flow: reading == .io ? L("写入向上，读取向下") : L("上传向上，下载向下")
        case .two: L("两项读数分两行显示")
        }
    }
    /// 图上自己就写着数的、没有图的，不问写不写数
    var asks: Bool { ![nil, .speed, .flow, .left, .used, .two].contains(picture) }
    /// 上传下载都低于自己填的数，图标上先不出现
    func isQuiet(_ s: Snapshot) -> Bool { reading == .network && hush > 0 && max(s.network.up ?? .infinity, s.network.down ?? .infinity) < hush * 1000 }
}
extension IconPart.Reading {
    /// 下拉里写的。英文名字长的几样另有短的
    var title: String {
        switch self { case .temperature: L("温度", of: "岛上放的"); case .io: L("磁盘读写", of: "选项"); case .network: L("网速", of: "选项"); case .power: L("整机功耗", of: "选项"); default: name }
    }
    /// 这台电脑没有这样东西。风扇还没读到时先当作有
    func lacks(_ f: Feed) -> String? {
        if self == .battery, !f.machine.hasBattery { return L("这台电脑没有电池") }
        if self == .fan, f.now.fans.isEmpty, f.now.cpu.temperature != nil { return L("这台电脑没有风扇，或无法读取") }
        return nil
    }
    /// 为什么图标上不会出现。会出现的是 nil
    func missing(_ v: Settings, _ f: Feed) -> String? {
        if let topic, v.off.contains(topic) { return L("“%@”已停用，图标中不显示", ReadsPane.name(topic)) }
        return lacks(f)
    }
}

/// 一块。换了看什么、换了画法，下面该问的几行跟着换
@MainActor private final class PartBlock {
    let box: SettingSection
    private unowned let owner: IconEditor
    private let i: Int, left: Gate, right: Gate, tools: Line, rest: SettingRows, whatRow: SettingRow
    private var what: Choice!, part = IconPart(.time), built: (reading: IconPart.Reading, picture: IconPart.Picture?, lacks: Bool)?
    /// 下面几行里要跟着设置换的
    private var pictures: PictureRow?, pictureRow: SettingRow?, below: Choice?, flag: Switch?, tag: Choice?, words: Entry?, hush: NumberEntry?, hushRow: SettingRow?, city: CityFinder?, named: Switch?

    init(_ i: Int, _ owner: IconEditor) {
        self.i = i; self.owner = owner; let ink = owner.pane.ink; box = SettingSection(L("第 %d 项", i + 1), "", owner.pane)
        func small(_ t: String, _ run: @escaping (IconEditor) -> Void) -> PushButton { PushButton(t, .quiet, small: true, label: t + L("，") + L("第 %d 项", i + 1), ink: ink) { [weak owner] in if let owner { run(owner) } } }
        left = Gate(small(L("左移")) { $0.move(i, to: i - 1) }); right = Gate(small(L("右移")) { $0.move(i, to: i + 1) }); tools = Line([left, right, small(L("移除")) { $0.cut(i) }], gap: 0); box.put(tools: tools)
        weak var me: PartBlock?
        // 单子开着的时候也可能少一样：常驻程序那边关掉了一个模块。照点开那一刻的算
        var open: [IconPart.Reading] = []
        let c = Choice(L("读数"), least: 104, most: 104, ink: ink) { me?.choices().map(\.title) ?? [] } pick: { n in if let me, open.indices.contains(n), case let r = open[n], r != me.part.reading { me.edit { $0 = $0.turned(to: r) } } }; c.onOpen = { open = me?.choices() ?? [] }
        whatRow = box.row(L("读数"), "", c); rest = box.group(); what = c; me = self
    }
    func shut() { city?.shut() }
    private func edit(save: Bool = true, _ change: (inout IconPart) -> Void) { owner.edit(i, save: save, change) }
    /// 能选的几样：没有的部件、关掉的模块不列，正选着的除外
    private func choices(_ all: [IconPart.Reading] = IconPart.Reading.allCases, now: IconPart.Reading? = nil) -> [IconPart.Reading] { all.filter { $0 == now ?? part.reading || $0.missing(owner.store.value, owner.feed) == nil } }
    private func belows() -> [IconPart.Reading] { choices([.temperature, .cpu, .gpu, .memory, .read, .write, .power, .fan, .time].filter { $0 != part.reading }, now: part.below) }

    /// 返回要不要重新摆：行换了、说明变长变短了
    func show(_ p: IconPart, _ v: Settings, count: Int, _ isDark: Bool) -> Bool {
        part = p; let feed = owner.feed, lacks = p.reading.lacks(feed) != nil, was = [whatRow, pictureRow, hushRow].map { $0?.note }
        left.isOff = i == 0; right.isOff = i == count - 1; tools.isHidden = count < 2; what.set(choices().firstIndex(of: p.reading)!); whatRow.note = Remark(p.reading.missing(v, feed) ?? "")
        var isNew = false; if built == nil || built! != (p.reading, p.picture, lacks) { build(lacks); built = (p.reading, p.picture, lacks); isNew = true }
        pictures?.show(p, v, feed, isDark); pictureRow?.note = Remark(p.about(v.iconTint)); below?.set(belows().firstIndex(of: p.below) ?? 0); flag?.set(p.number); tag?.set(p.tag == .word ? 1 : p.tag == .sign ? 2 : 0)
        if let words, !words.isEditing { words.text = p.text }; hush?.set(p.hush); city?.set(CityFinder.title(p.town)); named?.set(p.isNamed); hushRow?.note = Remark(p.isQuiet(feed.now) ? L("当前低于此值，暂不显示") : L("设为 0 时始终显示"))
        return isNew || was != [whatRow, pictureRow, hushRow].map { $0?.note }
    }
    private func build(_ lacks: Bool) {
        // 只是换了画法：那一排小卡留着，键盘停在上面的不会丢；正打着字的也不会
        let r = part.reading, ink = owner.pane.ink, keeps = built?.reading == r && !lacks && built?.lacks == false, old = (pictureRow, pictures)
        rest.clear(keep: keeps ? old.0 : nil); (pictureRow, pictures, below, flag, tag, words, hush, hushRow) = (nil, nil, nil, nil, nil, nil, nil, nil); shut(); (city, named) = (nil, nil); if lacks { return }
        if r == .text { write() } else if IconPart.pictures(r).count > 1 {
            if keeps, let row = old.0 { (pictureRow, pictures) = (row, old.1) } else {
                let p = PictureRow(r, ink: ink) { [weak self] k in self?.edit { $0.picture = k } }; pictures = p; pictureRow = rest.row(L("图形"), "", p, wide: true, own: true)
            }
        }
        if part.picture == .two {
            var open: [IconPart.Reading] = []
            let c = Choice(L("第二行读数"), least: 104, most: 104, ink: ink) { [weak self] in self?.belows().map(\.title) ?? [] } pick: { [weak self] n in if open.indices.contains(n) { self?.edit { $0.second = open[n] } } }; c.onOpen = { [weak self] in open = self?.belows() ?? [] }
            below = c; rest.row(L("第二行读数"), "", c)
        }
        if part.asks { let s = Switch(L("显示数值"), part.number, ink: ink) { [weak self] on in self?.edit { $0.number = on } }; flag = s; rest.row(L("显示数值"), "", s) }
        if r == .time {
            let f = CityFinder.time(L("城市", of: "一座"), pane: owner.pane) { [weak self] in self?.part.town } take: { [weak self] t in self?.edit { $0.town = t } }; city = f; rest.row(L("城市", of: "一座"), "", f, own: true)
            let s = Switch(L("显示城市名"), part.isNamed, ink: ink) { [weak self] on in self?.edit { $0.isNamed = on } }; named = s; rest.row(L("显示城市名"), "", s)
        }
        if r != .text, part.picture != .two {
            let c = Choice(L("标签"), least: 104, most: 104, ink: ink) { [L("无"), L("名称"), L("图标")] } pick: { [weak self] n in self?.edit { $0.tag = [.none, .word, .sign][n] } }; tag = c; rest.row(L("标签"), "", c)
        }
        if r == .network {
            let n = NumberEntry(L("隐藏的流量下限"), part.hush, 0...99999, width: 56, ink: ink) { [weak self] v in self?.edit { $0.hush = v } }; hush = n
            hushRow = rest.row(L("流量低时隐藏"), "", Sentence(L("上传和下载均低于 %@ KB/s"), [n], ink: ink), own: true)
        }
    }
    /// 一段文字：一格打字，下面一排能点着放进去的读数
    private func write() {
        let ink = owner.pane.ink, all = Box(626, 0), e = Entry(L("文字内容"), width: 626, ink: ink); e.onChange = { [weak self] t in self?.edit(save: false) { $0.text = t } }; e.onDone = { [weak self] t in self?.edit { $0.text = t } }; words = e; all.add(e, 0, 0); var x: CGFloat = 0, y: CGFloat = 36
        for r in choices(now: .cpu) where r.isNumber {
            let b = PushButton(r.short, small: true, label: L("插入%@", r.name), ink: ink) { [weak e] in e?.insert("{" + r.short + "}") }; if x > 0, x + b.frame.width > 626 { x = 0; y += 30 }; all.add(b, x, y); x += b.frame.width + 6
        }
        all.setFrameSize(NSSize(width: 626, height: y + 24)); rest.row(L("文字内容"), L("大括号内的读数名称显示为当前数值，可点击下方按钮插入"), all, wide: true, own: true)
    }
}

/// 一排画法，一张小卡画一种，挑一种。每个都是真的图，跟着读数走
private final class PictureRow: Box, Lays {
    private let kinds: [IconPart.Picture?], tiles: [PictureTile], group: TileGroup
    init(_ r: IconPart.Reading, ink: Ink, pick: @escaping (IconPart.Picture?) -> Void) {
        let kinds = IconPart.pictures(r), w = TileGroup.width(626, CGFloat(max(6, kinds.count)), gap: 8), tiles = kinds.map { k in PictureTile(IconPart.name(k), width: w, ink: ink) { pick(k) } }; self.kinds = kinds; self.tiles = tiles
        group = TileGroup(L("图形"), tiles, gap: 8, top: 0, bottom: 0); super.init(group.bounds); addSubview(group)
    }
    func lay() {}
    func show(_ p: IconPart, _ v: Settings, _ feed: Feed, _ isDark: Bool) {
        group.set(kinds.firstIndex(of: p.picture) ?? 0); var v = v; v.icon = .custom; v.paused = false; v.off = []
        for (t, k) in zip(tiles, kinds) { v.iconParts = [IconPart(p.reading, k, number: false, second: p.below)]; t.show(v, feed, isDark) }
    }
}
private final class PictureTile: Press, OneOf {
    private let ink: Ink, plate: Plate, ring = Layer(), back = Layer(), face = FaceView()
    var isStop = false, onArrow: ((Int) -> Void)?
    var isOn = false { didSet { Motion.set(ring, "opacity", to: Float(isOn ? 1 : 0), Motion.move); setAccessibilityValue(isOn ? 1 : 0) } }
    init(_ name: String, width: CGFloat, ink: Ink, press: @escaping () -> Void) {
        self.ink = ink; plate = Plate(ink, ink.paper, radius: 8, lift: .none, edge: ink.edge); super.init(CGRect(x: 0, y: 0, width: width, height: 66), label: name, press: press); setAccessibilityRole(.radioButton); setAccessibilityValue(0)
        plate.frame = bounds; add(plate); shade(ink.ink, radius: 8, over: 0.03, down: 0.06); back.frame = CGRect(x: 0, y: 0, width: width, height: 38); back.cornerRadius = 8; back.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]; add(back)
        face.room = width - 4; addSubview(face); add(TextLine(name, Fonts.text(Size.note), ink.ink, limit: width - 8), width / 2, 56, .center)
        ring.frame = bounds.insetBy(dx: -1, dy: -1); ring.cornerRadius = 9; ring.borderWidth = 2; ring.borderColor = ink.accent; ring.opacity = 0; ring.zPosition = 1; add(ring); onHover = { [weak self] in if let self { plate.edge = $0 ? ink.edge2 : ink.edge } }
    }
    func show(_ v: Settings, _ feed: Feed, _ isDark: Bool) {
        back.backgroundColor = FaceView.sky(isDark); face.show(v, feed, dark: isDark); face.setFrameOrigin(NSPoint(x: ((bounds.width - face.frame.width) / 2).rounded(), y: 8))
    }
    override var acceptsFirstResponder: Bool { super.acceptsFirstResponder && isStop }
    override func keyDown(with e: NSEvent) { switch e.keyCode { case 123, 126: onArrow?(-1); case 124, 125: onArrow?(1); default: super.keyDown(with: e) } }
}

/// 卡片里的预览条：菜单栏的右头，和真的一样大。每块底下写着是第几块，不会出现在图标上的变淡；按住一块能左右拖着换位置
final class IconStrip: Box {
    /// 从第几块拖到第几块
    var onMove: ((Int, Int) -> Void)?
    private let ink: Ink, bar = Layer(), told = TextLine(), hint = TextLine(), voice = Voice(), wifi = Shape(), cell = Shape(), rest = Shape(), cap = Shape(), panel = Shape(), dots = Shape(), clock = TextLine()
    private var slots: [Slot] = [], whole = IconMaker()
    /// 正拖着哪一块、动手那一刻各块在哪
    private var drag: (from: Int, to: Int, at: [CGRect])?
    init(ink: Ink) {
        self.ink = ink; super.init(CGRect(x: 0, y: 0, width: 626, height: 102))
        bar.frame = CGRect(x: 0, y: 4, width: 626, height: 44); bar.cornerRadius = 8; add(bar); for s in [wifi, cell, rest, cap, panel, dots] { add(s) }; add(clock); add(told); add(hint); add(voice, 4, 74)
        // 系统自己的几个图标，照定稿
        wifi.path = SVGPath.parse("M8.5 9.1a1.5 1.5 0 1 1 0 2.9 1.5 1.5 0 0 1 0-2.9zM3.9 6.6a6.6 6.6 0 0 1 9.2 0l-1.2 1.3a4.9 4.9 0 0 0-6.8 0zM1 3.6a10.8 10.8 0 0 1 15 0l-1.3 1.2a9 9 0 0 0-12.4 0z")
        cell.fillColor = nil; cell.lineWidth = 1; cell.path = CGPath(roundedRect: CGRect(x: 0.5, y: 0.5, width: 22, height: 11), cornerWidth: 3.4, cornerHeight: 3.4, transform: nil); cap.path = SVGPath.parse("M24 4v4c.8-.3 1.4-1.1 1.4-2S24.8 4.3 24 4z")
        panel.path = { let p = CGMutablePath(); p.addPath(CGPath(roundedRect: CGRect(x: 0.6, y: 0.6, width: 14.8, height: 5), cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)); return p }(); panel.fillColor = nil; panel.lineWidth = 1.2
        dots.path = { let p = CGMutablePath(); p.addEllipse(in: CGRect(x: 11, y: 1.4, width: 3.4, height: 3.4)); p.addPath(CGPath(roundedRect: CGRect(x: 0, y: 7.2, width: 16, height: 6), cornerWidth: 3, cornerHeight: 3, transform: nil)); p.addEllipse(in: CGRect(x: 1.4, y: 8.6, width: 3.2, height: 3.2)); return p }(); dots.fillRule = .evenOdd
    }
    func show(_ v: Settings, _ parts: [IconPart], _ feed: Feed, _ isDark: Bool) {
        let color = isDark ? Ink.hex(0xF4F6F8) : Ink.hex(0x16191C), locale = Tongue.locale; bar.backgroundColor = FaceView.sky(isDark)
        for s in [wifi, rest, dots] { s.fillColor = color }; cell.strokeColor = color.copy(alpha: 0.45); cap.fillColor = color.copy(alpha: 0.5); panel.strokeColor = color
        // 日期照系统菜单栏的写法，数和字挨着
        let f = DateFormatter(); f.locale = locale; f.setLocalizedDateFormatFromTemplate("MMMdEEE"); clock.set(f.string(from: feed.clock) + " " + WorldClock.time(feed.clock, HomeZone.system), Fonts.text(), color); clock.put(612, 30.5, .right)
        var x = (612 - clock.width).rounded(); x -= 31; for s in [panel, dots] { s.position = CGPoint(x: x, y: 19.5) }
        let battery = feed.now.battery?.percent ?? (feed.machine.hasBattery ? 100 : nil); for s in [cell, rest, cap] { s.isHidden = battery == nil }
        if let battery { x -= 41; for s in [cell, rest, cap] { s.position = CGPoint(x: x, y: 20) }; rest.path = CGPath(roundedRect: CGRect(x: 2, y: 2, width: max(4, 19 * battery / 100), height: 8), cornerWidth: 2, cornerHeight: 2, transform: nil) }
        x -= 32; wifi.position = CGPoint(x: x, y: 20); x -= 15

        // 一块一块分开画：不会出现的那块也画出来，只是变淡，看得出它排在哪
        var one = v; one.icon = .custom; one.off = []; one.paused = false; if drag != nil, slots.count != parts.count { drag = nil; slots.forEach { $0.isLifted = false } }
        while slots.count < parts.count { let i = slots.count, s = add(Slot(ink, isDark), 0, 10); s.onDrag = { [weak self] in self?.pull(i, $0, $1) }; slots.append(s) }; while slots.count > parts.count { slots.removeLast().removeFromSuperview() }
        for (i, (s, p)) in zip(slots, parts).enumerated() {
            var p = p; let isGone = p.reading.missing(v, feed) != nil || p.isQuiet(feed.now); p.hush = 0; one.iconParts = [p]; s.canDrag = parts.count > 1; s.face.show(one, feed, dark: isDark); s.face.alphaValue = isGone ? 0.35 : 1
            s.number.set(String(i + 1), Fonts.text(Size.note, .medium), ink.ink2)
        }
        // 正拖着时谁也不动，松手再摆
        if drag == nil { for s in slots.reversed() { let w = s.face.frame.width; x -= w; s.put(CGRect(x: x - 4, y: 10, width: w + 8, height: 32)); x -= 11 } }
        let isWide = FaceView.isTooWide(whole.make(v, feed).width), says = isWide ? L("较宽，带刘海的屏幕可能显示不全") : L("实际大小，数值为当前读数"), how = parts.count > 1 ? L("拖动可调整顺序") : "", font = Fonts.text(Size.note)
        hint.set(how, font, ink.ink2); hint.put(626, 88, .right); told.set(says, font, isWide ? ink.text(.warn) : ink.ink2, limit: 626 - 4 - hint.width - 16); told.put(4, 88); voice.setFrameSize(NSSize(width: 622, height: 18)); voice.read([says, how].filter { !$0.isEmpty }.joined(separator: L("，")))
    }
    /// 第几块跟着手走了多远。越过谁的中线谁就让开，松手才换
    private func pull(_ i: Int, _ dx: CGFloat, _ done: Bool) {
        guard slots.indices.contains(i) else { return }; if drag == nil { if done { return }; drag = (i, i, slots.map(\.frame)); slots[i].isLifted = true }
        guard var d = drag, d.from == i, d.at.count == slots.count else { return }; let me = d.at[i], go = min(max(dx, d.at[0].minX - me.minX), d.at.last!.maxX - me.maxX), l = me.minX + go + 4, r = me.maxX + go - 4
        d.to = i + d.at.enumerated().count { $0.offset > i && r > $0.element.midX } - d.at.enumerated().count { $0.offset < i && l < $0.element.midX }
        if done { drag = nil; slots[i].isLifted = false; for (s, f) in zip(slots, d.at) { if d.to == i { s.slide(to: f.minX) } else { s.put(f) } }; if d.to != i { onMove?(i, d.to) }; return }
        drag = d; let step = me.width + 3
        for (k, s) in slots.enumerated() { if k == i { s.put(me.offsetBy(dx: go, dy: 0)) } else { s.slide(to: d.at[k].minX + (k > i && k <= d.to ? -step : k < i && k >= d.to ? step : 0)) } }
    }

    /// 一块：真的图标，底下写着第几块。停上去垫一层底，拖着时浮起来
    private final class Slot: Box {
        let face = FaceView(), number = TextLine()
        var onDrag: ((CGFloat, Bool) -> Void)?
        /// 只有一块时没得换
        var canDrag = false { didSet { if canDrag != oldValue { window?.invalidateCursorRects(for: self); paint() } } }
        var isLifted = false { didSet { layer!.zPosition = isLifted ? 1 : 0; paint() } }
        private let back = Layer(), lift: Plate
        private var isOver = false, start: CGFloat?, area: NSTrackingArea?
        init(_ ink: Ink, _ isDark: Bool) {
            lift = Plate(ink, isDark ? Ink.hex(0x2B3036) : Ink.hex(0xFFFFFF), radius: 8, lift: .control, edge: ink.hair); super.init(CGRect(x: 0, y: 0, width: 0, height: 32)); back.cornerRadius = 8; back.backgroundColor = ink.track; add(back); add(lift); add(face, 4, 5); add(number, 0, 0); paint()
        }
        /// 放到这儿，不滑
        func put(_ f: CGRect) { layer?.removeAnimation(forKey: "slide"); if frame != f { frame = f; back.frame = bounds; lift.frame = bounds }; number.put(f.width / 2, 60, .center) }
        func slide(to x: CGFloat) {
            let old = frame.minX; guard old != x else { return }; let shown = (layer?.presentation()?.value(forKeyPath: "transform.translation.x") as? CGFloat ?? 0) + old; setFrameOrigin(NSPoint(x: x, y: frame.minY)); if Motion.isOff { return }
            let a = CABasicAnimation(keyPath: "transform.translation.x"); a.fromValue = shown - x; a.toValue = 0; a.duration = 0.16; a.timingFunction = Motion.ease; layer?.add(a, forKey: "slide")
        }
        private func paint() { back.isHidden = isLifted || !isOver || !canDrag; lift.isHidden = !isLifted }
        override func updateTrackingAreas() {
            super.updateTrackingAreas(); if let area { removeTrackingArea(area) }
            let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a
        }
        override func mouseEntered(with event: NSEvent) { isOver = true; paint() }
        override func mouseExited(with event: NSEvent) { isOver = false; paint() }
        override func mouseDown(with e: NSEvent) { if canDrag { start = e.locationInWindow.x; NSCursor.closedHand.set() } else { super.mouseDown(with: e) } }
        override func mouseDragged(with e: NSEvent) { if let start { NSCursor.closedHand.set(); onDrag?(e.locationInWindow.x - start, false) } }
        override func mouseUp(with e: NSEvent) { if let start { onDrag?(e.locationInWindow.x - start, true); NSCursor.openHand.set() }; start = nil }
        override func resetCursorRects() { if canDrag { addCursorRect(bounds, cursor: .openHand) } }
    }
}
