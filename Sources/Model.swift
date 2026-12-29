import Foundation

/// 墨色：印在纸上的（书），你自己写的，题目，AI 插在书旁边的。都在同一张纸上，只差墨色。
/// twin 是译文：只摆出来看，不进原文，也不存在这一页里
enum Ink: Int, Codable { case print = 0, mine = 1, title = 2, ai = 3, twin = 6 }

/// 纸上的一段字。每个字有自己的编号，改动时没变的字能认出自己，平滑地游到新位置。
struct Seg: Identifiable {
    let id: Int
    var ink: Ink
    var chars: [Character]
    var ids: [UInt32]
    /// 从同一段书里拆出来的后半截；中间的字没了就并回去
    var cont = false
    /// 是书的第几页上的
    var page = 0
    /// 收成了双行夹注：两行小字，跟在那句后面。只有自己写的能收
    var tuck = false
    /// 从书上裁下来的纸条：是哪本书、哪一条批注的。只有文章里的 .print 才有
    var clip: Clip?
    /// 行间写的这一段被带进文章过，就有个名字，好认回来
    var key: String?

    var text: String { String(chars) }
    /// 写成能存的样子
    func saved(_ now: String? = nil) -> SavedSeg { SavedSeg(ink: ink, text: now ?? text, cont: cont, tuck: tuck ? true : nil, clip: clip, key: key) }
}

/// 批注：记在原文外面的话。原文一个字不动，这里只记着它说的是哪几个字
struct Gloss: Identifiable, Equatable {
    let id: Int
    /// 头一个字到末一个字的编号；中间改过、添过字，也还认得是这一截
    var ids: [UInt32]
    var text: String
    /// 被带进文章过才有
    var key: String?
}
/// 存盘的样子：说的是哪几个字，和它在这一页第几个字。排版以后位置会变，就照字去找
struct SavedGloss: Codable, Equatable { var quote: String; var at: Int; var of: Int; var text: String; var key: String? }

/// 一卷：一篇书，或者你自己写的一篇。x 记着展开到哪里（离卷首多远），y 记着白页翻到多低
struct Stream: Identifiable {
    let id: Int
    var title: String
    var x: Double
    var y: Double
    var segs: [Seg]
    /// 这一卷属于哪个宇宙：字体 × 材质
    var universe = Universe()
    /// 是一篇文章：原句的纸条和自己的字轮着来
    var article = false
    /// 有纸条从这一卷裁走过才有
    var key: String?
    /// 是书架上的哪一本，摊开在第几页
    var book: String?
    var page = 0, pages = 0
    /// 横排的书是连着的：眼前这一页的前后几页也摊开着。竖排只摊开一页
    var sheets = 0..<0
    /// 这本书的图、注释、表格
    var bag: Things.Bag?
    /// 批在这一页上的话
    var glosses: [Gloss] = []
    /// 书上本来的字动过几回
    var touched: Int { edits.values.reduce(0, +) }
    /// 哪一页动过几回
    var edits: [Int: Int] = [:]
    /// 这一页的译文，和要不要摆出来
    var echoes: [Echo] = []
    var twinned = false
    /// 繁体看成简体
    var simple = false
    /// 纸上看到的字。自己写的照自己写的样子
    func shown(_ g: Seg) -> [Character] {
        if let c = g.clip { return c.shown(g.chars) }
        // 只写繁体的字体：连自己写的一起看成繁体；本来就是繁体的不动
        if universe.trad { return Han.old(g.chars) ? g.chars : Han.full(g.chars) }
        let c = simple && g.ink != .mine ? Han.simple(g.chars) : g.chars; return universe.face == "sanjia" ? Spot.lend(c) : c
    }
    func shown(_ t: String) -> String { universe.trad ? Han.old(t) ? t : Han.full(t) : simple ? Han.simple(t) : t }
    var mine: Bool { article || segs.allSatisfy { $0.ink == .mine } }

