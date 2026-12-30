import Foundation

/// 是哪个网络。两个地方的内网地址可能一模一样（手机开的热点就常这样），所以再比一下系统给的记号。只在内存里比，不显示，不存盘
struct NetworkID: Sendable {
    var interface: String?, address: String?, router: String?
    /// 系统找到路由器以后才有，先是 0
    var mark: UInt64 = 0
    func isSame(_ o: NetworkID) -> Bool { interface == o.interface && address == o.address && router == o.router && (mark == 0 || o.mark == 0 || mark == o.mark) }
}
/// 上次查到的公网地址，在哪个网络上、几时查的。几时要算上睡着的时间，“每天”才是一天
struct LastAddress: Sendable { let found: PublicIP.Found; var network: NetworkID, at = ContinuousClock.now }

/// 公网地址和它在哪个国家。只有问外面的网站才知道，所以用户点了，或者自己在设置里开了定时，才查。
///
/// 先问 Cloudflare：不用密钥，一次就同时给出地址和国家，几十个字节，全世界都有机房。它不通再问 IPIP.net，国内的网络基本都通。
/// 发出去的只有一次普通的网页请求，不带软件名，不留 Cookie，不记缓存
enum PublicIP {
    typealias Found = (address: String, country: String?)
    private static let places = [("https://www.cloudflare.com/cdn-cgi/trace", trace), ("https://myip.ipip.net", ipip)] as [(String, @Sendable (String) -> Found?)]

    static func find() async -> Found? {
        let set = URLSessionConfiguration.ephemeral
        set.timeoutIntervalForRequest = 5; set.httpShouldSetCookies = false; set.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0"]
        let session = URLSession(configuration: set); defer { session.finishTasksAndInvalidate() }
        for (address, read) in places {
            if let (data, r) = try? await session.data(from: URL(string: address)!), (r as? HTTPURLResponse)?.statusCode == 200, let found = read(String(decoding: data, as: UTF8.self)) { return found }
        }
        return nil
    }

    /// 一行一个“名字=值”，要的是 ip 和 loc；loc 是两个字母的国家代号
    @Sendable static func trace(_ s: String) -> Found? {
        let all = Dictionary(s.split(separator: "\n").compactMap { l in l.firstIndex(of: "=").map { (String(l[..<$0]), String(l[l.index(after: $0)...])) } }) { a, _ in a }
        guard let ip = all["ip"], isAddress(ip) else { return nil }
        // XX 是它也不知道，T1 是走了 Tor
        return (ip, all["loc"].flatMap { $0.count == 2 && $0.allSatisfy(\.isLetter) && $0 != "XX" ? $0 : nil })
    }
    /// 一句中文：当前 IP：192.0.2.1  来自于：中国 上海 上海  电信
    @Sendable static func ipip(_ s: String) -> Found? {
        let words = s.split { " \u{3000}\n：".contains($0) }.map(String.init)
        guard let ip = words.first(where: isAddress) else { return nil }
        return (ip, words.firstIndex { $0.hasPrefix("来自") }.flatMap { words.indices.contains($0 + 1) ? words[$0 + 1] : nil })
    }
    /// 网站换了格式、或者被带去登录页，回来的就不是地址
    static func isAddress(_ s: String) -> Bool { var a = in_addr(), b = in6_addr(); return inet_pton(AF_INET, s, &a) == 1 || inet_pton(AF_INET6, s, &b) == 1 }
}
