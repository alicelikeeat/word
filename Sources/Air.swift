import ARKit
import MetalKit
import SwiftUI
import UIKit

/// 空灵模式：一片静纸，字一个个浮出来，读过一个个散掉。三种质感：墨、金、水。
/// 跟着读有三种办法：自己走、手指当眼睛、前置摄像头看眼睛。原文一个字不动
@Observable
final class Air: NSObject, Identifiable {
    enum Look: String, CaseIterable, Identifiable { case ink = "墨", gold = "金", water = "水"; var id: String { rawValue }
        var number: Float { switch self { case .ink: 0; case .gold: 1; case .water: 2 } }
        var ground: String { switch self { case .ink: "paper-new"; case .gold: "indigo-gold"; case .water: "stele" } }
        var dark: Bool { self == .gold }
        /// 散完要几秒
        var life: Double { switch self { case .ink: 3.9; case .gold: 4.0; case .water: 4.4 } } }
    enum Way: String, CaseIterable, Identifiable { case auto = "自己走", hand = "手指", eyes = "眼睛"; var id: String { rawValue } }

    struct Bit { var char: Character, mark: Character?, at: Int, line: Int, k: Int, n: Int; var x = 0.0, y = 0.0; var born: Double?, out: Double?; var seed = 0.0, fade = 0.0; var mine = false; var move: (x: Double, y: Double, t: Double)? }

    // MARK: 界面看得见的

    var look = Look(rawValue: UserDefaults.standard.string(forKey: "air-look") ?? "") ?? .ink { didSet { UserDefaults.standard.set(look.rawValue, forKey: "air-look"); view?.wake() } }
    private(set) var way = Way.auto
    /// 一秒走几个字
    var speed = UserDefaults.standard.object(forKey: "air-speed") as? Double ?? 3.2 { didSet { UserDefaults.standard.set(speed, forKey: "air-speed") } }
    private(set) var said = ""
    private(set) var paused = false
    private(set) var ended = false
    private(set) var writing = false
    /// 正在认眼睛：该看第几个字
    private(set) var aiming: Int?
    /// 眼睛大约差几厘米；还没认过是空的
    private(set) var off: Double?
    static var canSee: Bool { ARFaceTrackingConfiguration.isSupported }

    @ObservationIgnored weak var view: AirView?
    let title: String, chars: [Character], font: UIFont
    @ObservationIgnored private(set) var bits: [Bit] = []
    @ObservationIgnored private(set) var mine: [Bit] = []
    @ObservationIgnored private(set) var ghosts: [Bit] = []
    @ObservationIgnored private(set) var kept: Set<Int> = []
    @ObservationIgnored private var lines: [[Phrase.Bit]] = []
    @ObservationIgnored private var track = Track()
    @ObservationIgnored private var spots: [Track.Spot] = []
    @ObservationIgnored private(set) var now = 0.0
    @ObservationIgnored private var rest = 1.0
    @ObservationIgnored private var stare = 0.0
    @ObservationIgnored private var lowest = 0
    @ObservationIgnored private var finger: CGPoint?
    @ObservationIgnored private var size = CGSize.zero
    @ObservationIgnored private(set) var step = 56.0
    @ObservationIgnored private(set) var cols = 4
    @ObservationIgnored private(set) var pitch = 96.0
    @ObservationIgnored private(set) var glyph = 48.0
    @ObservationIgnored private var hush: Task<Void, Never>?
    private let eyes = Eyes()
    @ObservationIgnored private var seen: [(want: (x: Double, y: Double), saw: (x: Double, y: Double))] = []
    @ObservationIgnored private var aimAt = 0.0
    @ObservationIgnored private var looked: [(x: Double, y: Double)] = []
    @ObservationIgnored private var away = 0.0

    /// chars：这一章从眼前读到的地方起。from：头一个字在原文的哪里
    init(title: String, chars: [Character], font: UIFont) { self.title = title; self.chars = chars; self.font = font; super.init() }

    static var gentle: Bool { UIAccessibility.isReduceMotionEnabled }

    // MARK: 排

