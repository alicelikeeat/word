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
    /// 长文读得下去，正文也用它
    var plain = false
    var kind = Kind.print
    /// 正文换成哪一款；读得下去的字体用自己
    var body: String?
    /// 毛笔写的：最多枯到几分。0 不是毛笔字
    var brush = 0.0
    /// 难认，点进一句就换成楷书
    var cursive = false
    /// 缺的字先从哪几款里借；空的照字体的路数找
    var near: [String] = []
    /// 英文换成哪一款；空的用它自己带的字母
    var latin: Latin?
    /// 三家体停在三角形的哪一处
    var spot: Spot?
    static let kai = "LXGWWenKaiGB-Medium"

    enum Kind: String, CaseIterable, Identifiable {
        case kai = "楷书", hand = "行书", cursive = "草书", print = "印刷", li = "隶魏", fun = "美术", own = "自己"
        var id: String { rawValue }
    }

    func font(_ size: CGFloat) -> UIFont {
        let s = size * scale
        switch ps {
        case "": return .systemFont(ofSize: s)
        case "rounded":
            let d = UIFont.systemFont(ofSize: s).fontDescriptor
            return UIFont(descriptor: d.withDesign(.rounded) ?? d, size: s)
        case Spot.ps: return Self.variant(spot ?? .middle, s)
        default:
            // 苹果的字体要等系统认领，没认领到之前先用文楷顶着
            guard let f = UIFont(name: ps, size: s) else { return UIFont(name: Face.kai, size: s) ?? .systemFont(ofSize: s) }
            guard ps != Face.kai, ps != "NotoSerifSC-Medium" else { return f }
            // 缺字时先找神气相近的毛笔字补，再不行才用文楷，不要跳出一个黑体字
            let both = ["LingfeiQingkai-Bold", "DongpoXingshu-Regular"]      // 毛笔字里只有这两款繁体全
            let near = !self.near.isEmpty ? Array(self.near.prefix(6)) + both.sorted { (self.near.firstIndex(of: $0) ?? 99) < (self.near.firstIndex(of: $1) ?? 99) } : brush == 0 ? [] : kind == .kai ? ["ChillCalligraphyChunQiu_QiuHong", "LingfeiQingkai-Bold"] : ["DongpoXingshu-Regular", "LingfeiQingkai-Bold"]
            // 多宝颜楷的生僻字另有一套，粗细高低都对过
            let own = ps == "DuobaoKai-Regular" ? ["DuobaoKaiExtra-Regular"] : []
            let d = f.fontDescriptor.addingAttributes([.cascadeList: (own + near.filter { $0 != ps } + [Face.kai]).map { UIFontDescriptor(name: $0, size: s) }])
            return UIFont(descriptor: d, size: s)
        }
    }

    /// 三家体的一处。做一款要些工夫，最近用过的几处留着，别的扔掉
    private struct Which: Hashable { let spot: Spot, size: CGFloat }
    private static var variants: [Which: UIFont] = [:]
    static func variant(_ p: Spot, _ s: CGFloat) -> UIFont {
        let w = Which(spot: p, size: s); if let f = variants[w] { return f }
        guard let f = UIFont(name: Spot.ps, size: s) else { return UIFont(name: kai, size: s) ?? .systemFont(ofSize: s) }
        let v: [Int: Double] = [0x57414E47: Double(p.wang), 0x59414E5A: Double(p.yan)]                    // WANG、YANZ 两根轴，都是 0 就是赵
        let d = f.fontDescriptor.addingAttributes([UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): v,
                                                   .cascadeList: ["DuobaoKai-Regular", "DuobaoKaiExtra-Regular", kai].map { UIFontDescriptor(name: $0, size: s) }])
        let out = UIFont(descriptor: d, size: s)
        if variants.count > 60 { variants = variants.filter { $0.key.spot == p } }
        variants[w] = out; return out
    }
}

