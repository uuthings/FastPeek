import AppKit

/// 给岛和球单开的一层空间。放在这上面，切换桌面时才停得住。
///
/// 系统切桌面是把两个桌面整个推过去，“每个桌面都有”的窗口也跟着滑出去、再滑进来。公开的十一种设法在 macOS 27 上都试过，没有停得住的；
/// 不在任何一个桌面里的窗口才不动，这要用系统没公开的函数。所以少一个函数、有一步没办成，就当没有这一层：
/// 窗口照公开的设法放着，切桌面时会滑一下，别的都一样。
///
/// 高度和普通桌面一样是 0，上下还是按窗口的层级排：在菜单栏上面，在菜单和提示下面。
/// 全屏时系统不会替这上面的窗口藏起来，要自己看哪块屏正在全屏，见 full。
final class Shelf {
    /// 用得上这一层。有一步没办成就再也不试了
    static var isAble = Calls.all != nil
    private static weak var now: Shelf?
    private let id: UInt64, calls: Calls

    /// 把显示出来的窗口放上来。还回来的要留着，等窗口关了再丢开：没有窗口用了，这一层就拆掉。没放成是空的
    static func take(_ w: NSWindow) -> Shelf? {
        guard isAble, let s = now ?? Shelf() else { isAble = false; return nil }
        s.calls.put(s.calls.me(), [w.windowNumber] as CFArray, [s.id] as CFArray); now = s
        // 放的那个函数不说成没成，回头问一声窗口在哪几层。问错了也不怕：这一层一拆，系统会把里面的窗口放回普通桌面
        guard (s.calls.places(s.calls.me(), 0xFFFF, [w.windowNumber] as CFArray)?.takeRetainedValue() as? [UInt64])?.contains(s.id) == true else { isAble = false; return nil }
        return s
    }
    private init?() {
        guard let c = Calls.all else { return nil }; let id = c.make(c.me(), 1, nil); guard id != 0 else { return nil }
        self.id = id; calls = c; _ = c.level(c.me(), id, 0); c.show(c.me(), [id] as CFArray)
    }
    // 程序退出、崩了，系统会替它拆，不用另外管
    deinit { calls.hide(calls.me(), [id] as CFArray); calls.drop(calls.me(), id) }

    /// 哪几块屏正在全屏，左右分屏也算。没用上这一层时不问，系统自己会藏。问一次约 0.3 毫秒，换桌面时才问
    static func full(_ all: [Display]) -> Set<String> {
        guard isAble || now != nil, let c = Calls.all, let l = c.desktops(c.me())?.takeRetainedValue() as? [[String: Any]] else { return [] }; return full(l, all.map(\.id))
    }
    /// 系统给的一块屏一份，写着现在的桌面是哪种，4 是全屏。“显示器各有各的空间”关着时只有一份，不写编号，全屏时别的屏也都黑着
    nonisolated static func full(_ l: [[String: Any]], _ ids: [String]) -> Set<String> {
        Set(l.filter { ($0["Current Space"] as? [String: Any])?["type"] as? Int == 4 }.flatMap { d in
            let id = d["Display Identifier"] as? String ?? ""; return ids.contains(id) ? [id] : Array(ids.prefix(l.count == 1 ? ids.count : 1))
        })
    }
}

/// 系统没公开的那几个函数，少一个就整组不用
private struct Calls: Sendable {
    typealias Me = @convention(c) @Sendable () -> Int32
    typealias Make = @convention(c) @Sendable (Int32, Int32, CFDictionary?) -> UInt64
    typealias Level = @convention(c) @Sendable (Int32, UInt64, Int32) -> Int32
    typealias Turn = @convention(c) @Sendable (Int32, CFArray) -> Void
    typealias Drop = @convention(c) @Sendable (Int32, UInt64) -> Void
    typealias Put = @convention(c) @Sendable (Int32, CFArray, CFArray) -> Void
    typealias Places = @convention(c) @Sendable (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    typealias Desktops = @convention(c) @Sendable (Int32) -> Unmanaged<CFArray>?
    let me: Me, make: Make, level: Level, show: Turn, hide: Turn, drop: Drop, put: Put, places: Places, desktops: Desktops

    static let all = Calls()
    private init?() {
        // -2 是 RTLD_DEFAULT：这些函数在 AppKit 早就带进来的库里，不用另外加载
        func find<T>(_ n: String) -> T? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), n).map { unsafeBitCast($0, to: T.self) } }
        guard let me: Me = find("CGSMainConnectionID"), let make: Make = find("CGSSpaceCreate"), let level: Level = find("CGSSpaceSetAbsoluteLevel"), let show: Turn = find("CGSShowSpaces"), let hide: Turn = find("CGSHideSpaces"),
              let drop: Drop = find("CGSSpaceDestroy"), let put: Put = find("CGSAddWindowsToSpaces"), let places: Places = find("CGSCopySpacesForWindows"), let desktops: Desktops = find("CGSCopyManagedDisplaySpaces") else { return nil }
        self.me = me; self.make = make; self.level = level; self.show = show; self.hide = hide; self.drop = drop; self.put = put; self.places = places; self.desktops = desktops
    }
}
