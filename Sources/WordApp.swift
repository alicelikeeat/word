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
                Banner(desk: desk)
                Spacer(minLength: 0)
                Dock(desk: desk)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
        .statusBarHidden()
        #if DEBUG
        .overlay(alignment: .topLeading) {
            // 给测试看的：画过多少帧、现在是什么状态
            Text("\(desk.frames)|\(desk.writing ? "w" : "r")|\(desk.universe.face)|\(desk.universe.material)|\(desk.pending?.changes ?? 0)")
                .font(.system(size: 1)).opacity(0.01).accessibilityIdentifier("probe").allowsHitTesting(false)
        }
        #endif
    }
}

/// 上方的一句话：第一次的提示、AI 说的话、走远了的路标
struct Banner: View {
    let desk: Desk
    private var text: String? {
        if let n = desk.note { return n }
        if desk.hint { return "划一划是读，点一下就写" }
        return nil
    }
    var body: some View {
        VStack(spacing: 8) {
            if let text {
                Text(text).font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .glassEffect(.regular, in: .capsule)
                    .accessibilityIdentifier("note")
                    .transition(.blurReplace)
            }
            if desk.lost, !desk.far {
                Button { desk.goNearest() } label: {
                    Label("回到最近的字", systemImage: "location.north.line").font(.subheadline.weight(.medium))
                        .padding(.horizontal, 18).padding(.vertical, 11).contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .transition(.blurReplace)
            }
        }
        .animation(.smooth(duration: 0.3), value: text)
        .animation(.smooth(duration: 0.3), value: desk.lost)
        .padding(.top, 6)
    }
}

/// 下方的几滴玻璃。随手上在做的事变形。
struct Dock: View {
    let desk: Desk
    @Namespace private var ns

    private enum Phase: Equatable { case idle, choice, working, pending, picking }
    private var phase: Phase {
        if desk.working != nil { return .working }
        if desk.picking { return .picking }
        if desk.choice?.done == true { return .choice }
        if desk.pending != nil { return .pending }
        return .idle
    }

    var body: some View {
        GlassEffectContainer(spacing: 16) {
            switch phase {
            case .idle: idle
            case .choice: choice
            case .working: working
            case .pending: pending
            case .picking: UniversePanel(desk: desk).glassEffectID("main", in: ns)
            }
        }
        .animation(.bouncy(duration: 0.42, extraBounce: 0.08), value: phase)
        .animation(.bouncy(duration: 0.42), value: desk.back.count)
    }

