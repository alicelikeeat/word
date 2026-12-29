import SwiftUI
import UIKit

/// 空白模式：纯白的底，很细的字。点一个字，它就消失，位置空着；再点一下又回来。书上的字一个不改
@Observable
final class Blank: Identifiable {
    /// 一章：题目，和一段段的字。都是书上本来的写法
    struct Leaf { var title: [Character], parts: [[Character]], file: URL, more: Bool
        /// 点掉的字记的是它在这里头第几个
        var all: [Character] { Array(title + parts.joined()) } }

    private(set) var leaf: Leaf
    private(set) var gone: Set<Int>
    /// 「全部恢复」以前点掉的那些，还能撤回来
    private(set) var undo: Set<Int>?

    /// 头一回跟着这本书的字体；在这里换过，就记着换的
    var face: String { didSet { UserDefaults.standard.set(face, forKey: "blank-face"); view?.relay() } }
    /// 粗细：0 最细，1 是这款字原来的样子
    var weight = UserDefaults.standard.object(forKey: "blank-weight") as? Double ?? 0.25 { didSet { UserDefaults.standard.set(weight, forKey: "blank-weight"); view?.thicken() } }
    var size = UserDefaults.standard.object(forKey: "blank-size") as? Double ?? 26 { didSet { guard size != oldValue else { return }; UserDefaults.standard.set(size, forKey: "blank-size"); view?.relay(soon: false) } }
    var tall = UserDefaults.standard.bool(forKey: "blank-tall") { didSet { UserDefaults.standard.set(tall, forKey: "blank-tall"); view?.relay() } }
    /// 简体、繁体：空的照书上本来的；只有繁体写法的字体，自己另记一样
    var trad: Bool { get { access(keyPath: \.trad); return Universe.antique.contains(face) ? !plain : old != flipped } set {
        withMutation(keyPath: \.trad) { if Universe.antique.contains(face) { plain = !newValue; UserDefaults.standard.set(plain, forKey: "blank-plain") } else { flipped = newValue != old } }; view?.relay() } }
    @ObservationIgnored private var plain = UserDefaults.standard.bool(forKey: "blank-plain")
    @ObservationIgnored private var flipped = false
    @ObservationIgnored private(set) var old: Bool
    /// 上面说一句话，过一会儿自己收
    var said = ""

    @ObservationIgnored weak var view: BlankView?
    /// 从第几个字看起；出去的时候停在哪个字
    @ObservationIgnored var start: Int
    /// 接着读：要下一章
    @ObservationIgnored let next: () -> Leaf?

    init(_ l: Leaf, at: Int, old: Bool, face: String, next: @escaping () -> Leaf?) {
        leaf = l; start = at; self.old = old; self.next = next; self.face = UserDefaults.standard.string(forKey: "blank-face").flatMap { f in Multiverse.faces.contains { $0.id == f } ? f : nil } ?? face; gone = Blanks.load(l.file, l.all)
    }

    var font: Face { var f = Multiverse.face(face); if f.id == "sanjia" { f.spot = Spot.last(Form.page.rawValue) }; f.latin = Latin.pick(nil, face: f.id, title: false, english: false); return f }
    /// 纸上看到的字
    func shown(_ c: [Character]) -> [Character] { trad == old ? c : trad ? Han.full(c) : Han.simple(c) }

    func toggle(_ i: Int) {
        if gone.remove(i) == nil { gone.insert(i) }
        undo = nil; said = ""; save()
    }
    func restore() {
        if let u = undo { gone = u; undo = nil } else { undo = gone; gone = [] }
        save(); view?.repaint()
    }
    func turn() {
        guard let l = next() else { return }
        leaf = l; start = 0; undo = nil; gone = Blanks.load(l.file, l.all); view?.relay(top: true)
    }
    private func save() { Blanks.save(gone, leaf.all, leaf.file) }
}

