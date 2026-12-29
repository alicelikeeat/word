// 小样：Word 的玻璃主题，全部用系统自带的 Liquid Glass，不调色、不叠底。只为看样子，不是 App 本身
import SwiftUI
import CoreText

func arg(_ k: String, _ d: String) -> String { let a = ProcessInfo.processInfo.arguments; if let i = a.firstIndex(of: "-" + k), i + 1 < a.count { return a[i + 1] }; return d }
let paras = ["元丰六年十月十二日夜，解衣欲睡，月色入户，欣然起行。念无与为乐者，遂至承天寺寻张怀民。怀民亦未寝，相与步于中庭。", "庭下如积水空明，水中藻、荇交横，盖竹柏影也。", "何夜无月？何处无竹柏？但少闲人如吾两人者耳。"]
let more = ["壬戌之秋，七月既望，苏子与客泛舟游于赤壁之下。清风徐来，水波不兴。举酒属客，诵明月之诗，歌窈窕之章。", "少焉，月出于东山之上，徘徊于斗牛之间。白露横江，水光接天。纵一苇之所如，凌万顷之茫然。浩浩乎如冯虚御风，而不知其所止；飘飘乎如遗世独立，羽化而登仙。"]

@main struct ThemesApp: App { var body: some Scene { WindowGroup { if arg("dir", "a") == "r" { DropsScreen() } else if arg("dir", "a") == "b" { Cover() } else { Page() } } } }

/// 横排正文：两端对齐，行距开阔
struct Para: View {
    let text: String
    var body: some View { Text(Self.make(text)).frame(maxWidth: .infinity, alignment: .leading) }
    static func make(_ s: String) -> AttributedString {
        var a = AttributedString(s); a.swiftUI.font = .custom("NotoSerifSC-Medium", size: 19); a.swiftUI.kern = 0.6; return a
    }
}

struct Page: View {
    /// 页码印在每一页的最下面，跟着纸走，从玻璃底下过
    private func foot(_ n: String) -> some View { Text(n).font(.custom("NotoSerifSC-Medium", size: 15)).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
    @State private var bar = Bar()
    @FocusState private var on: Bool
    @State private var mine = "今晚的月亮也很好"
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("记承天寺夜游").font(.custom("NotoSerifSC-Medium", size: 34)).kerning(3).padding(.top, 58).accessibilityIdentifier("题目")
                    Text("苏轼").font(.system(size: 14)).foregroundStyle(.secondary).kerning(2).padding(.top, 14).padding(.bottom, 44)
                    Para(text: paras[0]).padding(.bottom, 24)
                    TextField("", text: $mine, axis: .vertical).font(.custom("LXGWWenKaiGB-Medium", size: 21)).kerning(1).focused($on).padding(.bottom, 24).accessibilityIdentifier("我写的")
                    Para(text: paras[1]).padding(.bottom, 24)
                    Para(text: paras[2])
                    foot("36").padding(.top, 74).padding(.bottom, 132)
                    Text("前赤壁赋").font(.custom("NotoSerifSC-Medium", size: 34)).kerning(3)
                    Text("苏轼").font(.system(size: 14)).foregroundStyle(.secondary).kerning(2).padding(.top, 14).padding(.bottom, 44)
                    ForEach(more, id: \.self) { Para(text: $0).padding(.bottom, 24) }
                    foot("37").padding(.top, 50)
                }
                .lineSpacing(17).padding(.horizontal, 32).padding(.bottom, 60)
            }
            .scrollIndicators(.hidden)
            .toolbar(.hidden, for: .navigationBar)
            .modifier(Tools(bar: bar, typing: on) { on = false })
        }
        .preferredColorScheme(bar.base == 2 ? .dark : bar.base == 1 ? .light : nil)
        .onAppear { if bar.write { on = true } }
    }
}

