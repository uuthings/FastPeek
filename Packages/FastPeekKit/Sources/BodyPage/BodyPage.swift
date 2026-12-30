import AppKit
import Core
import Kit

/// 大窗口里的“机身”：电脑掀开盖子、从上往下看的平面图，每个零件上写着温度和占用；右边一张零件表；下面一张卡写选中的那个零件。
/// 三处说的是同一个零件：点哪边都一起换，停在哪边两边都亮。
public final class BodyPane: WindowPane {
    /// 零件上的占用、读写、网速要 basics，每个核、风道、电池这些温度和转速要 sensors
    override public var needs: Set<Feed.Need> { [.basics, .sensors] }
    /// 点了“看历史”，去看哪一项。没接上时不显示这个按钮
    public var onHistory: ((Metric) -> Void)? { didSet { one.onHistory = onHistory } }
    /// 各个零件今天的曲线用到的读数。给 Feed 读“今天”时要带上它们，不然那几条曲线是空的
    public static let curves: [Metric] = { var seen = Set<Metric>(); return Part.every.map { Part.make($0, fans: 2) }.flatMap { [$0.heat, $0.work].compactMap { $0?.metric } }.filter { seen.insert($0).inserted } }()

    private let plan: Plan, map: MapView, table: PartTable, one: PartCard, note = TextLine()
    private var tabs: Segments!, room: CGFloat = 0
    private var parts: [Part] = [], hover: Part.ID?, isSorted = false
    /// 看哪样、点了哪个零件。换页回来、换了深浅色，整页是重建的，记在这里才能接着看
    static var look = Look.temperature, chosen: Part.ID?
    /// 没点过零件时看哪个：平时是硬盘，太热了换到 CPU，凉下来也不换回去，不然在 80° 上下会来回跳
    private var usual = Part.ID.disk
    private var pick: Part.ID { parts.first { $0.id == Self.chosen }?.id ?? usual }

    override public init(feed: Feed, ink: Ink, store: SettingsStore) {
        plan = Plan.of(feed.machine); map = MapView(plan, ink: ink); table = PartTable(ink: ink); one = PartCard(ink: ink)
        super.init(feed: feed, ink: ink, store: store)
        let looks = [Look.temperature, .use], sheet = Card(CGRect(x: 0, y: 0, width: 644, height: 456), ink: ink)
        tabs = Segments(L("显示内容"), [L("温度"), L("占用")], pad: 18, ink: ink) { [weak self] in self?.turn(looks[$0]) }
        let title = add(TextLine(L("机身"), Fonts.text(Size.head, .semibold), ink.ink), 24, 41), x = 24 + ceil(title.width) + 12; add(note, x, 38); room = 900 - tabs.frame.width - 12 - x
        add(tabs, 900 - tabs.frame.width, 20); add(sheet, 24, 64); sheet.add(map, 12, 12); add(table, 684, 64); add(one, 24, 536)

        map.onPick = { [weak self] in self?.choose($0) }; table.onPick = map.onPick
        map.onHover = { [weak self] id, on in self?.point(id, on) }; table.onHover = map.onHover
        table.onStep = { [weak self] in self?.step($0) }; table.onLook = { [weak self] in self?.turn($0) }
        live { [weak self] _ in self?.draw() }
    }

    private func draw() {
        // 画的是这台电脑里面的那块硬盘，不管设置里外面放的是哪块
        var s = feed.now; if let d = s.disk.system, s.disk.main?.path != d.path { s.disk.chosen = nil; s.disk.read = d.read; s.disk.write = d.write }
        let ids = Part.list(plan, s)
        if Set(ids) != Set(parts.map(\.id)) { parts = ids.map { Part.make($0, fans: ids.contains(.fan(1)) ? 2 : 1) }; isSorted = false }
        // 头一回照实排好，以后差出两度才换先后；鼠标在表上时先不动
        if !table.isBusy || !isSorted { parts = Part.sorted(parts, s, slack: isSorted ? 2 : 0); isSorted = parts.contains { $0.temperature?(s) != nil } }
        // 只画了芯片的机型，图上没有硬盘，也看 CPU
        if plan.places[.disk] == nil || Level.of(temperature: s.cpu.temperature?.rounded()) > .normal { usual = .cpu }
        let look = Self.look, pick = pick; guard let part = parts.first(where: { $0.id == pick }) else { return }
        map.show(s, look: look, pick: pick, hover: hover); table.show(parts, s, look: look, pick: pick, hover: hover); one.show(part, s, look: look, feed)
        note.set(store.value.off.contains(.temperature) ? L("“温度”已停用，不读取传感器") : plan.note(look), Fonts.text(Size.note), ink.ink2, limit: room); tabs.set([look == .use ? 1 : 0])
    }

    /// 图上画着、表里没有的（没有读数的雷雳口），点了、停着都不理
    private func has(_ id: Part.ID) -> Bool { parts.contains { $0.id == id } }
    private func choose(_ id: Part.ID) { guard has(id) else { return }; Self.chosen = id; window?.makeFirstResponder(table); draw() }
    private func step(_ n: Int) { if let i = parts.firstIndex(where: { $0.id == pick }) { choose(parts[min(max(i + n, 0), parts.count - 1)].id) } }
    /// 移到旁边的零件时，新的“进来”可能比旧的“出去”先到
    private func point(_ id: Part.ID, _ on: Bool) { if on { hover = has(id) ? id : nil } else if hover == id { hover = nil }; draw() }
    private func turn(_ to: Look) { guard to != Self.look else { return }; Self.look = to; draw() }
    /// 刚打开时没有别的东西占着键盘，就让零件表接着，上下键马上能用
    override public func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in guard let self, let window, window.firstResponder === window else { return }; window.makeFirstResponder(table) }
    }
    /// 预览用：鼠标停在曲线上从左数几点的地方
    func pointCurve(_ x: CGFloat) { one.curve.point(x) }
}
