import AppKit
import Core
import Kit

/// 磁盘，分两块：由哪几块组成、写和读两条柱；每一块盘和它的健康
final class DiskPage: DetailPage {
    override var needs: Set<Feed.Need> { [.basics, .procs] }
    init(_ s: Setup) {
        super.init(.disk, L("磁盘"), s); let ink = s.ink
        lay(Lead(.diskFree, ink: ink, say: { let l = $0.now.level(.disk); return Remark($0.now.disk.main == nil ? L("无法读取") : l == .normal ? L("剩余") : L("剩余，空间不足"), l) }) { f in f.now.disk.main.map { [ink.note(L("共 %@", Self.size($0.total).text))] } ?? [] }, tabs: [
            Tab(title: L("空间和读写"), metric: nil) { Self.space($0, s) },
            Tab(title: L("每块盘和健康"), metric: nil) { Self.each($0, ink) },
        ])
    }
    private static func space(_ b: Stack, _ s: Setup) {
        let ink = s.ink; b.put(Still.parts(ink: ink, Parts.disk))
        let says = ["", L("空间不足时由系统自动清理"), ""]
        b.put(Rows(s.legend, ink: ink) { f in zip(Parts.disk(f), says).map { p, say in Line(p.name, size(p.value), note: say, swatch: p.color(ink)) } }, gap: 12)
        let flow = Stack(); flow.put(DuoGraph((.diskWrite, L("写")), (.diskRead, L("读")), height: 78, ink: ink, show: { Format.io($0) }) { $0.high($1, ink) { Format.io($0) } }); flow.put(Graphs.seconds(360, ink: ink), gap: 4)
        flow.put(Sums(L("自开机起"), ink: ink) { [(L("写"), $0.now.disk.totalWritten), (L("读"), $0.now.disk.totalRead)] }, gap: 8)
        b.put(Section(L("读写"), ink: ink, gap: 9, note: { _ in Remark(Graphs.span()) }, right: { f in
            [ink.note(L("写") + " ")] + f.now[.write].runs(Size.body, ink) + [ink.note("　" + L("读") + " ")] + f.now[.read].runs(Size.body, ink)
        }, flow))
        b.put(Who(L("读写最高"), .io, empty: L("没有软件读写磁盘"), s))
    }
    private static func each(_ b: Stack, _ ink: Ink) {
        b.put(Volumes(ink: ink) { $0.main.map { [$0] } ?? [] })
        b.put(Gauges(1, ink: ink) { f in
            let used = f.now.disk.worn?.lifeUsed, left = used.map { max(0, 100 - $0) }; return [Gauge(L("健康"), left.map { $0 / 100 }, left.map { .whole($0, "%") }, life(used), left.map { $0 < 10 ? .warn : .normal } ?? .normal)]
        }, gap: 16)
        b.put(Facts(2, .small, ink: ink) { f in
            let h = f.now.disk.worn
            return [
                Fact(L("温度"), h?.temperature.map { Format.degree($0) }, L("长时间拷大文件时看它"), .of(temperature: h?.temperature?.rounded())),
                Fact(L("通电"), h?.powerOnHours.map { .whole($0, L("小时")) }, h?.powerOnHours.map { L("累计 %d 天", Int(($0 / 24).rounded())) } ?? ""),
                Fact(L("累计写入"), h?.written.map { Format.storage($0) }, L("自出厂起")), Fact(L("累计读取"), h?.read.map { Format.storage($0) }, L("自出厂起")),
                Fact(L("异常断电"), h?.unsafeShutdowns.map { .whole(Double($0), L("次")) }, L("未关机时断电的次数")), Fact(L("错误"), h?.errors.map { .whole(Double($0)) }, L("出现错误时应先备份"), (h?.errors ?? 0) > 0 ? .warn : .normal),
                Fact(L("备用块"), h?.spare.map { .whole($0, "%") }, L("替换损坏区域，用尽应更换硬盘")),
            ]
        }, gap: 16)
        let rest = Volumes(ink: ink) { d in d.volumes.filter { $0.path != d.main?.path } }
        // 小标题比里面的先写，所以问的是“现在该列哪几块”，不是“已经列了哪几块”。里面有自带的卷，就不能都叫外接的
        b.put(Section("", ink: ink, gap: 10, lone: true, title: { [weak rest] f in rest?.list(f).contains(where: \.isInternal) == true ? L("其他磁盘") : L("外接磁盘") }, note: { [weak rest] f in Remark(rest?.list(f).isEmpty == false ? L("鼠标悬停可打开或推出") : L("连接后显示在此处")) }, rest))
    }
    /// 几块加起来要看着对得上，所以 1 TB 以下一律写 GB，不到 1 GB 的也不换成 MB
    static func size(_ bytes: Double) -> Amount { bytes < 999.5e9 ? .whole(bytes / 1e9, "GB") : Format.storage(bytes) }
    static func life(_ used: Double?) -> String {
        guard let used else { return "" }
        let left = max(0, 100 - Int(used.rounded()))
        return L("剩余寿命 %d%%，%@", left, left >= 90 ? L("状态良好") : left >= 50 ? L("状态正常") : left >= 10 ? L("磨损较多") : L("应备份并更换"))
    }
}

