import Core
import Foundation

/// 占着端口的示例。名字和端口都是编的，图标借系统软件的。
/// 有编辑器和终端里跑的服务、软件自己占的、开机就在的、系统的；一个占着七个的，两个进程占着同一个的。long 再加两个怎么都写不下的。
/// 进程号从 92000 起，不和 Crowd 那几百个撞上
struct Holders {
    var procs: [Proc] = [], ports: [Core.Port] = []

    init(_ now: Date, busy: Bool, long: Bool) {
        func one(_ id: Int32, _ name: String, _ path: String, cpu: Double, mb: Double, hours: Double, _ numbers: [Int] = [], open: Set<Int> = [], owner: Int32? = nil) -> Proc {
            var p = Proc(id: id, name: name); p.path = path; p.cpu = cpu * (busy ? 9 : 1); p.gpu = 0; p.memory = mb * 1_048_576; p.read = 0; p.write = 0; p.net = 0; p.watts = cpu / 8; p.started = now - hours * 3600
            ports += numbers.map { Core.Port(number: $0, pid: id, isOpen: open.contains($0), owner: owner) }; return p
        }
        func app(_ kids: [Proc], _ name: String, _ path: String) -> Proc { var p = kids[0]; p.name = name; p.path = path; p.children = kids; p.cpu = kids.reduce(0) { $0 + $1.cpu! }; p.memory = kids.reduce(0) { $0 + $1.memory! }; return p }
        let editor = "/System/Applications/TextEdit.app", shell = "/System/Applications/Utilities/Terminal.app", box = "/System/Applications/Utilities/Disk Utility.app", bin = "/usr/local/bin/"

        procs.append(app([one(92000, "Demo Editor", editor + "/main", cpu: 0.8, mb: 420, hours: 5), one(92001, "demo-lsp", editor + "/lsp", cpu: 0.1, mb: 96, hours: 5, [49210])], "Demo Editor", editor))
        procs.append(one(92100, "Demo Terminal", shell, cpu: 0.2, mb: 130, hours: 30))
        procs.append(one(92200, "demo-web", bin + "demo-web", cpu: 1.1, mb: 312, hours: 2.4, [5173], open: [5173], owner: 92000))
        procs.append(one(92201, "demo-api", bin + "demo-api", cpu: 0.4, mb: 148, hours: 2.4, [3000, 9229], owner: 92100))
        procs.append(app([one(92202, "demo-worker", bin + "demo-worker", cpu: 0, mb: 22, hours: 0.4, [8787], owner: 92100), one(92203, "demo-worker", bin + "demo-worker", cpu: 2.6, mb: 210, hours: 0.4, [8787], owner: 92100)], "demo-worker", bin + "demo-worker"))
        procs.append(one(92300, "Demo Containers", box, cpu: 0.6, mb: 1900, hours: 150, [80, 443, 3306, 6379, 8080, 8443, 9000], open: [80, 443, 3306, 6379, 8080, 8443, 9000]))
        procs.append(one(92400, "demo-db", bin + "demo-db", cpu: 0, mb: 64, hours: 150, [5432]))
        var cast = one(92500, "Demo Cast", "/System/Applications/TV.app", cpu: 0, mb: 41, hours: 150, [5000, 7000], open: [5000, 7000]); cast.isSystem = true; cast.read = nil; cast.write = nil; cast.watts = nil; procs.append(cast)
        if long {
            procs.append(one(92600, "名字特别特别长、一行怎么都写不下的示例服务 demo-with-a-very-long-name", bin + "demo-long", cpu: 88, mb: 190_000, hours: 9000, Array(60000...60011), open: [60003, 60007], owner: 92700))
            procs.append(one(92601, "短的", bin + "demo-short", cpu: 12, mb: 9000, hours: 0, [1], owner: 92700))
            procs.append(one(92700, "名字也特别长、单独写都要占去大半行的示例软件", "/System/Applications/Chess.app", cpu: 3, mb: 500, hours: 9))
        }
        ports.sort { ($0.number, $0.pid) < ($1.number, $1.pid) }
    }
}
