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
    struct Block: Equatable { var level = 0; var text = ""; var mark: String? = nil }

    private static let blocks: Set<String> = ["p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li", "tr", "blockquote", "section", "article", "hr", "ul", "ol", "dl", "dt", "dd", "table", "pre", "figure", "figcaption", "body", "main", "center", "address", "header", "footer", "aside", "nav", "form"]
    private static let mute: Set<String> = ["head", "script", "style", "rt", "rp", "svg", "math", "noscript", "template", "button", "select", "textarea", "iframe", "object"]
    /// 网页上围着正文的那些东西
    private static let around: Set<String> = ["nav", "footer", "aside", "form", "header"]

    /// 网页 → 一段段的字。web：是网上存下来的整页，只要正文；锚点记在 mark 里，目录靠它找位置
    static func html(_ s: [UInt8], web: Bool = false) -> (title: String, blocks: [Block]) {
        var out: [Block] = [], cur = Block(), silent: [String] = [], title = "", inTitle = false, pre = 0, wait: String?
        // 有 <article> 或 <main> 就只要它里面的
        var core: String?, depth = 0
        if web { for t in ["article", "main"] where core == nil { var hit = 0; scan(s) { if case .open(t, _) = $0 { hit += 1 } }; if hit == 1 { core = t } } }
        func flush() {
            let t = cur.text.trimmingCharacters(in: .whitespacesAndNewlines.subtracting(CharacterSet(charactersIn: "　")))
            if !t.isEmpty, !t.allSatisfy(\.isWhitespace) { out.append(Block(level: cur.level, text: t, mark: cur.mark)); cur.mark = nil }
            cur.text = ""; cur.level = 0
            if let w = wait { cur.mark = cur.mark ?? w; wait = nil }
        }
        scan(s) { e in
            switch e {
            case .open(let n, let a):
                if n == "title", title.isEmpty { inTitle = true }
                if mute.contains(n) || web && core == nil && around.contains(n) { silent.append(n) }
                if n == core { depth += 1 }
                guard silent.isEmpty else { return }
                if blocks.contains(n) { flush() }
                if let id = a["id"] ?? (n == "a" ? a["name"] : nil), cur.mark == nil { if cur.text.isEmpty { cur.mark = id } else { wait = id } }
                if n.count == 2, n.first == "h", let l = n.last?.wholeNumberValue, (1...6).contains(l) { cur.level = l }
                if n == "br" { cur.text += "\n" }
                if n == "pre" { pre += 1 }
            case .close(let n):
                if n == "title" { inTitle = false }
                if let i = silent.lastIndex(of: n) { silent.removeSubrange(i...); return }
                guard silent.isEmpty else { return }
                if blocks.contains(n) { flush() }
                if n == "pre" { pre = max(0, pre - 1) }
                if n == core { depth -= 1 }
            case .text(let t):
                if inTitle { title += t }
                guard silent.isEmpty, core == nil || depth > 0 else { return }
                if pre > 0 { cur.text += t } else { squeeze(t, into: &cur.text) }
            }
        }
        flush()
        return (title.trimmingCharacters(in: .whitespacesAndNewlines), out)
    }

    /// 网页里的换行和连着的空格只算一个空格；两个汉字之间的换行什么都不算
    private static func squeeze(_ t: String, into out: inout String) {
        var gap = false, line = false
        for c in t.unicodeScalars {
            if c == " " || c == "\t" || c == "\n" || c == "\r" || c == "\u{0C}" { gap = true; if c == "\n" || c == "\r" { line = true }; continue }
            if gap {
                gap = false
                if let l = out.unicodeScalars.last, !l.properties.isWhitespace, !(line && Tidy.wide(l) && Tidy.wide(c)) { out.unicodeScalars.append(" ") }
                line = false
            }
            out.unicodeScalars.append(c)
        }
        if gap, let l = out.unicodeScalars.last, !l.properties.isWhitespace, !(line && Tidy.wide(l)) { out.unicodeScalars.append(" ") }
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
