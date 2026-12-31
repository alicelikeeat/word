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

    func testEveryFaceIsInstalledAndDraws() {
        for f in Multiverse.faces {
            let font = f.font(20)
            if !["", "rounded"].contains(f.ps) { XCTAssertTrue(font.fontName.hasPrefix(f.ps), "\(f.name) \(font.fontName)") }          // 三家体的名字后面还带着三个角的取值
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
        XCTAssertEqual(Multiverse.face("kai").name, "霞鹜文楷")
        // 简体毛笔字体里没有的繁体字，先找毛笔字补
        for f in ["xia", "liujian", "xuan", "chun"] { XCTAssertTrue(["DongpoXingshu-Regular", "LingfeiQingkai-Bold"].contains(Layout.seg(["書"], face: Multiverse.face(f), style: .print).glyphs[0].key.font), f) }
    }

    /// 智永集草：帖上没有的字、数字、英文用文楷补，缩到一样大；简体看成繁体再找字
    func testCursiveFromTheCopybook() {
        let f = Multiverse.face("zhiyong"); XCTAssertTrue(f.plain); XCTAssertFalse(f.cursive); XCTAssertEqual(Multiverse.body(f).id, "zhiyong")
        let c = Array(Han.full("来说天地，雨伞赢")), l = Layout.seg(c, face: f, style: .print); XCTAssertEqual(String(c), "來說天地，雨傘贏")
        XCTAssertEqual(l.glyphs.map { $0.key.font == Face.kai }, [false, false, false, false, false, false, true, true])
        let m = Multiverse.mend(f.ps, with: Face.kai); XCTAssertEqual(m.scale, 64 / 88.2, accuracy: 0.01); XCTAssertGreaterThan(m.thin, 0)
        for id in Universe.antique { XCTAssertTrue(Universe(face: id).trad); XCTAssertFalse(Universe(face: id, plain: true).trad) }
    }

    func testTitleIsBigAndTheAuthorSmall() {
        for f in Multiverse.faces {
            let c = Array("湖心亭看雪 · 张岱"), l = Layout.title(c, face: f, small: Multiverse.face("kai"))
            XCTAssertEqual(l.carets.count, c.count + 1, f.name)
            XCTAssertEqual(l.glyphs.count, 7, f.name)
            XCTAssertEqual(l.glyphs.filter { Atlas.kind($0.key.size) == 3 }.count, 5, f.name)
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
        XCTAssertEqual(Multiverse.face(for: .print, in: p.streams[0]).id, "chun")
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
        "segs":[{"ink":1,"text":"我以前写的字","cont":false}]},{"title":"雪夜访戴 · 世说新语","x":0,"y":0,"segs":[{"ink":0,"text":"王子猷居山阴。","cont":false}]}]}
        """
        let saved = try JSONDecoder().decode(SavedPaper.self, from: Data(json.utf8)), p = Paper()
        p.load(saved)
        XCTAssertEqual(p.streams.map(\.universe.shape), [.scroll, .sutra, .scroll, .bound])
        XCTAssertTrue(p.streams[0].title.hasPrefix("记承天寺夜游"))
        XCTAssertEqual(p.streams[2].segs[0].text, "我以前写的字")
        XCTAssertEqual(p.streams[2].x, 0)
        // 新版存了再读，一样多，展开到哪里也记得
        p.streams[2].x = 321
        let q = Paper(); q.load(try JSONDecoder().decode(SavedPaper.self, from: JSONEncoder().encode(p.snapshot(last: (0, 1)))))
        XCTAssertEqual(q.streams.count, 4); XCTAssertEqual(q.streams[2].x, 321)
    }

    /// 材质库里的每一份都读得出来，照片、颜色、出处齐全
    func testLibraryIsComplete() {
        let pure = Multiverse.materials.prefix(2), old = Multiverse.materials.dropFirst(2).prefix(6), new = Multiverse.materials.dropFirst(8).prefix(12), gilt = Multiverse.materials.dropFirst(20).prefix(3), more = Multiverse.materials.dropFirst(23)
        XCTAssertEqual(pure.map(\.id), ["white", "black"]); XCTAssertEqual(pure.map(\.pure), [true, true]); XCTAssertEqual(pure.map(\.base), [SIMD3(1, 1, 1), SIMD3(0, 0, 0)]); XCTAssertFalse((old + new).contains(where: \.pure))
        XCTAssertEqual(old.map(\.id), ["paper-old", "indigo-gold", "silk", "lacquer-shell", "paper-new", "paper-book"])
        XCTAssertEqual(old.map(\.craft), [.ink, .gold, .silk, .shell, .press, .ink])
        XCTAssertEqual(old.map(\.dark), [false, true, false, true, false, false])
        // 原来六种一点不变；新加的十二种会反光，各自配着一门手艺
        for m in old { XCTAssertNil(m.ground, m.id); XCTAssertNil(m.pair, m.id) }
        XCTAssertEqual(new.map(\.id), ["bronze", "stele", "bamboo", "fleck", "purple", "goldleaf", "crackle", "old-jade", "enamel", "silk-gold", "kesi", "peacock"])
        // 黄金主题自己的两种底：不反光，也不摆在纸那一套里
        XCTAssertEqual(gilt.map(\.id), ["su", "qi", "dusk"]); XCTAssertEqual(more.map(\.id), ["slip-wood", "sutra-paper", "album-paper", "parchment", "xuan-raw", "xuan-sized", "tiger", "yellow-waxed", "letter"]); XCTAssertFalse(more.contains(where: \.themed)); XCTAssertEqual(gilt.map(\.dark), [false, true, true]); for m in gilt { XCTAssertTrue(m.themed, m.id); XCTAssertNil(m.ground, m.id); XCTAssertNil(m.pair, m.id) }; XCTAssertFalse((pure + old + new).contains(where: \.themed))
        // 编号不能和很早以前的材料重名，不然会被换成别的
        for m in Multiverse.materials { XCTAssertEqual(Multiverse.material(m.id).id, m.id); XCTAssertNil(Multiverse.moved[m.id], m.id) }
        for m in new { XCTAssertNotNil(m.ground, m.id); XCTAssertNotNil(Skin.find(m.pair), m.id) }
        for m in Multiverse.materials {
            XCTAssertFalse(m.work.isEmpty, m.id); XCTAssertTrue(m.license == "CC0-1.0" || m.license == "公有领域（PD）" && more.contains { $0.id == m.id }, m.id)
            let f = Library.folder.appending(path: m.id)
            let c = Photos.pixels(f.appending(path: "base.jpg"), Photos.width, Photos.height, gray: false)
            XCTAssertTrue(c != nil, m.id); XCTAssertTrue(Photos.pixels(f.appending(path: "height.jpg"), Photos.width, Photos.height, gray: true) != nil, m.id)
            // 照片的平均颜色和标着的底色对得上
            guard let c, m.ground == nil else { continue }           // 会反光的那些，标的是照着光画出来的颜色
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
        let start = Date(), all = Array(Multiverse.materials.prefix(10)), t = try XCTUnwrap(Photos.materials(device, queue, all))
        print("材料读入用了 \(Date().timeIntervalSince(start)) 秒")
        let w = Photos.width, h = Photos.height, one = w * h * 4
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
            Photos.fill(all[i].folder, want)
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

    /// 纸上的字多到怎么也住不下：给出去的格子一个也不会被别人占掉；清空以后先来的住得好好的，旧的都认得出不作数了
    func testAtlasNeverMixesUpGlyphs() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice()), a = try XCTUnwrap(Atlas(device: device, scale: 3))
        let chars = (0..<3000).compactMap { UnicodeScalar(0x4E00 + $0).map(Character.init) }
        let books = [("kai", 27.0), ("song", 21), ("xuan", 28), ("kai", 40), ("song", 19), ("xuan", 24)].map { f, z in Layout.seg(chars, face: Multiverse.face(f), style: Layout.Style(size: z, pitch: 40, track: 1)).glyphs }
        var out: [Atlas.Slot] = []
        func apart() {
            // 不光号码要对得上，格子之间也不能有一点重叠
            var seen: [Int: [(Int, Int, Int)]] = [:]
            for s in Dictionary(grouping: out.filter { !$0.void }, by: \.tag).compactMap(\.value.first) {
                let k = Float(Atlas.side), b = (Int((s.u * k).rounded()), Int((s.v * k).rounded()), Int((s.cell * k).rounded())); XCTAssertLessThan(Int(s.page), Atlas.pages); XCTAssertLessThanOrEqual(max(b.0, b.1) + b.2, Atlas.side)
                seen[Int(s.page), default: []].append(b)
            }
            for (p, l) in seen { XCTAssertEqual(Set(l.map(\.2)).count, 1, "第\(p)页混着两种格子"); XCTAssertEqual(Set(l.map { $0.0 << 12 | $0.1 }).count, l.count, "第\(p)页有两个字住一格"); for b in l { XCTAssertEqual(b.0 % b.2 + b.1 % b.2, 0) } }
        }
        for b in books { for g in b { out.append(a.slot(g)) } }
        XCTAssertEqual(a.generation, 0); XCTAssertTrue(out.allSatisfy(a.holds)); XCTAssertTrue(out.contains(where: \.rough)); apart()
        let old = out; a.wipe(); XCTAssertFalse(old.contains { !$0.void && a.holds($0) })
        out = books[0].prefix(1500).map { a.slot($0) }; XCTAssertFalse(out.contains(where: \.rough), "正在读的没住好")
        for i in [1, 2, 4] { for g in books[i] { out.append(a.slot(g, main: false)) } }
        XCTAssertEqual(a.generation, 1); XCTAssertTrue(out.allSatisfy(a.holds)); apart()
        // 清空以后，别的书变成正在读的：原来凑合的换成大的
        let again = books[1].prefix(250).map { a.slot($0) }; XCTAssertFalse(again.contains(where: \.rough)); XCTAssertTrue(again.allSatisfy(a.holds)); XCTAssertTrue(out.allSatisfy { a.holds($0) })
    }

    // MARK: 毛笔

    /// 笔毛那一格：字形一点不变；露白多少和干到几分对得上
    func testHairFollowsTheStroke() {
        let n = 114
        var cov = [UInt8](repeating: 0, count: n * n), out = [UInt8](repeating: 0, count: n * n * 2)
        for y in 50..<64 { for x in 12..<102 { cov[y * n + x] = 255 } }                      // 一横
        var along: Float = 0, across: Float = 0, head: Float = 0, tail: Float = 0
        func h(_ x: Int, _ y: Int) -> Float { Float(out[(y * n + x) * 2 + 1]) }
        for seed in UInt32(0)..<20 {
            brush_hair(cov, Int32(n), seed, &out)
            for y in 52..<61 { for x in 20..<90 { along += abs(h(x + 1, y) - h(x, y)); across += abs(h(x, y + 1) - h(x, y)) }; for x in 14..<34 { head += h(x, y); tail += h(x + 66, y) } }
        }
        // 顺着笔画变化小，横着变化大；起笔比收笔湿得多
        XCTAssertGreaterThan(across, along * 1.5); XCTAssertGreaterThan(head, tail * 1.5)
        XCTAssertEqual((0..<n * n).map { out[$0 * 2] }, cov)
        let hair = (0..<n * n).filter { cov[$0] == 255 }.map { Float(out[$0 * 2 + 1]) / 255 }
        for d in [Float(0.2), 0.5, 0.8] { XCTAssertEqual(Float(hair.filter { $0 < d }.count) / Float(hair.count), d, accuracy: 0.05) }
    }

    /// 草书里点进一句：只换字形，位置、点号、别的句子都不动
    func testCursiveClearsUpInPlace() {
        let c = Array("雪停了，天地都很安静。只有水还在流。"), f = Multiverse.face("liujian"), r = Sentence.whole(c, at: 2)
        XCTAssertEqual(Multiverse.faces.filter(\.cursive).map(\.id), ["liujian"])
        for l in [Layout.seg(c, face: f, style: .mine), Layout.lines(c, face: f, style: .pageMine)] {
            let g = Layout.clear(l, c, r, Multiverse.body(f))
            XCTAssertEqual(g.map { [$0.x, $0.y] }, l.glyphs.map { [$0.x, $0.y] }); XCTAssertEqual(g.map(\.char), l.glyphs.map(\.char))
            for (a, b) in zip(g, l.glyphs) { XCTAssertEqual(a.key == b.key, !r.contains(a.char) || "，。".contains(c[a.char]), "\(c[a.char])") }
        }
    }

    /// 正文动：横排从第一行左边起，竖排从最右一列上头起，头一个马上动，一屏不拖太久
    func testBodyMovesFromTheTop() {
        let box = CGSize(width: 440, height: 956)
        let flat = PaperView.delays([CGPoint(x: 30, y: 100), CGPoint(x: 400, y: 100), CGPoint(x: 30, y: 140), CGPoint(x: 400, y: 900)], true, box)
        XCTAssertEqual(flat[0], 0); XCTAssertLessThan(flat[0], flat[1]); XCTAssertLessThan(flat[0], flat[2]); XCTAssertLessThan(flat[3], 1.7); XCTAssertEqual(flat.max(), flat[3])
        let tall = PaperView.delays([CGPoint(x: 400, y: 100), CGPoint(x: 400, y: 800), CGPoint(x: 40, y: 100)], false, box)
        XCTAssertEqual(tall[0], 0); XCTAssertGreaterThan(tall[1], 0); XCTAssertGreaterThan(tall[2], tall[1])
    }

    /// 新写一个字，别的字的墨不跟着变
    func testInkOnThePaperStaysPut() throws {
        let v = PaperView(), p = Paper()
        let s = p.addStream(title: "", x: 0, y: 0, segs: [p.makeSeg(.mine, "窗外的树影落在纸上我想写一点东西")], universe: Universe(face: "zhimang", material: "paper-new"))
        v.refresh(p, animated: false)
        let a = v.inks; XCTAssertGreaterThan(Set(a.values).count, 10); XCTAssertTrue(a.values.allSatisfy { $0 > 0 })
        let g = p.streams[s].segs[0]; var c = g.chars; c.insert("好", at: 5); p.setText(g.id, c)
        v.refresh(p, animated: true)
        for (k, d) in a { XCTAssertEqual(v.inks[k], d) }
        XCTAssertEqual(v.inks.count, a.count + 1)
        p.streams[s].universe.face = "song"; v.refresh(p, animated: false)
        XCTAssertTrue(v.inks.values.allSatisfy { $0 == -1 })                                 // 印刷的字不是毛笔写的
    }

    func testTrailingNewlineStartsTheNextColumn() {
        let l = Layout.seg(Array("字\n"), face: Multiverse.faces[0], style: .mine), p = Layout.Style.mine.pitch
        XCTAssertEqual(l.carets.last, CGPoint(x: -p * 1.5, y: 0))
        XCTAssertEqual(l.width, p * 2)
    }

    /// 横排的格子：一切高度都是整数行，字在格子正中间或者站在线上，题目不出框；竖排和两套主题一点不变
    func testRuledRows() {
        defer { Layout.zoom = 1 }
        // 照墨迹量的字心，和样子里用的对得上
        for (id, mid, low) in [("qiu", 0.294, -0.113), ("chun", 0.3215, -0.003), ("lingfei", 0.3795, -0.0315), ("xia", 0.434, 0.053), ("xuan", 0.389, -0.117), ("zhimang", 0.398, -0.002)] {
            let h = Heart.of(Multiverse.face(id).font(100)); XCTAssertEqual(Double(h.mid), mid, accuracy: 0.01, id); XCTAssertEqual(Double(h.low), low, accuracy: 0.006, id)
        }
        let text = String(repeating: "见余大喜曰：「湖中焉得更有此人！」拉余同饮。", count: 5)
        let one: [(Ink, String)] = [(.title, "第一回 甄士隐梦幻识通灵 贾雨村风尘怀闺秀"), (.print, text), (.print, "短。"), (.mine, "我也去过，那天雪很大。"), (.twin, "It snowed for three days."), (.ai, "他等的是一个懂他的人。"), (.print, text)]
        for form in Form.old { for zoom in [0.8, 1, 1.3, 1.6] as [CGFloat] { for title in ["第一回 甄士隐梦幻识通灵 贾雨村风尘怀闺秀", "雪", "湖心亭看雪 · 张岱", "The Snow · Zhang Dai"] {
            Layout.zoom = zoom; let p = Paper(); var u = form.dress; u.lying = form != .page
            var segs = [p.makeSeg(.title, title)] + one.dropFirst().map { p.makeSeg($0.0, $0.1) }
            segs += one.map { p.makeSeg($0.0, $0.1, page: 1) }
            p.addStream(title: "书", x: 0, y: 0, segs: segs, universe: u)
            var b = Board(); b.build(p); let s = b.scrolls[0], tag = "\(form) \(zoom) \(title)"
            guard let r = s.rule else { XCTFail(tag); continue }
            if r.framed { XCTAssertEqual(CGFloat(r.rows) * r.pitch, 704, accuracy: 0.001); XCTAssertEqual(((s.height - 874) / r.pitch).rounded() * r.pitch, s.height - 874, accuracy: 0.01) }
            var foot = s.first
            for x in b.boxes {
                let rows = r.full(x.layout.height), top = x.ink == .title ? x.y - (rows - x.layout.height) / 2 : x.y, n = (top - s.first) / r.pitch
                XCTAssertEqual(n, n.rounded(), accuracy: 0.002, "\(tag) \(x.ink) 没站在格子里"); XCTAssertGreaterThanOrEqual(top, foot - 0.01, "\(tag) 叠上了"); foot = top + rows
                XCTAssertGreaterThanOrEqual(x.x + 402, r.left - 0.01); XCTAssertEqual(x.layout.width, r.right - r.left, accuracy: 0.01)
                for g in x.layout.glyphs { XCTAssertGreaterThan(g.x, -6, tag); XCTAssertLessThan(g.x, r.right - r.left + 8, "\(tag) \(x.ink) 出了右边") }
            }
            // 段首空两格；接着写的不空
            let body = b.boxes[1].layout; XCTAssertGreaterThan(body.carets[0].x, Layout.Style.page.size * 1.5, tag); XCTAssertLessThan(body.carets[0].x, Layout.Style.page.size * 2.6, tag)
            // 正文的字：居中的在格子正中，横格纸上的站在线上
            let f = Multiverse.body(Multiverse.face(for: .print, in: p.streams[0], english: false)).font(Layout.Style.page.size), h = Heart.of(f), g = body.glyphs[0], base = g.y + 0.36 * f.pointSize
            if g.key.font == f.fontName { if form == .page { XCTAssertEqual(base - h.low * f.pointSize, r.pitch - 4.2, accuracy: 2, tag) } else { XCTAssertEqual(base - h.mid * f.pointSize, r.pitch / 2, accuracy: 2, tag) } }
            // 前面接上一章：这一章整个往下挪整数行
            let q = Paper(); q.addStream(title: "书", x: 0, y: 0, segs: one.map { q.makeSeg($0.0, $0.1) }, universe: u); var c = Board(); c.build(q)
            XCTAssertEqual(b.boxes[8].y - b.boxes[7].y, c.boxes[1].y - c.boxes[0].y, accuracy: 0.01, tag)
        } } }
        Layout.zoom = 1
        for form in Form.old where form != .page { XCTAssertNil(Ruled(form.dress)) }
        var u = Form.page.dress; XCTAssertNotNil(Ruled(u)); u.dress(Theme.Look(su: true, dark: false, ground: .theme).picks, body: nil); XCTAssertNil(Ruled(u)); u.undress(); XCTAssertNotNil(Ruled(u))
        // 线看得见又不吵：每一种纸上，格线的反差都在说好的范围里
        for form in Form.old { for m in Multiverse.materials where !m.themed {
            var u = form.dress; u.lying = form != .page; let i = Ruled(u)!.ink(on: m), over = { (c: SIMD4<Float>) in Ruled.contrast(m.base + (SIMD3(c.x, c.y, c.z) - m.base) * c.w, m.base) }
            XCTAssertGreaterThan(over(i.line), 1.2, "\(form) \(m.id)"); XCTAssertLessThan(over(i.line), 2.4, "\(form) \(m.id)"); XCTAssertGreaterThan(over(i.rim), 1.7, "\(form) \(m.id)")
        } }
    }

    /// 是不是汉字：标点贴着前一个字，点在它中间算后一个
    private func han(_ c: Character) -> Bool { c.unicodeScalars.first.map { (0x4E00...0x9FFF).contains($0.value) } ?? false }

    /// 简册、经折装、册页、羊皮：横竖、四档字号、几种题目，一个字不丢，不压绳，不出框，不跨折；经折装横竖都齐；点哪个字选哪个字；前面接一章，眼前的不动
    func testNewLooks() {
        defer { Layout.zoom = 1 }
        let text = String(repeating: "见余大喜曰：「湖中焉得更有此人！」拉余同饮。", count: 6) + "Snow fell for 3 days，人声俱绝。"
        let one: [(Ink, String)] = [(.title, ""), (.print, text), (.print, "短。"), (.mine, "我也去过，那天雪很大。"), (.print, text), (.print, String(repeating: "大雪三日湖中人鸟声俱绝", count: 30))]
        for form in Form.new { for lying in form.fixed ? [false] : [false, true] { for zoom in [0.8, 1, 1.3, 1.6] as [CGFloat] { for title in ["湖心亭看雪 · 张岱", "雪", "第一回 甄士隐梦幻识通灵 贾雨村风尘怀闺秀", "The Snow · Zhang Dai"] {
            Layout.zoom = zoom; let p = Paper(); var u = form.dress; u.lying = lying; let tag = "\(form)\(lying ? "横" : "") \(zoom) \(title)"
            let segs = [p.makeSeg(.title, title)] + one.dropFirst().map { p.makeSeg($0.0, $0.1) }; p.addStream(title: "书", x: 0, y: 0, segs: segs, universe: u)
            var b = Board(); b.build(p); let s = b.scrolls[0], id = p.streams[0].id
            XCTAssertEqual(s.rolls, lying || form == .album || form == .vellum, tag); XCTAssertEqual(s.novel, form, tag)
            var bad = 0, missed = 0
            for x in b.boxes {
                let g0 = p.streams[0].segs.first { $0.id == x.seg }!, have = Set(x.layout.glyphs.map(\.char))
                for (i, c) in g0.chars.enumerated() where !c.isWhitespace && !(x.ink == .title && c == "·") { if !have.contains(i) { missed += 1 } }
                XCTAssertEqual(x.layout.carets.count, g0.chars.count + 1, tag)
                for g in x.layout.glyphs where !g.key.inked {
                    let q = CGPoint(x: x.x + g.x, y: x.y + g.y), left = 402 + q.x, h = g.key.size * 0.42; var ok = true
                    if let r = s.rule {
                        ok = left > r.left - 6 && left < r.right + 8
                        if r.leaf > 0 { let y = form == .album ? q.y.truncatingRemainder(dividingBy: 874) : (q.y - s.first).truncatingRemainder(dividingBy: r.tall); ok = ok && (form == .album ? y > 62 + h && y < 411 - h || y > 429 + h && y < 778 - h : y > 0 && y < CGFloat(r.leaf) * r.pitch) }
                    } else if let v = s.lanes {
                        switch form {
                        case .slips: ok = q.y > 74 && q.y < 298 || q.y > 306 && q.y < 534 || q.y > 542 && q.y < 760; let c = (-q.x - 13).truncatingRemainder(dividingBy: v.pitch); ok = ok && c > 0 && c < v.pitch - 2.4
                        case .folds: ok = q.y > 130 && q.y < 742
                        default: let y = q.y.truncatingRemainder(dividingBy: 874); ok = left > 20 + h && left < 382 - h && (y > 62 + h * 0.6 && y < 411 - h * 0.6 || y > 429 + h * 0.6 && y < 778 - h * 0.6)
                        }
                    }
                    if !ok { bad += 1; if bad < 4 { print("新样子", tag, x.ink, g.char, q, g.key.size) } }
                }
            }
            XCTAssertEqual(missed, 0, "\(tag) 丢了字"); XCTAssertEqual(bad, 0, "\(tag) 有字压着绳或者出了框")
            // 经折装：汉字都站在格子正中
            if form == .folds, !lying, let v = s.lanes { for x in b.boxes where x.ink == .print { for g in x.layout.glyphs where !g.key.inked && !g.key.turned {
                let n = (x.y + g.y - v.top) / v.cell - 0.5, c = (-x.x - g.x) / v.pitch - 0.5; XCTAssertEqual(n, n.rounded(), accuracy: 0.1, tag); XCTAssertEqual(c, c.rounded(), accuracy: 0.2, tag)
            } } }
            // 点在哪个字上，就是哪个字
            if zoom == 1 || zoom == 1.6 { for x in b.boxes where x.ink == .print { for g in x.layout.glyphs where !g.key.inked && !g.red && g.char % 7 == 3 && han(segs.first { $0.id == x.seg }!.chars[g.char]) {
                let q = CGPoint(x: x.x + g.x - (x.layout.flat ? g.key.size * 0.25 : 0), y: x.y + g.y - (x.layout.flat ? 0 : g.key.size * 0.25)), hit = b.hit(q, in: id)
                XCTAssertEqual(hit, .char(seg: x.seg, index: g.char), "\(tag) 点歪了")
            } } }
            // 圈一整段：每一块都在纸上，合起来盖住每个字
            let big = b.boxes[1], r = b.rects(big, 2..<big.count - 2); XCTAssertFalse(r.isEmpty, tag)
            for g in big.layout.glyphs where g.char > 2 && g.char < big.count - 3 && !g.key.inked { let q = CGPoint(x: big.x + g.x, y: big.y + g.y); if !r.contains(where: { $0.insetBy(dx: -2, dy: -2).contains(q) }) { XCTFail("\(tag) 圈漏了 \(g.char)"); break } }
        } } } }
        // 羊皮：每一段正文开头一个朱红的段落号，图也真的在 App 里
        Layout.zoom = 1; do { let p = Paper(); p.addStream(title: "书", x: 0, y: 0, segs: one.dropFirst().map { p.makeSeg($0.0, $0.1) }, universe: Form.vellum.dress); var b = Board(); b.build(p)
            for x in b.boxes where x.ink == .print { XCTAssertEqual(x.layout.glyphs.filter(\.red).count, 1); XCTAssertNotNil(x.layout.glyphs.first(where: \.red)?.picture.flatMap { Photos.image($0) }, "段落号的图不在")
                // 同一个字的几块要挨着：隔开了会撞成同一个，后来的把先来的顶掉
                var seen: Set<Int> = [], last = -1
                for g in x.layout.glyphs where g.char != last { XCTAssert(seen.insert(g.char).inserted, "第 \(g.char) 个字分成了两处"); last = g.char } } }
        // 前面接一章：眼前这一章的格子不动，挪的正好是整叶、整开
        Layout.zoom = 1
        for (form, lying) in [(Form.vellum, false), (.folds, true), (.album, false), (.album, true)] {
            var u = form.dress; u.lying = lying; let p = Paper(), segs = (0..<4).flatMap { n in one.map { p.makeSeg($0.0, $0.0 == .title ? n == 2 ? "" : "第 \(n) 章" : $0.1, page: n) } }.filter { !($0.ink == .title && $0.chars.isEmpty) }
            p.addStream(title: "书", x: 0, y: 0, segs: segs.filter { $0.page >= 2 }, universe: u); var b = Board(); b.build(p); let was = Dictionary(uniqueKeysWithValues: b.boxes.map { ($0.seg, $0) }), leaf = b.scrolls[0].rule?.tall ?? 874
            p.streams[0].segs = segs; b.build(p); let by = b.box(segs.last!.id)!.y - was[segs.last!.id]!.y
            XCTAssertEqual(by / leaf, (by / leaf).rounded(), accuracy: 0.001, "\(form) 接上一章，挪的不是整叶"); XCTAssertGreaterThan(by, 0)
            for x in b.boxes { if let w = was[x.seg] { XCTAssertEqual(x.y - w.y, by, accuracy: 0.01, "\(form) 眼前的字动了"); XCTAssertEqual(x.x, w.x, accuracy: 0.01) } }
        }
        // 只在「纸」里有：穿上主题，先当成最近的老样子
        for form in Form.new { var u = form.dress; u.dress(Theme.Look(su: true, dark: false, ground: .theme).picks, body: nil); XCTAssertTrue(Form.old.contains(u.shape)); XCTAssertNil(Lanes(u)); XCTAssertNil(Ruled(u)); u.undress(); XCTAssertEqual(u.base, form) }
    }

    /// 花笺：一行字不跨两张纸，点哪个字是哪个字；别的新纸只换颜色，字的位置一点不动；自己上传的材质，超出范围的数夹回来
    func testLetterPaper() throws {
        defer { Layout.zoom = 1 }
        let text = String(repeating: "见余大喜曰：「湖中焉得更有此人！」拉余同饮。", count: 9)
        for f in [Form.scroll, .page] { for lying in f == .page ? [false] : [false, true] { for z in [0.8, 1, 1.6] as [CGFloat] {
            Layout.zoom = z; var u = f.dress; u.material = "letter"; u.lying = lying; let p = Paper(), tag = "\(f)\(lying ? "横" : "") \(z)"
            p.addStream(title: "书", x: 0, y: 0, segs: [p.makeSeg(.title, "湖心亭看雪 · 张岱")] + (0..<6).map { _ in p.makeSeg(.print, text) } + [p.makeSeg(.mine, "我也去过")], universe: u)
            var b = Board(); b.build(p); let s = b.scrolls[0]; var bad = 0
            for x in b.boxes { for g in x.layout.glyphs where !g.key.inked {
                let q = CGPoint(x: x.x + g.x, y: x.y + g.y), h = g.key.size * 0.4
                if s.form == .scroll { let d = (-q.x - Board.brink).truncatingRemainder(dividingBy: Board.note1 + Board.crack); if d < h || d > Board.note1 - h { bad += 1 } }
                else { let d = (q.y - Ruled.brow).truncatingRemainder(dividingBy: Ruled.sheet + Ruled.crack); if d < h || d > Ruled.sheet - h { bad += 1 } }
                if x.ink == .print, g.char % 9 == 4, han(p.streams[0].segs.first { $0.id == x.seg }!.chars[g.char]) { XCTAssertEqual(b.hit(CGPoint(x: q.x - (x.layout.flat ? g.key.size * 0.25 : 0), y: q.y - (x.layout.flat ? 0 : g.key.size * 0.25)), in: p.streams[0].id), .char(seg: x.seg, index: g.char), tag) }
            } }
            XCTAssertEqual(bad, 0, "\(tag) 有字写到纸外面了"); XCTAssertGreaterThan(s.count + (s.rule?.leaf ?? 0), 1)
        } } }
        Layout.zoom = 1
        for id in ["xuan-raw", "xuan-sized", "tiger", "yellow-waxed", "letter"] { XCTAssertEqual(Multiverse.material(id).id, id); XCTAssertGreaterThan(Multiverse.material(id).habit.sum(), 0) }
        for m in Multiverse.materials where !["xuan-raw", "xuan-sized", "tiger", "yellow-waxed", "letter"].contains(m.id) { XCTAssertEqual(m.habit, .zero, m.id); XCTAssertNil(m.sheets) }
        for f in Form.old where f != .page { let one = { (m: String) -> [CGPoint] in var u = f.dress; u.material = m; let p = Paper(); p.addStream(title: "书", x: 0, y: 0, segs: [p.makeSeg(.title, "雪"), p.makeSeg(.print, text)], universe: u); var b = Board(); b.build(p); return b.boxes.flatMap { x in x.layout.glyphs.map { CGPoint(x: x.x + $0.x, y: x.y + $0.y) } } }
            XCTAssertEqual(one("tiger"), one(f.dress.material), "\(f)") }
        XCTAssertNotNil(Multiverse.material("yellow-waxed").lines); XCTAssertTrue(Multiverse.material("slip-wood").strips)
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

    // MARK: 字的材质

    /// 切好的钻石存下来，再拿出来一位不差
    func testCutDiamondsAreKept() throws {
        let g = try XCTUnwrap(Layout.title(Array("夜"), face: Multiverse.face("mashan"), small: Multiverse.face("kai")).glyphs.first), u = try XCTUnwrap(Atlas.shelf(g, 64, 3))
        let cut: [Float] = [15, 2, 1.5, 0, 0.25, -3, 7, 1e-3], ids = (0..<64 * 64 * 8).map { UInt8($0 & 255) }
        Atlas.keep(u, cut, ids); let back = try XCTUnwrap(Atlas.fetch(u)); XCTAssertEqual(back.cut, cut); XCTAssertEqual(back.ids, ids)
        try Data([1, 2, 3]).write(to: u); XCTAssertNil(Atlas.fetch(u)); try? FileManager.default.removeItem(at: u)
    }

    /// 十七种手艺编号不重，都有样子图；小字配哪种底都读得清
    func testSkinsAreReadableOnEveryGround() {
        XCTAssertEqual(Skin.all.count, 23); XCTAssertEqual(Set(Skin.all.map(\.id)).count, 23)
        for s in Skin.all {
            XCTAssertNotNil(Photos.image(Library.folder.appending(path: "skins/\(s.id).jpg")), s.id)
            for m in Multiverse.materials {
                let p = Skin.packed(s, on: m)
                XCTAssertEqual(p.count, 6); XCTAssertEqual(p[0].w, Float(s.craft))
                for (c, want) in [(p[4], s.text), (p[5], s.mine)] { let v = SIMD3(c.x, c.y, c.z); XCTAssertGreaterThan(Maker.contrast(m.base + (v - m.base) * m.depth, m.base), Skin.vivid(want) > 0.3 ? 3.1 : 4.2, "\(s.name) 写在 \(m.name)") }
            }
        }
        // 青铜上的小字还是金的，石碑上的还是朱的
        for (k, m) in [("inlay", "bronze"), ("vermilion", "stele")] { let c = Skin.packed(Skin.find(k), on: Multiverse.material(m))[4]; XCTAssertGreaterThan(Skin.vivid(SIMD3(c.x, c.y, c.z)), 0.28, m); XCTAssertGreaterThan(c.x, 0.3, m); XCTAssertGreaterThan(c.x, c.z * 1.3, m) }
        // 花纹只在小字底下淡：整数是题目到哪里，小数是淡几成
        let busy = Skin.packed(Skin.find("inlay"), on: Multiverse.material("bronze"), head: 210.4)[4].w; XCTAssertEqual(busy, 210.6, accuracy: 0.01)
        let plain = Skin.packed(nil, on: Multiverse.material("paper-old"))
        XCTAssertEqual(plain[0].w, -1); XCTAssertEqual(plain[1].w, -1)
    }

    /// 换底时字跟着换成那种底配的手艺；自己挑过的不动
    /// 英文换成配好的字体，和中文坐在一条线上，差不多大；中文一个字不动
    func testEnglishTakesItsOwnFont() {
        XCTAssertTrue(Latin.all.allSatisfy { UIFont(name: $0.ps, size: 20) != nil }, "\(Latin.all.filter { UIFont(name: $0.ps, size: 20) == nil }.map(\.ps))")
        let chars = Array("夜游 Moonlight 承天寺 1083")
        for id in ["song", "xia", "qiu", "lingfei", "xuan"] {
            var f = Multiverse.face(id); let was = Layout.lines(chars, face: f, style: .page)
            f.latin = Latin.pick(nil, face: id, title: false, english: false)
            let l = Layout.lines(chars, face: f, style: .page), en = l.glyphs.filter { $0.key.font == f.latin!.ps }
            XCTAssertEqual(en.count, 13, id); XCTAssertEqual(l.glyphs.count, was.glyphs.count, id)
            XCTAssertEqual(l.glyphs.filter { $0.char < 2 }.map(\.key), was.glyphs.filter { $0.char < 2 }.map(\.key), id)
            func base(_ g: PlacedGlyph) -> CGFloat { g.y + g.mid.y }
            XCTAssertLessThan(abs(base(l.glyphs[0]) - base(en[0])), 0.01, id)
            let v = Layout.seg(chars, face: f, style: .print); XCTAssertEqual(v.glyphs.filter { $0.key.font == f.latin!.ps }.count, 13, id)
        }
        var f = Multiverse.face("xia"); f.latin = Latin.find("italianno")
        let t = Layout.poster(Array("The Great Gatsby · F. Scott Fitzgerald"), face: f, small: f)
        XCTAssertEqual(t.carets.count, 39); XCTAssertLessThan(t.glyphs.map(\.x).max()!, Layout.measure + 12)
    }

    func testSkinIsSavedWithTheUniverse() throws {
        var u = Universe(); XCTAssertNil(u.skin); u.skin = "diamond"
        XCTAssertEqual(try JSONDecoder().decode(Universe.self, from: JSONEncoder().encode(u)).skin, "diamond")
        XCTAssertNil(try JSONDecoder().decode(Universe.self, from: Data(#"{"face":"xia","material":"silk"}"#.utf8)).skin)
    }

    private func glyph(_ c: Character, _ n: Int) -> [UInt8] {
        var d = [UInt8](repeating: 0, count: n * n); let f = Multiverse.face("mashan").font(CGFloat(n) * 0.62)
        d.withUnsafeMutableBytes { raw in
            let x = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            UIGraphicsPushContext(x); x.translateBy(x: 0, y: CGFloat(n)); x.scaleBy(x: 1, y: -1)
            NSString(string: String(c)).draw(at: CGPoint(x: CGFloat(n) * 0.17, y: CGFloat(n) * 0.1), withAttributes: [.font: f, .foregroundColor: UIColor.white]); UIGraphicsPopContext()
        }
        return d
    }

    /// 切钻石：盖得住整个字，不溢出，不碎；有洞的字洞还在
    func testAnyCharacterCanBeCut() {
        let n = 512, start = Date()
        for c in "夜回永" {
            let g = glyph(c, n); var ids = [UInt8](repeating: 0, count: n * n * 2), t = [Float](repeating: 0, count: 420 * 16)
            let k = Int(gem_cut(g, Int32(n), 0.6, 7, 420, 2, &ids, &t)); XCTAssertGreaterThan(k, 20, "\(c)"); XCTAssertLessThan(k, 260, "\(c)")
            var inside = 0, hit = 0, over = 0
            for i in 0..<n * n { let on = ids[i * 2] > 0 || ids[i * 2 + 1] & 15 > 0; if g[i] > 200 { inside += 1; if on { hit += 1 } } else if g[i] == 0, on { over += 1 } }
            XCTAssertGreaterThan(Double(hit) / Double(inside), 0.96, "\(c)"); XCTAssertLessThan(Double(over) / Double(inside), 0.06, "\(c)")
            XCTAssertEqual(t[0], 15); XCTAssertEqual(t[1], Float(k)); XCTAssertFalse(t.contains { !$0.isFinite }, "\(c)")
            for row in Int32(0)...1 { var st = [Float](repeating: 0, count: 48); let m = gem_set(g, Int32(n), 1, row, &st); XCTAssertGreaterThanOrEqual(m, row == 0 ? 1 : 0); XCTAssertLessThanOrEqual(m, 6) }
        }
        print("切三个字用了 \(Date().timeIntervalSince(start)) 秒")
    }

    // MARK: 四种样子

    private func paper(_ form: Form, _ segs: [(Ink, String)]) -> (Paper, Board) {
        let p = Paper(), d = form.dress
        p.addStream(title: "书", x: 0, y: 0, segs: segs.map { p.makeSeg($0.0, $0.1) }, universe: d)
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
            if Form.old.contains(form) { XCTAssertEqual(b.rects(box, 1..<box.count - 1).count, 3, "\(form)") }
            let s = b.scrolls[0]; if form == .album, let v = s.lanes { XCTAssertEqual(b.hit(CGPoint(x: v.x(s.rows) - 5, y: v.y(s.rows) + 9), in: id), .below(stream: id)); continue }          // 册页一段占整个半开，块和块在同一个半开里
            XCTAssertEqual(b.hit(form.fixed ? CGPoint(x: -200, y: s.text + 60) : CGPoint(x: -s.text - 20, y: 400), in: id), .below(stream: id), "\(form)")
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

    /// 同一个逗号，竖排和横排放的地方不一样，不能共用一格字模
    func testPunctuationIsNotSharedAcrossForms() {
        let f = Multiverse.face("song"), a = Layout.seg(["，"], face: f, style: .brow).glyphs[0], b = Layout.lines(["，"], face: f, style: .pageMine).glyphs[0]
        XCTAssertEqual(a.key.size, b.key.size); XCTAssertNotEqual(a.mid, b.mid); XCTAssertNotEqual(a.key, b.key)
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

    // MARK: 自己的材质

    /// 一张左亮右暗、有细纹的「照片」
    private func photo(_ w: Int = 900, _ h: Int = 1200, dark: Bool = false) -> CGImage {
        var p = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let v = (dark ? 50.0 : 200.0) * (1.15 - 0.4 * Double(x) / Double(w)) + Double((x * 7919 + y * 6271) % 23) - 11
            for (c, k) in [1.0, 0.92, 0.8].enumerated() { p[(y * w + x) * 4 + c] = UInt8(max(0, min(255, v * k))) }
        } }
        return p.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()! }
    }
    private func shelf(_ work: () throws -> Void) rethrows {
        let old = Library.own
        Library.own = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString); Multiverse.reload()
        defer { try? FileManager.default.removeItem(at: Library.own); Library.own = old; Multiverse.reload() }
        try work()
    }
    private func bytes(_ i: CGImage) -> [UInt8] { let d = i.dataProvider!.data! as Data; return [UInt8](d) }

    /// 照片做成底：左右一样亮，四边接得上，细纹还在
    func testAPhotoBecomesAnEvenTile() throws {
        let start = Date(), m = try XCTUnwrap(Maker.make(photo()))
        print("做一份材质用了 \(Date().timeIntervalSince(start)) 秒")
        XCTAssertEqual(m.base.width, Photos.width); XCTAssertEqual(m.base.height, Photos.height)
        let b = bytes(m.base), W = Photos.width, H = Photos.height, row = m.base.bytesPerRow
        func mean(_ xs: Range<Int>, _ ys: Range<Int>) -> Double {
            var s = 0.0; for y in ys { for x in xs { s += Double(b[y * row + x * 4]) } }; return s / Double(xs.count * ys.count)
        }
        XCTAssertEqual(mean(0..<200, 200..<600), mean(W - 200..<W, 200..<600), accuracy: 16)       // 原来差了七十多
        XCTAssertEqual(mean(0..<6, 0..<H), mean(W - 6..<W, 0..<H), accuracy: 4)
        XCTAssertEqual(mean(0..<W, 0..<6), mean(0..<W, H - 6..<H), accuracy: 4)
        let h = bytes(m.height), some = stride(from: 0, to: h.count, by: 331).map { Double(h[$0]) }, avg = some.reduce(0, +) / Double(some.count)
        let sd = (some.reduce(0) { $0 + ($1 - avg) * ($1 - avg) } / Double(some.count)).squareRoot()
        XCTAssertEqual(avg, 128, accuracy: 4); XCTAssertEqual(sd, 42, accuracy: 12)
    }

    /// 不管底是什么颜色，字都读得清
    func testOwnMaterialsAreAlwaysReadable() throws {
        for c in [SIMD3<Float>(240, 235, 220), SIMD3(128, 128, 128), SIMD3(180, 60, 50), SIMD3(30, 40, 70), SIMD3(5, 5, 5), SIMD3(120, 110, 90)] {
            for craft in [Material.Craft.ink, .gold, .shell, .press] {
                let look = try XCTUnwrap(Maker.card(id: "x", name: "x", craft: craft, color: c, source: "")["look"] as? [String: Any])
                func rgb(_ k: String) -> SIMD3<Float> { let v = (look[k] as! [String: Any])["value"] as! [Int]; return SIMD3(Float(v[0]), Float(v[1]), Float(v[2])) / 255 }
                let b = c / 255
                for (k, least) in [("text", Float(4)), ("mine", 4), ("note", 3.5)] { XCTAssertGreaterThan(Maker.contrast(b + (rgb(k) - b) * 0.95, b), least, "\(c) \(craft) \(k)") }
            }
        }
    }

    /// 存进库、打成一个文件、别人打开、再删掉
    func testMaterialTravelsAsOneFile() throws {
        try shelf {
            let m = try XCTUnwrap(Maker.make(photo(dark: true))), before = Multiverse.materials.count
            let id = try Library.add(Maker.card(id: "", name: "旧布", craft: .gold, color: m.color, source: "只在这部手机里"), base: m.base, height: m.height)
            XCTAssertEqual(Multiverse.materials.count, before + 1)
            let one = Multiverse.material(id)
            XCTAssertEqual(one.name, "旧布"); XCTAssertEqual(one.craft, .gold); XCTAssertTrue(one.dark); XCTAssertTrue(one.own)
            XCTAssertTrue(Photos.pixels(one.folder.appending(path: "base.jpg"), Photos.width, Photos.height, gray: false) != nil)
            XCTAssertTrue(Photos.pixels(one.folder.appending(path: "height.jpg"), Photos.width, Photos.height, gray: true) != nil)
            let d = try Parcel.pack(one.folder), back = try Parcel.open(d)
            XCTAssertEqual(back.base.width, Photos.width); XCTAssertNil(back.card["files"]); XCTAssertNil(back.card["id"])
            let two = try Library.add(back.card, base: back.base, height: back.height)
            XCTAssertNotEqual(two, id); XCTAssertEqual(Multiverse.material(two).name, "旧布")
            XCTAssertNotNil(Poster.png("月色入户，欣然起行。snow", on: one))
            Library.remove(id); Library.remove(two); Library.remove("paper-old")
            XCTAssertEqual(Multiverse.materials.count, before)
        }
        // 自带的也能打成文件
        XCTAssertEqual(try Parcel.open(Parcel.pack(Multiverse.material("silk").folder)).card["name"] as? String, "绢")
    }

    /// 不对的文件都收不进来
    func testBadFilesAreTurnedAway() throws {
        XCTAssertThrowsError(try Parcel.open(Data("你好".utf8)))
        XCTAssertThrowsError(try Parcel.open(Data(#"{"format":"word-material"}"#.utf8)))
        var j = try XCTUnwrap(JSONSerialization.jsonObject(with: Parcel.pack(Multiverse.material("silk").folder)) as? [String: Any])
        let good = j["files"]
        j["files"] = ["base.jpg": "AAAA", "height.jpg": "AAAA", "../../evil": "AAAA"]
        XCTAssertThrowsError(try Parcel.open(JSONSerialization.data(withJSONObject: j)))
        j["files"] = good; j["source"] = ["name": "谁"]
        XCTAssertThrowsError(try Parcel.open(JSONSerialization.data(withJSONObject: j)))
    }

    /// 发给玩家接口的只有描述；密钥只在请求头里；三种回答都认
    func testOwnEndpointSendsOnlyTheWords() throws {
        XCTAssertNil(Request.url("http://a.com")); XCTAssertNil(Request.url("a.com")); XCTAssertNil(Request.url("https://u:p@a.com")); XCTAssertNotNil(Request.url(" https://a.com/v1/images "))
        let r = try Request.write("竹纸", to: XCTUnwrap(Request.url("https://a.com/v1")), model: "m", key: "k")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(r.httpBody)) as? [String: String])
        XCTAssertEqual(body, ["prompt": "竹纸", "model": "m"]); XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer k")
        let pic = try XCTUnwrap(Maker.jpeg(photo(120, 160), 0.9))
        guard case .here(.picture) = try Outside.read(pic) else { return XCTFail() }
        guard case .here(.picture) = try Outside.read(Data("{\"data\":[{\"b64_json\":\"\(pic.base64EncodedString())\"}]}".utf8)) else { return XCTFail() }
        guard case .there(let u) = try Outside.read(Data(#"{"data":[{"url":"https://b.com/x.png"}]}"#.utf8)) else { return XCTFail() }
        XCTAssertEqual(u.host(), "b.com")
        guard case .here(.material) = try Outside.read(Parcel.pack(Multiverse.material("silk").folder)) else { return XCTFail() }
        XCTAssertThrowsError(try Outside.read(Data(#"{"error":"no"}"#.utf8))); XCTAssertThrowsError(try Outside.read(Data(#"{"url":"http://b.com/x.png"}"#.utf8)))
    }

    // MARK: 书

    private static let books = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Books")

    /// 四种样子里的一章书：长章名放得下、不叠字，后面还有一章就先不到画
    func testAChapterFitsEveryForm() throws {
        for f in Form.allCases {
            let p = Paper(), title = "第一回　甄士隐梦幻识通灵　贾雨村风尘怀闺秀"
            p.addStream(title: "红楼梦 · 曹雪芹", x: 0, y: 0, segs: [p.makeSeg(.title, title)] + (0..<30).map { _ in p.makeSeg(.print, "列位看官：“你道此书从何而来？”说起根由虽近荒唐，细按则深有趣味。") }, universe: f.dress)
            p.streams[0].book = "x"; p.streams[0].pages = 3
            var b = Board(); b.build(p)
            let s = b.scrolls[0], t = try XCTUnwrap(b.box(p.streams[0].segs[0].id)), l = t.layout
            XCTAssertTrue(s.after); XCTAssertFalse(s.before)
            XCTAssertEqual(l.glyphs.count, title.filter { !$0.isWhitespace }.count, f.id); XCTAssertEqual(l.carets.count, title.count + 1, f.id)
            for (i, g) in l.glyphs.enumerated() { for h in l.glyphs[(i + 1)...] { XCTAssertGreaterThan(hypot(g.x - h.x, g.y - h.y), g.key.size * 0.7, "\(f.id) \(title)") } }
            XCTAssertLessThan(t.rect.maxY, f.fixed ? 400 : 860, f.id)
            if f == .scroll { XCTAssertGreaterThan(s.paint, 1e5); XCTAssertLessThan(s.length, s.text + 400) }
            // 竖排的引号换成直角的，存着的字没变
            let body = try XCTUnwrap(b.box(p.streams[0].segs[1].id)), quote = p.streams[0].segs[1].chars.firstIndex(of: "“")!
            let g = try XCTUnwrap(body.layout.glyphs.first { $0.char == quote })
            var u: [UniChar] = [f.fixed ? 0x201C : 0x300C], want = [CGGlyph(0)]
            CTFontGetGlyphsForCharacters(g.font, &u, &want, 1)
            if !f.fixed { XCTAssertEqual(g.key.glyph, want[0], f.id) }
        }
    }

    /// 双行夹注：夹在正文里，两行一样长，后面的正文接着排；点哪个字就是哪个字；写的时候摊开
    func testNotesSitInTheLine() throws {
        defer { Layout.zoom = 1 }
        let text = "列位看官：你道此书从何而来？说起根由虽近荒唐，细按则深有趣味。待在下将此来历注明，方使阅者了然不惑。"
        for z in [1, 1.6] as [CGFloat] { for f in Form.allCases { for note in ["好", "这一句我读了三遍，还是喜欢", String(repeating: "一二三四五六七八九十", count: 7), "see chapter two again，再想想"] {
            Layout.zoom = z
            let p = Paper(), a = p.makeSeg(.print, text), i = p.addStream(title: "", x: 0, y: 0, segs: [p.makeSeg(.title, "陋室铭"), a, p.makeSeg(.print, text)], universe: f.dress)
            let n = try XCTUnwrap(p.open(after: 8, in: a.id)); p.setText(n, Array(note)); XCTAssertTrue(p.tuckable(n))
            var b = Board(); b.build(p); let wide = b.scrolls[0].text, tag = "\(f) \(z) \(note.prefix(4))"
            p.tuck(n, true); b.build(p); let box = try XCTUnwrap(b.box(n)); XCTAssertTrue(box.tuck)
            XCTAssertEqual(Set(box.layout.glyphs.map(\.char)).count, note.filter { $0 != " " }.count, tag)
            if f != .bound { XCTAssertLessThan(b.scrolls[0].text, wide + 1, tag) }          // 线装书摊开的时候写在书眉上，不占正文的栏
            let segs = p.streams[i].segs, k = try XCTUnwrap(segs.firstIndex { $0.id == n }), head = try XCTUnwrap(b.box(segs[k - 1].id)), tail = try XCTUnwrap(b.box(segs[k + 1].id))
            // 三截字谁也不压着谁
            // 洋文的字母本来就窄，挨得近不算压着
            func spots(_ x: Board.Box) -> [(CGPoint, CGFloat)] { let c = Array(x.tuck ? note : text); return x.layout.glyphs.map { (CGPoint(x: x.x + $0.x, y: x.y + $0.y), min(x.layout.size, $0.key.size) * (x.tuck && c[$0.char].isASCII ? 0.3 : 1)) } }
            let all = spots(head) + spots(box) + spots(tail)
            for u in all.indices { for v in all.indices where v > u { XCTAssertGreaterThan(hypot(all[u].0.x - all[v].0.x, all[u].0.y - all[v].0.y), min(all[u].1, all[v].1) * 0.45, tag) } }
            for g in spots(box) + spots(tail) { if f.fixed { XCTAssertGreaterThan(g.0.x, Layout.margin - Layout.pageWidth, tag); XCTAssertLessThan(g.0.x, 16 - Layout.margin, tag) } else { XCTAssertLessThan(g.0.y.truncatingRemainder(dividingBy: 874), 800, tag) } }
            for x in [head, box, tail] { for c in stride(from: 1, to: x.count - 1, by: 3) { let q = x.layout.carets[c]
                XCTAssertEqual(b.hit(f.fixed ? CGPoint(x: x.x + q.x + 1, y: x.y + q.y + x.layout.pitch / 2) : CGPoint(x: x.x + q.x, y: x.y + q.y + 1), in: p.streams[i].id), .char(seg: x.seg, index: c), "\(tag) \(x.tuck) 第 \(c) 个") } }
            // 写的时候摊开
            b.open = n; b.build(p); XCTAssertEqual(b.box(n)?.tuck, false)
            // 存了再读还收着；删掉以后正文并回原样
            let d = try JSONEncoder().encode(p.streams[i].segs.map { SavedSeg(ink: $0.ink, text: $0.text, cont: $0.cont, tuck: $0.tuck ? true : nil) }); XCTAssertEqual(try JSONDecoder().decode([SavedSeg].self, from: d).filter { $0.tuck == true }.count, 1)
            p.setText(n, []); p.tidy(); XCTAssertEqual(p.streams[i].segs.map(\.text), ["陋室铭", text, text])
        } } }
    }

    /// 字号从最小到最大，四种样子都排得下：不出边、不压着，点哪个字就是哪个字
    func testEverySizeFitsEveryForm() throws {
        defer { Layout.zoom = 1 }
        let text = "列位看官：“你道此书从何而来？”说起根由虽近荒唐，细按则深有趣味。待在下将此来历注明，方使阅者了然不惑。"
        for z in [0.8, 1, 1.25, 1.6] as [CGFloat] { for f in Form.allCases {
            Layout.zoom = z
            let (p, b) = paper(f, [(.title, "陋室铭 · 刘禹锡"), (.print, text), (.print, text), (.mine, "我也去过"), (.print, text), (.ai, "他等的是一个懂他的人。")]), id = p.streams[0].id
            for (n, x) in b.boxes.enumerated() {
                for y in b.boxes[(n + 1)...] where f != .album { XCTAssertFalse(x.rect.insetBy(dx: 1, dy: 1).intersects(y.rect.insetBy(dx: 1, dy: 1)), "\(f) \(z) \(x.ink) \(y.ink)") }
                if f.fixed { XCTAssertTrue(x.layout.glyphs.allSatisfy { $0.x > 0 && $0.x < Layout.measure + 2 }, "\(f) \(z)") } else if f != .album { XCTAssertLessThan(x.rect.maxY, f == .scroll ? 484 + 20 * max(1, z) : 775, "\(f) \(z) \(x.ink)") }
            }
            let box = b.boxes[1], l = box.layout
            if let k = [Form.scroll: 21.3, .page: 19.5, .sutra: 26, .bound: 25][f] { XCTAssertEqual(l.size, k * z, accuracy: 0.01) }
            for i in stride(from: 1, to: box.count - 1, by: 4) {
                let c = l.carets[i]; XCTAssertEqual(b.hit(l.flat ? CGPoint(x: box.x + c.x + 1, y: box.y + c.y + l.pitch / 2) : CGPoint(x: box.x + c.x, y: box.y + c.y + 1), in: id), .char(seg: box.seg, index: i), "\(f) \(z) 第 \(i) 个")
            }
        } }
    }

    /// 几章接在一起：一章在一章下面，题目前面空开，一页拆成两页的接缝看不出来
    func testChaptersFollowEachOther() throws {
        let d = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Books/x-连着读.txt")
        let c = try Shelf.add(try Reader.open([UInt8](Data(contentsOf: d)), name: "x.txt"), tidy: true); defer { Shelf.remove(c.id) }
        Ruled.on = false; defer { Ruled.on = true }          // 有格子的排法另有一份，见 testRuledRows
        let p = Paper(); _ = p.addBook(c, page: 1, universe: Form.page.dress)
        var b = Board(); b.build(p); let alone = b.boxes.filter { $0.ink == .print }.map(\.layout.height)
        XCTAssertTrue(b.scrolls[0].before); XCTAssertTrue(b.scrolls[0].after)
        for n in [2, 3, 0] { XCTAssertTrue(p.join(0, p.sheet(c.id, n)!)) }
        b.build(p); let s = b.scrolls[0]
        XCTAssertFalse(s.before); XCTAssertTrue(s.after); XCTAssertEqual(s.starts.map(\.page), [0, 1, 2, 3]); XCTAssertEqual(s.starts.map(\.y), s.starts.map(\.y).sorted()); XCTAssertEqual(s.starts[0].y, 0)
        XCTAssertEqual(b.boxes.filter { p.streams[0].segs[p.find($0.seg)!.g].page == 1 && $0.ink == .print }.map(\.layout.height), alone)
        for (x, y) in zip(b.boxes, b.boxes.dropFirst()) {
            let gap = y.y - x.y - x.layout.height
            XCTAssertEqual(gap, y.ink == .title ? 120 : x.ink == .title ? 34 : 10, accuracy: 0.01)
        }
        for t in s.starts { XCTAssertEqual(s.sheet(at: t.y + 5)?.page, t.page) }
        // 两章中间的空白里，眼前读到的算下一章的题目；字上的不动
        for (x, y) in zip(b.boxes, b.boxes.dropFirst()) where y.ink == .title {
            for d in stride(from: CGFloat(2), to: 118, by: 20) { guard case .char(let g, let n) = b.hit(b.next(CGPoint(x: 24, y: x.rect.maxY + d), in: s.id), in: s.id) else { XCTFail(); continue }; XCTAssertEqual(g, y.seg); XCTAssertLessThan(n, 5) }          // 题目头一行上的哪个字都行
            let on = CGPoint(x: 24, y: x.rect.maxY - 3); XCTAssertEqual(b.next(on, in: s.id), on)
        }
        XCTAssertEqual(s.heads.count, b.boxes.filter { $0.ink == .title }.count)
    }

    /// 「第一回 湖心亭看雪」：回数一行，回目一行，不从词中间断开
    func testChapterNumberStandsOnItsOwnLine() {
        for t in ["第一回　湖心亭看雪", "第十二章 归"] {
            let c = Array(t), l = Layout.poster(c, face: Multiverse.face("xia"), small: Multiverse.face("chun")), cut = c.firstIndex(where: \.isWhitespace)!
            let top = Set(l.glyphs.filter { $0.char < cut }.map { ($0.y * 10).rounded() }), rest = Set(l.glyphs.filter { $0.char > cut }.map { ($0.y * 10).rounded() })
            XCTAssertEqual(top.count, 1, t); XCTAssertEqual(rest.count, 1, t); XCTAssertLessThan(top.first!, rest.first!)
            XCTAssertLessThan(l.glyphs.map(\.x).max()!, Layout.measure)
        }
    }

    /// 四种样子里，每样东西都有地方，不出格、不压字，字的位置一个不少
    func testThingsFitEveryForm() throws {
        let d = try Reader.open([UInt8](Data(contentsOf: Self.books.appendingPathComponent("u-pictures.epub"))), name: "u.epub"), c = try Shelf.add(d, tidy: false)
        defer { Shelf.remove(c.id) }
        for f in Form.allCases {
            for n in c.pages.indices {
                let p = Paper(); p.addBook(c, page: n, universe: f.dress)
                let st = p.streams[0], list = try XCTUnwrap(st.bag).list
                var b = Board(); b.build(p)
                let want = st.segs.flatMap(\.chars).compactMap(Things.index).filter { [.figure, .table, .media].contains(list[$0].kind) }
                XCTAssertEqual(b.plates.map(\.thing), want, "\(f.id) \(n)")
                for g in st.segs { let x = try XCTUnwrap(b.box(g.id)); XCTAssertEqual(x.layout.carets.count, g.chars.count + 1, f.id); XCTAssertGreaterThan(x.layout.width, 0) }
                for (i, q) in b.plates.enumerated() {
                    XCTAssertGreaterThan(q.rect.width, 10); XCTAssertGreaterThan(q.rect.height, 10)
                    let low = q.rect.minY.truncatingRemainder(dividingBy: f == .album ? 874 : 1e6); XCTAssertGreaterThanOrEqual(low, f.fixed ? 0 : 60, f.id); if !f.fixed { XCTAssertLessThan(low + q.rect.height, 790, f.id) } else { XCTAssertGreaterThanOrEqual(q.rect.minX, -Layout.pageWidth + 20) }
                    for r in b.plates[(i + 1)...] { XCTAssertFalse(q.rect.intersects(r.rect), "\(f.id) 两块叠在一起") }
                    for x in b.boxes { for g in x.layout.glyphs { XCTAssertFalse(q.rect.insetBy(dx: 3, dy: 3).contains(CGPoint(x: x.x + g.x, y: x.y + g.y)), "\(f.id) \(n) 压着字") } }
                }
                // 小图和注释记号都画出来了
                let small = b.boxes.flatMap(\.layout.glyphs)
                XCTAssertEqual(small.filter { $0.picture != nil && !$0.red }.count, st.segs.flatMap(\.chars).compactMap(Things.index).filter { list[$0].kind == .glyph }.count, f.id)
                XCTAssertEqual(small.filter(\.note).count, st.segs.flatMap(\.chars).compactMap(Things.index).filter { list[$0].kind == .note }.count, f.id)
                XCTAssertFalse(small.contains { $0.picture != nil && !$0.red && ($0.key.size > 40 || $0.key.size < 8) })
                if let m = b.boxes.lazy.compactMap({ x in x.layout.glyphs.first(where: \.note).map { (x, $0) } }).first { XCTAssertEqual(b.note(at: CGPoint(x: m.0.x + m.1.x + 5, y: m.0.y + m.1.y - 6), in: st.id)?.char, m.1.char) }
                if n == 1 { XCTAssertTrue(small.contains { $0.key.thin < 0 }, "加粗") }
            }
        }
    }

    /// 矢量图、表格都画得出来；大图按要用的大小取
    func testPicturesLoad() async throws {
        let d = try Reader.open([UInt8](Data(contentsOf: Self.books.appendingPathComponent("u-pictures.epub"))), name: "u.epub"), c = try Shelf.add(d, tidy: false), dir = Shelf.home(c.id).appendingPathComponent("图")
        defer { Shelf.remove(c.id) }
        for t in Shelf.things(c.id) where t.kind != .note && t.kind != .glyph {
            let i: UIImage? = await withCheckedContinuation { k in DispatchQueue.main.async { Pictures.image(t, dir, Multiverse.face("song"), .black, CGSize(width: 330, height: 330)) { k.resume(returning: $0) } } }
            let g = try XCTUnwrap(i, "\(t.kind) \(t.file)")
            print("材料读入 \(t.kind) \(t.file) \(g.size)")
            if t.kind == .figure { XCTAssertLessThanOrEqual(max(g.size.width * g.scale, g.size.height * g.scale), 1400); XCTAssertEqual(g.size.width / g.size.height, CGFloat(t.w) / CGFloat(t.h), accuracy: 0.03) }
        }
    }

    private func pdf(scanned: Bool) throws -> Data {
        let ls = try Reader.text([UInt8](Data(contentsOf: Self.books.appendingPathComponent("b-gbk.txt")))).text.components(separatedBy: "\r\n").dropFirst(8).filter { !$0.isEmpty }
        let box = CGRect(x: 0, y: 0, width: 420, height: 595), font = UIFont(name: "PingFangSC-Regular", size: 11) ?? .systemFont(ofSize: 11)
        func page(_ i: Int, _ c: CGContext) {
            UIGraphicsPushContext(c); defer { UIGraphicsPopContext() }
            UIColor.white.setFill(); c.fill(box)
            let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
            ("小品三则" as NSString).draw(at: CGPoint(x: 180, y: 24), withAttributes: a)
            for (k, l) in ls.dropFirst(i * 8).prefix(8).enumerated() { (l as NSString).draw(at: CGPoint(x: 40, y: 60 + CGFloat(k) * 22), withAttributes: a) }
            ("\(i + 1)" as NSString).draw(at: CGPoint(x: 205, y: 560), withAttributes: a)
        }
        return UIGraphicsPDFRenderer(bounds: box).pdfData { r in
            for i in 0..<(ls.count + 7) / 8 {
                r.beginPage()
                if scanned {
                    let f = UIGraphicsImageRendererFormat(); f.scale = 4
                    UIGraphicsImageRenderer(bounds: box, format: f).image { page(i, $0.cgContext) }.draw(in: box)
                } else { page(i, r.cgContext) }
            }
        }
    }

    func testPDFWithText() async throws {
        let b = try await Pdf.open(pdf(scanned: false), name: "小品三则.pdf") { _ in }
        XCTAssertEqual(b.chapters.map { $0.title.filter { !$0.isWhitespace } }, ["第一回湖心亭看雪", "第二回桃花源记", "第三回雪夜访戴"])
        var n = Tidy.Count()
        let p = Tidy.paragraphs(b.chapters[0].lines, Tidy.Shape(b.chapters.flatMap(\.lines)), &n)
        XCTAssertEqual(p.count, 2, "\(b.chapters[0].lines)"); XCTAssertTrue(p[0].hasSuffix("舟中人两三粒而已。"), p[0])
    }

    /// 扫描的书：从图上认字
    func testPDFScanned() async throws {
        let want = try Reader.text([UInt8](Data(contentsOf: Self.books.appendingPathComponent("b-gbk.txt")))).text.components(separatedBy: "\r\n").dropFirst(8).joined().filter { Tidy.han($0) }
        let b = try await Pdf.open(pdf(scanned: true), name: "扫描.pdf") { _ in }
        let got = b.chapters.map { $0.title + $0.lines.joined() }.joined().filter { Tidy.han($0) }
        let r = Revision(from: Array(got), to: Array(want)), same = r.parts.filter(\.same).reduce(0) { $0 + $1.old.count }
        print("扫描认字 passed：\(same) / \(want.count) 个字对，\(b.chapters.count) 章")
        XCTAssertGreaterThan(Double(same), Double(want.count) * 0.85); XCTAssertNotNil(b.notice)
    }

    /// 补来的字和旁边的一样大，不跳出来
    func testMendedCharactersMatchTheirNeighbours() {
        for id in ["chun", "qiu", "lingfei", "xia", "youran", "longcang"] {
            let f = Multiverse.face(id), l = Layout.lines(Array("余拏一小舟"), face: f, style: .page), c = Layout.seg(Array("余拏一小舟"), face: f, style: .print)
            for l in [l, c] {
                func box(_ g: PlacedGlyph) -> CGFloat { var k = g.key.glyph; let r = CTFontGetBoundingRectsForGlyphs(g.font, .horizontal, &k, nil, 1); return sqrt(r.width * r.height) }
                let odd = l.glyphs[1], near = [0, 4].map { box(l.glyphs[$0]) }.reduce(0, +) / 2
                XCTAssertEqual(l.glyphs.count, 5); XCTAssertNotEqual(odd.key.font, l.glyphs[0].key.font, id)
                XCTAssertEqual(box(odd) / near, 1, accuracy: 0.22, "\(id) \(odd.key.font)")
            }
        }
    }

    /// 自己的字体：收进来、量好、排得出、缺的字有得补，再删干净
    func testOwnFontsComeAndGo() throws {
        let old = Foundry.folder, dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fonts")
        Foundry.folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { for c in Foundry.cards { Foundry.remove(c.id) }; try? FileManager.default.removeItem(at: Foundry.folder); Foundry.folder = old }
        XCTAssertEqual(Foundry.common.count, 3755)
        let before = Multiverse.faces.count
        let kai = try XCTUnwrap(Foundry.add(dir.appending(path: "样楷.ttf")).first), stele = try XCTUnwrap(Foundry.add(dir.appending(path: "样帖.ttf")).first)
        print("自己的字体", kai, stele)
        XCTAssertEqual(kai.ps, "WordTestKai-Regular"); XCTAssertGreaterThan(kai.have, 60); XCTAssertFalse(kai.brush)
        XCTAssertEqual(kai.face, 88, accuracy: 6); XCTAssertEqual(kai.stroke, 7.5, accuracy: 1.6)
        XCTAssertEqual(Multiverse.faces.count, before + 2)
        let f = Multiverse.face(stele.id)
        XCTAssertEqual(f.kind, .own); XCTAssertFalse(f.plain); XCTAssertEqual(f.font(20).fontName, "WordTestStele")
        let l = Layout.seg(Array("積德，春风"), face: f, style: .mine)
        XCTAssertEqual(l.glyphs.first?.key.font, "WordTestStele"); XCTAssertFalse(l.glyphs.contains { $0.key.glyph == 0 }); XCTAssertNotEqual(l.glyphs.last?.key.font, "WordTestStele")
        // 同一款不收第二回；不是字体的、没有汉字的都说得出原因
        XCTAssertThrowsError(try Foundry.add(dir.appending(path: "样楷.ttf"))) { XCTAssertTrue($0.localizedDescription.contains("已经有了"), $0.localizedDescription) }
        XCTAssertThrowsError(try Foundry.add(URL(fileURLWithPath: #filePath)))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: Foundry.folder.path).filter { $0.hasSuffix("ttf") }.count, 2)
        // 关掉再开，还在
        Foundry.load(); Foundry.refresh(); XCTAssertEqual(Foundry.cards.count, 2)
        Foundry.flip(kai.id); XCTAssertGreaterThan(Multiverse.brush(kai.ps), 0)
        Foundry.remove(kai.id); XCTAssertEqual(Multiverse.faces.count, before + 1); XCTAssertEqual(Multiverse.face(kai.id).id, "song")
    }

    /// 苹果能下的中文字体：列得出来；挑两种真的下一次。模拟器连不上苹果的话只记下来，不算错
    func testAppleShop() throws {
        final class Box: @unchecked Sendable { var ok: Bool? }
        let shop = Foundry.shop()
        for x in shop { print("苹果字体 \(x.ps) \(x.name) \(x.kind)") }
        print("苹果字体一共", shop.count)
        if shop.isEmpty {
            // 模拟器列不出来，就照名字直接要一次，看看系统肯不肯给
            for ps in ["STXingkaiSC-Light", "STXingkai-SC-Light", "STLibianSC-Regular", "STLibian-SC-Regular"] {
                let box = Box(), done = XCTestExpectation(description: ps); Task.detached { box.ok = await Foundry.fetch(ps) { _ in }; done.fulfill() }
                _ = XCTWaiter.wait(for: [done], timeout: 20); print("苹果字体 照名字要", ps, box.ok.map(String.init) ?? "20 秒没完")
            }
        }
        try XCTSkipIf(shop.isEmpty, "这台模拟器列不出能下的字体")
        XCTAssertEqual(Set(shop.map(\.ps)).count, shop.count); XCTAssertEqual(Set(shop.map(\.name)).count, shop.count)
        XCTAssertFalse(shop.contains { $0.name.isEmpty })
        for k in ["Xingkai", "Libian"] {
            guard let x = shop.first(where: { $0.ps.localizedCaseInsensitiveContains(k) }) else { print("苹果字体没有", k); continue }
            let t = Date(), box = Box(), done = XCTestExpectation(description: k), ps = x.ps
            Task.detached { box.ok = await Foundry.fetch(ps) { _ in }; done.fulfill() }
            _ = XCTWaiter.wait(for: [done], timeout: 40)
            print("苹果字体下载", ps, box.ok.map { $0 ? "好了" : "没成" } ?? "40 秒没完", -t.timeIntervalSinceNow)
            guard box.ok == true else { continue }
            let id = Foundry.keep(x), c = try XCTUnwrap(Foundry.cards.first { $0.id == id })
            print("苹果字体有", c.have, "字，字面", c.face, "笔画", c.stroke)
            XCTAssertGreaterThan(c.have, 6000)
            Foundry.remove(id); XCTAssertFalse(Foundry.cards.contains { $0.id == id })
        }
    }

    /// 量自带的字体，和表里写死的数对得上
    func testGaugeAgreesWithTheTable() {
        for (ps, face, stroke) in [("LantingXing-Regular", 76, 6.6), ("ZhiyongCao-Regular", 59.5, 3.9), ("LXGWWenKaiGB-Medium", 88.2, 7.5), ("MaShanZheng-Regular", 82.1, 7.8), ("Slidexiaxing-Regular", 66.9, 6.5), ("LingfeiQingkai-Bold", 79.8, 4.3)] {
            let m = Foundry.measure(CTFontCreateWithName(ps as CFString, 100, nil)); print("量", ps, m)
            XCTAssertEqual(m.face, face, accuracy: 5, ps); XCTAssertEqual(m.stroke, stroke, accuracy: 1.6, ps); XCTAssertEqual(m.brushy, ps != "LXGWWenKaiGB-Medium", ps)
        }
        for ps in ["DuobaoKai-Regular", "DuobaoKaiExtra-Regular"] {
            let m = Foundry.measure(CTFontCreateWithName(ps as CFString, 100, nil)); print("量", ps, m)
            if ps == "DuobaoKai-Regular" { XCTAssertEqual(m.face, 87, accuracy: 5); XCTAssertEqual(m.stroke, 6.4, accuracy: 1.6) }
        }
        // 多宝颜楷缺的生僻字，由自己那一套补，不缩放、不削细
        XCTAssertEqual(Multiverse.brush("DuobaoKai-Regular"), 0)      // 碑上的字不枯笔
        let l = Layout.seg(Array("山僧喫茶"), face: Multiverse.face("duobao"), style: .print)
        XCTAssertEqual(l.glyphs.map(\.key.font), ["DuobaoKai-Regular", "DuobaoKai-Regular", "DuobaoKaiExtra-Regular", "DuobaoKai-Regular"]); XCTAssertTrue(l.glyphs.allSatisfy { $0.key.thin == 0 })
        XCTAssertFalse(Foundry.measure(CTFontCreateWithName("NotoSerifSC-Medium" as CFString, 100, nil)).brushy)
    }

    /// 印刷楷体：国标六千七百六十三个简体、大五码一万三千多个繁体都是它自己的字，标点也是；题目和正文都用它，不换
    func testPrintKai() throws {
        let f = Multiverse.face("kaiti"); XCTAssertEqual(f.name, "印刷楷体"); XCTAssertEqual(f.kind, .print); XCTAssertEqual(Multiverse.body(f).id, "kaiti")
        let font = try XCTUnwrap(UIFont(name: f.ps, size: 100)) as CTFont
        func all(_ e: CFStringEncodings, _ hi: ClosedRange<UInt8>, _ lo: [ClosedRange<UInt8>]) -> [Character] {
            let enc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(e.rawValue)))
            return hi.flatMap { a in lo.flatMap { r in r.compactMap { b in String(data: Data([a, b]), encoding: enc)?.first } } }.filter { ("\u{4E00}"..."\u{9FFF}").contains($0) }
        }
        let gb = all(.GB_18030_2000, 0xB0...0xF7, [0xA1...0xFE]), big = all(.big5, 0xA4...0xF9, [0x40...0x7E, 0xA1...0xFE])
        XCTAssertGreaterThan(gb.count, 6700); XCTAssertGreaterThan(big.count, 12900)
        let lost = Set(gb + big + Array("，。、；：？！「」『』《》（）“”‘’")).filter { c in let u = Array(String(c).utf16); var g = [CGGlyph](repeating: 0, count: u.count); return !CTFontGetGlyphsForCharacters(font, u, &g, u.count) }
        XCTAssertTrue(lost.isEmpty, "缺 \(String(lost.sorted().prefix(20)))")
        let l = Layout.seg(Array("天地玄黃，宇宙洪荒。"), face: f, style: .print); XCTAssertTrue(l.glyphs.allSatisfy { $0.key.font == f.ps }, "\(Set(l.glyphs.map(\.key.font)))")
        let m = Foundry.measure(font); XCTAssertEqual(m.face, 82.5, accuracy: 5); XCTAssertEqual(m.stroke, 4.8, accuracy: 1.6)
    }

    /// 《颜勤礼碑》的一角（公版照片）：黑底白字，切得开、认得出、做得成字体
    func testAPhotoBecomesAFont() throws {
        let old = Foundry.folder, u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fonts/碑帖.jpg")
        Foundry.folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { for c in Foundry.cards { Foundry.remove(c.id) }; try? FileManager.default.removeItem(at: Foundry.folder); Foundry.folder = old }
        let photo = try Maker.read(Data(contentsOf: u)), t0 = Date(), flat = try XCTUnwrap(Rubber.flat(photo, [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]))
        var s = try XCTUnwrap(Slab.cut(flat))
        let want = "學家非夫君之積德累仁貽謀有裕則".map(String.init), got = s.read(); print("拓字", s.cells.count, got.joined(separator: "|"), -t0.timeIntervalSinceNow, "秒")
        XCTAssertEqual(s.cells.count, 15); XCTAssertEqual(s.along, 1)
        XCTAssertGreaterThan(zip(want, got).filter { a, b in a == b || a.applyingTransform(StringTransform("Hant-Hans"), reverse: false) == b }.count, 9)
        let near = s.near(want); print("最像的", near)
        XCTAssertEqual(near.count, 16); XCTAssertEqual(near.first, "DuobaoKai-Regular")      // 同是颜真卿写的，头一个就该认出多宝颜楷
        let id = try Foundry.keep(s.cells.indices.compactMap { s.mark($0, want[$0]) }, near: near, name: "颜勤礼碑", into: nil), f = Multiverse.face(id)
        XCTAssertEqual(f.name, "颜勤礼碑"); XCTAssertEqual(Foundry.rubbed(id)?.marks.count, 15)
        let l = Layout.seg(Array("積德，今天有風"), face: f, style: .mine)
        XCTAssertFalse(l.glyphs.contains { $0.key.glyph == 0 }); XCTAssertEqual(Set(l.glyphs.filter { $0.key.font == f.ps }.map(\.char)), [0, 1, 5])
        XCTAssertFalse(l.glyphs.contains { $0.key.font == Face.kai }, "\(l.glyphs.map(\.key.font))")
        // 碑帖写得匀，借来的字不动；手写的那种，借来的字有大有小，拍下来的字一个不碰，同一个字每回一样
        print("大小不匀", Foundry.cards[0].sway ?? -1); XCTAssertLessThan(try XCTUnwrap(Foundry.cards[0].sway), 0.12)
        let t = Array("積德，今天有風今天"); var a = Layout.seg(t, face: f, style: .mine), b = a, c = a
        Layout.loosen(&a, f.ps); XCTAssertEqual(a.glyphs.map(\.key), c.glyphs.map(\.key))
        Layout.loosen(&b, f.ps, sway: 0.21); Layout.loosen(&c, f.ps, sway: 0.21); XCTAssertEqual(b.glyphs.map(\.key), c.glyphs.map(\.key))
        for (x, y) in zip(a.glyphs, b.glyphs) { if x.key.font == f.ps { XCTAssertEqual(x.key, y.key) } else { XCTAssertEqual(y.key.size / x.key.size, 1, accuracy: 0.32); XCTAssertEqual(x.x, y.x, accuracy: 3) } }
        XCTAssertGreaterThan(Set(b.glyphs.map(\.key.size)).count, 2); XCTAssertEqual(b.glyphs.first { $0.char == 3 }?.key, b.glyphs.first { $0.char == 7 }?.key)
        // 接着添：旧的还在，同一个字换成新的
        let again = try Foundry.keep([XCTUnwrap(s.mark(0, "學")), XCTUnwrap(s.mark(1, "豕"))], near: near, name: "", into: id)
        XCTAssertEqual(again, id); XCTAssertEqual(Foundry.rubbed(id)?.marks.count, 16); XCTAssertNotEqual(Multiverse.face(id).ps, f.ps)
        XCTAssertEqual(Multiverse.face(id).font(20).fontName, Multiverse.face(id).ps); XCTAssertEqual(Foundry.cards.count, 1)
        // 切开、并回去，墨一点不少
        let ink = s.label.filter { $0 > 0 }.count
        s.split(9); XCTAssertEqual(s.cells.count, 16); XCTAssertNotNil(s.box(10)); s.merge(9); XCTAssertEqual(s.cells.count, 15); XCTAssertEqual(s.label.filter { $0 > 0 }.count, ink)
    }
}
