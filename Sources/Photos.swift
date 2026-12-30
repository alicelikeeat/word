import Metal
import CoreGraphics
import ImageIO

/// 实物的照片送进显存：每种材质一张（颜色加纤维的高低），再加两幅画
enum Photos {
    static let width = 1536, height = 2048

    /// 都在内存里备齐，再由 GPU 按顺序拷进纹理、做缩小版。
    /// 从几个线程直接写同一张纹理，偶尔会有一段没写到，纸上就露出一格格的白块。
    static func materials(_ device: MTLDevice, _ queue: MTLCommandQueue, _ all: [Material] = Multiverse.materials) -> MTLTexture? {
        let one = width * height * 4
        guard !all.isEmpty, let buf = device.makeBuffer(length: one * all.count, options: .storageModeShared) else { return nil }
        let base = UnsafeMutableRawBufferPointer(start: buf.contents(), count: buf.length)
        DispatchQueue.concurrentPerform(iterations: all.count) { i in
            fill(all[i].folder, UnsafeMutableRawBufferPointer(rebasing: base[i * one..<(i + 1) * one]))
        }
        return texture(device, queue, buf, .rgba8Unorm, 4, width, height, all.count)
    }

    /// 前三个数是照片的颜色，第四个是纤维的高低
    static func fill(_ f: URL, _ out: UnsafeMutableRawBufferPointer) {
        guard let c = pixels(f.appending(path: "base.jpg"), width, height, gray: false), let h = pixels(f.appending(path: "height.jpg"), width, height, gray: true) else { return }
        c.withUnsafeBytes { out.copyMemory(from: $0) }
        h.withUnsafeBytes { h in for i in 0..<width * height { out[i * 4 + 3] = h[i] } }
    }

    static func painting(_ name: String, _ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
        let u = Library.folder.appending(path: name)
        guard let i = image(u), let p = pixels(u, i.width, i.height, gray: true), let buf = device.makeBuffer(bytes: p, length: p.count) else { return nil }
        return texture(device, queue, buf, .r8Unorm, 1, i.width, i.height, 1)
    }

    /// 带颜色的一张图（绳、册页头一开的画），透明的地方已经乘好
    static func colour(_ u: URL, _ most: Int, _ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
        thumb(u, most).flatMap { i in draw(i.width, i.height, device, queue) { $0.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) } }
    }
    /// 花笺的两幅画并排放在一张 1400 宽、1080 高的图里，浓淡先乘好。左边那幅占 760，右边从 780 起
    static func prints(_ all: [Material.Sheets.Motif], _ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
        draw(1400, 1080, device, queue) { c in
            for (n, m) in all.prefix(2).enumerated() { if let i = thumb(m.file, 2048) { c.setAlpha(CGFloat(m.opacity)); c.draw(i, in: CGRect(x: n == 0 ? 0 : 780, y: 1080 - m.size.height, width: m.size.width, height: m.size.height)) } }
        }
    }
    private static func thumb(_ u: URL, _ most: Int) -> CGImage? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil),
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: most] as CFDictionary) else { return nil }
        return i
    }
    private static func draw(_ w: Int, _ h: Int, _ device: MTLDevice, _ queue: MTLCommandQueue, _ go: (CGContext) -> Void) -> MTLTexture? {
        var p = [UInt8](repeating: 0, count: w * h * 4)
        guard p.withUnsafeMutableBytes({ raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            go(c); return true
        }), let buf = device.makeBuffer(bytes: p, length: p.count) else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead; d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d), let cb = queue.makeCommandBuffer(), let b = cb.makeBlitCommandEncoder() else { return nil }
        b.copy(from: buf, sourceOffset: 0, sourceBytesPerRow: w * 4, sourceBytesPerImage: w * h * 4, sourceSize: MTLSize(width: w, height: h, depth: 1), to: t, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        b.generateMipmaps(for: t); b.endEncoding(); cb.commit()
        return t
    }

    private static func texture(_ device: MTLDevice, _ queue: MTLCommandQueue, _ buf: MTLBuffer, _ f: MTLPixelFormat, _ px: Int, _ w: Int, _ h: Int, _ n: Int) -> MTLTexture? {
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray; d.pixelFormat = f
        d.width = w; d.height = h; d.arrayLength = n; d.mipmapLevelCount = 8
        d.usage = .shaderRead; d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d), let cb = queue.makeCommandBuffer(), let b = cb.makeBlitCommandEncoder() else { return nil }
        for i in 0..<n {
            b.copy(from: buf, sourceOffset: i * w * h * px, sourceBytesPerRow: w * px, sourceBytesPerImage: w * h * px,
                   sourceSize: MTLSize(width: w, height: h, depth: 1),
                   to: t, destinationSlice: i, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        }
        b.generateMipmaps(for: t)
        b.endEncoding(); cb.commit()
        return t
    }

    static func image(_ u: URL) -> CGImage? {
        CGImageSourceCreateWithURL(u as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    /// 原样取出像素，不做颜色换算
    static func pixels(_ u: URL, _ w: Int, _ h: Int, gray: Bool) -> [UInt8]? {
        guard let i = image(u), i.width == w, i.height == h else { return nil }
        let px = gray ? 1 : 4
        var out = [UInt8](repeating: 0, count: w * h * px)
        let ok = out.withUnsafeMutableBytes { raw -> Bool in
            guard let space = i.colorSpace,
                  let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * px, space: space,
                                      bitmapInfo: gray ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? out : nil
    }
}
