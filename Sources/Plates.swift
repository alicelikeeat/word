import SwiftUI
import UIKit
import ImageIO
import WebKit

/// 取图：照要用的大小解，不把几千像素的原图整张放进内存
enum Pictures {
    static func load(_ u: URL, _ most: CGFloat) -> UIImage? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                 kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: max(64, most)] as CFDictionary) else { return nil }
        return UIImage(cgImage: i)
    }

    /// 是不是白底的图：缩成小小一张，数一数白的地方占多少
    static func pale(_ i: UIImage) -> Bool {
        guard let c = i.cgImage else { return true }
        var g = [UInt8](repeating: 255, count: 32 * 32)
        g.withUnsafeMutableBytes { raw in
            guard let x = CGContext(data: raw.baseAddress, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 32, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            x.setFillColor(gray: 1, alpha: 1); x.fill(CGRect(x: 0, y: 0, width: 32, height: 32)); x.interpolationQuality = .medium; x.draw(c, in: CGRect(x: 0, y: 0, width: 32, height: 32))
        }
        return g.filter { $0 > 228 }.count > 32 * 32 * 45 / 100
    }

    /// 图、表格、放不了的东西，都变成一张能放的图
    @MainActor static func image(_ t: Thing, _ folder: URL, _ face: Face, _ ink: UIColor, _ size: CGSize, _ done: @escaping (UIImage?) -> Void) {
        guard t.kind == .figure, !t.file.isEmpty else { return done(Grids.draw(t, face, ink)) }
        let u = folder.appendingPathComponent(t.file)
        if u.pathExtension == "svg" {
            let k = min(size.width / CGFloat(max(1, t.w)), size.height / CGFloat(max(1, t.h)))
            return Vector.draw(u, CGSize(width: CGFloat(t.w) * k, height: CGFloat(t.h) * k)) { done($0 ?? Grids.draw(Thing(kind: .figure, text: t.text), face, ink)) }
        }
        let most = max(size.width, size.height) * 3
        DispatchQueue.global(qos: .userInitiated).async {
            let i = load(u, most)
            DispatchQueue.main.async { done(i ?? Grids.draw(Thing(kind: .figure, text: t.text), face, ink)) }
        }
    }
}

/// 矢量图：系统没有现成的办法，借网页来画。不联网，不跑脚本
@MainActor final class Vector: NSObject, WKNavigationDelegate {
    private static var busy: [Vector] = []
    private let web: WKWebView, size: CGSize, done: (UIImage?) -> Void

    static func draw(_ u: URL, _ size: CGSize, _ done: @escaping (UIImage?) -> Void) {
        guard let d = try? Data(contentsOf: u), d.count < 8 << 20 else { return done(nil) }
        busy.append(Vector(d, size, done))
    }
    private init(_ d: Data, _ s: CGSize, _ f: @escaping (UIImage?) -> Void) {
        let c = WKWebViewConfiguration()
        c.defaultWebpagePreferences.allowsContentJavaScript = false
        c.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: CGRect(origin: .zero, size: s), configuration: c); size = s; done = f
        super.init()
        web.isOpaque = false; web.backgroundColor = .clear; web.scrollView.backgroundColor = .clear; web.navigationDelegate = self
        // 图当成一张图片放进去，里面写的外链一概不会去取
        web.loadHTMLString("<meta http-equiv=Content-Security-Policy content=\"default-src 'none'; img-src data:; style-src 'unsafe-inline'\"><meta name=viewport content='width=device-width'><body style='margin:0;background:transparent'><img style='width:100vw;height:100vh;object-fit:contain' src='data:image/svg+xml;base64,\(d.base64EncodedString())'>", baseURL: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.finish(nil) }
    }
    private var over = false
    private func finish(_ i: UIImage?) { guard !over else { return }; over = true; done(i); Self.busy.removeAll { $0 === self } }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        let c = WKSnapshotConfiguration(); c.rect = CGRect(origin: .zero, size: size); c.snapshotWidth = NSNumber(value: Double(size.width))
        w.takeSnapshot(with: c) { [weak self] i, _ in self?.finish(i) }
    }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { finish(nil) }
}

