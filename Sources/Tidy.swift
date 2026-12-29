import Foundation

/// 一键排版：只动格式，不动字。合并被硬折断的行，去掉空行和乱空格，统一标点。全是规则，不用 AI
enum Tidy {
    struct Count: Equatable {
        var joined = 0, blanks = 0, spaces = 0, marks = 0
        var total: Int { joined + blanks + spaces + marks }
        static func + (a: Count, b: Count) -> Count { Count(joined: a.joined + b.joined, blanks: a.blanks + b.blanks, spaces: a.spaces + b.spaces, marks: a.marks + b.marks) }
        /// 说给人听：做了些什么
        var words: String {
            guard total > 0 else { return "本来就很整齐，没有要动的" }
            let l = [(joined, "接上断行 \(joined) 处"), (blanks, "去掉空行 \(blanks) 处"), (spaces, "理顺空格 \(spaces) 处"), (marks, "统一标点 \(marks) 处")]
            return l.filter { $0.0 > 0 }.map(\.1).joined(separator: "，")
        }
    }

    // MARK: 认字

    static func han(_ u: Unicode.Scalar) -> Bool {
        switch u.value { case 0x3400...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3FFFF, 0x3005, 0x3007, 0x3040...0x30FF, 0xAC00...0xD7AF: true; default: false }
    }
    /// 占两格的：汉字、假名、谚文和它们的标点
    static func wide(_ u: Unicode.Scalar) -> Bool {
        if han(u) { return true }
        switch u.value { case 0x3000...0x303F, 0xFF00...0xFF60, 0x2014, 0x2018...0x201D, 0x2026, 0x2500: return true; default: return false }
    }
    static func han(_ c: Character) -> Bool { c.unicodeScalars.first.map(han) ?? false }
    static func wide(_ c: Character) -> Bool { c.unicodeScalars.first.map(wide) ?? false }
    static func width(_ s: some StringProtocol) -> Int { s.unicodeScalars.reduce(0) { $0 + (wide($1) ? 2 : 1) } }
    static func blank(_ s: String) -> Bool { s.allSatisfy(\.isWhitespace) }
    static func trim(_ s: some StringProtocol) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    private static let ends: Set<Character> = ["。", "！", "？", "…", ".", "!", "?", "”", "」", "』", "’", "\"", "）", ")", "：", ":", "；", ";"]
    private static let pauses: Set<Character> = ["，", "、", ",", "—"]

    // MARK: 断行

    /// 一整本书的脾气：折成多宽的行，段落靠缩进还是靠空行分开。整本一起看才看得准
    struct Shape: Equatable, Codable {
        var least = 0, most = 0, byIndent = false, byGap = false
        var wrapped: Bool { most > 0 }

        init(_ lines: [String]) {
            var ls: [(text: String, w: Int)] = [], indents = 0, gaps = 0, gap = false
            for l in lines {
                if blank(l) { gap = !ls.isEmpty; continue }
                let t = trim(l), lead = width(l.prefix { $0.isWhitespace })
                if lead >= 2 { indents += 1 }
                if gap { gaps += 1; gap = false }
                ls.append((t, lead + width(t)))
            }
            let n = Double(max(1, ls.count)), i = Double(indents) / n, g = Double(gaps) / n
            byIndent = i > 0.02 && i < 0.75; byGap = g > 0.01 && g < 0.75
            if let w = Tidy.wrapped(ls) { (least, most) = w }
        }
    }

    /// 每一行是不是新一段的开头；不是的，是被折断的，该接回上一行
    static func starts(_ lines: [String], _ shape: Shape) -> [Bool] {
        var before: (w: Int, open: Bool)?, gap = false
        return lines.map { l in
            if blank(l) { if before != nil { gap = true }; return true }
            let t = trim(l), lead = width(l.prefix { $0.isWhitespace }), w = lead + width(t)
            let alone = heading(t) != nil || t.contains("\n") || Things.look(t) != nil || Things.only(t)                     // 自己带着换行的一段是诗，或者本来就分好的
            defer { before = (w, !alone); gap = false }
            guard shape.wrapped, let b = before, b.open, b.w >= shape.least, b.w <= shape.most, !alone, !(lead >= 2 && shape.byIndent), !(gap && shape.byGap) else { return true }
            return false
        }
    }

