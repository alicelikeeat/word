import CoreGraphics
import Foundation
import PDFKit
import UIKit
import Vision

/// PDF：有文字层就直接取；扫描的一页页认字，全在手机里做
enum Pdf {
    static func open(_ d: Data, name: String, _ tell: @escaping @Sendable (String) -> Void) async throws -> Draft {
        guard let doc = PDFDocument(data: d) else { throw Unreadable.broken }
        guard !doc.isLocked else { throw Unreadable("这个 PDF 有密码，先去掉密码再放进来") }
        guard doc.pageCount > 0 else { throw Unreadable.empty }
        // 先抽几页看看有没有文字层
        let n = doc.pageCount, probe = Set(stride(from: 0, to: n, by: max(1, n / 12)))
        let texts = probe.map { (doc.page(at: $0)?.string ?? "").filter { !$0.isWhitespace }.count }
        let scanned = texts.filter { $0 > 20 }.count * 3 < texts.count
        var pages: [[String]] = []
        for i in 0..<n {
            try Task.checkCancellation()
            if scanned || i % 40 == 0 { tell(scanned ? "正在认字，第 \(i + 1) 页，共 \(n) 页" : "正在读第 \(i + 1) 页，共 \(n) 页"); await Task.yield() }
            guard let p = doc.page(at: i) else { continue }
            pages.append(try autoreleasepool { scanned ? try see(p) : lines(p) })
        }
        var b = Reader.pages(pages, Reader.stem(name))
        if scanned { b.kind = "扫描的 PDF"; b.notice = "字是从图上认出来的，会有认错的" }
        if let t = (doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String).map({ Tidy.trim($0) }), t.count > 1, t.count < 40, !t.lowercased().contains("microsoft"), !t.contains("."), b.title.allSatisfy({ $0.isASCII }) { b.title = t }
        guard b.count > 0 else { throw Unreadable.empty }
        return b
    }

    /// 一行行取出来；行首缩进多少，写成行首的空格
    private static func lines(_ p: PDFPage) -> [String] {
        guard let all = p.selection(for: p.bounds(for: .cropBox)) else { return [] }
        let ls = all.selectionsByLine().compactMap { s -> (String, CGRect)? in
            let t = (s.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : (t, s.bounds(for: p))
        }
        return indent(ls)
    }

    /// 左边界取多数行开头的地方；比它靠右一个字以上的，是一段的开头
    private static func indent(_ ls: [(String, CGRect)]) -> [String] {
        guard ls.count > 1 else { return ls.map(\.0) }
        let xs = ls.map(\.1.minX).sorted(), size = ls.map(\.1.height).sorted()[ls.count / 2] * 0.8
        let left = xs.first { x in xs.filter { abs($0 - x) < size * 0.6 }.count * 5 >= ls.count } ?? xs[0]
        return ls.map { t, r in r.minX > left + size * 1.1 && r.minX < left + size * 3.6 ? "　　" + t : t }
    }

    private static func see(_ p: PDFPage) throws -> [String] {
        let b = p.bounds(for: .cropBox), k = min(3, 2200 / max(b.width, b.height, 1))
        guard let img = p.thumbnail(of: CGSize(width: b.width * k, height: b.height * k), for: .cropBox).cgImage else { return [] }
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        r.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        r.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: img).perform([r])
        let h = CGFloat(img.height), w = CGFloat(img.width)
        let ls = (r.results ?? []).compactMap { o in o.topCandidates(1).first.map { ($0.string, CGRect(x: o.boundingBox.minX * w, y: (1 - o.boundingBox.maxY) * h, width: o.boundingBox.width * w, height: o.boundingBox.height * h)) } }
        return indent(ls.sorted { abs($0.1.midY - $1.1.midY) > min($0.1.height, $1.1.height) * 0.5 ? $0.1.midY < $1.1.midY : $0.1.minX < $1.1.minX })
    }
}
