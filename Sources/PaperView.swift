import MetalKit
import UIKit
import CoreMotion

/// 一摞卷子：镜头、手势、材料和每个字的动画。不懂“写作”和“AI”，那些在 Desk 里。
final class PaperView: MTKView, MTKViewDelegate, UIGestureRecognizerDelegate {
    weak var desk: Desk?

    // MARK: 字

    private struct Live {
        var from: SIMD2<Float>, to: SIMD2<Float>
        var t0: Float, dur: Float
        var a0: Float, a1: Float
        var slot: Atlas.Slot
        var ink: Float, row: Float
        var born: Float, seed: Float
        /// 蘸墨以后第几个字，干到几分（-1 不是毛笔字）
        var load = 0, dry: Float = -1
        /// 大字什么时候动起来：-1 没在动，-2 等量好了就动；几号字，哪种材质
        var act: Float = -1, size: Float = 0, skin: Skin?
        /// 正文那样的小字，照小字的动法
        var small = false
        /// 写在纸条上的：用纸条那种纸的墨。0 是跟着这一卷
        var mat: Float = 0
        func pos(_ now: Float) -> SIMD2<Float> {
            guard dur > 0 else { return to }
            let t = min(1, max(0, (now - t0) / dur)), e = 1 - (1 - t) * (1 - t) * (1 - t)
            return from + (to - from) * e
        }
    }
    private struct Inst {
        var from: SIMD2<Float>, to: SIMD2<Float>, uv: SIMD2<Float>
        var page: Float, cell: Float, span: Float, ink: Float
        var t0: Float, dur: Float, a0: Float, a1: Float
        var row: Float, born: Float, seed: Float, dry: Float
        var relief: Float, gem: Float
        var act: Float, layer: Float, size: Float, pad: Float = 0
    }

    /// 一张纸条：多大，出处底下那道点线，在第几卷，哪种纸，毛边怎么咬
    private struct Strip { var rect: SIMD4<Float>, line: SIMD4<Float>, from: SIMD4<Float>, row: Float, mat: Float, seed: Float, look: Float }
    private var strips: MTLBuffer?, stripCount = 0
    /// 刚放进文章的几段从屏幕哪里飞过来，晚多久。用一次就空了
    var launch: [Int: (from: CGRect, delay: Float)] = [:]
    /// 批注的字从朱色干成墨色的那几段
    var drying: Set<Int> = []
    private var flights: [Int: (off: SIMD2<Float>, t0: Float)] = [:]

    private(set) var board = Board()
    /// 每个字干到几分，给测试看
    var inks: [UInt64: Float] { live.mapValues(\.dry) }
    private var live: [UInt64: Live] = [:]
    private var ghosts: [Live] = []
    private var instances: MTLBuffer?
    private var instanceCount = 0
    private var animEnd: Float = 0
    private var wetEnd: Float = 0         // 最后落下的那个字什么时候干
    static let dry: Float = 5             // 和着色器里的 DRY 一致

    // MARK: 镜头
    // 卷子一条条往下摞。camY 是第一卷的上边在屏幕哪里；每一卷各记着自己展开到哪里：off 是离卷首多远，down 是白页往下翻了多少。
    // 拉远时每一卷都收回卷首，拉近又展开到原来的地方。

    private(set) var k: CGFloat = 1
    private(set) var camY: CGFloat = 0
    private(set) var off: [Int: CGFloat] = [:]
    private(set) var down: [Int: CGFloat] = [:]
    private(set) var current = 0          // 眼前是哪一卷（编号）
    private var inertia = CGPoint.zero
    private struct Flight { let k0, k1, y0, y1: CGFloat; let id: Int; let o0, o1: CGFloat; var d0, d1: CGFloat; let t0, dur: Float; var coast = false }
    private var flight: Flight?
    var baseK: CGFloat { max(0.1, bounds.height / Layout.height) }
    var farK: CGFloat { baseK * 0.18 }
    var isFar: Bool { k < baseK * 0.5 }
    private var headroom: CGFloat { max(54, safeAreaInsets.top + 14) }

    // MARK: Metal

    private var queue: MTLCommandQueue!
    /// 两套：平常的八位颜色；钻石的闪光要比白纸还亮时，换成能放得下更亮的那一套
    private var pipes: [MTLPixelFormat: (paper: MTLRenderPipelineState, glyph: MTLRenderPipelineState)] = [:]
    /// 闪光比白纸亮多少；0 是不用
    private var blaze: Float = 0
    private var atlas: Atlas!
    private var materials: MTLBuffer?
    private var photos: MTLTexture?, land: MTLTexture?, hills: MTLTexture?, rope: MTLTexture?, spare: MTLTexture?
    /// 册页头一开的画：书自己的封面，没有就是那幅红杏
    private var art: (key: URL, texture: MTLTexture?)?
    private var glyphScale: CGFloat = 3
    private var epoch = CACurrentMediaTime()
    private var last: Float = 0
    private static let sun = SIMD2<Float>(-0.55, -0.83)
    private var light = PaperView.sun, lightGoal = PaperView.sun
    private let motion = CMMotionManager()
    private var level: SIMD2<Float>?      // 手机平常拿着的角度
    /// 画过多少帧。静下来之后这个数不该再涨。
    private(set) var frames = 0
    /// 一张在显卡上大约花多少秒；最慢的一张花了多少毫秒，给测试看
    private var gpuTime = 0.0
    private(set) var gpuMost = 0.0
    /// 一共用了显卡多少毫秒：发热多少看它，给测试量
    private(set) var gpuAll = 0.0
    /// 交给显卡、还没画完的有几张
    private var flying = 0

    /// 圈起来的字：在哪一卷，哪几块
    /// 正在写的那一句草书，换成好认的字
    var clear: (seg: Int, range: Range<Int>)?
    var selection: (id: Int, rects: [CGRect]) = (0, []) { didSet { wake() } }
    /// AI 在想：一道光慢慢扫过圈起来的字
    var working = false { didSet { if working != oldValue { wake() } } }
    private var slips: [Int: SlipView] = [:]
    /// 印在纸上的图和表格：只放眼前和左右各一屏的，走远了就收走
    private var plates: [Int: PlateView] = [:]
    private var covers: [Int: CoverView] = [:]
    /// 批过的句子，旁边一道细细的朱线。只在沉浸时有
    struct Mark: Equatable { let id: Int, seg: Int, char: Int, text: String, lines: [CGRect], flat: Bool, stream: Int, dark: Bool }
    var marks: [Mark] = [] { didSet { if marks != oldValue { placeMarks(); wake() } } }
    private let scratch = CAShapeLayer()
    let caret = UIView()
    private var caretAt: (id: Int, point: CGPoint, size: CGFloat, flat: Bool)?
    var keyboard: CGFloat = 0 { didSet { if keyboard != oldValue { wake() } } }
    /// 印章跟着键盘抬高了多少
    private var lifted: CGFloat = 0
    private var dragging = false
    /// 选着字的时候划走了：停下来再把菜单摆回来
    private var awaiting = false

    var now: Float { Float(CACurrentMediaTime() - epoch) }

