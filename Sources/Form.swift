import Foundation

/// 一篇东西摊开来是什么样子
enum Form: String, CaseIterable, Identifiable {
    case scroll, page, sutra, bound
    // 0.24 添的四种，编号接在后面，着色器认的就是这个先后
    case slips, folds, album, vellum
    var id: String { rawValue }
    var name: String { switch self { case .scroll: "手卷"; case .page: "白页"; case .sutra: "磁青经"; case .bound: "线装书"; case .slips: "简册"; case .folds: "经折装"; case .album: "册页"; case .vellum: "羊皮抄本" } }
    var hint: String {
        switch self {
        case .scroll: "竖排，左右滑，字写在画里"
        case .page: "横排，上下滑，大题目，最好读"
        case .sutra: "竖排，银栏金字，自己写的是银"
        case .bound: "竖排，木板边栏，朱笔批在书眉"
        case .slips: "竖排，一行一枚木简，两道绳，左右滑"
        case .folds: "竖排，一折六行，折着拉开"
        case .album: "竖排，一开一开往上掀，适合短文"
        case .vellum: "横排，先压线再写，朱笔分段，最省电"
        }
    }
    /// 换成这种样子时，先配上最合适的字和纸
    var dress: Universe {
        switch self {
        case .scroll: Universe(face: "xia", material: "paper-old", form: rawValue, hand: "zhimang")
        case .page: Universe(face: "xia", material: "paper-new", form: rawValue)
        case .sutra: Universe(face: "xuan", material: "indigo-gold", form: rawValue, hand: "zhimang")
        case .bound: Universe(face: "qiu", material: "paper-book", form: rawValue, hand: "xia")
        case .slips: Universe(face: "qiu", material: "slip-wood", form: rawValue, hand: "xia")
        case .folds: Universe(face: "duobao", material: "sutra-paper", form: rawValue, hand: "chun")
        case .album: Universe(face: "chun", material: "album-paper", form: rawValue, hand: "zhimang")
        case .vellum: Universe(face: "fang", material: "parchment", form: rawValue, hand: "kai")
        }
    }
    /// 0.6 配的那一套。没动过它的，跟着换成新的
    var worn: Universe {
        switch self {
        case .scroll: Universe(face: "mashan", material: "paper-old", form: rawValue)
        case .page: Universe(face: "song", material: "paper-new", form: rawValue)
        case .sutra: Universe(face: "mashan", material: "indigo-gold", form: rawValue)
        case .bound: Universe(face: "song", material: "paper-book", form: rawValue)
        default: dress
        }
    }
    /// 横着写，往下翻
    var flat: Bool { self == .page }
    /// 只有横排，不能换横竖
    var fixed: Bool { self == .page || self == .vellum }
    /// 往下翻的。册页竖着写，也往下翻
    var rolls: Bool { self == .page || self == .album }
    /// 横过来是今人的改法，古时没有
    var recast: Bool { self == .slips || self == .folds }
    /// 新添的四种只在「纸」里有；穿着主题的时候，先当成最近的一种老样子
    var plain: Form { switch self { case .slips, .folds, .album: .scroll; case .vellum: .page; default: self } }
    static let old: [Form] = [.scroll, .page, .sutra, .bound], new: [Form] = [.slips, .folds, .album, .vellum]
}

struct Universe: Codable, Hashable {
    var face = "xia"
    var material = "paper-old"
    /// 旧文件里没有这一项，就是手卷
    var form: String?
    /// 自己写的字用另一种手；空的就和题目一样
    var hand: String?
    /// 字自己的材质；空的就用底子配好的写法
    var skin: String?
    /// 英文用哪一款；空的就用和中文字体配好的那一款
    var latin: String?
    /// 沉浸着读的时候，竖排的卷子可以临时横过来排，上下滑着读。只管眼前，不存盘
    var lying = false
    /// 只有繁体的字体，纸上的简体看成繁体；这里记着「照简体的样子看」
    var plain: Bool?
    /// 三家体停在三角形的哪一处：王、颜、赵各几分，加起来 100
    var spot: [Int]?
    var at: Spot { Spot(spot) ?? .middle }
    /// 从碑帖里来的、只写繁体的字体
    static let antique: Set<String> = ["lanting", "zhiyong"]
    var trad: Bool { Self.antique.contains(face) && plain != true }
    /// 黄金主题里另挑过的字和纸；空的就跟着主题。和纸那一套互不相干
    var gold: Picks?
    /// 玻璃主题里另挑过的，和黄金各记各的
    var glass: Picks?
    /// 正穿着的是玻璃
    private(set) var clear = false
    /// 正穿着主题的衣服：这里收着原来的那一套，存盘存的是它。只管眼前，不存盘
    private(set) var own: Picks?
    /// 主题里正文另用一款字
    var plainFace: String?
    private enum CodingKeys: String, CodingKey { case face, material, form, hand, skin, latin, plain, spot, gold, glass }

