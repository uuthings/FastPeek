import AppKit
import Core
import Kit

// 能点的几种。一行的和进程列表一个样子：高 26，鼠标停着时垫一层浅底，左右各多出 8。

extension Box {
    /// 露出来、藏起来：停上去才看得见的东西用
    func reveal(_ on: Bool) {
        let l = layer!, was = (l.presentation() ?? l).opacity; alphaValue = on ? 1 : 0
        if window != nil, !Motion.isOff { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = was; a.duration = Motion.fast; l.add(a, forKey: "opacity") }
    }
}

/// 一行一条：左边名字，右边内容，点一下就复制，或者去做一件事
struct Item {
    enum Act {
        /// 复制内容
        case copy
        /// 做一件事。word 是鼠标停着时右边露出来的字
        case run(word: String, () -> Void)
        /// 去要一项权限：右边一直写着能点的几个字
        case ask(word: String, () -> Void)
        case none
    }
    var name: String, text: String, note = "", act = Act.copy
    /// 内容不是读到的，是一句话，写浅一档
    var isHint = false
    /// 这一条能再查一次：“复制”左边多一个小箭头
    var again: (() -> Void)?
}

final class Items: Box {
    private let ink: Ink, copy: (String) -> Void; private var rows: [Row] = [], names: [String] = [], column: CGFloat = 68
    init(ink: Ink, copy: @escaping (String) -> Void, _ list: @escaping (Feed) -> [Item]) {
        self.ink = ink; self.copy = copy; super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 0))
        live { [weak self] f in self?.show(list(f)) }
    }
    private func show(_ list: [Item]) {
        while rows.count > list.count { rows.removeLast().removeFromSuperview() }
        while rows.count < list.count { rows.append(add(Row(ink, copy), 0, CGFloat(rows.count) * 26)) }
        // 名字那列照最长的留，英文比中文长。名字没变就不重新量
        let new = list.map(\.name); if new != names { names = new; column = new.column(Fonts.text(Size.note), least: 68) }
        for (r, i) in zip(rows, list) { r.show(i, column) }
        tall(CGFloat(list.count) * 26)
    }

    private final class Row: Box {
        private let ink: Ink, write: (String) -> Void, head: Press, name = TextLine(), text = TextLine(), side = TextLine(); private var item: Item?, copied = 0
        /// 再查一次的小箭头、“去允许”，用得着的那一行才有
        private var redo: Press?, link: TextButton?
        init(_ ink: Ink, _ write: @escaping (String) -> Void) {
            self.ink = ink; self.write = write; head = Press(CGRect(x: 0, y: 0, width: PanelPage.content + 16, height: 26), label: ""); super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 26))
            add(head, -8, 0); head.hoverBack(ink.over, inset: 0, radius: 6); head.add(name, 8, 17.5); head.add(text); head.add(side, 8 + PanelPage.content, 17.5, .right); side.opacity = 0
            head.onHover = { [weak self] in self?.light($0) }; head.onFocus = { [weak self] in self?.light($0) }
        }
        private func light(_ on: Bool) { Motion.set(side, "opacity", to: Float(on || copied > 0 ? 1 : 0), Motion.fast); redo?.reveal(on) }
        private func arrow() -> Press {
            let p = add(Press(CGRect(x: 0, y: 0, width: 22, height: 22), label: L("重新查询")), PanelPage.content - 64, 2); p.hoverBack(ink.track, inset: 0, radius: 6); p.add(Glyph(.refresh, 13, 1.4, ink.ink2), 4.5, 4.5)
            p.alphaValue = head.isOver ? 1 : 0; p.tip(L("重新查询"), ink: ink)
            // 键盘走到了也要看得见
            p.onFocus = { [weak self, weak p] on in p?.reveal(on || self?.head.isOver == true) }; redo = p; return p
        }
        func show(_ i: Item, _ column: CGFloat) {
            // 换了一条，“已复制”就不作数了
            if item?.text != i.text { copied = 0 }
            item = i; let all = [i.name, i.text, i.note].filter { !$0.isEmpty }.joined(separator: " "), small = Fonts.text(Size.note); name.set(i.name, small, ink.ink2)
            // 右边给鼠标停着时露出来的字留够；后面写着国家的，也给国家名留够
            let word = switch i.act { case .copy, .none: ""; case .run(let w, _), .ask(let w, _): w }, end = i.act.isCopy ? i.again == nil ? 46 : 68 : word.isEmpty ? 0 : [word].column(small, least: 0, gap: 8)
            let room = PanelPage.content - column - end - (i.note.isEmpty ? 0 : [i.note].column(small, least: 0, gap: 8))
            text.set([.init(i.text, i.isHint ? small : Fonts.text(Size.body, .medium), i.isHint ? ink.ink2 : ink.ink, limit: max(100, room))] + (i.note.isEmpty ? [] : [ink.note(i.note, gap: 8)])); text.put(8 + column, 17.5); say()
            if let f = i.again { let p = redo ?? arrow(); p.isHidden = false; p.onPress = f } else { redo?.isHidden = true }
            if case .ask(let w, let f) = i.act {
                let b = link ?? { let b = TextButton(w, label: i.name + L("，") + i.text + L("，") + w, ink: ink); add(b, PanelPage.content - b.frame.width, 5.5); link = b; return b }(); b.onPress = f
            } else { link?.removeFromSuperview(); link = nil }
            switch i.act {
            case .copy: head.onPress = { [weak self] in self?.copy() }; head.setAccessibilityLabel(L("%@，点击复制", all))
            case .run(let w, let f): head.onPress = f; head.setAccessibilityLabel(all + L("，") + w)
            case .ask, .none: head.onPress = nil; head.setAccessibilityLabel(all)
            }
            // 点了没用的那几行不垫底，免得看着像能点
            head.layer?.sublayers?.first?.isHidden = head.onPress == nil
        }
        private func say() {
            switch item?.act {
            case .copy: side.set(copied > 0 ? L("已复制") : L("复制"), Fonts.text(Size.note), copied > 0 ? ink.accentText : ink.ink2)
            case .run(let w, _): side.set(w, Fonts.text(Size.note), ink.ink2)
            default: side.set([])
            }
        }
        private func copy() {
            guard let item else { return }
            write(item.text); copied += 1; say(); light(true); let mine = copied
            Task { [weak self] in try? await Task.sleep(for: .seconds(1.5)); guard let self, copied == mine else { return }; copied = 0; say(); light(head.isOver) }
        }
    }
}
private extension Item.Act { var isCopy: Bool { if case .copy = self { true } else { false } } }
