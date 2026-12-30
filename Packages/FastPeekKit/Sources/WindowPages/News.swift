import AppKit
import Core
import Kit

/// 更新日志：跟着软件走，不联网。每交付一版，在最上面加一条，最多六句，只写用得到的变化
struct News {
    /// 版本号，前面不加 v；交付那天，年月日，空的不写
    let version: String, day: (y: Int, m: Int, d: Int)?, what: [String]

    static var all: [News] {
        [
            News(version: "0.1.0", day: (2026, 12, 30), what: [
                L("菜单栏图标和面板显示 CPU、GPU、温度、内存、磁盘、网络和电池"), L("可启用灵动岛和吸附球，并选择平时显示的读数"), L("可查看历史曲线和峰值，记录默认保留一年"),
                L("可查看占用最高的进程，并直接退出"), L("温度过高、空间不足、网络断开等情况可发出提醒"), L("压力测试给出分数，可与历史结果对比"),
            ]),
        ]
    }

    /// 弹窗里的正文：一版一段，版本号在左，日期靠右，正在用的那版加个小标
    static func page(_ now: String, ink: Ink) -> Box {
        let w = Reader.room, page = Box(w, 0), small = Fonts.text(Size.note); var y: CGFloat = 0
        for n in all {
            if y > 0 { y += 20 }; let name = page.add(TextLine(n.version, Fonts.text(Size.body, .semibold), ink.ink), 0, y + 14.5), top = y, isNow = n.version == now
            if isNow { page.add(Tag(L("当前版本"), ink: ink), ceil(name.width) + 8, y) }
            var c = DateComponents(), day = ""; if let d = n.day { (c.year, c.month, c.day) = d; day = Calendar(identifier: .gregorian).date(from: c).map { Format.date($0, "yMMMMd", calendar: Calendar(identifier: .gregorian)) } ?? "" }
            page.add(TextLine(day, small, ink.ink2), w, y + 14.5, .right); y = Dots.put(n.what, in: page, at: y + 24, width: w, ink: ink)
            page.add(Voice(CGRect(x: 0, y: 0, width: w, height: y - top)), 0, top).read(n.version + (isNow ? L("，") + L("当前版本") : ""), day, n.what.joined(separator: L("；")))
        }
        page.setFrameSize(NSSize(width: w, height: y)); return page
    }
}

/// 一条一行，前面一个小圆点，写不下的往下折。返回写到哪儿了
@MainActor enum Dots {
    @discardableResult static func put(_ list: [String], in box: Box, at top: CGFloat, width: CGFloat, ink: Ink, each: (CALayer) -> Void = { _ in }) -> CGFloat {
        var y = top
        for s in list {
            let dot = Layer(); dot.frame = CGRect(x: 2, y: y + 9, width: 4, height: 4); dot.cornerRadius = 2; dot.backgroundColor = ink.tick2; each(box.add(dot))
            for t in s.wrapped(Fonts.text(), width - 14) { each(box.add(TextLine(t, Fonts.text(), ink.ink), 14, y + 16)); y += 22 }
        }
        return y
    }
}
