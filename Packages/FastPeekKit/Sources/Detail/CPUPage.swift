import Core
import Foundation
import Kit

/// CPU：一秒一根的柱，下面是每个核
final class CPUPage: DetailPage {
    init(_ s: Setup) {
        super.init(.cpu, "CPU", s); let ink = s.ink, hasHeat = !s.help.off.contains(.temperature)
        lay(Lead(.cpu, ink: ink, say: { $0.now.remark(.cpu) }) { $0.top(.cpu, ink) }) { b in
            b.put(UseGraph(.cpu, height: 84, ink: ink)); b.put(Graphs.seconds(360, ink: ink), gap: 4); b.put(Shares(ink: ink), gap: 8)
            b.put(Section(L("每个核"), ink: ink, note: { _ in Remark(hasHeat ? L("高度表示占用，颜色表示温度") : L("高度表示占用")) }, CoreBoard(width: PanelPage.content, bar: 36, hasHeat: hasHeat, ink: ink)))
            b.put(Facts(2, .small, ink: ink) { f in
                let c = f.now.cpu
                return [
                    Fact(L("功耗"), c.watts.map { Format.watts($0) }, L("估算值")),
                    Fact(L("过热降速"), c.throttled.map { Amount($0 ? L("已开始") : L("无")) }, L("温度过高时降低速度"), c.throttled == true ? .hot : .normal),
                    Fact(L("负载"), c.load.map { Amount(String(format: "%.1f", $0)) }, L("1、5、15 分钟，超过 %d 排队", f.machine.cores)),
                    Fact(L("开机"), long: c.bootTime.map { Format.duration(f.now.time.timeIntervalSince($0)) }, L("自上次重启起")),
                ]
            })
            b.put(Who(L("CPU 占用最高"), .cpu, empty: L("无法读取"), s))
        }
    }
}
