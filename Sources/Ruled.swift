import CoreText
import SwiftUI
import UIKit

/// 横排的格线和边框：四种样子横过来以后，各照一种实物。竖排不归它管
struct Ruled: Hashable {
    /// 本来是哪种样子
    let form: Form
    /// 一行多高。一切高度都是它的整数倍，读到第几章都不会错格
    let pitch: CGFloat
    /// 框里几行；没有框的是零
    let rows: Int
    /// 一叶（一折、半开）几行；不分叶的是零
    let leaf: Int
    /// 切成一张一张的（花笺）
    let cut: Bool
    /// 停下来总停在整折、整开上的。羊皮和花笺滑到哪里算哪里
    var paged: Bool { form == .folds || form == .album }
    /// 花笺横排：头一张从多高起，一张多高，隔多远
    static let brow: CGFloat = 40, sheet: CGFloat = 780, crack: CGFloat = 16
    /// 框的内沿
    static let top: CGFloat = 66, low: CGFloat = 770

    /// 升级上来头一回打开，先照旧的排法找到读到哪个字，再换成有格子的
    static var on = true
    /// 黄金、玻璃两套主题里不加。空灵和空白另有自己的排法，不走这里
    init?(_ u: Universe, zoom: CGFloat = Layout.zoom) {
        guard Self.on, u.shape.flat, u.own == nil else { return nil }
        form = u.base; let z = zoom
        var n = 0, m = 0, p: CGFloat = 36 * z
        switch form {
        case .bound, .sutra: n = Int(((Self.low - Self.top) / p).rounded()); p = (Self.low - Self.top) / CGFloat(n)
        case .page: p = 35.5 * z
        case .slips: p = 37.4 * z + 2.4
        case .folds: p = 37.9 * z; m = Int((380 / p).rounded())
        case .album: p = 41.2 * z; m = Int(((349 - 39.2 * z) / p).rounded(.down))
        case .vellum: p = 35.7 * z; m = Int((700 / p).rounded())
        case .scroll: break
        }
        // 花笺：手卷和白页切成一张张小纸，一行字不跨两张
        cut = (form == .page || form == .scroll) && Multiverse.material(u.material).sheets != nil
        if cut { m = Int(((Self.sheet - 34) / p).rounded(.down)) }
        rows = n; leaf = m; pitch = p
    }

