import AppKit
import Core
import Kit

/// 平面图自己的几档颜色，都从正文那支笔兑出来，深浅照定稿的 body.css：底图极淡，等温线是主角，颜色只给热的地方
struct MapInk {
    /// 底图的线，从外沿到细节
    let out, main, part, fine: CGColor
    /// 圈，和每 20° 加粗的那圈
    let ring, ring20: CGColor
    /// 涂灰：看温度时的电量，看占用时的多少
    let lake, level: CGColor

    static func of(_ ink: Ink) -> MapInk {
        func c(_ share: CGFloat) -> CGColor { ink.ink.copy(alpha: share)! }
        return MapInk(out: c(0.6), main: c(0.32), part: c(0.19), fine: c(0.12), ring: c(0.46), ring20: c(0.66), lake: c(0.04), level: c(0.09))
    }
}

/// 一行会变的字。数在最近 10 秒里最长是几位，就一直留着那么宽：9 和 10 之间来回跳时，后面的单位不跟着晃，等温线的缺口也不用重挖
final class LiveLine {
    let line = TextLine()
    private var seen: [[CGFloat]] = []
    func set(_ runs: [TextLine.Run]) {
        var runs = runs; if seen.count != runs.count { seen = runs.map { _ in [] } }
        for i in runs.indices where runs[i].text.first?.isNumber == true {
            seen[i].append((runs[i].text as NSString).size(withAttributes: [.font: runs[i].font]).width); if seen[i].count > 10 { seen[i].removeFirst() }
            runs[i].width = seen[i].max() ?? 0
        }
        line.set(runs)
    }
    /// 换成写另一样了，以前的宽度不算
    func forget() { seen = [] }
}

/// 平面图上拼一行字用的几截。数用 DIN，单位用系统字体、浅一档，度的圈和数一样大、浅一档，变色时跟着变
struct Runs {
    let ink: Ink

    func word(_ s: String, _ color: CGColor? = nil) -> TextLine.Run { .init(s, Fonts.text(Size.body), color ?? ink.ink2) }
    /// 到了线写成橙的、红的
    func amount(_ a: Amount, _ size: CGFloat, _ l: Level = .normal) -> [TextLine.Run] {
        let tone = l == .normal ? nil : ink.text(l)
        // 读不到的“—”浅一档，也不跟着大字放大，不然是一道粗黑杠
        if a == Snapshot.unknown { return [.init(a.number, Fonts.number(min(size, Size.head)), ink.ink2)] }
        if a.isWord { return [.init(a.number, Fonts.word, tone ?? ink.ink2)] }
        let n = TextLine.Run(a.number, Fonts.number(size), tone ?? ink.ink)
        return switch a.unit {
        case "": [n]
        case "°": [n, .init("°", Fonts.number(size), tone ?? ink.ink2)]
        default: [n, .init(a.unit, Fonts.text(size > 24 ? Size.row : Size.note), tone ?? ink.ink2, gap: a.unit == "%" ? 0 : 3)]
        }
    }
    func degrees(_ t: Double?, _ size: CGFloat, _ l: Level = .normal) -> [TextLine.Run] { amount(t.map(Format.degree) ?? Snapshot.unknown, size, l) }
}

extension Fonts {
    /// 写成字的读数（停转）：一律 12 号、中等粗细，不照数字那么大
    static var word: NSFont { text(Size.note, .medium) }
}

// 卡片里的字，写法和别的页一样

extension Ink {
    /// 小一号、浅一档的说明
    func small(_ s: String, gap: CGFloat = 0) -> TextLine.Run { .init(s, Fonts.text(Size.note), ink2, gap: gap) }
}
extension Amount {
    /// 照定稿的写法拼。读不到的只画一小截横线，用大字号画会像一根黑杠
    func runs(_ size: CGFloat, _ ink: Ink, _ color: CGColor? = nil, before: CGFloat = 0) -> [TextLine.Run] {
        let small: CGFloat = size > Size.head ? Size.head : size > Size.row ? Size.row : Size.body
        if self == Snapshot.unknown { return [.init(number, Fonts.text(small), ink.ink2, gap: before)] }
        if isWord { return [.init(number, Fonts.word, color ?? ink.ink, gap: before)] }
        return runs(size, color ?? ink.ink, unit: ink.ink2, unitSize: size > Size.head ? Size.head : size > Size.row ? Size.body : Size.note, gap: size > Size.head ? 4 : 2, before: before)
    }
}
