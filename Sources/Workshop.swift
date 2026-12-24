import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension UTType { static let wordMaterial = UTType(exportedAs: "com.alicelikeeat.wordmaterial", conformingTo: .json) }

/// 做材质的台子：拿到一张照片，圈一块，配字，起名
@Observable @MainActor
final class Workshop {
    enum Step { case pick, crop, name }
    private(set) var step = Step.pick
    private(set) var photo: CGImage?
    private(set) var made: Maker.Made?
    private(set) var busy: String?
    var trouble: String?
    var craft = Material.Craft.ink
    var name = ""
    /// 照片从哪里来，写进出处
    private var from = "只在这部手机里"
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored var done: (String) -> Void = { _ in }

    func take(_ d: Data, from f: String = "只在这部手机里") {
        run("正在打开") { try await Task.detached { try Maker.read(d) }.value } then: { self.photo = $0; self.from = f; self.made = nil; self.trouble = nil; self.step = .crop }
    }

    func cut(_ r: CGRect) {
        guard let photo else { return }
        run("正在做") {
            guard let m = await Task.detached(operation: { Maker.make(photo, crop: r) }).value else { throw Parcel.Trouble.picture }
            return m
        } then: { m in
            self.made = m
            self.craft = Maker.light(m.color / 255) < 0.179 ? .gold : .ink
            self.step = .name
        }
    }

    func keep() {
        guard let made else { return }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines), card = Maker.card(id: "", name: String((title.isEmpty ? "我的纸" : title).prefix(8)), craft: craft, color: made.color, source: from)
        run("正在存") { try Library.add(card, base: made.base, height: made.height) } then: { self.done($0) }
    }

    /// 别人给的一份材质：文件、接口都走这里
    func receive(_ d: Data) {
        run("正在打开") {
            let p = try await Task.detached { try Parcel.open(d) }.value
            return try Library.add(p.card, base: p.base, height: p.height)
        } then: { self.done($0) }
    }

    /// 从玩家自己的接口拿一份
    func ask(_ words: String) {
        run("正在等接口") { try await Outside.fetch(words) } then: { got in
            switch got {
            case .picture(let d): self.take(d, from: "接口生成")
            case .material(let d): self.receive(d)
            }
        }
    }

    func back() { job?.cancel(); busy = nil; trouble = nil; step = step == .name && photo != nil ? .crop : .pick }
    func stop() { job?.cancel(); busy = nil }

    private func run<T>(_ what: String, _ work: @escaping () async throws -> T, then: @escaping (T) -> Void) {
        job?.cancel(); busy = what; trouble = nil
        job = Task {
            do {
                let r = try await work()
                guard !Task.isCancelled else { return }
                busy = nil; then(r)
            } catch {
                guard !Task.isCancelled else { return }
                busy = nil; trouble = error.localizedDescription
            }
        }
    }
}