    /// 一行行的字 → 一段段的字。空行是空字符串。诗的两节之间留一个空行，写成下一段开头的换行
    static func paragraphs(_ lines: [String], _ shape: Shape? = nil, _ n: inout Count) -> [String] {
        let shape = shape ?? Shape(lines), first = starts(lines, shape), full = lines.filter { !blank($0) }
        let gaps = zip(lines, lines.dropFirst()).filter { blank($0) && !blank($1) }.count
        let verse = full.count >= 4 && gaps * 10 < full.count * 6 && full.allSatisfy { width(trim($0)) <= 40 && Things.look($0) == nil && !Things.only($0) }
        var out: [String] = [], gap = 0
        for (l, start) in zip(lines, first) {
            if blank(l) { gap += 1; continue }
            if start || out.isEmpty {
                let keep = verse && gap > 0 && !out.isEmpty
                n.blanks += gap - (keep ? 1 : 0)
                out.append((keep ? "\n" : "") + trim(l))
            } else { out[out.count - 1] = join(out[out.count - 1], trim(l)); n.joined += 1; n.blanks += gap }
            gap = 0
        }
        n.blanks += gap
        return out.flatMap { t -> [String] in
            let lead = t.hasPrefix("\n") ? "\n" : ""
            let look = Things.look(t).map(String.init) ?? ""                    // 引文分成几段，每一段都还是引文
            return split(String(t.dropFirst(lead.count))).map { $0.hasPrefix(look) ? $0 : look + $0 }.map { clean($0, &n) }.filter { !$0.isEmpty }.enumerated().map { $0 == 0 ? lead + $1 : $1 }
        }
    }

    /// 是不是被折成一样宽的行。是的话，多宽算满行
    fileprivate static func wrapped(_ ls: [(text: String, w: Int)]) -> (least: Int, most: Int)? {
        let ls = ls.filter { !$0.text.contains("\n") }
        guard ls.count >= 3 else { return nil }
        let cjk = ls.prefix(400).reduce(0) { $0 + $1.text.unicodeScalars.filter(han).count } * 3 > ls.prefix(400).reduce(0) { $0 + $1.text.unicodeScalars.count }
        var hist: [Int: Int] = [:]
        for l in ls { hist[l.w, default: 0] += 1 }
        let slack = cjk ? 4 : 14, low = cjk ? 26 : 40, high = 130
        // 满行的宽度：这附近的行最多，再宽的几乎没有
        var best = (w: 0, n: 0)
        for w in hist.keys where w >= low && w <= high {
            let c = (w - slack...w).reduce(0) { $0 + (hist[$1] ?? 0) }
            if c > best.n || c == best.n && w > best.w { best = (w, c) }
        }
        let over = hist.reduce(0) { $0 + ($1.key > best.w + 2 ? $1.value : 0) }
        guard best.n >= 2, Double(best.n) >= Double(ls.count) * 0.3, Double(over) <= Double(ls.count) * 0.04 else { return nil }
        let full = ls.filter { $0.w >= best.w - slack && $0.w <= best.w + 2 }
        // 每行都停在标点上，那是诗
        let stops = full.filter { ends.contains($0.text.last!) || pauses.contains($0.text.last!) }.count
        guard Double(stops) < Double(full.count) * 0.8 else { return nil }
        return (best.w - slack, best.w + 2)
    }

    private static func join(_ a: String, _ b: String) -> String {
        guard let x = a.unicodeScalars.last(where: { !Things.special($0) }), let y = b.unicodeScalars.first(where: { !Things.special($0) }) else { return a + b }
        if wide(x) || wide(y) { return a + b }
        if x == "-", y.properties.isLowercase, a.dropLast().last?.isLetter == true { return a.dropLast() + b }      // 洋文词被连字符拆开了
        return a + " " + b
    }

    /// 一段里带着换行：短句是诗，留着；长的其实是好几段
    private static func split(_ s: String) -> [String] {
        guard s.contains("\n") else { return [s] }
        let ls = s.split(whereSeparator: \.isNewline).map { trim($0) }.filter { !$0.isEmpty }
        return ls.allSatisfy { width($0) <= 44 } ? [ls.joined(separator: "\n")] : ls
    }

