import AppKit
import Core

// 面板和细项共用的几张大图，内容宽 360。一秒一变的用一秒一根的柱，慢慢变的看今天的曲线。

/// 占用图：一秒一根柱，标出最高的一根，哪一秒到了线那一根就变色。CPU 下面深一档的是系统占的
public final class UseGraph: Chart {
    private static let width: CGFloat = 358, top: CGFloat = 18
    private let cols: Columns, peak = TextLine(), metric: Metric, h: CGFloat, each = Graphs.minutes, full = Graphs.full
    public init(_ metric: Metric, height: CGFloat, ink: Ink, tint: CGColor? = nil) {
        self.metric = metric; h = height - Self.top; cols = Columns(count: 60, height: h, ink: ink, tint: tint)
        super.init(Self.width, height, ink: ink); add(cols, 0, Self.top); add(peak)
        live { [weak self] f in self?.show(f.trail, isBlank: f.now[metric] == nil) }
    }
    /// 多高算满：最近最高值再往上取一档，平时才不会只剩一条底边
    public static func cap(_ v: [Double]) -> Double { let m = (v.max() ?? 0) * 1.1; return [10, 20, 50, 100].first { $0 >= m } ?? 100 }
    private func show(_ t: Trail, isBlank: Bool) {
        let all = t.known(metric, each: each), v = all.map { $0 ?? 0 }, hi = full ? 100 : Self.cap(v), whole = v.map { $0.rounded() }
        cols.set(all, max: hi, low: metric == .cpu ? t.columns(.cpuSystem, each: each) : nil, level: { Lines.busy.level($0.rounded()) })
        // 读不到又一直没有过数，就不写“0%”，免得当成真的闲着
        guard !isBlank || v.contains(where: { $0 > 0 }) else { peak.set([]); read = nil; spoken = ""; return }
        let m = whole.firstIndex(of: whole.max() ?? 0) ?? 0, y = Self.top + h - CGFloat((v[m] / hi * Double(h)).rounded())
        peak.set(Format.percent(whole[m]).text, Fonts.text(Size.note, .semibold), ink.ink); peak.put(min(max(CGFloat(m) * 6 + 2, 14), Self.width - 14), y - 8, .center)
        spoken = L("%@，最高 %@", Graphs.span(each), Format.percent(whole[m]).text)
        read = { [weak self] f in guard let self else { return nil }; let i = min(59, Int(f * 60)); return ([plain(Graphs.ago(i, each) + "　"), bold(all[i].map { Format.percent($0.rounded()).text } ?? L("没有记录"))], (CGFloat(i) + 0.5) / 60) }
    }
}

/// 有进有出的大图：分成两条，各有各的高低，最高是多少写在头上。上传常常只有下载的零头，画在一张里就看不见了。
/// right 是每条小标题的右头写什么（今天最高多少、几点），面板里不写
public final class DuoGraph: Chart {
    public init(_ a: (Metric, String), _ b: (Metric, String), height: CGFloat, ink: Ink, show: @escaping (Double) -> Amount, right: ((Feed, Metric) -> [TextLine.Run])? = nil) {
        super.init(358, height, ink: ink)
        let each = Graphs.minutes, hh = ((height - 6) / 2).rounded(.down) - 16; var rows: [(Metric, String, Columns, TextLine, TextLine)] = []
        for (i, (m, name)) in [a, b].enumerated() {
            let y = CGFloat(i) * (16 + hh + 6), c = add(Columns(count: 60, height: hh, ink: ink), 0, y + 16)
            rows.append((m, name, c, add(TextLine(), 0, y + 11), add(TextLine(), 358, y + 11, .right)))
        }
        live { [weak self] f in
            guard let self else { return }
            var says: [String] = []
            for (m, name, c, t, end) in rows {
                let v = f.trail.known(m, each: each), hi = v.compactMap { $0 }.max() ?? 0, say = f.now[m] == nil && hi == 0 ? L("无法读取") : L("最高 %@", show(hi).text), more = right?(f, m) ?? []; c.set(v, max: max(hi, 1e-6))
                t.set([.init(name, Fonts.text(Size.note, .semibold), ink.ink), .init(say, Fonts.text(Size.note), ink.ink2, gap: 6)]); end.set(more); says.append(([name, say] + more.map(\.text)).joined(separator: " "))
            }
            spoken = ([Graphs.span(each)] + says).joined(separator: L("，"))
            guard f.now[a.0] != nil || f.now[b.0] != nil else { read = nil; return }
            let x = f.trail.known(a.0, each: each), y = f.trail.known(b.0, each: each)
            read = { [weak self] f in
                guard let self else { return nil }; let i = min(59, Int(f * 60)), at = (CGFloat(i) + 0.5) / 60, when = Graphs.ago(i, each) + "　"
                guard let p = x[i], let q = y[i] else { return ([plain(when), bold(L("没有记录"))], at) }
                return ([plain(when + a.1 + " "), bold(show(p).text), plain("　" + b.1 + " "), bold(show(q).text)], at)
            }
        }
    }
}

