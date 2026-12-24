import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import Word

/// 不碰苹果界面的部分：书拆开又合上、存取、升级旧纸、AI 的改动、发给接口的信。Linux 和 Mac 上跑的是同一份
final class CoreTests: XCTestCase {
    private func book(_ t: String) -> (Paper, Int) {
        let p = Paper(), s = p.makeSeg(.print, t)
        p.addStream(title: "书", x: 0, y: 0, segs: [s])
        return (p, s.id)
    }

    func testOpenThenLeaveRestoresTheBook() {
        let t = "甲乙丙。丁戊己。庚辛。"
        let (p, s) = book(t)
        let ids = p.streams[0].segs[0].ids
        let new = p.open(after: 1, in: s)!
        XCTAssertEqual(p.streams[0].segs.map(\.text), ["甲乙丙。", "", "丁戊己。庚辛。"])
        XCTAssertEqual(p.find(new)?.g, 1)
        p.tidy()
        XCTAssertEqual(p.streams[0].segs.map(\.text), [t])
        XCTAssertEqual(p.streams[0].segs[0].ids, ids)
    }

    func testWritingStaysBetweenTheLines() {
        let (p, s) = book("甲乙丙。丁戊己。")
        let new = p.open(after: 0, in: s)!
        p.setText(new, Array("我的话"))
        p.tidy()
        XCTAssertEqual(p.streams[0].segs.map(\.text), ["甲乙丙。", "我的话", "丁戊己。"])
        XCTAssertEqual(p.manuscript, "我的话")
        // 删光自己的字，书并回原样
        p.setText(new, [])
        p.tidy()
        XCTAssertEqual(p.streams[0].segs.map(\.text), ["甲乙丙。丁戊己。"])
    }

    func testSentenceEndTakesClosingQuote() {
        let c = Array("王曰：「何必见戴？」又一句。")
        XCTAssertEqual(Sentence.end(c, from: 5), 10)
        XCTAssertEqual(Sentence.end(c, from: 11), c.count)
    }

    func testRevisionRoundTrips() {
        let cases = [("雪下得非常大，我非常冷。", "雪下得很大，我冷。"), ("", "新"), ("旧", ""), ("一二三", "一二三"), ("abc", "xbz")]
        for (a, b) in cases {
            var r = Revision(from: Array(a), to: Array(b))
            XCTAssertEqual(String(r.original), a)
            XCTAssertEqual(String(r.result), b)
            for i in r.parts.indices { r.parts[i].on = false }
            XCTAssertEqual(String(r.result), a)
        }
    }

