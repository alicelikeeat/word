import Metal
import simd
import XCTest
@testable import Word

final class WordTests: XCTestCase {
    override class func setUp() { Multiverse.registerFonts() }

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

    func testEveryFaceIsInstalledAndDraws() {
        for f in Multiverse.faces {
            let font = f.font(20)
            if !["", "rounded"].contains(f.ps) { XCTAssertEqual(font.fontName, f.ps, f.name) }
            let c = Array("天地玄黄，abc 123。\n第二行")
            let l = Layout.seg(c, face: f, style: .print)
            XCTAssertEqual(l.carets.count, c.count + 1, f.name)
            XCTAssertEqual(l.width, Layout.Style.print.pitch * 2, f.name)
            XCTAssertFalse(l.glyphs.contains { $0.key.glyph == 0 }, f.name)
        }
    }

    func testStarterTextsHaveNoMissingGlyphs() {
        let p = Paper()
        Texts.fill(p)
        for f in Multiverse.faces { for st in p.streams { for g in st.segs {
            XCTAssertFalse(Layout.seg(g.chars, face: f, style: .print).glyphs.contains { $0.key.glyph == 0 }, "\(f.name) \(st.title)")
        } } }
    }

    func testMissingHandwritingFallsBackToKai() {
        let l = Layout.seg(["拏"], face: Multiverse.face("mashan"), style: .print)
        XCTAssertEqual(l.glyphs.first?.key.font, Face.kai)
        XCTAssertEqual(Multiverse.face("kai").name, "楷书")
    }

    func testTitleIsBigAndTheAuthorSmall() {
        for f in Multiverse.faces {
            let c = Array("湖心亭看雪 · 张岱"), l = Layout.title(c, face: f, small: Multiverse.face("kai"))
            XCTAssertEqual(l.carets.count, c.count + 1, f.name)
            XCTAssertEqual(l.glyphs.count, 7, f.name)
            XCTAssertEqual(l.glyphs.filter { Atlas.kind($0.key.size) == 2 }.count, 5, f.name)
            XCTAssertLessThan(l.glyphs[5].x, l.glyphs[0].x)              // 作者在题目左边
            XCTAssertEqual(l.glyphs[0].x, -65, accuracy: 0.5)
        }
        XCTAssertEqual(Layout.title(Array("没有作者"), face: Multiverse.faces[0], small: Multiverse.faces[0]).glyphs.count, 4)
        // 六个字的题目写成一行；很长的缩小，不会伸到键盘那里去
        for f in Multiverse.faces {
            let l = Layout.title(Array("记承天寺夜游 · 苏轼"), face: f, small: Multiverse.face("kai"))
            XCTAssertEqual(Set(l.glyphs.prefix(6).map { $0.x.rounded() }).count, 1, f.name)
        }
        let long = Layout.title(Array("春江花月夜春江花月夜 · 张若虚"), face: Multiverse.faces[0], small: Multiverse.faces[0])
        XCTAssertLessThanOrEqual(long.height, Layout.bottom - 64 + 1)
    }

    /// 竖排：从右往左，点号不起头，开头的引号不留在行尾，字不会写到键盘底下
    func testColumnsRunRightToLeftAndKeepTheirManners() {
        let c = Array(String(repeating: "见余大喜曰：「湖中焉得更有此人！」拉余同饮。", count: 9))
        for style in [Layout.Style.print, .mine, .grand, .note] {
            for face in ["kai", "song", "mashan"] {
                let l = Layout.seg(c, face: Multiverse.face(face), style: style)
                XCTAssertGreaterThan(l.width, style.pitch * 3)
                for i in 1..<c.count where l.carets[i].x < l.carets[i - 1].x {
                    XCTAssertFalse("，。：！」".contains(c[i]), "\(c[i]) 起头了")
                    XCTAssertFalse("「".contains(c[i - 1]), "引号留在行尾")
                    XCTAssertEqual(l.carets[i].y, 0)
                }
                XCTAssertTrue(l.carets.allSatisfy { $0.y + style.top < 530 })
                XCTAssertTrue(l.glyphs.allSatisfy { $0.x < 0 && $0.x > -l.width })
            }
        }
    }

