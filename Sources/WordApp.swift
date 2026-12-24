import SwiftUI

@main
struct WordApp: App {
    init() { Multiverse.registerFonts() }
    var body: some Scene { WindowGroup { RootView() } }
}

struct PaperHost: UIViewRepresentable {
    let desk: Desk
    func makeUIView(context: Context) -> Holder { Holder(desk) }
    func updateUIView(_ v: Holder, context: Context) {}

    final class Holder: UIView {
        let desk: Desk
        init(_ d: Desk) { desk = d; super.init(frame: .zero); addSubview(d.view) }
        required init?(coder: NSCoder) { fatalError() }
        override func layoutSubviews() {
            super.layoutSubviews()
            if desk.view.frame != bounds { desk.view.frame = bounds }
            desk.open()
        }
    }
}

struct RootView: View {
    @State private var desk = Desk()

    var body: some View {
        ZStack {
            PaperHost(desk: desk).ignoresSafeArea().ignoresSafeArea(.keyboard)
            VStack(spacing: 12) {
                Banner(text: desk.note)
                Spacer(minLength: 0)
                // 第一次的提示放在下面，不压住题目
                Banner(text: desk.hint && desk.note == nil && !desk.picking && !desk.writing ? "左右滑是读，点一下就写，上下滑换一篇" : nil).padding(.bottom, 12)
                Dock(desk: desk)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .statusBarHidden()
        .fullScreenCover(isPresented: $desk.making) { WorkshopView { desk.gotMaterial($0) } }
        .onOpenURL { desk.open(file: $0) }
        #if DEBUG
        .overlay(alignment: .topLeading) {
            // 给测试看的：画过多少帧、现在是什么状态、在第几卷、展开了多远
            Text("\(desk.frames)|\(desk.writing ? "w" : "r")|\(desk.universe.face)|\(desk.universe.material)|\(desk.pending?.changes ?? 0)|\(desk.view.here?.index ?? -1)|\(Int((desk.view.off[desk.view.current] ?? 0).rounded()))|\(desk.far ? "far" : "near")|\(desk.universe.shape.id)|\(Int((desk.view.down[desk.view.current] ?? 0).rounded()))|\(Int(desk.view.gpuMost))")
                .font(.system(size: 1)).opacity(0.01).accessibilityIdentifier("probe").allowsHitTesting(false)
        }
        #endif
    }
}

// MARK: 纸做的界面。没有玻璃：印章是按钮，纸条是话

enum Kit {
    static func font(_ size: CGFloat) -> Font { .custom(Face.kai, size: size) }
    static let ink = Color(red: 0.17, green: 0.16, blue: 0.15), red = Color(red: 0.66, green: 0.20, blue: 0.14)
    static let paper: UIImage = Photos.image(Library.folder.appending(path: "paper-new/base.jpg")).map { UIImage(cgImage: $0, scale: 3, orientation: .up) } ?? UIImage()
}

/// 一张裁好的新纸，放在卷子上面
struct Sheet: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content
            .foregroundStyle(Kit.ink)
            .background {
                Rectangle().fill(ImagePaint(image: Image(uiImage: Kit.paper)))
                    .overlay(Color.black.opacity(scheme == .dark ? 0.22 : 0))
                    .overlay(Rectangle().strokeBorder(Kit.ink.opacity(0.10), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.22), radius: 1.5, y: 1)
                    .shadow(color: .black.opacity(0.20), radius: 12, y: 6)
            }
    }
}
extension View { func sheet() -> some View { modifier(Sheet()) } }

/// 盖在纸上的一方印
struct Stamp: View {
    let image: String, name: String, size: CGFloat, caption: Bool
    var id: String?
    let act: () -> Void
    var body: some View {
        Button(action: act) {
            Image(uiImage: UIImage(named: image) ?? UIImage()).resizable().frame(width: size, height: size)
                .frame(width: max(46, size + 4), height: 48).contentShape(.rect)
        }
        .buttonStyle(Press())
        .overlay(alignment: .top) {
            if caption { Text(name).font(Kit.font(12)).foregroundStyle(Kit.red).fixedSize().offset(y: -13).transition(.opacity).accessibilityHidden(true) }
        }
        .accessibilityLabel(name).accessibilityIdentifier(id ?? name)
    }
}