    /// 每段译文跟在哪一段后面。那一段的字删光了，译文也不摆
    private var hung: [Int: [Seg]] {
        guard twinned, !echoes.isEmpty else { return [:] }
        var who: [UInt32: Int] = [:], at: [Int: Int] = [:]
        for (n, e) in echoes.enumerated() { for i in e.ids { who[i] = n } }
        for g in segs { for i in g.ids { if let n = who[i] { at[n] = g.id } } }
        var out: [Int: [Seg]] = [:]
        for n in echoes.indices { if let s = at[n] { out[s, default: []].append(echoes[n].seg) } }
        return out
    }
    /// 摆在纸上的一段段。横着排的时候，译文夹在原文中间；竖排的不打断，点了才看
    var laid: [Seg] {
        let t = twice, segs = t.isEmpty ? segs : segs.filter { !t.contains($0.id) }
        guard universe.shape.flat else { return segs }
        let h = hung
        return h.isEmpty ? segs : segs.flatMap { [$0] + (h[$0.id] ?? []) }
    }
    /// 有的书，回目写了一遍，正文开头又印一遍。纸上只摆一遍，存着的一个字不动。
    /// 只认「第几回」这样的题目，字要一样；批过、跟着写过字的照样摆出来
    var twice: Set<Int> {
        guard book != nil else { return [] }
        func key(_ c: some Sequence<Character>) -> String { String(c.filter { $0.isLetter || $0.isNumber }) }
        var out: Set<Int> = []
        for (i, g) in segs.enumerated() where g.ink == .title && g.chars.count <= 80 {
            let name = g.text.prefix { $0 != "\n" }, full = key(name)
            guard Tidy.heading(String(name)) != nil else { continue }
            // 「第三回」后面的那几个字
            let tail = name.split(whereSeparator: \.isWhitespace).dropFirst().reduce("") { $0 + key($1) }
            var said = "", went: [Int] = []
            for k in (i + 1)..<min(segs.count, i + 4) where k < segs.count {
                let x = segs[k]
                guard x.ink == .print, x.page == g.page, !x.cont, x.chars.count <= 80, !x.chars.contains(where: { Things.index($0) != nil }) else { break }
                said += key(x.chars); went.append(k)
                guard full.hasPrefix(said) || tail.hasPrefix(said) else { break }
                guard said == full || !tail.isEmpty && said == tail else { continue }
                if k + 1 < segs.count, segs[k + 1].ink != .print, segs[k + 1].ink != .title { break }
                let ids = Set(went.flatMap { segs[$0].ids })
                if !glosses.contains(where: { $0.ids.contains(where: ids.contains) }) { out.formUnion(went.map { segs[$0].id }) }
                break
            }
        }
        return out
    }
    /// 这一段的译文
    func echo(of seg: Int) -> String? {
        // 从中间断开的，译文跟着最后一截
        guard var g = segs.firstIndex(where: { $0.id == seg }) else { return nil }
        let h = hung
        while h[segs[g].id] == nil, let n = segs[(g + 1)...].firstIndex(where: { $0.ink == .print || $0.ink == .title }), segs[n].cont { g = n }
        return h[segs[g].id].map { $0.map(\.text).joined(separator: "\n") }
    }
}

/// 后来添的都是可空的：旧版读到会略过去。千万别给 Ink 加新的数，旧版遇到不认识的，整张纸都读不开
struct SavedSeg: Codable, Equatable { var ink: Ink; var text: String; var cont: Bool; var tuck: Bool?; var clip: Clip?; var key: String? }
struct SavedStream: Codable { var title: String; var x: Double; var y: Double; var segs: [SavedSeg]; var universe: Universe?; var book: String?; var page: Int?; var glosses: [SavedGloss]?; var key: String?; var article: Bool? }
/// 第 1 版是一张无边的纸，每栏有自己的位置；第 2 版是一卷卷摞着的手卷，x 是展开到哪里，lastY 是停在第几卷
struct SavedPaper: Codable { var version = 3; var streams: [SavedStream]; var lastX: Double?; var lastY: Double? }

/// 整张纸
final class Paper {
    var streams: [Stream] = []
    private var nextSeg = 1
    private var nextChar: UInt32 = 1

    func freshIDs(_ n: Int) -> [UInt32] {
        defer { nextChar += UInt32(n) }
        return (0..<n).map { nextChar + UInt32($0) }
    }

    func makeSeg(_ g: SavedSeg, page: Int = 0) -> Seg { var s = makeSeg(g.ink, g.text, cont: g.cont, page: page); s.tuck = g.tuck == true; s.clip = g.clip; s.key = g.key; return s }

