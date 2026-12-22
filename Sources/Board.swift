import UIKit

/// 纸面上每一段落在哪里。只管位置，不管怎么画。
struct Board {
    struct Box {
        let stream: Int, seg: Int       // 编号，不是下标
        let ink: Ink
        let x: CGFloat, y: CGFloat
        let layout: SegLayout
        let count: Int
        var rect: CGRect { CGRect(x: x, y: y, width: Layout.width, height: layout.height) }
    }
    struct Column {
        let id: Int, title: String, rect: CGRect, universe: Universe
        /// 题目多高；没有题目就是 0。远看时题目放大 grow 倍
        let head: CGFloat, grow: CGFloat
        /// 这一栏的那块材料有多大。far：0 是近看，1 是远看，题目大了，材料也跟着长一点
        func piece(far: CGFloat) -> CGRect {
            let r = rect.insetBy(dx: -Board.margin, dy: -44)
            return CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height + (grow > 0 ? (grow - 1) * head * far : 0))
        }
    }
    /// 字到材料边上：和手机屏幕两边留的一样宽，走近了边就看不见了
    static let margin: CGFloat = 31

    private(set) var boxes: [Box] = []
    private(set) var columns: [Column] = []
    private var cache: [Int: (ids: [UInt32], face: String, layout: SegLayout)] = [:]

    mutating func build(_ paper: Paper) {
        boxes = []; columns = []
        var heights: [Int: CGFloat] = [:]
        for st in paper.streams {
            for g in st.segs { heights[st.id, default: -Layout.gap] += layout(of: g, in: st).height + Layout.gap }
        }
        let tops = Self.shelve(paper, heights)
        var kept: [Int: (ids: [UInt32], face: String, layout: SegLayout)] = [:]
        for st in paper.streams {
            let top = tops[st.id] ?? CGFloat(st.y)
            var y = top
            var head: CGFloat = 0, grow: CGFloat = 0
            for g in st.segs {
                let l = layout(of: g, in: st)
                kept[g.id] = (g.ids, Self.style(g, st), l)
                if g.ink == .title, head == 0, l.width > 0 { head = l.height; grow = min(2.1, max(1, Layout.width / l.width)) }
                boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: CGFloat(st.x), y: y, layout: l, count: g.chars.count))
                y += l.height + Layout.gap
            }
            let first = st.segs.first { $0.ink == .mine }.map { String($0.text.prefix(10)) } ?? ""
            columns.append(Column(id: st.id, title: st.title.isEmpty ? first : st.title,
                                  rect: CGRect(x: st.x, y: top, width: Layout.width, height: max(Layout.lineHeight, y - top - Layout.gap)),
                                  universe: st.universe, head: head, grow: grow))
        }
        cache = kept
    }

    private static func style(_ g: Seg, _ st: Stream) -> String {
        Multiverse.face(for: g.ink, in: st).id + (g.ink == .title ? "\(Self.titleSize(st))\(Multiverse.face(for: .print, in: st).id)" : "")
    }

    /// 凿的、镶的题目要大一点，刻面才看得见
    private static func titleSize(_ st: Stream) -> CGFloat {
        let kind = Multiverse.materials[Multiverse.materialIndex(st.universe.material)].kind
        return kind == 7 ? 42 : kind == 3 ? 40 : 34
    }

    private mutating func layout(of g: Seg, in st: Stream) -> SegLayout {
        let key = Self.style(g, st)
        if let c = cache[g.id], c.face == key, c.ids == g.ids { return c.layout }
        let face = Multiverse.face(for: g.ink, in: st)
        let l = g.ink == .title ? Layout.title(g.chars, face: face, small: Multiverse.face(for: .print, in: st), size: Self.titleSize(st))
                                : Layout.seg(g.chars, face: face)
        cache[g.id] = (g.ids, key, l)
        return l
    }

    /// 上面的字写长了，下面的一栏自己往下让；写的字删了，它又回到原处
    private static func shelve(_ paper: Paper, _ heights: [Int: CGFloat]) -> [Int: CGFloat] {
        var tops: [Int: CGFloat] = [:], placed: [(st: Stream, bottom: CGFloat)] = []
        for st in paper.streams.sorted(by: { $0.y < $1.y }) {
            var y = CGFloat(st.y)
            for p in placed where abs(p.st.x - st.x) < Double(Layout.width) + 20 {
                y = max(y, p.bottom + (Multiverse.materialIndex(p.st.universe.material) == Multiverse.materialIndex(st.universe.material) ? 40 : 230))
            }
            tops[st.id] = y
            placed.append((st, y + (heights[st.id] ?? 0)))
        }
        return tops
    }

    func box(_ seg: Int) -> Box? { boxes.first { $0.seg == seg } }
    func column(_ id: Int) -> Column? { columns.first { $0.id == id } }

    enum Hit: Equatable {
        case char(seg: Int, index: Int)
        /// 一栏字的正下方：接着往下写
        case below(stream: Int)
        case blank
    }

    func hit(_ p: CGPoint) -> Hit {
        for b in boxes where b.rect.insetBy(dx: -24, dy: -Layout.gap / 2).contains(p) {
            return .char(seg: b.seg, index: index(in: b, at: p))
        }
        for c in columns where p.x > c.rect.minX - 24 && p.x < c.rect.maxX + 24 && p.y > c.rect.maxY && p.y < c.rect.maxY + 70 {
            return .below(stream: c.id)
        }
        return .blank
    }

    /// 离这个点最近的字的下标（落在字的右半边算后一个）
    func index(in b: Box, at p: CGPoint, caret: Bool = true) -> Int {
        let line = max(0, min(b.layout.height - 1, p.y - b.y))
        let row = (line / Layout.lineHeight).rounded(.down) * Layout.lineHeight
        var best = b.count, dist = CGFloat.infinity
        for (i, c) in b.layout.carets.enumerated() where abs(c.y - row) < 1 {
            let d = caret ? abs(c.x - (p.x - b.x)) : abs(c.x + 10 - (p.x - b.x))
            if d < dist { dist = d; best = i }
        }
        return best
    }

    /// 一段字占的矩形：首行、中间、末行，最多三块
    func rects(_ b: Box, _ r: Range<Int>) -> [CGRect] {
        guard !r.isEmpty, r.upperBound < b.layout.carets.count else { return [] }
        let cs = b.layout.carets, lh = Layout.lineHeight
        let a = cs[r.lowerBound], last = cs[r.upperBound - 1]
        // 末字的右边缘：下一个光标若还在同一行就用它
        let next = cs[r.upperBound]
        let end = abs(next.y - last.y) < 1 && next.x > last.x ? next.x : last.x + 21
        func R(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
            CGRect(x: b.x + x0 - 5, y: b.y + y0 - 5, width: x1 - x0 + 10, height: y1 - y0 + 10)
        }
        if abs(a.y - last.y) < 1 { return [R(a.x, a.y, end, a.y + lh)] }
        var out = [R(a.x, a.y, Layout.width, a.y + lh)]
        if last.y - a.y > lh * 1.5 { out.append(R(0, a.y + lh, Layout.width, last.y)) }
        out.append(R(0, last.y, end, last.y + lh))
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
