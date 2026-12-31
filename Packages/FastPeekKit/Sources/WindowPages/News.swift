import AppKit
import Core
import Kit

/// 更新日志里的一条
struct Change: Equatable {
    /// 归哪一组：1 新增，2 优化，3 修复，0 没写类别
    let kind: Int, text: String
    static func plain(_ s: String) -> Change { Change(kind: 0, text: s) }
    static func new(_ s: String) -> Change { Change(kind: 1, text: s) }
    static func better(_ s: String) -> Change { Change(kind: 2, text: s) }
    static func fixed(_ s: String) -> Change { Change(kind: 3, text: s) }

    /// 更新清单里的一条。开头写着类别的照它分，去掉那个词；冒号全角半角都认，没有这种开头的原样列
    static func read(_ line: String) -> Change {
        guard let i = line.firstIndex(where: { $0 == "：" || $0 == ":" }) else { return plain(line) }
        let head = line[..<i].trimmingCharacters(in: .whitespaces), rest = line[line.index(after: i)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty, let k = ["新增", "优化", "修复", "New", "Improved", "Fixed"].firstIndex(where: { head.caseInsensitiveCompare($0) == .orderedSame }) else { return plain(line) }
        return Change(kind: k % 3 + 1, text: rest)
    }
}

/// 更新日志：软件自带的一份，不联网。查到新版时，更新清单里比现在新的每一版接在它上面
struct News {
    /// 版本号，前面不加 v；交付那天，年月日，空的不写
    let version: String, day: (y: Int, m: Int, d: Int)?, what: [Change]

    /// 每交付一版，在最上面加一条，最多十二句，只写用得到的变化。每句归一类：.new 新增、.better 优化、.fixed 修复
    static var all: [News] {
        [
            News(version: "0.1.1", day: (2026, 12, 31), what: [
                .new(L("历史页可自定义时间范围，按天、小时或分钟填写")),
                .new(L("历史页上方的卡片可切换为最高、平均或最低值")),
                .new(L("点击历史图中的柱，可查看那个月、那一周或那一天")),
                .new(L("灵动岛和吸附球均未开启时，提醒显示在菜单栏图标下方")),
                .better(L("历史页可查看保留的全部记录，保留时间最多可设为 9999 天")),
                .better(L("提醒页的“预览提醒”按当前显示位置弹出示例")),
                .better(L("更新日志按新增、优化和修复分组，隔几版更新时逐版列出")),
                .fixed(L("灵动岛分为两块时，左右宽度保持一致")),
            ]),
            News(version: "0.1.0", day: (2026, 12, 30), what: [
                .new(L("菜单栏图标和面板显示 CPU、GPU、温度、内存、磁盘、网络和电池")),
                .new(L("可启用灵动岛和吸附球，并选择平时显示的读数")),
                .new(L("可查看历史曲线和峰值，记录默认保留一年")),
                .new(L("可查看占用最高的进程，并直接退出")),
                .new(L("温度过高、空间不足、网络断开等情况可发出提醒")),
                .new(L("压力测试给出分数，可与历史结果对比")),
            ]),
        ]
    }
    /// 弹窗里列哪几版，从新到旧。found 是查到的新版，软件里已经写了的版本不重复列
    static func list(_ found: UpdateState.Found?) -> [News] {
        let own = all; var top: [News] = []; guard let found else { return own }
        for f in [found] + found.older where !(top + own).contains(where: { $0.version == f.version }) { top.append(News(version: f.version, day: day(f.date), what: items(f.notes).map(Change.read))) }
        return top + own
    }

    // MARK: 更新清单

