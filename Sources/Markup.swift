import Foundation

/// 读网页和各种 XML：EPUB 的每一章、Word 和 ODT 的正文、存下来的网页，都走这里。
/// 宽着读：标签没关、属性没引号都不要紧，要的是里面的字
enum Markup {
    enum Event { case open(String, [String: String]), close(String), text(String) }

    /// 从头到尾念一遍。标签名去掉前缀、变成小写
    static func scan(_ s: [UInt8], _ on: (Event) -> Void) {
        let n = s.count
        var i = 0, raw: String?          // 正在脚本或样式表里，只等它关上
        func at(_ k: Int, _ t: StaticString) -> Bool {
            guard k + t.utf8CodeUnitCount <= n else { return false }
            for j in 0..<t.utf8CodeUnitCount where s[k + j] | 0x20 != t.utf8Start[j] | 0x20 { return false }
            return true
        }
        func find(_ k: Int, _ t: StaticString) -> Int { var k = k; while k < n { if at(k, t) { return k }; k += 1 }; return n }
        while i < n {
            if s[i] != 0x3C {
                var j = i
                while j < n, s[j] != 0x3C { j += 1 }
                if raw == nil { on(.text(unescape(s[i..<j]))) }
                i = j; continue
            }
            if at(i, "<!--") { i = min(n, find(i + 4, "-->") + 3); continue }
            if at(i, "<![CDATA[") { let e = find(i + 9, "]]>"); on(.text(String(decoding: s[(i + 9)..<max(i + 9, e)], as: UTF8.self))); i = min(n, e + 3); continue }
            guard i + 1 < n else { break }
            let c = s[i + 1]
            if c == 0x21 || c == 0x3F { while i < n, s[i] != 0x3E { i += 1 }; i += 1; continue }
            let shut = c == 0x2F
            var j = i + (shut ? 2 : 1)
            guard j < n, letter(s[j]) else { if raw == nil { on(.text("<")) }; i += 1; continue }
            let a = j
            while j < n, !space(s[j]), s[j] != 0x3E, s[j] != 0x2F { j += 1 }
            let name = String(decoding: s[a..<j], as: UTF8.self).lowercased().split(separator: ":").last.map(String.init) ?? ""
            var attrs: [String: String] = [:], single = false
            while j < n, s[j] != 0x3E {
                if space(s[j]) { j += 1; continue }
                if s[j] == 0x2F { single = true; j += 1; continue }
                single = false
                let b = j
                while j < n, !space(s[j]), s[j] != 0x3D, s[j] != 0x3E, s[j] != 0x2F { j += 1 }
                let key = String(decoding: s[b..<j], as: UTF8.self).lowercased()
                while j < n, space(s[j]) { j += 1 }
                guard j < n, s[j] == 0x3D else { if b == j { j += 1 }; attrs[key] = ""; continue }
                j += 1
                while j < n, space(s[j]) { j += 1 }
                guard j < n else { break }
                if s[j] == 0x22 || s[j] == 0x27 {
                    let q = s[j], v = j + 1
                    j = v
                    while j < n, s[j] != q { j += 1 }
                    attrs[key] = unescape(s[v..<j]); j += 1
                } else {
                    let v = j
                    while j < n, !space(s[j]), s[j] != 0x3E { j += 1 }
                    attrs[key] = unescape(s[v..<j])
                }
            }
            i = min(n, j + 1)
            if let r = raw { if shut, name == r { raw = nil }; continue }
            if shut { on(.close(name)); continue }
            on(.open(name, attrs))
            if single { on(.close(name)) } else if name == "script" || name == "style" { raw = name }
        }
    }

    private static func space(_ c: UInt8) -> Bool { c == 0x20 || c >= 9 && c <= 13 }
    private static func letter(_ c: UInt8) -> Bool { c | 0x20 >= 0x61 && c | 0x20 <= 0x7A || c == 0x5F || c >= 0x80 }

