import Foundation

/// 空灵模式：读到哪了，和哪些字该来、该走。
/// 手机看不准单个字，所以不问「眼睛压在哪个字上」，只问「沿着这篇文字，读到第几个字了」。长度单位是点（一厘米约六十点）
struct Track {
    struct Spot: Equatable { var x: Double, y: Double; /// 第几句
        var line: Int }

    /// 目光大概差多少；字与字隔多远；提前浮现几个字；读过以后再留多久
    var sigma = 10.0, step = 60.0, ahead = 5.0, hold = 0.7, upright = true
    /// 读到第几个字，带小数
    var p = 0.0
    /// 眼睛不在屏幕上：全部停住，一个字也不散
    private(set) var lost = false
    /// 他平时一秒读几个字
    private(set) var pace = 5.0
    private(set) var bias = (x: 0.0, y: 0.0)
    private var g: (x: Double, y: Double)?, back = 0.0, here = 0.0, line = 0
    private var passed: [Int: Double] = [:]
    private(set) var gone: Set<Int> = []

    init(sigma: Double = 10, step: Double = 60, upright: Bool = true) { self.sigma = sigma; self.step = step; self.upright = upright }

    /// 误差越大，尾巴留得越长：宁可晚散，不能抢先散
    var tail: Double { 0.6 + 0.9 * sigma / step }
    var shown: Double { p + ahead }

    private static func ends(_ c: [Spot], _ i: Int) -> Int { var k = i; while k + 1 < c.count, c[k + 1].line == c[i].line { k += 1 }; return k }

    /// 过了 dt 秒，目光在 gaze；看不到眼睛就是空的
    mutating func tick(_ dt: Double, _ gaze: (x: Double, y: Double)?, _ c: [Spot]) {
        let n = c.count
        guard dt > 0, p < Double(n), n > 0 else { return }
        guard let gaze else { g = nil; lost = true; return }
        lost = false
        let s = max(sigma, step * 0.35)
        // 抖动磨平；真的跳过去了就跟上
        if let o = g {
            let far = hypot(gaze.x - o.x, gaze.y - o.y), k = 1 - exp(-dt / (far > s * 1.6 ? 0.05 : 0.05 + 0.1 * min(1, sigma / 60)))
            g = (o.x + (gaze.x - o.x) * k, o.y + (gaze.y - o.y) * k)
        } else { g = gaze }
        let q = (x: g!.x - bias.x, y: g!.y - bias.y)
        // 只在眼前这一段里找，顺着读的可能大，往回看的可能小
        let at = min(n - 1, Int(p.rounded())), lo = max(0, at - 9), hi = min(n - 1, Int(p + ahead + 1))
        guard lo <= hi else { return }
        var w: [Double] = [], best = 0.0, bi = at
        for i in lo...hi {
            // 一句没读完，不许跳到下一句
            if c[i].line != c[at].line, i > at, sigma > 30, Double(Self.ends(c, at)) - p > 2.5 { w.append(0); continue }
            let d2 = (c[i].x - q.x) * (c[i].x - q.x) + (c[i].y - q.y) * (c[i].y - q.y), d = Double(i) - p, v = exp(-d2 / (2 * s * s)) * (d >= 0 ? 1 : exp(d * 0.35))
            w.append(v); if v > best { best = v; bi = i }
        }
        guard best >= 1e-5 else { return }                                   // 看的不是这几个字，当作走神，停住
        var sum = 0.0, m = 0.0
        for i in lo...hi where c[i].line == c[bi].line { sum += w[i - lo]; m += w[i - lo] * Double(i) }
        m /= sum
        let d = m - p
        if d >= -0.8 {
            back = max(0, back - dt * 2)
            // 看得准就紧跟；看得不准就按他平时的快慢走，目光只负责催一催、拦一拦
            let loose = min(1, sigma / 90), v0 = max(0, d) * (1 - exp(-dt / 0.09)) / dt, v1 = pace * max(0, min(1.7, 0.75 + d / (1 + sigma / step))), v = min(16, v0 * (1 - loose) + min(v0, v1) * loose)
            p = min(Double(n) - 0.01, p + v * dt)
            if d > 0.3 { pace += (min(9, max(2, v)) - pace) * (1 - exp(-dt / 6)) }
        } else {
            back += dt                                                      // 往回看要看够一会儿才算，眨眼、手抖不算
            if back > 0.28 { p = max(0, p + d * (1 - exp(-dt / 0.12))) }
        }
        // 暗中校准：竖排只有一列在读，左右的偏差直接看得出来；上下的偏差在换列时看得出来
        guard sigma > 14 else { return }
        let h = c[max(0, min(n - 1, Int(p.rounded())))], e = (x: g!.x - h.x, y: g!.y - h.y), r = 1 - exp(-dt / 2.5), r2 = 1 - exp(-dt / 0.8)
        if upright { bias.x += (e.x - bias.x) * r } else { bias.y += (e.y - bias.y) * r }
        if h.line != line { line = h.line; here = 0 }
        here += dt
        if here < 0.35, h.line > 0 { if upright { bias.y += (e.y - bias.y) * r2 } else { bias.x += (e.x - bias.x) * r2 } }
    }

