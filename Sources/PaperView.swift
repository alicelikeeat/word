import MetalKit
import UIKit
import CoreMotion
import ImageIO

/// 纸本身：镜头、手势、材料和每个字的动画。不懂“写作”和“AI”，那些在 Desk 里。
final class PaperView: MTKView, MTKViewDelegate, UIGestureRecognizerDelegate {
    weak var desk: Desk?

    // MARK: 字

    private struct Live {
        var from: SIMD2<Float>, to: SIMD2<Float>
        var t0: Float, dur: Float
        var a0: Float, a1: Float
        var uv: SIMD2<Float>, page: Float
        var ink: Float, mat: Float, big: Float
        var born: Float, seed: Float, anchor: SIMD2<Float>, grow: Float
        func pos(_ now: Float) -> SIMD2<Float> {
            guard dur > 0 else { return to }
            let t = min(1, max(0, (now - t0) / dur)), e = 1 - (1 - t) * (1 - t) * (1 - t)
            return from + (to - from) * e
        }
    }
    private struct Inst {
        var from: SIMD2<Float>, to: SIMD2<Float>, uv: SIMD2<Float>
        var page: Float, ink: Float, t0: Float, dur: Float, a0: Float, a1: Float, mat: Float, big: Float
        var born: Float, seed: Float, ax: Float, ay: Float, grow: Float, pad: Float = 0
    }

    private(set) var board = Board()
    private var live: [UInt64: Live] = [:]
    private var ghosts: [Live] = []
    private var instances: MTLBuffer?
    private var instanceCount = 0
    private var animEnd: Float = 0
    private var wetEnd: Float = 0         // 最后落下的那个字什么时候干
    static let dry: Float = 5             // 和着色器里的 DRY 一致

    // MARK: 镜头。屏幕 = 纸面 × k + cam

    private(set) var k: CGFloat = 1
    private(set) var cam = CGPoint.zero
    private var inertia = CGPoint.zero
    private struct Flight { let k0, k1: CGFloat; let c0, c1: CGPoint; let t0, dur: Float }
    private var flight: Flight?
    static let minK: CGFloat = 0.14, maxK: CGFloat = 1.8

    // MARK: Metal

    private var queue: MTLCommandQueue!
    private var paperPipe: MTLRenderPipelineState!
    private var glyphPipe: MTLRenderPipelineState!
    private var atlas: Atlas!
    private var materials: MTLBuffer?
    private var matter: MTLTexture?       // 九张材料的纹理
    private var epoch = CACurrentMediaTime()
    private var last: Float = 0
    private var light = SIMD2<Float>(-0.55, -0.83)
    private var lightGoal = SIMD2<Float>(-0.55, -0.83)
    private let motion = CMMotionManager()
    private var level: SIMD2<Float>?      // 手机平常拿着的角度
    /// 画过多少帧。静下来之后这个数不该再涨。
    private(set) var frames = 0

    /// 每块材料漫开了多少：走近的那一块铺满屏幕，其他的还是一块块摆着
    private var flood: [Int: Float] = [:]

