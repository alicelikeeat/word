import Foundation

/// 纸是弯着的：简册两头卷起来，经折装一折折立起来，册页往上掀。这里算纸上一点在屏幕哪里，和反过来。
/// 坐标是纸面上的点：竖着左右滑的从屏幕左边量起，别的从那一页的左边量起，都已经减掉滑过的距离；册页的点印在自己那半开上。
/// Books.h 里有一份一样的，改一处要两处一起改
struct Bend: Equatable {
    enum Kind: Int { case flat, curl, curlAcross, fold, foldAcross, flip }
    var kind = Kind.flat
    /// 卷：开头那边、末尾那边卷不卷（1、0），弯的半径。折：屏幕正中（横排是折痕停的地方）是第几折，立起来多少，一折多宽。掀：掀了几分，从第几开掀起
    var a: CGFloat = 0, b: CGFloat = 0, c: CGFloat = 0
    /// 纸面看得见多宽
    var wide: CGFloat = 402

    static let eye: CGFloat = 1500, leaf: CGFloat = 268
    var packed: SIMD4<Float> { SIMD4(Float(kind.rawValue), Float(a), Float(b), Float(c)) }

    static func curl(near: Bool, far: Bool, across: Bool, wide: CGFloat, open: CGFloat = 1) -> Bend { Bend(kind: across ? .curlAcross : .curl, a: near ? 1 : 0, b: far ? 1 : 0, c: (across ? 70 : 78) * open, wide: wide) }
    /// at：第几折，小数是拉到一半。立起来 1.2 度到 16.2 度
    static func fold(at: CGFloat, part: CGFloat, size: CGFloat, across: Bool, wide: CGFloat, open: CGFloat = 1) -> Bend {
        Bend(kind: across ? .foldAcross : .fold, a: at, b: (1.2 + 15 * sin(.pi * part)) * .pi / 180 * open, c: size, wide: wide)
    }
    /// 翻到第几开，小数是掀了几分
    static func flip(_ at: CGFloat, wide: CGFloat) -> Bend { let n = (at + 0.0005).rounded(.down), f = at - n; return Bend(kind: .flip, a: f < 0.001 ? 0 : f, b: n, wide: wide) }

    private func rim(_ v: CGFloat, _ across: Bool) -> (lo: CGFloat, hi: CGFloat) { across ? (62, 778) : (0, wide) }
    private func shrink(_ t: CGFloat) -> CGFloat { Self.eye / (Self.eye + 1.5 * c * (1 - cos(t))) }
    /// 折：这一点在第几折、离近的那道折痕多远（0 到 1）
    private func part(_ p: CGPoint) -> (odd: Bool, away: CGFloat) {
        let u = kind == .foldAcross ? a + (p.y - 88) / c : a + (wide / 2 - p.x) / c, n = u.rounded(.down), q = u - n, odd = Int(n) & 1 != 0
        return (odd, odd ? 1 - q : q)
    }

