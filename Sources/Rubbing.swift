import CoreImage
import PhotosUI
import SwiftUI
import Vision

/// 从照片里拓字：框住、拉正、切开、认字，描成轮廓，做成一款自己的字体。全在手机里做
struct Rub: Codable {
    /// 一个字的轮廓：x y 依次排，on 是不是在线上，ends 是每一圈的末点
    struct Mark: Codable, Equatable { var char: String; var pts: [Int16]; var on: [UInt8]; var ends: [UInt16] }
    var marks: [Mark]

    /// 新拍的盖掉旧的同一个字
    mutating func take(_ new: [Mark]) {
        for m in new { if let i = marks.firstIndex(where: { $0.char == m.char }) { marks[i] = m } else { marks.append(m) } }
    }

    /// 写成字体文件
    func font(_ family: String) -> Data? {
        let list = marks.compactMap { m in m.char.unicodeScalars.first.map { ($0.value, m) } }.sorted { $0.0 < $1.0 }
        guard !list.isEmpty else { return nil }
        var pts = [LiftPoint](), ends = [UInt16](), gs = [LiftGlyph]()
        for (code, m) in list {
            gs.append(LiftGlyph(code: code, firstPoint: Int32(pts.count), points: Int32(m.on.count), firstEnd: Int32(ends.count), ends: Int32(m.ends.count)))
            for i in m.on.indices { pts.append(LiftPoint(x: m.pts[i * 2], y: m.pts[i * 2 + 1], on: m.on[i])) }
            ends += m.ends
        }
        var out: UnsafeMutablePointer<UInt8>?
        let n = lift_font(family, gs, Int32(gs.count), pts, ends, &out)
        guard n > 0, let out else { return nil }
        defer { free(out) }
        return Data(bytes: out, count: Int(n))
    }
}

/// 拉正以后切好的一张：墨、哪个像素归哪个字、每个字站的格子
struct Slab: Sendable {
    let w: Int, h: Int
    var ink: [UInt8], label: [UInt16], cells: [[Int32]]
    /// 读的方向：1 竖排，2 横排，3 横排从右往左
    var along: Int32

    /// 一张灰度图切成字。字太小的先放大再切，笔画边才不毛
    static func cut(_ image: CGImage, along: Int32 = 0) -> Slab? {
        guard let a = once(image, 1, along) else { return nil }
        let k = min(3, 200 / max(1, a.size)), room = 3200 / Double(max(image.width, image.height))
        guard k > 1.25, room > 1.25, let b = once(image, min(k, room), along) else { return a }
        return b
    }

