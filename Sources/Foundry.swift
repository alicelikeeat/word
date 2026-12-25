import CoreText
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 自己的字体：导进来的字体文件，和苹果那里用到才下载的中文字体。
/// 文件放在「文件」App 看得见的「字体」文件夹里，只在这部手机上，App 自带的一款也不动
enum Foundry {
    /// 一款自己的字体。量出来的几个数存着，下回打开不用再量
    struct Card: Codable, Equatable {
        var id: String, name: String, ps: String, file: String
        /// 常用字里有几个；字面多大、笔画多粗，按字号 100 算
        var have: Int, face: Double, stroke: Double
        /// 用不用毛笔墨
        var brush: Bool
        /// 拍照拓来的：缺的字先从这几款里借，最像的排前面
        var near: [String]? = nil
        /// 苹果那里下载的：文件归系统管，这里只记着是哪一款、哪一路
        var kind: String? = nil
        /// 原来的字写得有多大小不匀（手写的大，碑帖和招牌小）：借来的字也跟着不匀
        var sway: Double? = nil
        var apple: Bool { kind != nil }
    }

    enum Trouble: LocalizedError {
        case notFont, noHan, same(String), full, broken
        var errorDescription: String? {
            switch self {
            case .notFont: "这不是字体文件，要 TTF、OTF 或 TTC"
            case .noHan: "这款字体里没有汉字"
            case .same(let n): "\(n)已经有了"
            case .full: "自己的字体最多放 40 款，先删掉几款"
            case .broken: "这个字体文件坏了，打不开"
            }
        }
    }

    static let types: [UTType] = [.font] + ["public.truetype-ttf-font", "public.opentype-font", "public.truetype-collection-font"].compactMap { UTType($0) } + [.data]
    static let exts: Set<String> = ["ttf", "otf", "ttc", "otc"]
    static let most = 40
    nonisolated(unsafe) static var folder = URL.documentsDirectory.appending(path: "字体")
    private static var list: URL { folder.appending(path: "目录.json") }
    nonisolated(unsafe) private(set) static var cards: [Card] = []
    /// 字体换过几轮：排好的字按这个认旧
    nonisolated(unsafe) static var turn = 0

    /// 国标一级常用字，3755 个：一款字体能不能拿来排正文，数它有几个
    static let common: [UniChar] = {
        let e = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        var b = [UInt8]()
        for h in UInt8(0xB0)...0xD7 { for l in UInt8(0xA1)...(h == 0xD7 ? 0xF9 : 0xFE) { b += [h, l] } }
        return Array((String(data: Data(b), encoding: String.Encoding(rawValue: e)) ?? "").utf16)
    }()

    static func coverage(_ f: CTFont) -> Int {
        var g = [CGGlyph](repeating: 0, count: common.count)
        CTFontGetGlyphsForCharacters(f, common, &g, common.count)
        return g.reduce(0) { $0 + ($1 == 0 ? 0 : 1) }
    }

    /// 开 App 时认一遍：目录里的都登记上，用户自己拷进文件夹的也收进来
    static func load() {
        cards = (try? JSONDecoder().decode([Card].self, from: Data(contentsOf: list))) ?? []
        cards = cards.filter { $0.apple || register(folder.appending(path: $0.file)) }
        let known = Set(cards.map(\.file))
        for u in files() where !known.contains(u.lastPathComponent) { cards += (try? read(u)) ?? [] }
    }

