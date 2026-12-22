import SwiftUI
import UIKit
import CoreText

// 多重宇宙 = 字体 × 材质。加一种字体：把 ttf 放进 Fonts，再在 faces 里加一行。
// 加一种材质：在 materials 里加一行数据，不用写新的着色器。

struct Face: Identifiable, Hashable {
    let id: String
    let name: String
    /// 字体的 PostScript 名；空的用系统字体
    let ps: String
    /// 视觉大小修正：手写体的字面偏小
    let scale: CGFloat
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

struct Material: Identifiable {
    let id: String
    let name: String
    let base: UInt32, light: UInt32, mine: UInt32, ai: UInt32
    let paper: UInt32, paper2: UInt32
    var metal: Float = 0      // 金属明暗
    var facet: Float = 0      // 切面
    var bleed: Float = 0      // 晕染
    var sparkle: Float = 0    // 闪点
    var glow: Float = 0       // 发光
    var rainbow: Float = 0    // 色散
    var liquid: Float = 1     // 液体有多软
    var stars: Float = 0      // 底下的星
    var grain: Float = 0      // 纸纹
    // 水底的两种光色：玻璃要有东西可折，质感才出得来
    var deepA: UInt32 = 0xBFDDF5, deepB: UInt32 = 0xF7D3C4