    /// 夹注最多多长；再长就不是注了
    static let tucked = 80
    /// 这一段能不能收成夹注：自己写的短话，前面紧挨着书里的句子
    func tuckable(_ seg: Int) -> Bool {
        guard let (s, g) = find(seg), g > 0, [.mine, .ai].contains(streams[s].segs[g].ink), streams[s].segs[g - 1].ink == .print, streams[s].segs[g - 1].clip == nil, streams[s].segs[g - 1].page == streams[s].segs[g].page else { return false }
        let c = streams[s].segs[g].chars
        return !c.allSatisfy(\.isWhitespace) && c.count <= Self.tucked && !c.contains(where: Things.special)
    }
    func tuck(_ seg: Int, _ on: Bool) { if let (s, g) = find(seg) { streams[s].segs[g].tuck = on && tuckable(seg) } }

    func makeSeg(_ ink: Ink, _ text: String, cont: Bool = false, page: Int = 0) -> Seg {
        defer { nextSeg += 1 }
        let c = Array(text)
        return Seg(id: nextSeg, ink: ink, chars: c, ids: freshIDs(c.count), cont: cont, page: page)
    }

    @discardableResult
    func addStream(title: String, x: Double, y: Double, segs: [Seg], universe: Universe = Universe()) -> Int {
        defer { nextSeg += 1 }
        streams.append(Stream(id: nextSeg, title: title, x: x, y: y, segs: segs, universe: universe))
        return streams.count - 1
    }

    func find(_ seg: Int) -> (s: Int, g: Int)? {
        for (s, st) in streams.enumerated() {
            if let g = st.segs.firstIndex(where: { $0.id == seg }) { return (s, g) }
        }
        return nil
    }

    /// 这个编号的字现在在哪一段、第几个
    func whereIs(_ id: UInt32) -> (seg: Int, index: Int)? {
        for st in streams { for g in st.segs { if let i = g.ids.firstIndex(of: id) { return (g.id, i) } } }
        return nil
    }

    /// 在一段书的第 index 个字附近落笔：让开到句尾，返回新写的这一段
    func open(after index: Int, in seg: Int) -> Int? {
        guard let (s, g) = find(seg) else { return nil }
        let cur = streams[s].segs[g]
        let end = Sentence.end(cur.chars, from: index)
        let new = makeSeg(.mine, "", page: cur.page)
        if end < cur.chars.count {
            var head = cur
            head.chars = Array(cur.chars[..<end]); head.ids = Array(cur.ids[..<end])
            defer { nextSeg += 1 }
            let tail = Seg(id: nextSeg, ink: cur.ink, chars: Array(cur.chars[end...]), ids: Array(cur.ids[end...]), cont: true, page: cur.page)
            streams[s].segs.replaceSubrange(g...g, with: [head, new, tail])
        } else {
            streams[s].segs.insert(new, at: g + 1)
        }
        return new.id
    }

    /// 收起没写字的地方，把拆开的书并回原样
    func tidy() {
        for s in streams.indices {
            streams[s].segs.removeAll { ($0.ink == .mine || $0.ink == .ai) && $0.chars.allSatisfy(\.isWhitespace) || $0.ink == .print && $0.chars.isEmpty }
            var out: [Seg] = []
            for g in streams[s].segs {
                if g.cont, let l = out.last, l.ink == g.ink, l.page == g.page {
                    out[out.count - 1].chars += g.chars
                    out[out.count - 1].ids += g.ids
                } else { out.append(g) }
            }
            streams[s].segs = out
            mend(s)
        }
        streams.removeAll { $0.segs.isEmpty || $0.article && $0.segs.allSatisfy { $0.ink == .title && $0.chars.allSatisfy(\.isWhitespace) } }
    }

    // MARK: 书

    /// 把书架上的一本摊开放到纸上
    @discardableResult
    func addBook(_ c: BookCard, page: Int = 0, at i: Int = 0, universe: Universe) -> Int? {
        guard c.pages.indices.contains(page), let l = sheet(c.id, page) else { return nil }
        defer { nextSeg += 1 }
        var s = Stream(id: nextSeg, title: c.name, x: l.leaf.x, y: l.leaf.y, segs: [], universe: universe)
        s.book = c.id; s.page = page; s.pages = c.pages.count
        if c.things ?? 0 > 0 { s.bag = Things.Bag(Shelf.things(c.id), Shelf.home(c.id).appendingPathComponent("图"), cover: c.cover) }
        nextSeg += 1
        s.twinned = c.twins == true
        s.simple = c.simple == true
        let n = min(max(0, i), streams.count)
        streams.insert(s, at: n)
        join(n, l)
        return s.id
    }