/// 台子铺满一屏，还是纸做的
struct WorkshopView: View {
    let close: (String?) -> Void
    @State private var shop = Workshop()
    init(close: @escaping (String?) -> Void) { self.close = close }
    @State private var item: PhotosPickerItem?
    @State private var camera = false
    @State private var files = false
    @State private var words = ""
    @State private var settings = false
    @State private var crop = CGRect.zero

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button { shop.step == .pick ? close(nil) : shop.back() } label: { Text(shop.step == .pick ? "收起" : "退一步").font(Kit.font(18)).frame(height: 48).padding(.horizontal, 20).contentShape(.rect) }
                    .buttonStyle(Press()).accessibilityIdentifier("退一步")
                Spacer()
                if shop.step == .crop { act("就这一块") { shop.cut(crop) } }
                if shop.step == .name { act("存进材质库") { shop.keep() } }
            }
            Text(shop.busy ?? shop.trouble ?? title).font(Kit.font(shop.step == .pick ? 30 : 20)).foregroundStyle(shop.trouble != nil ? Kit.red : Kit.ink)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 14).accessibilityIdentifier("台子")
            switch shop.step {
            case .pick: pick
            case .crop: if let p = shop.photo { CropView(photo: p, crop: $crop).padding(.horizontal, 24).padding(.bottom, 24) }
            case .name: if let m = shop.made { naming(m) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { Rectangle().fill(ImagePaint(image: Image(uiImage: Kit.paper))).ignoresSafeArea() }
        .foregroundStyle(Kit.ink)
        .disabled(shop.busy != nil && shop.step != .pick)
        .onAppear { shop.done = { close($0) } }
        .onDisappear { shop.stop() }
        .onChange(of: item) { _, i in
            guard let i else { return }
            item = nil
            Task { if let d = try? await i.loadTransferable(type: Data.self) { shop.take(d) } else { shop.trouble = "这张照片打不开" } }
        }
        .fileImporter(isPresented: $files, allowedContentTypes: [.wordMaterial, .json, .image]) { r in
            guard case .success(let u) = r else { return }
            guard let d = Parcel.load(u) else { shop.trouble = "这个文件打不开"; return }
            if UTType(filenameExtension: u.pathExtension)?.conforms(to: .image) == true { shop.take(d) } else { shop.receive(d) }
        }
        .fullScreenCover(isPresented: $camera) { Camera { d in camera = false; if let d { shop.take(d) } }.ignoresSafeArea() }
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("-fakePhoto"), let d = Workshop.fake { shop.take(d) } }
        #endif
    }

    private var title: String { switch shop.step { case .pick: "加一种材质"; case .crop: "拖一拖，捏一捏，框住一块干净的"; case .name: "挑写法，起个名字" } }

    private func act(_ t: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Text(t).font(Kit.font(18)).foregroundStyle(Kit.red).frame(height: 48).padding(.horizontal, 20).contentShape(.rect) }.buttonStyle(Press()).accessibilityIdentifier(t)
    }

    private func row(_ t: String, _ s: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(Kit.font(22))
            Text(s).font(Kit.font(14)).foregroundStyle(Kit.ink.opacity(0.68))
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14)
        .overlay(alignment: .bottom) { Rectangle().fill(Kit.ink.opacity(0.14)).frame(height: 0.5) }
        .contentShape(.rect)
    }

    private var pick: some View {
        ScrollView {
            VStack(spacing: 0) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { camera = true } label: { row("拍一张", "对着一张纸、一块布、一面墙，正着拍，光要匀") }.buttonStyle(Press()).accessibilityIdentifier("拍一张")
                }
                PhotosPicker(selection: $item, matching: .images) { row("从相册选", "照片只在手机里处理") }.buttonStyle(Press()).accessibilityIdentifier("从相册选")
                Button { files = true } label: { row("打开文件", "别人发来的材质文件，或者一张图") }.buttonStyle(Press()).accessibilityIdentifier("打开文件")
                Button { withAnimation(.easeOut(duration: 0.2)) { settings.toggle() } } label: { row("用我的接口", Outside.site.map { "已接好：\($0)" } ?? "接一个能画图、或者能给材质的网址") }
                    .buttonStyle(Press()).accessibilityIdentifier("用我的接口")
                if settings { OutsideForm(shop: shop, words: $words).padding(.top, 14) }
            }
            .padding(.horizontal, 24).padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// 真的铺开来写几个字看看
    private func naming(_ m: Maker.Made) -> some View {
        let card = Maker.card(id: "", name: "", craft: shop.craft, color: m.color, source: "")
        let look = card["look"] as? [String: Any] ?? [:]
        func color(_ k: String) -> Color {
            let v = (look[k] as? [String: Any])?["value"] as? [Int] ?? [0, 0, 0]
            return Color(red: Double(v[0]) / 255, green: Double(v[1]) / 255, blue: Double(v[2]) / 255)
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(decorative: m.base, scale: 1).resizable().scaledToFill().frame(height: 330).frame(maxWidth: .infinity).clipped()
                    .overlay(alignment: .trailing) {
                        HStack(alignment: .top, spacing: 16) {
                            column("自己写的字", 26, color("mine")); column("月色入户，欣然起行。", 22, color("text")); column("夜游", 58, color("text"))
                        }
                        .padding(26).frame(maxHeight: .infinity, alignment: .top)
                    }
                    .overlay(Rectangle().strokeBorder(Kit.ink.opacity(0.18), lineWidth: 0.5))
                HStack(spacing: 0) {
                    ForEach([Material.Craft.ink, .press, .gold, .shell], id: \.rawValue) { c in
                        let on = shop.craft == c
                        Button { shop.craft = c } label: {
                            Text(["水墨", "泥金", "", "螺钿", "新墨"][c.rawValue]).font(Kit.font(19)).foregroundStyle(on ? Kit.red : Kit.ink).frame(maxWidth: .infinity).frame(height: 44)
                                .overlay(alignment: .bottom) { Rectangle().fill(Kit.red.opacity(on ? 0.8 : 0)).frame(height: 1.5).padding(.horizontal, 14) }.contentShape(.rect)
                        }
                        .buttonStyle(Press()).accessibilityIdentifier("写法-\(c.key)")
                    }
                }
                TextField("", text: $shop.name, prompt: Text("给它起个名字，最多八个字").foregroundStyle(Kit.ink.opacity(0.55))).font(Kit.font(20)).accessibilityIdentifier("名字")
                    .padding(.vertical, 10).overlay(alignment: .bottom) { Rectangle().fill(Kit.ink.opacity(0.3)).frame(height: 0.5) }
                Text("颜色是照片的平均色，字色和纤维的高低是估计的，都写在材质文件里。").font(Kit.font(13)).foregroundStyle(Kit.ink.opacity(0.68))
            }
            .padding(.horizontal, 24).padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func column(_ t: String, _ size: CGFloat, _ c: Color) -> some View {
        VStack(spacing: size * 0.06) { ForEach(Array(t.enumerated()), id: \.offset) { Text(String($0.element)).font(Kit.font(size)) } }.foregroundStyle(c)
    }
}

