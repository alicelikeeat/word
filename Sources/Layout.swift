import UIKit
import CoreText

struct GlyphKey: Hashable {
    let font: String; let size: CGFloat; let glyph: CGGlyph; var turned = false
    /// 竖排的点号按墨迹自己的中心放，和横排的不是同一格字模
    var inked = false
    /// 补来的字笔画太粗，削掉这么多
    var thin: CGFloat = 0
}

struct PlacedGlyph {
    let key: GlyphKey
    let font: CTFont
    /// 字心：从这一段的右上角量起，往左是负的
    let x: CGFloat
    let y: CGFloat
    let char: Int
    /// 字形里哪一点放在字心上（字体自己的坐标，y 朝上）
    let mid: CGPoint
    /// 代替字的小图：和字一样住进字模，跟着那一行的墨色走
    var picture: URL? = nil
    /// 注释的记号
    var note = false
    /// 朱笔画的，不是字
    var red = false
}

/// 排在字中间的一块：图、表格
struct PlacedBlock {
    let char: Int, thing: Int
    /// 竖排从这一段的右上角量，往左是负的；横排从左上角量
    let rect: CGRect
}

struct SegLayout {
    var glyphs: [PlacedGlyph] = []
    var blocks: [PlacedBlock] = []
    /// 每个字从哪里开始：x 是那一行的中线，y 是字头。最后多一个是末尾光标
    var carets: [CGPoint] = []
    var width: CGFloat = 0
    var pitch: CGFloat = 1
    var size: CGFloat = 0
    var height: CGFloat = 0
    /// 横排：坐标从左上角量，往右是正的；光标是竖的
    var flat = false
    /// 夹注：后面的字从哪里接着排（竖排是多低，横排是多右）
    var next: CGFloat?
}

/// 竖排，从右往左；白页是横排
enum Layout {
    /// 一卷有多高：和原画的画心一样高，读的时候正好一屏
    static let height: CGFloat = 874
    /// 字从这里开始，到这里为止；再往下是键盘会升起来的地方
    static let top: CGFloat = 79, bottom: CGFloat = 486

    /// 字号放大几倍。四种样子、读的和写的都跟着它；1 是原来的大小
    static var zoom: CGFloat = 1
    static let zooms: ClosedRange<CGFloat> = 0.8...1.6

    struct Style: Equatable {
        var size: CGFloat, pitch: CGFloat, track: CGFloat
        var top: CGFloat = Layout.top, bottom: CGFloat = Layout.bottom
        /// 引文每一行往里让多少；小标题整段加粗
        var inset: CGFloat = 0, heavy = false
        /// 横排有格线时，字站在线上，不居中
        var sits = false, lower: CGFloat = 0
        /// 竖排：一行分成几段（简册让开绳）；每个字占一格、标点点在字旁（经折装）；一折几行、这一段从折里第几行起，图不跨折；whole：图占整个半开
        var bands: [ClosedRange<CGFloat>] = [], cells = false, leaf = 0, phase = 0, whole = false
        /// 横排的格子：一行一格，大字占两行
        func ruled(_ r: Ruled, _ ink: Ink, grand: Bool) -> Style {
            var s = self; s.pitch = r.pitch; s.sits = r.sits
            if ink == .mine { if grand { s.pitch = r.pitch * 2; s.size = min(s.size, r.pitch * 1.48) } else { s.size = min(r.hand * Layout.zoom, r.pitch * 0.74) } }
            else { s.size *= r.size / 19.5 }
            s.lower = r.lower
            return s
        }
        /// 书里的小标题和引文，在正文的样子上改一点
        func looking(_ k: Character?, flat: Bool) -> Style {
            var s = self
            if k == Things.head { s.size *= 1.14; s.heavy = true; if flat { s.pitch *= 1.1 } }
            if k == Things.quote { s.size *= 0.94; if flat { s.inset = 22 } else { s.top += size * track * 1.0 } }
            return s
        }
        /// 照选的字号放大。most：本来就大的字，最多再放这么多。站在栏里的，栏宽另算
        private func big(_ most: CGFloat = .infinity, column: Bool = false) -> Style {
            var s = self; let k = min(Layout.zoom, most)
            s.size *= k; if !column { s.pitch *= k }
            return s
        }
        static var print: Style { Style(size: 21.3, pitch: 37.3, track: 1.10).big() }
        static var note: Style { Style(size: 18.5, pitch: 32, track: 1.08).big() }
        static var mine: Style { Style(size: 28, pitch: 46, track: 1.06).big(1.4) }
        /// 写在画里的大字
        static var grand: Style { Style(size: 39, pitch: 56.7, track: 1.06, top: 83, bottom: 428).big(1.2) }
        // 磁青经：字都在银栏里
        static var sutra: Style { Style(size: 26, pitch: Grid.sutra.pitch, track: 1.34, top: 95, bottom: 762).big(column: true) }
        static var sutraMine: Style { Style(size: 33, pitch: Grid.sutra.pitch, track: 1.22, top: 95, bottom: 500).big(column: true) }
        static var sutraNote: Style { Style(size: 20, pitch: Grid.sutra.pitch, track: 1.16, top: 95, bottom: 762).big(column: true) }
        // 线装书：正文在边栏里，自己的批在书眉上
        static var bound: Style { Style(size: 25, pitch: Grid.bound.pitch, track: 1.16, top: 198, bottom: 758).big(column: true) }
        static var boundMine: Style { Style(size: 32, pitch: Grid.bound.pitch, track: 1.10, top: 198, bottom: 518).big(column: true) }
        static var boundNote: Style { Style(size: 18, pitch: Grid.bound.pitch, track: 1.16, top: 198, bottom: 758).big(column: true) }
        static var brow: Style { Style(size: 24, pitch: 31, track: 1.0, top: 26, bottom: 168).big(1.15) }      // 书眉就这么高，再大一行放不下几个字
        // 白页
        static var page: Style { Style(size: 19.5, pitch: 34.5, track: 1).big() }
        static var pageMine: Style { Style(size: 24, pitch: 41, track: 1).big() }
        static var pageGrand: Style { Style(size: 33, pitch: 54, track: 1).big(1.3) }
        static var pageNote: Style { Style(size: 17, pitch: 30, track: 1).big() }
        // 文章里从书上裁来的原句：比自己的字小一点。站在栏里的，栏宽不变
        static var pageSlip: Style { var s = Style(size: 18.5, pitch: 31.5, track: 1).big(); s.inset = 26; return s }
        static var slip: Style { Style(size: 24, pitch: 39, track: 1.08, top: 91, bottom: 462).big(1.4) }
        static var sutraSlip: Style { Style(size: 27, pitch: Grid.sutra.pitch, track: 1.22, top: 107, bottom: 488).big(column: true) }
        static var boundSlip: Style { Style(size: 26, pitch: Grid.bound.pitch, track: 1.12, top: 210, bottom: 506).big(column: true) }
        /// 出处那一行小字
        static func from(_ form: Form, _ s: Style) -> Style { form.flat ? Style(size: 14, pitch: 22, track: 1) : Style(size: 14, pitch: form == .scroll || form == .album ? 27 : s.pitch, track: 1.06, top: s.top, bottom: s.bottom) }
        /// 译文：小一号，跟在原文下面
        static var pageTwin: Style { Style(size: 16, pitch: 25.5, track: 1).big() }
    }

    private enum Kind { case full, point, mark, open, close, side, space, newline, silent, note, glyph, block }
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

    private static func kind(_ c: Character, _ b: Things.Bag?) -> Kind {
        guard Things.special(c) else { return kind(c) }
        guard let n = Things.index(c), let b, b.list.indices.contains(n) else { return .silent }
        switch b.list[n].kind { case .note: return .note; case .glyph: return b.list[n].file.isEmpty ? .silent : .glyph; default: return .block }
    }

