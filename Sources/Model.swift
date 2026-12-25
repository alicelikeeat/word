import Foundation

/// 墨色：印在纸上的（书），你自己写的，题目，AI 插在书旁边的。都在同一张纸上，只差墨色。
enum Ink: Int, Codable { case print = 0, mine = 1, title = 2, ai = 3 }

/// 纸上的一段字。每个字有自己的编号，改动时没变的字能认出自己，平滑地游到新位置。
struct Seg: Identifiable {
    let id: Int
    var ink: Ink
    var chars: [Character]
    var ids: [UInt32]
    /// 从同一段书里拆出来的后半截；中间的字没了就并回去
    var cont = false

    var text: String { String(chars) }
}

/// 一卷：一篇书，或者你自己写的一篇。x 记着展开到哪里（离卷首多远），y 记着白页翻到多低
struct Stream: Identifiable {
    let id: Int
    var title: String
    var x: Double
    var y: Double
    var segs: [Seg]
    /// 这一卷属于哪个宇宙：字体 × 材质
    var universe = Universe()
    /// 是书架上的哪一本，摊开在第几页
    var book: String?
    var page = 0, pages = 0
    /// 这本书的图、注释、表格
    var bag: Things.Bag?
    var mine: Bool { segs.allSatisfy { $0.ink == .mine } }
}

struct SavedSeg: Codable, Equatable { var ink: Ink; var text: String; var cont: Bool }
struct SavedStream: Codable { var title: String; var x: Double; var y: Double; var segs: [SavedSeg]; var universe: Universe?; var book: String?; var page: Int? }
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

    func makeSeg(_ ink: Ink, _ text: String, cont: Bool = false) -> Seg {
        defer { nextSeg += 1 }
        let c = Array(text)
        return Seg(id: nextSeg, ink: ink, chars: c, ids: freshIDs(c.count), cont: cont)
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
        let new = makeSeg(.mine, "")
        if end < cur.chars.count {
            var head = cur
            head.chars = Array(cur.chars[..<end]); head.ids = Array(cur.ids[..<end])
            defer { nextSeg += 1 }
            let tail = Seg(id: nextSeg, ink: cur.ink, chars: Array(cur.chars[end...]), ids: Array(cur.ids[end...]), cont: true)
            streams[s].segs.replaceSubrange(g...g, with: [head, new, tail])
        } else {
            streams[s].segs.insert(new, at: g + 1)
        }
        return new.id
    }

    /// 收起没写字的地方，把拆开的书并回原样
    func tidy() {
        for s in streams.indices {
            streams[s].segs.removeAll { ($0.ink == .mine || $0.ink == .ai) && $0.chars.allSatisfy(\.isWhitespace) }
            var out: [Seg] = []
            for g in streams[s].segs {
                if g.cont, let l = out.last, l.ink == g.ink {
                    out[out.count - 1].chars += g.chars
                    out[out.count - 1].ids += g.ids
                } else { out.append(g) }
            }
            streams[s].segs = out
        }
        streams.removeAll { $0.segs.isEmpty }
    }

    // MARK: 书

    /// 把书架上的一本摊开放到纸上
    @discardableResult
    func addBook(_ c: BookCard, page: Int = 0, at i: Int = 0, universe: Universe) -> Int? {
        guard c.pages.indices.contains(page), let l = Shelf.leaf(c.id, page) else { return nil }
        defer { nextSeg += 1 }
        var s = Stream(id: nextSeg, title: c.name, x: l.x, y: l.y, segs: [], universe: universe)
        s.book = c.id; s.page = page; s.pages = c.pages.count
        if c.things ?? 0 > 0 { s.bag = Things.Bag(Shelf.things(c.id), Shelf.home(c.id).appendingPathComponent("图"), cover: c.cover) }
        nextSeg += 1
        s.segs = l.segs.map { makeSeg($0.ink, $0.text, cont: $0.cont) }
        streams.insert(s, at: min(max(0, i), streams.count))
        return s.id
    }

    /// 眼前这一页写成能存的样子
    func leaf(_ s: Int, x: Double, y: Double, pending: (seg: Int, text: String)? = nil) -> Leaf {
        Leaf(segs: streams[s].segs.map { SavedSeg(ink: $0.ink, text: pending?.seg == $0.id ? pending!.text : $0.text, cont: $0.cont) }, x: x, y: y)
    }

    /// 翻到第 n 页。眼前这一页要先存好
    func turn(_ s: Int, to n: Int) -> Leaf? {
        guard let id = streams[s].book, let l = Shelf.leaf(id, n) else { return nil }
        streams[s].page = n
        streams[s].segs = l.segs.map { makeSeg($0.ink, $0.text, cont: $0.cont) }
        return l
    }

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
    }

    /// 在一段后面插进一段（AI 的白话、解释）
    func insert(_ ink: Ink, _ text: String, after seg: Int) -> Int? {
        guard let (s, g) = find(seg) else { return nil }
        let new = makeSeg(ink, text)
        streams[s].segs.insert(new, at: g + 1)
        return new.id
    }

    func remove(_ seg: Int) {
        guard let (s, g) = find(seg) else { return }
        streams[s].segs.remove(at: g)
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
    }

    /// 顺着纸把你写的字收成一篇
    var manuscript: String {
        streams.compactMap { st -> String? in
            var t = [(page: st.page, text: st.segs.filter { $0.ink == .mine }.map(\.text).joined(separator: "\n\n"))]
            if let b = st.book { t = (t + Shelf.manuscript(b, except: st.page)).sorted { $0.page < $1.page } }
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
        SavedPaper(streams: streams.map { st in
            // 还没决定留不留的改动，存盘时按原文存
            // 书的字存在书架上，这里只记是哪一本、第几页
            st.book != nil ? SavedStream(title: st.title, x: st.x, y: st.y, segs: [], universe: st.universe, book: st.book, page: st.page) :
            SavedStream(title: st.title, x: st.x, y: st.y, segs: st.segs.map {
                SavedSeg(ink: $0.ink, text: pending?.seg == $0.id ? pending!.text : $0.text, cont: $0.cont)
            }, universe: st.universe)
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
            addStream(title: st.title, x: old ? 0 : st.x, y: old ? 0 : st.y, segs: st.segs.map { makeSeg($0.ink, $0.text, cont: $0.cont) },
                      universe: old ? Texts.dress(st.title, st.universe) : p.version < 3 ? Texts.renew(st.title, st.universe) : st.universe ?? Universe())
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