    private static func once(_ i: CGImage, _ k: Double, _ along: Int32) -> Slab? {
        let w = Int(Double(i.width) * k), h = Int(Double(i.height) * k)
        guard w >= 24, h >= 24, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return nil }
        c.interpolationQuality = .high; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let d = c.data else { return nil }
        var ink = [UInt8](repeating: 0, count: w * h), label = [UInt16](repeating: 0, count: w * h), light: Int32 = -1, found: Int32 = 0
        lift_ink(d.assumingMemoryBound(to: UInt8.self), Int32(w), Int32(h), &ink, &light)
        var box = [Int32](repeating: 0, count: 4 * 400), cell = box
        let n = Int(lift_cells(ink, Int32(w), Int32(h), along, &label, &box, &cell, 400, &found))
        guard n > 0 else { return nil }
        return Slab(w: w, h: h, ink: ink, label: label, cells: (0..<n).map { Array(cell[$0 * 4..<$0 * 4 + 4]) }, along: found)
    }

    /// 一格有多大：取中间那个
    var size: Double { let s = cells.map { Double(max($0[2], $0[3])) }.sorted(); return s.isEmpty ? 1 : s[s.count / 2] }

    /// 第 k 个字的墨在哪一块
    func box(_ k: Int) -> CGRect? {
        let id = UInt16(k + 1); var x0 = w, y0 = h, x1 = -1, y1 = -1
        label.withUnsafeBufferPointer { l in for y in 0..<h { for x in 0..<w where l[y * w + x] == id { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } } }
        return x1 < x0 ? nil : CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
    }

    /// 单独一个字，白底黑字，四周留点边
    func tile(_ k: Int, _ side: Int = 160) -> CGImage? {
        guard let b = box(k) else { return nil }
        let W = Int(b.width), H = Int(b.height), id = UInt16(k + 1); var g = [UInt8](repeating: 255, count: W * H)
        for y in 0..<H { for x in 0..<W { let i = (y + Int(b.minY)) * w + x + Int(b.minX); if label[i] == id { g[y * W + x] = 255 - ink[i] } } }
        guard let p = CGDataProvider(data: Data(g) as CFData), let i = CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: W, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return nil }
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: side, height: side)); c.interpolationQuality = .high
        let s = min(Double(side) * 0.86 / max(b.width, b.height), Double(side) / size), r = CGSize(width: b.width * s, height: b.height * s)
        c.draw(i, in: CGRect(x: (Double(side) - r.width) / 2, y: (Double(side) - r.height) / 2, width: r.width, height: r.height))
        return c.makeImage()
    }

    /// 和下一个并成一个
    mutating func merge(_ k: Int) {
        guard k + 1 < cells.count else { return }
        lift_merge(&label, Int32(label.count), Int32(k + 1), Int32(k + 2))
        let a = cells[k], b = cells[k + 1], x = min(a[0], b[0]), y = min(a[1], b[1])
        cells[k] = [x, y, max(a[0] + a[2], b[0] + b[2]) - x, max(a[1] + a[3], b[1] + b[3]) - y]; cells.remove(at: k + 1)
    }

    /// 从中间墨最少的地方切成两个
    mutating func split(_ k: Int) {
        guard let b = box(k), cells.count < 399 else { return }
        let id = UInt16(k + 1), across = along != 1, n = Int(across ? b.width : b.height); guard n > 8 else { return }
        var sum = [Int](repeating: 0, count: n)
        for y in Int(b.minY)..<Int(b.maxY) { for x in Int(b.minX)..<Int(b.maxX) where label[y * w + x] == id { sum[across ? x - Int(b.minX) : y - Int(b.minY)] += Int(ink[y * w + x]) } }
        var at = n / 2
        for i in n / 4..<n * 3 / 4 where sum[i] < sum[at] || (sum[i] == sum[at] && abs(i - n / 2) < abs(at - n / 2)) { at = i }
        let from: CGFloat = across ? b.minX : b.minY, cut = Int32(at) + Int32(from)
        lift_split(&label, Int32(w), Int32(h), Int32(id), across ? 1 : 0, cut)
        let c = cells[k]
        let first: [Int32], rest: [Int32]
        if across { first = [c[0], c[1], cut - c[0], c[3]]; rest = [cut, c[1], c[0] + c[2] - cut, c[3]] }
        else { first = [c[0], c[1], c[2], cut - c[1]]; rest = [c[0], cut, c[2], c[1] + c[3] - cut] }
        cells[k] = first; cells.insert(rest, at: k + 1)
        // 从右往左读的，切出来右边那半在前
        if along == 3 { for i in label.indices { if label[i] == id { label[i] = id + 1 } else if label[i] == id + 1 { label[i] = id } }; cells.swapAt(k, k + 1) }
    }

    /// 描成轮廓
    func mark(_ k: Int, _ char: String) -> Rub.Mark? {
        var pts = [LiftPoint](repeating: LiftPoint(), count: 6000), ends = [UInt16](repeating: 0, count: 300), n: Int32 = 0
        let r = Int(lift_trace(ink, label, Int32(w), Int32(h), cells[k], Int32(k + 1), Float(size), &pts, 6000, &ends, 300, &n))
        guard r > 0, n > 2 else { return nil }
        let p = pts.prefix(Int(n))
        return Rub.Mark(char: char, pts: p.flatMap { [$0.x, $0.y] }, on: p.map(\.on), ends: Array(ends.prefix(r)))
    }

    /// 认字：把切好的字一个个摆整齐，十个一行，再交给系统认。竖排的、碑上的都变成一样好认
    func read() -> [String] {
        var out = [String](repeating: "", count: cells.count); let side = 120, gap = 28, cols = 10
        for start in stride(from: 0, to: cells.count, by: cols) {
            let n = min(cols, cells.count - start), W = (side + gap) * n + gap, H = side + gap * 2
            guard let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { continue }
            c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
            for i in 0..<n { if let t = tile(start + i, side) { c.draw(t, in: CGRect(x: gap + i * (side + gap), y: gap, width: side, height: side)) } }
            guard let strip = c.makeImage() else { continue }
            let q = VNRecognizeTextRequest(); q.recognitionLevel = .accurate; q.recognitionLanguages = ["zh-Hans", "zh-Hant"]; q.usesLanguageCorrection = false; q.minimumTextHeight = 0.3
            try? VNImageRequestHandler(cgImage: strip).perform([q])
            func slot(_ x: Double) -> Int { min(n - 1, max(0, Int((x * Double(W) - Double(gap) / 2) / Double(side + gap)))) }
            for o in q.results ?? [] {
                guard let best = o.topCandidates(1).first else { continue }
                let s = Array(best.string).filter { !$0.isWhitespace }, a = slot(o.boundingBox.minX + 0.3 * Double(side) / Double(W)), b = slot(o.boundingBox.maxX - 0.3 * Double(side) / Double(W))
                if s.count == b - a + 1 { for (i, ch) in s.enumerated() where Self.han(ch) { out[start + a + i] = String(ch) }; continue }
                for i in best.string.indices where Self.han(best.string[i]) {
                    guard let r = try? best.boundingBox(for: i..<best.string.index(after: i)) else { continue }
                    let k = start + slot(r.boundingBox.midX); if out[k].isEmpty { out[k] = String(best.string[i]) }
                }
            }
        }
        return out
    }
    static func han(_ c: Character) -> Bool { c.unicodeScalars.first.map { (0x3400...0x9FFF).contains($0.value) || $0.value >= 0x20000 } ?? false }

    /// 白底黑字翻成黑底白字
    private static func pixels(_ i: CGImage) -> [UInt8]? { guard let d = i.dataProvider?.data as Data?, i.bytesPerRow == i.width else { return nil }; return d.map { 255 - $0 } }

    /// 拿照片里的字和自带的字体一个个比，最像的排前面：照片里没有的字就从它们那里借
    func near(_ chars: [String]) -> [String] {
        var score = [(String, Float)]()
        let mine = chars.enumerated().filter { !$0.element.isEmpty }.prefix(24).compactMap { k, ch in tile(k, 150).flatMap { Self.pixels($0) }.map { (ch, $0) } }
        // 印刷体不拿来补手写的字
        for f in Multiverse.builtin where !f.ps.isEmpty && f.ps != "rounded" && (f.kind == .kai || f.kind == .hand || f.kind == .cursive) {
            let font = CTFontCreateWithName(f.ps as CFString, 150, nil), side = 210; var sum: Float = 0, n = 0
            for (ch, own) in mine {
                var u = Array(ch.utf16), g = [CGGlyph](repeating: 0, count: u.count)
                guard u.count == 1, CTFontGetGlyphsForCharacters(font, &u, &g, 1), g[0] != 0, let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { continue }
                c.setFillColor(gray: 1, alpha: 1); var p = CGPoint(x: 30, y: 52); CTFontDrawGlyphs(font, &g, &p, 1, c)
                guard let d = c.data else { continue }
                sum += lift_alike(own, nil, 150, 150, 0, d.assumingMemoryBound(to: UInt8.self), Int32(side), Int32(side)); n += 1
            }
            if n > 0 { score.append((f.ps, sum / Float(n) - (f.brush == 0 && f.id != "duobao" ? 0.13 : 0) - (n < 2 ? 0.05 : 0))) }
        }
        return score.sorted { $0.1 > $1.1 }.map(\.0)
    }
}

