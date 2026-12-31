import CoreText
import UIKit

/// 一个字削细以后的样子：原来那么粗的一份、最细的一份，段数一样，中间的粗细在两份之间走
struct Outline {
    let full: [ThinSeg], thin: [ThinSeg], counts: [Int]
    /// 坐标按千分之一个字高，y 朝上。t：0 最细，1 原来的粗细
    func path(_ t: Double) -> CGPath {
        let p = CGMutablePath(), k = Float(t); var i = 0
        func mix(_ a: Float, _ b: Float) -> CGFloat { CGFloat(a + (b - a) * k) }
        for n in counts where n > 0 {
            for j in i..<i + n {
                let a = thin[j], b = full[j]
                if j == i { p.move(to: CGPoint(x: mix(a.x0, b.x0), y: mix(a.y0, b.y0))) }
                let e = CGPoint(x: mix(a.x1, b.x1), y: mix(a.y1, b.y1))
                if b.quad != 0 { p.addQuadCurve(to: e, control: CGPoint(x: mix(a.cx, b.cx), y: mix(a.cy, b.cy))) } else { p.addLine(to: e) }
            }
            p.closeSubpath(); i += n
        }
        return p
    }
}

/// 把字削细。哪款字体都行：自带的、苹果的、自己加的、拍来的。在后台一个字一个字地算，算过的留着
final class Thinner {
    static let shared = Thinner()
    /// scale：这个字按字号的百分之几画的，手写体字面小，画得大一些
    struct Key: Hashable { let font: String, glyph: CGGlyph, scale: Int }
    /// 一款字的笔画：半宽多少，毛边要不要先抹平，是不是毛笔写的
    struct Gauge { var half: Double, rough: Float, brush: Bool, floor = 0.0
        var least: Double { brush ? 7 : 6.1 }                          // 最细那头，笔画半宽
        /// 最细和原来的竖画多宽
        var stems: (thin: Double, full: Double) { (least * 2, max(half, least) * 2) } }

    /// 一个字：算好了的，或者没有轮廓可削（表情）
    enum State { case ready(Outline), bare }
    private var done: [Key: (state: State, used: Int)] = [:], making: Set<Key> = [], turn = 0
    private var gauges: [String: Gauge] = [:]
    /// 自带的都量好了：竖画横画半宽的中间数，是不是毛笔写的。快乐体和玄宗体再细就碎，垫起来一点
    private static let known: [String: Gauge] = {
        var d: [String: Gauge] = [:]
        for (n, h) in ["NotoSerifSC-Medium": 30.6, Face.kai: 35.6, "ZhuqueFangsong-Regular": 24.6, "WordPrintKai-Regular": 23.8, "ZCOOLXiaoWei-Regular": 30.6, "ZCOOLKuaiLe-Regular": 47.0, "ZCOOLQingKeHuangYou-Regular": 46.5, "WDXLLubrifontSC-Regular": 46.5, "LXGWMarkerGothic-Regular": 33.1] { d[n] = Gauge(half: h, rough: 0, brush: false) }
        for (n, h) in ["DuobaoKai-Regular": 34.4, "DuobaoKaiExtra-Regular": 34.4, "LingfeiQingkai-Bold": 21.1, "ChillCalligraphyChunQiu_QiuHong": 39.1, "MaShanZheng-Regular": 37.2, "XuanZongTi-Regular": 44.6, "ChillCalligraphyChunQiu_ChenFeng": 29.5, "LantingXing-Regular": 33.4, "DongpoXingshu-Regular": 36.5, "slideyouran-Regular": 27.6, "Slidexiaxing-Regular": 34.1, "ZhiMangXing-Regular": 34.5, "LongCang-Regular": 25.4, "ZhiyongCao-Regular": 24.4, "LiuJianMaoCao-Regular": 26.5] { d[n] = Gauge(half: h, rough: 5, brush: true) }
        d["ZCOOLKuaiLe-Regular"]!.floor = 0.25; d["XuanZongTi-Regular"]!.floor = 0.25; return d
    }()
    private let lock = NSLock(), desk = NSLock(), bench = OperationQueue()
    /// 算好一批，喊一声
    var fresh: (Set<Key>) -> Void = { _ in }
    private var news: Set<Key> = []
    /// 量过的耗时：一共几个字、总共几毫秒、最慢一个。给测试看
    private(set) var cost = (n: 0, all: 0.0, most: 0.0)
    var waiting: Int { making.count }

    private init() { bench.qualityOfService = .userInitiated; bench.maxConcurrentOperationCount = max(2, ProcessInfo.processInfo.activeProcessorCount - 2) }