    /// 从书架上取下来、还没放上纸的一页
    struct Sheet { let book: String, page: Int, leaf: Leaf; var segs: [Seg], echoes: [Echo], glosses: [Gloss] }

    func sheet(_ id: String, _ n: Int) -> Sheet? {
        guard let l = Shelf.leaf(id, n) else { return nil }
        let segs = l.segs.map { makeSeg($0, page: n) }, t = (ids: segs.flatMap(\.ids), chars: segs.flatMap(\.chars))
        let echoes = seek(Shelf.twins(id, n), t).map { Echo(ids: $0.ids, seg: makeSeg(.twin, $0.text, page: n)) }
        let glosses = seek(l.glosses ?? [], t).map { g in defer { nextSeg += 1 }; return Gloss(id: nextSeg, ids: g.ids, text: g.text, key: g.key) }
        return Sheet(book: id, page: n, leaf: l, segs: segs, echoes: echoes, glosses: glosses)
    }

    /// 接上一页：紧挨着摊开的头一页前面，或者末一页后面
    @discardableResult
    func join(_ s: Int, _ l: Sheet) -> Bool {
        let now = streams[s].sheets, front = l.page == now.lowerBound - 1
        guard streams[s].book == l.book, now.isEmpty || front || l.page == now.upperBound else { return false }
        streams[s].segs.insert(contentsOf: l.segs, at: front && !now.isEmpty ? 0 : streams[s].segs.count)
        streams[s].echoes += l.echoes; streams[s].glosses += l.glosses
        streams[s].edits[l.page] = l.leaf.touched
        streams[s].sheets = now.isEmpty ? l.page..<l.page + 1 : min(now.lowerBound, l.page)..<max(now.upperBound, l.page + 1)
        return true
    }

    /// 只留下这几页，别的收起来。收之前要先存好
    func keep(_ s: Int, _ r: Range<Int>) {
        let r = r.clamped(to: streams[s].sheets)
        guard !r.isEmpty, r != streams[s].sheets else { return }
        streams[s].segs.removeAll { !r.contains($0.page) }
        let left = Set(streams[s].segs.flatMap(\.ids))
        streams[s].glosses.removeAll { !$0.ids.contains(where: left.contains) }
        streams[s].echoes.removeAll { !r.contains($0.seg.page) }
        streams[s].edits = streams[s].edits.filter { r.contains($0.key) }
        streams[s].sheets = r
        streams[s].page = min(max(streams[s].page, r.lowerBound), r.upperBound - 1)
    }

    /// 一页写成能存的样子；不说就是眼前这一页
    func leaf(_ s: Int, _ n: Int? = nil, x: Double, y: Double, pending: (seg: Int, text: String)? = nil) -> Leaf {
        let n = n ?? streams[s].page
        return Leaf(segs: streams[s].segs.filter { $0.page == n }.map { $0.saved(pending?.seg == $0.id ? pending!.text : nil) }, x: x, y: y,
                    glosses: saved(s, n), touched: streams[s].edits[n].flatMap { $0 > 0 ? $0 : nil })
    }

    /// 翻到第 n 页。眼前这几页要先存好
    func turn(_ s: Int, to n: Int) -> Leaf? {
        guard let id = streams[s].book, let l = sheet(id, n) else { return nil }
        streams[s].page = n
        streams[s].segs = []; streams[s].glosses = []; streams[s].echoes = []; streams[s].edits = [:]; streams[s].sheets = 0..<0
        let c = Shelf.card(id); streams[s].twinned = c?.twins == true; streams[s].simple = c?.simple == true
        join(s, l)
        return l.leaf
    }

