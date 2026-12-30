import AppKit
import Core
import Kit

/// 吸附球里面的东西。平时显示的那一样在伸出来的那头，拉开时后面跟出来 CPU、GPU、内存、温度里除掉它的前三样
final class BallFace: Face {
    enum Look { case rest, dock, near, alert
        /// cells 是拉开后多出来的几格各多宽
        func size(_ e: Edge, _ cells: [CGFloat]) -> CGSize {
            switch self {
            case .rest: e.isSide ? CGSize(width: 54, height: 64) : CGSize(width: 72, height: 48)
            case .dock: e.isSide ? CGSize(width: 12, height: 60) : CGSize(width: 60, height: 12)
            case .near: e.isSide ? CGSize(width: 62 + cells.reduce(0, +), height: 64) : CGSize(width: 28 + (cells.max() ?? 52), height: 58 + CGFloat(cells.count) * 36)
            case .alert: e.isSide ? CGSize(width: 222, height: 64) : CGSize(width: 200, height: 94)
            }
        }
    }
    /// 拉开后跟出来哪几样。off 是关掉的
    static func others(_ k: Rest.Kind, off: Set<Topic> = []) -> [Topic] { [Topic.cpu, .gpu, .memory, .temperature].filter { $0 != k.topic && !off.contains($0) }.prefix(3).map { $0 } }
    /// 多出来的几格各多宽：暂停时头一格写“已暂停”。名字长的跟着宽
    static func cells(_ others: [Topic], _ halt: Halt? = nil) -> [CGFloat] { (halt.map { [$0.room] } ?? []) + others.map { 52 + Upright.name($0).over(28) } }

    /// 暂停时数和图形灰一档，时间和“已暂停”照常亮着
    init(_ look: Look, _ e: Edge, _ rest: Rest.Kind = .temperature, _ others: [Topic]? = nil, clock: Clock? = nil, alert: Alert? = nil, halt: Halt? = nil, fresh: String? = nil, ink lit: Ink) {
        let others = others ?? Self.others(rest), cells = Self.cells(others, halt), ink = halt == nil ? lit : lit.paused; super.init(CGRect(origin: .zero, size: look.size(e, cells))); guard look != .dock else { return }
        let w = frame.width, h = frame.height, side = e.isSide
        // 平时显示的那一块：左右是 54×64，上下是 72×48。有弧的避开它，往里偏一点
        let block = CGPoint(x: e == .left ? w - 54 : side ? 0 : (w - 72) / 2, y: e == .top ? h - 48 : 0)
        if rest == .temperature {
            let spot = switch e { case .left: CGPoint(x: 26, y: 38); case .right: CGPoint(x: 31, y: 38); case .top: CGPoint(x: 37.5, y: 27.5); case .bottom: CGPoint(x: 37.5, y: 32.5) }
            // 有新版时数往上让，小箭头写在它下面，隔 2 点
            let up: CGFloat = fresh == nil ? 0 : 7; put(Number.alone(.temperature, size: 18, ink: ink, anchor: .center), block.x + spot.x, block.y + spot.y - up)
            if let fresh { put(Mark(lit), block.x + spot.x - 7.5, block.y + spot.y - 2).tip(Mark.say(fresh), ink: lit) }
        } else {
            let aside: CGFloat = rest == .network || rest == .time ? 0 : 2.5, y = block.y + (side ? 32 : 24) + (e == .top ? -aside : e == .bottom ? aside : 0); var x = block.x + (side ? 27 : 36) + (e == .left ? -aside : e == .right ? aside : 0)
            // 贴上下边时矮，小箭头写在下面会压着弧，换到右边
            let isLow = fresh != nil && !side && aside > 0; if isLow { x -= 8 }
            let v = put(Named(rest, clock, big: true, ink: ink, lit: lit), x, y - (fresh == nil || isLow ? 15.5 : 22.5)); if rest == .time { hour = v }
            if let fresh { put(Mark(lit), x + (isLow ? 22 : -6), y + (isLow ? -6 : rest == .network ? 8 : 10)).tip(Mark.say(fresh), ink: lit) }
        }
        if look == .near {
            let bars: [Box] = (halt.map { [$0.cell(at: side ? 2 : 14, lit)] } ?? []) + others.map { Upright(beside: $0, ink: ink) }
            for (n, b) in bars.enumerated() { if side { put(b, (e == .left ? 12 : 54) + cells.prefix(n).reduce(0, +), 17) } else { put(b, 16, (e == .top ? 16 : 48) + CGFloat(n) * 36) } }
        } else if look == .alert, let alert {
            let title = TextLine(alert.short, Fonts.text(13, .semibold), ink.ink, limit: 154), more = TextLine(), y: CGFloat = side ? 27.5 : e == .top ? 24 : 61
            add(title, 0, y); add(more, 0, y + 18)
            live { f in
                // 名字太长只截名字，后面那句留着
                let font = Fonts.text(Size.note); more.set(alert.most(f) { $0.cut(font, 154 - alert.most(f) { _ in "" }.width(font)) }, font, ink.ink2)
                if side { let x = e == .left ? w - 58 - max(title.width, more.width) : 58; title.put(x, y); more.put(x, y + 18) } else { title.put(w / 2, y, .center); more.put(w / 2, y + 18, .center) }
            }
        }
    }
}
