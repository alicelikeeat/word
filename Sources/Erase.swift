import Foundation

/// 空白模式里点掉了哪些字。书上的字不动，只记位置
struct Erased: Codable, Equatable {
    /// 点的时候这一章的样子：后来改过字，靠它把位置对回去
    var text: String
    var gone: [Int]

    /// 改过字以后，点掉的还是原来那几个：前后没动过的照旧，中间改掉的那一截不算
    func fitted(to now: [Character]) -> Set<Int> {
        let was = Array(text)
        if was == now { return Set(gone.filter { now.indices.contains($0) }) }
        var a = 0, b = 0; let most = min(was.count, now.count)
        while a < most, was[a] == now[a] { a += 1 }
        while b < most - a, was[was.count - 1 - b] == now[now.count - 1 - b] { b += 1 }
        return Set(gone.compactMap { $0 < a ? $0 : $0 >= was.count - b && $0 < was.count ? $0 + now.count - was.count : nil })
    }
}

/// 每一章点掉的字存在哪里：书的跟着书走，取下书就一起没了；自己写的另放
enum Blanks {
    static func file(book id: String, _ n: Int) -> URL { Shelf.home(id).appendingPathComponent("空白-\(n).json") }
    #if canImport(UIKit)
    static let folder = URL.applicationSupportDirectory.appendingPathComponent("空白", isDirectory: true)
    #else
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("空白", isDirectory: true)
    #endif
    static func file(own key: String) -> URL { folder.appendingPathComponent(key + ".json") }
    static func load(_ u: URL, _ now: [Character]) -> Set<Int> { (try? JSONDecoder().decode(Erased.self, from: Data(contentsOf: u))).map { $0.fitted(to: now) } ?? [] }
    /// 一个也没点掉，就不留文件
    static func save(_ gone: Set<Int>, _ now: [Character], _ u: URL) {
        guard !gone.isEmpty else { try? FileManager.default.removeItem(at: u); return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Erased(text: String(now), gone: gone.sorted())).write(to: u, options: .atomic)
    }
}

/// 点一下算不算数。单位都是屏幕上的点和秒
enum Touch {
    /// 抬手的时候：手指没挪开、没按太久、纸没跟着滑走
    static func counts(moved: Double, held: Double, rolled: Double) -> Bool { moved < 9 && held < 0.9 && rolled < 3 }
    /// 点在字缝里，就近算一个；离得比 0.6 个字还远，是点在空白上。gaps：每个字离手指多远
    static func nearest(_ gaps: [Double], size: Double) -> Int? { gaps.indices.min { gaps[$0] < gaps[$1] }.flatMap { gaps[$0] < size * 0.6 ? $0 : nil } }
}

/// 细字有多细
enum Hair {
    /// 滑块在 0 到 1 之间，字号是屏幕上的点数；thin、full 是这款字最细和原来的竖画，按千分之一个字高算。
    /// 回答在最细和原来之间走多少。屏幕上比一道实线还细就看不清了，字小的时候最细那头自己垫起来一点
    /// least：有的字体再细就碎了，最细那头至少垫到这里
    static func stem(_ w: Double, size: Double, thin: Double, full: Double, least: Double = 0) -> Double {
        guard full > thin + 1, size > 1 else { return 1 }
        let floor = max(least, min(0.6, max(0, (0.30 / size * 1000 - thin) / (full - thin))))
        return floor + (1 - floor) * pow(min(1, max(0, w)), 1.7)
    }
}