    // MARK: 一段之内

    /// 空格和标点。字母、数字、汉字一个不多一个不少
    static func clean(_ s: String, _ n: inout Count) -> String {
        if s.contains("\n") { return s.split(whereSeparator: \.isNewline).map { l in clean(String(l), &n) }.filter { !$0.isEmpty }.joined(separator: "\n") }
        return marks(spaces(s, &n), &n)
    }

    private static func spaces(_ s: String, _ n: inout Count) -> String {
        let c = Array(trim(s.replacingOccurrences(of: "\u{FEFF}", with: "").replacingOccurrences(of: "\u{200B}", with: "")))
        guard c.contains(where: \.isWhitespace) else { return String(c) }
        // 扫描来的书常常每个字后面一个空格：多到这个份上就全去掉，不然当作有意隔开的
        var hans = 0, gaps = 0
        for i in c.indices { if han(c[i]) { hans += 1 }; if i > 0, i < c.count - 1, c[i].isWhitespace, !c[i - 1].isWhitespace { let j = c[i...].firstIndex { !$0.isWhitespace } ?? i; if han(c[i - 1]), han(c[j]) { gaps += 1 } } }
        let loose = hans >= 6 && Double(gaps) > Double(hans) * 0.3
        var out: [Character] = [], i = 0
        while i < c.count {
            guard c[i].isWhitespace else { out.append(c[i]); i += 1; continue }
            let j = c[i...].firstIndex { !$0.isWhitespace } ?? c.count
            guard j < c.count, let a = out.last else { i = j; continue }
            let b = c[j], drop = loose && han(a) && han(b) || wide(a) && !han(a) && a != "—" && a != "…" || wide(b) && !han(b) && b != "—" && b != "…"
            let keep: Character = c[i..<j].contains("　") ? "　" : " "
            if !drop { out.append(keep) }
            if drop || j - i > 1 || c[i] != keep { n.spaces += 1 }
            i = j
        }
        return String(out)
    }

    private static func marks(_ s: String, _ n: inout Count) -> String {
        let c = Array(s), letters = c.filter { $0.isLetter || $0.isNumber }.count, hans = c.filter { han($0) }.count
        guard hans * 6 >= letters, hans > 0 else { return s }                // 整段洋文不动
        let pair = c.filter { $0 == "\"" }.count % 2 == 0
        var out: [Character] = [], opened = false, i = 0
        out.reserveCapacity(c.count)
        // 成对的半角括号，里面有汉字才换
        var full = Set<Int>(), stack: [Int] = []
        for (k, x) in c.enumerated() {
            if x == "(" { stack.append(k) } else if x == ")", let a = stack.popLast() {
                if c[a...k].contains(where: { han($0) }) { full.insert(a); full.insert(k) }
            }
        }
        func put(_ x: Character, _ from: Int, _ to: Int) { if c[from..<to].elementsEqual([x]) == false { n.marks += 1 }; out.append(x) }
        while i < c.count {
            let x = c[i], q = i + 1 < c.count ? c[i + 1] : nil, p = out.last { !Things.special($0) }        // 夹在中间的注释记号不算
            func run(_ set: Set<Character>) -> Int { var j = i; while j < c.count, set.contains(c[j]) { j += 1 }; return j }
            let near = p.map { wide($0) } ?? false
            switch x {
            case "…", ".", "。", "·", "・":
                let j = run([x]), many = j - i
                let after = j < c.count ? c[j] : nil
                if x == "…" || many >= 3, near || after.map({ wide($0) }) ?? true {
                    if !(x == "…" && many == 2) { n.marks += 1 }
                    out += ["…", "…"]; i = j; continue
                }
                if x == ".", many == 1, p.map({ han($0) || "）」』”》".contains($0) }) ?? false, q == nil || wide(q!) || q!.isWhitespace || q == "\"" { put("。", i, j); i = j; continue }
                out += c[i..<j]; i = j; continue
            case "-", "－", "─", "—":
                let j = run(["-", "－", "─", "—"])
                if j - i >= 2, near || j < c.count && wide(c[j]) {
                    if String(c[i..<j]) != "——" { n.marks += 1 }
                    out += ["—", "—"]; i = j; continue
                }
            case ",": if near { put("，", i, i + 1); i += 1; continue }
            case ";": if near { put("；", i, i + 1); i += 1; continue }
            case "!": if near { put("！", i, i + 1); i += 1; continue }
            case "?": if near { put("？", i, i + 1); i += 1; continue }
            case ":": if near { put("：", i, i + 1); i += 1; continue }
            case "(": if full.contains(i) { put("（", i, i + 1); i += 1; continue }
            case ")": if full.contains(i) { put("）", i, i + 1); i += 1; continue }
            case "\"": if pair { put(opened ? "”" : "“", i, i + 1); opened.toggle(); i += 1; continue }
            default: break
            }
            // 半角标点换成了全角，后面那个空格就多余了
            if x == " ", let p, !han(p), "，；！？：。）”".contains(p) { i += 1; continue }
            out.append(x); i += 1
        }
        return String(out)
    }

