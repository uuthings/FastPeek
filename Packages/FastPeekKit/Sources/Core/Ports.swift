import Probe

/// 一个进程占着的一个 TCP 端口：它在那儿等别人来连。连出去用的端口不算
public struct Port: Sendable, Hashable {
    public var number: Int, pid: Int32
    /// 别的电脑也连得上。只在 127.0.0.1 这类地址上等的，只有本机连得上
    public var isOpen: Bool
    /// 这个进程是哪个软件开起来的，记那个软件的进程号。终端里跑的服务名字都一样，靠它才分得出是哪边开的。自己开起来的、问不到的是 nil
    public var owner: Int32?
    public init(number: Int, pid: Int32, isOpen: Bool, owner: Int32? = nil) { self.number = number; self.pid = pid; self.isOpen = isOpen; self.owner = owner }

    /// 现在占着的，从小到大。只看得到自己的进程；读不到是 nil。一次要几毫秒，放在后台读
    public static func all() -> [Port]? {
        guard let raw: [probe_port] = many(4096, { probe_read_ports($0, $1) }) else { return nil }
        var owners: [Int32: Int32] = [:]; for p in raw where owners[p.pid] == nil { owners[p.pid] = probe_process_owner(p.pid) }
        return raw.map { p in Port(number: Int(p.port), pid: p.pid, isOpen: p.outside, owner: owners[p.pid].flatMap { $0 > 0 && $0 != p.pid ? $0 : nil }) }
            .sorted { ($0.number, $0.pid) < ($1.number, $1.pid) }
    }
}