    /// 图放到纸上有多大：不放得比原图大多少，也不超出这一栏
    static func fit(_ t: Thing, _ w: CGFloat, _ h: CGFloat, _ face: Face) -> CGSize {
        if t.kind != .figure || t.file.isEmpty {
            let s = Grids.measure(t, face).size, k = max(0.55, min(1, w / s.width, h / s.height))        // 再小就看不清了，露出一角，点开看全
            return CGSize(width: min(w, s.width * k), height: min(h, s.height * k))
        }
        let k = min(w / CGFloat(max(1, t.w)), h / CGFloat(max(1, t.h)), 0.9)
        return CGSize(width: max(12, CGFloat(t.w) * k), height: max(12, CGFloat(t.h) * k))
    }

    /// 加粗：记号之间的字描粗一圈
    private static func weigh(_ l: inout SegLayout, _ chars: [Character], all: Bool) {
        guard all || chars.contains(Things.boldOn) else { return }
        var on = false
        let heavy = chars.map { c -> Bool in if c == Things.boldOn { on = true } else if c == Things.boldOff { on = false }; return on || all }
        l.glyphs = l.glyphs.map { g in
            guard heavy.indices.contains(g.char), heavy[g.char], g.picture == nil, !g.note else { return g }
            var k = g.key; k.thin -= k.size * 0.042
            return PlacedGlyph(key: k, font: g.font, x: g.x, y: g.y, char: g.char, mid: g.mid)
        }
    }

    /// 注释的记号：一个小小的「注」，写在字的右上
    private static func mark(_ size: CGFloat, _ x: CGFloat, _ y: CGFloat, _ i: Int) -> PlacedGlyph? {
        guard let p = shape(["注"], Multiverse.face("kai").font(size * 0.52))[0].first else { return nil }
        let fs = CTFontGetSize(p.font)
        return PlacedGlyph(key: GlyphKey(font: CTFontCopyPostScriptName(p.font) as String, size: fs, glyph: p.glyph), font: p.font, x: x, y: y, char: i, mid: CGPoint(x: p.adv / 2, y: fs * 0.36), note: true)
    }

    /// 代替字的小图放多大：和字一样高，太长的缩一缩，要住得进字格
    private static func small(_ t: Thing, _ size: CGFloat) -> CGSize {
        let r = CGFloat(max(1, t.w)) / CGFloat(max(1, t.h)), h = min(size * 1.02, size * 1.75 / r)
        return CGSize(width: h * r, height: h)
    }
    private static func stamp(_ t: Thing, _ b: Things.Bag, _ font: UIFont, _ size: CGFloat, _ x: CGFloat, _ y: CGFloat, _ i: Int) -> PlacedGlyph {
        let u = b.folder.appendingPathComponent(t.file)
        return PlacedGlyph(key: GlyphKey(font: u.path, size: size, glyph: 0), font: font, x: x, y: y, char: i, mid: .zero, picture: u)
    }

    /// 一格格的栏：第一条栏线离卷首多远，栏多宽，上下边框在哪里
    struct Grid {
        let start: CGFloat, pitch: CGFloat, top: CGFloat, bottom: CGFloat
        // 字大了，栏跟着宽
        static var sutra: Grid { Grid(start: 20, pitch: 44.7 * Layout.zoom, top: 83, bottom: 777) }
        static var bound: Grid { Grid(start: 8.7, pitch: 44 * Layout.zoom, top: 186.7, bottom: 770) }
    }

    /// from：第一行从多低的地方接着写（书被批注隔开，正文还是连着的）
    static func seg(_ chars: [Character], face: Face, style: Style, from: CGFloat = 0, bag: Things.Bag? = nil) -> SegLayout {
        var l = column(chars, font: face.font(style.size), style: style, from: from, bag: bag, face: face)
        weigh(&l, chars, all: style.heavy)
        return l
    }

