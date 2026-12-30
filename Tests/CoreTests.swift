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

    /// 弯着的纸：纸到屏幕再回来，还是那一点；停住的时候几乎是平的
    func testBendGoesThereAndBack() {
        let bends: [Bend] = [.curl(near: true, far: true, across: false, wide: 402), .curl(near: false, far: true, across: false, wide: 402), .curl(near: true, far: true, across: true, wide: 402)]
            + [0.75, 1.5, 1.6, 2.5, 3.2, 8.75].flatMap { u in [0, 0.1, 0.5, 0.93].flatMap { [Bend.fold(at: u, part: $0, size: 268, across: false, wide: 402), .fold(at: u, part: $0, size: 395, across: true, wide: 402)] } }
            + [0, 2, 2.1, 2.3, 2.45, 2.55, 2.8, 2.95].map { Bend.flip($0, wide: 402) }
        for b in bends { for x in stride(from: CGFloat(4), through: 398, by: 9.7) { for y in stride(from: CGFloat(70), through: 770, by: 23.3) {
            let s = CGPoint(x: x, y: y), p = b.back(s), q = b.out(p.p, leaf: p.leaf)
            XCTAssertTrue(q.seen, "\(b) \(s)"); XCTAssertEqual(q.p.x, x, accuracy: 0.5, "\(b) \(s)"); XCTAssertEqual(q.p.y, y, accuracy: 0.5, "\(b) \(s)")
        } } }
        // 没有简的那一边不弯
        XCTAssertEqual(Bend.curl(near: false, far: true, across: false, wide: 402).out(CGPoint(x: 390, y: 100)).p, CGPoint(x: 390, y: 100))
        // 折痕接得上
        for i in 1...4 { let b = Bend.fold(at: 3.0, part: 0.5, size: 268, across: false, wide: 402), x = 201 + (3.0 - CGFloat(i)) * 268; let l = b.out(CGPoint(x: x - 0.01, y: 130)).p, r = b.out(CGPoint(x: x + 0.01, y: 130)).p; XCTAssertEqual(l.y, r.y, accuracy: 0.1, "第 \(i) 道折痕断开了") }
        for f in [0.1, 0.3, 0.45, 0.55, 0.8] as [CGFloat] { for d in stride(from: CGFloat(5), through: 358, by: 31) { let s = Flip.out(d, -120, f), p = Flip.back(s.v, s.x, f); XCTAssertEqual(p.d, d, accuracy: 0.01); XCTAssertEqual(p.x, -120, accuracy: 0.01); XCTAssertEqual(s.v > 0, f < 0.5) } }
        for w in [402, 440] as [CGFloat] { for u in stride(from: CGFloat(0), through: 5, by: 0.13) { XCTAssertEqual(Folds.at(Folds.off(u, w), w), u, accuracy: 0.0001) } }
        // 停在整折，那一折正好在正中
        XCTAssertEqual((Folds.off(3, 402) + 201) / 268, 3.5, accuracy: 0.0001)
        // 掀着的时候，盖住了的半开看不见
        XCTAssertFalse(Bend.flip(1.2, wide: 402).out(CGPoint(x: 100, y: 200), leaf: 4).seen); XCTAssertTrue(Bend.flip(1.2, wide: 402).out(CGPoint(x: 100, y: 500), leaf: 5).seen)

    }

    /// 批注记在旁边：原文不动，前后改字、排版、拆开合上、存了再读，都还指着原来那句
    func testGlossesStayWithTheirWords() throws {
        let t = "甲乙丙。丁戊己。庚辛。", (p, s) = book(t)
        let a = try XCTUnwrap(p.gloss(s, 4..<8, "批中间")), z = try XCTUnwrap(p.gloss(s, 8..<11, "批末尾"))
        XCTAssertNil(p.gloss(s, 3..<3, "空的")); XCTAssertNil(p.gloss(s, 9..<40, "出界"))
        XCTAssertEqual(p.streams[0].segs.map(\.text), [t]); XCTAssertEqual(p.manuscript, ""); XCTAssertEqual(p.streams[0].touched, 0)
        XCTAssertEqual(p.quote(a), "丁戊己。")
        // 在前面拆开写一句
        let new = p.open(after: 0, in: s)!; p.setText(new, Array("我的话")); p.tidy()
        XCTAssertEqual(p.quote(a), "丁戊己。"); XCTAssertEqual(p.glossed(0).map { $0.spans.count }, [1, 1])
        // 说的那句里头改字、添字
        let g = try XCTUnwrap(p.glossed(0).first?.spans.first).seg, c = p.streams[0].segs[p.find(g)!.g].chars
        p.setText(g, Array(String(c).replacingOccurrences(of: "丁戊己", with: "丁戊新己")))
        XCTAssertEqual(p.quote(a), "丁戊新己。"); XCTAssertEqual(p.quote(z), "庚辛。"); XCTAssertEqual(p.streams[0].touched, 1)
        // 整句删掉：批注还在，靠到旁边的字上
        p.setText(g, Array("庚辛。"))
        XCTAssertEqual(p.streams[0].glosses.count, 2); XCTAssertEqual(p.quote(a).count, 1); XCTAssertEqual(p.quote(z), "庚辛。")
        // 存了再读
        let q = Paper(); q.load(try JSONDecoder().decode(SavedPaper.self, from: JSONEncoder().encode(p.snapshot(last: nil))))
        XCTAssertEqual(q.streams[0].glosses.map(\.text), ["批中间", "批末尾"]); XCTAssertEqual(q.quote(q.streams[0].glosses[1].id), "庚辛。")
        XCTAssertEqual(q.manuscript, "我的话")
        p.setGloss(z, "改过"); p.dropGloss(a); XCTAssertEqual(p.streams[0].glosses.map(\.text), ["改过"])
        p.setGloss(z, " "); XCTAssertNil(p.saved(0))
    }

    /// 换了断行、标点，照字找回来；同样的话有好几处，找最近的
    func testGlossesFindTheirWordsAgain() {
        let (p, _) = book("雪下了。 雪下\n了 。他说：雪下了。完")
        p.anchor([SavedGloss(quote: "雪下了。", at: 11, of: 18, text: "一"), SavedGloss(quote: "没有这句", at: 17, of: 18, text: "二"), SavedGloss(quote: "雪下了。", at: 0, of: 18, text: "三")], in: 0)
        let g = p.glossed(0)
        XCTAssertEqual(g.map(\.gloss.text), ["一", "二", "三"])
        XCTAssertEqual(g[2].spans[0].range, 0..<4); XCTAssertEqual(g[0].spans[0].range.lowerBound, 14); XCTAssertEqual(g[1].spans[0].range.count, 1)
    }

    /// 横过来排只管眼前：存盘、再读，还是本来的样子
    func testLyingIsNotSaved() throws {
        var u = Universe(face: "xia", material: "silk", form: "bound", hand: "xia"); u.lying = true
        XCTAssertEqual(u.shape, .page); XCTAssertEqual(u.base, .bound)
        let v = try JSONDecoder().decode(Universe.self, from: JSONEncoder().encode(u))
        XCTAssertFalse(v.lying); XCTAssertEqual(v.shape, .bound); u.lying = false; XCTAssertEqual(u, v)
    }

    /// 批注挂在到处乱改的书上，哪回都不丢
    func testGlossesSurviveAnything() {
        var r = SystemRandomNumberGenerator()
        for _ in 0..<60 {
            let (p, _) = book("甲乙丙。丁戊己。庚辛。\n壬癸子丑。寅卯。"); var n = 0
            for step in 0..<20 {
                let k = p.streams[0].segs.indices.randomElement(using: &r)!, s = p.streams[0].segs[k]
                switch Int.random(in: 0..<4, using: &r) {
                case 0 where !s.chars.isEmpty: let a = Int.random(in: 0..<s.chars.count, using: &r); if p.gloss(s.id, a..<min(s.chars.count, a + 3), "批\(step)") != nil { n += 1 }
                case 1 where s.ink == .print && !s.chars.isEmpty: if let w = p.open(after: Int.random(in: 0..<s.chars.count, using: &r), in: s.id) { p.setText(w, Array("新\(step)")); p.tidy() }
                case 2 where s.chars.count > 4: var c = s.chars; c.removeSubrange(1..<3); p.setText(s.id, c); p.tidy()
                default: p.setText(s.id, s.chars + Array("尾")); p.tidy()
                }
                XCTAssertEqual(p.streams[0].glosses.count, n); XCTAssertEqual(p.glossed(0).count, n)
                let ids = p.streams[0].segs.flatMap(\.ids); XCTAssertEqual(Set(ids).count, ids.count)
            }
        }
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

    // MARK: 毛笔

    /// 蘸一次墨越写越枯，到句读处再蘸；小字正文几乎不露白，大题目才放开
    func testInkRunsDryAndIsDippedAgain() {
        var load = 0, loads = [Int](), before: Character?
        for c in String(repeating: "窗外的树影落在纸上，我想写一点东西。", count: 4) { load = Dip.next(load, after: before); loads.append(load); before = c }
        XCTAssertEqual(loads[0], 0); XCTAssertGreaterThan(loads.filter { $0 == 0 }.count, 3); XCTAssertLessThanOrEqual(loads.max()!, 20)
        load = 0; before = nil
        for _ in 0..<200 { load = Dip.next(load, after: before); before = "山"; XCTAssertLessThanOrEqual(load, 20) }     // 没有句读也会再蘸
        for id in UInt32(0)..<300 {
            let d = (0...20).map { Dip.dry($0, most: 0.38, size: 28, title: false, id: id) }
            XCTAssertEqual(d, d.sorted()); XCTAssertGreaterThan(d[0], 0)
            XCTAssertLessThan(Dip.dry(20, most: 0.38, size: 26, title: false, id: id), 0.07)
            XCTAssertLessThan(Dip.dry(20, most: 0.38, size: 39, title: false, id: id), 0.20)
            let big = Dip.dry(1, most: 0.38, size: 270, title: true, id: id)
            XCTAssertGreaterThan(big, 0.25); XCTAssertLessThan(big, 0.6)
        }
    }

    func testTheSentenceUnderThePen() {
        let c = Array("雪停了。天地「很静。」只有水")
        func at(_ i: Int) -> String { String(c[Sentence.whole(c, at: i)]) }
        XCTAssertEqual(at(0), "雪停了。"); XCTAssertEqual(at(3), "雪停了。"); XCTAssertEqual(at(4), "天地「很静。」")
        XCTAssertEqual(at(9), "天地「很静。」"); XCTAssertEqual(at(11), "只有水"); XCTAssertEqual(at(c.count), "只有水")
        let d = Array("写完了。」"); XCTAssertEqual(Sentence.whole(d, at: d.count), 0..<5)
        XCTAssertEqual(Sentence.whole([], at: 0), 0..<0); XCTAssertEqual(Sentence.whole(Array("。"), at: 1), 0..<1)
    }

    /// 0.6 存下的：没动过的换上新配的字，自己挑过的一点不动
    func testUntouchedScrollsGetTheNewBrushes() throws {
        func open(_ title: String, _ u: String, _ v: Int = 2) throws -> Universe {
            let p = Paper(); p.load(try JSONDecoder().decode(SavedPaper.self, from: Data(#"{"version":\#(v),"streams":[{"title":"\#(title)","x":5,"y":0,"universe":\#(u),"segs":[{"ink":1,"text":"字","cont":false}]}]}"#.utf8)))
            XCTAssertEqual(p.streams[0].segs[0].text, "字"); XCTAssertEqual(p.streams[0].x, 5)
            return p.streams[0].universe
        }
        XCTAssertEqual(try open("心经 · 玄奘 译", #"{"face":"mashan","material":"indigo-gold","form":"sutra"}"#), Form.sutra.dress)
        XCTAssertEqual(try open("我的", #"{"face":"mashan","material":"paper-old"}"#), Form.scroll.dress)
        XCTAssertEqual(try open("江雪 · 柳宗元", #"{"face":"mashan","material":"paper-old","form":"scroll"}"#).face, "liujian")
        let mine = #"{"face":"kuaile","material":"silk","form":"page"}"#
        XCTAssertEqual(try open("我的", mine), Universe(face: "kuaile", material: "silk", form: "page"))
        XCTAssertEqual(try open("我的", #"{"face":"mashan","material":"paper-old","form":"scroll"}"#, 3).face, "mashan")       // 新版里自己选回来的，不再动
    }

    func testEnglishRunsKeepChinesePunctuation() {
        func cut(_ t: String) -> [String] { let c = Array(t); return Latin.runs(c).map { String(c[$0]) } }
        XCTAssertEqual(cut("夜游 Moonlight at Chengtian, 1083。"), ["Moonlight at Chengtian, 1083"])
        XCTAssertEqual(cut("他说“你好”——然后走了…"), [])
        XCTAssertEqual(cut("读 Emma（1815）和 “Persuasion” 两本"), ["Emma", "1815", "Persuasion"])
        XCTAssertEqual(cut("don’t 不要 (café) 好"), ["don’t", "(café)"])
        XCTAssertEqual(cut("“Yes,” she said—quietly."), ["“Yes,” she said—quietly."])
        XCTAssertEqual(cut("一二三"), []); XCTAssertEqual(cut(""), []); XCTAssertEqual(cut("？！"), [])
        XCTAssertTrue(Latin.english(Array("The moon, 1083"))); XCTAssertFalse(Latin.english(Array("1083"))); XCTAssertFalse(Latin.english(Array("月 moon")))
    }

    func testEnglishPairing() throws {
        XCTAssertEqual(Latin.pick(nil, face: "lingfei", title: true, english: false)?.id, "cinzel")
        XCTAssertEqual(Latin.pick(nil, face: "lingfei", title: false, english: false)?.id, "garamond-italic")    // 罗马碑刻没有小写，只做题目
        XCTAssertEqual(Latin.pick(nil, face: "xia", title: false, english: true)?.id, "garamond")
        XCTAssertEqual(Latin.pick(nil, face: "qiu", title: false, english: true)?.id, "fell")
        XCTAssertEqual(Latin.pick("fraktur", face: "xia", title: false, english: true)?.id, "fraktur")            // 自己指定的不改
        XCTAssertNil(Latin.pick(nil, face: "hei", title: true, english: true))
        XCTAssertTrue(Latin.pairs.values.allSatisfy { Latin.find($0) != nil }); XCTAssertEqual(Set(Latin.all.map(\.id)).count, Latin.all.count)
        var u = Universe(); u.latin = "fell"
        XCTAssertEqual(try JSONDecoder().decode(Universe.self, from: JSONEncoder().encode(u)).latin, "fell")
        XCTAssertNil(try JSONDecoder().decode(Universe.self, from: Data(#"{"face":"xia","material":"silk"}"#.utf8)).latin)
    }

    // MARK: 中英对照

    private let zh = ["第一章", "元丰六年十月十二日夜，解衣欲睡，月色入户，欣然起行。", "念无与为乐者，遂至承天寺寻张怀民。", "怀民亦未寝，相与步于中庭。", "庭下如积水空明，水中藻、荇交横，盖竹柏影也。", "何夜无月？何处无竹柏？但少闲人如吾两人者耳。"]
    private let en = ["Chapter One", "On the night of the twelfth day of the tenth month of the sixth year of Yuanfeng, I had undressed for bed when moonlight came in at the door, and I got up gladly to walk.",
                      "Thinking there was no one to share the pleasure with, I went to Chengtian Temple to look for Zhang Huaimin.", "Huaimin was not asleep either, and we strolled together in the courtyard.",
                      "The courtyard looked like a pool of clear water, with waterweed crossing in it: the shadows of bamboo and cypress.", "What night has no moon? What place has no bamboo and cypress? Only there are few idle men like the two of us."]

    func testBilingualBookComesApart() throws {
        let both = zip(zh, en).flatMap { [$0, $1] }, t = try XCTUnwrap(Twin.unzip(both))
        XCTAssertEqual(t.text, zh); XCTAssertEqual((0..<6).map { t.twin[$0] }, en)
        let back = try XCTUnwrap(Twin.unzip(zip(en, zh).flatMap { [$0, "* * *", $1] }))               // 英文在前，中间夹着星号
        XCTAssertEqual(back.text.filter { $0 != "* * *" }, en); XCTAssertEqual(back.twin.count, 6)
        XCTAssertNil(Twin.unzip(zh)); XCTAssertNil(Twin.unzip(en)); XCTAssertNil(Twin.unzip([])); XCTAssertNil(Twin.unzip(zh + en))      // 前半本中文、后半本英文，不是对照
        XCTAssertNil(Twin.unzip(["他说：", "OK", "然后走了，走了很远很远的路，天也黑了。", "Yes", "又回来了，坐下来喝了一大碗茶，什么也没说。", "No", "天亮了，大家都起来了，吵吵嚷嚷的。", "Hi"]))      // 中文小说里几句洋文对白
    }

    func testTwoEditionsLineUp() {
        XCTAssertEqual(Twin.pair(zh, en), Dictionary(uniqueKeysWithValues: en.enumerated().map { ($0, $1) }))
        // 译本把两段并成一段
        var joined = en; joined[2] += " " + en[3]; joined.remove(at: 3)
        let p = Twin.pair(zh, joined); XCTAssertEqual(p[3], joined[2]); XCTAssertNil(p[2]); XCTAssertEqual(p[4], en[4]); XCTAssertEqual(p[5], en[5])
        // 译本把一段拆成两段
        let split = Array(en[..<5]) + ["What night has no moon? What place has no bamboo and cypress?", "Only there are few idle men like the two of us."]
        XCTAssertEqual(Twin.pair(zh, split)[5], split[5] + "\n" + split[6]); XCTAssertEqual(Twin.pair(zh, split)[4], en[4])
        XCTAssertTrue(Twin.pair([], en).isEmpty); XCTAssertTrue(Twin.pair(zh, ["* * *"]).isEmpty)
    }

    /// 三角形上的三个数：永远是整数，加起来一百，拖到外面落在边上
    func testSpot() {
        XCTAssertEqual(Spot(1, 1, 1).all, [34, 33, 33]); XCTAssertEqual(Spot(0, 0, 0), .middle); XCTAssertEqual(Spot(-5, 50, 50).all, [0, 50, 50])
        for a in stride(from: -0.4, through: 1.4, by: 0.07) { for b in stride(from: -0.4, through: 1.3, by: 0.07) { let s = Spot(x: a, y: b); XCTAssertEqual(s.all.reduce(0, +), 100); XCTAssertGreaterThanOrEqual(s.all.min()!, 0) } }
        XCTAssertEqual(Spot(x: 0.5, y: -1).all, [100, 0, 0]); XCTAssertEqual(Spot(x: -1, y: 1.5).all, [0, 100, 0]); XCTAssertEqual(Spot(x: 2, y: 1).all, [0, 0, 100])
        for w in 0...100 { for y in 0...(100 - w) { let s = Spot([w, y, 100 - w - y])!, p = s.point; XCTAssertEqual(Spot(x: p.x, y: p.y), s) } }
        XCTAssertNil(Spot([50, 60, -10])); XCTAssertNil(Spot([1, 2])); XCTAssertNil(Spot(nil)); XCTAssertEqual(Spot([10, 20, 70])!.name, "Sanjia-Regular@10,20")
        XCTAssertEqual(String(Spot.lend(Array("鐸聲和敎室"))), "铎聲和教室")
        // 旧书里没有这一项也读得出来；存了再读还是那一处
        var u = Universe(face: "sanjia"); XCTAssertEqual(u.at, .middle); u.spot = [10, 20, 70]
        let v = try! JSONDecoder().decode(Universe.self, from: JSONEncoder().encode(u)); XCTAssertEqual(v.at.all, [10, 20, 70])
    }

    /// 空白模式：点掉的字记在哪里，改过字还对得上；粗细；点一下怎么算
    func testErase() throws {
        let was = Array("春风又绿江南岸，明月何时照我还。"), e = Erased(text: String(was), gone: [0, 3, 9, 14])
        XCTAssertEqual(e.fitted(to: was), [0, 3, 9, 14])
        XCTAssertEqual(e.fitted(to: Array("春风又绿江南岸边，明月何时照我还。")), [0, 3, 10, 15])          // 中间添了一个字，后面的跟着挪
        XCTAssertEqual(e.fitted(to: Array("春风又江南岸，明月何时照我还。")), [0, 8, 13])                   // 点掉的那个字真删了
        XCTAssertEqual(e.fitted(to: Array("全换了")), []); XCTAssertEqual(e.fitted(to: []), [])
        let u = Blanks.file(own: "测试-\(UUID().uuidString)"); XCTAssertEqual(Blanks.load(u, was), [])
        Blanks.save([5, 1], was, u); XCTAssertEqual(Blanks.load(u, was), [1, 5]); Blanks.save([], was, u); XCTAssertFalse(FileManager.default.fileExists(atPath: u.path))
        XCTAssertEqual(Hair.stem(1, size: 26, thin: 12.2, full: 61.2), 1, accuracy: 1e-9); XCTAssertEqual(Hair.stem(0, size: 40, thin: 12.2, full: 61.2), 0, accuracy: 1e-9)
        XCTAssertEqual(Hair.stem(0, size: 17, thin: 12.2, full: 61.2), (0.30 / 17 * 1000 - 12.2) / 49, accuracy: 1e-9); XCTAssertEqual(Hair.stem(0, size: 40, thin: 12.2, full: 94, least: 0.25), 0.25)
        XCTAssertTrue(Hair.stem(0.25, size: 26, thin: 12.2, full: 61.2) < 0.12); XCTAssertEqual(Hair.stem(0.3, size: 26, thin: 12, full: 12), 1)
        XCTAssertTrue(Touch.counts(moved: 8, held: 0.8, rolled: 2)); XCTAssertFalse(Touch.counts(moved: 9.5, held: 0.1, rolled: 0)); XCTAssertFalse(Touch.counts(moved: 0, held: 1, rolled: 0)); XCTAssertFalse(Touch.counts(moved: 0, held: 0.1, rolled: 4))
        XCTAssertEqual(Touch.nearest([30, 4, 9], size: 26), 1); XCTAssertNil(Touch.nearest([30, 17], size: 26)); XCTAssertNil(Touch.nearest([], size: 26))
    }

    /// 主题：穿上、另挑、脱下，存盘存的永远是原来那一套
    func testDress() throws {
        var u = Universe(face: "xia", material: "silk", form: "bound", hand: "zhimang"); u.skin = "ink"; let was = u, bare = try JSONEncoder().encode(was)
        let g = Universe.Picks(face: "duobao", material: "qi", hand: "kai", skin: "inlaid")
        u.dress(g, body: "song"); XCTAssertEqual(u.face, "duobao"); XCTAssertEqual(u.material, "qi"); XCTAssertEqual(u.plainFace, "song"); XCTAssertEqual(u.shape, .bound)
        XCTAssertEqual(try JSONDecoder().decode(Universe.self, from: JSONEncoder().encode(u)), was); XCTAssertEqual(try JSONDecoder().decode(Universe.self, from: bare), was)
        u.gold = Universe.Picks(material: "white"); u.dress(g, body: "song"); XCTAssertEqual(u.material, "white"); XCTAssertNil(u.skin); XCTAssertEqual(u.face, "duobao")
        u.gold = Universe.Picks(face: "chun"); u.dress(g, body: "song"); XCTAssertEqual(u.face, "chun"); XCTAssertNil(u.plainFace); XCTAssertEqual(u.material, "qi"); XCTAssertEqual(u.skin, "inlaid")
        // 在主题里自己挑
        u.gold = nil; u.dress(g, body: "song"); u.face = "chun"; u.hand = nil; u.claim(g, body: "song"); XCTAssertEqual(u.gold?.face, "chun"); XCTAssertNil(u.gold?.material); XCTAssertNil(u.plainFace); XCTAssertNil(u.hand)
        let back = try JSONDecoder().decode(Universe.self, from: JSONEncoder().encode(u)); XCTAssertEqual(back.face, "xia"); XCTAssertEqual(back.gold?.face, "chun")
        u.face = "duobao"; u.hand = "kai"; u.claim(g, body: "song"); XCTAssertNil(u.gold); XCTAssertEqual(u.plainFace, "song")
        u.undress(); u.gold = nil; XCTAssertEqual(u, was); u.undress(); XCTAssertEqual(u, was)
    }

    /// 黄金和玻璃各记各的：在一套里换的字，不跑到另一套里
    func testThemesKeepApart() throws {
        var u = Universe(face: "xia", material: "silk", form: "scroll"); let was = u
        let g = Universe.Picks(face: "duobao", material: "qi", hand: "kai", skin: "inlaid"), c = Universe.Picks(face: "song", material: "white", hand: "kai")
        u.dress(c, body: nil, glass: true); XCTAssertTrue(u.clear); u.face = "chun"; u.claim(c, body: nil, glass: true); XCTAssertEqual(u.glass?.face, "chun"); XCTAssertNil(u.gold)
        u.dress(g, body: "song"); XCTAssertFalse(u.clear); XCTAssertEqual(u.face, "duobao"); u.material = "white"; u.skin = nil; u.claim(g, body: "song"); XCTAssertEqual(u.gold?.material, "white"); XCTAssertEqual(u.glass?.face, "chun")
        let back = try JSONDecoder().decode(Universe.self, from: JSONEncoder().encode(u)); XCTAssertEqual(back.face, "xia"); XCTAssertEqual(back.glass?.face, "chun"); XCTAssertEqual(back.gold?.material, "white")
        u.dress(c, body: nil, glass: true); XCTAssertEqual(u.face, "chun"); XCTAssertEqual(u.material, "white"); u.undress(); u.gold = nil; u.glass = nil; XCTAssertEqual(u, was)
    }

    /// 书封的色相：取最大的一块颜色；黑白的没有
    func testCoverHue() {
        func at(_ r: Float, _ g: Float, _ b: Float, _ n: Int) -> [SIMD3<Float>] { Array(repeating: SIMD3(r, g, b), count: n) }
        XCTAssertNil(Hue.main(at(0.9, 0.9, 0.88, 900) + at(0.1, 0.1, 0.1, 100)))
        let red = Hue.main(at(0.95, 0.94, 0.92, 600) + at(0.75, 0.12, 0.10, 300) + at(0.1, 0.2, 0.7, 100)) ?? -1; XCTAssertTrue((15...40).contains(red), "\(red)")
        let blue = Hue.main(at(0.10, 0.20, 0.55, 500) + at(0.9, 0.8, 0.2, 60)) ?? -1; XCTAssertTrue((250...280).contains(blue), "\(blue)")
        let green = Hue.main(at(0.20, 0.45, 0.25, 1000)) ?? -1; XCTAssertTrue((135...165).contains(green), "\(green)")
    }

    /// 主题：默认是纸，认不出的也当纸；金跟着系统深浅换面，纯白纯黑只换配色不换排法；配色都看得清
    func testTheme() throws {
        let d = UserDefaults(suiteName: "theme-test")!; d.removePersistentDomain(forName: "theme-test")
        XCTAssertEqual(Theme.load(d), Theme()); XCTAssertNil(Theme().look(dark: true)); d.set(Data("x".utf8), forKey: "theme"); XCTAssertEqual(Theme.load(d).kind, .paper)
        var t = Theme(kind: .gold); t.keep(d); XCTAssertEqual(Theme.load(d), t)
        XCTAssertEqual(t.look(dark: false)?.material, "su"); XCTAssertEqual(t.look(dark: true)?.material, "qi")
        t.side = .qi; t.ground = .white; let w = try XCTUnwrap(t.look(dark: true)); XCTAssertFalse(w.su); XCTAssertFalse(w.dark); XCTAssertEqual(w.material, "white"); XCTAssertEqual(w.picks.face, "duobao")
        func light(_ h: Int) -> Double { let c = [16, 8, 0].map { (s: Int) -> Double in let v = Double(h >> s & 255) / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }; return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2] }
        func ratio(_ a: Int, _ b: Int) -> Double { let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
        for side in Theme.Side.allCases { for g in Theme.Ground.allCases { for dark in [true, false] {
            let k = try XCTUnwrap(Theme(kind: .gold, side: side, ground: g).look(dark: dark)).tones
            for paper in [k.base, k.panel, k.foot] { XCTAssertGreaterThan(ratio(k.ink, paper), 12); XCTAssertGreaterThan(ratio(k.mine, paper), 15); XCTAssertGreaterThan(ratio(k.dim, paper), 5); XCTAssertGreaterThan(ratio(k.icon, paper), 6.5) }
            XCTAssertGreaterThan(ratio(k.label, k.button), 7)
        } } }
        // 玻璃：跟着系统换两面；固定用书页、系统是深色时底是黑的；纯白纯黑不换排法
        let p = try XCTUnwrap(Theme(kind: .glass).look(dark: false)), n = try XCTUnwrap(Theme(kind: .glass).look(dark: true))
        XCTAssertTrue(p.glass && p.su && !p.dark); XCTAssertEqual(p.material, "white"); XCTAssertEqual(p.picks.face, "song"); XCTAssertNil(p.picks.skin); XCTAssertTrue(n.glass && !n.su && n.dark); XCTAssertEqual(n.material, "dusk"); XCTAssertEqual(n.body, "song"); XCTAssertNil(n.picks.skin)
        XCTAssertEqual(Theme(kind: .glass, pane: .page).look(dark: true)?.material, "black"); XCTAssertEqual(Theme(kind: .glass, pane: .dusk).look(dark: false)?.dark, true)
        XCTAssertEqual(Theme(kind: .glass, pane: .dusk, ground: .white).look(dark: true).map { [$0.su, $0.dark] }, [false, false]); XCTAssertEqual(Theme(kind: .glass, ground: .black).look(dark: false)?.material, "black")
        for pane in Theme.Pane.allCases { for g in Theme.Ground.allCases { for dark in [true, false] { let k = try XCTUnwrap(Theme(kind: .glass, pane: pane, ground: g).look(dark: dark)).tones; XCTAssertGreaterThan(ratio(k.ink, k.base), 20); XCTAssertGreaterThan(ratio(k.dim, k.base), 5) } } }
        XCTAssertEqual(Theme.Look.edge(0), [4, 9, 4.6, 3]); XCTAssertEqual(Theme.Look.edge(1), [4, 6, 4.6, 6]); XCTAssertEqual(Theme.Look.edge(7), Theme.Look.edge(1))
        d.removePersistentDomain(forName: "theme-test")
    }
}
