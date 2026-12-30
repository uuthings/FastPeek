import Core
import Foundation
import Kit

/// 内存：一条大的分段横条，每一段说清是什么
final class MemoryPage: DetailPage {
    override var needs: Set<Feed.Need> { [.basics, .procs] }
    init(_ s: Setup) {
        super.init(.memory, L("内存"), s); let ink = s.ink
        lay(Lead(.memory, ink: ink, say: { $0.now.remark(.memory) }) { f in
            f.now[.memoryUsed].runs(18, ink) + [ink.note(L("共 %@", Format.memory(f.now.memory.total).text), gap: 6)]
        }) { b in
            b.put(Still.parts(ink: ink) { $0.now.memory.use == nil ? [] : Parts.memory($0) })
            let says = [L("软件正在使用"), L("系统占用，无法释放"), L("压缩不常用的数据，节省空间"), L("可随时释放给软件"), L("未使用")]
            b.put(Rows(s.legend, ink: ink) { f in
                zip(Parts.memory(f), says).map { p, say in Line(p.name, f.now.memory.use == nil ? nil : Amount(String(format: "%.1f", p.value / 1_073_741_824), "GB"), note: f.now.memory.use == nil ? "" : say, swatch: p.color(ink)) }
            }, gap: 12)
            let today = Stack(); today.put(Still.day(DayGraph(.memory, width: 360, height: 50, peak: false, ink: ink), .memory)); today.put(Graphs.hours(360, ink: ink), gap: 4)
            b.put(Section(L("今天"), ink: ink, note: { $0.most(.memory) { .whole($0, "%") } }, today))
            b.put(Facts(2, .small, ink: ink) { f in
                let m = f.now.memory
                return [Fact(L("交换区"), m.swap.map { $0 < 1 ? Amount("0", "GB") : Format.memory($0) }, L("内存不足时使用硬盘，速度较慢")), Fact(L("读写速度", of: "内存"), m.speed.map { Format.io($0) }, L("大量复制数据时较高"))]
            })
            b.put(Who(L("内存占用最高"), .memory, empty: L("无法读取"), s))
        }
    }
}
