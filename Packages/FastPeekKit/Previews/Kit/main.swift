import AppKit
import Core
import Kit
import PreviewHost

// 共用件的样张，和定稿里对应的那一块一样大，好叠着比
Preview.run { p in
    let ink = p.ink, w: CGFloat = 360, tint = ink.accent
    switch p.show {
    case "try": return PartsTry(.window(dark: ink.isDark))
    case "parts": let s = PartsSheet(p["float"] != nil ? ink : .window(dark: ink.isDark)); s.say(); return s
    case "dial":        // 面板中间的温度表盘
        let b = Box(160, 196), d = b.add(Dial(.temperature, size: 160, stroke: 7, ticks: true, ink: ink), 0, 0); if p["on"] != nil { d.tint = ink.accent }
        return b
    case "ring": let b = Box(56, 56); b.add(Dial(.cpu, size: 56, stroke: 4, ink: ink), 0, 0); return b
    case "cpu", "gpu": let b = Box(w, 92), g = b.add(UseGraph(p.show == "cpu" ? .cpu : .gpu, height: 74, ink: ink), 0, 0); if let at = p["at"].flatMap(Double.init) { g.point(at) }; b.add(Graphs.seconds(w, ink: ink), 0, 78); return b
    case "temp": let b = Box(w, 92); b.add(DayGraph(.cpuTemperature, width: w, height: 74, max: 110, cuts: .heat, ink: ink, show: Format.degree), 0, 0); b.add(Graphs.hours(w, ink: ink), 0, 78); return b
    case "batt": let b = Box(w, 92); b.add(DayGraph(.battery, width: w, height: 74, peak: false, ink: ink), 0, 0); b.add(Graphs.hours(w, ink: ink), 0, 78); return b
    case "net": let b = Box(w, 92); b.add(DuoGraph((.netUp, L("上传")), (.netDown, L("下载")), height: 92, ink: ink, show: Format.net), 0, 0); return b
    case "mem", "disk":
        let b = Box(w, 92), mem = p.show == "mem", f = mem ? Parts.memory : Parts.disk
        b.add(Parts(width: w, height: 22, ink: ink, f), 0, 13); b.add(Graphs.legend(w, ink: ink, f) { mem ? String(format: "%.1f", $0 / 1_073_741_824) : String(Int(($0 / 1e9).rounded())) }, 0, 47); return b
    case "mirror": let b = Box(172, 36); b.add(Mirror(.netUp, .netDown, width: 171, height: 36, ink: ink), 0, 0); return b
    case "procs": let b = Box(w, 130), l = b.add(ProcList(Rank(rawValue: Int(p["by"] ?? "1") ?? 1) ?? .cpu, count: 5, ink: ink), 0, 0); l.hint = p["hint"] != nil; return b
    case "glyphs": let b = Box(w, 120); for (i, n) in Glyph.Name.allCases.enumerated() { b.add(Glyph(n, 24, 1.6, ink.ink), CGFloat(i % 11) * 32 + 4, CGFloat(i / 11) * 36 + 8) }; return b
    default: let b = Box(w, 60); b.add(TextLine("用 --show 选一块：parts dial ring cpu gpu temp batt net mem disk mirror procs glyphs", Fonts.text(Size.note), tint), 8, 34); return b
    }
}
