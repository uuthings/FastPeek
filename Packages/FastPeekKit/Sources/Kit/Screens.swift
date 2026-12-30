import AppKit

extension NSScreen {
    /// 这块屏的编号，拔了再插、重启以后都不变。每块屏停在哪、多大都照它记
    public var id: String {
        let n = (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        return CGDisplayCreateUUIDFromDisplayID(n).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } ?? "\(n)"
    }
}
