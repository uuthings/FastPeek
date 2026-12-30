import Core
import Foundation
import Kit

/// 电池：今天的电量，加两根有满格的横条。台式机没有电池，只剩功耗、谁最费电和蓝牙设备
final class BatteryPage: DetailPage {
    init(_ s: Setup) {
        super.init(.battery, L("电池"), s); let ink = s.ink
        let has = s.feed.machine.hasBattery
        lay(has ? Lead(.battery, ink: ink, say: Self.say) { $0.top(.battery, lowest: true, ink) } : Lead(.power, ink: ink, say: { _ in Remark(L("整机功耗")) }) { _ in [] }) { b in
            if has { Self.battery(b, ink) } else { b.put(Section(L("这台电脑没有电池"), ink: ink, lone: true, note: { _ in Remark(L("使用外接电源")) }, Box())) }
            b.put(Section(L("蓝牙设备"), ink: ink, note: { _ in Remark(L("不含已休眠的设备")) }, Gadgets(ink: ink)))
            b.put(Who(L("耗电最高"), .power, empty: L("无法读取"), s))
        }
    }
    private static func battery(_ b: Stack, _ ink: Ink) {
        b.put(Still.day(DayGraph(.battery, width: 360, height: 92, cuts: .juice, peak: false, ink: ink), .battery)); b.put(Graphs.hours(360, ink: ink), gap: 4)
        b.put(Gauges(ink: ink) { f in
            let b = f.now.battery, new = b?.designCapacity.map { Int($0.rounded()) }, size = b?.capacity.map { v in let v = Int(v.rounded()); return new.map { L("当前 %d，出厂 %d mAh", v, $0) } ?? L("当前 %d mAh", v) }
            return [
                Gauge(L("健康"), b?.health.map { $0 / 100 }, b?.health.map { .whole($0, "%") }, size ?? new.map { L("出厂容量 %d mAh", $0) } ?? ""),
                Gauge(L("充电循环"), b?.cycles.map { Double($0) / 1000 }, b?.cycles.map { .whole(Double($0), L("次")) }, L("设计寿命 1000 次")),
            ]
        })
        b.put(Facts(3, .small, ink: ink) { f in
            let b = f.now.battery
            return [
                Fact(L("整机功耗", of: "电池"), f.now.power.system.map { .whole($0, "W") }), Fact(L("电池温度", of: "电池"), b?.temperature.map { Format.degree($0) }),
                Fact(L("充电器"), b?.state == .unplugged ? Amount(L("未连接", of: "充电器")) : b?.adapterWatts.map { .whole($0, "W") }),
            ] + (b.map(Self.rest) ?? [])
        }, gap: 16)
    }

    /// 还能用多久、多久充满。电不多了，这句跟着变色
    static func say(_ f: Feed) -> Remark {
        guard let b = f.now.battery else { return f.now.remark(.battery) }
        let time = b.minutes.map { Format.duration($0 * 60, whole: true) }, level = f.now.level(.battery)
        switch b.state {
        case .plugged: return Remark(L("已接电源"), level)
        case .charging: return Remark(time.map { L("再过 %@充满", $0) } ?? L("正在充电"), level)
        case .unplugged: return Remark(time.map { L("剩余 %@", $0) } ?? L("使用电池"), level)
        }
    }
    static func rest(_ b: Battery) -> [Fact] {
        // 电流正数是在充，负数是在放；接着电源又充满了，两样都接近 0
        let flow = b.watts.map { abs($0) < 0.5 ? L("未充电，未放电") : $0 > 0 ? L("正在充电") : L("正在放电") } ?? ""
        return [
            Fact(L("充放电"), b.watts.map { Format.watts(abs($0)) }, flow),
            Fact(L("电压"), b.volts.map { Amount(String(format: "%.1f", $0), "V") }, L("随电量升高")),
            Fact(L("电流"), b.amps.map { Amount(String(format: "%.1f", abs($0)), "A") }, L("乘以电压即为功率")),
        ]
    }
}

/// 键盘、鼠标、触控板、耳机各剩多少电。两个一排：名字、横条、数
private final class Gadgets: Spoken {
    private struct Cell { let name = TextLine(), value = TextLine(); var bar: Meter?, last: (Double, Level)? }
    private var cells: [Cell] = [], shown: [Accessory] = []; private let ink: Ink
    override var words: String { shown.map { "\($0.name) \(Int($0.percent.rounded()))%" }.joined(separator: "\n") }
    init(ink: Ink) {
        self.ink = ink; super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 0))
        live { [weak self] f in self?.show(f.now) }
    }
    private func show(_ now: Snapshot) {
        let list = now.accessories; shown = list
        while cells.count > list.count { let c = cells.removeLast(); c.name.removeFromSuperlayer(); c.value.removeFromSuperlayer(); c.bar?.removeFromSuperview() }
        while cells.count < list.count { let c = Cell(); add(c.name); add(c.value); cells.append(c) }
        for (i, a) in list.enumerated() {
            let c = cells[i], x: CGFloat = i % 2 == 0 ? 0 : 188, y = CGFloat(i / 2) * 26, l = now.level(a); c.value.set(Amount.whole(a.percent, "%").runs(Size.body, ink, l)); c.value.put(x + 172, y + 15, .right)
            // 横条占名字和数中间剩下的。名字太长先截名字，横条至少留 24
            let end = x + 172 - c.value.width - 8; c.name.set(a.name, Fonts.text(), ink.ink, limit: end - x - 24 - 8); c.name.put(x, y + 15)
            let from = (x + c.name.width + 8).rounded(), at = CGRect(x: from, y: y + 7, width: end.rounded() - from, height: 6)
            if c.bar?.frame != at { c.bar?.removeFromSuperview(); cells[i].bar = add(Meter(width: at.width, ink: ink), at.minX, at.minY); cells[i].last = nil }
            cells[i].bar?.show(a.percent / 100, l, &cells[i].last)
        }
        tall(list.isEmpty ? 0 : CGFloat((list.count + 1) / 2) * 26 - 6)
    }
}
