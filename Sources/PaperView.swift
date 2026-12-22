import MetalKit
import UIKit
import CoreMotion

/// 纸本身：镜头、手势、液面和每个字的动画。不懂“写作”和“AI”，那些在 Desk 里。
final class PaperView: MTKView, MTKViewDelegate, UIGestureRecognizerDelegate {
    weak var desk: Desk?

    // MARK: 字

    private struct Live {
        var from: SIMD2<Float>, to: SIMD2<Float>
        var t0: Float, dur: Float
        var a0: Float, a1: Float
        var uv: SIMD2<Float>, page: Float
        var ink: Float, mat: Float, adv: Float
        func pos(_ now: Float) -> SIMD2<Float> {
            guard dur > 0 else { return to }
            let t = min(1, max(0, (now - t0) / dur)), e = 1 - (1 - t) * (1 - t) * (1 - t)
            return from + (to - from) * e
        }
    }
    private struct Inst {
        var from: SIMD2<Float>, to: SIMD2<Float>, uv: SIMD2<Float>
        var page: Float, ink: Float, t0: Float, dur: Float, a0: Float, a1: Float, mat: Float, adv: Float
    }
    private struct Ripple { var x: Float, y: Float, t: Float, power: Float }

    private(set) var board = Board()
    private var live: [UInt64: Live] = [:]
    private var ghosts: [Live] = []
    private var instances: MTLBuffer?
    private var instanceCount = 0
    private var animEnd: Float = 0
    private var ripples: [Ripple] = []

    // MARK: 镜头。屏幕 = 纸面 × k + cam

    private(set) var k: CGFloat = 1
    private(set) var cam = CGPoint.zero
    private var inertia = CGPoint.zero
    private struct Flight { let k0, k1: CGFloat; let c0, c1: CGPoint; let t0, dur: Float }
    private var flight: Flight?
    static let minK: CGFloat = 0.14, maxK: CGFloat = 1.8

    // MARK: 手指

    private var finger = CGPoint(x: -999, y: -999)
    private var fingerVel = SIMD2<Float>.zero
    private var press: Float = 0
    private var touching = false

    // MARK: Metal

    private var queue: MTLCommandQueue!
    private var paperPipe: MTLRenderPipelineState!
    private var glyphPipe: MTLRenderPipelineState!
    private var deepPipe: MTLRenderPipelineState!
    private var dropPipe: MTLRenderPipelineState!
    private var deepTex: MTLTexture?      // 水底的光，三分之一大小就够，玻璃从这里取色去折
    private var lensPipe: MTLRenderPipelineState!
    private var sceneTex: MTLTexture?     // 手指按着时，先把整屏画到这里，再透过那滴玻璃看
    private var dropTex: MTLTexture?      // 每个字脚下的水连成的高度图
    private var atlas: Atlas!
    private var materials: MTLBuffer?
    private var epoch = CACurrentMediaTime()
    private var last: Float = 0
    private var phase: Float = 0          // 水流到哪了；只有在动的时候才往前走
    private var light = SIMD2<Float>(-0.55, -0.83)
    private var lightGoal = SIMD2<Float>(-0.55, -0.83)
    private let motion = CMMotionManager()
    private var level: SIMD2<Float>?      // 手机平常拿着的角度
    private var blob = GlassDrop()
    private var panning = false
    /// 画过多少帧。静下来之后这个数不该再涨。
    private(set) var frames = 0

    /// 每个宇宙漫开了多少：走近的那一栏铺满屏幕，其他的缩回字底下
    private var flood: [Int: Float] = [:]