/// 竖排：系统自己的竖排版式，标点也是竖的
struct Upright: UIViewRepresentable {
    let height: CGFloat, dark: Bool
    func makeUIView(context: Context) -> V { let v = V(); v.backgroundColor = .clear; v.isOpaque = false; v.contentMode = .redraw; return v }
    func updateUIView(_ v: V, context: Context) { v.dark = dark; v.setNeedsDisplay() }
    func sizeThatFits(_ p: ProposedViewSize, uiView: V, context: Context) -> CGSize? { CGSize(width: V.width(height), height: height) }
    final class V: UIView {
        var dark = true
        static func words(_ dark: Bool) -> NSAttributedString {
            let out = NSMutableAttributedString(), w: CGFloat = dark ? 1 : 0, ink = UIColor(white: w, alpha: 0.92)
            func add(_ s: String, _ f: String, _ z: CGFloat, _ gap: CGFloat, _ after: CGFloat, _ k: CGFloat, _ c: UIColor) {
                let p = NSMutableParagraphStyle(); p.minimumLineHeight = gap; p.maximumLineHeight = gap; p.paragraphSpacing = after; p.lineBreakMode = .byCharWrapping
                out.append(NSAttributedString(string: s + "\n", attributes: [.font: UIFont(name: f, size: z) ?? .systemFont(ofSize: z), NSAttributedString.Key(kCTForegroundColorAttributeName as String): c.cgColor, .paragraphStyle: p, .kern: k, NSAttributedString.Key(kCTVerticalFormsAttributeName as String): true]))
            }
            add("记承天寺夜游", "DuobaoKai-Regular", 46, 58, 10, 10, UIColor(white: w, alpha: 0.98)); add("苏轼", "LXGWWenKaiGB-Medium", 14, 20, 34, 4, UIColor(white: w, alpha: 0.62))
            add(paras[0], "NotoSerifSC-Medium", 19, 38, 18, 3, ink); add("今晚的月亮也很好", "LXGWWenKaiGB-Medium", 21, 38, 18, 3, ink)
            for t in paras[1...] { add(t, "NotoSerifSC-Medium", 19, 38, 18, 3, ink) }
            for t in more { add(t, "NotoSerifSC-Medium", 19, 38, 18, 3, ink) }
            return out
        }
        static let sets = [CTFramesetterCreateWithAttributedString(words(false)), CTFramesetterCreateWithAttributedString(words(true))]
        static let attr = [kCTFrameProgressionAttributeName: CTFrameProgression.rightToLeft.rawValue] as CFDictionary
        static func width(_ h: CGFloat) -> CGFloat { ceil(CTFramesetterSuggestFrameSizeWithConstraints(sets[1], CFRange(), attr, CGSize(width: 9999, height: h), nil).width) + 4 }
        override func draw(_ r: CGRect) {
            guard let g = UIGraphicsGetCurrentContext() else { return }
            g.textMatrix = .identity; g.translateBy(x: 0, y: bounds.height); g.scaleBy(x: 1, y: -1)
            CTFrameDraw(CTFramesetterCreateFrame(Self.sets[dark ? 1 : 0], CFRange(), CGPath(rect: bounds, transform: nil), Self.attr), g)
        }
    }
}

/// 书封的颜色，化成一片很静的光
struct Dusk: View {
    var body: some View {
        MeshGradient(width: 3, height: 3, points: [[0, 0], [0.5, 0], [1, 0], [0, 0.42], [0.62, 0.34], [1, 0.4], [0, 1], [0.5, 1], [1, 1]],
                     colors: [Color(red: 0.115, green: 0.155, blue: 0.195), Color(red: 0.20, green: 0.265, blue: 0.32), Color(red: 0.40, green: 0.46, blue: 0.50),
                              Color(red: 0.085, green: 0.115, blue: 0.15), Color(red: 0.165, green: 0.22, blue: 0.27), Color(red: 0.29, green: 0.36, blue: 0.41),
                              Color(red: 0.055, green: 0.07, blue: 0.095), Color(red: 0.08, green: 0.11, blue: 0.145), Color(red: 0.13, green: 0.18, blue: 0.225)])
            .ignoresSafeArea()
    }
}
/// 底：跟着主题，或者不带一点纹理的纯白、纯黑
struct Ground: View {
    let base: Int
    var body: some View { if base == 0 { Dusk() } else { (base == 1 ? Color.white : Color.black).ignoresSafeArea() } }
}
struct Cover: View {
    @State private var bar = Bar()
    @FocusState private var on: Bool
    @State private var mine = "今晚的月亮也很好"
    var body: some View {
        NavigationStack {
            GeometryReader { g in
                ScrollView(.horizontal) { Upright(height: g.size.height - 190, dark: bar.base != 1).padding(.leading, 40).padding(.trailing, 34).padding(.top, 62) }
                    .defaultScrollAnchor(.trailing).scrollIndicators(.hidden)
            }
            .overlay(alignment: .bottom) { VStack(spacing: 3) { ForEach(["三", "十", "六"], id: \.self) { Text($0) } }.font(.custom("NotoSerifSC-Medium", size: 14)).foregroundStyle(.secondary).padding(.bottom, 4) }
            .overlay { if on || bar.write { Write(mine: $mine, on: $on, base: bar.base) } }
            .background { Ground(base: bar.base) }
            .toolbar(.hidden, for: .navigationBar)
            .modifier(Tools(bar: bar, typing: on) { on = false; bar.write = false })
            .onTapGesture { bar.write = true }
        }
        .preferredColorScheme(bar.base == 1 ? .light : .dark)
    }
}
struct Write: View {
    @Binding var mine: String; var on: FocusState<Bool>.Binding; let base: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text("怀民亦未寝，相与步于中庭。").font(.custom("NotoSerifSC-Medium", size: 19)).kerning(0.6).foregroundStyle(.secondary)
            TextField("", text: $mine, axis: .vertical).font(.custom("LXGWWenKaiGB-Medium", size: 27)).kerning(1.5).lineSpacing(16).focused(on).accessibilityIdentifier("我写的")
            Spacer()
        }.padding(.horizontal, 36).padding(.top, 120).frame(maxWidth: .infinity, maxHeight: .infinity).background { Ground(base: base) }.onAppear { on.wrappedValue = true }
    }
}

