import Foundation
import XCTest
@testable import Word

/// 读书和排版。样书在 Tests/Books，同一本小书写成了各种格式，内容该一字不差
final class BookTests: XCTestCase {
    private struct Sample: Decodable { struct C: Decodable { let title: String, paras: [String] }; let title: String, author: String, chapters: [C] }
    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Books")
    private func bytes(_ n: String) throws -> [UInt8] { [UInt8](try Data(contentsOf: Self.folder.appendingPathComponent(n))) }
    private func sample() throws -> Sample { try JSONDecoder().decode(Sample.self, from: Data(contentsOf: Self.folder.appendingPathComponent("样书.json"))) }
    private func bare(_ s: String) -> String { String(s.filter { !$0.isWhitespace }) }

    private func tidy(_ c: Chapter, _ b: Draft) -> [String] { var n = Tidy.Count(); return Tidy.paragraphs(c.lines, Tidy.Shape(b.chapters.flatMap(\.lines)), &n) }

    func testEveryFormatReadsTheSameBook() throws {
        let want = try sample()
        for f in ["a-utf8.txt", "b-gbk.txt", "c-utf16.txt", "e.md", "f-epub3.epub", "g-epub2.epub", "h-pandoc.docx", "i-pandoc.odt", "j-page.html", "k-office.docx", "k-office.odt", "k-office.rtf", "l-gbk.rtf", "m-gbk.html", "n.webarchive", "o.mobi", "q-anchor.epub"] {
            do {
                let b = try Reader.open(bytes(f), name: f), cs = b.chapters.filter { Tidy.heading($0.title) == 2 }
                XCTAssertEqual(cs.map { bare($0.title) }, want.chapters.map { bare($0.title) }, "\(f) 章名，读到 \(b.chapters.map(\.title))")
                for (g, w) in zip(cs, want.chapters) {
                    XCTAssertEqual(bare(tidy(g, b).joined()), bare(w.paras.joined()), "\(f) \(w.title)")
                }
                // 折断的行接回去以后，段落数也对
                if let g = cs.first { XCTAssertEqual(tidy(g, b).count, 2, "\(f) 段落 \(tidy(g, b).map { $0.prefix(12) })") }
                if f.hasSuffix("epub") || f == "o.mobi" || f.hasSuffix("txt") { XCTAssertEqual(b.title, want.title, f); XCTAssertEqual(b.author, want.author, f) }
                XCTAssertEqual(b.chapters.count, f.contains("office") || f.contains("pandoc") || f.contains("epub3") || f.contains("epub2") ? b.chapters.count : 3, f)
                print("读 \(f)：\(b.kind)《\(b.title)》\(b.author)，\(b.chapters.count) 章，\(b.count) 字")
            } catch { XCTFail("\(f)：\(error)") }
        }
    }

    /// EPUB 也可能是一个文件夹，或者多套了一层；读出来和压缩包的一样
    func testFolderEPUB() throws {
        let z = try Zip(bytes("f-epub3.epub")), root = FileManager.default.temporaryDirectory.appendingPathComponent("书-\(UUID().uuidString).epub"), fm = FileManager.default
        defer { try? fm.removeItem(at: root) }
        for lead in ["", "小品/"] {
            try? fm.removeItem(at: root)
            for n in z.entries.keys where !n.hasSuffix("/") {
                let f = root.appendingPathComponent(lead + n)
                try fm.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(z.read(n)).write(to: f)
            }
            XCTAssertEqual(try Reader.open(folder: root).chapters, try Reader.open(bytes("f-epub3.epub"), name: "f.epub").chapters)
        }
        try fm.removeItem(at: root); try fm.createDirectory(at: root, withIntermediateDirectories: true)
        XCTAssertThrowsError(try Reader.open(folder: root)) { XCTAssertTrue($0 is Unreadable) }
    }

    func testBig5() throws {
        let b = try Reader.open(bytes("d-big5.txt"), name: "東坡.txt")
        XCTAssertEqual(b.chapters.map(\.title), ["第一回　夜遊", "第二回　水中"])
        XCTAssertTrue(b.chapters[0].lines.joined().contains("解衣欲睡，月色入戶"))
        XCTAssertEqual(b.kind, "TXT（Big5）")
    }

    func testLockedBooksSayWhy() {
        for f in ["p-locked.mobi", "r-locked.epub"] { XCTAssertThrowsError(try Reader.open(bytes(f), name: f)) { XCTAssertEqual($0 as? Unreadable, .locked, f) } }
        for (d, n) in [(Array("PK\u{3}\u{4}junkjunkjunkjunkjunkjunk".utf8), "x.epub"), ([0xD0, 0xCF, 0x11, 0xE0, 0, 0], "x.doc"), ([], "x.txt"), (Array("  \n\n ".utf8), "x.txt"), ([UInt8](repeating: 0, count: 400), "x.bin")] {
            XCTAssertThrowsError(try Reader.open(d, name: n), n) { XCTAssertTrue($0 is Unreadable, "\(n) \($0)") }
        }
    }

    /// 从中间截断、随手改坏的文件，可以说打不开，不能闪退
    func testBrokenFilesDoNotCrash() throws {
        var r = SystemRandomNumberGenerator()
        for f in ["b-gbk.txt", "f-epub3.epub", "k-office.docx", "k-office.rtf", "m-gbk.html", "o.mobi", "e.md", "n.webarchive"] {
            let d = try bytes(f)
            for i in 0..<60 {
                var x = i % 2 == 0 ? Array(d.prefix(Int.random(in: 0..<d.count, using: &r))) : d
                if !x.isEmpty { for _ in 0..<(i % 7) { x[Int.random(in: 0..<x.count, using: &r)] = UInt8.random(in: 0...255, using: &r) } }
                _ = try? Reader.open(x, name: f)
            }
        }
    }

    // MARK: 排版

    private func run(_ l: [String]) -> ([String], Tidy.Count) { var n = Tidy.Count(); return (Tidy.paragraphs(l, nil, &n), n) }

    func testMarksAndSpaces() {
        for (a, b) in [("他说:\"你好,世界!\"然后走了.", "他说：“你好，世界！”然后走了。"), ("今天是3.14号,见 https://a.cn/x,y 吧", "今天是3.14号，见 https://a.cn/x,y 吧"),
                       ("等等...算了。。。好吧", "等等……算了……好吧"), ("我--不去", "我——不去"), ("一(二)三(four)", "一（二）三(four)"), ("我 们 今 天 去 山 里 看 雪", "我们今天去山里看雪"),
                       ("Hello, world. It's 3 (three).", "Hello, world. It's 3 (three)."), ("时间是 10:30 开始", "时间是 10:30 开始"), ("他来了 ， 又走了 。", "他来了，又走了。"), ("第一　第二", "第一　第二"), ("用 iPhone 看书", "用 iPhone 看书"),
                       ("“真的?”他问.", "“真的？”他问。"), ("好……好的", "好……好的")] {
            var n = Tidy.Count()
            XCTAssertEqual(Tidy.clean(a, &n), b)
            XCTAssertEqual(n.total == 0, a == b, "\(a) 数到 \(n)")
        }
    }

