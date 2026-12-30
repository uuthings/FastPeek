import Foundation

/// 传感器叫什么、什么时候看它。对照表里是 Stats 的英文名，这里按开头几个词换成中文：换一代芯片编号会变，叫法还是这些。
/// 给的是中文原文，画面上写 `title`。写在前面的先列，顺序和用途照 docs/01 的“传感器和风扇”
enum SensorNames {
    private static let words: [(english: String, chinese: String, use: String)] = [
        ("cpu efficiency core", "能效核", "后台任务让电脑发热时"), // L
        ("cpu performance core", "性能核", "干重活时，看哪个核最热"), // L
        ("cpu super core", "超级核", "干最重的活时，看哪个核最热"), // L
        ("cpu core", "CPU 核", "干重活时，看哪个核最热"), // L
        ("cpu package", "整块芯片", "干重活时"), // L
        ("cpu heatsink", "CPU 散热片", "看热量有没有传到散热器"), // L
        ("cpu proximity", "CPU 旁边", "干重活时"), // L
        ("cpu", "CPU", "干重活时"), // L
        ("gpu", "GPU", "剪视频、玩游戏、跑模型时"), // L
        ("gpu heatsink", "GPU 散热片", "看热量有没有传到散热器"), // L
        ("gpu proximity", "GPU 旁边", "剪视频、玩游戏、跑模型时"), // L
        ("memory", "内存", "跑大模型、拷大量数据时"), // L
        ("ram", "内存", "跑大模型、拷大量数据时"), // L
        ("airflow left", "左风道", "两边差很多时，可能有一侧风道堵了"), // L
        ("airflow right", "右风道", "两边差很多时，可能有一侧风道堵了"), // L
        ("airport", "无线网卡", "网速莫名变慢时"), // L
        ("nand", "硬盘", "长时间拷大文件时"), // L
        ("disk", "硬盘", "长时间拷大文件时"), // L
        ("battery", "电池", "长期偏热会加速电池老化"), // L
        ("system total", "整机", ""), // L
        ("dc in", "电源输入", ""), // L
        ("display backlight", "屏幕背光", "长时间开高亮度时"), // L
        ("power delivery brightness", "屏幕背光", ""), // L
        ("brightness", "屏幕背光", ""), // L
        ("display", "屏幕", "长时间开高亮度时"), // L
        ("thunderbolt left", "左雷雳口", "外设插着发烫时"), // L
        ("thunderbolt right", "右雷雳口", "外设插着发烫时"), // L
        ("thunderbolt", "雷雳口", "外设插着发烫时"), // L
        ("mainboard", "主板", "整台电脑都发热时"), // L
        ("ambient", "环境", "整台电脑都发热时"), // L
        ("thermal zone", "温区", "整台电脑都发热时"), // L
    ]

    /// CPU performance core 3 → 性能核 3，和它排第几。认不出的照抄英文，排在最后
    static func chinese(_ english: String) -> (order: Int, name: String) {
        // 12V rail → 12V 供电
        if english.first?.isNumber == true, let v = english.firstIndex(of: "V") { return (words.count, english[...v] + " 供电") }
        let low = english.lowercased(), fit = words.indices.filter { low.hasPrefix(words[$0].english) }
        guard let i = fit.max(by: { words[$0].english.count < words[$1].english.count }) else { return (words.count + 1, english) }
        // 后面的编号留着，别的说明（High side、total）不要
        let rest = english.dropFirst(words[i].english.count).filter { !"()".contains($0) }
        return (i, words[i].chinese + (rest.contains(where: \.isNumber) ? rest : ""))
    }

    /// 词表里只有名字，后面的编号、前面的 12V 不在里面，要拆开翻
    static func shown(_ name: String) -> String {
        guard let gap = name.lastIndex(of: " ") else { return L(name) }
        let head = String(name[..<gap]), tail = name[gap...]
        // 英文里一整类叫 cores，带编号的只是其中一个，不带 s
        if tail.contains(where: \.isNumber) { let all = L(head); return (all.hasSuffix(" cores") ? String(all.dropLast()) : all) + tail }
        return head.first?.isNumber == true ? L("%@ 供电", head) : L(name)
    }

    fileprivate static func use(_ s: Sensor) -> String? {
        switch s.kind {
        case .voltage: "怀疑充电器或供电有问题时" // L
        case .current: "看哪一路在用电" // L
        case .power: "看电花在哪" // L
        case .temperature: words.filter { s.name.hasPrefix($0.chinese) }.max { $0.chinese.count < $1.chinese.count }?.use
        }
    }
}

public extension Fan {
    var title: String { SensorNames.shown(name) }
}
public extension Sensor {
    /// 画面上怎么写。name 是中文原文，用来认是哪一类
    var title: String { SensorNames.shown(name) }
    /// 什么时候看它，一句话。苹果没说是什么的那些没有
    var purpose: String? { name == id ? nil : SensorNames.use(self).map { L($0) } }
}