    /// 纸到屏幕。leaf 是册页的第几个半开。seen：看不看得见（卷到背面、让别的半开盖住了）
    func out(_ p: CGPoint, leaf: Int = 0) -> (p: CGPoint, seen: Bool) {
        switch kind {
        case .flat: return (p, true)
        case .curl, .curlAcross:
            let across = kind == .curlAcross, v = across ? p.y : p.x, w = across ? p.x : p.y, e = rim(v, across), mid: CGFloat = across ? 201 : Flip.seam, low = v - e.lo < e.hi - v, d = low ? v - e.lo : e.hi - v
            guard (low == across ? a : b) > 0.5, c > 0.5 else { return (p, !across || d >= 0) }
            guard d < c else { return (p, true) }
            let t0 = (c - d) / c, t = min(1.45, t0), s = c * (1 - sin(t)), v1 = low ? e.lo + s : e.hi - s, w1 = mid + (w - mid) * shrink(t)
            return (across ? CGPoint(x: w1, y: v1) : CGPoint(x: v1, y: w1), t0 <= 1.45)
        case .fold, .foldAcross:
            let z = Self.eye / (Self.eye + c * sin(b) * part(p).away)
            if kind == .foldAcross { let m = 88 + c / 2; return (CGPoint(x: 201 + (p.x - 201) * z, y: m + (p.y - m) * cos(b)), true) }
            return (CGPoint(x: wide / 2 + (p.x - wide / 2) * cos(b), y: 437 + (p.y - 437) * z), true)
        case .flip:
            let i = Int(b) * 2
            guard a > 0.001, a < 0.999 else { return (p, leaf / 2 == (a > 0.5 ? i / 2 + 1 : i / 2)) }
            if leaf == i || leaf == i + 3 { return (p, true) }
            guard leaf == i + 1 && a < 0.498 || leaf == i + 2 && a > 0.502 else { return (p, false) }
            let q = Flip.out(abs(p.y - Flip.seam), p.x - 201, a); return (CGPoint(x: 201 + q.x, y: Flip.seam + q.v), true)
        }
    }
    /// 屏幕到纸
    func back(_ s: CGPoint) -> (p: CGPoint, leaf: Int) {
        switch kind {
        case .flat: return (s, 0)
        case .curl, .curlAcross:
            let across = kind == .curlAcross, v = across ? s.y : s.x, w = across ? s.x : s.y, e = rim(v, across), mid: CGFloat = across ? 201 : Flip.seam, low = v - e.lo < e.hi - v, d = low ? v - e.lo : e.hi - v
            guard (low == across ? a : b) > 0.5, d < c, c > 0.5 else { return (s, 0) }
            let t = min(1.45, asin(min(1, max(0, (c - d) / c)))), u = c - c * t, v1 = low ? e.lo + u : e.hi - u, w1 = mid + (w - mid) / shrink(t)
            return (across ? CGPoint(x: w1, y: v1) : CGPoint(x: v1, y: w1), 0)
        case .fold, .foldAcross:
            var p = s
            if kind == .foldAcross { let m = 88 + c / 2; p.y = m + (s.y - m) / cos(b) } else { p.x = wide / 2 + (s.x - wide / 2) / cos(b) }
            let z = Self.eye / (Self.eye + c * sin(b) * part(p).away)
            if kind == .foldAcross { p.x = 201 + (s.x - 201) / z } else { p.y = 437 + (s.y - 437) / z }
            return (p, 0)
        case .flip:
            let i = Int(b) * 2, v = s.y - Flip.seam
            guard a > 0.001, a < 0.999 else { return (s, (a > 0.5 ? i + 2 : i) + (v > 0 ? 1 : 0)) }
            if (a < 0.5) == (v > 0), abs(a - 0.5) > 0.002 {
                let q = Flip.back(v, s.x - 201, a)
                if q.d >= 0, q.d <= (a < 0.5 ? 454 : Flip.seam), abs(q.x) <= wide / 2 { return (CGPoint(x: 201 + q.x, y: a < 0.5 ? Flip.seam + q.d : Flip.seam - q.d), a < 0.5 ? i + 1 : i + 2) }
            }
            return (s, v > 0 ? i + 3 : i)
        }
    }
}

/// 册页：一开两半，往上掀
enum Flip {
    static let seam: CGFloat = 420
    /// 掀着的那半开上的一点（离折缝 d、离正中 x）到了屏幕哪里；正的在折缝下面
    static func out(_ d: CGFloat, _ x: CGFloat, _ f: CGFloat) -> (v: CGFloat, x: CGFloat) { let a = .pi * f, k = Bend.eye / (Bend.eye - d * sin(a)); return (d * cos(a) * k, x * k) }
    static func back(_ v: CGFloat, _ x: CGFloat, _ f: CGFloat) -> (d: CGFloat, x: CGFloat) { let a = .pi * f, d = Bend.eye * v / (Bend.eye * cos(a) + v * sin(a)); return (d, x * (Bend.eye - d * sin(a)) / Bend.eye) }
}

/// 经折装滑到第几折：头一折靠着屏幕右边，往后每一折停在正中。wide 是看得见多宽
enum Folds {
    static func lead(_ wide: CGFloat) -> CGFloat { max(1, Bend.leaf * 1.5 - wide / 2) }
    static func at(_ off: CGFloat, _ wide: CGFloat) -> CGFloat { let l = lead(wide); return off < l ? off / l : 1 + (off - l) / Bend.leaf }
    static func off(_ at: CGFloat, _ wide: CGFloat) -> CGFloat { let l = lead(wide); return at < 1 ? at * l : l + (at - 1) * Bend.leaf }
}
