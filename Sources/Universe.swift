import SwiftUI
import UIKit
import CoreText

// 多重宇宙 = 字体 × 材质。加一种字体：把 ttf 放进 Fonts，再在 faces 里加一行。
// 加一种材料：把两张纹理放进 Matter，在 materials 里加一行。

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

/// 一种真的材料，和它自己的工艺。纹理在 Matter 文件夹里，颜色在这里。
struct Material: Identifiable {
    let id: String, name: String, craft: String
    /// 工艺：0 铅印、1 水墨、2 泥金、3 刻石、4 写绢、5 蚀铜、6 螺钿、7 碎钻、8 白墨
    let kind: Int
    /// 用第几张纹理
    let slice: Int
    let paper: UInt32, ink: UInt32, title: UInt32, mine: UInt32, ai: UInt32
    let relief: Float, tone: Float
    var dark = false
    var thick: Float = 1
    var torn: Float = 0

    /// 交给着色器的 6 个 float4，颜色先换算成光的强弱
    var packed: [SIMD4<Float>] {
        func c(_ h: UInt32, _ w: Float) -> SIMD4<Float> {
            func l(_ s: UInt32) -> Float { let v = Float(h >> s & 255) / 255; return v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4) }
            return SIMD4(l(16), l(8), l(0), w)
        }
        return [c(paper, Float(kind)), c(ink, relief), c(mine, tone), c(ai, dark ? 1 : 0), c(title, Float(slice)), SIMD4(torn, thick, 0, 0)]
    }
    static func color(_ h: UInt32) -> Color {
        Color(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255)
    }
}

struct Universe: Codable, Hashable {
    var face = "song"
    var material = "book"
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

    static let materials: [Material] = [
        Material(id: "book", name: "书纸", craft: "铅印", kind: 0, slice: 0, paper: 0xF4ECDB, ink: 0x1A1715, title: 0x141210, mine: 0x1D3F78, ai: 0x0A6A74, relief: 0.152, tone: 0.0088),
        Material(id: "xuan", name: "生宣", craft: "水墨", kind: 1, slice: 1, paper: 0xF3EEDF, ink: 0x15171B, title: 0x15171B, mine: 0xA8291C, ai: 0x1F5C6B, relief: 0.238, tone: 0.011, torn: 1),
        Material(id: "gold", name: "磁青纸", craft: "泥金", kind: 2, slice: 2, paper: 0x182541, ink: 0xE8B04A, title: 0xE8B04A, mine: 0xE4E2DA, ai: 0x8FD8C8, relief: 0.213, tone: 0.0708, dark: true),
        Material(id: "stone", name: "青石", craft: "刻字", kind: 3, slice: 3, paper: 0x40484B, ink: 0xF0EFE8, title: 0xF0EFE8, mine: 0xF7CF74, ai: 0x9BDCD0, relief: 0.19, tone: 0.109, dark: true, thick: 1.8),
        Material(id: "silk", name: "绢", craft: "墨与朱砂", kind: 4, slice: 4, paper: 0xDACDB2, ink: 0x120E0C, title: 0x120E0C, mine: 0x8A1D12, ai: 0x1F5F58, relief: 0.553, tone: 0.0351),
        Material(id: "brass", name: "黄铜", craft: "蚀刻", kind: 5, slice: 5, paper: 0xB8975C, ink: 0x17110B, title: 0x17110B, mine: 0x5A1712, ai: 0x0E3B3E, relief: 0.125, tone: 0.0349, thick: 1.25),
        Material(id: "lacquer", name: "黑漆", craft: "螺钿", kind: 6, slice: 6, paper: 0x17100E, ink: 0xDCDCD6, title: 0xDCDCD6, mine: 0xE2B65C, ai: 0x7FD0C4, relief: 0.125, tone: 0.06, dark: true, thick: 1.25),
        Material(id: "diamond", name: "黑卡纸", craft: "碎钻", kind: 7, slice: 7, paper: 0x1D1D1F, ink: 0xE9ECEF, title: 0xE9ECEF, mine: 0x8FC2E8, ai: 0x8FF0D8, relief: 0.278, tone: 0.0968, dark: true)
    ]

    /// 深色模式下的书纸：黑纸，浅墨
    static let bookDark = Material(id: "book", name: "书纸", craft: "白墨", kind: 8, slice: 7, paper: 0x1B1A18, ink: 0xE4DCCD, title: 0xEDE5D6, mine: 0x9DBBEA, ai: 0x7FD0C4, relief: 0.278, tone: 0.0968, dark: true)

    /// 0.3 以前的宇宙，换成最接近的真材料
    static let moved = ["plain": "book", "ink": "xuan", "jade": "silk", "lava": "brass", "night": "stone", "silver": "stone", "cinnabar": "silk",
                        "porcelain": "xuan", "neon": "lacquer", "ice": "stone", "amethyst": "diamond", "aurora": "lacquer"]

    static func face(_ id: String) -> Face { faces.first { $0.id == id } ?? faces[0] }
    static func materialIndex(_ id: String) -> Int { materials.firstIndex { $0.id == moved[id] ?? id } ?? 0 }

    /// 一段字该用什么字体：题目和你自己的纸，选什么就是什么；
    /// 书的正文要读得下去，行草、美术字只用在题目上，正文换成楷书
    static func face(for ink: Ink, in st: Stream) -> Face {
        let f = face(st.universe.face)
        switch ink {
        case .title: return f
        case .mine, .ai: return st.mine ? f : face("kai")
        case .print: return f.plain ? f : face("kai")
        }
    }

    static func random(not u: Universe) -> Universe {
        var n = u
        while n.face == u.face || n.material == u.material {
            n = Universe(face: faces.randomElement()!.id, material: materials.randomElement()!.id)
        }
        return n
    }

    static func registerFonts() {
        let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        for u in urls { CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil) }
    }
}
