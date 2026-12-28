import Foundation
import XCTest
@testable import Word

/// 批注长成文章：带走、挪、揭、存取。书上的字一个不动，自己写的字一个不丢
final class EssayTests: XCTestCase {
    private static let books = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Books")
    private func shelve(_ n: String, tidy: Bool = true) throws -> BookCard { try Shelf.add(Reader.open([UInt8](Data(contentsOf: Self.books.appendingPathComponent(n))), name: n), tidy: tidy) }

    override func setUp() { Shelf.folder = FileManager.default.temporaryDirectory.appendingPathComponent("书架-测试-\(UUID().uuidString)", isDirectory: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: Shelf.folder) }

    /// 一本批过三处、写过一处的书
    private func marked() throws -> (BookCard, [Gather.Piece]) {
        let c = try shelve("x-连着读.txt")
        for (n, t) in [(1, "一批"), (2, "二批"), (3, "三批")] {
            let p = Paper(); _ = try XCTUnwrap(p.addBook(c, page: n, universe: Form.page.dress)); let a = try XCTUnwrap(p.streams[0].segs.first { $0.ink == .print && $0.chars.count > 40 })
            XCTAssertNotNil(p.gloss(a.id, 3..<15, t)); if n == 2 { let m = try XCTUnwrap(p.open(after: 20, in: a.id)); p.setText(m, Array("行间写的")) }
            p.tidy(); try Shelf.save(p.leaf(0, x: 0, y: 0), n, of: c.id)
        }
        return (c, pieces(c))
    }
    private func pieces(_ c: BookCard) -> [Gather.Piece] { Gather.mine(c) { Shelf.leaf(c.id, $0) }.chapters.flatMap(\.pieces) }
    private func pick(_ p: Paper, _ x: Gather.Piece, _ c: BookCard) throws -> Pick {
        let k = try p.mark(x, book: c.id)
        return Pick(note: k, clip: Clip(book: c.id, note: k, name: c.title, chapter: c.pages[x.spot.page].title, page: x.spot.page, material: "paper-old", face: "mashan"), quote: Pick.quote(x.whole), text: x.text)
    }


    func testCarryThree() throws {
        let (c, all) = try marked(); XCTAssertEqual(all.map(\.text), ["一批", "二批", "行间写的", "三批"]); XCTAssertEqual(Shelf.noted(c.id), 4)
        let was = c.pages.indices.map { Shelf.leaf(c.id, $0)! }, p = Paper(); _ = p.addBook(c, page: 2, universe: Form.page.dress); p.addStream(title: "别的", x: 0, y: 0, segs: [p.makeSeg(.print, "后面一卷")])
        // 先圈的排前面
        let picks = try [all[3], all[0], all[2]].map { try pick(p, $0, c) }
        let e = try XCTUnwrap(p.essay(picks, after: 0, universe: Form.page.dress)); XCTAssertEqual(e.stream, 1); XCTAssertEqual(p.streams.count, 3)
        XCTAssertEqual(p.streams[1].segs.map(\.ink), [.title, .print, .mine, .print, .mine, .print, .mine]); XCTAssertEqual(p.streams[1].segs.filter { $0.ink == .mine }.map(\.text), ["三批", "一批", "行间写的"]); XCTAssertEqual(p.streams[1].segs.last?.id, e.seg)
        XCTAssertTrue(p.streams[1].mine); XCTAssertEqual(p.name(1), "三批")
        // 书里除了名字，一个字没变
        for n in c.pages.indices { var l = Shelf.leaf(c.id, n)!; for i in l.segs.indices { l.segs[i].key = nil }; for i in (l.glosses ?? []).indices { l.glosses![i].key = nil }; XCTAssertEqual(l, was[n]) }
        // 眼前摊开的那一页也记下了名字，再存一遍不会丢
        let l = p.leaf(0, 2, x: 0, y: 0); XCTAssertEqual(l.segs.filter { $0.key != nil }.count, 1); XCTAssertEqual(l.segs, Shelf.leaf(c.id, 2)!.segs)
        // 再带一次，名字不变；同一条不放两遍
        let again = pieces(c); XCTAssertEqual(try p.mark(again[3], book: c.id), picks[0].note); XCTAssertNil(p.put([picks[0]], into: 1)); XCTAssertEqual(Set(p.used.keys), Set(picks.map(\.note)))
        // 文章里改，书里不变；书里改，文章不变
        p.setText(e.seg, Array("改了")); XCTAssertEqual(pieces(c)[2].text, "行间写的")
        var b = Shelf.leaf(c.id, 1)!; b.glosses![0].text = "书里改过"; try Shelf.save(b, 1, of: c.id); XCTAssertEqual(p.streams[1].segs[4].text, "一批")
        for x in picks { XCTAssertTrue(try XCTUnwrap(x.clip).from.contains(c.title)) }
    }

