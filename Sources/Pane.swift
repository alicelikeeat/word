import SwiftUI
import UIKit

// MARK: 玻璃主题的界面：工具栏、菜单、面板都用系统自己的，不染色、不垫底、不描边

/// 纸在下面一直铺到屏幕最底下，字从工具栏底下经过
struct PaneStage: View {
    let desk: Desk
    @Namespace private var ns

    private var calm: Bool { desk.calm }
    /// 底下要不要有工具栏：写着字、开着纸条的时候没有；往后读着的时候收起来，只有沉浸的那一个出口一直在
    private var shown: Bool {
        if desk.slipped || desk.sheeted || desk.writing { return false }
        return desk.far || calm || !desk.tucked
    }

    var body: some View {
        NavigationStack {
            PaperHost(desk: desk).ignoresSafeArea().ignoresSafeArea(.keyboard)
                .toolbar(.hidden, for: .navigationBar)
                .toolbar { tools }
                .toolbarVisibility(shown ? .visible : .hidden, for: .bottomBar)
                .animation(Motion.ui(.smooth(duration: 0.35)), value: shown)
        }
        .onChange(of: shown) { _, on in if on { desk.view.stir() } }
        .onChange(of: desk.look) { desk.view.stir() }
        .overlay(alignment: .bottom) { if desk.writing, !desk.slipped, !desk.sheeted { keys.transition(.opacity) } }
        .sheet(item: Binding(get: { desk.pane }, set: { if $0 == nil, !desk.swapping, desk.look?.glass == true { desk.unsheet() } })) { p in
            // 换字换纸从它的按钮里长出来
            if p == .faces { PaneSheet(desk: desk, pane: p).navigationTransition(.zoom(sourceID: "face", in: ns)) } else { PaneSheet(desk: desk, pane: p) }
        }
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        if desk.away != nil, !desk.far {
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) { key("回文章", "arrow.uturn.backward") { desk.backToEssay() } }
        } else if desk.far {
            ToolbarItem(placement: .bottomBar) { key("回到刚才", "arrow.uturn.backward") { desk.goBack() } }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItemGroup(placement: .bottomBar) {
                key("新的一卷", "square.and.pencil") { desk.newScroll() }
                Menu("放一本书", systemImage: "books.vertical") {
                    Button("从文件里挑", systemImage: "folder") { desk.pickBook() }
                    Button("剪贴板里的文字或网址", systemImage: "doc.on.clipboard") { desk.bringPasted() }
                    if !desk.nearby.isEmpty { Section("Word 文件夹里的") { ForEach(desk.nearby.prefix(12), id: \.self) { u in Button(u.lastPathComponent, systemImage: "book") { desk.bring(u) } } } }
                }.accessibilityIdentifier("放一本书")
            }
        } else if calm {
            ToolbarSpacer(.flexible, placement: .bottomBar)
            // 点一下出来，按住有横竖、空白、空灵
            ToolbarItem(placement: .bottomBar) {
                Menu {
                    if desk.turnable { Button(desk.across ? "竖排" : "横排", systemImage: desk.across ? "text.justify.leading" : "text.justify") { desk.flip() } }
                    Button("空白模式", systemImage: "square.dashed") { desk.openBlank() }
                    Button("空灵模式", systemImage: "sparkle") { desk.openAir() }
                } label: { Label("离开沉浸阅读", systemImage: "arrow.down.right.and.arrow.up.left") } primaryAction: { desk.immerse(false) }
                    .accessibilityIdentifier("离开沉浸阅读")
            }
        } else {
            ToolbarItem(placement: .bottomBar) { key("看全部", "square.grid.2x2") { desk.overview() } }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItemGroup(placement: .bottomBar) {
                if desk.book != nil { key("目录", "list.bullet") { desk.contents = true } }
                key("宇宙", "textformat", say: "换字换纸") { desk.picking = true }.matchedTransitionSource(id: "face", in: ns)
                Menu("更多", systemImage: "ellipsis") {
                    Button("沉浸阅读", systemImage: "arrow.up.left.and.arrow.down.right") { desk.immerse(true) }
                    Button("一键排版", systemImage: "text.alignleft") { desk.tidy() }
                    if desk.book != nil { Button("搜全书", systemImage: "magnifyingglass") { desk.seeking = true; desk.contents = true } }
                    if desk.essay { Button("再取一条", systemImage: "text.bubble") { desk.openTaking() } }
                    Button("成稿", systemImage: "square.and.arrow.up") { desk.share() }
                }.accessibilityIdentifier("更多")
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) { key("升级", "sparkles") { desk.chooseHere() } }
        }
    }
    private func key(_ id: String, _ image: String, say: String? = nil, _ act: @escaping () -> Void) -> some View {
        Button(say ?? id, systemImage: image, action: act).accessibilityLabel(say ?? id).accessibilityIdentifier(id)
    }

    /// 写作时，键盘上方两三个系统的玻璃按钮
    private var keys: some View {
        HStack(spacing: 10) {
            round("升级", "sparkles") { desk.chooseHere() }
            Spacer(minLength: 0)
            if desk.essay { round("再取一条", "text.bubble") { desk.openTaking() } }
            round("写好了", "checkmark") { desk.stopWriting() }
        }.padding(.horizontal, 16).padding(.bottom, 8)
    }
    private func round(_ id: String, _ image: String, _ act: @escaping () -> Void) -> some View {
        Button { Reach.pressed(); act() } label: { Image(systemName: image).font(.system(size: 18, weight: .medium)).frame(width: 30, height: 30) }
            .buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel(id).accessibilityIdentifier(id).modifier(Reachable(id: id, act: act))
    }
}