private extension Disk {
    /// 外面放的那块的健康。自带的几个卷在同一块盘上，算系统盘的
    var worn: Health? { main?.isInternal == false ? main?.health : health }
}

/// 一行里几个合计：开机以来　写 1.2 TB　读 1.2 TB
private final class Sums: Spoken {
    private var shown = ""
    override var words: String { shown }
    init(_ name: String, ink: Ink, _ list: @escaping (Feed) -> [(String, Double?)]) {
        super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 16)); let line = add(TextLine(), 0, 12)
        live { [weak self] f in
            let r = [ink.note(name)] + list(f).flatMap { [ink.note($0, gap: 16)] + ($1.map { Format.storage($0) } ?? .missing).runs(Size.body, ink, before: 5) }; line.set(r); self?.shown = r.words
        }
    }
}

/// 几块盘，一块接一块：名字、剩多少，下面一根横条，再下面是型号这些；外接的多一行读写速度和健康。鼠标停上去，右下角露出“在访达里打开”和“推出”
private final class Volumes: Box {
    private let ink: Ink, pick: (Disk) -> [Disk.Volume]; private var rows: [Row] = [], gone: Set<String> = []
    init(ink: Ink, _ pick: @escaping (Disk) -> [Disk.Volume]) {
        self.ink = ink; self.pick = pick; super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 0))
        live { [weak self] f in self?.show(f.now) }
    }
    /// 剩多少一分钟才读一次，推出成功的先自己藏起来，等新的名单里真没有它了再忘掉
    func list(_ f: Feed) -> [Disk.Volume] { list(f.now) }
    private func list(_ now: Snapshot) -> [Disk.Volume] { let all = pick(now.disk); gone.formIntersection(all.map(\.path)); return all.filter { !gone.contains($0.path) } }
    private func show(_ now: Snapshot) {
        let list = list(now), main = now.disk.main
        for r in rows where !list.contains(where: { $0.path == r.path }) { r.removeFromSuperview() }
        var y: CGFloat = 0
        rows = list.map { v in
            let r = rows.first { $0.path == v.path } ?? add(Row(v, ink) { [weak self] in self?.gone.insert($0); self?.show(now) }, 0, 0)
            // 外面放的那块，速度在另一块里，健康就在它下面；自带的几个卷在同一块盘上，算一块
            r.show(v, now.level(v), isAbove: v.path == main?.path || v.isInternal && main?.isInternal == true); r.setFrameOrigin(NSPoint(x: 0, y: y)); y += r.frame.height + 18; return r
        }
        tall(max(0, y - 18))
    }

    private final class Row: Box {
        let path: String
        private let ink: Ink, back = Layer(), name: Press, title = TextLine(), bar: Meter, value = TextLine(), more = TextLine(), flow = TextLine(), worn = TextLine(), tail = Box(), veil = Fade(), ejected: (String) -> Void
        private var buttons: [PushButton] = [], last: (Double, Level)?, volume: Disk.Volume, area: NSTrackingArea?, said = ""
        /// 正在推出，或者推不出的原因；有话说时说明那一行先让给它
        private var word: (text: String, isBad: Bool)? { didSet { details(); light() } }
        init(_ v: Disk.Volume, _ ink: Ink, ejected: @escaping (String) -> Void) {
            path = v.path; volume = v; self.ink = ink; self.ejected = ejected; bar = Meter(width: PanelPage.content, height: 8, radius: 4, ink: ink)
            name = Press(CGRect(x: 0, y: 0, width: 240, height: 18), label: L("在访达里打开 %@", v.name))
            super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 52))
            back.cornerRadius = 10; back.backgroundColor = ink.over; back.opacity = 0; add(back)
            add(name, 0, 0); name.add(title, 0, 14); name.onPress = { [weak self] in self?.reveal() }
            add(value, PanelPage.content, 14, .right); add(bar, 0, 24); add(more, 0, 49); add(flow, 0, 66); add(worn, PanelPage.content, 66, .right); add(tail, 0, 34)
            // 垫的底是半透明的盖不住字，先和纸的颜色调在一起
            let over = ink.over.alpha < 1 ? ink.mix(ink.over, ink.over.alpha) : ink.over; veil.colors = [over.copy(alpha: 0)!, over]; veil.startPoint = CGPoint(x: 0, y: 0.5); veil.endPoint = CGPoint(x: 1, y: 0.5); tail.add(veil); tail.alphaValue = 0
            buttons = [PushButton(L("在访达里打开"), small: true, icon: .folder, label: L("在访达里打开 %@", v.name), ink: ink) { [weak self] in self?.reveal() }]
            if v.isEjectable { buttons.append(PushButton(L("推出"), small: true, icon: .eject, label: L("推出 %@", v.name), ink: ink) { [weak self] in self?.push() }) }
            for b in buttons { tail.addSubview(b); b.onFocus = { [weak self] in self?.isFocused = $0 } }
        }
        func show(_ v: Disk.Volume, _ l: Level, isAbove: Bool) {
            volume = v; value.set([ink.note(L("剩余"))] + Format.storage(v.free).runs(Size.row, ink, l, before: 5))
            title.set([.init(v.name, Fonts.text(Size.body, .semibold), ink.ink, limit: bounds.width - value.width - (v.isInternal ? 60 : 12))] + (v.isInternal ? [ink.note(L("内置"), gap: 7)] : [])); name.setFrameSize(NSSize(width: ceil(title.width), height: 18))
            bar.show(v.total > 0 ? (v.total - v.free) / v.total : 0, l, &last)
            // 外面放的那块，健康就写在它下面，速度在另一块里
            let h = isAbove ? nil : v.health, life = h?.lifeUsed, bad = (life ?? 0) > 90
            let health = [life.map { L("已用寿命 %@", Amount.whole($0, "%").text) }, h?.temperature.map { life == nil ? L("温度 %@", Format.degree($0).text) : Format.degree($0).text }, bad ? L("寿命将尽") : nil].compactMap(\.self).joined(separator: L("，"))
            let speed = isAbove ? [] : [(L("写"), v.write), (L("读"), v.read)].compactMap { k, x in x.map { (k, Format.io($0)) } }
            worn.set(health, Fonts.text(Size.note), bad ? ink.hot : ink.ink2); flow.set(speed.enumerated().flatMap { i, x in [ink.note((i > 0 ? "　" : "") + x.0 + " ")] + x.1.runs(Size.body, ink) })
            said = (speed.map { $0.0 + " " + $0.1.text } + [health]).filter { !$0.isEmpty }.joined(separator: L("，")); tall(said.isEmpty ? 52 : 70); arrange(); details()
        }
        /// 两个按钮靠右下角摆。只有两行字的，挪到横条底下，不压着它
        private func arrange() {
            let h = frame.height, y: CGFloat = h > 60 ? 5 : -3, wide = buttons.reduce(CGFloat(36)) { $0 + $1.frame.width + 4 }; back.frame = CGRect(x: -8, y: -6, width: bounds.width + 16, height: h + 12)
            tail.frame = CGRect(x: bounds.width - wide, y: 34, width: wide, height: h - 34); veil.frame = tail.bounds; veil.locations = [0, NSNumber(value: Double(32 / wide))]; var x = wide
            for b in buttons.reversed() { x -= b.frame.width; b.setFrameOrigin(NSPoint(x: x, y: y)); x -= 4 }
        }
        private func details() {
            let all = [L("共 %@", Format.storage(volume.total).text), volume.fileSystem, volume.link, volume.model].compactMap(\.self).joined(separator: L("，"))
            more.set(word?.text ?? all, Fonts.text(Size.note), word?.isBad == true ? ink.warn : ink.ink2, limit: bounds.width)
            name.setAccessibilityValue(word?.text ?? [L("剩余") + " " + Format.storage(volume.free).text, all, said].filter { !$0.isEmpty }.joined(separator: L("，")))
        }
        private func reveal() { NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true)) }
        private func push() {
            if let word, !word.isBad { return }
            word = (L("正在推出"), false)
            let url = URL(fileURLWithPath: path, isDirectory: true)
            FileManager.default.unmountVolume(at: url, options: [.allPartitionsAndEjectDisk, .withoutUI]) { [weak self, path] error in
                // 系统会说是谁占着它，说得出名字就写出来
                let pid = (error as NSError?)?.userInfo[NSFileManagerUnmountDissentingProcessIdentifierErrorKey] as? Int32
                let failed = error != nil
                Task { @MainActor in
                    guard let self else { return }
                    guard failed else { return self.ejected(path) }
                    let who = pid.flatMap { NSRunningApplication(processIdentifier: $0)?.localizedName }
                    self.word = (who.map { L("推不出，%@ 正开着里面的文件", $0) } ?? L("推不出，有软件正开着里面的文件"), true)
                    try? await Task.sleep(for: .seconds(6)); if self.word?.isBad == true { self.word = nil }
                }
            }
        }
        /// 鼠标停在这一行上
        private var isOver = false { didSet { light() } }
        /// 键盘走到了它的按钮上
        private var isFocused = false { didSet { light() } }
        private var isOn = false
        /// 有话说的时候按钮先收起来，不盖着它
        private func light() { let on = isOver || isFocused; Motion.set(back, "opacity", to: Float(on ? 1 : 0), Motion.fast); let open = on && word == nil; if open != isOn { isOn = open; tail.reveal(open) } }
        override func updateTrackingAreas() { super.updateTrackingAreas(); if let area { removeTrackingArea(area) }; let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(a); area = a }
        override func mouseEntered(with event: NSEvent) { if !isUnderAsk { isOver = true } }
        override func mouseExited(with event: NSEvent) { isOver = false }
        /// 面板正好在不动的鼠标底下打开时，按钮还没露出来，按下去不能推出
        override func hitTest(_ point: NSPoint) -> NSView? { let v = super.hitTest(point); return isOn || v?.isDescendant(of: tail) != true ? v : self }
    }
}
