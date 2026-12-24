import UIKit

/// 每一卷有多长、每一段落在哪里。只管位置，不管怎么画。
/// 坐标从卷首（右上角）量起，往左是负的。
struct Board {
    struct Box {
        let stream: Int, seg: Int       // 编号，不是下标
        let ink: Ink
        /// 这一段右边缘和字头的位置
        let x: CGFloat, y: CGFloat
        let layout: SegLayout
        let count: Int
        var rect: CGRect { CGRect(x: x - layout.width, y: y, width: layout.width, height: max(layout.size, layout.height)) }
    }
    struct Scroll {
        let id: Int, title: String, index: Int, universe: Universe
        /// 字写到哪里（离卷首多远）；从哪里开始是画；一共多长
        let text: CGFloat, paint: CGFloat, length: CGFloat
        /// 远山铺到哪里为止；自己的卷子不铺
        let hills: CGFloat
        /// 接着写的话从哪里开始
        let tail: CGFloat
    }
    /// 卷与卷之间隔多远，画有多宽
    static let gap: CGFloat = 190, picture: CGFloat = 937
    static var step: CGFloat { Layout.height + gap }
    /// 画的右头是空水面，这么宽里可以写字
    static let water: CGFloat = 300

    private(set) var boxes: [Box] = []
    private(set) var scrolls: [Scroll] = []
    private var cache: [Int: (ids: [UInt32], key: String, layout: SegLayout)] = [:]

    mutating func build(_ paper: Paper) {
        boxes = []; scrolls = []
        var kept: [Int: (ids: [UInt32], key: String, layout: SegLayout)] = [:]
        for (n, st) in paper.streams.enumerated() {
            let own = st.mine
            var d: CGFloat = own ? 26 : 0, tail: CGFloat?, body: CGFloat = 0, last: Ink?
            for (i, g) in st.segs.enumerated() {
                let end = !own && i == st.segs.count - 1 && g.ink == .mine
                let style = Self.style(g, own: own, tail: end)
                let l = layout(of: g, in: st, style)
                kept[g.id] = cache[g.id]
                if end { body = d; d += 86; tail = d }                         // 写在书后面：落在画的空水面上
                else if let last, last != .title, last != g.ink { d += 13 }
                boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: -d, y: g.ink == .title ? 64 : style.top, layout: l, count: g.chars.count))
                d += l.width; last = g.ink
            }
            let from = own ? 26 : tail ?? d + 86, wide = own || tail != nil ? d - from : 0
            let paint = from - 26 + max(0, wide - Self.water)                  // 写长了，画自己往左让
            let first = st.segs.first { $0.ink == .mine }.map { String($0.text.prefix { !$0.isNewline }.prefix(7)) } ?? ""
            scrolls.append(Scroll(id: st.id, title: st.title.isEmpty ? first : st.title, index: n, universe: st.universe,
                                  text: d, paint: paint, length: paint + Self.picture, hills: own ? 0 : (tail == nil ? d : body) + 146, tail: from))
        }
        cache = kept
    }

    /// 自己写的：在书里是中字，写在画上是大字；写多了，字自己小一号
    static func style(_ g: Seg, own: Bool, tail: Bool) -> Layout.Style {
        switch g.ink {
        case .title, .print: return .print
        case .ai: return .note
        case .mine: return (own || tail) && g.chars.count <= 64 ? .grand : .mine
        }
    }

    private mutating func layout(of g: Seg, in st: Stream, _ style: Layout.Style) -> SegLayout {
        let face = Multiverse.face(for: g.ink, in: st), key = "\(face.id)\(style.size)\(g.ink.rawValue)"
        if let c = cache[g.id], c.key == key, c.ids == g.ids { return c.layout }
        let l = g.ink == .title ? Layout.title(g.chars, face: face, small: Multiverse.face(for: .print, in: st)) : Layout.seg(g.chars, face: face, style: style)
        cache[g.id] = (g.ids, key, l)
        return l
    }

    func box(_ seg: Int) -> Box? { boxes.first { $0.seg == seg } }
    func scroll(_ id: Int) -> Scroll? { scrolls.first { $0.id == id } }

    enum Hit: Equatable {
        case char(seg: Int, index: Int)
        /// 字写完的地方往左：接着写
        case below(stream: Int)
        case blank
    }

    /// 点在哪一卷的哪里。上下随便点哪里都算那一行
    func hit(_ p: CGPoint, in stream: Int) -> Hit {
        guard let s = scroll(stream) else { return .blank }
        let mine = boxes.filter { $0.stream == stream }
        for b in mine where p.x <= b.x + 14 && p.x > b.x - b.layout.width { return .char(seg: b.seg, index: index(in: b, at: p)) }
        if -p.x >= s.text || mine.isEmpty { return .below(stream: stream) }
        guard let b = mine.min(by: { abs($0.rect.midX - p.x) - $0.layout.width / 2 < abs($1.rect.midX - p.x) - $1.layout.width / 2 }) else { return .blank }
        return .char(seg: b.seg, index: index(in: b, at: p))
    }

    /// 离这个点最近的字的下标。caret：落在字的下半边算后一个
    func index(in b: Box, at p: CGPoint, caret: Bool = true) -> Int {
        let cs = b.layout.carets
        guard let near = cs.min(by: { abs($0.x + b.x - p.x) < abs($1.x + b.x - p.x) })?.x else { return 0 }
        let y = p.y - b.y
        var best = b.count, dist = CGFloat.infinity
        for (i, c) in cs.enumerated() where abs(c.x - near) < 1 {
            let d = caret ? abs(c.y - y) : abs(c.y + b.layout.size * 0.5 - y)
            if d < dist { dist = d; best = i }
        }
        return best
    }

    /// 一段字占的矩形：首行、中间、末行，最多三块
    func rects(_ b: Box, _ r: Range<Int>) -> [CGRect] {
        let l = b.layout, cs = l.carets
        guard !r.isEmpty, r.upperBound < cs.count else { return [] }
        let a = cs[r.lowerBound], z = cs[r.upperBound - 1], next = cs[r.upperBound], half = l.pitch / 2
        let end = abs(next.x - z.x) < 1 && next.y > z.y ? next.y : z.y + l.size
        func R(_ x0: CGFloat, _ x1: CGFloat, _ y0: CGFloat, _ y1: CGFloat) -> CGRect {
            CGRect(x: b.x + x0, y: b.y + y0 - 5, width: x1 - x0, height: y1 - y0 + 9)
        }
        if abs(a.x - z.x) < 1 { return [R(a.x - half, a.x + half, a.y, end)] }
        var out = [R(a.x - half, a.x + half, a.y, l.height)]
        if a.x - z.x > l.pitch * 1.5 { out.append(R(z.x + half, a.x - half, 0, l.height)) }
        out.append(R(z.x - half, z.x + half, 0, end))
        return out
    }

    /// index 所在的自然段
    static func paragraph(_ c: [Character], at index: Int) -> Range<Int> {
        guard !c.isEmpty else { return 0..<0 }
        let i = min(max(0, index), c.count - 1)
        var a = i, b = i
        if c[i].isNewline { b = i } else { while b < c.count, !c[b].isNewline { b += 1 } }
        while a > 0, !c[a - 1].isNewline { a -= 1 }
        return a..<max(a, b)
    }
}
