import SwiftUI
import UIKit
import CoreText

// 多重宇宙 = 字体 × 材质。加一种字体：把 ttf 放进 Fonts，再在 faces 里加一行。
// 加一种材料：在 Library 里放一个文件夹（material.json 加两张图），再写进 catalog.json。

struct Face: Identifiable, Hashable {
    let id: String
    let name: String
    /// 字体的 PostScript 名；空的用系统字体
    let ps: String
    /// 视觉大小修正：手写体的字面偏小
    let scale: CGFloat
    /// 长文读得下去
    var plain = false
    static let kai = "LXGWWenKaiGB-Medium"

    func font(_ size: CGFloat) -> UIFont {
        let s = size * scale
        switch ps {
        case "": return .systemFont(ofSize: s)
        case "rounded":
            let d = UIFont.systemFont(ofSize: s).fontDescriptor
            return UIFont(descriptor: d.withDesign(.rounded) ?? d, size: s)
        default:
            guard let f = UIFont(name: ps, size: s) else { return .systemFont(ofSize: s) }
            guard ps != Face.kai, ps != "NotoSerifSC-Medium" else { return f }
            // 手写体缺字时用楷书补，不要跳出一个黑体字
            let d = f.fontDescriptor.addingAttributes([.cascadeList: [UIFontDescriptor(name: Face.kai, size: s)]])
            return UIFont(descriptor: d, size: s)
        }
    }
}

/// 一种材料：从材质库的一份 material.json 读来。照片是实物的，每个数都标着是实测、推算还是估计
struct Material: Identifiable {
    /// 字怎么落上去：0 墨，1 泥金，2 绢上的墨，3 螺钿，4 新纸上的墨。和着色器里的编号一致
    enum Craft: Int { case ink = 0, gold, silk, shell, press }
    let id: String, name: String, craft: Craft
    let base: SIMD3<Float>, text: SIMD3<Float>, mine: SIMD3<Float>, note: SIMD3<Float>, painting: SIMD3<Float>
    let depth: Float, strength: Float
    /// 照片从哪里来
    let work: String, holder: String, license: String, url: String
    var dark: Bool { base.sum() < 240 / 255 }

    var craftName: String {
        switch craft { case .ink: "水墨"; case .gold: "泥金"; case .silk: "绢上写墨"; case .shell: "螺钿"; case .press: "新墨" }
    }

    /// 交给着色器的 5 个 float4
    var packed: [SIMD4<Float>] {
        [SIMD4(base, Float(craft.rawValue)), SIMD4(text, depth), SIMD4(mine, 0), SIMD4(note, dark ? 1 : 0), SIMD4(painting, strength)]
    }
    static func color(_ c: SIMD3<Float>) -> Color { Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)) }

    /// 读一份材质文件。缺了必要的几项就不认
    init?(folder: URL) {
        guard let d = try? Data(contentsOf: folder.appending(path: "material.json")),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], j["format"] as? String == "word-material",
              let id = j["id"] as? String, let name = j["name"] as? String, let look = j["look"] as? [String: Any] else { return nil }
        // 每个值可以直接写，也可以带着依据写成 {value, evidence, note}
        func value(_ k: String) -> Any? { (look[k] as? [String: Any])?["value"] ?? look[k] }
        func rgb(_ k: String) -> SIMD3<Float>? {
            guard let v = value(k) as? [NSNumber], v.count == 3 else { return nil }
            return SIMD3(v[0].floatValue, v[1].floatValue, v[2].floatValue) / 255
        }
        guard let base = rgb("base") else { return nil }
        let light = base.sum() >= 240 / 255
        self.id = id; self.name = name; self.base = base
        switch value("write_style") as? String { case "gold": craft = .gold; case "shell": craft = .shell; case "press": craft = .press; default: craft = value("wear") == nil ? .ink : .silk }
        text = rgb("text") ?? (light ? SIMD3(0.14, 0.13, 0.12) : SIMD3(0.80, 0.78, 0.72))
        mine = rgb("mine") ?? text
        note = rgb("note") ?? (light ? SIMD3(0.60, 0.16, 0.12) : SIMD3(0.80, 0.42, 0.34))
        painting = rgb("painting") ?? (light ? .zero : text * 0.8)
        depth = (value("depth") as? NSNumber)?.floatValue ?? 0.95
        strength = (value("painting_strength") as? NSNumber)?.floatValue ?? 1
        let s = j["source"] as? [String: Any]
        work = s?["work"] as? String ?? ""; holder = s?["name"] as? String ?? ""
        license = s?["license"] as? String ?? ""; url = s?["url"] as? String ?? ""
    }
}

/// 材质库：装在 App 里的一个文件夹，目录在 catalog.json
enum Library {
    static let folder = Bundle.main.bundleURL.appending(path: "Library")
    static func load() -> [Material] {
        guard let d = try? Data(contentsOf: folder.appending(path: "catalog.json")),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let list = j["materials"] as? [[String: Any]] else { return [] }
        return list.compactMap { ($0["id"] as? String).flatMap { Material(folder: folder.appending(path: $0)) } }
    }
}

