import Foundation

/// 页码：把书按纸书的样子折成一页页，全书连着编号。只数书上的字，换字体、换字号、横排竖排，同一句话都在同一页
enum Folio {
    /// 纸书上标着的一页从哪里开始：第几个字（空白、图和记号不算），页码写的什么
    struct Mark: Codable, Equatable { var at: Int, label: String }

    /// 常见的三十二开，段落空着的地方算在内，一页五百来个汉字；英文一页三百来个词
    static func pace(_ sample: some Sequence<Character>) -> Int {
        var han = 0, other = 0
        for c in sample.prefix(4000) { if Latin.hanzi(c) { han += 1 } else if c.isLetter { other += 1 } }
        return other > han * 4 ? 1500 : 500
    }
    /// 数得进去的字
    static func weigh(_ c: some Sequence<Character>) -> Int { c.reduce(0) { $0 + ($1.isWhitespace || Things.special($1) ? 0 : 1) } }

    /// 第 n 段（章）里第 at 个字在第几页。书自己带着纸书页码的，照它的；头一个页码以前没有
    static func label(_ pages: [BookCard.Page], _ n: Int, _ at: Int, pace: Int) -> String? {
        guard pages.indices.contains(n) else { return nil }
        if pages.contains(where: { $0.folios?.isEmpty == false }) {
            for k in stride(from: n, through: 0, by: -1) { if let m = pages[k].folios?.last(where: { k < n || $0.at <= at }) { return m.label } }
            return nil
        }
        var before = 0
        for p in pages[..<n] { before += p.count }
        let last = max(0, pages[n].count - 1), here = max(0, min(at, last))
        return String((before + here) / pace + 1)
    }

    /// 汉字数字：一百二十三
    static func chinese(_ n: Int) -> String {
        guard n > 0, n < 10000 else { return n == 0 ? "〇" : String(n) }
        let d = Array("〇一二三四五六七八九"), u = ["", "十", "百", "千"], s = String(n).compactMap(\.wholeNumberValue); var out = "", gap = false
        for (i, v) in s.enumerated() {
            if v == 0 { gap = true; continue }
            if gap, !out.isEmpty { out += "〇" }; gap = false
            out += (v == 1 && s.count == 2 && i == 0 ? "" : String(d[v])) + u[s.count - 1 - i]
        }
        return out
    }

    /// 一章的页码分到切开的几段里。cut：每一段有几个字
    static func share(_ marks: [Mark], _ cut: [Int]) -> [[Mark]] {
        var out: [[Mark]] = [], from = 0
        for (i, n) in cut.enumerated() { out.append(marks.filter { $0.at >= from && ($0.at < from + n || i == cut.count - 1) }.map { Mark(at: $0.at - from, label: $0.label) }); from += n }
        return out
    }
}