    private static let names: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "ensp": " ", "emsp": "　", "thinsp": " ", "mdash": "—", "ndash": "–", "hellip": "…",
        "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’", "middot": "·", "bull": "•", "laquo": "«", "raquo": "»", "copy": "©", "reg": "®", "times": "×", "deg": "°", "shy": "", "zwnj": "", "zwj": "", "eacute": "é", "egrave": "è", "agrave": "à", "ccedil": "ç", "uuml": "ü", "ouml": "ö", "auml": "ä", "szlig": "ß", "sect": "§", "para": "¶", "dagger": "†", "prime": "′", "trade": "™"]

    static func unescape(_ s: ArraySlice<UInt8>) -> String {
        guard s.contains(0x26) else { return String(decoding: s, as: UTF8.self) }
        var out = [UInt8](), i = s.startIndex
        out.reserveCapacity(s.count)
        while i < s.endIndex {
            guard s[i] == 0x26, let e = s[i..<min(s.endIndex, i + 12)].firstIndex(of: 0x3B) else { out.append(s[i]); i += 1; continue }
            let n = String(decoding: s[(i + 1)..<e], as: UTF8.self)
            var r: String?
            if n.hasPrefix("#") {
                let h = n.dropFirst(), v = h.first == "x" || h.first == "X" ? UInt32(h.dropFirst(), radix: 16) : UInt32(h)
                r = v.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
            } else { r = names[n] }
            if let r { out += r.utf8; i = e + 1 } else { out.append(0x26); i += 1 }
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// 一段字，level 大于 0 就是标题
    struct Block: Equatable {
        var level = 0; var text = ""; var mark: String? = nil
        /// 里外写着的编号和类名，找注释靠它们；在不在引文里
        var ids: [String] = [], hints = "", quote = false
    }

    /// EPUB 里正文之外的东西，先占个位置，读完全书再说它是什么
    enum Raw {
        case image(src: String, alt: String, hints: String)
        /// 一个小小的链接，可能指着注释。sure：书自己说了它是注释；icon：记号是一张小图
        case ref(href: String, label: String, sure: Bool, icon: Int?)
        case table([[String]])
        case media(String)
    }

    private static let blocks: Set<String> = ["p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li", "tr", "blockquote", "section", "article", "hr", "ul", "ol", "dl", "dt", "dd", "table", "pre", "figure", "figcaption", "body", "main", "center", "address", "header", "footer", "aside", "nav", "form"]
    private static let mute: Set<String> = ["head", "script", "style", "rt", "rp", "svg", "math", "noscript", "template", "button", "select", "textarea", "iframe", "object"]
    /// 网页上围着正文的那些东西
    private static let around: Set<String> = ["nav", "footer", "aside", "form", "header"]

    /// 网页 → 一段段的字。web：是网上存下来的整页，只要正文；锚点记在 mark 里，目录靠它找位置
    static func html(_ s: [UInt8], web: Bool = false) -> (title: String, blocks: [Block]) { var none: [Raw]? = nil; return html(s, web: web, raws: &none) }

    /// raws 不是 nil 时，图、注释、表格、加粗也留下来
    static func html(_ s: [UInt8], web: Bool = false, raws: inout [Raw]?) -> (title: String, blocks: [Block]) {
        var out: [Block] = [], cur = Block(), silent: [String] = [], title = "", inTitle = false, pre = 0, wait: String?
        let rich = raws != nil
        var kept: [Raw] = []
        // 有 <article> 或 <main> 就只要它里面的
        var core: String?, depth = 0
        if web { for t in ["article", "main"] where core == nil { var hit = 0; scan(s) { if case .open(t, _) = $0 { hit += 1 } }; if hit == 1 { core = t } } }

        var tree: [(name: String, id: String?, hint: String)] = [], bold = 0, quotes = 0
        var link: (href: String, from: Int, blocks: Int, sure: Bool, raws: Int)?
        var lists: [Int?] = []                                    // 有序的记着数到几，无序的是 nil
        var lead = ""
        struct Grid { var from: Int, rows: [[String]] = [], cell: String? = nil, plain = true, nest = 0, raws: Int }
        var grid: Grid?

        func hold(_ r: Raw) -> Character {
            kept.append(r)
            return Character(Unicode.Scalar(Things.raw + UInt32(min(kept.count - 1, 0xFE00)))!)
        }
        func flush() {
            if rich, bold > 0, !cur.text.isEmpty { cur.text.append(Things.boldOff) }
            let t = cur.text.trimmingCharacters(in: .whitespacesAndNewlines.subtracting(CharacterSet(charactersIn: "　")))
            if t.contains(where: { !$0.isWhitespace && !Things.silent($0) }) {
                var b = Block(level: cur.level, text: lead + t, mark: cur.mark)
                if rich {
                    b.ids = cur.ids + tree.compactMap(\.id); b.quote = quotes > 0
                    b.hints = (tree.map(\.hint) + [cur.hints]).filter { !$0.isEmpty }.joined(separator: " ")
                }
                out.append(b); cur.mark = nil; cur.ids = []; cur.hints = ""; lead = ""
            }
            cur.text = ""; cur.level = 0
            if let w = wait { cur.mark = cur.mark ?? w; wait = nil }
            if rich, bold > 0 { cur.text.append(Things.boldOn) }
        }
        func hint(_ a: [String: String]) -> String { [a["epub:type"], a["role"], a["class"], a["id"]].compactMap { $0 }.joined(separator: " ").lowercased() }
        func image(_ a: [String: String]) {
            let h = hint(a), alt = Tidy.trim(a["alt"] ?? a["title"] ?? "")
            // 有的书把整条注释写在小图的说明里
            if let t = a["zy-footnote"] ?? (h.contains("footnote") && link == nil && alt.count > 1 ? alt : nil), !t.isEmpty { cur.text.append(hold(.ref(href: "", label: Things.bare(t), sure: true, icon: nil))); return }
            guard let src = a["src"] ?? a["xlink:href"] ?? a["href"], !src.isEmpty else { return }
            cur.text.append(hold(.image(src: src, alt: Things.bare(alt), hints: h + " " + (a["style"] ?? "") + " h=" + (a["height"] ?? ""))))
        }

        scan(s) { e in
            switch e {
            case .open(let n, let a):
                if n == "title", title.isEmpty, silent.allSatisfy({ $0 == "head" }) { inTitle = true }
                if rich, n == "image", silent.last == "svg" { silent.removeLast(); image(a); silent.append("svg"); return }
                if rich, silent.isEmpty, n == "audio" || n == "video" { flush(); cur.text.append(hold(.media(n == "audio" ? "一段音频" : "一段视频"))); flush(); silent.append(n); return }
                if mute.contains(n) && !(rich && n == "math") || rich && n == "annotation" || web && core == nil && around.contains(n) { silent.append(n) }
                if n == core { depth += 1 }
                guard silent.isEmpty else { return }
                if rich, grid != nil, n == "td" || n == "th" { flush() }
                if blocks.contains(n) { flush() }
                if let id = a["id"] ?? (n == "a" ? a["name"] : nil) {
                    if cur.mark == nil { if cur.text.isEmpty { cur.mark = id } else { wait = id } }
                    if rich { cur.ids.append(id) }
                }
                if n.count == 2, n.first == "h", let l = n.last?.wholeNumberValue, (1...6).contains(l) { cur.level = l }
                if n == "br" { cur.text += "\n"; grid?.cell?.append("\n") }
                if n == "pre" { pre += 1 }
                guard rich else { return }
                let h = hint(a)
                if !["br", "img", "hr", "meta", "link", "input", "col", "wbr"].contains(n) { tree.append((n, a["id"], h)) }
                switch n {
                case "b", "strong": bold += 1; if bold == 1 { cur.text.append(Things.boldOn) }
                case "blockquote": quotes += 1
                case "ul": lists.append(nil)
                case "ol": lists.append((a["start"].flatMap { Int($0) } ?? 1) - 1)
                case "li": if let l = lists.last { if let k = l { lists[lists.count - 1] = k + 1; lead = String(Things.boldOff) + "\(k + 1). " } else { lead = "· " } }
                case "img": if grid != nil { grid!.plain = false }; image(a)
                case "a": if let to = a["href"], to.contains("#") { link = (to, cur.text.count, out.count, h.contains("noteref") || h.contains("footnote") || tree.dropLast().last?.name == "sup" && h.contains("note"), kept.count) }
                case "table": if grid == nil { grid = Grid(from: out.count, raws: kept.count) } else { grid!.nest += 1; grid!.plain = false }
                case "tr": if grid?.nest == 0 { grid!.rows.append([]) }
                case "td", "th": if grid?.nest == 0 { grid!.cell = ""; if grid!.rows.isEmpty { grid!.rows.append([]) } }
                default: break
                }
            case .close(let n):
                if n == "title" { inTitle = false }
                if let i = silent.lastIndex(of: n) { silent.removeSubrange(i...); return }
                guard silent.isEmpty else { return }
                if rich, n == "a", let l = link {
                    link = nil
                    if l.blocks == out.count, cur.text.count >= l.from, let r = reference(l.href, String(cur.text.dropFirst(l.from)), l.sure || tree.contains { $0.name == "sup" }, l.raws) {
                        cur.text = String(cur.text.prefix(l.from)); cur.text.append(hold(r))
                    }
                }
                if rich, n == "td" || n == "th", grid?.nest == 0, let c = grid?.cell { grid!.rows[grid!.rows.count - 1].append(Tidy.trim(c)); grid!.cell = nil; flush() }
                if blocks.contains(n) { flush() }
                if n == "pre" { pre = max(0, pre - 1) }
                if n == core { depth -= 1 }
                guard rich else { return }
                switch n {
                case "b", "strong":
                    if bold > 0 { bold -= 1; if bold == 0 { if cur.text.last == Things.boldOn { cur.text.removeLast() } else { cur.text.append(Things.boldOff) } } }
                case "blockquote": quotes = max(0, quotes - 1)
                case "ul", "ol": if !lists.isEmpty { lists.removeLast() }
                case "li": lead = ""
                case "table":
                    guard var g = grid else { break }
                    if g.nest > 0 { g.nest -= 1; grid = g; break }
                    grid = nil
                    // 一格里写着大段文字的，是拿表格排版，不是表格
                    let rows = g.rows.filter { !$0.allSatisfy(\.isEmpty) }, wide = rows.map(\.count).max() ?? 0
                    if g.plain, kept.count == g.raws, rows.count >= 2, wide >= 2, wide <= 40, rows.allSatisfy({ $0.allSatisfy { $0.count <= 160 } }) {
                        var b = Block(text: String(hold(.table(rows.map { $0 + Array(repeating: "", count: wide - $0.count) }))))
                        let old = out[min(g.from, out.count)...]
                        b.mark = old.compactMap(\.mark).first; b.ids = old.flatMap(\.ids)
                        out.removeSubrange(min(g.from, out.count)...); out.append(b)
                    }
                default: break
                }
                if let i = tree.lastIndex(where: { $0.name == n }) { tree.removeSubrange(i...) }
            case .text(let t0):
                let t = rich ? Things.bare(t0) : t0
                if inTitle { title += t }
                guard silent.isEmpty, core == nil || depth > 0 else { return }
                if pre > 0 { cur.text += t } else { squeeze(t, into: &cur.text) }
                if grid?.cell != nil { squeeze(t, into: &grid!.cell!) }
            }
        }
        flush()
        if rich { raws = kept }
        return (title.trimmingCharacters(in: .whitespacesAndNewlines), out)

        /// 链接的字像不像注释记号：[1]、①、*、注，或者只是一张小图
        func reference(_ href: String, _ text: String, _ sure: Bool, _ from: Int) -> Raw? {
            let t = Tidy.trim(text.filter { !Things.silent($0) })
            if t.count == 1, let u = t.unicodeScalars.first?.value, u >= Things.raw, case .image? = kept.indices.contains(Int(u - Things.raw)) ? kept[Int(u - Things.raw)] : nil { return .ref(href: href, label: "", sure: sure, icon: Int(u - Things.raw)) }
            // 跳回正文的箭头、圆圈，也先记着
            let sign = t.count <= 2 && t.allSatisfy { !$0.isLetter && !$0.isNumber }
            guard !t.isEmpty, t.count <= 8, !t.contains(where: Things.special), sure && t.count <= 6 || sign || noted(t) else { return nil }
            return .ref(href: href, label: t, sure: sure, icon: nil)
        }
    }

    /// [12]、（3）、①、*、†、注、注3、译注
    static func noted(_ t: String) -> Bool {
        let c = t.filter { !"[]［］()（）〔〕【】{}〈〉 .:：".contains($0) && !$0.isWhitespace }
        guard !c.isEmpty, c.count <= 5 else { return false }
        if c.allSatisfy({ "*＊†‡※".contains($0) }) { return true }
        if c.count == 1, let v = c.unicodeScalars.first?.value, (0x2460...0x24FF).contains(v) || (0x2776...0x2793).contains(v) || (0x3251...0x32BF).contains(v) { return true }
        let d = c.drop { "注註译譯校原编編者按".contains($0) }
        return d.count <= 4 && d.allSatisfy { $0.isASCII && $0.isNumber } && (d.count > 0 || "注註".contains(where: { c.contains($0) }))
    }

    /// 网页里的换行和连着的空格只算一个空格；两个汉字之间的换行什么都不算
    private static func squeeze(_ t: String, into out: inout String) {
        var gap = false, line = false
        for c in t.unicodeScalars {
            if c == " " || c == "\t" || c == "\n" || c == "\r" || c == "\u{0C}" { gap = true; if c == "\n" || c == "\r" { line = true }; continue }
            if gap {
                gap = false
                if let l = out.unicodeScalars.last(where: { !Things.special($0) }), !l.properties.isWhitespace, !(line && Tidy.wide(l) && Tidy.wide(c)) { out.unicodeScalars.append(" ") }
                line = false
            }
            out.unicodeScalars.append(c)
        }
        if gap, let l = out.unicodeScalars.last(where: { !Things.special($0) }), !l.properties.isWhitespace, !(line && Tidy.wide(l)) { out.unicodeScalars.append(" ") }
    }

    /// Word 的正文 word/document.xml
    static func word(_ s: [UInt8], levels: [String: Int]) -> [Block] {
        var out: [Block] = [], cur = Block(), inText = false, gone = 0
        scan(s) { e in
            switch e {
            case .open(let n, let a):
                switch n {
                case "p": cur = Block()
                case "pstyle": if let v = a["w:val"] { cur.level = levels[v] ?? 0 }
                case "outlinelvl": if let v = a["w:val"].flatMap(Int.init), v < 6 { cur.level = v + 1 }
                case "t": inText = true
                case "tab": if inText || !cur.text.isEmpty { cur.text += " " }
                case "br", "cr": if a["w:type"] != "page" { cur.text += "\n" }
                case "del", "movefrom", "fallback": gone += 1            // 修订里删掉的字，和给老版本看的重复内容
                default: break
                }
            case .close(let n):
                switch n {
                case "t": inText = false
                case "del", "movefrom", "fallback": gone = max(0, gone - 1)
                case "p": out.append(cur); cur = Block()
                default: break
                }
            case .text(let t): if inText, gone == 0 { cur.text += t }
            }
        }
        return out
    }

    /// 哪种段落样式是几级标题：word/styles.xml
    static func styles(_ s: [UInt8]) -> [String: Int] {
        var out: [String: Int] = [:], id = ""
        scan(s) { e in
            guard case .open(let n, let a) = e else { return }
            if n == "style" { id = a["w:styleid"] ?? "" }
            else if n == "name", let v = a["w:val"]?.lowercased() {
                if v.hasPrefix("heading "), let l = Int(v.dropFirst(8)), l < 7 { out[id] = l } else if v == "title" { out[id] = 1 }
            } else if n == "outlinelvl", let v = a["w:val"].flatMap(Int.init), v < 6, !id.isEmpty { out[id] = v + 1 }
        }
        return out
    }

    /// ODT 的 content.xml
    static func odt(_ s: [UInt8]) -> [Block] {
        var out: [Block] = [], cur = Block(), open = 0
        scan(s) { e in
            switch e {
            case .open(let n, let a):
                if n == "p" || n == "h" { if open == 0 { cur = Block(level: n == "h" ? min(6, Int(a["text:outline-level"] ?? "1") ?? 1) : 0) }; open += 1 }
                else if n == "line-break" { cur.text += "\n" }
                else if n == "s" || n == "tab" { cur.text += String(repeating: " ", count: min(8, Int(a["text:c"] ?? "1") ?? 1)) }
            case .close(let n): if n == "p" || n == "h" { open = max(0, open - 1); if open == 0 { out.append(cur); cur = Block() } }
            case .text(let t): if open > 0 { cur.text += t }
            }
        }
        return out
    }
}