    /// 洋文转过身来写，一个词不从中间折断
    func testLatinTurnsAndKeepsWordsWhole() {
        let c = Array("雪下了一夜一夜又一夜又一夜 snowflake 停了")
        let l = Layout.seg(c, face: Multiverse.face("kai"), style: .print), a = c.firstIndex(of: "s")!
        XCTAssertEqual(Set(l.carets[a..<a + 9].map(\.x)).count, 1)
        XCTAssertTrue(l.glyphs.filter { (a..<a + 9).contains($0.char) }.allSatisfy { $0.key.turned })
        XCTAssertFalse(l.glyphs[0].key.turned)
    }

    /// 书的正文只用读得下去的字体；你写的字选什么是什么；批注是小楷
    func testBrushFacesStayOffTheBook() {
        let p = Paper()
        p.addStream(title: "书", x: 0, y: 0, segs: [p.makeSeg(.title, "书"), p.makeSeg(.print, "正文"), p.makeSeg(.mine, "我")], universe: Universe(face: "zhimang", material: "silk"))
        XCTAssertEqual(Multiverse.face(for: .title, in: p.streams[0]).id, "zhimang")
        XCTAssertEqual(Multiverse.face(for: .print, in: p.streams[0]).id, "kai")
        XCTAssertEqual(Multiverse.face(for: .mine, in: p.streams[0]).id, "zhimang")
        XCTAssertEqual(Multiverse.face(for: .ai, in: p.streams[0]).id, "kai")
    }

    /// 旧版存下来的纸：字一个不丢，每种旧材质都有去处
    func testOldPapersKeepEveryWord() throws {
        let ids = Set(Multiverse.materials.map(\.id))
        for old in ["plain", "ink", "gold", "diamond", "jade", "lava", "night", "silver", "cinnabar", "porcelain", "neon", "ice", "amethyst", "aurora", "book", "xuan", "stone", "silk", "brass", "lacquer"] {
            XCTAssertTrue(ids.contains(Multiverse.moved[old] ?? old), old)
        }
        let json = """
        {"version":1,"lastX":170,"lastY":300,"streams":[{"title":"","x":-900,"y":40,"universe":{"face":"kai","material":"stone"},
        "segs":[{"ink":1,"text":"我以前写的字","cont":false}]}]}
        """
        let saved = try JSONDecoder().decode(SavedPaper.self, from: Data(json.utf8)), p = Paper()
        p.load(saved)
        XCTAssertEqual(p.streams.count, 2)
        XCTAssertTrue(p.streams[0].title.hasPrefix("记承天寺夜游"))
        XCTAssertEqual(p.streams[1].segs[0].text, "我以前写的字")
        XCTAssertEqual(p.streams[1].x, 0)
        // 新版存了再读，一样多，展开到哪里也记得
        p.streams[1].x = 321
        let q = Paper(); q.load(try JSONDecoder().decode(SavedPaper.self, from: JSONEncoder().encode(p.snapshot(last: (0, 1)))))
        XCTAssertEqual(q.streams.count, 2); XCTAssertEqual(q.streams[1].x, 321)
    }

    /// 材质库里的每一份都读得出来，照片、颜色、出处齐全
    func testLibraryIsComplete() {
        XCTAssertEqual(Multiverse.materials.map(\.id), ["paper-old", "indigo-gold", "silk", "lacquer-shell", "paper-new", "paper-book"])
        XCTAssertEqual(Multiverse.materials.map(\.craft), [.ink, .gold, .silk, .shell, .press, .ink])
        XCTAssertEqual(Multiverse.materials.map(\.dark), [false, true, false, true, false, false])
        for m in Multiverse.materials {
            XCTAssertFalse(m.work.isEmpty, m.id); XCTAssertEqual(m.license, "CC0-1.0", m.id)
            let f = Library.folder.appending(path: m.id)
            let c = Photos.pixels(f.appending(path: "base.jpg"), Photos.width, Photos.height, gray: false)
            XCTAssertNotNil(c, m.id); XCTAssertNotNil(Photos.pixels(f.appending(path: "height.jpg"), Photos.width, Photos.height, gray: true), m.id)
            // 照片的平均颜色和标着的底色对得上
            guard let c else { continue }
            let some = stride(from: 0, to: c.count, by: 4 * 997), n = Float(some.underestimatedCount)
            var sum = SIMD3<Float>.zero
            for i in some { sum += SIMD3(Float(c[i]), Float(c[i + 1]), Float(c[i + 2])) }
            XCTAssertLessThan(simd_distance(sum / n / 255, m.base), 0.06, m.id)
        }
        XCTAssertNotNil(Photos.image(Library.folder.appending(path: "landscape.jpg"))); XCTAssertNotNil(Photos.image(Library.folder.appending(path: "hills.jpg")))
        for n in ["up", "all", "face", "draft", "new", "back"] { XCTAssertNotNil(UIImage(named: "seal-\(n)"), n) }
    }

