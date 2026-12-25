import Foundation
import XCTest
@testable import Word

/// EPUB 里不是字的东西：图、代替字的小图、注释、表格。样书是 u-pictures.epub，各种写法都有一处
final class ThingTests: XCTestCase {
    private func book() throws -> Draft {
        let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Books/u-pictures.epub")
        return try Reader.open([UInt8](try Data(contentsOf: u)), name: "u.epub")
    }
    /// 把占位的换成看得懂的
    private func show(_ s: String, _ t: [Thing]) -> String {
        s.reduce(into: "") { o, c in
            if let n = Things.index(c) { let x = t[n]; o += "<\(x.kind.rawValue):\(x.file.split(separator: "/").last ?? "")\(x.text)>" }
            else if c == Things.boldOn { o += "<b>" } else if c == Things.boldOff { o += "</b>" } else if c == Things.head { o += "<h>" } else if c == Things.quote { o += "<q>" } else { o.append(c) }
        }
    }

    func testEverythingHasItsPlace() throws {
        let b = try book()
        for c in b.chapters { print("== \(c.title)"); for l in c.lines { print("  ", show(l, b.things).replacingOccurrences(of: "\n", with: "⏎")) } }
        XCTAssertEqual(b.title, "湖山图记"); XCTAssertEqual(b.author, "张岱")
        XCTAssertEqual(b.chapters.map(\.title), ["", "第一回　湖心亭看雪", "第二回　舟车杂记"])
        let c = b.chapters.map { $0.lines.map { show($0, b.things) } }
        XCTAssertEqual(c[0], ["<figure:cover.jpg>"])
        XCTAssertEqual(c[1], [
            "<note:选自张岱《陶庵梦忆》卷三。>",
            "崇祯五年十二月，余住西<glyph:g1.png湖>。大雪三日<note:大雪三日，见《陶庵梦忆》。>，湖中人鸟声俱绝。",
            "<figure:wide.jpg雪后的湖山>", "图一　雪后的湖山",
            "是日更定矣，余拏一小<glyph:g2.png>，拥毳衣炉火，<b>独往湖心亭看雪</b>。雾凇沆砀，<b>天与云与山与水</b>，上下一白。",
            "<h>湖上影子", "<q>湖上影子，惟长堤一痕、湖心亭一点、与余舟一芥，", "<q>舟中人两三粒而已。",
            "到亭上，有两人铺毡对坐，一童子烧酒炉正沸<note:炉正沸：酒已经烫热了。>。见余大喜曰：“湖中焉得更有此人！”拉余同饮。", "<figure:boat.png舟的样子>"])
        XCTAssertEqual(c[2], ["舟有大小，见下表。参看第一回，又见9。", "<table:>", "这一格其实是正文，拿表格来排版的。", "表后的正文，一个字也不能少。<note:写在小图说明里的一条注释>",
                              "<figure:tall.png长条的图>", "<figure:map.svg水路图>", "· 一曰看雪", "· 二曰访戴", "</b>3. 三曰夜游", "</b>4. 四曰归舟", "<media:一段音频>", "结尾一段。", "①没有人指着的一条，留在原处。"])
        XCTAssertEqual(b.things.first { $0.kind == .table }?.rows, [["舟名", "长", "载人", "行处"], ["芥舟", "一丈二尺", "三", "湖中，雪天也行"], ["乌篷", "二丈", "六", "山阴道上"]])
        XCTAssertEqual(b.cover.map { b.things[$0].file.hasSuffix("cover.jpg") }, true)
        let size = Dictionary(b.things.filter { !$0.file.isEmpty }.map { ($0.file.split(separator: "/").last!, [$0.w, $0.h]) }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(size["wide.jpg"], [1600, 900]); XCTAssertEqual(size["tall.png"], [600, 1100]); XCTAssertEqual(size["map.svg"], [400, 260])
        print("带来", b.extras)
    }

    /// 上架、排版、退回去，图和注释一样不少，也不换位置
    func testTidyKeepsThings() throws {
        let b = try book(), c = try Shelf.add(b, tidy: false)
        defer { Shelf.remove(c.id) }
        let kept = Shelf.things(c.id)
        XCTAssertEqual(kept.count, b.things.count); XCTAssertEqual(c.things, b.things.count)
        for t in kept where t.kind == .figure || t.kind == .glyph { XCTAssertNotNil(try? Data(contentsOf: Shelf.picture(c.id, t)), t.file) }
        func all() -> [[String]] { c.pages.indices.map { Shelf.leaf(c.id, $0)!.segs.map(\.text) } }
        /// 每样东西前后各是什么字
        func around() -> [String] {
            let s = Array(all().joined().joined().filter { !$0.isWhitespace && ($0.isLetter || $0.isNumber || Things.special($0)) })
            return s.indices.filter { Things.special(s[$0]) }.map { String(s[max(0, $0 - 3)...min(s.count - 1, $0 + 3)]) }
        }
        let before = all(), where0 = around()
        let n = try Shelf.tidy(c.id)
        print("排版：\(n.words)")
        XCTAssertEqual(around(), where0)
        let mid = all()
        XCTAssertEqual(try Shelf.tidy(c.id).total, 0, "再排一次不该还有东西动")
        XCTAssertEqual(all(), mid)
        // 放进来时就顺手排好的，退回去是原样
        let d = try Shelf.add(b, tidy: true)
        defer { Shelf.remove(d.id) }
        _ = try Shelf.untidy(d.id)
        XCTAssertEqual(d.pages.indices.map { Shelf.leaf(d.id, $0)!.segs.map(\.text) }, before)
    }

    /// 0.8 放进来的书没有图。重新放一次，补上图，自己写的字还在原来那句后面
    func testRefill() throws {
        let b = try book()
        var old = b; old.things = []; old.cover = nil
        for i in old.chapters.indices { old.chapters[i].lines = old.chapters[i].lines.map(Things.bare).filter { !Tidy.blank($0) } }
        old.chapters[1].lines.append("[1] 选自张岱《陶庵梦忆》卷三。"); old.chapters.removeFirst()
        for tidy in [false, true] {
            var c = try Shelf.add(old, tidy: tidy); c.things = nil; try Shelf.save(c)
            var l = try XCTUnwrap(Shelf.leaf(c.id, 0))
            let k = try XCTUnwrap(l.segs.firstIndex { $0.text.contains("拥毳衣炉火") })
            // 在一段中间写一句，段后写一句，再有一条 AI 的
            let t = l.segs[k].text, cut = t.range(of: "看雪。")!.upperBound
            l.segs[k].text = String(t[..<cut])
            l.segs.insert(contentsOf: [SavedSeg(ink: .mine, text: "我也想去。", cont: false), SavedSeg(ink: .print, text: String(t[cut...]), cont: true), SavedSeg(ink: .ai, text: "白话一条", cont: false), SavedSeg(ink: .mine, text: "第二句。", cont: false)], at: k + 1)
            try Shelf.save(l, 0, of: c.id)
            var m = try XCTUnwrap(Shelf.leaf(c.id, 1)); m.segs.append(SavedSeg(ink: .mine, text: "全书的末尾。", cont: false)); try Shelf.save(m, 1, of: c.id)
            let r = try Shelf.refill(c.id, with: b, page: 1)
            defer { Shelf.remove(c.id); Shelf.remove(r.card.id) }
            XCTAssertEqual(r.page, 2); XCTAssertEqual(r.card.tidied, tidy); XCTAssertEqual(r.card.things, b.things.count)
            let s = try XCTUnwrap(Shelf.leaf(r.card.id, 1)).segs
            print(s.map { "\($0.ink) \($0.cont ? "接" : "") \(show($0.text, b.things))" }.joined(separator: "\n"))
            let i = try XCTUnwrap(s.firstIndex { $0.text == "我也想去。" })
            XCTAssertTrue(s[i - 1].text.hasSuffix("独往湖心亭看雪\(Things.boldOff)。") || s[i - 1].text.hasSuffix("看雪。"), show(s[i - 1].text, b.things))
            XCTAssertTrue(s[i + 1].cont)
            XCTAssertEqual(s[(i + 2)...(i + 3)].map(\.text), ["白话一条", "第二句。"])
            XCTAssertEqual(try XCTUnwrap(Shelf.leaf(r.card.id, 2)).segs.last?.text, "全书的末尾。")
            // 书的字一个不少
            func bare(_ id: String, _ n: Int) -> String { Shelf.leaf(id, n)!.segs.filter { $0.ink == .print }.map { Things.bare($0.text) }.joined().filter { !$0.isWhitespace } }
            XCTAssertEqual(bare(r.card.id, 2), bare(c.id, 1))
            XCTAssertEqual(r.card.pages.map(\.mine).reduce(0, +), 5 + 4 + 6)
        }
    }

    func testWords() throws {
        let b = try book(), l = b.chapters[1].lines
        XCTAssertEqual(Things.words(l[1], b.things), "崇祯五年十二月，余住西湖。大雪三日，湖中人鸟声俱绝。")
        XCTAssertEqual(Things.words(l[2], b.things, spoken: true), "图：雪后的湖山")
        XCTAssertEqual(b.count, b.chapters.reduce(0) { $0 + $1.lines.reduce(0) { $0 + Things.words($1, []).filter { !$0.isWhitespace }.count } })
        for (t, y) in [("[1]", true), ("①", true), ("*", true), ("注3", true), ("〔12〕", true), ("第一回", false), ("a", false), ("12345", false), ("注", true), ("见", false)] { XCTAssertEqual(Markup.noted(t), y, t) }
    }

    /// 改坏的文件不能闪退
    func testBroken() throws {
        let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Books/u-pictures.epub"), d = [UInt8](try Data(contentsOf: u))
        let z = try Zip(d), html = try z.read("O/t/c1.xhtml") + z.read("O/t/c2.xhtml")
        var r = SystemRandomNumberGenerator()
        for i in 0..<400 {
            var x = html
            for _ in 0..<(i % 9) { let a = Int.random(in: 0..<x.count - 40, using: &r); if i % 2 == 0 { x.removeSubrange(a..<a + Int.random(in: 1..<30, using: &r)) } else { x[a] = UInt8.random(in: 0...255, using: &r) } }
            var raws: [Markup.Raw]? = []
            _ = Markup.html(x, raws: &raws)
        }
        for i in 0..<200 { var p = Array(d.prefix(4000)); p[i % 40] = UInt8(i); _ = Things.size(p) }
        for n in z.entries.keys where n.contains("img") { let p = try z.read(n); for k in stride(from: 0, to: min(400, p.count), by: 7) { _ = Things.size(Array(p.prefix(k))) } }
    }
}
