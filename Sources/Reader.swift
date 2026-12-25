import Foundation

/// 读进来的一本书，还没放到纸上
struct Draft: Equatable {
    var title = "", author = ""
    /// 从什么格式来的，说给人听
    var kind = ""
    var chapters: [Chapter] = []
    var notice: String?
    var count: Int { chapters.reduce(0) { $0 + $1.lines.reduce(0) { $0 + $1.filter { !$0.isWhitespace }.count } } }
}

/// 认格式、拆出字、分好章。不联网，不解版权锁
enum Reader {
    enum Kind: String { case text = "TXT", markdown = "Markdown", html = "网页", archive = "网页存档", epub = "EPUB", word = "Word", odt = "ODT", rtf = "RTF", pdf = "PDF", mobi = "Kindle" }

    static func kind(_ d: [UInt8], name: String) throws -> Kind {
        let ext = name.split(separator: ".").count > 1 ? name.split(separator: ".").last!.lowercased() : ""
        func has(_ s: String, _ at: Int = 0) -> Bool { d.count >= at + s.utf8.count && d[at..<at + s.utf8.count].elementsEqual(s.utf8) }
        guard !d.isEmpty else { throw Unreadable.empty }
        if has("%PDF") { return .pdf }
        if has("{\\rtf") { return .rtf }
        if has("bplist") { return .archive }
        if Zip.looks(d) {
            let z = try Zip(d)
            if z.find("META-INF/container.xml") != nil { return .epub }
            if z.find("word/document.xml") != nil { return .word }
            if z.find("content.xml") != nil { return .odt }
            throw Unreadable("这个压缩包里不是书。先解开，把里面的文件放进来")
        }
        if has("BOOKMOBI", 60) || has("TEXtREAd", 60) { return .mobi }
        if has("\u{D0}") || d.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) { throw Unreadable("老的 .doc 读不了，先在 Word 或 WPS 里另存成 .docx") }
        if has("TPZ") || d.starts(with: [0xEA]) && has("DRMION", 1) || has("CONT") { throw Unreadable("这种 Kindle 书读不了，换成 EPUB 或 AZW3 再试") }
        switch ext {
        case "md", "markdown", "mdown": return .markdown
        case "html", "htm", "xhtml": return .html
        case "chm", "djvu", "umd", "caj", "pdb", "jpg", "png", "heic", "mp3", "mp4", "zip", "rar", "7z", "kfx": throw Unreadable("还不认识这种文件")
        default: break
        }
        let head = String(decoding: d.prefix(600), as: UTF8.self).lowercased()
        return head.contains("<!doctype html") || head.contains("<html") ? .html : .text
    }

    /// 文件夹形式的 EPUB：「图书」App 和一些电脑软件存成这样
    static func open(folder: URL) throws -> Draft {
        let z = try Zip(folder: folder)
        guard z.find("META-INF/container.xml") != nil else { throw Unreadable("这是一个文件夹，打开它，挑里面的书") }
        return try finish(epub(z, stem(folder.lastPathComponent)), .epub, stem(folder.lastPathComponent))
    }

    /// 除了 PDF 都在这里读
    static func open(_ d: [UInt8], name: String) throws -> Draft {
        let k = try kind(d, name: name), stem = Self.stem(name)
        var b: Draft
        switch k {
        case .text: b = try plain(d, stem)
        case .markdown:
            let s = try text(d).text
            b = divide(markdown(s), stem)
            for l in s.components(separatedBy: "\n").prefix(20) where s.hasPrefix("---") {      // 文件头上写着书名和作者
                let v = Tidy.trim(l.drop { $0 != ":" }.dropFirst()).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if l.hasPrefix("title:"), !v.isEmpty { b.title = v } else if l.hasPrefix("author:") { b.author = v }
            }
        case .html: b = try page(d, stem)
        case .archive: b = try archive(d, stem)
        case .epub: b = try epub(try Zip(d), stem)
        case .word:
            let z = try Zip(d), styles = z.find("word/styles.xml") != nil ? Markup.styles(try z.read("word/styles.xml")) : [:]
            b = divide(Markup.word(try z.read("word/document.xml"), levels: styles), stem)
        case .odt: b = divide(Markup.odt(try Zip(d).read("content.xml")), stem)
        case .rtf: b = divide(rtf(d).components(separatedBy: "\n").map { Markup.Block(text: $0) }, stem)
        case .mobi: b = try mobi(d, stem)
        case .pdf: throw Unreadable.broken
        }
        return try finish(b, k, stem)
    }

    private static func finish(_ draft: Draft, _ k: Kind, _ stem: String) throws -> Draft {
        var b = draft
        b.kind = k == .text ? b.kind : k.rawValue
        if b.title.isEmpty { b.title = stem.isEmpty ? "未题" : stem }
        // 最前面只写着书名、作者、目录的一页，不单独算一章
        if b.chapters.count > 1, let f = b.chapters.first, f.title.isEmpty {
            func key(_ s: String) -> String { String(s.filter { $0.isLetter || $0.isNumber }) }
            let known = Set(b.chapters.map { key($0.title) } + b.chapters.compactMap { $0.part.map(key) } + [b.title, b.author, "作者" + b.author, b.title + b.author, "目录", "目錄"].map(key))
            if f.lines.filter({ !Tidy.blank($0) }).allSatisfy({ known.contains(key($0)) }) { b.chapters.removeFirst() }
        }
        b.chapters = b.chapters.filter { !$0.lines.allSatisfy(Tidy.blank) || !$0.title.isEmpty }
        guard b.count > 0 else { throw Unreadable.empty }
        // 有的文件用了自己造的字码，哪种字体都写不出来，先说清楚
        let odd = b.chapters.reduce(0) { $0 + $1.lines.reduce(0) { $0 + $1.unicodeScalars.filter { (0xE000...0xF8FF).contains($0.value) || $0.value == 0xFFFD }.count } }
        if odd > 0 { b.notice = "有 \(odd) 个字在原文件里就是坏的，会显示成空格子" }
        return b
    }

    /// 文件名里只留书名
    static func stem(_ name: String) -> String {
        var s = name
        if let i = s.lastIndex(of: "."), s.distance(from: i, to: s.endIndex) <= 10 { s = String(s[..<i]) }
        return Tidy.trim(s)
    }
    /// 「《红楼梦》作者：曹雪芹」「红楼梦 - 曹雪芹」→ 书名和作者
    static func names(_ s: String) -> (String, String) {
        func who(_ t: some StringProtocol) -> String {
            var t = Tidy.trim(t)
            for p in ["作者", "著者", "by ", "By "] where t.hasPrefix(p) { t = Tidy.trim(t.dropFirst(p.count).drop { "：: ".contains($0) }) }
            return t.trimmingCharacters(in: CharacterSet(charactersIn: " _-—（）()[]【】"))
        }
        if let a = s.firstIndex(of: "《"), let z = s[a...].firstIndex(of: "》") { return (String(s[s.index(after: a)..<z]), who(s[s.index(after: z)...])) }
        for sep in [" - ", " — ", "作者：", "作者:", "_作者"] { if let r = s.range(of: sep), r.lowerBound > s.startIndex { return (Tidy.trim(s[..<r.lowerBound]), who(s[r.upperBound...])) } }
        return (s, "")
    }

    // MARK: 纯文字

    /// 认编码：先看记号，再看是不是 UTF-8，最后分国标和大五
    static func text(_ d: [UInt8]) throws -> (text: String, name: String) {
        if d.starts(with: [0xEF, 0xBB, 0xBF]) { return (String(decoding: d.dropFirst(3), as: UTF8.self), "UTF-8") }
        func utf16(_ little: Bool, _ from: Int) -> String {
            var u: [UInt16] = []; u.reserveCapacity(d.count / 2)
            var i = from
            while i + 1 < d.count { u.append(little ? UInt16(d[i]) | UInt16(d[i + 1]) << 8 : UInt16(d[i]) << 8 | UInt16(d[i + 1])); i += 2 }
            return String(decoding: u, as: UTF16.self)
        }
        if d.starts(with: [0xFF, 0xFE]) { return (utf16(true, 2), "UTF-16") }
        if d.starts(with: [0xFE, 0xFF]) { return (utf16(false, 2), "UTF-16") }
        // 文件可能从半个字那里断掉，末尾几个字节不计较
        if let s = String(validatingUTF8: d.map { CChar(bitPattern: $0) } + [0]), !d.contains(0) { return (s, "UTF-8") }
        for cut in 1...3 where d.count > 64 && !d.contains(0) { if let s = String(validatingUTF8: d.dropLast(cut).map { CChar(bitPattern: $0) } + [0]) { return (s, "UTF-8") } }
        let head = d.prefix(4000), odd = stride(from: 1, to: head.count, by: 2).filter { head[$0] == 0 }.count, even = stride(from: 0, to: head.count, by: 2).filter { head[$0] == 0 }.count
        if odd + even > 0 {
            // 换行和空格的高位是 0：在单数位是小端，在双数位是大端
            guard odd > even * 3 || even > odd * 3 else { throw Unreadable("这不是文字文件") }
            return (utf16(odd > even, 0), "UTF-16")
        }
        // 国标的常用字两个字节都大；大五的第二个字节常常小，第一个字节却不会落在 81–A0
        var pairs = 0, low = 0, early = 0, i = 0
        while i + 1 < d.count, pairs < 20000 {
            if d[i] < 0x80 { i += 1; continue }
            pairs += 1
            if d[i + 1] < 0xA1 { low += 1 }
            if d[i] < 0xA1 { early += 1 }
            i += 2
        }
        let big = Double(low) > Double(pairs) * 0.15 && Double(early) < Double(pairs) * 0.02
        for (name, code) in big ? [("Big5", UInt(0x8000_0A03)), ("GBK", UInt(0x8000_0632))] : [("GBK", UInt(0x8000_0632)), ("Big5", UInt(0x8000_0A03))] {
            for cut in 0...3 { if let s = String(data: Data(d.dropLast(cut)), encoding: String.Encoding(rawValue: code)), !s.isEmpty { return (s, name) } }
        }
        throw Unreadable("认不出这个文件的编码，先另存成 UTF-8 再试")
    }

    static func lines(_ s: String) -> [String] { s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n") }

    private static func plain(_ d: [UInt8], _ stem: String) throws -> Draft {
        let (s, code) = try text(d), ls = lines(s)
        var b = Draft(kind: "TXT（\(code)）"), (t, w) = names(stem)
        // 开头几行常写着书名和作者
        for l in ls.filter({ !Tidy.blank($0) }).prefix(12).map({ Tidy.trim($0) }) where l.count < 40 {
            for p in ["作者：", "作者:", "著者："] where l.hasPrefix(p) && w.isEmpty { w = Tidy.trim(l.dropFirst(p.count)) }
            if l.hasPrefix("《"), let z = l.firstIndex(of: "》") { t = String(l[l.index(after: l.startIndex)..<z]) }
        }
        b.title = t; b.author = w
        b.chapters = Tidy.chapters(ls)
        return b
    }

    // MARK: 带标题的文字

    /// 一段段的字按标题分章。没有标题样式，就按「第几章」来认
    static func divide(_ blocks: [Markup.Block], _ stem: String) -> Draft {
        var b = Draft()
        (b.title, b.author) = names(stem)
        var bs = blocks
        // 开头唯一的一个大标题是书名
        let top = bs.filter { $0.level > 0 }.map(\.level).min() ?? 0
        if top > 0, bs.filter({ $0.level == top }).count == 1, let i = bs.firstIndex(where: { $0.level > 0 }), bs[i].level == top, bs[..<i].allSatisfy({ Tidy.blank($0.text) }), bs.contains(where: { $0.level > top }) {
            b.title = Tidy.trim(bs[i].text); bs.remove(at: i)
        }
        let levels = Set(bs.map(\.level)).subtracting([0]).sorted()
        guard let l = levels.first(where: { l in bs.filter { $0.level == l }.count >= 2 }) ?? levels.first else {
            b.chapters = Tidy.chapters(bs.flatMap { $0.text.contains("\n") ? [$0.text] : [$0.text] })
            return b
        }
        var cur = Chapter(title: ""), part: String?
        for x in bs {
            if x.level > 0, x.level <= l {
                if !cur.lines.allSatisfy(Tidy.blank) { b.chapters.append(cur) }
                let t = Tidy.trim(x.text).replacingOccurrences(of: "\n", with: " ")
                if x.level < l { part = t; cur = Chapter(title: t) } else { cur = Chapter(title: t, part: part) }
            } else { cur.lines.append(x.text) }
        }
        if !cur.lines.allSatisfy(Tidy.blank) || b.chapters.isEmpty { b.chapters.append(cur) }
        return b
    }

    static func markdown(_ s: String) -> [Markup.Block] {
        var out: [Markup.Block] = [], para: [String] = [], code = false
        func bare(_ s: String) -> String {
            var t = s
            for (p, r) in [("!\\[[^\\]]*\\]\\([^)]*\\)", ""), ("\\[([^\\]]*)\\]\\([^)]*\\)", "$1"), ("(\\*\\*|__)(?=\\S)(.+?)(?<=\\S)\\1", "$2"), ("(?<![\\w*])\\*(?=\\S)(.+?)(?<=\\S)\\*(?![\\w*])", "$1"), ("`([^`]+)`", "$1"), ("~~(.+?)~~", "$1"), ("\\\\([\\\\`*_{}\\[\\]()#+.!>-])", "$1")] {
                t = t.replacingOccurrences(of: p, with: r, options: .regularExpression)
            }
            return t
        }
        func flush() {
            guard !para.isEmpty else { return }
            // 软换行接起来，行末两个空格是真换行
            var t = ""
            for (i, l) in para.enumerated() {
                let x = Tidy.trim(l)
                if i > 0 { t += para[i - 1].hasSuffix("  ") ? "\n" : (t.last.map { Tidy.wide($0) } ?? true) || (x.first.map { Tidy.wide($0) } ?? true) ? "" : " " }
                t += x
            }
            out.append(Markup.Block(text: bare(t))); para = []
        }
        var ls = lines(s)
        if ls.first == "---", let e = ls.dropFirst().firstIndex(of: "---"), e < 40 { ls.removeSubrange(0...e) }          // 文件头上的设置
        for l in ls {
            let t = Tidy.trim(l)
            if t.hasPrefix("```") || t.hasPrefix("~~~") { flush(); code.toggle(); continue }
            if code { out.append(Markup.Block(text: l)); continue }
            if t.isEmpty { flush(); continue }
            let h = t.prefix { $0 == "#" }.count
            if (1...6).contains(h), t.dropFirst(h).first?.isWhitespace == true { flush(); out.append(Markup.Block(level: h, text: bare(Tidy.trim(t.dropFirst(h)).replacingOccurrences(of: " #+$", with: "", options: .regularExpression)))); continue }
            if para.count == 1, t.count >= 2, Set(t) == ["="] || Set(t) == ["-"] { let x = para[0]; para = []; out.append(Markup.Block(level: t.first == "=" ? 1 : 2, text: bare(Tidy.trim(x)))); continue }
            if t.count >= 3, Set(t.filter { !$0.isWhitespace }).count == 1, "-*_".contains(t.first!) { flush(); continue }
            if t.hasPrefix(">") { let x = Tidy.trim(t.drop { $0 == ">" || $0 == " " }); if x.isEmpty { flush() } else { para.append(x) }; continue }
            if let f = t.first, "-*+".contains(f), t.dropFirst().first == " " { flush(); para.append("· " + t.dropFirst(2)); continue }
            para.append(l)
        }
        flush()
        return out
    }

    // MARK: 网页

    /// 网页自己会说是什么编码
    static func decode(_ d: [UInt8]) throws -> [UInt8] {
        let head = String(decoding: d.prefix(1500), as: UTF8.self).lowercased()
        for (n, code) in [("gb2312", UInt(0x8000_0632)), ("gbk", UInt(0x8000_0632)), ("gb18030", UInt(0x8000_0632)), ("big5", UInt(0x8000_0A03))] where head.contains("charset=\(n)") || head.contains("charset=\"\(n)") || head.contains("encoding=\"\(n)") {
            if let s = String(data: Data(d), encoding: String.Encoding(rawValue: code)) { return Array(s.utf8) }
        }
        return Array(try text(d).text.utf8)
    }

    private static func page(_ d: [UInt8], _ stem: String) throws -> Draft {
        let p = Markup.html(try decode(d), web: true)
        var b = divide(p.blocks, stem)
        if !p.title.isEmpty, b.title == names(stem).0 { b.title = p.title.components(separatedBy: CharacterSet(charactersIn: "|_")).first.map { Tidy.trim($0) } ?? p.title }
        return b
    }

    private static func archive(_ d: [UInt8], _ stem: String) throws -> Draft {
        guard let p = try? PropertyListSerialization.propertyList(from: Data(d), format: nil) as? [String: Any], let m = p["WebMainResource"] as? [String: Any], let w = m["WebResourceData"] as? Data else { throw Unreadable.broken }
        return try page([UInt8](w), stem)
    }

    // MARK: EPUB

    private static func resolve(_ href: String, from: String) -> String {
        let h = href.split(separator: "#", omittingEmptySubsequences: false).first.map(String.init) ?? href
        var parts = h.hasPrefix("/") ? [] : from.split(separator: "/").dropLast().map(String.init)
        for p in (h.removingPercentEncoding ?? h).split(separator: "/") { if p == ".." { _ = parts.popLast() } else if p != "." { parts.append(String(p)) } }
        return parts.joined(separator: "/")
    }

    private struct Mark { let title: String, part: String?, file: String, anchor: String? }

    private static func epub(_ z: Zip, _ stem: String) throws -> Draft {
        // 只有字体加了密不算锁
        if z.find("META-INF/rights.xml") != nil || z.find("META-INF/license.lcpl") != nil || z.find("META-INF/sinf.xml") != nil { throw Unreadable.locked }
        if z.find("META-INF/encryption.xml") != nil {
            var locked = false, data = false
            Markup.scan(try z.read("META-INF/encryption.xml")) { e in
                if case .open("encrypteddata", _) = e { data = true }
                if case .open("encryptionmethod", let a) = e, data { let m = a["algorithm"] ?? ""; if !m.contains("idpf.org/2008/embedding"), !m.contains("ns.adobe.com/pdf/enc#RC") { locked = true } }
            }
            if locked { throw Unreadable.locked }
        }
        var opf = ""
        Markup.scan(try z.read("META-INF/container.xml")) { if case .open("rootfile", let a) = $0, opf.isEmpty { opf = a["full-path"] ?? "" } }
        guard !opf.isEmpty else { throw Unreadable.broken }
        var b = Draft(), items: [String: (href: String, kind: String, props: String)] = [:], spine: [String] = [], ncx: String?, reading = ""
        Markup.scan(try z.read(opf)) { e in
            switch e {
            case .open(let n, let a):
                reading = n
                if n == "item", let id = a["id"], let h = a["href"] { items[id] = (resolve(h, from: opf), a["media-type"] ?? "", a["properties"] ?? "") }
                if n == "itemref", let id = a["idref"], a["linear"] != "no" { spine.append(id) }
                if n == "spine" { ncx = a["toc"] }
            case .close: reading = ""
            case .text(let t):
                if reading == "title", b.title.isEmpty { b.title = Tidy.trim(t) }
                if reading == "creator", b.author.isEmpty { b.author = Tidy.trim(t) }
            }
        }
        var marks: [Mark] = []
        if let nav = items.values.first(where: { $0.props.split(separator: " ").contains("nav") })?.href, let d = try? z.read(nav) { marks = navigation(d, nav) }
        if marks.isEmpty, let n = ncx.flatMap({ items[$0]?.href }) ?? items.values.first(where: { $0.kind == "application/x-dtbncx+xml" })?.href, let d = try? z.read(n) { marks = contents(d, n) }
        // 目录里有子目的那一条，是下面几章的卷名
        var all: [Markup.Block] = [], heads: [Int: Mark] = [:]
        for id in spine {
            guard let it = items[id], it.kind.contains("html") || it.kind.isEmpty, !it.props.split(separator: " ").contains("nav"), z.find(it.href) != nil else { continue }
            let bs = Markup.html(try decode(try z.read(it.href))).blocks, from = all.count
            all += bs
            for m in marks where m.file == it.href {
                let at = m.anchor.flatMap { a in bs.firstIndex { $0.mark == a } } ?? 0
                if heads[from + at] == nil || heads[from + at]!.part == nil && m.part != nil { heads[from + at] = m }      // 卷名和头一章在同一处，听那一章的
            }
        }
        guard !all.isEmpty else { throw Unreadable("这本 EPUB 里全是图片，没有字") }
        if heads.count < 2 {
            let d = divide(all.map { Markup.Block(level: $0.level, text: $0.text) }, stem)
            if d.chapters.count > heads.count || heads.isEmpty { b.chapters = d.chapters; if b.title.isEmpty { b.title = d.title }; return b }
        }
        func key(_ s: String) -> String { String(s.filter { !$0.isWhitespace }) }
        var cur = Chapter(title: ""), left = ""
        func push() { if !cur.lines.allSatisfy(Tidy.blank) { b.chapters.append(cur) } }
        for (i, x) in all.enumerated() {
            if let m = heads[i] { push(); cur = Chapter(title: m.title, part: m.part); left = key(m.title) }
            // 正文开头又写了一遍题目，可能分成两行写
            let t = key(x.text)
            if !left.isEmpty, cur.lines.isEmpty, !t.isEmpty, left.hasPrefix(t) { left = String(left.dropFirst(t.count)); continue }
            if !left.isEmpty, cur.lines.isEmpty, x.level > 0, t.contains(key(cur.title)) || Tidy.heading(x.text) != nil, x.text.count <= 40 { cur.title = Tidy.trim(x.text).replacingOccurrences(of: "\n", with: " "); left = ""; continue }
            left = ""
            cur.lines.append(x.text)
        }
        push()
        return b
    }

    /// EPUB 3 的目录：nav 里一层层的 <ol>
    private static func navigation(_ d: [UInt8], _ from: String) -> [Mark] {
        var out: [Mark] = [], on = false, depth = 0, href: String?, text = "", names: [Int: String] = [:]
        Markup.scan(d) { e in
            switch e {
            case .open(let n, let a):
                if n == "nav" { on = out.isEmpty && (a["epub:type"] ?? "toc").contains("toc") }
                guard on else { return }
                if n == "ol" { depth += 1; names[depth] = nil }
                if n == "a" || n == "span" { href = n == "a" ? a["href"] : nil; text = "" }
            case .close(let n):
                if n == "nav" { on = false }
                guard on else { return }
                if n == "ol" { depth -= 1 }
                if n == "a" || n == "span" {
                    let t = Tidy.trim(text)
                    names[depth] = t
                    if let h = href, !t.isEmpty { out.append(Mark(title: t, part: depth > 1 ? names[1] : nil, file: resolve(h, from: from), anchor: h.split(separator: "#").count > 1 ? h.split(separator: "#").last.map(String.init) : nil)) }
                    href = nil
                }
            case .text(let t): if on { text += t }
            }
        }
        return out
    }

    /// EPUB 2 的目录：toc.ncx
    private static func contents(_ d: [UInt8], _ from: String) -> [Mark] {
        var out: [Mark] = [], depth = 0, text = "", inText = false, names: [Int: String] = [:]
        Markup.scan(d) { e in
            switch e {
            case .open(let n, let a):
                if n == "navpoint" { depth += 1; text = "" }
                if n == "text" { inText = true; text = "" }
                if n == "content", depth > 0, let h = a["src"] {
                    let t = Tidy.trim(text)
                    names[depth] = t
                    if !t.isEmpty { out.append(Mark(title: t, part: depth > 1 ? names[1] : nil, file: resolve(h, from: from), anchor: h.split(separator: "#").count > 1 ? h.split(separator: "#").last.map(String.init) : nil)) }
                }
            case .close(let n): if n == "navpoint" { depth -= 1 }; if n == "text" { inText = false }
            case .text(let t): if inText { text += t }
            }
        }
        return out
    }

    // MARK: RTF

    static func rtf(_ d: [UInt8]) -> String {
        struct State { var skip = false, uc = 1 }
        var out = "", bytes: [UInt8] = [], st = State(), stack: [State] = [], i = 0, drop = 0, page = 936, high: UInt16?
        func flush() {
            guard !bytes.isEmpty else { return }
            let code: UInt = page == 950 ? 0x8000_0A03 : page == 936 ? 0x8000_0632 : page == 932 ? 8 : 12
            out += String(data: Data(bytes), encoding: String.Encoding(rawValue: code)) ?? String(decoding: bytes, as: UTF8.self)
            bytes = []
        }
        func put(_ b: UInt8) { if drop > 0 { drop -= 1 } else if !st.skip { bytes.append(b) } }
        let mute: Set<String> = ["fonttbl", "colortbl", "stylesheet", "info", "pict", "header", "footer", "headerl", "headerr", "headerf", "footerl", "footerr", "footerf", "object", "themedata", "listtable", "listoverridetable", "rsidtbl", "generator", "latentstyles", "datastore", "xmlnstbl", "fldinst", "bkmkstart", "bkmkend"]
        while i < d.count {
            let c = d[i]
            switch c {
            case 0x7B: flush(); stack.append(st); drop = 0; i += 1
            case 0x7D: flush(); st = stack.popLast() ?? State(); drop = 0; i += 1
            case 0x5C:
                guard i + 1 < d.count else { i += 1; break }
                let n = d[i + 1]
                if n == 0x27 {
                    if i + 3 < d.count, let v = UInt8(String(decoding: d[(i + 2)...(i + 3)], as: UTF8.self), radix: 16) { put(v) }
                    i += 4; break
                }
                guard n | 0x20 >= 0x61, n | 0x20 <= 0x7A else {
                    if n == 0x2A { st.skip = true } else if n == 0x7E { put(0x20) } else if n == 0x0A || n == 0x0D { flush(); if !st.skip { out += "\n" } } else if n == 0x5C || n == 0x7B || n == 0x7D { put(n) }
                    i += 2; break
                }
                var j = i + 1
                while j < d.count, d[j] | 0x20 >= 0x61, d[j] | 0x20 <= 0x7A { j += 1 }
                let w = String(decoding: d[(i + 1)..<j], as: UTF8.self), a = j
                if j < d.count, d[j] == 0x2D { j += 1 }
                while j < d.count, d[j] >= 0x30, d[j] <= 0x39 { j += 1 }
                let v = Int(String(decoding: d[a..<j], as: UTF8.self))
                if j < d.count, d[j] == 0x20 { j += 1 }
                i = j
                switch w {
                case "par", "line", "sect", "page", "row": flush(); if !st.skip { out += "\n" }
                case "tab", "cell": put(0x20)
                case "ansicpg": page = v ?? 936
                case "uc": st.uc = v ?? 1
                case "u":
                    flush()
                    guard !st.skip, let v else { break }
                    let u = UInt16(truncatingIfNeeded: v)
                    if u & 0xFC00 == 0xD800 { high = u } else if let h = high { out += String(decoding: [h, u], as: UTF16.self); high = nil } else { out += String(decoding: [u], as: UTF16.self) }
                    drop = st.uc
                case "emdash": flush(); if !st.skip { out += "—" }
                case "endash": flush(); if !st.skip { out += "–" }
                case "lquote": flush(); if !st.skip { out += "‘" }
                case "rquote": flush(); if !st.skip { out += "’" }
                case "ldblquote": flush(); if !st.skip { out += "“" }
                case "rdblquote": flush(); if !st.skip { out += "”" }
                case "bin": i += max(0, v ?? 0)
                default: if mute.contains(w) { st.skip = true }
                }
            case 0x0A, 0x0D: i += 1
            default: put(c); i += 1
            }
        }
        flush()
        return out
    }

    // MARK: Kindle

    /// MOBI 和 AZW3：里面是压过的网页。没上锁、常见的那种压法才读
    private static func mobi(_ d: [UInt8], _ stem: String) throws -> Draft {
        func u16(_ i: Int) -> Int { i + 1 < d.count ? Int(d[i]) << 8 | Int(d[i + 1]) : 0 }
        func u32(_ i: Int) -> Int { u16(i) << 16 | u16(i + 2) }
        let n = u16(76)
        guard n > 1, 78 + n * 8 <= d.count else { throw Unreadable.broken }
        let at = (0..<n).map { u32(78 + $0 * 8) } + [d.count]
        func record(_ i: Int) throws -> ArraySlice<UInt8> { guard i >= 0, i < n, at[i] <= at[i + 1], at[i + 1] <= d.count else { throw Unreadable.broken }; return d[at[i]..<at[i + 1]] }
        // 新旧两种合在一起的文件，前半是旧的，读它就够了
        let h = at[0], pack = u16(h), count = u16(h + 8), isMobi = u32(h + 16) == 0x4D4F4249
        if u16(h + 12) != 0 { throw Unreadable.locked }
        guard pack == 1 || pack == 2 else { throw Unreadable("这本 Kindle 书的压法读不了，用 Calibre 转成 EPUB 再试") }
        let head = isMobi ? u32(h + 20) : 0, code = isMobi ? u32(h + 28) : 1252
        let extra = isMobi && head >= 0xE4 ? u16(h + 242) : 0
        var out: [UInt8] = []
        for i in 1...max(1, count) {
            var r = Array(try record(i))
            // 每一截末尾可能拖着索引用的尾巴
            for b in stride(from: 15, to: 0, by: -1) where extra >> b & 1 == 1 {
                var size = 0
                for x in r.suffix(4) { if x & 0x80 != 0 { size = 0 }; size = size << 7 | Int(x & 0x7F) }
                r.removeLast(min(size, r.count))
            }
            if extra & 1 == 1, let l = r.last { r.removeLast(min(Int(l & 3) + 1, r.count)) }
            out += pack == 1 ? r : unpack(r)
            guard out.count <= Zip.most else { throw Unreadable.huge }
        }
        if code != 65001 { out = Array((String(data: Data(out), encoding: .windowsCP1252) ?? String(decoding: out, as: UTF8.self)).utf8) }
        var bs = Markup.html(out).blocks
        for i in bs.indices { bs[i].mark = nil }
        // 书名在第一条记录里；作者在扩展头里
        var b = divide(bs, stem)
        if isMobi {
            let a = h + u32(h + 84), m = u32(h + 88)
            if m > 0, m < 500, a + m <= d.count { b.title = String(decoding: d[a..<a + m], as: UTF8.self) }
            if u32(h + 128) & 0x40 != 0 {
                var p = h + 16 + head
                if u32(p) == 0x45585448 {
                    let k = u32(p + 8); p += 12
                    for _ in 0..<min(k, 200) { let t = u32(p), l = u32(p + 4); guard l >= 8, p + l <= d.count else { break }; if t == 100, b.author.isEmpty { b.author = String(decoding: d[(p + 8)..<(p + l)], as: UTF8.self) }; p += l }
                }
            }
        }
        return b
    }

    /// PalmDOC 的压法
    static func unpack(_ r: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [], i = 0
        out.reserveCapacity(4096)
        while i < r.count {
            let c = r[i]; i += 1
            switch c {
            case 0, 9...0x7F: out.append(c)
            case 1...8: let e = min(r.count, i + Int(c)); out += r[i..<e]; i = e
            case 0xC0...: out += [0x20, c ^ 0x80]
            default:
                guard i < r.count else { return out }
                let v = Int(c) << 8 | Int(r[i]), back = v >> 3 & 0x7FF; i += 1
                guard back > 0, back <= out.count else { return out }
                for _ in 0..<(v & 7) + 3 { out.append(out[out.count - back]) }
            }
        }
        return out
    }

    // MARK: PDF 抽出来的一页页

    private static let radicals: [Unicode.Scalar: Character] = Dictionary(uniqueKeysWithValues: zip("⻅⻉⻋⻓⻔⻙⻚⻛⻜⻝⻢⻥⻦⻨⻩⻬⻮⻰⻳⺟⺠⻁⻄⻆⻘⻤".unicodeScalars, "见贝车长门韦页风飞食马鱼鸟麦黄齐齿龙龟母民虎西角青鬼"))
    /// PDF 里常把「一小衣」存成长得一样的部首码，换回正常的字
    static func plain(_ s: String) -> String {
        guard s.unicodeScalars.contains(where: { (0x2E80...0x2FD5).contains($0.value) }) else { return s }
        return String(s.unicodeScalars.map { u -> String in
            guard (0x2E80...0x2FD5).contains(u.value) else { return String(Character(u)) }
            return radicals[u].map(String.init) ?? String(Character(u)).precomposedStringWithCompatibilityMapping
        }.joined())
    }

    /// 一页页的行 → 去掉页眉页脚和页码 → 连成一本。grouped：每行原来是否缩进已经写在行首的空格里
    static func pages(_ given: [[String]], _ stem: String) -> Draft {
        let ps = given.map { $0.map(plain) }
        func shape(_ s: String) -> String { String(s.filter { !$0.isWhitespace && !$0.isNumber }) }
        func number(_ s: String) -> Bool { let t = s.filter { !$0.isWhitespace && !"-—·.()（）/第页共".contains($0) }; return !t.isEmpty && t.count <= 5 && t.allSatisfy(\.isNumber) || t.isEmpty && !Tidy.blank(s) && s.count < 8 }
        // 头两行、末两行里，很多页都一样的是页眉页脚
        var seen: [String: Int] = [:]
        for p in ps { let t = p.filter { !Tidy.blank($0) }; for l in Set((t.prefix(2) + t.suffix(2)).map(shape)) where !l.isEmpty { seen[l, default: 0] += 1 } }
        let often = max(3, ps.count / 5)
        var lines: [String] = []
        for p in ps {
            let t = p.filter { !Tidy.blank($0) }
            var a = 0, z = t.count
            for _ in 0..<2 { if a < z, number(t[a]) || seen[shape(t[a]), default: 0] >= often { a += 1 }; if a < z, number(t[z - 1]) || seen[shape(t[z - 1]), default: 0] >= often { z -= 1 } }
            lines += t[a..<z]
        }
        var b = Draft(kind: Kind.pdf.rawValue)
        (b.title, b.author) = names(stem)
        b.chapters = Tidy.chapters(lines)
        return b
    }
}
