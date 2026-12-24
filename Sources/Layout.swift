import UIKit
import CoreText

struct GlyphKey: Hashable { let font: String; let size: CGFloat; let glyph: CGGlyph; var turned = false }

struct PlacedGlyph {
    let key: GlyphKey
    let font: CTFont
    /// 字心：从这一段的右上角量起，往左是负的
    let x: CGFloat
    let y: CGFloat
    let char: Int
    /// 字形里哪一点放在字心上（字体自己的坐标，y 朝上）
    let mid: CGPoint
}

struct SegLayout {
    var glyphs: [PlacedGlyph] = []
    /// 每个字从哪里开始：x 是那一行的中线，y 是字头。最后多一个是末尾光标
    var carets: [CGPoint] = []
    var width: CGFloat = 0
    var pitch: CGFloat = 1
    var size: CGFloat = 0
    var height: CGFloat = 0
}

/// 竖排，从右往左
enum Layout {
    /// 一卷有多高：和原画的画心一样高，读的时候正好一屏
    static let height: CGFloat = 874
    /// 字从这里开始，到这里为止；再往下是键盘会升起来的地方
    static let top: CGFloat = 79, bottom: CGFloat = 486

    struct Style: Equatable {
        var size: CGFloat, pitch: CGFloat, track: CGFloat
        var top: CGFloat = Layout.top, bottom: CGFloat = Layout.bottom
        static let print = Style(size: 21.3, pitch: 37.3, track: 1.10)
        static let note = Style(size: 18.5, pitch: 32, track: 1.08)
        static let mine = Style(size: 28, pitch: 46, track: 1.06)
        /// 写在画里的大字
        static let grand = Style(size: 39, pitch: 56.7, track: 1.06, top: 83, bottom: 428)
    }

    private enum Kind { case full, point, mark, open, close, side, space, newline }
    private static let points: Set<Character> = ["，", "。", "、", "；", "：", "．"]
    private static let marks: Set<Character> = ["？", "！"]
    private static let opens: Set<Character> = ["「", "『", "（", "《", "〈", "【", "〔", "“", "‘", "(", "["]
    private static let closes: Set<Character> = ["」", "』", "）", "》", "〉", "】", "〕", "”", "’", ")", "]"]
    private static let turns: Set<Character> = ["—", "…", "～", "–", "‥"]

    private static func kind(_ c: Character) -> Kind {
        if c.isNewline { return .newline }
        if c.isWhitespace { return .space }
        if points.contains(c) { return .point }
        if marks.contains(c) { return .mark }
        if opens.contains(c) { return .open }
        if closes.contains(c) { return .close }
        if turns.contains(c) { return .side }
        guard let v = c.unicodeScalars.first?.value else { return .full }
        return v < 0x2000 && c != "·" && c != "‸" ? .side : .full
    }

    static func seg(_ chars: [Character], face: Face, style: Style) -> SegLayout {
        column(chars, font: face.font(style.size), style: style)
    }