    func testRevisionOfARangeLeavesTheRestAlone() {
        let whole = Array("开头。中间非常好。结尾。")
        var r = Revision(of: whole, range: 3..<9, to: Array("中间很好。"))
        XCTAssertEqual(String(r.original), "开头。中间非常好。结尾。")
        XCTAssertEqual(String(r.result), "开头。中间很好。结尾。")
        let p = Paper()
        r.number(p.freshIDs(whole.count)) { p.freshIDs($0) }
        for part in r.parts { XCTAssertEqual(part.shown.count, part.shownIDs.count) }
        let ids = r.parts.flatMap(\.shownIDs)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testPendingChangesAreSavedAsTheOriginal() {
        let p = Paper(), s = p.makeSeg(.mine, "原来的字")
        p.addStream(title: "", x: 0, y: 0, segs: [s])
        var r = Revision(from: s.chars, to: Array("新字"))
        r.number(s.ids) { p.freshIDs($0) }
        p.show(r, in: s.id)
        XCTAssertEqual(p.snapshot(last: nil, pending: (s.id, "原来的字")).streams[0].segs[0].text, "原来的字")
        p.settle(r, in: s.id)
        XCTAssertEqual(p.streams[0].segs[0].text, "新字")
        XCTAssertEqual(p.streams[0].segs[0].ids.count, 2)
    }

    /// 换着篇写：在几卷书里到处落笔、写、删、走开，照 App 里的顺序来五百回。书上的字一个不动，自己的字一个不丢
    func testWritingHereAndThereNeverHurtsTheBook() throws {
        var g = SystemRandomNumberGenerator()
        for _ in 0..<20 {
            let p = Paper(); Texts.fill(p)
            func printed(_ p: Paper) -> [String] { p.streams.map { $0.segs.filter { $0.ink == .print }.map(\.text).joined() } }
            let before = printed(p)
            var mine: [Int: String] = [:], pen: Int?
            for step in 0..<25 {
                let s = Int.random(in: 0..<p.streams.count, using: &g)
                let k = p.streams[s].segs.indices.filter { !p.streams[s].segs[$0].chars.isEmpty && p.streams[s].segs[$0].ink != .title }.randomElement(using: &g)!
                let seg = p.streams[s].segs[k], i = Int.random(in: 0..<seg.chars.count, using: &g)
                if seg.ink == .print {
                    let id = seg.ids[i]
                    p.tidy(); pen = nil                                     // 先收上一处的口子，再按那个字找回位置
                    let at = try XCTUnwrap(p.whereIs(id))
                    XCTAssertEqual(p.find(at.seg)?.s, s)
                    pen = try XCTUnwrap(p.open(after: at.index, in: at.seg))
                } else { pen = seg.id }
                let w = try XCTUnwrap(pen)
                if Bool.random(using: &g) { let t = "第\(step)句"; p.setText(w, Array(t)); mine[w] = t }
                else { p.setText(w, []); mine[w] = nil }
                XCTAssertEqual(printed(p), before)
                let ids = p.streams.flatMap { $0.segs.flatMap(\.ids) }
                XCTAssertEqual(Set(ids).count, ids.count)
                for (w, t) in mine { XCTAssertEqual(p.find(w).map { p.streams[$0.s].segs[$0.g].text }, t) }
                // 随时存、随时读，都一样
                let q = Paper(); q.load(try JSONDecoder().decode(SavedPaper.self, from: JSONEncoder().encode(p.snapshot(last: (0, 0)))))
                XCTAssertEqual(q.streams.map { $0.segs.map(\.text) }, p.streams.map { $0.segs.map(\.text) })
            }
            for w in mine.keys { p.setText(w, []) }
            p.tidy()
            let fresh = Paper(); Texts.fill(fresh)
            let whole: (Paper) -> [[String]] = { $0.streams.map { $0.segs.filter { $0.ink == .print }.map(\.text) } }
            XCTAssertEqual(whole(p), whole(fresh))
        }
    }

    func testOldPaperOpensInTheNewForms() throws {
        let json = #"{"version":1,"lastX":170,"streams":[{"title":"","x":-900,"y":40,"universe":{"face":"kai","material":"stone"},"segs":[{"ink":1,"text":"我以前写的字","cont":false}]},{"title":"雪夜访戴 · 世说新语","x":0,"y":0,"segs":[{"ink":0,"text":"王子猷居山阴。","cont":false}]}]}"#
        let p = Paper(); p.load(try JSONDecoder().decode(SavedPaper.self, from: Data(json.utf8)))
        XCTAssertEqual(p.streams.map(\.universe.shape), [.scroll, .sutra, .scroll, .bound])
        XCTAssertEqual(p.streams[2].segs[0].text, "我以前写的字"); XCTAssertEqual(p.streams[2].x, 0)
        XCTAssertEqual(try JSONDecoder().decode(Universe.self, from: Data(#"{"face":"kai","material":"silk"}"#.utf8)).shape, .scroll)
    }

    func testTheLetterHoldsOnlyTheWords() throws {
        for bad in ["http://a.com", "a.com", "https://u:p@a.com", ""] { XCTAssertNil(Request.url(bad), bad) }
        let r = try Request.write("竹纸", to: XCTUnwrap(Request.url(" https://a.com/v1 ")), model: "", key: "")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(r.httpBody)) as? [String: String])
        XCTAssertEqual(body, ["prompt": "竹纸"]); XCTAssertNil(r.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(try Request.write("纸", to: XCTUnwrap(Request.url("https://a.com")), model: "m", key: "k").value(forHTTPHeaderField: "Authorization"), "Bearer k")
    }

    func testTheEditorsManners() {
        XCTAssertEqual(AI.clean("改写后：“雪很大。”", original: "雪非常大。"), "雪很大。")
        XCTAssertEqual(AI.clean("“走吧。”", original: "“走罢。”"), "“走吧。”")
    }
}