    /// 把摊开的几页的译文重新挂上来
    func echo(_ s: Int) {
        streams[s].echoes = []; streams[s].twinned = false
        guard let id = streams[s].book, let c = Shelf.card(id), let on = c.twins else { return }
        streams[s].twinned = on
        for n in streams[s].sheets { for e in seek(Shelf.twins(id, n), strip(s, n)) { streams[s].echoes.append(Echo(ids: e.ids, seg: makeSeg(.twin, e.text, page: n))) } }
    }
    func echo(text seg: Int) -> String? { for s in streams { if let e = s.echoes.first(where: { $0.seg.id == seg }) { return e.seg.text } }; return nil }

    /// 换掉一段的文字；没变的头尾保留原来的编号
    func setText(_ seg: Int, _ new: [Character]) {
        guard let (s, g) = find(seg) else { return }
        let old = streams[s].segs[g]
        var a = 0
        while a < old.chars.count, a < new.count, old.chars[a] == new[a] { a += 1 }
        var b = 0
        while b < old.chars.count - a, b < new.count - a, old.chars[old.chars.count - 1 - b] == new[new.count - 1 - b] { b += 1 }
        streams[s].segs[g].chars = new
        streams[s].segs[g].ids = Array(old.ids[..<a]) + freshIDs(new.count - a - b) + Array(old.ids[(old.ids.count - b)...])
        if old.ink == .print, old.chars != new { streams[s].edits[old.page, default: 0] += 1 }
        if !streams[s].glosses.isEmpty { mend(s, near: streams[s].segs[..<g].reduce(0) { $0 + $1.chars.count } + max(0, min(a, new.count - 1))) }
    }

    // MARK: 批注

    /// 这一卷的字排成一串；只要一页的，就说是第几页
    private func strip(_ s: Int, _ n: Int? = nil) -> (ids: [UInt32], chars: [Character]) {
        let g = n.map { n in streams[s].segs.filter { $0.page == n } } ?? streams[s].segs
        return (g.flatMap(\.ids), g.flatMap(\.chars))
    }

    /// 一条批注说的那几个字，现在排在第几到第几个。字都没了就是空的
    private static func reach(_ g: Gloss, _ ids: [UInt32]) -> Range<Int>? {
        let want = Set(g.ids)
        guard let a = ids.firstIndex(where: want.contains), let b = ids.lastIndex(where: want.contains) else { return nil }
        return a..<b + 1
    }

    /// 给一段里的几个字加一条批注
    @discardableResult
    func gloss(_ seg: Int, _ r: Range<Int>, _ text: String) -> Int? {
        guard let (s, g) = find(seg), !r.isEmpty, r.upperBound <= streams[s].segs[g].ids.count else { return nil }
        defer { nextSeg += 1 }
        streams[s].glosses.append(Gloss(id: nextSeg, ids: Array(streams[s].segs[g].ids[r]), text: text))
        return nextSeg
    }
    func setGloss(_ id: Int, _ text: String) { for s in streams.indices { if let i = streams[s].glosses.firstIndex(where: { $0.id == id }) { streams[s].glosses[i].text = text } } }
    func dropGloss(_ id: Int) { for s in streams.indices { streams[s].glosses.removeAll { $0.id == id } } }

    /// 每条批注落在哪几段的哪几个字上
    func glossed(_ s: Int) -> [(gloss: Gloss, spans: [(seg: Int, range: Range<Int>)])] {
        guard !streams[s].glosses.isEmpty else { return [] }
        let ids = strip(s).ids
        return streams[s].glosses.compactMap { g in
            guard let r = Self.reach(g, ids) else { return nil }
            var at = 0, out: [(seg: Int, range: Range<Int>)] = []
            for x in streams[s].segs {
                let c = r.clamped(to: at..<at + x.chars.count)
                if !c.isEmpty { out.append((x.id, c.lowerBound - at..<c.upperBound - at)) }
                at += x.chars.count
            }
            return (g, out)
        }
    }

    /// 批注说的原话
    func quote(_ id: Int) -> String {
        for s in streams.indices { if let g = streams[s].glosses.first(where: { $0.id == id }) { let t = strip(s); return Self.reach(g, t.ids).map { String(t.chars[$0]) } ?? "" } }
        return ""
    }

