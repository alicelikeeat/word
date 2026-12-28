import CoreGraphics
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// 把一张照片做成一份材质：去掉光照不匀，拼成四边能接上的底，由明暗推出纤维的高低，再配看得清的字色。
/// 全在手机上算，照片不出门。
enum Maker {
    /// 四边各留多少像素用来接缝
    static let lap = 192

    struct Made {
        var base: CGImage, height: CGImage
        /// 照片的平均颜色
        var color: SIMD3<Float>
    }

    /// 从照片里裁出来的那一块（3:4），做成材质
    static func make(_ photo: CGImage, crop: CGRect? = nil) -> Made? {
        let W = Photos.width, H = Photos.height, w = W + lap, h = H + lap
        guard var px = draw(photo, crop ?? middle(photo), w, h) else { return nil }
        let n = w * h
        // 光照：很宽的一层明暗。留一成半，纸还像摊在桌上，不像一块塑料
        var lum = [Float](repeating: 0, count: n)
        var sum = SIMD3<Double>.zero
        for i in 0..<n {
            lum[i] = 0.2126 * px[i * 3] + 0.7152 * px[i * 3 + 1] + 0.0722 * px[i * 3 + 2]
            sum += SIMD3(Double(px[i * 3]), Double(px[i * 3 + 1]), Double(px[i * 3 + 2]))
        }
        let mean = SIMD3<Float>(sum / Double(n)), wide = blur(lum, w, h, 150), all = max(1, 0.2126 * mean.x + 0.7152 * mean.y + 0.0722 * mean.z)
        for i in 0..<n {
            let g = 1 + 0.85 * (all / max(4, wide[i]) - 1)
            for c in 0..<3 { px[i * 3 + c] *= g }
            lum[i] *= g
        }
        // 纤维：比六个像素更细的起伏
        let soft = blur(lum, w, h, 6)
        var fine = zip(lum, soft).map { $0 - $1 }
        var out = [Float](repeating: 0, count: W * H * 3)
        for c in 0..<3 {
            var one = [Float](repeating: 0, count: n)
            for i in 0..<n { one[i] = px[i * 3 + c] }
            let t = wrap(one, w, h, W, H, mean[c])
            for i in 0..<W * H { out[i * 3 + c] = t[i] }
        }
        fine = wrap(fine, w, h, W, H, 0)
        let sd = max(0.4, (fine.reduce(0) { $0 + $1 * $1 } / Float(fine.count)).squareRoot())
        var rgba = [UInt8](repeating: 255, count: W * H * 4), high = [UInt8](repeating: 128, count: W * H), total = SIMD3<Double>.zero
        for i in 0..<W * H {
            for c in 0..<3 {
                let v = min(255, max(0, out[i * 3 + c]))
                rgba[i * 4 + c] = UInt8(v + 0.5); total[c] += Double(v)
            }
            high[i] = UInt8(min(255, max(0, 128 + 42 * fine[i] / sd)))
        }
        guard let b = picture(&rgba, W, H, 4), let g = picture(&high, W, H, 1) else { return nil }
        return Made(base: b, height: g, color: SIMD3<Float>(total / Double(W * H)))
    }

    /// 照片中间最大的一块 3:4
    static func middle(_ i: CGImage) -> CGRect {
        let w = CGFloat(i.width), h = CGFloat(i.height), k = min(w / 3, h / 4)
        return CGRect(x: (w - k * 3) / 2, y: (h - k * 4) / 2, width: k * 3, height: k * 4)
    }

    private static func draw(_ i: CGImage, _ r: CGRect, _ w: Int, _ h: Int) -> [Float]? {
        guard r.width >= 8, r.height >= 8, let cut = i.cropping(to: r.integral), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var raw = [UInt8](repeating: 0, count: w * h * 4)
        let ok = raw.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            c.interpolationQuality = .high
            c.draw(cut, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        var out = [Float](repeating: 0, count: w * h * 3)
        for i in 0..<w * h { for c in 0..<3 { out[i * 3 + c] = Float(raw[i * 4 + c]) } }
        return out
    }

    private static func picture(_ p: inout [UInt8], _ w: Int, _ h: Int, _ px: Int) -> CGImage? {
        guard let space = CGColorSpace(name: px == 1 ? CGColorSpace.genericGrayGamma2_2 : CGColorSpace.sRGB) else { return nil }
        return p.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * px, space: space,
                      bitmapInfo: px == 1 ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
        }
    }

