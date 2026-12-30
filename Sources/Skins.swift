import Foundation
import simd

/// 字自己的材质：一门手艺，加上它的颜色。和底分开挑，哪种底都能配。
/// 大字照那门手艺一笔一笔做出来，正文的小字只取它的颜色，读得清楚
struct Skin: Identifiable, Hashable {
    let id: String, name: String
    /// 哪一门手艺，和着色器里的编号一致
    let craft: Int
    /// 线性光里的两个颜色
    let c1: SIMD3<Float>, c2: SIMD3<Float>
    /// 小字想用的颜色；自己写的那一种。读不清时会自动调到读得清
    let text: SIMD3<Float>, mine: SIMD3<Float>
    let hint: String
    /// 上面有钻石
    var stone: Bool { (15...17).contains(craft) }
    /// 落笔以后几秒静下来
    var lasts: Float { [24: 9.5, 22: 8, 19: 8, 20: 7.5, 21: 5.8, 14: 5.5, 16: 5.5, 17: 5.5, 11: 4.6, 3: 4.5, 4: 4.5, 0: 4, 7: 4, 12: 3.6][craft] ?? 3 }
    /// 字的四周也跟着变的：笔画要再盖一遍，别让旁边那个字的焦痕压住
    var spills: Bool { [20, 21, 22, 24].contains(craft) }

    private static func lin(_ r: Float, _ g: Float, _ b: Float) -> SIMD3<Float> { SIMD3(powf(r / 255, 2.2), powf(g / 255, 2.2), powf(b / 255, 2.2)) }
    private static func rgb(_ r: Float, _ g: Float, _ b: Float) -> SIMD3<Float> { SIMD3(r, g, b) / 255 }
    private static let gold = SIMD3<Float>(1, 0.755, 0.32), silver = SIMD3<Float>(0.93, 0.92, 0.88)
    private static let goldText = rgb(238, 200, 120), silverText = rgb(222, 224, 226), black = rgb(30, 28, 27)

    static let all: [Skin] = [
        Skin(id: "gold", name: "足金", craft: 14, c1: gold, c2: .zero, text: goldText, mine: silverText, hint: "浇铸的足金，磨圆抛光"),
        Skin(id: "inlaid", name: "嵌金", craft: 25, c1: gold, c2: .zero, text: goldText, mine: silverText, hint: "金片平平地嵌进去，磨得和漆一样平"),
        Skin(id: "molten", name: "熔金", craft: 24, c1: gold, c2: .zero, text: goldText, mine: silverText, hint: "化开的金子写上去，纸烧焦一圈"),
        Skin(id: "leaf", name: "贴金箔", craft: 21, c1: gold, c2: .zero, text: goldText, mine: silverText, hint: "刷一层胶，贴金箔，再扫掉多余的"),
        Skin(id: "diamond", name: "整块钻石", craft: 15, c1: silver, c2: .zero, text: rgb(230, 236, 244), mine: goldText, hint: "每一笔是一整块切好的钻石"),
        Skin(id: "solitaire", name: "点一颗钻", craft: 16, c1: gold, c2: .zero, text: goldText, mine: silverText, hint: "足金的字，只镶一颗圆钻"),
        Skin(id: "baguette", name: "镶一列钻", craft: 17, c1: gold, c2: .zero, text: goldText, mine: silverText, hint: "足金的字，最长的一笔镶一列长方钻"),
        Skin(id: "inlay", name: "错金", craft: 0, c1: gold, c2: .zero, text: goldText, mine: silverText, hint: "金嵌进槽里，再磨平"),
        Skin(id: "engraved-gold", name: "刻了填金", craft: 7, c1: gold, c2: .zero, text: goldText, mine: silverText, hint: "刻下去，槽里填金"),
        Skin(id: "patina", name: "铜锈", craft: 19, c1: SIMD3(0.98, 0.60, 0.26), c2: .zero, text: rgb(70, 120, 100), mine: goldText, hint: "铸铜长了绿锈，手指能擦亮"),
        Skin(id: "goldpaint", name: "泥金", craft: 5, c1: gold, c2: .zero, text: goldText, mine: silverText, hint: "金箔研成泥，用笔写"),
        Skin(id: "silverpaint", name: "泥银", craft: 5, c1: silver, c2: .zero, text: silverText, mine: goldText, hint: "银箔研成泥，用笔写"),
        Skin(id: "ink", name: "焦墨", craft: 3, c1: .zero, c2: .zero, text: black, mine: rgb(150, 40, 30), hint: "最浓的墨，写到后面发枯"),
        Skin(id: "wash", name: "洇墨", craft: 20, c1: .zero, c2: .zero, text: black, mine: rgb(150, 40, 30), hint: "水多的墨，在纸里慢慢洇开"),
        Skin(id: "rubbing", name: "拓片", craft: 22, c1: .zero, c2: .zero, text: black, mine: rgb(150, 40, 30), hint: "湿纸蒙在碑上，墨一拍一拍拓出来"),
        Skin(id: "vermilion", name: "刻了填朱", craft: 1, c1: lin(176, 48, 34), c2: SIMD3(0, 0.8, 0), text: rgb(196, 60, 44), mine: black, hint: "碑刻填朱砂，朱砂掉了一些"),
        Skin(id: "malachite", name: "刻了填绿", craft: 1, c1: lin(120, 176, 140), c2: SIMD3(1, 0.5, 0), text: rgb(120, 176, 140), mine: rgb(196, 60, 44), hint: "竹刻填石绿"),
        Skin(id: "azurite", name: "石青", craft: 4, c1: lin(20, 62, 128), c2: lin(52, 118, 178), text: rgb(28, 78, 140), mine: rgb(170, 50, 36), hint: "蓝铜矿磨的粉，一粒粒有闪"),
        Skin(id: "cobalt", name: "青花", craft: 13, c1: lin(14, 34, 110), c2: lin(74, 110, 176), text: rgb(30, 52, 128), mine: rgb(160, 44, 34), hint: "钴料画在釉下，边上洇开"),
        Skin(id: "cloisonne", name: "掐丝珐琅", craft: 8, c1: lin(14, 24, 92), c2: lin(52, 92, 190), text: rgb(34, 60, 150), mine: goldText, hint: "金丝围出笔画，里面填蓝釉"),
        Skin(id: "brocade", name: "织金", craft: 11, c1: gold, c2: .zero, text: goldText, mine: silverText, hint: "金线一格一格织出来"),
        Skin(id: "satin", name: "平绣", craft: 10, c1: lin(176, 34, 40), c2: lin(236, 120, 96), text: rgb(200, 62, 56), mine: goldText, hint: "丝线一针挨一针"),
        Skin(id: "couched", name: "盘金绣", craft: 12, c1: gold, c2: lin(170, 30, 34), text: goldText, mine: silverText, hint: "金线顺着笔画盘进去，红线钉住")
    ]
    static func find(_ id: String?) -> Skin? { id.flatMap { i in all.first { $0.id == i } } }

