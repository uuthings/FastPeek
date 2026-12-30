// 做软件图标的两层：喜鹊的浅底版和深底版。换了原图就重跑：
//
//   swift -O design/tools/app-icon.swift 白底.png 黑底.png 透明底.png
//
// 三张是同一只鸟、同样大小。先把鸟抠出来，原大小、无损，存成 design/icon/ 里的两张；再缩小、压成
// App/Icon/AppIcon.icon/Assets/ 里给软件用的两层。只想改大小或者压得狠一点，不带参数跑，从那两张重做。
// 底色和怎么叠写在 AppIcon.icon/icon.json 里。编进软件是 Scripts/icon.sh。
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 原图里那块圆角底板在哪。白底图上量的，三张都一样
let tile = (x: 49, y: 55, side: 1154)
/// 黑底图的底色，和 icon.json 里深色的底一样
let night: Float = 16.7
/// 软件里最大画到 512 点、2 倍屏，底板正好是 824 像素，再大也用不上
let side = 824, quality = 0.85

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("../..").standardizedFileURL
func fail(_ why: String) -> Never { FileHandle.standardError.write(Data((why + "\n").utf8)); exit(1) }

/// 图里存的是几就读成几，不让系统换算颜色。gray 是三个颜色的平均：这只鸟本来就没有颜色
struct Raw {
    let width: Int, height: Int, gray: [Float], alpha: [Float]
    init(_ url: URL) {
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let im = CGImageSourceCreateImageAtIndex(s, 0, nil), let d = im.dataProvider?.data as Data? else { fail("读不了 \(url.path)") }
        let n = im.bitsPerPixel / 8, colors = n < 3 ? 1 : 3, w = im.width, row = im.bytesPerRow
        guard im.bitsPerComponent == 8 else { fail("只认 8 位的图：\(url.path)") }
        let hasAlpha = [.last, .premultipliedLast].contains(im.alphaInfo)
        var g = [Float](repeating: 0, count: w * im.height), a = [Float](repeating: 1, count: w * im.height)
        for y in 0..<im.height { for x in 0..<w {
            let i = y * row + x * n; var sum = 0; for c in 0..<colors { sum += Int(d[i + c]) }
            g[y * w + x] = Float(sum) / Float(colors); if hasAlpha { a[y * w + x] = Float(d[i + colors]) / 255 }
        } }
        width = w; height = im.height; gray = g; alpha = a
    }
}

func write(_ im: CGImage, _ to: URL, _ type: UTType, _ options: [CFString: Any] = [:]) {
    guard let d = CGImageDestinationCreateWithURL(to as CFURL, type.identifier as CFString, 1, nil) else { fail("写不了 \(to.path)") }
    CGImageDestinationAddImage(d, im, options as CFDictionary); guard CGImageDestinationFinalize(d) else { fail("写不了 \(to.path)") }
    let size = (try? to.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0; print("\(to.path.dropFirst(root.path.count + 1))  \(size / 1000) KB")
}

/// 从三张原图里抠出鸟，只留底板那一块
func cut(_ files: [URL]) {
    let white = Raw(files[0]), black = Raw(files[1]), clear = Raw(files[2]), w = white.width
    guard [black.width, clear.width] == [w, w], [black.height, clear.height] == [white.height, white.height] else { fail("三张图要一样大") }
    // 透明底那张：鸟身上是 0.99，外面散着 0.02 以下的渣
    let bird = clear.alpha.map { min(1, max(0, ($0 - 0.03) / 0.95)) }
    // 只看鸟附近这一圈，底板自己的投影不算
    let near = bird.indices.filter { bird[$0] > 0 }, xs = near.map { $0 % w }, ys = near.map { $0 / w }
    let box = (xs.min()! - 14)...(xs.max()! + 14), rows = (ys.min()! - 14)...(ys.max()! + 14)
    var worst: Float = 0
    for (name, isLight) in [("light", true), ("dark", false)] {
        var out = [UInt8](repeating: 0, count: tile.side * tile.side * 2)
        for y in 0..<tile.side { for x in 0..<tile.side {
            let sx = x + tile.x, sy = y + tile.y, i = sy * w + sx; guard box.contains(sx), rows.contains(sy) else { continue }
            var a = bird[i], c: Float = 0
            if isLight {
                // 白底图最白是 254。鸟外面比白深的是脚下的影子，也算进来；这样叠回白底，和原图一样
                let g = min(1, white.gray[i] / 254); if white.gray[i] < 252 { a = max(a, 1 - g) }
                if a > 0 { c = (g - (1 - a)) / a }
            } else if a > 0 { c = (black.gray[i] - (1 - a) * night) / a / 255 }
            let o = (y * tile.side + x) * 2, v = min(1, max(0, c)); out[o] = UInt8((v * 255).rounded()); out[o + 1] = UInt8((a * 255).rounded())
            if isLight { let back = Float(out[o]) * Float(out[o + 1]) / 255 + 255 - Float(out[o + 1]); worst = max(worst, abs(back - min(255, white.gray[i] * 255 / 254))) }
        } }
        let im = CGImage(width: tile.side, height: tile.side, bitsPerComponent: 8, bitsPerPixel: 16, bytesPerRow: tile.side * 2, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: CGDataProvider(data: Data(out) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        write(im, root.appendingPathComponent("design/icon/\(name).png"), .png)
    }
    print("浅的叠回白底，和原图最多差 \(worst.rounded()) 级（一共 255 级）")
}

/// 缩到软件里用的大小，压成 HEIC。编图标的工具会原样收进去，不再重压
func pack(_ name: String) {
    let r = Raw(root.appendingPathComponent("design/icon/\(name).png")), space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedLast.rawValue
    // 先乘好透明度再缩，边上才不带杂色
    let big = CGContext(data: nil, width: r.width, height: r.height, bitsPerComponent: 8, bytesPerRow: r.width * 4, space: space, bitmapInfo: info)!, p = big.data!.assumingMemoryBound(to: UInt8.self)
    for i in 0..<r.width * r.height { let a = r.alpha[i], v = UInt8((r.gray[i] * a).rounded()); p[i * 4] = v; p[i * 4 + 1] = v; p[i * 4 + 2] = v; p[i * 4 + 3] = UInt8((a * 255).rounded()) }
    let small = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)!; small.interpolationQuality = .high
    small.draw(big.makeImage()!, in: CGRect(x: 0, y: 0, width: side, height: side))
    write(small.makeImage()!, root.appendingPathComponent("App/Icon/AppIcon.icon/Assets/\(name).heic"), .heic, [kCGImageDestinationLossyCompressionQuality: quality])
}

let files = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard files.isEmpty || files.count == 3 else { fail("要么不带参数，要么给三张：白底、黑底、透明底") }
if !files.isEmpty { cut(files) }
pack("light"); pack("dark")