/// 细字画在一条条白纸上，滑到哪里画到哪里
final class BlankView: UIScrollView, UIScrollViewDelegate {
    /// 一个字摆在哪里（字心），是第几个字
    private struct Spot { let g: PlacedGlyph, x: CGFloat, y: CGFloat, n: Int, size: CGFloat }
    private final class Strip: UIView {
        var paint: (CGContext) -> Void = { _ in }
        override func draw(_ r: CGRect) { if let c = UIGraphicsGetCurrentContext() { paint(c) } }
    }
    private let blank: Blank, page = UIView(), veil = UIView()
    private var spots: [Spot] = [], rows: [Int: [Int]] = [:], cells: [Int: CGRect] = [:], strips: [Int: Strip] = [:]
    /// 正在消失、正在回来的字，另画在一层上
    private var moving: [Int: CAShapeLayer] = [:]
    /// 这一刻的粗细画出来的轮廓
    private var paths: [Thinner.Key: CGPath] = [:]
    private var laid = CGSize.zero, whole = CGSize.zero, later: DispatchWorkItem?
    private static let wide: CGFloat = 260
    static let ink = UIColor(white: 0.066, alpha: 1).cgColor
    private let more = UIButton(type: .system), tick = UIImpactFeedbackGenerator(style: .light)
    /// 底下的条占了多高，别压着末尾的字
    var foot: CGFloat = 0 { didSet { if foot != oldValue { if blank.tall { relay() } else { inset() } } } }

    init(_ b: Blank) {
        blank = b; super.init(frame: .zero); b.view = self
        backgroundColor = .white; delegate = self; contentInsetAdjustmentBehavior = .never; showsVerticalScrollIndicator = false; showsHorizontalScrollIndicator = false
        overrideUserInterfaceStyle = .light; accessibilityIdentifier = "空白"
        addSubview(page); veil.backgroundColor = UIColor(white: 1, alpha: 0.65); veil.isUserInteractionEnabled = false; veil.isHidden = true
        more.setTitle("接着下一章", for: .normal); more.titleLabel?.font = UIFont(name: Face.kai, size: 17); more.tintColor = UIColor(white: 0.4, alpha: 1); more.accessibilityIdentifier = "空白-下一章"
        more.addAction(UIAction { [weak b] _ in b?.turn() }, for: .touchUpInside)
        Thinner.shared.fresh = { [weak self] in self?.arrived($0) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != laid, bounds.width > 60, bounds.height > 200 { laid = bounds.size; relay() }
        show()
    }

    // MARK: 排

    /// 重新排：换了字体、字号、横竖、简繁。眼前读到的那个字还在眼前
    func relay(top: Bool = false, soon: Bool = true) {
        guard laid != .zero else { return }
        if !soon {          // 滑块拖着的时候，隔一小会儿排一次
            guard later == nil else { return }
            let w = DispatchWorkItem { [weak self] in self?.later = nil; self?.relay() }; later = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: w); return
        }
        let at = top ? 0 : spots.isEmpty ? blank.start : corner
        Thinner.shared.drop(); paths = [:]; for l in moving.values { l.removeFromSuperlayer() }; moving = [:]
        lay(); for s in strips.values { s.removeFromSuperview() }; strips = [:]; inset(); reach(at); show()
    }

