import SwiftUI
import Translation
import UniformTypeIdentifiers

@main
struct WordApp: App {
    init() { Multiverse.registerFonts() }
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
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
    @Environment(\.colorScheme) private var scheme
    /// 系统面板正开着，别的页要从它上面出来
    private var under: Bool { desk.look?.glass == true && desk.sheeted }

    var body: some View {
        ZStack {
            if desk.look?.glass == true { PaneStage(desk: desk) } else { PaperHost(desk: desk).ignoresSafeArea().ignoresSafeArea(.keyboard) }
            if let l = desk.look, !l.glass { Gilt(desk: desk, look: l).ignoresSafeArea().ignoresSafeArea(.keyboard)
                // 面板打开时，书页和金边一起暗下去
                Color.black.opacity(desk.shaded ? (l.dark ? 0.46 : 0.12) : 0).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true).animation(Motion.ui(.easeOut(duration: 0.3)), value: desk.shaded)
            }
            VStack(spacing: 12) {
                Banner(text: desk.tug ?? desk.note)
                Spacer(minLength: 0)
                // 第一次的提示放在下面，不压住题目
                Banner(text: desk.hint && desk.note == nil && !desk.picking && !desk.writing ? "左右滑是读，点两下就写，长按批注，上下滑换一篇" : nil).padding(.bottom, 12)
                Dock(desk: desk).environment(\.patched, Multiverse.material(desk.universe.material).dim).environment(\.faint, Multiverse.material(desk.universe.material).faint)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .statusBarHidden().task { desk.greet() }
        // 玻璃主题的深浅交给系统去变；系统自己是深是浅，要从窗口外面看
        .preferredColorScheme(Diag.on("-v2") ? nil : desk.look.flatMap { $0.glass ? ($0.dark ? .dark : .light) : nil })
        .onChange(of: scheme, initial: true) { desk.dusk(desk.view.systemDark ?? (scheme == .dark)) }
        .onChange(of: desk.busy) { desk.refolio() }          // 纸条一开一合纸不一定动，页码自己跟上
        .overlay { if let n = desk.footnote { FootnoteSlip(note: n) { desk.annotateEcho() }.transition(.opacity) } }
        .animation(Motion.ui(.easeOut(duration: 0.18)), value: desk.footnote)
        .fullScreenCover(item: $desk.looking) { LookView(what: $0) }
        .fullScreenCover(item: $desk.air) { AirScreen(air: $0) { desk.closeAir($0) } }
        .fullScreenCover(item: $desk.blank) { BlankScreen(blank: $0, faces: desk.faces) { desk.closeBlank($0) } }
        .fullScreenCover(isPresented: Binding(get: { desk.making && !under }, set: { desk.making = $0 })) { WorkshopView { desk.gotMaterial($0) } }
        .fullScreenCover(isPresented: Binding(get: { desk.rubbing && !under }, set: { desk.rubbing = $0 })) { RubberView(into: desk.rubInto) { desk.gotRubbing($0) } }
        .onOpenURL { desk.open(file: $0) }
        .translationTask(desk.asking) { await desk.translate($0) }
        .translationPresentation(isPresented: $desk.translating, text: desk.foreign)
        #if DEBUG
        .overlay(alignment: .topLeading) {
            // 给测试看的：画过多少帧、现在是什么状态、在第几卷、展开了多远
            TimelineView(.periodic(from: .now, by: 1.5)) { _ in
            Text("\(desk.frames)|\(desk.writing ? "w" : "r")|\(desk.universe.face)|\(desk.universe.material)|\(desk.pending?.changes ?? 0)|\(desk.view.here?.index ?? -1)|\(Int((desk.view.off[desk.view.current] ?? 0).rounded()))|\(desk.far ? "far" : "near")|\(desk.universe.shape.id)|\(Int((desk.view.down[desk.view.current] ?? 0).rounded()))|\(Int(desk.view.gpuMost))|\(desk.book == nil ? -1 : desk.page)|\(desk.view.plateCount)|\(Int((desk.zoom * 100).rounded()))|\(desk.sheets)|\(desk.moving)|\(Int(desk.view.gpuAll))|\(desk.moveCost)|\(desk.view.crowd)|\(Reach.list)|\(desk.picking)\(desk.pane == nil)\(desk.sheeted)\(desk.tucked)\(desk.view.frame)\(desk.view.window == nil)|\(Diag.hit(desk.view))")
                .font(.system(size: 1)).opacity(0.01).accessibilityIdentifier("probe").allowsHitTesting(false)
            }
        }
        #endif
    }
}

// MARK: 纸做的界面。没有玻璃：印章是按钮，纸条是话

enum Kit {
    /// 玻璃主题里，按钮和面板上的字用系统的
    static func font(_ size: CGFloat) -> Font { look?.glass == true ? .system(size: size - 1.5) : .custom(Face.kai, size: size) }
    /// 穿着哪一身主题；纸就是空的
    static var look: Theme.Look? { get { Wardrobe.shared.look } set { Wardrobe.shared.look = newValue } }
    private static var tones: Theme.Look.Tones? { look?.tones }
    static func hex(_ h: Int) -> Color { Color(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) }
    static let sumi = Color(red: 0.17, green: 0.16, blue: 0.15), cinnabar = Color(red: 0.66, green: 0.20, blue: 0.14)
    /// 字、要紧的字、细线和框。纸上是墨和朱砂；黄金里控件都用墨色或象牙色，只有细线是金的
    static var ink: Color { look?.glass == true ? .primary : tones.map { hex($0.ink) } ?? sumi }
    static var red: Color { look?.glass == true ? .primary : tones.map { hex($0.mine) } ?? cinnabar }
    /// 纸上的记号：光标、把手、批注底下那一道。黄金里是金的
    static func sign(_ was: UIColor) -> UIColor { tones.map { UIColor(hex($0.mark)) } ?? was }
    static var line: Color { look?.glass == true ? .primary : tones.map { hex($0.mark) } ?? cinnabar }
    static let paper: UIImage = Photos.image(Library.folder.appending(path: "paper-new/base.jpg")).map { UIImage(cgImage: $0, scale: 3, orientation: .up) } ?? UIImage()
}

/// 眼前这一身。放在一处，界面上哪里用到颜色，换主题时哪里就跟着换
@Observable final class Wardrobe { static let shared = Wardrobe(); var look: Theme.Look? }

/// 一张裁好的新纸，放在卷子上面。黄金里是一块素净的面板：漆只有上沿一线金，素没有边
struct Sheet: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.sheeted) private var sheeted
    @ViewBuilder func body(content: Content) -> some View {
        if sheeted { content.foregroundStyle(Kit.ink) }
        else if Kit.look?.glass == true { content.padding(.horizontal, 5).padding(.vertical, 2).foregroundStyle(Kit.ink).glassEffect(.regular, in: .rect(cornerRadius: 26, style: .continuous)) }
        else { drawn(content) }
    }
    private func drawn(_ content: Content) -> some View {
        content
            // 黄金的面板角很圆，里面的字往里让一点
            .padding(.horizontal, Kit.look == nil ? 0 : 7).padding(.vertical, Kit.look == nil ? 0 : 3)
            .foregroundStyle(Kit.ink)
            .background {
                if let l = Kit.look { Panel(look: l) } else { Rectangle().fill(ImagePaint(image: Image(uiImage: Kit.paper)))
                    .overlay(Color.black.opacity(scheme == .dark ? 0.22 : 0))
                    .overlay(Rectangle().strokeBorder(Kit.ink.opacity(0.10), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.22), radius: 1.5, y: 1)
                    .shadow(color: .black.opacity(0.20), radius: 12, y: 6) }
            }
    }
}
extension View { func sheet() -> some View { modifier(Sheet()) } }

