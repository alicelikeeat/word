import Foundation

/// 书打不开时说的话。都是给人看的
struct Unreadable: LocalizedError, Equatable {
    let text: String
    init(_ t: String) { text = t }
    var errorDescription: String? { text }
    static let locked = Unreadable("这本书上了版权锁，只能在买它的那个 App 里看")
    static let broken = Unreadable("这个文件坏了，打不开")
    static let empty = Unreadable("这个文件里没有找到字")
    static let huge = Unreadable("这个文件太大了，放不进来")
}

/// 拆压缩包：EPUB、Word 文档其实都是 zip。只认存着的和 deflate 两种，够用了
struct Zip {
    struct Entry { let method: Int, packed: Int, size: Int, at: Int, locked: Bool }
    private let d: [UInt8]
    /// 有的 EPUB 不是压缩包，是一个文件夹：名字 → 文件
    private var files: [String: URL] = [:]
    private(set) var entries: [String: Entry] = [:]
    /// 一个文件最多拆出这么大，免得一个小包炸开占满内存
    static let most = 64 << 20

    static func looks(_ d: [UInt8]) -> Bool { d.count > 22 && d[0] == 0x50 && d[1] == 0x4B && (d[2] == 3 || d[2] == 5) }

    init(_ data: [UInt8]) throws {
        d = data
        guard Zip.looks(d) else { throw Unreadable.broken }
        // 目录在文件末尾，从后往前找它的记号
        var e = d.count - 22
        let stop = max(0, d.count - 22 - 65535)
        while e >= stop, !(d[e] == 0x50 && d[e + 1] == 0x4B && d[e + 2] == 5 && d[e + 3] == 6) { e -= 1 }
        guard e >= stop else { throw Unreadable.broken }
        var p = u32(e + 16)
        for _ in 0..<u16(e + 10) {
            guard p + 46 <= d.count, u32(p) == 0x02014B50 else { throw Unreadable.broken }
            let n = u16(p + 28), name = p + 46
            guard name + n <= d.count else { throw Unreadable.broken }
            entries[String(decoding: d[name..<name + n], as: UTF8.self)] = Entry(method: u16(p + 10), packed: u32(p + 20), size: u32(p + 24), at: u32(p + 42), locked: u16(p + 8) & 1 == 1)
            p = name + n + u16(p + 30) + u16(p + 32)
        }
        settle()
    }

    init(folder: URL) throws {
        d = []
        let root = folder.resolvingSymlinksInPath().path
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else { throw Unreadable.broken }
        for case let u as URL in all {
            guard let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), v.isRegularFile == true else { continue }
            let p = u.resolvingSymlinksInPath().path
            guard p.hasPrefix(root + "/") else { continue }
            let n = String(p.dropFirst(root.count + 1)), size = v.fileSize ?? 0
            files[n] = u; entries[n] = Entry(method: 0, packed: size, size: size, at: 0, locked: false)
            guard entries.count < 20000 else { throw Unreadable.huge }
        }
        settle()
    }

    /// 有的包把整本书又套在一层文件夹里：剥掉那一层
    private mutating func settle() {
        guard find("META-INF/container.xml") == nil, let n = entries.keys.first(where: { $0.lowercased().hasSuffix("/meta-inf/container.xml") }) else { return }
        let lead = String(n.dropLast("META-INF/container.xml".count))
        guard lead.split(separator: "/").count == 1 else { return }
        func bare<T>(_ d: [String: T]) -> [String: T] { Dictionary(uniqueKeysWithValues: d.compactMap { $0.key.hasPrefix(lead) ? (String($0.key.dropFirst(lead.count)), $0.value) : nil }) }
        entries = bare(entries); files = bare(files)
    }

    private func u16(_ i: Int) -> Int { i + 1 < d.count ? Int(d[i]) | Int(d[i + 1]) << 8 : 0 }
    private func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }

    /// 里面有没有这个文件；名字的大小写常常写得不一样
    func find(_ name: String) -> String? {
        if entries[name] != nil { return name }
        let l = name.lowercased()
        return entries.keys.first { $0.lowercased() == l }
    }

    func read(_ name: String) throws -> [UInt8] {
        guard let n = find(name), let e = entries[n] else { throw Unreadable.broken }
        if e.locked { throw Unreadable.locked }
        guard e.size <= Zip.most else { throw Unreadable.huge }
        if let u = files[n] { guard let v = try? Data(contentsOf: u) else { throw Unreadable.broken }; return [UInt8](v) }
        guard u32(e.at) == 0x04034B50 else { throw Unreadable.broken }
        let a = e.at + 30 + u16(e.at + 26) + u16(e.at + 28)
        guard a + e.packed <= d.count else { throw Unreadable.broken }
        switch e.method {
        case 0: return Array(d[a..<a + e.packed])
        case 8: return try Inflate.run(d, from: a, to: a + e.packed, size: e.size)
        default: throw Unreadable.broken
        }
    }
}

