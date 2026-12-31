import UIKit

/// 每一卷有多长、每一段落在哪里。只管位置，不管怎么画。
/// 坐标从右上角量起，往左是负的，往下是正的。
struct Board {
    struct Box {
        let stream: Int, seg: Int       // 编号，不是下标
        let ink: Ink
        /// 竖排是右上角，横排是左上角
        let x: CGFloat, y: CGFloat
        let layout: SegLayout
        let count: Int
        /// 批在书眉上的
        var brow = false
        /// 这一块是译文，说的是哪一段、那一段有几个字
        var of: (seg: Int, count: Int)?
        /// 收成了双行夹注
        var tuck = false
        /// 是一张纸条：纸有多大，出处写在哪里、点哪里算点了出处
        struct Slip { let rect: CGRect, from: SegLayout, at: CGPoint, spot: CGRect, clip: Clip }
        var slip: Slip?
        var rect: CGRect { CGRect(x: layout.flat ? x : x - layout.width, y: y, width: layout.width, height: max(layout.size, layout.height)) }
    }
    struct Scroll {
        let id: Int, title: String, index: Int, universe: Universe
        var form: Form { universe.shape }
        /// 往下翻的。册页竖着写，也往下翻
        var rolls: Bool { form.rolls }
        /// 四种后添的样子里的哪一种；不是的是空的
        var novel: Form? { universe.own == nil && Form.new.contains(universe.base) ? universe.base : nil }
        /// 一共几枚、几折、几叶；册页头一开有没有画
        var count = 0, art = false
        /// 竖排新样子的行
        var lanes: Lanes?
        /// 字写到哪里：竖排是离卷首多远，白页是多低
        var text: CGFloat = 0
        /// 接着写的话从哪里开始
        var tail: CGFloat = 0
        /// 一共多长，多高
        var length: CGFloat = 0, height: CGFloat = Layout.height
        /// 从哪里开始是画；远山铺到哪里为止。没有画的，画在很远的地方
        var paint: CGFloat = 1e6, hills: CGFloat = 0
        /// 题目到哪里为止：竖排是离卷首多远，白页是多低。没有题目是零
        var head: CGFloat = 0
        /// 竖排新样子一共写了几行
        var rows = 0
        /// 每个题目从哪里到哪里。连着的书里，一章有一个
        var heads: [ClosedRange<CGFloat>] = []
        /// 连着的书：每一页从多低的地方开始
        var starts: [(page: Int, y: CGFloat)] = []
        /// 这么低的地方是第几页，那一页从哪里开始
        func sheet(at y: CGFloat) -> (page: Int, y: CGFloat)? { starts.last { $0.y <= y } ?? starts.first }
        /// 栏线画到哪里为止
        var frame: CGFloat = 0
        /// 书的前面、后面还有没有一页
        var before = false, after = false
        /// 书的封面
        var cover: URL?
        /// 横排的格子和边框；没有的是空的。头一行从多低的地方开始
        var rule: Ruled?, first: CGFloat = 0
        /// 停在整行上
        func row(_ d: CGFloat) -> CGFloat { form == .album ? (d / 874).rounded() * 874 : rule?.row(d) ?? d }
    }
    /// 卷与卷之间隔多远，画有多宽
    static let gap: CGFloat = 190, picture: CGFloat = 937
    static var step: CGFloat { Layout.height + gap }
    /// 画的右头是空水面，这么宽里可以写字
    static let water: CGFloat = 300

    /// 印在纸上的一块：图或者表格
    struct Plate { let stream: Int, seg: Int, char: Int, thing: Int, rect: CGRect, form: Form, bag: Things.Bag; var key: Int { seg << 12 | char & 0xFFF } }

    private(set) var boxes: [Box] = []
    private(set) var plates: [Plate] = []
    private(set) var scrolls: [Scroll] = []
    private var cache: Cache = [:]

    /// 段落编号 → 在 boxes 里的下标。一章书有上百段，挨个找太慢
    private var place: [Int: Int] = [:]

    /// 正在写的那一段先摊开，写完再收回去
    var open: Int?
    /// 哪几卷是文章
    private(set) var essays: Set<Int> = []
    /// 哪几卷分叶：圈选不能一整块盖过去
    private var leaves: Set<Int> = []
    /// 这一段现在照夹注排：收着、没在写、前面紧挨着书里的句子
    private func tucked(_ st: Stream, _ i: Int) -> Bool { st.segs[i].tuck && st.segs[i].id != open && i > 0 && st.segs[i - 1].ink == .print && st.segs[i - 1].page == st.segs[i].page }
    /// 接在夹注后面的那半截
    private func runs(_ st: Stream, _ i: Int) -> Bool { i > 1 && st.segs[i].cont && st.segs[i].ink == .print && tucked(st, i - 1) }
    private static func end(_ l: SegLayout) -> CGFloat { l.next ?? (l.flat ? l.carets.last?.x : l.carets.last?.y) ?? 0 }
    /// 夹注夹在正文里，照正文的栏来排
    private mutating func note(_ st: Stream, _ i: Int, _ from: CGFloat, _ old: Cache) -> SegLayout { layout(of: st.segs[i], in: st, Self.style(st, i - 1, own: false, tail: false), from, old, tuck: true) }

    mutating func build(_ paper: Paper) {
        boxes = []; scrolls = []; plates = []; leaves = []; essays = Set(paper.streams.filter(\.article).map(\.id))
        let old = cache
        cache = [:]
        for (n, whole) in paper.streams.enumerated() {
            var st = whole; st.segs = whole.laid
            let first = st.segs.first { $0.ink == .mine }.map { String($0.text.prefix { !$0.isNewline }.prefix(7)) } ?? ""
            let name = st.article ? paper.name(n) : st.title.isEmpty ? first : st.title
            var s = Scroll(id: st.id, title: st.shown(name), index: n, universe: st.universe)
            s.before = st.book != nil && (st.sheets.isEmpty ? st.page : st.sheets.lowerBound) > 0; s.after = st.book != nil && (st.sheets.isEmpty ? st.page + 1 : st.sheets.upperBound) < st.pages
            s.cover = st.bag?.cover
            s.rule = Ruled(st.universe); Layout.rule = s.rule; defer { Layout.rule = nil }
            switch s.form {
            case .scroll: if Multiverse.material(st.universe.material).sheets != nil, st.universe.own == nil { letters(st, &s, old) } else { hand(st, &s, old) }
            case .page: if let r = s.rule { ruled(st, &s, old, r) } else { page(st, &s, old) }
            case .sutra, .bound: grid(st, &s, old, s.form == .sutra ? .sutra : .bound)
            case .slips, .folds, .album, .vellum: if let v = Lanes(st.universe) { s.lanes = v; lanes(st, &s, old, v) }
            }
            if s.heads.isEmpty, s.head > 0 { s.heads = [-1e5...s.head] }
            if s.rule?.leaf ?? s.lanes?.leaf ?? 0 > 0 { leaves.insert(st.id) }
            scrolls.append(s)
        }
        for (k, v) in spare where cache[k] == nil { cache[k] = v }                     // 先排好的下一页还没接上，留着
        let bags = Dictionary(uniqueKeysWithValues: paper.streams.compactMap { s in s.bag.map { (s.id, ($0, s.universe.shape)) } })
        for b in boxes where !b.layout.blocks.isEmpty {
            guard let (bag, form) = bags[b.stream] else { continue }
            plates += b.layout.blocks.map { Plate(stream: b.stream, seg: b.seg, char: $0.char, thing: $0.thing, rect: $0.rect.offsetBy(dx: b.x, dy: b.y), form: form, bag: bag) }
        }
        place = Dictionary(uniqueKeysWithValues: boxes.enumerated().map { ($1.seg, $0) })
    }

