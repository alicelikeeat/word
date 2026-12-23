import Metal
import CoreText
import UIKit

/// 字模：每个字只画一次，存进显存，之后不管怎么动都不用重画
final class Atlas {
    struct Slot { let u: Float; let v: Float; let page: Float; let big: Float }
    private struct Key: Hashable { let glyph: GlyphKey; let gem: Bool }
    static let side = 2048, pages = 6, bigPages = 2
    static let cellPt: CGFloat = 38, padX: CGFloat = 7, base: CGFloat = 28

    let texture: MTLTexture
    /// 题目的大字：红是笔画，绿是离边多远（凿石头用），蓝和透明度是镶在上面的钻
    let bigTexture: MTLTexture
    let cell: Int
    private let perRow: Int
    private let scale: CGFloat
    private var slots: [Key: Slot] = [:]
    private var next = 0, nextBig = 0
    /// 等着送进显存的字。不能让 CPU 直接写正在用的贴图，所以排在下一帧前面由 GPU 自己拷
    private var wiped = false
    private var waiting: [(bytes: [UInt8], at: MTLOrigin, page: Int, big: Bool)] = []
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
        d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        d.pixelFormat = .rgba8Unorm
        d.arrayLength = Self.bigPages
        guard let b = device.makeTexture(descriptor: d) else { return nil }
        texture = t; bigTexture = b
        self.scale = scale
        cell = Int((Self.cellPt * scale).rounded())
        perRow = Self.side / cell
    }

    /// 太大的字住大格子
    static func isBig(_ size: CGFloat) -> Bool { size > 24 }

    func slot(_ g: PlacedGlyph, gem: Bool = false) -> Slot {
        let big = Self.isBig(g.key.size), key = Key(glyph: g.key, gem: gem && big)
        if let s = slots[key] { return s }
        let n = big ? cell * 2 : cell, row = big ? Self.side / n : perRow
        let cap = row * row * (big ? Self.bigPages : Self.pages)
        if (big ? nextBig : next) >= cap { slots = [:]; next = 0; nextBig = 0; generation += 1 }
        let at = big ? nextBig : next
        if big { nextBig += 1 } else { next += 1 }
        let page = at / (row * row), r = at % (row * row), px = (r % row) * n, py = (r / row) * n
        let bytes = big ? Chisel.carve(raster(g, n * 2, scale * 2, 2), side: n, gem: key.gem ? UInt64(g.key.glyph) + 11 : nil) : raster(g, n, scale, 1)
        waiting.append((bytes, MTLOrigin(x: px, y: py, z: 0), page, big))
        let s = Slot(u: Float(px) / Float(Self.side), v: Float(py) / Float(Self.side), page: Float(page), big: big ? 2 : 1)
        slots[key] = s
        return s
    }

    private func raster(_ g: PlacedGlyph, _ n: Int, _ scale: CGFloat, _ f: CGFloat) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: n * n)
        data.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.scaleBy(x: scale, y: scale)
            ctx.setFillColor(gray: 1, alpha: 1)
            var glyph = g.key.glyph
            var p = CGPoint(x: Self.padX * f, y: (Self.cellPt - Self.base) * f)
            CTFontDrawGlyphs(g.font, &glyph, &p, 1, ctx)
        }
        return data
    }

    /// 新字送进显存，再算好各级缩小的样子。在画这一帧之前做
    func upload(_ cb: MTLCommandBuffer) {
        guard !waiting.isEmpty else { return }
        let all = waiting.flatMap(\.bytes)
        guard let buf = texture.device.makeBuffer(bytes: all, length: all.count), let b = cb.makeBlitCommandEncoder() else { return }
        if !wiped, let zero = texture.device.makeBuffer(length: Self.side * Self.side * 4) {
            // 新贴图里原来是什么没有保证，先擦干净，缩小时旁边的格子才不会带进杂点
            wiped = true
            for (t, n, px) in [(texture, Self.pages, 1), (bigTexture, Self.bigPages, 4)] { for i in 0..<n {
                b.copy(from: zero, sourceOffset: 0, sourceBytesPerRow: Self.side * px, sourceBytesPerImage: Self.side * Self.side * px,
                       sourceSize: MTLSize(width: Self.side, height: Self.side, depth: 1), to: t, destinationSlice: i, destinationLevel: 0, destinationOrigin: MTLOrigin())
            } }
        }
        var at = 0
        for w in waiting {
            let n = w.big ? cell * 2 : cell, row = w.big ? n * 4 : n
            b.copy(from: buf, sourceOffset: at, sourceBytesPerRow: row, sourceBytesPerImage: row * n, sourceSize: MTLSize(width: n, height: n, depth: 1),
                   to: w.big ? bigTexture : texture, destinationSlice: w.page, destinationLevel: 0, destinationOrigin: w.at)
            at += w.bytes.count
        }
        if waiting.contains(where: { !$0.big }) { b.generateMipmaps(for: texture) }
        if waiting.contains(where: \.big) { b.generateMipmaps(for: bigTexture) }
        b.endEncoding()
        waiting = []
    }
}