    // MARK: 章节

    private static let digits: [Character: Int] = ["零": 0, "〇": 0, "○": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9, "壹": 1, "贰": 2, "叁": 3, "肆": 4, "伍": 5, "陆": 6, "柒": 7, "捌": 8, "玖": 9]
    private static let units: [Character: Int] = ["十": 10, "百": 100, "千": 1000, "拾": 10, "佰": 100, "仟": 1000, "廿": 20, "卅": 30]

    /// 开头的数目，和它占几个字
    static func number(_ c: ArraySlice<Character>) -> (value: Int, count: Int)? {
        let ascii = c.prefix { $0.wholeNumberValue != nil && digits[$0] == nil && units[$0] == nil }
        if !ascii.isEmpty { return ascii.count > 5 ? nil : (ascii.reduce(0) { $0 * 10 + ($1.wholeNumberValue ?? 0) }, ascii.count) }
        let zh = c.prefix { digits[$0] != nil || units[$0] != nil }
        guard !zh.isEmpty, zh.count <= 9 else { return nil }
        if !zh.contains(where: { units[$0] != nil }) { return (zh.reduce(0) { $0 * 10 + digits[$1]! }, zh.count) }
        var sum = 0, one = -1
        for x in zh {
            if let d = digits[x] { one = d } else if let u = units[x] { sum += (u == 20 || u == 30 ? u : max(1, one < 0 ? 1 : one) * u); one = -1 }
        }
        return (sum + max(0, one), zh.count)
    }

    private static let specials = ["序章", "序言", "序幕", "自序", "代序", "总序", "前言", "引言", "引子", "楔子", "尾声", "后记", "附录", "番外", "结语", "终章", "跋", "序"]