    private var idle: some View {
        HStack(spacing: 10) {
            if !desk.back.isEmpty { round("arrow.uturn.backward", "回到刚才") { desk.goBack() } }
            round("square.stack.3d.up", "看全部") { desk.overview() }
            Button { desk.chooseHere() } label: {
                Label("升级", systemImage: "drop.fill").font(.body.weight(.semibold))
                    .padding(.horizontal, 20).frame(height: 50).contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectID("main", in: ns)
            .accessibilityIdentifier("升级")
            round("sparkles", "宇宙") { desk.picking = true }
            round("square.and.arrow.up", "成稿") { desk.share() }
        }
    }

    private var choice: some View {
        let own = desk.choice?.own ?? true
        return HStack(spacing: 2) {
            ForEach(own ? Upgrade.own : Upgrade.book) { u in
                Button { desk.upgrade(u) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: u.symbol).font(.system(size: 17, weight: .medium)).frame(height: 20)
                        Text(u.name).font(.caption.weight(.medium))
                    }
                    .frame(minWidth: 62, minHeight: 54).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityIdentifier(u.name)
            }
            Button { desk.copyChoice() } label: {
                VStack(spacing: 3) {
                    Image(systemName: "doc.on.doc").font(.system(size: 16)).frame(height: 20)
                    Text("拷贝").font(.caption.weight(.medium))
                }
                .frame(minWidth: 62, minHeight: 54).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("main", in: ns)
    }

    private var working: some View {
        HStack(spacing: 12) {
            Image(systemName: desk.working?.symbol ?? "drop").symbolEffect(.pulse)
            Text("正在\(desk.working?.name ?? "升级")").font(.body.weight(.medium))
            Button { desk.clearChoice() } label: { Image(systemName: "xmark").frame(width: 34, height: 34).contentShape(.circle) }
                .buttonStyle(.plain).accessibilityLabel("停下")
        }
        .padding(.leading, 20).padding(.trailing, 8).frame(height: 50)
        .glassEffect(.regular, in: .capsule)
        .glassEffectID("main", in: ns)
    }

    private var pending: some View {
        VStack(spacing: 10) {
            if let p = desk.pending, !p.isInsert {
                Text(p.changes > 0 ? "改了 \(p.changes) 处，点变了色的字能单独退回" : "都退回去了").font(.footnote.weight(.medium))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
            }
            HStack(spacing: 10) {
                text(desk.pending?.isInsert == true ? "不要了" : "回到原文") { desk.undo() }
                text("留下", strong: true) { desk.keep() }.glassEffectID("main", in: ns)
            }
        }
    }

    private func text(_ t: String, strong: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(t).font(.body.weight(strong ? .semibold : .regular)).padding(.horizontal, 24).frame(height: 50).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(strong ? .regular.tint(.teal.opacity(0.35)).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityIdentifier(t)
    }

    private func round(_ symbol: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(width: 50, height: 50).contentShape(.circle) }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(name).accessibilityIdentifier(name)
    }
}

/// 选宇宙：材质一排，字体一排，或者随机穿越
struct UniversePanel: View {
    let desk: Desk

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Multiverse.materials) { m in
                        Button { desk.wear(material: m.id) } label: { swatch(m) }
                            .buttonStyle(.plain).accessibilityIdentifier("材质-\(m.id)")
                    }
                }.padding(.horizontal, 18)
            }
            ScrollViewReader { r in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Multiverse.faces) { f in
                            Button { desk.wear(face: f.id) } label: {
                                Text(f.name).font(Font(f.font(18)))
                                    .padding(.horizontal, 14).frame(height: 42)
                                    .background(desk.universe.face == f.id ? AnyShapeStyle(.primary.opacity(0.14)) : AnyShapeStyle(.clear), in: .capsule)
                                    .contentShape(.capsule)
                            }
                            .buttonStyle(.plain).id(f.id).accessibilityIdentifier("字体-\(f.id)")
                        }
                    }.padding(.horizontal, 14)
                }
                .onAppear { r.scrollTo(desk.universe.face, anchor: .center) }
            }
            HStack {
                Button { desk.jump() } label: {
                    Label("随便穿越", systemImage: "dice").font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity).frame(height: 46).contentShape(.capsule)
                        .background(.primary.opacity(0.10), in: .capsule)
                }.buttonStyle(.plain).accessibilityIdentifier("穿越")
                Button { desk.picking = false } label: {
                    Image(systemName: "checkmark").font(.body.weight(.semibold)).frame(width: 46, height: 46)
                        .background(.primary.opacity(0.10), in: .circle).contentShape(.circle)
                }.buttonStyle(.plain).accessibilityLabel("好了").accessibilityIdentifier("好了")
            }.padding(.horizontal, 16)
        }
        .padding(.vertical, 16)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
    }

    private func swatch(_ m: Material) -> some View {
        let on = desk.universe.material == m.id
        return VStack(spacing: 5) {
            Text("字").font(Font(Multiverse.face(desk.universe.face).font(28)))
                .foregroundStyle(LinearGradient(colors: [Material.color(m.light), Material.color(m.base)], startPoint: .topLeading, endPoint: .center))
                .frame(width: 56, height: 56)
                .background(LinearGradient(colors: [Material.color(m.paper), Material.color(m.paper2)], startPoint: .top, endPoint: .bottom), in: .circle)
                .overlay(Circle().strokeBorder(.primary.opacity(on ? 0.9 : 0.12), lineWidth: on ? 2.5 : 1))
            Text(m.name).font(.caption.weight(on ? .semibold : .regular))
        }.contentShape(.rect)
    }
}
