import AppKit
import Carbon.HIToolbox
import Core
import Testing
@testable import Kit

@Suite(.serialized) struct 快捷键 {
    /// 谁都不会用的一组，测试时登记几毫秒就放掉
    let rare = HotKey(kVK_F19, [.control, .option, .shift, .command], "F19")
    func press(_ code: Int, _ flags: NSEvent.ModifierFlags, _ text: String) -> NSEvent { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(code))! }

    @Test func 占着的时候别人用不了_放掉就能用() {
        _ = NSApplication.shared; #expect(HotKeys.isFree(rare)); let h = HotKeys(); h.use([.panel: rare]); #expect(h.refused.isEmpty && !HotKeys.isFree(rare)); h.use([:]); #expect(HotKeys.isFree(rare))
    }
    /// F 键、方向键在系统的表里还带着一位 fn
    @Test func 系统留着的F键也认得() {
        func entry(_ on: Bool) -> [[String: Any]] { [[kHISymbolicHotKeyEnabled as String: on, kHISymbolicHotKeyCode as String: kVK_F5, kHISymbolicHotKeyModifiers as String: cmdKey | 0x20000]] }
        #expect(HotKeys.isTaken(HotKey(kVK_F5, .command, "F5"), entry(true)) && !HotKeys.isTaken(HotKey(kVK_F5, .command, "F5"), entry(false)) && !HotKeys.isTaken(HotKey(kVK_F5, [.command, .shift], "F5"), entry(true)))
    }
    @Test func 两个动作抢一个键只登记一个() { _ = NSApplication.shared; let h = HotKeys(); h.use([.panel: rare, .procs: rare]); #expect(h.refused.count == 1); h.use([:]) }
    @Test func 录键() {
        #expect(HotKeys.from(press(kVK_ANSI_P, [.option, .command], "p"))?.signs == ["⌥", "⌘", "P"]); #expect(HotKeys.from(press(kVK_Space, .option, " "))?.signs == ["⌥", "Space"])
        #expect(HotKeys.from(press(kVK_ANSI_P, [], "p")) == nil && HotKeys.from(press(kVK_ANSI_P, .shift, "P")) == nil); #expect(HotKeys.from(press(kVK_F5, [], ""))?.name == "F5")
    }
}