    func testOrigin() throws {
        let (c, all) = try marked(), p = Paper(), picks = try all.map { try pick(p, $0, c) }
        func at(_ k: Pick) -> (String, Bool) {
            let o = Gather.origin(k.clip!, k.quote, pages: c.pages.count) { Shelf.leaf(c.id, $0) }, t = Array(Shelf.leaf(c.id, o.spot.page)!.segs[o.spot.seg].text)
            return (String(t[o.spot.at..<min(t.count, o.spot.at + o.spot.count)]).filter(\.isLetter), o.sure)
        }
        func same(_ w: String) { for k in picks { let o = at(k); XCTAssertTrue(o.1, w); XCTAssertEqual(o.0, k.quote.filter(\.isLetter), w) } }
        same("刚带走"); _ = try Shelf.untidy(c.id); same("退回原样"); _ = try Shelf.tidy(c.id); same("又排过")
        // 名字丢了，照字找；字也没了，翻到那一页
        for n in 1...3 { var l = Shelf.leaf(c.id, n)!; for i in l.segs.indices { l.segs[i].key = nil }; l.glosses = nil; try Shelf.save(l, n, of: c.id) }
        same("名字没了"); var k = picks[0]; k.quote = "书上没有这句话"; let o = Gather.origin(k.clip!, k.quote, pages: c.pages.count) { Shelf.leaf(c.id, $0) }; XCTAssertFalse(o.sure); XCTAssertEqual(o.spot.page, 1)
    }

    /// 补过图的书换了一份：批注的名字跟着走，纸条也改到新的那本
    func testRefillKeepsNames() throws {
        let c = try shelve("b-gbk.txt", tidy: false), p = Paper(); _ = p.addBook(c, universe: Form.page.dress); let a = p.streams[0].segs[2]
        XCTAssertNotNil(p.gloss(a.id, 0..<6, "批")); let m = try XCTUnwrap(p.open(after: 3, in: a.id)); p.setText(m, Array("写")); p.tidy(); try Shelf.save(p.leaf(0, x: 0, y: 0), 0, of: c.id)
        let picks = try pieces(c).map { try pick(p, $0, c) }; XCTAssertEqual(picks.count, 2); let e = try XCTUnwrap(p.essay(picks, after: 0, universe: Form.page.dress))
        let new = try Shelf.refill(c.id, with: Reader.open([UInt8](Data(contentsOf: Self.books.appendingPathComponent("b-gbk.txt"))), name: "b-gbk.txt"), page: 0).card
        XCTAssertEqual(Set(pieces(new).compactMap(\.key)), Set(picks.map(\.note))); p.rebook(c.id, new.id); XCTAssertEqual(Set(p.streams[e.stream].segs.compactMap { $0.clip?.book }), [new.id])
    }

