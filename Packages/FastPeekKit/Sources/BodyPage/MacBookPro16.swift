import AppKit
import Core
import Kit

extension Plan {
    /// MacBook Pro 16 英寸，M2 Max（Mac14,6）。单位毫米，转轴在上，外形是公布的 355.7×248.1。
    /// 零件的位置和大小是对着 2021 款的拆机照片量的：外壳是同一个，误差一两毫米，没拆过 2023 款核对。
    /// 有两样画大了：芯片是主角，再宽就要盖住无线网卡；风扇的圆口中间要写得下字。芯片里 CPU、GPU、每个核怎么排是示意，苹果没有公开。
    static func macBookPro16(_ machine: Machine) -> Plan {
        let w: CGFloat = 355.7, h: CGFloat = 248.1, mx = w / 2
        func lr(_ b: CGRect) -> [CGRect] { [b, b.flipped(in: w)] }        // 左右对称的只写左边

        // 芯片：内存在上下两头，各两颗；中间上面是 GPU，下面是 CPU
        let pkg = CGRect(mx - 29.3, 40.5, 58.6, 95.5), gpu = CGRect(mx - 27.8, 52.5, 55.6, 25), cpu = CGRect(mx - 27.8, 77.5, 55.6, 46.5)
        let ram = [CGRect(gpu.minX, 42, 27.05, 9), CGRect(gpu.minX, 125.5, 27.05, 9)].flatMap(lr)
        // 12 个核排成 4 列 3 行：上面一排矮的是能效核，下面两排是性能核。右下角“每个核的温度”是同一个排法。中间两列在字后面，看得见的是两边的窄条
        let xs: [CGFloat] = [0, 6.2, 27.8, 49.4, 55.6], ys: [CGFloat] = [0, 13.3, 29.9, 46.5]
        let cores = (0..<12).map { i in CGRect(cpu.minX + xs[i % 4], cpu.minY + ys[i / 4], xs[i % 4 + 1] - xs[i % 4], ys[i / 4 + 1] - ys[i / 4]) }
        let nand = [CGRect(40.5, 128, 15, 17), CGRect(58, 128, 15, 17)], empty = [CGRect(267.5, 128, 13, 17), CGRect(284, 128, 13, 17)]        // 照片里右边对称的地方是两块空焊盘
        let fans = [CGPoint(x: 66, y: 80), CGPoint(x: w - 66, y: 80)], hub: CGFloat = 15.5, mouth: CGFloat = 27, fins = lr(CGRect(41, 18, 69, 31))
        let cells = [CGRect(28, 149.5, 68.4, 44), CGRect(36, 195.8, 60.4, 45.4)].flatMap(lr), under = lr(CGRect(115, 151, 54, 67.5)), pad = CGRect(mx - 80, 144, 160, 99)      // 两边四块电芯，中间两块在触控板下面
        // 无线网卡在芯片左上方，斜着焊的
        let wifi = CGRect(132.2, 36.8, 12, 14); var turn = CGAffineTransform(translationX: wifi.midX, y: wifi.midY).rotated(by: -33 * .pi / 180).translatedBy(x: -wifi.midX, y: -wifi.midY)
        let card = Pen.rounded(wifi, 1.4).copy(using: &turn)!, lid = Pen.rounded(wifi.insetBy(dx: 2, dy: 2), 0.8).copy(using: &turn)!

        var pen = Pen(width: w)
        // 外壳的内沿、转轴、螺丝
        pen.add(.fine, Pen.soft(CGRect(2.4, 2.4, w - 4.8, h - 4.8), 9, gap: 14.3...(w - 14.3)))
        for i in 0..<62 { let x = 42.6 + CGFloat(i) * 4.4; pen.line(.fine, x, 2.5, x + 2.1, 2.5) }
        pen.rect(.part, CGRect(38, 0, w - 76, 5)); pen.svg(.part, "M14.3 0V12H38V0", both: true)
        for (x, y) in [(22, 6), (32, 6), (17.5, 19.5), (36, 46.5), (17.5, 104), (21.2, 148), (106.5, 106), (115, 49), (10.2, 238)] as [(CGFloat, CGFloat)] { for u in [x, w - x] { pen.ring(.part, u, y, 1.5); pen.ring(.fine, u, y, 0.5) } }
        // 主板：两个风扇处各让出一个湾，两头伸到口子跟前。下沿中间那段压在触控板下面，不画
        pen.svg(.part, "M97.8 146H24.4V148A3.2 3.2 0 0 1 18 148V108H14V16H39.5V49C42 49 44.4 51.8 44.4 55C44.4 58.2 41.6 59.6 40 61C35.6 65 32 71.6 32 80A40 40 0 0 0 112 80V22H\(mx)", both: true)
        // 风扇、散热片
        pen.svg(.main, "M46 50.5C48.2 55 46.6 59.2 42.8 62.4C38 66.6 34 72.4 34 80A38 38 0 0 0 110 80V50.5Z", both: true)
        for (n, f) in fans.enumerated() {
            let side: CGFloat = n == 0 ? 1 : -1
            pen.ring(.main, f.x, f.y, mouth); pen.ring(.main, f.x, f.y, hub)
            let blades = CGMutablePath()
            for i in 0..<61 {
                func at(_ r: CGFloat, _ turn: CGFloat) -> CGPoint { let a = CGFloat(i) / 61 * 2 * .pi + turn; return CGPoint(x: f.x + side * r * cos(a), y: f.y + r * sin(a)) }
                blades.move(to: at(hub + 1, 0)); blades.addQuadCurve(to: at(26.2, 0.46), control: at(21, 0.1))
            }
            pen.add(.fine, blades); pen.rect(.main, fins[n])
            for i in 1..<46 { let x = fins[n].minX + CGFloat(i) * 1.5; pen.line(.fine, x, fins[n].minY, x, fins[n].maxY) }
        }
        // 热管从一边的散热片弯下来，横过芯片，再弯上去到另一边。写左半条，照着翻一份；压在网卡、芯片、散热片下面的去掉
        let half = SVGPath.parse("M100 30.5H110C121 30.2 135.8 34 140 43C143 49.4 147.5 62.4 152 66.4C158 71.8 166 74.2 \(mx) 74.2V87.5C162 87.5 151 85.4 144 79.4C138 74 135.3 66 132 58.5C128 48.5 120 43.2 110 43.2H100Z")
        let pipe = CGMutablePath(), over = CGMutablePath(); pipe.addPath(half); pipe.addPath(half, transform: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0)); over.addRects(fins + [pkg]); over.addPath(card)
        pen.add(.part, pipe.lineSubtracting(over))
        // 芯片：基板、内存颗粒、CPU 的 12 个核。GPU 的核在 grid 里
        pen.rect(.main, gpu.union(cpu), r: 1.2); pen.rects(.main, ram, r: 1.2)
        pen.rect(.part, pkg, r: 3); pen.line(.part, cpu.minX, cpu.minY, cpu.maxX, cpu.minY)
        pen.rects(.fine, cores.map { $0.insetBy(dx: 1, dy: 1) }, r: 0.8); for b in ram { pen.ring(.fine, b.minX + 2.4, b.maxY - 2.4, 0.7) }
        // 供电的电感：芯片两边各三排。左下角的小芯片和一排电容
        for i in 0..<12 { for c in lr(CGRect(118.4 + CGFloat(i % 4) * 7, 88 + CGFloat(i / 4) * 7.2, 5.2, 5.2)) { pen.rect(.part, c, r: 0.7); pen.ring(.fine, c.midX, c.midY, 1.5) } }
        pen.rect(.part, CGRect(21.5, 111.5, 10, 10), r: 0.5); pen.rect(.fine, CGRect(23.3, 113.3, 6.4, 6.4), r: 0.5); for i in 0..<5 { pen.rect(.fine, CGRect(21.5 + CGFloat(i) * 2.1, 125, 1.6, 3), r: 0.4) }
        // 硬盘的两颗闪存、空焊盘、无线网卡的屏蔽罩和天线座。hole 那一档是零长度的虚线加圆头，画出来就是一排排圆点
        pen.rects(.main, nand, r: 1); for b in nand { pen.ring(.fine, b.minX + 2.4, b.minY + 2.4, 0.7) }
        pen.rects(.part, empty, r: 1); for b in empty { for i in 0..<7 { let x = b.minX + 2 + CGFloat(i) * 1.5; pen.line(.hole, x, b.minY + 1.75, x, b.maxY - 1.5) } }
        pen.add(.main, card); pen.add(.fine, lid); for x in [wifi.minX + 3.2, wifi.maxX - 3.2] { let p = CGPoint(x: x, y: wifi.minY - 2.8).applying(turn); pen.ring(.part, p.x, p.y, 1.1) }
        // 电池：电芯上沿是封边。排线从两块中间的电芯之间上来，接到芯片下面
        for c in cells { pen.rect(.main, c, r: 2.5); pen.line(.fine, c.minX + 2, c.minY + 4.4, c.maxX - 2, c.minY + 4.4) }
        pen.rect(.part, CGRect(mx - 8.5, 137.6, 17, 4.6), r: 0.8); for i in 0..<7 { let x = mx - 6 + CGFloat(i) * 2; pen.line(.fine, x, 138.8, x, 141) }
        pen.rect(.part, pad, r: 4); pen.rect(.fine, pad.insetBy(dx: 1.6, dy: 1.6), r: 3)
        pen.rects(.hidden, under, r: 2.5); for x in [mx - 8, mx + 8] { pen.line(.hidden, x, 146.5, x, 228) }
        // 接口：左边 MagSafe、两个雷雳口、耳机孔，右边 HDMI、雷雳口、SD 卡槽
        let usb = [CGRect(0.6, 46.5, 7.4, 9), CGRect(0.6, 65.5, 7.4, 9), CGRect(w - 8, 47.5, 7.4, 9)], ports = [usb[0].union(usb[1]), usb[2]]      // 左边两个口算一块
        for b in usb { pen.rect(.part, b, r: 0.8); pen.rect(.fine, CGRect(b.minX + 1.6, b.minY + 3.4, 4.2, 2.2), r: 0.7) }
        pen.rect(.part, CGRect(0.6, 23.5, 3.4, 17), r: 1.4); pen.rect(.part, CGRect(0.6, 93.2, 9, 5.6), r: 0.8); pen.rect(.part, CGRect(9.6, 94.4, 3, 3.2)); pen.rect(.part, CGRect(w - 11.6, 23.5, 11, 15), r: 0.8); pen.rect(.part, CGRect(w - 23, 62, 22.4, 35), r: 0.8)
        for i in 0..<5 { pen.ring(.fine, 2.3, 27 + CGFloat(i) * 2.5, 0.5) }
        pen.svg(.fine, "M\(w - 0.6) 26.1L\(w - 6.4) 26.1L\(w - 8) 28.1V33.9L\(w - 6.4) 35.9H\(w - 0.6)"); pen.line(.fine, w - 3.4, 64, w - 3.4, 95); for i in 0..<13 { let y = 66.3 + CGFloat(i) * 2.2; pen.line(.fine, w - 23, y, w - 20, y) }
        // 喇叭：上半截窄，贴着主板的外沿；低音单元在最下面
        pen.svg(.part, "M10 116.5A2.5 2.5 0 0 1 12.5 114H16V153H22A2.5 2.5 0 0 1 24.5 155.5V196.5H28A2.5 2.5 0 0 1 30.5 199V242A2.5 2.5 0 0 1 28 244.5H20.5L7.5 231V219.5L10 217Z", both: true)
        for b in lr(CGRect(11.2, 199.6, 17.6, 36)) { pen.rect(.part, b, r: 8.8); pen.rect(.fine, b.insetBy(dx: 2, dy: 2), r: 6.8) }
        for i in 0..<8 { for x in [12, w - 22.5] { let x = x + CGFloat(i) * 1.5, top: CGFloat = min(x, w - x) < 14 ? 117 : 156; pen.line(.hole, x, top + CGFloat(i % 2) * 0.75, x, 193.5) } }

