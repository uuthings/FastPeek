import Foundation
import Probe

/// 详情卡里写的、表里没有的几样。只在开着那张卡时问，只问那一行的几个进程，都不要权限。
/// 一个进程约 7 微秒（2026-12-27，M2 Max），两秒一次，直接在主线程上问。
///
/// 系统的（别的用户的）只问得到谁打开的、是谁的。几个线程、一共用了多少 CPU 由名单带来；读写了多少、内存最高到过多少没有办法。
public struct ProcDetail: Sendable, Equatable {
    public enum User: Sendable { case me, system, other }
    /// 谁打开的：别的软件、系统、系统内核（只有 1 号进程是）
    public enum Opener: Sendable, Equatable { case app(String), system, kernel }

    /// 内存最高到过多少。系统给每个进程各记各的，几个的最高不在同一刻，加起来不是真有过的，所以只有一个进程时才有
    public var peak: Double?
    /// 打开到现在一共读了、写了多少字节
    public var read: Double?, written: Double?
    public var threads: Int?
    public var user: User?, opener: Opener?
    /// 占着哪几个端口，从小到大
    public var ports: [Int] = []
    public init() {}

    /// p 是名单里的一行，all 是整份名单：谁打开的，要到里面去找它叫什么
    public init(_ p: Proc, in all: Procs) {
        let each = p.children.isEmpty ? [p] : p.children; var ports: Set<Int> = []; threads = p.threads
        for x in each {
            // 名单是刚才读的，这一会儿里进程号可能已经给了别人
            var more = probe_process_more(), used = probe_process_usage()
            guard ProcControl.isSame(x), probe_read_process_more(x.id, &more), probe_read_process(x.id, &used) else { continue }
            threads = (threads ?? 0) + Int(more.threads); read = (read ?? 0) + used.read; written = (written ?? 0) + used.written
            if each.count == 1 { peak = more.peak }
            ports.formUnion((many(256) { probe_read_ports_of(x.id, $0, $1) } ?? [probe_port]()).map { Int($0.port) })
        }
        self.ports = ports.sorted()
        var one = probe_process(); guard ProcControl.isSame(p), probe_find_process(p.id, &one) else { return }
        user = one.user == ProcReader.me ? .me : one.user < 500 ? .system : .other
        opener = Self.opener(p.id, parent: one.parent, owner: probe_process_owner(p.id), in: all)
    }

    /// 从终端里跑的命令，父进程是 shell；网页的内容进程，父进程写的是 1 号。所以还要看它替哪个软件干活（owner），两个里头是软件的先算
    static func opener(_ id: Int32, parent: Int32, owner: Int32, in all: Procs) -> Opener {
        if parent == 0 { return .kernel }
        let from = [parent, owner].filter { $0 > 1 && $0 != id }.compactMap(all.holder)
        return (from.first(where: \.isApp) ?? from.first).map { .app($0.name) } ?? .system
    }

    /// 软件的版本号。只翻系统自己的和“应用程序”里的：放在下载、文稿、外接盘里的，一翻系统就弹授权窗
    public static func version(of p: Proc) -> String? {
        guard let path = p.path, p.isApp, ["/System/", "/Applications/", NSHomeDirectory() + "/Applications/"].contains(where: path.hasPrefix) else { return nil }
        return (CFBundleCopyInfoDictionaryInDirectory(URL(filePath: path) as CFURL) as? [String: Any])?["CFBundleShortVersionString"] as? String
    }
}

public extension Proc {
    /// 文件在哪，给人看的那个写法。Safari 是单独更新的，系统把它放在一个很怪的地方，“应用程序”里的是个替身，访达里看到的也是替身
    var place: String? {
        let real = "/System/Volumes/Preboot/Cryptexes/App/System"
        guard let path, path.hasPrefix(real + "/Applications/") else { return path }
        let seen = String(path.dropFirst(real.count)); return FileManager.default.fileExists(atPath: seen) ? seen : path
    }
}

public extension Procs {
    /// 这个进程归在哪一行
    func holder(_ id: Int32) -> Proc? { all.first { $0.id == id || $0.children.contains { $0.id == id } } }
}
