import AppIntents
import CoreText
import UIKit

// 开放给别的 App：快捷指令里能列出材质、导出、收进来、用某种材质排一段字。都在手机上做，不用服务器。

struct MaterialEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "材质"
    static let defaultQuery = Query()
    let id: String
    @Property(title: "名字") var name: String
    @Property(title: "出处") var credit: String
    @Property(title: "许可") var license: String
    @Property(title: "自己加的") var own: Bool
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(credit)") }

    init(_ m: Material) { id = m.id; name = m.name; credit = m.credit; license = m.license; own = m.own }

    struct Query: EntityQuery, EnumerableEntityQuery {
        func entities(for ids: [String]) async throws -> [MaterialEntity] { try await allEntities().filter { ids.contains($0.id) } }
        func allEntities() async throws -> [MaterialEntity] { Library.load().map(MaterialEntity.init) }
        func suggestedEntities() async throws -> [MaterialEntity] { try await allEntities() }
    }
}

struct ListMaterials: AppIntent {
    static let title: LocalizedStringResource = "列出材质"
    static let description = IntentDescription("给出 Word 材质库里的每一份：名字、出处、许可。")
    func perform() async throws -> some IntentResult & ReturnsValue<[MaterialEntity]> { .result(value: Library.load().map(MaterialEntity.init)) }
}

struct ExportMaterial: AppIntent {
    static let title: LocalizedStringResource = "导出材质"
    static let description = IntentDescription("把一份材质存成 .wordmaterial 文件。里面是 JSON，颜色、写法、两张图都在。")
    @Parameter(title: "材质") var material: MaterialEntity
    static var parameterSummary: some ParameterSummary { Summary("导出 \(\.$material)") }
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        guard let m = Library.load().first(where: { $0.id == material.id }) else { throw Parcel.Trouble.notMaterial }
        return .result(value: IntentFile(data: try Parcel.pack(m.folder), filename: m.name + ".wordmaterial", type: .wordMaterial))
    }
}

struct ImportMaterial: AppIntent {
    static let title: LocalizedStringResource = "收进材质"
    static let description = IntentDescription("把一张图或者一个 .wordmaterial 文件放进 Word 的材质库。")
    @Parameter(title: "文件", supportedContentTypes: [.data]) var file: IntentFile
    @Parameter(title: "名字", default: "我的纸") var name: String
    static var parameterSummary: some ParameterSummary { Summary("把 \(\.$file) 收进材质库，叫 \(\.$name)") }
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<MaterialEntity> {
        let d = file.data, id: String
        if let p = try? Parcel.open(d) { id = try Library.add(p.card, base: p.base, height: p.height) }
        else {
            let i = try Maker.read(d)
            guard let m = await Task.detached(operation: { Maker.make(i) }).value else { throw Parcel.Trouble.picture }
            id = try Library.add(Maker.card(id: "", name: String(name.prefix(8)), craft: Maker.light(m.color / 255) < 0.179 ? .gold : .ink, color: m.color, source: "快捷指令"), base: m.base, height: m.height)
        }
        return .result(value: MaterialEntity(Multiverse.material(id)))
    }
}

struct SetInMaterial: AppIntent {
    static let title: LocalizedStringResource = "用材质排一段字"
    static let description = IntentDescription("把一段字竖排在选好的材质上，给出一张图。")
    @Parameter(title: "字", inputOptions: String.IntentInputOptions(multiline: true)) var text: String
    @Parameter(title: "材质") var material: MaterialEntity
    static var parameterSummary: some ParameterSummary { Summary("把 \(\.$text) 排在 \(\.$material) 上") }
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        guard let m = Library.load().first(where: { $0.id == material.id }), let d = Poster.png(text, on: m) else { throw Parcel.Trouble.picture }
        return .result(value: IntentFile(data: d, filename: "排好的字.png", type: .png))
    }
}

/// 一张 3:4 的图：材质铺底，字从右往左竖着排，多了就缩小
enum Poster {
    static func png(_ text: String, on m: Material) -> Data? {
        guard let base = Photos.image(m.folder.appending(path: "base.jpg")) else { return nil }
        let chars = Array(String(text.prefix(2000))), face = Multiverse.face("kai"), room = CGSize(width: 1536 - 300, height: 2048 - 340)
        var size: CGFloat = 150, l = SegLayout()
        repeat {
            l = Layout.seg(chars, face: face, style: Layout.Style(size: size, pitch: size * 1.6, track: 1.1, top: 0, bottom: room.height))
            size *= 0.92
        } while l.width > room.width && size > 18
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 1536, height: 2048), format: f).pngData { r in
            let c = r.cgContext, x0 = 1536 - (1536 - l.width) / 2, y0: CGFloat = 170
            UIImage(cgImage: base).draw(in: CGRect(x: 0, y: 0, width: 1536, height: 2048))
            // 浅底上的墨是盖上去再透出纸纹的，深底上的金直接盖
            c.textMatrix = .identity
            if !m.dark { c.setBlendMode(.multiply) }
            c.setFillColor(CGColor(srgbRed: CGFloat(m.text.x), green: CGFloat(m.text.y), blue: CGFloat(m.text.z), alpha: CGFloat(m.depth)))
            for g in l.glyphs {
                c.saveGState()
                c.translateBy(x: x0 + g.x, y: y0 + g.y)
                c.scaleBy(x: 1, y: -1)
                if g.key.turned { c.rotate(by: -.pi / 2) }
                var one = g.key.glyph, at = CGPoint(x: -g.mid.x, y: -g.mid.y)
                CTFontDrawGlyphs(g.font, &one, &at, 1, c)
                c.restoreGState()
            }
        }
    }
}

struct WordShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ListMaterials(), phrases: ["\(.applicationName) 里有哪些材质"], shortTitle: "列出材质", systemImageName: "square.stack")
    }
}
