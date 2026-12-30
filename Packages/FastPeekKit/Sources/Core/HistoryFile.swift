import Foundation
import SQLite3

// 历史库的文件层：SQLite 的连接，一行怎么打包，几行怎么合成一行。怎么用它在 History.swift

/// 一个 SQLite 连接，只包了用到的几样。一个连接只能在一个线程上用
final class HistoryFile {
    enum Value { case int(Int), text(String), bytes([UInt8]) }
    /// 怎么打开：只看，关掉时也不会去动库；能改，但库不在时不新建；没有就新建
    enum Access { case read, write, create }
    /// 正读到的一行，出了回调就失效
    struct Row {
        fileprivate let s: OpaquePointer
        func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(s, i)) }
        func text(_ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
        func bytes(_ i: Int32) -> UnsafeRawBufferPointer { UnsafeRawBufferPointer(start: sqlite3_column_blob(s, i), count: Int(sqlite3_column_bytes(s, i))) }
    }
    private let db: OpaquePointer, path: String
    private var ready: [String: OpaquePointer] = [:]
    /// 出过的错说明文件坏了，或者根本不是数据库
    private(set) var isBroken = false
    /// 读写出过错
    private var hasFailed = false
    /// 用着的是哪三个文件：库、-wal、-shm
    private(set) var files: [ino_t] = []

    init?(_ path: String, _ access: Access) {
        var p: OpaquePointer?
        func open(_ how: Int32) -> Bool {
            sqlite3_close(p); p = nil; guard sqlite3_open_v2(path, &p, how | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else { return false }
            sqlite3_busy_timeout(p, 1000); return access != .read || sqlite3_exec(p, "SELECT 1 FROM sqlite_master", nil, nil, nil) != SQLITE_CANTOPEN
        }
        let isOpen = switch access {
        // 旁边没有 -wal、-shm 时（刚从备份里拿回来）只读的读不了，要按能写的打开，SQLite 才会补上这两个
        case .read: open(SQLITE_OPEN_READONLY) || open(SQLITE_OPEN_READWRITE)
        case .write: open(SQLITE_OPEN_READWRITE)
        case .create: open(SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        }
        guard isOpen, let p else { sqlite3_close(p); return nil }
        db = p; self.path = path
    }
    /// 这个连接废了，要重新打开：库被删了、换走了，或者旁边的 -wal、-shm 被人当临时文件删了。
    /// 三个少了哪个，写都照样成功，不报错，可是写进了没了名字的旧文件，或者别的连接看不见的地方，过后全丢。所以只能自己认。
    /// -wal 被删的话，里面还没并回库里的（不到一小时）救不回来，后面的照常记
    var isGone: Bool { hasFailed || Self.look(path) != files }
    /// 记下用着的是哪三个。打开后读过一次再叫，那时 -wal、-shm 才建好
    func mark() { files = Self.look(path) }
    static func look(_ path: String) -> [ino_t] { ["", "-wal", "-shm"].map { var s = stat(); return stat(path + $0, &s) == 0 ? s.st_ino : 0 } }
    deinit { ready.values.forEach { sqlite3_finalize($0) }; sqlite3_close(db) }

    /// 执行一句，有结果的逐行交给 each。编译好的语句留着，下次不用再编译
    @discardableResult func run(_ sql: String, _ args: [Value] = [], _ each: (Row) -> Void = { _ in }) -> Bool {
        var s = ready[sql]
        if s == nil { guard ok(sqlite3_prepare_v2(db, sql, -1, &s, nil)), s != nil else { return false }; ready[sql] = s }
        guard let s else { return false }
        defer { sqlite3_reset(s); sqlite3_clear_bindings(s) }
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, a) in args.enumerated() {
            switch a {
            case .int(let v): sqlite3_bind_int64(s, Int32(i + 1), Int64(v))
            case .text(let v): sqlite3_bind_text(s, Int32(i + 1), v, -1, copy)
            case .bytes(let v): sqlite3_bind_blob(s, Int32(i + 1), v, Int32(v.count), copy)
            }
        }
        while true {
            let r = sqlite3_step(s)
            if r == SQLITE_ROW { each(Row(s: s)) } else { return ok(r) }
        }
    }
    /// 几句一起执行，不要结果：建表、改设置
    @discardableResult func script(_ sql: String) -> Bool { ok(sqlite3_exec(db, sql, nil, nil, nil)) }
    /// 几件事一起成、一起不成
    func together(_ work: () -> Bool) -> Bool {
        guard script("BEGIN IMMEDIATE") else { return false }
        if work(), script("COMMIT") { return true }
        script("ROLLBACK"); return false
    }

    private func ok(_ r: Int32) -> Bool {
        if r == SQLITE_CORRUPT || r == SQLITE_NOTADB { isBroken = true }; if r == SQLITE_IOERR { hasFailed = true }
        return r == SQLITE_OK || r == SQLITE_DONE
    }
}

/// 库里的一行：一分钟，或者一小时。每项读数的位置就是它在 metric 表里的编号，读不到的写 NaN
struct HistorySlot {
    /// 从 1970 年算起的第几分钟，或第几小时
    var t: Int
    var lo: [Float16], av: [Float16], hi: [Float16]
    /// 记了多少秒，其中 CPU 过 95° 的有多少秒
    var secs = 0, hot = 0
    /// 名单，每份 3 个，每个占两格：软件的编号（0 是没有）、占了多少。
    /// 分钟是按 Rank 排的六份；小时是 History.watched 里每一项最高的那一刻是谁，一项一份
    var top: [UInt16] = []
    /// 小时才有：每项最高（电池、磁盘剩余是最低）的那一刻在这一小时的第几分钟
    var at: [UInt8] = []