    private func lay() {
        spots = []; rows = [:]; cells = [:]
        let f = blank.font, z: CGFloat = laid.width / Layout.pageWidth, s = CGFloat(blank.size), flat = !blank.tall, top: CGFloat = safeAreaInsets.top + 52, high: CGFloat = (laid.height - top - low - 18) / z
        var from = 0, at: CGFloat = flat ? top : 26 * z
        func put(_ raw: [Character], _ size: CGFloat, _ lead: CGFloat, _ gap: CGFloat) {
            defer { from += raw.count }
            guard raw.contains(where: { !$0.isWhitespace && !Things.special($0) }) else { return }
            let c = blank.shown(raw), st = Layout.Style(size: size, pitch: (size * 1.96).rounded(), track: flat ? 1 : 1.06, top: 0, bottom: high)
            // 文题里自己带着空格起头的，不再多让两格
            let own = raw.first.map(\.isWhitespace) == true, l = flat ? Layout.lines(c, face: f, style: st, from: own ? 0 : lead) : Layout.seg(c, face: f, style: st, from: own ? 0 : lead)
            for g in l.glyphs where g.picture == nil && !g.note {
                let x: CGFloat = flat ? (Layout.margin + g.x) * z : at - g.x * z, y: CGFloat = (flat ? at : top) + g.y * z, n = from + g.char, k = spots.count
                spots.append(Spot(g: g, x: x, y: y, n: n, size: size * z))
                rows[Int((flat ? y : x) / Self.wide), default: []].append(k)
                let e: CGFloat = size * z, r = CGRect(x: x - e / 2, y: y - e / 2, width: e, height: e); cells[n] = cells[n].map { $0.union(r) } ?? r
            }
            let long: CGFloat = flat ? l.height : l.width; at += (long + gap) * z
        }
        put(blank.leaf.title, min(s * 1.5, 46), 0, s * 1.2)
        let lead: CGFloat = flat ? s * 2 : s * 2.12
        for p in blank.leaf.parts { put(p, s, lead, s * 0.5) }
        whole = flat ? CGSize(width: laid.width, height: at + 90) : CGSize(width: max(laid.width, at + 90), height: laid.height)
        more.removeFromSuperview()
        if blank.leaf.more { more.frame = flat ? CGRect(x: laid.width / 2 - 80, y: at + 14, width: 160, height: 48) : CGRect(x: whole.width - at - 74, y: laid.height * 0.4, width: 64, height: 48); more.titleLabel?.numberOfLines = 0; page.addSubview(more) }
        page.frame = CGRect(origin: .zero, size: whole); contentSize = whole
    }
    /// 竖排从右往左：排的时候从右边量起，画的时候翻过来
    private func mirror(_ x: CGFloat) -> CGFloat { blank.tall ? whole.width - x : x }
    private func inset() { contentInset = blank.tall ? .zero : UIEdgeInsets(top: 0, left: 0, bottom: low, right: 0) }
    private var low: CGFloat { foot + safeAreaInsets.bottom }

    /// 眼前头一个字
    private var corner: Int {
        let v = CGRect(origin: contentOffset, size: bounds.size).insetBy(dx: -1, dy: safeAreaInsets.top + 10)
        if blank.tall ? contentOffset.x > whole.width - bounds.width - 12 : contentOffset.y < 12 { return 0 }
        return spots.lazy.filter { v.contains(CGPoint(x: self.mirror($0.x), y: $0.y)) }.map(\.n).min() ?? 0
    }
    var here: Int { corner }
    private func reach(_ n: Int) {
        guard n > 0, let s = spots.first(where: { $0.n >= n }) else { contentOffset = blank.tall ? CGPoint(x: max(0, whole.width - bounds.width), y: 0) : .zero; return }
        if blank.tall { let x: CGFloat = mirror(s.x) - bounds.width + 44, end: CGFloat = whole.width - bounds.width; contentOffset = CGPoint(x: max(0, min(end, x)), y: 0) }
        else { let y: CGFloat = s.y - safeAreaInsets.top - 60, end: CGFloat = whole.height + low - bounds.height; contentOffset = CGPoint(x: 0, y: max(0, min(end, y))) }
    }

    // MARK: 画

