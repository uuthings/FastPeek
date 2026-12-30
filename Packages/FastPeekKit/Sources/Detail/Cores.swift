import AppKit
import Core
import Kit

/// 图例一行：用户、系统、空闲各占多少
final class Shares: Spoken {
    private var held = [Held(), Held(), Held()], shown: [String] = ["", "", ""]
    override var words: String { shown.joined(separator: "\n") }
    init(ink: Ink) {
        super.init(CGRect(x: 0, y: 0, width: PanelPage.content, height: 16))
        let marks = (0..<3).map { _ in let s = add(Layer()); s.cornerRadius = 2; return (s, add(TextLine()), add(TextLine())) }
        live { [weak self] f in
            guard let self else { return }; var x: CGFloat = 0
            // 和上面那张图一个意思：用户浅、系统深，到了线一起变色
            let c = ink.fill(f.now.level(.cpu), ink.accent), tones = [ink.mix(c, 0.3), ink.mix(c, 0.62), ink.shade(.rest)]
            for (i, (name, figure)) in [(L("用户"), Figure.user), (L("系统"), .system), (L("空闲"), .free)].enumerated() {
                let (s, t, v) = marks[i], a = f.now[figure]; shown[i] = name + " " + a.text; s.backgroundColor = tones[i]; s.frame = CGRect(x: x, y: 4.5, width: 7, height: 7)
                t.set(name, Fonts.text(Size.note), ink.ink2); t.put(x + 12, 12); v.set(a.runs(Size.body, ink, digits: held[i].digits(a))); v.put(x + 17 + t.width, 12.5); x = (x + 33 + t.width + v.width).rounded()
            }
        }
    }
}
