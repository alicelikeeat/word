import Foundation

/// 批注长成文章：把书上的一句连着自己批的话，铺到一张新纸上接着写。
/// 原句是从书上裁下来的一张纸条，批注带走的是抄的一份；书上的字一个不动

/// 一张纸条：从哪里裁来的。书取下了，出处也还在
struct Clip: Codable, Equatable {
    /// 书架上的哪一本；自带的古文、自己写的卷子没有
    var book: String?
    /// 不是书架上的书时，那一卷的名字
    var scroll: String?
    /// 是哪一条批注
    var note: String
    /// 出处抄一份
    var name: String
    var chapter: String?
    /// 名字对不上时的线索
    var page: Int
    /// 裁下来那一刻的纸和字体
    var material: String, face: String
    /// 那本书当时看成简体；只写繁体的字体当时有没有关掉繁体
    var simple: Bool?
    var plain: Bool?
    /// 是三家体的话，当时停在哪一处
    var spot: [Int]?

    /// 纸条上看到的字
    func shown(_ c: [Character]) -> [Character] {
        if Universe.antique.contains(face), plain != true { return Han.old(c) ? c : Han.full(c) }
        let t = simple == true ? Han.simple(c) : c; return face == "sanjia" ? Spot.lend(t) : t
    }
    /// 出处那一行
    var from: String { "——《\(name)》" + (chapter.map { $0.isEmpty ? "" : " " + $0 } ?? "") }
}

/// 要带走的一条：原句（可以没有）和批的话
struct Pick: Equatable {
    var note: String, clip: Clip?, quote: String, text: String

    /// 原句落到纸条上的样子：记号换成字，句尾的逗号顿号不要。换完是空的，这一条就不带原句
    static func quote(_ raw: String, _ say: (String) -> String = { $0 }) -> String {
        var c = Array(Gather.plain(say(raw)))
        while let l = c.last, "，、；：,;:".contains(l) || l.isWhitespace { c.removeLast() }
        return c.contains { $0.isLetter || $0.isNumber } ? String(c) : ""
    }
}

extension Gather {
    /// 一张纸条原来在哪里。先认名字，再认字，都没有就翻到那一页
    static func origin(_ clip: Clip, _ quote: String, pages: Int, _ leaf: (Int) -> Leaf?) -> (spot: Spot, sure: Bool) {
        let first = min(max(0, clip.page), max(0, pages - 1)), order = [first] + (0..<pages).filter { $0 != first }
        for n in order { if let l = leaf(n), let s = named(clip.note, l, n) { return (s, true) } }
        if let l = leaf(first), let s = same(quote, l, first) { return (s, true) }
        return (Spot(page: first, seg: 0, at: 0, count: 0), false)
    }
    /// 书上同样的几个字；标点和空格不算。有好几处就挑最近的
    private static func same(_ quote: String, _ l: Leaf, _ page: Int, near: Int = 0) -> Spot? {
        func letters(_ s: some Sequence<Character>) -> [(at: Int, c: Character)] { s.enumerated().compactMap { $1.isLetter || $1.isNumber ? ($0, $1) : nil } }
        let want = letters(quote).map(\.c); guard !want.isEmpty else { return nil }
        var best: (Spot, Int)?, n = 0
        for (g, s) in l.segs.enumerated() {
            if s.ink == .print || s.ink == .title {
                let t = letters(s.text); var i = 0
                while i + want.count <= t.count {
                    if t[i].c == want[0], (0..<want.count).allSatisfy({ t[i + $0].c == want[$0] }) {
                        let far = abs(n + t[i].at - near)
                        if best == nil || far < best!.1 { best = (Spot(page: page, seg: g, at: t[i].at, count: t[i + want.count - 1].at - t[i].at + 1), far) }
                    }
                    i += 1
                }
            }
            n += s.text.count
        }
        return best?.0
    }
    /// 有这个名字的那一条，说的是哪几个字
    private static func named(_ key: String, _ l: Leaf, _ page: Int) -> Spot? {
        if let i = l.segs.firstIndex(where: { $0.key == key }) {
            guard let k = l.segs[..<i].lastIndex(where: { $0.ink == .print }), k >= i - 3 else { return Spot(page: page, seg: i, at: 0, count: l.segs[i].text.count) }
            let c = Array(l.segs[k].text), n = sentence(c).count; var end = c.count
            while end > 0, c[end - 1].isWhitespace { end -= 1 }
            return Spot(page: page, seg: k, at: max(0, end - n), count: n)
        }
        guard let g = l.glosses?.first(where: { $0.key == key }) else { return nil }
        // 排过版、退回过原样，记着的第几个字会差几个：照字再认一遍
        if let s = same(g.quote, l, page, near: g.at) { return s }
        var n = 0
        for (i, s) in l.segs.enumerated() { let c = s.text.count; if g.at < n + c { return Spot(page: page, seg: i, at: g.at - n, count: max(1, g.quote.count)) }; n += c }
        return nil
    }
    /// 这一条在这一页里是第几条批注
    static func gloss(_ p: Piece, in l: Leaf) -> Int? {
        var starts: [Int] = [], n = 0
        for s in l.segs { starts.append(n); n += s.text.count }
        let at = (starts.indices.contains(p.spot.seg) ? starts[p.spot.seg] : 0) + p.spot.at
        return l.glosses?.indices.filter { l.glosses![$0].text == p.text && l.glosses![$0].quote == p.whole }.min { abs(l.glosses![$0].at - at) < abs(l.glosses![$1].at - at) }
    }
}

