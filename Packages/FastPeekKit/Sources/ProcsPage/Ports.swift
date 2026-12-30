import AppKit
import Core
import Kit

/// 系统的 Foundation 里也有一个 Port，说清楚用的是我们的
typealias Port = Core.Port

/// “占着端口的”那张表多出来的几样：一行里端口怎么写，退出以后会放开哪几个
enum Ports {
    private static let gap: CGFloat = 10, digit = ProcsPane.width("0", Fonts.number(Size.row))

    /// 从小到大写在一行里。多了只写前几个，后面说一共几个
    static func runs(_ ports: [Port], _ ink: Ink) -> [TextLine.Run] {
        let n = shown(ports), all = ports.prefix(n).enumerated().map { TextLine.Run(String($1.number), Fonts.number(Size.row), ink.ink, gap: $0 > 0 ? gap : 0) }
        return n < ports.count ? all + [.init(L("等 %d 个", ports.count), Fonts.text(Size.note), ink.ink2, gap: gap)] : all
    }
    /// 写前几个：四个以内都写，再多就写三个；格子里放不下的更少
    static func shown(_ ports: [Port]) -> Int {
        let tail = gap + ProcsPane.width(L("等 %d 个", ports.count), Fonts.text(Size.note)), n = fit(ports, room: Grid.width(.port, .ports) - 8, tail: tail)
        return ports.count > 4 ? min(3, n) : n
    }
    /// 至少写一个。tail 是后面那句“等 7 个”要占的宽。这个字体的数字都一样宽，数位数就行
    static func fit(_ ports: [Port], room: CGFloat, tail: CGFloat) -> Int {
        var x: CGFloat = 0, n = 1
        for (i, p) in ports.enumerated() {
            x += (i > 0 ? gap : 0) + digit * CGFloat(String(p.number).count)
            if x > room { return n }
            if x + tail <= room { n = i + 1 }
        }
        return ports.count
    }

    /// 连成一句里的话：“5173 端口”“3000、3001 这几个端口”“3000、3001、3002 等 7 个端口”
    static func names(_ numbers: [Int], most: Int = 3) -> String {
        let few = numbers.prefix(most).map { String($0) }.joined(separator: L("、"))
        return numbers.count > most ? L("%@ 等 %d 个端口", few, numbers.count) : numbers.count > 1 ? L("端口 %@", few) : L("%@ 端口", few)
    }
    static func reach(_ isOpen: Bool) -> String { isOpen ? L("允许其他电脑") : L("仅本机") }
}