/// 底子太花太深、朱砂看不清的，印先盖在一小片白纸上，再贴上去
extension EnvironmentValues { @Entry var patched = false; @Entry var hushed = false; @Entry var faint: Color? = nil }
extension View {
    /// 沉浸时角上的印：淡一点，但要找得到，「沉」是出来的路。红印在这种底上看不清的，不垫白纸，深底换浅色的印，花的、暗的浅底换墨色的
    func hush() -> some View { modifier(Hush()) }
}

struct Hush: ViewModifier {
    func body(content: Content) -> some View { content.environment(\.hushed, true).opacity(0.72) }
}

/// 盖在纸上的一方印
struct Stamp: View {
    let image: String, name: String, size: CGFloat, caption: Bool
    @Environment(\.patched) private var patched
    @Environment(\.hushed) private var hushed
    @Environment(\.faint) private var faint
    var id: String?
    let act: () -> Void
    var body: some View {
        Button { Reach.pressed(); act() } label: {
            Group {
                if let l = Kit.look { Mark(image: hushed && image == "seal-calm" ? "seal-out" : image, look: l) }
                else { Image(uiImage: UIImage(named: image) ?? UIImage()).renderingMode(hushed && faint != nil ? .template : .original).resizable().foregroundStyle(faint ?? Kit.red).frame(width: size, height: size) }
            }
                .background { if patched, !hushed, Kit.look == nil { Rectangle().fill(ImagePaint(image: Image(uiImage: Kit.paper))).padding(-3).shadow(color: .black.opacity(0.35), radius: 1, y: 0.5) } }
                .frame(width: max(46, size + 4), height: 48).contentShape(.rect)
        }
        .buttonStyle(Press())
        .overlay(alignment: .top) {
            if caption { Text(name).font(Kit.font(12)).foregroundStyle(Kit.look.map { Kit.hex($0.tones.dim) } ?? (patched ? Color(white: 0.96) : Kit.red)).shadow(color: .black.opacity(patched && Kit.look == nil ? 0.9 : 0), radius: 1.5).fixedSize().offset(y: patched ? -15 : -13).transition(.opacity).accessibilityHidden(true) }
        }
        .accessibilityLabel(name).accessibilityIdentifier(id ?? name)
        .modifier(Reachable(id: id ?? name, act: act))
    }
}

/// 印章和纸条上的字各在屏幕哪里、按下去做什么。
/// 键盘刚起落过，SwiftUI 有时认不出手指正按在印上，这一下就漏到底下的纸上去了：
/// 纸先来这里问一声，是按在印上的就不当自己的，印没接住的替它按
@MainActor enum Reach {
    /// 一方印占着的一块地方。跟着那方印走，不按名字记：按钮上的字会变（看回繁体、真的取下、退回原样），
    /// 按名字记的话，收走时丢掉的是新名字，旧名字那块连同它的动作就一直留在屏幕上，盖住后来的印
    final class Spot {
        var id = "", frame: CGRect?, act: () -> Void = {}
        fileprivate(set) var on = false
    }
    private struct Held { weak var spot: Spot? }
    /// 先来的在前，后来的在后
    private static var spots: [Held] = []
    private static var last = Date.distantPast
    static func show(_ s: Spot) { hide(s); s.on = true; spots.append(Held(spot: s)) }
    static func hide(_ s: Spot) { s.on = false; spots.removeAll { $0.spot == nil || $0.spot === s } }
    static func pressed() { last = Date() }
    static var list: String { spots.compactMap { $0.spot.map { "\($0.id)@\(Int($0.frame?.minX ?? -1)),\(Int($0.frame?.minY ?? -1)),\(Int($0.frame?.width ?? -1)),\(Int($0.frame?.height ?? -1))" } }.joined(separator: ";") }
    /// 两块叠着时（一张正在收走、一张刚出来），算后来的那张
    static func under(_ p: CGPoint) -> Spot? { spots.last { $0.spot?.frame?.contains(p) == true }?.spot }
    /// 漏到纸上的一下：等一眨眼，印自己没动静才替它按
    static func leaked(_ s: Spot) {
        let at = Date()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.12))
            guard last < at.addingTimeInterval(-0.4), s.on else { return }
            print("印章没接住，替它按", s.id)
            pressed(); s.act()
        }
    }
}

struct Reachable: ViewModifier {
    let id: String, act: () -> Void
    @State private var spot = Reach.Spot()
    /// 系统面板里的位置不是从屏幕左上角量的，不能拿去和纸上的一下比；那里也漏不下来
    @Environment(\.sheeted) private var sheeted
    func body(content: Content) -> some View {
        // 字和动作变了就跟着变，位置还是同一块。收走以后晚到的位置不要紧，收走的已经不在册上了
        spot.id = id; spot.act = act
        return content.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spot.frame = $0 }
            .onAppear { if !sheeted { Reach.show(spot) } }
            .onDisappear { Reach.hide(spot) }
    }
}

/// 按下去像盖印：先沉一下
struct Press: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed && Motion.shared.on(.ui) ? 0.92 : 1).opacity(c.isPressed ? 0.75 : 1).animation(Motion.ui(.easeOut(duration: 0.12)), value: c.isPressed)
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
        .animation(Motion.ui(.easeOut(duration: 0.28)), value: text)
        .padding(.top, 4)
        .allowsHitTesting(false)          // 只是一句话，不挡手：底下就是题目，点两下的第二下得落到纸上
    }
}

/// 下方：平时是几方印；手上在做事的时候，换成一张纸条
struct Dock: View {
    let desk: Desk