    /// 要被点亮的一块（圈选），纸面坐标
    var selection: [CGRect] = [] { didSet { wake() } }
    private var labels: [Int: UILabel] = [:]
    let caret = UIView()
    private var caretAt: CGPoint?
    var keyboard: CGFloat = 0
    private var longPressing = false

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
        func pipe(_ v: String, _ f: String, blend: Bool, add: Bool = false) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: v)
            d.fragmentFunction = lib.makeFunction(name: f)
            let c = d.colorAttachments[0]!
            c.pixelFormat = add ? .rgba16Float : colorPixelFormat
            if blend {
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
                c.destinationRGBBlendFactor = add ? .one : .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = add ? .one : .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        paperPipe = pipe("paperV", "paperF", blend: false)
        glyphPipe = pipe("glyphV", "glyphF", blend: true)
        deepPipe = pipe("paperV", "deepF", blend: false)
        lensPipe = pipe("paperV", "lensF", blend: false)
        dropPipe = pipe("dropV", "dropF", blend: true, add: true)
        atlas = Atlas(device: device, scale: UITraitCollection.current.displayScale > 0 ? UITraitCollection.current.displayScale : 3)
        packMaterials()
    }

    private var dark: Bool { traitCollection.userInterfaceStyle == .dark }

    private func packMaterials() {
        var all = Multiverse.materials
        if dark { all[0] = Multiverse.plainDark }
        let v = all.flatMap(\.packed)
        materials = device?.makeBuffer(bytes: v, length: v.count * MemoryLayout<SIMD4<Float>>.stride)
    }

    // MARK: 排字

    /// 纸上的字变了：没变的字游到新位置，新字从水下浮上来，去掉的字沉下去
    func refresh(_ paper: Paper, tint: [UInt32: Float] = [:], animated: Bool = true) {
        guard atlas != nil else { return }
        board.build(paper)
        let t = now
        let gen = atlas.generation
        var next: [UInt64: Live] = [:]
        next.reserveCapacity(live.count + 64)
        var born = 0, latest = t
        for st in paper.streams {
            let mat = Float(Multiverse.materialIndex(st.universe.material))
            for g in st.segs {
                guard let box = board.box(g.id) else { continue }
                var lastChar = -1, sub: UInt64 = 0
                for pg in box.layout.glyphs {
                    sub = pg.char == lastChar ? sub + 1 : 0
                    lastChar = pg.char
                    let id = g.ids[pg.char], key = UInt64(id) << 4 | min(sub, 15)
                    let slot = atlas.slot(pg)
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
                                 uv: .zero, page: 0, ink: ink, mat: mat, adv: 20)
                        born += 1
                    }
                    n.uv = SIMD2(slot.u, slot.v); n.page = slot.page
                    n.ink = ink; n.mat = mat; n.adv = Float(pg.adv)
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
            a.append(Inst(from: l.from, to: l.to, uv: l.uv, page: l.page, ink: l.ink, t0: l.t0, dur: l.dur, a0: l.a0, a1: l.a1, mat: l.mat, adv: l.adv))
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
            live[key]!.t0 = 0; live[key]!.dur = 0; live[key]!.a0 = 1; live[key]!.a1 = 1
        }
        ripples = []
        epoch = CACurrentMediaTime(); last = 0; animEnd = 0
        fillInstances()
    }

    func ripple(at p: CGPoint, power: Float) {
        guard ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue else { return }
        ripples.removeAll { now - $0.t > 2.4 }
        if ripples.count >= 8 { ripples.removeFirst() }
        ripples.append(Ripple(x: Float(p.x), y: Float(p.y), t: now, power: power))
        wake()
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
        } else { k = nk; cam = target; flight = nil }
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
        for c in board.columns { r = r.union(c.rect) }
        r = r.insetBy(dx: -60, dy: -120)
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
            let l = labels[c.id] ?? {
                let l = UILabel(); l.numberOfLines = 2; l.textAlignment = .center
                l.alpha = 0; addSubview(l); labels[c.id] = l; return l
            }()
            let m = c.universe.material == "plain" && dark ? Multiverse.plainDark : Multiverse.materials[Multiverse.materialIndex(c.universe.material)]
            l.text = c.title.replacingOccurrences(of: " · ", with: "\n")
            l.font = Multiverse.face(c.universe.face).font(17)
            l.textColor = UIColor(Material.color(m.base))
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
            let w = max(90, c.rect.width * k)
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
        func make(_ f: MTLPixelFormat, _ div: CGFloat, mips: Bool) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(8, Int(size.width / div)), height: max(8, Int(size.height / div)), mipmapped: mips)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
            return device?.makeTexture(descriptor: d)
        }
        deepTex = make(colorPixelFormat, 3, mips: true)
        dropTex = make(.rgba16Float, 2, mips: false)
        sceneTex = make(colorPixelFormat, 1, mips: false)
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
        let fps = hot || ProcessInfo.processInfo.isLowPowerModeEnabled ? 60 : 120
        if preferredFramesPerSecond != fps { preferredFramesPerSecond = fps }

        var busy = touching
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
        let want: Float = touching ? 1 : 0
        press += (want - press) * Float(1 - exp(-Double(dt) * (touching ? 16 : 7)))
        if abs(want - press) < 0.004 { press = want } else { busy = true }
        fingerVel *= Float(exp(-Double(dt) * 9))
        light += (lightGoal - light) * Float(1 - exp(-Double(dt) * 7))
        if simd_distance(light, lightGoal) < 0.004 { light = lightGoal } else { busy = true }
        phase += Float(dt) * 0.05
        if blob.step(finger: finger, on: touching && !panning, dt: dt) { busy = true }
        ripples.removeAll { t - $0.t > 2.4 }
        busy = busy || !ripples.isEmpty || t < animEnd

        // 眼前这一栏的宇宙漫开
        let here = k > 0.75 ? nearestColumn().flatMap { $0.rect.insetBy(dx: -20, dy: -60).intersects(visibleWorld) ? $0.id : nil } : nil
        for c in board.columns {
            let to: Float = c.id == here && c.universe.material != "plain" ? 1 : 0, from = flood[c.id] ?? 0
            guard from != to else { continue }
            let step = Float(dt) / 0.7
            flood[c.id] = from < to ? min(to, from + step) : max(to, from - step)
            busy = true
        }

        if !busy {
            settle()
            let s = window?.screen.scale ?? 3     // 停在整像素上，字最清楚
            cam = CGPoint(x: (cam.x * s).rounded() / s, y: (cam.y * s).rounded() / s)
        }
        placeCaret(); placeLabels()
        render(t: busy ? t : 0)
        if !busy { isPaused = true }
        desk?.cameraMoved(k: k, empty: !board.columns.contains { $0.rect.intersects(visibleWorld) }, still: !busy)
    }

    private func render(t: Float) {
        guard let deepTex, let dropTex, let drawable = currentDrawable, let pass = currentRenderPassDescriptor, let cb = queue.makeCommandBuffer() else { return }
        frames += 1
        let f = { (v: CGFloat) in Float(v) }
        var u = [SIMD4<Float>](repeating: .zero, count: 36)
        u[0] = SIMD4(f(bounds.width), f(bounds.height), f(cam.x), f(cam.y))
        u[1] = SIMD4(f(k), t, press, 1)
        u[2] = SIMD4(f(finger.x), f(finger.y), fingerVel.x, fingerVel.y)
        u[3] = SIMD4(f(Atlas.cellPt), Float(atlas.cell) / Float(Atlas.side), f(Atlas.padX), f(Atlas.base))
        for (i, r) in ripples.prefix(8).enumerated() { u[5 + i] = SIMD4(r.x, r.y, r.t, r.power) }
        let view = visibleWorld.insetBy(dx: -140, dy: -140)
        var pools = 0
        for c in board.columns.sorted(by: { flood[$0.id] ?? 0 < flood[$1.id] ?? 0 }).suffix(64) where pools < 8 {
            let m = Multiverse.materialIndex(c.universe.material)
            guard m > 0 else { continue }
            let r = c.rect.insetBy(dx: -64, dy: -72)
            guard r.intersects(view) || (flood[c.id] ?? 0) > 0 else { continue }
            let o = screen(r.origin)
            u[13 + pools * 2] = SIMD4(f(o.x), f(o.y), f(r.width * k), f(r.height * k))
            u[14 + pools * 2] = SIMD4(Float(m), { $0 * $0 * (3 - 2 * $0) }(flood[c.id] ?? 0), 0, 0)
            pools += 1
        }
        u[4] = SIMD4(Float(min(8, ripples.count)), Float(pools), f(contentScaleFactor), f((cam.x + cam.y) * 0.008))
        let sel = selection.prefix(3)
        u[29] = SIMD4(Float(sel.count), 0, 0, 0)
        for (i, r) in sel.enumerated() {
            let o = screen(r.origin)
            u[30 + i] = SIMD4(f(o.x), f(o.y), f(r.width * k), f(r.height * k))
        }
        let clear = UIAccessibility.isReduceTransparencyEnabled ? Float(0.92) : 0.5
        u[33] = SIMD4(light.x, light.y, phase, clear)
        u[34] = SIMD4(f(blob.p.x), f(blob.p.y), f(blob.size / 2), 0)
        u[35] = SIMD4(f(blob.q.x), f(blob.q.y), f(blob.tail / 2), 0)
        atlas.updateMips(cb)
        let bytes = u.count * MemoryLayout<SIMD4<Float>>.stride

        // 一：水底的光
        let p1 = MTLRenderPassDescriptor()
        p1.colorAttachments[0].texture = deepTex
        p1.colorAttachments[0].loadAction = .dontCare; p1.colorAttachments[0].storeAction = .store
        guard let e1 = cb.makeRenderCommandEncoder(descriptor: p1) else { return }
        e1.setRenderPipelineState(deepPipe)
        e1.setVertexBytes(u, length: bytes, index: 1); e1.setFragmentBytes(u, length: bytes, index: 1)
        e1.setFragmentBuffer(materials, offset: 0, index: 2)
        e1.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e1.endEncoding()
        if let b = cb.makeBlitCommandEncoder() { b.generateMipmaps(for: deepTex); b.endEncoding() }

        // 二：每个字脚下的水，叠成一张高度图
        let p2 = MTLRenderPassDescriptor()
        p2.colorAttachments[0].texture = dropTex
        p2.colorAttachments[0].loadAction = .clear; p2.colorAttachments[0].storeAction = .store
        p2.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let e2 = cb.makeRenderCommandEncoder(descriptor: p2) else { return }
        if let instances, instanceCount > 0, k > 0.3 {
            e2.setRenderPipelineState(dropPipe)
            e2.setVertexBuffer(instances, offset: 0, index: 0)
            e2.setVertexBytes(u, length: bytes, index: 1)
            e2.setVertexBuffer(materials, offset: 0, index: 2)
            e2.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instanceCount)
        }
        e2.endEncoding()

        // 三：玻璃，然后是字。手指按着时先画到一边
        let screenTex = pass.colorAttachments[0].texture
        let lens = blob.size > 1 && sceneTex != nil
        if lens { pass.colorAttachments[0].texture = sceneTex; pass.colorAttachments[0].storeAction = .store }
        guard let e = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
        e.setVertexBytes(u, length: bytes, index: 1)
        e.setFragmentBytes(u, length: bytes, index: 1)
        e.setVertexBuffer(materials, offset: 0, index: 2)
        e.setFragmentBuffer(materials, offset: 0, index: 2)
        e.setRenderPipelineState(paperPipe)
        e.setFragmentTexture(deepTex, index: 0)
        e.setFragmentTexture(dropTex, index: 1)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if let instances, instanceCount > 0 {
            e.setRenderPipelineState(glyphPipe)
            e.setVertexBuffer(instances, offset: 0, index: 0)
            e.setFragmentTexture(atlas.texture, index: 0)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instanceCount)
        }
        e.endEncoding()

        // 四：透过手指底下那滴玻璃看
        if lens {
            pass.colorAttachments[0].texture = screenTex
            guard let e4 = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
            e4.setRenderPipelineState(lensPipe)
            e4.setVertexBytes(u, length: bytes, index: 1); e4.setFragmentBytes(u, length: bytes, index: 1)
            e4.setFragmentTexture(sceneTex, index: 0)
            e4.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e4.endEncoding()
        }
        cb.present(drawable)
        cb.commit()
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
            axis = k > 0.8 && k < 1.25 && abs(v.y) > abs(v.x) * 1.8 ? CGPoint(x: 0, y: 1) : CGPoint(x: 1, y: 1)
            panning = true
            desk?.startedReading()
        case .changed:
            cam.x += d.x * axis.x; cam.y += d.y * axis.y
            g.setTranslation(.zero, in: self)
        case .ended, .cancelled, .failed:
            panning = false
            inertia = CGPoint(x: v.x * axis.x, y: v.y * axis.y)
            if hypot(inertia.x, inertia.y) <= 8 { inertia = .zero; align() }
        default: break
        }
        wake()
    }

    @objc private func onPinch(_ g: UIPinchGestureRecognizer) {
        guard g.state == .began || g.state == .changed, g.numberOfTouches >= 2 else { return }
        flight = nil; inertia = .zero
        if g.state == .began { panning = true; desk?.startedReading() }
        let c = g.location(in: self), n = min(Self.maxK, max(Self.minK, k * g.scale)), r = n / k
        cam = CGPoint(x: c.x - (c.x - cam.x) * r, y: c.y - (c.y - cam.y) * r)
        k = n
        g.scale = 1
        wake()
    }

    @objc private func onTap(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self), w = world(p)
        ripple(at: w, power: 9)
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
        case .began: ripple(at: w, power: 12); desk?.held(w)
        case .changed: desk?.circled(to: w)
        case .ended, .cancelled: desk?.released()
        default: break
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        finger = t.location(in: self); fingerVel = .zero; touching = true
        wake()
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        let p = t.location(in: self), q = t.previousLocation(in: self)
        fingerVel += SIMD2(Float(p.x - q.x), Float(p.y - q.y)) * 22
        finger = p
        wake()
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { lift(event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { lift(event) }
    private func lift(_ e: UIEvent?) {
        let left = e?.allTouches?.contains { $0.phase == .began || $0.phase == .moved || $0.phase == .stationary } ?? false
        if !left { touching = false; panning = false }
        wake()
    }

    // MARK: 旁白和测试用

    #if DEBUG
    /// 测试截图用：假装手指停在某处
    func pretendTouch(_ p: CGPoint) { finger = p; touching = true; ripple(at: world(CGPoint(x: p.x, y: p.y + 260)), power: 14) }

    /// 把系统玻璃和自己画的摆在同一片水底上，截图对着看
    func compareWithSystem() {
        for (i, st) in [UIGlassEffect.Style.regular, .clear].enumerated() {
            let v = UIVisualEffectView(effect: UIGlassEffect(style: st))
            v.cornerConfiguration = .corners(radius: 24)
            v.frame = CGRect(x: 24, y: 590 + CGFloat(i) * 78, width: 352, height: 66)
            let l = UILabel(frame: CGRect(x: 18, y: 0, width: 320, height: 66))
            l.text = i == 0 ? "系统玻璃，常规，和上面那片比" : "系统玻璃，透明，和上面那片比"
            l.font = Multiverse.face("song").font(20)
            v.contentView.addSubview(l); addSubview(v)
        }
    }
    #endif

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

/// 手指底下那滴玻璃：跟手的一大滴，后面拖一小滴，靠近时融在一起。
/// 系统的透明玻璃会把底下的字磨糊，这里要的是放大和折弯，所以自己画。
struct GlassDrop {
    private(set) var p = CGPoint.zero, q = CGPoint.zero, size: CGFloat = 0, tail: CGFloat = 0
    private var speed: CGFloat = 0
    static let full: CGFloat = 118

    /// 返回还在不在动
    mutating func step(finger: CGPoint, on: Bool, dt: CGFloat) -> Bool {
        let goal: CGFloat = on ? Self.full : 0
        if size == 0, goal == 0 { return false }
        if size == 0 { p = finger; q = finger; speed = 0 }
        // 有弹性：鼓起来会过一点头，收回去时缩成水珠再没
        speed += ((goal - size) * (on ? 260 : 340) - speed * (on ? 20 : 34)) * min(dt, 1 / 60)
        size = max(0.01, size + speed * min(dt, 1 / 60))
        if on { p.x += (finger.x - p.x) * (1 - exp(-dt * 26)); p.y += (finger.y - p.y) * (1 - exp(-dt * 26)) }
        q.x += (p.x - q.x) * (1 - exp(-dt * 9)); q.y += (p.y - q.y) * (1 - exp(-dt * 9))
        if goal == 0, size < 5 { size = 0; tail = 0; speed = 0; return false }
        let lag = hypot(p.x - q.x, p.y - q.y)
        tail = max(1, size * 0.62 * min(1, lag / 26))
        return !(on && abs(speed) < 2 && abs(goal - size) < 0.5 && lag < 0.3)
    }
}