/// 印在纸上的一块。浅色的纸上，图的白底就是纸；深色的纸和有栏线的书上，图裱在一张小纸上再贴上去
final class PlateView: UIView {
    struct Look: Equatable { let mounted: Bool, dark: Bool, face: String, ink: SIMD3<Float> }
    private let plate: Board.Plate, look: Look, image = UIImageView()
    private var asked = CGSize.zero, clip: UIView?
    private let ready: () -> Void

    init(_ p: Board.Plate, _ l: Look, _ f: @escaping () -> Void) {
        plate = p; look = l; ready = f
        super.init(frame: .zero)
        isUserInteractionEnabled = false; isAccessibilityElement = false
        image.contentMode = p.bag.list[p.thing].kind == .table ? .topLeft : .scaleAspectFit
        image.clipsToBounds = true; image.alpha = 0
        addSubview(image)
        if l.mounted {
            backgroundColor = SlipView.paper.map { UIColor(patternImage: $0) } ?? .white
            layer.shadowColor = UIColor.black.cgColor; layer.shadowOpacity = 0.28; layer.shadowRadius = 2; layer.shadowOffset = CGSize(width: 0, height: 1)
            if l.dark { alpha = 0.86 }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func same(_ p: Board.Plate, _ l: Look) -> Bool { p.stream == plate.stream && p.thing == plate.thing && p.rect.size == plate.rect.size && p.bag === plate.bag && l == look }

    /// fade：白页下边是印章，图和字一样到那里淡进纸里
    func place(_ r: CGRect, fade: ClosedRange<CGFloat>? = nil, brow: CGFloat? = nil) {
        // 有框的：出了框的上沿也裁掉
        if let b = brow, r.minY < b, r.height > 1 {
            let c = clip ?? { let c = UIView(); c.backgroundColor = .black; clip = c; return c }()
            c.frame = CGRect(x: 0, y: min(r.height, b - r.minY), width: r.width, height: max(0, (fade?.upperBound ?? r.maxY) - max(b, r.minY))); mask = c
        } else if mask != nil { mask = nil }
        if mask == nil, let f = fade, r.maxY > f.lowerBound, r.height > 1 {
            let g = layer.mask as? CAGradientLayer ?? { let g = CAGradientLayer(); g.colors = [UIColor.black.cgColor, UIColor.clear.cgColor]; layer.mask = g; return g }()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            g.frame = CGRect(origin: .zero, size: r.size)
            g.startPoint = CGPoint(x: 0.5, y: (f.lowerBound - r.minY) / r.height); g.endPoint = CGPoint(x: 0.5, y: (f.upperBound - r.minY) / r.height)
            CATransaction.commit()
        } else if mask == nil, layer.mask != nil { layer.mask = nil }
        let edge: CGFloat = look.mounted ? 7 * r.width / max(1, plate.rect.width) : 0
        if frame != r { frame = r }
        image.frame = bounds.insetBy(dx: edge, dy: edge)
        // 头一次放上来才去取；远看时取小的，走近了再取清楚的
        let t = plate.bag.list[plate.thing], want = r.width > plate.rect.width * 0.5 ? plate.rect.size : CGSize(width: r.width * 1.5, height: r.height * 1.5)
        guard want.width > asked.width * 1.2 else { fitTable(); return }
        asked = want
        Pictures.image(t, plate.bag.folder, Multiverse.face(look.face), UIColor(red: CGFloat(look.ink.x), green: CGFloat(look.ink.y), blue: CGFloat(look.ink.z), alpha: 1), want) { [weak self] i in
            guard let self else { return }
            self.image.image = i
            // 白底的线描、图表，白底就是纸；照片和彩图本来有自己的颜色，盖在纸上，不让纸色染脏
            if !self.look.mounted { self.layer.compositingFilter = t.kind != .figure || i.map(Pictures.pale) ?? true ? "multiplyBlendMode" : nil }
            self.fitTable()
            if self.image.alpha == 0 { UIView.animate(withDuration: Motion.fade(0.25)) { self.image.alpha = 1 } }
            self.ready()
        }
    }
    /// 表格太宽时按最小看得清的字号画，只露出左上角
    private func fitTable() {
        guard image.contentMode == .topLeft, let i = image.image, i.size.width > 0 else { return }
        let k = max(0.55, min(1, plate.rect.width / i.size.width, plate.rect.height / i.size.height)) * bounds.width / max(1, plate.rect.width)
        image.layer.contentsGravity = .topLeft; image.layer.contentsScale = i.scale / max(0.01, k)
    }
}

/// 书的封面，看全部时像一本真书靠在旁边
final class CoverView: UIView {
    private let image = UIImageView()
    init(_ u: URL) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.shadowColor = UIColor.black.cgColor; layer.shadowOpacity = 0.35; layer.shadowRadius = 4; layer.shadowOffset = CGSize(width: -1, height: 3)
        image.contentMode = .scaleAspectFill; image.clipsToBounds = true; image.layer.cornerRadius = 1.5
        addSubview(image)
        DispatchQueue.global(qos: .userInitiated).async { let i = Pictures.load(u, 700); DispatchQueue.main.async { [weak self] in self?.image.image = i; self?.fit() } }
    }
    required init?(coder: NSCoder) { fatalError() }
    private var room = CGRect.zero
    /// 靠右放，不出这一块地方
    func place(_ r: CGRect) { guard r != room else { return }; room = r; fit() }
    private func fit() {
        guard let i = image.image, room.width > 0 else { return }
        let k = min(room.width / i.size.width, room.height / i.size.height), z = CGSize(width: i.size.width * k, height: i.size.height * k)
        frame = CGRect(x: room.maxX - z.width, y: room.midY - z.height / 2, width: z.width, height: z.height)
        image.frame = bounds
    }
}

/// 注释：在记号旁边弹出的一张小纸条
struct FootnoteSlip: View {
    let note: Desk.Footnote
    var annotate: () -> Void = {}
    @State private var high: CGFloat = 60
    var body: some View {
        GeometryReader { g in
            let f = g.frame(in: .global), wide = min(320, g.size.width - 32), top = note.at.y - f.minY, below = top < g.size.height * 0.5
            ScrollView {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(note.text).font(Kit.font(17)).lineSpacing(5).foregroundStyle(Kit.ink)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 14)
                        .accessibilityIdentifier(note.seg == nil ? "注释" : "译文纸条")
                    if note.seg != nil {
                        Button(action: annotate) { Text("批一句").font(Kit.font(16)).foregroundStyle(Kit.red).padding(.horizontal, 18).frame(height: 44).contentShape(.rect) }
                            .buttonStyle(Press()).accessibilityIdentifier("批一句").padding(.top, -10)
                    }
                }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { high = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: wide, height: min(high, g.size.height * 0.4))
            .sheet()
            .position(x: min(max(note.at.x - f.minX, wide / 2 + 16), g.size.width - wide / 2 - 16),
                      y: below ? top + 22 + min(high, g.size.height * 0.4) / 2 : top - 22 - min(high, g.size.height * 0.4) / 2)
        }
    }
}

