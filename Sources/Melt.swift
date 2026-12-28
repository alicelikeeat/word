import SwiftUI
import UIKit

/// 琉璃字：把一个毛笔字的轮廓交给系统的 Liquid Glass。化开的样子提前算好三十二级，动的时候只换一条轮廓
final class Melt: @unchecked Sendable {
    static let steps = 32
    private static let side = 128, pad: CGFloat = 1.8, em = CGFloat(side) / pad
    /// 字身为 1，中心在原点。第 0 级是凝住的字，最后一级化没了
    let paths: [Path]

    init(_ c: Character, _ font: UIFont) {
        let n = Self.side, whole = Self.outline(c, font), f = CGAffineTransform(a: Self.em, b: 0, c: 0, d: -Self.em, tx: CGFloat(n) / 2, ty: CGFloat(n) / 2)
        var raw = [UInt8](repeating: 0, count: n * n)
        raw.withUnsafeMutableBytes { p in
            guard let g = CGContext(data: p.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            g.concatenate(f); g.setFillColor(gray: 1, alpha: 1); g.addPath(whole); g.fillPath()
        }
        let a = raw.map { Float($0) / 255 }, em = Float(Self.em); var i1 = a.map { $0 > 0.5 ? Float(1e12) : 0 }, o1 = a.map { $0 > 0.5 ? Float(0) : 1e12 }, t = [Float](repeating: 0, count: n * n), small = a, wide = a
        relief_edt(&i1, Int32(n)); relief_edt(&o1, Int32(n)); relief_blur(&small, Int32(n), 2.3, &t); relief_blur(&wide, Int32(n), 6.3, &t)
        let sd = (0..<n * n).map { q in (a[q] > 0.02 && a[q] < 0.98 ? a[q] - 0.5 : a[q] > 0.5 ? i1[q].squareRoot() - 0.5 : 0.5 - o1[q].squareRoot()) / em }
        func ss(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
        var all = [Path(whole)], f1 = [Float](repeating: -1, count: n * n)
        for k in 1..<Self.steps {
            // 先圆了边角，再连成一滩，最后缩成一滴
            let m = Float(k) / Float(Self.steps) * 0.82, p = ss(0, 0.42, m), q = ss(0.28, 0.8, m), th = 0.23 + 0.43 * ss(0.45, 1, m)
            for i in 0..<n * n { let x = sd[i] + ((small[i] - 0.40) * 0.115 - sd[i]) * p; f1[i] = x + ((wide[i] - th) * 0.26 - x) * q }
            all.append(Self.contour(f1, n))
        }
        all.append(Path()); paths = all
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
            let i = y * n + x, c = (f[i] > 0 ? 8 : 0) | (f[i + 1] > 0 ? 4 : 0) | (f[i + n + 1] > 0 ? 2 : 0) | (f[i + n] > 0 ? 1 : 0); if c == 0 || c == 15 { continue }
            let T = i * 2, R = (i + 1) * 2 + 1, B = (i + n) * 2, L = i * 2 + 1
            switch c {                                                  // 里面在行进方向的右手
            case 1: link(B, L); case 2: link(R, B); case 3: link(R, L); case 4: link(T, R)
            case 5: link(T, L); link(B, R); case 6: link(T, B); case 7: link(T, L); case 8: link(L, T)
            case 9: link(B, T); case 10: link(L, B); link(R, T); case 11: link(R, T); case 12: link(L, R)
            case 13: link(B, R); default: link(L, B) }
        } }
        func at(_ e: Int) -> CGPoint {
            let i = e / 2, v = e & 1, a = f[i], b = f[v == 1 ? i + n : i + 1], t = CGFloat(a / (a - b)), x = CGFloat(i % n) + 0.5, y = CGFloat(i / n) + 0.5, h = CGFloat(n) / 2
            return CGPoint(x: (x + (v == 1 ? 0 : t) - h) / em, y: (y + (v == 1 ? t : 0) - h) / em)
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
struct Drop: Identifiable, Equatable { let id: Int, char: Character; var x: Double, y: Double, size: Double, step: Int, fade: Double }

struct Molten: Shape {
    let path: Path
    func path(in r: CGRect) -> Path { path.applying(CGAffineTransform(a: r.width, b: 0, c: 0, d: r.height, tx: r.midX, ty: r.midY)) }
}

/// 眼前的几个琉璃字。只有哪个字真的变了才换，全停住就一点不动
struct AirGlass: View {
    let air: Air
    var body: some View {
        GlassEffectContainer(spacing: 0) {
            ZStack {
                Color.clear
                ForEach(air.drops) { d in
                    if let m = air.melts[d.char] {
                        Rectangle().fill(.clear).frame(width: d.size, height: d.size).glassEffect(.clear.tint(.white.opacity(air.scene.tint)), in: Molten(path: m.paths[d.step])).opacity(d.fade).position(x: d.x, y: d.y)
                    }
                }
            }
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}
