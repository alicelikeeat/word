import Foundation

/// 三家体写在三角形的哪一处：三个角是王羲之、颜真卿、赵孟頫，三个整数加起来总是 100
struct Spot: Hashable {
    let wang: Int, yan: Int
    var zhao: Int { 100 - wang - yan }
    var all: [Int] { [wang, yan, zhao] }

    static let middle = Spot(34, 33)
    static let ps = "Sanjia-Regular"
    /// 字模按这个名字认，每一处是一款
    var name: String { "\(Self.ps)@\(wang),\(yan)" }

    private init(_ w: Int, _ y: Int) { wang = w; yan = y }
    /// 三个数取整，和总是 100，谁也不小于 0：加过头的话字会走样
    init(_ w: Double, _ y: Double, _ z: Double) {
        let a = [w, y, z].map { $0.isFinite ? max(0, $0) : 0 }, sum = a.reduce(0, +)
        guard sum > 0 else { self = .middle; return }
        let p = a.map { $0 / sum * 100 }; var n = p.map { Int($0) }
        for i in [0, 1, 2].sorted(by: { p[$0] - Double(n[$0]) > p[$1] - Double(n[$1]) }).prefix(100 - n.reduce(0, +)) { n[i] += 1 }
        self.init(n[0], n[1])
    }
    /// 存着的三个数；对不上的不要
    init?(_ a: [Int]?) {
        guard let a, a.count == 3, a.allSatisfy({ $0 >= 0 }), a.reduce(0, +) == 100 else { return nil }
        self.init(a[0], a[1])
    }

    // MARK: 三角形：宽 1，上面的角是王，左下颜，右下赵

    static let tall = 0.866
    private static let corners = [(x: 0.5, y: 0.0), (x: 0.0, y: tall), (x: 1.0, y: tall)]
    var point: (x: Double, y: Double) { let k = all.map { Double($0) / 100 }; return zip(k, Self.corners).reduce((x: 0.0, y: 0.0)) { (x: $0.x + $1.0 * $1.1.x, y: $0.y + $1.0 * $1.1.y) } }
    /// 手指在这里是哪一处；拖到外面就落到最近的边上
    init(x: Double, y: Double) {
        let w = 1 - y / Self.tall, z = x - 0.5 * w, v = 1 - w - z
        if w >= 0, v >= 0, z >= 0 { self.init(w, v, z); return }
        var best = (d: Double.infinity, k: [1.0, 0, 0])
        for i in 0..<3 {
            let j = (i + 1) % 3, p = Self.corners[i], q = Self.corners[j], dx = q.x - p.x, dy = q.y - p.y
            let t = min(1, max(0, ((x - p.x) * dx + (y - p.y) * dy) / (dx * dx + dy * dy))), d = hypot(p.x + t * dx - x, p.y + t * dy - y)
            if d < best.d { var k = [0.0, 0, 0]; k[i] = 1 - t; k[j] = t; best = (d, k) }
        }
        self.init(best.k[0], best.k[1], best.k[2])
    }

    // MARK: 记着的

    /// 每种样子上次停在哪里；没停过就用别处最近用的那一处，都没有就是正中
    static func last(_ form: String) -> Spot { Spot(UserDefaults.standard.array(forKey: "spot-" + form) as? [Int]) ?? Spot(UserDefaults.standard.array(forKey: "spot") as? [Int]) ?? .middle }
    func keep(_ form: String) { UserDefaults.standard.set(all, forKey: "spot-" + form); UserDefaults.standard.set(all, forKey: "spot") }
    /// 每种样子最多记五处
    static func pins(_ form: String) -> [Spot] { (UserDefaults.standard.array(forKey: "spots-" + form) as? [[Int]] ?? []).compactMap { Spot($0) } }
    static func pin(_ s: [Spot], _ form: String) { UserDefaults.standard.set(s.suffix(5).map(\.all), forKey: "spots-" + form) }

    // MARK: 缺的字

    /// 这款字没写的，先用它写过的另一种写法顶上；还没有的由多宝颜楷补
    static func lend(_ c: [Character]) -> [Character] { c.contains { other[$0] != nil } ? c.map { other[$0] ?? $0 } : c }
    private static let other = Dictionary(zip(
        "俬儁剄卽厙厠厴嚐垻埰塤墰墶壎壜奬嫋寀屓嵗巰幷廕彠彫愨慤懌扞挱搧擣敎旂旣曏枴柺査棊榦欅殻毿氌汎泝溮滙澩灕灧犖犛獃琱璿畵痠瘺癤眞碕磑竪箇箚簑糉糴糶紝絃絶綉綑綫綳緑緔緼罎羶翫舘菴葯蓆蔘薴蠆襇襏襬証謡謭譟賫贋贜踰蹠輼遡遶鈅鈡鉆鉳鋟錼鍅鍼鎌鎚鎭鎸鏰鐝鐫鐸钁闇闍鞝韉頽顔飱餈餱駡鮝鰐鳬鶿鷴麪麫齣",
        "私俊刭即厍厕厣尝坝采埙坛垯埙坛奖袅采屃岁巯并荫彟雕悫悫怿捍挲扇捣教旗既向拐拐查棋干榉壳毵氇泛溯浉汇泶漓滟荦牦呆雕璇画酸瘘疖真埼硙竖个札蓑粽籴粜纴弦绝绣捆线绷绿绱缊坛膻玩馆庵药席参苧虿裥袯摆证谣谫噪赍赝赃逾跖辒溯绕钥钟钻锫锓镎钫针镰锤镇镌镚镢镌铎镢暗阇绱鞯颓颜飧糍糇骂鲞鳄凫鹚鹇面面出"), uniquingKeysWith: { a, _ in a })
}
