import Foundation

/// 读以前存下来的一段 JSON。存的和读的不一定是同一版软件：少了后来加的项，用默认的补；哪一样读不懂，只丢那一样，别的照留。
enum Archive {
    private typealias Object = [String: Any]
    private static func object(_ v: any Encodable) -> Object? { (try? JSONEncoder().encode(v)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? Object } }

    /// usual 是每一项默认的样子。samples 是列表里一个元素该有的样子，钥匙是列表的名字：旧的元素里少了哪项，照它补
    static func read<T: Codable>(_ data: Data, usual: T, samples: [String: any Encodable] = [:]) -> T? {
        // 同一版存的，直接就能读
        if let same = try? JSONDecoder().decode(T.self, from: data) { return same }
        guard let old = try? JSONSerialization.jsonObject(with: data) as? Object, let base = object(usual) else { return nil }
        func build(_ d: Object) -> T? { (try? JSONSerialization.data(withJSONObject: d)).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        func fits(_ key: String, _ v: Any) -> Bool { build(base.merging([key: v]) { $1 }) != nil }
        func fill(_ v: Any, _ like: Object) -> Any { (v as? Object).map { like.merging($0) { $1 } } ?? v }

        return build(old.reduce(into: base) { d, item in
            let key = item.key, like = samples[key].flatMap(object) ?? [:], usual = base[key] as? Object ?? [:]; var new = item.value
            if let list = item.value as? [Any] {
                let all = list.map { fill($0, like) }; new = fits(key, all) ? all : all.filter { fits(key, [$0]) }
            } else if let o = item.value as? Object {
                let all = o.mapValues { fill($0, like) }
                new = usual.merging(fits(key, usual.merging(all) { $1 }) ? all : all.filter { one in fits(key, usual.merging([one.key: one.value]) { $1 }) }) { $1 }
            }
            // 挑过、补过还是读不懂的（主时区平时空着，没有默认的可补），写进去会连累整份
            if fits(key, new) { d[key] = new }
        })
    }
}