    /// 磁青经和线装书的题目：和正文一样站在栏里，作者在同一行的下面
    static func heading(_ chars: [Character], face: Face, small: Face, form: Form) -> SegLayout {
        let sutra = form == .sutra, grid = sutra ? Grid.sutra : Grid.bound, wide = grid.pitch * (sutra ? 2 : 1), top: CGFloat = sutra ? 104 : 198
        let dot = chars.firstIndex(of: "·").flatMap { $0 > 0 ? $0 : nil } ?? chars.count
        let name = Array(chars[..<dot]), count = CGFloat(max(1, name.reversed().drop { $0.isWhitespace }.count)), room: CGFloat = sutra ? 470 : 440
        var size = min(sutra ? 74 : 33 * max(1, Layout.zoom), wide * (sutra ? 0.83 : 0.76), room / count / max(1, face.scale * 0.96)), out = SegLayout()
        while true {
            out = column(name, font: face.font(size), style: Style(size: size, pitch: wide, track: sutra ? 1.06 : 1.08, top: 0, bottom: 9999), face: face)
            out.height -= CGFloat(name.count) - count > 0 ? size : 0             // 题目后面的空格不算
            guard out.height > room + 1, size > 14 else { break }
            size *= 0.94
        }
        if dot < chars.count {
            let who = Array(chars[(dot + 1)...]), lead = who.prefix { $0.isWhitespace }.count, fs: CGFloat = sutra ? 21 : 23
            let w = column(Array(who.dropFirst(lead)), font: small.font(fs), style: Style(size: fs, pitch: wide, track: 1.12, top: 0, bottom: 9999), face: small)
            let y = max(out.height + 24, (sutra ? 735 : 742) - top - w.height)
            out.glyphs += w.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x, y: $0.y + y, char: $0.char + dot + 1 + lead, mid: $0.mid) }
            out.carets += Array(repeating: CGPoint(x: -wide / 2, y: y), count: lead) + w.carets.map { CGPoint(x: $0.x, y: $0.y + y) }
            out.height = y + w.height
        }
        return out
    }

    // MARK: 横排

    static let pageWidth: CGFloat = 402
    /// 正在照哪一种格子排；没有格子的是空的。排一卷之前放好，排完拿走
    static var rule: Ruled?
    static var margin: CGFloat { rule?.left ?? 30 }
    static var measure: CGFloat { rule.map { $0.right - $0.left } ?? pageWidth - margin * 2 }
    /// 一个字往右走多远：段首空两格要用
    static func step(_ face: Face, _ size: CGFloat) -> CGFloat {
        let f = face.font(size) as CTFont; var g = [CGGlyph(0)], a = CGSize.zero
        CTFontGetGlyphsForCharacters(f, [0x6C38], &g, 1); CTFontGetAdvancesForGlyphs(f, .horizontal, g, &a, 1)
        return min(a.width, size * widest)
    }

    /// 有的字体字身留得很宽，字会散开；一个字最多占字号的这么多倍
    private static let widest: CGFloat = 1.18

    /// 图和表格自己占一块，上下的字各排各的
    static func lines(_ chars: [Character], face: Face, style s: Style, from: CGFloat = 0, bag: Things.Bag? = nil) -> SegLayout {
        guard let bag, chars.contains(where: { kind($0, bag) == .block }) else {
            var l = text(chars, face: face, style: s, from: from, bag: bag)
            weigh(&l, chars, all: s.heavy)
            return l
        }
        var out = SegLayout(), y: CGFloat = 0, i = 0
        out.flat = true; out.pitch = s.pitch; out.size = s.size; out.width = measure
        while i < chars.count {
            if kind(chars[i], bag) == .block, let n = Things.index(chars[i]) {
                let z = fit(bag.list[n], measure, rule?.most ?? 520, face), high = rule?.full(z.height + 16) ?? z.height + 16
                out.blocks.append(PlacedBlock(char: i, thing: n, rect: CGRect(x: (measure - z.width) / 2, y: y + (high - z.height) / 2, width: z.width, height: z.height)))
                out.carets.append(CGPoint(x: 0, y: y)); y += high; i += 1
                continue
            }
            var j = i
            while j < chars.count, kind(chars[j], bag) != .block { j += 1 }
            let part = Array(chars[i..<j])
            if part.allSatisfy({ $0.isWhitespace || Things.silent($0) }) { out.carets += part.map { _ in CGPoint(x: 0, y: y) }; i = j; continue }
            let l = text(part, face: face, style: s, from: i == 0 ? from : 0, bag: bag)
            out.glyphs += l.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x, y: $0.y + y, char: $0.char + i, mid: $0.mid, picture: $0.picture, note: $0.note) }
            out.carets += l.carets.dropLast().map { CGPoint(x: $0.x, y: $0.y + y) }
            y += l.height; i = j
        }
        out.carets.append(CGPoint(x: 0, y: max(0, y - s.pitch)))
        out.height = y
        weigh(&out, chars, all: s.heavy)
        return out
    }

    private static func text(_ given: [Character], face: Face, style s: Style, from: CGFloat = 0, bag: Things.Bag?) -> SegLayout {
        var out = SegLayout()
        let measure = Layout.measure - s.inset * 2
        out.flat = true; out.pitch = s.pitch; out.size = s.size; out.width = Layout.measure
        // 占位的先换成系统认得的空位，留出该有的宽度
        let kinds = given.map { kind($0, bag) }
        var chars = given
        for (i, k) in kinds.enumerated() { if k == .silent { chars[i] = "\u{2060}" } else if k == .note || k == .glyph { chars[i] = "\u{FFFC}" } }
        let str = String(chars), total = (str as NSString).length
        var map = [Int](), starts = [Int]()
        for (i, c) in chars.enumerated() { starts.append(map.count); for _ in 0..<c.utf16.count { map.append(i) } }
        map.append(chars.count)
        out.carets = Array(repeating: .zero, count: chars.count + 1)
        guard total > 0 else { out.height = s.pitch; return out }
        let words = NSMutableAttributedString(string: str, attributes: [.font: face.font(s.size)])
        dress(words, face.font(s.size), face.latin)
        var one = [CGGlyph](repeating: 0, count: 1), adv = CGSize.zero
        CTFontGetGlyphsForCharacters(face.font(s.size), [0x6C38], &one, 1)                       // 永
        CTFontGetAdvancesForGlyphs(face.font(s.size), .horizontal, one, &adv, 1)
        let tuck = min(0, s.size * widest - adv.width)                                            // 太宽就收回来这么多
        if tuck < -0.5 { for (i, c) in chars.enumerated() where kinds[i] == .full { words.addAttribute(NSAttributedString.Key.kern, value: tuck, range: NSRange(location: starts[i], length: c.utf16.count)) } }
        if face.latin != nil {                                                                    // 中文和英文挨着，中间空一点
            for i in chars.indices.dropLast() where (kinds[i] == .full && kinds[i + 1] == .side) || (kinds[i] == .side && kinds[i + 1] == .full) {
                words.addAttribute(NSAttributedString.Key.kern, value: s.size * 0.14 + (tuck < -0.5 && kinds[i] == .full ? tuck : 0), range: NSRange(location: starts[i], length: chars[i].utf16.count))
            }
        }
        let whole = Latin.english(given), dip = rule == nil ? 0 : Heart.sink(face.font(s.size), face.font(s.size).pointSize, pitch: s.pitch, sits: s.sits) + s.lower          // 有格线：真的居中，或者站在线上
        for (i, k) in kinds.enumerated() where k == .note || k == .glyph {
            let w = k == .note ? s.size * 0.58 : small(bag!.list[Things.index(given[i])!], s.size).width + 1
            words.addAttribute(NSAttributedString.Key(kCTRunDelegateAttributeName as String), value: Gap.of(w, s.size), range: NSRange(location: starts[i], length: 1))
        }
        let setter = CTTypesetterCreateWithAttributedString(words)
        var at = 0, line = 0
        while at < total {
            // 接在夹注后面的，头一行从半中间开始；剩的地方放不下一个字，就从下一行起
            let lead = at == 0 && line == 0 ? max(0, from - s.inset) : 0, wide = measure - lead
            if lead > 0, wide < s.size * 1.3 { line = 1; continue }
            let n = max(1, CTTypesetterSuggestLineBreak(setter, at, Double(wide))), last = min(at + n, total), top = CGFloat(line) * s.pitch
            var ct = CTTypesetterCreateLine(setter, CFRange(location: at, length: n))
            // 占满的一行两头对齐，段末不动
            if last < total, !chars[map[last - 1]].isNewline, !whole || CTLineGetTypographicBounds(ct, nil, nil, nil) > Double(wide) * 0.93, let j = CTLineCreateJustifiedLine(ct, 1, Double(wide)) { ct = j }
            let edge = s.inset + lead
            for run in CTLineGetGlyphRuns(ct) as? [CTRun] ?? [] {
                let m = CTRunGetGlyphCount(run)
                guard m > 0, let f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] else { continue }
                let raw = f as! CTFont, mended = mend(raw, main: face.font(s.size).fontName, size: s.size), font = mended.font, fs = CTFontGetSize(font), name = CTFontCopyPostScriptName(font) as String
                let foreign = name == face.latin?.ps, thin = foreign ? -CGFloat(face.latin?.bold ?? 0) * fs : mended.thin
                var gs = [CGGlyph](repeating: 0, count: m), ps = [CGPoint](repeating: .zero, count: m), ix = [CFIndex](repeating: 0, count: m), ad = [CGSize](repeating: .zero, count: m)
                CTRunGetGlyphs(run, CFRange(), &gs); CTRunGetPositions(run, CFRange(), &ps); CTRunGetStringIndices(run, CFRange(), &ix)
                CTFontGetAdvancesForGlyphs(font, .horizontal, gs, &ad, m)
                for k in 0..<m {
                    let ch = map[min(ix[k], total)]
                    if ch < chars.count, chars[ch].isWhitespace || kinds[ch] == .silent { continue }
                    if ch < chars.count, kinds[ch] == .note { if let g = mark(s.size, edge + ps[k].x + s.size * 0.29, top + s.pitch * 0.5 + dip - s.size * 0.24, ch) { out.glyphs.append(g) }; continue }
                    if ch < chars.count, kinds[ch] == .glyph {
                        let t = bag!.list[Things.index(given[ch])!], z = small(t, s.size)
                        out.glyphs.append(stamp(t, bag!, face.font(s.size), z.height, edge + ps[k].x + z.width / 2, top + s.pitch * 0.5 + (s.sits ? dip : 0), ch)); continue
                    }
                    let mid = CGPoint(x: ad[k].width / 2, y: (foreign ? face.font(s.size).pointSize : fs) * 0.36)       // 英文和中文坐在同一条线上
                    out.glyphs.append(PlacedGlyph(key: GlyphKey(font: name, size: fs, glyph: gs[k], thin: thin), font: font, x: edge + ps[k].x + mid.x / mended.scale + (tuck < -0.5 && kind(chars[ch]) == .full ? tuck / 2 : 0), y: top + s.pitch * 0.5 + (rule == nil || foreign ? dip : Heart.sink(font, fs, pitch: s.pitch, sits: s.sits) + s.lower), char: ch, mid: mid))
                }
            }
            for c in map[at]..<max(map[at], map[last]) { out.carets[c] = CGPoint(x: edge + CTLineGetOffsetForStringIndex(ct, starts[c], nil), y: top) }
            if last >= total {
                if chars.last?.isNewline == true { line += 1; out.carets[chars.count] = CGPoint(x: 0, y: CGFloat(line) * s.pitch) }
                else { out.carets[chars.count] = CGPoint(x: edge + CTLineGetOffsetForStringIndex(ct, total, nil), y: top) }
            }
            at = last; line += 1
        }
        out.height = CGFloat(line) * s.pitch
        return out
    }

    /// 文章还没写题目：给题目留的一块空地
    static func blank(_ form: Form, lanes: Lanes? = nil) -> SegLayout {
        var o = SegLayout(); o.flat = form.flat
        let wide: CGFloat = switch form { case .page: measure; case .scroll: 62; case .sutra: Grid.sutra.pitch * 2; case .bound: Grid.bound.pitch; default: lanes?.pitch ?? 62 }
        o.size = form.flat ? 38 : min(wide * 0.76, 50); o.pitch = form.flat ? 56 : wide; o.width = wide; o.height = form.flat ? 56 : 240
        o.carets = [form.flat ? .zero : CGPoint(x: -wide / 2, y: 0)]
        return o
    }

    /// 白页的题目：几个字占去半页，一行靠左，一行靠右，错开
    static func poster(_ chars: [Character], face: Face, small: Face) -> SegLayout {
        var out = SegLayout()
        out.flat = true; out.pitch = 1; out.size = 60; out.width = measure
        let dot = chars.firstIndex(of: "·").flatMap { $0 > 0 ? $0 : nil } ?? chars.count
        let at = chars[..<dot].indices.filter { !chars[$0].isWhitespace }, n = at.count
        let words = chars[..<dot].split(whereSeparator: \.isWhitespace)
        if Latin.english(Array(chars[..<dot])) { return english(chars, dot, face: face, small: small) }
        if n > 12 || words.count > 1 && Tidy.heading(String(words[0])) != nil { return chapter(chars, face: face) }
        out.carets = Array(repeating: .zero, count: chars.count + 1)
        let spill: CGFloat = rule == nil ? 11 : 0                      // 有格线、边框的，题目不出界
        let rows: [Int] = n <= 1 ? [n] : n <= 4 ? [(n + 1) / 2, n / 2] : n <= 8 ? [(n + 1) / 2, n / 2] : stride(from: 0, to: n, by: 5).map { min(5, n - $0) }
        var y: CGFloat = 0, i = 0, free: CGFloat = 0
        for (r, count) in rows.enumerated() where count > 0 {
            let most: CGFloat = n == 2 ? (r == 0 ? 270 : 196) : n == 1 ? 280 : 190
            let size = min(most, (measure + spill * 2) / CGFloat(count)) / max(1, face.scale), step = size * max(1, face.scale), wide = step * CGFloat(count)
            let x0 = r % 2 == 0 ? -spill : measure + spill - wide
            if n == 2, r == 1 { y -= step * 0.20 }                       // 两个字的题目，下面那个往上咬一口
            for c in 0..<count {
                let k = at[i]
                for p in shape([chars[k]], face.font(size), face.latin)[0] {
                    let fs = CTFontGetSize(p.font)
                    out.glyphs.append(PlacedGlyph(key: GlyphKey(font: CTFontCopyPostScriptName(p.font) as String, size: fs, glyph: p.glyph, thin: p.thin), font: p.font,
                                                  x: x0 + (CGFloat(c) + 0.5) * step, y: y + step / 2, char: k, mid: CGPoint(x: p.adv / 2, y: fs * 0.36)))
                }
                out.carets[k] = CGPoint(x: x0 + CGFloat(c) * step, y: y)
                i += 1
            }
            free = r % 2 == 0 ? 0 : x0
            y += step * 0.98
        }
        if dot < chars.count {
            let who = Array(chars[(dot + 1)...]), lead = who.prefix { $0.isWhitespace }.count
            let l = lines(Array(who.dropFirst(lead)), face: small, style: Style(size: 15, pitch: 22, track: 1))
            let need = l.glyphs.map(\.x).max() ?? 0, beside = free > need + 24, top = beside ? y - 30 : y + 10     // 下面那行左边空着，就写在那里
            out.glyphs += l.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x, y: $0.y + top, char: $0.char + dot + 1 + lead, mid: $0.mid) }
            for (j, c) in l.carets.enumerated() where dot + 1 + lead + j < out.carets.count { out.carets[dot + 1 + lead + j] = CGPoint(x: c.x, y: c.y + top) }
            if !beside { y = top + 22 }
        }
        out.height = y
        return out
    }

    /// 简册、经折装、羊皮横着排的题目：和正文一样站在行里，字大一点，作者跟在后面，写不下另起一行
    static func caption(_ chars: [Character], face: Face, small: Face, _ r: Ruled) -> SegLayout {
        let dot = chars.firstIndex(of: "·").flatMap { $0 > 0 ? $0 : nil } ?? chars.count, name = Array(chars[..<dot]), k: CGFloat = r.form == .vellum ? 1.5 : r.form == .slips ? 1.16 : 1.3
        func style(_ k: CGFloat) -> Style { var s = Style(size: r.size * zoom * k, pitch: r.pitch, track: 1); s.lower = r.lower; return s }
        var out = lines(name, face: face, style: style(k)); out.pitch = 1
        guard dot < chars.count else { return out }
        let who = Array(chars[(dot + 1)...]), lead = who.prefix { $0.isWhitespace }.count, end = out.carets.last ?? .zero, st = style(0.8)
        let probe = lines(Array(who.dropFirst(lead)), face: small, style: st), wide = probe.carets.last?.x ?? 0, same = probe.height <= r.pitch * 1.5 && end.x + st.size * 0.8 + wide <= measure
        let dx = same ? end.x + st.size * 0.8 : 0, dy = same ? end.y : out.height
        out.glyphs += probe.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x + dx, y: $0.y + dy, char: $0.char + dot + 1 + lead, mid: $0.mid) }
        out.carets += Array(repeating: CGPoint(x: dx, y: dy), count: lead) + probe.carets.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        if !same { out.height += probe.height }
        return out
    }
    /// 册页横着排的头一开：题目写满半开，作者小字在右下
    static func plaque(_ chars: [Character], face: Face, small: Face, _ r: Ruled) -> SegLayout {
        var out = SegLayout(); out.flat = true; out.pitch = 1; out.width = measure; out.height = CGFloat(r.leaf) * r.pitch
        let dot = chars.firstIndex(of: "·").flatMap { $0 > 0 ? $0 : nil } ?? chars.count
        var rows: [[Int]] = [[]]; for i in 0..<dot { if chars[i].isWhitespace { if !rows[rows.count - 1].isEmpty { rows.append([]) } } else { rows[rows.count - 1].append(i) } }
        rows.removeAll(where: \.isEmpty)
        // 超过六个字分两行，再长就再分
        rows = rows.flatMap { w -> [[Int]] in let n = w.count > 6 ? Int((Double(w.count) / 6).rounded(.up)) : 1, each = (w.count + n - 1) / n; return stride(from: 0, to: w.count, by: each).map { Array(w[$0..<min(w.count, $0 + each)]) } }
        let most = CGFloat(rows.map(\.count).max() ?? 1), size = min(85, measure / (most + 0.6), out.height * 0.72 / CGFloat(max(1, rows.count)) / 1.2) / max(1, face.scale); out.size = size
        out.carets = Array(repeating: .zero, count: chars.count + 1)
        let step = size * max(1, face.scale) * 1.12, high = step * CGFloat(rows.count), top = (out.height - high) * 0.42
        for (n, w) in rows.enumerated() { for (j, i) in w.enumerated() {
            let x = measure / 2 + (CGFloat(j) - CGFloat(w.count - 1) / 2) * step, y = top + (CGFloat(n) + 0.5) * step
            for p in shape([chars[i]], face.font(size), face.latin)[0] { let fs = CTFontGetSize(p.font); out.glyphs.append(PlacedGlyph(key: GlyphKey(font: CTFontCopyPostScriptName(p.font) as String, size: fs, glyph: p.glyph, thin: p.thin), font: p.font, x: x, y: y, char: i, mid: CGPoint(x: p.adv / 2, y: fs * 0.36))) }
            out.carets[i] = CGPoint(x: x - step / 2, y: y - step / 2)
        } }
        for i in out.carets.indices.dropFirst() where out.carets[i] == .zero { out.carets[i] = CGPoint(x: out.carets[i - 1].x + step, y: out.carets[i - 1].y) }
        if dot < chars.count {
            let who = Array(chars[(dot + 1)...]), lead = who.prefix { $0.isWhitespace }.count, l = lines(Array(who.dropFirst(lead)), face: small, style: Style(size: min(26, size * 0.34), pitch: 34, track: 1)), dx = max(0, measure - (l.carets.last?.x ?? 0) - 18), dy = min(out.height - 40, top + high + 18)
            out.glyphs += l.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x + dx, y: $0.y + dy, char: $0.char + dot + 1 + lead, mid: $0.mid) }
            for (j, c) in l.carets.enumerated() where dot + 1 + lead + j < out.carets.count { out.carets[dot + 1 + lead + j] = CGPoint(x: c.x + dx, y: c.y + dy) }
        }
        return out
    }

    /// 羊皮抄本的段落号：每段开头一个，朱笔画的
    static func pilcrow(_ size: CGFloat, _ pitch: CGFloat) -> PlacedGlyph? {
        guard let u = Bundle.main.url(forResource: "pilcrow", withExtension: "png") else { return nil }
        let s = size * 0.98, f = CTFontCreateWithName("Helvetica" as CFString, s, nil)
        return PlacedGlyph(key: GlyphKey(font: "段落号", size: s, glyph: 0), font: f, x: size * 0.38, y: pitch / 2 - size * 0.02, char: 0, mid: CGPoint(x: s / 2, y: s / 2), picture: u, red: true)
    }

    /// 英文题目：一个词不拆开，排成几行大字，最长的词正好放得下；作者小字在下面
    private static func english(_ chars: [Character], _ dot: Int, face: Face, small: Face) -> SegLayout {
        let name = Array(chars[..<dot]), font = face.font(100)
        var wide: CGFloat = 1                                      // 最长的词，按字号 100 量
        for w in name.split(whereSeparator: \.isWhitespace) {
            var n: CGFloat = 0
            for p in shape(Array(w), font, face.latin).joined() { n += p.adv }
            wide = max(wide, n)
        }
        let size = min(name.count > 28 ? 40 : 66, max(20, (measure - 8) / wide * 100))
        var out = lines(name, face: face, style: Style(size: size, pitch: rule?.full(size * 1.16) ?? size * 1.16, track: 1))
        out.pitch = 1; out.size = size
        guard dot < chars.count else { return out }
        let who = Array(chars[(dot + 1)...]), lead = who.prefix { $0.isWhitespace }.count, top = out.height + 8
        let l = lines(Array(who.dropFirst(lead)), face: small, style: Style(size: 15, pitch: 22, track: 1))
        out.glyphs += l.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x, y: $0.y + top, char: $0.char + dot + 1 + lead, mid: $0.mid) }
        out.carets += Array(repeating: CGPoint(x: 0, y: top), count: lead) + l.carets.map { CGPoint(x: $0.x, y: $0.y + top) }
        out.height = top + 22
        return out
    }

    /// 长的章名，像「第一回 甄士隐梦幻识通灵 贾雨村风尘怀闺秀」：在空格处分行，头一行小，后面的大
    private static func chapter(_ chars: [Character], face: Face) -> SegLayout {
        var out = SegLayout()
        out.flat = true; out.pitch = 1; out.size = 34; out.width = measure
        out.carets = Array(repeating: .zero, count: chars.count + 1)
        var y: CGFloat = 0, i = 0, row = 0
        while i < chars.count {
            if chars[i].isWhitespace { out.carets[i] = CGPoint(x: 0, y: y); i += 1; continue }
            var j = i
            while j < chars.count, !chars[j].isWhitespace { j += 1 }
            let part = Array(chars[i..<j]), lead = row == 0 && part.count <= 8 && j < chars.count
            let size: CGFloat = lead ? 22 : min(part.count <= 7 ? 74 : 44, max(27, measure / CGFloat(max(4, part.count)) / max(1, face.scale) * 0.98))
            let l = lines(part, face: face, style: Style(size: size, pitch: rule?.full(size * 1.3) ?? size * (lead ? 1.5 : 1.32), track: 1))
            out.glyphs += l.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x, y: $0.y + y, char: $0.char + i, mid: $0.mid) }
            for (k, c) in l.carets.enumerated() { out.carets[i + k] = CGPoint(x: c.x, y: c.y + y) }
            y += l.height + (lead && rule == nil ? 8 : 0); i = j; row += 1
        }
        out.height = y
        return out
    }

    /// 题目：一行大字，作者小字写在左边。「题目 · 作者」里的那个点不画
    static func title(_ chars: [Character], face: Face, small: Face) -> SegLayout {
        let dot = chars.firstIndex(of: "·").flatMap { $0 > 0 ? $0 : nil } ?? chars.count
        var name = Array(chars[..<dot]).map { $0.isWhitespace ? "　" : $0 }, count = CGFloat(max(1, name.reversed().drop { $0 == "　" }.count)), rows: CGFloat = 1
        if count > 12, name.contains("　") {                        // 长的章名在空格处分成几行
            name = name.map { $0 == "　" ? "\n" : $0 }
            let parts = name.split(separator: "\n")
            count = CGFloat(parts.map(\.count).max() ?? 1); rows = CGFloat(name.split(separator: "\n", omittingEmptySubsequences: false).count)
        }
        var size = max(38, min(rows > 1 ? 52 : 71, (bottom - 64) / count / max(1, face.scale * 0.96))), out = SegLayout()
        while true {
            out = column(name, font: face.font(size), style: Style(size: size, pitch: size * 1.08, track: 1, top: 0, bottom: bottom - 64), face: face)
            // 有的字体字身比字号宽，排下来多出一行，就再小一点
            guard size > 38, out.width > size * 1.08 * (rows + 0.5) else { break }
            size = max(38, size * 0.95)
        }
        out.height = min(out.height, bottom - 64)                  // 题目后面的空格不算
        let shift = 65 - size * 0.54                               // 第一行的中线离卷首 65
        out.glyphs = out.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x - shift, y: $0.y, char: $0.char, mid: $0.mid) }
        out.carets = out.carets.map { CGPoint(x: $0.x - shift, y: $0.y) }
        out.width += shift + 6
        guard dot < chars.count else { return out }
        let who = Array(chars[(dot + 1)...]), lead = who.prefix { $0.isWhitespace }.count
        let w = column(Array(who.dropFirst(lead)), font: small.font(14), style: Style(size: 14, pitch: 24, track: 1.14, top: 0, bottom: 400), face: small)
        let x = -out.width + 2, y = max(0, min(269, bottom - 64 - w.height))
        out.glyphs += w.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x + x, y: $0.y + y, char: $0.char + dot + 1 + lead, mid: $0.mid) }
        out.carets += Array(repeating: CGPoint(x: x - 12, y: y), count: lead) + w.carets.map { CGPoint(x: $0.x + x, y: $0.y + y) }
        out.width += w.width + 4
        return out
    }

    /// 草书里的一句，当场换成好认的字：位置一点不动，只换字形
    static func clear(_ l: SegLayout, _ chars: [Character], _ range: Range<Int>, _ face: Face) -> [PlacedGlyph] {
        let r = range.clamped(to: 0..<chars.count)
        guard !r.isEmpty else { return l.glyphs }
        let pieces = shape(Array(chars[r]), face.font(l.size))
        return l.glyphs.map { g in
            guard r.contains(g.char), kind(chars[g.char]) == .full, let p = pieces[g.char - r.lowerBound].first, pieces[g.char - r.lowerBound].count == 1 else { return g }
            let fs = CTFontGetSize(p.font)
            return PlacedGlyph(key: GlyphKey(font: CTFontCopyPostScriptName(p.font) as String, size: fs, glyph: p.glyph, thin: p.thin), font: p.font, x: g.x, y: g.y, char: g.char, mid: CGPoint(x: p.adv / 2, y: fs * 0.36))
        }
    }

    private struct Piece { let glyph: CGGlyph, font: CTFont, x: CGFloat, adv: CGFloat; var thin: CGFloat = 0 }

    /// 这一截字是别的字体补来的：缩到和本来的字一样大
    private static func mend(_ f: CTFont, main: String, size: CGFloat) -> (font: CTFont, scale: CGFloat, thin: CGFloat) {
        let m = Multiverse.mend(main, with: CTFontCopyPostScriptName(f) as String)
        return m.scale == 1 ? (f, 1, 0) : (CTFontCreateCopyWithAttributes(f, CTFontGetSize(f) * m.scale, nil, nil), m.scale, m.thin * size)
    }

    /// 三家体挪到另一处：字的位置都不动，只换字形
    static func move(_ l: inout SegLayout, to s: Spot) {
        let name = s.name; var fonts: [CGFloat: CTFont] = [:]
        for i in l.glyphs.indices where l.glyphs[i].key.font.hasPrefix(Spot.ps) {
            let g = l.glyphs[i], k = g.key, f = fonts[k.size] ?? { let f = Face.variant(s, k.size) as CTFont; fonts[k.size] = f; return f }()
            l.glyphs[i] = PlacedGlyph(key: GlyphKey(font: name, size: k.size, glyph: k.glyph, turned: k.turned, inked: k.inked, thin: k.thin), font: f, x: g.x, y: g.y, char: g.char, mid: g.mid, picture: g.picture, note: g.note)
        }
    }

    /// 借来的字跟着原来的笔迹：手写的有大有小、有高有低，借来的也别一个个一般齐。同一个字每回都一样
    static func loosen(_ l: inout SegLayout, _ main: String, sway: Double? = nil) {
        guard let w = sway ?? Foundry.cards.first(where: { $0.ps == main })?.sway, w > 0.12 else { return }
        let most = min(w, 0.22) * 1.2
        for i in l.glyphs.indices {
            let g = l.glyphs[i], k = g.key
            guard k.font != main, !k.inked, !k.turned, !g.note, g.picture == nil else { continue }
            // 打散字形的编号，取出三个 -1…1
            var h = UInt32(k.glyph) &* 2_654_435_761; func roll() -> CGFloat { h ^= h >> 15; h = h &* 2_246_822_519; h ^= h >> 13; return CGFloat(h % 9) / 4 - 1 }
            let s = exp(roll() * most) * 0.97, size = (k.size * s * 4).rounded() / 4, z = size / k.size
            l.glyphs[i] = PlacedGlyph(key: GlyphKey(font: k.font, size: size, glyph: k.glyph, thin: k.thin * z), font: CTFontCreateCopyWithAttributes(g.font, size, nil, nil),
                                      x: g.x + roll() * size * 0.035, y: g.y + roll() * size * 0.04, char: g.char, mid: CGPoint(x: g.mid.x * z, y: g.mid.y * z))
        }
    }

    /// 拍来的字体缺的字，一个个指定从哪款借。交给 CoreText 挑的话，它会顺着前一个字用下去，同一个「今」前后两个样
    /// 英文那几截换成配好的英文字体
    private static func dress(_ s: NSMutableAttributedString, _ font: UIFont, _ latin: Latin?) {
        defer {
            if let latin, let f = english(latin, font) {
                let chars = Array(s.string); var at = [0]; for c in chars { at.append(at.last! + c.utf16.count) }
                for r in Latin.runs(chars) { s.addAttribute(.font, value: f, range: NSRange(location: at[r.lowerBound], length: at[r.upperBound] - at[r.lowerBound])) }
            }
        }
        guard !Foundry.near(font.fontName).isEmpty, let list = font.fontDescriptor.object(forKey: .cascadeList) as? [UIFontDescriptor] else { return }
        let t = s.string as NSString, from = list.map { UIFont(descriptor: $0, size: font.pointSize) }; var i = 0
        func has(_ f: UIFont, _ u: [UInt16]) -> Bool { var g = [CGGlyph](repeating: 0, count: u.count); return CTFontGetGlyphsForCharacters(f, u, &g, u.count) }
        while i < t.length {
            let r = t.rangeOfComposedCharacterSequence(at: i), u = Array(t.substring(with: r).utf16); i = r.location + r.length
            guard let c = u.first, c >= 0x2E80 || (0x2010...0x2027).contains(c), !has(font, u), let f = from.first(where: { has($0, u) }) else { continue }
            s.addAttribute(.font, value: f, range: r)
        }
    }

    /// 配在这款中文字体旁边，英文该多大：照中文的字面来
    private static func english(_ l: Latin, _ font: UIFont) -> UIFont? {
        let s: CGFloat = font.pointSize * CGFloat(l.k) * Multiverse.breadth(font.fontName) / 91
        return UIFont(name: l.ps, size: s).map { UIFont(descriptor: $0.fontDescriptor.addingAttributes([.cascadeList: [font.fontDescriptor]]), size: s) }
    }

    /// 让 CoreText 挑字体、补缺字、合并组合符号，位置我们自己排
    private static func shape(_ chars: [Character], _ font: UIFont, _ latin: Latin? = nil) -> [[Piece]] {
        var out = [[Piece]](repeating: [], count: chars.count)
        let str = String(chars), total = (str as NSString).length
        guard total > 0 else { return out }
        var map = [Int](); map.reserveCapacity(total)
        for (i, c) in chars.enumerated() { for _ in 0..<c.utf16.count { map.append(i) } }
        guard map.count == total else { return out }
        let words = NSMutableAttributedString(string: str, attributes: [.font: font, .ligature: 0]); dress(words, font, latin)
        let line = CTLineCreateWithAttributedString(words)
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let n = CTRunGetGlyphCount(run)
            guard n > 0, let f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] else { continue }
            var gs = [CGGlyph](repeating: 0, count: n), ps = [CGPoint](repeating: .zero, count: n)
            var ix = [CFIndex](repeating: 0, count: n), ad = [CGSize](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &gs); CTRunGetPositions(run, CFRange(), &ps)
            CTRunGetStringIndices(run, CFRange(), &ix); CTRunGetAdvances(run, CFRange(), &ad)
            var m = mend(f as! CTFont, main: font.fontName, size: font.pointSize)
            if let latin, CTFontCopyPostScriptName(m.font) as String == latin.ps { m.thin = -CGFloat(latin.bold) * CTFontGetSize(m.font) }
            for k in 0..<n where ix[k] < total { out[map[ix[k]]].append(Piece(glyph: gs[k], font: m.font, x: ps[k].x, adv: ad[k].width * m.scale, thin: m.thin)) }
        }
        return out
    }

    // MARK: 双行夹注

    /// 像古书里的注：两行小字并排夹在正文的一栏里，先右后左（横排是先上后下），两行一样长，注完了正文接着往下写。
    /// from：从这一栏多低的地方接起；next 是正文从哪里接着写
    static func tuck(_ given: [Character], face: Face, style s: Style, from: CGFloat, flat: Bool) -> SegLayout {
        var start = flat ? s.inset : 0, room = flat ? measure : s.bottom - s.top, band = max(0, s.bands.lastIndex { $0.lowerBound <= from + 0.5 } ?? 0)
        if !s.bands.isEmpty { start = s.bands[band].lowerBound; room = s.bands[band].upperBound }
        let q = s.cells ? s.size * s.track * 0.46 : min(s.size * 0.62, s.pitch * 0.46), gap = s.size * 0.2, half = min(q * 0.6, s.pitch * 0.24)
        let chars = given.indices.map { i -> Character in given[i].isNewline ? " " : flat || given[i] == "’" && i > 0 && given[i - 1].isASCII && given[i - 1].isLetter ? given[i] : upright[given[i]] ?? given[i] }
        let pieces = shape(chars, face.font(q), face.latin), kinds = chars.map { kind($0) }, one = q * (flat ? 1.06 : 1.12)
        var out = SegLayout(); out.flat = flat; out.pitch = s.pitch; out.size = q
        let wide = chars.indices.map { i -> CGFloat in
            let w = pieces[i].reduce(0) { $0 + $1.adv }
            switch kinds[i] {
            case .space: return q * 0.3
            case .point, .mark: return one * 0.66
            case .open, .close: return min(w, q) * 0.8
            case .side: return w
            default: return max(one, min(w, q * widest))
            }
        }
        // 不能拆开的一小团：洋文词，和跟在字后面的标点
        var bits: [Range<Int>] = []
        for i in chars.indices {
            let stick = i > 0 && ([.point, .mark, .close].contains(kinds[i]) || kinds[i - 1] == .open || kinds[i] == .side && kinds[i - 1] == .side)
            if stick, let l = bits.last { bits[bits.count - 1] = l.lowerBound..<i + 1 } else { bits.append(i..<i + 1) }
        }
        let long = bits.map { r in r.reduce(0) { $0 + wide[$1] } }
        var at = 0, col = 0, y = from > start ? from + gap : start
        out.carets = Array(repeating: .zero, count: chars.count + 1)
        // 这一段写满了：绳下面还有就接着写，没有就换一行
        func turn() { if band + 1 < s.bands.count { band += 1 } else { band = 0; col += 1 }; if !s.bands.isEmpty { start = s.bands[band].lowerBound; room = s.bands[band].upperBound }; y = start }
        func row(_ r: Range<Int>, _ side: CGFloat) {
            var v = y
            for b in r { for i in bits[b] {
                let across = flat ? (CGFloat(col) + 0.5) * s.pitch + side * half : -(CGFloat(col) + 0.5) * s.pitch - side * half
                out.carets[i] = flat ? CGPoint(x: v, y: across - s.pitch / 2) : CGPoint(x: across, y: v)
                if kinds[i] != .space {
                    if flat {
                        for p in pieces[i] {
                            let fs = CTFontGetSize(p.font), name = CTFontCopyPostScriptName(p.font) as String
                            out.glyphs.append(PlacedGlyph(key: GlyphKey(font: name, size: fs, glyph: p.glyph, thin: p.thin), font: p.font, x: v + (p.x - pieces[i][0].x) + p.adv / 2 - (kinds[i] == .open ? q * 0.2 : 0), y: across, char: i, mid: CGPoint(x: p.adv / 2, y: q * 0.36)))
                        }
                    } else { place(pieces[i], i, kinds[i], across, v, wide[i], q, &out) }
                }
                v += wide[i]
            } }
        }
        while at < bits.count {
            let left = room - y
            if y > start, left < one * 1.02 { out.height = max(out.height, flat ? 0 : y); turn(); continue }
            // 剩下的够不够在这一栏里分成两行
            let all = long[at...].reduce(0, +); var m = at, sum: CGFloat = 0
            while m < bits.count, sum + long[m] / 2 < all / 2 || m == at { sum += long[m]; m += 1 }
            if max(sum, all - sum) <= left + 0.5 {
                row(at..<m, -1); row(m..<bits.count, 1)
                y += max(sum, all - sum); at = bits.count
            } else {
                func fill(_ a: Int) -> Int { var n = a, t: CGFloat = 0; while n < bits.count, t + long[n] <= left + 0.5 || n == a && y <= start { t += long[n]; n += 1 }; return n }
                let a = fill(at)
                if a == at { out.height = max(out.height, flat ? 0 : y); turn(); continue }
                let b = fill(a)
                row(at..<a, -1); row(a..<b, 1)
                out.height = max(out.height, flat ? 0 : room); at = b
                if at < bits.count { turn() } else { y = room }
            }
        }
        out.next = y + gap
        out.carets[chars.count] = flat ? CGPoint(x: y, y: CGFloat(col) * s.pitch) : CGPoint(x: -(CGFloat(col) + 0.5) * s.pitch, y: y)
        out.height = flat ? CGFloat(col + 1) * s.pitch : max(out.height, y)
        out.width = flat ? measure : CGFloat(col + 1) * s.pitch
        return out
    }

    /// 竖排用直角引号。只换样子，存着的字不变
    private static let upright: [Character: Character] = ["“": "「", "”": "」", "‘": "『", "’": "』"]

    private static func column(_ given: [Character], font: UIFont, style s: Style, from: CGFloat = 0, bag: Things.Bag? = nil, face: Face? = nil) -> SegLayout {
        let latin = face?.latin
        // 洋文词里的 ’ 是撇号，不是引号；占位的不交给字体
        let chars = given.indices.map { i -> Character in given[i] == "’" && i > 0 && given[i - 1].isASCII && given[i - 1].isLetter ? given[i] : Things.special(given[i]) ? "\u{2060}" : upright[given[i]] ?? given[i] }
        var out = SegLayout()
        out.pitch = s.pitch; out.size = s.size
        let pieces = shape(chars, font, latin), kinds = given.indices.map { Things.special(given[$0]) ? kind(given[$0], bag) : kind(chars[$0]) }, one = s.size * s.track
        var band = s.bands.lastIndex { $0.lowerBound <= from + 0.5 } ?? 0, room = s.bands.isEmpty ? s.bottom - s.top : s.bands[band].upperBound
        let head = s.bands.first?.lowerBound ?? 0, tall = s.bottom - s.top
        out.carets.reserveCapacity(chars.count + 1)
        var col = 0, y = from, filled = false
        var cx: CGFloat { -(CGFloat(col) + 0.5) * s.pitch }
        func wide(_ i: Int) -> CGFloat { pieces[i].reduce(0) { $0 + $1.adv } }
        func next() { out.height = max(out.height, y); col += 1; y = head; if !s.bands.isEmpty { band = 0; room = s.bands[0].upperBound } }
        /// 写到绳跟前：跳过去接着写；到底了才换一行
        func turn() { if band + 1 < s.bands.count { band += 1; y = s.bands[band].lowerBound; room = s.bands[band].upperBound } else { next() } }
        var fresh: Bool { y <= (s.bands.isEmpty ? 0 : s.bands[band].lowerBound) }
        var last: (x: CGFloat, y: CGFloat, hung: Int, ask: Bool)?          // 守格子的：前一个字的字心，标点挂在它旁边

        for (i, c) in chars.enumerated() {
            let k = kinds[i]
            var h: CGFloat
            if k == .block, let bag, let n = Things.index(given[i]) {
                // 图占整整几行的地方，后面的字照旧站在栏里
                if y > 0 { next() }
                let most = s.leaf > 0 ? CGFloat(s.leaf) * s.pitch - (s.whole ? 0 : 16) : 338, z = fit(bag.list[n], s.leaf > 0 ? most : max(s.pitch * 2, 338), tall, face ?? Multiverse.face("song"))
                let rows = s.whole ? CGFloat(s.leaf) : ((z.width + min(18, s.pitch * 0.4)) / s.pitch).rounded(.up), wide = rows * s.pitch
                // 这一折（半开）剩的不够，挪到下一折
                if s.leaf > 0, (s.phase + col) % s.leaf + Int(rows) > s.leaf { col += s.leaf - (s.phase + col) % s.leaf }
                out.carets.append(CGPoint(x: cx, y: 0))
                out.blocks.append(PlacedBlock(char: i, thing: n, rect: CGRect(x: -CGFloat(col) * s.pitch - wide + (wide - z.width) / 2, y: (tall - z.height) * 0.42, width: z.width, height: z.height)))
                out.height = max(out.height, tall)
                col += Int(rows) - 1; filled = true
                continue
            }
            if filled { filled = false; if k != .newline { next() } }
            switch k {
            case .silent, .block: h = 0
            case .note: h = s.size * 0.34
            case .glyph: h = max(one * 0.96, small(bag!.list[Things.index(given[i])!], s.size).height)
            case .newline: h = 0
            case .space: h = c == "　" ? one : s.size * 0.32
            case .point: h = one * 0.62
            case .mark: h = one * 0.92
            case .open, .close: h = min(wide(i), s.size) * 0.86
            case .side: h = wide(i)
            case .full: h = max(one, min(wide(i), s.size * widest) * 0.96)
            }
            if s.cells {
                switch k {
                case .point, .mark, .open, .close: h = 0
                case .full, .glyph: h = one
                case .space: h = c == "　" ? one : s.size * 0.32
                default: break
                }
                // 洋文占整数格：写完一个词，下一个字从新的一格起
                if k == .full || k == .open || k == .glyph { y = (y / one - 0.02).rounded(.up) * one }
                if k == .open, y + one > room + 0.5 { next() }
            }
            if k == .side, i == 0 || kinds[i - 1] != .side {       // 一个洋文词不从中间折断
                var n = h, j = i + 1
                while j < chars.count, kinds[j] == .side { n += wide(j); j += 1 }
                if !fresh, y + n > room, n <= room - (s.bands.isEmpty ? 0 : s.bands[band].lowerBound) { turn() }
            }
            // 点号、问号和收尾的引号可以挂在行外；开头的引号不留在行尾
            // 中文和英文挨着，中间空一点
            if latin != nil, !s.cells, !fresh, i > 0, (k == .side) != (kinds[i - 1] == .side), k == .full || kinds[i - 1] == .full { y += s.size * 0.14 }
            // 一段很短的（简册，绳和绳之间）：后面跟着的标点会压到绳上，就连着这个字一起跳过去
            if !s.bands.isEmpty, !fresh, k == .full {
                var n = h, j = i + 1
                while j < chars.count, [.point, .mark, .close].contains(kinds[j]) { n += kinds[j] == .close ? min(wide(j), s.size) * 0.86 : one * (kinds[j] == .point ? 0.62 : 0.92); j += 1 }
                if j > i + 1 { if kinds[j - 1] != .close { n -= one * 0.4 }; if y + n > room + 12 { turn() } }
            }
            if !fresh {
                if s.cells, k == .open {} else if k == .open { if y + h + one > room + 0.5 { turn() } }
                else if ![.point, .mark, .close, .newline, .space, .silent, .note].contains(k), y + h > room + 0.5 { turn() }
            }
            if s.cells, [.point, .mark, .open, .close].contains(k) {
                // 标点不占格：点号、收尾的引号在前一个字的右下角外面，开头的引号在后一个字的右上角
                let open = k == .open
                var u = last ?? (x: cx, y: y - one / 2, hung: 0, ask: false); if open { u = (x: cx, y: y + one / 2, hung: 0, ask: false) }
                let twice = !open && u.hung > 0 && !u.ask, right: CGFloat = twice ? 0.94 : open ? 0.72 : 0.66
                var low = u.y + s.size * (k == .close ? 0.46 : 0.4); if open { low = y + one * 0.14 } else if u.ask, u.hung > 0 { low = u.y + s.size * 0.62 }
                out.carets.append(CGPoint(x: cx, y: y - one * (open ? 0.07 : max(0.12, 0.24 - 0.06 * CGFloat(u.hung)))))          // 光标往回让一点：点字的下角选中的是标点
                hang(pieces[i], i, k, u.x + s.size * right, low, &out)
                if !open { last = (u.x, u.ask ? u.y + s.size * 0.2 : u.y, u.hung + 1, k == .mark) }
                continue
            }
            if s.cells { last = (cx, y + h / 2, 0, false) }
            out.carets.append(CGPoint(x: cx, y: y))
            if k == .newline { next(); continue }
            if k == .note { if let g = mark(s.size, cx + s.size * 0.44, y + s.size * 0.06, i) { out.glyphs.append(g) } }
            else if k == .glyph {
                // 竖着写也不转身，太宽的已经缩过
                let t = bag!.list[Things.index(given[i])!], z = small(t, s.size)
                out.glyphs.append(stamp(t, bag!, font, z.width > s.pitch * 0.98 ? z.height * s.pitch * 0.98 / z.width : z.height, cx, y + h / 2, i))
            } else if k != .space, k != .silent { place(pieces[i], i, k, cx, y, h, s.size, &out) }
            y += h
        }
        out.carets.append(CGPoint(x: cx, y: y))
        out.height = max(out.height, y)
        out.width = CGFloat(col + 1) * s.pitch
        return out
    }

    /// 点在字旁的标点：小一号，按墨迹自己的中心放
    private static func hang(_ ps: [Piece], _ i: Int, _ k: Kind, _ x: CGFloat, _ y: CGFloat, _ out: inout SegLayout) {
        for p in ps {
            let fs = CTFontGetSize(p.font) * 0.62, f = CTFontCreateCopyWithAttributes(p.font, fs, nil, nil), name = CTFontCopyPostScriptName(p.font) as String, turned = k == .open || k == .close
            var g = p.glyph; let r = CTFontGetBoundingRectsForGlyphs(f, .horizontal, &g, nil, 1)
            out.glyphs.append(PlacedGlyph(key: GlyphKey(font: name, size: fs, glyph: p.glyph, turned: turned, inked: true, thin: p.thin * 0.62), font: f, x: x, y: y, char: i, mid: CGPoint(x: r.midX, y: r.midY)))
        }
    }

    private static func place(_ ps: [Piece], _ i: Int, _ k: Kind, _ cx: CGFloat, _ y: CGFloat, _ h: CGFloat, _ size: CGFloat, _ out: inout SegLayout) {
        guard let first = ps.first else { return }
        let whole = ps.reduce(0) { $0 + $1.adv }
        for p in ps {
            let fs = CTFontGetSize(p.font), name = CTFontCopyPostScriptName(p.font) as String
            func put(_ x: CGFloat, _ y: CGFloat, _ mid: CGPoint, _ turned: Bool) {
                out.glyphs.append(PlacedGlyph(key: GlyphKey(font: name, size: fs, glyph: p.glyph, turned: turned, inked: k == .point || k == .mark, thin: p.thin), font: p.font, x: x, y: y, char: i, mid: mid))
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
