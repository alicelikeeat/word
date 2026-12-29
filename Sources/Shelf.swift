import Foundation

/// 书架：一本书一个文件夹。纸上只摊开眼前这一页（一章，太长的章分成几页），整本书不进内存
struct BookCard: Codable, Equatable, Identifiable {
    struct Page: Codable, Equatable {
        var title: String
        var part: String?
        /// 上一页那一章还没完，接着的
        var more = false
        var count = 0
        /// 你在这一页写了多少字
        var mine = 0
        /// 这一页批了几处；空的是还没数过
        var glosses: Int?
        /// EPUB 自己带着的纸书页码
        var folios: [Folio.Mark]?
    }
    var id: String
    var title: String, author: String, kind: String
    var pages: [Page]
    var tidied: Bool
    /// 带来了几样图、注释、表格；0.8 放进来的书没有记
    var things: Int?
    /// 封面是第几样
    var cover: Int?
    /// 有没有译文，摆不摆出来；没有译文就是空的
    var twins: Bool?
    /// 译文由手机一页页翻：翻成哪种文字
    var into: String?
    /// 繁体的书看成简体。存着的还是繁体
    var simple: Bool?
    func shown(_ t: String) -> String { simple == true ? Han.simple(t) : t }
    var name: String { author.isEmpty ? title : "\(title) · \(author)" }
    var count: Int { pages.reduce(0) { $0 + $1.count } }
    var chapters: Int { pages.filter { !$0.more }.count }
}

/// 一页上的字，和上次停在哪里
struct Leaf: Codable, Equatable {
    var segs: [SavedSeg]
    var x = 0.0, y = 0.0
    /// 批注另外记着，不和正文混在一起
    var glosses: [SavedGloss]?
    /// 书上本来的字动过几回
    var touched: Int?
    var mine: String { segs.filter { $0.ink == .mine && !$0.text.allSatisfy(\.isWhitespace) }.map(\.text).joined(separator: "\n\n") }
    /// 自己批过、写过的有几处
    var noted: Int { segs.reduce(0) { $0 + ($1.ink == .mine && !$1.text.allSatisfy(\.isWhitespace) ? 1 : 0) } + (glosses?.count ?? 0) }
    /// 自己和 AI 添的字；和排版前比一比就知道后来有没有动过笔
    var added: [String] { segs.filter { $0.ink == .mine || $0.ink == .ai }.map(\.text) }
}

enum Shelf {
    /// 一页最多这么多字：排得快，手机不烫
    static let most = 3600
    #if canImport(Darwin)
    static var folder = URL.documentsDirectory.appendingPathComponent("书架", isDirectory: true)
    #else
    static var folder = FileManager.default.temporaryDirectory.appendingPathComponent("书架", isDirectory: true)
    #endif
    private static let fm = FileManager.default
    static func home(_ id: String) -> URL { folder.appendingPathComponent(id, isDirectory: true) }
    private static func file(_ id: String, _ n: Int, before: Bool = false) -> URL { home(id).appendingPathComponent(before ? "原样-\(n).json" : "页-\(n).json") }

