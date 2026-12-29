import SwiftUI

/// 三家体的三个数
struct SpotNumbers: View {
    let at: Spot; var size: CGFloat = 18
    var body: some View {
        HStack(spacing: size * 0.8) {
            ForEach(Array(zip(["王", "颜", "赵"], at.all)), id: \.0) { n, v in HStack(spacing: 5) { Text(n); Text("\(v)").monospacedDigit().foregroundStyle(Kit.red) } }
        }.font(Kit.font(size)).foregroundStyle(Kit.ink)
    }
}

/// 「字」那一屏里，选了三家体以后多出来的一行：现在停在哪里，点一下去三角形上挪
struct SpotRow: View {
    let at: Spot, open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                ZStack {
                    Tri().stroke(Kit.ink.opacity(0.5), lineWidth: 1)
                    GeometryReader { g in Circle().fill(Kit.red).frame(width: 8, height: 8).position(x: at.point.x * g.size.width, y: at.point.y / Spot.tall * g.size.height) }
                }.frame(width: 34, height: 34 * Spot.tall)
                SpotNumbers(at: at)
                Spacer()
                Text("取字").font(Kit.font(18)).foregroundStyle(Kit.red)
            }.padding(.horizontal, 16).frame(height: 48).contentShape(.rect)
        }.buttonStyle(Press()).accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityLabel("在三角形上取字").accessibilityValue(at.said).accessibilityIdentifier("取字")
    }
}

struct Tri: Shape { func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.closeSubpath() } } }

extension Spot { var said: String { "王 \(wang)，颜 \(yan)，赵 \(zhao)" } }

/// 三角形：上面王羲之，左下颜真卿，右下赵孟頫。拖着红点，纸上的字跟着变
struct TrianglePanel: View {
    let desk: Desk, close: () -> Void
    @State private var pins: [Spot] = []
    private var at: Spot { desk.universe.at }
    private var form: String { desk.universe.shape.rawValue }
    private let wide: CGFloat = 190
    /// 手指落在三角形外面多远还算
    private let rim: CGFloat = 26

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 4) {
                corner("颜", Spot(0, 100, 0))
                VStack(spacing: 2) { corner("王", Spot(100, 0, 0), beside: true); field }
                corner("赵", Spot(0, 0, 100))
            }.padding(.top, 12)
            SpotNumbers(at: at, size: 20)
            HStack(spacing: 8) {
                ForEach(pins, id: \.self) { p in
                    Button { desk.move(to: p, done: true) } label: { Text(p.all.map(String.init).joined(separator: "·")).font(Kit.font(14)).monospacedDigit().foregroundStyle(p == at ? Kit.red : Kit.ink).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: 74).frame(height: 40).contentShape(.rect) }
                        .buttonStyle(Press()).contextMenu { Button("不留这一处", role: .destructive) { pins.removeAll { $0 == p }; Spot.pin(pins, form) } }.accessibilityLabel(p.said).accessibilityIdentifier("记着的")
                }
            }.padding(.horizontal, 10)
            HStack(spacing: 0) {
                key("回正中") { desk.move(to: .middle, done: true) }
                key("记下这一处") { if !pins.contains(at) { pins = Array((pins + [at]).suffix(5)); Spot.pin(pins, form); desk.say("记下了，这种样子里随时能换回来") } }
                Spacer(minLength: 0)
                Button(action: close) { Text("就这样").font(Kit.font(18)).foregroundStyle(Kit.red).frame(height: 44).padding(.horizontal, 16).contentShape(.rect) }.buttonStyle(Press()).accessibilityIdentifier("三角-好了")
            }
        }
        .padding(.bottom, 4).sheet()
        .onAppear { pins = Spot.pins(form) }
    }

    private var field: some View {
        let p = at.point
        return ZStack(alignment: .topLeading) {
            Tri().fill(Kit.ink.opacity(0.05)); Tri().stroke(Kit.ink.opacity(0.45), lineWidth: 1)
            ForEach(pins, id: \.self) { q in Circle().strokeBorder(Kit.ink.opacity(0.45), lineWidth: 1.2).frame(width: 11, height: 11).position(x: q.point.x * wide, y: q.point.y * wide) }
            Circle().fill(Kit.red).frame(width: 24, height: 24).overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 2)).shadow(color: .black.opacity(0.25), radius: 3, y: 1).position(x: p.x * wide, y: p.y * wide)
        }
        .frame(width: wide, height: wide * Spot.tall)
        .padding(rim).contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in desk.move(to: spot(g.location), done: false) }.onEnded { g in desk.move(to: spot(g.location), done: true) })
        .padding(-rim)
        .accessibilityElement(children: .ignore).accessibilityLabel("取字的三角形").accessibilityValue(at.said).accessibilityIdentifier("三角")
        .accessibilityActions {
            Button("多一点王") { lean(0) }; Button("多一点颜") { lean(1) }; Button("多一点赵") { lean(2) }
        }
    }
    private func spot(_ p: CGPoint) -> Spot { Spot(x: (p.x - rim) / wide, y: (p.y - rim) / wide) }
    private func lean(_ i: Int) { var a = at.all.map(Double.init); for k in 0..<3 { a[k] *= 0.9 }; a[i] += 10; desk.move(to: Spot(a[0], a[1], a[2]), done: true) }

    /// 三个角上各是纯粹那一家写的「書」，点一下就到那个角
    private func corner(_ n: String, _ s: Spot, beside: Bool = false) -> some View {
        Button { desk.move(to: s, done: true) } label: {
            let f = Text("書").font(Font(Face.variant(s, 30))), t = Text(n).font(Kit.font(14))
            Group { if beside { HStack(spacing: 6) { t; f } } else { VStack(spacing: 0) { f; t } } }.foregroundStyle(at == s ? Kit.red : Kit.ink).frame(minWidth: 44, minHeight: 40).contentShape(.rect)
        }.buttonStyle(Press()).accessibilityLabel("全用\(n)").accessibilityIdentifier("角-" + n)
    }
    private func key(_ t: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(t).font(Kit.font(17)).foregroundStyle(Kit.ink).lineLimit(1).frame(height: 44).padding(.horizontal, 12).contentShape(.rect) }.buttonStyle(Press()).accessibilityIdentifier("三角-" + t)
    }
}
