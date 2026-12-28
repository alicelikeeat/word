import SwiftUI
import UIKit

/// 琉璃字：把一个毛笔字的轮廓交给系统的 Liquid Glass。化开的样子提前算好三十二级，动的时候只换一条轮廓
final class Melt: @unchecked Sendable {
    static let steps = 32
    private static let side = 128, pad: CGFloat = 1.8, em = CGFloat(side) / pad
    /// 字身为 1，中心在原点。第 0 级是凝住的字，最后一级化没了
    let paths: [Path]
    /// 从哪一级起就化没了。标点小，早早就没了：空的轮廓不能交给系统的玻璃
    let over: Int

    /// 离笔画边多远：里面是正的。边上那一圈照灰度算，才不会有锯齿
    static func edge(_ v: Float, _ inside: Float, _ outside: Float) -> Float {
        if v > 0.02, v < 0.98 { return v - 0.5 }
        return v > 0.5 ? inside.squareRoot() - 0.5 : 0.5 - outside.squareRoot()
    }

    init(_ c: Character, _ font: UIFont) {
        let n = Self.side, whole = Self.outline(c, font), f = CGAffineTransform(a: Self.em, b: 0, c: 0, d: -Self.em, tx: CGFloat(n) / 2, ty: CGFloat(n) / 2)
        var raw = [UInt8](repeating: 0, count: n * n)
        raw.withUnsafeMutableBytes { p in
            guard let g = CGContext(data: p.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            g.concatenate(f); g.setFillColor(gray: 1, alpha: 1); g.addPath(whole); g.fillPath()
        }
        let a: [Float] = raw.map { Float($0) / 255 }, em = Float(Self.em)
        var i1: [Float] = a.map { $0 > 0.5 ? 1e12 : 0 }, o1: [Float] = a.map { $0 > 0.5 ? 0 : 1e12 }, t = [Float](repeating: 0, count: n * n), small = a, wide = a
        relief_edt(&i1, Int32(n)); relief_edt(&o1, Int32(n)); relief_blur(&small, Int32(n), 2.3, &t); relief_blur(&wide, Int32(n), 6.3, &t)
        var sd = [Float](repeating: 0, count: n * n)
        for q in 0..<n * n { sd[q] = Self.edge(a[q], i1[q], o1[q]) / em }
        func ss(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
        var all = [Path(whole)], f1 = [Float](repeating: -1, count: n * n)
        for k in 1..<Self.steps {
            // 先圆了边角，再连成一滩，最后缩成一滴
            let m: Float = Float(k) / Float(Self.steps) * 0.82, p = ss(0, 0.42, m), q = ss(0.28, 0.8, m), th: Float = 0.23 + 0.43 * ss(0.45, 1, m)
            for i in 0..<n * n {
                let round: Float = (small[i] - 0.40) * 0.115, pool: Float = (wide[i] - th) * 0.26
                let x: Float = sd[i] + (round - sd[i]) * p
                f1[i] = x + (pool - x) * q
            }
            all.append(Self.contour(f1, n))
        }
        all.append(Path()); paths = all
        over = all.firstIndex { $0.isEmpty || $0.boundingRect.width < 0.02 || $0.boundingRect.height < 0.02 } ?? all.count
    }

    /// 和墨、金的小图同一套位置：字居中，标点照原来的地方
    private static func outline(_ c: Character, _ font: UIFont) -> CGPath {
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: String(c), attributes: [.font: font.withSize(92)])), p = CGMutablePath()
        for r in CTLineGetGlyphRuns(l) as! [CTRun] {
            let f = (CTRunGetAttributes(r) as NSDictionary)[kCTFontAttributeName] as! CTFont, n = CTRunGetGlyphCount(r); var g = [CGGlyph](repeating: 0, count: n), at = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(r, CFRange(), &g); CTRunGetPositions(r, CFRange(), &at)
            for i in 0..<n { if let o = CTFontCreatePathForGlyph(f, g[i], nil) { p.addPath(o, transform: CGAffineTransform(translationX: at[i].x, y: at[i].y)) } }
        }
        let b = p.boundingBoxOfPath, mark = AirView.marks.contains(c), adv = CTLineGetTypographicBounds(l, nil, nil, nil); guard !b.isNull else { return p }
        var t = CGAffineTransform(a: 0.01, b: 0, c: 0, d: -0.01, tx: mark ? CGFloat(-adv * 0.005) : -b.midX * 0.01, ty: mark ? 0.38 : b.midY * 0.01)
        return p.copy(using: &t) ?? p
    }

