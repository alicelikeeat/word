// 试验：把毛笔字的轮廓交给系统的 Liquid Glass（glassEffect(_:in:)），看它折不折光、化得开化不开。
import SwiftUI
import CoreText

let args = ProcessInfo.processInfo.arguments
func arg(_ k: String, _ d: String) -> String { if let i = args.firstIndex(of: "-" + k), i + 1 < args.count { return args[i + 1] }; return d }

/// 一个字量好的样子。field 是 G×G 的格子，整格宽 PAD 个字身
final class Ink {
    static let G = 192, PAD: CGFloat = 1.8
    let outline: Path                 // 字身为 1，中心在原点
    var sd: [Float], small: [Float], wide: [Float]
    init(_ ch: Character, _ font: CTFont) {
        let G = Ink.G; var u = Array(String(ch).utf16), g = [CGGlyph](repeating: 0, count: u.count)
        CTFontGetGlyphsForCharacters(font, &u, &g, u.count)
        let raw = CTFontCreatePathForGlyph(font, g[0], nil) ?? CGMutablePath(), b = raw.boundingBoxOfPath
        var t = CGAffineTransform(a: 0.01, b: 0, c: 0, d: -0.01, tx: -b.midX * 0.01, ty: b.midY * 0.01)
        let unit = raw.copy(using: &t)!; outline = Path(unit)
        var px = [UInt8](repeating: 0, count: G * G)
        px.withUnsafeMutableBytes { p in
            let c = CGContext(data: p.baseAddress, width: G, height: G, bitsPerComponent: 8, bytesPerRow: G, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            let k = CGFloat(G) / Ink.PAD
            c.translateBy(x: CGFloat(G) / 2, y: CGFloat(G) / 2); c.scaleBy(x: k, y: -k); c.setFillColor(gray: 1, alpha: 1); c.addPath(unit); c.fillPath()
        }
        let a = px.map { Float($0) / 255 }, em = Float(G) / Float(Ink.PAD)
        let i = Ink.edt(a.map { $0 > 0.5 ? 1e9 : 0 }, G), o = Ink.edt(a.map { $0 > 0.5 ? 0 : 1e9 }, G)
        sd = (0 ..< G * G).map { q in (a[q] > 0.02 && a[q] < 0.98 ? a[q] - 0.5 : a[q] > 0.5 ? sqrt(i[q]) - 0.5 : 0.5 - sqrt(o[q])) / em }
        small = Ink.blur(a, G, 3); wide = Ink.blur(a, G, 9)
    }
    static func edt(_ src: [Float], _ n: Int) -> [Float] {
        var f = src
        func line(_ off: Int, _ st: Int) {
            var g = [Float](repeating: 0, count: n), v = [Int](repeating: 0, count: n), z = [Float](repeating: 0, count: n + 1); for q in 0 ..< n { g[q] = f[off + q * st] }
            var k = 0; z[0] = -1e20; z[1] = 1e20
            for q in 1 ..< n { var s: Float = 0; while true { let r = v[k]; s = (g[q] + Float(q * q) - g[r] - Float(r * r)) / Float(2 * (q - r)); if s <= z[k] && k > 0 { k -= 1 } else { break } }; if s <= z[k] { v[k] = q } else { k += 1; v[k] = q; z[k] = s }; z[k + 1] = 1e20 }
            k = 0; for q in 0 ..< n { while z[k + 1] < Float(q) { k += 1 }; let d = Float(q - v[k]); f[off + q * st] = d * d + g[v[k]] }
        }
        for x in 0 ..< n { line(x, n) }; for y in 0 ..< n { line(y * n, 1) }; return f
    }
    static func blur(_ a: [Float], _ n: Int, _ r: Int) -> [Float] {
        var s = a
        for _ in 0 ..< 3 { for (st, ln) in [(1, n), (n, 1)] { var o = s
            for j in 0 ..< n { var sum: Float = 0; let b = j * ln; for i in -r ... r { sum += s[b + min(n - 1, max(0, i)) * st] }
                for i in 0 ..< n { o[b + i * st] = sum / Float(2 * r + 1); sum += s[b + min(n - 1, i + r + 1) * st] - s[b + max(0, i - r) * st] } }
            s = o } }
        return s
    }
    /// 化到 m（0 凝住，1 化没了）时的轮廓：先圆了边角，再连成一滩，最后缩成一滴
    static let steps = 48
    private(set) lazy var ladder: [Path] = (0 ... Ink.steps).map { melt(Float($0) / Float(Ink.steps)) }     // 提前算好四十八级，动的时候只是换一条轮廓
    func melted(_ m: Float) -> Path { ladder[Int((min(1, max(0, m)) * Float(Ink.steps)).rounded())] }
    private func melt(_ m: Float) -> Path {
        if m <= 0.001 { return outline }; if m >= 0.999 { return Path() }
        func ss(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
        let p = ss(0, 0.42, m), q = ss(0.28, 0.8, m), th = 0.23 + 0.43 * ss(0.45, 1, m), G = Ink.G
        var f = [Float](repeating: -1, count: G * G)
        for i in 0 ..< G * G { let x = sd[i] + ((small[i] - 0.40) * 0.115 - sd[i]) * p; f[i] = x + ((wide[i] - th) * 0.26 - x) * q }
        return Ink.contour(f, G)
    }
    /// 等高线，连成一圈一圈
    static func contour(_ f: [Float], _ n: Int) -> Path {
        var next = [Int: Int](), pt = [Int: CGPoint](); let k = PAD / CGFloat(n)
        func key(_ x: Int, _ y: Int, _ v: Bool) -> Int { (y * n + x) * 2 + (v ? 1 : 0) }
        func edge(_ x: Int, _ y: Int, _ v: Bool) -> Int {
            let id = key(x, y, v); if pt[id] == nil { let a = f[y * n + x], b = v ? f[(y + 1) * n + x] : f[y * n + x + 1], t = CGFloat(a / (a - b)); pt[id] = CGPoint(x: (CGFloat(x) + 0.5 + (v ? 0 : t)) * k - PAD / 2, y: (CGFloat(y) + 0.5 + (v ? t : 0)) * k - PAD / 2) }
            return id
        }
        for y in 0 ..< n - 1 { for x in 0 ..< n - 1 {
            let i = y * n + x, c = (f[i] > 0 ? 8 : 0) | (f[i + 1] > 0 ? 4 : 0) | (f[i + n + 1] > 0 ? 2 : 0) | (f[i + n] > 0 ? 1 : 0); if c == 0 || c == 15 { continue }
            let T = { edge(x, y, false) }, R = { edge(x + 1, y, true) }, B = { edge(x, y + 1, false) }, L = { edge(x, y, true) }
            switch c { // 里面在行进方向的右手
            case 1: next[B()] = L(); case 2: next[R()] = B(); case 3: next[R()] = L(); case 4: next[T()] = R()
            case 5: next[T()] = L(); next[B()] = R(); case 6: next[T()] = B(); case 7: next[T()] = L(); case 8: next[L()] = T()
            case 9: next[B()] = T(); case 10: next[L()] = B(); next[R()] = T(); case 11: next[R()] = T(); case 12: next[L()] = R()
            case 13: next[B()] = R(); default: next[L()] = B() }
        } }
        var path = Path()
        while let s = next.keys.first { var ring = [CGPoint](), a = s; while let b = next.removeValue(forKey: a) { ring.append(pt[a]!); a = b }
            if ring.count > 5 { let c = ring.count; path.move(to: mid(ring[c - 1], ring[0])); for i in 0 ..< c { path.addQuadCurve(to: mid(ring[i], ring[(i + 1) % c]), control: ring[i]) }; path.closeSubpath() } }
        return path
    }
    static func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
}
struct Stroke: Shape {
    let p: Path
    func path(in r: CGRect) -> Path { p.applying(CGAffineTransform(a: r.width, b: 0, c: 0, d: r.height, tx: r.midX, ty: r.midY)) }
}
@MainActor enum Store {
    static let font: CTFont = { let u = Bundle.main.url(forResource: "ma", withExtension: "ttf")!, d = CTFontManagerCreateFontDescriptorsFromURL(u as CFURL) as! [CTFontDescriptor]; return CTFontCreateWithFontDescriptor(d[0], 100, nil) }()
    static var all = [Character: Ink]()
    static func ink(_ c: Character) -> Ink { if let i = all[c] { return i }; let i = Ink(c, font); all[c] = i; return i }
}
@MainActor func glass() -> Glass { switch arg("glass", "clear") { case "regular": .regular; case "white": .clear.tint(.white.opacity(Double(arg("w", "0.28"))!)); default: .clear } }

/// 一个玻璃字
struct Letter: View {
    let c: Character, s: CGFloat, m: Float
    var body: some View { Rectangle().fill(.clear).frame(width: s, height: s).glassEffect(glass(), in: Stroke(p: Store.ink(c).melted(m))) }
}
struct Page: View {
    let mode = arg("mode", "still"), frozen = Double(arg("t", "-1"))!
    @State private var from = Date.now
    @State private var on = 0
    @State private var ready = false
    let rate = Double(arg("rate", "1"))!
    let lines = [Array("应似飞鸿踏雪泥"), Array("泥上偶然留指爪")]
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, step = min(82, (h - 230) / 7), s = step * 0.92
            ZStack {
                if let i = UIImage(named: arg("scene", "shan") + ".jpg") { Image(uiImage: i).resizable().aspectRatio(contentMode: .fill).frame(width: w, height: h).clipped() }
                if mode == "still" {
                    GlassEffectContainer(spacing: 0) { ZStack {
                        Letter(c: "鸿", s: 210, m: 0).position(x: 118, y: h * 0.40)
                        ForEach(0 ..< 7, id: \.self) { k in Letter(c: lines[0][k], s: s, m: 0).position(x: w - 58, y: 130 + CGFloat(k) * step) }
                        ForEach(0 ..< 3, id: \.self) { k in Letter(c: "空", s: 92, m: [0.22, 0.5, 0.74][k]).position(x: 58 + CGFloat(k) * 92, y: h * 0.72) }
                    } }
                } else if mode == "system" {                        // 系统自己的出现和消失
                    GlassEffectContainer(spacing: 14) { ZStack {
                        ForEach(0 ..< 7, id: \.self) { k in if k <= on && k > on - 4 { Letter(c: lines[0][k], s: s, m: 0).glassEffectTransition(.materialize).position(x: w * 0.62, y: 130 + CGFloat(k) * step) } }
                    } }.task { for i in 0 ..< 11 { try? await Task.sleep(for: .seconds(0.7)); withAnimation(.smooth(duration: 1.2)) { on = i } } }
                } else if !ready {
                    Color.clear.onAppear { for l in lines { for c in l { _ = Store.ink(c).ladder } }; from = .now; ready = true }
                } else {                                             // 自己算的化开
                    TimelineView(.animation) { tl in
                        let t = frozen >= 0 ? frozen : tl.date.timeIntervalSince(from) * rate - 0.4
                        GlassEffectContainer(spacing: 0) { ZStack {
                            ForEach(0 ..< 14, id: \.self) { i in
                                let f = i / 7, k = i % 7, born = Double(i) * 0.42 + Double(f) * 0.5, m = amount(t - born)
                                if m < 0.999 { Letter(c: lines[f][k], s: s, m: m).position(x: w - 92 - CGFloat(f) * 130, y: 130 + CGFloat(k) * step) }
                            }
                        } }
                    }
                }
            }
        }.ignoresSafeArea().statusBarHidden().persistentSystemOverlays(.hidden)
    }
    func amount(_ a: Double) -> Float { func e(_ x: Double) -> Float { let t = Float(min(1, max(0, x))); return t * t * (3 - 2 * t) }; return a < 3.4 ? 1 - e(a / 1.1) : e((a - 3.4) / 2.2) }
}
@main struct EtherApp: App { var body: some Scene { WindowGroup { Page() } } }
