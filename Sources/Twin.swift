import Foundation

/// 中英对照：译文不进原文，另外存着，一段对一段。
/// 三个来路：书本来就是一段中文一段英文；同一本书的两个版本配起来；手机自带的翻译
enum Twin {
    enum Tongue { case zh, en, none }

    /// 这一段主要是哪种文字。没有几个字的（页码、星号）不算
    static func tongue(_ s: String) -> Tongue {
        var han = 0, abc = 0
        for u in s.unicodeScalars {
            if u.value >= 0x3400, u.value < 0xA000 { han += 1 } else if u.properties.isAlphabetic, u.value < 0x250 { abc += 1 }
        }
        if han == 0, abc < 2 { return .none }
        return han * 4 >= abc ? .zh : .en                             // 一个汉字大约抵四个字母
    }

    /// 有多长：换算成汉字的个数，两种文字才好比
    static func length(_ s: String) -> Double {
        var n = 0.0
        for u in s.unicodeScalars { if u.value >= 0x3400, u.value < 0xA000 { n += 1 } else if u.properties.isAlphabetic, u.value < 0x250 { n += 0.29 } }
        return n
    }

    /// 书本来就是对照的：一段一段交替着来。拆成原文和译文，原文是先出现的那一种。不像对照的返回空，一个字不动
    static func unzip(_ lines: [String]) -> (text: [String], twin: [Int: String])? {
        let kinds = lines.map(tongue), real = kinds.filter { $0 != .none }
        guard real.count >= 6, let first = real.first else { return nil }
        // 换了几次文字：真的对照几乎段段都换
        var turns = 0, last = first
        for k in real.dropFirst() where k != last { turns += 1; last = k }
        let mine = real.filter { $0 == first }.count, other = real.count - mine
        guard Double(turns) >= Double(real.count - 1) * 0.7, Double(min(mine, other)) >= Double(max(mine, other)) * 0.7 else { return nil }
        var text: [String] = [], twin: [Int: String] = [:]
        for (l, k) in zip(lines, kinds) {
            if k == .none || k == first { text.append(l) }
            else if let at = text.lastIndex(where: { tongue($0) == first }) { twin[at] = twin[at].map { $0 + "\n" + l } ?? l }
        }
        // 一段原文、一段译文，长短也该对得上
        let fit = twin.filter { let a = length(text[$0.key]), b = length($0.value); return a > 0 && b / a > 0.3 && b / a < 3.4 }.count
        return Double(fit) >= Double(twin.count) * 0.75 ? (text, twin) : nil
    }

    /// 两串东西按长短对齐：第几到第几对着第几到第几。漏掉的那一头是空的。太长的不对
    static func align(_ la: [Double], _ lb: [Double]) -> [(a: Range<Int>, b: Range<Int>)]? {
        let n = la.count, m = lb.count
        guard n > 0, m > 0, n * m <= 4_000_000 else { return nil }
        // 整章的长短比：有的译本啰嗦，有的简省
        let rate = max(0.3, min(3.4, lb.reduce(0, +) / max(1, la.reduce(0, +))))
        func cost(_ x: Double, _ y: Double) -> Double { let e = x * rate; return abs(e - y) / (e + y + 4).squareRoot() }
        // 走法：一对一、一对二、二对一、一对三、三对一，和谁也不对
        let moves: [(Int, Int, Double)] = [(1, 1, 0), (1, 2, 1.1), (2, 1, 1.1), (1, 3, 2.2), (3, 1, 2.2), (1, 0, 3.4), (0, 1, 3.4)]
        let w = m + 1
        var best = [Double](repeating: .infinity, count: (n + 1) * w), from = [Int8](repeating: -1, count: (n + 1) * w)
        best[0] = 0
        for i in 0...n {
            for j in 0...m where best[i * w + j].isFinite {
                for (k, v) in moves.enumerated() where i + v.0 <= n && j + v.1 <= m {
                    let x = la[i..<(i + v.0)].reduce(0, +), y = lb[j..<(j + v.1)].reduce(0, +)
                    let c = best[i * w + j] + v.2 + (v.0 == 0 || v.1 == 0 ? (x + y).squareRoot() * 0.3 : cost(x, y)), t = (i + v.0) * w + j + v.1
                    if c < best[t] { best[t] = c; from[t] = Int8(k) }
                }
            }
        }
        var out: [(a: Range<Int>, b: Range<Int>)] = [], i = n, j = m
        while i > 0 || j > 0 {
            let k = Int(from[i * w + j]); guard k >= 0 else { return nil }
            let v = moves[k]; i -= v.0; j -= v.1
            out.append((i..<i + v.0, j..<j + v.1))
        }
        return out.reversed()
    }

