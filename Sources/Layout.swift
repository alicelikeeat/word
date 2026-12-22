import UIKit
import CoreText

struct GlyphKey: Hashable { let font: String; let size: CGFloat; let glyph: CGGlyph }

struct PlacedGlyph {
    let key: GlyphKey
    let font: CTFont
    /// 笔尖位置：相对这一段左上角，y 是基线
    let x: CGFloat
    let y: CGFloat
    let char: Int
    let adv: CGFloat
}

struct SegLayout {
    var glyphs: [PlacedGlyph] = []
    /// 每个字左上角的位置，最后多一个是末尾光标
    var carets: [CGPoint] = []
    var height: CGFloat = 0
    var width: CGFloat { glyphs.map { $0.x + $0.adv }.max() ?? 0 }
}

enum Layout {
    static let width: CGFloat = 340
    static let lineHeight: CGFloat = 36
    static let size: CGFloat = 20
    static let baseline: CGFloat = 25
    static let gap: CGFloat = 24

    /// 题目：大字一行，作者小字另起一行。「题目 · 作者」里的那个点不画
    static func title(_ chars: [Character], face: Face, small: Face, size: CGFloat) -> SegLayout {
        let dot = chars.firstIndex(of: "·").flatMap { $0 > 0 ? $0 : nil } ?? chars.count
        let name = Array(chars[..<dot]), lh = size + 14
        var out = lines(name, font: face.font(size), lineHeight: lh, baseline: size + 3, track: 2)
        guard dot < chars.count else { return out }
        let top = out.height, who = lines(Array(chars[(dot + 1)...]), font: small.font(14), lineHeight: 26, baseline: 17, track: 1)
        let lead = who.glyphs.first?.x ?? 0                      // 点后面的空格不占地方
        out.glyphs += who.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x - lead + 1, y: $0.y + top, char: $0.char + dot + 1, adv: $0.adv) }
        out.carets += who.carets.map { CGPoint(x: max(0, $0.x - lead), y: $0.y + top) }
        out.height = top + who.height
        return out
    }

    static func seg(_ chars: [Character], face: Face) -> SegLayout {
        lines(chars, font: face.font(size), lineHeight: lineHeight, baseline: baseline, track: 0)
    }

    private static func lines(_ chars: [Character], font: UIFont, lineHeight: CGFloat, baseline: CGFloat, track: CGFloat) -> SegLayout {
        var out = SegLayout()
        let str = String(chars)
        let total = (str as NSString).length
        // utf16 位置 → 第几个字
        var map = [Int](); map.reserveCapacity(total + 1)
        var starts = [Int](); starts.reserveCapacity(chars.count + 1)
        for (i, c) in chars.enumerated() {
            starts.append(map.count)
            for _ in 0..<c.utf16.count { map.append(i) }
        }
        starts.append(map.count); map.append(chars.count)
        out.carets = Array(repeating: .zero, count: chars.count + 1)
        guard total > 0 else { out.height = lineHeight; return out }

        let attr = NSAttributedString(string: str, attributes: track > 0 ? [.font: font, .kern: track] : [.font: font])
        let setter = CTTypesetterCreateWithAttributedString(attr)
        var at = 0, line = 0
        while at < total {
            let n = max(1, CTTypesetterSuggestLineBreak(setter, at, Double(width)))
            let ct = CTTypesetterCreateLine(setter, CFRange(location: at, length: n))
            let top = CGFloat(line) * lineHeight
            for run in CTLineGetGlyphRuns(ct) as? [CTRun] ?? [] {
                let count = CTRunGetGlyphCount(run)
                guard count > 0 else { continue }
                var gs = [CGGlyph](repeating: 0, count: count)
                var ps = [CGPoint](repeating: .zero, count: count)
                var ix = [CFIndex](repeating: 0, count: count)
                CTRunGetGlyphs(run, CFRange(), &gs)
                CTRunGetPositions(run, CFRange(), &ps)
                CTRunGetStringIndices(run, CFRange(), &ix)
                var ad = [CGSize](repeating: .zero, count: count)
                CTRunGetAdvances(run, CFRange(), &ad)
                let attrs = CTRunGetAttributes(run) as NSDictionary
                guard let f = attrs[kCTFontAttributeName as String] else { continue }
                let font = f as! CTFont
                let name = CTFontCopyPostScriptName(font) as String
                let fs = CTFontGetSize(font)
                for k in 0..<count {
                    let ch = map[min(ix[k], total)]
                    if ch < chars.count, chars[ch].isWhitespace { continue }
                    out.glyphs.append(PlacedGlyph(key: GlyphKey(font: name, size: fs, glyph: gs[k]), font: font,
                                                  x: ps[k].x, y: top + baseline, char: ch, adv: ad[k].width))
                }
            }
            let last = at + n
            for c in map[at]..<max(map[at], map[min(last, total)]) {
                out.carets[c] = CGPoint(x: CTLineGetOffsetForStringIndex(ct, starts[c], nil), y: top)
            }
            if last >= total {
                if chars.last?.isNewline == true {
                    out.carets[chars.count] = CGPoint(x: 0, y: top + lineHeight); line += 1
                } else {
                    out.carets[chars.count] = CGPoint(x: CTLineGetOffsetForStringIndex(ct, total, nil), y: top)
                }
            }
            at = last; line += 1
        }
        out.height = CGFloat(line) * lineHeight
        return out
    }
}