/// 今天的曲线：从早上开盖到现在，刻度从零起。最高的一刻写在线上面；没有记录的那一段，停上去写从几点到几点。
/// max 是图顶，grows 是最高的超过它时跟着长（功耗没有满格）。刚装好、还连不成线时写一句话，不画一个孤零零的点
public final class DayGraph: Chart {
    private let wave: Wave, peak = TextLine(), wait: TextLine, metric: Metric, limit: Double, grows: Bool, marked: Bool, show: (Double) -> Amount, top: CGFloat
    public init(_ metric: Metric, width: CGFloat, height: CGFloat, max limit: Double = 100, grows: Bool = false, cuts: Lines? = nil, peak marked: Bool = true, ink: Ink, show: @escaping (Double) -> Amount = Format.percent) {
        self.metric = metric; self.limit = limit; self.grows = grows; self.marked = marked; self.show = show; top = marked ? 18 : 3
        wave = Wave(width: width, height: height - top, dot: 2.5, cuts: cuts, ink: ink); wait = TextLine(L("刚开始记录，几分钟后显示曲线"), Fonts.text(Size.note), ink.ink2)
        super.init(width, height, ink: ink); add(wave, 0, top); add(peak); add(wait, width / 2, (height / 2).rounded() + 4, .center)
        live { [weak self] f in self?.draw(f) }
    }
    private func draw(_ f: Feed) {
        let d = f.day, low = metric == .battery, v = Graphs.points(d, metric, step: Double(6 / bounds.width), last: f.now[metric], low: low), known = v.filter { $0.value != nil }, few = known.count < 2
        wave.isHidden = few; wait.isHidden = !few; read = nil; peak.set([]); spoken = L("刚开始记录，几分钟后显示曲线")
        guard !few, let best = known.max(by: { low ? $0.value! > $1.value! : $0.value! < $1.value! }), let q = best.value else { return }
        let span = Swift.max(1, d.end.timeIntervalSince(d.start)), w = bounds.width; func share(_ t: Date) -> Double { t.timeIntervalSince(d.start) / span }
        wave.set(v.map(\.value), at: v.map { share($0.time) }, min: 0, max: grows ? Swift.max(limit, q * 1.04) : limit)
        spoken = low ? L("今天的曲线，最低 %@，%@", show(q.rounded()).text, Format.clock(best.time)) : L("今天的曲线，最高 %@，%@", show(q.rounded()).text, Format.clock(best.time))
        if marked {
            peak.set([.init(show(q.rounded()).text, Fonts.text(Size.note, .semibold), ink.ink), .init(Format.clock(best.time), Fonts.text(Size.note), ink.ink2, gap: 4)])
            let half = peak.width / 2; peak.put(min(Swift.max(wave.x(share(best.time)), half), w - half), top + wave.y(q) - 8, .center)
        }
        read = { [weak self] f in
            guard let self else { return nil }; let t = d.start + span * Double(min(1, f * w / Swift.max(1, wave.x(1)))), i = v.firstIndex { $0.value != nil && $0.time >= t }
            // 停在空着的那段里就说那段，不然找最近的一刻
            let a = i.map { $0 > 0 ? v[$0 - 1] : Sample(time: d.start, value: nil) } ?? known.last!, b = i.map { v[$0] } ?? Sample(time: d.end, value: nil)
            if a.value == nil || b.value == nil, let from = i.map({ $0 > 1 ? v[$0 - 2].time : d.start }) ?? known.last?.time, b.time.timeIntervalSince(from) > Graphs.broken { return ([plain(L("%@ 到 %@", Format.clock(from), Format.clock(b.time)) + "　"), bold(L("没有记录"))], f) }
            let s = b.value == nil || a.value != nil && t.timeIntervalSince(a.time) < b.time.timeIntervalSince(t) ? a : b
            return ([plain(Format.clock(s.time) + "　"), bold(show(s.value!.rounded()).text)], wave.x(share(s.time)) / w)
        }
    }
}