    /// 这一行是不是标题：1 是卷、部，2 是章、回。不是就是 nil
    static func heading(_ line: String) -> Int? {
        guard line.utf8.count <= 200 else { return nil }
        let line = Things.bare(line)
        var c = Array(trim(line))[...]
        guard c.count >= 1, c.count <= 40, !c.contains(where: \.isNewline) else { return nil }
        if c.starts(with: "正文") { c = c.dropFirst(2).drop { $0.isWhitespace } }
        guard let first = c.first, let last = c.last, !"，。、；,;：:".contains(last) || "：:".contains(last) else { return nil }
        func sep(_ x: Character?) -> Bool { x == nil || x!.isWhitespace || "：:、.．·—-（(《「【".contains(x!) }
        if first == "第" {
            let r = c.dropFirst().drop { $0 == " " }
            guard let n = number(r) else { return nil }
            let u = r.dropFirst(n.count).drop { $0 == " " }
            guard let unit = u.first, let level = ["卷": 1, "部": 1, "篇": 1, "集": 1, "编": 1, "册": 1, "章": 2, "回": 2, "节": 2, "節": 2, "折": 2, "幕": 2, "话": 2, "讲": 2][unit] else { return nil }
            var rest = u.dropFirst()
            if unit == "部", rest.first == "分" { rest = rest.dropFirst() }
            if sep(rest.first) { return level }
            // 「第一章山雨欲来」也算；「第一章里写的是」「第三节课」不算
            guard let next = rest.first, !"的里中是在有和与及就也都讲写说合课团目结尾开末最后，。、；！？".contains(next), rest.count <= 24, !"！？!?”」…".contains(last) else { return nil }
            return "章回".contains(unit) ? level : nil
        }
        if first == "卷", let n = number(c.dropFirst()) { return sep(c.dropFirst(1 + n.count).first) || c.count <= 1 + n.count ? 1 : nil }
        if first == "卷", c.count >= 2, "上中下首末终".contains(c[c.startIndex + 1]) { return sep(c.dropFirst(2).first) ? 1 : nil }
        for s in specials where c.starts(with: s) {
            let rest = c.dropFirst(s.count)
            if c.count <= 24, sep(rest.first) || number(rest).map({ rest.count == $0.count }) ?? false { return 2 }
        }
        let low = String(c).lowercased()
        for (w, l) in [("chapter ", 2), ("part ", 1), ("book ", 1)] where low.hasPrefix(w) {
            let word = low.dropFirst(w.count).prefix { $0.isLetter || $0.isNumber }
            let good = word.allSatisfy(\.isNumber) || word.allSatisfy { "ivxlc".contains($0) } || ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"].contains(String(word))
            if !word.isEmpty, good { return l }
        }
        return nil
    }

    /// 一本没有分好章的书，按标题行分开
    static func chapters(_ lines: [String]) -> [Chapter] {
        var heads: [Int: Int] = [:]          // 第几行 → 几级
        for (i, l) in lines.enumerated() { if let h = heading(l) { heads[i] = h } }
        if heads.values.filter({ $0 == 2 }).count < 2, heads.count < 2 { heads = listed(lines) }
        // 书前面的目录：一串标题紧挨着，后面又各出现一次。那一串是正文，不是标题
        func key(_ i: Int) -> String { String(lines[i].filter { !$0.isWhitespace }) }
        var later: [String: Int] = [:]
        for i in heads.keys { later[key(i)] = max(later[key(i)] ?? 0, i) }
        var run: [Int] = []
        func close() { let twice = run.filter { later[key($0)]! > $0 }; if twice.count >= 2 { for i in twice { heads[i] = nil } }; run = [] }
        for i in lines.indices where !blank(lines[i]) { if heads[i] != nil { run.append(i) } else { close() } }
        close()

        var out: [Chapter] = [], part: String?, cur = Chapter(title: "")
        // 只有一行字、底下没有正文的「卷一」，并进后面每一章的 part 里
        func push() { if !cur.lines.allSatisfy(blank) { out.append(cur) } }
        for (i, l) in lines.enumerated() {
            guard let h = heads[i] else { cur.lines.append(l); continue }
            push()
            var n = Count()
            let t = clean(Things.bare(l), &n), keep = String(l.filter { Things.index($0) != nil })          // 题目上带着的注释放到正文头上
            if h == 1 { part = t; cur = Chapter(title: t) } else { cur = Chapter(title: t, part: part) }
            if !keep.isEmpty { cur.lines.append(keep) }
        }
        push()
        return out
    }

    /// 没有「第几章」，但是有一、二、三或者 1. 2. 3.，一个接一个地数下去
    private static func listed(_ lines: [String]) -> [Int: Int] {
        var hits: [Int: Int] = [:], next = 1
        for (i, l) in lines.enumerated() {
            let c = Array(trim(l))
            guard c.count <= 24, !c.isEmpty, let n = number(c[...]), n.value == next else { continue }
            let rest = c.dropFirst(n.count)
            guard rest.isEmpty || "、.．　 ".contains(rest.first!), !"，。；！？,;".contains(c.last!) || rest.count <= 1 else { continue }
            hits[i] = 2; next += 1
        }
        return hits.count >= 3 ? hits : [:]
    }
}

/// 一章：题目、属于哪一卷、一行行原样的字
struct Chapter: Equatable, Codable {
    var title: String
    var part: String? = nil
    var lines: [String] = []
    /// 纸书的页码从这一章的第几个字开始
    var folios: [Folio.Mark] = []
}