    init() {
        let dev = MTLCreateSystemDefaultDevice()
        super.init(frame: .zero, device: dev)
        colorPixelFormat = .bgra8Unorm
        delegate = self
        framebufferOnly = true
        preferredFramesPerSecond = 120
        isPaused = true
        enableSetNeedsDisplay = false
        isMultipleTouchEnabled = true
        clearColor = MTLClearColor(red: 0.87, green: 0.85, blue: 0.82, alpha: 1)
        accessibilityIdentifier = "paper"
        setUpMetal()
        setUpGestures()
        scratch.fillColor = nil; scratch.lineCap = .round; scratch.lineJoin = .round
        layer.addSublayer(scratch)
        caret.isUserInteractionEnabled = false
        caret.layer.cornerRadius = 1
        caret.isHidden = true
        addSubview(caret)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (v: PaperView, _) in v.wake() }
    }
    required init(coder: NSCoder) { fatalError() }

    private func setUpMetal() {
        guard let device, let lib = device.makeDefaultLibrary() else { return }
        queue = device.makeCommandQueue()
        func pipe(_ v: String, _ f: String, _ format: MTLPixelFormat, blend: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: v)
            d.fragmentFunction = lib.makeFunction(name: f)
            let c = d.colorAttachments[0]!
            c.pixelFormat = format
            if blend {
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        for f in [colorPixelFormat, .rgba16Float] { if let a = pipe("paperV", "paperF", f, blend: false), let b = pipe("glyphV", "glyphF", f, blend: true) { pipes[f] = (a, b) }; slips2[f] = pipe("stripV", "stripF", f, blend: true) }
        land = Photos.painting("landscape.jpg", device, queue)
        hills = Photos.painting("hills.jpg", device, queue)
        rope = Photos.colour(Library.folder.appending(path: "cord.png"), 4096, device, queue)
        spare = rope
        glyphScale = UITraitCollection.current.displayScale > 0 ? UITraitCollection.current.displayScale : 3
        atlas = Atlas(device: device, scale: glyphScale)
        atlas?.measured = { [weak self] in guard let self else { return }; self.animEnd = max(self.animEnd, self.now + 0.7); self.wake() }      // 钻石亮起来要小半秒
    }

    /// 显存里放着哪几份材质：自带的都在，自己加的只放正在用的
    private var stocked: [String] = []
    private static let shelf = 14

    private func wanted(_ ids: [String]) -> [Material] {
        // 一份十几兆：正在用的一定放，原来那几种纸绢常备着，别的用到才放
        let all = Multiverse.materials, use = Set(ids.map { Multiverse.moved[$0] ?? $0 }), now = all.filter { use.contains($0.id) }.prefix(Self.shelf)
        let more = all.filter { !$0.own && $0.ground == nil && !use.contains($0.id) }.prefix(Self.shelf - now.count), keep = Set((now + more).map(\.id))
        return all.filter { keep.contains($0.id) }
    }

    /// 把要用的材质备进显存。已经有了就立刻办，没有就在后台备好再办，屏幕不停
    func stock(_ ids: [String], wait: Bool = false, then: @escaping () -> Void = {}) {
        guard let device, let queue else { return then() }
        let list = wanted(ids)
        guard list.map(\.id) != stocked else { return then() }
        let done = { [weak self] (t: MTLTexture?) in
            guard let self, let t else { return then() }
            let v = list.flatMap(\.packed)
            self.photos = t; self.stocked = list.map(\.id)
            self.materials = v.isEmpty ? nil : device.makeBuffer(bytes: v, length: v.count * MemoryLayout<SIMD4<Float>>.stride)
            if self.board.boxes.contains(where: { $0.slip != nil }) { self.desk?.rebuild() }          // 纸条记着自己是第几种纸，换了一批要重数
            then(); self.wake()
        }
        if wait { done(Photos.materials(device, queue, list)); return }
        DispatchQueue.global(qos: .userInitiated).async { let t = Photos.materials(device, queue, list); DispatchQueue.main.async { done(t) } }
    }
    private var slips2: [MTLPixelFormat: MTLRenderPipelineState] = [:]
    /// 纸条是哪种纸。自己加的那种纸删掉了，就换成这种样子配好的
    static func stuff(_ p: Paper) -> [String] { p.streams.map(\.universe.material) + Set(p.streams.flatMap { s in s.segs.compactMap { $0.clip.map { Self.material(of: $0, s.universe.shape) } } }).sorted() }
    static func material(of c: Clip, _ form: Form) -> String { let id = Multiverse.moved[c.material] ?? c.material; return Multiverse.materials.contains { $0.id == id } ? id : form.dress.material }
    private func material(of c: Clip, _ st: Stream) -> String { Self.material(of: c, st.universe.shape) }
    private func slice(_ id: String) -> Int { stocked.firstIndex(of: Multiverse.moved[id] ?? id) ?? 0 }

    private var dark: Bool { Kit.look?.dark ?? (traitCollection.userInterfaceStyle == .dark) }          // 穿着黄金就看是素还是漆

    // MARK: 排字

    /// 纸上的字变了：没变的字挪到新位置，新写的字是湿的，去掉的字淡下去
    /// turning：书翻过一页，旧字不留影子，新字从头洇出来
    func refresh(_ paper: Paper, tint: [UInt32: Float] = [:], animated: Bool = true, turning: Int? = nil) {
        guard atlas != nil else { return }
        let animated = animated && Motion.shared.going, quick = nimble && !regenerating
        let was = here?.index
        board.build(paper)
        let t = now
        if regenerating { claim(paper) }
        var next: [UInt64: Live] = [:]
        rough = [:]
        next.reserveCapacity(live.count + 64)
        var born = 0, latest = t
        spans = [:]
        for b in board.boxes {
            guard let l = launch[b.seg], let s = board.scroll(b.stream) else { continue }
            let r = screen(b.slip?.rect ?? b.rect, in: s), p = s.form.flat ? CGPoint(x: l.from.minX - r.minX, y: l.from.minY - r.minY) : CGPoint(x: l.from.midX - r.midX, y: l.from.midY - r.midY)
            flights[b.seg] = (SIMD2(Float(p.x / k), Float(p.y / k)), t + l.delay); latest = max(latest, t + l.delay + 0.62)
        }
        let flown = launch; launch = [:]
        for (row, st) in paper.streams.enumerated() {
            let span = st.universe.rolls ? reach(st.id) : nil, vermilion = st.universe.own == nil && st.universe.base == .vellum && st.universe.skin == nil
            spans[st.id] = span
            for g in st.laid {
                guard let box = board.box(g.id) else { continue }
                if let span, !span.contains(where: { $0.overlaps(box.y...box.y + max(1, box.layout.height)) }) { continue }       // 离眼前太远的先不摆
                var lastChar = -1, sub: UInt64 = 0
                let red = (Ruled(st.universe)?.form ?? st.universe.shape) == .bound, skin = Skin.find(st.universe.skin)
                var load = 0, before: Character?
                let glyphs = clear?.seg == g.id ? Layout.clear(box.layout, st.shown(g), clear!.range, Multiverse.body(Multiverse.face(for: g.ink, in: st))) : box.layout.glyphs
                let mat = g.clip.map { Float(slice(material(of: $0, st)) + 1) } ?? 0
                for pg in glyphs {
                    sub = pg.char == lastChar ? sub + 1 : 0
                    lastChar = pg.char
                    let id = g.ids[pg.char], key = UInt64(id) << 4 | min(sub, 15)
                    let to = SIMD2(Float(box.x + pg.x), Float(box.y + pg.y))
                    // 正拖着三角形：看不见的先不换，看得见的先不照手艺做，松手再说
                    let same = quick && !near(to, st.id) ? live[key].flatMap { $0.row == Float(row) ? $0.slot : nil } : nil
                    let slot = same ?? atlas.slot(pg, skin: quick || pg.note || mat > 0 || g.ink == .ai || g.ink == .twin ? nil : skin, main: st.id == current)
                    if slot.rough { rough[st.id, default: []].append(to) }
                    let ink = pg.note || pg.red || vermilion && g.ink == .title ? 3 : tint[id] ?? Float(g.ink.rawValue)
                    var n: Live, known = false
                    if let old = live[key], old.row == Float(row) {
                        n = old; known = true
                        if simd_distance_squared(old.to, to) > 0.01 {
                            n.from = old.pos(t); n.to = to
                            n.t0 = t; n.dur = animated ? 0.42 : 0
                        }
                    } else {
                        n = Live(from: to, to: to, t0: t + min(0.7, Float(born) * 0.012), dur: animated ? 0.38 : 0, a0: 0, a1: 1,
                                 slot: slot, ink: ink, row: Float(row), born: -1, seed: 0)
                        if st.id == turning { n.t0 = t + min(0.35, Float(born) * 0.0012) }
                        else if animated, g.ink == .mine || g.ink == .ai || ink == 3 && !pg.note { n.born = n.t0; wetEnd = max(wetEnd, n.t0 + Self.dry) }
                        born += 1
                        if flown[g.id] != nil, let f = flights[g.id] { n.from = to + f.off; n.t0 = f.t0; n.dur = 0.62; n.a0 = 1; n.born = -1 }
                    }
                    // 蘸墨的节奏：写下时是第几个字就一直是第几个，前面添了字也不跟着变
                    let most = Multiverse.brush(pg.key.font)
                    if sub == 0 { load = known ? n.load : Dip.next(load, after: before); before = g.chars[pg.char] }
                    n.load = load
                    n.dry = most > 0 ? Dip.dry(load, most: most, size: pg.key.size, title: g.ink == .title, id: id) : -1
                    if animated, known, drying.contains(g.id), n.ink == 3, ink == 1 {
                        var o = n; o.from = n.pos(t); o.to = n.to; o.t0 = t; o.dur = 1.5; o.a0 = 1; o.a1 = 0; ghosts.append(o)
                        n.t0 = t; n.from = n.to; n.dur = 1.5; n.a0 = 0; latest = max(latest, t + 1.5)
                    }
                    if animated, known, n.slot.u != slot.u || n.slot.v != slot.v || n.slot.page != slot.page, n.a1 == 1 {
                        // 换了写法：旧的化开，新的渗出来
                        var o = n; o.from = n.pos(t); o.to = o.from; o.t0 = t; o.dur = 0.26; o.a0 = 1; o.a1 = 0; ghosts.append(o)
                        n.from = n.pos(t); n.t0 = t; n.dur = 0.3; n.a0 = 0
                    }
                    n.slot = slot; n.ink = red && ink == 1 && !st.article ? 3 : ink; n.mat = mat              // 线装书里自己的字用朱笔
                    n.seed = Float(id % 1021)
                    n.size = Float(pg.key.size); n.skin = slot.relief >= 0 && !pg.note && mat == 0 && g.ink != .ai && g.ink != .twin ? skin : nil
                    let small = n.slot.relief < 0 && !pg.note && mat == 0 && g.ink != .ai && g.ink != .twin && ink != 3
                    if small {
                        // 小字：滑进眼前才动，见 rouse。正在写的有自己的湿痕，不用再来一遍
                        if acting == st.id { stirred.remove(key); armed = true } else if !known, animated, n.born >= 0 { stirred.insert(key) }
                        n.small = true
                    } else { n.small = false }
                    if small {} else if n.skin == nil { n.act = -1 }
                    else if moves, acting == st.id ? near(to, st.id) : !known && animated && turning == nil && g.ink == .title && desk?.writes(g.id) == true { n.act = -2 }
                    if n.act < -1.5 { due.insert(key) }
                    latest = max(latest, n.t0 + n.dur)
                    next[key] = n
                }
                // 出处：不是纸上的字，跟着纸条走
                if let p = box.slip {
                    for (i, pg) in p.from.glyphs.enumerated() {
                        let key = 1 << 63 | UInt64(g.id) << 12 | UInt64(min(i, 4095)), slot = atlas.slot(pg, skin: nil, main: st.id == current), to = SIMD2(Float(p.at.x + pg.x), Float(p.at.y + pg.y))
                        if slot.rough { rough[st.id, default: []].append(to) }
                        var n = live[key].flatMap { $0.row == Float(row) ? $0 : nil } ?? Live(from: to, to: to, t0: t, dur: animated ? 0.38 : 0, a0: 0, a1: 0.62, slot: slot, ink: 0, row: Float(row), born: -1, seed: Float(i))
                        if simd_distance_squared(n.to, to) > 0.01 { n.from = n.pos(t); n.to = to; n.t0 = t; n.dur = animated ? 0.42 : 0 }
                        if flown[g.id] != nil, let f = flights[g.id] { n.from = to + f.off; n.t0 = f.t0; n.dur = 0.62; n.a0 = 0.62 }
                        n.slot = slot; n.mat = mat; n.a1 = 0.62; n.size = Float(pg.key.size); latest = max(latest, n.t0 + n.dur); next[key] = n
                    }
                }
            }
        }
        if !regenerating, blurred {
            // 字模表住满了，眼前有字没住上：清空，从眼前的字住起，再摆一遍。第二遍里字模表不会再清空，摆出来的一定都对
            ghosts = []; live = next
            atlas.wipe(); regenerating = true
            refresh(paper, tint: tint, animated: false)
            regenerating = false
            if blurred { gaveUp = (current, eye(current)[0]) }
            return
        }
        if animated, turning == nil {
            let far = board.scrolls.map { spans[$0.id] }
            for (key, old) in live where next[key] == nil {
                if Int(old.row) < far.count, let s = far[Int(old.row)], !s.contains(where: { $0.contains(CGFloat(old.to.y)) }) { continue }
                var g = old
                g.from = old.pos(t); g.to = g.from; g.t0 = t; g.dur = 0.34; g.a0 = 1; g.a1 = 0
                ghosts.append(g); latest = max(latest, t + g.dur)
            }
            if ghosts.count > 1500 { ghosts.removeFirst(ghosts.count - 1500) }
        }
        live = next
        if acting != nil { seenAt = SIMD3(repeating: -1e9); acting = nil }
        due = due.filter { live[$0]?.act ?? 0 < -1.5 }
        animEnd = max(animEnd, latest)
        fillInstances()
        if here == nil, !board.scrolls.isEmpty {
            // 眼前这一卷没写字，被收走了：退回上一卷
            current = board.scrolls[min(max(0, (was ?? 0) - 1), board.scrolls.count - 1)].id
            if was != nil, !isFar { read(current) }
        }
        refreshSlips()
        // 换了纸、换了字体、翻了页：留下还对得上的，别的重来
        let still = Dictionary(board.plates.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        for (key, v) in plates where still[key].map({ !v.same($0, look(of: $0)) }) ?? true { v.removeFromSuperview(); plates[key] = nil }
        placePlates()
        wake()
    }
    private var regenerating = false

    // MARK: 字模不够住的时候

    /// 凑合着住的字在哪里，一卷一份
    private var rough: [Int: [SIMD2<Float>]] = [:]
    /// 清空重来过了还是住不下（没见过）：在这附近别再试，免得一直重来
    private var gaveUp: (id: Int, at: CGFloat)?
    /// 读到哪里；正飞过去的，也算那边
    private func eye(_ id: Int) -> [CGFloat] {
        let flat = board.scroll(id)?.rolls == true, f = flight.flatMap { $0.id == id ? (flat ? $0.d1 : $0.o1) : nil }
        return [(flat ? down[id] : off[id]) ?? 0] + (f.map { [$0] } ?? [])
    }
    /// 这个字离眼前几屏，0 是就在眼前
    private func gap(_ p: SIMD2<Float>, _ flat: Bool, _ eyes: [CGFloat]) -> CGFloat {
        let one = flat ? Layout.height : bounds.width / baseK
        return eyes.map { e in let u = flat ? (CGFloat(p.y) - e) / one : -(CGFloat(p.x) + e) / one; return max(0, max(-u, u - 1)) }.min() ?? 9
    }
    /// 正在读的这一卷，眼前或者马上要滑到的地方，有字是凑合着住的
    private var blurred: Bool {
        guard !isFar, let r = rough[current], !r.isEmpty, let s = board.scroll(current) else { return false }
        let e = eye(current)
        if let g = gaveUp, g.id == current, abs(g.at - e[0]) < 200 { return false }
        return r.contains { gap($0, s.rolls, e) < 0.3 }
    }
    /// 刚清空，先给正在读的这一卷留格子：离眼前近的先住
    private func claim(_ paper: Paper) {
        guard let st = paper.streams.first(where: { $0.id == current }), let s = board.scroll(current) else { return }
        let e = eye(current), flat = s.rolls, r = flat ? reach(current) : nil, skin = Skin.find(st.universe.skin)
        var all: [(CGFloat, PlacedGlyph, Skin?)] = []
        for g in st.laid {
            guard let box = board.box(g.id) else { continue }
            if let r, !r.contains(where: { $0.overlaps(box.y...box.y + max(1, box.layout.height)) }) { continue }
            for p in box.layout.glyphs { all.append((gap(SIMD2(Float(box.x + p.x), Float(box.y + p.y)), flat, e), p, p.note || g.clip != nil || g.ink == .ai || g.ink == .twin ? nil : skin)) }
        }
        for (_, p, k) in all.sorted(by: { $0.0 < $1.0 }) { _ = atlas.slot(p, skin: k) }
    }

    /// 手指正拖着三家体的三角形
    var nimble = false
    func free(but keep: Set<String>) {
        guard let atlas else { return }
        atlas.free(but: keep)
        // 正在淡下去的旧字，格子要是腾给了别人，就不画了
        let n = ghosts.count; ghosts.removeAll { !atlas.holds($0.slot) }
        if ghosts.count != n { fillInstances() }
    }

    // MARK: 会动的材质
    // 写下题目、换一种材质、按住题目的时候，题目动；正文照自己的材质动一遍；快快划一次，停下来眼前这一屏从头再来一遍，慢慢划着读就静静的。动完就静下来，不会一直动

    /// 正文和材质各有开关，关了、系统里减弱了动态效果、省电、发热，都不动，见 Motion
    private var moves: Bool { Motion.shared.on(.matter) }
    private var flows: Bool { Motion.shared.on(.text) }
    /// 开关变了：关了的立刻静下来，正文重新开了就从头动一遍
    private var flowed = Motion.shared.on(.text)
    func motionChanged() {
        if !moves { still() }
        if !flows { hush() } else if !flowed { stirred = []; armed = true; seenAt = SIMD3(repeating: -1e9) }
        flowed = flows; watchTilt(window != nil); if !moves { lightGoal = Self.sun }; wake()
    }
    /// 下一次排字的时候，这一卷的题目从头做一遍
    var acting: Int?
    private var due: Set<UInt64> = []
    private var actEnd: Float = 0, actNext: Float = 0
    /// 手指按着题目：在哪一卷哪里，按得多实
    private var finger: (row: Float, at: SIMD2<Float>)?
    private var press: Float = 0, touched = SIMD3<Float>(0, 0, -9)
    /// 铜锈擦亮过的几处
    private var rubs: [(at: SIMD2<Float>, row: Float, force: Float)] = []
    /// 有几个题目上的字正在动，给测试看
    private(set) var moving = 0

    private func near(_ p: SIMD2<Float>, _ id: Int) -> Bool {
        guard let s = board.scroll(id) else { return false }
        return bounds.insetBy(dx: -40, dy: -40).contains(screen(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)), in: s))
    }
    /// 动过的小字。快快划一次，就都能再来一遍
    private var stirred: Set<UInt64> = []
    /// 小字动多久，和着色器里的 BODY 一样；一屏从第一行到末一行要多久，一行里从头到尾又多久
    private nonisolated static let body: Float = 2.4, spread: Float = 1.3, run: Float = 0.3
    /// 划得比这快才算快，一秒多少点；慢下来到多慢才开始动
    private static let brisk: Float = 800, calmed: Float = 160
    private var seenAt = SIMD3<Float>(repeating: -1e9), wasAt = SIMD3<Float>(repeating: -1e9), hurried = false
    /// 停下来以后要不要动：刚打开、换了材质、换了一卷都动；手指一划起来先不动，划得快了再说
    private var armed = true, armedOn = -1
    /// 这一划够快：静着的字都可以再动一遍，正动着的让它动完
    private func fresh() {
        let t = Float(now); armed = true; seenAt = SIMD3(repeating: -1e9)
        stirred = stirred.filter { live[$0].map { $0.act >= 0 && t < $0.act + Self.body } ?? false }
    }
    /// 眼前这一屏的小字从第一行起，照念的次序动。正滑着的时候不动，慢下来才看得见
    private func rouse(_ t: Float, _ dt: Float) {
        hurried = false
        guard flows, !isFar, opened(k) > 0.98, let s = here else { return }
        let o = origin(s), at = SIMD3(Float(o.x), Float(o.y - turned(s) * k), Float(live.count)), row = Float(s.index)
        let gone = hypot(at.x - wasAt.x, at.y - wasAt.y); wasAt = at
        if armedOn != s.id { armedOn = s.id; armed = true }
        guard armed, simd_distance(at, seenAt) > 6 else { return }
        if flight != nil || gone > 0.5 && gone / max(dt, 0.004) > Self.calmed { hurried = true; return }
        seenAt = at
        let box = bounds.insetBy(dx: -12, dy: -12)
        go(live.compactMap { key, l -> (key: UInt64, at: CGPoint)? in
            guard l.small, l.row == row, !stirred.contains(key) else { return nil }
            let p = screen(CGPoint(x: CGFloat(l.to.x), y: CGFloat(l.to.y)), in: s); return box.contains(p) ? (key: key, at: p) : nil
        }, s.form.flat, t)
    }
    /// 每个字晚多少：横排从上往下、从左往右，竖排从右往左、从上往下；头一个字马上动
    nonisolated static func delays(_ g: [CGPoint], _ flat: Bool, _ size: CGSize) -> [Float] {
        let d = g.map { p in Float(flat ? p.y / size.height : 1 - p.x / size.width) * spread + Float(flat ? p.x / size.width : p.y / size.height) * run }, first = d.min() ?? 0
        return d.map { $0 - first }
    }
    private func go(_ g: [(key: UInt64, at: CGPoint)], _ flat: Bool, _ t: Float) {
        guard !g.isEmpty else { return }
        for (q, d) in zip(g, Self.delays(g.map(\.at), flat, bounds.size)) { let at = max(t, 0.001) + d; stirred.insert(q.key); live[q.key]!.act = at; actEnd = max(actEnd, at + Self.body) }
        moving = live.values.filter { $0.act > -0.5 }.count
        fillInstances()
    }
    /// 两指点一下：手指底下这一段再动一遍；点的是题目，题目再来一遍
    @objc private func onTwo(_ g: UITapGestureRecognizer) {
        guard moves || flows, !isFar, let at = place(g.location(in: self)), !calm || at.scroll.id == current else { return }
        if Skin.find(at.scroll.universe.skin) != nil, title(at.point, in: at.scroll) != nil { return replay(at.point, in: at.scroll) }
        guard flows, let b = board.boxes.first(where: { $0.stream == at.scroll.id && $0.rect.insetBy(dx: -10, dy: -10).contains(at.point) }) else { return }
        let r = b.rect.insetBy(dx: -4, dy: -4), box = bounds.insetBy(dx: -12, dy: -12)
        go(live.compactMap { key, l -> (key: UInt64, at: CGPoint)? in
            let q = CGPoint(x: CGFloat(l.to.x), y: CGFloat(l.to.y)); guard l.small, Int(l.row) == at.scroll.index, r.contains(q) else { return nil }
            let p = screen(q, in: at.scroll); return box.contains(p) ? (key: key, at: p) : nil
        }, at.scroll.form.flat, Float(now)); wake()
    }
    /// 立刻静下来
    private func still() {
        for key in live.keys where live[key]!.act != -1 && !live[key]!.small { live[key]!.act = -1 }
        due = []; actNext = 0; press = 0; finger = nil; rubs = []; count()
    }
    private func hush() { for key in live.keys where live[key]!.act != -1 && live[key]!.small { live[key]!.act = -1 }; count() }
    private func count() { moving = live.values.filter { $0.act > -0.5 }.count; if moving == 0 { actEnd = 0 }; fillInstances() }
    /// 量好了的，一个接一个动起来
    private func start(_ t: Float) {
        guard !due.isEmpty else { return }
        guard moves else { return still() }
        let now = due.filter { live[$0].map { atlas.ready($0.slot) } ?? true }.sorted()
        guard !now.isEmpty else { return }
        due.subtract(now)
        let step = min(0.35, 1.8 / Float(now.count))
        for key in now where live[key] != nil {
            let at = max(t, 0.001, actNext)
            live[key]!.act = at; actNext = at + step; actEnd = max(actEnd, at + (live[key]!.skin?.lasts ?? 3))
        }
        moving = live.values.filter { $0.act > -0.5 }.count
        fillInstances()
    }
    /// 按住题目：这几个字从头再做一遍
    private func replay(_ p: CGPoint, in s: Board.Scroll) {
        guard moves, let b = title(p, in: s) else { return }
        let r = b.rect.insetBy(dx: -4, dy: -4)
        for (key, l) in live where Int(l.row) == s.index && l.skin != nil && r.contains(CGPoint(x: CGFloat(l.to.x), y: CGFloat(l.to.y))) { live[key]!.act = -2; due.insert(key) }
        fillInstances(); wake()
    }
    private func title(_ p: CGPoint, in s: Board.Scroll) -> Board.Box? { board.boxes.first { $0.stream == s.id && $0.ink == .title && $0.rect.insetBy(dx: -8, dy: -8).contains(p) } }

    private func touch(_ p: CGPoint?) {
        guard let p, moves, !isFar, let at = place(p), Skin.find(at.scroll.universe.skin) != nil, finger != nil || title(at.point, in: at.scroll) != nil else {
            if finger != nil { finger = nil; lightGoal = Self.sun; wake() }
            return
        }
        let q = SIMD2(Float(at.point.x), Float(at.point.y))
        finger = (Float(at.scroll.index), q)
        // 灯跟着手指走，底和字都亮一亮
        let c = SIMD2(Float(p.x / max(1, bounds.width) - 0.5), Float(p.y / max(1, bounds.height) - 0.5))
        lightGoal = simd_normalize(Self.sun * 0.6 + c * 1.6)
        if Skin.find(at.scroll.universe.skin)?.craft == 19, rubs.last.map({ simd_distance($0.at, q) > 9 || $0.row != finger!.row }) ?? true {
            rubs.append((q, finger!.row, 1)); if rubs.count > 8 { rubs.removeFirst() }
        }
        wake()
    }
    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent?) { super.touchesBegan(ts, with: e); if let t = ts.first { beganAt = (t.timestamp, t.location(in: self)) }; if ts.count == 1, let t = ts.first, Reach.under(t.location(in: nil)) == nil { touch(t.location(in: self)) } }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent?) { super.touchesMoved(ts, with: e); if finger != nil, let t = ts.first { touch(t.location(in: self)) } }
    override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent?) { super.touchesCancelled(ts, with: e); touch(nil) }

    /// 这一刻还在动吗；顺便把手指的劲道往前推一步
    private func stir(_ t: Float, _ dt: Float) -> Bool {
        start(t); rouse(t, dt)
        let goal: Float = finger == nil ? 0 : 1
        press += (goal - press) * (1 - exp(-dt * (goal > press ? 4 : 1 / 0.55)))
        if goal == 0, press < 0.01 { press = 0 }
        for i in rubs.indices where finger == nil { rubs[i].force -= dt / 6 }         // 擦亮的地方，过几秒又锈回去
        rubs.removeAll { $0.force <= 0 }
        return t < actEnd || press > 0 || !rubs.isEmpty || hurried
    }

    #if DEBUG
    /// 截图用：动到这一刻就停住
    private static let moment: Float? = { let a = ProcessInfo.processInfo.arguments; return a.firstIndex(of: "-moment").flatMap { $0 + 1 < a.count ? Float(a[$0 + 1]) : nil } }()
    #else
    private static let moment: Float? = nil
    #endif

    /// 连着的书很长：只摆眼前和上下几屏的字，走近边上了再摆
    private var spans: [Int: [ClosedRange<CGFloat>]] = [:]
    private func reach(_ id: Int) -> [ClosedRange<CGFloat>] {
        let h = Layout.height, d = down[id] ?? 0
        func round(_ y: CGFloat) -> ClosedRange<CGFloat> { y - h * 2.2...y + h * 3.2 }
        var out = [round(d)]
        if let f = flight, f.id == id { out.append(round(f.d1)) }
        if let s = board.scroll(id) { let b = base(s); if !out[0].contains(b) { out.append(b - 1...b + h) } }           // 看全部时露出来的是这一页的头
        return out
    }
    /// 眼前的字都摆上了没有
    private var ready: Bool {
        guard !isFar, let s = here, s.rolls, let r = spans[s.id] else { return true }
        let h = Layout.height, d = down[s.id] ?? 0, a = max(0, d - h * 0.7), b = min(s.height, d + h * 1.7)
        return a >= b || r.contains { $0.contains(a) && $0.contains(b) }
    }

    /// 正在写的夹注先摊开
    func unfold(_ seg: Int?) { board.open = seg }

    /// 下一页的一段先排好、字模先备好。回答排了多高
    func warm(_ st: Stream, _ i: Int) {
        guard atlas != nil else { return }
        let l = board.warm(st, i), g = st.segs[i], skin = Skin.find(st.universe.skin)
        for p in l.glyphs { _ = atlas.slot(p, skin: p.note || g.ink == .ai || g.ink == .twin ? nil : skin) }          // 住不下也不要紧，滑到跟前会重新安排
    }
    func cool() { board.cool() }

    /// 上面接了一页或者收走一页：镜头跟着挪，眼前一动不动
    func shift(_ id: Int, by y: CGFloat) {
        guard abs(y) > 0.001 else { return }
        down[id, default: 0] += y
        if flight?.id == id { flight!.d0 += y; flight!.d1 += y }
        if caretAt?.id == id { caretAt!.point.y += y }
    }
    /// 第 n 页从多低的地方开始
    func start(_ id: Int, _ n: Int) -> CGFloat? { board.scroll(id)?.starts.first { $0.page == n }?.y }

    #if DEBUG
    /// 真正交给显卡去画的那些字，用的是哪个格子。给测试核对画出来的是不是该画的字
    private var drawn: [Atlas.Slot] = []
    private(set) var mixedMost = 0
    var mixed: Int { let n = drawn.reduce(0) { $0 + (atlas.holds($1) ? 0 : 1) }; mixedMost = max(mixedMost, n); return n }
    var crowd: String { "\(mixed),\(mixedMost),\(drawn.count),\(atlas?.count ?? 0),\(atlas?.generation ?? 0),\(soft)" }
    /// 屏幕上有几个字是糊的、没画的
    private var soft: Int { guard !isFar, let s = board.scroll(current) else { return 0 }; return (rough[current] ?? []).filter { gap($0, s.rolls, eye(current)) <= 0 }.count }
    #endif
    private func fillInstances() {
        var a: [Inst] = []
        a.reserveCapacity(live.count + ghosts.count)
        #if DEBUG
        drawn = []
        #endif
        func put(_ l: Live, top: Bool = false) {
            guard !l.slot.void else { return }
            #if DEBUG
            drawn.append(l.slot)
            #endif
            a.append(Inst(from: l.from, to: l.to, uv: SIMD2(l.slot.u, l.slot.v), page: l.slot.page, cell: l.slot.cell, span: l.slot.span, ink: l.ink,
                          t0: l.t0, dur: l.dur, a0: l.a0, a1: l.a1, row: l.row, born: l.born, seed: l.seed, dry: l.dry, relief: l.slot.relief, gem: l.slot.gem, act: l.act, layer: top ? 1 : 0, size: l.size, pad: l.mat))
        }
        let rows = Float(board.scrolls.count)
        ghosts.forEach { if $0.row < rows { put($0) } }
        live.values.forEach { put($0) }
        live.values.forEach { if $0.skin?.spills == true { put($0, top: true) } }
        // 纸条照字现在在哪里来铺：有哪几张、多大
        let rows2 = Dictionary(uniqueKeysWithValues: board.scrolls.map { ($0.id, $0) })
        let list = board.boxes.compactMap { b -> Strip? in
            guard let p = b.slip, let s = rows2[b.stream] else { return nil }
            let m = Multiverse.material(Self.material(of: p.clip, s.universe.shape)), r = p.rect, f = { (v: CGFloat) in Float(v) }, end = p.from.carets.last ?? .zero
            let line = p.from.flat ? SIMD4(f(p.at.x), f(p.at.y + 21), f(p.at.x + max(end.x, p.from.width)), 0) : SIMD4(f(p.at.x - p.from.pitch + 2), f(p.at.y), f(p.at.y + p.from.height), 1)
            return Strip(rect: SIMD4(f(r.minX), f(r.minY), f(r.width), f(r.height)), line: line, from: flights[b.seg].map { SIMD4($0.off.x, $0.off.y, $0.t0, 0.62) } ?? .zero, row: Float(s.index), mat: Float(slice(m.id)), seed: Float(b.seg % 997), look: m.ground?.look.w ?? 0)
        }
        stripCount = list.count; strips = list.isEmpty ? nil : device?.makeBuffer(bytes: list, length: list.count * MemoryLayout<Strip>.stride)
        instanceCount = a.count
        instances = a.isEmpty ? nil : device?.makeBuffer(bytes: a, length: a.count * MemoryLayout<Inst>.stride)
    }

    /// 全静了：把动画收干净，时钟归零
    private func settle() {
        ghosts = []; flights = [:]
        for key in live.keys {
            live[key]!.from = live[key]!.to
            live[key]!.t0 = 0; live[key]!.dur = 0; live[key]!.a0 = live[key]!.a1; live[key]!.born = -1
            if live[key]!.act > -1.5 { live[key]!.act = -1 }
        }
        atlas?.settled(); epoch = CACurrentMediaTime(); last = 0; animEnd = 0; wetEnd = 0; actEnd = 0; actNext = 0; moving = 0
        fillInstances()
    }

    // MARK: 屏幕和卷子之间

    /// 展开了几分：看全部时是 0，读的时候是 1
    private func opened(_ k: CGFloat) -> CGFloat {
        let t = min(1, max(0, (k - farK) / (baseK - farK)))
        return t * t * (3 - 2 * t)
    }

    /// 这一卷的卷首（右上角）在屏幕哪里
    func origin(_ s: Board.Scroll) -> CGPoint {
        // 白页不左右走，只在宽屏上居中
        let x = s.rolls ? -inset : off[s.id] ?? 0
        return CGPoint(x: bounds.width + x * k * opened(k), y: camY + CGFloat(s.index) * Board.step * k)
    }
    private var inset: CGFloat { max(0, bounds.width / baseK - Layout.pageWidth) / 2 }
    private func turned(_ s: Board.Scroll) -> CGFloat { let b = base(s); return b + ((down[s.id] ?? 0) - b) * opened(k) }
    /// 看全部时从哪里露出来：连着的书是眼前这一页的开头
    private func base(_ s: Board.Scroll) -> CGFloat { s.starts.count > 1 ? s.sheet(at: (down[s.id] ?? 0) + Layout.height * 0.4)?.y ?? 0 : 0 }
    func screen(_ p: CGPoint, in s: Board.Scroll) -> CGPoint {
        let o = origin(s), q = CGPoint(x: o.x + p.x * k, y: o.y + (p.y - turned(s)) * k)
        guard s.novel != nil else { return q }
        return bent(p, s, bend(s), o).map { $0.p } ?? CGPoint(x: -9e3, y: -9e3)
    }
    /// 这一卷现在弯成什么样。看全部时渐渐摊平；关了材质的动效，简册平铺，折子不立起来，册页过半就换
    func bend(_ s: Board.Scroll) -> Bend {
        guard let n = s.novel else { return Bend() }
        let e = opened(k), wide = s.rolls ? 402 + inset * 2 : bounds.width / k, o = off[s.id] ?? 0, d = down[s.id] ?? 0, on = Motion.shared.on(.matter)
        switch n {
        case .slips:
            guard on, e > 0.01 else { return Bend(wide: wide) }
            return s.rolls ? .curl(near: d > 2, far: d < deep(s) - 2, across: true, wide: wide, open: e) : .curl(near: o > 2, far: o < most(s, k) - 2, across: false, wide: wide, open: e)
        case .folds:
            let u = s.rolls ? d / max(1, s.rule?.tall ?? 1) : Folds.at(o, wide), f = u - u.rounded(.down)
            return s.rolls ? .fold(at: u, part: f, size: s.rule?.tall ?? 1, across: true, wide: wide, open: on ? e : 0) : .fold(at: (o + wide / 2) / Bend.leaf, part: f, size: Bend.leaf, across: false, wide: wide, open: on ? e : 0)
        case .album: let u = min(CGFloat(s.count - 1), max(0, d / 874)); return .flip(on ? u : u.rounded(), wide: wide)
        default: return Bend(wide: wide)
        }
    }
    /// 花笺上印的两幅淡画，拼在一张图里。用到花笺才装进显存
    private var prints: (id: String, texture: MTLTexture?)?
    /// 册页头一开的画：书有封面就用封面。换了书才重取
    private func portray() {
        guard let device, let queue else { return }
        if let m = board.scrolls.lazy.map({ Multiverse.material($0.universe.material) }).first(where: { $0.sheets != nil }), let g = m.sheets, prints?.id != m.id {
            prints = (m.id, nil)
            DispatchQueue.global(qos: .userInitiated).async { let t = Photos.prints(g.motifs, device, queue); DispatchQueue.main.async { [weak self] in self?.prints = (m.id, t); self?.wake() } }
        }
        guard let s = here, s.art else { return }
        let u = s.cover ?? Library.folder.appending(path: "album-paper/red.jpg")
        guard art?.key != u else { return }
        art = (u, nil)
        DispatchQueue.global(qos: .userInitiated).async { let t = Photos.colour(u, 1400, device, queue); DispatchQueue.main.async { [weak self] in if self?.art?.key == u { self?.art = (u, t); self?.wake() } } }
    }
    /// 纸面从屏幕哪里量起
    private func corner(_ s: Board.Scroll, _ o: CGPoint) -> CGPoint { CGPoint(x: s.rolls ? o.x - 402 * k : 0, y: o.y) }
    private func bent(_ p: CGPoint, _ s: Board.Scroll, _ b: Bend, _ o: CGPoint, leaf: Int? = nil) -> (p: CGPoint, seen: Bool)? {
        let c = corner(s, o); var q = CGPoint(x: (o.x + p.x * k - c.x) / k, y: p.y - turned(s)), l = 0
        if s.novel == .album { l = leaf ?? half(p); q.y = p.y - CGFloat(l / 2) * 874 }
        let r = b.out(q, leaf: l); return r.seen ? (CGPoint(x: c.x + r.p.x * k, y: c.y + r.p.y * k), true) : nil
    }
    /// 册页：这一点印在第几个半开上
    private func half(_ p: CGPoint) -> Int { let n = Int((p.y / 874).rounded(.down)); return n * 2 + (p.y - CGFloat(n) * 874 > Flip.seam ? 1 : 0) }
    func screen(_ r: CGRect, in s: Board.Scroll) -> CGRect {
        if s.novel != nil {
            let b = bend(s), o = origin(s)
            if b.kind != .flat {
                // 弯着的：四个角和中间都换过去，圈住它们。空的那一头在背面，就只圈看得见的
                let l = s.novel == .album ? half(CGPoint(x: r.midX, y: r.midY)) : nil
                let q = [r.minX, r.midX, r.maxX].flatMap { x in [r.minY, r.midY, r.maxY].map { CGPoint(x: x, y: $0) } }.compactMap { bent($0, s, b, o, leaf: l)?.p }
                guard let f = q.first else { return CGRect(x: -9e3, y: -9e3, width: 1, height: 1) }
                return q.dropFirst().reduce(CGRect(origin: f, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
            }
        }
        return CGRect(origin: screen(r.origin, in: s), size: CGSize(width: r.width * k, height: r.height * k))
    }
    /// 屏幕上这一点落在哪一卷的哪里；落在两卷之间就算近的那一卷
    func place(_ p: CGPoint) -> (scroll: Board.Scroll, point: CGPoint)? {
        guard let s = board.scrolls.min(by: { abs(origin($0).y + Layout.height * k / 2 - p.y) < abs(origin($1).y + Layout.height * k / 2 - p.y) }) else { return nil }
        let o = origin(s)
        if s.novel != nil {
            let c = corner(s, o), q = bend(s).back(CGPoint(x: (p.x - c.x) / k, y: (p.y - c.y) / k)), x = q.p.x + (c.x - o.x) / k
            return (s, CGPoint(x: x, y: s.novel == .album ? q.p.y + CGFloat(q.leaf / 2) * 874 : q.p.y + turned(s)))
        }
        return (s, CGPoint(x: (p.x - o.x) / k, y: (p.y - o.y) / k + turned(s)))
    }

    var here: Board.Scroll? { board.scroll(current) }
    private func most(_ s: Board.Scroll, _ k: CGFloat) -> CGFloat {
        if s.rolls { return 0 }
        // 简册滑到末一枚靠着左边；经折装停在末一折正中
        if s.novel == .folds { return Folds.off(CGFloat(s.count - 1), bounds.width / k) }
        return max(0, s.length + (s.novel == .slips ? 13 : 30) - bounds.width / k)
    }
    /// 停在哪里：经折装停整折
    private func rest(_ s: Board.Scroll, _ o: CGFloat) -> CGFloat { guard s.novel == .folds, !s.rolls else { return o }; let w = bounds.width / baseK; return min(most(s, baseK), max(0, Folds.off(Folds.at(o, w).rounded(), w))) }
    private func deep(_ s: Board.Scroll) -> CGFloat { max(0, s.height - Layout.height) }
    private func top(_ s: Board.Scroll, _ k: CGFloat) -> CGFloat { -CGFloat(s.index) * Board.step * k }

    private func fly(k nk: CGFloat, y: CGFloat, id: Int, off o: CGFloat, down d: CGFloat? = nil, dur: Float = 0.5, animated: Bool = true) {
        inertia = .zero
        let animated = animated && Motion.shared.going
        let d1 = board.scroll(id)?.row(d ?? (flight?.id == id ? flight!.d1 : down[id] ?? 0)) ?? 0
        if animated {
            flight = Flight(k0: k, k1: nk, y0: camY, y1: y, id: id, o0: off[id] ?? 0, o1: o, d0: down[id] ?? 0, d1: d1, t0: now, dur: dur)
        } else { k = nk; camY = y; off[id] = o; down[id] = d1; flight = nil }
        wake()
    }

    /// 走到一卷跟前，展开到离卷首 at 的地方；不说就是上次停下的地方
    func read(_ id: Int, at o: CGFloat? = nil, animated: Bool = true) {
        guard let s = board.scroll(id) else { return }
        current = id
        fly(k: baseK, y: top(s, baseK), id: id, off: rest(s, min(most(s, baseK), max(0, o ?? off[id] ?? 0))), down: min(deep(s), max(0, down[id] ?? 0)),
            dur: isFar ? 0.62 : 0.46, animated: animated)
    }

    /// 翻过一页以后停在哪里；end：往回翻的，停在上一页的末尾
    func land(_ id: Int, x: CGFloat, y: CGFloat, end: Bool) {
        guard let s = board.scroll(id) else { return }
        inertia = .zero; flight = nil
        off[id] = rest(s, min(most(s, baseK), max(0, end ? .infinity : x))); down[id] = s.row(min(deep(s), max(0, end ? .infinity : y)))
        read(id, animated: false)
    }

    func land(down y: CGFloat, _ id: Int) { down[id] = board.scroll(id)?.row(y) ?? y; if flight?.id == id { flight = nil }; inertia = .zero }
    func restore(_ x: [Int: CGFloat], _ y: [Int: CGFloat]) { off = x; down = y }

    /// 看全部：一卷卷摞着
    func showAll() {
        guard let s = here else { return }
        fly(k: farK, y: shelf(bounds.midY - (CGFloat(s.index) * Board.step + Layout.height / 2) * farK, farK), id: s.id, off: off[s.id] ?? 0, dur: 0.62)
    }
    private func shelf(_ y: CGFloat, _ k: CGFloat) -> CGFloat {
        let all = CGFloat(board.scrolls.count) * Board.step * k
        return min(headroom, max(min(headroom, bounds.height - 110 - all), y))
    }

    /// 眼前读到哪里：白页是左上角那一行，竖排是最右那一栏。还在开头就是空的
    var corner: CGPoint? {
        guard let s = here, (off[s.id] ?? 0) > 1 || (down[s.id] ?? 0) > 1 else { return nil }
        let o = off[s.id] ?? 0, d = down[s.id] ?? 0
        if let v = s.lanes {
            // 简册取离右边 44 点那一枚的最上面；经折装取正中那一折的头一行；册页取上半开的头一行
            let n = v.form == .slips ? v.row(CGPoint(x: -o - 44, y: 0)) : v.form == .folds ? Int(((o + bounds.width / baseK / 2) / Bend.leaf).rounded(.down)) * v.leaf : Int((d / 874).rounded()) * v.leaf * 2
            return CGPoint(x: v.x(n) - v.pitch / 2, y: v.y(n) + 4)
        }
        if let r = s.rule, r.paged { return CGPoint(x: r.left - 402, y: (r.form == .album ? (d / 874).rounded() * 874 : d) + r.first(titled: false) + r.pitch / 2) }
        return s.form.flat ? CGPoint(x: s.rule?.left ?? 24, y: (down[s.id] ?? 0) + (s.rule.map { $0.framed ? Ruled.top + $0.pitch * 0.5 : 84 } ?? 84)) : CGPoint(x: -(off[s.id] ?? 0) - 40, y: 100)
    }
    /// 换了排法，还停在这个字上
    func stay(at p: CGPoint?, in id: Int) {
        guard let s = board.scroll(id) else { return }
        if let p, let v = s.lanes {
            let n = v.row(p)
            return land(id, x: v.form == .slips ? max(0, -v.x(n) - 11.8) : v.form == .folds ? Folds.off(CGFloat(n / v.leaf), bounds.width / baseK) : 0, y: v.form == .album ? CGFloat(n / v.leaf / 2) * 874 : 0, end: false)
        }
        if let p, let r = s.rule, r.paged { return land(id, x: 0, y: ((p.y - (r.form == .album ? 0 : 88)) / r.tall).rounded(.down) * r.tall, end: false) }
        land(id, x: p.map { s.form.flat ? 0 : max(0, -$0.x - 40) } ?? 0, y: p.map { s.form.flat ? max(0, $0.y - (s.rule?.framed == true ? Ruled.top : 70)) : 0 } ?? 0, end: false)
    }

    // MARK: 光标

    func showCaret(_ id: Int, _ p: CGPoint, size: CGFloat, flat: Bool, color: UIColor) {
        caretAt = (id, p, size, flat)
        caret.isHidden = false
        caret.backgroundColor = color
        caret.layer.removeAllAnimations()
        let b = CABasicAnimation(keyPath: "opacity")
        b.fromValue = 1; b.toValue = 0.1; b.duration = 0.55; b.autoreverses = true; b.repeatCount = .infinity
        b.beginTime = CACurrentMediaTime() + 0.5
        caret.layer.add(b, forKey: "blink")
        placeCaret()
    }
    func hideCaret() { caretAt = nil; caret.isHidden = true }

    private func placeCaret() {
        guard let c = caretAt, let s = board.scroll(c.id) else { return }
        let p = screen(c.point, in: s)
        caret.frame = c.flat ? CGRect(x: p.x - 0.5, y: p.y - c.size * k * 0.6, width: 2, height: c.size * k * 1.2)
                             : CGRect(x: p.x - c.size * k / 2, y: p.y - 0.5, width: c.size * k, height: 2)
    }

    private func placeMarks() {
        guard !marks.isEmpty || scratch.path != nil else { return }
        let p = UIBezierPath()
        for m in marks where !isFar {
            guard let s = board.scroll(m.stream) else { continue }
            for r in m.lines {
                let q = screen(r, in: s)
                guard q.intersects(bounds), s.rule?.framed != true || q.maxY > origin(s).y + (Ruled.top + 4) * k && q.maxY < origin(s).y + (foot(s) + 1) * k else { continue }
                if m.flat { p.move(to: CGPoint(x: q.minX + 1, y: q.maxY - 3 * k)); p.addLine(to: CGPoint(x: q.maxX - 1, y: q.maxY - 3 * k)) }
                else { p.move(to: CGPoint(x: q.maxX - 2.5 * k, y: q.minY + 1)); p.addLine(to: CGPoint(x: q.maxX - 2.5 * k, y: q.maxY - 1)) }
            }
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        scratch.path = p.isEmpty ? nil : p.cgPath
        scratch.lineWidth = 1.3
        scratch.strokeColor = Kit.sign(marks.first?.dark == true ? UIColor(red: 0.86, green: 0.36, blue: 0.27, alpha: 0.95) : UIColor(red: 0.70, green: 0.20, blue: 0.14, alpha: 0.9)).cgColor
        CATransaction.commit()
    }

    // 文章还空着的地方：题目，和末尾接着写的地方。淡淡两个字，不是纸上的字
    private var blanks: [UILabel] = []
    // MARK: 页码

    /// 印在纸的最下面：小、淡，用书里的字，墨色跟着字的材质走。白页是数字，经折和线装是汉字，手卷本来没有页，更淡
    private let folio = UILabel()
    private var printed: (text: String, look: String)?
    /// 页码离底多高。玻璃主题里工具栏在的时候让到它上面，工具栏收起来就落到页脚
    private var foot: CGFloat {
        guard Kit.look?.glass == true else { return bounds.height - max(0, safeAreaInsets.bottom * 0.74 - 10) - 20 }
        return bounds.height - (sunk ? 48 : max(window?.safeAreaInsets.bottom ?? 34, 28) + 66)          // 不看自己的安全区：那里面算进了工具栏
    }
    private var sunk = false
    func sink(_ on: Bool) {
        guard sunk != on else { return }
        sunk = on; wake()
        let hid = folio.isHidden || printed == nil
        if !hid { UIView.animate(withDuration: Motion.fade(0.7), delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) { self.folio.frame.origin.y = self.foot } }
        imprint(said)
    }
    /// 玻璃主题里字怎样淡掉：0 是一直铺到屏幕最底下，从工具栏底下过；1 是工具栏收了，到页码上面淡掉。写着字的时候照旧
    private var dip: CGFloat = 0
    private var veil: Float { pinned ? -1.7 : -2 - Float(dip) }
    var pinned = false { didSet { if pinned != oldValue { wake() } } }
    private var said: String?
    func imprint(_ text: String?) {
        said = text
        // 玻璃主题的横排，工具栏在的时候字一直铺到底，页码先不印，收起来了再印在页脚
        let t = Kit.look?.glass == true && !sunk && here?.form.flat == true ? nil : text
        guard let s = here, let t else {
            if folio.superview != nil, folio.alpha > 0, !folio.isHidden { UIView.animate(withDuration: Motion.fade(0.2)) { self.folio.alpha = 0 } completion: { _ in if self.folio.alpha == 0 { self.folio.isHidden = true } } }
            printed = nil; return
        }
        let u = s.universe, look = "\(u.clear)\(u.face)\(u.plainFace ?? "")\(u.material)\(u.skin ?? "")\(u.at.name)\(s.form.rawValue)\(u.latin ?? "")\(bounds.size)\(calm)"
        guard printed?.text != t || printed?.look != look else { return }
        let first = printed == nil || printed?.look != look; printed = (t, look)
        if folio.superview == nil { folio.isUserInteractionEnabled = false; folio.textAlignment = .center; folio.isAccessibilityElement = true; folio.accessibilityIdentifier = "页码"; folio.accessibilityTraits = .staticText; insertSubview(folio, at: 0) }
        let m = Multiverse.material(u.material), k = Skin.find(u.skin), chalk = m.pure && m.dark && k.map { [3, 20, 22].contains($0.craft) } == true
        let c = Maker.deep(chalk ? m.text : k?.text ?? m.text, on: m.base, 7, depth: m.depth), han = !s.form.flat   // 横排的书印数字，竖排的印汉字
        var f = Multiverse.body(u); f.spot = u.at
        let size: CGFloat = han ? 13 : 12.5, latin = Latin.find(u.latin ?? Latin.pairs[f.id]).flatMap { l in UIFont(name: Latin.find(l.body)?.ps ?? l.ps, size: size * CGFloat(l.k)) }
        let words = han ? Int(t).map(Folio.chinese) ?? t : t, ink = u.clear ? (m.dark ? UIColor(white: 1, alpha: 0.75) : .secondaryLabel) : UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 0.62)
        // 总在纸的最下面，印章和横条中间，平时和沉浸一个位置：沉浸里印章也占着上面那一行，三位数的页码才不会碰到它
        let text = NSAttributedString(string: words, attributes: [.font: han ? f.font(size) : latin ?? f.font(size), .foregroundColor: ink, .kern: han ? 3 : 0.6])
        folio.frame = CGRect(x: bounds.midX - 80, y: foot, width: 160, height: 20)
        folio.accessibilityLabel = "第 \(t) 页"
        if first || folio.isHidden { folio.attributedText = text; folio.isHidden = false; UIView.animate(withDuration: Motion.fade(0.25)) { self.folio.alpha = 1 } }
        else { folio.alpha = 1; UIView.transition(with: folio, duration: Motion.fade(0.3), options: [.transitionCrossDissolve, .beginFromCurrentState]) { self.folio.attributedText = text } }
    }

    private func placeEmpty() {
        var want: [(String, CGRect, CGFloat, Bool, UIColor, Int)] = []
        for s in board.scrolls where !isFar && (s.index == here?.index) {
            guard let t = board.boxes.first(where: { $0.stream == s.id }), t.ink == .title, board.essays.contains(s.id) else { continue }
            let m = Multiverse.material(s.universe.material), c = UIColor(red: CGFloat(m.mine.x), green: CGFloat(m.mine.y), blue: CGFloat(m.mine.z), alpha: 0.32)
            if t.count == 0 { want.append(("题目", t.rect, t.layout.size, s.form.flat, c, 0)) }
            if let l = board.boxes.last(where: { $0.stream == s.id }), let p = l.slip {
                let r = p.rect; want.append(("接着写", s.form.flat ? CGRect(x: t.rect.minX, y: r.maxY + 16, width: r.width, height: 40) : CGRect(x: r.minX - 52, y: l.y, width: 40, height: 240), 24, s.form.flat, c, 1))
            }
        }
        while blanks.count < want.count { let l = UILabel(); l.isUserInteractionEnabled = false; addSubview(l); blanks.append(l) }
        for (i, l) in blanks.enumerated() {
            guard i < want.count else { l.isHidden = true; continue }
            let (t, r, size, flat, c, _) = want[i], s = flat ? t : t.map(String.init).joined(separator: "\n")
            l.isHidden = false; l.numberOfLines = 0; l.textAlignment = flat ? .left : .center; l.textColor = c
            if l.text != s || abs(l.font.pointSize - size * k) > 0.5 { l.font = UIFont(name: Face.kai, size: size * k); l.text = s }
            guard let h = here else { continue }
            let q = screen(r, in: h), z = l.sizeThatFits(CGSize(width: 400, height: 900))
            l.frame = flat ? CGRect(x: q.minX, y: q.midY - z.height / 2, width: z.width, height: z.height) : CGRect(x: q.midX - z.width / 2, y: q.minY, width: z.width, height: z.height)
        }
    }

    /// 底下盖着写批注的纸条和键盘，把说的那一句让出来
    func expose(_ rects: [CGRect], in id: Int, under cover: CGFloat) {
        guard let s = board.scroll(id), let first = rects.first else { return }
        let r = rects.dropFirst().reduce(first) { $0.union($1) }, low = bounds.height - max(keyboard, safeAreaInsets.bottom) - cover - 16
        if s.form == .album {
            // 说的那一句在下半开，整开抬上去
            let n = half(CGPoint(x: r.midX, y: r.midY)), y = r.minY - CGFloat(n / 2) * 874, lift = n % 2 == 1 && (r.maxY - CGFloat(n / 2) * 874) * baseK > low ? 357 * baseK : max(0, min(y * baseK - 40, (r.maxY - CGFloat(n / 2) * 874) * baseK - low))
            return fly(k: baseK, y: top(s, baseK) - lift, id: id, off: 0, down: CGFloat(n / 2) * 874, dur: 0.36)
        }
        if s.form.flat {
            let d = flight?.id == id ? flight!.d1 : down[id] ?? 0
            guard (r.minY - d) * baseK < 50 || (r.maxY - d) * baseK > low else { return }
            fly(k: baseK, y: top(s, baseK), id: id, off: 0, down: max(0, min(r.minY - 60 / baseK, max(d, r.maxY - low / baseK))), dur: 0.36)
            return
        }
        let o = flight?.id == id ? flight!.o1 : off[id] ?? 0, right = bounds.width + (o + r.maxX) * baseK, left = bounds.width + (o + r.minX) * baseK
        // 一句跨了几栏，先保住开头那一栏
        let want = right > bounds.width - 4 || left < 20 && right < bounds.width * 0.6 ? max(0, -r.maxX - 24) : o
        let ty = top(s, baseK) - max(0, min(r.minY * baseK - 40, r.maxY * baseK - low))
        guard abs(want - o) > 0.5 || abs((flight?.y1 ?? camY) - ty) > 0.5 else { return }
        fly(k: baseK, y: ty, id: id, off: want, dur: 0.36)
    }

    /// 光标快走出屏幕，或者被键盘挡住时，才动镜头
    func revealCaret() {
        guard let c = caretAt, let s = board.scroll(c.id) else { return }
        let nk = baseK, o = flight?.id == c.id ? flight!.o1 : off[c.id] ?? 0
        if s.novel == .album {
            // 册页写在下半开时，整开往上抬，下半开顶到上半开的位置
            let n = half(c.point), want = CGFloat(n / 2) * 874, ty = top(s, nk) - (n % 2 == 1 && keyboard > 0 ? 357 * nk : 0)
            guard abs(want - (flight?.id == c.id ? flight!.d1 : down[c.id] ?? 0)) > 0.5 || abs((flight?.y1 ?? camY) - ty) > 0.5 || abs((flight?.k1 ?? k) - nk) > 0.001 else { return }
            current = c.id
            return fly(k: nk, y: ty, id: c.id, off: 0, down: want, dur: 0.36)
        }
        if c.flat {
            // 白页：上下翻到键盘上面、屏幕中间偏上
            let d = flight?.id == c.id ? flight!.d1 : down[c.id] ?? 0, y = (c.point.y - d) * nk, low = bounds.height - keyboard - 110
            var want = y > low ? c.point.y - (low - 60) / nk : y < 70 ? max(0, c.point.y - 150 / nk) : d
            if let r = s.rule, r.framed {
                // 光标那一行要整个在框里，下面再留一行
                let line = ((c.point.y - Ruled.top) / r.pitch).rounded(.down) * r.pitch, foot = r.low(max(0, keyboard - safeAreaInsets.bottom) / nk) - Ruled.top
                want = line - d < -0.5 ? max(0, line - r.pitch) : line - d > foot - r.pitch * 1.5 ? line - foot + r.pitch * 2 : d
                want = r.row(want)
            }
            guard abs(want - d) > 0.5 || abs((flight?.y1 ?? camY) - top(s, nk)) > 0.5 || abs((flight?.k1 ?? k) - nk) > 0.001 else { return }
            current = c.id
            fly(k: nk, y: top(s, nk), id: c.id, off: o, down: want, dur: 0.36)
            return
        }
        let x = bounds.width + (o + c.point.x) * nk, y = (c.point.y + c.size) * nk
        var want = o
        if x < 58 { want += (118 - x) / nk } else if x > bounds.width - 30 { want -= (x - bounds.width + 30) / nk }
        let lift = keyboard > 0 ? max(0, y - (bounds.height - keyboard - 6)) : 0
        let ty = top(s, nk) - lift
        want = rest(s, max(0, want))
        guard abs(want - o) > 0.5 || abs((flight?.y1 ?? camY) - ty) > 0.5 || abs((flight?.k1 ?? k) - nk) > 0.001 else { return }
        current = c.id
        fly(k: nk, y: ty, id: c.id, off: want, dur: 0.36)
    }

    /// 这几块字现在看得见吗
    func sees(_ rects: [CGRect], in id: Int) -> Bool { board.scroll(id).map { s in rects.contains { bounds.insetBy(dx: 10, dy: 60).intersects(screen($0, in: s)) } } ?? false }

    /// 让这几块字出现在眼前；本来就看得见就不动
    func show(_ rects: [CGRect], in id: Int) {
        guard let s = board.scroll(id), let first = rects.first else { return }
        let r = rects.dropFirst().reduce(first) { $0.union($1) }
        if s.form == .album {
            let want = CGFloat(half(CGPoint(x: r.midX, y: r.midY)) / 2) * 874, d = flight?.id == id ? flight!.d1 : down[id] ?? 0
            guard abs(want - d) > 1 || isFar else { return }
            current = id
            return fly(k: baseK, y: top(s, baseK), id: id, off: 0, down: want, dur: 0.42)
        }
        if s.form.flat {
            let d = flight?.id == id ? flight!.d1 : down[id] ?? 0, y = (r.minY - d) * baseK
            guard y < 60 || y + min(r.height * baseK, 160) > bounds.height - 130 || isFar else { return }
            current = id
            fly(k: baseK, y: top(s, baseK), id: id, off: 0, down: max(0, r.minY - 200), dur: 0.42)
            return
        }
        let o = flight?.id == id ? flight!.o1 : off[id] ?? 0
        let right = bounds.width + (o + r.maxX) * baseK, left = right - min(r.width * baseK, bounds.width * 0.5)
        guard left < 40 || right > bounds.width - 4 || isFar else { return }
        current = id
        fly(k: baseK, y: top(s, baseK), id: id, off: rest(s, max(0, -r.maxX - (r.width < 200 ? 104 : 24))), dur: 0.42)      // 右边留两行上文
    }

    /// 键盘收走了，卷子落回原处
    func lower() {
        guard !dragging, let s = here else { return }
        let nk = flight?.k1 ?? k, d = flight?.id == s.id ? flight!.d1 : down[s.id] ?? 0, kept = min(deep(s), max(0, d))
        guard nk > baseK * 0.5, nk < baseK * 1.02, abs((flight?.y1 ?? camY) - top(s, nk)) > 0.5 || abs(d - kept) > 0.5 else { return }
        fly(k: nk, y: top(s, nk), id: s.id, off: flight?.id == s.id ? flight!.o1 : off[s.id] ?? 0, down: kept, dur: 0.3)
    }

    // MARK: 题签

    private func refreshSlips() {
        let ids = Set(board.scrolls.map(\.id))
        for (id, l) in slips where !ids.contains(id) { l.removeFromSuperview(); slips[id] = nil }
        for s in board.scrolls {
            let l = slips[s.id] ?? {
                let l = SlipView(); l.alpha = 0; addSubview(l); slips[s.id] = l; return l
            }()
            let name = s.title.split(separator: "·").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            l.set(name.isEmpty ? "未题" : String(name.prefix(9)), Multiverse.face(Kit.look?.su == true || Kit.look?.glass == true ? "song" : "kai"), look: Kit.look, lit: s.id == current)
        }
        placeSlips()
    }

    private func placeSlips() {
        let a = min(1, max(0, 1 - (k / farK - 1.25) / 0.9))
        for s in board.scrolls {
            guard let l = slips[s.id] else { continue }
            l.alpha = s.rolls ? 0 : a
            if Kit.look != nil { l.light(s.id == current) }
            guard a > 0, !s.rolls else { continue }
            let h = Layout.height * k, o = origin(s), size = l.fit(h - 20)
            l.frame = CGRect(x: bounds.width - size.width - 22, y: o.y + 10, width: size.width, height: size.height)
        }
    }

    // MARK: 图

    private func look(of p: Board.Plate) -> PlateView.Look {
        guard let s = board.scroll(p.stream) else { return .init(mounted: false, dark: false, face: "song", ink: .zero) }
        let m = Multiverse.material(s.universe.material), kind = s.rule?.form ?? p.form, mounted = kind == .sutra || kind == .bound || s.novel != nil || m.dark
        return .init(mounted: mounted, dark: dark, face: Multiverse.body(s.universe).id, ink: mounted ? SIMD3(0.14, 0.13, 0.12) : m.text)
    }

    /// 框的下沿现在在哪里：键盘出来就收上去，收的是整行
    private func foot(_ s: Board.Scroll) -> CGFloat { s.rule?.low(lifted / max(0.1, k)) ?? Layout.height }

    /// 跟着镜头走。看得见的和旁边一屏的才放上来
    private func placePlates() {
        guard bounds.width > 0 else { return }
        let near = bounds.insetBy(dx: -bounds.width * 0.8, dy: -bounds.height * 0.6), gone = near.insetBy(dx: -bounds.width * 0.5, dy: -bounds.height * 0.5)
        for p in board.plates {
            guard let s = board.scroll(p.stream) else { continue }
            let r = screen(p.rect, in: s), o = origin(s).y, fade = p.form.flat && !isFar && s.novel != .slips && s.novel != .album ? s.rule?.framed == true ? (o + (foot(s) - 0.5) * k)...(o + foot(s) * k) : (o + 744 * k - lifted)...(o + 784 * k - lifted) : nil, brow = s.rule?.framed == true && !isFar ? o + Ruled.top * k : nil
            if let v = plates[p.key] {
                if gone.intersects(r) { v.place(r, fade: fade, brow: brow) } else { v.removeFromSuperview(); plates[p.key] = nil }
            } else if near.intersects(r), !isFar || plates.count < 16 {
                let v = PlateView(p, look(of: p)) { [weak self] in self?.wake() }
                insertSubview(v, at: 0); v.place(r, fade: fade, brow: brow); plates[p.key] = v
            }
        }
        for (key, v) in plates where v.superview == nil { plates[key] = nil }
    }

    #if DEBUG
    /// 一行多高、差多少才是整行（百分之几点）、框的下沿，给测试看
    var grid: String { guard let s = here, let r = s.rule else { return "" }; let d = down[s.id] ?? 0; return "\(r.form.rawValue),\(Int((r.pitch * 100).rounded())),\(Int((abs(d - (d / r.pitch).rounded() * r.pitch) * 100).rounded())),\(Int(foot(s).rounded()))" }
    #endif
    /// 放上来几张，给测试看
    var plateCount: Int { plates.count }

    /// 看全部时，书的封面靠在它自己那一卷旁边
    private func placeCovers() {
        let a = min(1, max(0, 1 - (k / farK - 1.25) / 0.9))
        for (id, v) in covers where a == 0 || board.scroll(id)?.cover == nil { v.removeFromSuperview(); covers[id] = nil }
        guard a > 0 else { return }
        for s in board.scrolls {
            guard let u = s.cover else { continue }
            let v = covers[s.id] ?? { let v = CoverView(u); insertSubview(v, at: plates.count); covers[s.id] = v; return v }()
            let h = Layout.height * k, o = origin(s), side = s.rolls ? Layout.pageWidth * k + 14 : (slips[s.id]?.bounds.width ?? 0) + 34
            v.alpha = a
            v.place(CGRect(x: bounds.width - side - bounds.width * 0.4, y: o.y + h * 0.07, width: bounds.width * 0.4, height: h * 0.86))
        }
    }

    // MARK: 绘制

    /// 有东西在动才画；全静下来就停，屏幕上什么都不算
    func wake() { if isPaused, window != nil { last = now; isPaused = false } }
    /// 系统的玻璃按它底下的明暗决定自己是深是浅，纸静着它就不重看。换了深浅、工具栏刚出来，多画几下让它看见
    func stir() {
        stirring?.cancel()
        stirring = Task { @MainActor [weak self] in for _ in 0..<10 { guard !Task.isCancelled else { return }; self?.wake(); try? await Task.sleep(for: .seconds(0.2)) } }
    }
    private var stirring: Task<Void, Never>?

    /// 最上面的那一页：开着系统面板时，分享这些要从它上面出来
    var top: UIViewController? { var v = window?.rootViewController; while let n = v?.presentedViewController, !n.isBeingDismissed { v = n }; return v }
    private weak var scene: UIWindowScene?
    /// 玻璃主题的深浅交给系统去变，只固定自己这一扇窗。
    /// 不用 SwiftUI 的 preferredColorScheme：它连窗口外面一起改了，就再也问不出系统自己是深是浅
    var side = UIUserInterfaceStyle.unspecified { didSet { if side != oldValue { window?.overrideUserInterfaceStyle = side } } }
    /// 系统现在是深是浅。这扇窗固定住的时候，要问窗口外面
    var systemDark: Bool? {
        if side == .unspecified, let w = window { return w.traitCollection.userInterfaceStyle == .dark }
        return (scene ?? window?.windowScene).map { $0.traitCollection.userInterfaceStyle == .dark }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { isPaused = false } else { isPaused = true }
        if let w = window, w.overrideUserInterfaceStyle != side { w.overrideUserInterfaceStyle = side }
        if let s = window?.windowScene, scene !== s {
            scene = s
            s.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (s: UIWindowScene, _: UITraitCollection) in self?.desk?.dusk(s.traitCollection.userInterfaceStyle == .dark) }
        }
        watchTilt(window != nil)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { wake() }

    /// 金和贝壳会跟着手机的角度亮一下；纸和墨不会，就什么都不画
    private func watchTilt(_ on: Bool) {
        guard on, motion.isDeviceMotionAvailable, moves else { motion.stopDeviceMotionUpdates(); return }
        motion.deviceMotionUpdateInterval = 1 / 20
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let g = m?.gravity, let s = self.here, self.finger == nil else { return }
            let now = SIMD2(Float(g.x), Float(-g.y))
            let base = self.level ?? now
            self.level = base + (now - base) * 0.01           // 慢慢认出平常的拿法
            let m = Multiverse.material(s.universe.material)
            guard [.gold, .shell].contains(m.craft) || m.ground != nil || s.universe.skin != nil, !ProcessInfo.processInfo.isLowPowerModeEnabled,
                  ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue else { return }
            let goal = simd_normalize(Self.sun + (now - base) * 1.8)
            if simd_distance(goal, self.lightGoal) > (self.isPaused ? 0.12 : 0.01) { self.lightGoal = goal; self.wake() }
        }
    }

    func draw(in view: MTKView) {
        guard !pipes.isEmpty, atlas != nil, materials != nil, bounds.width > 0 else { isPaused = true; return }
        let t = now, dt = CGFloat(min(0.05, max(0, t - last)))
        last = t
        let hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        var busy = dragging
        if let f = flight {
            // 松手甩出去的，照平常的减速走；别的先快后慢
            let p = min(1, CGFloat((t - f.t0) / f.dur)), e = f.coast ? (1 - exp(-2.1 * p * CGFloat(f.dur))) / (1 - exp(-2.1 * CGFloat(f.dur))) : 1 - pow(1 - p, 3)
            k = f.k0 * pow(f.k1 / f.k0, e)
            // 以不动点插值，缩放时画面不会乱飘
            let u = abs(f.k1 - f.k0) > 0.001 ? (k - f.k0) / (f.k1 - f.k0) : e
            camY = f.y0 + (f.y1 - f.y0) * u
            off[f.id] = f.o0 + (f.o1 - f.o0) * e; down[f.id] = f.d0 + (f.d1 - f.d0) * e
            if p >= 1 { k = f.k1; camY = f.y1; off[f.id] = f.o1; down[f.id] = f.d1; flight = nil }
            if f.coast, let s = board.scroll(f.id), let d = down[f.id], d > deep(s) { down[f.id] = deep(s); if p >= 1 || !s.after { flight = nil } }          // 后面还没接上，先在末尾等着
            busy = true
        } else if hypot(inertia.x, inertia.y) > 8 {
            off[current, default: 0] += inertia.x * dt / k
            if rolling { down[current, default: 0] -= inertia.y * dt / k } else { camY += inertia.y * dt }
            let d = CGFloat(exp(-Double(dt) * 2.1))
            inertia.x *= d; inertia.y *= d
            busy = true
            if hypot(inertia.x, inertia.y) <= 8 || outside() { inertia = .zero; tidyUp() }
        }
        if !isFar, desk?.unroll(rush: false) == true { busy = true }
        if !ready || blurred { desk?.rebuild() }
        let up = max(0, keyboard - safeAreaInsets.bottom)
        lifted += (up - lifted) * CGFloat(1 - exp(-Double(dt) * 14))
        if abs(up - lifted) < 0.5 { lifted = up } else { busy = true }
        let to: CGFloat = sunk ? 1 : 0
        if dip != to { if abs(to - dip) < 0.02 || !Motion.shared.on(.ui) { dip = to } else { dip += (to - dip) * CGFloat(1 - exp(-Double(dt) * 9)); busy = true } }
        light += (lightGoal - light) * Float(1 - exp(-Double(dt) * 7))
        if simd_distance(light, lightGoal) < 0.004 { light = lightGoal } else { busy = true }
        busy = busy || t < animEnd || flight != nil
        let stirring = stir(t, Float(dt))

        // 只是在等墨干，或者 AI 在想，一秒画三十张就够；手上在动才用足
        let slow = !busy && !stirring && (t < wetEnd || working)
        var fps = slow ? 30 : hot || ProcessInfo.processInfo.isLowPowerModeEnabled || stirring && !busy ? 60 : 120
        // 显卡画不过来就少画几张，让出地方给键盘和别的 App。只降到整除的档位，不会一顿一顿。
        // 真机的显卡闲下来会自己放慢，所以等真的赶不上这一档才降，免得越降越低；模拟器没有真显卡，留一半给别人
        #if targetEnvironment(simulator)
        let need = gpuTime * 2
        #else
        let need = gpuTime
        #endif
        fps = min(fps, need < 1 / 120.0 ? 120 : need < 1 / 60.0 ? 60 : need < 1 / 30.0 ? 30 : max(4, Int(1 / need)))
        if preferredFramesPerSecond != fps { preferredFramesPerSecond = fps }
        busy = busy || slow || stirring

        if !busy {
            if awaiting { awaiting = false; desk?.offer(after: 0.2) }
            settle()
            let s = window?.screen.scale ?? 3     // 停在整像素上，字最清楚
            camY = (camY * s).rounded() / s
            if let o = off[current] { off[current] = (o * k * s).rounded() / s / k }
            if let d = down[current], here?.rule?.framed != true { down[current] = (d * k * s).rounded() / s / k }          // 站在格子里的，停在整行上
        }
        brighten(hot)
        placeCaret(); placeSlips(); placePlates(); placeCovers(); placeMarks(); placeEmpty(); placeGrips()
        // 最后这一张没画上去就不能停，不然屏幕会停在半路上
        let drawn = render(t: busy ? t : 0)
        if !busy, drawn { isPaused = true }
        desk?.cameraMoved(still: !busy)
    }

    #if DEBUG
    /// 测手势和键盘时只画字不画纸：测试机没有真显卡，画纸会把键盘拖住
    static let plain = ProcessInfo.processInfo.arguments.contains("-plain")
    #else
    static let plain = false
    #endif

    #if DEBUG
    /// 测试机的屏幕没有更亮的余地，用这个硬走一遍那条路
    private static let bright = ProcessInfo.processInfo.arguments.contains("-bright")
    #else
    private static let bright = false
    #endif

    /// 眼前是钻石，屏幕又有余地，就让闪光比白纸亮。远看、省电、发热时不用
    private func brighten(_ hot: Bool) {
        let room = Self.bright ? 3 : window?.screen.potentialEDRHeadroom ?? 1
        let gem = Skin.find(here?.universe.skin)?.stone == true, calm = !hot && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let on = gem && calm && !isFar && room > 1.2
        blaze = on ? Float(pow(min(room, 4), 1 / 2.2) - 1) : 0
        let format: MTLPixelFormat = on ? .rgba16Float : .bgra8Unorm
        guard colorPixelFormat != format, pipes[format] != nil, let m = layer as? CAMetalLayer else { return }
        colorPixelFormat = format
        m.wantsExtendedDynamicRangeContent = on
        m.colorspace = on ? CGColorSpace(name: CGColorSpace.extendedSRGB) : nil
    }

    /// 离眼前最近的两个题目从哪里到哪里：底子的花纹只在题目周围是浓的
    private func titles(_ s: Board.Scroll) -> SIMD4<Float> {
        let mid = turned(s) + Layout.height / 2
        let near = s.rolls ? s.heads.sorted { max($0.lowerBound - mid, mid - $0.upperBound) < max($1.lowerBound - mid, mid - $1.upperBound) } : s.heads
        let a = near.first ?? -1e5...0, b = near.count > 1 ? near[1] : 1e6...1e6
        return SIMD4(Float(a.lowerBound), Float(a.upperBound), Float(b.lowerBound), Float(b.upperBound))
    }

    /// 画一张；屏幕还没腾出地方时返回 false，下一次再画
    private func render(t: Float) -> Bool {
        // 前面两张还没画完就先不要新的：硬要会停在这里等，手和键盘都跟着卡住
        guard flying < 2, let drawable = currentDrawable, let pass = currentRenderPassDescriptor, let pipe = pipes[drawable.texture.pixelFormat], let cb = queue.makeCommandBuffer() else { return false }
        frames += 1; portray()
        #if DEBUG
        if frames % 6 == 0 { _ = mixed }
        #endif
        let f = { (v: CGFloat) in Float(v) }
        let e = opened(k)
        var u = [SIMD4<Float>](repeating: .zero, count: 32), t = t
        if let m = Self.moment, let first = live.values.filter({ $0.act >= 0 }).map(\.act).min() { t = min(t, first + m); if actEnd > 0 { actEnd = .infinity } }
        u[0] = SIMD4(f(bounds.width), f(bounds.height), f(k), f(contentScaleFactor))
        u[1] = SIMD4(t, working ? (t / 1.9).truncatingRemainder(dividingBy: 1) : -1, f(1 - e), Float(board.scrolls.count))
        var sel = 0
        if let s = board.scroll(selection.id) {
            for r in selection.rects.prefix(8) {
                var q = screen(r, in: s)
                if s.rule?.framed == true { q = q.intersection(CGRect(x: -100, y: origin(s).y + Ruled.top * k, width: bounds.width + 200, height: (foot(s) - Ruled.top) * k)); if q.isNull || q.height < 1 { continue } }
                u[24 + sel] = SIMD4(f(q.minX), f(q.minY), f(q.width), f(q.height)); sel += 1
            }
        }
        u[2] = SIMD4(light.x, light.y, dark ? 1 : 0, Float(sel))
        u[7] = SIMD4(finger?.at.x ?? touched.x, finger?.at.y ?? touched.y, finger?.row ?? touched.z, moves ? press : -1)
        if let q = finger { touched = SIMD3(q.at.x, q.at.y, q.row) }
        // 有框的，纸钉在屏幕上：手指擦过的地方也从屏幕上量
        let still = here.flatMap { $0.rule?.framed == true ? f(turned($0)) : nil } ?? 0
        if still != 0 { u[7].y -= still }
        for i in 8..<24 { u[i] = SIMD4(0, 0, 0, -9) }
        for (i, r) in rubs.enumerated() { u[8 + i] = SIMD4(r.at.x * 2.975, (r.at.y - still) * 2.975, r.force, r.row) }
        u[3] = SIMD4(f(glyphScale), f(Layout.height), f(Board.gap), f(lifted / k))
        for s in board.scrolls {
            // 左边总是伸到屏幕外；白页远看是一张单页，走近了才铺满
            let o = origin(s), long = s.rolls ? Layout.pageWidth + bounds.width / k * e : max(s.length + 30, bounds.width / k + (off[s.id] ?? 0) * e + 40)
            u.append(SIMD4(f(o.x), f(o.y), f(long), f(s.paint)))
            let grid = s.form == .bound ? Layout.Grid.bound : .sutra
            u.append(SIMD4(Float(slice(s.universe.material)), f(s.hills), Float(Form.allCases.firstIndex(of: s.form) ?? 0), f(turned(s))))
            u.append(SIMD4(f(grid.start), f(grid.pitch), f(s.frame), f(s.rolls ? inset * e : 0)))
            let m = Multiverse.material(s.universe.material)
            if let r = s.rule { u += r.packed(first: s.first, low: foot(s), on: m) } else if let v = s.lanes { u += Ruled.packed(v.form, pitch: v.pitch, on: m) }
            else { let line: Float = s.form == .sutra && s.universe.own == nil ? m.lines.map { Ruled.hex($0) } ?? 0 : 0; u += [.zero, SIMD4<Float>(0, 0, line, 0)] }          // 硬黄配磁青经：界栏是褐的
            // 后添的四种：怎么弯，有几枚几折几叶，一叶多高
            var letter: Float = 0
            if m.sheets != nil, s.universe.own == nil, s.novel != .slips { letter = s.novel != nil ? 3 : s.rule?.cut == true ? 2 : s.form == .scroll ? 1 : 3 }
            if s.novel == nil { u += [.zero, SIMD4<Float>(Float(s.count), 0, f(Layout.zoom), letter)] } else {
                let n: Float = s.novel == .album ? (s.art ? 1 : 0) : Float(s.count), tall: CGFloat = s.rule?.tall ?? (s.novel == .folds ? Bend.leaf : 874)
                u.append(bend(s).packed); u.append(SIMD4<Float>(n, f(tall), f(Layout.zoom), letter))
            }
        }
        let worn = board.scrolls.flatMap { Skin.packed(Skin.find($0.universe.skin), on: Multiverse.material($0.universe.material), blaze: blaze, head: $0.head, quiet: $0.universe.own != nil, clear: $0.universe.clear, veil: veil, hue: Cover.hue($0.cover)) + [titles($0)] } + Array(repeating: SIMD4<Float>(0, 0, 0, -1), count: 7)
        guard let ub = device?.makeBuffer(bytes: u, length: u.count * MemoryLayout<SIMD4<Float>>.stride), let hb = device?.makeBuffer(bytes: worn, length: worn.count * MemoryLayout<SIMD4<Float>>.stride) else { return false }

        atlas.clock = t; atlas.upload(cb)
        guard let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return false }
        enc.setVertexBuffer(ub, offset: 0, index: 1); enc.setFragmentBuffer(ub, offset: 0, index: 1)
        enc.setFragmentBuffer(materials, offset: 0, index: 2); enc.setFragmentBuffer(hb, offset: 0, index: 3)
        enc.setFragmentTexture(atlas.shape, index: 5); enc.setFragmentTexture(atlas.grain, index: 6); enc.setFragmentTexture(atlas.chips, index: 7); enc.setFragmentTexture(atlas.fires, index: 8)
        enc.setVertexBuffer(hb, offset: 0, index: 3); enc.setVertexBuffer(atlas.cuts, offset: 0, index: 4); enc.setFragmentBuffer(atlas.cuts, offset: 0, index: 4)
        enc.setFragmentTexture(atlas.texture, index: 0)
        enc.setFragmentTexture(rope, index: 9); enc.setFragmentTexture(art?.texture ?? spare, index: 10)
        enc.setFragmentTexture(prints?.texture ?? spare, index: 11)
        enc.setFragmentTexture(photos, index: 2); enc.setFragmentTexture(land, index: 3); enc.setFragmentTexture(hills, index: 4)
        if !Self.plain {
            enc.setRenderPipelineState(pipe.paper)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        if let strips, stripCount > 0, !Self.plain, let q = slips2[drawable.texture.pixelFormat] {
            enc.setRenderPipelineState(q); enc.setVertexBuffer(strips, offset: 0, index: 0); enc.setFragmentBuffer(strips, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: stripCount)
        }
        if let instances, instanceCount > 0 {
            enc.setRenderPipelineState(pipe.glyph)
            enc.setVertexBuffer(instances, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instanceCount)
        }
        enc.endEncoding()
        cb.addCompletedHandler { [weak self] b in
            let t = b.gpuEndTime - b.gpuStartTime
            DispatchQueue.main.async { self?.flying -= 1; if let self, t > 0 { self.gpuTime += (min(t, 0.2) - self.gpuTime) * 0.3; self.gpuMost = max(self.gpuMost, t * 1000); self.gpuAll += t * 1000 } }
        }
        cb.present(drawable)
        flying += 1
        cb.commit()
        return true
    }

    // MARK: 手势
    // 左右滑是读这一卷，上下滑换一卷，捏拢看全部。白页是上下滑着读，翻到头停住，再拉一次才换下一篇
    // 沉浸时上下左右都是读这一卷，怎么滑都不出去

    private func setUpGestures() {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(onPan))
        pan.maximumNumberOfTouches = 2
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(onPinch))
        let tap = UITapGestureRecognizer(target: self, action: #selector(onTap))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(onHold))
        hold.minimumPressDuration = 0.5
        let two = UITapGestureRecognizer(target: self, action: #selector(onTwo)); two.numberOfTouchesRequired = 2
        for g in [pan, pinch, tap, hold, two] as [UIGestureRecognizer] {
            g.cancelsTouchesInView = false; g.delaysTouchesEnded = false; g.delegate = self
            addGestureRecognizer(g)
        }
        wireChoice()
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool {
        (g is UIPanGestureRecognizer && o is UIPinchGestureRecognizer) || (g is UIPinchGestureRecognizer && o is UIPanGestureRecognizer)
    }

    /// 手指其实按在印章上，SwiftUI 没接住才漏到这里的：不当成点纸，替印章按下去
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive t: UITouch) -> Bool { !(t.view is Grip) && Reach.under(t.location(in: nil)) == nil }
    override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent?) {
        if let t = ts.first, ts.count == 1, let s = Reach.under(t.location(in: nil)) { Reach.leaked(s) }
        super.touchesEnded(ts, with: e); touch(nil)
    }

    private enum Axis { case along, across, free, roll }
    private var axis = Axis.along
    /// 沉浸着读：眼前只有这一卷。上下滑也是顺着往下读，滑到头就停住，不会换到别的卷
    var calm = false
    /// 沉浸时在直排的卷子上往上划，等于往后读
    private var upright = false
    /// 手放下来时，白页已经在头上或底下了：只有这样再拉才换一篇，顺势甩过头的不算
    private var atEdge = false
    private var pulled: CGFloat = 0, pinching = false
    /// 正在上下翻一张白页
    private var rolling: Bool { axis == .roll && !isFar }

    /// 现在能走的范围
    private func bound() -> (off: CGFloat, y: CGFloat)? {
        guard let s = here else { return nil }
        if isFar { return (off[s.id] ?? 0, shelf(camY, k)) }
        let y = top(s, k)
        return (min(most(s, k), max(0, off[s.id] ?? 0)), min(y, max(y - max(0, Layout.height * k - bounds.height), camY)))
    }
    private func outside() -> Bool {
        guard let b = bound() else { return false }
        if rolling, let s = here, let d = down[current] { return d < -46 / k || d > deep(s) + 46 / k }
        return abs(b.off - (off[current] ?? 0)) * k > 46 || (isFar || k > baseK * 1.02) && abs(b.y - camY) > 46
    }
    /// 书拉到头又使劲拉：松手就翻到后一章（1）或前一章（-1）
    private func tug(_ s: Board.Scroll) -> Int {
        guard !isFar, s.before || s.after, axis == .along else { return 0 }          // 横排的书一章连着一章，不用拉
        let o = off[s.id] ?? 0
        return s.after && (o - most(s, k)) * k > 52 ? 1 : s.before && -o * k > 52 ? -1 : 0
    }

    /// 拉过头了，自己弹回来
    private func tidyUp() {
        guard let b = bound(), let s = here else { return }
        let d = down[current] ?? 0, in0 = s.row(min(deep(s), max(0, d))), near = d >= 0 && d <= deep(s) && s.rule?.framed == true, bo = isFar || k > baseK * 1.02 ? b.off : rest(s, b.off)
        guard abs(bo - (off[current] ?? 0)) > 0.5 || abs(b.y - camY) > 0.5 || abs(d - in0) > 0.5 else { return }
        fly(k: k, y: b.y, id: current, off: bo, down: in0, dur: near ? 0.18 : s.novel == .folds ? 0.25 : 0.42)
    }
    /// 四面有框的，松手停在整行：先算出会滑到哪里，把终点挪到最近的一行，减速的样子不变
    private func coast(_ v: CGFloat) -> Bool {
        guard let s = here, abs(k / baseK - 1) < 0.02 else { return false }
        let far = abs(v) < 20 ? 0 : (abs(v) - 8) / 2.1 / k * (v > 0 ? -1 : 1)
        if s.novel == .folds, !s.rolls, axis == .along {
            // 经折装：甩一下可以过好几折，停总停在整折
            let o = off[current] ?? 0, to = rest(s, o + far)
            guard o >= 0, o <= most(s, k) + 0.5, (to - o) * far > 0.5 else { tidyUp(); return true }
            flight = Flight(k0: k, k1: k, y0: camY, y1: camY, id: current, o0: o, o1: to, d0: down[current] ?? 0, d1: down[current] ?? 0, t0: now, dur: max(0.25, Float(log(abs(v) / 8) / 2.1)), coast: true)
            return true
        }
        guard rolling, let r = s.rule, r.stop > 0, s.form != .album, r.form != .album else { return false }
        let d = down[current] ?? 0
        let to = s.row(min(max(0, d + far), s.after ? .infinity : deep(s)))
        guard d >= 0, d <= deep(s) + 0.5, (to - d) * far > 0.5 else { tidyUp(); return true }          // 走不满半行的，停在最近的一行
        flight = Flight(k0: k, k1: k, y0: camY, y1: camY, id: current, o0: off[current] ?? 0, o1: off[current] ?? 0, d0: d, d1: to, t0: now, dur: max(0.18, Float(log(abs(v) / 8) / 2.1)), coast: true)
        return true
    }

    /// 一开始往哪边划，就锁住哪边，不会歪出去
    /// 换一卷要明明白白地上下划；斜着的还当是在读
    private func settle(_ v: CGPoint) {
        let flat = here?.rolls == true, tall = abs(v.y) > abs(v.x) * (calm ? 1 : 1.7)
        axis = isFar ? .across : k > baseK * 1.02 ? .free : flat ? .roll : calm || !tall ? .along : .across
        upright = calm && tall && axis == .along
        if let s = here { let y = down[s.id] ?? 0; atEdge = v.y < 0 ? y >= deep(s) - 2 : y <= 2 }
    }
    private var undecided = false
    /// 册页：手指放下来时停在第几开
    private var spread: CGFloat = 0

    /// 纸跟着手指走这一小段
    private func move(_ g: UIPanGestureRecognizer) {
        let d = g.translation(in: self), v = g.velocity(in: self)
        if undecided {
            // 刚按上去那一瞬，速度常常还是零，看不出往哪边划：等手指真的走开一点再定
            let w = hypot(v.x, v.y) > 60 ? v : d
            guard hypot(w.x, w.y) > 3 else { return }
            undecided = false; settle(w)
        }
        g.setTranslation(.zero, in: self)
        guard flight == nil, let b = bound(), let s = here else { return }
        if axis == .roll {
            // 先翻这一页；翻到头了，多出来的力气才去拉下一篇
            var want = d.y
            if pulled != 0 { let back = pulled > 0 ? max(-pulled, min(0, want)) : min(-pulled, max(0, want)); pulled += back; camY += back; want -= back }
            // 册页拖 716 点掀完一开，一次最多一开
            let old = down[current] ?? 0, leafy = s.novel == .album, one: CGFloat = leafy ? 874 / 716 : 1, end = deep(s)
            let lo: CGFloat = leafy ? max(0, spread - 874) : 0, hi: CGFloat = leafy ? min(end, spread + 874) : end, new = min(hi, max(lo, old - want / k * one))
            down[current] = new
            let rest: CGFloat = leafy && new > 0 && new < end ? 0 : want + (new - old) * k / one
            if abs(rest) > 0.01 {
                let end = calm || rest > 0 && (s.index == 0 || s.before) || rest < 0 && (s.index == board.scrolls.count - 1 || s.after)
                let pull = rest * (end ? 0.25 : 0.8)
                pulled += pull; camY += pull
            }
            desk?.tugging(tug(s))
            return
        }
        if axis != .across {
            let over = abs(b.off - (off[current] ?? 0)) * k
            off[current, default: 0] += (s.rolls ? 0 : upright ? -d.y : d.x) / k * (over > 0 ? max(0.12, 0.5 - over / 400) : 1)
            if axis == .along { desk?.tugging(tug(s)) }
        }
        if axis == .across, !isFar {
            // 头一卷往上、末一卷往下，拉不动
            let end = here.map { $0.index == 0 && pulled + d.y > 0 || $0.index == board.scrolls.count - 1 && pulled + d.y < 0 } ?? true
            pulled += d.y; camY += d.y * (end ? 0.3 : 1)
        } else if axis != .along {
            camY += d.y * (abs(b.y - camY) > 0 ? 0.4 : 1)
        }
    }

    private func brisk(_ v: CGPoint) { if !armed, flows, Float(hypot(v.x, v.y)) > Self.brisk { fresh() } }
    @objc private func onPan(_ g: UIPanGestureRecognizer) {
        let d = g.translation(in: self), v = g.velocity(in: self)
        switch g.state {
        case .began:
            flight = nil; inertia = .zero
            dragging = true; pulled = 0; spread = ((down[current] ?? 0) / 874).rounded() * 874
            undecided = true; armed = false
            desk?.startedReading(); if desk?.gripped == true { hideMenu(); awaiting = true }
            if Skin.find(here?.universe.skin)?.craft != 19 { touch(nil) }
        case .changed: brisk(v); move(g)
        case .ended, .cancelled, .failed:
            brisk(v)
            // 手机卡一下的时候，中间一次 .changed 都没来就松手了：把还没算进去的那一段补上，不然这一划白划
            if g.state == .ended, !pinching, hypot(d.x, d.y) > 3 { move(g) }
            if undecided { undecided = false; settle(hypot(v.x, v.y) > 60 ? v : d) }
            dragging = false
            desk?.tugging(0)
            guard !pinching, flight == nil else { break }
            if let s = here, case let n = tug(s), n != 0, g.state == .ended { desk?.turn(by: n); break }
            if axis == .across && !isFar || axis == .roll && abs(pulled) > 1 {
                guard let s = here else { break }
                // 拉够了，或者拉了一截再甩一下，才换；沉浸时怎么拉都弹回来
                let far = axis == .roll ? 0.12 : 0.2, way = abs(pulled) / bounds.height, quick = abs(v.y) > 420 && v.y * pulled > 0 && way > far * 0.35
                let turn = calm || axis == .roll && !atEdge || way < far && !quick ? 0 : pulled < 0 ? 1 : -1
                let i = min(board.scrolls.count - 1, max(0, s.index + turn))
                read(board.scrolls[i].id)
            } else {
                inertia = CGPoint(x: axis == .across || axis == .roll ? 0 : upright ? -v.y : v.x, y: axis == .along ? 0 : v.y)
                if let s = here, s.novel == .album, axis == .roll, !isFar {
                    // 过了四分之一，或者甩了一下，就掀过去；不够就落回来
                    let d = down[current] ?? 0, by = d - spread, flick = abs(v.y) > 320 && v.y * by < 0
                    let to = min(deep(s), max(0, spread + (abs(by) > 874 / 4 || flick && abs(by) > 6 ? (by > 0 ? 874 : -874) : 0)))
                    inertia = .zero; fly(k: k, y: bound()?.y ?? camY, id: current, off: 0, down: to, dur: 0.42)
                }
                else if hypot(inertia.x, inertia.y) <= 8 || outside() { inertia = .zero; tidyUp() }
                else if coast(axis == .along ? -inertia.x : inertia.y) { inertia = .zero }
            }
        default: break
        }
        wake()
    }

    @objc private func onPinch(_ g: UIPinchGestureRecognizer) {
        switch g.state {
        case .began, .changed:
            guard g.numberOfTouches >= 2 else { return }
            flight = nil; inertia = .zero; pinching = true
            let c = g.location(in: self)
            if g.state == .began {
                desk?.startedReading(); if desk?.gripped == true { hideMenu(); awaiting = true }
                if isFar, let s = place(c)?.scroll { current = s.id }
            }
            let n = min(baseK * 2.2, max(calm ? baseK * 0.94 : farK * 0.92, k * g.scale)), r = n / k
            camY = c.y - (c.y - camY) * r
            if n > baseK, k > baseK * 0.98 { off[current, default: 0] += (c.x - bounds.width) * (1 / n - 1 / k) }
            k = n
            g.scale = 1
        case .ended, .cancelled, .failed:
            pinching = false
            if k < baseK * 0.6 { showAll() } else if k < baseK * 1.12 { read(current) } else { tidyUp() }
        default: break
        }
        wake()
    }

    @objc private func onTap(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self)
        guard let at = place(p), !calm || at.scroll.id == current else { return }
        if isFar {
            // 远看时点一下是打开这一卷；末一卷下面的空处，开一卷新的
            if at.scroll.index == board.scrolls.count - 1, at.point.y > Layout.height + 60 { desk?.newScroll() } else { desk?.open(at.scroll.id) }
            return
        }
        // 头一下马上就选，不等第二下；第二下来了再改成落笔
        let two = again && beganAt.t - tapAt.t < 0.45 && hypot(p.x - tapAt.p.x, p.y - tapAt.p.y) < 36
        tapAt = (beganAt.t, p); again = false
        if two { desk?.doubled(at.point, in: at.scroll.id) } else { again = desk?.tapped(at.point, in: at.scroll.id) == true }
    }
    /// 上一下点在哪里、什么时候，算不算两下里的头一下
    private var tapAt = (t: TimeInterval(-9), p: CGPoint.zero), beganAt = (t: TimeInterval(0), p: CGPoint.zero), again = false
    // 选区：两个把手，和系统的菜单，见 Choose
    lazy var menu = UIEditMenuInteraction(delegate: self)
    let grips = [Grip(end: false), Grip(end: true)]
    var held = CGPoint.zero
    private var heldAt = CGPoint.zero, slid = false

    @objc private func onHold(_ g: UILongPressGestureRecognizer) {
        if let f = desk?.folding {
            switch g.state { case .changed: f.move(g.location(in: self)); case .ended: desk?.unfold(false); case .cancelled, .failed: desk?.unfold(true); default: break }
            return
        }
        guard !isFar, let at = place(g.location(in: self)), !calm || g.state != .began || at.scroll.id == current else { return }
        switch g.state {
        case .began: heldAt = g.location(in: self); slid = false; replay(at.point, in: at.scroll); desk?.held(at.point, in: at.scroll.id)
        case .changed:
            // 按着的手指总会抖一抖，挪开了才算在圈字
            if !slid { let p = g.location(in: self); slid = hypot(p.x - heldAt.x, p.y - heldAt.y) > 10 }
            if slid { desk?.circled(to: at.point) }
        case .ended: desk?.released()
        case .cancelled, .failed: desk?.released(true)
        default: break
        }
    }

    // MARK: 旁白

    /// 图、表格和注释也念得到、点得开
    private var extras: [Any] {
        guard !isFar else { kept = [:]; return [] }
        var out: [Any] = [], now: [Int: PaperElement] = [:]
        // 系统一个一个来要，每要一次都会重问一遍名单：同一样东西得一直是同一个，不然前面给出去的就没了
        func one(_ key: Int) -> PaperElement { let e = kept[key] ?? PaperElement(accessibilityContainer: self); now[key] = e; return e }
        for p in board.plates {
            guard let s = board.scroll(p.stream) else { continue }
            let r = screen(p.rect, in: s)
            let e = one(p.key), t = p.bag.list[p.thing]
            e.accessibilityFrameInContainerSpace = r
            e.accessibilityLabel = t.kind == .table ? "表格" : t.text.isEmpty ? "图" : "图：\(t.text)"
            e.accessibilityIdentifier = "plate"; e.accessibilityTraits = [.image, .button]
            e.open = { [weak self] in self?.desk?.look(at: p) }
            out.append(e)
        }
        for b in board.boxes where b.layout.glyphs.contains(where: \.note) {
            guard let s = board.scroll(b.stream) else { continue }
            for g in b.layout.glyphs where g.note {
                let q = CGPoint(x: b.x + g.x, y: b.y + g.y), at = screen(q, in: s)
                guard bounds.contains(at) else { continue }
                let e = one(-1 - (b.seg << 12 | g.char & 0xFFF))
                e.accessibilityFrameInContainerSpace = CGRect(x: at.x - 14, y: at.y - 14, width: 28, height: 28)
                e.accessibilityLabel = "注"; e.accessibilityIdentifier = "footnote"; e.accessibilityTraits = .button
                e.open = { [weak self] in self?.desk?.tapped(q, in: b.stream) }
                out.append(e)
            }
        }
        for b in board.boxes {
            guard let p = b.slip, let s = board.scroll(b.stream) else { continue }
            let e = one(1 << 48 | b.seg)
            e.accessibilityFrameInContainerSpace = screen(p.spot, in: s)
            e.accessibilityLabel = p.clip.from; e.accessibilityIdentifier = "出处"; e.accessibilityTraits = .button
            e.open = { [weak self] in self?.desk?.visit(b.seg) }
            out.append(e)
        }
        for m in marks {
            guard let s = board.scroll(m.stream), let r = m.lines.first.map({ screen($0, in: s) }), r.intersects(bounds) else { continue }
            let e = one(-(1 << 48) - m.id)
            e.accessibilityFrameInContainerSpace = r
            e.accessibilityLabel = "批注：\(m.text)"; e.accessibilityIdentifier = "批注记号"; e.accessibilityTraits = .button
            e.open = { [weak self] in self?.desk?.annotate(m.seg, at: m.char) }
            out.append(e)
        }
        kept = now
        return out
    }
    private var kept: [Int: PaperElement] = [:]
    private var spoken: [Int: PaperElement] = [:]     // 系统不会替我们留着，得自己拿住

    override var accessibilityElements: [Any]? {
        get {
            let ids = Set(board.boxes.map(\.seg))
            spoken = spoken.filter { ids.contains($0.key) }
            let views: [UIView] = [grips[0], grips[1], folio], shown: [Any] = views.filter { !$0.isHidden && $0.superview != nil }
            return board.boxes.compactMap { b -> Any? in
                // 只有一张图或一张表的段落，下面那份「图」会念，这里不再念一遍
                guard let s = board.scroll(b.stream), isFar || !b.layout.glyphs.isEmpty || b.layout.blocks.isEmpty else { return nil }
                let e = spoken[b.seg] ?? PaperElement(accessibilityContainer: self)
                spoken[b.seg] = e
                e.accessibilityFrameInContainerSpace = screen(b.rect, in: s)
                e.accessibilityLabel = desk?.text(of: b.seg)
                e.accessibilityTraits = b.ink == .title ? .header : .staticText
                e.accessibilityIdentifier = switch b.ink { case .print: "print"; case .mine: "mine"; case .title: "title"; case .ai: "ai"; case .twin: "twin" }
                e.open = { [weak self] in self?.desk?.tapped(b.slip == nil ? CGPoint(x: b.rect.minX + 4, y: b.rect.maxY - 6) : CGPoint(x: b.rect.maxX - 12, y: b.rect.minY + 14), in: b.stream) }
                func act(_ n: String, _ go: @escaping (Desk) -> Void) -> UIAccessibilityCustomAction { UIAccessibilityCustomAction(name: n) { [weak self] _ in if let d = self?.desk { go(d) }; return true } }
                e.accessibilityCustomActions = b.ink == .twin ? [] : [act("在这里写字") { $0.doubled(CGPoint(x: b.rect.minX + 4, y: b.rect.maxY - 6), in: b.stream) }, act("批注") { $0.annotate(b.seg, at: 0) }]
                if b.slip != nil {
                    e.accessibilityIdentifier = "原句"
                    e.accessibilityCustomActions = [act("往前挪") { $0.shift(b.seg, by: -1) }, act("往后挪") { $0.shift(b.seg, by: 1) }, act("揭下来") { $0.peelOff(b.seg) }]
                }
                return e
            } + extras + (desk?.penElement.map { [$0 as Any] } ?? []) + shown
        }
        set {}
    }
}