public enum Graphs {
    /// 一分钟一变的图画最近几分钟、占用图要不要一直按 100% 画满。照设置走，改了以后新打开的图才变
    public private(set) static var minutes = 1, full = false
    public static func use(_ s: Settings) { minutes = max(1, s.chartMinutes); full = s.chartFull }
    /// 图里画的是多长时间
    public static func span(_ minutes: Int = Graphs.minutes) -> String { minutes == 1 ? L("最近 60 秒") : L("最近 %d 分钟", minutes) }
    /// 从左数第 i 根是多久以前。each 是一根管几秒
    static func ago(_ i: Int, _ each: Int = 1) -> String {
        let s = (59 - i) * each; guard s > 0 else { return L("现在") }
        return s < 60 ? L("%d 秒前", s) : s % 60 == 0 ? L("%d 分钟前", s / 60) : L("%d 分 %d 秒前", s / 60, s % 60)
    }

    /// 断了这么多秒以上才算没有记录
    static let broken = 180.0
    /// 今天的点，照真的时刻：横向每 step（占一整天几成）留一个，取那一段最高的一刻（low 取最低），冲高不会漏；没有记录的地方夹一个空的，末一个是现在
    public static func points(_ d: Day, _ m: Metric, step: Double, last: Double?, low: Bool = false) -> [Sample] {
        let cell = max(1, step * d.end.timeIntervalSince(d.start)); var runs: [[Sample]] = []
        for s in (d.curves[m] ?? []).filter({ $0.value != nil && $0.time < d.end }) + (last.map { [Sample(time: d.end, value: $0)] } ?? []) {
            if let p = runs.last?.last, s.time.timeIntervalSince(p.time) <= broken { runs[runs.count - 1].append(s) } else { runs.append([s]) }
        }
        return Array(runs.map { r in
            var out: [Sample] = [], at = -1
            for s in r { let c = Int(s.time.timeIntervalSince(d.start) / cell); if c != at { out.append(s); at = c } else if low ? s.value! < out.last!.value! : s.value! > out.last!.value! { out[out.count - 1] = s } }
            // 一段的头尾用真的
            if out[0].time.timeIntervalSince(r[0].time) > cell / 6 { out.insert(r[0], at: 0) }; if r.last!.time.timeIntervalSince(out.last!.time) > cell / 6 { out.append(r.last!) }
            return out
        }.joined(separator: [Sample(time: .distantPast, value: nil)]))
    }
    /// 把今天的分钟数收成 n 段，每段取最高的一刻（电池取最低），冲高不会漏；最后一个是现在
    public static func thin(_ d: Day, _ m: Metric, _ n: Int, last: Double?) -> [Sample] {
        let all = d.curves[m] ?? [], span = max(1, d.end.timeIntervalSince(d.start)), low = m == .battery
        var out = (0...n).map { Sample(time: d.start.addingTimeInterval(span * Double($0) / Double(n)), value: nil) }
        for s in all { guard let v = s.value else { continue }; let i = min(n, max(0, Int((s.time.timeIntervalSince(d.start) / span * Double(n)).rounded()))); if let o = out[i].value, low ? o <= v : o >= v { continue }; out[i] = s }
        // 格子比分钟还细时，空着的格子用左右两边连起来；真的断开的（合着盖子）留着
        let step = span / Double(n); if step < 60 { let known = all.filter { $0.value != nil }; for i in out.indices where out[i].value == nil { out[i].value = known.last { $0.time <= out[i].time && out[i].time.timeIntervalSince($0.time) < 90 }?.value } }
        if let last { out[n] = Sample(time: d.end, value: last) }
        return out
    }
    /// 秒的横轴：60 秒前、40、20、现在。画几分钟的写 5 分钟前、4、3、2、1、现在。基线在 11
    public static func seconds(_ width: CGFloat, ink: Ink) -> Box {
        let b = Box(width, 14), f = Fonts.text(Size.note), n = minutes == 1 ? 3 : 5, all = minutes == 1 ? 60 : minutes
        b.add(TextLine(minutes == 1 ? L("60 秒前") : L("%d 分钟前", minutes), f, ink.ink2), 0, 11); b.add(TextLine(L("现在"), f, ink.ink2), width, 11, .right)
        for i in 1..<n { b.add(TextLine(String(all - all * i / n), f, ink.ink2), width * CGFloat(i) / CGFloat(n), 11, .center) }
        return b
    }
    /// 今天的横轴：开盖的时刻、每隔两小时一个、现在
    public static func hours(_ width: CGFloat, ink: Ink) -> Box {
        let b = Box(width, 14), f = Fonts.text(Size.note); var marks: [TextLine] = [], shown = Date.distantPast
        b.live { [unowned b] feed in
            let d = feed.day; guard abs(d.end.timeIntervalSince(shown)) >= 60 else { return }; shown = d.end
            marks.forEach { $0.removeFromSuperlayer() }; let head = b.add(TextLine(Format.clock(d.start), f, ink.ink2), 0, 11), tail = b.add(TextLine(L("现在"), f, ink.ink2), width, 11, .right); marks = [head, tail]
            let span = d.end.timeIntervalSince(d.start), cal = Calendar.current; guard span > 0, var t = cal.dateInterval(of: .hour, for: d.start)?.end else { return }
            let every = span > 14 * 3600 ? 4 : span > 3 * 3600 ? 2 : 1
            // 和两头挨得太近的不写
            while t < d.end {
                let x = CGFloat(t.timeIntervalSince(d.start) / span) * width, m = TextLine(Format.clock(t), f, ink.ink2), half = m.width / 2 + 6
                if cal.component(.hour, from: t) % every == 0, x - half > head.width, x + half < width - tail.width { marks.append(b.add(m, x, 11, .center)) }; t.addTimeInterval(3600)
            }
        }
        return b
    }
    /// 每一段叫什么、多少。width 是整行多宽，几项两头排满
    public static func legend(_ width: CGFloat, ink: Ink, _ parts: @escaping (Feed) -> [Parts.Part], show: @escaping (Double) -> String) -> Box {
        let b = Box(width, 34); var marks: [(Layer, TextLine, TextLine)] = []
        b.live { [unowned b] f in
            let p = parts(f); if marks.count != p.count { marks.forEach { $0.0.removeFromSuperlayer(); $0.1.removeFromSuperlayer(); $0.2.removeFromSuperlayer() }; marks = p.map { _ in let s = b.add(Layer()); s.cornerRadius = 2; return (s, b.add(TextLine()), b.add(TextLine())) } }
            for (m, q) in zip(marks, p) { m.0.backgroundColor = q.color(ink); m.1.set(q.name, Fonts.text(Size.note), ink.ink2); m.2.set(show(q.value), Fonts.number(13), ink.ink) }
            let w = marks.map { 12 + max($0.1.width, $0.2.width) }, gap = (width - w.reduce(0, +)) / CGFloat(max(1, w.count - 1)); var x: CGFloat = 0
            for (m, k) in zip(marks, w) { m.0.frame = CGRect(x: x.rounded(), y: 3, width: 7, height: 7); m.1.put(x + 12, 11); m.2.put(x + 12, 30); x += k + gap }
        }
        return b
    }
}