    private enum Phase: Equatable { case idle, writing, far, choice, working, pending, picking, arriving, contents, tidied, noting, aloud, taking, folding }
    private var phase: Phase {
        if desk.arrival != nil { return .arriving }
        if desk.folding != nil { return .folding }
        if desk.contents { return .contents }
        if desk.taking { return .taking }
        if desk.tidied != nil { return .tidied }
        if desk.working != nil { return .working }
        if desk.picking { return .picking }
        if desk.noting != nil { return .noting }
        if desk.choice?.done == true { return .choice }
        if desk.pending != nil { return .pending }
        if desk.aloud.on { return .aloud }
        if desk.writing { return .writing }
        return desk.far ? .far : .idle
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            switch phase {
            case .idle, .writing, .far: if !glass { seals.transition(.opacity) }
            case .choice: choice.transition(slide)
            case .working: working.transition(slide)
            case .pending: pending.transition(slide)
            case .picking: if !glass { UniversePanel(desk: desk).transition(slide) }
            case .arriving: if !glass { ArrivalPanel(desk: desk).transition(slide) }
            case .contents: if !glass { ContentsPanel(desk: desk).transition(slide) }
            case .tidied: tidied.transition(slide)
            case .noting: NotePanel(desk: desk).transition(slide)
            case .aloud: AloudBar(desk: desk).transition(slide)
            case .taking: if !glass { TakePanel(desk: desk).transition(slide) }
            case .folding: Color.clear.frame(height: 1)
            }
        }
        .animation(Motion.ui(.easeOut(duration: 0.24)), value: phase)
        .animation(Motion.ui(.easeOut(duration: 0.4)), value: desk.hint)
        .animation(Motion.ui(.easeOut(duration: 0.5)), value: desk.calm)
    }
    /// 玻璃主题里，按钮和大的面板是系统的，见 PaneStage
    private var glass: Bool { desk.look?.glass == true }
    private var slide: AnyTransition { .opacity.combined(with: .offset(y: 14)) }

    private var seals: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if desk.away != nil, phase != .far { Spacer(minLength: 0); HStack(spacing: 0) { named("seal-back", "回文章") { desk.backToEssay() } }.fixedSize().sheet() } else { stamps }
        }
    }
    @ViewBuilder private var stamps: some View {
            if phase != .far, !desk.calm || phase == .writing { Stamp(image: "seal-up", name: "升级", size: 40, caption: desk.hint) { desk.chooseHere() } }
            Spacer(minLength: 0)
            if phase == .far {
                HStack(spacing: 0) {
                    named("seal-back", "回到刚才") { desk.goBack() }
                    line
                    named("seal-new", "新的一卷") { desk.newScroll() }
                    line
                    Menu {
                        Button("从文件里挑", systemImage: "folder") { desk.pickBook() }
                        Button("剪贴板里的文字或网址", systemImage: "doc.on.clipboard") { desk.bringPasted() }
                        if !desk.nearby.isEmpty {
                            Section("Word 文件夹里的") { ForEach(desk.nearby.prefix(12), id: \.self) { u in Button(u.lastPathComponent, systemImage: "book") { desk.bring(u) } } }
                        }
                    } label: { tag("seal-book", "放一本书") }
                        .accessibilityLabel("放一本书").accessibilityIdentifier("放一本书")
                }
                .fixedSize()
                .sheet()
                Spacer(minLength: 0)
            }
            if phase == .writing, desk.essay { Stamp(image: "seal-pi", name: "批注", size: 32, caption: false, id: "再取一条") { desk.openTaking() } }
            // 沉浸时别的印都收走，只在角上留淡淡一方，点它出来
            if phase == .idle, desk.calm, desk.turnable { Stamp(image: desk.across ? "seal-down" : "seal-across", name: desk.across ? "竖排" : "横排", size: 32, caption: false) { desk.flip() }.hush() }
            if phase == .idle, desk.calm { Stamp(image: "seal-blank", name: "空白", size: 32, caption: false, id: "空白模式") { desk.openBlank() }.hush() }
            if phase == .idle, desk.calm { Stamp(image: "seal-air", name: "空灵", size: 32, caption: false, id: "空灵模式") { desk.openAir() }.hush() }
            if phase == .idle, desk.calm { Stamp(image: "seal-calm", name: "离开沉浸阅读", size: 32, caption: false) { desk.immerse(false) }.hush() }
            if phase == .idle, !desk.calm {
                Stamp(image: "seal-calm", name: "沉浸", size: 32, caption: desk.hint, id: "沉浸阅读") { desk.immerse(true) }
                if desk.essay { Stamp(image: "seal-pi", name: "批注", size: 32, caption: desk.hint, id: "再取一条") { desk.openTaking() } }
                if desk.book != nil { Stamp(image: "seal-toc", name: "目录", size: 32, caption: desk.hint) { desk.contents = true } }
                Stamp(image: "seal-tidy", name: "排版", size: 32, caption: desk.hint, id: "一键排版") { desk.tidy() }
                Stamp(image: "seal-draft", name: "成稿", size: 32, caption: desk.hint) { desk.share() }
                Stamp(image: "seal-face", name: "换字换纸", size: 32, caption: desk.hint, id: "宇宙") { desk.picking = true }
                Stamp(image: "seal-all", name: "看全部", size: 32, caption: desk.hint) { desk.overview() }
            }
    }

    /// 看全部时纸条上的两方印，旁边写着字
    private func named(_ image: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button { Reach.pressed(); act() } label: { tag(image, name) }
        .buttonStyle(Press()).accessibilityLabel(name).accessibilityIdentifier(name).modifier(Reachable(id: name, act: act))
    }

    private func tag(_ image: String, _ name: String) -> some View {
        HStack(spacing: 6) {
            if let l = Kit.look { Mark(image: image, look: l).frame(width: 26, height: 26) } else { Image(uiImage: UIImage(named: image) ?? UIImage()).resizable().frame(width: 26, height: 26) }
            Text(name).font(Kit.font(16)).foregroundStyle(Kit.ink).fixedSize()
        }
        .padding(.horizontal, 10).frame(height: 52).contentShape(.rect)
    }

    /// 排版完：说清楚动了什么，不满意就撤回
    private var tidied: some View {
        VStack(spacing: 0) {
            Text(desk.tidied?.count.words ?? "").font(Kit.font(15)).foregroundStyle(Kit.ink.opacity(0.75)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 12).padding(.horizontal, 16).accessibilityIdentifier("排版说明")
            HStack(spacing: 0) {
                word("撤回", Kit.ink) { desk.untidy() }
                line
                word("就这样", Kit.red) { desk.settleTidy() }
            }.fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 6).sheet()
    }

    private var choice: some View {
        let own = desk.choice?.own ?? true, echo = desk.choiceEcho != nil, tuck = desk.choiceTuck, look = desk.choiceWord != nil, two = echo || tuck != nil || look
        // 能做的事多了就分两排：上面请 AI 改，下面别的
        let ai = ForEach(own ? Upgrade.own : Upgrade.book) { u in
            word(u.name, Kit.red, 12) { desk.upgrade(u) }.frame(maxWidth: two ? CGFloat.infinity : nil)
            if !two || u.id != (own ? Upgrade.own : Upgrade.book).last?.id { line }
        }
        let rest = Group {
            if echo { word("译文", Kit.ink, 12) { desk.showEcho() }; line }
            if let tuck { word(tuck ? "摊开" : "夹注", Kit.ink, 12) { desk.tuckChoice() }; line }
            if look { word("查字", Kit.ink, 12) { desk.lookUp() }; line }
            word("朗读", Kit.ink, 12) { desk.readChoice() }; line
            word("拷贝", Kit.ink, 12) { desk.copyChoice() }
        }
        return Group {
            if two {
                VStack(spacing: 0) {
                    HStack(spacing: 0) { ai }.fixedSize(horizontal: false, vertical: true)
                    Rectangle().fill(Kit.ink.opacity(0.14)).frame(height: 0.5).padding(.horizontal, 12)
                    HStack(spacing: 0) { rest }.fixedSize(horizontal: false, vertical: true)
                }.fixedSize()
            } else { HStack(spacing: 0) { ai; rest }.fixedSize() }
        }
        .sheet()
    }

    private var line: some View { Rectangle().fill(Kit.ink.opacity(0.14)).frame(width: 0.5).padding(.vertical, 12) }

    private func word(_ t: String, _ c: Color, _ pad: CGFloat = 20, _ act: @escaping () -> Void) -> some View {
        Button { Reach.pressed(); act() } label: { Text(t).font(Kit.font(20)).lineLimit(1).fixedSize().fontWeight(Kit.weight(t)).foregroundStyle(Kit.on(t, c)).padding(.horizontal, pad).frame(height: 54).background(Pill(word: t)).contentShape(.rect) }
            .buttonStyle(Press()).accessibilityIdentifier(t).modifier(Reachable(id: t, act: act))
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

/// 批注的纸条：上面是说的哪一句，下面写。点纸面、一划就收起来，写了的留着
struct NotePanel: View {
    let desk: Desk
    @State private var text = ""
    @FocusState private var on: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(desk.noting?.quote ?? "").font(Kit.font(15)).foregroundStyle(Kit.ink.opacity(0.6)).lineLimit(1).truncationMode(.tail)
                .padding(.horizontal, 18).padding(.top, 12).accessibilityIdentifier("批的哪一句")
            TextField("批一句", text: $text, prompt: Text("批一句").foregroundStyle(Kit.ink.opacity(0.35)), axis: .vertical).font(Kit.font(19)).foregroundStyle(Kit.red).tint(Kit.line).lineLimit(1...4).lineSpacing(4)
                .focused($on).padding(.horizontal, 18).padding(.vertical, 8).frame(minHeight: 44).accessibilityIdentifier("批注")
            HStack(spacing: 0) {
                if desk.noting?.old == true { word("删掉", Kit.ink) { desk.endNoting(drop: true) } }
                Spacer(minLength: 0)
                if !Tidy.trim(text).isEmpty { WeaveButtons(desk: desk, count: 1, size: 18) { desk.weaveNote(fresh: $0) } }
                word("好了", Kit.ink) { desk.endNoting() }
            }
        }
        .contentShape(.rect).onTapGesture { on = true }
        .sheet()
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { desk.noteHigh = $0 }
        .onAppear { text = desk.noting?.text ?? ""; if desk.noting?.old == false { on = true } }
        .onChange(of: text) { desk.noted(text) }
    }
    private func word(_ t: String, _ c: Color, _ act: @escaping () -> Void) -> some View {
        Button { Reach.pressed(); act() } label: { Text(t).font(Kit.font(18)).fontWeight(Kit.weight(t)).foregroundStyle(Kit.on(t, c)).padding(.horizontal, 18).frame(height: 44).background(Pill(word: t)).contentShape(.rect) }
            .buttonStyle(Press()).accessibilityIdentifier(t).modifier(Reachable(id: "批注-" + t, act: act))
    }
}

