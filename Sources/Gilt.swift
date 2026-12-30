import SwiftUI

/// 黄金主题的面板：漆是黑的，只有上沿一线金，往下淡掉；素是白的，四边圆圆的，没有边
struct Panel: View {
    let look: Theme.Look
    var body: some View {
        let t = look.tones, shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        shape.fill(LinearGradient(colors: [Kit.hex(t.panel), Kit.hex(t.foot)], startPoint: .top, endPoint: .bottom))
            .overlay { if !look.su { shape.strokeBorder(LinearGradient(colors: [Kit.hex(0xFFDB98).opacity(0.85), Kit.hex(0xFFDB98).opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45)), lineWidth: 1) } }
            .shadow(color: look.dark ? .black.opacity(0.5) : Kit.hex(0x6D5A3A).opacity(0.16), radius: 18, y: 6)
    }
}

/// 面板里要按的那一下：黄金里是一颗实心的圆头按钮，纸上还是一个红字
struct Pill: View {
    let word: String
    var body: some View { if let l = Kit.look, !l.glass, Kit.mains.contains(word) { Capsule().fill(Kit.hex(l.tones.button)).padding(.vertical, 4).padding(.horizontal, 3) } }
}
extension Kit {
    static let mains: Set = ["好了", "留下", "就这样", "放进去", "排好放进去"]
    static func on(_ word: String, _ c: Color) -> Color { if let l = look, !l.glass, mains.contains(word) { hex(l.tones.label) } else { c } }
    /// 玻璃主题里不用颜色分主次，要紧的那个字加粗
    static func weight(_ word: String) -> Font.Weight? { look?.glass == true && (mains.contains(word) || word == "真的取下") ? .semibold : nil }
}