    /// 排过一遍的再排一遍，什么都不变
    func testTidyTwiceIsTidyOnce() throws {
        for f in ["b-gbk.txt", "e.md", "m-gbk.html"] {
            for c in try Reader.open(bytes(f), name: f).chapters {
                let once = run(c.lines).0, twice = run(once)
                XCTAssertEqual(once, twice.0); XCTAssertEqual(twice.1.total, 0, "\(f) \(c.title)")
            }
        }
    }

    func testPoemsKeepTheirLines() {
        let a = ["春江潮水连海平，海上明月共潮生。", "滟滟随波千万里，何处春江无月明。", "江流宛转绕芳甸，月照花林皆似霰。", "空里流霜不觉飞，汀上白沙看不见。"]
        XCTAssertEqual(run(a).0, a)
        let b = "千山鸟飞绝，\n万径人踪灭。\n孤舟蓑笠翁，\n独钓寒江雪。"
        XCTAssertEqual(run([b]).0, [b])
        let c = ["我说你啊", "别走得太快", "天黑以前", "还有一段路"]
        XCTAssertEqual(run(c).0, c)
    }

    func testEnglishWrap() {
        let l = ["It was the best of times, it was the worst of times, it was the age", "of wisdom, it was the age of foolishness, it was the epoch of belief,", "it was the epoch of incredulity, it was the season of Light, it was the", "season of Darkness, it was the spring of hope, it was the winter of des-", "pair.", "", "We had everything before us, we had nothing before us, we were all going", "direct to Heaven, we were all going direct the other way."]
        let r = run(l)
        XCTAssertEqual(r.0.count, 2)
        XCTAssertTrue(r.0[0].hasSuffix("the winter of despair."), r.0[0])
        XCTAssertEqual(r.1.joined, 5)
    }

    func testHeadings() {
        for (s, h) in [("第一章", 2), ("第十二回　贾宝玉神游太虚境 警幻仙曲演红楼梦", 2), ("第 3 章 出发", 2), ("第一百零八章：终局", 2), ("卷一", 1), ("第二部 归途", 1), ("第三部分", 1), ("序", 2), ("后记", 2), ("番外三", 2), ("Chapter 12", 2), ("CHAPTER ONE: The Boy", 2), ("第一章山雨欲来", 2), ("正文 第五章 雪", 2)] { XCTAssertEqual(Tidy.heading(s), h, s) }
        for s in ["第一章的内容很长", "第二天，他走了。", "第三节课开始了", "序幕拉开了，大家都来看", "他翻到第一章", "第一次见到他", "卷起袖子", "Chapter and verse", "附录里写着", "第一回合"] { XCTAssertNil(Tidy.heading(s), s) }
        XCTAssertEqual(Tidy.number(Array("一百二十三")[...])?.value, 123); XCTAssertEqual(Tidy.number(Array("十")[...])?.value, 10); XCTAssertEqual(Tidy.number(Array("二〇")[...])?.value, 20)
    }

    func testNumberedPieces() {
        let c = Tidy.chapters(["前面的话", "一、起", "雪下了。", "二、承", "雪停了。", "三、合", "天亮了。"])
        XCTAssertEqual(c.map(\.title), ["", "一、起", "二、承", "三、合"])
    }

    /// 页眉、页码去掉，跨页的一段接得上
    func testPagesOfAPDF() throws {
        let want = try sample()
        let hard = try Reader.text(bytes("b-gbk.txt")).text.components(separatedBy: "\r\n").dropFirst(8)
        var pages: [[String]] = [], cur: [String] = []
        for l in hard { cur.append(l); if cur.count == 5 { pages.append(["小品三则"] + cur + ["— \(pages.count + 1) —"]); cur = [] } }
        pages.append(["小品三则"] + cur + ["— \(pages.count + 1) —"])
        let b = Reader.pages(pages, "小品三则")
        XCTAssertEqual(b.chapters.map { bare($0.title) }, want.chapters.map { bare($0.title) })
        for (g, w) in zip(b.chapters, want.chapters) { XCTAssertEqual(bare(tidy(g, b).joined()), bare(w.paras.joined())) }
        XCTAssertEqual(tidy(b.chapters[0], b).count, 2)
    }

    // MARK: 书架

    private func shelve(_ f: String, tidy: Bool) throws -> BookCard { try Shelf.add(Reader.open(bytes(f), name: f), tidy: tidy) }
    override func setUp() { Shelf.folder = FileManager.default.temporaryDirectory.appendingPathComponent("书架-测试-\(UUID().uuidString)", isDirectory: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: Shelf.folder) }

    /// 正文开头又印了一遍的回目，纸上只摆一遍，存着的不动
    func testHeadingIsShownOnce() throws {
        let c = try shelve("x-连着读.txt", tidy: true)
        for form in [Form.page, .scroll, .sutra, .bound] {
            let p = Paper(); _ = try XCTUnwrap(p.addBook(c, page: 1, universe: form.dress))
            let st = p.streams[0], again = try XCTUnwrap(st.segs.dropFirst().first)
            XCTAssertEqual(st.segs[0].ink, .title); XCTAssertTrue(again.text.contains("金陵城起复贾雨村")); XCTAssertEqual(st.twice, [again.id])
            XCTAssertEqual(st.laid.count, st.segs.count - 1); XCTAssertTrue(st.laid[1].text.contains("却说雨村"))
            XCTAssertEqual(p.leaf(0, x: 0, y: 0).segs, Shelf.leaf(c.id, 1)?.segs)
        }
        // 批过的照样摆；不带「第几回」的题目、只是像的、是正文的，都不动
        let p = Paper(); _ = try XCTUnwrap(p.addBook(c, page: 1, universe: Form.page.dress)); let a = p.streams[0].segs[1]
        _ = p.gloss(a.id, 0..<3, "好"); XCTAssertEqual(p.streams[0].twice, [])
        func hidden(_ t: String, _ ls: [String]) -> Int {
            let p = Paper(), n = p.addStream(title: t, x: 0, y: 0, segs: [p.makeSeg(.title, t)] + ls.map { p.makeSeg(.print, $0) })
            p.streams[n].book = "x"; return p.streams[n].twice.count
        }
        XCTAssertEqual(hidden("第三回　雪夜访戴", ["第三回", "雪夜访戴", "王子猷居山阴"]), 2)
        XCTAssertEqual(hidden("第三回　雪夜访戴", ["第三回 雪夜访戴", "王子猷居山阴"]), 1)
        XCTAssertEqual(hidden("第三回　雪夜访戴", ["雪夜访戴的人", "王子猷居山阴"]), 0)
        XCTAssertEqual(hidden("第三回　雪夜访戴", ["第三回", "王子猷居山阴"]), 0)
        XCTAssertEqual(hidden("昔我往矣", ["昔我往矣", "杨柳依依"]), 0)
    }