/// 一篇东西摊开来是什么样子
enum Form: String, CaseIterable, Identifiable {
    case scroll, page, sutra, bound
    var id: String { rawValue }
    var name: String { switch self { case .scroll: "手卷"; case .page: "白页"; case .sutra: "磁青经"; case .bound: "线装书" } }
    var hint: String {
        switch self {
        case .scroll: "竖排，左右滑，字写在画里"
        case .page: "横排，上下滑，大题目，最好读"
        case .sutra: "竖排，银栏金字，自己写的是银"
        case .bound: "竖排，木板边栏，朱笔批在书眉"
        }
    }
    /// 换成这种样子时，先配上最合适的字和纸
    var dress: (face: String, material: String) {
        switch self {
        case .scroll: ("mashan", "paper-old"); case .page: ("song", "paper-new")
        case .sutra: ("mashan", "indigo-gold"); case .bound: ("song", "paper-book")
        }
    }
    /// 横着写，往下翻
    var flat: Bool { self == .page }
}

struct Universe: Codable, Hashable {
    var face = "mashan"
    var material = "paper-old"
    /// 旧文件里没有这一项，就是手卷
    var form: String?
    var shape: Form {
        get { form.flatMap(Form.init) ?? .scroll }
        set { form = newValue.rawValue }
    }
}

enum Multiverse {
    static let faces: [Face] = [
        Face(id: "song", name: "宋体", ps: "NotoSerifSC-Medium", scale: 1, plain: true),
        Face(id: "kai", name: "楷书", ps: Face.kai, scale: 1.02, plain: true),
        Face(id: "hei", name: "苹方", ps: "", scale: 0.95, plain: true),
        Face(id: "round", name: "圆体", ps: "rounded", scale: 0.95, plain: true),
        Face(id: "mashan", name: "马善政毛笔", ps: "MaShanZheng-Regular", scale: 1.12),
        Face(id: "zhimang", name: "志莽行书", ps: "ZhiMangXing-Regular", scale: 1.16),
        Face(id: "liujian", name: "流江毛草", ps: "LiuJianMaoCao-Regular", scale: 1.16),
        Face(id: "longcang", name: "龙藏体", ps: "LongCang-Regular", scale: 1.14),
        Face(id: "xiaowei", name: "小薇体", ps: "ZCOOLXiaoWei-Regular", scale: 1.02),
        Face(id: "kuaile", name: "快乐体", ps: "ZCOOLKuaiLe-Regular", scale: 1.02),
        Face(id: "huangyou", name: "庆科黄油体", ps: "ZCOOLQingKeHuangYou-Regular", scale: 1.06),
        Face(id: "lubri", name: "滑油字", ps: "WDXLLubrifontSC-Regular", scale: 1.06),
        Face(id: "marker", name: "霞鹜漫黑", ps: "LXGWMarkerGothic-Regular", scale: 1)
    ]

    static let materials = Library.load()

    /// 0.4 以前的材料，换成实物里最接近的一种
    static let moved = ["book": "paper-new", "xuan": "paper-new", "gold": "indigo-gold", "stone": "lacquer-shell", "brass": "silk", "lacquer": "lacquer-shell", "diamond": "lacquer-shell",
                        "plain": "paper-new", "ink": "paper-new", "jade": "silk", "lava": "silk", "night": "indigo-gold", "silver": "indigo-gold", "cinnabar": "silk",
                        "porcelain": "paper-new", "neon": "lacquer-shell", "ice": "indigo-gold", "amethyst": "lacquer-shell", "aurora": "lacquer-shell"]

    static func face(_ id: String) -> Face { faces.first { $0.id == id } ?? faces[0] }
    static func materialIndex(_ id: String) -> Int { materials.firstIndex { $0.id == moved[id] ?? id } ?? 0 }
    static func material(_ id: String) -> Material { materials[materialIndex(id)] }

    /// 一段字该用什么字体：题目和你写的字，选什么就是什么；
    /// 书的正文要读得下去，行草、美术字换成楷书；AI 的批注一律小楷
    static func face(for ink: Ink, in st: Stream) -> Face {
        let f = face(st.universe.face)
        switch ink {
        case .title, .mine: return f
        case .ai: return face("kai")
        case .print: return f.plain ? f : face("kai")
        }
    }

    static func random(not u: Universe) -> Universe {
        var n = u
        while n.face == u.face || n.material == (moved[u.material] ?? u.material) {
            n = Universe(face: faces.randomElement()!.id, material: materials.randomElement()!.id, form: u.form)
        }
        return n
    }

    static func registerFonts() {
        let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        for u in urls { CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil) }
    }
}