    static let list = 6, nobody = ArraySlice(repeating: UInt16(0), count: list)

    /// 几行合成一行：最低取最低的，最高取最高的，平均按各自记了多少秒来算。
    /// 另外返回每项最高（low 里那几项是最低）的在第几行，一样高的算后面那行。
    /// flow 里那几项（网速）要拿平均乘上秒数算总量，没记到的几分钟就是没有流量，按全部的秒数平均
    static func join(_ rows: [HistorySlot], t: Int, low: [Int], flow: [Int]) -> (slot: HistorySlot, best: [Int]) {
        let n = rows.map(\.lo.count).max() ?? 0
        var s = HistorySlot(t: t, lo: Array(repeating: .nan, count: n), av: Array(repeating: .nan, count: n), hi: Array(repeating: .nan, count: n)), best = Array(repeating: 0, count: n)
        s.secs = rows.reduce(0) { $0 + $1.secs }; s.hot = rows.reduce(0) { $0 + $1.hot }
        for i in 0..<n {
            var lo = Float16.infinity, hi = -Float16.infinity, sum = 0.0, secs = 0.0; let isLow = low.contains(i)
            for (k, r) in rows.enumerated() where i < r.lo.count && !r.av[i].isNaN {
                if isLow ? r.lo[i] <= lo : r.hi[i] >= hi { best[i] = k }
                lo = min(lo, r.lo[i]); hi = max(hi, r.hi[i]); sum += Double(r.av[i]) * Double(r.secs); secs += Double(r.secs)
            }
            if secs > 0 { s.lo[i] = lo; s.hi[i] = hi; s.av[i] = Float16(sum / (flow.contains(i) ? Double(s.secs) : secs)) }
        }
        return (s, best)
    }
    /// 几分钟里的第 i 分钟，第 r 份名单。刚换分钟、刚睡醒，那一分钟里还没读过进程，就用挨着的那一分钟的，先看前面的。
    /// 只要读过一遍，总有软件在占 CPU、占内存，六份名单不会全是空的
    static func who(_ rows: [HistorySlot], _ i: Int, _ r: Int) -> ArraySlice<UInt16> {
        let near = [i, i - 1, i + 1].first { rows.indices.contains($0) && abs(rows[$0].t - rows[i].t) <= 1 && rows[$0].top.contains { $0 != 0 } }
        return rows[near ?? i].who(r)
    }
    /// 第 i 份名单。没记、删掉了的是一份空的：几份要接成一长串，少了一份，后面的就都错了位
    func who(_ i: Int) -> ArraySlice<UInt16> { top.count >= (i + 1) * Self.list ? top[(i * Self.list)..<((i + 1) * Self.list)] : Self.nobody }
    /// 把这几样抹掉：那几格改成读不到，末尾连着的不留
    mutating func wipe(_ at: [Int], heat: Bool, apps: Bool) {
        for i in at where i < lo.count { lo[i] = .nan; av[i] = .nan; hi[i] = .nan }
        let n = av.count - av.reversed().prefix { $0.isNaN }.count; lo.removeLast(lo.count - n); av.removeLast(av.count - n); hi.removeLast(hi.count - n)
        if heat { hot = 0 }; if apps { top = [] }
    }
    /// 什么都不剩了
    var isBlank: Bool { av.isEmpty && !top.contains { $0 != 0 } }
    /// 一份名单里三个一共占多少
    static func sum(_ list: ArraySlice<UInt16>) -> Double { stride(from: list.startIndex, to: list.endIndex, by: 2).reduce(0) { list[$1] == 0 ? $0 : $0 + Double(Float16(bitPattern: list[$1 + 1])) } }
}

/// 数在库里占 2 字节，准到万分之五。Float16 最大只到 65504，所以字节数先除以 2 亿，最大能到 13 TB；每秒不到 12 KB 的小流量准到 6 个字节
enum HistoryScale {
    static let bytes = 2e8
    static let inBytes: Set<Metric> = [.swap, .memorySpeed, .disk, .diskRead, .diskWrite, .diskFree, .netDown, .netUp]
    static func of(_ m: Metric) -> Double { inBytes.contains(m) ? bytes : 1 }
    static func of(_ r: Rank) -> Double { r == .memory || r == .net || r == .io ? bytes : 1 }
    static func pack(_ v: Double, _ scale: Double) -> Float16 { Float16(min(v / scale, 65504)) }
}

extension Array where Element: BitwiseCopyable {
    /// 原样存进库里的字节
    var raw: [UInt8] { withUnsafeBytes { Array<UInt8>($0) } }
    init(raw p: UnsafeRawBufferPointer) { self = (0..<p.count / MemoryLayout<Element>.stride).map { p.loadUnaligned(fromByteOffset: $0 * MemoryLayout<Element>.stride, as: Element.self) } }
}
extension UnsafeRawBufferPointer {
    /// 只取一行里的第 i 项。这一行存的时候还没有这一项，或者当时读不到，是 nil
    func number(_ i: Int) -> Double? {
        guard i * 2 + 2 <= count else { return nil }
        let v = Float16(bitPattern: loadUnaligned(fromByteOffset: i * 2, as: UInt16.self)); return v.isNaN ? nil : Double(v)
    }
}