    /// 一句一列，列和列隔得开，高低错落。屏幕上只放几列，前面的散了，后面的再浮出来
    func lay(_ s: CGSize) {
        guard s.width > 60, s.height > 200, s != size else { return }
        let first = size == .zero; size = s
        let top = 84.0, low = 120.0, h = Double(s.height) - top - low, w = Double(s.width)
        step = min(58, h / 9.4); glyph = step * 0.86; cols = max(3, min(7, Int((w - 40) / 92))); pitch = min((w - 40) / Double(cols), 128)
        if first {
            lines = Phrase.split(chars, most: 9)
            bits = lines.enumerated().flatMap { f, l in l.enumerated().map { k, b in Bit(char: b.char, mark: b.mark, at: b.at, line: f, k: k, n: l.count, seed: (Double(f) * 7.31 + Double(k) * 3.17).truncatingRemainder(dividingBy: 40)) } }
        }
        for i in bits.indices { let p = place(bits[i].line, bits[i].k, bits[i].n); bits[i].x = p.x; bits[i].y = p.y }
        spots = bits.map { .init(x: $0.x, y: $0.y, line: $0.line) }; track.step = step
        if first { track = Track(sigma: 8, step: step); say("字会自己浮出来，读过就散。点一下纸停住，点一句把它留下", 6) }
        if ended { gather() }
    }
    private func place(_ f: Int, _ k: Int, _ n: Int) -> (x: Double, y: Double) {
        let c = f % cols, gap = [0, 0.55, 0.2, 0.8, 0.35][f % 5], room = max(0, Double(size.height) - 204 - Double(n) * step), wide = Double(cols) * pitch
        return ((Double(size.width) + wide) / 2 - (Double(c) + 0.5) * pitch, 84 + min(room, step * 4) * gap * 0.8 + (Double(k) + 0.5) * step)
    }

    // MARK: 每一刻

    /// 走 dt 秒。回答还有没有东西在动
    func tick(_ dt: Double) -> Bool {
        now += dt
        if aiming != nil { aim(dt); return true }
        if !ended { read(dt) }
        for i in ghosts.indices.reversed() where now - (ghosts[i].out ?? now) > look.life { ghosts.remove(at: i) }
        return (!ended && (way == .auto ? !paused : way == .eyes || finger != nil)) || busy
    }
    private var busy: Bool {
        func on(_ b: Bit) -> Bool { b.born.map { now - $0 < 4.5 } == true && b.out == nil || b.out.map { now - $0 < look.life + 1.4 } == true || b.move.map { now - $0.t < 1.7 } == true }
        return bits[window].contains(where: on) || mine.contains(where: on) || !ghosts.isEmpty
    }
    /// 眼前可能还看得见的那些字；一章几千个字，别每一刻都从头看
    var window: Range<Int> {
        if ended { return bits.indices }
        let p = min(bits.count, Int(track.p)), a = max(0, p - cols * 20 - 20), b = min(bits.count, p + 24)
        return a..<max(a, b)
    }

    private func read(_ dt: Double) {
        let n = bits.count
        guard n > 0 else { finish(); return }
        if way == .auto {
            guard !paused else { return }
            if rest > 0 { rest -= dt } else {
                let i = min(n - 1, Int(track.p)); track.p = min(Double(n) + 0.99, track.p + dt * speed)
                if Int(track.p) > i, bits[i].k == bits[i].n - 1 { rest = bits[i].mark.map(Phrase.full.contains) == true ? 2.1 / speed + 0.25 : 1.2 / speed + 0.1 }
            }
        } else {
            var g: (x: Double, y: Double)?
            if way == .hand { g = finger.map { (Double($0.x), Double($0.y) - 44) } }           // 看的地方放在指尖上面一点，免得手挡着字
            else { g = eyes.gaze(size); away = g == nil ? away + dt : 0; if away > 20 { rested() } }
            let was = track.p; track.tick(dt, g, spots)
            if g != nil, track.p > Double(n) - 1.6 { rest += dt; if rest > 0.9 { track.p = Double(n) + 0.9 } } else { rest = 0 }
            // 盯着一句不走，这一句就留下。留多久照他自己读这句要多久来
            stare = g != nil && abs(track.p - was) / dt < 0.5 ? stare + dt : 0
            let b = bits[max(0, min(n - 1, Int(track.p.rounded())))]
            if stare > max(1.3, 2.5 * Double(b.n) / track.pace), track.p < Double(n - 1) { stare = -2; keep(b.line, true) }
        }
        track.settle(min(n, Int(track.p) + 30), now)
        for i in window {
            guard !kept.contains(bits[i].line) else { continue }
            if track.gone.contains(i) { if bits[i].born != nil, bits[i].out == nil { bits[i].out = now } }
            else if bits[i].out != nil { bits[i].out = nil; bits[i].fade = 0; bits[i].born = now - 0.15 }          // 回头看，又浮出来
            else if bits[i].born == nil, Double(i) <= track.shown {
                // 前面那几个字散开以后，同一处才浮出新的
                let under = bits[i].line - cols, taken = window.contains { bits[$0].line == under && !kept.contains(under) && bits[$0].born != nil && (bits[$0].out == nil || now - bits[$0].out! < 1.3) }
                if !taken || track.p > Double(i) - 1.5 { bits[i].born = now }
            }
        }
        if track.p >= Double(n) + 0.5, bits[window].allSatisfy({ kept.contains($0.line) || $0.out.map { now - $0 > 1.6 } == true }) { finish() }
    }