/// 一种材料：从材质库的一份 material.json 读来。照片是实物的，每个数都标着是实测、推算还是估计
struct Material: Identifiable {
    /// 字怎么落上去：0 墨，1 泥金，2 绢上的墨，3 螺钿，4 新纸上的墨。和着色器里的编号一致
    enum Craft: Int { case ink = 0, gold, silk, shell, press }
    let id: String, name: String, craft: Craft
    let base: SIMD3<Float>, text: SIMD3<Float>, mine: SIMD3<Float>, note: SIMD3<Float>, painting: SIMD3<Float>
    let depth: Float, strength: Float
    let folder: URL
    /// 会反光的实物底才有；没有的就是一张照片
    let ground: Ground?
    /// 横着排了几枚木简，做简册时一枚取一条
    private(set) var strips = false
    /// 墨在上面怎么落：往外洇、干了边上深、蜡面漏一点，都是 0 到 1
    private(set) var habit = SIMD3<Float>(0, 0, 0)
    private(set) var temper0: SIMD4<Float>?
    /// 硬黄：原卷的界栏是什么颜色
    private(set) var lines: SIMD3<Float>?
    /// 花笺：一张张小纸贴在白衬纸上，每张印一幅淡画
    struct Sheets { struct Motif { let file: URL, size: CGSize, opacity: Float }; let mat: SIMD3<Float>, motifs: [Motif] }
    private(set) var sheets: Sheets?
    /// 换上这种底时，字先配哪门手艺
    let pair: String?
    var own: Bool { id.hasPrefix("own-") }
    /// 主题自己的底：黄金的素和漆，玻璃的夜光。纸那一套里不摆出来
    var themed: Bool { ["su", "qi", "dusk"].contains(id) }
    /// 底的脾气。quiet：小字底下的花纹淡几成；kind：0 平常，1 洒金，2 孔雀羽，3 绸缎，4 金箔；look：高光、凹凸、磨得多平、明暗；temper：吸水、软、顺纹、脆（负的是韧）
    struct Ground { let kind: Int, look: SIMD4<Float>, temper: SIMD4<Float>; var quiet: Float = 0 }
    /// 原来几种底的脾气：漆不吸水也不软，绢软，纸吸水
    var temper: SIMD4<Float> { temper0 ?? (craft == .shell ? .zero : craft == .silk ? SIMD4(0.4, 1, 0, 0) : SIMD4(0.9, 0.8, 0, 0)) }
    /// 纯白、纯黑：整张一个颜色
    let pure: Bool
    /// 照片从哪里来
    let work: String, holder: String, license: String, url: String
    var dark: Bool { Maker.light(base) < 0.179 }          // 比这更暗的底，浅色字才读得清
    /// 朱砂印直接盖上去看不清的底。原来那六种照旧
    var dim: Bool { (ground != nil || pure) && Maker.contrast(SIMD3(0.66, 0.20, 0.14), base) < 3.2 }

    /// 沉浸时角上的印换成什么颜色；空的就是红印，看得清
    var faint: Color? { dark ? Color(white: 0.95) : Maker.contrast(SIMD3(0.66, 0.20, 0.14), base) < 3.1 ? Color(red: 0.15, green: 0.13, blue: 0.12) : nil }

    /// 面板里的一句话：这种纸有什么不一样
    var hint: String? {
        ["xuan-raw": "吸水，墨往外洇，大字好看", "xuan-sized": "刷过胶矾，字边最利，适合长读", "tiger": "染过色，满纸淡淡的云斑", "yellow-waxed": "唐人写经的黄纸，墨浮在面上", "letter": "先印了淡画，适合信和诗"][id]
    }
    /// 面板里的一句出处
    var credit: String {
        if own { return "\(work.isEmpty ? "自己的材质" : work)，\(holder.isEmpty ? "只在这部手机里" : holder)" }
        if pure { return "\(work)。没有纹理，也不跟着深色模式变" }
        return "照片：\(work)，\(holder)，公版"
    }

    var craftName: String {
        switch craft { case .ink: "水墨"; case .gold: "泥金"; case .silk: "绢上写墨"; case .shell: "螺钿"; case .press: "新墨" }
    }

