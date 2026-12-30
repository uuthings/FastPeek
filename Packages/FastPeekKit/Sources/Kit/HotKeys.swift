import AppKit
import Carbon.HIToolbox
import Core

/// 全局快捷键：在哪个软件里按都有用。用系统自带的登记办法，不要辅助功能权限。
/// 常驻程序登记全部；设置页录新键时，用 isFree 先试一下能不能用。
public final class HotKeys {
    /// 按了哪个
    public var onPress: ((HotKey.Action) -> Void)?
    /// 登记不上的，多半是别的软件先占了
    public private(set) var refused: Set<HotKey.Action> = []
    private var refs: [EventHotKeyRef] = [], actions: [UInt32: HotKey.Action] = [:], handler: EventHandlerRef?
    private static let sign: OSType = 0x4650_4B59 // FPKY

    public init() {}

    /// 换成这一套。和现在的一样就什么都不做
    public func use(_ keys: [HotKey.Action: HotKey]) {
        refs.forEach { UnregisterEventHotKey($0) }; refs = []; actions = [:]; refused = []
        guard !keys.isEmpty else { return }
        listen()
        for (i, (action, key)) in keys.sorted(by: { $0.key.rawValue < $1.key.rawValue }).enumerated() {
            if let r = Self.register(key, UInt32(i + 1)) { refs.append(r); actions[UInt32(i + 1)] = action } else { refused.insert(action) }
        }
    }

    private func listen() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            guard let me, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == HotKeys.sign else { return OSStatus(eventNotHandledErr) }
            let n = id.id, address = Int(bitPattern: me)
            MainActor.assumeIsolated { let s = Unmanaged<HotKeys>.fromOpaque(UnsafeRawPointer(bitPattern: address)!).takeUnretainedValue(); if let a = s.actions[n] { s.onPress?(a) } }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    private static func register(_ k: HotKey, _ id: UInt32) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        return RegisterEventHotKey(UInt32(k.code), carbon(k.mods), EventHotKeyID(signature: sign, id: id), GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref) == noErr ? ref : nil
    }
    static func carbon(_ m: HotKey.Mods) -> UInt32 {
        UInt32((m.contains(.command) ? cmdKey : 0) | (m.contains(.option) ? optionKey : 0) | (m.contains(.control) ? controlKey : 0) | (m.contains(.shift) ? shiftKey : 0))
    }

    /// 这个键现在能不能用：系统自己留着的（切输入法、聚焦、截屏）和别的软件独占的都不行
    public static func isFree(_ k: HotKey) -> Bool {
        var list: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]], isTaken(k, all) { return false }
        guard let r = register(k, 9999) else { return false }
        UnregisterEventHotKey(r); return true
    }

    /// 系统的那张表里有没有它。F 键、方向键在表里还带着一位 fn，只比 ⌃⌥⇧⌘ 这四个
    static func isTaken(_ k: HotKey, _ all: [[String: Any]]) -> Bool {
        all.contains {
            ($0[kHISymbolicHotKeyEnabled as String] as? Bool) == true && ($0[kHISymbolicHotKeyCode as String] as? Int) == k.code
                && ($0[kHISymbolicHotKeyModifiers as String] as? Int).map { $0 & (cmdKey | optionKey | controlKey | shiftKey) } == Int(carbon(k.mods))
        }
    }

    /// 把一次按键变成快捷键。没按着 ⌃⌥⌘ 里的任何一个就不算：单个字母登记了，哪儿都打不了字
    public static func from(_ e: NSEvent) -> HotKey? {
        var m: HotKey.Mods = []; let f = e.modifierFlags
        if f.contains(.control) { m.insert(.control) }; if f.contains(.option) { m.insert(.option) }; if f.contains(.shift) { m.insert(.shift) }; if f.contains(.command) { m.insert(.command) }
        let name = keyName(Int(e.keyCode)) ?? e.charactersIgnoringModifiers?.uppercased() ?? ""
        let function = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19].contains(Int(e.keyCode))
        guard !name.isEmpty, function || !m.isDisjoint(with: [.control, .option, .command]) else { return nil }
        return HotKey(Int(e.keyCode), m, name)
    }
    /// 没有字的键怎么写
    static func keyName(_ code: Int) -> String? {
        let f: [Int: String] = [
            kVK_Space: HotKey.space, kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌤",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
            kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
        ]
        return f[code]
    }
    isolated deinit { refs.forEach { UnregisterEventHotKey($0) }; if let handler { RemoveEventHandler(handler) } }
}