/// 换字换纸：先挑样子，再挑材质库里的实物，最后是字体
struct UniversePanel: View {
    let desk: Desk
    /// 正在三角形上取字：别的先收起来，好看见纸上的字
    @State private var tri = false
    /// 出处摊开看全文
    @State private var whole = false

    /// 从碑帖里来的字体，字取自哪里
    private static let sources = [
        "lanting": "兰亭集行：照唐人摹《兰亭序》写成。墨迹另取自台北國立故宮博物院藏唐陸柬之《文賦》、宋拓《聖教序》，CC BY 4.0 @ www.npm.gov.tw，切过字、变过形、重新拼过。字的骨架改自文鼎楷体，Arphic Public License",
        "sanjia": """
        三家体（三家体 Sanjia 0.1）：王羲之、颜真卿、赵孟頫三家合成的可变字体。字的骨架改自 Make Me a Hanzi（源自文鼎 PL 简中楷、PL 楷体），Arphic Public License，© 1999 Arphic Technology，2026 年改过；字体文件和 App 的源码一起公开。
        赵：《行書右軍四事》，大都会艺术博物馆 1989.363.30，CC0；《洛神賦》《膽巴碑》，公有领域。
        颜：宋拓《多寶塔碑》，公有领域。王：唐人摹《蘭亭序》神龙本，公有领域。
        另有唐陸柬之文賦 卷、宋拓聖教序 冊、元趙孟頫書赤壁二賦 冊。國立故宮博物院，台北，CC BY 4.0 @ www.npm.gov.tw（有改动：切字、变形、重组）。
        CC BY 4.0：https://creativecommons.org/licenses/by/4.0/
        """,
        "zhiyong": """
        智永集草，字形来自这些旧书、旧帖：
        1.《草書智永千字文》，1937 年，日本国立国会图书馆数字馆藏 1101971，公有领域，转载自国立国会图书馆。
        2. 清 石梁《草字彙》六册，日本国立国会图书馆数字馆藏 852857 至 852862，公有领域，转载自国立国会图书馆。照它描的字里有历代多位书家的草书，不都是智永。
        3. 墨拓智永書真草千文 冊。國立故宮博物院，台北，CC BY 4.0 @ www.npm.gov.tw（有改动：切字、描边）。只用来补「弔、本、察、讌」四个残损字。
        CC BY 4.0：https://creativecommons.org/licenses/by/4.0/
        """]