    /// 交给着色器的 10 个 float4
    var packed: [SIMD4<Float>] {
        func c(_ h: UInt32, _ w: Float) -> SIMD4<Float> {
            SIMD4(Float(h >> 16 & 255) / 255, Float(h >> 8 & 255) / 255, Float(h & 255) / 255, w)
        }
        return [c(base, metal), c(light, facet), c(mine, bleed), c(ai, sparkle),
                c(paper, glow), c(paper2, rainbow), SIMD4(liquid, stars, grain, dark ? 1 : 0), .zero, c(deepA, 0), c(deepB, 0)]
    }
    var dark: Bool { (paper >> 8 & 255) < 110 }
    static func color(_ h: UInt32) -> Color {
        Color(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255)
    }
}

struct Universe: Codable, Hashable {
    var face = "song"
    var material = "plain"
}

enum Multiverse {
    static let faces: [Face] = [
        Face(id: "song", name: "宋体", ps: "NotoSerifSC-Medium", scale: 1),
        Face(id: "kai", name: "楷书", ps: Face.kai, scale: 1.02),
        Face(id: "hei", name: "苹方", ps: "", scale: 0.95),
        Face(id: "round", name: "圆体", ps: "rounded", scale: 0.95),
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
        Material(id: "plain", name: "素墨", base: 0x17120F, light: 0x17120F, mine: 0xBD2F1C, ai: 0x0A6A74, paper: 0xF6F9FC, paper2: 0xDCE7F0, deepA: 0xA9D3F5, deepB: 0xF9CDBB),
        Material(id: "ink", name: "水墨", base: 0x1B1D20, light: 0x6C7278, mine: 0xA83224, ai: 0x1F5C6B, paper: 0xF6F4EE, paper2: 0xD9DAD6, bleed: 1, liquid: 1.5, grain: 1, deepA: 0xA3B1B5, deepB: 0xEBDFC6),
        Material(id: "gold", name: "鎏金", base: 0xC8942E, light: 0xFFF3C4, mine: 0xD9704A, ai: 0x7FD6C2, paper: 0x17110C, paper2: 0x3A2A16, metal: 1, sparkle: 0.35, glow: 0.25, liquid: 0.7, deepA: 0x8A5716, deepB: 0x34110A),
        Material(id: "diamond", name: "钻石", base: 0xBFD9EE, light: 0xFFFFFF, mine: 0xF3A6C4, ai: 0x8FF0D8, paper: 0x0B1020, paper2: 0x27375C, metal: 0.35, facet: 1, sparkle: 1, glow: 0.3, rainbow: 0.8, liquid: 0.5, deepA: 0x2F62B4, deepB: 0x5D3A9C),
        Material(id: "jade", name: "琉璃", base: 0x0E7A5C, light: 0x63C7A4, mine: 0xC2502E, ai: 0x2C6BC4, paper: 0xF1F8F4, paper2: 0xBFE3D5, metal: 0.55, rainbow: 0.25, liquid: 1.2, deepA: 0x7FD6B6, deepB: 0xDDF2C4),
        Material(id: "lava", name: "熔岩", base: 0xFF6A1F, light: 0xFFE9A0, mine: 0xFFC23D, ai: 0x7BE0FF, paper: 0x160806, paper2: 0x5A1608, metal: 0.4, bleed: 0.35, glow: 1, liquid: 1.7, grain: 0.5, deepA: 0xB8400E, deepB: 0x420A22),
        Material(id: "night", name: "星夜", base: 0xDCE6FF, light: 0xFFFFFF, mine: 0xFFB58A, ai: 0x8DF2E0, paper: 0x070B1F, paper2: 0x23306B, sparkle: 0.3, glow: 0.7, liquid: 1.1, stars: 1, deepA: 0x2F45AE, deepB: 0x632C86),
        Material(id: "silver", name: "白银", base: 0xA9B2BC, light: 0xFFFFFF, mine: 0xE08B7A, ai: 0x7FD0E0, paper: 0x15181C, paper2: 0x353C45, metal: 1, sparkle: 0.3, glow: 0.15, liquid: 0.8, deepA: 0x65768A, deepB: 0x222E3A),
        Material(id: "cinnabar", name: "朱砂", base: 0xB3261A, light: 0xE0705A, mine: 0x1C1A18, ai: 0x1F6B63, paper: 0xF7EFDF, paper2: 0xE2CFA8, bleed: 0.55, liquid: 1.2, grain: 0.8, deepA: 0xF2C48F, deepB: 0xEBA08C),
        Material(id: "porcelain", name: "青花", base: 0x1D3F94, light: 0x5D86D6, mine: 0xB4382A, ai: 0x0F7A6A, paper: 0xF5F9FC, paper2: 0xD3E1EF, metal: 0.35, bleed: 0.35, liquid: 1, deepA: 0x9CBCEB, deepB: 0xE9F0F8),
        Material(id: "neon", name: "霓虹", base: 0xFF4FC3, light: 0xFFE3F6, mine: 0x5CF2FF, ai: 0xC6FF5E, paper: 0x0D0614, paper2: 0x34104A, metal: 0.25, glow: 1, liquid: 1.3, deepA: 0x8522B8, deepB: 0x0E659A),
        Material(id: "ice", name: "寒冰", base: 0x2F7FA8, light: 0x7FC4E2, mine: 0xC04A5E, ai: 0x4A55B8, paper: 0xEDF7FB, paper2: 0xB9DCEB, metal: 0.4, facet: 0.55, rainbow: 0.2, liquid: 0.4, deepA: 0x8ECFEE, deepB: 0xD5DFFA),
        Material(id: "amethyst", name: "紫晶", base: 0xB48CFF, light: 0xF3E8FF, mine: 0xFFB36B, ai: 0x86F0D0, paper: 0x140A26, paper2: 0x3B2168, metal: 0.4, facet: 0.8, sparkle: 0.6, glow: 0.45, rainbow: 0.35, liquid: 0.7, deepA: 0x7240CC, deepB: 0xA03C90),
        Material(id: "aurora", name: "极光", base: 0x7DF5C1, light: 0xE6FFF5, mine: 0xFFA3D1, ai: 0x9DB8FF, paper: 0x04141A, paper2: 0x0F5A55, sparkle: 0.2, glow: 0.8, rainbow: 0.5, liquid: 1.6, stars: 0.6, deepA: 0x1FA580, deepB: 0x3B42B2)
    ]

    /// 深色模式下的素墨
    static let plainDark = Material(id: "plain", name: "素墨", base: 0xEDE8E0, light: 0xEDE8E0, mine: 0xFF8A6B, ai: 0x74D6D9, paper: 0x101214, paper2: 0x22282B, deepA: 0x22456E, deepB: 0x5A3350)

    static func face(_ id: String) -> Face { faces.first { $0.id == id } ?? faces[0] }
    static func materialIndex(_ id: String) -> Int { materials.firstIndex { $0.id == id } ?? 0 }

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