    /// 等高线，连成一圈一圈
    private static func contour(_ f: [Float], _ n: Int) -> Path {
        var next = [Int32](repeating: -1, count: n * n * 2), from: [Int] = []
        func link(_ a: Int, _ b: Int) { next[a] = Int32(b); from.append(a) }
        for y in 0..<n - 1 { for x in 0..<n - 1 {
            let i = y * n + x; var c = 0
            if f[i] > 0 { c |= 8 }; if f[i + 1] > 0 { c |= 4 }; if f[i + n + 1] > 0 { c |= 2 }; if f[i + n] > 0 { c |= 1 }
            if c == 0 || c == 15 { continue }
            let T = i * 2, R = (i + 1) * 2 + 1, B = (i + n) * 2, L = i * 2 + 1
            switch c {                                                  // 里面在行进方向的右手
            case 1: link(B, L); case 2: link(R, B); case 3: link(R, L); case 4: link(T, R)
            case 5: link(T, L); link(B, R); case 6: link(T, B); case 7: link(T, L); case 8: link(L, T)
            case 9: link(B, T); case 10: link(L, B); link(R, T); case 11: link(R, T); case 12: link(L, R)
            case 13: link(B, R); default: link(L, B) }
        } }
        func at(_ e: Int) -> CGPoint {
            let i = e / 2, v = e & 1, a = f[i], b = f[v == 1 ? i + n : i + 1], t = CGFloat(a / (a - b)), h = CGFloat(n) / 2 - 0.5
            var x = CGFloat(i % n) - h, y = CGFloat(i / n) - h
            if v == 1 { y += t } else { x += t }
            return CGPoint(x: x / em, y: y / em)
        }
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        var path = Path()
        for s in from where next[s] >= 0 {
            var ring: [CGPoint] = [], a = s, odd = false
            while next[a] >= 0 { let b = Int(next[a]); next[a] = -1; if !odd { ring.append(at(a)) }; odd.toggle(); a = b }          // 隔一点取一点，够圆滑，也省一半
            guard ring.count > 3 else { continue }; let c = ring.count
            path.move(to: mid(ring[c - 1], ring[0])); for i in 0..<c { path.addQuadCurve(to: mid(ring[i], ring[(i + 1) % c]), control: ring[i]) }; path.closeSubpath()
        }
        return path
    }
}

/// 一个琉璃字这一刻的样子
struct Drop: Identifiable, Equatable, Codable { let id: Int, text: String; var char: Character { text.first ?? " " }; var x: Double, y: Double, size: Double, step: Int, fade: Double }

struct Molten: Shape {
    let path: Path
    func path(in r: CGRect) -> Path { path.applying(CGAffineTransform(a: r.width, b: 0, c: 0, d: r.height, tx: r.midX, ty: r.midY)) }
}