    var body: some View { if tri, desk.universe.face == "sanjia" { TrianglePanel(desk: desk) { tri = false } } else { all } }
    private var all: some View {
        let now = Multiverse.material(desk.universe.material)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                ForEach(Form.allCases) { f in
                    let on = desk.universe.shape == f
                    Button { desk.wear(form: f) } label: {
                        Text(f.name).font(Kit.font(18)).foregroundStyle(on ? Kit.red : Kit.ink).frame(maxWidth: .infinity).frame(height: 40)
                            .overlay(alignment: .bottom) { Rectangle().fill(Kit.line.opacity(on ? 0.8 : 0)).frame(height: 1.5).padding(.horizontal, 14) }
                            .contentShape(.rect)
                    }
                    .buttonStyle(Press()).accessibilityIdentifier("样子-\(f.id)")
                }
            }.padding(.horizontal, 8)
            // 矮的手机放不下整张，中间这一截就能上下滑；「就这样」总在底下
            ViewThatFits(in: .vertical) { middle(now); ScrollView(.vertical) { middle(now) } }
            foot
        }
        .padding(.top, 10).padding(.bottom, 4)
        .sheet()
    }
    private func middle(_ now: Material) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ThemeRow(desk: desk)
            Text(desk.universe.shape.hint).font(Kit.font(13)).foregroundStyle(Kit.ink.opacity(0.68)).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(desk.materials.filter { !$0.own && (!$0.themed || $0.id == now.id) }) { piece($0, now) }
                    ForEach(desk.materials.filter(\.own)) { m in
                        piece(m, now).contextMenu {
                            Button("分享这份材质") { desk.give(m) }
                            Menu("删掉") { Button("删掉，找不回来", role: .destructive) { desk.drop(m) } }
                        }
                    }
                    Button { desk.making = true } label: {
                        VStack(spacing: 6) {
                            Text("加").font(Kit.font(28)).foregroundStyle(Kit.red).frame(width: 60, height: 84)
                                .overlay(Rectangle().strokeBorder(Kit.line.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                            Text("自己加").font(Kit.font(14))
                        }.contentShape(.rect)
                    }
                    .buttonStyle(Press()).accessibilityLabel("自己加一种").accessibilityIdentifier("材质-加")
                }.padding(.horizontal, 16)
            }
            ScrollViewReader { r in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        skin(nil, now)
                        ForEach(Skin.all) { skin($0, now) }
                    }.padding(.horizontal, 16)
                }
                .onAppear { if let s = desk.universe.skin { r.scrollTo(s, anchor: .center) } }
                .onChange(of: desk.universe.skin) { _, s in withAnimation(Motion.ui(.default)) { r.scrollTo(s ?? "plain", anchor: .center) } }
            }
            Text(Skin.find(desk.universe.skin).map { "字：\($0.hint)" } ?? "字：照底子原来的写法").font(Kit.font(12)).foregroundStyle(Kit.ink.opacity(0.68)).padding(.horizontal, 16).accessibilityIdentifier("字的材质说明")
            Text(now.credit).font(Kit.font(12)).foregroundStyle(Kit.ink.opacity(0.68))
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16).accessibilityIdentifier("出处")
            FaceShelf(desk: desk) { tri = true }
            if desk.universe.face == "sanjia" { SpotRow(at: desk.universe.at) { tri = true } }
            if let from = Self.sources[desk.universe.face] {
                // 出处长的先收成两行，要看全文再摊开
                HStack(alignment: .lastTextBaseline, spacing: 10) {
                    Text(verbatim: from).font(Kit.font(12)).foregroundStyle(Kit.ink.opacity(0.68)).lineLimit(whole ? nil : 2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).accessibilityLabel(from).accessibilityIdentifier("字体出处")
                    Button { whole.toggle() } label: { Text(whole ? "收起" : "全文").font(Kit.font(13)).foregroundStyle(Kit.red).fixedSize().contentShape(.rect.inset(by: -12)) }.buttonStyle(Press()).accessibilityIdentifier("出处全文")
                }.padding(.horizontal, 16)
            }
            SizeRule(desk: desk)
            MotionRow()
        }
    }
    private var foot: some View {
            HStack(spacing: 0) {
                if Universe.antique.contains(desk.universe.face) {
                    let on = desk.universe.plain != true
                    Button { desk.wear(plain: on) } label: {
                        HStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: 2).fill(on ? Kit.red : .clear).frame(width: 13, height: 13).overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(on ? Kit.line : Kit.ink.opacity(0.5), lineWidth: 1))
                            Text("看成繁体").font(Kit.font(18)).lineLimit(1).fixedSize()
                        }.frame(height: 44).padding(.leading, 16).padding(.trailing, 6).contentShape(.rect)
                    }.buttonStyle(Press()).accessibilityValue(on ? "开" : "关").accessibilityIdentifier("看成繁体")
                }
                Button { desk.jump() } label: { Text("随便换一套").font(Kit.font(18)).lineLimit(1).frame(height: 44).padding(.horizontal, 16).contentShape(.rect) }
                    .buttonStyle(Press()).accessibilityIdentifier("穿越")
                Spacer()
                Button { desk.picking = false } label: { Text("就这样").font(Kit.font(18)).fontWeight(Kit.weight("就这样")).foregroundStyle(Kit.on("就这样", Kit.red)).frame(height: 44).padding(.horizontal, 16).background(Pill(word: "就这样")).contentShape(.rect) }
                    .buttonStyle(Press()).accessibilityLabel("好了").accessibilityIdentifier("好了")
            }
    }

    private func piece(_ m: Material, _ now: Material) -> some View {
        Button { desk.wear(material: m.id) } label: { swatch(m, on: m.id == now.id) }
            .buttonStyle(Press()).accessibilityLabel(m.name).accessibilityIdentifier(m.own ? "材质-自己-\(m.name)" : "材质-\(m.id)")
    }

    /// 字的材质：同一个「永」，照那门手艺做出来的样子
    private func skin(_ s: Skin?, _ now: Material) -> some View {
        let on = desk.universe.skin == s?.id
        return Button { desk.wear(skin: s?.id) } label: {
            VStack(spacing: 5) {
                Group {
                    if let s, let i = Self.sample(s) { Image(uiImage: i).resizable() } else { Rectangle().fill(ImagePaint(image: Image(uiImage: Self.photo(now)))).overlay(Text("永").font(Kit.font(30)).foregroundStyle(Material.color(now.text))) }
                }
                .frame(width: 52, height: 52).overlay(Rectangle().strokeBorder(on ? Kit.line : Kit.ink.opacity(0.18), lineWidth: on ? 2 : 0.5))
                Text(s?.name ?? "原样").font(Kit.font(13)).foregroundStyle(on ? Kit.red : Kit.ink)
            }.contentShape(.rect)
        }
        .buttonStyle(Press()).id(s?.id ?? "plain").accessibilityLabel(s?.name ?? "原样").accessibilityIdentifier("字材-\(s?.id ?? "plain")").accessibilityAddTraits(on ? .isSelected : [])
    }
    private static func sample(_ s: Skin) -> UIImage? {
        if let i = made["skin-" + s.id] { return i }
        let i = UIImage(contentsOfFile: Library.folder.appending(path: "skins/\(s.id).jpg").path)
        made["skin-" + s.id] = i
        return i
    }

    /// 实物照片裁下来的一块，上面用这种材料的字色写一个「永」
    private func swatch(_ m: Material, on: Bool) -> some View {
        VStack(spacing: 6) {
            Rectangle().fill(ImagePaint(image: Image(uiImage: Self.photo(m))))
                .frame(width: 60, height: 84)
                .overlay(Text("永").font(Kit.font(38)).foregroundStyle(Material.color(m.text)))
                .overlay(Rectangle().strokeBorder(on ? Kit.line : Kit.ink.opacity(0.18), lineWidth: on ? 2 : 0.5))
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

/// 字号：一道墨线，一方小印，从小「字」拖到大「字」。一边拖一边重新排
struct SizeRule: View {
    let desk: Desk
    @State private var on = false

    var body: some View {
        let r = Layout.zooms, z = desk.zoom
        HStack(spacing: 14) {
            Text("字").font(Kit.font(15))
            GeometryReader { g in
                let w = max(1, g.size.width), x = (z - r.lowerBound) / (r.upperBound - r.lowerBound) * w, one = (1 - r.lowerBound) / (r.upperBound - r.lowerBound) * w
                ZStack(alignment: .leading) {
                    Rectangle().fill(Kit.ink.opacity(0.35)).frame(height: 1)
                    Rectangle().fill(Kit.ink.opacity(0.35)).frame(width: 1, height: 9).offset(x: one)          // 原来的大小
                    RoundedRectangle(cornerRadius: 2.5).fill(Kit.red).frame(width: 18, height: 18).scaleEffect(on ? 1.25 : 1).offset(x: x - 9)
                }
                .frame(maxHeight: .infinity).contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    if !on { on = true; desk.sizing(true) }
                    var to = r.lowerBound + min(1, max(0, v.location.x / w)) * (r.upperBound - r.lowerBound)
                    if abs(to - 1) < 0.035 { to = 1 }; if to < r.lowerBound + 0.03 { to = r.lowerBound }; if to > r.upperBound - 0.03 { to = r.upperBound }
                    desk.wear(zoom: to)
                }.onEnded { _ in on = false; desk.sizing(false) })
            }
            .frame(height: 44)
            Text("字").font(Kit.font(27))
        }
        .foregroundStyle(Kit.ink).padding(.horizontal, 20)
        .animation(Motion.ui(.easeOut(duration: 0.12)), value: on)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("字的大小").accessibilityValue("\(Int((z * 100).rounded()))%").accessibilityIdentifier("字号")
        .accessibilityAdjustableAction { d in desk.wear(zoom: z + (d == .increment ? 0.1 : -0.1)) }
    }
}