    /// 要被点亮的一块（圈选），纸面坐标
    var selection: [CGRect] = [] { didSet { wake() } }
    /// AI 在想：一道光慢慢扫过圈起来的字
    var working = false { didSet { if working != oldValue { wake() } } }
    private var labels: [Int: UILabel] = [:]
    let caret = UIView()
    private var caretAt: CGPoint?
    var keyboard: CGFloat = 0
    private var dragging = false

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
        clearColor = MTLClearColor(red: 1, green: 1, blue: 1, alpha: 1)
        accessibilityIdentifier = "paper"
        setUpMetal()
        setUpGestures()
        caret.isUserInteractionEnabled = false
        caret.layer.cornerRadius = 1.25
        caret.isHidden = true
        addSubview(caret)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (v: PaperView, _) in v.packMaterials(); v.wake() }
    }
    required init(coder: NSCoder) { fatalError() }

    private func setUpMetal() {
        guard let device, let lib = device.makeDefaultLibrary() else { return }
        queue = device.makeCommandQueue()
        func pipe(_ v: String, _ f: String, blend: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: v)
            d.fragmentFunction = lib.makeFunction(name: f)
            let c = d.colorAttachments[0]!
            c.pixelFormat = colorPixelFormat
            if blend {
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        paperPipe = pipe("paperV", "paperF", blend: false)
        glyphPipe = pipe("glyphV", "glyphF", blend: true)
        matter = Matter.load(device, queue)
        glyphScale = UITraitCollection.current.displayScale > 0 ? UITraitCollection.current.displayScale : 3
        atlas = Atlas(device: device, scale: glyphScale)
        packMaterials()
    }

    private var glyphScale: CGFloat = 3
    private var dark: Bool { traitCollection.userInterfaceStyle == .dark }

    /// 这块材料此刻的样子：夜里的书纸是黑的
    func look(_ u: Universe) -> Material {
        let i = Multiverse.materialIndex(u.material)
        return i == 0 && dark ? Multiverse.bookDark : Multiverse.materials[i]
    }

    private func packMaterials() {
        var all = Multiverse.materials
        if dark { all[0] = Multiverse.bookDark }
        let v = all.flatMap(\.packed)
        materials = device?.makeBuffer(bytes: v, length: v.count * MemoryLayout<SIMD4<Float>>.stride)
    }

    // MARK: 排字

    /// 纸上的字变了：没变的字挪到新位置，新写的字是湿的，去掉的字淡下去
    func refresh(_ paper: Paper, tint: [UInt32: Float] = [:], animated: Bool = true) {
        guard atlas != nil else { return }
        board.build(paper)
        let t = now
        let gen = atlas.generation
        var next: [UInt64: Live] = [:]
        next.reserveCapacity(live.count + 64)
        var born = 0, latest = t
        for st in paper.streams {
            let m = Multiverse.materialIndex(st.universe.material), mat = Float(m), gem = Multiverse.materials[m].kind == 7
            let col = board.column(st.id), head = Float(col?.head ?? 0), grow = Float(col?.grow ?? 0)
            var order: Float = 0
            for g in st.segs {
                guard let box = board.box(g.id) else { continue }
                let anchor = g.ink == .title ? SIMD2(Float(box.x), Float(box.y)) : SIMD2(head, 0)
                var lastChar = -1, sub: UInt64 = 0
                for pg in box.layout.glyphs {
                    sub = pg.char == lastChar ? sub + 1 : 0
                    lastChar = pg.char
                    let id = g.ids[pg.char], key = UInt64(id) << 4 | min(sub, 15)
                    let slot = atlas.slot(pg, gem: gem && g.ink == .title)
                    order += 1
                    let to = SIMD2(Float(box.x + pg.x), Float(box.y + pg.y))
                    let ink = tint[id] ?? Float(g.ink.rawValue)
                    var n: Live
                    if let old = live[key] {
                        n = old
                        if simd_distance_squared(old.to, to) > 0.01 {
                            n.from = old.pos(t); n.to = to
                            n.t0 = t; n.dur = animated ? 0.42 : 0
                        }
                    } else {
                        n = Live(from: to, to: to, t0: t + min(0.7, Float(born) * 0.012), dur: animated ? 0.38 : 0, a0: 0, a1: 1,
                                 uv: .zero, page: 0, ink: ink, mat: mat, big: 1, born: -1, seed: 0, anchor: .zero, grow: 0)
                        if animated, g.ink == .mine || g.ink == .ai || ink == 3 { n.born = n.t0; wetEnd = max(wetEnd, n.t0 + Self.dry) }
                        born += 1
                    }
                    n.uv = SIMD2(slot.u, slot.v); n.page = slot.page
                    n.ink = ink; n.mat = mat; n.big = slot.big
                    n.seed = order.truncatingRemainder(dividingBy: 1024); n.anchor = anchor; n.grow = grow
                    latest = max(latest, n.t0 + n.dur)
                    next[key] = n
                }
            }
        }
        if atlas.generation != gen {
            // 字模表刚被清空过：前面排的位置作废，重排一遍
            live = next
            if !regenerating { regenerating = true; refresh(paper, tint: tint, animated: false); regenerating = false }
            return
        }
        if animated {
            for (key, old) in live where next[key] == nil {
                var g = old
                g.from = old.pos(t); g.to = g.from; g.t0 = t; g.dur = 0.34; g.a0 = 1; g.a1 = 0
                ghosts.append(g); latest = max(latest, t + g.dur)
            }
            if ghosts.count > 1500 { ghosts.removeFirst(ghosts.count - 1500) }
        }
        live = next
        animEnd = max(animEnd, latest)
        fillInstances()
        refreshLabels()
        wake()
    }
    private var regenerating = false

    private func fillInstances() {
        var a: [Inst] = []
        a.reserveCapacity(live.count + ghosts.count)
        func put(_ l: Live) {
            a.append(Inst(from: l.from, to: l.to, uv: l.uv, page: l.page, ink: l.ink, t0: l.t0, dur: l.dur, a0: l.a0, a1: l.a1, mat: l.mat, big: l.big,
                          born: l.born, seed: l.seed, ax: l.anchor.x, ay: l.anchor.y, grow: l.grow))
        }
        ghosts.forEach(put)
        live.values.forEach(put)
        instanceCount = a.count
        instances = a.isEmpty ? nil : device?.makeBuffer(bytes: a, length: a.count * MemoryLayout<Inst>.stride)
    }

    /// 全静了：把动画收干净，时钟归零
    private func settle() {
        ghosts = []
        for key in live.keys {
            live[key]!.from = live[key]!.to
            live[key]!.t0 = 0; live[key]!.dur = 0; live[key]!.a0 = 1; live[key]!.a1 = 1; live[key]!.born = -1
        }
        epoch = CACurrentMediaTime(); last = 0; animEnd = 0; wetEnd = 0
        fillInstances()
    }

    // MARK: 镜头

    func world(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - cam.x) / k, y: (p.y - cam.y) / k) }
    func screen(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * k + cam.x, y: p.y * k + cam.y) }

    /// 让纸面上的 p 出现在屏幕的 at 处
    func fly(to p: CGPoint, k nk: CGFloat, at: CGPoint? = nil, animated: Bool = true) {
        let c = at ?? CGPoint(x: bounds.midX, y: bounds.midY)
        let target = CGPoint(x: c.x - p.x * nk, y: c.y - p.y * nk)
        inertia = .zero
        if animated {
            flight = Flight(k0: k, k1: nk, c0: cam, c1: target, t0: now, dur: 0.55)
        } else {
            k = nk; cam = target; flight = nil
            if nk > 0.75, let c = nearestColumn(to: p) { flood = [c.id: 1] }
        }
        wake()
    }

    func shift(dy: CGFloat) {
        let base = flight.map { ($0.k1, $0.c1) } ?? (k, cam)
        inertia = .zero
        flight = Flight(k0: k, k1: base.0, c0: cam, c1: CGPoint(x: base.1.x, y: base.1.y + dy), t0: now, dur: 0.32)
        wake()
    }

    /// 看全部：把整张纸放进屏幕
    func showAll() {
        guard var r = board.columns.first?.rect else { return }
        for c in board.columns { r = r.union(c.piece(far: 1)) }
        r = r.insetBy(dx: -40, dy: -90)
        fly(to: CGPoint(x: r.midX, y: r.midY), k: min(0.5, max(Self.minK, min(bounds.width / r.width, bounds.height / r.height))))
    }

    /// 屏幕中央最近的一栏
    func nearestColumn(to p: CGPoint? = nil) -> Board.Column? {
        let c = p ?? world(CGPoint(x: bounds.midX, y: bounds.midY))
        func d(_ r: CGRect) -> CGFloat { hypot(max(r.minX - c.x, 0, c.x - r.maxX), max(r.minY - c.y, 0, c.y - r.maxY)) }
        return board.columns.min { d($0.rect) < d($1.rect) }
    }

    private var visibleWorld: CGRect {
        let a = world(.zero), b = world(CGPoint(x: bounds.width, y: bounds.height))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    // MARK: 光标

    func showCaret(_ p: CGPoint?, color: UIColor = .systemRed) {
        caretAt = p
        caret.isHidden = p == nil
        caret.backgroundColor = color
        caret.layer.removeAllAnimations()
        if p != nil {
            let b = CABasicAnimation(keyPath: "opacity")
            b.fromValue = 1; b.toValue = 0.1; b.duration = 0.55; b.autoreverses = true; b.repeatCount = .infinity
            b.beginTime = CACurrentMediaTime() + 0.5
            caret.layer.add(b, forKey: "blink")
        }
        placeCaret()
    }

    private func placeCaret() {
        guard let c = caretAt else { return }
        let s = screen(c)
        caret.frame = CGRect(x: s.x - 1.25, y: s.y + 5 * k, width: 2.5, height: 25 * k)
    }

    /// 光标被键盘挡住时才动镜头
    func revealCaret() {
        guard let c = caretAt else { return }
        let base = flight?.c1 ?? cam, kk = flight?.k1 ?? k
        let y = c.y * kk + base.y, low = bounds.height - keyboard - 110, high = safeAreaInsets.top + 40
        if y > low { shift(dy: low - y) } else if y < high { shift(dy: high - y) }
    }

    // MARK: 远看时的题目

    private func refreshLabels() {
        let ids = Set(board.columns.map(\.id))
        for (id, l) in labels where !ids.contains(id) { l.removeFromSuperview(); labels[id] = nil }
        for c in board.columns {
            // 有题目的，题目自己会变大；没题目的，用第一句顶上
            guard c.head == 0 else { labels[c.id]?.removeFromSuperview(); labels[c.id] = nil; continue }
            let l = labels[c.id] ?? {
                let l = UILabel(); l.numberOfLines = 2; l.textAlignment = .center
                l.alpha = 0; addSubview(l); labels[c.id] = l; return l
            }()
            let m = look(c.universe)
            l.text = c.title
            l.font = Multiverse.face(c.universe.face).font(15)
            l.textColor = UIColor(Material.color(m.mine))
        }
        placeLabels()
    }

    private func placeLabels() {
        let a = max(0, min(1, (0.55 - k) / 0.12))
        for c in board.columns {
            guard let l = labels[c.id] else { continue }
            l.alpha = a
            guard a > 0 else { continue }
            let p = screen(CGPoint(x: c.rect.midX, y: c.rect.midY))
            let w = c.rect.width * k
            l.bounds = CGRect(x: 0, y: 0, width: w, height: 60)
            l.center = p
        }
    }

    // MARK: 绘制

    /// 有东西在动才画；全静下来就停，屏幕上什么都不算
    func wake() { if isPaused, window != nil { last = now; isPaused = false } }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { isPaused = false } else { isPaused = true }
        watchTilt(window != nil)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        wake()
    }

    // MARK: 光

    /// 手机歪一下，高光跟着走一下就停；拿稳了什么都不画
    private func watchTilt(_ on: Bool) {
        guard on, motion.isDeviceMotionAvailable, !UIAccessibility.isReduceMotionEnabled else { motion.stopDeviceMotionUpdates(); return }
        motion.deviceMotionUpdateInterval = 1 / 20
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let g = m?.gravity else { return }
            let now = SIMD2(Float(g.x), Float(-g.y))
            let base = self.level ?? now
            self.level = base + (now - base) * 0.01           // 慢慢认出平常的拿法
            guard !ProcessInfo.processInfo.isLowPowerModeEnabled,
                  ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue else { return }
            let goal = simd_normalize(SIMD2<Float>(-0.55, -0.83) + (now - base) * 1.8)
            if simd_distance(goal, self.lightGoal) > (self.isPaused ? 0.14 : 0.01) { self.lightGoal = goal; self.wake() }
        }
    }

    func draw(in view: MTKView) {
        guard paperPipe != nil, glyphPipe != nil, atlas != nil, bounds.width > 0 else { isPaused = true; return }
        let t = now, dt = CGFloat(min(0.05, max(0, t - last)))
        last = t
        let hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        var busy = dragging
        if let f = flight {
            let p = min(1, CGFloat((t - f.t0) / f.dur)), e = 1 - pow(1 - p, 3)
            k = f.k0 * pow(f.k1 / f.k0, e)
            // 以不动点插值，缩放时画面不会乱飘
            if abs(f.k1 - f.k0) > 0.001 {
                let u = (k - f.k0) / (f.k1 - f.k0)
                cam = CGPoint(x: f.c0.x + (f.c1.x - f.c0.x) * u, y: f.c0.y + (f.c1.y - f.c0.y) * u)
            } else { cam = CGPoint(x: f.c0.x + (f.c1.x - f.c0.x) * e, y: f.c0.y + (f.c1.y - f.c0.y) * e) }
            if p >= 1 { k = f.k1; cam = f.c1; flight = nil }
            busy = true
        } else if hypot(inertia.x, inertia.y) > 8 {
            cam.x += inertia.x * dt; cam.y += inertia.y * dt
            let d = CGFloat(exp(-Double(dt) * 2.1))
            inertia.x *= d; inertia.y *= d
            busy = true
            if hypot(inertia.x, inertia.y) <= 8 { inertia = .zero; align() }
        }
        light += (lightGoal - light) * Float(1 - exp(-Double(dt) * 7))
        if simd_distance(light, lightGoal) < 0.004 { light = lightGoal } else { busy = true }
        busy = busy || t < animEnd

        // 眼前这一块材料漫开，铺满屏幕
        let here = k > 0.75 ? nearestColumn().flatMap { $0.rect.insetBy(dx: -20, dy: -60).intersects(visibleWorld) ? $0.id : nil } : nil
        for c in board.columns {
            let to: Float = c.id == here ? 1 : 0, from = flood[c.id] ?? 0
            guard from != to else { continue }
            let step = Float(dt) / 0.7
            flood[c.id] = from < to ? min(to, from + step) : max(to, from - step)
            busy = true
        }

        // 只是在等墨干，或者 AI 在想，一秒画三十张就够；手上在动才用足
        let slow = !busy && (t < wetEnd || working)
        let fps = slow ? 30 : hot || ProcessInfo.processInfo.isLowPowerModeEnabled ? 60 : 120
        if preferredFramesPerSecond != fps { preferredFramesPerSecond = fps }
        busy = busy || slow

        if !busy {
            settle()
            let s = window?.screen.scale ?? 3     // 停在整像素上，字最清楚
            cam = CGPoint(x: (cam.x * s).rounded() / s, y: (cam.y * s).rounded() / s)
        }
        placeCaret(); placeLabels()
        // 最后这一张没画上去就不能停，不然屏幕会停在半路上
        let drawn = render(t: busy ? t : 0)
        if !busy, drawn { isPaused = true }
        desk?.cameraMoved(k: k, empty: !board.columns.contains { $0.rect.intersects(visibleWorld) }, still: !busy)
    }

    /// 画一张；屏幕还没腾出地方时返回 false，下一次再画
    private func render(t: Float) -> Bool {
        guard let drawable = currentDrawable, let pass = currentRenderPassDescriptor, let cb = queue.makeCommandBuffer() else { return false }
        frames += 1
        let f = { (v: CGFloat) in Float(v) }
        var u = [SIMD4<Float>](repeating: .zero, count: 8)
        u[0] = SIMD4(f(bounds.width), f(bounds.height), f(cam.x), f(cam.y))
        u[1] = SIMD4(f(k), t, working ? (t / 1.9).truncatingRemainder(dividingBy: 1) : -1, f(contentScaleFactor))
        u[2] = SIMD4(light.x, light.y, dark ? 1 : 0, 0)
        u[3] = SIMD4(f(Atlas.cellPt), Float(atlas.cell) / Float(Atlas.side), f(Atlas.padX), f(Atlas.base))

        // 材料：先铺漫开的那张，再放一块块的。看不见的不交
        func put(_ r: CGRect, _ m: Int, flood: Bool) {
            let o = screen(r.origin)
            u.append(SIMD4(f(o.x), f(o.y), f(r.width * k), f(r.height * k)))
            u.append(SIMD4(Float(m), flood ? 1 : 0, Multiverse.materials[m].thick, 0))
        }
        let view = visibleWorld.insetBy(dx: -60 / k, dy: -60 / k), reach = hypot(bounds.width, bounds.height) / k + 100
        let q = max(0, min(1, (k - 0.34) / 0.26)), far = 1 - q * q * (3 - 2 * q)      // 和着色器里同一条曲线
        let shown = board.columns.filter { $0.piece(far: far).intersects(view) || (flood[$0.id] ?? 0) > 0 }.suffix(80)
        for c in shown.sorted(by: { flood[$0.id] ?? 0 < flood[$1.id] ?? 0 }) {
            guard let a = flood[c.id], a > 0 else { continue }
            let e = CGFloat(a * a * (3 - 2 * a)) * reach
            put(c.piece(far: far).insetBy(dx: -e, dy: -e), Multiverse.materialIndex(c.universe.material), flood: true)
        }
        for c in shown { put(c.piece(far: far), Multiverse.materialIndex(c.universe.material), flood: false) }
        let sel = selection.prefix(3)
        for (i, r) in sel.enumerated() {
            let o = screen(r.origin)
            u[5 + i] = SIMD4(f(o.x), f(o.y), f(r.width * k), f(r.height * k))
        }
        u[4] = SIMD4(Float((u.count - 8) / 2), Float(sel.count), f(glyphScale), 0)
        guard let ub = device?.makeBuffer(bytes: u, length: u.count * MemoryLayout<SIMD4<Float>>.stride) else { return false }

        atlas.upload(cb)
        guard let e = cb.makeRenderCommandEncoder(descriptor: pass) else { return false }
        e.setVertexBuffer(ub, offset: 0, index: 1); e.setFragmentBuffer(ub, offset: 0, index: 1)
        e.setVertexBuffer(materials, offset: 0, index: 2); e.setFragmentBuffer(materials, offset: 0, index: 2)
        e.setFragmentTexture(matter, index: 2)
        e.setRenderPipelineState(paperPipe)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if let instances, instanceCount > 0 {
            e.setRenderPipelineState(glyphPipe)
            e.setVertexBuffer(instances, offset: 0, index: 0)
            e.setFragmentTexture(atlas.texture, index: 0); e.setFragmentTexture(atlas.bigTexture, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instanceCount)
        }
        e.endEncoding()
        cb.present(drawable)
        cb.commit()
        return true
    }

    /// 停下来时，如果差一点就对正一栏，轻轻靠过去
    private func align() {
        guard k > 0.8, k < 1.25, let c = nearestColumn() else { return }
        let off = bounds.midX - (c.rect.midX * k + cam.x)
        if abs(off) > 0.5, abs(off) < 70 {
            flight = Flight(k0: k, k1: k, c0: cam, c1: CGPoint(x: cam.x + off, y: cam.y), t0: now, dur: 0.4)
        }
    }

    // MARK: 手势

    private func setUpGestures() {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(onPan))
        pan.maximumNumberOfTouches = 2
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(onPinch))
        let tap = UITapGestureRecognizer(target: self, action: #selector(onTap))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(onHold))
        hold.minimumPressDuration = 0.32
        for g in [pan, pinch, tap, hold] as [UIGestureRecognizer] {
            g.cancelsTouchesInView = false; g.delaysTouchesEnded = false; g.delegate = self
            addGestureRecognizer(g)
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool {
        (g is UIPanGestureRecognizer && o is UIPinchGestureRecognizer) || (g is UIPinchGestureRecognizer && o is UIPanGestureRecognizer)
    }

    private var axis: CGPoint = CGPoint(x: 1, y: 1)

    @objc private func onPan(_ g: UIPanGestureRecognizer) {
        let d = g.translation(in: self), v = g.velocity(in: self)
        switch g.state {
        case .began:
            flight = nil; inertia = .zero
            // 顺着读的时候锁住左右，字不会歪出去
            dragging = true
            axis = k > 0.8 && k < 1.25 && abs(v.y) > abs(v.x) * 1.8 ? CGPoint(x: 0, y: 1) : CGPoint(x: 1, y: 1)
            desk?.startedReading()
        case .changed:
            cam.x += d.x * axis.x; cam.y += d.y * axis.y
            g.setTranslation(.zero, in: self)
        case .ended, .cancelled, .failed:
            dragging = false
            inertia = CGPoint(x: v.x * axis.x, y: v.y * axis.y)
            if hypot(inertia.x, inertia.y) <= 8 { inertia = .zero; align() }
        default: break
        }
        wake()
    }

    @objc private func onPinch(_ g: UIPinchGestureRecognizer) {
        guard g.state == .began || g.state == .changed, g.numberOfTouches >= 2 else { return }
        flight = nil; inertia = .zero
        if g.state == .began { desk?.startedReading() }
        let c = g.location(in: self), n = min(Self.maxK, max(Self.minK, k * g.scale)), r = n / k
        cam = CGPoint(x: c.x - (c.x - cam.x) * r, y: c.y - (c.y - cam.y) * r)
        k = n
        g.scale = 1
        wake()
    }

    @objc private func onTap(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self), w = world(p)
        if k < 0.55 {
            // 远看时点一下是飞过去
            if let c = nearestColumn(to: w), c.rect.insetBy(dx: -80, dy: -140).contains(w) {
                fly(to: CGPoint(x: c.rect.midX, y: min(max(w.y, c.rect.minY + 200), max(c.rect.minY + 200, c.rect.maxY - 100))), k: 1)
            } else { fly(to: w, k: 1) }
            return
        }
        desk?.tapped(w)
    }

    @objc private func onHold(_ g: UILongPressGestureRecognizer) {
        guard k >= 0.55 else { return }
        let w = world(g.location(in: self))
        switch g.state {
        case .began: desk?.held(w)
        case .changed: desk?.circled(to: w)
        case .ended, .cancelled: desk?.released()
        default: break
        }
    }

    // MARK: 旁白

    private var spoken: [Int: PaperElement] = [:]     // 系统不会替我们留着，得自己拿住

    override var accessibilityElements: [Any]? {
        get {
            let ids = Set(board.boxes.map(\.seg))
            spoken = spoken.filter { ids.contains($0.key) }
            return board.boxes.map { b in
                let e = spoken[b.seg] ?? PaperElement(accessibilityContainer: self)
                spoken[b.seg] = e
                let r = CGRect(origin: screen(b.rect.origin), size: CGSize(width: b.rect.width * k, height: b.rect.height * k))
                e.accessibilityFrameInContainerSpace = r
                e.accessibilityLabel = desk?.text(of: b.seg)
                e.accessibilityTraits = b.ink == .title ? .header : .staticText
                e.accessibilityIdentifier = ["print", "mine", "title", "ai"][b.ink.rawValue]
                e.open = { [weak self] in self?.desk?.tapped(CGPoint(x: b.rect.minX + 4, y: b.rect.maxY - 6)) }
                return e as Any
            } + (desk?.penElement.map { [$0 as Any] } ?? [])
        }
        set {}
    }
}

