import Foundation
import Probe
import Testing
@testable import Core

// 系统的 Foundation 里也有一个 Port
private typealias Port = Core.Port

private struct Taken: Error {}

/// 真的占一个端口，在 address 这个地址上等。number 是 0 就由系统挑一个空的；指定的那个被人占着，就扔出 Taken
private final class Seat {
    let number: Int; private var fd: Int32
    init(_ address: String, _ number: Int = 0, waits: Bool = true, udp: Bool = false) throws {
        var hints = addrinfo(), found: UnsafeMutablePointer<addrinfo>?; hints.ai_flags = AI_NUMERICHOST; hints.ai_socktype = udp ? SOCK_DGRAM : SOCK_STREAM
        try #require(getaddrinfo(address, "\(number)", &hints, &found) == 0); defer { freeaddrinfo(found) }
        let a = found!.pointee, f = socket(a.ai_family, a.ai_socktype, a.ai_protocol); fd = f
        // 写成 IPv6 的 127.0.0.1，得让这个口子也收 IPv4；别的 IPv6 只收自己的，才能和 IPv4 在同一个端口上各等一份
        var only: Int32 = address.hasPrefix("::ffff:") ? 0 : 1; if a.ai_family == AF_INET6 { setsockopt(f, IPPROTO_IPV6, IPV6_V6ONLY, &only, 4) }
        // 端口在 IPv4、IPv6 的地址里是同一个位置
        var room = sockaddr_in6(), size = socklen_t(MemoryLayout<sockaddr_in6>.size)
        let ok = bind(f, a.ai_addr, a.ai_addrlen) == 0 && (!waits || listen(f, 1) == 0) && withUnsafeMutablePointer(to: &room) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(f, $0, &size) } } == 0
        self.number = Int(UInt16(bigEndian: room.sin6_port)); if !ok { close(f); fd = -1; throw Taken() }
    }
    /// 连到本机的这个端口上
    init(to other: Seat) throws {
        let f = socket(AF_INET, SOCK_STREAM, 0); fd = f; number = other.number
        var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = UInt16(other.number).bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1")
        try #require(withUnsafePointer(to: a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(f, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } } == 0)
    }
    func leave() { if fd >= 0 { close(fd); fd = -1 } }
    deinit { leave() }
}
private func mine(_ number: Int) throws -> [Port] { try #require(Port.all()).filter { $0.pid == getpid() && $0.number == number } }

@Suite(.serialized) struct 谁占着端口 {
    @Test(arguments: ["127.0.0.1", "::1", "::ffff:127.0.0.1"]) func 只在本机地址上等的别的电脑连不上(_ address: String) throws {
        let s = try Seat(address); #expect(try mine(s.number).map(\.isOpen) == [false])
    }
    @Test(arguments: ["0.0.0.0", "::"]) func 在所有地址上等的别的电脑也连得上(_ address: String) throws {
        let s = try Seat(address); #expect(try mine(s.number).map(\.isOpen) == [true])
    }
    /// 系统挑的只保证 IPv4 那边空着。IPv6 那边可能正好有别的软件在用同一个号，就换一个再来
    private func free() throws -> Seat {
        for _ in 0..<50 { let a = try Seat("127.0.0.1"); if let c = try? Seat("::", a.number) { c.leave(); return a } }
        throw Taken()
    }
    @Test func 两种地址各等一份的合成一条_有一份开着就算开着() throws {
        let a = try free(), b = try Seat("::1", a.number); #expect(try mine(a.number).map(\.isOpen) == [false])
        b.leave(); let c = try Seat("::", a.number); #expect(try mine(a.number).map(\.isOpen) == [true]); c.leave()
    }
    @Test func 没在等人连的不算() throws {
        let bound = try Seat("127.0.0.1", waits: false), udp = try Seat("127.0.0.1", waits: false, udp: true), s = try Seat("127.0.0.1"), out = try Seat(to: s)
        #expect(try mine(bound.number).isEmpty && mine(udp.number).isEmpty && mine(s.number).count == 1); _ = out
    }
    @Test func 放开了就没了() throws { let s = try Seat("127.0.0.1"); s.leave(); #expect(try mine(s.number).isEmpty) }
    @Test func 只问一个进程的_和全部里挑出来的一样_详情里也有() throws {
        let seats = try [Seat("127.0.0.1"), Seat("0.0.0.0")], one = try #require(many(256) { probe_read_ports_of(getpid(), $0, $1) }), all = try #require(Port.all()).filter { $0.pid == getpid() }
        #expect(one.map { Int($0.port) }.sorted() == all.map(\.number) && one.count { $0.outside } == all.count { $0.isOpen }); #expect(many(8) { probe_read_ports_of(1, $0, $1) }?.isEmpty == true)
        var me = Proc(id: getpid(), name: "自己"), p = probe_process(); #expect(probe_find_process(getpid(), &p)); me.started = Date(timeIntervalSince1970: p.started)
        let d = ProcDetail(me, in: Procs()); #expect(Set(seats.map(\.number)).isSubset(of: Set(d.ports)) && d.ports == d.ports.sorted()); withExtendedLifetime(seats) {}
    }
    @Test func 从小到大_不重_都是真的端口号() throws {
        let seats = try (0..<5).map { _ in try Seat("127.0.0.1") }, all = try #require(Port.all()); withExtendedLifetime(seats) {}
        #expect(all.map(\.number) == all.map(\.number).sorted() && all.allSatisfy { (1...65535).contains($0.number) && $0.pid > 0 && $0.owner != $0.pid })
        #expect(Set(all.map { "\($0.pid) \($0.number)" }).count == all.count && Set(seats.map(\.number)).isSubset(of: Set(all.map(\.number))))
    }
}
