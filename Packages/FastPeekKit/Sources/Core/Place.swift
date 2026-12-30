import Foundation

/// 这一份软件的标识名和存东西的地方。标识名后面多一截的（调试版 .dev、测试用的 .try），设置和历史都各放各的，几份能同时开着。
public enum Place {
    /// 常驻程序的标识名。大窗口程序的是在它后面加 .window，两个程序的设置、通知都用这一个名字
    public static let id: String = {
        // 测试和预览程序没有自己的标识名，单独算一份，别碰到正用着的那份的设置和历史
        guard let mine = Bundle.main.bundleIdentifier, mine.hasPrefix(formal) else { return formal + ".test" }
        return mine.hasSuffix(".window") ? String(mine.dropLast(".window".count)) : mine
    }()
    private static let formal = "com.uuthings.fastpeek"
    /// ~/Library/Application Support/FastPeek，没有就建
    public static let folder: URL = {
        let f = URL.applicationSupportDirectory.appending(path: name(id))
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        return f
    }()
    /// 一个标识名一个文件夹：正式的叫 FastPeek，.dev 的叫 FastPeek Dev，.try 的叫 FastPeek Try
    static func name(_ id: String) -> String { id == formal ? "FastPeek" : "FastPeek " + id.dropFirst(formal.count + 1).capitalized }
}