    /// 颜色有多浓，灰的是 0
    static func vivid(_ c: SIMD3<Float>) -> Float { (c.max() - c.min()) / max(c.max(), 0.001) }

    /// 一卷要交给着色器的 6 格：手艺、底的脾气、小字的颜色
    static func packed(_ s: Skin?, on m: Material, blaze: Float = 0, head: CGFloat = 0, quiet: Bool = false, clear: Bool = false, veil: Float = -2, hue: Float = 245) -> [SIMD4<Float>] {
        let g = m.ground, depth = m.depth
        // 正文先要读得清：和底的反差到 7，做不到就到这种底能给的最深（最亮）
        func ink(_ c: SIMD3<Float>) -> SIMD3<Float> { Maker.deep(c, on: m.base, 7, depth: depth) }
        // 纯黑上写墨，换成白粉；自己写的用亮一点的朱
        let chalk = m.pure && m.dark && s.map { [3, 20, 22].contains($0.craft) } == true
        // clear：玻璃主题，圈起来的字垫一层黑白的淡底。夜光的底由着色器算，hue 是书封的色相
        // quiet：主题里只有题目是金的，正文和自己写的照底子的墨色或象牙色
        let small = quiet ? nil : s
        return [SIMD4(s?.c1 ?? .zero, s.map { Float($0.craft) } ?? -1), SIMD4(s?.c2 ?? .zero, m.id == "dusk" ? -3 : g.map { Float($0.kind) } ?? (m.pure ? -2 : -1)), g?.look ?? SIMD4(0, 1, 0, m.id == "dusk" ? hue : 0), g?.temper ?? m.temper,
                SIMD4(ink(chalk ? m.text : small?.text ?? m.text), Float(max(0, head).rounded()) + (m.ground?.quiet ?? 0)), SIMD4(ink(chalk ? m.note : clear && (m.pure || m.id == "dusk") ? m.text : small?.mine ?? m.mine), quiet && s?.stone != true ? (clear ? veil : -1) : s?.stone == true ? blaze : 0)]
    }
}
