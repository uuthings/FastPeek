import AppKit
import Core
import Kit

extension Plan {
    /// 没画过底图的机型只画芯片：封装外框，两边内存颗粒，中间从上到下是 GPU、CPU、神经引擎。
    /// CPU、GPU 各有几个核是真的，照数目排格子；摆在哪、多大是示意，苹果没有公开。单位就是点。
    static func chipOnly(_ m: Machine) -> Plan {
        let w: CGFloat = 620, h: CGFloat = 432, die = CGRect(128, 26, 364, 378), pad: CGFloat = 12
        let gpu = CGRect(die.minX, die.minY, die.width, 124), cpu = CGRect(die.minX, gpu.maxY, die.width, 196), ane = CGRect(die.minX, cpu.maxY, die.width, 58)
        let ram = [CGRect(28, die.minY, 78, 181), CGRect(28, die.maxY - 181, 78, 181)].flatMap { [$0, $0.flipped(in: w)] }
        /// 把一块地方分成几格，一行排满再排下一行
        func cells(_ n: Int, _ box: CGRect, rows: Int) -> [CGRect] {
            let columns = max(1, (n + rows - 1) / rows), cw = box.width / CGFloat(columns), ch = box.height / CGFloat(rows)
            return (0..<n).map { CGRect(box.minX + CGFloat($0 % columns) * cw, box.minY + CGFloat($0 / columns) * ch, cw, ch) }
        }

        var pen = Pen(width: w)
        pen.add(.fine, Pen.soft(CGRect(4, 4, w - 8, h - 8), 11)); pen.rects(.main, ram, r: 3); pen.rect(.main, die, r: 3)
        for y in [cpu.minY, ane.minY] { pen.line(.part, die.minX, y, die.maxX, y) }
        // 四角的定位点，芯片三面的小电容，内存颗粒两边的焊点
        for x in [15, w - 15] { for y in [15, h - 15] { pen.ring(.part, x, y, 2.6); pen.ring(.fine, x, y, 0.9) } }
        for i in 0..<24 { let b = CGRect(114.5, die.minY + 4 + CGFloat(i) * 15.83, 5, 8); pen.rect(.part, b, r: 1); pen.rect(.part, b.flipped(in: w), r: 1) }
        for i in 0..<23 { pen.rect(.part, CGRect(die.minX + 4 + CGFloat(i) * 15.82, 13.5, 8, 5), r: 1) }
        for b in ram { for i in 0..<22 { for x in [b.minX + 8, b.maxX - 8] { pen.ring(.fine, x, b.minY + 11.5 + CGFloat(i) * 7.52, 1.3) } } }

        // GPU：核少的排一行，多了排两行、四行。核画得大时，里面画出十六个执行单元
        let many = m.gpuCores, deep = many > 40 ? 4 : many > 10 ? 2 : 1
        for c in cells(many, CGRect(gpu.minX + pad - 1, gpu.minY + 36, gpu.width - 2 * pad + 2, 78), rows: deep).map({ $0.insetBy(dx: 1.2, dy: 1.2) }) {
            pen.rect(.part, c, r: 1.5)
            if deep < 4 { pen.rects(.fine, cells(deep == 1 ? 16 : 8, c.insetBy(dx: 2.6, dy: 2.6), rows: deep == 1 ? 8 : 4).map { $0.insetBy(dx: 1, dy: 1) }, r: 0.6) }
        }
        pen.rects(.fine, cells(m.chip.hasSuffix("Ultra") ? 32 : 16, CGRect(ane.minX + pad - 1, ane.minY + 30, ane.width - 2 * pad + 2, 18), rows: 1).map { $0.insetBy(dx: 1.2, dy: 1.2) }, r: 1.5)

        // CPU：一种核一簇，并排放，行数一样。行数取最少的，只要一行不超过八个：再多，一格里写不下“100°”
        let kinds = [(L("能效核"), m.efficiencyCores), (L("性能核"), m.performanceCores), (L("超级核"), m.superCores)].filter { $0.1 > 0 }
        func columns(_ rows: Int) -> Int { kinds.reduce(0) { $0 + ($1.1 + rows - 1) / rows } }
        let rows = (2...).first { columns($0) <= 8 }!, gap: CGFloat = 14, cw = (cpu.width - 2 * pad - gap * CGFloat(max(0, kinds.count - 1))) / CGFloat(max(1, columns(rows)))
        var x = cpu.minX + pad, cores: [CGRect] = [], words: [Word] = [Word(text: "Apple " + m.chip, at: CGPoint(x: w / 2, y: h - 11), anchor: .center)]
        for (name, n) in kinds {
            let box = CGRect(x, cpu.minY + 72, cw * CGFloat((n + rows - 1) / rows), 114)
            words.append(Word(text: name, at: CGPoint(x: x + 1, y: box.minY - 6))); cores += cells(n, box, rows: rows); x = box.maxX + gap
        }
        pen.rects(.part, cores.map { $0.insetBy(dx: 1.2, dy: 1.2) }, r: 2)

        var p = Plan(size: CGSize(width: w, height: h), note: { $0 == .use ? L("数值为实际读数，灰色高度表示百分比。暂无此机型的机身图，仅显示芯片。") : L("数值为实际读数。暂无此机型的机身图，仅显示芯片；核的位置和大小为示意。") }, outline: Pen.soft(CGRect(0, 0, w, h), 14), corner: 14, lines: pen.paths)
        let left = die.minX + pad, right = die.maxX - pad
        p.labels = [
            Label(part: .gpu, x: left, y: gpu.minY + 25, anchor: .left, rows: .head, cut: .none), Label(part: .gpu, x: right, y: gpu.minY + 25, anchor: .right, rows: .tail, cut: .none),
            Label(part: .cpu, x: left, y: cpu.minY + 43, anchor: .left, rows: .head, size: Size.big, cut: .none), Label(part: .cpu, x: right, y: cpu.minY + 43, anchor: .right, rows: .tail, cut: .none),
            Label(part: .ane, x: left, y: ane.minY + 22, anchor: .left, rows: .head, cut: .none),
            Label(part: .memory, x: ram[2].midX, y: ram[2].midY - 14, cut: .none),
        ]
        p.places = [.cpu: [cpu], .gpu: [gpu], .ane: [ane], .memory: [ram[0].union(ram[2]), ram[1].union(ram[3])]]
        p.tanks = [Tank(boxes: [gpu]) { $0.gpu.use }, Tank(boxes: [ane]) { $0.ane.use }, Tank(boxes: ram) { $0.memory.use }]
            + cores.enumerated().map { i, b in Tank(boxes: [b.insetBy(dx: 1.2, dy: 1.2)]) { $0.cpu.cores.indices.contains(i) ? $0.cpu.cores[i].use : nil } }
        p.cores = cores; p.words = words
        return p
    }
}