/// 点开来细看：捏着放大，双击放大，往下一拉或者点一下就回去
struct LookView: View {
    let what: Desk.Looking
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack(alignment: .bottom) {
            Rectangle().fill(ImagePaint(image: Image(uiImage: Kit.paper))).ignoresSafeArea()
            Zoom(what: what) { dismiss() }.ignoresSafeArea()
            VStack(spacing: 10) {
                if !what.thing.text.isEmpty, what.thing.kind == .figure { Text(what.thing.text).font(Kit.font(15)).foregroundStyle(Kit.ink.opacity(0.8)).lineLimit(3).padding(.horizontal, 24) }
                Button { dismiss() } label: { Text("回到书里").font(Kit.font(18)).foregroundStyle(Kit.red).padding(.horizontal, 22).frame(height: 48).contentShape(.rect) }
                    .buttonStyle(Press()).sheet().accessibilityIdentifier("回到书里")
            }.padding(.bottom, 12)
        }
        .statusBarHidden()
    }

    struct Zoom: UIViewRepresentable {
        let what: Desk.Looking, close: () -> Void
        func makeUIView(context: Context) -> ZoomView { ZoomView(what, close) }
        func updateUIView(_ v: ZoomView, context: Context) {}
    }
}

final class ZoomView: UIScrollView, UIScrollViewDelegate {
    private let image = UIImageView(), table: Bool, close: () -> Void
    private var laid = CGSize.zero

