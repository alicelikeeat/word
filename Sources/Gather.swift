import Foundation

/// 收拢和搜全书：不摊开书，只到书架上一页页看过去
enum Gather {
    /// 书里的一处：第几页、那一页的第几段、第几个字起、几个字
    struct Spot: Hashable { var page: Int, seg: Int, at: Int, count: Int }

    // MARK: 收拢

    /// 写过的一处：说的是哪一句，写了什么，和上一处之间折起来了多少字
    struct Piece: Identifiable, Equatable {
        enum Kind { case mine, ai, gloss }
        var spot: Spot, kind: Kind, quote: String, text: String, folded: Int
        /// 整句的原话，一个字不省；和带进文章过才有的名字
        var whole = "", key: String?
        var id: String { "\(spot.page)-\(spot.seg)-\(spot.at)-\(kind)" }
    }
    /// 一章。没写过字的章不在里面，folded 是它前面整章整章折起来的字数，tail 是这一章最后剩下的
    struct Chapter: Identifiable, Equatable { var page: Int, title: String, folded: Int, pieces: [Piece], tail: Int; var id: Int { page } }

    /// 整本书里你写过的地方，照书的顺序。leaf 拿某一页的字
    static func mine(_ c: BookCard, _ leaf: (Int) -> Leaf?) -> (chapters: [Chapter], tail: Int) {
        var out: [Chapter] = [], skipped = 0, now: Chapter?, run = 0
        func close() {
            if var n = now { if n.pieces.isEmpty { skipped += run } else { n.tail = run; n.folded = skipped; skipped = 0; out.append(n) } }
            now = nil; run = 0
        }
        for (n, p) in c.pages.enumerated() {
            if !p.more { close(); now = Chapter(page: n, title: p.title, folded: 0, pieces: [], tail: 0) }
            guard let l = leaf(n) else { continue }
            for piece in pieces(l, n) {
                var x = piece; x.folded += run; run = 0
                if now == nil { now = Chapter(page: n, title: p.title, folded: 0, pieces: [], tail: 0) }
                now!.pieces.append(x)
            }
            run += after(l, n)
        }
        close()
        return (out, skipped)
    }

    private static func size(_ s: some Sequence<Character>) -> Int { s.reduce(0) { $0 + ($1.isWhitespace || Things.special($1) ? 0 : 1) } }

    /// 一页里写过的几处
    static func pieces(_ l: Leaf, _ page: Int) -> [Piece] {
        var all: [(order: Int, piece: Piece)] = [], starts: [Int] = [], n = 0
        let chars = l.segs.map { Array($0.text) }
        for c in chars { starts.append(n); n += c.count }
        for (i, s) in l.segs.enumerated() where s.ink == .mine || s.ink == .ai {
            guard !s.text.allSatisfy(\.isWhitespace) else { continue }
            var quote = "", whole = ""
            if let k = l.segs[..<i].lastIndex(where: { $0.ink == .print }), k >= i - 3 { quote = last(chars[k]); whole = sentence(chars[k]) }
            all.append((starts[i], Piece(spot: Spot(page: page, seg: i, at: 0, count: chars[i].count), kind: s.ink == .mine ? .mine : .ai, quote: quote, text: s.text, folded: 0, whole: whole, key: s.key)))
        }
        for g in l.glosses ?? [] {
            // 批注记的是在这一页第几个字
            guard let i = starts.lastIndex(where: { $0 <= g.at }) else { continue }
            all.append((g.at, Piece(spot: Spot(page: page, seg: i, at: min(g.at - starts[i], max(0, chars[i].count - 1)), count: max(1, g.quote.count)), kind: .gloss, quote: plain(g.quote), text: g.text, folded: 0, whole: g.quote, key: g.key)))
        }
        all.sort { $0.order < $1.order }
        // 两处之间夹着多少书上的字
        let flat = l.segs.indices.flatMap { i in chars[i].map { l.segs[i].ink == .print ? $0 : Character(" ") } }
        var from = 0
        return all.map { o, p in
            var p = p; let to = min(max(from, o), flat.count)
            p.folded = max(0, size(flat[from..<to]) - (p.kind == .gloss ? 0 : size(p.quote))); from = min(flat.count, max(to, o + (p.kind == .gloss ? p.spot.count : 0)))
            return p
        }
    }
    /// 这一页最后一处后面还有多少书上的字
    private static func after(_ l: Leaf, _ page: Int) -> Int {
        let last = pieces(l, page).last?.spot
        return l.segs.enumerated().reduce(0) { n, x in
            guard x.element.ink == .print else { return n }
            guard let last, x.offset <= last.seg else { return n + size(x.element.text) }
            return x.offset == last.seg ? n + size(x.element.text.dropFirst(last.at + last.count)) : n
        }
    }

