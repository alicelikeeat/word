import UIKit
import ImageIO

/// 书封的颜色：夜光那片光只借它的色相，深浅浓淡是定好的
@MainActor enum Cover {
    private static var known: [URL: Float] = [:]
    /// 没有书封、书封是黑白的，用小样里那种蓝灰
    static let plain: Float = 245
    static func hue(_ u: URL?) -> Float {
        guard let u else { return plain }
        if let h = known[u] { return h }
        let h = read(u) ?? plain; known[u] = h; return h
    }
    /// 缩到 48 点见方，把有颜色的点按色相分成三十六份，取连着最大的一块
    private static func read(_ u: URL) -> Float? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil),
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 96, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        let n = 48; var px = [UInt8](repeating: 0, count: n * n * 4)
        guard px.withUnsafeMutableBytes({ raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.draw(i, in: CGRect(x: 0, y: 0, width: n, height: n)); return true
        }) else { return nil }
        return Hue.main((0..<n * n).map { SIMD3(Float(px[$0 * 4]), Float(px[$0 * 4 + 1]), Float(px[$0 * 4 + 2])) / 255 })
    }
}
