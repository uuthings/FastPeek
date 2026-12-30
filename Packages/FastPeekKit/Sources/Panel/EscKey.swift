import AppKit
import Carbon.HIToolbox

/// 面板开着时收 Esc 这一个键。面板不拿键盘，正在打字的窗口不受影响，所以普通的按键事件到不了这里；
/// 系统的全局快捷键不要权限，松手（释放这个对象）就还回去。
final class EscKey {
    private static let id = EventHotKeyID(signature: 0x4650_4553, id: 1)        // FPES
    private static var run: (() -> Void)?, handler: EventHandlerRef?
    nonisolated(unsafe) private var key: EventHotKeyRef?

    init(_ run: @escaping () -> Void) {
        Self.run = run
        if Self.handler == nil {
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                return MainActor.assumeIsolated {
                    // 别的快捷键也走这里，不是自己的就让给下一个
                    guard id.signature == EscKey.id.signature else { return OSStatus(eventNotHandledErr) }
                    EscKey.run?(); return noErr
                }
            }, 1, &kind, nil, &Self.handler)
        }
        RegisterEventHotKey(UInt32(kVK_Escape), 0, Self.id, GetEventDispatcherTarget(), 0, &key)
    }
    deinit { if let key { UnregisterEventHotKey(key) } }
}