extension Shelf {
    /// 这本书批过、写过几处。早先存的页没有记，就数一次记下来
    static func noted(_ id: String) -> Int {
        guard var c = card(id) else { return 0 }
        var new = false
        for n in c.pages.indices where c.pages[n].glosses == nil { c.pages[n].glosses = leaf(id, n)?.noted ?? 0; new = true }
        if new { try? save(c) }
        return c.pages.reduce(0) { $0 + ($1.glosses ?? 0) }
    }
}

extension Paper {
    static func fresh() -> String { String((0..<10).map { _ in "0123456789abcdefghijklmnopqrstuvwxyz".randomElement()! }) }

    // MARK: 给要带走的那一条起名字

    /// 书架上的书：先记在存着的那一页上，再记在眼前这张纸上。中间断了，最多是书里多一个没人用的名字
    func mark(_ p: Gather.Piece, book: String) throws -> String {
        if let k = p.key { return k }
        guard p.kind != .ai, var l = Shelf.leaf(book, p.spot.page) else { throw Unreadable.broken }
        let k = Self.fresh()
        if p.kind == .mine {
            guard l.segs.indices.contains(p.spot.seg), l.segs[p.spot.seg].ink == .mine else { throw Unreadable.broken }
            if let old = l.segs[p.spot.seg].key { return old }
            l.segs[p.spot.seg].key = k
        } else {
            guard let g = Gather.gloss(p, in: l) else { throw Unreadable.broken }
            if let old = l.glosses![g].key { return old }
            l.glosses![g].key = k
        }
        try Shelf.save(l, p.spot.page, of: book)
        for s in streams.indices where streams[s].book == book && streams[s].sheets.contains(p.spot.page) { mark(p, k, in: s) }
        return k
    }
    /// 不在书架上的一卷：只在这张纸上记
    func mark(_ p: Gather.Piece, scroll s: Int) -> (note: String, scroll: String) {
        let home = streams[s].key ?? Self.fresh(); streams[s].key = home
        if let k = p.key { return (k, home) }
        let k = Self.fresh(); mark(p, k, in: s); return (k, home)
    }
    private func mark(_ p: Gather.Piece, _ k: String, in s: Int) {
        if p.kind == .mine {
            let here = streams[s].segs.indices.filter { streams[s].book == nil || streams[s].segs[$0].page == p.spot.page }
            if here.indices.contains(p.spot.seg), streams[s].segs[here[p.spot.seg]].ink == .mine { streams[s].segs[here[p.spot.seg]].key = k }
        } else if let i = streams[s].glosses.firstIndex(where: { $0.key == nil && $0.text == p.text && quote($0.id) == p.whole }) { streams[s].glosses[i].key = k }
    }

    // MARK: 铺纸

    private func strips(_ p: Pick) -> [Seg] {
        var out: [Seg] = []
        if let c = p.clip, !p.quote.isEmpty { var q = makeSeg(.print, p.quote); q.clip = c; out.append(q) }
        var m = makeSeg(.mine, p.text); if out.isEmpty { m.key = p.note }
        return out + [m]
    }
    /// 已经在这一篇里的
    func taken(_ s: Int) -> Set<String> { streams[s].article ? Set(streams[s].segs.compactMap { $0.clip?.note ?? $0.key }) : [] }

    /// 铺一张新纸，插在第几卷后面。回来的是哪一卷、光标放在哪一段末尾
    func essay(_ all: [Pick], after s: Int, universe: Universe) -> (stream: Int, seg: Int)? {
        guard !all.isEmpty else { return nil }
        let segs = [makeSeg(.title, "")] + all.flatMap(strips)
        let i = addStream(title: "", x: 0, y: 0, segs: segs, universe: universe); streams[i].article = true
        let st = streams.remove(at: i), at = min(max(0, s + 1), streams.count); streams.insert(st, at: at)
        return (at, segs.last!.id)
    }