    private func finish() {
        guard !ended else { return }
        ended = true; eyes.stop(); gather()
        say(kept.isEmpty ? "读完了，一个字也没留。点一下纸，可以写" : "读完了，只剩你留下的。点一下纸，接着写", 9)
    }
    /// 读完：留下的句子聚到一起
    private func gather() {
        let fs = kept.sorted(), rows = fs.count + (mine.last.map { $0.line + 1 } ?? 0), show = max(1, min(cols, rows)), skip = max(0, rows - cols)
        func to(_ b: inout Bit, _ row: Int) {
            let r = row - skip, x = r < 0 ? Double(size.width) + 200 : Double(size.width) / 2 + (Double(show) / 2 - Double(r) - 0.5) * pitch, y = 110 + (Double(b.k) + 0.5) * step
            if b.born != nil, b.x != x || b.y != y { b.move = (b.x, b.y, now + Double(b.k) * 0.05) }
            b.x = x; b.y = y
        }
        for i in bits.indices { if let r = fs.firstIndex(of: bits[i].line) { to(&bits[i], r) } }
        for i in mine.indices { to(&mine[i], fs.count + mine[i].line) }
    }
    /// 这一刻画在哪里
    func spot(_ b: Bit) -> (x: Double, y: Double) {
        guard let m = b.move else { return (b.x, b.y) }
        let u = min(1, max(0, (now - m.t) / 1.6)), e = u * u * (3 - 2 * u); return (m.x + (b.x - m.x) * e, m.y + (b.y - m.y) * e)
    }
    /// 散完以后留在纸上的一点痕迹；那一处要写新的字了，就慢慢没了
    func trace(_ b: Bit) -> Double {
        let cur = bits.isEmpty ? 0 : bits[max(0, min(bits.count - 1, Int(track.p)))].line
        guard let o = b.out else { return 1 }
        guard ended || cur - b.line >= cols - 1 else { return 1 }
        return max(0, 1 - max(0, now - o - 2.2) / 1.2)
    }

    // MARK: 留下、停住、写

    func keep(_ f: Int, _ on: Bool) {
        guard on != kept.contains(f) else { return }
        if on { kept.insert(f); for i in window where bits[i].line == f { if bits[i].out != nil || bits[i].born == nil { bits[i].born = now }; bits[i].out = nil } } else { kept.remove(f) }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(); say(on ? "这一句留下，不散" : "放它走", 2.4); view?.wake()
    }
    func tapped(_ p: CGPoint) {
        if aiming != nil { return }
        if ended { writing = true; view?.type(); return }
        if way == .eyes, eyes.idle { eyes.start(); away = 0; say("接着看", 2); view?.wake(); return }
        var best = glyph * 0.9, line: Int?
        for i in window where bits[i].born != nil && (bits[i].out.map { now - $0 < 2.5 } ?? true) { let d = hypot(bits[i].x - Double(p.x), bits[i].y - Double(p.y)); if d < best { best = d; line = bits[i].line } }
        if let line { keep(line, !kept.contains(line)) }
        else if way == .auto { paused.toggle(); say(paused ? "停住了，字都不散。再点一下接着走" : "接着走", 2.4); view?.wake() }
    }
    func touch(_ p: CGPoint?) { guard way == .hand, !ended else { return }; if p == nil, finger != nil { say("手指移开了，字都停在这里等你", 2.6) }; finger = p; stare = 0; view?.wake() }