/// 挑字体：先选哪一路，再看每一款自己写出来的样子
struct FaceShelf: View {
    let desk: Desk, triangle: () -> Void
    @State private var kind: Face.Kind
    /// 在挑英文
    @State private var latin = false

    init(desk: Desk, triangle: @escaping () -> Void) {
        self.desk = desk; self.triangle = triangle
        _kind = State(initialValue: Multiverse.face(desk.universe.face).kind)
    }

    var body: some View {
        let now = Multiverse.face(desk.universe.face)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                // 一款也没有、苹果那边也列不出来的那一路，不摆个空架子
                ForEach(Face.Kind.allCases.filter { k in k == .own || desk.faces.contains { $0.kind == k } || desk.shop.contains { $0.kind == k } }) { k in
                    Button { kind = k; latin = false } label: {
                        Text(k.rawValue).font(Kit.font(16)).foregroundStyle(k == kind && !latin ? Kit.red : Kit.ink).frame(maxWidth: .infinity).frame(height: 36).contentShape(.rect)
                    }
                    .buttonStyle(Press()).accessibilityIdentifier("字路-\(k.rawValue)").accessibilityAddTraits(k == kind && !latin ? .isSelected : [])
                }
                Button { latin = true } label: {
                    Text("英文").font(Kit.font(16)).foregroundStyle(latin ? Kit.red : Kit.ink).frame(maxWidth: .infinity).frame(height: 36).contentShape(.rect)
                }
                .buttonStyle(Press()).accessibilityIdentifier("字路-英文").accessibilityAddTraits(latin ? .isSelected : [])
            }.padding(.horizontal, 8)
            if latin { letters(now) } else { ScrollViewReader { r in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(desk.faces.filter { $0.kind == kind }) { f in
                            if f.kind == .own {
                                sample(f, on: f.id == now.id).contextMenu {
                                    if !f.near.isEmpty { Button("接着拍，添几个字") { desk.rub(into: f) } }
                                    Button(f.brush > 0 ? "不用毛笔墨" : "用毛笔墨") { desk.flipBrush(f) }
                                    Menu("删掉") { Button("删掉，找不回来", role: .destructive) { desk.drop(f) } }
                                }
                            } else { sample(f, on: f.id == now.id) }
                        }
                        ForEach(desk.shop.filter { $0.kind == kind }) { s in
                            more("下", desk.fetching?.id == s.id ? "\(Int(desk.fetching!.part))%" : s.name, s.id) { desk.fetch(s) }
                        }
                        if kind == .own {
                            more("拍", "拍照取字", "字体-拍") { desk.rub() }
                            more("加", "字体文件", "字体-加") { desk.pickFont() }
                        }
                    }.padding(.horizontal, 12)
                }
                .onAppear { r.scrollTo(now.id, anchor: .center); desk.browse() }
                .onChange(of: desk.universe.face) { kind = Multiverse.face(desk.universe.face).kind; r.scrollTo(desk.universe.face, anchor: .center) }
            } }
            Text(latin ? note(english: now) : kind == .own && now.kind != .own ? "拍自己写的、碑帖、招牌都行；TTF、OTF、TTC 文件也行。只存在这部手机里" : note(now)).font(Kit.font(12)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(Kit.ink.opacity(0.68)).padding(.horizontal, 16).accessibilityIdentifier("字体说明")
        }
    }

    /// 英文字体：头一格是跟着中文字体配的，后面的自己指定
    private func letters(_ now: Face) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                letter(nil, Latin.find(Latin.pairs[now.id]))
                ForEach(Latin.all) { letter($0, $0) }
            }.padding(.horizontal, 12)
        }
    }

    private func letter(_ l: Latin?, _ shown: Latin?) -> some View {
        let on = desk.universe.latin == l?.id, f = shown.flatMap { UIFont(name: $0.ps, size: 27 * $0.k) } ?? .systemFont(ofSize: 26)
        return Button { desk.wear(latin: l?.id) } label: {
            VStack(spacing: 2) {
                Text("Moon").font(Font(f)).lineLimit(1).fixedSize().frame(minWidth: 58).frame(height: 42)
                Text(l?.name ?? "跟着配").font(Kit.font(12)).opacity(0.8)
            }
            .foregroundStyle(on ? Kit.red : Kit.ink)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .overlay(Rectangle().strokeBorder(Kit.line.opacity(on ? 0.7 : 0), lineWidth: 1))
            .contentShape(.rect)
        }
        .buttonStyle(Press()).accessibilityLabel(l?.name ?? "跟着配").accessibilityIdentifier("英文-\(l?.id ?? "auto")").accessibilityAddTraits(on ? .isSelected : [])
    }

    private func note(english f: Face) -> String {
        if let l = Latin.find(desk.universe.latin) { return l.body == nil ? "英文都用\(l.name)" : "英文题目用\(l.name)，正文用\(Latin.find(l.body)?.name ?? "")" }
        guard let l = Latin.find(Latin.pairs[f.id]) else { return "\(f.name)用它自己带的字母" }
        return "\(f.name)配\(l.name)；整段英文换成好读的"
    }

    private func more(_ t: String, _ s: String, _ id: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(spacing: 2) {
                Text(t).font(Kit.font(30)).foregroundStyle(Kit.red).frame(width: 72, height: 42)
                Text(s).font(Kit.font(12)).opacity(0.8)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .overlay(Rectangle().strokeBorder(Kit.line.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .contentShape(.rect)
        }
        .buttonStyle(Press()).accessibilityLabel(s).accessibilityIdentifier(id)
    }

    /// 正文会不会也跟着变，先说清楚
    private func note(_ f: Face) -> String {
        if f.cursive { return "正文用\(Multiverse.body(f).name)；点进哪一句，那句就变得好认" }
        if f.id == "sanjia" { return "三家体：题目、正文、你写的都用它。三个角是王羲之、颜真卿、赵孟頫" }
        if f.id == "zhiyong" { return "智永集草：题目、正文、你写的都用它。草书不好认，题目和短句最合适" }
        return f.plain ? "\(f.name)：题目、正文、你写的都用它" : "\(f.name)：题目和你写的用它，正文用\(Multiverse.body(f).name)"
    }

    private func sample(_ f: Face, on: Bool) -> some View {
        Button { desk.wear(face: f.id); if f.id == "sanjia" { triangle() } } label: {
            VStack(spacing: 2) {
                Text(f.near.isEmpty ? "山水" : Foundry.show(f.id)).font(Font(f.font(30))).lineLimit(1).fixedSize().frame(height: 42)
                Text(f.name).font(Kit.font(12)).opacity(0.8)
            }
            .foregroundStyle(on ? Kit.red : Kit.ink)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .overlay(Rectangle().strokeBorder(Kit.line.opacity(on ? 0.7 : 0), lineWidth: 1))
            .contentShape(.rect)
        }
        .buttonStyle(Press()).id(f.id).accessibilityLabel(f.name).accessibilityIdentifier("字体-\(f.id)")
    }
}

/// 书到了：先说清楚是什么，再问要不要顺手排好
struct ArrivalPanel: View {
    let desk: Desk

    var body: some View {
        switch desk.arrival {
        case .reading(let t):
            HStack(spacing: 6) {
                Text(t).font(Kit.font(17)).lineLimit(1).monospacedDigit().padding(.leading, 20)
                Button { desk.refuse() } label: { Text("停下").font(Kit.font(17)).foregroundStyle(Kit.red).padding(.horizontal, 16).frame(height: 50).contentShape(.rect) }.buttonStyle(Press())
            }.sheet()
        case .busy(let t): Text(t).font(Kit.font(17)).padding(.horizontal, 20).frame(height: 50).sheet()
        case .ready(let b, let n):
            VStack(alignment: .leading, spacing: 8) {
                Text(b.title).font(Kit.font(24)).lineLimit(2)
                Text(([b.author].filter { !$0.isEmpty } + ["\(b.chapters.count) 章", Self.size(b.count), b.kind]).joined(separator: "，")).font(Kit.font(14)).foregroundStyle(Kit.ink.opacity(0.7)).accessibilityIdentifier("书的大小")
                if !b.extras.isEmpty { Text("里面有\(b.extras)").font(Kit.font(14)).foregroundStyle(Kit.ink.opacity(0.7)).accessibilityIdentifier("带来") }
                if let w = b.notice { Text(w).font(Kit.font(14)).foregroundStyle(Kit.red) }
                Text(n.total > 0 ? "一键排版会\(n.words)。字一个不改，随时能撤回。" : "\(n.words)。").font(Kit.font(14)).foregroundStyle(Kit.ink.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
                if desk.woven {
                    Button { desk.split.toggle() } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(desk.split ? "拆" : "不拆").font(Kit.font(17)).foregroundStyle(Kit.red)
                            Text(desk.split ? "一段中文一段英文的书：译文收成小字，跟在原文下面" : "照原样放，中文英文一样大").font(Kit.font(14)).foregroundStyle(Kit.ink.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
                    }.buttonStyle(Press()).accessibilityIdentifier("拆成对照")
                }
                if desk.old {
                    Button { desk.simple.toggle() } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(desk.simple ? "简" : "繁").font(Kit.font(17)).foregroundStyle(Kit.red)
                            Text(desk.simple ? "繁体的书：看成简体。存的还是繁体，随时能看回去" : "繁体的书：照原样看。点一下看成简体").font(Kit.font(14)).foregroundStyle(Kit.ink.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
                    }.buttonStyle(Press()).accessibilityIdentifier("看成简体")
                }
                if let o = desk.older {
                    Text("纸上已经有一本《\(o.title)》，那时候还读不了图。可以把图和注释补进去，写过的字都留着。").font(Kit.font(14)).foregroundStyle(Kit.ink.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
                    act("补进原来那本", Kit.red) { desk.refill() }
                }
                HStack(spacing: 0) {
                    act("算了", Kit.ink) { desk.refuse() }
                    if n.total > 0 {
                        act("原样放进去", Kit.ink) { desk.accept(tidy: false) }
                        act("排好放进去", Kit.red) { desk.accept(tidy: true) }
                    } else { act("放进去", Kit.red) { desk.accept(tidy: false) } }
                }.padding(.horizontal, -8)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sheet()
        case nil: EmptyView()
        }
    }

    static func size(_ n: Int) -> String { n < 10000 ? "\(n) 字" : String(format: "%.1f 万字", Double(n) / 10000) }

    private func act(_ t: String, _ c: Color, _ go: @escaping () -> Void) -> some View {
        Button { Reach.pressed(); go() } label: { Text(t).font(Kit.font(18)).fontWeight(Kit.weight(t)).foregroundStyle(Kit.on(t, c)).fixedSize().frame(maxWidth: .infinity).frame(height: 50).background(Pill(word: t)).contentShape(.rect) }
            .buttonStyle(Press()).accessibilityIdentifier(t).modifier(Reachable(id: t, act: go))
    }
}

/// 目录：跳到哪一章；整本书的事也在这里
struct ContentsPanel: View {
    let desk: Desk
    @State private var sure = false
    /// 目录、写过的地方、搜全书
    enum Tab: String, CaseIterable, Identifiable { case list = "目录", mine = "收拢", find = "搜全书"; var id: String { rawValue } }
    @State private var tab: Tab
    init(desk: Desk) { self.desk = desk; _tab = State(initialValue: desk.seeking ? .find : .list) }
    /// 还没有译文：从哪里来
    @State private var asking = false

    var body: some View {
        if let b = desk.book {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(b.shown(b.title)).font(Kit.font(22)).lineLimit(1)
                    Text(([b.shown(b.author)].filter { !$0.isEmpty } + ["\(b.chapters) 章", ArrivalPanel.size(b.count), "读到 \(Self.percent(b, desk.page))"]).joined(separator: "，")).font(Kit.font(13)).foregroundStyle(Kit.ink.opacity(0.68))
                }.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 6)
                HStack(spacing: 22) {
                    ForEach(Tab.allCases) { t in
                        Button { tab = t } label: { Text(t.rawValue).font(Kit.font(18)).foregroundStyle(tab == t ? Kit.red : Kit.ink).frame(height: 40).overlay(alignment: .bottom) { Rectangle().fill(tab == t ? Kit.line : .clear).frame(height: 1.5) }.contentShape(.rect) }
                            .buttonStyle(Press()).accessibilityIdentifier("分页-\(t.rawValue)").accessibilityAddTraits(tab == t ? .isSelected : [])
                    }
                }.padding(.horizontal, 20)
                rule
                if tab == .mine { GatherList(desk: desk, book: b) } else if tab == .find { FindList(desk: desk, book: b) } else {
                ScrollViewReader { r in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Self.rows(b), id: \.page) { row($0, b) }
                        }.padding(.vertical, 6)
                    }
                    .frame(height: min(380, CGFloat(b.chapters) * 44 + 40))
                    .onAppear { r.scrollTo(Self.start(b, desk.page), anchor: .center) }
                }
                }
                rule
                if tab == .mine, !desk.picks.isEmpty {
                    HStack(spacing: 0) {
                        small("不圈了", Kit.ink) { desk.picks = [] }
                        if let x = desk.paper.streams.firstIndex(where: { $0.book == b.id }).flatMap(desk.source) { WeaveButtons(desk: desk, count: desk.picks.count, size: 17) { desk.weave(desk.picks, from: x, fresh: $0) }.fixedSize().padding(.trailing, 4) }
                    }
                } else {
                HStack(spacing: 0) {
                    small(sure ? "真的取下" : "取下这本书", Kit.ink) { if sure { desk.takeDown() } else { sure = true } }
                    small(b.tidied ? "退回原样" : "一键排版", Kit.ink) { b.tidied ? desk.untidyBook() : desk.tidy() }
                    small(b.twins == true ? "收起译文" : "对照", Kit.ink) { if b.twins == nil { asking.toggle() } else { desk.flipTwins() } }
                    small("合上", Kit.red) { desk.contents = false }
                }
                }
                if tab != .mine || desk.picks.isEmpty, desk.bookIsOld {
                    rule
                    small(b.simple == true ? "看回繁体" : "繁体看成简体", Kit.ink) { desk.flipSimple() }
                }
                if asking, b.twins == nil {
                    rule
                    Text("中英对照：译文从哪里来").font(Kit.font(13)).foregroundStyle(Kit.ink.opacity(0.7)).frame(maxWidth: .infinity).padding(.top, 12)
                    HStack(spacing: 0) {
                        small("配另一个版本", Kit.red) { desk.pickTwin() }
                        small("让手机翻译", Kit.red) { desk.askPhone() }
                    }
                }
                if sure { Text("书和写在书里的字都会删掉，找不回来").font(Kit.font(12)).foregroundStyle(Kit.red).frame(maxWidth: .infinity).padding(.bottom, 10) }
            }
            .sheet()
        }
    }

    private struct Row { let page: Int, title: String, part: String?, mine: Int }
    /// 一章分成几页的，只列一次
    private static func rows(_ b: BookCard) -> [Row] {
        var out: [Row] = [], part: String?
        for (i, p) in b.pages.enumerated() {
            if p.more, let l = out.last { out[out.count - 1] = Row(page: l.page, title: l.title, part: l.part, mine: l.mine + p.mine); continue }
            out.append(Row(page: i, title: p.title, part: p.part != part ? p.part : nil, mine: p.mine)); part = p.part
        }
        return out
    }
    private static func start(_ b: BookCard, _ page: Int) -> Int { var i = min(page, b.pages.count - 1); while i > 0, b.pages[i].more { i -= 1 }; return i }
    private static func percent(_ b: BookCard, _ page: Int) -> String {
        let done = b.pages.prefix(page).reduce(0) { $0 + $1.count }
        return "\(Int(Double(done) / Double(max(1, b.count)) * 100))%"
    }

    private func row(_ r: Row, _ b: BookCard) -> some View {
        let on = Self.start(b, desk.page) == r.page
        return VStack(alignment: .leading, spacing: 0) {
            if let p = r.part { Text(b.shown(p)).font(Kit.font(13)).foregroundStyle(Kit.ink.opacity(0.6)).padding(.horizontal, 20).padding(.top, 12) }
            Button { desk.turn(to: r.page) } label: {
                HStack {
                    Text(b.shown(r.title)).font(Kit.font(17)).lineLimit(1).foregroundStyle(on ? Kit.red : Kit.ink)
                    Spacer(minLength: 8)
                    if r.mine > 0 { Text("写了 \(r.mine) 字").font(Kit.font(12)).foregroundStyle(Kit.red.opacity(0.8)) }
                }.padding(.horizontal, 20).frame(height: 44).contentShape(.rect)
            }.buttonStyle(Press()).accessibilityIdentifier("章-\(r.page)").accessibilityAddTraits(on ? .isSelected : [])
        }.id(r.page)
    }

    private var rule: some View { Rectangle().fill(Kit.ink.opacity(0.14)).frame(height: 0.5) }
    private func small(_ t: String, _ c: Color, _ go: @escaping () -> Void) -> some View {
        Button { Reach.pressed(); go() } label: { Text(t).font(Kit.font(17)).foregroundStyle(c).frame(maxWidth: .infinity).frame(height: 50).contentShape(.rect) }
            .buttonStyle(Press()).accessibilityIdentifier(t).modifier(Reachable(id: t, act: go))
    }
}