    func testPutMovePeel() throws {
        let p = Paper(); func k(_ n: String, _ t: String) -> Pick { Pick(note: n, clip: Clip(note: n, name: "书", page: 0, material: "paper-old", face: "kai"), quote: "原句" + n, text: t) }
        let s = try XCTUnwrap(p.essay([k("a", "头一段\n光标后面的一行\n再一行"), k("b", "第二段")], after: -1, universe: Form.page.dress)).stream; func say() -> [String] { p.streams[s].segs.map(\.text) }
        // 光标在一段中间：新来的接在这一行后面，后面另起的几行挪到它下面
        let m = p.streams[s].segs[2]; let new = try XCTUnwrap(p.put([k("c", "新批")], into: s, at: (m.id, 2)))
        XCTAssertEqual(say(), ["", "原句a", "头一段", "原句c", "新批", "光标后面的一行\n再一行", "原句b", "第二段"]); XCTAssertEqual(p.streams[s].segs[4].id, new); XCTAssertEqual(p.streams[s].segs[5].ids, Array(m.ids[4...]))
        func own() -> [Character] { p.streams[s].segs.filter { $0.ink == .mine }.flatMap(\.chars).filter { !$0.isNewline }.sorted() }; let mine = own()
        // 头一份挪到最后，再挪回来
        p.move(s, 0, to: 2); XCTAssertEqual(say(), ["", "原句c", "新批", "光标后面的一行\n再一行", "原句b", "第二段", "原句a", "头一段"]); p.move(s, 2, to: 0); XCTAssertEqual(say()[1], "原句a"); XCTAssertEqual(own(), mine); XCTAssertEqual(p.blocks(s).count, 3)
        // 揭掉头一条、末一条、中间那条：自己的字一个不少
        for n in ["原句a", "原句b", "原句c"] { p.peel(p.streams[s].segs.first { $0.text == n }!.id); XCTAssertEqual(own(), mine, n) }
        XCTAssertEqual(say(), ["", "头一段\n新批", "光标后面的一行\n再一行\n第二段"])
        // 揭下来的能再取，接在末尾
        XCTAssertNotNil(p.put([k("a", "又来")], into: s)); XCTAssertEqual(say().suffix(2), ["原句a", "又来"])
        // 点纸条：下面有字就到末尾，没有就起一段
        let q = p.streams[s].segs[3].id; XCTAssertEqual(p.below(q)?.seg, p.streams[s].segs[4].id); XCTAssertEqual(p.below(q)?.index, 2)
        p.setText(p.streams[s].segs[4].id, []); p.tidy(); XCTAssertEqual(say().last, "原句a"); XCTAssertEqual(p.below(q)?.index, 0); XCTAssertEqual(p.streams[s].segs.count, 5)
        XCTAssertNil(p.below(p.streams[s].segs[1].id))
    }

    func testDraftAndEmpty() throws {
        let p = Paper(), c = Clip(note: "a", name: "红楼梦", chapter: "第二回", page: 0, material: "paper-old", face: "kai", simple: true)
        let s = try XCTUnwrap(p.essay([Pick(note: "a", clip: c, quote: "說起根由", text: "我的话"), Pick(note: "b", clip: nil, quote: "", text: "没有原句的")], after: -1, universe: Form.page.dress)).stream
        XCTAssertEqual(String(p.streams[s].shown(p.streams[s].segs[1])), "说起根由"); XCTAssertEqual(p.streams[s].segs[1].text, "說起根由")
        XCTAssertEqual(p.manuscript, "> 说起根由\n> ——《红楼梦》 第二回\n\n我的话\n\n没有原句的"); p.setText(p.streams[s].segs[0].id, Array("读红楼")); XCTAssertTrue(p.manuscript.hasPrefix("# 读红楼\n\n> ")); XCTAssertEqual(p.name(s), "读红楼")
        // 只写繁体的字体裁下来的，纸条上是繁体
        XCTAssertEqual(String(Clip(note: "", name: "", page: 0, material: "", face: "lanting").shown(Array("说书"))), "說書"); XCTAssertEqual(String(Clip(note: "", name: "", page: 0, material: "", face: "lanting", plain: true).shown(Array("说书"))), "说书")
        // 一键排版：原句原样，自己的字理一理
        var n = Tidy.Count(); let out = Shelf.tidy([SavedSeg(ink: .print, text: "原 句  不动", cont: false, clip: c), SavedSeg(ink: .mine, text: "我 的\n\n\n\n话", cont: false, key: "k")], nil, &n)
        XCTAssertEqual(out[0].text, "原 句  不动"); XCTAssertEqual(out[0].clip, c); XCTAssertEqual(out[1].key, "k"); XCTAssertNotEqual(out[1].text, "我 的\n\n\n\n话")
        // 只剩空题目，整卷收走；写了题目的留着
        for g in p.streams[s].segs.dropFirst() { p.remove(g.id) }; p.tidy(); XCTAssertEqual(p.streams.count, 1); p.setText(p.streams[0].segs[0].id, []); p.tidy(); XCTAssertTrue(p.streams.isEmpty)
        XCTAssertEqual(Pick.quote("\n却说\u{100000}那僧道，"), "却说那僧道"); XCTAssertEqual(Pick.quote("\u{F0010}，"), "")
        let long = String(repeating: "长句子不断", count: 20) + "。"; XCTAssertEqual(Gather.pieces(Leaf(segs: [SavedSeg(ink: .print, text: long, cont: false), SavedSeg(ink: .mine, text: "批", cont: false)]), 0)[0].whole, long)
    }

    // MARK: 存取。0.18 的存盘长什么样，照抄一份在这里

