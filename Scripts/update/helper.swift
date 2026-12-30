// 更新实测用的小帮手：生成一次性的钥匙；替大窗口给常驻程序传话；正常退出一个程序。
import AppKit
import CryptoKit

let a = CommandLine.arguments
switch a.dropFirst().first {
case "key":
    let k = Curve25519.Signing.PrivateKey()
    print(k.rawRepresentation.base64EncodedString()); print(k.publicKey.rawRepresentation.base64EncodedString())
case "ask":
    DistributedNotificationCenter.default().postNotificationName(.init(a[2] + ".update.ask"), object: nil, userInfo: ["value": a[3]], deliverImmediately: true)
case "listen":
    // 每变一次打印一行
    DistributedNotificationCenter.default().addObserver(forName: .init(a[2] + ".update"), object: nil, queue: .main) { n in print(n.userInfo?["value"] as? String ?? ""); fflush(stdout) }
    RunLoop.main.run()
case "running":
    for r in NSRunningApplication.runningApplications(withBundleIdentifier: a[2]) { print(r.processIdentifier) }
case "quit":
    NSRunningApplication.runningApplications(withBundleIdentifier: a[2]).forEach { $0.terminate() }
default: exit(2)
}