    private var spread: ClosedRange<Int> {
        let a: CGFloat = blank.tall ? whole.width - contentOffset.x - bounds.width : contentOffset.y, b: CGFloat = a + (blank.tall ? bounds.width : bounds.height)
        let x = max(0, Int((a / Self.wide).rounded(.down)) - 1); return x...max(x, Int((b / Self.wide).rounded(.down)) + 1)
    }
    private func show() {
        guard whole != .zero else { return }
        let want = spread
        for (k, s) in strips where !want.contains(k) { s.removeFromSuperview(); strips[k] = nil }
        for k in want where strips[k] == nil && rows[k] != nil {
            // 上下各多留一截，骑在边上的字不切断
            let pad: CGFloat = 60, a: CGFloat = CGFloat(k) * Self.wide - pad, w: CGFloat = Self.wide + pad * 2, box = blank.tall ? CGRect(x: whole.width - a - w, y: 0, width: w, height: whole.height) : CGRect(x: 0, y: a, width: whole.width, height: w), s = Strip(frame: box)
            s.isOpaque = false; s.backgroundColor = .clear; s.isUserInteractionEnabled = false; s.contentMode = .redraw
            s.paint = { [weak self, weak s] c in if let self, let s { self.paint(k, c, s.frame.origin) } }
            strips[k] = s; page.insertSubview(s, at: 0)
        }
        spoken = nil
    }
    private func stem(_ k: Thinner.Key, _ font: CTFont, _ size: CGFloat) -> Double {
        let s = Thinner.shared.gauge(font, k.font).stems; return Hair.stem(blank.weight, size: Double(size), thin: s.thin, full: s.full * Double(k.scale) / 100, least: Thinner.shared.gauge(font, k.font).floor)
    }
    private func path(_ s: Spot, _ k: Thinner.Key, _ o: Outline) -> CGPath {
        if let p = paths[k] { return p }
        let p = o.path(stem(k, s.g.font, s.size)); paths[k] = p; return p
    }
    /// 字自己的坐标到纸上
    private func seat(_ s: Spot, _ from: CGPoint) -> CGAffineTransform {
        let u: CGFloat = s.size / 1000, i: CGFloat = 1000 / inner(s), m = CGPoint(x: s.g.mid.x * i, y: s.g.mid.y * i)
        var t = CGAffineTransform(translationX: mirror(s.x) - from.x, y: s.y - from.y)
        if s.g.key.turned { t = t.rotated(by: .pi / 2) }
        return t.scaledBy(x: u, y: -u).translatedBy(x: -m.x, y: -m.y)
    }
    /// 排的时候按多大的字号
    private func inner(_ s: Spot) -> CGFloat { s.size * Layout.pageWidth / laid.width }
    private func paint(_ k: Int, _ c: CGContext, _ from: CGPoint) {
        c.setFillColor(BlankView.ink); let all = CGMutablePath()
        for i in rows[k] ?? [] {
            let s = spots[i]; guard !blank.gone.contains(s.n), moving[s.n] == nil else { continue }
            let key = Thinner.key(s.g, inner(s)), state = Thinner.shared.ask(s.g, inner(s))
            if case .ready(let o)? = state { all.addPath(path(s, key, o), transform: seat(s, from)); continue }
            // 还没算好的，先用原来的字淡淡地画着；表情没有轮廓可削，照原样画
            let z = laid.width / Layout.pageWidth; c.saveGState(); if state == nil { c.setAlpha(0.2) }
            c.translateBy(x: mirror(s.x) - from.x, y: s.y - from.y); if s.g.key.turned { c.rotate(by: .pi / 2) }; c.scaleBy(x: z, y: -z)
            var g = s.g.key.glyph, p = CGPoint(x: -s.g.mid.x, y: -s.g.mid.y); c.textMatrix = .identity; CTFontDrawGlyphs(s.g.font, &g, &p, 1, c); c.restoreGState()
        }
        c.addPath(all); c.fillPath()
    }
    /// 又算好了一批字：有它们的那几条重画
    private func arrived(_ n: Set<Thinner.Key>) {
        for (k, s) in strips where (rows[k] ?? []).contains(where: { n.contains(Thinner.key(spots[$0].g, inner(spots[$0]))) }) { s.setNeedsDisplay() }
        // 眼前的齐了，后面一屏先备着
        if Thinner.shared.waiting == 0 { let e = spread.upperBound; for k in e + 1...e + 3 { for i in rows[k] ?? [] { _ = Thinner.shared.ask(spots[i].g, inner(spots[i]), soon: false) } } }
        count()
    }
    func thicken() { paths = [:]; repaint(soft: false) }
    func repaint(soft: Bool = true) {
        for s in strips.values { if soft, Motion.fade(0.4) > 0 { UIView.transition(with: s, duration: 0.4, options: [.transitionCrossDissolve, .allowUserInteraction]) { s.setNeedsDisplay(); s.layer.displayIfNeeded() } } else { s.setNeedsDisplay() } }
        count()
    }

    // MARK: 点