    /// 能挑的几样
    struct Picks: Codable, Hashable { var face: String?, material: String?, hand: String?, skin: String?, latin: String?, plain: Bool?, spot: [Int]? }
    var picks: Picks {
        get { Picks(face: face, material: material, hand: hand, skin: skin, latin: latin, plain: plain, spot: spot) }
        set { face = newValue.face ?? face; material = newValue.material ?? material; hand = newValue.hand; skin = newValue.skin; latin = newValue.latin; plain = newValue.plain; spot = newValue.spot }
    }
    /// 穿上主题：原来的先收好。在主题里自己挑过的，盖在上面
    mutating func dress(_ g: Picks, body: String?, glass on: Bool = false) {
        if own == nil { own = picks }
        clear = on
        var p = g; plainFace = body
        if let mine = on ? glass : gold {
            if let f = mine.face { p.face = f; p.hand = mine.hand; p.latin = mine.latin; p.plain = mine.plain; p.spot = mine.spot; plainFace = nil }
            if let m = mine.material { p.material = m; p.skin = mine.skin }
        }
        picks = p
    }
    /// 在主题里自己换了字或纸：和主题不一样的记下来，换回和主题一样就不记
    mutating func claim(_ g: Picks, body: String?, glass on: Bool = false) {
        guard own != nil, clear == on else { return dress(g, body: body, glass: on) }
        var m = Picks()
        if face != g.face || hand != g.hand || latin != g.latin || plain != g.plain || spot != g.spot { m.face = face; m.hand = hand; m.latin = latin; m.plain = plain; m.spot = spot }
        if material != g.material || skin != g.skin { m.material = material; m.skin = skin }
        if on { glass = m == Picks() ? nil : m } else { gold = m == Picks() ? nil : m }
        dress(g, body: body, glass: on)
    }
    /// 换回纸：原来是什么样，还是什么样
    mutating func undress() { if let o = own { picks = o }; own = nil; plainFace = nil; clear = false }
    func encode(to e: Encoder) throws {
        var u = self; u.undress(); var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(u.face, forKey: .face); try c.encode(u.material, forKey: .material); try c.encodeIfPresent(u.form, forKey: .form); try c.encodeIfPresent(u.hand, forKey: .hand); try c.encodeIfPresent(u.skin, forKey: .skin)
        try c.encodeIfPresent(u.latin, forKey: .latin); try c.encodeIfPresent(u.plain, forKey: .plain); try c.encodeIfPresent(u.spot, forKey: .spot); try c.encodeIfPresent(u.gold, forKey: .gold); try c.encodeIfPresent(u.glass, forKey: .glass)
    }
    /// 往下翻着读的
    var rolls: Bool { shape.rolls }
    /// 本来是什么样子
    var base: Form { form.flatMap(Form.init) ?? .scroll }
    var shape: Form {
        get { lying || base == .vellum ? .page : own != nil ? base.plain : base }
        set { form = newValue.rawValue }
    }
}

/// 蘸墨：蘸一次写十几个字，越写越枯，写到句读处再蘸。照黄庭坚的真迹定的节奏
enum Dip {
    /// 蘸了墨以后这是第几个字。before 是前一个字，load 是它的位置
    static func next(_ load: Int, after before: Character?) -> Int {
        guard let before else { return 0 }
        if "，。、；：？！\n".contains(before) { return load >= 9 ? 0 : load }
        return load >= 20 ? 0 : load + 1
    }

    /// 干到几分：0 是饱墨。字越小收得越紧，读书的字几乎不露白；题目的大字放开写
    static func dry(_ load: Int, most: Double, size: Double, title: Bool, id: UInt32) -> Float {
        let t = min(1, Double(load) / 14), wave = 1 + 0.10 * sin(Double(id % 97) * 2.4)
        if title, size > 45 { return Float(min(0.5, most * min(1.25, max(0.8, 0.8 + (size - 90) / 200 * 0.45))) * (0.6 + 0.4 * min(1, Double(load) / 3)) * wave) }
        let cap = size < 27 ? 0.05 : size < 48 ? 0.05 + (size - 27) / 21 * 0.21 : 0.30
        return Float(min(most, cap) * pow(t, 1.35) * wave + 0.004)
    }
}