    /// 一段书的最后一句；太长只留后半截
    static func last(_ c: [Character]) -> String {
        let s = Array(plain(sentence(c)))
        return s.count > 60 ? "……" + String(s.suffix(56)) : String(s)
    }
    /// 最后一整句，图和注释的记号也留着
    static func sentence(_ c: [Character]) -> String {
        var end = c.count
        while end > 0, c[end - 1].isWhitespace { end -= 1 }
        return String(c[Sentence.whole(Array(c[..<end]), at: end)])
    }
    static func plain(_ s: String) -> String { String(s.filter { !Things.special($0) && !$0.isNewline }).trimmingCharacters(in: .whitespaces) }

    // MARK: 搜全书

    /// 搜到的一处：前后带几个字，方便认
    struct Hit: Identifiable, Equatable {
        var spot: Spot, ink: Ink, before: String, word: String, after: String
        var id: Spot { spot }
    }

    /// 全角半角、大小写、繁体简体都当一样；一个字对一个字，位置不会错
    static func fold(_ c: Character) -> Character {
        var c = c
        if let v = c.unicodeScalars.first?.value, c.unicodeScalars.count == 1, (0xFF01...0xFF5E).contains(v) { c = Character(UnicodeScalar(v - 0xFEE0)!) }
        c = Han.fold(c)
        let l = c.lowercased(); return l.count == 1 ? l.first! : c
    }

    /// 在一页里找。批注也找
    static func find(_ q: String, in l: Leaf, page: Int) -> [Hit] {
        let want = q.trimmingCharacters(in: .whitespacesAndNewlines).map(fold)
        guard !want.isEmpty else { return [] }
        var out: [Hit] = []
        func scan(_ text: [Character], _ ink: Ink, _ spot: (Int, Int) -> Spot) {
            // 看不见的记号跳过去：夹在词中间也找得到
            let keep = text.indices.filter { !Things.special(text[$0]) }, f = keep.map { fold(text[$0]) }
            guard f.count >= want.count else { return }
            var i = 0
            while i + want.count <= f.count {
                if f[i] == want[0], f[i..<i + want.count].elementsEqual(want) {
                    let a = keep[i], b = keep[i + want.count - 1] + 1
                    func side(_ r: Range<Int>) -> String { plain(String(r.map { text[keep[$0]].isNewline ? " " : text[keep[$0]] })) }
                    out.append(Hit(spot: spot(a, b - a), ink: ink, before: side((i > 16 ? i - 12 : 0)..<i), word: String(text[a..<b]), after: side(i + want.count..<min(f.count, i + want.count + 24))))
                    i += want.count
                } else { i += 1 }
            }
        }
        var starts: [Int] = [], n = 0
        for (i, s) in l.segs.enumerated() { let c = Array(s.text); starts.append(n); n += c.count; scan(c, s.ink) { Spot(page: page, seg: i, at: $0, count: $1) } }
        for g in l.glosses ?? [] {
            guard let i = starts.lastIndex(where: { $0 <= g.at }) else { continue }
            scan(Array(g.text), .mine) { _, _ in Spot(page: page, seg: i, at: g.at - starts[i], count: max(1, g.quote.count)) }
        }
        return out
    }

    /// 搜整本；太多就先给这么多处。回答一共看到多少处，和是不是没看完
    static func find(_ q: String, in c: BookCard, most: Int = 300, _ leaf: (Int) -> Leaf?) -> (hits: [Hit], more: Bool) {
        var out: [Hit] = []
        for n in c.pages.indices {
            if Task.isCancelled { return ([], false) }
            if let l = leaf(n) { out += find(q, in: l, page: n) }
            if out.count >= most { return (Array(out.prefix(most)), true) }
        }
        return (out, false)
    }
}