@Observable final class Bar {
    var face = arg("show", "") == "panel"
    var calm = arg("show", "") == "calm"
    var write = arg("show", "") == "write"
    var theme = 1
    var base = Int(arg("base", "0")) ?? 0
    var move = true
    var text = true
    var stuff = true
    var press = true
}

/// 底下的工具栏：系统的工具栏，系统的玻璃，一种颜色都没加
struct Tools: ViewModifier {
    @Bindable var bar: Bar; let typing: Bool, done: () -> Void
    @Namespace private var ns
    func body(content: Content) -> some View {
        content.toolbar {
            if typing {
                ToolbarItem(placement: .keyboard) { Button("升级", systemImage: "sparkles") {} }
                ToolbarSpacer(.flexible, placement: .keyboard)
                ToolbarItem(placement: .keyboard) { Button("写好了", systemImage: "checkmark", action: done) }
            } else if bar.calm {
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) { Button("离开沉浸", systemImage: "arrow.down.right.and.arrow.up.left") { withAnimation { bar.calm = false } } }
            } else {
                ToolbarItem(placement: .bottomBar) { Button("看全部", systemImage: "square.grid.2x2") {} }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("目录", systemImage: "list.bullet") {}
                    Button("换字换纸", systemImage: "textformat") { bar.face = true }.matchedTransitionSource(id: "face", in: ns)
                    Menu("更多", systemImage: "ellipsis") {
                        Button("沉浸阅读", systemImage: "arrow.up.left.and.arrow.down.right") { withAnimation { bar.calm = true } }
                        Button("一键排版", systemImage: "text.alignleft") {}
                        Button("搜全书", systemImage: "magnifyingglass") {}
                        Button("成稿", systemImage: "square.and.arrow.up") {}
                    }
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) { Button("升级", systemImage: "sparkles") {} }
            }
        }
        .sheet(isPresented: $bar.face) { Face(bar: bar).navigationTransition(.zoom(sourceID: "face", in: ns)) }
    }
}

struct Face: View {
    @Bindable var bar: Bar
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 14) { ForEach(0 ..< 3, id: \.self) { mini($0) } }
                Picker("底", selection: $bar.base) { ForEach(0 ..< 3, id: \.self) { Text(["跟着主题", "纯白", "纯黑"][$0]).tag($0) } }.pickerStyle(.segmented)
                VStack(spacing: 0) {
                    Toggle("动效", isOn: $bar.move.animation()).fontWeight(.semibold).frame(height: 52)
                    if bar.move {
                        Divider(); Toggle("正文", isOn: $bar.text).frame(height: 52)
                        Divider(); Toggle("材质和背景", isOn: $bar.stuff).frame(height: 52)
                        Divider(); Toggle("按钮和面板", isOn: $bar.press).frame(height: 52)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.top, 6).frame(maxHeight: .infinity, alignment: .top)
            .navigationTitle("外观").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("收起", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.height(496)])
    }
    private static let grounds: [Color] = [Color(red: 0.95, green: 0.93, blue: 0.89), Color(uiColor: .systemBackground), Color(red: 0.06, green: 0.052, blue: 0.047)]
    private static let inks: [Color] = [Color(red: 0.17, green: 0.16, blue: 0.15), Color.primary, Color(red: 1, green: 0.859, blue: 0.596)]
    private static let names: [String] = ["纸", "玻璃", "黄金"]
    private func mini(_ i: Int) -> some View {
        let on: Bool = bar.theme == i, shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { bar.theme = i } label: {
            VStack(spacing: 9) {
                ZStack {
                    shape.fill(Self.grounds[i])
                    Text("永").font(.custom("NotoSerifSC-Medium", size: 30)).foregroundStyle(Self.inks[i])
                    shape.strokeBorder(Color.primary.opacity(on ? 0.9 : 0.08), lineWidth: on ? 2 : 1)
                }.frame(height: 92)
                Text(Self.names[i]).font(.system(size: 14, weight: on ? .semibold : .regular)).foregroundStyle(on ? Color.primary : Color.secondary)
            }
        }.buttonStyle(.plain)
    }
}