    /// 写的字和读的字用同一套浮现和消散
    func typed(_ s: String) {
        let c = Array(s.filter { !$0.isWhitespace }.prefix(120)), was = mine; var i = 0
        while i < was.count, i < c.count, was[i].char == c[i] { i += 1 }
        ghosts += was[i...].map { var g = $0; g.out = now; return g }
        mine = Array(was[..<i]) + c[i...].enumerated().map { k, x in Bit(char: x, mark: nil, at: 0, line: 0, k: 0, n: 1, born: now + Double(k) * 0.16, seed: Double.random(in: 0..<40), mine: true) }
        var f = 0, k = 0; let per = max(4, Int((Double(size.height) * (writing ? 0.5 : 0.8) - 110) / step))
        for j in mine.indices { mine[j].line = f; mine[j].k = k; k += 1; if k >= per || Phrase.full.contains(mine[j].char) { f += 1; k = 0 } }
        gather(); view?.wake()
    }
    func stopTyping() { writing = false }
    /// 留下的和接着写的
    var keepsake: (kept: String, mine: String) {
        (kept.sorted().map { f in lines[f].map { String($0.char) + ($0.mark.map { String($0) } ?? "") }.joined() }.joined(separator: "\n"), String(mine.map(\.char)))
    }
    /// 读到原文第几个字了
    var reached: Int { bits.isEmpty ? 0 : ended ? chars.count : bits[max(0, min(bits.count - 1, Int(track.p)))].at }

    func say(_ s: String, _ t: Double) { said = s; hush?.cancel(); hush = Task { @MainActor [weak self] in try? await Task.sleep(for: .seconds(t)); if !Task.isCancelled { self?.said = "" } } }

    // MARK: 眼睛

    func choose(_ w: Way) {
        guard w != way || w == .eyes else { return }
        finger = nil; paused = false; rest = 0.4
        guard w == .eyes else { eyes.stop(); aiming = nil; way = w; track.sigma = w == .auto ? 8 : 12; say(w == .auto ? "自己走，快慢能调" : "手指当眼睛：顺着字往下慢慢滑", 4); view?.wake(); return }
        guard Self.canSee else { say("这台手机认不出眼睛看哪里，先用另外两种", 5); return }
        guard !ended else { return }
        AVCaptureDevice.requestAccess(for: .video) { [weak self] ok in DispatchQueue.main.async {
            guard let self else { return }
            guard ok else { self.say("没有让用摄像头。想用的话，去系统设置里打开", 6); return }
            self.way = .eyes; self.eyes.start(); self.seen = []; self.looked = []; self.aimAt = 0; self.aiming = 0; self.away = 0
            self.say("看着浮出来的字，一共五个。画面不存，也不传出去", 6); self.view?.wake()
        } }
    }
    /// 认眼睛时五个字的位置
    static let marks: [(x: Double, y: Double)] = [(0.5, 0.45), (0.16, 0.16), (0.84, 0.16), (0.16, 0.8), (0.84, 0.8)]
    func mark(_ i: Int) -> (x: Double, y: Double) { let m = Self.marks[i]; return (m.x * Double(size.width), m.y * Double(size.height)) }
    var aimed: Double { aimAt }
    private func aim(_ dt: Double) {
        guard let i = aiming else { return }
        aimAt += dt
        if let g = eyes.raw(size) { away = 0; if aimAt > 0.9 { looked.append(g) } } else { away += dt; if aimAt > 0.9 { aimAt = 0.9 } }
        if away > 8 { aiming = nil; eyes.stop(); way = .auto; track.sigma = 8; say("没看见眼睛，先自己走。亮一点、离近一点再试", 6); return }
        guard aimAt > 2, looked.count >= 12 else { return }
        let xs = looked.map(\.x).sorted(), ys = looked.map(\.y).sorted(); seen.append((mark(i), (xs[xs.count / 2], ys[ys.count / 2])))
        looked = []; aimAt = 0
        if i + 1 < Self.marks.count { aiming = i + 1; return }
        aiming = nil
        eyes.fit(seen); let left = seen.map { let q = eyes.bend($0.saw); return hypot(q.x - $0.want.x, q.y - $0.want.y) }, s = (left.reduce(0) { $0 + $1 * $1 } / Double(left.count)).squareRoot()
        off = s / 60                                                                          // 一厘米约六十点
        if s > 90 { eyes.stop(); way = .auto; track.sigma = 8; say("眼睛偏得太多，约 \(String(format: "%.1f", s / 60)) 厘米，先自己走", 6) }
        else { track.sigma = max(14, s); say("认好了，大约差 \(String(format: "%.1f", s / 60)) 厘米。看着读就行，移开眼睛就停", 5) }
    }
    /// 眼睛离开太久：关掉摄像头，点一下再开
    private func rested() { guard !eyes.idle else { return }; eyes.stop(); say("眼睛离开了，字都停着。点一下纸接着看", 60) }
    /// 手机热了或者省电：不用眼睛，改成自己走
    func cool() { guard way == .eyes, ProcessInfo.processInfo.isLowPowerModeEnabled || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue else { return }; aiming = nil; choose(.auto); say("手机热了，先不看眼睛，自己走", 5) }
    func close() { eyes.stop(); hush?.cancel() }
    var seeing: Bool { way == .eyes && !eyes.idle }
}

