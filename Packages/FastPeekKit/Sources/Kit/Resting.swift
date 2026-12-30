import Core

// 平时显示。岛、球和设置页都照这里算：没改过时，设置页里亮着的就是岛上放着的那几样

public extension Rest.Kind {
    /// 设置页、岛贴两侧、球上都这么叫。network 只写下载的数，所以叫下载
    var name: String { switch self { case .network: L("下载"); case .time: L("时间"); default: topic?.name ?? "" } }
    /// 是哪一样读数，时间没有
    var topic: Topic? { Topic(rawValue: rawValue) }
}

public extension Settings {
    /// 这一样读数有没有：没关掉，电池还要这台电脑真的有
    func has(_ t: Topic, battery: Bool) -> Bool { !off.contains(t) && (battery || t != .battery) }
    /// 岛展开后放哪几样：关掉的读数、这台电脑没有的不算；一样读数都不剩时放温度，不能空着
    func islandItems(battery: Bool) -> Set<Item> {
        var all = islandItems.filter { i in Topic(rawValue: i.rawValue).map { has($0, battery: battery) } ?? true }
        if all.isEmpty || all == [.who] { all.insert(.temperature) }; return all
    }
    /// 自己的菜单栏图标上一直写着哪几样。图标没开就没有；网速低了会藏起来的不算，那时候图标上没有它
    var iconItems: Set<Item> {
        guard iconOn else { return [] }; let parts = icon == .custom && !iconParts.isEmpty ? Array(iconParts.prefix(4)) : icon.parts
        return Set(parts.filter { $0.reading != .network || $0.hush <= 0 }.flatMap { $0.picture == .two ? [$0.reading, $0.below] : [$0.reading] }.compactMap { Item(rawValue: $0.rawValue) })
    }
    /// 岛没定过平时显示（islandRest 是空的）时自动放哪几样，从头到尾。小巧两样，全看四样。battery 是这台电脑有没有电池，onTop 是岛贴着上边：
    /// 贴着上边的“只有字”紧挨着自己的图标，图标上已经写着的跳过
    func autoRest(battery: Bool, onTop: Bool) -> [Rest] {
        Rest.auto(islandWidth == .wide ? 4 : 2, from: islandItems(battery: battery), seen: onTop && islandStyle == .bare ? iconItems : [])
    }
}