    private static func files() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []).filter { exts.contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    nonisolated(unsafe) private static var signed: Set<String> = []
    @discardableResult private static func register(_ u: URL) -> Bool {
        guard !signed.contains(u.path) else { return true }
        guard FileManager.default.fileExists(atPath: u.path) else { return false }
        var e: Unmanaged<CFError>?
        let ok = CTFontManagerRegisterFontsForURL(u as CFURL, .process, &e)
        let code = e.map { CFErrorGetCode($0.takeRetainedValue()) }
        if ok || code == CTFontManagerError.alreadyRegistered.rawValue { signed.insert(u.path); return true }
        return false
    }

    /// 一个文件里有几款（TTC）就认几款，没有汉字的不要
    private static func read(_ u: URL) throws -> [Card] {
        guard let ds = CTFontManagerCreateFontDescriptorsFromURL(u as CFURL) as? [CTFontDescriptor], !ds.isEmpty else { throw Trouble.broken }
        let taken = Set(cards.map(\.ps) + Multiverse.builtin.map(\.ps)); var twin: String?
        let fs = ds.map { CTFontCreateWithFontDescriptor($0, 100, nil) }.filter { f in
            let ps = CTFontCopyPostScriptName(f) as String
            if taken.contains(ps) { twin = title(f); return false }
            return true
        }
        let good = fs.map { ($0, coverage($0)) }.filter { $0.1 >= 1 }
        guard !good.isEmpty else { if let twin, fs.isEmpty { throw Trouble.same(twin) }; throw Trouble.noHan }
        guard register(u) else { throw Trouble.broken }
        return good.map { f, n in
            let m = measure(f), ps = CTFontCopyPostScriptName(f) as String
            return Card(id: "own-" + ps, name: title(f), ps: ps, file: u.lastPathComponent, have: n, face: m.face, stroke: m.stroke, brush: m.brushy)
        }
    }

    private static func title(_ f: CTFont) -> String {
        let zh = CTFontCopyLocalizedName(f, kCTFontFullNameKey, nil) as String? ?? CTFontCopyFullName(f) as String
        return String(zh.prefix(14))
    }

    /// 导进来：先看清楚能用，再挪进文件夹。回来新加的几款
    static func add(_ u: URL) throws -> [Card] {
        guard cards.count < most else { throw Trouble.full }
        guard exts.contains(u.pathExtension.lowercased()) || ((try? FileHandle(forReadingFrom: u).read(upToCount: 4)).map { [Data([0, 1, 0, 0]), Data("OTTO".utf8), Data("ttcf".utf8), Data("true".utf8)].contains($0) } ?? false) else { throw Trouble.notFont }
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let ext = exts.contains(u.pathExtension.lowercased()) ? u.pathExtension.lowercased() : "ttf", stem = String(u.deletingPathExtension().lastPathComponent.prefix(60))
        var to = folder.appending(path: "\(stem).\(ext)"), n = 2
        while fm.fileExists(atPath: to.path) { to = folder.appending(path: "\(stem) \(n).\(ext)"); n += 1 }
        try fm.copyItem(at: u, to: to)
        do {
            let new = try read(to)
            cards = new + cards; save(); refresh()
            return new
        } catch { try? fm.removeItem(at: to); throw error }
    }

    static func save() { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try? JSONEncoder().encode(cards).write(to: list, options: .atomic) }
    static func refresh() { turn += 1; Multiverse.reloadFaces() }

    // MARK: 拍照拓来的

    /// 挑两个照片里的字当招牌
    static func show(_ id: String) -> String { rubbed(id).map { $0.marks.prefix(2).map(\.char).joined() } ?? "山水" }
    private static func rub(_ id: String) -> URL { folder.appending(path: id + ".拓字.json") }
    static func rubbed(_ id: String) -> Rub? { try? JSONDecoder().decode(Rub.self, from: Data(contentsOf: rub(id))) }

    /// 描好的字做成一款字体；into 是往那一款里添。换过的字体要换个新名字登记，不然系统还拿旧的画
    static func keep(_ marks: [Rub.Mark], near: [String], name: String, into: String?) throws -> String {
        guard into != nil || cards.count < most else { throw Trouble.full }
        let stamp = String(Int(Date().timeIntervalSince1970), radix: 36) + String(UInt32.random(in: 0...0xFFFFF), radix: 36), old = cards.first { $0.id == into }, id = old?.id ?? "own-rub-" + stamp
        var r = into.flatMap(rubbed) ?? Rub(marks: []); r.take(marks)
        let ps = "WordOwn-" + stamp, file = id + "-" + stamp + ".ttf", u = folder.appending(path: file)
        guard let d = r.font(ps) else { throw Trouble.broken }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try d.write(to: u); try JSONEncoder().encode(r).write(to: rub(id), options: .atomic)
        guard register(u), let f = (CTFontManagerCreateFontDescriptorsFromURL(u as CFURL) as? [CTFontDescriptor])?.first.map({ CTFontCreateWithFontDescriptor($0, 100, nil) }) else { throw Trouble.broken }
        let real = CTFontCopyPostScriptName(f) as String, m = measure(f, r.marks.map(\.char))
        let c = Card(id: id, name: old?.name ?? name, ps: real, file: file, have: coverage(f), face: m.face, stroke: m.stroke, brush: old?.brush ?? true, near: near.isEmpty ? old?.near : near, sway: sway(f, r.marks.map(\.char)))
        if let old { CTFontManagerUnregisterFontsForURL(folder.appending(path: old.file) as CFURL, .process, nil); try? FileManager.default.removeItem(at: folder.appending(path: old.file)) }
        cards.removeAll { $0.id == id }; cards.insert(c, at: 0)
        save(); refresh()
        return id
    }

    /// 删掉一款；同一个文件里的几款一起走
    static func remove(_ id: String) {
        guard let c = cards.first(where: { $0.id == id }) else { return }
        if c.apple { cards.removeAll { $0.id == id }; save(); return refresh() }
        let u = folder.appending(path: c.file)
        cards.removeAll { $0.file == c.file }
        CTFontManagerUnregisterFontsForURL(u as CFURL, .process, nil); signed.remove(u.path)
        try? FileManager.default.removeItem(at: u); try? FileManager.default.removeItem(at: rub(id))
        save(); refresh()
    }

    static func flip(_ id: String) { guard let i = cards.firstIndex(where: { $0.id == id }) else { return }; cards[i].brush.toggle(); save(); refresh() }

    /// 每个字和文楷同一个字比大小，差得有多散
    static func sway(_ f: CTFont, _ chars: [String]) -> Double {
        let plain = CTFontCreateWithName(Face.kai as CFString, 100, nil)
        func big(_ f: CTFont, _ c: String) -> Double? {
            var u = Array(c.utf16), g = [CGGlyph](repeating: 0, count: u.count)
            guard CTFontGetGlyphsForCharacters(f, &u, &g, u.count), g[0] != 0 else { return nil }
            let b = CTFontGetBoundingRectsForGlyphs(f, .horizontal, g, nil, 1); return b.isEmpty ? nil : max(b.width, b.height)
        }
        let v = chars.compactMap { c in big(f, c).flatMap { a in big(plain, c).map { log(a / $0) } } }
        guard v.count >= 5 else { return 0 }
        let m = v.reduce(0, +) / Double(v.count); return (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(v.count)).squareRoot()
    }

    static func near(_ ps: String) -> [String] { cards.first { $0.ps == ps }?.near ?? [] }

    static var faces: [Face] {
        cards.map { c in
            Face(id: c.id, name: c.name, ps: c.ps, scale: scale(c.face), plain: c.near != nil || c.have >= 3000 && c.stroke < 12, kind: c.kind.flatMap(Face.Kind.init) ?? .own, body: "kai", brush: c.brush ? 0.24 : 0, near: c.near ?? [])
        }
    }

    /// 字面小的放大些，看上去和自带的一样大
    static func scale(_ face: Double) -> CGFloat { face > 0 ? min(1.4, max(0.9, 87 / face)) : 1 }

    // MARK: 苹果的中文字体，用到才下载

    /// 还没下的一款
    struct Shop: Identifiable, Equatable { let ps: String, name: String, kind: Face.Kind; var id: String { "apple-" + ps } }

    /// 这台手机的系统现在肯给哪些：问系统，不写死。繁简各有一份的只要简体，粗细几档的只要中间那档
    static func shop() -> [Shop] {
        let want = CTFontDescriptorCreateWithAttributes([kCTFontDownloadableAttribute: true] as CFDictionary)
        let all = CTFontDescriptorCreateMatchingFontDescriptors(want, nil) as? [CTFontDescriptor] ?? []
        var best: [String: (Shop, Int)] = [:]
        for d in all {
            guard let ps = CTFontDescriptorCopyAttribute(d, kCTFontNameAttribute) as? String, let kind = way(ps) else { continue }
            let langs = CTFontDescriptorCopyAttribute(d, kCTFontLanguagesAttribute) as? [String] ?? []
            guard langs.contains(where: { $0.hasPrefix("zh") }) else { continue }
            let family = CTFontDescriptorCopyAttribute(d, kCTFontFamilyNameAttribute) as? String ?? ps
            let name = CTFontDescriptorCopyLocalizedAttribute(d, kCTFontFamilyNameAttribute, nil) as? String ?? family
            let stem = trim(family), rank = (langs.contains { $0.hasPrefix("zh-Hans") } ? 10 : 0) + (ps.contains("Regular") || ps.contains("W5") ? 3 : ps.contains("Bold") || ps.contains("Light") ? 1 : 2)
            if best[stem].map({ $0.1 < rank }) ?? true { best[stem] = (Shop(ps: ps, name: trim(name), kind: kind), rank) }
        }
        let have = Set(cards.map(\.ps))
        return best.values.map(\.0).filter { !have.contains($0.ps) }.sorted { $0.ps < $1.ps }
    }
    private static func trim(_ s: String) -> String { ["-简", "-繁", "-港", "-澳", " SC", " TC", " HK", " MO", "-SC", "-TC", "（简）"].reduce(s) { $0.hasSuffix($1) ? String($0.dropLast($1.count)) : $0 } }
    /// 按名字归到哪一路；和自带的重样的黑体宋体不要
    static func way(_ ps: String) -> Face.Kind? {
        for (k, v) in [("Xingkai", Face.Kind.hand), ("LingWai", .hand), ("HanziPen", .hand), ("Libian", .li), ("Weibei", .li), ("Baoli", .li), ("BiauKai", .kai), ("STKaiti", .kai), ("Kaiti", .kai), ("Hannotate", .fun), ("WaWa", .fun), ("Yuppy", .fun), ("Yuanti", .print), ("Fangsong", .print), ("Lanting", .print), ("LTXH", .print), ("LTTH", .print), ("LTZH", .print)] where ps.localizedCaseInsensitiveContains(k) { return v }
        return nil
    }

    /// 让系统去拿。下过的不走网络，一眨眼就好
    static func fetch(_ ps: String, _ step: @escaping @Sendable (Double) -> Void) async -> Bool {
        await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            let want = CTFontDescriptorCreateWithAttributes([kCTFontNameAttribute: ps] as CFDictionary)
            CTFontDescriptorMatchFontDescriptorsWithProgressHandler([want] as CFArray, nil) { s, p in
                if s == .downloading, let x = (p as NSDictionary)[kCTFontDescriptorMatchingPercentage] as? Double { step(x) }
                // 成不成最后都会来这一下，只答一次
                if s == .didFinish { c.resume(returning: UIFont(name: ps, size: 12) != nil) }
                return true
            }
        }
    }

    /// 下好了，记进目录
    static func keep(_ s: Shop) -> String {
        let f = CTFontCreateWithName(s.ps as CFString, 100, nil), m = measure(f)
        cards.removeAll { $0.id == s.id }
        cards.insert(Card(id: s.id, name: s.name, ps: s.ps, file: "", have: coverage(f), face: m.face, stroke: m.stroke, brush: s.kind == .hand || s.kind == .kai || s.kind == .li, kind: s.kind.rawValue), at: 0)
        save(); refresh()
        return s.id
    }

    // MARK: 量

    /// 写十几个字，量字面多大、笔画多粗，再看粗细变化像不像毛笔
    static func measure(_ f: CTFont, _ chars: [String] = []) -> (face: Double, stroke: Double, brushy: Bool) {
        let probe = Array((chars.isEmpty ? "永天地山水人中国春风明月书有心大学" : chars.joined()).utf16), cell = 256, cols = 6, rows = 3, w = cell * cols, h = cell * rows
        var g = [CGGlyph](repeating: 0, count: probe.count); CTFontGetGlyphsForCharacters(f, probe, &g, probe.count)
        let have = Array(g.filter { $0 != 0 }.prefix(cols * rows))
        guard !have.isEmpty, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return (88, 7.5, false) }
        c.setFillColor(gray: 1, alpha: 1)
        let big = CTFontCreateCopyWithAttributes(f, 200, nil, nil)
        for (i, k) in have.enumerated() {
            var k = k, a = CGSize.zero; CTFontGetAdvancesForGlyphs(big, .horizontal, &k, &a, 1)
            var p = CGPoint(x: CGFloat(i % cols * cell) + (CGFloat(cell) - a.width) / 2, y: CGFloat((rows - 1 - i / cols) * cell) + 56)
            CTFontDrawGlyphs(big, &k, &p, 1, c)
        }
        guard let d = c.data else { return (88, 7.5, false) }
        let ink = d.assumingMemoryBound(to: UInt8.self)
        var label = [UInt16](repeating: 0, count: w * h), boxes = [Int32]()
        for y in 0..<h { for x in 0..<w { let i = y / cell * cols + x / cell; if i < have.count { label[y * w + x] = UInt16(i + 1) } } }
        for i in have.indices { boxes += [Int32(i % cols * cell), Int32(i / cols * cell), Int32(cell), Int32(cell)] }
        var stroke: Float = 0, face: Float = 0, tilt: Float = 0, vary: Float = 0, x: Float = 0, y: Float = 0
        lift_gauge(ink, Int32(w), Int32(h), Int32(cell), &face, &stroke, &vary)
        lift_look(ink, label, Int32(w), Int32(h), boxes, Int32(have.count), &x, &y, &tilt)
        // 横画往上斜、粗细又有变化的，多半是毛笔写的；宋体横平，圆体黑体粗细匀
        return (Double(face) / 2, Double(stroke) / 2, tilt > 0.8 && vary > 0.4)
    }
}
