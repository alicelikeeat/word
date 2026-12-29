// 小样：空灵模式的琉璃字。现在的样子，和不染色的几种，放在同样的景上比
import SwiftUI
import CoreText

enum Kind: Int, CaseIterable { case now, standard, bright, clear, bigBright, bigClear, plate }

/// 几个字拼成一条轮廓，交给一整块系统玻璃。fat 是把笔画加粗多少个字身
struct Words: Shape {
    let cols: [String], size: CGFloat, fat: CGFloat
    func path(in r: CGRect) -> Path {
        let p = CGMutablePath(), f = CTFontCreateWithName("MaShanZheng-Regular" as CFString, 100, nil), gap = size * 1.45
        for (c, s) in cols.enumerated() {
            let x = r.midX + (CGFloat(cols.count - 1) / 2 - CGFloat(c)) * gap, h = CGFloat(s.count) * size * 1.16
            for (k, ch) in s.enumerated() {
                var u = Array(String(ch).utf16), g = [CGGlyph](repeating: 0, count: u.count); CTFontGetGlyphsForCharacters(f, &u, &g, u.count)
                guard let o = CTFontCreatePathForGlyph(f, g[0], nil) else { continue }
                let b = o.boundingBoxOfPath, q = size / 100
                var t = CGAffineTransform(a: q, b: 0, c: 0, d: -q, tx: x - b.midX * q, ty: r.midY - h / 2 + (CGFloat(k) + 0.5) * size * 1.16 + b.midY * q)
                guard let one = o.copy(using: &t) else { continue }
                let whole = one.normalized(using: .winding)
                p.addPath(fat > 0 ? whole.union(whole.copy(strokingWithWidth: size * fat, lineCap: .round, lineJoin: .round, miterLimit: 1)) : whole)
            }
        }
        return Path(p)
    }
}

struct DropsScreen: View {
    static let scenes: [(String, Bool, Double)] = [("scene-yue", true, 0.24), ("scene-shan", false, 0.34), ("scene-xia", true, 0.28)]
    @State private var n = Int(arg("n", "0")) ?? 0
    @State private var far = false
    var body: some View {
        let s = Self.scenes[(n / Kind.allCases.count) % 3], k = Kind(rawValue: n % Kind.allCases.count)!
        ZStack {
            GeometryReader { g in
                Image(uiImage: UIImage(contentsOfFile: Bundle.main.path(forResource: s.0, ofType: "jpg") ?? "") ?? UIImage()).resizable().scaledToFill()
                    .frame(width: g.size.width + 160, height: g.size.height + 60).clipped().offset(x: far ? -140 : -20, y: far ? -50 : -10)
            }
            .animation(arg("move", "0") == "1" ? Animation.easeInOut(duration: 2.6).repeatForever(autoreverses: true) : nil, value: far)
            words(k, s.2)
            Color.clear.contentShape(.rect).onTapGesture { n += 1 }.accessibilityIdentifier("下一个")
        }
        .ignoresSafeArea().statusBarHidden().persistentSystemOverlays(.hidden).environment(\.colorScheme, s.1 ? .dark : .light).preferredColorScheme(s.1 ? .dark : .light)
        .onAppear { if arg("move", "0") == "1" { far = true } }
    }
    @ViewBuilder private func words(_ k: Kind, _ tint: Double) -> some View {
        let small = Words(cols: ["月色入户", "欣然起行"], size: 78, fat: 0), big = Words(cols: ["月色"], size: 250, fat: 0.055)
        switch k {
        case .now: Rectangle().fill(.clear).glassEffect(.clear.tint(.white.opacity(tint)), in: small)
        case .standard: Rectangle().fill(.clear).glassEffect(.regular, in: small)
        case .clear: Rectangle().fill(.clear).glassEffect(.clear, in: small)
        case .bright: Rectangle().fill(.clear).glassEffect(.regular, in: small).environment(\.colorScheme, .light)
        case .bigBright: Rectangle().fill(.clear).glassEffect(.regular, in: big).environment(\.colorScheme, .light)
        case .bigClear: Rectangle().fill(.clear).glassEffect(.clear, in: big)
        case .plate:
            HStack(spacing: 34) { ForEach(["欣然起行", "月色入户"], id: \.self) { s in VStack(spacing: 6) { ForEach(Array(s), id: \.self) { Text(String($0)).font(.custom("MaShanZheng-Regular", size: 74)) } } } }
                .foregroundStyle(.primary).padding(.horizontal, 44).padding(.vertical, 38).glassEffect(.regular, in: .rect(cornerRadius: 44))
        }
    }
}