#if DEBUG
extension Workshop {
    /// 测试用的一张「照片」：左边亮右边暗的一块布
    static var fake: Data? {
        let r = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 1200), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
        return r.jpegData(withCompressionQuality: 0.95) { c in
            let g = CGGradient(colorsSpace: nil, colors: [UIColor(red: 0.62, green: 0.72, blue: 0.66, alpha: 1).cgColor, UIColor(red: 0.36, green: 0.45, blue: 0.41, alpha: 1).cgColor] as CFArray, locations: nil)!
            c.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 900, y: 900), options: [.drawsAfterEndLocation])
            for i in stride(from: 0, to: 1200, by: 6) {
                UIColor(white: 0, alpha: CGFloat((i * 7919) % 13) / 90).setFill(); c.fill(CGRect(x: 0, y: i, width: 900, height: 2))
                UIColor(white: 1, alpha: CGFloat((i * 6271) % 11) / 90).setFill(); c.fill(CGRect(x: i, y: 0, width: 2, height: 1200))
            }
        }
    }
}
#endif

/// 照片在框底下拖和捏，框是 3:4
struct CropView: UIViewRepresentable {
    let photo: CGImage
    @Binding var crop: CGRect

    func makeCoordinator() -> Holder { Holder() }
    func makeUIView(context: Context) -> Frame {
        let v = Frame(photo); v.scroll.delegate = context.coordinator
        context.coordinator.view = v
        context.coordinator.moved = { r in crop = r }
        v.ready = { [weak c = context.coordinator] in c?.tell() }
        return v
    }
    func updateUIView(_ v: Frame, context: Context) {}

    final class Holder: NSObject, UIScrollViewDelegate {
        weak var view: Frame?
        var moved: (CGRect) -> Void = { _ in }
        func viewForZooming(in s: UIScrollView) -> UIView? { view?.image }
        func scrollViewDidScroll(_ s: UIScrollView) { tell() }
        func scrollViewDidZoom(_ s: UIScrollView) { tell() }
        func tell() {
            guard let v = view, v.scroll.bounds.width > 0 else { return }
            let r = v.scroll.convert(v.scroll.bounds, to: v.image), all = CGRect(x: 0, y: 0, width: v.photo.width, height: v.photo.height)
            let cut = r.intersection(all)
            DispatchQueue.main.async { self.moved(cut) }
        }
    }

    final class Frame: UIView {
        let photo: CGImage, scroll = UIScrollView(), image: UIImageView
        var ready: () -> Void = {}
        init(_ p: CGImage) {
            photo = p; image = UIImageView(image: UIImage(cgImage: p, scale: 1, orientation: .up))
            super.init(frame: .zero)
            image.frame = CGRect(x: 0, y: 0, width: p.width, height: p.height)
            scroll.contentSize = image.bounds.size; scroll.showsVerticalScrollIndicator = false; scroll.showsHorizontalScrollIndicator = false
            scroll.contentInsetAdjustmentBehavior = .never; scroll.bouncesZoom = true
            scroll.addSubview(image); addSubview(scroll)
            scroll.layer.borderWidth = 0.5; scroll.layer.borderColor = UIColor(white: 0.17, alpha: 0.4).cgColor
            scroll.accessibilityIdentifier = "框"
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layoutSubviews() {
            super.layoutSubviews()
            let w = min(bounds.width, bounds.height * 0.75), f = CGRect(x: (bounds.width - w) / 2, y: 0, width: w, height: w / 0.75).integral
            guard w > 0, scroll.frame != f else { return }
            scroll.frame = f
            let least = max(f.width / CGFloat(photo.width), f.height / CGFloat(photo.height))
            scroll.minimumZoomScale = least; scroll.maximumZoomScale = max(least * 6, 1)
            scroll.zoomScale = least
            scroll.contentOffset = CGPoint(x: (scroll.contentSize.width - f.width) / 2, y: (scroll.contentSize.height - f.height) / 2)
            ready()
        }
    }
}

struct Camera: UIViewControllerRepresentable {
    let done: (Data?) -> Void
    func makeCoordinator() -> Holder { Holder(done) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController(); c.sourceType = .camera; c.delegate = context.coordinator; return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    final class Holder: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (Data?) -> Void
        init(_ d: @escaping (Data?) -> Void) { done = d }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo i: [UIImagePickerController.InfoKey: Any]) {
            done((i[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.95))
        }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { done(nil) }
    }
}

extension Parcel {
    /// 从「文件」、隔空投送或别的 App 递过来的
    static func load(_ u: URL) -> Data? {
        let held = u.startAccessingSecurityScopedResource()
        defer { if held { u.stopAccessingSecurityScopedResource() } }
        guard let n = try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize, n <= limit else { return nil }
        return try? Data(contentsOf: u)
    }

    /// 写成一个文件，交给系统分享
    static func file(_ m: Material) -> URL? {
        let safe = m.name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
        let u = FileManager.default.temporaryDirectory.appending(path: (safe.isEmpty ? "材质" : safe) + ".wordmaterial")
        guard let d = try? pack(m.folder), (try? d.write(to: u)) != nil else { return nil }
        return u
    }
}