/// 前置摄像头看眼睛。只拿两只眼睛的位置和朝向，不碰画面，什么都不存
final class Eyes: NSObject, ARSessionDelegate {
    private var session: ARSession?
    private(set) var idle = true
    private var last: (x: Double, y: Double, t: Double)?
    private var fitted = (ax: 1.0, bx: 0.0, ay: 1.0, by: 0.0)

    func start() {
        guard ARFaceTrackingConfiguration.isSupported, idle else { return }
        let c = ARFaceTrackingConfiguration(); c.isLightEstimationEnabled = false; c.isWorldTrackingEnabled = false
        // 最小的画面、三十张，省电
        if let f = ARFaceTrackingConfiguration.supportedVideoFormats.filter({ $0.framesPerSecond <= 30 }).min(by: { $0.imageResolution.width < $1.imageResolution.width }) ?? ARFaceTrackingConfiguration.supportedVideoFormats.min(by: { $0.imageResolution.width < $1.imageResolution.width }) { c.videoFormat = f }
        let s = session ?? ARSession(); s.delegate = self; session = s; idle = false; last = nil
        s.run(c, options: [.resetTracking, .removeExistingAnchors])
    }
    func stop() { session?.pause(); idle = true; last = nil }

    /// 从屏幕顶上正中的摄像头量起，往右往下几厘米
    func session(_ s: ARSession, didUpdate anchors: [ARAnchor]) {
        guard let f = anchors.lazy.compactMap({ $0 as? ARFaceAnchor }).first, let cam = s.currentFrame?.camera else { return }
        guard f.isTracked else { last = nil; return }
        // 眨眼的时候不算
        if let l = f.blendShapes[.eyeBlinkLeft]?.doubleValue, let r = f.blendShapes[.eyeBlinkRight]?.doubleValue, l > 0.6, r > 0.6 { return }
        let v = cam.viewMatrix(for: .portrait), w = v * f.transform
        func p(_ m: simd_float4x4) -> SIMD3<Float> { let c = (w * m).columns.3; return SIMD3(c.x, c.y, c.z) }
        func d(_ m: simd_float4x4) -> SIMD3<Float> { let c = (w * m).columns.2; return simd_normalize(SIMD3(c.x, c.y, c.z)) }
        let a = (p(f.leftEyeTransform) + p(f.rightEyeTransform)) / 2, r = simd_normalize(d(f.leftEyeTransform) + d(f.rightEyeTransform))
        guard abs(r.z) > 0.2 else { last = nil; return }
        let k = -a.z / r.z, hit = a + r * k
        guard k > 0, abs(hit.x) < 0.3, abs(hit.y) < 0.4 else { last = nil; return }
        last = (Double(-hit.x) * 100, Double(-hit.y) * 100, CACurrentMediaTime())
    }
    /// 没校准过的落点，换成屏幕上的点
    func raw(_ s: CGSize) -> (x: Double, y: Double)? { guard let l = last, CACurrentMediaTime() - l.t < 0.25 else { return nil }; return (Double(s.width) / 2 + l.x * 60, l.y * 60) }
    func bend(_ q: (x: Double, y: Double)) -> (x: Double, y: Double) { (q.x * fitted.ax + fitted.bx, q.y * fitted.ay + fitted.by) }
    func gaze(_ s: CGSize) -> (x: Double, y: Double)? { raw(s).map(bend) }
    /// 照那五个字，左右上下各调一个比例和偏差
    func fit(_ all: [(want: (x: Double, y: Double), saw: (x: Double, y: Double))]) {
        func one(_ p: [(Double, Double)]) -> (Double, Double) {           // want = a × saw + b
            let n = Double(p.count), mx = p.reduce(0) { $0 + $1.1 } / n, my = p.reduce(0) { $0 + $1.0 } / n
            let v = p.reduce(0) { $0 + ($1.1 - mx) * ($1.1 - mx) }, c = p.reduce(0) { $0 + ($1.1 - mx) * ($1.0 - my) }
            var a = v > 100 ? c / v : 1; a = (a < 0 ? -1 : 1) * min(3, max(0.35, abs(a))); return (a, my - a * mx)
        }
        let x = one(all.map { ($0.want.x, $0.saw.x) }), y = one(all.map { ($0.want.y, $0.saw.y) }); fitted = (x.0, x.1, y.0, y.1)
    }
}