/// 拓字的台子
@Observable @MainActor
final class Rubber {
    enum Step { case pick, frame, sort, name }
    private(set) var step = Step.pick
    private(set) var photo: CGImage?
    private(set) var slab: Slab?
    private(set) var busy: String?
    var trouble: String?
    /// 四个角，按照片的比例：左上、右上、右下、左下
    var quad = Rubber.whole
    var chars: [String] = []
    private(set) var tiles: [CGImage?] = []
    var chosen: Int?
    var name = ""
    /// 往哪一款里添字；空的就是新做一款
    let into: Face?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored var done: (String?) -> Void = { _ in }
    static let whole = [CGPoint(x: 0.04, y: 0.04), CGPoint(x: 0.96, y: 0.04), CGPoint(x: 0.96, y: 0.96), CGPoint(x: 0.04, y: 0.96)]

    init(into: Face? = nil) { self.into = into }

    func take(_ d: Data) {
        run("正在打开") { try await Task.detached { let i = try Maker.read(d); return (i, Self.corners(i)) }.value } then: { i, q in
            self.photo = i; self.quad = q ?? Self.whole; self.trouble = nil; self.step = .frame
        }
    }

    /// 找一块四四方方的牌子或者一张纸，先替用户框好
    nonisolated private static func corners(_ i: CGImage) -> [CGPoint]? {
        let r = VNDetectRectanglesRequest(); r.minimumAspectRatio = 0.1; r.minimumSize = 0.25; r.minimumConfidence = 0.7; r.quadratureTolerance = 25; r.maximumObservations = 1
        try? VNImageRequestHandler(cgImage: i).perform([r])
        return r.results?.first.map { o in [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) } }
    }

    /// 斜着拍的拉正
    nonisolated static func flat(_ i: CGImage, _ q: [CGPoint]) -> CGImage? {
        let c = CIImage(cgImage: i), W = c.extent.width, H = c.extent.height, f = CIFilter(name: "CIPerspectiveCorrection")
        f?.setValue(c, forKey: kCIInputImageKey)
        for (k, p) in zip(["inputTopLeft", "inputTopRight", "inputBottomRight", "inputBottomLeft"], q) { f?.setValue(CIVector(x: p.x * W, y: (1 - p.y) * H), forKey: k) }
        guard var o = f?.outputImage, o.extent.width > 20, o.extent.height > 20 else { return nil }
        let k = 2400 / max(o.extent.width, o.extent.height); if k < 1 { o = o.transformed(by: CGAffineTransform(scaleX: k, y: k)) }
        return CIContext().createCGImage(o, from: o.extent.integral)
    }

    func cut(along: Int32 = 0) {
        guard let photo else { return }
        let q = quad
        run("正在切字、认字") {
            try await Task.detached {
                guard let f = Self.flat(photo, q), let s = Slab.cut(f, along: along) else { throw Trouble.none }
                return (s, s.read(), s.cells.indices.map { s.tile($0) })
            }.value
        } then: { s, c, t in self.slab = s; self.chars = c; self.tiles = t; self.chosen = nil; self.step = .sort }
    }
    enum Trouble: LocalizedError { case none, empty; var errorDescription: String? { self == .none ? "这一块里没找到字，框近一点再试" : "还没有认出一个字，点一格把字填上" } }

    func merge() { edit { $0.merge($1); if $1 + 1 < self.chars.count { self.chars.remove(at: $1 + 1) } } }
    func split() { edit { $0.split($1); self.chars.insert("", at: min($1 + 1, self.chars.count)) } }
    private func edit(_ f: (inout Slab, Int) -> Void) {
        guard var s = slab, let k = chosen else { return }
        let n = s.cells.count, old = chars; f(&s, k)
        guard s.cells.count != n else { chars = old; return }
        slab = s; tiles = s.cells.indices.map { s.tile($0) }
        if chars.indices.contains(k) { chars[k] = "" }
    }

    /// 几个字能用：认出来的、没重复的
    var good: Int { Set(chars.filter { !$0.isEmpty }).count }

    func next() { if good == 0 { trouble = Trouble.empty.localizedDescription } else if into != nil { keep() } else { trouble = nil; step = .name } }

    func keep() {
        guard let slab else { return }
        let chars = chars, title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8)), into = into
        run("正在做成字体") {
            try await Task.detached { () -> String in
                let marks = chars.enumerated().compactMap { $0.element.isEmpty ? nil : slab.mark($0.offset, $0.element) }
                let near = slab.near(chars)
                return try await MainActor.run { try Foundry.keep(marks, near: near, name: title.isEmpty ? "我的字" : title, into: into?.id) }
            }.value
        } then: { self.done($0) }
    }

    func back() {
        job?.cancel(); busy = nil; trouble = nil
        switch step { case .pick, .frame: step = .pick; case .sort: step = .frame; case .name: step = .sort }
    }
    func stop() { job?.cancel(); busy = nil }

    private func run<T>(_ what: String, _ work: @escaping () async throws -> T, then: @escaping (T) -> Void) {
        job?.cancel(); busy = what; trouble = nil
        job = Task {
            do { let r = try await work(); guard !Task.isCancelled else { return }; busy = nil; then(r) } catch { guard !Task.isCancelled else { return }; busy = nil; trouble = error.localizedDescription }
        }
    }
}

