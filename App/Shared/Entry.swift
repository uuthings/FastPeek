import AppKit

/// 两个程序的入口。两边的代码合成一个库，两个程序自己只剩一行 C 来叫这里：
/// 采集、数字怎么写、共用部件只装一份，安装包能小两成。库只露出这两个名字，没用到的照样能去掉
@c(fastpeek_agent) public func runAgent() { run(Agent()) }
@c(fastpeek_window) public func runWindow() { run(WindowApp()) }

private func run(_ delegate: any NSApplicationDelegate) {
    let app = NSApplication.shared; app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}

extension Bundle {
    /// 英文表也只有一份，在这个库里
    static let code = Bundle(for: Agent.self)
}
