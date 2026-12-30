import UIKit

/// 竖排的新样子：简册一行一枚、绳把一行分成三段；经折装一折六行、字守格子；册页一开两半、一半七行。
/// 一切位置都从「第几行」算出来，和横排的 Ruled 是一对
struct Lanes: Hashable {
    let form: Form, z: CGFloat
    /// 一行多宽；一折（半开）几行，不分的是零
    let pitch: CGFloat, leaf: Int

    init?(_ u: Universe, zoom: CGFloat = Layout.zoom) {
        guard u.own == nil, !u.shape.flat, Form.new.contains(u.shape) else { return nil }
        form = u.shape; z = zoom
        switch form {
        case .slips: pitch = 40.9 * z + 2.4; leaf = 0
        case .folds: leaf = Int((6 / z).rounded()); pitch = Bend.leaf / CGFloat(leaf)
        default: pitch = 42.1 * z; leaf = max(1, Int(((362 - 51.5 * z + 14.7 * z) / pitch).rounded(.down)))
        }
    }

    /// 字从多高写到多高
    var top: CGFloat { switch form { case .slips: 78; case .folds: 136; default: 62 + 25.7 * z } }
    var bottom: CGFloat { switch form { case .slips: 754; case .folds: 736; default: 411 - 25.7 * z } }
    /// 经折装一格多高
    var cell: CGFloat { 600 / (17 / z).rounded() }
    private var size: CGFloat { switch form { case .slips: 23 * z; case .folds: min(cell / 1.05, pitch * 0.66); default: 24.5 * z } }
    /// 绳从中间过，字让开：三段。自己写的只写上面两段，键盘挡不着
    private static let ropes: [ClosedRange<CGFloat>] = [0...218, 230...454, 466...676]

    func style(_ ink: Ink, clip: Bool = false) -> Layout.Style {
        var s = Layout.Style(size: size, pitch: pitch, track: form == .slips ? 1.13 : 1.12, top: top, bottom: bottom)
        switch form {
        case .slips:
            s.bands = Self.ropes
            if ink == .mine { s.size = 27 * z; s.track = 1.1; s.bands = Array(Self.ropes.prefix(2)); s.bottom = top + 454 }
            if ink == .ai { s.size *= 0.84 }
        case .folds:
            s.track = cell / s.size; s.cells = true; s.leaf = leaf
            if ink == .mine { s.size = min(cell * 0.98, pitch * 0.8); s.track = cell / s.size; s.bottom = top + max(4, ((500 - top) / cell).rounded(.down)) * cell }
            if ink == .ai { s.size *= 0.84; s.track = cell / s.size }
        default:
            s.leaf = leaf; s.whole = true
            if ink == .mine { s.size = 28 * z; s.track = 1.08 }
            if ink == .ai { s.size *= 0.84 }
        }
        if clip { s.bands = []; s.cells = false; s.size *= 0.94; s.track = 1.1; s.top += 13; s.bottom = min(s.bottom, form == .album ? 9999 : top + (form == .slips ? 454 : 372)) - 13 }
        return s
    }

    /// 头一行的右边离卷首多远（册页是离那一页的右边）
    private var lead: CGFloat { switch form { case .slips: 11.8; case .folds: 0; default: 20 + (362 - CGFloat(leaf) * pitch) / 2 } }
    /// 第 n 行的右边、上边在哪里（从那一卷的右上角量）
    func x(_ n: Int) -> CGFloat { -(lead + CGFloat(form == .album ? n % leaf : n) * pitch) }
    func y(_ n: Int) -> CGFloat { form == .album ? CGFloat(n / leaf / 2) * 874 + CGFloat(n / leaf % 2) * 367 + top : top }
    /// 这一点在第几行
    func row(_ p: CGPoint) -> Int {
        guard form == .album else { return Int(((-p.x - lead) / pitch).rounded(.down)) }
        let s = Int((p.y / 874).rounded(.down)), low = p.y - CGFloat(s) * 874 > Flip.seam
        return (s * 2 + (low ? 1 : 0)) * leaf + min(leaf - 1, max(0, Int(((-p.x - lead) / pitch).rounded(.down))))
    }
    /// 新的一叶从第几行起；册页的新一章是新的一开
    func next(_ n: Int, _ spread: Bool = false) -> Int { guard leaf > 0 else { return n }; let m = spread ? leaf * 2 : leaf; return (n + m - 1) / m * m }