    /// 点在哪个字上：点在字缝里，就近算一个；离得远的空白不算
    private func hit(_ p: CGPoint) -> Int? {
        let q = CGPoint(x: blank.tall ? whole.width - p.x : p.x, y: p.y), k = Int((blank.tall ? q.x : q.y) / Self.wide); var around: [(Int, CGRect)] = []
        for r in k - 1...k + 1 { for i in rows[r] ?? [] { if let c = cells[spots[i].n] { around.append((spots[i].n, c)) } } }
        let gaps: [Double] = around.map { a -> Double in
            let r = a.1, dx: CGFloat = max(r.minX - q.x, 0, q.x - r.maxX), dy: CGFloat = max(r.minY - q.y, 0, q.y - r.maxY)
            let edge = Double(hypot(dx, dy)), heart = Double(hypot(r.midX - q.x, r.midY - q.y))
            return edge + heart * 0.01
        }
        return Touch.nearest(gaps, size: blank.size * Double(laid.width / Layout.pageWidth)).map { around[$0].0 }
    }
    private func place(_ n: Int) -> CGRect? { cells[n].map { CGRect(x: blank.tall ? whole.width - $0.maxX : $0.minX, y: $0.minY, width: $0.width, height: $0.height) } }
    // 手指一落下先淡一下，松手才消失
    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent?) {
        super.touchesBegan(ts, with: e)
        if let t = ts.first { down = (t.location(in: self.window), t.timestamp, contentOffset) }
        guard ts.count == 1, let t = ts.first, let n = hit(t.location(in: page)), !blank.gone.contains(n), let r = place(n) else { return }
        veil.frame = r; veil.isHidden = false; page.addSubview(veil)
    }
    private var down = (at: CGPoint.zero, t: TimeInterval(0), off: CGPoint.zero)
    override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent?) {
        super.touchesEnded(ts, with: e); veil.isHidden = true
        guard let t = ts.first, e?.allTouches?.count == 1 else { return }
        let p = t.location(in: window), o = contentOffset
        if Touch.counts(moved: hypot(p.x - down.at.x, p.y - down.at.y), held: t.timestamp - down.t, rolled: hypot(o.x - down.off.x, o.y - down.off.y)), let n = hit(t.location(in: page)) { flip(n) }
    }
    override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent?) { super.touchesCancelled(ts, with: e); veil.isHidden = true }
    func flip(_ n: Int) {
        let back = blank.gone.contains(n), dur = Motion.fade(back ? 0.34 : 0.5); tick.impactOccurred(intensity: 0.6)
        moving[n]?.removeFromSuperlayer(); moving[n] = nil; blank.toggle(n)
        // 消失是先细下去再没有，回来是先有一道影子再长起来
        if dur > 0, let l = ghost(n, back) {
            moving[n] = l; page.layer.addSublayer(l)
            DispatchQueue.main.asyncAfter(deadline: .now() + dur + 0.02) { [weak self, weak l] in
                guard let self, let l, self.moving[n] === l else { return }
                self.moving[n] = nil; if back { self.redraw(n) }
                DispatchQueue.main.async { l.removeFromSuperlayer() }
            }
        }
        redraw(n); count()
    }
    private func redraw(_ n: Int) { for (k, s) in strips where (rows[k] ?? []).contains(where: { spots[$0].n == n }) { s.setNeedsDisplay(); s.layer.displayIfNeeded() } }
    private func ghost(_ n: Int, _ back: Bool) -> CAShapeLayer? {
        let now = CGMutablePath(), least = CGMutablePath()
        for s in spots where s.n == n {
            let k = Thinner.key(s.g, inner(s)); guard case .ready(let o)? = Thinner.shared.ask(s.g, inner(s)) else { return nil }
            let t = seat(s, .zero); now.addPath(path(s, k, o), transform: t); least.addPath(o.path(0), transform: t)
        }
        guard !now.isEmpty else { return nil }
        let l = CAShapeLayer(), dur = back ? 0.34 : 0.5; l.fillColor = BlankView.ink; l.path = back ? now : least; l.opacity = back ? 1 : 0
        let p = CABasicAnimation(keyPath: "path"); p.fromValue = back ? least : now; p.toValue = l.path; p.duration = dur; p.timingFunction = CAMediaTimingFunction(name: .easeOut)
        let o = CABasicAnimation(keyPath: "opacity"); o.fromValue = back ? 0 : 1; o.toValue = back ? 1 : 0; o.duration = back ? 0.26 : 0.4; o.beginTime = 0; o.fillMode = .forwards; o.timingFunction = CAMediaTimingFunction(name: back ? .easeOut : .easeIn)
        let g = CAAnimationGroup(); g.animations = [p, o]; g.duration = dur; l.add(g, forKey: "go"); return l
    }

    // MARK: 念屏、测试

    /// 念屏的时候一个字是一个按钮：读这个字，点掉了就读「空」，点两下切换
    private final class Word: UIAccessibilityElement { var act: () -> Void = { }; override func accessibilityActivate() -> Bool { act(); return true } }
    private var spoken: [Word]?
    override var accessibilityElements: [Any]? {
        get {
            if let s = spoken { return s }
            let v = CGRect(origin: contentOffset, size: CGSize(width: bounds.width, height: bounds.height - low)), all = ([blank.leaf.title] + blank.leaf.parts).flatMap { blank.shown($0) }
            var out: [Word] = [], seen: Set<Int> = []
            for k in spread { for i in rows[k] ?? [] {
                let n = spots[i].n; guard seen.insert(n).inserted, all.indices.contains(n), let r = place(n), r.intersects(v) else { continue }
                let e = Word(accessibilityContainer: self); e.accessibilityLabel = blank.gone.contains(n) ? "空" : String(all[n]); e.accessibilityIdentifier = "字\(n)"
                e.accessibilityTraits = n < blank.leaf.title.count ? [.button, .header] : .button; e.accessibilityFrameInContainerSpace = r; e.act = { [weak self] in self?.flip(n) }; out.append(e)
            } }
            if more.superview != nil, more.frame.intersects(v) { let b = Word(accessibilityContainer: self); b.accessibilityLabel = "接着下一章"; b.accessibilityIdentifier = "空白-下一章"; b.accessibilityTraits = .button; b.accessibilityFrameInContainerSpace = more.frame; b.act = { [weak self] in self?.blank.turn() }; out.append(b) }
            spoken = out; return out
        }
        set { }
    }
    /// 点掉几个、算了几个字、平均和最慢几毫秒、还等着几个，给测试看
    private(set) var tally = ""
    private func count() {
        spoken = nil; let c = Thinner.shared.cost
        tally = "\(blank.gone.count)|\(c.n)|\(String(format: "%.1f", c.n > 0 ? c.all / Double(c.n) : 0))|\(Int(c.most))|\(Thinner.shared.waiting)|\(here)|\(AirView.weight)"
        let t = tally; DispatchQueue.main.async { [weak self] in self?.told(t) }
    }
    var told: (String) -> Void = { _ in }
    func scrollViewDidScroll(_ s: UIScrollView) { show(); veil.isHidden = true }
    /// 滑着看的时候，底下的调整先收起
    var rolled: () -> Void = { }
    func scrollViewWillBeginDragging(_ s: UIScrollView) { rolled() }
    func scrollViewDidEndDecelerating(_ s: UIScrollView) { count() }
    func scrollViewDidEndDragging(_ s: UIScrollView, willDecelerate d: Bool) { if !d { count() } }
}

