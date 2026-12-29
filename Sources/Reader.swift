import Foundation

/// 读进来的一本书，还没放到纸上
struct Draft: Equatable {
    var title = "", author = ""
    /// 从什么格式来的，说给人听
    var kind = ""
    var chapters: [Chapter] = []
    var notice: String?
    /// 图、注释、表格，正文里按编号占着位置；图还在原来的文件里，上架时才搬
    var things: [Thing] = []
    var source: Source?
    /// 封面在 things 里是第几样
    var cover: Int?
    var count: Int { chapters.reduce(0) { $0 + $1.lines.reduce(0) { $0 + $1.filter { !$0.isWhitespace && !Things.special($0) }.count } } }
    /// 说给人听：带来了什么
    var extras: String {
        let n = Dictionary(grouping: things, by: \.kind).mapValues(\.count)
        return [(Thing.Kind.figure, "图"), (.note, "注释"), (.table, "表")].compactMap { k, w in n[k].map { "\($0) \(k == .note ? "条" : "张")\(w)" } }.joined(separator: "，")
    }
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
            if f.lines.filter({ !Tidy.blank($0) }).allSatisfy({ l in !l.contains { Things.index($0) != nil } && known.contains(key(l)) }) { b.chapters.removeFirst() }
        }
        b.chapters = b.chapters.filter { !$0.lines.allSatisfy(Tidy.blank) || !$0.title.isEmpty }
        if b.things.isEmpty { for i in b.chapters.indices { b.chapters[i].lines = b.chapters[i].lines.map(Things.bare) } }
        guard b.count > 0 || !b.things.isEmpty else { throw Unreadable.empty }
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
    static func divide(_ blocks: [Markup.Block], _ stem: String, rich: Bool = false) -> Draft {
        var b = Draft()
        (b.title, b.author) = names(stem)
        var bs = blocks
        // 开头唯一的一个大标题是书名
        let top = bs.filter { $0.level > 0 }.map(\.level).min() ?? 0
        if top > 0, bs.filter({ $0.level == top }).count == 1, let i = bs.firstIndex(where: { $0.level > 0 }), bs[i].level == top, bs[..<i].allSatisfy({ Tidy.blank($0.text) }), bs.contains(where: { $0.level > top }) {
            b.title = Tidy.trim(Things.bare(bs[i].text)); bs.remove(at: i)
        }
        let levels = Set(bs.map(\.level)).subtracting([0]).sorted()
        guard let l = levels.first(where: { l in bs.filter { $0.level == l }.count >= 2 }) ?? levels.first else {
            b.chapters = Tidy.chapters(bs.flatMap { $0.text.contains("\n") ? [$0.text] : [$0.text] })
            return b
        }
        var cur = Chapter(title: ""), part: String?
        for x in bs {
            let keep = rich ? String(x.text.filter { Things.index($0) != nil }) : ""
            if x.level > 0, x.level <= l, !rich || !Things.only(x.text) {
                if !cur.lines.allSatisfy(Tidy.blank) { b.chapters.append(cur) }
                let t = Tidy.trim(rich ? Things.bare(x.text) : x.text).replacingOccurrences(of: "\n", with: " ")
                if x.level < l { part = t; cur = Chapter(title: t) } else { cur = Chapter(title: t, part: part) }
                if !keep.isEmpty { cur.lines.append(keep) }
            } else { cur.lines.append(rich && x.level > 0 && !Things.only(x.text) && Things.look(x.text) == nil ? String(Things.head) + x.text : x.text) }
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
        if h.isEmpty { return from }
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
        var b = Draft(), items: [String: (href: String, kind: String, props: String)] = [:], spine: [String] = [], aside: [String] = [], cover: String?, ncx: String?, reading = ""
        Markup.scan(try z.read(opf)) { e in
            switch e {
            case .open(let n, let a):
                reading = n
                if n == "item", let id = a["id"], let h = a["href"] { items[id] = (resolve(h, from: opf), a["media-type"] ?? "", a["properties"] ?? "") }
                if n == "itemref", let id = a["idref"] { if a["linear"] != "no" { spine.append(id) } else { aside.append(id) } }
                if n == "meta", a["name"] == "cover" { cover = a["content"] }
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
        // 纸书的页码：EPUB 3 写在 nav 里，EPUB 2 写在 toc.ncx 里
        var leaves: [Mark] = []
        for h in [items.values.first(where: { $0.props.split(separator: " ").contains("nav") })?.href, ncx.flatMap({ items[$0]?.href })] where leaves.isEmpty { if let h, let d = try? z.read(h) { leaves = paper(d, h) } }
        // 先把每个文件拆成一段段，图和注释占着位置；spine 里标了 linear=no 的多半是注释，正文读完了再说
        var pages: [Page] = [], at: [String: Int] = [:]
        func add(_ href: String, _ main: Bool) {
            guard at[href] == nil, let n = z.find(href), let d = try? z.read(n), let u = try? decode(d) else { return }
            var raws: [Markup.Raw]? = []
            let bs = Markup.html(u, raws: &raws).blocks
            at[href] = pages.count; pages.append(Page(href: href, blocks: bs, raws: raws ?? [], main: main))
        }
        for id in spine { if let it = items[id], it.kind.contains("html") || it.kind.isEmpty, !it.props.split(separator: " ").contains("nav") { add(it.href, true) } }
        for id in aside { if let it = items[id], it.kind.contains("html") { add(it.href, false) } }
        guard pages.contains(where: { $0.main && !$0.blocks.isEmpty }) else { throw Unreadable("这本 EPUB 里没有读得出来的字") }
        let made = settle(&pages, at, z)
        b.things = made
        if !made.isEmpty { b.source = Source { try z.read($0) } }
        let face = items.values.first { $0.props.split(separator: " ").contains("cover-image") }?.href ?? cover.flatMap { items[$0]?.href }
        if let f = face, let n = z.find(f), let d = try? z.read(n), let s = Things.size(d) {
            b.cover = b.things.firstIndex { $0.file == n && $0.kind == .figure } ?? b.things.count
            if b.cover == b.things.count { b.things.append(Thing(kind: .figure, file: n, w: s.w, h: s.h)); b.source = Source { try z.read($0) } }
        }
        // 目录里有子目的那一条，是下面几章的卷名
        var all: [Markup.Block] = [], heads: [Int: Mark] = [:], sheets: [Int: String] = [:]
        for p in pages where p.main {
            let bs = p.blocks.map { x -> Markup.Block in var x = x; if x.quote, !Things.only(x.text) { x.text = String(Things.quote) + x.text }; return x }, from = all.count
            all += bs
            for m in leaves where m.file == p.href { if let a = m.anchor, let at = bs.firstIndex(where: { $0.mark == a }) ?? bs.firstIndex(where: { $0.ids.contains(a) }) { sheets[from + at] = m.title } else if m.anchor == nil, !bs.isEmpty { sheets[from] = m.title } }
            for m in marks where m.file == p.href {
                let at = m.anchor.flatMap { a in bs.firstIndex { $0.mark == a } ?? bs.firstIndex { $0.ids.contains(a) } } ?? 0
                if heads[from + at] == nil || heads[from + at]!.part == nil && m.part != nil { heads[from + at] = m }      // 卷名和头一章在同一处，听那一章的
            }
        }
        guard !all.isEmpty else { throw Unreadable.empty }
        /// 比字的时候不算图和记号
        func key(_ s: String) -> String { String(s.filter { !$0.isWhitespace && !Things.special($0) }) }
        func plain(_ s: String) -> String { Tidy.trim(Things.bare(s)) }
        if heads.count < 2 {
            let d = divide(all.map { Markup.Block(level: $0.level, text: $0.text) }, stem, rich: true)
            if d.chapters.count > heads.count || heads.isEmpty { b.chapters = d.chapters; if b.title.isEmpty { b.title = d.title }; return b }
        }
        var cur = Chapter(title: ""), left = "", weight = 0, counted = 0
        func push() { if !cur.lines.allSatisfy(Tidy.blank) { b.chapters.append(cur) } }
        for (i, x) in all.enumerated() {
            if let m = heads[i] { push(); cur = Chapter(title: m.title, part: m.part); left = key(m.title); weight = 0; counted = 0 }
            while counted < cur.lines.count { weight += Folio.weigh(cur.lines[counted]); counted += 1 }
            if let l = sheets[i] { cur.folios.removeAll { $0.at == weight }; cur.folios.append(.init(at: weight, label: l)) }
            // 正文开头又写了一遍题目，可能分成两行写。题目上带着的图和注释留下来，放到正文头上
            let t = key(x.text), keep = String(x.text.filter { Things.index($0) != nil })
            func rest() { if !keep.isEmpty { cur.lines.append(keep) } }
            let fresh = cur.lines.allSatisfy { Things.only($0) }
            if !left.isEmpty, fresh, !t.isEmpty, left.hasPrefix(t) { left = String(left.dropFirst(t.count)); rest(); continue }
            if !left.isEmpty, fresh, x.level > 0, t.contains(key(cur.title)) || Tidy.heading(plain(x.text)) != nil, x.text.count <= 40 { cur.title = plain(x.text).replacingOccurrences(of: "\n", with: " "); left = ""; rest(); continue }
            if t.isEmpty, fresh { cur.lines.append(x.text); continue }
            left = ""
            // 题目上的注释号写在头一段前面，不单独占一行
            if x.level == 0, let l = cur.lines.last, !t.isEmpty, l.allSatisfy({ c in Things.index(c).map { b.things[$0].kind == .note } ?? false }) {
                cur.lines[cur.lines.count - 1] = x.text.first == Things.quote ? String(Things.quote) + l + x.text.dropFirst() : l + x.text; continue
            }
            cur.lines.append(x.level > 0 && !Things.only(x.text) && Things.look(x.text) == nil ? String(Things.head) + x.text : x.text)
        }
        push()
        return b
    }

    private struct Page { let href: String; var blocks: [Markup.Block]; let raws: [Markup.Raw]; let main: Bool }

    /// 占着位置的一样样认出来：注释找到它的字，图量好大小，分清是插图还是代替字的小图
    private static func settle(_ pages: inout [Page], _ at: [String: Int], _ z: Zip) -> [Thing] {
        var things: [Thing] = [], known: [String: Int] = [:], notes: [String: Int] = [:], gone = Set<[Int]>(), swap: [[Int]: String] = [:]
        func raw(_ c: Character) -> Int? { c.unicodeScalars.first.flatMap { $0.value >= Things.raw ? Int($0.value - Things.raw) : nil } }
        func put(_ t: Thing) -> String { guard things.count < Things.most else { return t.text }; things.append(t); return String(Things.char(things.count - 1)) }
        func target(_ href: String, _ from: String) -> (page: Int, id: String)? {
            let p = href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard p.count == 2, !p[1].isEmpty else { return nil }
            return at[p[0].isEmpty ? from : resolve(p[0], from: from)].map { ($0, p[1].removingPercentEncoding ?? p[1]) }
        }
        var index: [Int: [String: [Int]]] = [:]                              // 每个文件里，哪个编号罩着哪几段
        func blocks(_ p: Int, _ id: String) -> [Int] {
            if index[p] == nil { var m: [String: [Int]] = [:]; for (i, b) in pages[p].blocks.enumerated() { for x in Set(b.ids) { m[x, default: []].append(i) } }; index[p] = m }
            return index[p]![id] ?? []
        }
        let order = pages.indices.sorted { (pages[$0].main ? 0 : 1, $0) < (pages[$1].main ? 0 : 1, $1) }

        // 一、注释。读到一个记号，去它指的地方看看是不是注释；是，就把那几段收进来，正文里不再重复
        for p in order {
            for (i, b) in pages[p].blocks.enumerated() where !gone.contains([p, i]) {
                for c in b.text {
                    guard let r = raw(c), case .ref(let href, let label, let sure, let icon) = pages[p].raws[r] else { continue }
                    if href.isEmpty { swap[[p, r]] = put(Thing(kind: .note, text: label)); continue }                    // 注释就写在说明里
                    func back() { swap[[p, r]] = icon.map { String(Character(Unicode.Scalar(Things.raw + UInt32($0))!)) } ?? label }
                    guard let t = target(href, pages[p].href) else { back(); continue }
                    let name = "\(t.page)#\(t.id)"
                    if let n = notes[name] { swap[[p, r]] = String(Things.char(n)); continue }
                    let found = blocks(t.page, t.id).filter { !gone.contains([t.page, $0]) }
                    guard !found.isEmpty, found.count <= 12, !(t.page == p && found.contains(i)) else { back(); continue }
                    let bs = found.map { pages[t.page].blocks[$0] }, whole = bs.map(\.text).joined(separator: "\n"), hints = bs[0].hints
                    guard whole.count <= 4000, !bs.contains(where: { $0.level > 0 }) else { back(); continue }
                    // 凭什么说它是注释：书自己这么写着，或者它也指回来，或者开头是同一个记号
                    let says = ["footnote", "endnote", "rearnote", "doc-note", "duokan"].contains { hints.contains($0) } || hints.split(separator: " ").contains { $0.contains("note") || $0.hasPrefix("fn") || $0.contains("zhu") }
                    let returns = whole.contains { d in raw(d).map { if case .ref(let h, _, _, _) = pages[t.page].raws[$0], let o = target(h, pages[t.page].href) { return o.page == p && b.ids.contains(o.id) }; return false } ?? false }
                    func digits(_ s: some StringProtocol) -> String { String(s.filter { $0.isNumber || "*＊†注".contains($0) }) }
                    let first = whole.first { !Things.silent($0) }, shown = first.flatMap(raw).flatMap { n -> String? in if case .ref(_, let l, _, _) = pages[t.page].raws[n] { return l }; return nil } ?? String(Tidy.trim(Things.bare(whole)).prefix(6))
                    let same = !digits(label).isEmpty && digits(shown).hasPrefix(digits(label))
                    guard says && (sure || returns || same || icon != nil) || returns || sure && same else { back(); continue }
                    // 注释里面的记号是用来跳回去的，去掉
                    var text = "", n = 0
                    // 列表里数出来的「1. 」不是注释自己的字
                    let own = bs.map { b in b.text.first == Things.boldOff ? String(b.text.drop { $0 != " " }.dropFirst()) : b.text }.joined(separator: "\n")
                    for d in own {
                        guard Things.special(d) else { text.append(d); continue }
                        if let k = raw(d) { if case .image(_, let alt, _) = pages[t.page].raws[k] { text += alt.isEmpty ? "□" : alt } else if case .ref(_, let l, _, _) = pages[t.page].raws[k], n > 0, !l.isEmpty, !returns { text += l } }
                        n += 1
                    }
                    text = Tidy.trim(text.replacingOccurrences(of: "↩︎", with: "").replacingOccurrences(of: "↩", with: ""))
                    if same, let e = lead(text, digits(label)) { text = Tidy.trim(text.dropFirst(e)) }
                    guard !text.isEmpty else { back(); continue }
                    swap[[p, r]] = put(Thing(kind: .note, text: text)); notes[name] = things.count - 1
                    for f in found { gone.insert([t.page, f]) }
                }
            }
        }

        // 二、图和表格
        for p in order where pages[p].main {
            var out: [Markup.Block] = []
            for (i, b) in pages[p].blocks.enumerated() where !gone.contains([p, i]) {
                var text = "", after: [String] = []
                let alone = b.text.allSatisfy { Things.special($0) || $0.isWhitespace } && b.text.filter { raw($0) != nil }.count == 1
                func write(_ c: Character) {
                    guard let r = raw(c) else { text.append(c); return }
                    switch pages[p].raws[r] {
                    case .table(let rows): text += put(Thing(kind: .table, rows: rows))
                    case .media(let t): text += put(Thing(kind: .media, text: t))
                    case .ref(_, let label, _, let icon):
                        if let s = swap[[p, r]] { if s.count == 1, let k = raw(s.first!), k != r { write(s.first!) } else { text += s } }
                        else if let k = icon { write(Character(Unicode.Scalar(Things.raw + UInt32(k))!)) } else { text += label }
                    case .image(let src, let alt, let hints):
                        guard let n = z.find(resolve(src, from: pages[p].href)) else { text += alt; return }
                        func big(_ w: Int, _ h: Int) -> Bool { !(h <= 72 && w <= h * 4 || !alone && (hints.contains("gaiji") || hints.contains("inline") || hints.contains("em;")) && w <= h * 4) }
                        if let k = known[n] { let t = things[k]; if t.kind == .figure, !alone { after.append(String(Things.char(k))) } else { text.append(Things.char(k)) }; return }
                        guard let d = try? z.read(n), let s = Things.size(d).map({ (w: $0.w, h: $0.h) }) ?? (n.lowercased().hasSuffix("svg") ? Things.vector(d) : nil) else { text += alt; return }
                        guard s.w > 3, s.h > 3 else { return }                                                          // 一个点的图是拿来占位子的
                        let t = Thing(kind: big(s.w, s.h) ? .figure : .glyph, file: n, w: s.w, h: s.h, text: alt), k = put(t)
                        known[n] = things.count - 1
                        if t.kind == .figure, !alone { after.append(k) } else { text += k }
                    }
                }
                for c in b.text { write(c) }
                var x = b; x.text = text
                if x.text.contains(where: { !$0.isWhitespace && !Things.silent($0) }) { out.append(x) }
                else if let m = b.mark, !after.isEmpty { after[0] = after[0]; out.append(Markup.Block(text: after.removeFirst(), mark: m, ids: b.ids)) }
                out += after.map { Markup.Block(text: $0, ids: b.ids) }
            }
            pages[p].blocks = out
        }
        return things
    }

    /// 注释开头自己又写了一遍的记号，占几个字
    private static func lead(_ s: String, _ mark: String) -> Int? {
        let c = Array(s)
        var i = 0, got = ""
        while i < c.count, i < 8, c[i].isNumber || "[]［］()（）〔〕【】*＊†注.．、:： ".contains(c[i]) { if c[i].isNumber || "*＊†注".contains(c[i]) { got.append(c[i]) }; i += 1 }
        return got == mark ? i : nil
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

    /// 纸书的页码：nav 里的 page-list，或者 toc.ncx 里的 pageList
    private static func paper(_ d: [UInt8], _ from: String) -> [Mark] {
        var out: [Mark] = [], on = false, href: String?, text = "", inText = false
        func add() {
            let t = Tidy.trim(text), p = (href ?? "").split(separator: "#", maxSplits: 1).map(String.init)
            if let f = p.first, !t.isEmpty, t.count <= 8 { out.append(Mark(title: t, part: nil, file: resolve(f, from: from), anchor: p.count > 1 ? p[1].removingPercentEncoding ?? p[1] : nil)) }
            href = nil; text = ""
        }
        Markup.scan(d) { e in
            switch e {
            case .open(let n, let a):
                if n == "nav" { on = (a["epub:type"] ?? "").contains("page-list") || (a["role"] ?? "").contains("doc-pagelist") }
                if n == "pagelist" { on = true }
                guard on else { return }
                if n == "a" { href = a["href"]; text = ""; inText = true }
                if n == "text" { text = ""; inText = true }
                if n == "content" { href = a["src"] }
            case .close(let n):
                if on, n == "a" || n == "pagetarget" { add(); inText = false }
                if n == "text" { inText = false }
                if n == "nav" || n == "pagelist" { on = false }
            case .text(let t): if on, inText { text += t }
            }
        }
        return out.count >= 3 ? out : []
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
