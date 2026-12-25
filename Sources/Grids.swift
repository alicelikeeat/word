import UIKit
import CoreText

/// 给文字中间的小图留空位
final class Gap {
    let width: CGFloat, size: CGFloat
    private init(_ w: CGFloat, _ s: CGFloat) { width = w; size = s }
    static func of(_ w: CGFloat, _ s: CGFloat) -> CTRunDelegate {
        var c = CTRunDelegateCallbacks(version: kCTRunDelegateCurrentVersion, dealloc: { Unmanaged<Gap>.fromOpaque($0).release() },
                                       getAscent: { Unmanaged<Gap>.fromOpaque($0).takeUnretainedValue().size * 0.86 }, getDescent: { Unmanaged<Gap>.fromOpaque($0).takeUnretainedValue().size * 0.14 },
                                       getWidth: { Unmanaged<Gap>.fromOpaque($0).takeUnretainedValue().width })
        return CTRunDelegateCreate(&c, Unmanaged.passRetained(Gap(w, s)).toOpaque())!
    }
}

/// 表格：量好每一格，画成一块。放不了的音频、打不开的图，也画成只有一格的表，说明这里原来有什么
enum Grids {
    struct Shape { var cols: [CGFloat], rows: [CGFloat]; var size: CGSize { CGSize(width: cols.reduce(0, +) + 1, height: rows.reduce(0, +) + 1) } }
    private static let pad = CGSize(width: 10, height: 7), type: CGFloat = 16

    static func cells(_ t: Thing) -> [[String]] { t.rows ?? [[t.kind == .media ? "这里原来有\(t.text)" : "这里有一张图，打不开" + (t.text.isEmpty ? "" : "：\(t.text)")]] }

    private static func words(_ s: String, _ face: Face, _ color: UIColor, bold: Bool) -> NSAttributedString {
        let p = NSMutableParagraphStyle(); p.lineSpacing = 3
        var a: [NSAttributedString.Key: Any] = [.font: face.font(type), .foregroundColor: color, .paragraphStyle: p]
        if bold { a[.strokeWidth] = -3.4; a[.strokeColor] = color }
        return NSAttributedString(string: s, attributes: a)
    }

    static func measure(_ t: Thing, _ face: Face) -> Shape {
        let rows = cells(t), n = rows.map(\.count).max() ?? 1
        var cols = [CGFloat](repeating: 24, count: n), high: [CGFloat] = []
        for (r, row) in rows.enumerated() { for (c, s) in row.enumerated() { cols[c] = max(cols[c], min(190, words(s, face, .black, bold: r == 0 && rows.count > 1).size().width.rounded(.up) + 1)) } }
        for (r, row) in rows.enumerated() {
            high.append(row.enumerated().map { c, s in words(s.isEmpty ? " " : s, face, .black, bold: r == 0 && rows.count > 1).boundingRect(with: CGSize(width: cols[c], height: 4000), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height.rounded(.up) + pad.height * 2 }.max() ?? 30)
        }
        return Shape(cols: cols.map { $0 + pad.width * 2 }, rows: high)
    }

    static func draw(_ t: Thing, _ face: Face, _ color: UIColor, scale: CGFloat = 3) -> UIImage {
        let m = measure(t, face), rows = cells(t), f = UIGraphicsImageRendererFormat()
        f.scale = min(scale, 4000 / max(1, max(m.size.width, m.size.height))); f.opaque = false
        return UIGraphicsImageRenderer(size: m.size, format: f).image { x in
            let c = x.cgContext
            c.setStrokeColor(color.withAlphaComponent(0.55).cgColor)
            var y: CGFloat = 0.5
            for (r, row) in rows.enumerated() {
                var left: CGFloat = 0.5
                for (i, s) in row.enumerated() {
                    words(s, face, color, bold: r == 0 && rows.count > 1).draw(with: CGRect(x: left + pad.width, y: y + pad.height, width: m.cols[i] - pad.width * 2 + 1, height: m.rows[r]), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                    left += m.cols[i]
                }
                y += m.rows[r]
                if r < rows.count - 1 { c.setLineWidth(r == 0 ? 0.9 : 0.4); c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: m.size.width, y: y)); c.strokePath() }
            }
            // 上下两道粗线，中间不画竖线：书上的表多是这样
            c.setLineWidth(rows.count > 1 ? 1.4 : 0.7)
            for y in [0.7, m.size.height - 0.7] { c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: m.size.width, y: y)); c.strokePath() }
        }
    }
}