struct BlankPaper: UIViewRepresentable {
    let blank: Blank, foot: CGFloat, told: (String) -> Void, rolled: () -> Void
    func makeUIView(context: Context) -> BlankView { let v = BlankView(blank); v.told = told; v.rolled = rolled; v.foot = foot; return v }
    func updateUIView(_ v: BlankView, context: Context) { v.foot = foot }
}

/// 一款字的名字，用它自己的细字写
private struct ThinName: UIViewRepresentable {
    let face: Face
    final class Tag: UIView {
        var face: Face? { didSet { if face?.id != oldValue?.id { set() } } }
        private var glyphs: [PlacedGlyph] = [], wide: CGFloat = 0
        private static let size: CGFloat = 23
        override init(frame: CGRect) { super.init(frame: frame); isOpaque = false; backgroundColor = .clear; isUserInteractionEnabled = false; contentMode = .redraw }
        required init?(coder: NSCoder) { fatalError() }
        private func set() {
            guard let face else { return }
            let name = Array(Universe.antique.contains(face.id) ? Han.full(face.name) : face.name), l = Layout.lines(name, face: face, style: Layout.Style(size: Self.size, pitch: 36, track: 1))
            glyphs = l.glyphs; wide = (l.carets.last?.x ?? 0) + 2; invalidateIntrinsicContentSize(); setNeedsDisplay()
        }
        override var intrinsicContentSize: CGSize { CGSize(width: max(24, wide), height: 36) }
        override func draw(_ r: CGRect) {
            guard let c = UIGraphicsGetCurrentContext() else { return }
            var wait = false; c.setFillColor(BlankView.ink)
            for g in glyphs {
                guard let s = Thinner.shared.ask(g, Self.size) else { wait = true; continue }
                guard case .ready(let o) = s else { continue }
                let k = Thinner.shared.gauge(g.font, g.key.font), u = Self.size / 1000
                c.saveGState(); c.translateBy(x: g.x, y: g.y); c.scaleBy(x: u, y: -u); c.translateBy(x: -g.mid.x / u, y: -g.mid.y / u)
                c.addPath(o.path(Hair.stem(0.45, size: Double(Self.size), thin: k.stems.thin, full: k.stems.full * g.key.size / Self.size, least: k.floor))); c.fillPath(); c.restoreGState()
            }
            if wait { DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.setNeedsDisplay() } }
        }
    }
    func makeUIView(context: Context) -> Tag { let t = Tag(); t.face = face; return t }
    func updateUIView(_ v: Tag, context: Context) { v.face = face }
    func sizeThatFits(_ p: ProposedViewSize, uiView v: Tag, context: Context) -> CGSize? { v.intrinsicContentSize }
}