    /// 写成能存的样子
    func saved(_ s: Int, _ n: Int? = nil) -> [SavedGloss]? {
        let all = streams[s].glosses.filter { !$0.text.allSatisfy(\.isWhitespace) }
        guard !all.isEmpty else { return nil }
        let t = strip(s, n)
        let out = all.compactMap { g -> SavedGloss? in
            let r = Self.reach(g, t.ids)
            guard r != nil || n == nil else { return nil }                // 是别的页上的
            return SavedGloss(quote: String(t.chars[r ?? 0..<0]), at: r?.lowerBound ?? 0, of: t.chars.count, text: g.text, key: g.key)
        }
        return out.isEmpty ? nil : out
    }

    /// 存下的批注，在这一卷现在的字里认回自己的位置。原处的字对不上（排过版、补过图），就去找同样的字；
    /// 找不着也不丢，停在差不多的地方
    func anchor(_ all: [SavedGloss], in s: Int) {
        streams[s].glosses = []
        for g in seek(all, strip(s)) { streams[s].glosses.append(Gloss(id: nextSeg, ids: g.ids, text: g.text, key: g.key)); nextSeg += 1 }
    }

    private func seek(_ all: [SavedGloss], _ t: (ids: [UInt32], chars: [Character])) -> [(ids: [UInt32], text: String, key: String?)] {
        guard !all.isEmpty, !t.ids.isEmpty else { return [] }
        func plain(_ c: Character) -> Bool { c.isLetter || c.isNumber }
        var bare: [Int]?
        return all.map { g in
            let q = Array(g.quote), n = q.count
            var r: Range<Int>?
            if n > 0, g.at >= 0, g.at + n <= t.chars.count, t.chars[g.at..<g.at + n].elementsEqual(q) { r = g.at..<g.at + n }
            let guess = g.of > 0 ? Int(Double(g.at) / Double(g.of) * Double(t.chars.count)) : g.at, key = q.filter(plain)
            if r == nil, !key.isEmpty {
                let b = bare ?? t.chars.indices.filter { plain(t.chars[$0]) }; bare = b
                var i = 0
                while i + key.count <= b.count {
                    if t.chars[b[i]] == key[0], (0..<key.count).allSatisfy({ t.chars[b[i + $0]] == key[$0] }), r == nil || abs(b[i] - guess) < abs(r!.lowerBound - guess) { r = b[i]..<b[i + key.count - 1] + 1 }
                    i += 1
                }
            }
            let at = min(t.ids.count - 1, max(0, guess))
            return (Array(t.ids[r ?? at..<at + 1]), g.text, g.key)
        }
    }

    /// 批的那几个字整个删掉了、换掉了：批注留下，挪到旁边的字上
    private func mend(_ s: Int, near: Int? = nil) {
        guard !streams[s].glosses.isEmpty else { return }
        let ids = strip(s).ids
        guard !ids.isEmpty else { return }
        for i in streams[s].glosses.indices where Self.reach(streams[s].glosses[i], ids) == nil {
            // 编号是一路往上发的：挑编号最靠近的那个字，就是原来的邻居
            let was = streams[s].glosses[i].ids.first ?? 0
            let to = near.flatMap { ids.indices.contains($0) ? ids[$0] : nil } ?? ids.min { ($0 > was ? $0 - was : was - $0) < ($1 > was ? $1 - was : was - $1) }!
            streams[s].glosses[i].ids = [to]
        }
    }

    /// 在一段后面插进一段（AI 的白话、解释）
    func insert(_ ink: Ink, _ text: String, after seg: Int) -> Int? {
        guard let (s, g) = find(seg) else { return nil }
        let new = makeSeg(ink, text, page: streams[s].segs[g].page)
        streams[s].segs.insert(new, at: g + 1)
        return new.id
    }

    func remove(_ seg: Int) {
        guard let (s, g) = find(seg) else { return }
        streams[s].segs.remove(at: g)
        mend(s)
    }

    /// 把一处改动过的段落摆出来：没变的字保留编号，所以会自己游过去
    func show(_ rev: Revision, in seg: Int) {
        guard let (s, g) = find(seg) else { return }
        streams[s].segs[g].chars = rev.parts.flatMap(\.shown)
        streams[s].segs[g].ids = rev.parts.flatMap(\.shownIDs)
    }

    /// 改动定下来：按留下和退回的结果写回去，字的编号不变
    func settle(_ rev: Revision, in seg: Int) {
        guard let (s, g) = find(seg) else { return }
        streams[s].segs[g].chars = rev.result
        streams[s].segs[g].ids = rev.parts.flatMap { $0.same || !$0.on ? $0.oldIDs : $0.new.isEmpty ? [] : $0.newIDs }
        mend(s)
    }