        // GPU 38 个核排成 19 列 2 行；同一个机型也有 30 个核的
        let columns = machine.gpuCores > 0 ? (machine.gpuCores + 1) / 2 : 19
        var p = Plan(size: CGSize(width: w, height: h), note: { $0 == .use ? L("数值为实际读数，灰色高度表示百分比。零件位置参照同款机型，芯片为放大示意图。") : L("数值为实际读数，等温圈为推算结果，每圈相差 %@。零件位置参照同款机型，芯片为放大示意图。", Format.degreeGap(5).text) }, outline: Pen.soft(CGRect(0, 0, w, h), 11), corner: 11, lines: pen.paths)
        p.grid = Grid(box: gpu.insetBy(dx: 0, dy: 0.5), columns: columns, rows: 2, inset: 0.55, radius: 0.4)
        // 线从左边导航底下伸过来，插头在卡片里
        p.cord = Cord(line: SVGPath.parse("M-5 32H-20.65"), plug: Pen.rounded(CGRect(-5, 24.7, 4, 14.6), 1.5))
        p.labels = [
            Label(part: .gpu, x: mx, y: 63.2, cut: .none),
            Label(part: .cpu, x: mx - 0.6, y: 86.7, gap: 3, cut: .box(CGRect(mx - 21.6, cpu.minY + 0.6, 43.2, cpu.height - 1.2))),
            Label(part: .memory, x: 211.5, y: 118.2, anchor: .left, gap: 3),
            Label(part: .disk, x: 80.5, y: 126, anchor: .left),
            Label(part: .wifi, x: 153.5, y: 16.8, anchor: .left),
            Label(part: .battery, x: mx, y: 191.6),
            Label(part: .sink, x: fins[0].midX, y: 37.4),
        ] + fans.enumerated().map { Label(part: .fan($0), x: $1.x, y: $1.y - 1, gap: 1) }        // 中文在圆口里写得下，英文的“1350 rpm”要断开圆口
            // 写在口子靠里的一侧，上下对着口子正中。右边只有一个口，选中时折角正好夹着字，多让 3 毫米
            + zip(Part.Side.allCases, ports).map { p, b in Label(part: .ports, x: p == .left ? b.maxX + 2 : b.minX - 5, y: b.midY + 3, anchor: p == .left ? .left : .right, rows: .side(p), gap: 3) }
        func around(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGRect { CGRect(x - a, y - b, 2 * a, 2 * b) }
        // 风扇的折角套在圆口上，不套外壳：外壳的右下角紧挨着硬盘的字
        let round = fans.map { around($0.x, $0.y, mouth, mouth) }
        p.places = [
            .cpu: [cpu], .gpu: [gpu], .memory: [ram[0].union(ram[1]), ram[2].union(ram[3])], .disk: [nand[0].union(nand[1])], .wifi: [card.boundingBoxOfPath], .battery: [cells[0].union(cells[1]).union(cells[2])], .sink: fins,
            .fan(0): [round[0]], .fan(1): [round[1]], .ports: ports,
        ]
        p.tanks = [
            Tank(boxes: cells + under, span: cells[0].minY...cells[2].maxY, always: true) { $0.battery?.percent },
            Tank(boxes: [gpu]) { $0.gpu.use }, Tank(boxes: [cpu]) { $0.cpu.use }, Tank(boxes: ram) { $0.memory.use }, Tank(boxes: nand) { $0.disk.system.map { ($0.total - $0.free) / $0.total * 100 } },
        ]

        // GPU、硬盘、网卡、风扇取得比零件略大，圈才会从零件外面绕过去，不穿过写着度数的字
        func sensor(_ id: String) -> (Snapshot) -> Double? { { $0[Metric(id)] } }
        p.sources = cores.enumerated().map { i, b in Source(box: b.insetBy(dx: 1, dy: 2)) { $0.cpu.cores.indices.contains(i) ? $0.cpu.cores[i].temperature : nil } }
            + [Source(box: around(mx, 59.5, 27, 9)) { $0.gpu.temperature }]
            + fins.map { Source(box: around($0.midX, 34, 32, 13), read: sensor("TG0H")) }
            + zip(fans, ["TaLP", "TaRF"]).map { Source(box: around($0.x, $0.y, 18.2, 18.2), round: true, read: sensor($1)) }
            + [Source(box: around(wifi.midX, wifi.midY, 10, 10), read: sensor("TW0P")), Source(box: around(57, 136.5, 19, 10), read: sensor("TH0x")), Source(box: around(mx - 65, 196, 65, 16), read: sensor("TB1T")), Source(box: around(mx + 65, 196, 65, 16), read: sensor("TB2T"))]
        // 电池导热慢；散热片、热管和芯片上的散热板导热快，热管是弯的，拿几块接起来。所以圈会顺着热管往两边伸，碰到电池就挤在一起
        let bend = [CGRect(108, 30, 24, 16), CGRect(126, 36, 16, 22), CGRect(134, 48, 14, 28), CGRect(140, 62, 38, 25)].flatMap(lr)
        p.conduct = [(CGRect(24, 149, w - 48, 93), 0.55)] + (fins + bend).map { ($0, 5) } + [(pkg, 1.8), (gpu, 4), (cpu, 7)]
        p.centre = cpu.centre; p.few = [47, 58, 160]; p.many = [58, 47, 67]
        return p
    }
}