/// 系统的面板。矮的时候玻璃是系统自己给的，里面只摆东西，不再垫一层
struct PaneSheet: View {
    @Bindable var desk: Desk
    let pane: Pane
    enum Pane: String, Identifiable { case arrival, contents, taking, faces; var id: String { rawValue } }
    var body: some View {
        Group {
            if pane == .arrival { ArrivalPanel(desk: desk).padding(.vertical, 12).presentationDetents([.medium, .large]).interactiveDismissDisabled(desk.arriving) }
            else if pane == .contents { ContentsPanel(desk: desk).presentationDetents([.medium, .large]) }
            else if pane == .taking { TakePanel(desk: desk).presentationDetents([.medium, .large]) }
            // 后面的书不变暗，边挑边看得见
            else { UniversePanel(desk: desk).presentationDetents([.medium, .large]).presentationBackgroundInteraction(.enabled(upThrough: .medium)) }
        }
        .environment(\.sheeted, true)
        .frame(maxHeight: .infinity, alignment: .top).padding(.top, 8)
        .presentationDragIndicator(.visible)
        // 面板开着时，这两页要从面板上面盖出来
        .fullScreenCover(isPresented: $desk.making) { WorkshopView { desk.gotMaterial($0) } }
        .fullScreenCover(isPresented: $desk.rubbing) { RubberView(into: desk.rubInto) { desk.gotRubbing($0) } }
    }
}

extension EnvironmentValues {
    /// 已经在系统的面板里了：自己不再画底
    @Entry var sheeted = false
}

extension Desk {
    /// 玻璃主题里，这几样是从底下升起来的系统面板
    var pane: PaneSheet.Pane? { arrival != nil ? .arrival : contents ? .contents : taking ? .taking : picking ? .faces : nil }
    var sheeted: Bool { pane != nil }
    /// 这几样是压在纸上的一片玻璃
    var slipped: Bool { folding != nil || tidied != nil || working != nil || noting != nil || choice?.done == true || pending != nil || aloud.on }
    /// 正在读文件、正在写进手机
    var arriving: Bool { switch arrival { case .reading, .busy: true; default: false } }
    /// 面板往下一拉就关了
    func unsheet() {
        if arrival != nil { refuse() } else if contents { contents = false } else if taking { closeTaking() } else { picking = false }
    }
}

extension Desk {
    var tones: String {
        func n(_ s: UIUserInterfaceStyle) -> String { s == .dark ? "深" : s == .light ? "浅" : "无" }
        guard let w = view.window else { return "没窗" }
        var bar = ""
        func walk(_ v: UIView, _ d: Int) { let c = String(describing: type(of: v)); if c.contains("FloatingBar") || c.contains("BarItemHost") || c.contains("NavigationBar") || c.contains("Toolbar") { bar += "\(c.prefix(22)):\(n(v.traitCollection.userInterfaceStyle))/\(n(v.overrideUserInterfaceStyle)) " }; if d < 40 { v.subviews.forEach { walk($0, d + 1) } } }
        walk(w, 0)
        return "屏\(n(UIScreen.main.traitCollection.userInterfaceStyle)) 场\(n(w.windowScene!.traitCollection.userInterfaceStyle)) 窗\(n(w.traitCollection.userInterfaceStyle)) 定\(n(w.overrideUserInterfaceStyle)) 根\(n(w.rootViewController!.traitCollection.userInterfaceStyle))/\(n(w.rootViewController!.overrideUserInterfaceStyle)) 纸\(n(view.traitCollection.userInterfaceStyle)) 样\(theme.kind) \(theme.pane) 栏 \(bar)"
    }
}
