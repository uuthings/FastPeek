import AppKit
import Core

/// 常驻程序怎么叫大窗口看哪一页：把页名写成一个网址直接交给它。没开着系统会先打开它，开着就换页，都是这一句。
/// 这个网址没有在系统里登记，别的软件和网页叫不到它。
enum WindowLink {
    enum Target { case page(WindowPage, Metric?), update, log, hello }

    /// at 是看历史时先画哪一项
    static func open(_ page: WindowPage, _ at: Metric? = nil) { send(page.rawValue + (at.map { "/" + ($0.rawValue.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "") } ?? "")) }
    /// 去更新：“关于”页，指着更新那张卡片
    static func update() { send("update") }
    /// 看这次改了什么：“关于”页，弹出更新日志
    static func log() { send("log") }
    /// 第一次打开时的小窗
    static func hello() { send("hello") }
    private static func send(_ text: String) {
        NSWorkspace.shared.open([URL(string: "fastpeek:" + text)!], withApplicationAt: Bundle.main.bundleURL.appending(path: "Contents/Helpers/FastPeekWindow.app"), configuration: NSWorkspace.OpenConfiguration())
    }
    static func read(_ url: URL) -> Target? {
        let part = url.absoluteString.dropFirst("fastpeek:".count).split(separator: "/").map(String.init)
        switch part.first {
        case "hello": return .hello
        case "update": return .update
        case "log": return .log
        default: return part.first.flatMap(WindowPage.called).map { .page($0, part.dropFirst().first?.removingPercentEncoding.map { Metric($0) }) }
        }
    }
}