#if DEBUG
/// 查琉璃为什么断。画之前先把要画的记进文件；断了以后再开，一个一个、一级一级地重画
enum GlassTrace {
    static let on = ProcessInfo.processInfo.arguments.contains("-tracedrops")
    static let file = URL.documentsDirectory.appending(path: "琉璃.json")
    private nonisolated(unsafe) static var all: [[Drop]] = []
    static func note(_ d: [Drop]) { guard on else { return }; all.append(d); if all.count > 4 { all.removeFirst() }; try? JSONEncoder().encode(all).write(to: file) }
    static var last: [[Drop]] { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([[Drop]].self, from: $0) } ?? [] }
    /// -glassy 第几回 第几个（-1 是全部）
    static let ask: (Int, Int)? = { let a = ProcessInfo.processInfo.arguments; return a.firstIndex(of: "-glassy").flatMap { $0 + 2 < a.count ? (Int(a[$0 + 1]) ?? 0, Int(a[$0 + 2]) ?? 0) : nil } }()
}
struct GlassProbe: View {
    private let all = GlassTrace.last
    @State private var go = false
    var body: some View {
        let (r, n) = GlassTrace.ask ?? (0, 0), state = r < all.count ? all[all.count - 1 - r] : [], some = n < 0 ? state : n < state.count ? [state[n]] : []
        let words = "回数 \(all.count) 个数 \(state.count) " + some.map { d in let p = Melt(d.char, Multiverse.face("mashan").font(60)), q = p.paths[d.step], b = q.boundingRect; var k = 0; q.forEach { _ in k += 1 }; return "\(d.text) 级\(d.step)/\(p.over) 节\(k) 框\(String(format: "%.3f %.3f %.3f %.3f", b.minX, b.minY, b.width, b.height)) 在\(Int(d.x)),\(Int(d.y)) 大\(d.size) 淡\(d.fade)" }.joined(separator: "；")
        ZStack {
            LinearGradient(colors: [.blue, .orange], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            if go { GlassEffectContainer(spacing: 0) { ZStack { Color.clear; ForEach(some) { d in Rectangle().fill(.clear).frame(width: d.size, height: d.size).glassEffect(.clear.tint(.white.opacity(0.24)), in: Molten(path: Melt(d.char, Multiverse.face("mashan").font(60)).paths[d.step])).opacity(d.fade).position(x: d.x, y: d.y) } } }.ignoresSafeArea() }
            Text(words).font(.system(size: 8)).accessibilityIdentifier("琉璃探头").frame(maxHeight: .infinity, alignment: .bottom)
        }.task { try? await Task.sleep(for: .seconds(4)); go = true }
    }
}
#endif

/// 眼前的几个琉璃字。只有哪个字真的变了才换，全停住就一点不动
struct AirGlass: View {
    let air: Air
    #if DEBUG
    static let way: String = { let a = ProcessInfo.processInfo.arguments; return a.firstIndex(of: "-glassway").flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } ?? "A" }()
    #else
    static let way = "A"
    #endif
    private func one(_ d: Drop, _ m: Melt) -> some View {
        Rectangle().fill(.clear).frame(width: d.size, height: d.size).glassEffect(.clear.tint(.white.opacity(air.scene.tint)), in: Molten(path: m.paths[d.step])).opacity(d.fade).position(x: d.x, y: d.y)
    }
    private static let speck = Path(ellipseIn: CGRect(x: -0.1, y: -0.1, width: 0.2, height: 0.2))
    @ViewBuilder private var all: some View { ForEach(air.drops) { d in if let m = air.melts[d.char] { one(d, m) } } }
    var body: some View {
        Group {
            switch Self.way {
            case "B":            // 位子一直是那么多，没字的位子放在屏幕外
                let who = Dictionary(air.drops.map { ($0.id % 64, $0) }, uniquingKeysWith: { a, _ in a })
                GlassEffectContainer(spacing: 0) { ZStack { Color.clear; ForEach(0..<64, id: \.self) { i in let d = who[i], m = d.flatMap { air.melts[$0.char] }
                    Rectangle().fill(.clear).frame(width: d?.size ?? 10, height: d?.size ?? 10).glassEffect(.clear.tint(.white.opacity(air.scene.tint)), in: Molten(path: m.map { $0.paths[d!.step] } ?? Self.speck)).position(x: m == nil ? -200 : d!.x, y: m == nil ? -200 : d!.y) } } }
            case "C": ZStack { Color.clear; all }             // 一个字一块玻璃，不合在一起
            case "D": GlassEffectContainer(spacing: 0) { ZStack { Color.clear; all } }.id(air.drops.count)
            case "E": GlassEffectContainer(spacing: 0) { ZStack { Color.clear; ForEach(air.drops) { d in if let m = air.melts[d.char] { Rectangle().fill(.clear).frame(width: d.size, height: d.size).glassEffect(.clear, in: Molten(path: m.paths[d.step])).position(x: d.x, y: d.y) } } } }          // 不染色、不调淡
            case "F":            // 满屏一块玻璃，形状是所有的字
                Rectangle().fill(.clear).glassEffect(.clear.tint(.white.opacity(air.scene.tint)), in: Whole(path: air.drops.reduce(into: Path()) { p, d in if let m = air.melts[d.char] { p.addPath(m.paths[d.step], transform: CGAffineTransform(translationX: d.x, y: d.y).scaledBy(x: d.size, y: d.size)) } }))
            default: GlassEffectContainer(spacing: 0) { ZStack { Color.clear; all } }
            }
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// 已经按屏幕上的位置排好的形状
struct Whole: Shape { let path: Path; func path(in _: CGRect) -> Path { path } }