/// 按下去像盖印：先沉一下
struct Press: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.92 : 1).opacity(c.isPressed ? 0.75 : 1).animation(.easeOut(duration: 0.12), value: c.isPressed)
    }
}

/// 上方的一句话：第一次的提示、AI 说的话
struct Banner: View {
    let text: String?
    var body: some View {
        ZStack {
            if let text {
                Text(text).font(Kit.font(16))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .sheet()
                    .accessibilityIdentifier("note")
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .animation(.easeOut(duration: 0.28), value: text)
        .padding(.top, 4)
    }
}

/// 下方：平时是几方印；手上在做事的时候，换成一张纸条
struct Dock: View {
    let desk: Desk

    private enum Phase: Equatable { case idle, writing, far, choice, working, pending, picking }
    private var phase: Phase {
        if desk.working != nil { return .working }
        if desk.picking { return .picking }
        if desk.choice?.done == true { return .choice }
        if desk.pending != nil { return .pending }
        if desk.writing { return .writing }
        return desk.far ? .far : .idle
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            switch phase {
            case .idle, .writing, .far: seals.transition(.opacity)
            case .choice: choice.transition(slide)
            case .working: working.transition(slide)
            case .pending: pending.transition(slide)
            case .picking: UniversePanel(desk: desk).transition(slide)
            }
        }
        .animation(.easeOut(duration: 0.24), value: phase)
        .animation(.easeOut(duration: 0.4), value: desk.hint)
    }
    private var slide: AnyTransition { .opacity.combined(with: .offset(y: 14)) }

    private var seals: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if phase != .far { Stamp(image: "seal-up", name: "升级", size: 40, caption: desk.hint) { desk.chooseHere() } }
            Spacer(minLength: 0)
            if phase == .far {
                HStack(spacing: 0) {
                    named("seal-back", "回到刚才") { desk.goBack() }
                    line
                    named("seal-new", "新的一卷") { desk.newScroll() }
                }
                .fixedSize()
                .sheet()
                Spacer(minLength: 0)
            }
            if phase == .idle {
                Stamp(image: "seal-draft", name: "成稿", size: 32, caption: desk.hint) { desk.share() }
                Stamp(image: "seal-face", name: "换字换纸", size: 32, caption: desk.hint, id: "宇宙") { desk.picking = true }
                Stamp(image: "seal-all", name: "看全部", size: 32, caption: desk.hint) { desk.overview() }
            }
        }
    }

    /// 看全部时纸条上的两方印，旁边写着字
    private func named(_ image: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 8) {
                Image(uiImage: UIImage(named: image) ?? UIImage()).resizable().frame(width: 28, height: 28)
                Text(name).font(Kit.font(18))
            }
            .padding(.horizontal, 16).frame(height: 52).contentShape(.rect)
        }
        .buttonStyle(Press()).accessibilityLabel(name).accessibilityIdentifier(name)
    }

    private var choice: some View {
        let own = desk.choice?.own ?? true
        return HStack(spacing: 0) {
            ForEach(own ? Upgrade.own : Upgrade.book) { u in
                word(u.name, Kit.red) { desk.upgrade(u) }
                line
            }
            word("拷贝", Kit.ink) { desk.copyChoice() }
        }
        .fixedSize(horizontal: false, vertical: true)
        .sheet()
    }

    private var line: some View { Rectangle().fill(Kit.ink.opacity(0.14)).frame(width: 0.5).padding(.vertical, 12) }

    private func word(_ t: String, _ c: Color, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(t).font(Kit.font(20)).foregroundStyle(c).padding(.horizontal, 20).frame(height: 54).contentShape(.rect) }
            .buttonStyle(Press()).accessibilityIdentifier(t)
    }

    private var working: some View {
        HStack(spacing: 6) {
            Text("正在\(desk.working?.name ?? "升级")").font(Kit.font(18)).padding(.leading, 20)
            Button { desk.clearChoice() } label: { Text("停下").font(Kit.font(18)).foregroundStyle(Kit.red).padding(.horizontal, 16).frame(height: 50).contentShape(.rect) }
                .buttonStyle(Press())
        }
        .sheet()
    }

    private var pending: some View {
        VStack(spacing: 0) {
            if let p = desk.pending, !p.isInsert {
                Text(p.changes > 0 ? "改了 \(p.changes) 处，点红字能单独退回" : "都退回去了").font(Kit.font(15)).foregroundStyle(Kit.ink.opacity(0.75))
                    .padding(.top, 12)
            }
            HStack(spacing: 0) {
                word(desk.pending?.isInsert == true ? "不要了" : "回到原文", Kit.ink) { desk.undo() }
                line
                word("留下", Kit.red) { desk.keep() }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .fixedSize()
        .sheet()
    }
}

/// 换字换纸：先挑样子，再挑材质库里的实物，最后是字体
struct UniversePanel: View {
    let desk: Desk

    var body: some View {
        let now = Multiverse.material(desk.universe.material)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                ForEach(Form.allCases) { f in
                    let on = desk.universe.shape == f
                    Button { desk.wear(form: f) } label: {
                        Text(f.name).font(Kit.font(18)).foregroundStyle(on ? Kit.red : Kit.ink).frame(maxWidth: .infinity).frame(height: 40)
                            .overlay(alignment: .bottom) { Rectangle().fill(Kit.red.opacity(on ? 0.8 : 0)).frame(height: 1.5).padding(.horizontal, 14) }
                            .contentShape(.rect)
                    }
                    .buttonStyle(Press()).accessibilityIdentifier("样子-\(f.id)")
                }
            }.padding(.horizontal, 8)
            Text(desk.universe.shape.hint).font(Kit.font(13)).foregroundStyle(Kit.ink.opacity(0.68)).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(desk.materials.filter { !$0.own }) { piece($0, now) }
                    ForEach(desk.materials.filter(\.own)) { m in
                        piece(m, now).contextMenu {
                            Button("分享这份材质") { desk.give(m) }
                            Menu("删掉") { Button("删掉，找不回来", role: .destructive) { desk.drop(m) } }
                        }
                    }
                    Button { desk.making = true } label: {
                        VStack(spacing: 6) {
                            Text("加").font(Kit.font(28)).foregroundStyle(Kit.red).frame(width: 60, height: 84)
                                .overlay(Rectangle().strokeBorder(Kit.red.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                            Text("自己加").font(Kit.font(14))
                        }.contentShape(.rect)
                    }
                    .buttonStyle(Press()).accessibilityLabel("自己加一种").accessibilityIdentifier("材质-加")
                }.padding(.horizontal, 16)
            }
            Text(now.credit).font(Kit.font(12)).foregroundStyle(Kit.ink.opacity(0.68))
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16).accessibilityIdentifier("出处")
            FaceShelf(desk: desk)
            HStack {
                Button { desk.jump() } label: { Text("随便换一套").font(Kit.font(18)).frame(height: 44).padding(.horizontal, 16).contentShape(.rect) }
                    .buttonStyle(Press()).accessibilityIdentifier("穿越")
                Spacer()
                Button { desk.picking = false } label: { Text("就这样").font(Kit.font(18)).foregroundStyle(Kit.red).frame(height: 44).padding(.horizontal, 16).contentShape(.rect) }
                    .buttonStyle(Press()).accessibilityLabel("好了").accessibilityIdentifier("好了")
            }
        }
        .padding(.top, 10).padding(.bottom, 4)
        .sheet()
    }

    private func piece(_ m: Material, _ now: Material) -> some View {
        Button { desk.wear(material: m.id) } label: { swatch(m, on: m.id == now.id) }
            .buttonStyle(Press()).accessibilityLabel(m.name).accessibilityIdentifier(m.own ? "材质-自己-\(m.name)" : "材质-\(m.id)")
    }

    /// 实物照片裁下来的一块，上面用这种材料的字色写一个「永」
    private func swatch(_ m: Material, on: Bool) -> some View {
        VStack(spacing: 6) {
            Rectangle().fill(ImagePaint(image: Image(uiImage: Self.photo(m))))
                .frame(width: 60, height: 84)
                .overlay(Text("永").font(Kit.font(38)).foregroundStyle(Material.color(m.text)))
                .overlay(Rectangle().strokeBorder(on ? Kit.red : Kit.ink.opacity(0.18), lineWidth: on ? 2 : 0.5))
            Text(m.name).font(Kit.font(14)).foregroundStyle(on ? Kit.red : Kit.ink)
        }.contentShape(.rect)
    }

    private static var made: [String: UIImage] = [:]
    private static func photo(_ m: Material) -> UIImage {
        if let i = made[m.id] { return i }
        let i = Photos.image(m.folder.appending(path: "base.jpg"))?.cropping(to: CGRect(x: 500, y: 700, width: 190, height: 260)).map { UIImage(cgImage: $0, scale: 3, orientation: .up) } ?? UIImage()
        made[m.id] = i
        return i
    }
}

