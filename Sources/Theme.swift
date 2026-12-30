import Foundation

/// 整个 App 穿哪一身。纸是原来的样子，也是默认；黄金有两面：素（浅）和漆（深）；玻璃也有两面：书页（浅）和夜光（深）。都跟着系统换，也能固定一面
struct Theme: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable { case paper, glass, gold }
    enum Side: String, Codable, CaseIterable { case auto, su, qi }
    enum Pane: String, Codable, CaseIterable { case auto, page, dusk }
    enum Ground: String, Codable, CaseIterable { case theme, white, black }
    var kind = Kind.paper, side = Side.auto, pane = Pane.auto, ground = Ground.theme

    /// 眼前是哪一身：排法看 su，配色看 dark。选了纯白就用浅的配色，选了纯黑就用深的，排法不变
    /// su：横着排的那一面，黄金里是素，玻璃里是书页
    struct Look: Hashable { let su: Bool, dark: Bool, ground: Ground; var glass = false }
    func look(dark system: Bool) -> Look? {
        if kind == .glass {
            // 固定用书页、系统又是深色时，底是黑的，排法还是书页
            let page = pane == .auto ? !system : pane == .page
            return Look(su: page, dark: ground == .theme ? !page || system : ground == .black, ground: ground, glass: true)
        }
        guard kind == .gold else { return nil }
        let su = side == .auto ? !system : side == .su
        return Look(su: su, dark: ground == .theme ? !su : ground == .black, ground: ground)
    }

    // 存着的认不出来就当是纸，旧用户升级上来也停在纸
    private static let key = "theme"
    static func load(_ d: UserDefaults = .standard) -> Theme { d.data(forKey: key).flatMap { try? JSONDecoder().decode(Theme.self, from: $0) } ?? Theme() }
    func keep(_ d: UserDefaults = .standard) { d.set(try? JSONEncoder().encode(self), forKey: Self.key) }
}

extension Theme.Look {
    /// 底在材质库里的名字
    var material: String {
        switch ground {
        case .white: return "white"
        case .black: return "black"
        case .theme: if glass { return !su ? "dusk" : dark ? "black" : "white" }; return su ? "su" : "qi"
        }
    }
    /// 书上的字、自己写的字
    var picks: Universe.Picks { Universe.Picks(face: su ? "song" : "duobao", material: material, hand: "kai", skin: su || glass ? nil : "inlaid") }
    /// 漆的题目用多宝颜楷，正文还是宋体；素从头到尾是宋体
    var body: String? { su ? nil : "song" }

    /// 配色，十六进制
    /// 玻璃里只有系统的黑白：字、次要的字、记号
    private var clear: Tones {
        let ink = dark ? 0xFFFFFF : 0x000000, back = dark ? 0x000000 : 0xFFFFFF
        return Tones(base: back, ink: ink, mine: ink, dim: dark ? 0xBFBFBF : 0x6C6C70, icon: ink, panel: back, foot: back, button: ink, label: back, pick: ink, mark: ink, shade: 0)
    }
    struct Tones: Hashable { let base, ink, mine, dim, icon, panel, foot, button, label, pick, mark: Int; let shade: Double }
    var tones: Tones {
        if glass { return clear }
        let base = ground == .white ? 0xFFFFFF : ground == .black ? 0x000000 : su ? 0xFAF7F1 : 0x0D0C0B
        return dark
            ? Tones(base: base, ink: 0xECE3D2, mine: 0xFFF6E4, dim: 0xA89C88, icon: 0xB3A894, panel: ground == .black ? 0x111111 : 0x1B1816, foot: ground == .black ? 0x111111 : 0x131110, button: 0xD9CFBC, label: 0x171412, pick: 0xFFDB98, mark: 0xE3AE5A, shade: 0.19)
            : Tones(base: base, ink: 0x26221E, mine: 0x0F0D0B, dim: 0x6F665D, icon: 0x5B534B, panel: ground == .white ? 0xFFFFFF : 0xFFFDF9, foot: ground == .white ? 0xFFFFFF : 0xFFFDF9, button: 0x38322C, label: 0xFFFFFF, pick: 0xEFD9A8, mark: 0xA8772C, shade: 0.60)
    }
    /// 素的金边四边多厚：上、右、下、左。读到后面，右边慢慢薄下去，左边慢慢厚起来
    static func edge(_ read: Double) -> [Double] { let r = min(1, max(0, read)); return [4, 9 - 3 * r, 4.6, 3 + 3 * r] }
}

/// 一张图里最大的一块颜色是什么色相（OKLCH 的角度）。几乎没有颜色的回答 nil
enum Hue {
    static func main(_ px: [SIMD3<Float>]) -> Float? {
        var bins = [Float](repeating: 0, count: 36), all: Float = 0
        for p in px {
            guard let (c, h) = polar(p), c > 0.035 else { continue }          // 灰的不算；特别艳的也不多算
            let w = min(c, 0.12); bins[min(35, Int(h / 10))] += w; all += w
        }
        guard all > Float(px.count) * 0.0014 else { return nil }
        // 一块颜色常跨两三格：连着三格一起比，再取它们的中心
        func three(_ i: Int) -> Float { bins[(i + 35) % 36] + bins[i] + bins[(i + 1) % 36] }
        var best = 0
        for i in 1..<36 where three(i) > three(best) { best = i }
        let left: Float = bins[(best + 35) % 36], right: Float = bins[(best + 1) % 36], sum: Float = max(1e-6, three(best))
        let h: Float = Float(best * 10 + 5) + (right - left) / sum * 10
        return h < 0 ? h + 360 : h >= 360 ? h - 360 : h
    }
    /// 一个颜色有多浓、是哪个色相
    private static func polar(_ p: SIMD3<Float>) -> (Float, Float)? {
        func lin(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { let m = a * b; return m.x + m.y + m.z }
        let rgb = SIMD3<Float>(lin(p.x), lin(p.y), lin(p.z))
        let l: Float = pow(max(0, dot(rgb, SIMD3(0.4122214708, 0.5363325363, 0.0514459929))), 1 / 3)
        let m: Float = pow(max(0, dot(rgb, SIMD3(0.2119034982, 0.6806995451, 0.1073969566))), 1 / 3)
        let s: Float = pow(max(0, dot(rgb, SIMD3(0.0883024619, 0.2817188376, 0.6299787005))), 1 / 3)
        let lms = SIMD3<Float>(l, m, s)
        let a = dot(lms, SIMD3(1.9779984951, -2.4285922050, 0.4505937099)), b = dot(lms, SIMD3(0.0259040371, 0.7827717662, -0.8086757660))
        var h: Float = atan2(b, a) * 180 / .pi; if h < 0 { h += 360 }
        return ((a * a + b * b).squareRoot(), h)
    }
}