    static func key(_ g: PlacedGlyph, _ size: CGFloat) -> Key { Key(font: g.key.font, glyph: g.key.glyph, scale: Int((g.key.size / size * 100).rounded())) }

    /// 要一个字。没算好的回答空的，排上队；算好了 fresh 会来喊
    func ask(_ g: PlacedGlyph, _ size: CGFloat, soon: Bool = true) -> State? {
        let k = Self.key(g, size)
        if let d = done[k] { turn += 1; done[k]!.used = turn; return d.state }
        guard !making.contains(k) else { return nil }
        making.insert(k); let font = g.font, op = BlockOperation()
        op.addExecutionBlock { [weak self, weak op] in
            guard let self, op?.isCancelled == false else { return }
            let from = CACurrentMediaTime(), o = Self.cut(font, k, self.gauge(font, k.font)), ms = (CACurrentMediaTime() - from) * 1000
            DispatchQueue.main.async { self.take(k, o, ms) }
        }
        op.queuePriority = soon ? .high : .low; bench.addOperation(op)
        return nil
    }
    private func take(_ k: Key, _ o: Outline?, _ ms: Double) {
        guard making.remove(k) != nil else { return }
        let s: State = if let o { .ready(o) } else { .bare }
        turn += 1; done[k] = (s, turn); cost = (cost.n + 1, cost.all + ms, max(cost.most, ms))
        // 一个字一万多字节，攒多了把久没用的扔掉一半
        if done.count > 1800 { let old = done.values.map(\.used).sorted()[900]; done = done.filter { $0.value.used > old } }
        if news.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in guard let self else { return }; let n = self.news; self.news = []; self.fresh(n) } }
        news.insert(k)
    }
    /// 换了字体、出去了：还没算的不算了
    func drop() { bench.cancelAllOperations(); making = [] }
    /// 整个不用了，腾出来
    func clear() { drop(); done = [:]; news = [] }

    /// 这款字量一量：拿十几个常用字，竖画横画半宽的中间数
    func gauge(_ font: CTFont, _ name: String) -> Gauge {
        if let g = Self.known[name] ?? lock.withLock({ gauges[name] }) { return g }
        desk.lock(); defer { desk.unlock() }                // 同一款只量一回，后到的等一等
        if let g = lock.withLock({ gauges[name] }) { return g }
        let f = CTFontCreateCopyWithAttributes(font, 1000, nil, nil)
        var halves: [Float] = [], bumps = 0, long: Float = 0
        for u in "春风水林花永之人大有天中国山石田".utf16 {
            var c = u, g = CGGlyph(0); guard CTFontGetGlyphsForCharacters(f, &c, &g, 1), g != 0, let s = Self.segs(f, g), !s.all.isEmpty else { continue }
            var h: Float = 0; _ = Self.run(s.all, s.counts, 2, 0.2, 0, &h); if h > 0 { halves.append(h) }
            // 拐来拐去的小碎段多，就是毛边
            var i = 0
            for n in s.counts {
                for j in 0..<n {
                    let a = s.all[i + j], b = s.all[i + (j + 1) % n], la: Float = hypotf(a.x1 - a.x0, a.y1 - a.y0), lb: Float = hypotf(b.x1 - b.x0, b.y1 - b.y0)
                    let ax: Float = a.quad != 0 ? a.cx : a.x0, ay: Float = a.quad != 0 ? a.cy : a.y0, bx: Float = b.quad != 0 ? b.cx : b.x1, by: Float = b.quad != 0 ? b.cy : b.y1
                    let out: Float = atan2f(a.y1 - ay, a.x1 - ax), into: Float = atan2f(by - b.y0, bx - b.x0)
                    var d: Float = abs(into - out); if d > .pi { d = 2 * .pi - d }
                    if d > 0.14, d < 1.22, la < 40, lb < 40 { bumps += 1 }
                    long += la
                }
                i += n
            }
        }
        halves.sort(); let brush = name.hasPrefix(Spot.ps) || long > 0 && Float(bumps) / long * 1000 > 0.25          // 三家体，和边上毛的，按毛笔字削
        let g = Gauge(half: halves.isEmpty ? 30 : Double(halves[halves.count / 2]), rough: brush ? 5 : 0, brush: brush)
        lock.withLock { gauges[name] = g }; return g
    }
    private static func cut(_ font: CTFont, _ k: Key, _ g: Gauge) -> Outline? {
        let z = CGFloat(k.scale) / 100, f = CTFontCreateCopyWithAttributes(font, 1000 * z, nil, nil)
        guard let s = segs(f, k.glyph), !s.all.isEmpty else { return nil }
        let a: Double = g.brush ? 2 : 2.4, half = max(g.half * Double(z), g.least + 0.5)
        var h: Float = 0
        return run(s.all, s.counts, Float(a), Float((g.least - a) / half), g.rough, &h) ?? Outline(full: s.all, thin: s.all, counts: s.counts)          // 削不了的照原样
    }

    private static func run(_ all: [ThinSeg], _ counts: [Int], _ a: Float, _ b: Float, _ rough: Float, _ h: inout Float) -> Outline? {
        let cap = all.count * 6 + 8000, zero = ThinSeg(x0: 0, y0: 0, cx: 0, cy: 0, x1: 0, y1: 0, quad: 0), n = counts.map(Int32.init)
        var full = [ThinSeg](repeating: zero, count: cap), thin = full, out = [Int32](repeating: 0, count: cap)
        let k = Int(thin_glyph(all, n, Int32(n.count), a, b, rough, &full, &thin, &out, Int32(cap), &h))
        guard k > 0 else { return nil }
        var got: [Int] = [], sum = 0
        for c in out { if sum >= k { break }; got.append(Int(c)); sum += Int(c) }
        guard sum == k else { return nil }
        return Outline(full: Array(full[..<k]), thin: Array(thin[..<k]), counts: got)
    }

    /// 字形的轮廓：先把叠着的笔画并起来，三次曲线换成几段二次的
    private static func segs(_ f: CTFont, _ g: CGGlyph) -> (all: [ThinSeg], counts: [Int])? {
        guard let raw = CTFontCreatePathForGlyph(f, g, nil) else { return nil }
        var all: [ThinSeg] = [], counts: [Int] = [], from = 0, at = CGPoint.zero, start = CGPoint.zero
        func line(_ p: CGPoint) { if hypot(p.x - at.x, p.y - at.y) > 0.01 { all.append(ThinSeg(x0: Float(at.x), y0: Float(at.y), cx: 0, cy: 0, x1: Float(p.x), y1: Float(p.y), quad: 0)) }; at = p }
        func quad(_ c: CGPoint, _ p: CGPoint) { all.append(ThinSeg(x0: Float(at.x), y0: Float(at.y), cx: Float(c.x), cy: Float(c.y), x1: Float(p.x), y1: Float(p.y), quad: 1)); at = p }
        func close() { if all.count > from { line(start); counts.append(all.count - from) }; from = all.count }
        raw.normalized(using: .winding).applyWithBlock { e in
            let p = e.pointee.points
            switch e.pointee.type {
            case .moveToPoint: close(); at = p[0]; start = at
            case .addLineToPoint: line(p[0])
            case .addQuadCurveToPoint: quad(p[0], p[1])
            case .addCurveToPoint:
                let a = at, b = p[0], c = p[1], d = p[2]
                // 三次和二次差多少，看三阶差；差得多就多切几段
                let ex: CGFloat = (d.x - a.x) - 3 * (c.x - b.x), ey: CGFloat = (d.y - a.y) - 3 * (c.y - b.y), far = Double(hypot(ex, ey)) * 0.12, n = max(1, min(6, Int(cbrt(far).rounded(.up))))
                func sum(_ p: CGPoint, _ i: CGFloat, _ q: CGPoint, _ j: CGFloat) -> CGPoint { CGPoint(x: p.x * i + q.x * j, y: p.y * i + q.y * j) }
                func at3(_ t: CGFloat) -> CGPoint { let u: CGFloat = 1 - t, i: CGFloat = u * u * u, j: CGFloat = 3 * u * u * t, k: CGFloat = 3 * u * t * t, l: CGFloat = t * t * t; return sum(sum(a, i, b, j), 1, sum(c, k, d, l), 1) }
                func way(_ t: CGFloat) -> CGPoint { let u: CGFloat = 1 - t, i: CGFloat = 3 * u * u, j: CGFloat = 6 * u * t, k: CGFloat = 3 * t * t; return sum(sum(sum(b, 1, a, -1), i, sum(c, 1, b, -1), j), 1, sum(d, 1, c, -1), k) }
                for i in 0..<n {
                    let s = CGFloat(i) / CGFloat(n), t = CGFloat(i + 1) / CGFloat(n), w = t - s, p0 = at3(s), p3 = i == n - 1 ? d : at3(t), v0 = way(s), v3 = way(t)
                    // 这一小段的两个控制点，合成一个
                    let c1 = sum(p0, 1, v0, w / 3), c2 = sum(p3, 1, v3, -w / 3)
                    quad(sum(sum(c1, 0.75, c2, 0.75), 1, sum(p0, 0.25, p3, 0.25), -1), p3)
                }
            case .closeSubpath: close(); at = start
            @unknown default: break
            }
        }
        close()
        return (all, counts)
    }
}