/// 台子铺满一屏：选照片 → 框住拉正 → 看切得对不对、认得对不对 → 起名字
struct RubberView: View {
    let close: (String?) -> Void
    @State private var shop: Rubber
    @State private var item: PhotosPickerItem?
    @State private var camera = false
    @State private var typing = ""
    @FocusState private var keys: Bool

    init(into: Face?, close: @escaping (String?) -> Void) { self.close = close; _shop = State(initialValue: Rubber(into: into)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button { shop.step == .pick ? close(nil) : shop.back() } label: { Text(shop.step == .pick ? "收起" : "退一步").font(Kit.font(18)).frame(height: 48).padding(.horizontal, 20).contentShape(.rect) }
                    .buttonStyle(Press()).accessibilityIdentifier("退一步")
                Spacer()
                switch shop.step {
                case .pick: EmptyView()
                case .frame: act("切字") { shop.cut() }
                case .sort: act(shop.into == nil ? "就这些字" : "添进去") { keys = false; shop.next() }
                case .name: act("做成字体") { shop.keep() }
                }
            }
            Text(shop.busy ?? shop.trouble ?? title).font(Kit.font(shop.step == .pick ? 30 : 20)).foregroundStyle(shop.trouble != nil ? Kit.red : Kit.ink)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 14).accessibilityIdentifier("台子")
            switch shop.step {
            case .pick: pick
            case .frame: if let p = shop.photo { QuadView(photo: p, quad: $shop.quad).padding(.horizontal, 24).padding(.bottom, 24) }
            case .sort: sort
            case .name: naming
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { Rectangle().fill(ImagePaint(image: Image(uiImage: Kit.paper))).ignoresSafeArea() }
        .foregroundStyle(Kit.ink)
        .disabled(shop.busy != nil && shop.step != .pick)
        .onAppear { shop.done = { close($0) } }
        .onDisappear { shop.stop() }
        .onChange(of: item) { _, i in
            guard let i else { return }
            item = nil
            Task { if let d = try? await i.loadTransferable(type: Data.self) { shop.take(d) } else { shop.trouble = "这张照片打不开" } }
        }
        .fullScreenCover(isPresented: $camera) { Camera { d in camera = false; if let d { shop.take(d) } }.ignoresSafeArea() }
        #if DEBUG
        .task { let a = ProcessInfo.processInfo.arguments; if let i = a.firstIndex(of: "-rubbing"), i + 1 < a.count, let d = try? Data(contentsOf: URL(fileURLWithPath: a[i + 1])) { shop.take(d) } }
        #endif
    }