    static func card(_ id: String) -> BookCard? { read(home(id).appendingPathComponent("书.json")) }
    static func leaf(_ id: String, _ n: Int) -> Leaf? { read(file(id, n)) }
    private static func read<T: Decodable>(_ u: URL) -> T? { (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private static func write(_ v: some Encodable, _ u: URL) throws { try JSONEncoder().encode(v).write(to: u, options: .atomic) }
    static func save(_ c: BookCard) throws { try write(c, home(c.id).appendingPathComponent("书.json")) }

    /// 存一页；你写了多少字也记到书的目录里
    static func save(_ l: Leaf, _ n: Int, of id: String) throws {
        try write(l, file(id, n))
        guard var c = card(id), c.pages.indices.contains(n) else { return }
        let m = l.mine.filter { !$0.isWhitespace }.count
        let k = l.noted
        if c.pages[n].mine != m || c.pages[n].glosses != k { c.pages[n].mine = m; c.pages[n].glosses = k; try save(c) }
    }

    // MARK: 图、注释、表格

    static func things(_ id: String) -> [Thing] { read(home(id).appendingPathComponent("图/目录.json")) ?? [] }
    static func picture(_ id: String, _ t: Thing) -> URL { home(id).appendingPathComponent("图").appendingPathComponent(t.file) }

    /// 把图一张张搬进书的文件夹。搬不动的不拦着整本书，那一处写说明
    private static func carry(_ d: Draft, to id: String) throws {
        guard !d.things.isEmpty else { return }
        let to = home(id).appendingPathComponent("图", isDirectory: true)
        try fm.createDirectory(at: to, withIntermediateDirectories: true)
        var list = d.things, done: [String: String] = [:]
        for i in list.indices where !list[i].file.isEmpty {
            let from = list[i].file
            if let n = done[from] { list[i].file = n; continue }
            guard let b = try? d.source?.read(from) else { list[i].file = ""; continue }
            let name = "\(i)." + (Things.size(b)?.ext ?? (from.lowercased().hasSuffix("svg") ? "svg" : "bin"))
            try Data(b).write(to: to.appendingPathComponent(name))
            list[i].file = name; done[from] = name
        }
        try write(list, to.appendingPathComponent("目录.json"))
    }

    // MARK: 译文

    private static func echo(_ id: String, _ n: Int) -> URL { home(id).appendingPathComponent("译-\(n).json") }
    static func twins(_ id: String, _ n: Int) -> [SavedGloss] { read(echo(id, n)) ?? [] }
    /// 这一页翻过没有
    static func echoed(_ id: String, _ n: Int) -> Bool { fm.fileExists(atPath: echo(id, n).path) }
    static func save(twins t: [SavedGloss], _ n: Int, of id: String) throws { try write(t, echo(id, n)) }

    /// 给书架上的一本配上另一种文字的版本。先一章对一章，再一段对一段。回来的是配上了多少段
    static func pair(_ id: String, with d: Draft) throws -> Int {
        guard var c = card(id) else { throw Unreadable.broken }
        let leaves = try c.pages.indices.map { n in guard let l = leaf(id, n) else { throw Unreadable.broken }; return l }
        var chapters: [[Int]] = []
        for n in c.pages.indices { if c.pages[n].more, !chapters.isEmpty { chapters[chapters.count - 1].append(n) } else { chapters.append([n]) } }
        let mine = chapters.map { $0.flatMap { Twin.paragraphs(leaves[$0].segs) } }, theirs = d.chapters.map { $0.lines.map(Things.bare).filter { !Tidy.blank($0) } }
        let a = Twin.tongue(of: mine.joined()), b = Twin.tongue(of: theirs.joined())
        guard a != .none, b != .none else { throw Unreadable("没有认出哪边是中文、哪边是英文") }
        guard a != b else { throw Unreadable("这一份和眼前这本是同一种文字，配不成对照") }
        let groups = Twin.align(mine.map { $0.reduce(0) { $0 + Twin.length($1) } }, theirs.map { $0.reduce(0) { $0 + Twin.length($1) } }) ?? [(mine.indices, theirs.indices)]
        var all = [[SavedGloss]](repeating: [], count: leaves.count), good = 0, sum = 0, done = 0
        for g in groups where !g.a.isEmpty && !g.b.isEmpty {
            let x = g.a.flatMap { mine[$0] }, y = g.b.flatMap { theirs[$0] }, t = Twin.pair(x, y), pages = g.a.flatMap { chapters[$0] }
            var lines = x.enumerated().map { Twin.Line(text: $1, twin: t[$0]) }
            // 题目也对上
            if g.a.count == 1, g.b.count == 1, let head = leaves[pages[0]].segs.first, head.ink == .title {
                let w = d.chapters[g.b.lowerBound].title
                lines.insert(Twin.Line(text: head.text, twin: Twin.tongue(w) == b ? w : nil), at: 0)
            }
            sum += t.count
            good += t.filter { let k = Twin.length($0.value) / max(1, Twin.length(x[$0.key])); return k > 0.3 && k < 3.4 }.count
            for (n, w) in zip(pages, Twin.hang(lines, on: pages.map { leaves[$0].segs })) { all[n] = w; done += w.count }
        }
        guard sum > 0, good * 10 >= sum * 6, done > 0 else { throw Unreadable("这两本对不上，没有配") }
        for (n, w) in all.enumerated() { try save(twins: w, n, of: id) }
        c.twins = true; c.into = nil
        try save(c)
        return done
    }

    static func remove(_ id: String) { try? fm.removeItem(at: home(id)) }

    /// 放一本书上架。tidy：顺手排好；原样的也留着，随时能退回去
    static func add(_ d: Draft, tidy: Bool, split: Bool = false) throws -> BookCard {
        var d = d
        // 一段中文一段英文的书：译文拿出来另外存
        let woven = d.chapters.map { c in split ? Twin.unzip(c.lines) : nil }
        for (i, w) in woven.enumerated() { if let w { d.chapters[i].lines = w.text } }
        let shape = Tidy.Shape(d.chapters.flatMap(\.lines)), id = UUID().uuidString
        try fm.createDirectory(at: home(id), withIntermediateDirectories: true)
        do {
            var c = BookCard(id: id, title: d.title, author: d.author, kind: d.kind, pages: [], tidied: tidy, things: d.things.count, cover: d.cover)
            try carry(d, to: id)
            for (k, ch) in d.chapters.enumerated() {
                let first = c.pages.count, parts = cut(ch.lines, shape)
                let folios = ch.folios.isEmpty || woven[k] != nil ? [] : Folio.share(ch.folios, parts.map { $0.reduce(0) { $0 + Folio.weigh($1) } })
                var made: [[SavedSeg]] = []
                for (i, lines) in parts.enumerated() {
                    // 书前面没有题目的那一页，写书名
                    let title = i > 0 ? "" : ch.title.isEmpty ? c.name : ch.title.replacingOccurrences(of: "·", with: "・")       // 题目里的 · 留给作者
                    var raw = Leaf(segs: segs(lines))
                    if !title.isEmpty { raw.segs.insert(SavedSeg(ink: .title, text: title, cont: false), at: 0) }
                    let n = c.pages.count
                    var good = raw, count = Tidy.Count()
                    if tidy { good.segs = self.tidy(raw.segs, shape, &count); try write(raw, file(id, n, before: true)) }
                    try write(good, file(id, n)); made.append(good.segs)
                    c.pages.append(.init(title: ch.title.isEmpty ? "书前" : ch.title, part: ch.part, more: i > 0, count: lines.reduce(0) { $0 + Folio.weigh($1) }, folios: folios.isEmpty ? nil : folios[i]))
                }
                if let w = woven[k] {
                    c.twins = true
                    for (i, t) in Twin.hang(w.text.enumerated().map { Twin.Line(text: $1, twin: w.twin[$0]) }, on: made).enumerated() { try save(twins: t, first + i, of: id) }
                }
            }
            guard !c.pages.isEmpty else { throw Unreadable.empty }
            try save(c)
            return c
        } catch { remove(id); throw error }
    }

    /// 一章太长就分几页，只在一段的开头分
    static func cut(_ lines: [String], _ shape: Tidy.Shape) -> [[String]] {
        var ls: [String] = []
        for l in lines {                                       // 整章只有一行的，先在句号那里断开
            var c = Array(l)[...]
            while c.count > most { let e = Sentence.end(Array(c), from: most * 2 / 3); guard e < c.count else { break }; ls.append(String(c.prefix(e))); c = c.dropFirst(e) }
            ls.append(String(c))
        }
        // 一张图占的地方抵得上一百来个字
        func cost(_ l: String) -> Int { l.count + (Things.only(l) ? 150 : 0) }
        guard ls.reduce(0, { $0 + cost($1) }) > most * 5 / 4 else { return [ls] }
        let start = Tidy.starts(ls, shape)
        var out: [[String]] = [], cur: [String] = [], n = 0
        for (i, l) in ls.enumerated() {
            if start[i], !Tidy.blank(l), n + cost(l) > most, !cur.isEmpty { out.append(cur); cur = []; n = 0 }
            cur.append(l); n += cost(l)
        }
        // 最后剩一点点，并进前一页
        if n < most / 5, let l = out.last { out[out.count - 1] = l + cur } else { out.append(cur) }
        return out
    }

    // MARK: 给早先放进来的书补上图

    /// 同一本书重新读了一遍（这回带着图和注释）：把写在旧的那本里的字，一处处挪到新的同一句后面。
    /// 旧的不动，等新的全好了由叫的人去取下。回来的是新的一本，和原来那一页现在是第几页
    static func refill(_ id: String, with d: Draft, page: Int) throws -> (card: BookCard, page: Int) {
        guard let old = card(id) else { throw Unreadable.broken }
        // 旧书里只看书本身的字：每一处自己写的，记下前面紧挨着的十六个字，和在全书的几分之几
        func letter(_ c: Character) -> Bool { c.isLetter || c.isNumber }
        var trail: [Character] = [], total = 0, adds: [(seg: SavedSeg, key: [Character], at: Int)] = [], start = 0, notes: [(gloss: SavedGloss, key: [Character], at: Int)] = []
        for n in old.pages.indices {
            guard let l = leaf(id, n) else { throw Unreadable.broken }
            // 重读一遍会把改过的原文换回去，那就不补
            if l.touched != nil { throw Unreadable("这本书的原文你改过，补图会把改的字换回去，就先不补了") }
            if n == page { start = total }
            for g in l.glosses ?? [] {
                // 批注也跟着走：记下它说的那句话末尾的十六个字
                var left = g.at + g.quote.count, key: [Character] = [], at = total
                for s in l.segs {
                    for c in s.text { guard left > 0 else { break }; left -= 1; if letter(c), s.ink != .mine, s.ink != .ai { key.append(c); at += 1 } }
                    if left <= 0 { break }
                }
                notes.append((g, Array(key.suffix(16)), at))
            }
            for s in l.segs {
                if s.ink == .mine || s.ink == .ai { adds.append((s, trail, total)); continue }
                for c in s.text where letter(c) { trail.append(c); total += 1 }
                if trail.count > 16 { trail.removeFirst(trail.count - 16) }
            }
        }
        var c = try add(d, tidy: old.tidied)
        do {
            var leaves = try c.pages.indices.map { n in guard let l = leaf(c.id, n) else { throw Unreadable.broken }; return l }
            var text: [Character] = [], spot: [(page: Int, seg: Int, char: Int)] = [], first: [Int] = []
            for (n, l) in leaves.enumerated() {
                first.append(text.count)
                for (g, s) in l.segs.enumerated() { for (i, x) in s.text.enumerated() where letter(x) { text.append(x); spot.append((n, g, i)) } }
            }
            guard !text.isEmpty else { throw Unreadable.empty }
            func find(_ key: [Character], _ at: Int) -> Int {
                let guess = Int(Double(at) / Double(max(1, total)) * Double(text.count))
                // 十六个字对不上（中间夹着注释号），就用少一点的字找
                for n in [16, 10, 6] where key.count >= min(n, key.count) && !key.isEmpty {
                    let k = Array(key.suffix(n))
                    var best: Int?
                    var i = 0
                    while i + k.count <= text.count { if text[i] == k[0], text[i..<i + k.count].elementsEqual(k), best == nil || abs(i + k.count - guess) < abs(best! - guess) { best = i + k.count }; i += 1 }
                    if let b = best { return b }
                }
                return min(text.count, max(1, guess))
            }
            for a in adds.map({ ($0.seg, find($0.key, $0.at)) }).enumerated().sorted(by: { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }).map(\.element).reversed() {
                let p = spot[max(0, a.1 - 1)], s = leaves[p.page].segs[p.seg], ch = Array(s.text)
                var new = a.0; new.cont = false
                let end = s.ink == .title ? ch.count : Sentence.end(ch, from: p.char)
                leaves[p.page].segs[p.seg].text = String(ch[..<end])
                if end < ch.count { leaves[p.page].segs.insert(SavedSeg(ink: s.ink, text: String(ch[end...]), cont: true), at: p.seg + 1) }
                leaves[p.page].segs.insert(new, at: p.seg + 1)
            }
            for g in notes {
                let p = spot[max(0, find(g.key, g.at) - 1)], before = leaves[p.page].segs[..<min(p.seg, leaves[p.page].segs.count)].reduce(0) { $0 + $1.text.count }
                let of = leaves[p.page].segs.reduce(0) { $0 + $1.text.count }
                leaves[p.page].glosses = (leaves[p.page].glosses ?? []) + [SavedGloss(quote: g.gloss.quote, at: max(0, before + p.char + 1 - g.gloss.quote.count), of: of, text: g.gloss.text, key: g.gloss.key)]
            }
            for (n, l) in leaves.enumerated() where !l.added.isEmpty || l.glosses != nil { try save(l, n, of: c.id) }
            c = card(c.id) ?? c
            let now = Int(Double(start) / Double(max(1, total)) * Double(text.count))
            return (c, max(0, (first.firstIndex { $0 > now } ?? first.count) - 1))
        } catch { remove(c.id); throw error }
    }

    // MARK: 一行行的字和纸上的一段段

    /// 空行记成下一段开头的换行；连着好几个也只算一个
    static func segs(_ lines: [String]) -> [SavedSeg] {
        var out: [SavedSeg] = [], gap = false
        for l in lines {
            if Tidy.blank(l) { gap = !out.isEmpty; continue }
            out.append(SavedSeg(ink: .print, text: (gap ? "\n" : "") + l, cont: false)); gap = false
        }
        return out
    }
    static func lines(_ segs: some Sequence<SavedSeg>) -> [String] {
        segs.flatMap { s -> [String] in s.text.hasPrefix("\n") ? ["", String(s.text.dropFirst())] : [s.text] }
    }

    /// 排一页：书的字一串串地排，自己写的单独理一理，插在中间的批注不挪地方
    static func tidy(_ segs: [SavedSeg], _ shape: Tidy.Shape? = nil, _ n: inout Tidy.Count) -> [SavedSeg] {
        var out: [SavedSeg] = [], run: [SavedSeg] = []
        func close() {
            guard !run.isEmpty else { return }
            let cont = run[0].cont
            out += Tidy.paragraphs(lines(run), shape, &n).enumerated().map { SavedSeg(ink: .print, text: $1, cont: $0 == 0 && cont) }
            run = []
        }
        for s in segs {
            switch s.ink {
            case .print where s.clip != nil: close(); out.append(s)          // 裁下来的原句不排
            case .print:
                if s.cont, !run.isEmpty { close() }
                run.append(s)
            case .title: close(); out.append(SavedSeg(ink: .title, text: Tidy.clean(s.text, &n), cont: false))
            case .mine: close(); out.append(SavedSeg(ink: .mine, text: Tidy.paragraphs(s.text.components(separatedBy: "\n"), nil, &n).joined(separator: "\n"), cont: s.cont, tuck: s.tuck, key: s.key))
            case .ai, .twin: close(); out.append(s)
            }
        }
        close()
        return out
    }

    /// 整本排版。排之前的样子留一份
    static func tidy(_ id: String) throws -> Tidy.Count {
        guard var c = card(id) else { throw Unreadable.broken }
        let all = try c.pages.indices.map { n in guard let l = leaf(id, n) else { throw Unreadable.broken }; return l }
        let shape = Tidy.Shape(all.flatMap { lines($0.segs.filter { $0.ink == .print && !$0.cont }) })
        var sum = Tidy.Count()
        for (n, l) in all.enumerated() {
            var count = Tidy.Count(), new = l
            new.segs = tidy(l.segs, shape, &count)
            if count.total > 0 { try write(l, file(id, n, before: true)); try write(new, file(id, n)) }
            else { try? fm.removeItem(at: file(id, n, before: true)) }
            sum = sum + count
        }
        c.tidied = true
        try save(c)
        return sum
    }

    /// 退回排版前。排完又写过字的那几页不退，免得把字弄丢；回来的是有几页没退
    static func untidy(_ id: String) throws -> Int {
        guard var c = card(id) else { throw Unreadable.broken }
        var kept = 0
        for n in c.pages.indices {
            guard let old: Leaf = read(file(id, n, before: true)), let now = leaf(id, n) else { continue }
            if old.added == now.added, now.touched == old.touched {
                // 带进文章的那几段，名字跟着退回去
                var segs = old.segs; for (a, b) in zip(segs.indices.filter { [.mine, .ai].contains(segs[$0].ink) }, now.segs.filter { [.mine, .ai].contains($0.ink) }) { segs[a].key = b.key }
                try write(Leaf(segs: segs, x: now.x, y: now.y, glosses: now.glosses, touched: old.touched), file(id, n)); try? fm.removeItem(at: file(id, n, before: true)) } else { kept += 1 }
        }
        c.tidied = kept > 0
        try save(c)
        return kept
    }

    /// 你在这本书里写的字，一页页收起来
    static func manuscript(_ id: String, except: Range<Int>) -> [(page: Int, text: String)] {
        guard let c = card(id) else { return [] }
        return c.pages.indices.filter { !except.contains($0) && c.pages[$0].mine > 0 }.compactMap { n in leaf(id, n).map { (n, $0.mine) } }
    }
}