/// 贴着屏幕的一层，不挡手：素是绕书一圈的金边，漆是左上一片很远的反光。
/// 只在读到的地方、光的位置、键盘变了的时候画，停住就一帧都不画
struct Gilt: View {
    let desk: Desk, look: Theme.Look
    var body: some View {
        if look.su {
            // 滑的时候只有那道光在走，所以光单独一层，金边和影子不跟着重画
            let q = Self.corner, r = desk.gone, up = desk.raised
            ZStack {
                GiltEdge(part: .band, dark: look.dark, read: r, light: 0, keyboard: up, corner: q)
                GiltEdge(part: .beam, dark: look.dark, read: r, light: desk.glow, keyboard: up, corner: q)
                GiltEdge(part: .lines, dark: look.dark, read: r, light: 0, keyboard: up, corner: q)
            }.allowsHitTesting(false).accessibilityHidden(true)
        } else if look.ground == .theme {
            RadialGradient(colors: [Color(red: 0.075, green: 0.062, blue: 0.055), .clear], center: UnitPoint(x: 0.12, y: 0.02), startRadius: 0, endRadius: 520).blendMode(.plusLighter).allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// 金边的一层：金和影子，走着的那道光，一叠纸的细线
struct GiltEdge: View, Animatable {
    enum Part { case band, beam, lines }
    let part: Part, dark: Bool
    /// 整本书读到几成；光走到哪里；键盘占多高；屏幕的圆角
    var read: Double, light: Double, keyboard: CGFloat = 0, corner: CGFloat = 55
    nonisolated var animatableData: CGFloat { get { keyboard } set { keyboard = newValue } }
    var body: some View { Canvas(opaque: false, rendersAsynchronously: false) { g, size in draw(g, size) } }

    /// 金边里外两条线：k 是 0 在外、1 在里，中间是一叠纸的一道道细线
    private func ring(_ k: CGFloat, _ size: CGSize) -> Path {
        let e = Theme.Look.edge(read).map { CGFloat($0) }, q = corner, foot = keyboard > 0 ? min(34, q) : q
        let o: CGFloat = k > 0 ? 0 : 1, high = size.height - keyboard
        let box = CGRect(x: e[3] * k - o, y: e[0] * k - o, width: size.width - (e[3] + e[1]) * k + o * 2, height: high - (e[0] + e[2]) * k + o * 2)
        let top = max(1, q - e[0] * k), low = max(1, foot - e[2] * k)
        return Path(roundedRect: box, cornerRadii: RectangleCornerRadii(topLeading: top, bottomLeading: low, bottomTrailing: low, topTrailing: top), style: .continuous)
    }
    private func draw(_ g: GraphicsContext, _ size: CGSize) {
        let page = ring(1, size), high = size.height - keyboard, heart = CGPoint(x: size.width / 2, y: high / 2), whole = Path(CGRect(origin: .zero, size: size))
        var r = g, band = ring(0, size); band.addPath(page); r.clip(to: band, style: FillStyle(eoFill: true))
        let a = Double(atan2(high / 2, size.width / 2)) / .pi / 2, k = 0.25 - a
        switch part {
        case .band:
        // 书页压在金边上的一点影子，只往里落，右边和下边深一点
        if !dark {
            var s = g; s.clip(to: page); s.addFilter(.shadow(color: Color(red: 0.36, green: 0.25, blue: 0.10).opacity(0.20), radius: 7, x: -2, y: -1))
            var frame = Path(CGRect(x: -60, y: -60, width: size.width + 120, height: high + 120)); frame.addPath(page); s.fill(frame, with: .color(Kit.hex(0x8A6A34)), style: FillStyle(eoFill: true))
        }
        // 四边明暗不一样，转角处连着过渡
        let c = [0xE0B264, 0xC99A50, 0xB98A45, 0xD2A458].map(Kit.hex)
        let stops: [(Color, Double)] = [(c[0], 0), (c[0], k - 0.02), (c[1], k + 0.045), (c[1], 0.5 - k - 0.05), (c[2], 0.5 - k + 0.02), (c[2], 0.5 + k - 0.02), (c[3], 0.5 + k + 0.05), (c[3], 1 - k - 0.05), (c[0], 1 - k + 0.02), (c[0], 1)]
        r.fill(whole, with: .conicGradient(Gradient(stops: stops.map { .init(color: $0.0, location: min(1, max(0, $0.1))) }), center: heart, angle: .degrees(-90)))
        case .beam:
        // 一道光，从上面拐过圆角往下走
        let at = k * 0.55 + (0.5 - k * 1.2) * min(1, max(0, light)), glow = Kit.hex(0xFFDB98), peak = Kit.hex(0xFFF7E2)
        let beam: [Gradient.Stop] = [.init(color: glow.opacity(0), location: 0), .init(color: glow.opacity(0.75), location: 0.07), .init(color: peak, location: 0.12), .init(color: glow.opacity(0.75), location: 0.17), .init(color: glow.opacity(0), location: 0.24), .init(color: glow.opacity(0), location: 1)]
        r.fill(whole, with: .conicGradient(Gradient(stops: beam), center: heart, angle: .radians(-.pi / 2 + at * 2 * .pi - 0.75)))
        case .lines:
        // 一叠纸
        for (t, o, bright) in [(0.18, 0.30, false), (0.36, 0.20, true), (0.52, 0.26, false), (0.70, 0.22, true), (0.86, 0.26, false)] {
            r.stroke(ring(CGFloat(t), size), with: .color((bright ? Kit.hex(0xFFECBE) : Kit.hex(0x5C3A10)).opacity(o)), lineWidth: 0.5)
        }
        g.stroke(page, with: .color(dark ? .black.opacity(0.55) : Kit.hex(0x54360E).opacity(0.42)), lineWidth: 0.6)
        }
    }
}

extension Gilt {
    /// 屏幕的圆角。系统没有公开的数，照安全区推：有灵动岛、有刘海的是圆的，有主屏幕按钮的是方的
    @MainActor static var corner: CGFloat {
        let top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.top }.max() ?? 59
        return top >= 59 ? 55 : top >= 44 ? 47 : 6
    }
}

/// 黄金里的图标：一律细线，不染金。只有「升级」是一方小金印
struct Mark: View {
    let image: String, look: Theme.Look
    private static let signs = ["seal-all": "square.grid.2x2", "seal-toc": "list.bullet", "seal-face": "textformat", "seal-calm": "book", "seal-out": "arrow.down.right.and.arrow.up.left", "seal-tidy": "text.alignleft", "seal-draft": "square.and.arrow.up", "seal-pi": "text.bubble",
                                "seal-back": "arrow.uturn.backward", "seal-new": "square.and.pencil", "seal-book": "books.vertical", "seal-across": "text.justify", "seal-down": "text.justify.leading", "seal-air": "sparkle", "seal-blank": "square.dashed"]
    var body: some View {
        if image == "seal-up" {
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            Image(uiImage: UIImage(named: "foil.jpg") ?? UIImage()).resizable().scaledToFill().frame(width: 36, height: 36).clipShape(shape)
                .overlay { Text("升").font(.custom("DuobaoKai-Regular", size: 24)).foregroundStyle(Kit.hex(0x2A1806)).shadow(color: Kit.hex(0xFFF2CF).opacity(0.75), radius: 0, x: 0.5, y: 0.6) }
                .overlay { shape.strokeBorder(Kit.hex(0x6B4210).opacity(0.35), lineWidth: 0.5) }
        } else {
            Image(systemName: Self.signs[image] ?? "circle").font(.system(size: 21, weight: .light)).foregroundStyle(Kit.hex(look.tones.icon)).frame(width: 36, height: 36)
        }
    }
}

/// 挑主题：纸是原来的样子；黄金有浅的素、深的漆，默认跟着系统的深浅换。底也能单挑纯白纯黑
struct ThemeRow: View {
    let desk: Desk
    var body: some View {
        let t = desk.theme
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                Text("主题").font(Kit.font(15)).foregroundStyle(Kit.ink.opacity(0.7)).padding(.horizontal, 16)
                pick("纸", t.kind == .paper, "主题-纸") { var n = t; n.kind = .paper; desk.wear(theme: n) }
                pick("玻璃", t.kind == .glass, "主题-玻璃") { var n = t; n.kind = .glass; desk.wear(theme: n) }
                pick("黄金", t.kind == .gold, "主题-黄金") { var n = t; n.kind = .gold; desk.wear(theme: n) }
                Spacer(minLength: 0)
            }
            if t.kind != .paper {
                HStack(spacing: 0) {
                    if t.kind == .glass { ForEach(Theme.Pane.allCases, id: \.self) { s in pick(s == .auto ? "跟着系统" : s == .page ? "书页" : "夜光", t.pane == s, "璃-\(s.rawValue)") { var n = t; n.pane = s; desk.wear(theme: n) } } }
                    else { ForEach(Theme.Side.allCases, id: \.self) { s in pick(s == .auto ? "跟着系统" : s == .su ? "素" : "漆", t.side == s, "金-\(s.rawValue)") { var n = t; n.side = s; desk.wear(theme: n) } } }
                    Rectangle().fill(Kit.ink.opacity(0.14)).frame(width: 0.5, height: 20).padding(.horizontal, 4)
                    ForEach(Theme.Ground.allCases, id: \.self) { g in pick(g == .theme ? "原底" : g == .white ? "纯白" : "纯黑", t.ground == g, "底-\(g.rawValue)") { var n = t; n.ground = g; desk.wear(theme: n) } }
                    Spacer(minLength: 0)
                }.padding(.leading, 6)
            }
        }
    }
    private func pick(_ s: String, _ on: Bool, _ id: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Text(s).font(Kit.font(16)).lineLimit(1).fixedSize().foregroundStyle(on ? Kit.red : Kit.ink.opacity(0.75)).padding(.horizontal, 9).frame(height: 40)
                .overlay(alignment: .bottom) { Rectangle().fill(Kit.line.opacity(on ? 0.8 : 0)).frame(height: 1.5).padding(.horizontal, 9).padding(.bottom, 5) }.contentShape(.rect)
        }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier(id)
    }
}