/// deflate 的解法，照 RFC 1951 写的
enum Inflate {
    private struct Tree {
        /// 每种码长有几个，按码从小到大排好的符号
        var count = [Int](repeating: 0, count: 16), symbol: [Int] = []
        init(_ lengths: ArraySlice<Int>) {
            for l in lengths { count[l] += 1 }
            count[0] = 0
            var at = [Int](repeating: 0, count: 16)
            for i in 1..<16 { at[i] = at[i - 1] + count[i - 1] }
            symbol = [Int](repeating: 0, count: lengths.count)
            for (s, l) in lengths.enumerated() where l > 0 { symbol[at[l]] = s; at[l] += 1 }
        }
    }
    private static let base = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let more = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let far = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let farMore = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    private static let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
    private static let fixed = (Tree((0..<288).map { $0 < 144 ? 8 : $0 < 256 ? 9 : $0 < 280 ? 7 : 8 }[...]), Tree([Int](repeating: 5, count: 30)[...]))

    static func run(_ d: [UInt8], from: Int, to: Int, size: Int) throws -> [UInt8] {
        var out = [UInt8](); out.reserveCapacity(size)
        try d.withUnsafeBufferPointer { s in
            var p = from, hold = 0, have = 0
            func bits(_ n: Int) throws -> Int {
                while have < n {
                    guard p < to else { throw Unreadable.broken }
                    hold |= Int(s[p]) << have; p += 1; have += 8
                }
                defer { hold >>= n; have -= n }
                return hold & ((1 << n) - 1)
            }
            func symbol(_ t: Tree) throws -> Int {
                var code = 0, first = 0, index = 0
                for l in 1..<16 {
                    code |= try bits(1)
                    let c = t.count[l]
                    if code - c < first { return t.symbol[index + code - first] }
                    index += c; first = (first + c) << 1; code <<= 1
                }
                throw Unreadable.broken
            }
            var last = false
            while !last {
                last = try bits(1) == 1
                let kind = try bits(2)
                if kind == 0 {
                    hold = 0; have = 0
                    guard p + 4 <= to else { throw Unreadable.broken }
                    let n = Int(s[p]) | Int(s[p + 1]) << 8
                    p += 4
                    guard p + n <= to, out.count + n <= size else { throw Unreadable.broken }
                    out.append(contentsOf: s[p..<p + n]); p += n
                    continue
                }
                var lit = fixed.0, dist = fixed.1
                if kind == 2 {
                    let nl = try bits(5) + 257, nd = try bits(5) + 1, nc = try bits(4) + 4
                    var ls = [Int](repeating: 0, count: 19)
                    for i in 0..<nc { ls[order[i]] = try bits(3) }
                    let t = Tree(ls[...])
                    var all = [Int](); all.reserveCapacity(nl + nd)
                    while all.count < nl + nd {
                        let c = try symbol(t)
                        switch c {
                        case 0..<16: all.append(c)
                        case 16:
                            guard let l = all.last else { throw Unreadable.broken }
                            all += [Int](repeating: l, count: 3 + (try bits(2)))
                        case 17: all += [Int](repeating: 0, count: 3 + (try bits(3)))
                        default: all += [Int](repeating: 0, count: 11 + (try bits(7)))
                        }
                    }
                    guard all.count == nl + nd else { throw Unreadable.broken }
                    lit = Tree(all[..<nl]); dist = Tree(Array(all[nl...])[...])
                } else if kind == 3 { throw Unreadable.broken }
                while true {
                    let c = try symbol(lit)
                    if c < 256 { out.append(UInt8(c)) } else if c == 256 { break } else {
                        guard c - 257 < base.count else { throw Unreadable.broken }
                        let n = base[c - 257] + (try bits(more[c - 257])), k = try symbol(dist)
                        guard k < far.count else { throw Unreadable.broken }
                        let back = far[k] + (try bits(farMore[k]))
                        guard back <= out.count, out.count + n <= size else { throw Unreadable.broken }
                        for _ in 0..<n { out.append(out[out.count - back]) }
                    }
                    guard out.count <= size else { throw Unreadable.broken }
                }
            }
        }
        guard out.count == size else { throw Unreadable.broken }
        return out
    }
}
