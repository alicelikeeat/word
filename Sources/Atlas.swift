import Metal
import CoreText
import UIKit

/// 字模：每个字只画一次，存进显存，之后不管怎么动都不用重画
final class Atlas {
    struct Slot { let u: Float; let v: Float; let page: Float }
    static let side = 2048, pages = 8
    static let cellPt: CGFloat = 38, padX: CGFloat = 7, base: CGFloat = 28

    let texture: MTLTexture
    let cell: Int
    private let perRow: Int
    private let scale: CGFloat
    private var slots: [GlyphKey: Slot] = [:]
    private var next = 0
    private(set) var dirty = false
    /// 满了就清空重来；世代变了，调用方要重排
    private(set) var generation = 0

    init?(device: MTLDevice, scale: CGFloat) {
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .r8Unorm
        d.width = Self.side; d.height = Self.side
        d.arrayLength = Self.pages
        d.mipmapLevelCount = 5
        d.usage = .shaderRead
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        texture = t
        self.scale = scale
        cell = Int((Self.cellPt * scale).rounded())
        perRow = Self.side / cell
    }

    func slot(_ g: PlacedGlyph) -> Slot {
        if let s = slots[g.key] { return s }
        let cap = perRow * perRow * Self.pages
        if next >= cap { slots = [:]; next = 0; generation += 1 }
        let page = next / (perRow * perRow), r = next % (perRow * perRow)
        let px = (r % perRow) * cell, py = (r / perRow) * cell
        next += 1
        var data = [UInt8](repeating: 0, count: cell * cell)
        data.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: cell, height: cell, bitsPerComponent: 8, bytesPerRow: cell,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.scaleBy(x: scale, y: scale)
            ctx.setFillColor(gray: 1, alpha: 1)
            var glyph = g.key.glyph
            var p = CGPoint(x: Self.padX, y: Self.cellPt - Self.base)
            CTFontDrawGlyphs(g.font, &glyph, &p, 1, ctx)
        }
        texture.replace(region: MTLRegionMake2D(px, py, cell, cell), mipmapLevel: 0, slice: page,
                        withBytes: data, bytesPerRow: cell, bytesPerImage: cell * cell)
        dirty = true
        let s = Slot(u: Float(px) / Float(Self.side), v: Float(py) / Float(Self.side), page: Float(page))
        slots[g.key] = s
        return s
    }

    func updateMips(_ cb: MTLCommandBuffer) {
        guard dirty, let b = cb.makeBlitCommandEncoder() else { return }
        b.generateMipmaps(for: texture)
        b.endEncoding()
        dirty = false
    }
}