final class PaperElement: UIAccessibilityElement {
    var open: (() -> Void)?
    override func accessibilityActivate() -> Bool { open?(); return open != nil }
}

/// 材料的纹理：每种两张图，合成一张四通道的，放进同一叠里
enum Matter {
    static let names = ["paper", "xuan", "indigo", "stone", "silk", "brass", "lacquer", "black", "leaf"]
    static let side = 1024

    /// 九张都在内存里备齐，再由 GPU 按顺序拷进纹理、做缩小版。
    /// 从几个线程直接写同一张纹理，偶尔会有一段没写到，纸上就露出一格格的白块。
    static func load(_ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray; d.pixelFormat = .rgba8Unorm
        d.width = side; d.height = side; d.arrayLength = names.count; d.mipmapLevelCount = 11
        d.usage = .shaderRead; d.storageMode = .private
        let one = side * side * 4
        guard let t = device.makeTexture(descriptor: d),
              let buf = device.makeBuffer(length: one * names.count, options: .storageModeShared) else { return nil }
        let base = UnsafeMutableRawBufferPointer(start: buf.contents(), count: buf.length)
        DispatchQueue.concurrentPerform(iterations: names.count) { i in
            fill(i, UnsafeMutableRawBufferPointer(rebasing: base[i * one..<(i + 1) * one]))
        }
        guard let cb = queue.makeCommandBuffer(), let b = cb.makeBlitCommandEncoder() else { return nil }
        for i in names.indices {
            b.copy(from: buf, sourceOffset: i * one, sourceBytesPerRow: side * 4, sourceBytesPerImage: one,
                   sourceSize: MTLSize(width: side, height: side, depth: 1),
                   to: t, destinationSlice: i, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        }
        b.generateMipmaps(for: t)
        b.endEncoding(); cb.commit()
        return t
    }

    /// 第 i 种材料的像素：前三个数是起伏和光泽，第四个是颜色的深浅
    static func fill(_ i: Int, _ out: UnsafeMutableRawBufferPointer) {
        guard let g = pixels("matter-\(names[i])-g"), let tone = pixels("matter-\(names[i])-t") else { return }
        g.withUnsafeBytes { a in tone.withUnsafeBytes { b in
            out.copyMemory(from: a)
            var p = 3
            while p < out.count { out[p] = b[p - 3]; p += 4 }
        } }
    }

    /// 原样取出像素：不做颜色换算，里面存的是起伏不是颜色
    static func pixels(_ name: String) -> [UInt8]? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "jpg"), let s = CGImageSourceCreateWithURL(u as CFURL, nil),
              let i = CGImageSourceCreateImageAtIndex(s, 0, nil), i.width == side, i.height == side else { return nil }
        var p = [UInt8](repeating: 0, count: side * side * 4)
        let ok = p.withUnsafeMutableBytes { raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                    space: i.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            c.interpolationQuality = .none
            c.draw(i, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return ok ? p : nil
    }
}