    private var title: String {
        switch shop.step {
        case .pick: shop.into.map { "往\($0.name)里添字" } ?? "拍照取字"
        case .frame: "拖四个角，框住字。斜着拍的会拉正"
        case .sort: "\(shop.slab?.cells.count ?? 0) 格，认出 \(shop.good) 个字。切错、认错的，点一下改"
        case .name: "起个名字"
        }
    }

    private func act(_ t: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Text(t).font(Kit.font(18)).foregroundStyle(Kit.red).frame(height: 48).padding(.horizontal, 20).contentShape(.rect) }.buttonStyle(Press()).accessibilityIdentifier(t)
    }

    private func row(_ t: String, _ s: String) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(t).font(Kit.font(22)); Text(s).font(Kit.font(14)).foregroundStyle(Kit.ink.opacity(0.68)) }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14)
            .overlay(alignment: .bottom) { Rectangle().fill(Kit.ink.opacity(0.14)).frame(height: 0.5) }.contentShape(.rect)
    }

    private var pick: some View {
        VStack(alignment: .leading, spacing: 0) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button { camera = true } label: { row("拍一张", "自己写的一页、一本碑帖、一块招牌，都行") }.buttonStyle(Press()).accessibilityIdentifier("拍一张")
            }
            PhotosPicker(selection: $item, matching: .images) { row("从相册选", "照片只在手机里处理") }.buttonStyle(Press()).accessibilityIdentifier("从相册选")
            Button { FilePicker.open([.image, .data]) { u in defer { FilePicker.tidy(u) }; if let d = Parcel.load(u) { shop.take(d) } else { shop.trouble = "这个文件打不开" } } } label: { row("打开文件", "存在「文件」里的照片") }
                .buttonStyle(Press()).accessibilityIdentifier("打开文件")
            Text("照片里有几个字，就有几个字是真迹。别的字从最像的字体里借，大小粗细调成一样。以后还能接着拍，越拍越全。").font(Kit.font(14)).foregroundStyle(Kit.ink.opacity(0.68)).padding(.top, 18)
        }.padding(.horizontal, 24)
    }

    private var sort: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach([(Int32(1), "竖排"), (2, "横排"), (3, "从右往左")], id: \.0) { k, t in
                    let on = shop.slab?.along == k
                    Button { keys = false; shop.cut(along: k) } label: { Text(t).font(Kit.font(16)).foregroundStyle(on ? Kit.red : Kit.ink).frame(maxWidth: .infinity).frame(height: 40).contentShape(.rect) }
                        .buttonStyle(Press()).accessibilityIdentifier("方向-\(k)")
                }
            }.padding(.horizontal, 16)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 10)], spacing: 12) {
                    ForEach(shop.tiles.indices, id: \.self) { k in
                        let on = shop.chosen == k, c = shop.chars.indices.contains(k) ? shop.chars[k] : ""
                        Button { shop.chosen = on ? nil : k; typing = "" } label: {
                            VStack(spacing: 4) {
                                Group { if let t = shop.tiles[k] { Image(decorative: t, scale: 1).resizable().blendMode(.multiply) } else { Color.clear } }
                                    .frame(width: 66, height: 66).overlay(Rectangle().strokeBorder(on ? Kit.line : Kit.ink.opacity(0.18), lineWidth: on ? 1.5 : 0.5))
                                Text(c.isEmpty ? "不用" : c).font(Kit.font(c.isEmpty ? 14 : 20)).foregroundStyle(c.isEmpty ? Kit.red : Kit.ink).frame(height: 24)
                            }.contentShape(.rect)
                        }
                        .buttonStyle(Press()).accessibilityLabel(c.isEmpty ? "没认出来" : c).accessibilityIdentifier("格-\(k)")
                    }
                }.padding(.horizontal, 24).padding(.vertical, 14)
            }
            .scrollDismissesKeyboard(.interactively)
            if let k = shop.chosen, shop.chars.indices.contains(k) {
                HStack(spacing: 0) {
                    TextField("", text: $typing, prompt: Text("是什么字").foregroundStyle(Kit.ink.opacity(0.55))).font(Kit.font(22)).frame(width: 110).focused($keys).accessibilityIdentifier("改字")
                        .onChange(of: typing) { _, t in
                            // 拼音没选完的时候里头是字母，等到有汉字再收
                            if let c = t.last(where: Slab.han) { shop.chars[k] = String(c); typing = ""; keys = false; shop.chosen = nil }
                        }
                    small("不用") { shop.chars[k] = "" }
                    small("切开") { shop.split() }
                    small("并下一个") { shop.merge() }
                }
                .padding(.horizontal, 20).frame(height: 56).sheet()
            }
        }
    }

    private func small(_ t: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Text(t).font(Kit.font(17)).foregroundStyle(Kit.red).fixedSize().frame(maxWidth: .infinity).frame(height: 50).contentShape(.rect) }.buttonStyle(Press()).accessibilityIdentifier(t)
    }

    private var naming: some View {
        VStack(alignment: .leading, spacing: 18) {
            TextField("", text: $shop.name, prompt: Text("我的字，最多八个字").foregroundStyle(Kit.ink.opacity(0.55))).font(Kit.font(22)).accessibilityIdentifier("名字")
                .padding(.vertical, 10).overlay(alignment: .bottom) { Rectangle().fill(Kit.ink.opacity(0.3)).frame(height: 0.5) }
            Text("\(shop.good) 个字是照片里的，别的字借最像的字体。碑帖和招牌上的字，留着自己写着玩；要拿去卖东西，先问问写字的人。").font(Kit.font(14)).foregroundStyle(Kit.ink.opacity(0.68))
        }.padding(.horizontal, 24)
    }
}