/// 挑字体：先选哪一路，再看每一款自己写出来的样子
struct FaceShelf: View {
    let desk: Desk
    @State private var kind: Face.Kind

    init(desk: Desk) {
        self.desk = desk
        _kind = State(initialValue: Multiverse.face(desk.universe.face).kind)
    }

    var body: some View {
        let now = Multiverse.face(desk.universe.face)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                ForEach(Face.Kind.allCases) { k in
                    Button { kind = k } label: {
                        Text(k.rawValue).font(Kit.font(16)).foregroundStyle(k == kind ? Kit.red : Kit.ink).frame(maxWidth: .infinity).frame(height: 36).contentShape(.rect)
                    }
                    .buttonStyle(Press()).accessibilityIdentifier("字路-\(k.rawValue)").accessibilityAddTraits(k == kind ? .isSelected : [])
                }
            }.padding(.horizontal, 8)
            ScrollViewReader { r in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) { ForEach(Multiverse.faces.filter { $0.kind == kind }) { sample($0, on: $0.id == now.id) } }.padding(.horizontal, 12)
                }
                .onAppear { r.scrollTo(now.id, anchor: .center) }
                .onChange(of: desk.universe.face) { kind = Multiverse.face(desk.universe.face).kind; r.scrollTo(desk.universe.face, anchor: .center) }
            }
            Text(note(now)).font(Kit.font(12)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(Kit.ink.opacity(0.68)).padding(.horizontal, 16).accessibilityIdentifier("字体说明")
        }
    }

    /// 正文会不会也跟着变，先说清楚
    private func note(_ f: Face) -> String {
        if f.cursive { return "正文用\(Multiverse.body(f).name)；点进哪一句，那句就变得好认" }
        return f.plain ? "\(f.name)：题目、正文、你写的都用它" : "\(f.name)：题目和你写的用它，正文用\(Multiverse.body(f).name)"
    }

    private func sample(_ f: Face, on: Bool) -> some View {
        Button { desk.wear(face: f.id) } label: {
            VStack(spacing: 2) {
                Text("山水").font(Font(f.font(30))).lineLimit(1).fixedSize().frame(height: 42)
                Text(f.name).font(Kit.font(12)).opacity(0.8)
            }
            .foregroundStyle(on ? Kit.red : Kit.ink)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .overlay(Rectangle().strokeBorder(Kit.red.opacity(on ? 0.7 : 0), lineWidth: 1))
            .contentShape(.rect)
        }
        .buttonStyle(Press()).id(f.id).accessibilityLabel(f.name).accessibilityIdentifier("字体-\(f.id)")
    }
}