    /// 哪些字该散了、哪些字该回来
    mutating func settle(_ n: Int, _ t: Double) {
        for i in 0..<n {
            if p - Double(i) > tail { if let a = passed[i] { if !lost, t - a > hold { gone.insert(i) } } else { passed[i] = t } }
            else if passed[i] != nil { passed[i] = nil; gone.remove(i) }
        }
    }
    func waited(_ i: Int) -> Bool { passed[i] != nil }
    /// 校准：眼睛该在 want，看到的在 saw
    mutating func correct(_ pairs: [(want: (x: Double, y: Double), saw: (x: Double, y: Double))]) -> Double {
        guard !pairs.isEmpty else { return .infinity }
        let n = Double(pairs.count)
        bias = (pairs.reduce(0) { $0 + $1.saw.x - $1.want.x } / n, pairs.reduce(0) { $0 + $1.saw.y - $1.want.y } / n)
        let b = bias, left = pairs.map { hypot($0.saw.x - $0.want.x - b.x, $0.saw.y - $0.want.y - b.y) }
        sigma = max(12, (left.reduce(0) { $0 + $1 * $1 } / n).squareRoot())
        return sigma
    }
}

/// 把一篇字拆成一小句一小句，一句占一列。标点跟在字后面，不单占一格
enum Phrase {
    struct Bit: Equatable { var char: Character; /// 挂在后面的标点
        var mark: Character?; /// 原文里第几个字
        var at: Int }
    private static let stops: Set<Character> = ["，", "。", "；", "：", "！", "？", "、", ",", ".", ";", ":", "!", "?", "…", "—", "\n"]
    static let full: Set<Character> = ["。", "！", "？", "!", "?", ".", "…", "\n"]
    private static let quiet: Set<Character> = ["「", "」", "『", "』", "“", "”", "‘", "’", "（", "）", "《", "》", "〈", "〉", "(", ")", "\"", "·"]

    /// most：一列最多放几个字。洋文词不拆
    static func split(_ c: [Character], most: Int) -> [[Bit]] {
        var out: [[Bit]] = [], now: [Bit] = []
        func close() { if !now.isEmpty { out.append(now); now = [] } }
        for (i, x) in c.enumerated() {
            if Things.special(x) || quiet.contains(x) { continue }
            if x.isWhitespace && !x.isNewline { if let l = now.last, l.char.isASCII { now[now.count - 1].mark = l.mark ?? " " }; continue }
            if stops.contains(x) {
                if !now.isEmpty, !x.isNewline { now[now.count - 1].mark = x }
                if x == "、", now.count < max(3, most / 2) { continue }
                close(); continue
            }
            if now.count >= most { close() }
            now.append(Bit(char: x, mark: nil, at: i))
        }
        close()
        // 太长被硬切开的，匀一匀，别剩一两个字单挂一列
        var k = 1
        while k < out.count { if out[k].count <= 2, out[k - 1].count == most, out[k - 1].last?.mark == nil { let all = out[k - 1] + out[k], h = (all.count + 1) / 2; out[k - 1] = Array(all[..<h]); out[k] = Array(all[h...]) }; k += 1 }
        return out
    }
}