    /// 两个版本的同一章：按长短把段落对齐。一段可以对两段，漏译的空着。返回原文第几段对着哪些译文
    static func pair(_ a: [String], _ b: [String]) -> [Int: String] {
        let ia = a.indices.filter { tongue(a[$0]) != .none }, ib = b.indices.filter { tongue(b[$0]) != .none }
        var out: [Int: String] = [:]
        for g in align(ia.map { length(a[$0]) }, ib.map { length(b[$0]) }) ?? [] where !g.a.isEmpty && !g.b.isEmpty {
            out[ia[g.a.upperBound - 1]] = g.b.map { b[ib[$0]] }.joined(separator: "\n")            // 几段合译的，译文跟在最后一段下面
        }
        return out
    }

    // MARK: 挂到书页上

    /// 一段原文和它的译文，没有译文的也要列着：靠它们一段段往下数
    struct Line { var text: String; var twin: String? }

    /// 译文认的是原文那一段最后的二十来个字。排版会动空格和标点，所以只比字；找不着的那一段就不挂，不会挂错地方
    static func hang(_ lines: [Line], on pages: [[SavedSeg]]) -> [[SavedGloss]] {
        func letter(_ c: Character) -> Bool { (c.isLetter || c.isNumber) && !Things.special(c) }
        var all: [Character] = [], spot: [(page: Int, at: Int)] = [], raw: [[Character]] = []
        for (n, segs) in pages.enumerated() {
            var r: [Character] = []
            for s in segs { for c in s.text { if s.ink == .print || s.ink == .title, letter(c) { all.append(c); spot.append((n, r.count)) }; r.append(c) } }
            raw.append(r)
        }
        var out = [[SavedGloss]](repeating: [], count: pages.count), p = 0
        for l in lines {
            let own = l.text.filter(letter), key = Array(own.suffix(24)), k = key.count
            guard k > 0 else { continue }
            func at(_ end: Int) -> Bool { end >= k && end <= all.count && all[end - k..<end].elementsEqual(key) }
            let want = p + own.count
            guard let end = at(want) ? want : (p + k..<max(p + k, min(all.count, want + 4000) + 1)).first(where: at) else { continue }
            p = end
            guard let w = l.twin.map({ Tidy.trim(Things.bare($0)) }), !w.isEmpty else { continue }
            let z = spot[end - 1]
            var a = z.at
            for i in stride(from: end - 1, through: end - k, by: -1) where spot[i].page == z.page { a = spot[i].at }
            out[z.page].append(SavedGloss(quote: String(raw[z.page][a...z.at]), at: a, of: raw[z.page].count, text: w))
        }
        return out
    }

    /// 一页上原文的一段段：从中间断开的接回来，自己写的、AI 写的不算
    static func paragraphs(_ segs: [SavedSeg]) -> [String] {
        var out: [String] = []
        for s in segs where s.ink == .print { if s.cont, let l = out.last { out[out.count - 1] = l + s.text } else { out.append(s.text) } }
        return out
    }

    /// 主要是哪种文字
    static func tongue(of lines: some Sequence<String>) -> Tongue {
        var zh = 0.0, en = 0.0
        for l in lines { switch tongue(l) { case .zh: zh += length(l); case .en: en += length(l); case .none: break } }
        return zh + en == 0 ? .none : zh >= en ? .zh : .en
    }

    /// 整本是不是一段中文一段英文
    static func woven(_ d: Draft) -> Bool {
        let real = d.chapters.filter { $0.lines.lazy.filter { tongue($0) != .none }.count >= 6 }
        return !real.isEmpty && real.filter { unzip($0.lines) != nil }.count * 5 >= real.count * 3
    }
}

/// 摊开着的一段译文：说的是哪几个字，和它自己的字
struct Echo { var ids: [UInt32]; var seg: Seg }
