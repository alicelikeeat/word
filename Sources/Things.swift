import Foundation

/// 书里不是字的东西：图、代替字的小图、注释、表格。
/// 每一样在正文里占一个字的位置，码位里写着它是第几样，所以跟着那一段走：排版、撤回、拆段、存盘都不会丢，也不会错位
struct Thing: Codable, Equatable {
    enum Kind: String, Codable { case figure, glyph, note, table, media }
    var kind: Kind
    /// 图在书的文件夹里叫什么；刚读进来时是它在 EPUB 里的路径
    var file = ""
    var w = 0, h = 0
    /// 图的说明、注释的字、放不了的东西叫什么
    var text = ""
    var rows: [[String]]?
}

enum Things {
    /// 一本书的这些东西，和图放在哪里
    final class Bag {
        let list: [Thing], folder: URL, cover: URL?
        init(_ l: [Thing], _ f: URL, cover: Int? = nil) {
            list = l; folder = f
            self.cover = cover.flatMap { l.indices.contains($0) && !l[$0].file.isEmpty ? f.appendingPathComponent(l[$0].file) : nil }
        }
    }

    /// 第 15 面私用区：从这里数起，第几个码位就是第几样东西
    static let base: UInt32 = 0xF0000, most = 0xFF00
    /// 第 16 面：几个看不见的记号。加粗从哪里到哪里；写在一段最前面的，说这一段是小标题还是引文
    static let boldOn: Character = "\u{100000}", boldOff: Character = "\u{100001}", head: Character = "\u{100002}", quote: Character = "\u{100003}"
    /// 读一个文件时临时占位用的
    static let raw: UInt32 = 0x100100

    static func char(_ n: Int) -> Character { Character(Unicode.Scalar(base + UInt32(min(n, most)))!) }
    static func index(_ c: Character) -> Int? { c.unicodeScalars.first.flatMap { $0.value >= base && $0.value <= base + UInt32(most) ? Int($0.value - base) : nil } }
    static func special(_ u: Unicode.Scalar) -> Bool { u.value >= base }
    static func special(_ c: Character) -> Bool { c.unicodeScalars.first.map { $0.value >= base } ?? false }
    /// 看不见、不占地方的记号
    static func silent(_ c: Character) -> Bool { c.unicodeScalars.first.map { (0x100000...0x100003).contains($0.value) } ?? false }

    /// 有没有占位的。这两面的字写成 UTF-8 都是 F3、F4 开头，一个字节一个字节地看最快
    static func any(_ s: some StringProtocol) -> Bool { s.utf8.contains { $0 >= 0xF3 } }

    /// 这一段是小标题还是引文；开头的空行不算
    static func look(_ s: some Sequence<Character>) -> Character? {
        for c in s { if c == "\n" { continue }; return c == head || c == quote ? c : nil }
        return nil
    }
    /// 一段里只有图、表格，没有字
    static func only(_ s: some StringProtocol) -> Bool {
        guard self.any(s) else { return false }
        var any = false
        for u in s.unicodeScalars { if special(u) { any = true } else if !u.properties.isWhitespace { return false } }
        return any
    }
    /// 原文里自己造的字码落在这两面上的，去掉，免得认错
    static func bare(_ s: String) -> String {
        guard any(s) else { return s }
        var o = String.UnicodeScalarView(); o.append(contentsOf: s.unicodeScalars.lazy.filter { !special($0) }); return String(o)
    }
    /// 拷贝出去、交给 AI、念给人听：换成字
    static func words(_ s: some Sequence<Character>, _ things: [Thing], spoken: Bool = false) -> String {
        var o = ""
        for c in s {
            guard special(c) else { o.append(c); continue }
            guard let n = index(c), things.indices.contains(n) else { continue }
            let t = things[n]
            switch t.kind {
            case .glyph: o += t.text.isEmpty ? "□" : t.text
            case .figure: if spoken { o += t.text.isEmpty ? "图" : "图：" + t.text }
            case .note: if spoken { o += "（注）" }
            case .table: o += (t.rows ?? []).map { $0.joined(separator: "\t") }.joined(separator: "\n")
            case .media: if spoken { o += t.text }
            }
        }
        return o
    }

