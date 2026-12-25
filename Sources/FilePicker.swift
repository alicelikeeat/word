import UIKit
import UniformTypeIdentifiers

/// 打开系统的「文件」挑一个。让系统先复制一份给我们，不要就地打开：
/// 重新签名安装的 App 拿不到就地打开的凭证，文件会点了没反应
@MainActor
final class FilePicker: NSObject, UIDocumentPickerDelegate {
    private static let shared = FilePicker()
    private var done: ((URL) -> Void)?

    /// 什么都让点。是不是书，打开以后看内容再说。文件夹形式的 EPUB 要单独写上，不然是灰的
    static let books: [UTType] = [.item, .data, .content, .epub, .pdf, .plainText, .package, .archive] + ["org.idpf.epub-folder", "com.apple.ibooks.epub", "com.amazon.mobi8-ebook"].compactMap { UTType($0) }

    static func open(_ types: [UTType], then: @escaping (URL) -> Void) {
        guard let top = top() else { return }
        shared.done = then
        let p = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        p.delegate = shared; p.allowsMultipleSelection = false; p.shouldShowFileExtensions = true
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-samples") { p.directoryURL = .documentsDirectory }
        #endif
        top.present(p, animated: true)
    }

    private static func top() -> UIViewController? {
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        var v = (w.first(where: \.isKeyWindow) ?? w.first)?.rootViewController
        while let n = v?.presentedViewController, !n.isBeingDismissed { v = n }
        return v
    }

    func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { let f = done; done = nil; if let u = urls.first { f?(u) } }
    func documentPickerWasCancelled(_ c: UIDocumentPickerViewController) { done = nil }

    /// 直接放进「文件」App 里 Word 文件夹的书：不用选文件也能打开
    nonisolated static func nearby() -> [URL] {
        let exts: Set<String> = ["epub", "txt", "md", "markdown", "pdf", "docx", "odt", "rtf", "html", "htm", "webarchive", "mobi", "azw", "azw3", "prc"], docs = URL.documentsDirectory
        return ((try? FileManager.default.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .filter { exts.contains($0.pathExtension.lowercased()) && $0.lastPathComponent != Paper.draftFile.lastPathComponent }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// 系统复制给我们的那一份，读完就扔；别处的文件不碰
    nonisolated static func tidy(_ u: URL) {
        let p = u.resolvingSymlinksInPath().path
        for f in [FileManager.default.temporaryDirectory, URL.documentsDirectory.appending(path: "Inbox")] where p.hasPrefix(f.resolvingSymlinksInPath().path + "/") { try? FileManager.default.removeItem(at: u) }
    }

    #if DEBUG
    nonisolated static func samples(from: URL) {
        let fm = FileManager.default
        for u in (try? fm.contentsOfDirectory(at: from, includingPropertiesForKeys: nil)) ?? [] {
            let to = URL.documentsDirectory.appending(path: u.lastPathComponent)
            try? fm.removeItem(at: to); try? fm.copyItem(at: u, to: to)
        }
        // 再造一本文件夹形式的 EPUB
        if let z = try? Zip([UInt8](Data(contentsOf: from.appending(path: "f-epub3.epub")))) {
            let root = URL.documentsDirectory.appending(path: "s-folder.epub")
            try? fm.removeItem(at: root)
            for n in z.entries.keys where !n.hasSuffix("/") {
                let f = root.appending(path: n)
                try? fm.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
                if let d = try? z.read(n) { try? Data(d).write(to: f) }
            }
        }
    }
    #endif
}
