import AppKit
import Core
import Kit

/// 开源许可的正文，放在弹窗里。原文一字不改，软件自己的在最前面，后面是用到的别人的代码。
/// 字多，只写看得见的那几行，滚到哪儿写到哪儿，不把几千点高的一整页都画出来
final class Licenses: Box {
    /// 随软件带的那份，由 Scripts/sparkle.sh 拼好。预览、测试里没有，用之前给一份
    static var text: () -> String = { Bundle.main.url(forResource: "Licenses", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" }

    private let ink: Ink
    /// y 是基线
    private var lines: [(text: String, y: CGFloat, isHead: Bool)] = [], shown: [Int: TextLine] = [:]

    init(_ all: String, ink: Ink) {
        self.ink = ink; super.init(CGRect(x: 0, y: 0, width: Reader.room, height: 0)); let w = Reader.room, font = Fonts.text(Size.note); var y: CGFloat = 0
        // 空两行的是换一家，头一行写是谁
        for part in all.components(separatedBy: "\n\n\n") {
            if y > 0 { y += 24 }; let top = y, list = Self.paragraphs(part.trimmingCharacters(in: .newlines))
            for (i, p) in list.enumerated() {
                if p.isEmpty { y += 8; continue }
                for t in p.wrapped(i == 0 ? Fonts.text(Size.body, .semibold) : font, w) { lines.append((t, y + 14.5, i == 0)); y += i == 0 ? 22 : 18 }
            }
            add(Voice(CGRect(x: 0, y: 0, width: w, height: y - top)), 0, top).read(list.filter { !$0.isEmpty }.joined(separator: "\n"))
        }
        setFrameSize(NSSize(width: w, height: y))
    }
    /// 原文每行写到七十来个字母就断开，照着断会一长一短。上一行写满了、下一行不是另起一条的，接着往下写
    static func paragraphs(_ s: String) -> [String] {
        var out: [String] = [], isFull = false
        for l in s.components(separatedBy: "\n") {
            let t = l.trimmingCharacters(in: .whitespaces); if isFull, let c = t.first, !c.isNumber { out[out.count - 1] += " " + t } else { out.append(t) }
            isFull = t.count > 50
        }
        return out
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); let center = NotificationCenter.default, moved = NSView.boundsDidChangeNotification; center.removeObserver(self, name: moved, object: nil)
        guard window != nil, let clip = enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true; center.addObserver(self, selector: #selector(write), name: moved, object: clip); write()
    }
    /// 上下各多写半屏，滚得快也不露空
    @objc private func write() {
        let seen = visibleRect.insetBy(dx: 0, dy: -240), now = lines.indices.filter { lines[$0].y > seen.minY && lines[$0].y < seen.maxY }
        for i in Set(shown.keys).subtracting(now) { shown.removeValue(forKey: i)?.removeFromSuperlayer() }
        for i in now where shown[i] == nil { let l = lines[i]; shown[i] = add(TextLine(l.text, l.isHead ? Fonts.text(Size.body, .semibold) : Fonts.text(Size.note), l.isHead ? ink.ink : ink.ink2), 0, l.y) }
    }
}