    init(_ w: Desk.Looking, _ f: @escaping () -> Void) {
        close = f; table = w.thing.kind != .figure || w.thing.file.isEmpty
        super.init(frame: .zero)
        delegate = self; showsVerticalScrollIndicator = false; contentInsetAdjustmentBehavior = .never; alwaysBounceVertical = true
        accessibilityIdentifier = "细看"
        addSubview(image)
        let s = UIScreen.main.bounds.size
        Pictures.image(w.thing, w.folder, Multiverse.face(w.face), UIColor(white: 0.13, alpha: 1), CGSize(width: s.width * 2, height: s.height)) { [weak self] i in self?.image.image = i; self?.laid = .zero; self?.setNeedsLayout() }
        let two = UITapGestureRecognizer(target: self, action: #selector(twice)); two.numberOfTapsRequired = 2; addGestureRecognizer(two)
        let one = UITapGestureRecognizer(target: self, action: #selector(once)); one.require(toFail: two); addGestureRecognizer(one)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let i = image.image, bounds.width > 0 else { return }
        if laid != bounds.size {
            laid = bounds.size
            zoomScale = 1
            // 图先放到整张看得见；表格按原来的字号放，宽的左右滑
            let room = CGSize(width: bounds.width - 24, height: bounds.height - 200), fit = min(room.width / i.size.width, room.height / i.size.height), k = table ? max(1, min(1.25, fit)) : fit
            image.frame = CGRect(origin: .zero, size: CGSize(width: i.size.width * k, height: i.size.height * k))
            contentSize = image.frame.size
            minimumZoomScale = min(1, fit / k); maximumZoomScale = table ? 3 : max(4, 1 / max(0.01, fit))
            contentOffset = CGPoint(x: -edge.left, y: -edge.top)
        }
        contentInset = edge
    }
    private var edge: UIEdgeInsets {
        let x = max(16, (bounds.width - contentSize.width) / 2), y = max(70, (bounds.height - 60 - contentSize.height) / 2)
        return UIEdgeInsets(top: y, left: x, bottom: max(110, y), right: x)
    }
    func viewForZooming(in s: UIScrollView) -> UIView? { image }
    func scrollViewDidZoom(_ s: UIScrollView) { contentInset = edge }
    func scrollViewWillEndDragging(_ s: UIScrollView, withVelocity v: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) { if zoomScale <= 1.01, contentOffset.y < -contentInset.top - 90 { close() } }
    @objc private func once() { if zoomScale <= 1.01 { close() } }
    @objc private func twice(_ g: UITapGestureRecognizer) {
        if zoomScale > 1.2 { setZoomScale(1, animated: true) } else { let p = g.location(in: image), w = bounds.width / 2.6; zoom(to: CGRect(x: p.x - w / 2, y: p.y - w / 2, width: w, height: w), animated: true) }
    }
}