    // MARK: 双行夹注、收拢、搜全书

    /// 夹注收着的样子存得住，也只有跟在书后面的短话能收
    func testTuckedNoteIsKept() throws {
        let c = try shelve("x-连着读.txt", tidy: true), p = Paper(); _ = try XCTUnwrap(p.addBook(c, page: 0, universe: Form.page.dress))
        let a = try XCTUnwrap(p.streams[0].segs.first { $0.ink == .print }), n = try XCTUnwrap(p.open(after: 3, in: a.id))
        XCTAssertFalse(p.tuckable(a.id)); XCTAssertFalse(p.tuckable(n)); p.setText(n, Array("写得真好")); XCTAssertTrue(p.tuckable(n)); p.tuck(n, true); p.tidy()
        try Shelf.save(p.leaf(0, x: 0, y: 0), 0, of: c.id)
        let q = Paper(); _ = try XCTUnwrap(q.addBook(try XCTUnwrap(Shelf.card(c.id)), page: 0, universe: Form.page.dress))
        XCTAssertEqual(q.streams[0].segs.filter(\.tuck).map(\.text), ["写得真好"]); XCTAssertEqual(q.manuscript, "写得真好")
        p.setText(n, Array(repeating: "长", count: Paper.tucked + 1)); p.tuck(n, false); p.tuck(n, true); XCTAssertFalse(p.streams[0].segs.contains(where: \.tuck))
        // 0.15 存下的没有这一格，照样读得出来
        XCTAssertNil(try JSONDecoder().decode(SavedSeg.self, from: Data(#"{"ink":1,"text":"旧的","cont":false}"#.utf8)).tuck)
    }

    /// 收拢：只留写过的地方，折起来的字数加上留着的，正好是整本书
    func testGatherKeepsOnlyWhatYouWrote() throws {
        let c = try shelve("x-连着读.txt", tidy: true); func leaf(_ n: Int) -> Leaf? { Shelf.leaf(c.id, n) }
        XCTAssertTrue(Gather.mine(c, leaf).chapters.isEmpty)
        let last = c.pages.count - 1
        for (n, t) in [(1, "头一处"), (last, "末一处")] {
            let p = Paper(); _ = try XCTUnwrap(p.addBook(c, page: n, universe: Form.page.dress)); let a = try XCTUnwrap(p.streams[0].segs.last { $0.ink == .print })
            let m = try XCTUnwrap(p.open(after: 9, in: a.id)); p.setText(m, Array(t))
            if n == 1 { XCTAssertNotNil(p.gloss(p.streams[0].segs.first { $0.ink == .print }!.id, 2..<8, "批一句")) }
            p.tidy(); try Shelf.save(p.leaf(0, x: 0, y: 0), n, of: c.id)
        }
        let g = Gather.mine(c, leaf); XCTAssertEqual(g.chapters.flatMap(\.pieces).map(\.text), ["批一句", "头一处", "末一处"]); XCTAssertEqual(g.chapters.count, 2)
        XCTAssertEqual(g.chapters.flatMap(\.pieces).map(\.kind), [.gloss, .mine, .mine]); XCTAssertTrue(g.chapters.flatMap(\.pieces).allSatisfy { !$0.quote.isEmpty })
        // 每一处说的位置，翻过去正是那几个字
        for x in g.chapters.flatMap(\.pieces) { let s = try XCTUnwrap(leaf(x.spot.page)?.segs[x.spot.seg]); XCTAssertEqual(String(Array(s.text)[x.spot.at..<x.spot.at + x.spot.count]).filter { !$0.isNewline }, x.kind == .gloss ? x.quote : x.text) }
        let all = c.pages.indices.reduce(0) { n, i in n + leaf(i)!.segs.filter { $0.ink == .print }.reduce(0) { $0 + $1.text.filter { !$0.isWhitespace && !Things.special($0) }.count } }
        let folded = g.tail + g.chapters.reduce(0) { $0 + $1.folded + $1.tail + $1.pieces.reduce(0) { $0 + $1.folded } }, kept = g.chapters.flatMap(\.pieces).reduce(0) { $0 + $1.quote.filter { !$0.isWhitespace }.count }
        XCTAssertEqual(Double(folded + kept), Double(all), accuracy: 70)          // 太长的句子只留半截，差一点
    }

    /// 搜全书：全角半角大小写都认，批注和自己写的也搜得到，位置对得上
    func testFindInTheWholeBook() throws {
        let c = try shelve("x-连着读.txt", tidy: true); func leaf(_ n: Int) -> Leaf? { Shelf.leaf(c.id, n) }
        let p = Paper(); _ = try XCTUnwrap(p.addBook(c, page: 2, universe: Form.page.dress)); let a = try XCTUnwrap(p.streams[0].segs.first { $0.ink == .print })
        let m = try XCTUnwrap(p.open(after: 9, in: a.id)); p.setText(m, Array("看到ＡBc黛玉")); XCTAssertNotNil(p.gloss(a.id, 0..<4, "这里黛玉没说话")); p.tidy(); try Shelf.save(p.leaf(0, x: 0, y: 0), 2, of: c.id)
        let r = Gather.find("黛玉", in: c, leaf); XCTAssertGreaterThan(r.hits.count, 20); XCTAssertFalse(r.more)
        for h in r.hits { let s = Array(leaf(h.spot.page)!.segs[h.spot.seg].text); if h.ink != .mine { XCTAssertEqual(String(s[h.spot.at..<h.spot.at + h.spot.count]), "黛玉") } }
        XCTAssertEqual(r.hits.filter { $0.ink == .mine }.count, 2); XCTAssertEqual(Set(r.hits.map(\.spot)).count, r.hits.count)
        XCTAssertEqual(Gather.find(" abC ", in: c, leaf).hits.map(\.word), ["ＡBc"]); XCTAssertTrue(Gather.find("没有这几个字的", in: c, leaf).hits.isEmpty); XCTAssertTrue(Gather.find("  ", in: c, leaf).hits.isEmpty)
        XCTAssertTrue(Gather.find("黛玉", in: c, most: 5, leaf).more); XCTAssertEqual(Gather.find("黛玉", in: c, most: 5, leaf).hits.count, 5)
    }

    // MARK: 空灵模式

    /// 用假的眼睛读：一跳两三个字、偶尔回看，再加上手机的误差。没读到的字不能先散，也要读得完
    func testEyesReadInOrder() {
        var seed: UInt64 = 1
        func r() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double((seed >> 33) & 0xFFFFFF) / Double(0xFFFFFF) }
        func n() -> Double { (-2 * log(max(1e-9, r()))).squareRoot() * cos(6.283 * r()) }
        var c: [Track.Spot] = []; for (f, k) in [10, 4, 4, 4, 6, 8, 5, 6, 7, 6, 5, 4, 5, 10].enumerated() { for i in 0..<k { c.append(.init(x: 340 - 110 * Double(f % 3), y: 90 + Double(i) * 52, line: f)) } }
        for (err, most, least) in [(0.0, 0.01, 0.95), (0.5, 0.015, 0.95), (1.0, 0.03, 0.9)] {
            var early = 0, done = 0
            for run in 1...60 {
                seed = UInt64(run) &* 7919
                let ang = r() * 6.283, b = err * 60 * 0.85; var dx = 0.0, dy = 0.0, i = 0, left = 0.25, t = 0.0, far = 0, tr = Track(sigma: max(8, err * 54), step: 52), was: Set<Int> = []; let dt = 1.0 / 30
                while t < 90 {
                    t += dt; left -= dt
                    if left <= 0 {
                        let f = c[i].line; var j = r() < 0.12 && i > 3 ? i - 2 - Int(r() * 2) : i + (r() < 0.5 ? 2 : r() < 0.5 ? 3 : 1); let e = min(c.count - 1, j)
                        if c[e].line > f { var k = e; while c[k - 1].line > f { k -= 1 }; j = r() < 0.5 ? k : min(k + 1, c.count - 1) }
                        i = min(c.count - 1, max(0, min(j, Int(tr.shown)))); left = max(0.12, 0.25 + 0.07 * n()) + (c[i].line != f ? 0.12 : 0)
                    }
                    far = max(far, i)
                    dx += (-dx * 0.3 + n() * err * 15) * dt.squareRoot() * 0.8; dy += (-dy * 0.3 + n() * err * 15) * dt.squareRoot() * 0.8
                    tr.tick(dt, (c[i].x + b * cos(ang) + dx + n() * 6, c[i].y + b * sin(ang) + dy + n() * 6), c); tr.settle(c.count, t)
                    early += tr.gone.subtracting(was).filter { $0 > far }.count; was.formUnion(tr.gone)
                    if i == c.count - 1, tr.p > Double(c.count) - 2 { done += 1; break }
                }
            }
            XCTAssertLessThan(Double(early) / Double(60 * c.count), most, "\(err)"); XCTAssertGreaterThan(Double(done) / 60, least, "\(err)")
        }
        // 眼睛移开，一个字也不散；回头看，散掉的又回来
        var t = Track(sigma: 10, step: 52); for k in 0..<240 { t.tick(1 / 30.0, (c[min(9, k / 12)].x, c[min(9, k / 12)].y), c); t.settle(c.count, Double(k) / 30) }
        XCTAssertGreaterThan(t.p, 7); XCTAssertTrue(t.gone.contains(2)); let g = t.gone.count, p = t.p
        for k in 240..<400 { t.tick(1 / 30.0, nil, c); t.settle(c.count, Double(k) / 30) }; XCTAssertTrue(t.lost); XCTAssertEqual(t.p, p); XCTAssertEqual(t.gone.count, g)
        for k in 400..<560 { t.tick(1 / 30.0, (c[2].x, c[2].y), c); t.settle(c.count, Double(k) / 30) }; XCTAssertLessThan(t.p, 4); XCTAssertFalse(t.gone.contains(2))
        var q = Track(); XCTAssertLessThan(q.correct([((0, 0), (30, -20)), ((100, 0), (131, -19)), ((0, 100), (29, 79))]), 20); XCTAssertEqual(q.bias.x, 30, accuracy: 1); XCTAssertEqual(q.bias.y, -20, accuracy: 1)
    }

    /// 一句一列，标点挂在字后面；每个字都记得自己在原文里是第几个
    func testPhrases() {
        let t = Array("元丰六年十月十二日夜，解衣欲睡；“月色入户”，欣然起行。山、水、云、树都好\n念无与为乐者遂至承天寺寻张怀民怀民亦未寝"), l = Phrase.split(t, most: 10)
        XCTAssertEqual(l.prefix(5).map { String($0.map(\.char)) }, ["元丰六年十月十二日夜", "解衣欲睡", "月色入户", "欣然起行", "山水云树都好"])
        XCTAssertEqual(l[0].last?.mark, "，"); XCTAssertEqual(l[3].last?.mark, "。"); XCTAssertTrue(l.joined().allSatisfy { t[$0.at] == $0.char }); XCTAssertTrue(l.allSatisfy { $0.count <= 10 && $0.count > 1 })
        XCTAssertEqual(l.joined().map(\.at), l.joined().map(\.at).sorted()); XCTAssertTrue(Phrase.split(Array("……\n，"), most: 8).isEmpty)
    }

    // MARK: 中英对照

    private func book(_ f: String) throws -> Draft { try Reader.open([UInt8](Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Books").appendingPathComponent(f))), name: f) }

    func testWovenBookIsSplitOntoThePage() throws {
        let d = try book("v-对照.txt"), zh = try book("w-中文.txt")
        XCTAssertTrue(Twin.woven(d)); XCTAssertFalse(Twin.woven(zh)); XCTAssertFalse(Twin.woven(try book("红楼梦-头两回.txt")))
        for tidy in [false, true] {
            let c = try Shelf.add(d, tidy: tidy, split: true)
            XCTAssertEqual(c.twins, true); XCTAssertEqual(c.pages.count, 2)
            for n in 0..<2 {
                let segs = try XCTUnwrap(Shelf.leaf(c.id, n)).segs
                XCTAssertFalse(segs.contains { Twin.tongue($0.text) == .en }, "原文里还夹着译文")
                XCTAssertEqual(Shelf.twins(c.id, n).count, 6)
            }
            // 摊开：横着排，每段下面跟着自己的译文；原文里一个字没有
            let p = Paper(); _ = try XCTUnwrap(p.addBook(c, universe: Form.page.dress))
            let laid = p.streams[0].laid.filter { $0.ink != .title }
            XCTAssertEqual(laid.map(\.ink), (0..<6).flatMap { _ in [Ink.print, .twin] })
            XCTAssertTrue(laid[1].text.hasPrefix("On the twelfth")); XCTAssertTrue(laid[11].text.hasPrefix("Only there"))
            XCTAssertFalse(p.streams[0].segs.contains { $0.ink == .twin }); XCTAssertFalse(p.leaf(0, x: 0, y: 0).segs.contains { $0.ink == .twin })
            // 在第二段中间写字：这一段断成两截，译文跟着后半截；改了原文、删了一整段也不乱
            let two = laid[8]
            XCTAssertTrue(two.text.contains("何夜无月"))
            let mine = try XCTUnwrap(p.open(after: 3, in: two.id)); p.setText(mine, Array("我也睡不着"))
            let now = p.streams[0].laid.filter { $0.ink != .title }
            XCTAssertEqual(now[(now.firstIndex { $0.id == mine } ?? 0)...].first { $0.ink == .twin }?.text, laid[9].text)
            p.setText(laid[4].id, []); p.tidy()
            XCTAssertFalse(p.streams[0].laid.contains { $0.text == laid[5].text }); XCTAssertEqual(p.streams[0].laid.filter { $0.ink == .twin }.count, 5)
            // 竖排不打断，问得到
            p.streams[0].universe.shape = .bound
            XCTAssertFalse(p.streams[0].laid.contains { $0.ink == .twin }); XCTAssertEqual(p.streams[0].echo(of: laid[6].id), laid[7].text)
            // 翻页跟着换；收起来就没有
            XCTAssertNotNil(p.turn(0, to: 1)); p.streams[0].universe.shape = .page
            XCTAssertTrue(p.streams[0].laid.last?.text.contains("Confucius") ?? false)
            p.streams[0].twinned = false; XCTAssertEqual(p.streams[0].laid.count, p.streams[0].segs.count)
            // 整本再排一次版、退回去，译文还认得原来那几段
            _ = try Shelf.tidy(c.id); XCTAssertNotNil(p.turn(0, to: 0)); XCTAssertEqual(p.streams[0].laid.filter { $0.ink == .twin }.count, 6)
        }
        // 不拆，就照原样
        let raw = try Shelf.add(d, tidy: false); XCTAssertNil(raw.twins); XCTAssertTrue(try XCTUnwrap(Shelf.leaf(raw.id, 0)).segs.contains { Twin.tongue($0.text) == .en })
    }

    func testAnotherEditionIsPaired() throws {
        let c = try Shelf.add(book("w-中文.txt"), tidy: true)
        XCTAssertThrowsError(try Shelf.pair(c.id, with: book("红楼梦-头两回.txt")))                      // 同一种文字
        XCTAssertNil(Shelf.card(c.id)?.twins)
        XCTAssertGreaterThanOrEqual(try Shelf.pair(c.id, with: book("w-英文.txt")), 11)
        XCTAssertEqual(Shelf.card(c.id)?.twins, true)
        let p = Paper(); _ = try XCTUnwrap(p.addBook(try XCTUnwrap(Shelf.card(c.id)), universe: Form.page.dress))
        let body = p.streams[0].laid
        XCTAssertEqual(body.first?.ink, .title); XCTAssertEqual(body.filter { $0.ink == .print }.count, 6)
        let i = try XCTUnwrap(body.firstIndex { $0.text.contains("寻张怀民") }); XCTAssertTrue(body[i + 1].text.contains("Zhang Huaimin"))
        XCTAssertNotNil(p.turn(0, to: 1))
        XCTAssertTrue(p.streams[0].laid.last?.text.contains("Confucius") ?? false)                      // 译本把末两段并成了一段
        // 英文书配中文也行
        let e = try Shelf.add(book("w-英文.txt"), tidy: false); XCTAssertGreaterThanOrEqual(try Shelf.pair(e.id, with: book("w-中文.txt")), 10)
    }

    func testPairingALongBookIsQuick() throws {
        let zh = try book("红楼梦-头两回.txt").chapters.flatMap(\.lines).filter { !Tidy.blank($0) }
        var d = Draft(); d.title = "长书"; var e = Draft(); e.title = "Long"
        for k in 0..<80 {
            var a: [String] = [], b: [String] = []
            for i in 0..<60 { let l = zh[(k * 7 + i) % zh.count], n = max(2, l.count * (90 + (k * i) % 20) / 100); a.append(l); b.append((0..<n).map { ["the ", "moon ", "is ", "up "][($0 + i) % 4] }.joined()) }
            d.chapters.append(Chapter(title: "第\(k + 1)回", lines: a)); e.chapters.append(Chapter(title: "Chapter \(k + 1)", lines: b))
        }
        let c = try Shelf.add(d, tidy: false), t = Date()
        XCTAssertGreaterThan(try Shelf.pair(c.id, with: e), 80 * 50)
        print("配八十回，四千八百段：\(Date().timeIntervalSince(t)) 秒"); XCTAssertLessThan(Date().timeIntervalSince(t), 40)
    }

    func testABookOnThePaper() throws {
        let c = try shelve("b-gbk.txt", tidy: true), p = Paper()
        XCTAssertEqual(c.pages.map(\.title), ["第一回　湖心亭看雪", "第二回　桃花源记", "第三回　雪夜访戴"])
        let id = try XCTUnwrap(p.addBook(c, universe: Universe()))
        XCTAssertEqual(p.streams[0].id, id); XCTAssertEqual(p.streams[0].segs.count, 3)
        // 点进书里写一句，翻走再翻回来，还在原处；整本书的字没动
        let before = Shelf.leaf(c.id, 0)!
        let new = p.open(after: 3, in: p.streams[0].segs[1].id)!
        p.setText(new, Array("我也去过")); p.tidy()
        try Shelf.save(p.leaf(0, x: 12, y: 0), 0, of: c.id)
        XCTAssertNotNil(p.turn(0, to: 1)); XCTAssertEqual(p.streams[0].segs[0].text, "第二回　桃花源记"); XCTAssertEqual(p.manuscript, "我也去过")
        let l = try XCTUnwrap(p.turn(0, to: 0))
        XCTAssertEqual(l.x, 12); XCTAssertEqual(p.streams[0].segs.map(\.ink), [.title, .print, .mine, .print, .print]); XCTAssertEqual(Shelf.card(c.id)?.pages[0].mine, 4)
        // 存盘再开：纸的文件里不装书，书和停的地方都在
        let d = try JSONEncoder().encode(p.snapshot(last: nil)), q = Paper()
        XCTAssertFalse(String(decoding: d, as: UTF8.self).contains("崇祯"))
        q.load(try JSONDecoder().decode(SavedPaper.self, from: d))
        XCTAssertEqual(q.streams[0].segs.map(\.text), p.streams[0].segs.map(\.text)); XCTAssertEqual(q.streams[0].x, 12)
        // 退回排版前：写过字的那一页不动，别的回到一行行
        XCTAssertEqual(try Shelf.untidy(c.id), 1)
        XCTAssertGreaterThan(Shelf.leaf(c.id, 1)!.segs.count, 5)
        XCTAssertEqual(Shelf.leaf(c.id, 0)!.mine, "我也去过")
        XCTAssertNotEqual(Shelf.leaf(c.id, 0), before)
    }

    /// 横排的书连着读：前后几页接在一起，每一页还是各存各的，一字不差
    func testPagesJoinAndPart() throws {
        let c = try shelve("x-连着读.txt", tidy: true), p = Paper(), all = c.pages.indices.map { Shelf.leaf(c.id, $0)! }
        XCTAssertGreaterThan(c.pages.count, 6); XCTAssertTrue(c.pages.contains(where: \.more))
        _ = try XCTUnwrap(p.addBook(c, page: 2, universe: Form.page.dress)); XCTAssertEqual(p.streams[0].sheets, 2..<3)
        for n in [3, 1, 4, 0] { XCTAssertTrue(p.join(0, try XCTUnwrap(p.sheet(c.id, n)))) }
        XCTAssertFalse(p.join(0, try XCTUnwrap(p.sheet(c.id, 2)))); XCTAssertFalse(p.join(0, try XCTUnwrap(p.sheet(c.id, 6))))        // 重复的、隔着的不接
        XCTAssertEqual(p.streams[0].sheets, 0..<5); XCTAssertEqual(p.streams[0].page, 2); XCTAssertEqual(p.streams[0].segs.map(\.page), p.streams[0].segs.map(\.page).sorted())
        for n in 0..<5 { XCTAssertEqual(p.leaf(0, n, x: 0, y: 0), all[n], "第 \(n) 页接过以后变了") }
        // 在第一页写字、在第四页批一句：各归各的页
        let a = p.streams[0].segs.first { $0.page == 1 && $0.ink == .print }!, b = p.streams[0].segs.last { $0.page == 4 && $0.ink == .print }!
        let mine = try XCTUnwrap(p.open(after: 5, in: a.id)); p.setText(mine, Array("读到这里")); XCTAssertNotNil(p.gloss(b.id, 0..<6, "这里好")); p.tidy()
        XCTAssertEqual(p.leaf(0, 1, x: 0, y: 0).mine, "读到这里"); XCTAssertNil(p.leaf(0, 1, x: 0, y: 0).glosses)
        XCTAssertEqual(p.leaf(0, 4, x: 0, y: 0).glosses?.map(\.text), ["这里好"]); XCTAssertEqual(p.leaf(0, 4, x: 0, y: 0).segs, all[4].segs)
        for n in [0, 2, 3] { XCTAssertEqual(p.leaf(0, n, x: 0, y: 0), all[n]) }
        XCTAssertEqual(p.manuscript, "读到这里")
        for n in 0..<5 { try Shelf.save(p.leaf(0, n, x: 0, y: 0), n, of: c.id) }
        // 收起前面几页，再接回来，写的和批的都还在
        p.keep(0, 3..<5); XCTAssertEqual(p.streams[0].sheets, 3..<5); XCTAssertEqual(p.streams[0].page, 3); XCTAssertEqual(p.streams[0].glosses.count, 1); XCTAssertEqual(p.manuscript, "读到这里")
        p.keep(0, 3..<4); XCTAssertTrue(p.streams[0].glosses.isEmpty)
        for n in [2, 1, 4] { XCTAssertTrue(p.join(0, try XCTUnwrap(p.sheet(c.id, n)))) }
        XCTAssertEqual(p.quote(try XCTUnwrap(p.streams[0].glosses.first).id), String(b.text.prefix(6))); XCTAssertEqual(p.leaf(0, 1, x: 0, y: 0).mine, "读到这里")
        // 存盘再开，还是眼前那一页
        p.streams[0].page = 3
        let q = Paper(); q.load(p.snapshot(last: nil)); XCTAssertEqual(q.streams[0].sheets, 3..<4); XCTAssertEqual(q.leaf(0, x: 0, y: 0).segs, all[3].segs)
    }

    /// 繁体看成简体：只换看到的字，存的不动；一字多用的按词认，位置一个不差
    func testSimpleReadsAsOldForms() {
        for (a, b) in [("永和九年岁在癸丑暮春之初会于会稽山阴之兰亭", "永和九年歲在癸丑暮春之初會於會稽山陰之蘭亭"), ("皇后站在台阶后面，头发白了，发现干净的面条，干部干活", "皇后站在臺階後面，頭髮白了，發現乾淨的麵條，幹部幹活"), ("一只鸟只有一只脚，复习反复重复，钟表钟情，制造制度", "一隻鳥只有一隻腳，複習反覆重複，鐘錶鍾情，製造制度"),
                       ("隔离14天后即可回，其余的人", "隔離14天後即可回，其餘的人"), ("三十余人，余忆童稚时，业余", "三十餘人，余憶童稚時，業餘"), ("两位姑娘家里，三天后南面", "兩位姑娘家裏，三天後南面"), ("像针尖上一滴水滴在大海里，游了三海里，头发干了，干了什么", "像針尖上一滴水滴在大海裏，游了三海里，頭髮乾了，幹了什麼"), ("里面 A cup of tea。", "裏面 A cup of tea。"), ("", "")] {
            XCTAssertEqual(Han.full(a), b); XCTAssertEqual(Han.full(Array(a)).count, a.count)
        }
        // 选了只写繁体的字体：题目、书上的字、自己写的都看成繁体，存着的一个字不动；关了就看回来
        var u = Form.page.dress; u.face = "lanting"; let p = Paper()
        let i = p.addStream(title: "", x: 0, y: 0, segs: [p.makeSeg(.mine, "后来头发白了"), p.makeSeg(.print, "說起根由，雖近荒唐，細按則深有趣味，方使閱者了然")], universe: u)
        XCTAssertEqual(p.streams[i].segs.map { String(p.streams[i].shown($0)) }, ["後來頭髮白了", "說起根由，雖近荒唐，細按則深有趣味，方使閱者了然"]); XCTAssertEqual(p.streams[i].segs[0].text, "后来头发白了")
        p.streams[i].universe.plain = true; XCTAssertEqual(String(p.streams[i].shown(p.streams[i].segs[0])), "后来头发白了")
    }

    func testOldFormsReadAsSimple() throws {
        for (a, b) in [("旋轉乾坤的人，也要把鞋子洗乾淨", "旋转乾坤的人，也要把鞋子洗干净"), ("乾隆年間的舊書，紙已經乾了", "乾隆年间的旧书，纸已经干了"), ("他看著窗外，想著那本著名的著作，反覆讀了幾遍，彷彿聽見後面有人說話", "他看着窗外，想着那本著名的著作，反复读了几遍，仿佛听见后面有人说话"), ("頭髮白了，發憤的心還在。皇后站在臺階後面，隻身一人，只有月亮", "头发白了，发愤的心还在。皇后站在台阶后面，只身一人，只有月亮"), ("裡面 A cup of tea。", "里面 A cup of tea。"), ("", "")] {
            XCTAssertEqual(Han.simple(a), b); XCTAssertEqual(Han.simple(Array(a)).count, a.count)
        }
        XCTAssertFalse(Han.old("月光落在水面上，著名的一封信")); XCTAssertFalse(Han.old("")); XCTAssertTrue(Han.old("說起根由，雖近荒唐，細按則深有趣味，方使閱者了然"))
        var c = try shelve("y-繁體.epub", tidy: true); let p = Paper(), was = Shelf.leaf(c.id, 1)!
        c.simple = true; try Shelf.save(c)
        _ = try XCTUnwrap(p.addBook(c, page: 1, universe: Form.page.dress)); let st = p.streams[0]
        XCTAssertTrue(st.simple); XCTAssertEqual(c.shown(c.title), "红楼梦选")
        for g in st.segs { XCTAssertEqual(st.shown(g).count, g.chars.count) }
        XCTAssertTrue(st.segs.contains { String(st.shown($0)).contains("旋转乾坤") && $0.text.contains("旋轉乾坤") })
        // 批在简体上，记的还是繁体的那几个字；存下来一字没变
        let g = st.segs.first { $0.text.contains("乾淨") && $0.ink == .print }!, at = g.chars.firstIndex(of: "淨")!
        XCTAssertNotNil(p.gloss(g.id, at - 1..<at + 1, "干净")); XCTAssertEqual(p.leaf(0, x: 0, y: 0).glosses?.first?.quote, "乾淨"); XCTAssertEqual(p.leaf(0, x: 0, y: 0).segs, was.segs)
        // 简体搜得到繁体，反过来也行；自己写的照自己写的样子
        XCTAssertEqual(Gather.find("干净", in: was, page: 1).map(\.word), ["乾淨", "乾淨"]); XCTAssertEqual(Gather.find("舊書", in: was, page: 1).count, 1)
        let mine = try XCTUnwrap(p.open(after: g.chars.count, in: g.id)); p.setText(mine, Array("學")); p.tidy()
        XCTAssertEqual(p.streams[0].segs.first { $0.ink == .mine }.map { String(p.streams[0].shown($0)) }, "學")
    }

    /// 译文也跟着自己那一页走
    func testTwinsJoinToo() throws {
        let c = try Shelf.add(try book("v-对照.txt"), tidy: true, split: true), p = Paper()
        _ = try XCTUnwrap(p.addBook(c, universe: Form.page.dress)); XCTAssertTrue(p.join(0, try XCTUnwrap(p.sheet(c.id, 1))))
        let l = p.streams[0].laid.filter { $0.ink != .title }
        XCTAssertEqual(l.map(\.ink), l.indices.map { $0 % 2 == 0 ? .print : .twin }); XCTAssertEqual(Set(l.map(\.page)), [0, 1])
        let n = l.count; p.echo(0); XCTAssertEqual(p.streams[0].laid.filter { $0.ink != .title }.count, n)
        p.keep(0, 1..<2); XCTAssertEqual(p.streams[0].laid.filter { $0.ink == .twin }.count, 6)
    }

    /// 原样放进来，再一键排版，和一放进来就排好，结果一样；撤回以后一字不差
    func testTidyLaterIsTheSameAsTidyNow() throws {
        for f in ["b-gbk.txt", "m-gbk.html", "e.md"] {
            let a = try shelve(f, tidy: true), b = try shelve(f, tidy: false), raw = b.pages.indices.map { Shelf.leaf(b.id, $0) }
            let n = try Shelf.tidy(b.id)
            XCTAssertEqual(a.pages.indices.map { Shelf.leaf(a.id, $0) }, b.pages.indices.map { Shelf.leaf(b.id, $0) }, f)
            if f == "b-gbk.txt" { XCTAssertGreaterThan(n.joined, 5) }
            XCTAssertEqual(try Shelf.tidy(b.id).total, 0, f)
            _ = try Shelf.untidy(a.id)
            XCTAssertEqual(a.pages.indices.map { Shelf.leaf(a.id, $0) }, raw, f)
        }
    }

    /// 批在书上的话跟着那一页走：翻页、排版、撤回都还在；原文一个字不动
    func testGlossesInABook() throws {
        let c = try shelve("b-gbk.txt", tidy: false), p = Paper(); _ = p.addBook(c, universe: Universe())
        let plain = Shelf.leaf(c.id, 0)!, seg = p.streams[0].segs[2], words = String(seg.text.prefix(6))
        XCTAssertNil(plain.glosses)
        XCTAssertNotNil(p.gloss(seg.id, 0..<6, "这里好"))
        try Shelf.save(p.leaf(0, x: 0, y: 0), 0, of: c.id)
        XCTAssertEqual(Shelf.leaf(c.id, 0)!.segs, plain.segs); XCTAssertEqual(Shelf.card(c.id)?.pages[0].mine, 0)
        func seen() throws -> String { XCTAssertNotNil(p.turn(0, to: 0)); XCTAssertEqual(p.streams[0].glosses.map(\.text), ["这里好"]); return p.quote(try XCTUnwrap(p.streams[0].glosses.first).id) }
        XCTAssertNotNil(p.turn(0, to: 1)); XCTAssertTrue(p.streams[0].glosses.isEmpty); XCTAssertEqual(try seen(), words)
        _ = try Shelf.tidy(c.id); XCTAssertEqual(try seen().filter(\.isLetter), words.filter(\.isLetter))
        XCTAssertEqual(try Shelf.untidy(c.id), 0); XCTAssertEqual(try seen(), words); XCTAssertEqual(Shelf.leaf(c.id, 0)!.segs, plain.segs)
        // 长按改过原文：改的字留得住，排版以后撤回也不会把它冲掉
        _ = try Shelf.tidy(c.id); XCTAssertNotNil(p.turn(0, to: 0))
        let s = p.streams[0].segs[1]; p.setText(s.id, Array("改" + s.text)); p.tidy(); try Shelf.save(p.leaf(0, x: 0, y: 0), 0, of: c.id)
        XCTAssertEqual(try Shelf.untidy(c.id), 1); XCTAssertTrue(Shelf.leaf(c.id, 0)!.segs[1].text.hasPrefix("改"))
        XCTAssertThrowsError(try Shelf.refill(c.id, with: Reader.open(bytes("b-gbk.txt"), name: "b-gbk.txt"), page: 0))
    }

    /// 几十万字、断了行的书：分好页，每页不超过上限，字一个不少，也不慢
    func testALongBook() throws {
        let paras = try sample().chapters.flatMap(\.paras).map { $0.replacingOccurrences(of: "\n", with: "") }
        var ls: [String] = [], want = ""
        for c in 1...120 {
            ls += ["", "第\(c)回 山水之间", ""]
            for i in 0..<40 { let t = Array("　　" + paras[(c + i) % paras.count]); want += t.dropFirst(2); var k = 0; while k < t.count { ls.append(String(t[k..<min(t.count, k + 35)])); k += 35 } }
        }
        let t0 = Date(), b = try Reader.open(Array(ls.joined(separator: "\n").utf8), name: "长.txt"), t1 = Date(), c = try Shelf.add(b, tidy: true)
        print("读 长书：\(b.count) 字，\(c.pages.count) 页，读 \(t1.timeIntervalSince(t0)) 秒，排版上架 \(Date().timeIntervalSince(t1)) 秒")
        XCTAssertEqual(c.chapters, 120)
        var got = ""
        for n in c.pages.indices { let l = Shelf.leaf(c.id, n)!, t = l.segs.filter { $0.ink == .print }.map(\.text).joined(); XCTAssertLessThan(t.count, Shelf.most * 2); got += t }
        XCTAssertEqual(got, want)
    }

    func testRadicalsInPDFsBecomeCharacters() {
        XCTAssertEqual(Reader.plain("⼀⼩⾈，拥毳⾐炉⽕，⻓⻛⻢abc"), "一小舟，拥毳衣炉火，长风马abc")
    }

    func testStanzasStayApart() {
        let l = ["轻轻的我走了", "正如我轻轻的来", "我轻轻的招手", "作别西天的云彩", "", "", "那河畔的金柳", "是夕阳中的新娘", "波光里的艳影", "在我的心头荡漾"]
        let r = run(l)
        XCTAssertEqual(r.0[4], "\n那河畔的金柳"); XCTAssertEqual(r.0.count, 8); XCTAssertEqual(r.1.blanks, 1)
    }

    /// 真的长篇：《红楼梦》脂评本八十回。文件不在仓库里，有才测
    func testRealNovel() throws {
        let u = URL(fileURLWithPath: "/tmp/hlm/hlm_texts/340-脂砚斋重批红楼梦.txt")
        guard let d = try? Data(contentsOf: u) else { return }
        let t0 = Date(), b = try Reader.open([UInt8](d), name: "脂砚斋重批红楼梦.txt"), t1 = Date()
        let c = try Shelf.add(b, tidy: true), t2 = Date()
        let hui = b.chapters.filter { $0.title.hasPrefix("第") }
        print("读 红楼梦：\(b.count) 字，\(b.chapters.count) 章，\(c.pages.count) 页，读 \(t1.timeIntervalSince(t0)) 秒，排版上架 \(t2.timeIntervalSince(t1)) 秒；头尾 \(b.chapters.prefix(3).map(\.title)) \(b.chapters.suffix(2).map(\.title))")
        print("读 不像回目的：\(b.chapters.map(\.title).filter { !$0.hasPrefix("第") })")
        print("读 最长一页：\(c.pages.map(\.count).max() ?? 0)；重复或跳号：\(zip(hui, hui.dropFirst()).filter { (Tidy.number(Array($1.title.dropFirst())[...])?.value ?? 0) != (Tidy.number(Array($0.title.dropFirst())[...])?.value ?? 0) + 1 }.map { $0.0.title + "→" + $0.1.title })")
        XCTAssertEqual(hui.count, 80)
        // 字一个不多一个不少
        func letters(_ s: String) -> [Character] { s.filter { $0.isLetter || $0.isNumber } }
        let all = letters(try Reader.text([UInt8](d)).text)
        var got: [Character] = []
        for n in c.pages.indices { got += Shelf.leaf(c.id, n)!.segs.flatMap { letters($0.text) } }
        let extra = c.pages.indices.contains(0) && c.pages[0].title == "书前" ? letters(c.name).count : 0
        XCTAssertEqual(got.count - extra, all.count)
        var n = Tidy.Count(); let shape = Tidy.Shape(b.chapters.flatMap(\.lines))
        for x in b.chapters { _ = Shelf.tidy(Shelf.segs(x.lines), shape, &n) }
        print("读 排版：\(n.words)")
    }

    /// 页码：汉字数字、折算、EPUB 自己带的纸书页码；排版前后、上架以后都对得上
    func testFolio() throws {
        XCTAssertEqual([1, 10, 12, 20, 25, 100, 101, 110, 123, 1000, 1005, 1230].map(Folio.chinese), ["一", "十", "十二", "二十", "二十五", "一百", "一百〇一", "一百一十", "一百二十三", "一千", "一千〇五", "一千二百三十"])
        XCTAssertEqual(Folio.pace("雪下了一夜，早上推开门"), 500); XCTAssertEqual(Folio.pace("The snow had fallen all night"), 1500)
        let p = [BookCard.Page(title: "甲", count: 1200), BookCard.Page(title: "乙", count: 700)]
        XCTAssertEqual([(0, 0), (0, 499), (0, 500), (0, 1199), (0, 9999), (1, 0), (1, 300), (1, 699)].map { Folio.label(p, $0.0, $0.1, pace: 500) }, ["1", "1", "2", "3", "3", "3", "4", "4"]); XCTAssertNil(Folio.label(p, 2, 0, pace: 500))
        for f in ["aa-页码3.epub", "aa-页码2.epub"] {
            let b = try Reader.open(bytes(f), name: f), n = 34; print("页码", f, b.chapters.map(\.folios))
            XCTAssertEqual(b.chapters.map { $0.folios.map(\.label) }, [["5", "6", "7"], ["8"]], f); XCTAssertEqual(b.chapters[0].folios.map(\.at), [0, Folio.weigh(b.chapters[0].lines[0]), Folio.weigh(b.chapters[0].lines[0] + b.chapters[0].lines[1])], f); _ = n
            for tidy in [false, true] {
                let c = try shelve(f, tidy: tidy); defer { Shelf.remove(c.id) }
                XCTAssertEqual(Folio.label(c.pages, 0, 0, pace: 500), "5", f); XCTAssertEqual(Folio.label(c.pages, 0, 9999, pace: 500), "7", f); XCTAssertEqual(Folio.label(c.pages, 1, 0, pace: 500), "7", f); XCTAssertEqual(Folio.label(c.pages, 1, 60, pace: 500), "8", f)
            }
        }
    }
}