/// 空白模式的一屏：白纸细字，底下一条调整
struct BlankScreen: View {
    let blank: Blank, faces: [Face], close: (Blank) -> Void
    @State private var bar = true
    @State private var more = false
    @State private var kind = Face.Kind.print
    @State private var foot: CGFloat = 0
    @State private var tally = ""
    private let ink = Color(white: 0.066), dim = Color(white: 0.42)

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.white.ignoresSafeArea()
            BlankPaper(blank: blank, foot: bar ? foot : 40, told: { tally = $0 }, rolled: { if bar, !blank.tall { bar = false } }).ignoresSafeArea()
            if bar { panel.background { GeometryReader { g in Color.clear.onAppear { foot = g.size.height }.onChange(of: g.size.height) { _, h in foot = h } } }.transition(.move(edge: .bottom)) }
            else {
                Button { bar = true } label: { Circle().strokeBorder(ink, lineWidth: 1).frame(width: 12, height: 12).frame(width: 52, height: 52).contentShape(.rect) }
                    .buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 8).accessibilityLabel("打开调整").accessibilityIdentifier("空白-打开")
            }
            if !blank.said.isEmpty { Text(blank.said).font(Kit.font(16)).foregroundStyle(dim).frame(maxHeight: .infinity, alignment: .top).padding(.top, 8).allowsHitTesting(false).transition(.opacity).accessibilityIdentifier("空白-说") }
            #if DEBUG
            Text(tally).font(.system(size: 1)).opacity(0.01).allowsHitTesting(false).accessibilityIdentifier("空白-数")
            #endif
        }
        .environment(\.colorScheme, .light)
        .animation(Motion.ui(.easeOut(duration: 0.28)), value: bar).animation(Motion.ui(.easeOut(duration: 0.24)), value: more).animation(Motion.ui(.easeOut(duration: 0.4)), value: blank.said)
        .statusBarHidden().persistentSystemOverlays(.hidden)
        .onAppear { kind = Multiverse.face(blank.face).kind }
        .task {
            // 头几回说一声怎么用
            let n = UserDefaults.standard.integer(forKey: "blank-seen"); UserDefaults.standard.set(n + 1, forKey: "blank-seen"); guard n < 3 else { return }
            blank.said = "点一个字，它就消失；再点，又回来"; try? await Task.sleep(for: .seconds(5)); blank.said = ""
        }
        .onDisappear { Thinner.shared.clear() }
    }

    private var panel: some View {
        @Bindable var blank = blank
        return VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach([Face.Kind.print, .kai, .hand, .cursive, .li, .fun, .own].filter { k in faces.contains { $0.kind == k } }) { k in word(k.rawValue, k == kind, "空白类-") { kind = k } }
                Spacer(minLength: 0)
            }
            ScrollViewReader { r in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(faces.filter { $0.kind == kind }) { f in
                            Button { blank.face = f.id } label: {
                                ThinName(face: f).fixedSize().opacity(f.id == blank.face ? 1 : 0.5).padding(.horizontal, 10).frame(height: 50).overlay(alignment: .bottom) { mark(f.id == blank.face) }.contentShape(.rect)
                            }.buttonStyle(.plain).id(f.id).accessibilityLabel(f.name).accessibilityIdentifier("空白字-" + f.id).accessibilityAddTraits(f.id == blank.face ? .isSelected : [])
                        }
                    }
                }.scrollClipDisabled().onAppear { r.scrollTo(blank.face, anchor: .center) }
            }
            line("细", "粗", $blank.weight, 0...1, "空白-粗细", wedge: true)
            if more {
                line("小", "大", $blank.size, 17...48, "空白-字号", wedge: false)
                HStack(spacing: 2) {
                    word("横", !blank.tall, "空白-") { if blank.tall { blank.tall = false } }; word("竖", blank.tall, "空白-") { if !blank.tall { blank.tall = true } }
                    Spacer()
                    word("简", !blank.trad, "空白-") { if blank.trad { blank.trad = false } }; word("繁", blank.trad, "空白-") { if !blank.trad { blank.trad = true } }
                }
            }
            HStack(spacing: 2) {
                word("回到书里", nil, "空白-") { close(blank) }
                Spacer()
                if !blank.gone.isEmpty || blank.undo != nil { word(blank.undo != nil ? "撤回" : "全部恢复", nil, "空白-") { blank.restore() } }
                word(more ? "少些" : "更多", nil, "空白-") { more.toggle() }
                word("收起", nil, "空白-") { bar = false }
            }
        }
        .padding(.horizontal, 18).padding(.bottom, 4)
        .background { Color.white.ignoresSafeArea().overlay(alignment: .top) { LinearGradient(colors: [.white.opacity(0), .white], startPoint: .top, endPoint: .bottom).frame(height: 36).offset(y: -36).allowsHitTesting(false) } }
    }
    private func mark(_ on: Bool) -> some View { Rectangle().fill(ink).frame(width: 18, height: 1).padding(.bottom, 5).opacity(on ? 1 : 0) }
    private func word(_ t: String, _ on: Bool?, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(t).font(Kit.font(17)).foregroundStyle(on == true ? ink : dim).lineLimit(1).fixedSize().padding(.horizontal, 8).frame(minWidth: 44, minHeight: 46).overlay(alignment: .bottom) { mark(on == true) }.contentShape(.rect) }
            .buttonStyle(.plain).accessibilityIdentifier(id + t).accessibilityAddTraits(on == true ? .isSelected : [])
    }
    /// 滑道自己就是一笔：左边细，右边粗
    private func line(_ a: String, _ b: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, _ id: String, wedge: Bool) -> some View {
        HStack(spacing: 14) { Text(a).font(Kit.font(15)); Stroke(value: v, range: r, wedge: wedge).accessibilityLabel(wedge ? "粗细" : "字号").accessibilityIdentifier(id); Text(b).font(Kit.font(15)) }.foregroundStyle(dim).frame(height: 46).padding(.horizontal, 6)
    }
}