    /// 小字和底色的反差：正文、自己写的、批注都要读得清
    func testSmallTextStandsOutFromThePhoto() {
        func l(_ c: SIMD3<Float>) -> Float {
            func f(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * f(c.x) + 0.7152 * f(c.y) + 0.0722 * f(c.z)
        }
        for m in Multiverse.materials {
            for (name, c, least) in [("正文", m.text, Float(4)), ("自己写的", m.mine, 4), ("批注", m.note, 3)] {
                let a = l(m.base + (c - m.base) * m.depth), b = l(m.base), r = (max(a, b) + 0.05) / (min(a, b) + 0.05)
                print("反差 \(m.name) \(name) \(r)")
                XCTAssertGreaterThan(r, least, "\(m.name) \(name)")
            }
        }
    }

    /// 显存里的照片必须和文件里的一模一样，差一段纸上就有白块
    func testPhotosReachTheGPUWhole() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice()), queue = try XCTUnwrap(device.makeCommandQueue())
        let start = Date(), t = try XCTUnwrap(Photos.materials(device, queue))
        print("材料读入用了 \(Date().timeIntervalSince(start)) 秒")
        let w = Photos.width, h = Photos.height, one = w * h * 4, all = Multiverse.materials
        let back = try XCTUnwrap(device.makeBuffer(length: one * all.count, options: .storageModeShared))
        let cb = try XCTUnwrap(queue.makeCommandBuffer()), b = try XCTUnwrap(cb.makeBlitCommandEncoder())
        for i in all.indices {
            b.copy(from: t, sourceSlice: i, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: w, height: h, depth: 1),
                   to: back, destinationOffset: i * one, destinationBytesPerRow: w * 4, destinationBytesPerImage: one)
        }
        b.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        let want = UnsafeMutableRawBufferPointer.allocate(byteCount: one, alignment: 16)
        defer { want.deallocate() }
        for i in all.indices {
            Photos.fill(all[i].id, want)
            XCTAssertEqual(memcmp(want.baseAddress!, back.contents() + i * one, one), 0, all[i].id)
        }
    }

    /// 大字住满了，新的大字缩小住进小格子，正文总有地方
    func testAtlasNeverRunsOutForTheBook() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice()), a = try XCTUnwrap(Atlas(device: device, scale: 3))
        let face = Multiverse.face("kai"), chars = (0..<420).compactMap { UnicodeScalar(0x4E00 + $0).map(Character.init) }
        for g in Layout.seg(chars, face: face, style: Layout.Style(size: 71, pitch: 76, track: 1)).glyphs {
            let s = a.slot(g)
            XCTAssertGreaterThanOrEqual(s.span, Float(114) - 1)
            XCTAssertLessThanOrEqual(s.u + s.cell, 1); XCTAssertLessThan(s.page, Float(Atlas.pages))
        }
        for g in Layout.seg(chars, face: face, style: .print).glyphs { XCTAssertEqual(a.slot(g).span, 38, accuracy: 0.5) }
        XCTAssertEqual(a.generation, 0)
    }

    func testTrailingNewlineStartsTheNextColumn() {
        let l = Layout.seg(Array("字\n"), face: Multiverse.faces[0], style: .mine), p = Layout.Style.mine.pitch
        XCTAssertEqual(l.carets.last, CGPoint(x: -p * 1.5, y: 0))
        XCTAssertEqual(l.width, p * 2)
    }

    func testHitTesting() {
        let (p, s) = book("一二三四五六七八九十")
        var b = Board()
        b.build(p)
        let id = p.streams[0].id, box = b.boxes[0]
        XCTAssertEqual(b.hit(CGPoint(x: -10, y: box.y + 2), in: id), .char(seg: s, index: 0))
        XCTAssertEqual(b.hit(CGPoint(x: -10, y: 800), in: id), .char(seg: s, index: 10))      // 一行下面的空处算行尾
        XCTAssertEqual(b.hit(CGPoint(x: -300, y: 300), in: id), .below(stream: id))
        XCTAssertEqual(Board.paragraph(Array("甲乙\n丙丁"), at: 4), 3..<5)
        XCTAssertEqual(b.rects(box, 0..<3).count, 1)
        let (q, t) = book(String(repeating: "字", count: 60))
        b.build(q)
        XCTAssertEqual(b.rects(b.box(t)!, 2..<58).count, 3)
    }

    /// 接着书写的字落在画的水面上；写长了画往左让；自己的一卷，写多了字小一号
    func testThePaintingMakesRoomForYou() {
        let p = Paper()
        p.addStream(title: "书", x: 0, y: 0, segs: [p.makeSeg(.title, "书"), p.makeSeg(.print, "正文。")])
        p.addStream(title: "", x: 0, y: 0, segs: [p.makeSeg(.mine, "短")])
        var b = Board()
        b.build(p)
        let before = b.scrolls[0]
        let new = p.insert(.mine, "一句", after: p.streams[0].segs[1].id)!
        b.build(p)
        XCTAssertEqual(b.scrolls[0].tail, before.tail, accuracy: 0.1)
        XCTAssertEqual(b.scrolls[0].paint, before.paint, accuracy: 0.1)
        XCTAssertEqual(b.box(new)!.layout.size, Layout.Style.grand.size)
        p.setText(new, Array(String(repeating: "雪", count: 60)))
        b.build(p)
        XCTAssertGreaterThan(b.scrolls[0].paint, before.paint + 50)
        p.setText(new, Array(String(repeating: "雪", count: 80)))
        b.build(p)
        XCTAssertEqual(b.box(new)!.layout.size, Layout.Style.mine.size)
        XCTAssertEqual(b.scrolls[1].paint, 0); XCTAssertEqual(b.scrolls[1].title, "短")
    }

    func testRandomUniverseIsAlwaysNew() {
        var u = Universe()
        for _ in 0..<50 { let n = Multiverse.random(not: u); XCTAssertNotEqual(n.face, u.face); XCTAssertNotEqual(n.material, u.material); u = n }
        XCTAssertEqual(Set(Multiverse.materials.map(\.id)).count, Multiverse.materials.count)
        XCTAssertEqual(Set(Multiverse.faces.map(\.id)).count, Multiverse.faces.count)
    }

    // MARK: 四种样子

    private func paper(_ form: Form, _ segs: [(Ink, String)]) -> (Paper, Board) {
        let p = Paper(), d = form.dress
        p.addStream(title: "书", x: 0, y: 0, segs: segs.map { p.makeSeg($0.0, $0.1) }, universe: Universe(face: d.face, material: d.material, form: form.rawValue))
        var b = Board(); b.build(p)
        return (p, b)
    }

    /// 每种样子里，点哪个字就是哪个字，圈选的方块盖得住字，字都在纸上
    func testEveryFormFindsTheCharacterUnderTheFinger() {
        let text = String(repeating: "见余大喜曰：「湖中焉得更有此人！」拉余同饮。", count: 6)
        for form in Form.allCases {
            let (p, b) = paper(form, [(.title, "湖心亭看雪 · 张岱"), (.print, text), (.ai, "他等的是一个懂他的人。"), (.mine, "我也去过")])
            let id = p.streams[0].id, box = b.boxes[1], l = box.layout
            for i in stride(from: 1, to: box.count - 1, by: 3) {
                let c = l.carets[i], at = l.flat ? CGPoint(x: box.x + c.x + 1, y: box.y + c.y + l.pitch / 2) : CGPoint(x: box.x + c.x, y: box.y + c.y + 1)
                XCTAssertEqual(b.hit(at, in: id), .char(seg: box.seg, index: i), "\(form) 第 \(i) 个")
                XCTAssertTrue(b.rects(box, i..<i + 1)[0].insetBy(dx: -1, dy: -1).contains(at), "\(form)")
            }
            XCTAssertEqual(b.rects(box, 1..<box.count - 1).count, 3, "\(form)")
            let s = b.scrolls[0]
            XCTAssertEqual(b.hit(form.flat ? CGPoint(x: -200, y: s.text + 60) : CGPoint(x: -s.text - 20, y: 400), in: id), .below(stream: id), "\(form)")
            // 有字的块彼此不压着
            for (n, a) in b.boxes.enumerated() { for c in b.boxes[(n + 1)...] {
                XCTAssertFalse(a.rect.insetBy(dx: 1, dy: 1).intersects(c.rect.insetBy(dx: 1, dy: 1)), "\(form) \(a.ink) \(c.ink)")
            } }
        }
    }

    /// 线装书：批在书眉上，正文一个字都不挪
    func testNotesInTheMarginLeaveTheBookAlone() {
        let a = "乘兴而行，兴尽而返。", t = "王子猷居山阴，夜大雪，眠觉，开室，命酌酒。四望皎然，因起彷徨，咏左思招隐诗。忽忆戴安道，时戴在剡，即便夜乘小船就之。"
        let (p, b) = paper(.bound, [(.print, t)])
        func spots(_ b: Board) -> [CGPoint] { b.boxes.filter { $0.ink == .print }.flatMap { x in x.layout.glyphs.map { CGPoint(x: ($0.x + x.x).rounded(), y: ($0.y + x.y).rounded()) } } }
        let before = spots(b), new = p.open(after: 8, in: p.streams[0].segs[0].id)!
        p.setText(new, Array(a))
        var c = Board(); c.build(p)
        XCTAssertEqual(p.streams[0].segs.count, 3)
        XCTAssertEqual(spots(c), before)
        let note = c.box(new)!
        XCTAssertTrue(note.brow); XCTAssertLessThan(note.rect.maxY, Layout.Grid.bound.top)
        XCTAssertEqual(c.hit(CGPoint(x: note.x - 10, y: note.y + 2), in: p.streams[0].id), .char(seg: new, index: 0))
    }

    /// 白页：标点不起头，一行不出边；题目再长也不出纸
    func testPageKeepsItsMargins() {
        let c = Array(String(repeating: "见余大喜曰：「湖中焉得更有此人！」拉余同饮。", count: 9))
        for style in [Layout.Style.page, .pageMine, .pageGrand, .pageNote] { for f in Multiverse.faces {
            let l = Layout.lines(c, face: f, style: style)
            XCTAssertEqual(l.carets.count, c.count + 1)
            for i in 1..<c.count where l.carets[i].y > l.carets[i - 1].y { XCTAssertFalse("，。：！」".contains(c[i]), "\(f.name) \(c[i]) 起头了") }
            XCTAssertTrue(l.glyphs.allSatisfy { $0.x > 0 && $0.x < Layout.measure + 2 }, f.name)
        } }
        for t in ["雪", "夜游", "陋室铭", "春江花月夜", "记承天寺夜游", "春江花月夜春江花月夜"] { for f in Multiverse.faces {
            let l = Layout.poster(Array(t + " · 苏轼"), face: f, small: Multiverse.face("kai"))
            XCTAssertEqual(l.carets.count, t.count + 6)
            XCTAssertTrue(l.glyphs.allSatisfy { $0.x > 0 && $0.x < Layout.measure && $0.y < l.height + 1 }, "\(t) \(f.name)")
        } }
        XCTAssertEqual(Layout.lines(Array("字\n"), face: Multiverse.faces[0], style: .page).carets.last, CGPoint(x: 0, y: Layout.Style.page.pitch))
    }

    /// 存下来的纸记得自己是哪种样子；以前没有这一项的当手卷
    func testFormIsRememberedAndOldPapersAreScrolls() throws {
        XCTAssertEqual(try JSONDecoder().decode(Universe.self, from: Data(#"{"face":"kai","material":"silk"}"#.utf8)).shape, .scroll)
        let (p, _) = paper(.bound, [(.print, "字")])
        p.streams[0].y = 77
        let q = Paper(); q.load(try JSONDecoder().decode(SavedPaper.self, from: JSONEncoder().encode(p.snapshot(last: nil))))
        XCTAssertEqual(q.streams[0].universe.shape, .bound); XCTAssertEqual(q.streams[0].y, 77)
        XCTAssertEqual(Multiverse.random(not: p.streams[0].universe).shape, .bound)
    }
}
