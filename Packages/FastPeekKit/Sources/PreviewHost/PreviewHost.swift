import AppKit
import Core
import Fixture
import Kit
import Metal
import QuartzCore

/// 预览：用示例数据画一块界面，存成图片，或者开个窗口看。存图不开窗口、不抢焦点，几个会话能同时跑。
/// 要开窗口得写明 --window，免得少写一个 --shot，窗口就跳到正在用电脑的人眼前。
///
///     preview-kit --shot out.png --show dial --st busy --theme dark
///
/// --show 画哪一块；--st idle|busy；--theme light|dark；--scale 几倍，默认 2；--lang en 看英文（在仓库根目录跑）；--clear 不铺底色，好叠到别的图上；--window 开个窗口，数会动。
public struct Preview {
    public let show: String, fixture: Fixture, ink: Ink, feed: Feed
    private let options: [String: String]
    /// 别的开关，例如 --view cpu
    public subscript(_ k: String) -> String? { options[k] }

    public static func run(_ make: @escaping (Preview) -> Box) {
        var o: [String: String] = [:], key: String?
        for a in CommandLine.arguments.dropFirst() { if a.hasPrefix("--") { key = String(a.dropFirst(2)); o[key!] = "" } else if let k = key { o[k] = a; key = nil } }
        let fixture = Fixture(rawValue: o["st"] ?? "idle") ?? .idle, dark = o["theme"] == "dark"
        Tongue.use(o["lang"] == "en" ? .en : .zh, in: Bundle(path: "App/Shared") ?? .main)
        AppIcon.stand["Final Cut Pro"] = clapper
        let app = NSApplication.shared; app.setActivationPolicy(.accessory); app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let p = Preview(show: o["show"] ?? "", fixture: fixture, ink: dark ? .dark : .light, feed: fixture.feed(), options: o)
        if let path = o["shot"] {
            Motion.forcedOff = true; let k = CGFloat(Double(o["scale"] ?? "2") ?? 2); Box.forcedScale = k
            let b = make(p); b.refresh(p.feed); write(image(b, k, p["clear"] == nil ? p.ink.paper : nil), to: path); exit(0)
        }
        guard o["window"] != nil else { print("存图写 --shot 图.png，开窗口写 --window"); exit(2) }
        let b = make(p); b.refresh(p.feed); let w = NSWindow(contentRect: CGRect(origin: .zero, size: b.frame.size), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = p.show; w.backgroundColor = NSColor(cgColor: p.ink.paper); w.contentView = b; w.initialFirstResponder = b; w.center(); w.isReleasedWhenClosed = false; w.orderFrontRegardless()
        p.feed.on(.tick, b) { [unowned b] in b.refresh(p.feed) }
        let t = Timer(timeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { p.feed.push(p.feed.now) } }; RunLoop.main.add(t, forMode: .common); app.run()
    }

    /// 把一块界面画成图。放进一个从不显示的窗口里，系统才会把图层接好；不抢焦点，屏幕上也看不见
    public static func image(_ b: NSView, _ k: CGFloat, _ paper: CGColor?) -> CGImage {
        let w = Int((b.frame.width * k).rounded()), h = Int((b.frame.height * k).rounded())
        let window = b.window ?? { let w = NSWindow(contentRect: CGRect(origin: .zero, size: b.frame.size), styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = b; return w }()
        b.layoutSubtreeIfNeeded(); window.displayIfNeeded(); let root = b.layer!; settle(root); CATransaction.flush()
        return draw(root, w, h, k, paper)
    }
    /// 和真窗口走同一条路画（系统合成窗口用的那个），影子、只圆两个角的、渐变都和屏幕上一样。画完把图层放回原处
    private static func draw(_ root: CALayer, _ w: Int, _ h: Int, _ k: CGFloat, _ paper: CGColor?) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false); d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        let t = device.makeTexture(descriptor: d)!, r = CARenderer(mtlTexture: t, options: [kCARendererColorSpace: space, kCARendererMetalCommandQueue: queue])
        let host = CALayer(), up = root.superlayer, at = up?.sublayers?.firstIndex(of: root), old = (root.position, root.anchorPoint, root.transform)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        host.frame = CGRect(x: 0, y: 0, width: w, height: h); host.backgroundColor = paper
        root.anchorPoint = .zero; root.position = .zero; root.transform = CATransform3DMakeScale(k, k, 1); host.addSublayer(root); CATransaction.commit()
        r.layer = host; r.bounds = host.frame; CATransaction.flush()
        r.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil); r.addUpdate(r.bounds); r.render(); r.endFrame(); let b = queue.makeCommandBuffer()!; b.commit(); b.waitUntilCompleted()
        CATransaction.begin(); CATransaction.setDisableActions(true); r.layer = nil; root.removeFromSuperlayer(); (root.anchorPoint, root.transform) = (old.1, old.2); root.position = old.0; if let up { up.insertSublayer(root, at: UInt32(at ?? 0)) }; CATransaction.commit()
        // 它从左下角算起，一行行倒着取
        var px = [UInt8](repeating: 0, count: w * h * 4); px.withUnsafeMutableBytes { p in for y in 0..<h { t.getBytes(p.baseAddress! + (h - 1 - y) * w * 4, bytesPerRow: w * 4, from: MTLRegionMake2D(0, y, w, 1), mipmapLevel: 0) } }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
    private static let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!
    private static func settle(_ l: CALayer) { l.layoutIfNeeded(); l.displayIfNeeded(); l.sublayers?.forEach(settle) }
    public static func write(_ i: CGImage, to path: String) { try! NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path)) }

    /// 没装 Final Cut Pro，用定稿里画的那个场记板
    private static let clapper: CGImage = {
        let c = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: 40); c.scaleBy(x: 40.0 / 48, y: -40.0 / 48); let pale = Ink.hex(0xC9CED4), deep = Ink.hex(0x25282D)
        c.addPath(CGPath(roundedRect: CGRect(x: 5, y: 5, width: 38, height: 38), cornerWidth: 9, cornerHeight: 9, transform: nil)); c.setFillColor(deep); c.fillPath()
        c.addPath(CGPath(roundedRect: CGRect(x: 5, y: 5, width: 38, height: 38), cornerWidth: 9, cornerHeight: 9, transform: nil)); c.setStrokeColor(Ink.hex(0xFFFFFF, 0.28)); c.setLineWidth(1.2); c.strokePath()
        c.setFillColor(pale); c.addPath(SVGPath.parse("M13 22h22v11a2 2 0 0 1-2 2H15a2 2 0 0 1-2-2z")); c.fillPath(); c.addPath(SVGPath.parse("m12.6 17.8 21-5 1 4-21 5z")); c.fillPath()
        c.setStrokeColor(deep); c.setLineWidth(2.2); c.addPath(SVGPath.parse("m17 16.8 2.6 3.5M23 15.3l2.6 3.5M29 13.9l2.6 3.5")); c.strokePath(); return c.makeImage()!
    }()
}
