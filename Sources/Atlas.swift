import Metal
import CoreText
import UIKit
import ImageIO

/// 字模：每个字只画一次，存进显存，之后不管怎么动都不用重画。
/// 一张贴图里五种格子：正文住小格，字号调大了的正文住小二格，自己写的大字住中格，题目住大格，白页的题目住特大格。
/// 还有一种最小的凑合格：纸上摊的书太多、住不下时，不在眼前的字先挤在这里，走近了再换大的。
/// 格子一旦住进了字，就不会不声不响地换成别的字：要清空重来，只有 wipe 一条路，叫它的人当场把画面重摆一遍
final class Atlas {
    /// cell：字格占贴图的几分之几；span：放到纸上有多大
    /// relief：大字的起伏量在第几页，-1 是没量
    struct Slot { let u: Float; let v: Float; let page: Float; let cell: Float; let span: Float; var relief: Float = -1; var gem: Float = -1; var tag: UInt32 = 0
        /// 格子不够，凑合着住的：糊一点，或者干脆没地方（void）。眼前的字不能这样
        var rough = false
        var void: Bool { cell == 0 }
    }
    static let side = 2048, pages = 12
    static let spans: [CGFloat] = [38, 44, 57, 114, 300]
    private static let tiny = 40, tinies = 4                  // 凑合格多大，最多占几页