    private typealias Cache = [Int: (ids: [UInt32], key: String, layout: SegLayout, spot: Spot?)]
    /// 这一段是小标题还是引文；从中间断开的后半截跟着前半截
    private static func look(_ st: Stream, _ i: Int) -> Character? {
        guard st.bag != nil, st.segs[i].ink == .print else { return nil }
        var k = i
        while k > 0, st.segs[k].cont || st.segs[k].ink != .print { k -= 1 }
        return Things.look(st.segs[k].chars.prefix(3))
    }
    private static func style(_ st: Stream, _ i: Int, own: Bool, tail: Bool) -> Layout.Style {
        let f = st.universe.shape, s = style(st.segs[i], f, own: own, tail: tail)
        let t = look(st, i).map { s.looking($0, flat: f.flat) } ?? s
        if let v = Lanes(st.universe) { let c = st.segs[i].clip != nil, n = v.style(st.segs[i].ink, clip: c); return look(st, i).map { n.looking($0, flat: false) } ?? n }
        guard let r = Ruled(st.universe), st.segs[i].clip == nil else { return t }
        return t.ruled(r, st.segs[i].ink, grand: s == .pageGrand)
    }
    private static func ends(_ st: Stream, _ i: Int) -> Bool { st.segs[i].ink == .mine && (i == st.segs.count - 1 || st.segs[i + 1].page != st.segs[i].page) && !st.mine }

    /// 下一页还没接上，先一段段排好放着，接上的时候就不卡
    private var spare: Cache = [:]
    mutating func warm(_ st: Stream, _ i: Int) -> SegLayout {
        Layout.rule = Ruled(st.universe); defer { Layout.rule = nil }
        let style = Self.style(st, i, own: false, tail: Self.ends(st, i)), l = layout(of: st.segs[i], in: st, style, Layout.rule == nil ? 0 : Self.lead(st, i, style), cache)
        spare[st.segs[i].id] = cache[st.segs[i].id]
        return l
    }
    mutating func cool() { spare = [:] }