    /// 从文件头上量一张图有多大。认不出来就是 nil
    static func size(_ d: [UInt8]) -> (w: Int, h: Int, ext: String)? {
        func b(_ i: Int) -> Int { i < d.count ? Int(d[i]) : 0 }
        func be2(_ i: Int) -> Int { b(i) << 8 | b(i + 1) }
        func le2(_ i: Int) -> Int { b(i) | b(i + 1) << 8 }
        guard d.count > 30 else { return nil }
        func ok(_ w: Int, _ h: Int, _ e: String) -> (w: Int, h: Int, ext: String)? { w > 0 && h > 0 && w < 40000 && h < 40000 ? (w, h, e) : nil }
        if d.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return ok(be2(16) << 16 | be2(18), be2(20) << 16 | be2(22), "png") }
        if d.starts(with: Array("GIF8".utf8)) { return ok(le2(6), le2(8), "gif") }
        if d.starts(with: [0x42, 0x4D]) { return ok(le2(18), le2(22), "bmp") }
        if d.starts(with: Array("RIFF".utf8)), d[8..<12].elementsEqual("WEBP".utf8) {
            switch String(decoding: d[12..<16], as: UTF8.self) {
            case "VP8 ": return ok(le2(26) & 0x3FFF, le2(28) & 0x3FFF, "webp")
            case "VP8L": let v = b(21) | b(22) << 8 | b(23) << 16 | b(24) << 24; return ok((v & 0x3FFF) + 1, (v >> 14 & 0x3FFF) + 1, "webp")
            case "VP8X": return ok((b(24) | b(25) << 8 | b(26) << 16) + 1, (b(27) | b(28) << 8 | b(29) << 16) + 1, "webp")
            default: return nil
            }
        }
        if d.starts(with: [0xFF, 0xD8]) {
            var i = 2, turned = false
            while i + 9 < d.count {
                guard d[i] == 0xFF else { i += 1; continue }
                let m = d[i + 1]
                if m == 0xFF { i += 1; continue }
                if m == 0xD8 || m == 0x01 || (0xD0...0xD7).contains(m) { i += 2; continue }
                let n = be2(i + 2)
                if m == 0xE1, let o = orientation(d, i + 4, n) { turned = o >= 5 }
                if (0xC0...0xCF).contains(m), m != 0xC4, m != 0xC8, m != 0xCC { return turned ? ok(be2(i + 5), be2(i + 7), "jpg") : ok(be2(i + 7), be2(i + 5), "jpg") }
                guard n >= 2 else { return nil }
                i += 2 + n
            }
        }
        return nil
    }

    /// 照片里记着拿相机的方向，横竖可能要对调
    private static func orientation(_ d: [UInt8], _ at: Int, _ n: Int) -> Int? {
        guard at + 14 < d.count, n > 14, d[at..<at + 4].elementsEqual("Exif".utf8) else { return nil }
        let t = at + 6, little = d[t] == 0x49
        func v2(_ i: Int) -> Int { i + 1 < d.count ? (little ? Int(d[i]) | Int(d[i + 1]) << 8 : Int(d[i]) << 8 | Int(d[i + 1])) : 0 }
        let ifd = t + (little ? v2(t + 4) : v2(t + 6)), count = v2(ifd)
        for k in 0..<min(count, 64) where v2(ifd + 2 + k * 12) == 0x0112 { return v2(ifd + 2 + k * 12 + 8) }
        return nil
    }

    /// 矢量图写着的大小
    static func vector(_ d: [UInt8]) -> (w: Int, h: Int)? {
        var out: (w: Int, h: Int)?
        Markup.scan(Array(d.prefix(20000))) { e in
            guard out == nil, case .open("svg", let a) = e else { return }
            func num(_ s: String?) -> Double? { guard let s, !s.contains("%") else { return nil }; return Double(s.prefix { $0.isNumber || $0 == "." }) }
            let box = (a["viewbox"] ?? "").split { $0 == " " || $0 == "," }.compactMap { Double($0) }
            let w = num(a["width"]) ?? (box.count == 4 ? box[2] : 300), h = num(a["height"]) ?? (box.count == 4 ? box[3] : 200)
            if w >= 1, h >= 1, w < 20000, h < 20000 { out = (Int(w), Int(h)) }
        }
        return out
    }
}

/// 图从哪里取。读书时先记着路径，上架时才一张张搬过去，不会一起堆在内存里
struct Source: Equatable {
    let read: @Sendable (String) throws -> [UInt8]
    static func == (a: Source, b: Source) -> Bool { true }
}
