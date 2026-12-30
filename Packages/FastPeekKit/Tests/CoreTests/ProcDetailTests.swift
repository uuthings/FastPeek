import Foundation
import Probe
import Testing
@testable import Core

@Suite struct 详情卡里的几样 {
    private func real(_ pid: Int32, _ name: String = "它") -> Proc {
        var p = Proc(id: pid, name: name), one = probe_process(); if probe_find_process(pid, &one) { p.started = Date(timeIntervalSince1970: one.started) }; return p
    }
    private func child() throws -> Process { let p = Process(); p.executableURL = URL(filePath: "/bin/sleep"); p.arguments = ["30"]; try p.run(); return p }

    @Test func 自己的都读得到() {
        // 先用一点内存、写一点东西，最高的一定不比现在的低
        let data = Data(repeating: 1, count: 4 << 20), file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString); try? data.write(to: file); defer { try? FileManager.default.removeItem(at: file) }
        var used = probe_process_usage(); let d = ProcDetail(real(getpid()), in: Procs()); #expect(probe_read_process(getpid(), &used))
        #expect(d.threads! > 0 && d.read! >= 0 && d.written! >= 0 && d.user == .me); #expect(d.peak! >= used.memory * 0.5 && d.peak! < 64e9)
    }
    @Test func 几个合成一行的加起来_最高的不加() throws {
        let kid = try child(); defer { kid.terminate() }; let a = real(getpid()), b = real(kid.processIdentifier); var both = a; both.children = [a, b]
        let one = ProcDetail(b, in: Procs()), all = ProcDetail(both, in: Procs()); #expect(one.threads == 1 && one.peak! > 0); #expect(all.threads! >= 2 && all.peak == nil && all.read! >= one.read!)
        // 里头混着一个系统的帮手：名单里带来的那几个线程也算上
        both.threads = 40; #expect(ProcDetail(both, in: Procs()).threads! >= 42)
    }
    @Test func 进程号给了别人_不写别人的数() throws {
        let kid = try child(); defer { kid.terminate() }; var p = real(kid.processIdentifier); p.started = p.started! - 5; #expect(ProcDetail(p, in: Procs()) == ProcDetail())
        p.started = nil; #expect(ProcDetail(p, in: Procs()) == ProcDetail())
    }
    @Test func 已经退了的什么都没有() throws { let kid = try child(), p = real(kid.processIdentifier); kid.terminate(); kid.waitUntilExit(); #expect(ProcDetail(p, in: Procs()) == ProcDetail()) }
    @Test func 系统的只知道谁打开的_线程数用名单里的() {
        var p = real(1); p.threads = 4; let d = ProcDetail(p, in: Procs()); #expect(d.opener == .kernel && d.user == .system && d.threads == 4); #expect(d.peak == nil && d.read == nil && d.written == nil && d.ports.isEmpty)
    }

    /// 名单：一个软件（20、21），一个 shell（30），一个命令（40）
    private var list: Procs {
        var all = Procs(), app = Proc(id: 20, name: "示例软件"), shell = Proc(id: 30, name: "zsh"); app.path = "/Applications/示例.app"; app.children = [Proc(id: 20, name: "主进程"), Proc(id: 21, name: "帮手")]; shell.path = "/bin/zsh"
        all.all = [app, shell, Proc(id: 40, name: "demo")]; return all
    }
    @Test(arguments: [
        ("一号进程", 1, 0, 1, ProcDetail.Opener.kernel), ("软件自己", 20, 1, 20, .system), ("软件开的帮手", 21, 20, 20, .app("示例软件")), ("系统替软件开的，父进程写的是 1 号", 50, 1, 21, .app("示例软件")),
        ("在软件里的终端跑的命令", 40, 30, 20, .app("示例软件")), ("问不到替谁干活，就写父进程", 40, 30, -1, .app("zsh")), ("父进程已经不在名单里", 40, 99, 40, .system), ("都不知道", 40, 1, -1, .system),
    ]) func 谁打开的(_ why: String, _ id: Int32, _ parent: Int32, _ owner: Int32, _ want: ProcDetail.Opener) { #expect(ProcDetail.opener(id, parent: parent, owner: owner, in: list) == want, "\(why)") }

    @Test func 文件在哪_Safari那种单独更新的_写访达里看到的位置() {
        func place(_ path: String?) -> String? { var p = Proc(id: 9, name: "a"); p.path = path; return p.place }
        let real = "/System/Volumes/Preboot/Cryptexes/App/System/Applications/"; #expect(place("/x/a") == "/x/a" && place(nil) == nil)
        // “应用程序”里没有替身的，还是写真的位置
        #expect(place(real + "没有这个.app") == real + "没有这个.app")
        if FileManager.default.fileExists(atPath: real + "Safari.app") { #expect(place(real + "Safari.app") == "/Applications/Safari.app") }
    }
    @Test func 版本只翻系统和应用程序里的() throws {
        func app(_ path: String) -> Proc { var p = Proc(id: 9, name: "a"); p.path = path; return p }
        #expect(ProcDetail.version(of: app("/System/Library/CoreServices/Finder.app"))?.first?.isNumber == true); #expect(ProcDetail.version(of: app("/usr/bin/top")) == nil); #expect(ProcDetail.version(of: app("/Applications/没有这个.app")) == nil)
        // 放在别处的，里面写着版本也不翻
        let home = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/示例.app/Contents"); try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent().deletingLastPathComponent()) }
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": "9.9"], format: .xml, options: 0).write(to: home.appending(path: "Info.plist"))
        #expect(ProcDetail.version(of: app(home.deletingLastPathComponent().path)) == nil); #expect(ProcDetail.version(of: Proc(id: 9, name: "a")) == nil)
    }
}