    /// 说明可能带网页标签，只留字，一条一行。中英两份写在一起：<ul lang="zh-Hans">…</ul><ul lang="en">…</ul>，照界面的语言挑一份。
    /// 清单里另有按语言分开写的办法，但 Sparkle 只看系统的语言，软件里换过就不对了
    static func items(_ all: String, isChinese: Bool = Tongue.isChinese) -> [String] {
        let s = all.matches(of: #/<ul lang="([^"]+)">(.*?)</ul>/#.dotMatchesNewlines()).first { $0.1.hasPrefix("zh") == isChinese }.map { String($0.2) } ?? all
        func plain(_ s: String) -> String {
            s.replacing(#/<[^>]+>/#, with: "").replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&amp;", with: "&")
                .replacing(#/^\s*(?:[-*•·]\s+)?/#, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let list = s.matches(of: #/<li[^>]*>(.*?)</li>/#.dotMatchesNewlines()).map { plain(String($0.1)).replacing(#/\s*\n\s*/#, with: " ") }
        return (list.isEmpty ? s.replacing(#/<br[^>]*>|</p>|</h\d>/#, with: "\n").split(separator: "\n").map { plain(String($0)) } : list).filter { !$0.isEmpty }
    }
    /// pubDate 写的那一天，照字面读，不换算时区：“Tue, 22 Dec 2026 23:30:00 +0800”在哪儿看都是 22 号。没写、读不懂的不写日期
    static func day(_ date: String) -> (y: Int, m: Int, d: Int)? {
        // 去掉星期，只留日、月、年三样，后面的时刻和时区不看
        let f = DateFormatter(), own = (date.components(separatedBy: ", ").last ?? "").components(separatedBy: " ").prefix(3).joined(separator: " ")
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .gmt; f.dateFormat = "d MMM yyyy"; guard let t = f.date(from: own) else { return nil }
        var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; let x = c.dateComponents([.year, .month, .day], from: t); return (x.year ?? 0, x.month ?? 0, x.day ?? 0)
    }

    // MARK: 写在弹窗里

    private var date: String {
        guard let day else { return "" }; let c = Calendar(identifier: .gregorian)
        return c.date(from: DateComponents(year: day.y, month: day.m, day: day.d)).map { Format.date($0, "yMMMMd", calendar: c) } ?? ""
    }
    /// 弹窗里的正文：一版一段，版本号后面跟小标，日期靠右，下面分组列。两版之间一条细线。
    /// now 是正在用的那一版，new 是查到的新版
    static func page(_ list: [News], now: String, new: String? = nil, ink: Ink) -> Box {
        let w = Reader.room, page = Box(w, 0), small = Fonts.text(Size.note), plain = Fonts.text(), heads = ["", L("新增"), L("优化"), L("修复")]; var y: CGFloat = 0
        for (i, n) in list.enumerated() {
            if i > 0 { let line = Layer(); line.frame = CGRect(x: 0, y: y + 16, width: w, height: 1); line.backgroundColor = ink.edge; page.add(line); y += 33 }
            let top = y, name = page.add(TextLine(n.version, Fonts.text(Size.body, .semibold), ink.ink), 0, y + 14.5), isNow = n.version == now, mark = isNow ? L("当前版本") : n.version == new ? L("新版") : ""
            if !mark.isEmpty { page.add(Tag(mark, isNow ? .plain : .blue, mini: true, ink: ink), ceil(name.width) + 6, y + 1) }
            if n.day != nil { page.add(TextLine(n.date, small, ink.ink2), w, y + 14.5, .right) }; y += 20
            // 没写类别的在最前面，不写组名；没有的那一组不写
            var said = ""
            for (k, head) in heads.enumerated() where n.what.contains(where: { $0.kind == k }) {
                if head.isEmpty { y += 4 } else { page.add(TextLine(head, Fonts.text(Size.note, .medium), ink.ink2), 0, y + 23); y += 30; said += head + L("：") }
                // 一条一行，前面一个小圆点，写不下的往下折
                for c in n.what where c.kind == k {
                    let dot = Layer(); dot.frame = CGRect(x: 2, y: y + 9, width: 4, height: 4); dot.cornerRadius = 2; dot.backgroundColor = ink.tick2; page.add(dot); said += c.text + L("；")
                    for t in c.text.wrapped(plain, w - 14) { page.add(TextLine(t, plain, ink.ink), 14, y + 15.5); y += 22 }
                }
            }
            page.add(Voice(CGRect(x: 0, y: 0, width: w, height: y - top)), 0, top).read(n.version, mark, n.date, said)
        }
        page.setFrameSize(NSSize(width: w, height: y)); return page
    }
}
