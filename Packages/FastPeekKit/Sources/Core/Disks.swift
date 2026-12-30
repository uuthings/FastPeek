import Foundation
import os
import Probe

/// 有哪些盘、各是什么样。一块盘一个线程，各问各的：快坏的、接触不好的盘能一直不回话，那只有它自己没有数，别的照走。
///
/// 每一轮先问盘上的每个卷还剩多少，都答了再问健康。没回话的不再问第二遍，所以从头到尾不回话的盘只占着一个线程；
/// 拔掉它，系统会让那一问失败，线程就收回来了。只有健康不回话的，剩余空间另开一个线程，照样一轮一轮地问。
/// 睡醒会换一个新的 Reader，没回话的那一问却还在，所以记在这里，不记在 Reader 上：不然睡醒一次就多占一个线程
final class Disks: @unchecked Sendable {
    // 怎么问。平时就是这台电脑，测试里换成写死的，交给 Reader 以后不再换
    var mark: @Sendable () -> UInt64 = { probe_volumes_mark() }
    var list: @Sendable () -> [probe_volume] = { many(16) { probe_read_volumes($0, $1) } ?? [] }
    var space: @Sendable (String) -> (name: String, free: Double, empty: Double)? = { path in var s = probe_space(); return probe_read_space(path, &s) ? (text(s.name), s.available, s.empty) : nil }
    var health: @Sendable (UInt64) -> probe_drive_health? = { var h = probe_drive_health(); return probe_read_drive_health($0, &h) ? h : nil }
    /// 从开机起一共读写了多少字节。数在系统手里，不用问盘；盘拔掉了是 nil
    var total: @Sendable (UInt64) -> (read: Double, written: Double)? = { var r = 0.0, w = 0.0; return probe_read_drive($0, &r, &w) ? (r, w) : nil }
    /// 问了这么多秒还没回话，以前的数就不写了。机械硬盘睡着了，转起来要十几秒，那不算
    private static let patience = 30.0

    /// 一个卷。isDue：这一轮还没问。isKnown：问到了，写得出剩多少
    private struct Row {
        let drive: UInt64; var volume: Disk.Volume, isDue = false, isKnown = false
        init(_ v: probe_volume) {
            drive = v.drive; volume = Disk.Volume(name: "", path: text(v.path), total: v.total, free: 0, isInternal: v.internal, isEjectable: v.ejectable)
            volume.fileSystem = text(v.file_system).filled; volume.link = text(v.link).filled; volume.model = text(v.model).filled
        }
    }
    private struct State {
        /// 现在挂着的，第一个是系统盘
        var rows: [Row] = []
        /// 每块盘的健康，几时问的。不给看的也记着，不追着问
        var healths: [UInt64: (at: Double, value: Disk.Health?)] = [:]
        /// 要问健康、还没轮到的盘
        var due: Set<UInt64> = []
        /// 正问着的：剩余空间，从什么时候问起；健康
        var asking: [UInt64: Double] = [:], checking: Set<UInt64> = []
        func isKnown(_ r: Row, _ t: Double) -> Bool { r.isKnown && t - (asking[r.drive] ?? t) < patience }
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    // MARK: 去问

    /// 看一遍现在挂着哪些，一块一块地去问，不等它们回话。space 是问每个卷还剩多少；health 是每块盘的健康都再问一遍，不写就只问头一次见到的。返回有哪些盘
    @discardableResult func ask(space: Bool = false, health: Bool = false) -> Set<UInt64> {
        let all = list().filter { $0.total > 0 }, t = probe_awake_seconds()
        let drives = state.withLock { s in
            let old = s.rows, drives = Set(all.map(\.drive))
            s.rows = all.map { v in
                var r = Row(v)
                if let o = old.first(where: { $0.drive == r.drive && $0.volume.path == r.volume.path }) { r.isDue = o.isDue; r.isKnown = o.isKnown; r.volume.name = o.volume.name; r.volume.free = o.volume.free; r.volume.purgeable = o.volume.purgeable }
                if space { r.isDue = true }; return r
            }
            // 拔掉的不留着
            s.healths = s.healths.filter { drives.contains($0.key) }
            // 刚开起来时，剩余空间和健康前后脚来，一分钟里问过的不再问
            s.due = drives.filter { d in s.due.contains(d) || s.healths[d].map { health && t - $0.at > 60 } ?? true }
            return drives
        }
        for d in drives { start(d) }
        return drives
    }
    /// 有要问的，又没有线程在问它，就开一个
    private func start(_ drive: UInt64) {
        let isFree = state.withLock { s in
            guard s.asking[drive] == nil, s.due.contains(drive) || s.rows.contains(where: { $0.drive == drive && $0.isDue }) else { return false }
            s.asking[drive] = probe_awake_seconds(); return true
        }
        guard isFree else { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            while let path = next(drive) { keep(space(path), of: path, on: drive) }
            guard state.withLock({ s in s.due.remove(drive) != nil && s.checking.insert(drive).inserted }) else { return }
            let h = health(drive).flatMap(Disk.Health.init), t = probe_awake_seconds()
            // 问着的时候又来一轮，会再记一笔要问：刚答过，不用了
            state.withLock { s in s.checking.remove(drive); s.due.remove(drive); if s.rows.contains(where: { $0.drive == drive }) { s.healths[drive] = (t, h) } }
        }
    }
    /// 这块盘上下一个要问的卷。没有了，就不算正问着
    private func next(_ drive: UInt64) -> String? {
        state.withLock { s in
            guard let i = s.rows.firstIndex(where: { $0.drive == drive && $0.isDue }) else { s.asking[drive] = nil; return nil }
            s.rows[i].isDue = false; s.asking[drive] = probe_awake_seconds(); return s.rows[i].volume.path
        }
    }
    private func keep(_ new: (name: String, free: Double, empty: Double)?, of path: String, on drive: UInt64) {
        state.withLock { s in
            // 问着的时候拔掉了，那里可能已经是另一块
            guard let i = s.rows.firstIndex(where: { $0.drive == drive && $0.volume.path == path }) else { return }
            guard let new, new.free <= s.rows[i].volume.total else { s.rows[i].isKnown = false; return }
            s.rows[i].volume.name = new.name; s.rows[i].volume.free = new.free; s.rows[i].volume.purgeable = new.free - new.empty; s.rows[i].isKnown = true
        }
    }

    // MARK: 问到的

    /// 写得出来的卷，和各在哪块盘上。系统盘还没有数，就一个也不给：外面都把第一个当系统盘
    func volumes(_ t: Double) -> [(drive: UInt64, volume: Disk.Volume)] {
        state.withLock { s in
            guard let first = s.rows.first, s.isKnown(first, t) else { return [] }
            return s.rows.filter { s.isKnown($0, t) }.map { r in var v = r.volume; v.health = s.healths[r.drive]?.value; return (r.drive, v) }
        }
    }
    var systemHealth: Disk.Health? { state.withLock { s in s.rows.first.flatMap { s.healths[$0.drive]?.value } } }
    /// 拔掉了。新名单过一会儿才来，先去掉
    func remove(_ drive: UInt64) { state.withLock { s in s.rows.removeAll { $0.drive == drive }; s.healths[drive] = nil; s.due.remove(drive) } }
    /// 不读磁盘了。没回话的那些还记着
    func clear() { state.withLock { s in s.rows = []; s.healths = [:]; s.due = [] } }
    /// 有几个线程正等着盘回话。只有测试才问
    var waiting: Int { state.withLock { $0.asking.count + $0.checking.count } }
}
