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

    /// 两个版本的同一章：按长短把段落对齐。一段可以对两段，漏译的空着。返回原文第几段对着哪些译文
    static func pair(_ a: [String], _ b: [String]) -> [Int: String] {
        let ia = a.indices.filter { tongue(a[$0]) != .none }, ib = b.indices.filter { tongue(b[$0]) != .none }, n = ia.count, m = ib.count
        guard n > 0, m > 0, n * m <= 4_000_000 else { return [:] }
        let la = ia.map { length(a[$0]) }, lb = ib.map { length(b[$0]) }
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
        var out: [Int: String] = [:], i = n, j = m
        while i > 0 || j > 0 {
            let k = Int(from[i * w + j]); guard k >= 0 else { break }
            let v = moves[k]; i -= v.0; j -= v.1
            guard v.0 > 0, v.1 > 0 else { continue }
            out[ia[i + v.0 - 1]] = ib[j..<(j + v.1)].map { b[$0] }.joined(separator: "\n")      // 几段合译的，译文跟在最后一段下面
        }
        return out
    }
}