    /// 三遍方框模糊，差不多就是高斯；边上取镜像
    static func blur(_ a: [Float], _ w: Int, _ h: Int, _ r: Int) -> [Float] {
        var x = a, y = a
        func pass(_ s: UnsafeBufferPointer<Float>, _ d: UnsafeMutableBufferPointer<Float>, _ lines: Int, _ len: Int, _ line: Int, _ step: Int) {
            let k = 1 / Float(r * 2 + 1)
            nonisolated(unsafe) let s = s, d = d
            DispatchQueue.concurrentPerform(iterations: lines) { j in
                let o = j * line
                func at(_ i: Int) -> Float { let m = i < 0 ? -i - 1 : i >= len ? len * 2 - 1 - i : i; return s[o + min(len - 1, max(0, m)) * step] }
                var sum: Float = 0
                for i in -r...r { sum += at(i) }
                for i in 0..<len { d[o + i * step] = sum * k; sum += at(i + r + 1) - at(i - r) }
            }
        }
        for _ in 0..<3 {
            x.withUnsafeBufferPointer { s in y.withUnsafeMutableBufferPointer { d in pass(s, d, h, w, w, 1) } }
            y.withUnsafeBufferPointer { s in x.withUnsafeMutableBufferPointer { d in pass(s, d, w, h, 1, w) } }
        }
        return x
    }

    /// 右边多出来的一条叠到左边，下边多出来的叠到上边；叠的地方反差不变淡
    private static func wrap(_ a: [Float], _ w: Int, _ h: Int, _ W: Int, _ H: Int, _ mean: Float) -> [Float] {
        let L = w - W
        func mix(_ over: Float, _ under: Float, _ i: Int) -> Float {
            let t = (Float(i) + 0.5) / Float(L), u = t * t * (3 - 2 * t), k = (u * u + (1 - u) * (1 - u)).squareRoot()
            return mean + ((under - mean) * u + (over - mean) * (1 - u)) / k
        }
        var m = [Float](repeating: 0, count: W * h)
        for y in 0..<h { for x in 0..<W { m[y * W + x] = x < L ? mix(a[y * w + x + W], a[y * w + x], x) : a[y * w + x] } }
        var o = [Float](repeating: 0, count: W * H)
        for y in 0..<H { for x in 0..<W { o[y * W + x] = y < L ? mix(m[(y + H) * W + x], m[y * W + x], y) : m[y * W + x] } }
        return o
    }

    // MARK: 字色

    static func light(_ c: SIMD3<Float>) -> Float {
        func f(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(c.x) + 0.7152 * f(c.y) + 0.0722 * f(c.z)
    }
    static func contrast(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }

    /// 深底才配得上金和贝壳，浅底用墨
    static func crafts(_ c: SIMD3<Float>) -> [Material.Craft] { light(c / 255) < 0.179 ? [.gold, .shell] : [.ink, .press] }

    /// 从想要的颜色出发，往黑或往白走，直到读得清
    static func clear(_ want: SIMD3<Float>, on base: SIMD3<Float>, _ least: Float, depth: Float) -> SIMD3<Float> {
        let goal = SIMD3<Float>(repeating: light(base) < 0.179 ? 1 : 0)
        var t: Float = 0
        while t < 1, contrast(base + (want + (goal - want) * t - base) * depth, base) < least { t += 0.04 }
        return want + (goal - want) * min(1, t)
    }

    /// 正文的颜色：要像正常的墨一样读得清，又认得出是哪种材质。压深的时候按原来的色相压，不洗成灰的；提亮的时候留一点本来的颜色
    static func deep(_ want: SIMD3<Float>, on base: SIMD3<Float>, _ most: Float, depth: Float) -> SIMD3<Float> {
        let up = light(base) < 0.179, goal = up ? SIMD3<Float>(repeating: 0.42) + want / max(want.max(), 0.001) * 0.58 : .zero
        // 不深不浅的底给不出那么大的反差：有颜色的留住颜色，黑白灰的尽量给足
        let room = contrast(up ? .one : base * (1 - depth), base), least = min(most, room * (Skin.vivid(want) < 0.3 ? 0.95 : up ? 0.825 : 0.68))
        var t: Float = 0
        while t < 1, contrast(base + (want + (goal - want) * t - base) * depth, base) < least { t += 0.02 }
        // 蓝、黑写在半深的底上，提到头还不够亮：接着往白走，至少读得清
        return clear(want + (goal - want) * min(1, t), on: base, Skin.vivid(want) > 0.3 ? 3.2 : 4.6, depth: depth)
    }

    // MARK: 存成文件

    static func jpeg(_ i: CGImage, _ q: CGFloat) -> Data? {
        let d = NSMutableData()
        guard let o = CGImageDestinationCreateWithData(d, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(o, i, [kCGImageDestinationLossyCompressionQuality: q] as CFDictionary)
        return CGImageDestinationFinalize(o) ? d as Data : nil
    }

    /// 一份材质的说明。每个数都写明依据
    static func card(id: String, name: String, craft: Material.Craft, color c: SIMD3<Float>, source: String) -> [String: Any] {
        let b = c / 255, dark = light(b) < 0.179, depth: Float = 0.95
        func rgb(_ v: SIMD3<Float>) -> [Int] { (0..<3).map { Int((v[$0] * 255).rounded()) } }
        func fact(_ v: Any, _ how: String, _ note: String) -> [String: Any] { ["value": v, "evidence": how, "note": note] }
        func guess(_ v: Any, _ note: String) -> [String: Any] { fact(v, "estimated", note) }
        let gold = SIMD3<Float>(0.80, 0.68, 0.44), silver = SIMD3<Float>(0.80, 0.81, 0.82), ink = SIMD3<Float>(0.13, 0.12, 0.11), red = SIMD3<Float>(0.66, 0.18, 0.13)
        let text = craft == .gold ? gold : dark ? SIMD3<Float>(0.84, 0.82, 0.77) : ink, mine = craft == .gold ? silver : dark ? SIMD3<Float>(0.90, 0.88, 0.83) : ink
        let look: [String: Any] = [
            "base": fact(rgb(b), "computed", "照片的平均颜色"),
            "write_style": craft.key,
            "text": guess(rgb(clear(text, on: b, 7, depth: depth)), "按看得清配的"),
            "mine": guess(rgb(clear(mine, on: b, 7, depth: depth)), "按看得清配的"),
            "note": guess(rgb(clear(dark ? SIMD3<Float>(0.86, 0.46, 0.38) : red, on: b, 4.5, depth: depth)), "朱砂，按看得清配的"),
            "depth": guess(Double(depth), ""),
            "painting": guess(dark ? rgb(clear(text, on: b, 3, depth: 1) * 0.8) : [0, 0, 0], "画落在上面的颜色"),
            "painting_strength": guess(dark ? 0.7 : 1.0, "")
        ]
        let textures: [String: Any] = [
            "base": fact("base.jpg", "reconstructed", "照片去掉光照不匀，拼成四边能接上"),
            "height": fact("height.jpg", "estimated", "由照片明暗推出")
        ]
        let from: [String: Any] = ["name": source, "work": "玩家自己的照片", "license": "PRIVATE", "url": ""]
        return ["format": "word-material", "version": 1, "id": id, "name": name, "textures": textures, "look": look, "source": from]
    }
}

extension Material.Craft {
    var key: String { switch self { case .ink, .silk: "ink"; case .gold: "gold"; case .shell: "shell"; case .press: "press" } }
}

/// 一个 `.wordmaterial` 文件：material.json 原样，再加一项 files，把两张图用 base64 装在里面。
/// 一个文件就是一份，哪种语言都读得出来，也没有地方藏程序。
enum Parcel {
    static let limit = 40 << 20
    enum Trouble: LocalizedError {
        case big, notMaterial, picture, license, full
        var errorDescription: String? {
            switch self {
            case .big: "这个文件太大了"
            case .notMaterial: "这不是一份材质"
            case .picture: "材质里的图打不开"
            case .license: "这份材质没写清楚能不能用"
            case .full: "自己的材质最多放 \(Library.most) 份，先删掉几份"
            }
        }
    }

    static func pack(_ folder: URL) throws -> Data {
        guard var j = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appending(path: "material.json"))) as? [String: Any] else { throw Trouble.notMaterial }
        j["files"] = ["base.jpg": try Data(contentsOf: folder.appending(path: "base.jpg")).base64EncodedString(),
                      "height.jpg": try Data(contentsOf: folder.appending(path: "height.jpg")).base64EncodedString()]
        return try JSONSerialization.data(withJSONObject: j, options: [.sortedKeys])
    }

