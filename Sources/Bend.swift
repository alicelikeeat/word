import Foundation

/// 纸是弯着的：简册两头卷起来，经折装一折折立起来，册页往上掀。这里算纸上一点在屏幕哪里，和反过来。
/// 坐标都是屏幕上的点（宽 402、高 874），已经减掉滑过的距离。Bend.metal 里有一份一样的，改一处要两处一起改
enum Bend: Equatable {
    case flat
    /// 简册。near、far：读的方向上，开头那一边、末尾那一边卷不卷（没有简的那边不卷）。across：横过来排，上下卷
    case curl(near: Bool, far: Bool, across: Bool)
    /// 经折装。at：滑到第几折，整数就是停在正中一折。across：上下折
    case fold(at: CGFloat, across: Bool)

    static let eye: CGFloat = 1500, leaf: CGFloat = 268
    /// 横排的一折多高
    static var high: CGFloat = 395

    // MARK: 简册

    private static func radius(_ across: Bool) -> CGFloat { across ? 70 : 78 }
    /// 离边 c 的地方转过了多少；到 1.45 就看不见了
    static func turn(_ c: CGFloat, _ r: CGFloat) -> CGFloat { min(1.45, max(0, (r - c) / r)) }
    private static func shrink(_ t: CGFloat, _ r: CGFloat) -> CGFloat { eye / (eye + 1.5 * r * (1 - cos(t))) }
    /// 沿着读的方向的那一维。横排时 62 到 778 是整册
    private static func rim(_ v: CGFloat, _ across: Bool) -> (lo: CGFloat, hi: CGFloat) { across ? (62, 778) : (0, 402) }

    // MARK: 经折装

    /// 立起来几分
    static func lift(_ at: CGFloat) -> CGFloat { (1.2 + 15 * sin(.pi * (at - at.rounded(.down)))) * .pi / 180 }
    /// 离近的那道折痕多远，0 到 1。n 是第几折，p 是在这一折里走了几分（往后读的方向）
    static func away(_ n: Int, _ p: CGFloat) -> CGFloat { n % 2 == 0 ? p : 1 - p }

    // MARK: 来回

    /// 纸到屏幕
    func out(_ p: CGPoint) -> CGPoint {
        switch self {
        case .flat: return p
        case .curl(let near, let far, let across):
            let r = Self.radius(across), v = across ? p.y : p.x, w = across ? p.x : p.y, e = Self.rim(v, across), mid: CGFloat = across ? 201 : 420
            // 竖着读，开头在右；横着读，开头在上
            let lo = across ? near : far, hi = across ? far : near
            let a = v - e.lo, b = e.hi - v, low = a < b
            guard low ? lo : hi else { return p }
            let c = min(a, b); guard c < r else { return p }
            let t = Self.turn(c, r), s = r * (1 - sin(t)), k = Self.shrink(t, r), v1 = low ? e.lo + s : e.hi - s, w1 = mid + (w - mid) * k
            return across ? CGPoint(x: w1, y: v1) : CGPoint(x: v1, y: w1)
        case .fold(let at, let across):
            let t = Self.lift(at), (n, q) = part(p, at, across), k = Self.eye / (Self.eye + size(across) * sin(t) * Self.away(n, q))
            if across { let c = 88 + size(true) / 2; return CGPoint(x: 201 + (p.x - 201) * k, y: c + (p.y - c) * cos(t)) }
            return CGPoint(x: 201 + (p.x - 201) * cos(t), y: 437 + (p.y - 437) * k)
        }
    }
    /// 屏幕到纸
    func back(_ s: CGPoint) -> CGPoint {
        switch self {
        case .flat: return s
        case .curl(let near, let far, let across):
            let r = Self.radius(across), v = across ? s.y : s.x, w = across ? s.x : s.y, e = Self.rim(v, across), mid: CGFloat = across ? 201 : 420
            let lo = across ? near : far, hi = across ? far : near, a = v - e.lo, b = e.hi - v, low = a < b
            guard low ? lo : hi else { return s }
            let d = min(a, b); guard d < r else { return s }
            let t = min(1.45, asin(min(1, max(0, (r - d) / r)))), c = r - r * t, k = Self.shrink(t, r), v1 = low ? e.lo + c : e.hi - c, w1 = mid + (w - mid) / k
            return across ? CGPoint(x: w1, y: v1) : CGPoint(x: v1, y: w1)
        case .fold(let at, let across):
            let t = Self.lift(at); var p = s
            if across { let c = 88 + size(true) / 2; p.y = c + (s.y - c) / cos(t) } else { p.x = 201 + (s.x - 201) / cos(t) }
            let (n, q) = part(p, at, across), k = Self.eye / (Self.eye + size(across) * sin(t) * Self.away(n, q))
            if across { p.x = 201 + (s.x - 201) / k } else { p.y = 437 + (s.y - 437) / k }
            return p
        }
    }
    private func size(_ across: Bool) -> CGFloat { across ? Self.high : Self.leaf }
    /// 这一点在第几折、走了几分
    private func part(_ p: CGPoint, _ at: CGFloat, _ across: Bool) -> (Int, CGFloat) {
        let u = across ? at + (p.y - 88) / Self.high : at + 0.5 + (201 - p.x) / Self.leaf, n = u.rounded(.down)
        return (Int(n), u - n)
    }
    /// 压暗几分
    func shade(_ s: CGPoint) -> CGFloat {
        switch self {
        case .flat: return 0
        case .curl(let near, let far, let across):
            let r = Self.radius(across), v = across ? s.y : s.x, e = Self.rim(v, across), low = v - e.lo < e.hi - v
            guard low ? (across ? near : far) : (across ? far : near) else { return 0 }
            return 0.42 * asin(min(1, max(0, (r - min(v - e.lo, e.hi - v)) / r)))
        case .fold(let at, let across): return (part(back(s), at, across).0 % 2 == 0 ? 0.25 : 0.95) * sin(Self.lift(at))
        }
    }
}

/// 册页：一开两半，往上掀。d 是离折缝多远，f 是掀了几分
enum Flip {
    static let seam: CGFloat = 420
    /// 掀着的那半开上的一点（离折缝 d、离正中 x）到了屏幕哪里；正的在折缝下面
    static func out(_ d: CGFloat, _ x: CGFloat, _ f: CGFloat) -> (v: CGFloat, x: CGFloat) { let a = .pi * f, k = Bend.eye / (Bend.eye - d * sin(a)); return (d * cos(a) * k, x * k) }
    static func back(_ v: CGFloat, _ x: CGFloat, _ f: CGFloat) -> (d: CGFloat, x: CGFloat) { let a = .pi * f, d = Bend.eye * v / (Bend.eye * cos(a) + v * sin(a)); return (d, x * (Bend.eye - d * sin(a)) / Bend.eye) }
}

/// 经折装滑到第几折：头一折靠着屏幕右边，往后每一折停在正中
enum Folds {
    static let lead: CGFloat = 201
    static func at(_ off: CGFloat) -> CGFloat { off < lead ? off / lead : 1 + (off - lead) / Bend.leaf }
    static func off(_ at: CGFloat) -> CGFloat { at < 1 ? at * lead : lead + (at - 1) * Bend.leaf }
}