    /// 线装书和磁青经：四面的框定在屏幕上，字和格线从框里走过，停下来总是整行
    var framed: Bool { rows > 0 }
    /// 白页是横格纸：字站在线上，别的居中
    var sits: Bool { form == .page }
    /// 字心比一行的正中低多少：简册一枚前面有道缝，羊皮的字略高一点
    var lower: CGFloat { switch form { case .slips: 1.2; case .vellum: -0.03 * pitch; default: 0 } }
    /// 字的左右边
    var left: CGFloat { switch form { case .page: 50; case .scroll: 32; case .slips: 45; case .folds: 41; case .album: 45.7; case .vellum: 52; default: 34 } }
    var right: CGFloat { switch form { case .page: 378; case .scroll: 370; case .slips: 357; case .folds: 361; case .album: 356.3; case .vellum: 368; default: 368 } }
    /// 正文、自己写的字多大
    var size: CGFloat { switch form { case .slips: 21; case .folds, .vellum: 20.5; case .album: 24.5; default: 19.5 } }
    var hand: CGFloat { switch form { case .vellum: 23; case .album: 28; default: 24 } }
    /// 段首空几个字
    var lead: CGFloat { switch form { case .slips, .folds, .album: 0; case .vellum: 0.95; default: 2 } }
    /// 头一行从多低的地方开始
    func first(titled: Bool) -> CGFloat { if cut { return Self.brow + 17 }; return switch form { case .bound, .sutra: Self.top; case .scroll: 70; case .page: titled ? 58 : 92; case .slips: 75; case .folds: 96; case .album: 62 + pad; case .vellum: 78 } }
    /// 册页半开里，头一行离画心上边多远
    private var pad: CGFloat { (349 - CGFloat(leaf) * pitch) / 2 }
    /// 一叶多高：一折、一开、一张皮
    var tall: CGFloat { if cut { return Self.sheet + Self.crack }; return switch form { case .folds: CGFloat(leaf) * pitch + 16; case .album: 874; case .vellum: 74 + CGFloat(leaf) * pitch + 118 + 7; default: 0 } }
    /// 第 n 行的上沿，从头一行量起
    func at(_ n: Int) -> CGFloat {
        guard leaf > 0 else { return CGFloat(n) * pitch }
        let p = n / leaf, r = CGFloat(n % leaf) * pitch
        return form == .album ? CGFloat(p / 2) * 874 + (p % 2 == 1 ? 367 : 0) + r : CGFloat(p) * tall + r
    }
    /// 这么高的一块放在第 n 行放不放得下；放不下挪到下一叶
    func room(_ n: Int, _ rows: Int) -> Int { leaf > 0 && n % leaf + min(rows, leaf) > leaf ? (n / leaf + 1) * leaf : n }
    /// 新的一章从哪一行起：新的一叶；册页是新的一开
    func next(_ n: Int) -> Int { let m = form == .album ? leaf * 2 : leaf; return (n + m - 1) / m * m }
    /// 图最高多高
    var most: CGFloat { leaf > 0 ? min(520, CGFloat(leaf) * pitch - 16) : 520 }
    /// 停在整行、整折、整开
    var stop: CGFloat { framed ? pitch : form == .folds || form == .album ? tall : 0 }
    /// 这么高要占几行
    func count(_ h: CGFloat) -> CGFloat { max(1, (h / pitch - 0.01).rounded(.up)) }
    func full(_ h: CGFloat) -> CGFloat { count(h) * pitch }
    /// 最近的整行。没有框的，停在哪里都行
    func row(_ d: CGFloat) -> CGFloat { stop > 0 ? (d / stop).rounded() * stop : d }
    /// 键盘把底下的东西抬高了 up，框的下沿跟着收到整行
    func low(_ up: CGFloat) -> CGFloat { up < 0.5 ? Self.low : Self.top + max(3, ((Self.low - up - Self.top) / pitch + 0.01).rounded(.down)) * pitch }

    // MARK: 手卷章末的山水

    /// 画离最后一道线多远、画多高、画完再空多少写下一章的题目
    static let ease: CGFloat = 14, picture: CGFloat = 375, after: CGFloat = 40

    // MARK: 颜色