    /// 交给着色器的 6 个 float4
    var packed: [SIMD4<Float>] {
        // 泥金有自己的深浅；别的和铺满一卷时一样，也要够深：贴在深色纸上的浅纸条用的就是这里的墨
        let gilt = craft.rawValue == 1 || craft.rawValue == 3, ink = { (c: SIMD3<Float>) in gilt ? c : Maker.deep(c, on: base, 7, depth: depth) }
        return [SIMD4(base, Float(craft.rawValue)), SIMD4(ink(text), depth), SIMD4(ink(mine), pure ? 1 : 0), SIMD4(note, dark ? 1 : 0), SIMD4(painting, strength + (strips ? 2 : 0)), SIMD4(habit, 0)]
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
        let light = Maker.light(base) >= 0.179
        self.id = id; self.name = name; self.base = base; self.folder = folder
        let want: Craft = switch value("write_style") as? String { case "gold": .gold; case "shell": .shell; case "press": .press; default: value("wear") == nil ? .ink : .silk }
        craft = light && (want == .gold || want == .shell) ? .ink : want              // 金和贝壳在浅底上看不清
        depth = (value("depth") as? NSNumber)?.floatValue ?? 0.95
        let solid = depth, mineOwn = id.hasPrefix("own-")
        // 别人做的材质字色可能太淡，读进来时补到看得清
        func ink(_ k: String, _ other: SIMD3<Float>, _ least: Float) -> SIMD3<Float> { let c = rgb(k) ?? other; return mineOwn ? Maker.clear(c, on: base, least, depth: solid) : c }
        text = ink("text", light ? SIMD3(0.14, 0.13, 0.12) : SIMD3(0.80, 0.78, 0.72), 4.5)
        mine = ink("mine", light ? SIMD3(0.14, 0.13, 0.12) : SIMD3(0.80, 0.78, 0.72), 4.5)
        note = ink("note", light ? SIMD3(0.60, 0.16, 0.12) : SIMD3(0.80, 0.42, 0.34), 3.2)
        painting = rgb("painting") ?? (light ? .zero : text * 0.8)
        strength = (value("painting_strength") as? NSNumber)?.floatValue ?? 1
        func four(_ v: Any?) -> SIMD4<Float>? { (v as? [NSNumber]).flatMap { $0.count == 4 ? SIMD4($0[0].floatValue, $0[1].floatValue, $0[2].floatValue, $0[3].floatValue) : nil } }
        if let g = value("ground") as? [String: Any], let k = (g["kind"] as? NSNumber)?.intValue, (0...4).contains(k), let l = four(g["look"]), let t = four(g["temper"]) { ground = Ground(kind: k, look: l, temper: t, quiet: min(0.8, max(0, (g["quiet"] as? NSNumber)?.floatValue ?? 0))) } else { ground = nil }
        strips = !mineOwn && value("strips") != nil
        if ground == nil, let t = four(value("temper")) { temper0 = t.clamped(lowerBound: .zero, upperBound: .one) }
        if let v = value("habit") as? [NSNumber], v.count == 3 { habit = SIMD3<Float>(v[0].floatValue, v[1].floatValue, v[2].floatValue).clamped(lowerBound: .zero, upperBound: .one) }
        if !mineOwn, let l = value("lines") as? [String: Any], let v = l["rgb"] as? [NSNumber], v.count == 3 { lines = SIMD3(v[0].floatValue, v[1].floatValue, v[2].floatValue) / 255 }
        if !mineOwn, let g = value("sheets") as? [String: Any], let m = g["mat"] as? [NSNumber], m.count == 3, let all = g["motifs"] as? [[String: Any]] {
            sheets = Sheets(mat: SIMD3(m[0].floatValue, m[1].floatValue, m[2].floatValue), motifs: all.compactMap { x -> Sheets.Motif? in
                guard let f = x["file"] as? String, let z = x["size"] as? [NSNumber], z.count == 2, let o = x["opacity"] as? NSNumber else { return nil }
                return Sheets.Motif(file: folder.appending(path: f), size: CGSize(width: z[0].doubleValue, height: z[1].doubleValue), opacity: o.floatValue) })
        }
        pair = value("pair") as? String
        pure = value("pure") as? Bool ?? false
        let s = j["source"] as? [String: Any]
        work = s?["work"] as? String ?? ""; holder = s?["name"] as? String ?? ""
        license = s?["license"] as? String ?? ""; url = s?["url"] as? String ?? ""
    }
}