    /// 顺着纸把你写的字收成一篇
    var manuscript: String {
        streams.compactMap { st -> String? in
            if st.article { return draft(st) }
            var t = Dictionary(grouping: st.segs.filter { $0.ink == .mine }, by: \.page).map { (page: $0, text: $1.map(\.text).joined(separator: "\n\n")) }
            if let b = st.book { t += Shelf.manuscript(b, except: st.sheets) }
            t.sort { $0.page < $1.page }
            let all = t.map(\.text).filter { !$0.isEmpty }
            return all.isEmpty ? nil : all.joined(separator: "\n\n")
        }.joined(separator: "\n\n")
    }

    // MARK: 存取

    #if canImport(Darwin)
    static var file: URL { URL.documentsDirectory.appending(path: "纸.json") }
    static var draftFile: URL { URL.documentsDirectory.appending(path: "我写的字.md") }
    #endif

    func snapshot(last: (Double, Double)?, pending: (seg: Int, text: String)? = nil) -> SavedPaper {
        SavedPaper(streams: streams.enumerated().map { i, st in
            // 还没决定留不留的改动，存盘时按原文存
            // 书的字存在书架上，这里只记是哪一本、第几页
            st.book != nil ? SavedStream(title: st.title, x: st.x, y: st.y, segs: [], universe: st.universe, book: st.book, page: st.page) :
            SavedStream(title: st.title, x: st.x, y: st.y, segs: st.segs.map {
                $0.saved(pending?.seg == $0.id ? pending!.text : nil)
            }, universe: st.universe, glosses: saved(i), key: st.key, article: st.article ? true : nil)
        }, lastX: last?.0, lastY: last?.1)
    }

    /// 读回存下的纸。旧版的位置用不上了，字一个不丢；前面添一卷新的
    func load(_ p: SavedPaper) {
        streams = []
        let old = p.version < 2
        if old, !p.streams.contains(where: { $0.title.hasPrefix("记承天寺夜游") }) { Texts.first(self); Texts.sutra(self) }          // 旧版升上来，也看得到新样子
        for st in p.streams {
            if let b = st.book {
                if let c = Shelf.card(b) { addBook(c, page: min(st.page ?? 0, c.pages.count - 1), at: streams.count, universe: st.universe ?? Universe()) }
                continue
            }
            addStream(title: st.title, x: old ? 0 : st.x, y: old ? 0 : st.y, segs: st.segs.map { makeSeg($0) },
                      universe: old ? Texts.dress(st.title, st.universe) : p.version < 3 ? Texts.renew(st.title, st.universe) : st.universe ?? Universe())
            streams[streams.count - 1].key = st.key; streams[streams.count - 1].article = st.article == true
            anchor(st.glosses ?? [], in: streams.count - 1)
        }
    }
}

enum Sentence {
    private static let stops: Set<Character> = ["。", "！", "？", "；", ".", "!", "?", ";", "\n"]
    private static let closers: Set<Character> = ["」", "』", "”", "’", "）", ")", "》", "\""]

    /// 笔停在 index，那是哪一整句。停在全文末尾，算刚写完的那一句
    static func whole(_ c: [Character], at index: Int) -> Range<Int> {
        var a = min(max(0, index), c.count)
        if a == c.count { while a > 0, stops.contains(c[a - 1]) || closers.contains(c[a - 1]) { a -= 1 } }
        while a > 0, !stops.contains(c[a - 1]), !(a > 1 && closers.contains(c[a - 1]) && stops.contains(c[a - 2])) { a -= 1 }
        var b = a
        while b < c.count, !stops.contains(c[b]) { b += 1 }
        while b < c.count, stops.contains(c[b]) || closers.contains(c[b]) { b += 1 }
        return a..<b
    }

    /// 从 index 往后找到这一句的末尾（含句号和收尾引号）
    static func end(_ c: [Character], from index: Int) -> Int {
        guard !c.isEmpty else { return 0 }
        var i = min(max(0, index), c.count - 1)
        while i > 0, closers.contains(c[i]), stops.contains(c[i - 1]) { i -= 1 }
        while i < c.count, !stops.contains(c[i]) { i += 1 }
        while i < c.count, stops.contains(c[i]) || closers.contains(c[i]) { i += 1 }
        return i
    }
}