/// 题目的大字怎么凿、怎么镶。只在第一次遇到这个字时算一次
enum Chisel {
    /// 每一点离笔画外面最近有多远（两遍一维的抛物线包络）
    static func depth(_ ink: (Int) -> Bool, _ n: Int) -> [Float] {
        let far: Float = 1e6, edge: Float = 1e9
        var f = (0..<n * n).map { ink($0) ? far : 0 }
        var v = [Int](repeating: 0, count: n), z = [Float](repeating: 0, count: n + 1), line = [Float](repeating: 0, count: n)
        func pass(_ start: Int, _ step: Int) {
            for i in 0..<n { line[i] = f[start + i * step] }
            var k = 0; v[0] = 0; z[0] = -edge; z[1] = edge
            for q in 1..<n {
                var s: Float
                repeat {
                    let p = v[k]
                    s = ((line[q] + Float(q * q)) - (line[p] + Float(p * p))) / Float(2 * q - 2 * p)
                    if s <= z[k], k > 0 { k -= 1 } else { break }
                } while true
                if s > z[k] { k += 1 }
                v[k] = q; z[k] = s; z[k + 1] = edge
            }
            k = 0
            for q in 0..<n {
                while z[k + 1] < Float(q) { k += 1 }
                let d = Float(q - v[k]); f[start + q * step] = d * d + line[v[k]]
            }
        }
        for x in 0..<n { pass(x, n) }
        for y in 0..<n { pass(y * n, 1) }
        return f.map { min($0, 1e6).squareRoot() }
    }

    /// 两倍大的灰度图 → 一格大字
    static func carve(_ a: [UInt8], side n: Int, gem: UInt64?) -> [UInt8] {
        let w = n * 2, d2 = depth({ a[$0] > 127 }, w)
        var cov = [Float](repeating: 0, count: n * n), deep = cov, out = [UInt8](repeating: 0, count: n * n * 4)
        for y in 0..<n { for x in 0..<n {
            let i = y * 2 * w + x * 2
            cov[y * n + x] = (Float(a[i]) + Float(a[i + 1]) + Float(a[i + w]) + Float(a[i + w + 1])) / 1020
            deep[y * n + x] = (d2[i] + d2[i + 1] + d2[i + w] + d2[i + w + 1]) / 8
        } }
        for _ in 0..<2 {                                       // 抹平锯齿，斜面才光
            let s = deep
            for y in 1..<n - 1 { for x in 1..<n - 1 {
                var t: Float = 0
                for j in -1...1 { for i in -1...1 { t += s[(y + j) * n + x + i] } }
                deep[y * n + x] = t / 9
            } }
        }
        for i in 0..<n * n { out[i * 4] = UInt8(cov[i] * 255); out[i * 4 + 1] = UInt8(min(1, deep[i] / 12) * 255) }
        if let gem { set(&out, cov, n, seed: gem) }
        return out
    }

    /// 沿着笔画密镶碎钻：先挑笔画最宽的地方放，挤得下就放
    private static func set(_ out: inout [UInt8], _ cov: [Float], _ n: Int, seed: UInt64) {
        var state = seed &* 0x9E3779B97F4A7C15
        func rnd() -> Float { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return Float(state >> 40) / Float(1 << 24) }
        let e = depth({ cov[$0] > 0.5 }, n)
        let spots = (0..<n * n).filter { e[$0] > 2.4 }.map { ($0, e[$0] + rnd() * 2.2) }.sorted { $0.1 > $1.1 }
        var taken = [Bool](repeating: false, count: n * n)
        for (i, _) in spots where !taken[i] {
            let cx = i % n, cy = i / n, r = min(e[i] + 0.4, 6.8) * (0.86 + 0.14 * rnd())
            guard r >= 2.4 else { continue }
            let q = Int(r + 1)
            guard cx > q, cy > q, cx < n - q - 1, cy < n - q - 1 else { continue }
            var all = 0, hit = 0
            for y in cy - q...cy + q { for x in cx - q...cx + q where hypotf(Float(x - cx), Float(y - cy)) <= r { all += 1; if taken[y * n + x] { hit += 1 } } }
            guard hit * 10 <= all else { continue }
            let turn = rnd() * 6.2832, own = Int(rnd() * 16) & 15
            for y in cy - q...cy + q { for x in cx - q...cx + q {
                let dx = Float(x - cx), dy = Float(y - cy), d = hypotf(dx, dy), at = (y * n + x) * 4
                if d <= r {
                    taken[y * n + x] = true
                    var th = atan2f(dy, dx) + turn; if th < 0 { th += 6.2832 }
                    let facet = (th / 0.7854).rounded(.down) * 0.7854 + 0.3927 - turn      // 八个斜面，各朝一方
                    var code = (Int((facet / 0.3927).rounded(.down)) % 16 + 16) % 16
                    if d < r * 0.46 { code = (code * 2 + own) % 16 }                       // 中间的台面
                    out[at + 2] = UInt8(code * 16 + own)
                }
                out[at + 3] = max(out[at + 3], UInt8(max(0, min(1, r - d + 0.5)) * 255))
            } }
        }
    }
}
