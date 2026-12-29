import ImageIO
import MetalKit
import PhotosUI
import SwiftUI
import UIKit

/// 空灵模式的画面：只画眼前那几十个字，全静了就停
final class AirView: MTKView, MTKViewDelegate, UITextViewDelegate {
    private struct Glyph { var at: SIMD2<Float>, size: Float, born: Float, gone: Float, seed: Float, trace: Float, slice: Float }
    nonisolated static let marks = "，。、；：？！,.;:?!…—"
    private nonisolated static let side = 256, em: CGFloat = 140, room = 96
    let air: Air
    private var queue: MTLCommandQueue?, pipe: MTLRenderPipelineState?, sheet: MTLTexture?, swell: MTLTexture?
    /// 每个字住在第几张小图，上次什么时候用过
    private var slots: [Character: (slice: Int, used: Int)] = [:], making: Set<Character> = [], ready: [(Character, [UInt8], [UInt16])] = [], batch = 0
    private let bench = DispatchQueue(label: "air", qos: .userInitiated, attributes: .concurrent)
    private var turn = 0, last = 0.0
    let ring = CAShapeLayer(), aim = CAShapeLayer()
    private let pen = UITextView()
    /// 画过多少张，给测试看
    private(set) var frames = 0

    init(_ a: Air) {
        air = a
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())
        a.view = self; delegate = self; isOpaque = false; layer.isOpaque = false; backgroundColor = .clear; clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        colorPixelFormat = .bgra8Unorm; preferredFramesPerSecond = 60; enableSetNeedsDisplay = false; accessibilityIdentifier = "空灵"
        isAccessibilityElement = true
        guard let device, let lib = device.makeDefaultLibrary() else { return }
        queue = device.makeCommandQueue()
        let d = MTLRenderPipelineDescriptor(); d.vertexFunction = lib.makeFunction(name: "airV"); d.fragmentFunction = lib.makeFunction(name: "airF")
        let c = d.colorAttachments[0]!; c.pixelFormat = colorPixelFormat; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipe = try? device.makeRenderPipelineState(descriptor: d)
        let t = MTLTextureDescriptor(); t.textureType = .type2DArray; t.pixelFormat = .rgba8Unorm; t.width = Self.side; t.height = Self.side; t.arrayLength = Self.room; t.mipmapLevelCount = 4; t.usage = .shaderRead; t.storageMode = .shared
        sheet = device.makeTexture(descriptor: t)
        for l in [ring, aim] { l.fillColor = nil; l.lineWidth = 1.4; layer.addSublayer(l) }
        pen.frame = CGRect(x: 0, y: -80, width: 40, height: 40); pen.alpha = 0.01; pen.delegate = self; pen.autocorrectionType = .no; pen.accessibilityIdentifier = "空灵的笔"; addSubview(pen)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
    }
    required init(coder: NSCoder) { fatalError() }

    /// 大小真的变了才重画，别自己把自己叫醒
    private var laid = CGSize.zero
    override func layoutSubviews() { super.layoutSubviews(); guard bounds.size != laid else { return }; laid = bounds.size; air.lay(laid); wake() }
    func wake() { if isPaused || last == 0 { last = CACurrentMediaTime(); isPaused = false } }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { wake() }

    @objc private func tap(_ g: UITapGestureRecognizer) { air.tapped(g.location(in: self)) }
    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent?) { super.touchesBegan(ts, with: e); air.touch(ts.first?.location(in: self)) }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent?) { super.touchesMoved(ts, with: e); air.touch(ts.first?.location(in: self)) }
    override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent?) { super.touchesEnded(ts, with: e); air.touch(nil) }
    override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent?) { super.touchesCancelled(ts, with: e); air.touch(nil) }

    func type() { pen.becomeFirstResponder() }
    func rest() { pen.resignFirstResponder(); air.stopTyping() }
    func textViewDidChange(_ t: UITextView) { if t.markedTextRange == nil { air.typed(t.text) } }

    // MARK: 字的小图

    /// 要用的字先备好；没备好的过一会儿才浮出来
    private func slot(_ c: Character) -> Int? {
        if let s = slots[c] { slots[c]!.used = turn; return s.slice }
        guard !making.contains(c), making.count < 12 else { return nil }
        making.insert(c); let font = air.font, b = batch, up = air.face == .gold ? Float(air.glyph) : 0
        bench.async { [weak self] in let d = AirView.draw(c, font, up); DispatchQueue.main.async { guard let self, self.batch == b else { return }; self.ready.append((c, d.0, d.1)); self.wake() } }
        return nil
    }
    /// 琉璃：备好这个字化开的样子
    private func melt(_ c: Character) -> Bool {
        if air.melts[c] != nil { return true }
        guard !making.contains(c), making.count < 4 else { return false }
        making.insert(c); let font = air.font, b = batch
        bench.async { [weak self] in let m = Melt(c, font); DispatchQueue.main.async { guard let self, self.batch == b else { return }; self.making.remove(c); self.air.hold(c, m); self.wake() } }
        return false
    }
    /// 换了质感：字都重新备
    func renew() { batch += 1; slots = [:]; making = []; ready = []; air.forget(); wake() }
    private func settle() {
        guard let sheet, !ready.isEmpty else { return }
        if air.face == .gold, swell == nil, let device {
            let t = MTLTextureDescriptor(); t.textureType = .type2DArray; t.pixelFormat = .rgba16Float; t.width = Self.side / 2; t.height = Self.side / 2; t.arrayLength = Self.room; t.usage = .shaderRead; t.storageMode = .shared; swell = device.makeTexture(descriptor: t)
        }
        for (c, all, up) in ready {
            making.remove(c); var at = slots.count
            if at >= Self.room { guard let old = slots.min(by: { $0.value.used < $1.value.used }), old.value.used < turn - 3 else { continue }; at = old.value.slice; slots[old.key] = nil }
            var from = 0, n = Self.side
            for m in 0..<4 { all.withUnsafeBytes { sheet.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: m, slice: at, withBytes: $0.baseAddress! + from, bytesPerRow: n * 4, bytesPerImage: n * n * 4) }; from += n * n * 4; n /= 2 }
            if !up.isEmpty, let swell { let m = Self.side / 2; up.withUnsafeBytes { swell.replace(region: MTLRegionMake2D(0, 0, m, m), mipmapLevel: 0, slice: at, withBytes: $0.baseAddress!, bytesPerRow: m * 8, bytesPerImage: m * m * 8) } }
            slots[c] = (at, turn)
        }
        ready = []
    }

    /// 四格：形状、离笔画边多远、糊开一点、糊开很多；再缩三级。金另要一张鼓起来的面，up 是字号
    private nonisolated static func draw(_ c: Character, _ font: UIFont, _ up: Float) -> ([UInt8], [UInt16]) {
        let n = side, big = font.withSize(em * 0.92)
        var raw = [UInt8](repeating: 0, count: n * n)
        raw.withUnsafeMutableBytes { p in
            guard let g = CGContext(data: p.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            let l = CTLineCreateWithAttributedString(NSAttributedString(string: String(c), attributes: [.font: big, .foregroundColor: UIColor.white])), b = CTLineGetImageBounds(l, g)
            let mark = marks.contains(c), adv = CTLineGetTypographicBounds(l, nil, nil, nil)
            g.textPosition = mark ? CGPoint(x: (CGFloat(n) - adv) / 2, y: CGFloat(n) / 2 - em * 0.38) : CGPoint(x: CGFloat(n) / 2 - b.midX, y: CGFloat(n) / 2 - b.midY)
            CTLineDraw(l, g)
        }
        let a: [Float] = raw.map { Float($0) / 255 }; var i1: [Float] = a.map { $0 > 0.5 ? 1e12 : 0 }, o1: [Float] = a.map { $0 > 0.5 ? 0 : 1e12 }
        relief_edt(&i1, Int32(n)); relief_edt(&o1, Int32(n))
        var b1 = a, b2 = a, t = [Float](repeating: 0, count: n * n); relief_blur(&b1, Int32(n), 5.6, &t); relief_blur(&b2, Int32(n), 14, &t)
        func byte(_ x: Float) -> UInt8 { UInt8(max(0, min(255, x))) }
        var out = [UInt8](repeating: 0, count: n * n * 4)
        for i in 0..<n * n {
            let v: Float = a[i], s: Float = Melt.edge(v, i1[i], o1[i]), k = i * 4
            out[k] = raw[i]; out[k + 1] = byte(128 + s * 5); out[k + 2] = byte(b1[i] * 255); out[k + 3] = byte(b2[i] * 255)
        }
        var all = out, was = out, m = n
        for _ in 0..<3 {
            let h = m / 2; var next = [UInt8](repeating: 0, count: h * h * 4)
            for y in 0..<h { for x in 0..<h { for k in 0..<4 {
                let i = (y * 2 * m + x * 2) * 4 + k, j = i + m * 4
                let two: Int = Int(was[i]) + Int(was[i + 4]), low: Int = Int(was[j]) + Int(was[j + 4])
                next[(y * h + x) * 4 + k] = UInt8((two + low + 2) / 4)
            } } }
            all += next; was = next; m = h
        }
        guard up > 0 else { return (all, []) }
        var a4 = [UInt16](repeating: 0, count: n * n), b4 = [UInt8](repeating: 0, count: n * n)
        relief(raw, Int32(n), up * 2.975 / Float(em), UInt32(c.unicodeScalars.first!.value) &+ 7, 1, &a4, &b4)
        return (all, a4)
    }

    // MARK: 画

    #if DEBUG
    /// 截图用：走到这一秒就停住
    private static let moment: Double? = { let a = ProcessInfo.processInfo.arguments; return a.firstIndex(of: "-moment").flatMap { $0 + 1 < a.count ? Double(a[$0 + 1]) : nil } }()
    #else
    private static let moment: Double? = nil
    #endif

    func draw(in view: MTKView) {
        guard let queue, let pipe, let sheet, bounds.width > 60, let drawable = currentDrawable, let pass = currentRenderPassDescriptor, let cb = queue.makeCommandBuffer() else { return }
        turn += 1; frames += 1; settle(); air.cool(); air.refit()
        let t = CACurrentMediaTime(); var dt = min(0.05, max(0, t - last)); last = t
        if let m = Self.moment { dt = min(dt, max(0, m - air.now)) }
        let busy = air.tick(dt), now = air.now
        var g: [Glyph] = [], waiting = false, drops: [Drop] = [], id = 0; let s = Float(air.glyph), glass = air.face == .glass
        func put(_ c: Character, _ x: Double, _ y: Double, _ size: Float, _ born: Double, _ gone: Double, _ seed: Double, _ trace: Double) {
            if glass {
                guard melt(c) else { waiting = true; return }
                guard x > -100 else { return }
                func e(_ t: Double) -> Double { let u = min(1, max(0, t)); return u * u * (3 - 2 * u) }
                let m = gone >= 0 ? e(gone / 1.7) : 1 - e(born / 1.05), k = Air.gentle ? 0 : Int((m * Double(Melt.steps)).rounded())
                if Air.gentle ? m < 0.99 : k < Melt.steps, k < (air.melts[c]?.over ?? 0) { drops.append(Drop(id: id * 2 + (Double(size) < air.glyph * 0.95 ? 1 : 0), char: c, x: x, y: y, size: Double(size), step: k, fade: Air.gentle ? ((1 - m) * 20).rounded() / 20 : 1)) }
                return
            }
            guard let k = slot(c) else { waiting = true; return }
            // 减弱动态效果的时候只淡入淡出，不洇也不流
            g.append(Glyph(at: SIMD2(Float(x), Float(y)), size: size, born: Float(Air.gentle ? 9 : born), gone: Float(Air.gentle && gone >= 0 ? gone + 2 : gone), seed: Float(seed), trace: Float(trace), slice: Float(k)))
        }
        func one(_ b: Air.Bit) {
            guard let a = b.born, a <= now else { if b.born != nil { waiting = true }; return }
            let tr = air.trace(b), gone = b.out.map { now - $0 } ?? -1
            if gone > air.face.life, tr <= 0 || glass { return }
            let p = air.spot(b); put(b.char, p.x, p.y, s, now - a, gone, b.seed, tr)
            if let m = b.mark, m != " " { put(m, p.x + air.glyph * 0.5, p.y + air.glyph * 0.42, s * 0.8, now - a, gone, b.seed + 5, tr) }
        }
        if let i = air.aiming { let p = air.mark(i), c = Array("静心看这里")[i]; id = 9_000_000 + i; put(c, p.x, p.y, s, air.aimed + 0.4, -1, 3, 1) }
        else {
            for i in air.window where !air.ended || air.kept.contains(air.bits[i].line) || air.bits[i].out != nil { id = i; one(air.bits[i]) }
            for (i, b) in air.mine.enumerated() { id = 5_000_000 + i; one(b) }; for b in air.ghosts { id = 6_000_000 + Int(b.seed * 10000); one(b) }
            // 后面几个字先备着
            for i in air.window.suffix(18) { let b = air.bits[i]; if glass { _ = melt(b.char); if let m = b.mark, m != " " { _ = melt(m) } } else { _ = slot(b.char); if let m = b.mark, m != " " { _ = slot(m) } } }
        }
        rings(); air.show(drops)
        if !g.isEmpty, let ib = device?.makeBuffer(bytes: g, length: g.count * MemoryLayout<Glyph>.stride), let enc = cb.makeRenderCommandEncoder(descriptor: pass) {
            var u = SIMD4<Float>(Float(bounds.width), Float(bounds.height), Float(contentScaleFactor), air.face.number)
            enc.setRenderPipelineState(pipe); enc.setVertexBuffer(ib, offset: 0, index: 0); enc.setVertexBytes(&u, length: 16, index: 1); enc.setFragmentBytes(&u, length: 16, index: 1); enc.setFragmentTexture(sheet, index: 0); enc.setFragmentTexture(swell ?? sheet, index: 1)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: g.count); enc.endEncoding()
        } else { cb.makeRenderCommandEncoder(descriptor: pass)?.endEncoding() }
        cb.present(drawable); cb.commit()
        let hot = Air.tired, fps = hot || air.seeing || glass ? 30 : 60
        if preferredFramesPerSecond != fps { preferredFramesPerSecond = fps }
        accessibilityLabel = air.bits.isEmpty ? "" : String(air.bits[air.window].filter { $0.born != nil && $0.out == nil }.map(\.char)) + String(air.mine.map(\.char))
        accessibilityValue = "\(air.reached)|\(air.kept.count)|\(air.ended ? "end" : air.paused ? "stop" : "read")|\(frames)|\(air.drops.count)|\(Self.weight)"
        if !busy, !waiting, making.isEmpty, ready.isEmpty { isPaused = true }
    }

    #if DEBUG
    /// 占了多少内存，几兆。给测试看
    private static var weight: Int {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        let ok = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return ok == KERN_SUCCESS ? Int(i.phys_footprint >> 20) : 0
    }
    #else
    private static let weight = 0
    #endif

    /// 留下的句子旁边点着朱圈
    private func rings() {
        let p = UIBezierPath(), r = CGFloat(air.glyph) * 0.055
        if !air.ended { for i in air.window where air.held.contains(air.bits[i].line) { let b = air.bits[i]; p.append(UIBezierPath(arcCenter: CGPoint(x: b.x + air.glyph * 0.72, y: b.y), radius: r + 1.5, startAngle: 0, endAngle: .pi * 2, clockwise: true)) } }
        let path = p.isEmpty ? nil : p.cgPath; guard path != ring.path else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        ring.path = path; ring.strokeColor = UIColor(red: 0.78, green: 0.26, blue: 0.18, alpha: 0.9).cgColor
        CATransaction.commit()
    }
}

