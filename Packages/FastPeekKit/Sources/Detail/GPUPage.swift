import Core
import Foundation
import Kit

/// GPU 和神经引擎：一秒一根的柱，加两根有满格的横条
final class GPUPage: DetailPage {
    /// 屏幕每秒换了多少帧，只有开着这一张才读
    override var needs: Set<Feed.Need> { [.basics, .sensors, .procs, .frameRate] }
    init(_ s: Setup) {
        super.init(.gpu, L("GPU 和神经引擎"), s); let ink = s.ink, opened = Date(), hasHeat = !s.help.off.contains(.temperature)
        lay(Lead(.gpu, ink: ink, say: { $0.now.remark(.gpu) }) { $0.top(.gpu, ink) }) { b in
            b.put(UseGraph(.gpu, height: 84, ink: ink)); b.put(Graphs.seconds(360, ink: ink), gap: 4)
            b.put(Facts(hasHeat ? 4 : 3, ink: ink) { f in
                // 帧数要读两次相减，刚打开的头半秒还没有，先写“—”；过两秒还没有，才是真读不到
                let g = f.now.gpu, frames = g.framesPerSecond.map { .whole($0, L("帧/秒")) } ?? (f.now.time < opened + 2 ? Snapshot.unknown : nil)
                return (hasHeat ? [Fact(L("温度"), g.temperature.map { Format.degree($0) }, nil, .of(temperature: g.temperature?.rounded()))] : []) + [Fact(L("功耗"), g.watts.map { Format.watts($0) }), Fact(L("显存"), g.memory.map { Format.memory($0) }), Fact(L("屏幕"), frames)]
            })
            b.put(Gauges(ink: ink) { f in
                let g = f.now.gpu, n = f.now.ane
                return [
                    Gauge(L("频率"), g.mhz.flatMap { v in g.maxMHz.map { v / $0 } }, g.mhz.map { .whole($0, "MHz") }, L("频率越高，速度越快，耗电越多")),
                    Gauge(L("神经引擎"), n.use.map { $0 / 100 }, n.use.map { .whole($0, "%") }, L("听写、抠图时使用")),
                ]
            })
            b.put(Facts(2, .small, ink: ink) { f in
                let g = f.now.gpu, n = f.now.ane
                return [
                    Fact(L("渲染"), g.renderer.map { .whole($0, "%") }, L("画面着色和计算")),
                    Fact(L("几何"), g.tiler.map { .whole($0, "%") }, L("图形的形状和位置，游戏时较高")),
                    Fact(L("神经引擎读内存"), n.read.map { Format.io($0) }, L("读取待处理的数据")),
                    Fact(L("神经引擎写内存"), n.write.map { Format.io($0) }, L("写入处理结果")),
                ]
            }, gap: 16)
            b.put(Who(L("GPU 占用最高"), .gpu, empty: L("没有软件使用 GPU"), s))
        }
    }
}