private struct Stroke: View {
    @Binding var value: Double
    let range: ClosedRange<Double>, wedge: Bool
    private var part: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }
    var body: some View {
        GeometryReader { g in
            let w = g.size.width - 24, h = g.size.height
            ZStack(alignment: .topLeading) {
                Self.shaft(w, h / 2, wedge).fill(.black)
                Circle().fill(.white).overlay(Circle().strokeBorder(.black, lineWidth: 1)).frame(width: 24, height: 24).position(x: 12 + w * CGFloat(part), y: h / 2)
            }.contentShape(.rect).gesture(DragGesture(minimumDistance: 0).onChanged { g in set(Double((g.location.x - 12) / max(1, w))) })
        }
        .accessibilityElement(children: .ignore).accessibilityValue("\(Int((part * 100).rounded()))").accessibilityAdjustableAction { d in set(part + (d == .increment ? 0.1 : -0.1)) }
    }
    private static func shaft(_ w: CGFloat, _ y: CGFloat, _ wedge: Bool) -> Path {
        let t: CGFloat = wedge ? 0.3 : 0.4, e: CGFloat = wedge ? 2.4 : 0.4; var p = Path()
        p.move(to: CGPoint(x: 12, y: y - t)); p.addLine(to: CGPoint(x: 12 + w, y: y - e)); p.addLine(to: CGPoint(x: 12 + w, y: y + e)); p.addLine(to: CGPoint(x: 12, y: y + t)); p.closeSubpath(); return p
    }
    private func set(_ p: Double) { value = range.lowerBound + min(1, max(0, p)) * (range.upperBound - range.lowerBound) }
}