struct AirPaper: UIViewRepresentable {
    let air: Air
    func makeUIView(context: Context) -> AirView { AirView(air) }
    func updateUIView(_ v: AirView, context: Context) {}
}

/// 空灵模式的一屏：纸、字，和几秒后自己隐去的几样开关
struct AirScreen: View {
    let air: Air, close: (Air) -> Void
    @State private var tools = false
    @State private var album = false
    @State private var item: PhotosPickerItem?

    var body: some View {
        let light = dark
        ZStack(alignment: .bottom) {
            ground
            if air.face == .glass { AirGlass(air: air) }
            AirPaper(air: air).ignoresSafeArea()
            VStack(spacing: 10) {
                if !air.said.isEmpty { Text(air.said).font(Kit.font(15)).foregroundStyle(light ? Color.white.opacity(0.72) : Kit.ink.opacity(0.72)).multilineTextAlignment(.center).padding(.horizontal, 30).transition(.opacity).accessibilityIdentifier("空灵说明") }
                if tools { panel.transition(.opacity.combined(with: .offset(y: 12))) }
                else if !air.writing {
                    HStack {
                        mark("回到书里", "出") { air.view?.rest(); air.close(); close(air) }
                        Spacer()
                        mark("质感和读法", "调") { tools = true }
                    }.padding(.horizontal, 22).opacity(0.55)
                }
            }.padding(.bottom, 14)
        }
        .animation(.easeOut(duration: 0.3), value: air.said).animation(.easeOut(duration: 0.24), value: tools)
        .statusBarHidden().persistentSystemOverlays(.hidden)
        .photosPicker(isPresented: $album, selection: $item, matching: .images)
        .onChange(of: item) { _, i in
            guard let i else { return }; item = nil
            Task { if let d = try? await i.loadTransferable(type: Data.self) { air.take(d) } else { air.take(Data()) } }
        }
        #if DEBUG
        .task { let a = ProcessInfo.processInfo.arguments; if let i = a.firstIndex(of: "-airphoto"), i + 1 < a.count, let d = try? Data(contentsOf: URL(fileURLWithPath: a[i + 1])) { air.take(d) } }
        #endif
        .overlay(alignment: .bottomTrailing) { if air.writing { Button { air.view?.rest() } label: { Text("写好了").font(Kit.font(18)).foregroundStyle(Kit.red).padding(.horizontal, 18).frame(height: 46).contentShape(.rect) }.buttonStyle(Press()).sheet().padding(.horizontal, 16).padding(.bottom, 12).accessibilityIdentifier("写好了") } }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }.onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var dark: Bool { switch air.face { case .ink: false; case .gold: true; case .glass: air.scene.dark } }
    private var line: Color { dark ? Color(red: 0.93, green: 0.84, blue: 0.64) : Kit.red }
    private var ground: some View {
        GeometryReader { g in
            Image(uiImage: Self.photo(air.ground, air.photoTurn)).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
                .overlay { if air.ground == "photo" { (air.scene.dark ? Color.black.opacity(0.24) : Color.white.opacity(0.22)) } }      // 照片花，压一压字才看得清
        }.ignoresSafeArea().allowsHitTesting(false)
    }
    /// 铺满一屏的留眼前这一张和上一张，别的用到再取
    private static var photos: [(name: String, image: UIImage)] = [], small: [String: UIImage] = [:]
    private static func file(_ n: String) -> URL { n == "photo" ? Air.photo : Bundle.main.url(forResource: n, withExtension: "jpg") ?? Library.folder.appending(path: "\(n)/base.jpg") }
    private static func photo(_ n: String, _ turn: Int) -> UIImage {
        let key = n == "photo" ? "photo\(turn)" : n
        if let i = photos.first(where: { $0.name == key }) { return i.image }
        let i = Photos.image(file(n)).map { UIImage(cgImage: $0, scale: 3, orientation: .up) } ?? UIImage()
        photos = [(name: key, image: i)] + Array(photos.prefix(1)); return i
    }
    /// 小样
    private static func thumb(_ n: String, _ turn: Int) -> UIImage? {
        let key = n == "photo" ? "photo\(turn)" : n; if let i = small[key] { return i }
        let o = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 260] as [CFString: Any]
        guard let s = CGImageSourceCreateWithURL(file(n) as CFURL, nil), let i = CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary) else { return nil }
        let u = UIImage(cgImage: i, scale: 3, orientation: .up); small[key] = u; return u
    }

    /// 一排底子：眼前这种质感能配的
    private var grounds: some View {
        ScrollViewReader { r in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    switch air.look {
                    case .ink: ForEach(Air.papers, id: \.1) { p in swatch(p.0, p.1, air.paper == p.1) { air.paper = p.1 } }
                    case .gold: ForEach(Air.darks, id: \.1) { p in swatch(p.0, p.1, air.lacquer == p.1) { air.lacquer = p.1 } }
                    case .glass: ForEach(Air.Scene.allCases) { s in swatch(s.rawValue, s.file, air.scene == s) { if s == .photo, air.scene == .photo || !Air.hasPhoto { album = true } else { air.scene = s } } }
                    }
                }.padding(.horizontal, 12)
            }
            .onAppear { r.scrollTo(chosen, anchor: .center) }.onChange(of: air.look) { r.scrollTo(chosen, anchor: .center) }
        }.frame(height: 98)
    }
    private var chosen: String { switch air.look { case .ink: air.paper; case .gold: air.lacquer; case .glass: air.scene.file } }
    private func swatch(_ t: String, _ n: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 4) {
                Group {
                    if let i = Self.thumb(n, air.photoTurn) { Image(uiImage: i).resizable().scaledToFill() }
                    else { Text("选").font(Kit.font(18)).foregroundStyle(Kit.ink.opacity(0.6)).frame(maxWidth: .infinity, maxHeight: .infinity).background(Kit.ink.opacity(0.06)) }
                }.frame(width: 44, height: 58).clipShape(RoundedRectangle(cornerRadius: 3)).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(on ? Kit.red : Kit.ink.opacity(0.2), lineWidth: on ? 2 : 0.5))
                Text(t).font(Kit.font(13)).foregroundStyle(on ? Kit.red : Kit.ink)
            }.frame(width: 54, height: 90).contentShape(.rect)
        }.buttonStyle(Press()).id(n).accessibilityLabel(t).accessibilityIdentifier("景-" + t).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func mark(_ name: String, _ t: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(t).font(Kit.font(18)).foregroundStyle(line).frame(width: 34, height: 34).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(line, lineWidth: 1.2)).frame(width: 48, height: 48).contentShape(.rect) }
            .buttonStyle(Press()).accessibilityLabel(name).accessibilityIdentifier(name)
    }

    private var panel: some View {
        @Bindable var air = air
        return VStack(spacing: 4) {
            HStack(spacing: 0) { ForEach(Air.Look.allCases) { l in pick(l.rawValue, air.look == l, "质感-") { air.look = l } } }
            grounds
            if air.look == .glass, air.scene == .photo { Text("照片只存在手机里。再点一下「照片」能换").font(Kit.font(13)).foregroundStyle(Kit.ink.opacity(0.6)).padding(.horizontal, 16).padding(.bottom, 6) }
            Rectangle().fill(Kit.ink.opacity(0.14)).frame(height: 0.5)
            HStack(spacing: 0) { ForEach(Air.Way.allCases) { w in pick(w.rawValue, air.way == w, "读法-") { air.choose(w) }.opacity(w == .eyes && !Air.canSee ? 0.4 : 1) } }
            if air.way == .auto {
                HStack(spacing: 14) { Text("慢").font(Kit.font(15)); Slider(value: $air.speed, in: 1...8).tint(Kit.red).accessibilityIdentifier("空灵快慢"); Text("快").font(Kit.font(15)) }.padding(.horizontal, 20).frame(height: 44)
            }
            if air.way == .eyes { Text(air.off.map { "上回认眼睛，大约差 \(String(format: "%.1f", $0)) 厘米。画面不存，也不传出去" } ?? "画面不存，也不传出去").font(Kit.font(13)).foregroundStyle(Kit.ink.opacity(0.6)).padding(.horizontal, 16).padding(.vertical, 8) }
            Rectangle().fill(Kit.ink.opacity(0.14)).frame(height: 0.5)
            pick("收起", false, "空灵-") { tools = false }
        }.sheet().padding(.horizontal, 24)
    }
    private func pick(_ t: String, _ on: Bool, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(t).font(Kit.font(18)).foregroundStyle(on ? Kit.red : Kit.ink).frame(maxWidth: .infinity).frame(height: 48).contentShape(.rect) }.buttonStyle(Press()).accessibilityIdentifier(id + t).accessibilityAddTraits(on ? .isSelected : [])
    }
}
