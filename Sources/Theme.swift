import Foundation

/// 整个 App 穿哪一身。纸是原来的样子，也是默认；黄金有两面：素（浅）和漆（深），跟着系统换，也能固定一面
struct Theme: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable { case paper, gold }
    enum Side: String, Codable, CaseIterable { case auto, su, qi }
    enum Ground: String, Codable, CaseIterable { case theme, white, black }
    var kind = Kind.paper, side = Side.auto, ground = Ground.theme

    /// 眼前是哪一身：排法看 su，配色看 dark。选了纯白就用浅的配色，选了纯黑就用深的，排法不变
    struct Look: Hashable { let su: Bool, dark: Bool, ground: Ground }
    func look(dark system: Bool) -> Look? {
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
    var material: String { switch ground { case .theme: su ? "su" : "qi"; case .white: "white"; case .black: "black" } }
    /// 书上的字、自己写的字
    var picks: Universe.Picks { Universe.Picks(face: su ? "song" : "duobao", material: material, hand: "kai", skin: su ? nil : "inlaid") }
    /// 漆的题目用多宝颜楷，正文还是宋体；素从头到尾是宋体
    var body: String? { su ? nil : "song" }

    /// 配色，十六进制
    struct Tones: Hashable { let base, ink, mine, dim, icon, panel, foot, button, label, pick, mark: Int; let shade: Double }
    var tones: Tones {
        let base = ground == .white ? 0xFFFFFF : ground == .black ? 0x000000 : su ? 0xFAF7F1 : 0x0D0C0B
        return dark
            ? Tones(base: base, ink: 0xECE3D2, mine: 0xFFF6E4, dim: 0xA89C88, icon: 0xB3A894, panel: ground == .black ? 0x111111 : 0x1B1816, foot: ground == .black ? 0x111111 : 0x131110, button: 0xD9CFBC, label: 0x171412, pick: 0xFFDB98, mark: 0xE3AE5A, shade: 0.19)
            : Tones(base: base, ink: 0x26221E, mine: 0x0F0D0B, dim: 0x6F665D, icon: 0x5B534B, panel: ground == .white ? 0xFFFFFF : 0xFFFDF9, foot: ground == .white ? 0xFFFFFF : 0xFFFDF9, button: 0x38322C, label: 0xFFFFFF, pick: 0xEFD9A8, mark: 0xA8772C, shade: 0.60)
    }
    /// 素的金边四边多厚：上、右、下、左。读到后面，右边慢慢薄下去，左边慢慢厚起来
    static func edge(_ read: Double) -> [Double] { let r = min(1, max(0, read)); return [4, 9 - 3 * r, 4.6, 3 + 3 * r] }
}