@MainActor enum Diag {
    static func on(_ a: String) -> Bool { ProcessInfo.processInfo.arguments.contains(a) }
    static func name(_ x: Any) -> String { String(String(describing: type(of: x)).prefix(36)) }
    static func chain(_ w: UIWindow, _ p: CGPoint) -> String {
        var out: [String] = [], h: UIView? = w.hitTest(p, with: nil)
        while let x = h { out.append(name(x) + (x.isUserInteractionEnabled ? "" : "!")); h = x.superview }
        return out.joined(separator: "<")
    }
    static func tree(_ x: UIView, _ d: Int) -> String {
        if d == 0 { return "" }
        var out: [String] = []
        for s in x.subviews { out.append("\(name(s))[\(Int(s.frame.minY)),\(Int(s.frame.height)),\(s.isUserInteractionEnabled ? 1 : 0)\(s.isHidden ? "h" : "")](\(tree(s, d - 1)))") }
        return out.joined(separator: " ")
    }
    static func hit(_ v: UIView) -> String {
        guard let w = v.window else { return "没窗" }
        var ws = ""
        for x in w.windowScene?.windows ?? [] { ws += "\(name(x)):\(x.isKeyWindow):\(x.isUserInteractionEnabled) " }
        let up = w.rootViewController?.presentedViewController
        return "窗 \(ws) 中=\(chain(w, CGPoint(x: 200, y: 500))) 底=\(chain(w, CGPoint(x: 200, y: 808))) 树=\(tree(w, 5)) 台=\(up == nil ? "无" : name(up!)) 忽略=\(v.isUserInteractionEnabled)"
    }
}