    /// 打开别人给的一份：只认这几项，图重新画一遍再存，原来文件里别的东西都不要
    static func open(_ d: Data) throws -> (card: [String: Any], base: CGImage, height: CGImage) {
        guard d.count <= limit else { throw Trouble.big }
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], j["format"] as? String == "word-material",
              let look = j["look"] as? [String: Any], let files = j["files"] as? [String: String] else { throw Trouble.notMaterial }
        guard let license = (j["source"] as? [String: Any])?["license"] as? String, !license.isEmpty else { throw Trouble.license }
        func image(_ k: String) throws -> CGImage {
            guard let b = files[k].flatMap({ Data(base64Encoded: $0) }), let i = try? Maker.read(b) else { throw Trouble.picture }
            return i
        }
        var base = try image("base.jpg"), height = try image("height.jpg")
        if base.width != Photos.width || base.height != Photos.height || height.width != Photos.width || height.height != Photos.height {
            // 尺寸不对，当成一张照片重新做
            guard let m = Maker.make(base) else { throw Trouble.picture }
            base = m.base; height = m.height
        }
        var card: [String: Any] = ["format": "word-material", "version": 1, "look": look.filter { ["base", "write_style", "text", "mine", "note", "depth", "painting", "painting_strength", "wear"].contains($0.key) }]
        card["name"] = String((j["name"] as? String ?? "没有名字").filter { !$0.isNewline }.prefix(8))
        if let t = j["textures"] as? [String: Any] { card["textures"] = t.filter { ["base", "height"].contains($0.key) } }
        if let s = j["source"] as? [String: Any] { card["source"] = s.compactMapValues { $0 as? String }.mapValues { String($0.prefix(200)) } }
        return (card, base, height)
    }
}

extension Maker {
    /// 读一张图：先看尺寸再解开，太大的缩着读，方向摆正
    static func read(_ d: Data) throws -> CGImage {
        guard let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w >= 64, h >= 64, w * h < 220_000_000,
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                 kCGImageSourceThumbnailMaxPixelSize: min(4096, max(w, h))] as CFDictionary) else { throw Parcel.Trouble.picture }
        return i
    }
}
