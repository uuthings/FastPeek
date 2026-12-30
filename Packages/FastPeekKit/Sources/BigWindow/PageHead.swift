import AppKit
import Core
import Kit

// 大窗口里每一页共用的摆法：页头写在哪、内容从哪开始。尺寸照网页定稿

extension WindowPane {
    /// 内容离左边多远、多宽、从多高开始
    static let side: CGFloat = 24, room: CGFloat = 876, top: CGFloat = 64

    /// 页头：页名，挨着它的一句说明，右头再放一样换着看的
    @discardableResult func head(_ title: String, _ note: String = "", right: NSView? = nil) -> (title: TextLine, note: TextLine) {
        let end = Self.side + Self.room - (right.map { $0.frame.width + 12 } ?? 0), t = add(TextLine(title, Fonts.text(Size.head, .semibold), ink.ink), Self.side, 41), x = Self.side + ceil(t.width) + 12
        let n = add(TextLine(note, Fonts.text(Size.note), ink.ink2, limit: end - x), x, 38)
        if let right { add(right, Self.side + Self.room - right.frame.width, 34 - (right.frame.height / 2).rounded()) }
        return (t, n)
    }
}