    let texture: MTLTexture
    private let scale: CGFloat
    private var slots: [Which: Slot] = [:]
    /// 每个格子里现在住着谁。画的时候号码对不上，就是把别人的字画出来了
    private var home: [Int: UInt32] = [:], tags: UInt32 = 0
    private static func door(_ s: Slot) -> Int { Int(s.page) << 24 | Int((s.u * Float(side)).rounded()) << 12 | Int((s.v * Float(side)).rounded()) }
    func holds(_ s: Slot) -> Bool { s.void || home[Self.door(s)] == s.tag }
    var count: Int { slots.count }
    private var open: [Int: (page: Int, used: Int)] = [:]     // 每种格子正在用的那一页
    private var used = 0, crumbs = 0                         // 一共用了几页，其中几页是凑合格
    /// 住不下过：不是正在读的那几卷，字都先住凑合格
    private(set) var tight = false
    /// 三角形上拖过去的那些，用完就腾出来的格子
    private var loose: [Int: [(page: Int, x: Int, y: Int)]] = [:]
    /// 等着送进显存的字。不能让 CPU 直接写正在用的贴图，所以排在下一帧前面由 GPU 自己拷
    private var wiped = false
    private var waiting: [(glyph: PlacedGlyph, scale: CGFloat, n: Int, at: MTLOrigin, page: Int)] = []
    /// 大字的起伏：离边多远、哪边鼓、丝往哪里走。和字模同一个位置，只有一半大。用到才备，一页十几兆
    static let folds = 4
    private(set) var shape: MTLTexture, grain: MTLTexture
    /// 切好的钻石：每一点是第几片（比字模细一倍），和每一片的光路。用到钻石才备
    private(set) var chips: MTLTexture, cuts: MTLBuffer
    /// 熔金落在纸上，火几秒烧到哪里。用到熔金才备
    private(set) var fires: MTLTexture
    /// 已经量好、送进显存的字
    private var seen: Set<Int> = []
    private static func spot(_ page: Int, _ x: Int, _ y: Int) -> Int { page << 24 | x << 12 | y }
    func ready(_ s: Slot) -> Bool { s.relief >= 0 && seen.contains(Self.spot(Int(s.page), Int((s.u * Float(Self.side)).rounded()) / 2, Int((s.v * Float(Self.side)).rounded()) / 2)) }
    static let room = 320_000                                 // 光路一共放多少格，一格四个数
    private var cutUsed = 0
    private var fold: [Int: Int] = [:]                        // 字模的哪一页，对着起伏的哪一页
    private var blank = false, bare = false                   // 旧的起伏、旧的切面还没擦
    private struct Done { var a: [UInt16], b: [UInt8], m: Int, at: MTLOrigin, page: Int, ids: [UInt8], cut: [Float], gem: Int; var fire: [UInt16] = [], whole = true, spot = 0 }
    private var done: [Done] = []
    /// 这一张画面的钟点。切好的钻石记下它，从这时候慢慢亮起来
    var clock: Float = 0
    private var fresh: [Int] = []
    /// 钟要拨回去了：亮过的都算早就亮了
    func settled() { for g in fresh { cuts.contents().advanced(by: g * 16 + 12).storeBytes(of: -1e6, as: Float.self) }; fresh = [] }
    /// 一个钻石字要切小半秒，三个一起切，题目不用一个一个地等
    private let bench: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 3; q.qualityOfService = .userInitiated; return q }()
    /// 量好了一个，叫画面再画一张
    var measured: () -> Void = {}
    /// 清空过几回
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
        guard let a = Self.sheet(device, .rgba16Float, 1, 1), let b = Self.sheet(device, .rgba8Unorm, 1, 1), let c = Self.sheet(device, .rg8Unorm, 1, 1), let h = Self.sheet(device, .rg16Float, 1, 1), let k = device.makeBuffer(length: 64) else { return nil }
        texture = t; shape = a; grain = b; chips = c; cuts = k; fires = h
        self.scale = scale
    }
    private static func sheet(_ device: MTLDevice, _ f: MTLPixelFormat, _ side: Int, _ n: Int) -> MTLTexture? {
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray; d.pixelFormat = f
        d.width = side; d.height = side; d.arrayLength = n
        d.usage = .shaderRead; d.storageMode = .private
        return device.makeTexture(descriptor: d)
    }

    static func kind(_ size: CGFloat) -> Int { size <= 25 ? 0 : size <= 34 ? 1 : size <= 47 ? 2 : size <= 92 ? 3 : 4 }
    /// 取双数：起伏图小一半、切面图大一倍，格子才对得齐
    private func cell(_ kind: Int) -> Int { Int((Self.spans[kind] * scale / 2).rounded()) * 2 }

    /// 给这种格子找一个空位；没有空页了返回 nil
    private func room(_ kind: Int) -> (page: Int, x: Int, y: Int)? {
        if let p = loose[kind]?.popLast() { return p }
        let n = cell(kind), row = Self.side / n
        var o = open[kind] ?? (0, .max)
        if o.used >= row * row {
            guard used < Self.pages, used - crumbs < Self.pages - (kind <= 1 ? 2 : 4) else { return nil }        // 总给正文留两页，给凑合格留两页
            o = (used, 0); used += 1
        }
        open[kind] = (o.page, o.used + 1)
        return (o.page, o.used % row * n, o.used / row * n)
    }

    /// 凑合格。连它都住满了就没地方了
    private var crumb: (page: Int, used: Int) = (0, .max)
    private func nook() -> (page: Int, x: Int, y: Int)? {
        let row = Self.side / Self.tiny
        if crumb.used >= row * row {
            guard used < Self.pages, crumbs < Self.tinies else { return nil }
            crumb = (used, 0); used += 1; crumbs += 1
        }
        defer { crumb.used += 1 }
        return (crumb.page, crumb.used % row * Self.tiny, crumb.used / row * Self.tiny)
    }

    /// 全部腾空。以前给出去的格子从这一刻起都不作数，叫的人要当场把画面上的字全部重摆一遍
    func wipe() {
        slots = [:]; home = [:]; open = [:]; loose = [:]; used = 0; crumbs = 0; crumb = (0, .max); waiting = []; generation += 1; tight = true
        fold = [:]; done = []; fresh = []; seen = []; blank = true; bare = true; cutUsed = 0
        if cuts.length > 64, let k = texture.device.makeBuffer(length: cuts.length) { cuts = k }      // 旧的那块可能还在画，换一块新的
    }

    /// 三家体拖到哪一处就是一款新字，只留还用着的几处，别的格子腾出来，拖多久也不会满
    func free(but keep: Set<String>) {
        for (id, s) in slots where s.relief < 0 && s.gem < 0 && id.key.font.hasPrefix(Spot.ps + "@") && !keep.contains(id.key.font) {
            let n = Int((s.cell * Float(Self.side)).rounded()); guard let kind = (0..<Self.spans.count).first(where: { cell($0) == n }) else { continue }
            slots[id] = nil; home[Self.door(s)] = nil; loose[kind, default: []].append((Int(s.page), Int((s.u * Float(Self.side)).rounded()), Int((s.v * Float(Self.side)).rounded())))
        }
    }

    /// 同一个字，写法不同要分开放：平常的、照手艺做的、三种钻石的、会着火的
    private struct Which: Hashable { let key: GlyphKey, gem: Int }

    /// skin：这个字要照哪门手艺做出来，除了字形还要量起伏，钻石还要切
    /// main：正在读的那一卷。住不下的时候它先挑，别的卷先凑合。这里从不清空，住不下就给一个凑合的（rough），由叫的人决定要不要 wipe
    func slot(_ g: PlacedGlyph, skin: Skin? = nil, main: Bool = true) -> Slot {
        let craft = skin.map(\.craft) ?? -1, gem = ((15...17).contains(craft) || craft == 24) && g.key.size >= 36 ? craft : 0, made = skin != nil && g.key.size >= 36, id = Which(key: g.key, gem: gem)
        let want = Self.kind(g.key.size), old = slots[id]
        if var s = old {
            if !s.rough || tight && !main {
                guard made, s.relief < 0, !s.rough || s.cell * Float(Self.side) > Float(Self.tiny) + 1 else { return s }
                measure(g, &s, gem); slots[id] = s
                return s
            }
            guard let at = room(want) else { return s }                  // 原来是凑合的，现在有地方了就换大的
            return settle(g, id, at, cell(want), made, gem, rough: false)
        }
        // 大格子用完了，就画小一点住进小格子，总比没有好
        for kind in stride(from: tight && !main ? 0 : want, through: 0, by: -1) where !tight || main || g.key.size >= 36 {
            if let at = room(kind) { return settle(g, id, at, cell(kind), made, gem, rough: kind < want) }
        }
        if let at = nook() { return settle(g, id, at, Self.tiny, false, gem, rough: true) }
        return Slot(u: 0, v: 0, page: 0, cell: 0, span: 0, rough: true)
    }
    private func settle(_ g: PlacedGlyph, _ id: Which, _ at: (page: Int, x: Int, y: Int), _ n: Int, _ made: Bool, _ gem: Int, rough: Bool) -> Slot {
        let shrink = CGFloat(n) / CGFloat(cell(Self.kind(g.key.size)))
        waiting.append((g, scale * shrink, n, MTLOrigin(x: at.x, y: at.y, z: 0), at.page))
        var s = Slot(u: Float(at.x) / Float(Self.side), v: Float(at.y) / Float(Self.side), page: Float(at.page),
                     cell: Float(n) / Float(Self.side), span: Float(CGFloat(n) / (scale * shrink)), rough: rough)
        tags &+= 1; s.tag = tags; home[Self.door(s)] = tags
        if made { measure(g, &s, gem) }
        slots[id] = s
        return s
    }

    /// 在后台量，量好了下一张画面就用上。回答放在哪一页；没有页了就不量，照平常写
    private func measure(_ g: PlacedGlyph, _ s: inout Slot, _ gem: Int) {
        let from = Int(s.page), n = Int((s.cell * Float(Self.side)).rounded()), k = CGFloat(n) / CGFloat(s.span), age = generation
        if shape.width == 1 {
            guard let a = Self.sheet(texture.device, .rgba16Float, Self.side / 2, Self.folds), let b = Self.sheet(texture.device, .rgba8Unorm, Self.side / 2, Self.folds) else { return }
            shape = a; grain = b; blank = true
        }
        guard let page = fold[from] ?? (fold.count < Self.folds ? fold.count : nil) else { return }
        fold[from] = page; s.relief = Float(page)
        // 钻石最多切成几百片，先把地方留好；切完才写进去，没写的时候是零
        let most = 900, need = gem == 15 ? most * 4 : 16
        let burns = gem == 24
        if burns, fires.width == 1, let f = Self.sheet(texture.device, .rg16Float, Self.side / 2, Self.folds) { fires = f }
        if (15...17).contains(gem) {
            if cuts.length == 64, let k = texture.device.makeBuffer(length: Self.room * 16) { cuts = k }
            if gem == 15, chips.width == 1, let c = Self.sheet(texture.device, .rg8Unorm, Self.side * 2, 2) { chips = c; bare = true }
            if cuts.length > 64, cutUsed + need <= Self.room, gem != 15 || page < 2 && chips.width > 1 { s.gem = Float(cutUsed); cutUsed += need }
        }
        let base = Int(s.gem)
        let at = MTLOrigin(x: Int((s.u * Float(Self.side)).rounded()) / 2, y: Int((s.v * Float(Self.side)).rounded()) / 2, z: 0), m = n / 2
        nonisolated(unsafe) let glyph = g
        bench.addOperation { [weak self] in autoreleasepool {
            // 小一点的字放大了量，再并回来
            let fine = max(1, 900 / n), N = n * fine
            var two = [UInt8](repeating: 0, count: N * N * 2), one = [UInt8](repeating: 0, count: N * N), a = [UInt16](repeating: 0, count: m * m * 4), b = [UInt8](repeating: 0, count: m * m * 4)
            Self.raster(glyph, N, k * CGFloat(fine), &two, hair: false)
            for i in 0..<N * N { one[i] = two[i * 2] }
            relief(one, Int32(N), 2.975 / Float(k) / Float(fine), UInt32(glyph.key.glyph) &+ 7, Int32(fine), &a, &b)
            var ids: [UInt8] = [], cut: [Float] = [], fire: [UInt16] = []
            if burns {
                fire = [UInt16](repeating: 0, count: m * m * 2)
                relief_burn(a, Int32(m), 2 * 2.975 / Float(k), min(1.15, max(0.5, Float(glyph.key.size) * 2.975 / 420)), UInt32(glyph.key.glyph) &+ 7, &fire)
            }
            if base >= 0, gem == 15 {
                // 切过的存着，直接拿来；没切过的先把字的起伏送上去顶着，再慢慢切
                let kept = Self.shelf(glyph, n, k)
                if let old = kept.flatMap(Self.fetch), old.ids.count == n * n * 8, old.cut.count % 4 == 0, old.cut.count <= most * 16 { ids = old.ids; cut = old.cut } else {
                nonisolated(unsafe) let first = Done(a: a, b: b, m: m, at: at, page: page, ids: [], cut: [], gem: -1, whole: false)
                DispatchQueue.main.async { guard let self, self.generation == age else { return }; self.done.append(first); self.measured() }
                // 切的时候用细的字形，存成比字模细一倍
                let w = n * 2, k2 = max(1, 684 / w), half = w > 1100, n2 = half ? w / 2 : w * k2, small = UInt32(glyph.key.glyph) &+ 7
                var wide = [UInt8](repeating: 0, count: n2 * n2 * 2), face = [UInt8](repeating: 0, count: n2 * n2)
                Self.raster(glyph, n2, k * CGFloat(n2) / CGFloat(n), &wide, hair: false)
                for i in 0..<n2 * n2 { face[i] = wide[i * 2] }
                cut = [Float](repeating: 0, count: most * 16)
                let c = Int(gem_cut(face, Int32(n2), 2.975 / Float(k) * Float(n) / Float(n2), small, Int32(most), Float(n2) / Float(n), &wide, &cut))
                cut.removeLast((most - c) * 16)
                if half {
                    ids = [UInt8](repeating: 0, count: w * w * 2)
                    for y in 0..<w { for x in 0..<w { let i = (y / 2 * n2 + x / 2) * 2; ids[(y * w + x) * 2] = wide[i]; ids[(y * w + x) * 2 + 1] = wide[i + 1] } }
                } else if k2 == 1 { ids = wide } else { ids = [UInt8](repeating: 0, count: w * w * 2); for y in 0..<w { for x in 0..<w { let i = (y * k2 * n2 + x * k2) * 2; ids[(y * w + x) * 2] = wide[i]; ids[(y * w + x) * 2 + 1] = wide[i + 1] } } }
                if let kept { Self.keep(kept, cut, ids) }
                }
            } else if base >= 0, gem > 15 {
                var st = [Float](repeating: 0, count: 48)
                let c = Int(gem_set(one, Int32(N), 2.975 / Float(k) / Float(fine), Int32(gem - 16), &st))
                cut = [Float(gem), Float(c), st[2] / (gem == 16 ? 40 : 19), 0] + st[..<(c * 8)]
            }
            nonisolated(unsafe) let out = Done(a: a, b: b, m: m, at: at, page: page, ids: ids, cut: cut, gem: base, fire: fire, spot: Self.spot(from, at.x, at.y))
            DispatchQueue.main.async { guard let self, self.generation == age else { return }; self.done.append(out); self.measured() }
        } }
    }

    // MARK: 切过的钻石存在手机的缓存里，下次打开不用再切；系统缺地方时会自己清掉

    private static let store: URL = {
        let all = URL.cachesDirectory.appending(path: "钻石"), v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let u = all.appending(path: v)
        for old in (try? FileManager.default.contentsOfDirectory(atPath: all.path)) ?? [] where old != v { try? FileManager.default.removeItem(at: all.appending(path: old)) }      // 换了版本，切法可能变了
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    /// 只存自带字体和系统字体的：自己做的字体随时会改
    static func shelf(_ g: PlacedGlyph, _ n: Int, _ k: CGFloat) -> URL? {
        guard g.picture == nil, let f = CTFontCopyAttribute(g.font, kCTFontURLAttribute) as? URL, f.path.contains(".app/") || f.path.contains("/System/") else { return nil }
        let key = "\(g.key.font)-\(g.key.glyph)-\(Int(g.key.size * 100))-\(n)-\(Int(k * 1000))-\(g.key.turned)-\(g.key.inked)-\(Int(g.key.thin * 1000))"
        return store.appending(path: key.replacingOccurrences(of: "/", with: "_"))
    }
    static func keep(_ u: URL, _ cut: [Float], _ ids: [UInt8]) {
        guard cut.count >= 4, ((try? FileManager.default.contentsOfDirectory(atPath: store.path))?.count ?? 0) < 600 else { return }
        var d = withUnsafeBytes(of: Int32(cut.count)) { Data($0) }
        cut.withUnsafeBytes { d.append(contentsOf: $0) }; d.append(contentsOf: ids)
        if let z = try? (d as NSData).compressed(using: .lzfse) as Data { try? z.write(to: u, options: .atomic) }
    }
    static func fetch(_ u: URL) -> (cut: [Float], ids: [UInt8])? {
        guard let z = try? Data(contentsOf: u), let d = try? (z as NSData).decompressed(using: .lzfse) as Data, d.count > 20 else { return nil }
        let c = Int(d.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        guard c >= 4, c <= 900 * 16, d.count > 4 + c * 4 else { return nil }
        var cut = [Float](repeating: 0, count: c)
        _ = cut.withUnsafeMutableBytes { d.copyBytes(to: $0, from: 4..<(4 + c * 4)) }
        return (cut, [UInt8](d[(4 + c * 4)...]))
    }

    /// 把字形的中心画在格子正中；转过身的顺时针转 90 度
    /// 毛笔字再算出笔毛的走向。写进 out，每个像素两格
    private static func raster(_ g: PlacedGlyph, _ n: Int, _ scale: CGFloat, _ out: UnsafeMutablePointer<UInt8>, hair: Bool = true) {
        var data = [UInt8](repeating: 0, count: n * n)
        data.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.translateBy(x: CGFloat(n) / 2, y: CGFloat(n) / 2)
            if g.key.turned { ctx.rotate(by: -.pi / 2) }
            ctx.scaleBy(x: scale, y: scale)
            if let u = g.picture { stencil(u, g.key.size, ctx); return }
            ctx.setFillColor(gray: 1, alpha: 1)
            var glyph = g.key.glyph, p = CGPoint(x: -g.mid.x, y: -g.mid.y)
            CTFontDrawGlyphs(g.font, &glyph, &p, 1, ctx)
            if g.key.thin > 0, let path = CTFontCreatePathForGlyph(g.font, glyph, nil) {
                ctx.translateBy(x: p.x, y: p.y); ctx.addPath(path)
                ctx.setStrokeColor(gray: 0, alpha: 1); ctx.setLineWidth(g.key.thin); ctx.setLineJoin(.round); ctx.strokePath()
            } else if g.key.thin < 0, let path = CTFontCreatePathForGlyph(g.font, glyph, nil) {          // 加粗
                ctx.translateBy(x: p.x, y: p.y); ctx.addPath(path)
                ctx.setStrokeColor(gray: 1, alpha: 1); ctx.setLineWidth(-g.key.thin); ctx.setLineJoin(.round); ctx.strokePath()
            }
        }
        // 正文那么小的字只分浓淡，不露白，不用算；一开卷就有上千个
        if hair, Multiverse.brush(g.key.font) > 0, !g.key.inked, g.key.size >= 30 { brush_hair(data, Int32(n), UInt32(g.key.glyph), out) }
        else { for i in 0..<n * n { out[i * 2] = data[i]; out[i * 2 + 1] = 128 } }
    }

    /// 代替字的小图拓成字模：底色当纸，深的当墨。这样它和旁边的字一样的墨色、一样的材质
    private static func stencil(_ u: URL, _ high: CGFloat, _ ctx: CGContext) {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 256, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return }
        let w = i.width, h = i.height
        var g = [UInt8](repeating: 255, count: w * h)
        g.withUnsafeMutableBytes { raw in
            guard let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        let lo = Int(g.min() ?? 0), hi = Int(g.max() ?? 255)
        guard hi - lo > 24 else { return }
        for k in g.indices { g[k] = UInt8((hi - Int(g[k])) * 255 / (hi - lo)) }
        guard let p = CGDataProvider(data: Data(g) as CFData),
              let m = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return }
        let wide = high * CGFloat(w) / CGFloat(max(1, h))
        ctx.interpolationQuality = .high
        ctx.draw(m, in: CGRect(x: -wide / 2, y: -high / 2, width: wide, height: high))
    }

    /// 量好的起伏送进显存。没量好的地方是零，着色器看见零就照平常写
    private func settle(_ cb: MTLCommandBuffer) {
        guard shape.width > 1, blank || bare || !done.isEmpty, let e = cb.makeBlitCommandEncoder() else { return }
        let side = Self.side / 2
        if blank, let zero = texture.device.makeBuffer(length: side * side * 8) {
            blank = false
            for i in 0..<Self.folds { for (t, px) in [(shape, 8), (grain, 4)] {
                e.copy(from: zero, sourceOffset: 0, sourceBytesPerRow: side * px, sourceBytesPerImage: side * side * px, sourceSize: MTLSize(width: side, height: side, depth: 1),
                       to: t, destinationSlice: i, destinationLevel: 0, destinationOrigin: MTLOrigin())
            } }
        }
        if bare {
            bare = false
            if chips.width > 1, let zero = texture.device.makeBuffer(length: chips.width * chips.width * 2) {
                for i in 0..<2 { e.copy(from: zero, sourceOffset: 0, sourceBytesPerRow: chips.width * 2, sourceBytesPerImage: chips.width * chips.width * 2, sourceSize: MTLSize(width: chips.width, height: chips.width, depth: 1),
                                        to: chips, destinationSlice: i, destinationLevel: 0, destinationOrigin: MTLOrigin()) }
            }
        }
        for d in done {
            if d.gem >= 0, d.cut.count > 4 {                              // 这一段还没人画过，直接写。开头写着一共几片，最后才写，免得画到一半
                let to = cuts.contents().advanced(by: d.gem * 16)
                if d.ids.count > 0 { to.advanced(by: 12).storeBytes(of: clock, as: Float.self); fresh.append(d.gem) }
                d.cut.withUnsafeBytes { f in to.advanced(by: 16).copyMemory(from: f.baseAddress! + 16, byteCount: f.count - 16); to.copyMemory(from: f.baseAddress!, byteCount: 12) }
            }
            if !d.ids.isEmpty, let c = texture.device.makeBuffer(bytes: d.ids, length: d.ids.count) {
                let w = Int((Double(d.ids.count) / 2).squareRoot().rounded())
                e.copy(from: c, sourceOffset: 0, sourceBytesPerRow: w * 2, sourceBytesPerImage: d.ids.count, sourceSize: MTLSize(width: w, height: w, depth: 1), to: chips, destinationSlice: d.page, destinationLevel: 0, destinationOrigin: MTLOrigin(x: d.at.x * 4, y: d.at.y * 4, z: 0))
            }
            let z = MTLSize(width: d.m, height: d.m, depth: 1)
            guard let a = texture.device.makeBuffer(bytes: d.a, length: d.a.count * 2), let b = texture.device.makeBuffer(bytes: d.b, length: d.b.count) else { continue }
            e.copy(from: a, sourceOffset: 0, sourceBytesPerRow: d.m * 8, sourceBytesPerImage: d.m * d.m * 8, sourceSize: z, to: shape, destinationSlice: d.page, destinationLevel: 0, destinationOrigin: d.at)
            if !d.fire.isEmpty, fires.width > 1, let f = texture.device.makeBuffer(bytes: d.fire, length: d.fire.count * 2) {
                e.copy(from: f, sourceOffset: 0, sourceBytesPerRow: d.m * 4, sourceBytesPerImage: d.m * d.m * 4, sourceSize: z, to: fires, destinationSlice: d.page, destinationLevel: 0, destinationOrigin: d.at)
            }
            if d.whole { seen.insert(d.spot) }
            e.copy(from: b, sourceOffset: 0, sourceBytesPerRow: d.m * 4, sourceBytesPerImage: d.m * d.m * 4, sourceSize: z, to: grain, destinationSlice: d.page, destinationLevel: 0, destinationOrigin: d.at)
        }
        done = []; e.endEncoding()
    }

    /// 新字送进显存，再算好各级缩小的样子。在画这一帧之前做
    func upload(_ cb: MTLCommandBuffer) {
        settle(cb)
        guard !waiting.isEmpty else { return }
        // 一口气来几百个字时分给几个核一起画，开卷不卡
        let jobs = waiting, starts = jobs.reduce(into: [0]) { $0.append($0.last! + $1.n * $1.n * 2) }
        guard let buf = texture.device.makeBuffer(length: starts.last!), let b = cb.makeBlitCommandEncoder() else { return }
        nonisolated(unsafe) let into = buf.contents().assumingMemoryBound(to: UInt8.self), work = jobs
        DispatchQueue.concurrentPerform(iterations: work.count) { i in autoreleasepool { Self.raster(work[i].glyph, work[i].n, work[i].scale, into + starts[i], hair: work[i].n > Self.tiny) } }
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
