import Metal
import CoreText
import UIKit

/// 字模：每个字只画一次，存进显存，之后不管怎么动都不用重画。
/// 一张贴图里四种格子：正文住小格，自己写的大字住中格，题目住大格，白页的题目住特大格
final class Atlas {
    /// cell：字格占贴图的几分之几；span：放到纸上有多大
    struct Slot { let u: Float; let v: Float; let page: Float; let cell: Float; let span: Float }
    static let side = 2048, pages = 12
    static let spans: [CGFloat] = [38, 57, 114, 300]

    let texture: MTLTexture
    private let scale: CGFloat
    private var slots: [GlyphKey: Slot] = [:]
    private var open: [Int: (page: Int, used: Int)] = [:]     // 每种格子正在用的那一页
    private var used = 0
    /// 等着送进显存的字。不能让 CPU 直接写正在用的贴图，所以排在下一帧前面由 GPU 自己拷
    private var wiped = false
    private var waiting: [(glyph: PlacedGlyph, scale: CGFloat, n: Int, at: MTLOrigin, page: Int)] = []
    /// 满了就清空重来；世代变了，调用方要重排
    private(set) var generation = 0

    init?(device: MTLDevice, scale: CGFloat) {
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .rg8Unorm                     // 一格字形，一格笔毛
        d.width = Self.side; d.height = Self.side
        d.arrayLength = Self.pages
        d.mipmapLevelCount = 5
        d.usage = .shaderRead
        d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        texture = t
        self.scale = scale
    }

    static func kind(_ size: CGFloat) -> Int { size <= 25 ? 0 : size <= 47 ? 1 : size <= 92 ? 2 : 3 }
    private func cell(_ kind: Int) -> Int { Int((Self.spans[kind] * scale).rounded()) }

    /// 给这种格子找一个空位；没有空页了返回 nil
    private func room(_ kind: Int) -> (page: Int, x: Int, y: Int)? {
        let n = cell(kind), row = Self.side / n
        var o = open[kind] ?? (0, .max)
        if o.used >= row * row {
            guard used < Self.pages - (kind == 0 ? 0 : 4) else { return nil }        // 总给正文留四页
            o = (used, 0); used += 1
        }
        open[kind] = (o.page, o.used + 1)
        return (o.page, o.used % row * n, o.used / row * n)
    }

    func slot(_ g: PlacedGlyph) -> Slot {
        if let s = slots[g.key] { return s }
        let want = Self.kind(g.key.size)
        // 大格子用完了，就画小一点住进小格子，总比没有好
        for kind in stride(from: want, through: 0, by: -1) {
            guard let at = room(kind) else { continue }
            let n = cell(kind), shrink = Self.spans[kind] / Self.spans[want]
            waiting.append((g, scale * shrink, n, MTLOrigin(x: at.x, y: at.y, z: 0), at.page))
            let s = Slot(u: Float(at.x) / Float(Self.side), v: Float(at.y) / Float(Self.side), page: Float(at.page),
                         cell: Float(n) / Float(Self.side), span: Float(CGFloat(n) / (scale * shrink)))
            slots[g.key] = s
            return s
        }
        slots = [:]; open = [:]; used = 0; waiting = []; generation += 1
        return slot(g)
    }

    /// 把字形的中心画在格子正中；转过身的顺时针转 90 度
    /// 毛笔字再算出笔毛的走向。写进 out，每个像素两格
    private static func raster(_ g: PlacedGlyph, _ n: Int, _ scale: CGFloat, _ out: UnsafeMutablePointer<UInt8>) {
        var data = [UInt8](repeating: 0, count: n * n)
        data.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.translateBy(x: CGFloat(n) / 2, y: CGFloat(n) / 2)
            if g.key.turned { ctx.rotate(by: -.pi / 2) }
            ctx.scaleBy(x: scale, y: scale)
            ctx.setFillColor(gray: 1, alpha: 1)
            var glyph = g.key.glyph, p = CGPoint(x: -g.mid.x, y: -g.mid.y)
            CTFontDrawGlyphs(g.font, &glyph, &p, 1, ctx)
            if g.key.thin > 0, let path = CTFontCreatePathForGlyph(g.font, glyph, nil) {
                ctx.translateBy(x: p.x, y: p.y); ctx.addPath(path)
                ctx.setStrokeColor(gray: 0, alpha: 1); ctx.setLineWidth(g.key.thin); ctx.setLineJoin(.round); ctx.strokePath()
            }
        }
        // 正文那么小的字只分浓淡，不露白，不用算；一开卷就有上千个
        if Multiverse.brush(g.key.font) > 0, !g.key.inked, g.key.size >= 30 { brush_hair(data, Int32(n), UInt32(g.key.glyph), out) }
        else { for i in 0..<n * n { out[i * 2] = data[i]; out[i * 2 + 1] = 128 } }
    }

    /// 新字送进显存，再算好各级缩小的样子。在画这一帧之前做
    func upload(_ cb: MTLCommandBuffer) {
        guard !waiting.isEmpty else { return }
        // 一口气来几百个字时分给几个核一起画，开卷不卡
        let jobs = waiting, starts = jobs.reduce(into: [0]) { $0.append($0.last! + $1.n * $1.n * 2) }
        guard let buf = texture.device.makeBuffer(length: starts.last!), let b = cb.makeBlitCommandEncoder() else { return }
        nonisolated(unsafe) let into = buf.contents().assumingMemoryBound(to: UInt8.self), work = jobs
        DispatchQueue.concurrentPerform(iterations: work.count) { i in autoreleasepool { Self.raster(work[i].glyph, work[i].n, work[i].scale, into + starts[i]) } }
        if !wiped, let zero = texture.device.makeBuffer(length: Self.side * Self.side * 2) {
            // 新贴图里原来是什么没有保证，先擦干净，缩小时旁边的格子才不会带进杂点
            wiped = true
            for i in 0..<Self.pages {
                b.copy(from: zero, sourceOffset: 0, sourceBytesPerRow: Self.side * 2, sourceBytesPerImage: Self.side * Self.side * 2,
                       sourceSize: MTLSize(width: Self.side, height: Self.side, depth: 1), to: texture, destinationSlice: i, destinationLevel: 0, destinationOrigin: MTLOrigin())
            }
        }
        for (i, w) in jobs.enumerated() {
            b.copy(from: buf, sourceOffset: starts[i], sourceBytesPerRow: w.n * 2, sourceBytesPerImage: w.n * w.n * 2, sourceSize: MTLSize(width: w.n, height: w.n, depth: 1),
                   to: texture, destinationSlice: w.page, destinationLevel: 0, destinationOrigin: w.at)
        }
        b.generateMipmaps(for: texture)
        b.endEncoding()
        waiting = []
    }
}