final class PaperElement: UIAccessibilityElement {
    var open: (() -> Void)?
    override func accessibilityActivate() -> Bool { open?(); return open != nil }
}

/// 题签：贴在卷子外面的一条白纸，双线框，竖着写题目
final class SlipView: UIView {
    private var text = "", face = Multiverse.face("kai")
    private var made: (text: String, height: CGFloat, size: CGSize, font: CGFloat)?
    static let paper: UIImage? = Photos.image(Library.folder.appending(path: "paper-new/base.jpg"))?
        .cropping(to: CGRect(x: 200, y: 300, width: 300, height: 700)).map { UIImage(cgImage: $0, scale: 3, orientation: .up) }

    init() {
        super.init(frame: .zero)
        isOpaque = false; isUserInteractionEnabled = false; contentMode = .redraw
        isAccessibilityElement = false
        layer.shadowColor = UIColor.black.cgColor; layer.shadowOpacity = 0.22; layer.shadowRadius = 1.5; layer.shadowOffset = CGSize(width: 0, height: 1)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 穿着哪一身主题、是不是正在读的那一本：漆里只有它的题目是金的
    private var look: Theme.Look?, lit = false
    func light(_ on: Bool) { if on != lit { lit = on; setNeedsDisplay() } }
    func set(_ t: String, _ f: Face, look l: Theme.Look? = nil, lit on: Bool = false) {
        if l != look || on != lit { look = l; lit = on; setNeedsDisplay() }
        if t != text || f.id != face.id { text = t; face = f; made = nil; setNeedsDisplay() }
    }

    /// 题目长，字就小一点，总要放得进卷子的高度
    func fit(_ height: CGFloat) -> CGSize {
        if let m = made, m.text == text, abs(m.height - height) < 1 { return m.size }
        let n = CGFloat(max(1, text.count)), f = min(21, max(8, (height - 18) / n / 1.08)), size = CGSize(width: (f * 1.7).rounded(), height: (n * f * 1.08 + 18).rounded())
        made = (text, height, size, f)
        setNeedsDisplay()
        return size
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext(), let f = made?.font else { return }
        if let t = look?.tones {
            // 黄金：一张素净的签，素的右边一线金书口，漆的四周一线极淡的边
            UIColor(Kit.hex(t.panel)).setFill(); c.fill(bounds)
            if look?.su == true, look?.glass == false { UIColor(Kit.hex(t.mark)).setFill(); c.fill(CGRect(x: bounds.maxX - 1.5, y: 0, width: 1.5, height: bounds.height)) }
            else { c.setStrokeColor(UIColor(white: 1, alpha: 0.10).cgColor); c.setLineWidth(1); c.stroke(bounds.insetBy(dx: 0.5, dy: 0.5)) }
        } else {
            if let p = Self.paper { p.drawAsPattern(in: bounds) } else { UIColor.white.setFill(); c.fill(bounds) }
            c.setStrokeColor(UIColor(white: 0.25, alpha: 0.8).cgColor)
            c.setLineWidth(0.9); c.stroke(bounds.insetBy(dx: 2.4, dy: 2.4))
            c.setLineWidth(0.4); c.stroke(bounds.insetBy(dx: 4, dy: 4))
        }
        let l = Layout.seg(Array(text), face: face, style: Layout.Style(size: f, pitch: f * 1.7, track: 1.08, top: 0, bottom: 9999))
        c.textMatrix = .identity
        c.setFillColor((look?.tones).map { UIColor(Kit.hex(look?.su == false && look?.glass == false && lit ? 0xE3BE7E : $0.ink)) }?.cgColor ?? UIColor(white: 0.15, alpha: 1).cgColor)
        for g in l.glyphs {
            c.saveGState()
            c.translateBy(x: bounds.width + g.x, y: 9 + g.y); c.scaleBy(x: 1, y: -1)
            if g.key.turned { c.rotate(by: -.pi / 2) }
            var glyph = g.key.glyph, p = CGPoint(x: -g.mid.x, y: -g.mid.y)
            CTFontDrawGlyphs(g.font, &glyph, &p, 1, c)
            c.restoreGState()
        }
    }
}