/// 照片上四个能拖的角
struct QuadView: View {
    let photo: CGImage
    @Binding var quad: [CGPoint]
    @State private var held: (Int, CGPoint)?

    var body: some View {
        GeometryReader { g in
            let k = min(g.size.width / Double(photo.width), g.size.height / Double(photo.height)), w = Double(photo.width) * k, h = Double(photo.height) * k, x0 = (g.size.width - w) / 2
            let p = quad.map { CGPoint(x: x0 + $0.x * w, y: $0.y * h) }
            ZStack(alignment: .topLeading) {
                Image(decorative: photo, scale: 1).resizable().frame(width: w, height: h).offset(x: x0)
                Path { a in a.addRect(CGRect(x: x0, y: 0, width: w, height: h)); a.addLines(p); a.closeSubpath() }.fill(.black.opacity(0.42), style: FillStyle(eoFill: true))
                Path { a in a.addLines(p); a.closeSubpath() }.stroke(Color(red: 0.96, green: 0.92, blue: 0.84), lineWidth: 1.5)
                ForEach(0..<4, id: \.self) { i in
                    Circle().fill(Kit.red).frame(width: 18, height: 18).overlay(Circle().strokeBorder(Color(red: 0.96, green: 0.92, blue: 0.84), lineWidth: 2))
                        .frame(width: 56, height: 56).contentShape(.circle).position(p[i])
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("照片")).onChanged { v in
                            let from = held?.0 == i ? held!.1 : quad[i]; if held?.0 != i { held = (i, from) }
                            var q = quad; q[i] = CGPoint(x: min(1, max(0, from.x + v.translation.width / w)), y: min(1, max(0, from.y + v.translation.height / h)))
                            if Self.square(q) { quad = q }
                        }.onEnded { _ in held = nil })
                        .accessibilityElement().accessibilityLabel(["左上角", "右上角", "右下角", "左下角"][i])
                }
            }.coordinateSpace(.named("照片"))
        }
    }

    /// 四个角不能交叉，也不能缩成一点
    static func square(_ q: [CGPoint]) -> Bool {
        (0..<4).allSatisfy { i in let a = q[i], b = q[(i + 1) % 4], c = q[(i + 2) % 4]; return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) > 0.004 }
    }
}