    /// 题目：和正文一样站在行里，字大一点，作者跟在后面。简册让开绳，长了就跳到下一段
    func heading(_ chars: [Character], face: Face, small: Face) -> SegLayout {
        let dot = chars.firstIndex(of: "·").flatMap { $0 > 0 ? $0 : nil } ?? chars.count, name = Array(chars[..<dot]), big = min(size * 1.3, pitch * 0.92) / max(1, face.scale)
        var s = style(.title); s.cells = false; s.size = big; s.track = 1.09 * max(1, face.scale)
        var out = Layout.seg(name, face: face, style: s)
        guard dot < chars.count else { return out }
        let who = Array(chars[(dot + 1)...]), lead = who.prefix { $0.isWhitespace }.count, col = max(0, Int((out.width / pitch).rounded()) - 1), end = out.carets.last ?? .zero
        s.size = size * 0.8; s.track = 1.15
        let w = Layout.seg(Array(who.dropFirst(lead)), face: small, style: s, from: end.y + size * 0.7), dx = -CGFloat(col) * pitch
        out.glyphs += w.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x + dx, y: $0.y, char: $0.char + dot + 1 + lead, mid: $0.mid) }
        out.carets += Array(repeating: CGPoint(x: end.x, y: end.y), count: lead) + w.carets.map { CGPoint(x: $0.x + dx, y: $0.y) }
        out.width = max(out.width, w.width - dx); out.height = max(out.height, w.height)
        return out
    }
    /// 册页头一开的题目：占半开，字尽量大，作者小字在左下
    func plaque(_ chars: [Character], face: Face, small: Face) -> SegLayout {
        var out = SegLayout(); out.pitch = pitch; out.width = CGFloat(leaf) * pitch; out.height = bottom - top
        let dot = chars.firstIndex(of: "·").flatMap { $0 > 0 ? $0 : nil } ?? chars.count
        var rows: [[Int]] = [[]]; for i in 0..<dot { if chars[i].isWhitespace { if !rows[rows.count - 1].isEmpty { rows.append([]) } } else { rows[rows.count - 1].append(i) } }
        rows.removeAll(where: \.isEmpty)
        rows = rows.flatMap { w -> [[Int]] in let n = w.count > 6 ? Int((Double(w.count) / 6).rounded(.up)) : 1, each = (w.count + n - 1) / n; return stride(from: 0, to: w.count, by: each).map { Array(w[$0..<min(w.count, $0 + each)]) } }
        let most = CGFloat(rows.map(\.count).max() ?? 1), fs = min(85, 349 / (most + 1), out.width * 0.8 / CGFloat(max(1, rows.count)) / 1.25); out.size = fs
        let style = Layout.Style(size: fs / max(1, face.scale), pitch: fs * 1.25, track: 1.12 * max(1, face.scale), top: 0, bottom: 9999), wide = CGFloat(rows.count) * fs * 1.25
        out.carets = Array(repeating: .zero, count: chars.count + 1); var low: CGFloat = 0
        for (n, w) in rows.enumerated() {
            let l = Layout.seg(w.map { chars[$0] }, face: face, style: style), dx = -(out.width - wide) / 2 + (chars.count > dot && rows.count == 1 ? fs * 0.3 : 0) - CGFloat(n) * fs * 1.25, dy = max(0, (out.height - l.height) * 0.45)
            out.glyphs += l.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x + dx, y: $0.y + dy, char: w[$0.char], mid: $0.mid) }
            for (j, i) in w.enumerated() { out.carets[i] = CGPoint(x: l.carets[j].x + dx, y: l.carets[j].y + dy) }
            low = max(low, l.height + dy); if n == rows.count - 1, let e = l.carets.last, let i = w.last { out.carets[i + 1] = CGPoint(x: e.x + dx, y: e.y + dy) }
        }
        for i in out.carets.indices.dropFirst() where out.carets[i] == .zero { out.carets[i] = out.carets[i - 1] }
        if dot < chars.count {
            let who = Array(chars[(dot + 1)...]), lead = who.prefix { $0.isWhitespace }.count, q = min(28, fs * 0.34)
            let l = Layout.seg(Array(who.dropFirst(lead)), face: small, style: Layout.Style(size: q, pitch: q * 1.3, track: 1.16, top: 0, bottom: 9999)), dx = -(out.width - (out.width - wide) / 2 + fs * 0.05), dy = max(out.height * 0.45, min(out.height * 0.62, out.height - l.height - 8))
            out.glyphs += l.glyphs.map { PlacedGlyph(key: $0.key, font: $0.font, x: $0.x + dx, y: $0.y + dy, char: $0.char + dot + 1 + lead, mid: $0.mid) }
            for j in 0..<lead where dot + 1 + j < out.carets.count { out.carets[dot + 1 + j] = CGPoint(x: dx, y: dy) }
            for (j, c) in l.carets.enumerated() where dot + 1 + lead + j < out.carets.count { out.carets[dot + 1 + lead + j] = CGPoint(x: c.x + dx, y: c.y + dy) }
        }
        return out
    }

    /// 从第 n 行起排好的一段，放到册页的半开里去：一半满了接着写下一半。别的样子原样
    func settle(_ l: SegLayout, _ n: Int) -> SegLayout {
        guard form == .album else { return l }
        let x0 = x(0), y0 = y(n); var out = l
        func at(_ v: CGFloat) -> CGPoint { let c = max(0, Int((-v / pitch - 0.001).rounded(.down))); return CGPoint(x: x(n + c) + CGFloat(c) * pitch - x0, y: y(n + c) - y0) }
        // 字可以比一行宽出去一点，看它的光标在哪一行
        out.glyphs = l.glyphs.map { let d = at(l.carets[min($0.char, l.carets.count - 1)].x); return PlacedGlyph(key: $0.key, font: $0.font, x: $0.x + d.x, y: $0.y + d.y, char: $0.char, mid: $0.mid, picture: $0.picture, note: $0.note) }
        out.carets = l.carets.map { let d = at($0.x); return CGPoint(x: $0.x + d.x, y: $0.y + d.y) }
        out.blocks = l.blocks.map { let d = at(l.carets[min($0.char, l.carets.count - 1)].x); return PlacedBlock(char: $0.char, thing: $0.thing, rect: $0.rect.offsetBy(dx: d.x, dy: d.y)) }
        let last = n + max(1, Int((l.width / pitch).rounded())) - 1
        out.width = 402 + x0; out.height = y(last) - y0 + (last / leaf == n / leaf ? l.height : bottom - top)
        return out
    }
}