    struct Ink: Hashable { let line: SIMD4<Float>, rim: SIMD4<Float> }
    private static func ink(_ a: (Float, Float, Float, Float), _ b: (Float, Float, Float, Float)) -> Ink { Ink(line: SIMD4(a.0 / 255, a.1 / 255, a.2 / 255, a.3), rim: SIMD4(b.0 / 255, b.1 / 255, b.2 / 255, b.3)) }
    /// 三组：原来的纸、纯白、纯黑
    private static func set(_ f: Form, _ n: Int) -> Ink {
        switch (f, n) {
        case (.bound, 0): ink((49, 42, 36, 0.40), (49, 42, 36, 0.86))
        case (.bound, 1): ink((49, 42, 36, 0.34), (49, 42, 36, 0.86))
        case (.bound, _): ink((158, 143, 112, 0.36), (158, 143, 112, 0.84))
        case (.sutra, 1): ink((178, 92, 71, 0.34), (178, 92, 71, 0.72))
        case (.sutra, _): ink((150, 152, 160, 0.30), (168, 170, 176, 0.62))
        case (.page, 0), (.page, 1): ink((104, 128, 150, 0.36), (196, 84, 62, 0.50))
        case (.page, _): ink((132, 150, 168, 0.32), (206, 104, 84, 0.52))
        case (.scroll, 0): ink((60, 44, 30, 0.22), (60, 44, 30, 0.50))
        case (.scroll, 1): ink((60, 44, 30, 0.16), (60, 44, 30, 0.50))
        case (.scroll, _): ink((170, 160, 146, 0.24), (170, 160, 146, 0.50))
        case (.vellum, 0): ink((116, 88, 60, 0.30), (116, 88, 60, 0.30))
        case (.vellum, 1): ink((60, 50, 42, 0.34), (60, 50, 42, 0.34))
        case (.vellum, _): ink((158, 143, 112, 0.34), (158, 143, 112, 0.34))
        case (.folds, 0): ink((27, 21, 18, 0), (27, 21, 18, 0.94))
        case (.folds, 1), (.slips, 1), (.album, 1): ink((60, 50, 42, 0.30), (60, 50, 42, 0.94))
        case (.folds, 2), (.slips, 2), (.album, 2): ink((158, 143, 112, 0.30), (158, 143, 112, 0.94))
        case (.slips, _), (.album, _), (.folds, _): ink((60, 50, 42, 0), (60, 50, 42, 0.45))
        }
    }
    /// 这张纸上用什么颜色的线。原来配的纸、纯白、纯黑照定好的；别的纸先挑一组，再把浓淡调到看得见又不吵眼
    func ink(on m: Material) -> Ink { Self.ink(form, on: m) }
    static func ink(_ form: Form, on m: Material) -> Ink {
        if m.id == form.dress.material { return Self.set(form, 0) }
        if m.pure { return Self.set(form, m.dark ? 2 : 1) }
        let i = Self.set(form, m.dark ? 2 : form == .sutra ? 1 : 0)
        return Ink(line: Self.tune(i.line, m.base, 1.35...2.2), rim: Self.tune(i.rim, m.base, 2...7))
    }
    /// 盖在这种底上，反差落进这个范围。颜色和底一样深浅的，光加浓看不出来，就再往黑里（深底往白里）走一点
    static func tune(_ c: SIMD4<Float>, _ base: SIMD3<Float>, _ want: ClosedRange<Float>) -> SIMD4<Float> {
        var tint = SIMD3<Float>(c.x, c.y, c.z), a = c.w
        func now() -> Float { contrast(base + (tint - base) * a, base) }
        let black = contrast(.zero, base), white = contrast(SIMD3<Float>(repeating: 1), base), end = SIMD3<Float>(repeating: black > white ? 0 : 1)
        // 本来就往反方向走的（浅底上的浅线），加浓也没用，先换个方向
        var n = 0
        while n < 90, now() < want.lowerBound { n += 1; if a < 0.8, contrast(tint, base) > want.lowerBound { a += 0.02 } else { tint += (end - tint) * 0.12 } }
        while a > 0.06, now() > want.upperBound { a -= 0.02 }
        return SIMD4(tint.x, tint.y, tint.z, a)
    }
    static func contrast(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        func lum(_ c: SIMD3<Float>) -> Float { func l(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }; return 0.2126 * l(c.x) + 0.7152 * l(c.y) + 0.0722 * l(c.z) }
        let x = lum(a), y = lum(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    // MARK: 开关。每种样子各记各的，默认都开

    private static func key(_ n: String, _ f: Form) -> String { "横排\(n)-\(f.rawValue)" }
    static func shows(_ n: String, _ f: Form, _ d: UserDefaults = .standard) -> Bool { d.object(forKey: key(n, f)) as? Bool ?? true }
    static func show(_ n: String, _ f: Form, _ on: Bool, _ d: UserDefaults = .standard) { d.set(on, forKey: key(n, f)) }

    /// 竖排的新样子交给显卡的那两格
    static func packed(_ f: Form, pitch: CGFloat, on m: Material) -> [SIMD4<Float>] {
        let i = ink(f, on: m), kind = Float(Form.allCases.firstIndex(of: f) ?? 0) + 1
        return [SIMD4(0, Float(pitch), 0, kind), SIMD4(i.line.w, i.rim.w, hex(i.line), hex(i.rim))]
    }
    static func hex(_ c: SIMD3<Float>) -> Float { hex(SIMD4(c, 1)) }
    static func hex(_ c: SIMD4<Float>) -> Float { Float((Int(c.x * 255 + 0.5) << 16) | (Int(c.y * 255 + 0.5) << 8) | Int(c.z * 255 + 0.5)) }

    /// 交给显卡的两格：头一行多高、行高、框的下沿、哪一种；格线和边框的浓淡、颜色
    func packed(first: CGFloat, low: CGFloat, on m: Material) -> [SIMD4<Float>] {
        let i = ink(on: m), kind = Float(Form.allCases.firstIndex(of: form) ?? 0) + 1
        return [SIMD4(Float(first), Float(pitch), Float(cut ? CGFloat(leaf) : low), kind), SIMD4(Self.shows("格线", form) ? i.line.w : 0, Self.shows("边框", form) ? i.rim.w : 0, Self.hex(i.line), Self.hex(i.rim))]
    }
}

/// 一款字的字心在基线上面多高、字脚在哪里（字号的几分之几）。有了格线，差一点都看得出来，所以照墨迹量
enum Heart {
    private static var kept: [String: (mid: CGFloat, low: CGFloat)] = [:]
    static func of(_ f: CTFont) -> (mid: CGFloat, low: CGFloat) {
        let name = CTFontCopyPostScriptName(f) as String
        if let k = kept[name] { return k }
        var mids: [CGFloat] = [], lows: [CGFloat] = []; let size = CTFontGetSize(f)
        for c in "国固圆四田事書真其重東".utf16 {
            var u = [c], g = [CGGlyph(0)], r = [CGRect.zero]
            guard size > 0, CTFontGetGlyphsForCharacters(f, &u, &g, 1), g[0] != 0 else { continue }
            CTFontGetBoundingRectsForGlyphs(f, .horizontal, g, &r, 1)
            if r[0].height > 0 { mids.append(r[0].midY / size); lows.append(r[0].minY / size) }
        }
        func middle(_ a: [CGFloat]) -> CGFloat { let s = a.sorted(), n = s.count; return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2 }
        let k: (mid: CGFloat, low: CGFloat) = mids.isEmpty ? (0.36, -0.10) : (middle(mids), middle(lows))
        kept[name] = k; return k
    }
    /// 排的时候一律拿 0.36 当字心；这里是还要往下挪多少，才真的居中，或者站在线上（离线 4.2）
    static func sink(_ f: CTFont, _ size: CGFloat, pitch: CGFloat, sits: Bool) -> CGFloat {
        let h = of(f); return sits ? pitch / 2 - 4.2 + (h.low - 0.36) * size : (h.mid - 0.36) * size
    }
}

/// 横排的格线、边框，各自能关。每种样子各记各的
struct RuleRow: View {
    let desk: Desk
    /// 和主题并在一行：前面隔一道细线，字靠紧一点
    var tight = false
    @State private var line = true
    @State private var rim = true
    var body: some View {
        let f = desk.universe.base
        VStack(spacing: 0) { if f != .slips, f != .album { HStack(spacing: 0) {
            if tight { Rectangle().fill(Kit.ink.opacity(0.14)).frame(width: 0.5, height: 20).padding(.leading, 8) }
            Text(desk.universe.shape.flat || tight ? "横排" : "横过来时").font(Kit.font(15)).foregroundStyle(Kit.ink.opacity(0.7)).padding(.leading, tight ? 12 : 16).padding(.trailing, tight ? 4 : 16)
            if f != .folds { pick("格线", $line, f) }
            pick(f == .page ? "竖线" : f == .scroll ? "界线" : "边框", $rim, f, "边框")
            Spacer(minLength: 0)
        } } }.onAppear { line = Ruled.shows("格线", f); rim = Ruled.shows("边框", f) }
    }
    private func pick(_ s: String, _ on: Binding<Bool>, _ f: Form, _ key: String? = nil) -> some View {
        Button { on.wrappedValue.toggle(); Ruled.show(key ?? s, f, on.wrappedValue); desk.view.wake() } label: {
            Text(s).font(Kit.font(16)).lineLimit(1).fixedSize().foregroundStyle(on.wrappedValue ? Kit.red : Kit.ink.opacity(0.75)).padding(.horizontal, 9).frame(height: 40)
                .overlay(alignment: .bottom) { Rectangle().fill(Kit.line.opacity(on.wrappedValue ? 0.8 : 0)).frame(height: 1.5).padding(.horizontal, 9).padding(.bottom, 5) }.contentShape(.rect)
        }.buttonStyle(Press()).accessibilityAddTraits(on.wrappedValue ? .isSelected : []).accessibilityIdentifier("横排-\(key ?? s)")
    }
}