    /// 题目：一行大字，作者小字写在左边。「题目 · 作者」里的那个点不画
    static func title(_ chars: [Character], face: Face, small: Face) -> SegLayout {
        let dot = chars.firstIndex(of: "·").flatMap { $0 > 0 ? $0 : nil } ?? chars.count
        let name = Array(chars[..<dot]).map { $0.isWhitespace ? "　" : $0 }, count = CGFloat(max(1, name.reversed().drop { $0 == "　" }.count))
        var size = max(38, min(71, (bottom - 64) / count / max(1, face.scale * 0.96))), out = SegLayout()
        while true {
            out = column(name, font: face.font(size), style: Style(size: size, pitch: size * 1.08, track: 1, top: 0, bottom: bottom - 64))
            // 有的字体字身比字号宽，排下来多出一行，就再小一点
            guard size > 38, out.width > size * 1.08 * 1.5 else { break }
            size = max(38, size * 0.95)
        }
        out.height = min(out.height, bottom - 64)                  // 题目后面的空格不算
        let shift = 65 - size * 0.54                               // 第一行的中线离卷首 65
        out.glyphs = out.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x - shift, y: $0.y, char: $0.char, mid: $0.mid) }
        out.carets = out.carets.map { CGPoint(x: $0.x - shift, y: $0.y) }
        out.width += shift + 6
        guard dot < chars.count else { return out }
        let who = Array(chars[(dot + 1)...]), lead = who.prefix { $0.isWhitespace }.count
        let w = column(Array(who.dropFirst(lead)), font: small.font(14), style: Style(size: 14, pitch: 24, track: 1.14, top: 0, bottom: 400))
        let x = -out.width + 2, y = max(0, min(269, bottom - 64 - w.height))
        out.glyphs += w.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x + x, y: $0.y + y, char: $0.char + dot + 1 + lead, mid: $0.mid) }
        out.carets += Array(repeating: CGPoint(x: x - 12, y: y), count: lead) + w.carets.map { CGPoint(x: $0.x + x, y: $0.y + y) }
        out.width += w.width + 4
        return out
    }

    private struct Piece { let glyph: CGGlyph, font: CTFont, x: CGFloat, adv: CGFloat }

    /// 让 CoreText 挑字体、补缺字、合并组合符号，位置我们自己排
    private static func shape(_ chars: [Character], _ font: UIFont) -> [[Piece]] {
        var out = [[Piece]](repeating: [], count: chars.count)
        let str = String(chars), total = (str as NSString).length
        guard total > 0 else { return out }
        var map = [Int](); map.reserveCapacity(total)
        for (i, c) in chars.enumerated() { for _ in 0..<c.utf16.count { map.append(i) } }
        guard map.count == total else { return out }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: str, attributes: [.font: font, .ligature: 0]))
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let n = CTRunGetGlyphCount(run)
            guard n > 0, let f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] else { continue }
            var gs = [CGGlyph](repeating: 0, count: n), ps = [CGPoint](repeating: .zero, count: n)
            var ix = [CFIndex](repeating: 0, count: n), ad = [CGSize](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &gs); CTRunGetPositions(run, CFRange(), &ps)
            CTRunGetStringIndices(run, CFRange(), &ix); CTRunGetAdvances(run, CFRange(), &ad)
            for k in 0..<n where ix[k] < total { out[map[ix[k]]].append(Piece(glyph: gs[k], font: f as! CTFont, x: ps[k].x, adv: ad[k].width)) }
        }
        return out
    }

    private static func column(_ chars: [Character], font: UIFont, style s: Style) -> SegLayout {
        var out = SegLayout()
        out.pitch = s.pitch; out.size = s.size
        let pieces = shape(chars, font), kinds = chars.map(kind), room = s.bottom - s.top, one = s.size * s.track
        out.carets.reserveCapacity(chars.count + 1)
        var col = 0, y: CGFloat = 0
        var cx: CGFloat { -(CGFloat(col) + 0.5) * s.pitch }
        func wide(_ i: Int) -> CGFloat { pieces[i].reduce(0) { $0 + $1.adv } }
        func next() { out.height = max(out.height, y); col += 1; y = 0 }

        for (i, c) in chars.enumerated() {
            let k = kinds[i]
            var h: CGFloat
            switch k {
            case .newline: h = 0
            case .space: h = c == "　" ? one : s.size * 0.32
            case .point: h = one * 0.62
            case .mark: h = one * 0.92
            case .open, .close: h = min(wide(i), s.size) * 0.86
            case .side: h = wide(i)
            case .full: h = max(one, wide(i) * 0.96)
            }
            if k == .side, i == 0 || kinds[i - 1] != .side {       // 一个洋文词不从中间折断
                var n = h, j = i + 1
                while j < chars.count, kinds[j] == .side { n += wide(j); j += 1 }
                if y > 0, y + n > room, n <= room { next() }
            }
            // 点号、问号和收尾的引号可以挂在行外；开头的引号不留在行尾
            if y > 0 {
                if k == .open { if y + h + one > room + 0.5 { next() } }
                else if ![.point, .mark, .close, .newline, .space].contains(k), y + h > room + 0.5 { next() }
            }
            out.carets.append(CGPoint(x: cx, y: y))
            if k == .newline { next(); continue }
            if k != .space { place(pieces[i], i, k, cx, y, h, s.size, &out) }
            y += h
        }
        out.carets.append(CGPoint(x: cx, y: y))
        out.height = max(out.height, y)
        out.width = CGFloat(col + 1) * s.pitch
        return out
    }

    private static func place(_ ps: [Piece], _ i: Int, _ k: Kind, _ cx: CGFloat, _ y: CGFloat, _ h: CGFloat, _ size: CGFloat, _ out: inout SegLayout) {
        guard let first = ps.first else { return }
        let whole = ps.reduce(0) { $0 + $1.adv }
        for p in ps {
            let fs = CTFontGetSize(p.font), name = CTFontCopyPostScriptName(p.font) as String
            func put(_ x: CGFloat, _ y: CGFloat, _ mid: CGPoint, _ turned: Bool) {
                out.glyphs.append(PlacedGlyph(key: GlyphKey(font: name, size: fs, glyph: p.glyph, turned: turned), font: p.font, x: x, y: y, char: i, mid: mid))
            }
            let heart = CGPoint(x: p.adv / 2, y: fs * 0.36)
            switch k {
            case .point, .mark:                                     // 按墨迹自己的中心放：点号在右上，问号居中
                var g = p.glyph
                let r = CTFontGetBoundingRectsForGlyphs(p.font, .horizontal, &g, nil, 1), mid = CGPoint(x: r.midX, y: r.midY)
                if k == .point { put(cx + size * 0.36, y + size * 0.20, mid, false) } else { put(cx, y + h * 0.47, mid, false) }
            case .open, .close: put(cx, y + (k == .open ? h - size * 0.5 : size * 0.5), heart, true)
            case .side: put(cx, y + (p.x - first.x) + p.adv / 2, heart, true)
            default: put(cx + (p.x - first.x) + p.adv / 2 - whole / 2, y + max(size, h) * 0.5, heart, false)
            }
        }
    }
}
