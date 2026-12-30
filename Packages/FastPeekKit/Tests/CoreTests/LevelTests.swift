import Fixture
import Foundation
import Testing
@testable import Core

@Suite struct 几时变色 {
    /// 一份接一份往里送，照画面看到的样子问
    @MainActor private func walk<T>(_ list: [T], _ t: Topic, _ put: (inout Snapshot, T) -> Void) -> [Level] {
        let f = Feed(); return list.map { v in var s = Snapshot(); put(&s, v); f.push(s); return f.now.level(t) }
    }
    @Test @MainActor func 温度八十橙_九十五红_退两度才变回去() {
        #expect(walk([79.4, 79.6, 78.6, 77.6, 77.4, 94.4, 94.6, 93.2, 92.4], .temperature) { $0.cpu.temperature = $1 } == [.normal, .warn, .warn, .warn, .normal, .warn, .hot, .hot, .warn], "看的是写着的整数")
    }
    @Test @MainActor func 占用看写着的那个数_退五才变回去() {
        let v = [79.4, 79.5, 75.0, 74.4, 95, 90, 89.4, 74]
        for t in [Topic.cpu, .gpu] {
            let l = walk(v, t) { s, v in if t == .cpu { s.cpu.user = v; s.cpu.system = 0 } else { s.gpu.use = v } }
            #expect(l == [.normal, .warn, .warn, .normal, .hot, .hot, .warn, .normal])
        }
    }
    @Test @MainActor func 电量低了才要紧_插着电不算() {
        #expect(walk([41.0, 39, 44, 45, 19, 24, 25], .battery) { $0.battery = Battery(percent: $1, state: .unplugged) } == [.normal, .warn, .warn, .normal, .hot, .hot, .warn])
        #expect(walk([5.0], .battery) { $0.battery = Battery(percent: $1, state: .charging) } == [.normal])
    }
    @Test @MainActor func 磁盘两样都满足才算() {
        func disk(_ free: Double, _ total: Double, _ was: Level = .normal) -> Level { .of(free: free * 1e9, of: total * 1e9, was: was) }
        #expect(disk(300, 8000) == .normal && disk(99, 8000) == .warn && disk(49, 8000) == .hot, "大盘看剩多少")
        #expect(disk(60, 500) == .normal && disk(49, 500) == .warn && disk(24, 500) == .hot, "小盘看几成")
        #expect(disk(109, 8000, .warn) == .warn && disk(111, 8000, .warn) == .normal && disk(54, 8000, .hot) == .hot, "多出一成才变回去"); #expect(disk(0, 0) == .normal)
    }
    @Test @MainActor func 断网满十秒才变_连上就回来() {
        let f = Feed(), t = Date(timeIntervalSince1970: 1000)
        func at(_ s: Double, _ on: Bool?) -> Level { var x = Snapshot(); x.time = t + s; x.network.isOnline = on; f.push(x); return f.now.level(.network) }
        #expect([at(0, false), at(9, false), at(10, false), at(60, false), at(61, true), at(62, false), at(63, nil)] == [.normal, .normal, .warn, .warn, .normal, .normal, .normal])
        #expect(f.now.remark(.network).text.isEmpty)
    }
    @Test @MainActor func 几块盘和蓝牙设备各记各的() {
        let f = Feed(); var s = Snapshot()
        func push(_ inner: Double, _ outer: Double, _ mouse: Double) { s.disk.volumes = [.init(name: "内", path: "/", total: 8e12, free: inner * 1e9), .init(name: "外", path: "/Volumes/外", total: 8e12, free: outer * 1e9)]; s.accessories = [.init(id: "m", name: "鼠标", percent: mouse)]; f.push(s) }
        push(90, 300, 14); push(105, 105, 19); let v = f.now.disk.volumes
        #expect(f.now.level(v[0]) == .warn && f.now.level(v[1]) == .normal && f.now.level(f.now.accessories[0]) == .hot)
        push(300, 300, 20); #expect(f.now.level(.disk) == .normal && f.now.level(f.now.accessories[0]) == .normal)
    }
    @Test func 旁边那句话跟着变() {
        var s = Snapshot(); s.cpu.system = 0
        func say(_ v: Double) -> Remark { s.cpu.user = v; return s.remark(.cpu) }
        #expect([say(20), say(40), say(80), say(95)] == [Remark("占用低"), Remark("占用适中"), Remark("占用高", .warn), Remark("满载", .hot)])
        s.disk.volumes = [.init(name: "内", path: "/", total: 995e9, free: 42e9)]; #expect(s.remark(.disk) == Remark("空间不足，剩余 42 GB", .hot))
        s.network.isOnline = false; #expect(s.remark(.network) == Remark("断网", .warn))
    }
}

@Suite struct 存在哪 {
    @Test func 一个标识名一个文件夹() {
        #expect(["com.uuthings.fastpeek", "com.uuthings.fastpeek.dev", "com.uuthings.fastpeek.try"].map(Place.name) == ["FastPeek", "FastPeek Dev", "FastPeek Try"])
        #expect(Place.id == "com.uuthings.fastpeek.test", "测试别碰到正用着的那份")
    }
}