/// AI 改过的一段：一串“没变”和“改了”交替。每处改动能单独退回。
struct Revision {
    struct Part {
        var old: [Character]
        var new: [Character]
        var same: Bool
        var on = true
        var oldIDs: [UInt32] = []
        var newIDs: [UInt32] = []
        var shown: [Character] {
            if same || !on { return old }
            return new.isEmpty ? [Revision.mark] : new
        }
        var shownIDs: [UInt32] { same || !on ? oldIDs : newIDs }
    }
    /// 只删不加的改动在原处留一个小记号，点它能退回
    static let mark: Character = "‸"

    var parts: [Part]

    var changes: Int { parts.filter { !$0.same && $0.on }.count }
    var original: [Character] { parts.flatMap(\.old) }
    var result: [Character] { parts.flatMap { $0.same || !$0.on ? $0.old : $0.new } }

    /// 第 index 个显示着的字落在哪一处
    func part(at index: Int) -> Int? {
        var k = 0
        for (i, p) in parts.enumerated() {
            k += p.shown.count
            if index < k { return i }
        }
        return nil
    }

    /// 给每处改动配上字的编号，动画靠它认字
    mutating func number(_ ids: [UInt32], fresh: (Int) -> [UInt32]) {
        var at = 0
        for i in parts.indices {
            let n = parts[i].old.count
            parts[i].oldIDs = Array(ids[at..<min(at + n, ids.count)])
            at += n
            if !parts[i].same { parts[i].newIDs = fresh(max(1, parts[i].new.count)) }
        }
    }

    /// 只改中间一截：range 之外原样不动
    init(of whole: [Character], range: Range<Int>, to new: [Character]) {
        self.init(from: Array(whole[range]), to: new)
        func pad(_ c: ArraySlice<Character>, front: Bool) {
            guard !c.isEmpty else { return }
            let i = front ? 0 : parts.count - 1
            if parts.indices.contains(i), parts[i].same {
                parts[i].old = front ? c + parts[i].old : parts[i].old + c
                parts[i].new = parts[i].old
            } else {
                parts.insert(Part(old: Array(c), new: Array(c), same: true), at: front ? 0 : parts.count)
            }
        }
        pad(whole[..<range.lowerBound], front: true)
        pad(whole[range.upperBound...], front: false)
    }

    init(from a: [Character], to b: [Character]) {
        // 最长公共子序列；太长就整段算一处改动
        let n = a.count, m = b.count
        guard n * m <= 4_000_000 else {
            parts = [Part(old: a, new: b, same: false)]
            return
        }
        var t = [Int32](repeating: 0, count: (n + 1) * (m + 1))
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    t[i * (m + 1) + j] = a[i] == b[j] ? t[(i + 1) * (m + 1) + j + 1] + 1
                        : max(t[(i + 1) * (m + 1) + j], t[i * (m + 1) + j + 1])
                }
            }
        }
        var out: [Part] = []
        func put(_ o: Character?, _ w: Character?, same: Bool) {
            if out.isEmpty || out[out.count - 1].same != same { out.append(Part(old: [], new: [], same: same)) }
            if let o { out[out.count - 1].old.append(o) }
            if let w { out[out.count - 1].new.append(w) }
        }
        var i = 0, j = 0
        while i < n || j < m {
            if i < n, j < m, a[i] == b[j] { put(a[i], b[j], same: true); i += 1; j += 1 }
            else if j >= m || (i < n && t[(i + 1) * (m + 1) + j] >= t[i * (m + 1) + j + 1]) { put(a[i], nil, same: false); i += 1 }
            else { put(nil, b[j], same: false); j += 1 }
        }
        // 夹在两处改动中间的单个字并进改动里，读起来是一整处
        var merged: [Part] = []
        for (k, p) in out.enumerated() {
            let lonely = p.same && p.old.count == 1 && k > 0 && k < out.count - 1
            if (lonely || !p.same), let l = merged.last, !l.same {
                merged[merged.count - 1].old += p.old
                merged[merged.count - 1].new += p.new
            } else { merged.append(p) }
        }
        parts = merged
    }
}