    /// 放进一篇写着的文章。说了光标在哪，就接在那一段后面，光标后面另起的几行挪到新来的下面；没说就接在末尾。同一条不放两次
    func put(_ all: [Pick], into s: Int, at cursor: (seg: Int, index: Int)? = nil) -> Int? {
        let was = taken(s), new = all.filter { !was.contains($0.note) }.flatMap(strips)
        guard streams[s].article, let last = new.last else { return nil }
        guard let c = cursor, let g = streams[s].segs.firstIndex(where: { $0.id == c.seg }) else { streams[s].segs += new; return last.id }
        var cur = streams[s].segs[g], after: [Seg] = []
        if cur.ink == .mine, let n = cur.chars[min(max(0, c.index), cur.chars.count)...].firstIndex(of: "\n") {
            let from = cur.chars[n...].firstIndex { !$0.isWhitespace } ?? cur.chars.count
            if from < cur.chars.count { var t = makeSeg(.mine, ""); t.chars = Array(cur.chars[from...]); t.ids = Array(cur.ids[from...]); after = [t] }
            cur.chars = Array(cur.chars[..<n]); cur.ids = Array(cur.ids[..<n]); streams[s].segs[g] = cur
        }
        // 光标在纸条上的话，纸条下面自己写的几段不拆开
        var i = g + 1
        if cur.clip != nil { while i < streams[s].segs.count, streams[s].segs[i].clip == nil { i += 1 } }
        streams[s].segs.insert(contentsOf: new + after, at: i)
        return last.id
    }

    // MARK: 在文章里

    /// 点了一张纸条：在它下面写。已经有自己的字就到末尾，没有就起一段
    func below(_ clip: Int) -> (seg: Int, index: Int)? {
        guard let (s, g) = find(clip), streams[s].segs[g].clip != nil else { return nil }
        var i = g
        while i + 1 < streams[s].segs.count, streams[s].segs[i + 1].ink == .mine { i += 1 }
        if i > g { return (streams[s].segs[i].id, streams[s].segs[i].chars.count) }
        let n = makeSeg(.mine, ""); streams[s].segs.insert(n, at: g + 1); return (n.id, 0)
    }

    /// 揭下来：纸条没了，下面写的字留着，并到上一段后面
    func peel(_ clip: Int) {
        guard let (s, g) = find(clip), streams[s].segs[g].clip != nil else { return }
        streams[s].segs.remove(at: g)
        guard g > 0, g < streams[s].segs.count, streams[s].segs[g].ink == .mine, streams[s].segs[g - 1].ink == .mine else { return }
        let b = streams[s].segs.remove(at: g), blank = streams[s].segs[g - 1].chars.allSatisfy(\.isWhitespace)
        if blank { streams[s].segs[g - 1].chars = b.chars; streams[s].segs[g - 1].ids = b.ids }
        else if !b.chars.allSatisfy(\.isWhitespace) { streams[s].segs[g - 1].chars += ["\n"] + b.chars; streams[s].segs[g - 1].ids += freshIDs(1) + b.ids }
    }

    /// 一张纸条和它下面写的字，是能一起挪的一份
    func blocks(_ s: Int) -> [Range<Int>] {
        let at = streams[s].segs.indices.filter { streams[s].segs[$0].clip != nil }
        return at.indices.map { at[$0]..<($0 + 1 < at.count ? at[$0 + 1] : streams[s].segs.count) }
    }
    /// 第 a 份挪成第 b 份。题目和开头自己写的不动
    func move(_ s: Int, _ a: Int, to b: Int) {
        let r = blocks(s); guard a != b, r.indices.contains(a), r.indices.contains(b) else { return }
        var all = r.map { Array(streams[s].segs[$0]) }; let one = all.remove(at: a); all.insert(one, at: b)
        streams[s].segs.replaceSubrange(r[0].lowerBound..., with: all.joined())
    }

    /// 一篇文章叫什么：题目；没写题目，就用第一句的前八个字
    func name(_ s: Int) -> String {
        let st = streams[s]
        if let t = st.segs.first(where: { $0.ink == .title }), !t.chars.allSatisfy(\.isWhitespace) { return t.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let g = st.segs.first { $0.ink == .mine && !$0.chars.allSatisfy(\.isWhitespace) } ?? st.segs.first { $0.ink == .print }
        let c = g?.chars.drop(while: \.isWhitespace).prefix { !$0.isNewline }.prefix(8) ?? []
        return c.isEmpty ? "没写完的一篇" : String(c)
    }
    /// 哪几条批注写进了哪一篇；放进过两篇的，算后面那一篇
    var used: [String: Int] { var o: [String: Int] = [:]; for s in streams.indices where streams[s].article { for k in taken(s) { o[k] = s } }; return o }

    /// 书换了名字（补过图），纸条跟着改
    func rebook(_ old: String, _ new: String) { for s in streams.indices { for g in streams[s].segs.indices where streams[s].segs[g].clip?.book == old { streams[s].segs[g].clip!.book = new } } }

    /// 成稿：题目、原句、出处、自己的字，照纸上的先后
    func draft(_ st: Stream) -> String? {
        let out = st.segs.compactMap { g -> String? in
            guard !g.chars.allSatisfy(\.isWhitespace) else { return nil }
            if let c = g.clip { return "> " + String(c.shown(g.chars)) + "\n> " + c.from }
            return g.ink == .title ? "# " + g.text.trimmingCharacters(in: .whitespacesAndNewlines) : g.text
        }
        return out.isEmpty ? nil : out.joined(separator: "\n\n")
    }
}