    private enum OldInk: Int, Codable { case print = 0, mine = 1, title = 2, ai = 3, twin = 6 }
    private struct OldGloss: Codable, Equatable { var quote: String; var at: Int; var of: Int; var text: String }
    private struct OldSeg: Codable, Equatable { var ink: OldInk; var text: String; var cont: Bool; var tuck: Bool? }
    private struct OldStream: Codable { var title: String; var x: Double; var y: Double; var segs: [OldSeg]; var universe: Universe?; var book: String?; var page: Int?; var glosses: [OldGloss]? }
    private struct OldPaper: Codable { var version = 3; var streams: [OldStream]; var lastX: Double?; var lastY: Double? }
    private struct OldLeaf: Codable { var segs: [OldSeg]; var x = 0.0, y = 0.0; var glosses: [OldGloss]?; var touched: Int? }

    func testOldAndNewReadEachOther() throws {
        let (c, all) = try marked(), p = Paper(); _ = p.addBook(c, page: 1, universe: Form.page.dress); let picks = try all.map { try pick(p, $0, c) }; _ = p.essay(picks, after: 0, universe: Form.bound.dress)
        let i = p.addStream(title: "自己的", x: 1, y: 2, segs: [p.makeSeg(.mine, "从前写的")], universe: Form.page.dress); p.streams[i].key = "home"
        // 来回一样
        let one = try JSONEncoder().encode(p.snapshot(last: (3, 1))), q = Paper(); q.load(try JSONDecoder().decode(SavedPaper.self, from: one)); let two = try JSONEncoder().encode(q.snapshot(last: (3, 1)))
        XCTAssertEqual(try JSONDecoder().decode(OldPaper.self, from: one).streams.map(\.segs), try JSONDecoder().decode(OldPaper.self, from: two).streams.map(\.segs))
        XCTAssertTrue(q.streams[1].article); XCTAssertEqual(q.streams[1].segs.map(\.clip), p.streams[1].segs.map(\.clip)); XCTAssertEqual(q.streams[2].key, "home"); XCTAssertEqual(q.used.count, 4)
        // 0.18 打开新存的：字都在，原句当成普通的书上字
        let old = try JSONDecoder().decode(OldPaper.self, from: one); XCTAssertEqual(old.streams.map { $0.segs.map(\.text) }, [[]] + p.streams.dropFirst().map { $0.segs.map(\.text) }); XCTAssertEqual(old.streams[1].segs[1].ink, .print)
        for n in c.pages.indices { let d = try JSONEncoder().encode(XCTUnwrap(Shelf.leaf(c.id, n))); XCTAssertEqual(try JSONDecoder().decode(OldLeaf.self, from: d).segs.map(\.text), Shelf.leaf(c.id, n)!.segs.map(\.text)) }
        // 0.18 存过一遍再升上来：纸条变成普通的一段，字一个不少
        let r = Paper(); r.load(try JSONDecoder().decode(SavedPaper.self, from: JSONEncoder().encode(old))); XCTAssertFalse(r.streams[1].article); XCTAssertEqual(r.streams[1].segs.map(\.text), p.streams[1].segs.map(\.text)); XCTAssertEqual(r.streams[2].segs.map(\.text), ["从前写的"])
    }

    func testThreeHundred() throws {
        let c = try shelve("红楼梦-头两回.txt"); var sum = 0
        for n in c.pages.indices { var l = Shelf.leaf(c.id, n)!; let t = l.segs.flatMap { Array($0.text) }, k = 300 / c.pages.count + 1; l.glosses = (0..<k).map { let a = $0 * max(1, (t.count - 12) / k); return SavedGloss(quote: String(t[a..<a + 8]), at: a, of: t.count, text: "批\($0)") }; sum += k; try Shelf.save(l, n, of: c.id) }
        let at = Date(), g = pieces(c); print("三百条 \(g.count)，\(Date().timeIntervalSince(at)) 秒"); XCTAssertEqual(g.count, sum); XCTAssertEqual(Shelf.noted(c.id), sum); XCTAssertLessThan(Date().timeIntervalSince(at), 5)
        // 早先存的没有记条数：数一次，记下来
        var old = try XCTUnwrap(Shelf.card(c.id)); for n in old.pages.indices { old.pages[n].glosses = nil }; try Shelf.save(old); XCTAssertEqual(Shelf.noted(c.id), sum); XCTAssertNotNil(Shelf.card(c.id)?.pages[0].glosses)
    }
}
