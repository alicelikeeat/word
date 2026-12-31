import Foundation

/// 英文字体：每种中文字体配一种，也可以自己指定一种。都只留了拉丁字母，十一款一共不到一兆
struct Latin: Hashable, Identifiable {
    let id: String, name: String, ps: String
    /// 中文字面占字号九成一时，英文字号该是中文的多少倍，看起来才一样大
    let k: Double
    /// 整段都是英文时也好读
    var plain = false
    /// 只有大写的样子，正文换另一款
    var body: String?
    /// 笔画太细，站在毛笔字旁边要描粗字号的几分之几
    var bold = 0.0

    static let all = [
        Latin(id: "garamond", name: "加拉蒙", ps: "EBGaramond-Medium", k: 1.10, plain: true),
        Latin(id: "garamond-italic", name: "加拉蒙斜体", ps: "EBGaramond-MediumItalic", k: 1.14),
        Latin(id: "fell", name: "十七世纪铅字", ps: "IM_FELL_English_Roman", k: 1.09, plain: true),
        Latin(id: "italianno", name: "斜笔手写", ps: "Italianno-Regular", k: 1.60, bold: 0.011),
        Latin(id: "pinyon", name: "英国圆体", ps: "PinyonScript-Regular", k: 1.36, bold: 0.009),
        Latin(id: "caveat", name: "随手写", ps: "Caveat-Medium", k: 1.35),
        Latin(id: "uncial", name: "抄经体", ps: "UncialAntiqua-Regular", k: 0.79),
        Latin(id: "cinzel", name: "罗马碑刻", ps: "Cinzel-Medium", k: 0.91, body: "garamond-italic"),
        Latin(id: "fraktur", name: "哥特体", ps: "UnifrakturMaguntia", k: 1.08),
        Latin(id: "sans", name: "干净黑体", ps: "WordEnglishSans-Regular", k: 1.04, plain: true),
        Latin(id: "courier", name: "打字机", ps: "CourierPrime-Regular", k: 0.92, plain: true)
    ]
    static func find(_ id: String?) -> Latin? { id.flatMap { i in all.first { $0.id == i } } }

    /// 每种中文字体默认配哪一种。没写的用它自己带的字母
    static let pairs = ["song": "garamond", "fang": "garamond", "kaiti": "garamond", "kai": "fell", "duobao": "fell", "qiu": "fell", "lingfei": "cinzel", "xuan": "uncial", "mashan": "garamond-italic", "chun": "garamond-italic", "xia": "italianno",
                        "youran": "caveat", "dongpo": "italianno", "lanting": "garamond-italic", "sanjia": "garamond-italic", "zhimang": "italianno", "longcang": "caveat", "liujian": "pinyon", "zhiyong": "italianno", "xiaowei": "courier", "kuaile": "caveat", "marker": "sans"]

    /// 这一段用哪一种。自己指定过就照指定的；整段英文的正文要读得下去，花体换成加拉蒙
    static func pick(_ own: String?, face: String, title: Bool, english: Bool) -> Latin? {
        guard let l = find(own) ?? find(pairs[face]) else { return nil }
        if title { return l }
        let b = find(l.body) ?? l
        return english && !b.plain && own == nil ? find("garamond") : b
    }

    private static func letter(_ c: Character) -> Bool {
        guard let u = c.unicodeScalars.first?.value else { return false }
        return (0x30...0x39).contains(u) || (0x41...0x5A).contains(u) || (0x61...0x7A).contains(u) || (0xC0...0x24F).contains(u) && u != 0xD7 && u != 0xF7 || (0x1E80...0x1EF9).contains(u)
    }
    /// 夹在英文里才算英文的：空格、半角标点、弯引号、破折号
    private static func joint(_ c: Character) -> Bool {
        guard let u = c.unicodeScalars.first?.value else { return false }
        return (0x20...0x7E).contains(u) || u == 0xA0 || (0x2010...0x201F).contains(u) || u == 0x2026
    }
    static func hanzi(_ c: Character) -> Bool { (c.unicodeScalars.first?.value ?? 0) >= 0x2E80 }
    /// 整段没有一个汉字，又真有字母
    static func english(_ t: [Character]) -> Bool { t.contains { letter($0) && !$0.isNumber } && !t.contains(where: hanzi) }

    /// 哪几截是英文。整段都是英文时，头尾的引号也算；中文里的引号、破折号仍然归中文
    static func runs(_ t: [Character]) -> [Range<Int>] {
        var out: [Range<Int>] = [], i = 0; let whole = !t.contains(where: hanzi)
        while i < t.count {
            guard letter(t[i]) || whole && joint(t[i]) else { i += 1; continue }
            var a = i, b = i, j = i
            while j < t.count, letter(t[j]) || joint(t[j]) { if letter(t[j]) || whole { b = j }; j += 1 }
            guard whole || t[a...b].contains(where: letter) else { i = j; continue }
            // 紧挨着的半角括号、引号、句点跟着走
            if !whole {
                while a > (out.last?.upperBound ?? 0), "([\"'$#&@".contains(t[a - 1]) { a -= 1 }
                while b + 1 < t.count, ")]\"'.,;:!?%".contains(t[b + 1]) { b += 1 }
            }
            out.append(a..<(b + 1)); i = max(j, b + 1)
        }
        return out
    }
}