/// 材质库：App 自带的在一个文件夹里，目录是 catalog.json；自己加的放在「文件」App 看得见的地方，格式一样
enum Library {
    static let folder = Bundle.main.bundleURL.appending(path: "Library")
    nonisolated(unsafe) static var own = URL.documentsDirectory.appending(path: "材质库")
    /// 自己的最多放多少份
    static let most = 24

    static func load() -> [Material] {
        guard let d = try? Data(contentsOf: folder.appending(path: "catalog.json")),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let list = j["materials"] as? [[String: Any]] else { return [] }
        let mine = ((try? FileManager.default.contentsOfDirectory(at: own, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix("own-") }
        return list.compactMap { ($0["id"] as? String).flatMap { Material(folder: folder.appending(path: $0)) } }
            + mine.sorted { $0.lastPathComponent > $1.lastPathComponent }.compactMap { u in Material(folder: u).flatMap { $0.id == u.lastPathComponent ? $0 : nil } }
    }

    /// 编号带着时间，新的排前面
    static func freshID() -> String { "own-\(String(Int(Date().timeIntervalSince1970), radix: 36))-\(String(UInt32.random(in: 0...0xFFFFF), radix: 36))" }

    /// 存一份：先在旁边写齐，再一次挪进来，不会留下半份
    @discardableResult static func add(_ card: [String: Any], base: CGImage, height: CGImage) throws -> String {
        guard Multiverse.materials.filter(\.own).count < most else { throw Parcel.Trouble.full }
        let id = freshID(), fm = FileManager.default, tmp = fm.temporaryDirectory.appending(path: id)
        var c = card; c["id"] = id
        guard let b = Maker.jpeg(base, 0.9), let h = Maker.jpeg(height, 0.85) else { throw Parcel.Trouble.picture }
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        try b.write(to: tmp.appending(path: "base.jpg")); try h.write(to: tmp.appending(path: "height.jpg"))
        try JSONSerialization.data(withJSONObject: c, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: tmp.appending(path: "material.json"))
        guard Material(folder: tmp) != nil else { throw Parcel.Trouble.notMaterial }
        try fm.createDirectory(at: own, withIntermediateDirectories: true)
        try fm.moveItem(at: tmp, to: own.appending(path: id))
        Multiverse.reload()
        return id
    }

    static func remove(_ id: String) {
        guard id.hasPrefix("own-"), let m = Multiverse.materials.first(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: m.folder)
        Multiverse.reload()
    }
}

enum Multiverse {
    static let builtin: [Face] = [
        Face(id: "qiu", name: "秋鸿楷", ps: "ChillCalligraphyChunQiu_QiuHong", scale: 1.08, plain: true, kind: .kai, brush: 0.26),
        // 碑上的字墨是饱满的，笔锋靠边缘那一点尖：不枯笔、不抖边，毛笔墨会把它吃掉
        Face(id: "duobao", name: "多宝颜楷", ps: "DuobaoKai-Regular", scale: 1.04, plain: true, kind: .kai),
        // 王、颜、赵三家合成的可变字体，停在哪一处由三角形定，见 Spot
        Face(id: "sanjia", name: "三家体", ps: Spot.ps, scale: 1.16, plain: true, kind: .kai),
        Face(id: "lingfei", name: "灵飞清楷", ps: "LingfeiQingkai-Bold", scale: 1.14, plain: true, kind: .kai, brush: 0.12),
        Face(id: "kai", name: "霞鹜文楷", ps: Face.kai, scale: 1.02, plain: true, kind: .kai),
        Face(id: "xuan", name: "玄宗体", ps: "XuanZongTi-Regular", scale: 1, kind: .kai, body: "lingfei", brush: 0.20),
        Face(id: "mashan", name: "马善政毛笔", ps: "MaShanZheng-Regular", scale: 1.12, kind: .kai, body: "qiu", brush: 0.28),
        Face(id: "chun", name: "春风行楷", ps: "ChillCalligraphyChunQiu_ChenFeng", scale: 1.12, plain: true, kind: .hand, brush: 0.26),
        Face(id: "xia", name: "夏行楷", ps: "Slidexiaxing-Regular", scale: 1.18, kind: .hand, body: "chun", brush: 0.36),
        Face(id: "youran", name: "悠然小楷", ps: "slideyouran-Regular", scale: 1.2, kind: .hand, body: "chun", brush: 0.28),
        Face(id: "dongpo", name: "东坡行书", ps: "DongpoXingshu-Regular", scale: 1.16, kind: .hand, body: "chun", brush: 0.32),
        // 照神龙本《兰亭序》写的。只写繁体，简体的书看成繁体，见 Han.full
        Face(id: "lanting", name: "兰亭集行", ps: "LantingXing-Regular", scale: 1.06, plain: true, kind: .hand),
        Face(id: "zhimang", name: "志莽行书", ps: "ZhiMangXing-Regular", scale: 1.16, kind: .hand, body: "chun", brush: 0.36),
        Face(id: "longcang", name: "龙藏体", ps: "LongCang-Regular", scale: 1.14, kind: .hand, body: "chun", brush: 0.24),
        // 照智永《千字文》的草书写的。也只写繁体；没有数字英文，缺的字用文楷补
        Face(id: "zhiyong", name: "智永集草", ps: "ZhiyongCao-Regular", scale: 1.2, plain: true, kind: .cursive),
        Face(id: "liujian", name: "流江毛草", ps: "LiuJianMaoCao-Regular", scale: 1.16, kind: .cursive, body: "chun", brush: 0.38, cursive: true),
        Face(id: "song", name: "宋体", ps: "NotoSerifSC-Medium", scale: 1, plain: true),
        Face(id: "fang", name: "仿宋", ps: "ZhuqueFangsong-Regular", scale: 1, plain: true),
        // 课本和旧书里的铅字楷体：横竖端正，粗细匀，不带毛笔味
        Face(id: "kaiti", name: "印刷楷体", ps: "WordPrintKai-Regular", scale: 1.08, plain: true),
        Face(id: "hei", name: "苹方", ps: "", scale: 0.95, plain: true),
        Face(id: "round", name: "圆体", ps: "rounded", scale: 0.95, plain: true),
        Face(id: "xiaowei", name: "小薇体", ps: "ZCOOLXiaoWei-Regular", scale: 1.02, kind: .fun),
        Face(id: "kuaile", name: "快乐体", ps: "ZCOOLKuaiLe-Regular", scale: 1.02, kind: .fun),
        Face(id: "huangyou", name: "庆科黄油体", ps: "ZCOOLQingKeHuangYou-Regular", scale: 1.06, kind: .fun),
        Face(id: "lubri", name: "滑油字", ps: "WDXLLubrifontSC-Regular", scale: 1.06, kind: .fun),
        Face(id: "marker", name: "霞鹜漫黑", ps: "LXGWMarkerGothic-Regular", scale: 1, kind: .fun)
    ]
    /// 自带的，加上自己导进来的
    private(set) static var faces = builtin
    static func reloadFaces() { faces = builtin + Foundry.faces; brushes = table() }
    private static func table() -> [String: Double] { Dictionary(faces.filter { $0.brush > 0 }.map { ($0.ps, $0.brush) }, uniquingKeysWith: { a, _ in a }) }
    private static var brushes = table()
    /// 这款字体最多枯到几分；补字的也按它自己的来
    static func brush(_ ps: String) -> Double { brushes[ps] ?? 0 }

    /// 量出来的：字面多大，笔画多粗，都按字号 100 算。补字时照着缩放、削细，不跳出来
    private static let build: [String: (face: CGFloat, stroke: CGFloat)] = [
        "ChillCalligraphyChunQiu_QiuHong": (76.9, 7.4), "LingfeiQingkai-Bold": (79.8, 4.3), "LXGWWenKaiGB-Medium": (88.2, 7.5), "WordPrintKai-Regular": (82.5, 4.8), "XuanZongTi-Regular": (92, 9.4), "MaShanZheng-Regular": (82.1, 7.8),
        "ChillCalligraphyChunQiu_ChenFeng": (67, 5.7), "Slidexiaxing-Regular": (66.9, 6.5), "slideyouran-Regular": (57.5, 5.2), "DongpoXingshu-Regular": (74.1, 6.3), "LantingXing-Regular": (76, 6.6), "ZhiMangXing-Regular": (70.7, 7.2),
        "LongCang-Regular": (75.4, 5.4), "DuobaoKai-Regular": (87, 6.4), "DuobaoKaiExtra-Regular": (87, 6.4), "LiuJianMaoCao-Regular": (73.3, 5.8), "ZhiyongCao-Regular": (64, 4.1), "NotoSerifSC-Medium": (91, 6.1), "ZhuqueFangsong-Regular": (91, 4.9), Spot.ps: (76.5, 4.6)]
    private static func gauge(_ ps: String) -> (face: CGFloat, stroke: CGFloat)? { build[ps.hasPrefix(Spot.ps) ? Spot.ps : ps] ?? Foundry.cards.first { $0.ps == ps }.map { ($0.face, $0.stroke) } }
    /// 中文字面有多大，字号按 100 算。英文照着它配
    static func breadth(_ ps: String) -> CGFloat { gauge(ps)?.face ?? 91 }
    /// 用 other 的字补 main 的缺：缩放多少，笔画再削掉字号的几分之几
    static func mend(_ main: String, with other: String) -> (scale: CGFloat, thin: CGFloat) {
        guard main != other, let a = gauge(main), let b = gauge(other) else { return (1, 0) }
        let k = a.face / b.face, over = b.stroke * k - a.stroke * ((Foundry.cards.first { $0.ps == main }?.sway ?? 0) > 0.12 ? 0.9 : 1)     // 手写的比量出来的看着细
                // 拍来的字粗，借来的跟着描粗（负数是加粗）；自带的字体之间只削不加
        if over < -0.6, !Foundry.near(main).isEmpty { return (k, max(over, -b.stroke * k * 1.2) / 100) }
        return (k, over > 0.6 ? min(over, b.stroke * k * 0.45) / 100 : 0)
    }

    private(set) static var materials = Library.load()
    static func reload() { materials = Library.load() }

    /// 0.4 以前的材料，换成实物里最接近的一种
    static let moved = ["book": "paper-new", "xuan": "paper-new", "gold": "indigo-gold", "stone": "lacquer-shell", "brass": "silk", "lacquer": "lacquer-shell", "diamond": "lacquer-shell",
                        "plain": "paper-new", "ink": "paper-new", "jade": "silk", "lava": "silk", "night": "indigo-gold", "silver": "indigo-gold", "cinnabar": "silk",
                        "porcelain": "paper-new", "neon": "lacquer-shell", "ice": "indigo-gold", "amethyst": "lacquer-shell", "aurora": "lacquer-shell"]

    static func face(_ id: String) -> Face { faces.first { $0.id == id } ?? faces.first { $0.id == "song" }! }
    static func body(_ f: Face) -> Face { f.plain ? f : face(f.body ?? "kai") }
    /// 书上的正文用什么字。主题里题目和正文能是两款
    static func body(_ u: Universe) -> Face { body(face(u.plainFace ?? u.face)) }
    static func materialIndex(_ id: String) -> Int { materials.firstIndex { $0.id == moved[id] ?? id } ?? materials.firstIndex { $0.id == "paper-old" } ?? 0 }
    static func material(_ id: String) -> Material { materials[materialIndex(id)] }

    /// 一段字该用什么字体：题目和你写的字，选什么就是什么；
    /// 书的正文要读得下去，行草换成配好的楷书、行楷；AI 的批注一律小楷
    /// english：这一段整个是英文，花体要换成读得下去的
    static func face(for ink: Ink, in st: Stream, english: Bool = false) -> Face {
        let f = face(st.universe.face)
        var out = switch ink {
        case .title: f
        case .mine: st.universe.hand.map(face) ?? (st.universe.plainFace == nil ? f : body(st.universe))
        case .ai: face("kai")
        case .print, .twin: body(st.universe)
        }
        if out.id == "sanjia" { out.spot = st.universe.at }
        out.latin = Latin.pick(st.universe.latin, face: out.id, title: ink == .title, english: english)
        return out
    }

    static func random(not u: Universe) -> Universe {
        var n = u
        while n.face == u.face || n.material == (moved[u.material] ?? u.material) {
            n = Universe(face: faces.randomElement()!.id, material: materials.randomElement()!.id, form: u.form)
            n.skin = material(n.material).pair
        }
        return n
    }

    static func registerFonts() {
        let urls = ["ttf", "otf"].flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: nil) ?? [] }
        for u in urls { CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil) }
        Foundry.load(); reloadFaces()
    }
}