    /// 手卷：正文，后面是画，字可以写在画的空水面上
    private mutating func hand(_ st: Stream, _ s: inout Scroll, _ old: Cache) {
        let own = st.mine && !st.article
        var d: CGFloat = own || st.segs.first?.ink != .title ? 26 : 0, tail: CGFloat?, body: CGFloat = 0, last: Ink?, stop: CGFloat = 0
        for (i, g) in st.segs.enumerated() {
            if tucked(st, i) || runs(st, i) {
                // 夹注和它后面的半截，都接着前面那一栏往下排
                let t = tucked(st, i), l = t ? note(st, i, stop, old) : layout(of: g, in: st, Self.style(st, i, own: own, tail: false), stop, old)
                d -= l.pitch
                boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: -d, y: Self.style(st, t ? i - 1 : i, own: own, tail: false).top, layout: l, count: g.chars.count, tuck: t))
                d += l.width; last = .print; stop = Self.end(l)
                continue
            }
            let end = Self.ends(st, i), style = Self.style(st, i, own: own, tail: end), l = layout(of: g, in: st, style, 0, old)
            if g.clip != nil { d += last == .title ? 4 : 16; strip(st, g, &d, old); d += 14; last = .print; stop = 0; continue }
            if end { body = d; d += 86; tail = d }
            else if let last, last != .title, last != g.ink, !st.article { d += 13 }
            boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: -d, y: g.ink == .title ? 64 : style.top, layout: l, count: g.chars.count))
            d += l.width; last = g.ink; stop = Self.end(l)
            if i == 0, g.ink == .title { s.head = d }
        }
        s.text = d
        s.tail = own ? 26 : tail ?? d + 86
        s.paint = s.tail - 26 + max(0, (own || tail != nil ? d - s.tail : 0) - Self.water)      // 写长了，画自己往左让
        s.length = s.paint + Self.picture
        if s.after { s.paint = 1e6; s.length = max(d, s.tail) + 170 }                            // 书没读完，先不到画
        s.hills = own ? 0 : (tail == nil ? d : body) + 146
    }

    /// 花笺在手卷上：一张张小纸，宽 360，隔 18。一栏字不跨两张，放不下就换下一张
    static let note1: CGFloat = 360, crack: CGFloat = 18, brink: CGFloat = 14, blank1: CGFloat = 13
    private mutating func letters(_ st: Stream, _ s: inout Scroll, _ old: Cache) {
        let own = st.mine && !st.article, one = Self.note1 + Self.crack, inner = Self.note1 - Self.blank1 * 2
        func start(_ i: Int) -> CGFloat { Self.brink + CGFloat(i) * one + Self.blank1 }
        func sheet(_ d: CGFloat) -> Int { max(0, Int(((d - Self.brink) / one).rounded(.down))) }
        /// 离卷首 d 的地方放得下这么宽吗；放不下就是下一张的开头
        func room(_ d: CGFloat, _ w: CGFloat) -> CGFloat { let i = sheet(d), a = start(i); return d <= a + 0.01 ? a : d + min(w, inner) > a + inner + 0.5 ? start(i + 1) : d }
        /// 一栏一栏地放。回来的是挪过的字、从哪里起、到哪里为止
        func flow(_ l: SegLayout, _ d: CGFloat, whole: Bool) -> (SegLayout, CGFloat, CGFloat) {
            if whole || l.width <= l.pitch * 1.01 { let a = room(d, l.width); return (l, a, a + l.width) }
            let cols = max(1, Int((l.width / l.pitch).rounded())); var at: [CGFloat] = [], c = d, i = 0
            while i < cols {
                let wide = l.blocks.first { Int((-$0.rect.maxX / l.pitch).rounded(.down)) == i }.map { max(1, Int(($0.rect.width / l.pitch).rounded(.up))) } ?? 1
                c = room(c, CGFloat(wide) * l.pitch)
                for _ in 0..<min(wide, cols - i) { at.append(c); c += l.pitch }
                i += wide
            }
            let a = at[0]; var out = l
            func dx(_ x: CGFloat) -> CGFloat { let n = min(cols - 1, max(0, Int((-x / l.pitch).rounded(.down)))); return -(at[n] - a - CGFloat(n) * l.pitch) }
            out.glyphs = l.glyphs.map { let k = dx(l.carets[min($0.char, l.carets.count - 1)].x); return PlacedGlyph(key: $0.key, font: $0.font, x: $0.x + k, y: $0.y, char: $0.char, mid: $0.mid, picture: $0.picture, note: $0.note, red: $0.red) }
            out.carets = l.carets.map { CGPoint(x: $0.x + dx($0.x), y: $0.y) }
            out.blocks = l.blocks.map { PlacedBlock(char: $0.char, thing: $0.thing, rect: $0.rect.offsetBy(dx: dx($0.rect.maxX), dy: 0)) }
            out.width = c - a; return (out, a, c)
        }
        var d = start(0), tail: CGFloat?, last: Ink?, stop: CGFloat = 0
        for (i, g) in st.segs.enumerated() {
            if tucked(st, i) || runs(st, i) {
                let t = tucked(st, i), l = t ? note(st, i, stop, old) : layout(of: g, in: st, Self.style(st, i, own: own, tail: false), stop, old), f = flow(l, d - l.pitch, whole: false)
                boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: -f.1, y: Self.style(st, t ? i - 1 : i, own: own, tail: false).top, layout: f.0, count: g.chars.count, tuck: t))
                d = f.2; last = .print; stop = Self.end(l)
                continue
            }
            let end = Self.ends(st, i), style = Self.style(st, i, own: own, tail: end), l = layout(of: g, in: st, style, 0, old)
            if g.clip != nil {
                var w: CGFloat = 0; strip(st, g, &w, old); let b = boxes.removeLast(); d = room(d + 8, w)
                var m = Box(stream: b.stream, seg: b.seg, ink: b.ink, x: b.x - d, y: b.y, layout: b.layout, count: b.count)
                m.slip = b.slip.map { .init(rect: $0.rect.offsetBy(dx: -d, dy: 0), from: $0.from, at: CGPoint(x: $0.at.x - d, y: $0.at.y), spot: $0.spot.offsetBy(dx: -d, dy: 0), clip: $0.clip) }
                boxes.append(m); d += w + 10; last = .print; stop = 0
                continue
            }
            let turned = i > 0 && st.segs[i - 1].page != g.page && g.ink == .title
            if end || turned { d = start(sheet(d - 1) + 1) } else if let last, last != .title, last != g.ink, !st.article { d += 13 }
            let f = flow(l, d, whole: g.ink == .title)
            if end { tail = f.1 }
            boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: -f.1, y: g.ink == .title ? 64 : style.top, layout: f.0, count: g.chars.count))
            d = f.2; last = g.ink; stop = Self.end(l)
            if i == 0, g.ink == .title { s.head = d }
        }
        s.text = d; s.tail = own ? start(0) : tail ?? start(sheet(d - 1) + 1); s.count = sheet(max(d - 1, own ? 0 : 0)) + 1
        s.length = max(Self.brink + CGFloat(s.count) * one - Self.crack + 14, own ? 0 : s.after ? 0 : d + 60)
        leaves.insert(st.id)
    }

    /// 磁青经和线装书：字站在一格格的栏里。线装书里自己的话批在书眉上，正文不断开
    private mutating func grid(_ st: Stream, _ s: inout Scroll, _ old: Cache, _ grid: Layout.Grid) {
        let own = st.mine && !st.article, form = s.form
        var d = grid.start, free: CGFloat = 0, tailed = false
        var carry: (d: CGFloat, y: CGFloat)?                                    // 上一段正文停在哪一栏、多低
        for (i, g) in st.segs.enumerated() {
            if tucked(st, i), let c = carry {
                let l = note(st, i, c.y, old)
                boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: -c.d, y: Self.style(st, i - 1, own: own, tail: false).top, layout: l, count: g.chars.count, tuck: true))
                d = c.d + l.width; carry = (d - grid.pitch, Self.end(l))
                continue
            }
            let end = Self.ends(st, i), style = Self.style(st, i, own: own, tail: end)
            if g.clip != nil { strip(st, g, &d, old); carry = nil; continue }
            if form == .bound, g.ink == .mine, !st.mine, !end {
                let l = layout(of: g, in: st, .brow, 0, old), x = max(free, carry?.d ?? max(grid.start, d - grid.pitch))
                boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: -x, y: Layout.Style.brow.top, layout: l, count: g.chars.count, brow: true))
                free = x + l.width + 10
                continue
            }
            var from: CGFloat = 0
            if form == .bound && g.cont || runs(st, i), let c = carry { d = c.d; from = c.y }
            if end { d += grid.pitch; tailed = true; s.tail = d }
            let l = layout(of: g, in: st, style, from, old)
            boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: -d, y: g.ink == .title ? (form == .sutra ? 104 : 198) : style.top, layout: l, count: g.chars.count))
            d += l.width
            if i == 0, g.ink == .title { s.head = d }
            carry = g.ink == .print ? (d - grid.pitch, l.carets.last?.y ?? 0) : nil
        }
        s.text = d
        if !tailed { s.tail = own ? grid.start : d + grid.pitch }
        let columns = max(9, ((d - grid.start) / grid.pitch).rounded(.up) + (tailed || own ? 3 : 6))
        s.frame = grid.start + columns * grid.pitch
        s.length = max(s.frame, free) + 30
    }

    /// 白页：横排，往下翻
    private mutating func page(_ st: Stream, _ s: inout Scroll, _ old: Cache) {
        let own = st.mine && !st.article
        var y: CGFloat = own || st.segs.first?.ink != .title ? 92 : 58, last: Ink?, stop: CGFloat = 0
        for (i, g) in st.segs.enumerated() {
            if tucked(st, i) || runs(st, i) {
                let t = tucked(st, i), l = t ? note(st, i, stop, old) : layout(of: g, in: st, Self.style(st, i, own: own, tail: false), stop, old)
                y -= l.pitch
                boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: -(Layout.pageWidth - Layout.margin), y: y, layout: l, count: g.chars.count, tuck: t))
                y += l.height; last = .print; stop = Self.end(l)
                continue
            }
            if g.clip != nil { y += last == .title ? 26 : last == nil ? 0 : 14; strip(st, g, &y, old); last = .print; stop = 0; continue }
            let end = Self.ends(st, i), style = Self.style(st, i, own: own, tail: end), l = layout(of: g, in: st, style, 0, old), turned = i > 0 && st.segs[i - 1].page != g.page
            // 一章完了空开一截，再写下一章的题目；一章太长分成的几页，中间不留痕迹
            if turned, g.ink == .title { y += 120 }
            else if let last { y += end ? 64 : g.ink == .twin ? (last == .title ? 8 : 3) : last == .title ? 34 : last == .twin ? 18 : last != g.ink ? 16 : 10 }
            if st.book != nil, i == 0 || turned { s.starts.append((g.page, i == 0 ? 0 : y - (g.ink == .title ? 58 : 92))) }
            if g.ink == .title { s.heads.append(i == 0 ? -1e5...y + l.height : y...y + l.height) }
            if end { s.tail = y }
            boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: -(Layout.pageWidth - Layout.margin), y: y, layout: l, count: g.chars.count, of: g.ink == .twin && i > 0 ? (st.segs[i - 1].id, st.segs[i - 1].chars.count) : nil))
            y += l.height; last = g.ink; stop = Self.end(l)
            if i == 0, g.ink == .title { s.head = y }
        }
        if s.tail == 0 { s.tail = own ? 92 : y + 64 }
        s.text = y; s.length = Layout.pageWidth; s.height = max(Layout.height, y + (s.after ? 40 : 260))
    }

    /// 有格子的，段与段之间不空，段首空两格；英文空一格半
    private static func lead(_ st: Stream, _ i: Int, _ s: Layout.Style) -> CGFloat {
        let g = st.segs[i]
        guard g.ink == .print, !g.cont, g.clip == nil, look(st, i) != Things.head, let c = g.chars.first(where: { !Things.silent($0) }), !c.isWhitespace else { return 0 }
        if case .some = Things.index(c), g.chars.count <= 3 { return 0 }          // 只有一张图
        let en = Latin.english(g.chars)
        guard let r = Layout.rule, r.lead > 0 else { return s.inset }
        return s.inset + Layout.step(Multiverse.face(for: g.ink, in: st, english: en), s.size) * (r.lead < 1 ? r.lead : en ? 1.5 : r.lead)
    }

    /// 每一页（章）从一叶的第几行起。前面接上一页、收走一页，眼前这一叶的格子都不能挪
    private var anchors: [Int: (key: String, rows: [Int: Int], holds: [Int: Int])] = [:]
    /// 一段排好的字放到第 n 行起，遇到一叶的末尾就跳到下一叶。回来的是挪过的字、从第几行起、下一段从第几行起
    private static func flow(_ l: SegLayout, _ r: Ruled, _ n: Int, whole: Bool = false) -> (SegLayout, Int, Int) {
        let rows = Int(r.count(l.height))
        guard r.leaf > 0 else { return (l, n, n + rows) }
        if whole, rows <= r.leaf { let m = r.room(n, rows); return (l, m, m + rows) }
        let step = l.pitch > r.pitch * 1.5 ? 2 : 1
        var dy: [CGFloat] = [], m = n, start = n
        while dy.count < rows {
            let i = dy.count, mid = (CGFloat(i) + 0.5) * r.pitch
            let block = l.blocks.first { $0.rect.minY - 1 < mid + r.pitch * 0.5 && $0.rect.midY > CGFloat(i) * r.pitch && Int((($0.rect.midY - r.full($0.rect.height + 16) / 2) / r.pitch).rounded()) == i }
            let c = min(r.leaf, block.map { Int(r.count($0.rect.height + 16)) } ?? step); m = r.room(m, c)
            if i == 0 { start = m }
            dy += (0..<c).map { r.at(m + $0) - r.at(start) - CGFloat(i + $0) * r.pitch }; m += c
        }
        var out = l
        func at(_ y: CGFloat) -> CGFloat { dy[min(dy.count - 1, max(0, Int((y / r.pitch + 0.01).rounded(.down))))] }
        if dy.contains(where: { abs($0) > 0.01 }) {
            out.glyphs = l.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x, y: $0.y + at($0.y), char: $0.char, mid: $0.mid, picture: $0.picture, note: $0.note, red: $0.red) }
            out.carets = l.carets.map { CGPoint(x: $0.x, y: $0.y + at($0.y)) }
            out.blocks = l.blocks.map { PlacedBlock(char: $0.char, thing: $0.thing, rect: $0.rect.offsetBy(dx: 0, dy: at($0.rect.midY))) }
            out.height = r.at(m - 1) + r.pitch - r.at(start)
        }
        return (out, start, m)
    }

    /// 横排，有格子：一切高度都是整数行。题目、图、表、纸条占若干整行，里面居中
    private mutating func ruled(_ st: Stream, _ s: inout Scroll, _ old: Cache, _ r: Ruled) {
        pin(st, &s, "\(r.form)\(r.pitch)", r.form == .album ? r.leaf * 2 : r.leaf) { me, s, pad, holds, again in me.lines(st, &s, again ? me.cache : old, r, pad, holds) }
    }
    /// 一叶（一开）leaf 行：前面接上、收走一页，眼前的格子钉在原处
    private mutating func pin(_ st: Stream, _ s: inout Scroll, _ key: String, _ leaf: Int, _ run: (inout Board, inout Scroll, Int, [Int: Int], Bool) -> [Int: Int]) {
        let was = anchors[st.id].flatMap { $0.key == key ? $0 : nil }, known = was?.rows ?? [:], page0 = st.segs.first?.page ?? 0, base = boxes.count, blank = s
        var pad = leaf > 0 ? known[page0] ?? 0 : 0, tries = 0, holds = was?.holds ?? [:], first = 0
        while true {
            let starts = run(&self, &s, pad, holds, tries > 0)
            guard leaf > 0, tries < 2, known[page0] == nil, let a = starts.keys.filter({ $0 > page0 && known[$0] != nil }).min(), let want = known[a], let now = starts[a], now != want else { anchors[st.id] = (key, starts, holds); return }
            // 前面新接来的一页：多出来的空行留在它的上面，后面的一格不动。它自己有题目，从新的一叶起，上面留多少都没用，就留在两页中间
            if tries == 0 { first = now - (holds[a] ?? 0); pad = ((pad + want - now) % leaf + leaf) % leaf } else { pad = 0; holds[a] = ((want - first) % leaf + leaf) % leaf }
            tries += 1; boxes.removeSubrange(base...); s = blank
        }
    }
    /// 竖排的新样子：一切都站在一行行里，行有编号。画法和横排那一份是一样的道理
    private mutating func lanes(_ st: Stream, _ s: inout Scroll, _ old: Cache, _ v: Lanes) {
        pin(st, &s, "竖\(v.form)\(v.pitch)", v.form == .album ? v.leaf * 2 : 0) { me, s, pad, holds, again in me.columns(st, &s, again ? me.cache : old, v, pad, holds) }
    }
    private mutating func columns(_ st: Stream, _ s: inout Scroll, _ old: Cache, _ v: Lanes, _ pad: Int, _ holds: [Int: Int]) -> [Int: Int] {
        let own = st.mine && !st.article, album = v.form == .album
        var n = pad, stop: CGFloat = 0, starts: [Int: Int] = [:], tailed: Int?
        func wide(_ l: SegLayout) -> Int { max(1, Int((l.width / v.pitch).rounded())) }
        // 册页一页一页连着：离开头多远，按半开算
        func low(_ n: Int) -> CGFloat { v.y(n) - v.top }
        for (i, g) in st.segs.enumerated() {
            if tucked(st, i) || runs(st, i) {
                let t = tucked(st, i), l = t ? note(st, i, stop, old) : layout(of: g, in: st, Self.style(st, i, own: own, tail: false), stop, old)
                boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: v.x(album ? 0 : n - 1), y: v.y(n - 1), layout: v.settle(l, n - 1), count: g.chars.count, tuck: t))
                n += wide(l) - 1; stop = Self.end(l)
                continue
            }
            let end = Self.ends(st, i), turned = i > 0 && st.segs[i - 1].page != g.page, title = g.ink == .title
            var style = Self.style(st, i, own: own, tail: end)
            if g.clip != nil {
                // 纸条占整数行，不跨折
                var d: CGFloat = 0; strip(st, g, &d, old)
                let b = boxes.removeLast(), cols = max(1, Int((d / v.pitch - 0.05).rounded(.up)))
                if v.leaf > 0, n % v.leaf + min(cols, v.leaf) > v.leaf { n = v.next(n) }
                let dx = v.x(n) - (CGFloat(cols) * v.pitch - d) / 2, dy = v.y(n) - v.top
                var m = Box(stream: b.stream, seg: b.seg, ink: b.ink, x: b.x + dx, y: b.y + dy, layout: b.layout, count: b.count)
                m.slip = b.slip.map { .init(rect: $0.rect.offsetBy(dx: dx, dy: dy), from: $0.from, at: CGPoint(x: $0.at.x + dx, y: $0.at.y + dy), spot: $0.spot.offsetBy(dx: dx, dy: dy), clip: $0.clip) }
                boxes.append(m); n += cols; stop = 0
                continue
            }
            if turned, title { n = album ? v.next(n, true) : n + 1 } else if end { n = album ? v.next(n) : n + 1; tailed = n }
            if turned, !title { n += holds[g.page] ?? 0 }
            if i == 0 || turned { starts[g.page] = album ? n % (v.leaf * 2) : 0; if st.book != nil { s.starts.append((g.page, i == 0 ? 0 : low(n))) } }
            if v.leaf > 0, g.chars.contains(where: { Things.special($0) }) { style.phase = n % v.leaf }
            let l = layout(of: g, in: st, style, 0, old), cols = title && album ? v.leaf : wide(l)
            if title { s.heads.append(album ? low(n)...low(n) + 367 : -v.x(n)...(-v.x(n) + CGFloat(cols) * v.pitch)) }
            boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: v.x(album ? 0 : n), y: v.y(n), layout: v.settle(l, n), count: g.chars.count))
            n += cols; stop = Self.end(l)
            if title, album, i == 0, !own, g.page == 0 || st.book == nil, !Multiverse.material(st.universe.material).pure { n += v.leaf; s.art = true }          // 头一章的下半开是画
            if i == 0, title { s.head = album ? low(n) : -v.x(n) }
        }
        if s.heads.isEmpty { s.heads = [-1e5...(-9e4)] }
        s.rows = n
        if album {
            s.text = low(n); s.tail = low(tailed ?? v.next(n)); s.length = Layout.pageWidth
            s.count = max(1, (n + v.leaf * 2 - 1) / (v.leaf * 2)); s.height = CGFloat(s.count) * 874
        } else {
            s.text = -v.x(n); s.tail = tailed.map { -v.x($0) } ?? (own ? -v.x(0) : -v.x(n + 1))
            // 简册再多编两枚空的，短的也编满一屏；经折装折满
            s.count = v.form == .folds ? max(2, (n + v.leaf - 1) / v.leaf) : max(n + 2, Int(9 / v.z))
            s.length = v.form == .folds ? CGFloat(s.count) * Bend.leaf : 13 + CGFloat(s.count) * v.pitch
        }
        return starts
    }
    /// 真正去排。回来的是每一页从一叶的第几行起
    private mutating func lines(_ st: Stream, _ s: inout Scroll, _ old: Cache, _ r: Ruled, _ pad: Int, _ holds: [Int: Int]) -> [Int: Int] {
        let own = st.mine && !st.article, x = -(Layout.pageWidth - r.left), first = r.first(titled: !own && st.segs.first?.ink == .title)
        s.first = first
        var n = pad, stop: CGFloat = 0, starts: [Int: Int] = [:]
        func y() -> CGFloat { first + r.at(n) }
        // 手卷：一章的末尾放一幅山水
        let picture = Int(r.count(Ruled.ease + Ruled.picture + Ruled.after))
        for (i, g) in st.segs.enumerated() {
            let tuck = tucked(st, i)
            if tuck || runs(st, i) {
                let l = Self.flow(tuck ? note(st, i, stop, old) : layout(of: g, in: st, Self.style(st, i, own: own, tail: false), stop, old), r, n - 1)
                boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: x, y: first + r.at(l.1), layout: l.0, count: g.chars.count, tuck: tuck))
                n = l.2; stop = Self.end(l.0)
                continue
            }
            if g.clip != nil {
                var low: CGFloat = 0; strip(st, g, &low, old)
                let b = boxes.removeLast(), rows = Int(r.count(low + 12)); n = r.room(n, rows)
                let dy = y() + (CGFloat(rows) * r.pitch - low) / 2
                var m = Box(stream: b.stream, seg: b.seg, ink: b.ink, x: b.x, y: b.y + dy, layout: b.layout, count: b.count)
                m.slip = b.slip.map { .init(rect: $0.rect.offsetBy(dx: 0, dy: dy), from: $0.from, at: CGPoint(x: $0.at.x, y: $0.at.y + dy), spot: $0.spot.offsetBy(dx: 0, dy: dy), clip: $0.clip) }
                boxes.append(m); n += rows; stop = 0
                continue
            }
            let end = Self.ends(st, i), style = Self.style(st, i, own: own, tail: end), turned = i > 0 && st.segs[i - 1].page != g.page, title = g.ink == .title
            let above = y()
            if turned, title { n = r.leaf > 0 ? r.next(n) : n + (r.framed || r.form == .slips ? 1 : r.form == .scroll ? picture : 2) } else if end { n += 1 }
            if turned, !title { n += holds[g.page] ?? 0 }
            if i == 0 || turned { starts[g.page] = r.leaf > 0 ? n % (r.form == .album ? r.leaf * 2 : r.leaf) : 0; if st.book != nil { s.starts.append((g.page, i == 0 ? 0 : y() - first)) } }
            if title, r.form == .vellum { n += 1 }
            var one = layout(of: g, in: st, style, title ? 0 : Self.lead(st, i, style), old)
            if r.form == .vellum, !title, !g.chars.isEmpty, Self.lead(st, i, style) > 0, let p = Layout.pilcrow(style.size, r.pitch) { one.glyphs.insert(p, at: one.glyphs.firstIndex { $0.char != 0 } ?? one.glyphs.count) }      // 挨着头一个字放：隔开了会和它撞成同一个，把它顶掉
            let l = Self.flow(one, r, n, whole: title), rows = l.2 - l.1; n = l.1
            let foot = y() + r.at(n + rows - 1) - r.at(n) + r.pitch
            if title { s.heads.append(i == 0 ? -1e5...foot : (r.framed || r.leaf > 0 ? y() : above)...foot) }
            if end { s.tail = y() }
            boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: x, y: y() + (title ? (CGFloat(rows) * r.pitch - l.0.height) / 2 : 0), layout: l.0, count: g.chars.count, of: g.ink == .twin && i > 0 ? (st.segs[i - 1].id, st.segs[i - 1].chars.count) : nil))
            n = l.2; stop = Self.end(l.0)
            if title {
                if r.form == .vellum { n += 1 }
                if r.form == .album { n = (n + r.leaf - 1) / r.leaf * r.leaf; if (g.page == 0 || st.book == nil) && i == 0 && !st.mine && !Multiverse.material(st.universe.material).pure { n += r.leaf; s.art = true } }          // 头一章的下半开是画
            }
            if i == 0, title { s.head = y() }
        }
        if s.heads.isEmpty { s.heads = [-1e5...first] }
        if s.tail == 0 { s.tail = own ? first : y() + r.pitch }
        s.text = y(); s.length = Layout.pageWidth
        s.count = r.leaf > 0 ? max(1, (n + r.leaf - 1) / r.leaf) : max(1, n)
        if r.form == .album { s.count = (s.count + 1) / 2 }
        if r.framed {
            let all = max(r.rows, n + (s.after ? 0 : 3)); s.height = Layout.height + CGFloat(all - r.rows) * r.pitch
        } else if r.leaf > 0 {
            let leaves = max(1, (n + (s.after ? 0 : 1) + r.leaf - 1) / r.leaf)
            s.height = r.form == .vellum ? max(Layout.height, 8 + CGFloat(leaves) * r.tall) : Layout.height + CGFloat((r.form == .album ? (leaves + 1) / 2 : leaves) - 1) * r.tall
        } else {
            if r.form == .scroll, !own, !s.after { let top = y(); n += picture; s.heads.append(top...top + 1e5) }
            s.height = max(Layout.height, y() + (s.after ? 40 : r.form == .slips || r.form == .scroll && !own ? 110 : 260))
        }
        return starts
    }

    /// 一张纸条：原句，后面一行出处。at 是从哪里开始，回来的是到哪里为止
    private mutating func strip(_ st: Stream, _ g: Seg, _ at: inout CGFloat, _ old: Cache) {
        guard let c = g.clip else { return }
        let form = st.universe.shape, style = Lanes(st.universe)?.style(g.ink, clip: true) ?? Self.style(g, form, own: false, tail: false), l = layout(of: g, in: st, style, 0, old), small = Layout.Style.from(form, style), kai = Multiverse.face("kai")
        let most = form.flat ? Int((Layout.measure - 48) / small.size / small.track) : 24
        var words = Array(c.from.dropFirst(2)); if words.count > most { words = words.prefix(most - 1) + ["…"] }
        if form.flat {
            var f = Layout.lines(words, face: kai, style: small)
            // 出处只写一行，写不下就在纸边里面收住
            while f.height > small.pitch * 1.5 || f.carets.last?.x ?? 0 > Layout.measure - 48, words.count > 6 { words = words.dropLast(words.last == "…" ? 2 : 1) + ["…"]; f = Layout.lines(words, face: kai, style: small) }
            let wide = f.carets.last?.x ?? 0, x = -(Layout.pageWidth - Layout.margin)
            // 一行写得下就靠右
            let to = max(26, Layout.measure - 22 - wide)
            f.width = wide
            let y = at + 11, low = y + l.height + 3, rect = CGRect(x: x + 10, y: at, width: Layout.measure - 14, height: low + f.height + 9 - at), spot = CGRect(x: x + to - 14, y: low - 8, width: rect.maxX - (x + to - 14) + 6, height: max(44, f.height + 24))
            boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: x, y: y, layout: l, count: g.chars.count, slip: .init(rect: rect, from: f, at: CGPoint(x: x + to, y: low), spot: spot, clip: c)))
            at = rect.maxY
        } else {
            let side: CGFloat = form == .scroll ? 7 : 0, x = -at - side, y = style.top
            var f = Layout.seg(words, face: kai, style: small)
            while f.width > small.pitch * 1.5, words.count > 6 { words = words.dropLast(words.last == "…" ? 2 : 1) + ["…"]; f = Layout.seg(words, face: kai, style: small) }      // 出处只占一栏
            let low = max(l.height, f.height + 12), wide = l.width + f.width, rect = CGRect(x: x - wide - side, y: y - 13, width: wide + side * 2, height: low + 26).insetBy(dx: form == .scroll ? 0 : 3, dy: 0)
            let from = CGPoint(x: x - l.width, y: y + 12), spot = CGRect(x: from.x - f.width - side, y: rect.minY, width: max(44, f.width + side), height: rect.height)
            boxes.append(Box(stream: st.id, seg: g.id, ink: g.ink, x: x, y: y, layout: l, count: g.chars.count, slip: .init(rect: rect, from: f, at: from, spot: spot, clip: c)))
            at += wide + side * 2
        }
    }

    /// 自己写的：在书里是中字，写在画上、空页上是大字；写多了，字自己小一号
    static func style(_ g: Seg, _ form: Form, own: Bool, tail: Bool) -> Layout.Style {
        let grand = (own || tail) && g.chars.count <= 64
        if g.clip != nil { switch form { case .scroll: return .slip; case .page: return .pageSlip; case .sutra: return .sutraSlip; case .bound: return .boundSlip; default: return .slip } }
        switch (form, g.ink) {
        case (_, .twin): return .pageTwin
        case (.scroll, .title), (.scroll, .print): return .print
        case (.scroll, .ai): return .note
        case (.scroll, .mine): return grand ? .grand : .mine
        case (.page, .title), (.page, .print): return .page
        case (.page, .ai): return .pageNote
        case (.page, .mine): return grand ? .pageGrand : .pageMine
        case (.sutra, .title), (.sutra, .print): return .sutra
        case (.sutra, .ai): return .sutraNote
        case (.sutra, .mine): return .sutraMine
        case (.bound, .title), (.bound, .print): return .bound
        case (.bound, .ai): return .boundNote
        case (.bound, .mine): return .boundMine
        default: return .print          // 新样子的在 Lanes 里
        }
    }

    private mutating func layout(of g: Seg, in st: Stream, _ style: Layout.Style, _ from: CGFloat, _ old: Cache, tuck: Bool = false) -> SegLayout {
        let face = g.clip.map { Self.face($0, Latin.english(g.chars)) } ?? Multiverse.face(for: g.ink, in: st, english: Latin.english(g.chars)), form = st.universe.shape, key = "\(Layout.rule.map { "格\($0.form.rawValue)\($0.lower)" } ?? "")\(tuck ? "注" : "")\(g.clip.map { "条\($0.simple == true)\($0.plain == true)" } ?? "")\(st.universe.trad ? "繁" : st.simple ? "简" : "")\(Foundry.turn)\(Layout.zoom)\(form)\(face.id)\(face.latin?.id ?? "")\(style.size)\(style.pitch)\(style.inset)\(style.top)\(style.heavy)\(style.phase)\(style.leaf)\(style.track == 0 ? 0 : style.bands.count)\(g.ink.rawValue)\(from)"
        let spot = face.id == "sanjia" ? face.spot ?? .middle : nil
        if var c = old[g.id], c.key == key, c.ids == g.ids {
            // 三家体只是挪了一处：字宽不变，不用重排，换一款字就行
            if let spot, c.spot != spot { Layout.move(&c.layout, to: spot); c.spot = spot }
            cache[g.id] = c; return c.layout
        }
        let small = Multiverse.face(for: .print, in: st), text = st.shown(g); var l: SegLayout
        switch (g.ink, form) {
        case (.title, _) where g.chars.isEmpty: l = Layout.blank(form, lanes: Lanes(st.universe))
        case _ where tuck: l = Layout.tuck(text, face: face, style: style, from: from, flat: form.flat)
        case (.title, .slips), (.title, .folds): l = Lanes(st.universe)?.heading(text, face: face, small: small) ?? Layout.blank(form)
        case (.title, .album): l = Lanes(st.universe)?.plaque(text, face: face, small: small) ?? Layout.blank(form)
        case (.title, .scroll): l = Layout.title(text, face: face, small: small)
        case (.title, .page): 
            if let r = Layout.rule, r.form == .album { l = Layout.plaque(text, face: face, small: small, r) }
            else if let r = Layout.rule, r.form == .slips || r.form == .folds || r.form == .vellum { l = Layout.caption(text, face: face, small: small, r) }
            else { l = Layout.poster(text, face: face, small: small) }
        case (.title, _): l = Layout.heading(text, face: face, small: small, form: form)
        case (_, .page): l = Layout.lines(text, face: face, style: style, from: from, bag: st.bag)
        default: l = Layout.seg(text, face: face, style: style, from: from, bag: st.bag)
        }
        Layout.loosen(&l, face.ps)
        if let spot { Layout.move(&l, to: spot) }
        cache[g.id] = (g.ids, key, l, spot)
        return l
    }

    /// 纸条上的原句，用裁下来那一刻的字体
    static func face(_ c: Clip, _ english: Bool = false) -> Face { var f = Multiverse.body(Multiverse.face(c.face)); if f.id == "sanjia" { f.spot = Spot(c.spot) }; f.latin = Latin.pick(nil, face: f.id, title: false, english: english); return f }

    /// 点在哪一块图或者表格上
    func plate(at p: CGPoint, in stream: Int) -> Plate? { plates.first { $0.stream == stream && $0.rect.contains(p) } }
    /// 点在哪一个注释记号上：记号小，周围一圈都算
    func note(at p: CGPoint, in stream: Int) -> (box: Box, char: Int, at: CGPoint)? {
        var best: (box: Box, char: Int, at: CGPoint)?, least: CGFloat = 20
        for b in boxes where b.stream == stream && b.ink == .print && b.rect.insetBy(dx: -24, dy: -24).contains(p) {
            for g in b.layout.glyphs where g.note { let q = CGPoint(x: b.x + g.x, y: b.y + g.y), d = hypot(q.x - p.x, q.y - p.y); if d < least { least = d; best = (b, g.char, q) } }
        }
        return best
    }

    func box(_ seg: Int) -> Box? { place[seg].map { boxes[$0] } }
    func scroll(_ id: Int) -> Scroll? { scrolls.first { $0.id == id } }

    enum Hit: Equatable {
        case char(seg: Int, index: Int)
        /// 字写完的地方往左：接着写
        case below(stream: Int)
        /// 纸条上的出处
        case source(seg: Int)
        case blank
    }

    /// 横排的书，屏幕顶上正好是两章中间的空白：眼前读到的是下面那一章的题目，不是上面看不见的那一行
    func next(_ p: CGPoint, in stream: Int) -> CGPoint {
        guard scroll(stream)?.form.flat == true else { return p }
        let mine = boxes.filter { $0.stream == stream && $0.rect.maxY > p.y }
        guard !mine.contains(where: { $0.rect.minY <= p.y }), let b = mine.filter({ $0.slip == nil && $0.rect.minY < p.y + Layout.height * 0.7 }).min(by: { $0.rect.minY < $1.rect.minY }) else { return p }
        return CGPoint(x: p.x, y: b.rect.minY + 1)
    }

    /// 点在哪一卷的哪里。竖排上下随便点哪里都算那一行，白页左右随便点哪里都算那一行
    func hit(_ p: CGPoint, in stream: Int) -> Hit {
        guard let s = scroll(stream) else { return .blank }
        let mine = boxes.filter { $0.stream == stream }
        guard !mine.isEmpty else { return .below(stream: stream) }
        if let b = mine.first(where: { $0.slip?.spot.contains(p) == true }) { return .source(seg: b.seg) }
        if let b = mine.first(where: { $0.slip?.rect.contains(p) == true }) { return at(b, p) }
        if s.form.flat {
            if p.y > s.text + 18, !s.after { return .below(stream: stream) }
            guard let b = mine.min(by: { max($0.rect.minY - p.y, p.y - $0.rect.maxY) < max($1.rect.minY - p.y, p.y - $1.rect.maxY) }) else { return .blank }
            // 同一行里可能前半截是正文，中间夹着注，后半截又是正文
            let on = mine.filter { $0.rect.minY <= p.y && p.y < $0.rect.maxY }
            return at(on.count > 1 ? on.min { away($0, p) < away($1, p) } ?? b : b, p)
        }
        if s.form == .album, let v = s.lanes {
            // 册页：先看在哪个半开、哪一行，再找最近的字
            let n = v.row(p); if n >= s.rows, !s.after { return .below(stream: stream) }
            guard let b = mine.filter({ $0.rect.minY < p.y + 900 && $0.rect.maxY > p.y - 900 }).min(by: { away($0, p) < away($1, p) }) ?? mine.last else { return .blank }
            return at(b, p)
        }
        func on(_ b: Box) -> Bool { p.x <= b.x + (b.brow ? 0 : 14) && p.x > b.x - b.layout.width }
        if s.form == .bound, p.y < Layout.Grid.bound.top, let b = mine.first(where: { $0.brow && on($0) }) { return at(b, p) }
        let body = mine.filter { !$0.brow }, over = body.filter(on)
        // 同一栏里可能前半截是一段，后半截是接着的另一段
        if let b = over.min(by: { away($0, p) < away($1, p) }) { return at(b, p) }
        if -p.x >= s.text { return .below(stream: stream) }
        guard let b = body.min(by: { abs($0.rect.midX - p.x) - $0.layout.width / 2 < abs($1.rect.midX - p.x) - $1.layout.width / 2 }) else { return .blank }
        return at(b, p)
    }

    /// 点在译文上，算点在它说的那一段的末尾
    private func at(_ b: Box, _ p: CGPoint) -> Hit { b.of.map { .char(seg: $0.seg, index: $0.count) } ?? .char(seg: b.seg, index: index(in: b, at: p)) }

    private func away(_ b: Box, _ p: CGPoint) -> CGFloat {
        let i = index(in: b, at: p), c = b.layout.carets
        guard i < c.count else { return .infinity }
        guard b.layout.flat else { return abs(c[i].y + b.y - p.y) + (leaves.contains(b.stream) ? max(0, abs(c[i].x + b.x - p.x) - b.layout.pitch / 2) * 20 : 0) }
        // 横排先看在不在这一行，再看左右差多少
        return abs(c[i].x + b.x - p.x) + max(0, abs(c[i].y + b.y + b.layout.pitch / 2 - p.y) - b.layout.pitch / 2) * 40
    }

    /// 离这个点最近的字的下标。caret：落在字的后半边算后一个
    func index(in b: Box, at p: CGPoint, caret: Bool = true) -> Int {
        let cs = b.layout.carets, flat = b.layout.flat
        let x = p.x - b.x, y = p.y - b.y + (flat ? -b.layout.pitch / 2 : 0)
        func across(_ c: CGPoint) -> CGFloat { flat ? c.y : c.x }
        func along(_ c: CGPoint) -> CGFloat { flat ? c.x : c.y }
        guard let near = cs.min(by: { abs(across($0) - (flat ? y : x)) < abs(across($1) - (flat ? y : x)) }).map(across) else { return 0 }
        var best = b.count, dist = CGFloat.infinity
        for (i, c) in cs.enumerated() where abs(across(c) - near) < 1 {
            let d = abs(along(c) + (caret ? 0 : b.layout.size * 0.5) - (flat ? x : y))
            if d < dist { dist = d; best = i }
        }
        return best
    }

    /// 一段字占的矩形：首行、中间、末行，最多三块
    func rects(_ b: Box, _ r: Range<Int>) -> [CGRect] {
        let l = b.layout, cs = l.carets
        guard !r.isEmpty, r.upperBound < cs.count else { return [] }
        if b.tuck {
            // 夹注一栏里有两行小字，圈住这一栏的整块
            func lane(_ c: CGPoint) -> Int { Int(((l.flat ? c.y + l.pitch / 2 : -c.x) / l.pitch).rounded(.down)) }
            return Dictionary(grouping: r, by: { lane(cs[$0]) }).sorted { $0.key < $1.key }.map { n, all in
                let v = all.map { l.flat ? cs[$0].x : cs[$0].y }, a = v.min()! - 2, z = v.max()! + l.size * 1.1 + 2
                return l.flat ? CGRect(x: b.x + a, y: b.y + CGFloat(n) * l.pitch, width: z - a, height: l.pitch) : CGRect(x: b.x - CGFloat(n + 1) * l.pitch, y: b.y + a, width: l.pitch, height: z - a)
            }
        }
        if leaves.contains(b.stream) {
            // 分叶的：一行一行来，挨着的、一样长的并成一块
            var out: [CGRect] = []
            for q in lines(b, r) { let q = l.flat ? q.insetBy(dx: -5, dy: 0) : CGRect(x: q.minX, y: q.minY - 5, width: q.width, height: q.height + 9)
                if let k = out.last, l.flat ? abs(k.maxY - q.minY) < 1 && abs(k.minX - q.minX) < 8 && abs(k.maxX - q.maxX) < 26 : abs(k.minX - q.maxX) < 1 && abs(k.minY - q.minY) < 8 && abs(k.maxY - q.maxY) < 40 { out[out.count - 1] = k.union(q) } else { out.append(q) } }
            return out
        }
        let a = cs[r.lowerBound], z = cs[r.upperBound - 1], next = cs[r.upperBound], half = l.pitch / 2
        if l.flat {
            let end = abs(next.y - z.y) < 1 && next.x > z.x ? next.x : z.x + l.size
            func R(_ x0: CGFloat, _ x1: CGFloat, _ y0: CGFloat, _ y1: CGFloat) -> CGRect { CGRect(x: b.x + x0 - 5, y: b.y + y0, width: x1 - x0 + 10, height: y1 - y0) }
            if abs(a.y - z.y) < 1 { return [R(a.x, end, a.y, a.y + l.pitch)] }
            var out = [R(a.x, l.width, a.y, a.y + l.pitch)]
            if z.y - a.y > l.pitch * 1.5 { out.append(R(0, l.width, a.y + l.pitch, z.y)) }
            out.append(R(0, end, z.y, z.y + l.pitch))
            return out
        }
        let end = abs(next.x - z.x) < 1 && next.y > z.y ? next.y : z.y + l.size, low = max(l.height, end)
        func R(_ x0: CGFloat, _ x1: CGFloat, _ y0: CGFloat, _ y1: CGFloat) -> CGRect {
            CGRect(x: b.x + x0, y: b.y + y0 - 5, width: x1 - x0, height: y1 - y0 + 9)
        }
        if abs(a.x - z.x) < 1 { return [R(a.x - half, a.x + half, a.y, end)] }
        var out = [R(a.x - half, a.x + half, a.y, low)]
        if a.x - z.x > l.pitch * 1.5 { out.append(R(z.x + half, a.x - half, 0, low)) }
        out.append(R(z.x - half, z.x + half, 0, end))
        return out
    }

    /// 一段字一行一行（一栏一栏）各占多长，画批注的线用
    func lines(_ b: Box, _ r: Range<Int>) -> [CGRect] {
        let l = b.layout, cs = l.carets
        var out: [CGRect] = [], i = max(0, r.lowerBound)
        let end = min(r.upperBound, cs.count - 1)
        func across(_ c: CGPoint) -> CGFloat { l.flat ? c.y : c.x }
        func along(_ c: CGPoint) -> CGFloat { l.flat ? c.x : c.y }
        while i < end {
            var j = i
            while j + 1 < end, abs(across(cs[j + 1]) - across(cs[i])) < 1 { j += 1 }
            let same = abs(across(cs[j + 1]) - across(cs[j])) < 1 && along(cs[j + 1]) > along(cs[j])
            let a = along(cs[i]), z = same ? along(cs[j + 1]) : along(cs[j]) + l.size
            if z - a > 1 { out.append(l.flat ? CGRect(x: b.x + a, y: b.y + cs[i].y, width: z - a, height: l.pitch) : CGRect(x: b.x + cs[i].x - l.pitch / 2, y: b.y + a, width: l.pitch, height: z - a)) }
            i = j + 1
        }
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
