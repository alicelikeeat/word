import Metal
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
            let l = Layout.seg(c, face: f)
            XCTAssertEqual(l.carets.count, c.count + 1, f.name)
            XCTAssertEqual(l.height, Layout.lineHeight * 2, f.name)
            XCTAssertFalse(l.glyphs.contains { $0.key.glyph == 0 }, f.name)
        }
    }

    func testStarterTextsHaveNoMissingGlyphs() {
        let p = Paper()
        Texts.fill(p)
        for f in Multiverse.faces { for st in p.streams { for g in st.segs {
            XCTAssertFalse(Layout.seg(g.chars, face: f).glyphs.contains { $0.key.glyph == 0 }, "\(f.name) \(st.title)")
        } } }
    }

    func testMissingHandwritingFallsBackToKai() {
        let l = Layout.seg(["拏"], face: Multiverse.face("mashan"))
        XCTAssertEqual(l.glyphs.first?.key.font, Face.kai)
        XCTAssertEqual(Multiverse.face("kai").name, "楷书")
    }

    func testTitleIsBigAndTheAuthorSmall() {
        for f in Multiverse.faces {
            let c = Array("湖心亭看雪 · 张岱"), l = Layout.title(c, face: f, small: Multiverse.face("kai"), size: 42)
            XCTAssertEqual(l.carets.count, c.count + 1, f.name)
            XCTAssertEqual(l.glyphs.count, 7, f.name)
            XCTAssertEqual(l.glyphs.filter { Atlas.isBig($0.key.size) }.count, 5, f.name)
            XCTAssertGreaterThan(l.glyphs[5].y, l.glyphs[0].y)
            XCTAssertLessThanOrEqual(l.width, Layout.width, f.name)
        }
        XCTAssertEqual(Layout.title(Array("没有作者"), face: Multiverse.faces[0], small: Multiverse.faces[0], size: 34).glyphs.count, 4)
    }

    /// 书的正文只用读得下去的字体；自己的纸选什么是什么
    func testBrushFacesStayOnTitlesAndYourOwnPages() {
        let p = Paper()
        p.addStream(title: "书", x: 0, y: 0, segs: [p.makeSeg(.title, "书"), p.makeSeg(.print, "正文"), p.makeSeg(.mine, "我")], universe: Universe(face: "zhimang", material: "xuan"))
        p.addStream(title: "", x: 900, y: 0, segs: [p.makeSeg(.mine, "我的")], universe: Universe(face: "zhimang", material: "xuan"))
        XCTAssertEqual(Multiverse.face(for: .title, in: p.streams[0]).id, "zhimang")
        XCTAssertEqual(Multiverse.face(for: .print, in: p.streams[0]).id, "kai")
        XCTAssertEqual(Multiverse.face(for: .mine, in: p.streams[0]).id, "kai")
        XCTAssertEqual(Multiverse.face(for: .mine, in: p.streams[1]).id, "zhimang")
    }

    /// 0.3 存下来的纸，打开后每种旧材质都有去处
    func testOldUniversesMoveToRealMaterials() {
        let ids = Set(Multiverse.materials.map(\.id))
        for old in ["plain", "ink", "gold", "diamond", "jade", "lava", "night", "silver", "cinnabar", "porcelain", "neon", "ice", "amethyst", "aurora"] {
            XCTAssertTrue(ids.contains(Multiverse.moved[old] ?? old), old)
        }
        XCTAssertEqual(Multiverse.materialIndex("ink"), 1)
    }

    func testEveryMaterialHasItsTextures() {
        for n in Matter.names { XCTAssertNotNil(Matter.pixels("matter-\(n)-g"), n); XCTAssertNotNil(Matter.pixels("matter-\(n)-t"), n) }
        for m in Multiverse.materials { XCTAssertNotNil(UIImage(named: "swatch-\(m.id).jpg"), m.id); XCTAssertLessThan(m.slice, Matter.names.count) }
        // 纹理的平均起伏应当是平的：颜色换算混进来的话这里会歪
        let p = Matter.pixels("matter-paper-g")!
        let some = stride(from: 0, to: p.count, by: 4 * 61).map { Double(p[$0]) }, mean = some.reduce(0, +) / Double(some.count)
        XCTAssertEqual(mean, 127, accuracy: 3)
    }

    /// 显存里的九张材料必须和文件里的一模一样，差一段纸上就有白块
    func testMaterialsReachTheGPUWhole() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice()), queue = try XCTUnwrap(device.makeCommandQueue())
        let start = Date(), t = try XCTUnwrap(Matter.load(device, queue))
        print("材料读入用了 \(Date().timeIntervalSince(start)) 秒")
        let side = Matter.side, one = side * side * 4
        let back = try XCTUnwrap(device.makeBuffer(length: one * Matter.names.count, options: .storageModeShared))
        let cb = try XCTUnwrap(queue.makeCommandBuffer()), b = try XCTUnwrap(cb.makeBlitCommandEncoder())
        for i in Matter.names.indices {
            b.copy(from: t, sourceSlice: i, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                   sourceSize: MTLSize(width: side, height: side, depth: 1),
                   to: back, destinationOffset: i * one, destinationBytesPerRow: side * 4, destinationBytesPerImage: one)
        }
        b.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        let want = UnsafeMutableRawBufferPointer.allocate(byteCount: one, alignment: 16)
        defer { want.deallocate() }
        for i in Matter.names.indices {
            Matter.fill(i, want)
            XCTAssertEqual(memcmp(want.baseAddress!, back.contents() + i * one, one), 0, Matter.names[i])
        }
    }

    func testCarvingKnowsHowDeepTheStrokeIs() {
        let n = 40                                             // 中间一根宽 16 的竖条
        let d = Chisel.depth({ (12..<28).contains($0 % n) }, n)
        XCTAssertEqual(d[20 * n + 5], 0)
        XCTAssertEqual(d[20 * n + 12], 1, accuracy: 0.01)
        XCTAssertEqual(d[20 * n + 19], 8, accuracy: 0.01)
        XCTAssertEqual(d[20 * n + 27], 1, accuracy: 0.01)
        var a = [UInt8](repeating: 0, count: n * n * 4)
        for y in 10..<70 { for x in 20..<60 { a[y * n * 2 + x] = 255 } }
        let out = Chisel.carve(a, side: n, gem: 7)
        XCTAssertGreaterThan(stride(from: 3, to: out.count, by: 4).filter { out[$0] > 200 }.count, 200)
    }

    func testTrailingNewlineMovesTheCaretDown() {
        let l = Layout.seg(Array("字\n"), face: Multiverse.faces[0])
        XCTAssertEqual(l.carets.last, CGPoint(x: 0, y: Layout.lineHeight))
        XCTAssertEqual(l.height, Layout.lineHeight * 2)
    }

    func testHitTesting() {
        let (p, s) = book("一二三四五六七八九十")
        var b = Board()
        b.build(p)
        XCTAssertEqual(b.hit(CGPoint(x: 1, y: 10)), .char(seg: s, index: 0))
        XCTAssertEqual(b.hit(CGPoint(x: 100, y: 60)), .below(stream: p.streams[0].id))
        XCTAssertEqual(b.hit(CGPoint(x: 900, y: 10)), .blank)
        XCTAssertEqual(Board.paragraph(Array("甲乙\n丙丁"), at: 4), 3..<5)
        XCTAssertEqual(b.rects(b.boxes[0], 0..<3).count, 1)
    }

    func testRandomUniverseIsAlwaysNew() {
        var u = Universe()
        for _ in 0..<50 { let n = Multiverse.random(not: u); XCTAssertNotEqual(n.face, u.face); XCTAssertNotEqual(n.material, u.material); u = n }
        XCTAssertEqual(Set(Multiverse.materials.map(\.id)).count, Multiverse.materials.count)
        XCTAssertEqual(Set(Multiverse.faces.map(\.id)).count, Multiverse.faces.count)
    }

    func testColumnsMakeRoomForEachOther() {
        let p = Paper(), a = p.makeSeg(.mine, "短")
        p.addStream(title: "", x: 0, y: 0, segs: [a])
        p.addStream(title: "", x: 30, y: 300, segs: [p.makeSeg(.mine, "下面")], universe: Universe(face: "song", material: "gold"))
        p.addStream(title: "", x: 600, y: 240, segs: [p.makeSeg(.mine, "旁边")])
        var b = Board()
        b.build(p)
        XCTAssertEqual(b.columns[1].rect.minY, 300)
        p.setText(a.id, Array(String(repeating: "字", count: 400)))
        b.build(p)
        XCTAssertGreaterThanOrEqual(b.columns[1].rect.minY, b.columns[0].rect.maxY + 230)
        XCTAssertEqual(b.columns[2].rect.minY, 240)
        p.setText(a.id, ["短"])
        b.build(p)
        XCTAssertEqual(b.columns[1].rect.minY, 300)
    }
}
