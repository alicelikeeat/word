import SwiftUI
import UIKit

/// 批注长成文章，手上的那一半：铺一张新纸、再取一条、回原处看看、按住原句挪先后
extension Desk {
    /// 去看原处之前停在哪一篇，和看的是哪一卷第几页
    struct Away: Equatable { let essay: Int, at: Int, page: Int }
    /// 批注从哪里来：书架上的一本，或者纸上的一卷
    struct Source: Identifiable, Equatable { let id: String, name: String, book: BookCard?, stream: Int }

    private var here: Int? { paper.streams.firstIndex { $0.id == view.current } }

    // MARK: 圈

    /// 圈过的是第几个
    func circled(_ p: Gather.Piece) -> Int? { picks.firstIndex { $0.same(p) } }
    func circle(_ p: Gather.Piece) { if let i = circled(p) { picks.remove(at: i) } else if p.kind != .ai { picks.append(p) }; UISelectionFeedbackGenerator().selectionChanged() }
    /// 圈一整章：都圈过了就都不圈
    func circle(all: [Gather.Piece]) {
        let own = all.filter { $0.kind != .ai }
        if own.allSatisfy({ circled($0) != nil }) { picks.removeAll { p in own.contains { $0.same(p) } } } else { picks += own.filter { circled($0) == nil } }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    // MARK: 带走

    /// 正写着、已经有字的那一篇；好几篇就是最近写过的
    var ongoing: Int? {
        let all = paper.streams.indices.filter { s in paper.streams[s].article && paper.streams[s].segs.contains { $0.ink != .title && !$0.chars.allSatisfy(\.isWhitespace) } }
        return all.first { paper.streams[$0].key != nil && paper.streams[$0].key == recent } ?? all.last
    }
    var recent: String? { get { UserDefaults.standard.string(forKey: "essay") } set { UserDefaults.standard.set(newValue, forKey: "essay") } }
    func touch(_ s: Int) { if paper.streams[s].key == nil { paper.streams[s].key = Paper.fresh() }; recent = paper.streams[s].key }

    func source(_ s: Int) -> Source? {
        let st = paper.streams[s]
        if let b = st.book { return Shelf.card(b).map { Source(id: b, name: $0.shown($0.title), book: $0, stream: st.id) } }
        guard !st.article, !st.segs.allSatisfy({ $0.ink == .mine }) else { return nil }
        let name = st.title.isEmpty ? st.segs.first { $0.ink == .title }.map { String($0.text.prefix { !$0.isNewline }) } ?? "" : st.title
        return Source(id: "卷\(st.id)", name: name.isEmpty ? "自己的一卷" : st.shown(name), book: nil, stream: st.id)
    }
    /// 有批注可取的，照纸上的先后
    func sources() async -> [Source] {
        settleLeaf()
        var out: [Source] = []
        for s in paper.streams.indices {
            guard let x = source(s) else { continue }
            if let b = x.book { if await Task.detached(priority: .userInitiated, operation: { Shelf.noted(b.id) }).value > 0 { out.append(x) } }
            else if Gather.pieces(paper.leaf(s, x: 0, y: 0), 0).contains(where: { $0.kind != .ai }) { out.append(x) }
        }
        return out
    }
    /// 一处的批注，一章一章列出来
    func notes(of x: Source) async -> [Gather.Chapter] {
        if let b = x.book {
            if let s = paper.streams.firstIndex(where: { $0.id == x.stream }) { writeLeaf(s) }
            return await Task.detached(priority: .userInitiated) { Gather.mine(b) { Shelf.leaf(b.id, $0) }.chapters }.value
        }
        guard let s = paper.streams.firstIndex(where: { $0.id == x.stream }) else { return [] }
        return [Gather.Chapter(page: 0, title: x.name, folded: 0, pieces: Gather.pieces(paper.leaf(s, x: 0, y: 0), 0), tail: 0)]
    }

    /// 写过的几处变成能带走的几条。书上的字一个不动，只给那一条起个名字
    func carry(_ all: [Gather.Piece], from x: Source) -> [Pick] {
        guard let s = paper.streams.firstIndex(where: { $0.id == x.stream }) else { return [] }
        if x.book != nil { writeLeaf(s); coming = nil }
        let u = paper.streams[s].universe
        var seen: [Int: Leaf] = [:]
        let out = all.compactMap { p -> Pick? in
            let n = p.spot.page
            if x.book == nil { seen[n] = paper.leaf(s, x: 0, y: 0) } else if seen[n] == nil { seen[n] = Shelf.leaf(x.id, n) }
            // 圈完以后书里可能又写过字，照现在的样子重新认一遍
            guard let l = seen[n], let now = Gather.pieces(l, n).filter({ $0.same(p) }).min(by: { abs($0.spot.seg - p.spot.seg) < abs($1.spot.seg - p.spot.seg) }) else { return nil }
            var note = "", home: String?
            if x.book != nil { guard let k = try? paper.mark(now, book: x.id) else { return nil }; note = k; seen[n] = nil } else { let k = paper.mark(now, scroll: s); note = k.note; home = k.scroll }
            let things = paper.streams[s].bag?.list ?? [], quote = Pick.quote(now.whole) { Things.words($0, things) }
            var chapter: String?
            if let b = x.book { var i = min(n, b.pages.count - 1); while i > 0, b.pages[i].more { i -= 1 }; chapter = b.shown(b.pages[i].title) }
            let c = Clip(book: x.book?.id, scroll: home, note: note, name: x.name, chapter: chapter == x.name ? nil : chapter, page: n, material: u.material, face: u.face, simple: paper.streams[s].simple ? true : nil, plain: u.plain, spot: u.face == "sanjia" ? u.spot : nil)
            return Pick(note: note, clip: quote.isEmpty ? nil : c, quote: quote, text: now.kind == .ai ? "" : now.text)
        }
        if let b = x.book { forget(b.id); writeLeaf(s) }
        return out
    }

    /// 拿着这几条去写。fresh：新起一篇；不然放进写着的那一篇
    func weave(_ all: [Gather.Piece], from x: Source, fresh: Bool) {
        guard let s = here else { return }
        let id = paper.streams[s].id, look = paper.streams[s].universe.shape.dress, from = all.map { spots[$0.id] }
        contents = false; footnote = nil
        if noting != nil { endNoting() }
        if calm { immerse(false, quiet: true) }
        if pending != nil { keep() }
        stopWriting(keepKeyboard: true); clearChoice(); tidied = nil
        let bring = carry(all, from: x)
        guard !bring.isEmpty else { letGo(); return say("这一条找不到了，回书里看看") }
        guard let s = paper.streams.firstIndex(where: { $0.id == id }) else { return }
        var to: (s: Int, seg: Int)?
        if !fresh, let a = ongoing {
            if let seg = paper.put(bring, into: a) { to = (a, seg) } else { letGo(); open(paper.streams[a].id); picks = []; return say("都已经在《\(paper.name(a))》里了") }
        }
        if to == nil, let r = paper.essay(bring, after: s, universe: look) { to = (r.stream, r.seg) }
        guard let to else { return }
        picks = []; land(to.s, to.seg, bring, from)
    }

    /// 批注的纸条上点「接着写」
    func weaveNote(fresh: Bool) {
        guard let n = noting, let s = paper.streams.firstIndex(where: { $0.glosses.contains { $0.id == n.id } }), let x = source(s), let at = paper.glossed(s).first(where: { $0.gloss.id == n.id })?.spans.first, let page = paper.find(at.seg).map({ paper.streams[$0.s].segs[$0.g].page }) else { return }
        noted(n.text)
        let raw = paper.quote(n.id)
        if x.book != nil { writeLeaf(s) }
        guard let l = x.book == nil ? paper.leaf(s, x: 0, y: 0) : Shelf.leaf(x.id, page), let p = Gather.pieces(l, page).first(where: { $0.kind == .gloss && $0.text == n.text && $0.whole == raw }) else { return say("没存上，看看手机还有没有空间") }
        spots[p.id] = CGRect(x: 34, y: view.bounds.height - max(view.keyboard, 30) - noteHigh, width: view.bounds.width - 68, height: noteHigh * 0.7)
        weave([p], from: x, fresh: fresh)
    }

    /// 在文章里再取一条，接在光标那一段后面
    func fetch(_ p: Gather.Piece, from x: Source) {
        guard let s = here, paper.streams[s].article else { taking = false; return }
        if let k = p.key, paper.taken(s).contains(k) { return say("这一条已经在纸上了") }
        let id = paper.streams[s].id, bring = carry([p], from: x), at = [spots[p.id]]
        guard !bring.isEmpty, let s = paper.streams.firstIndex(where: { $0.id == id }) else { return say("这一条找不到了，回书里看看") }
        let cursor = penAt.flatMap { c in paper.streams[s].segs.contains { $0.id == c.seg } ? c : nil }
        guard let seg = paper.put(bring, into: s, at: cursor) else { return say("这一条已经在纸上了") }
        taking = false
        land(s, seg, bring, at)
    }

    /// 铺好了：从手指点的地方飞过去，字从朱色干成墨色，光标接在末尾
    private func land(_ s: Int, _ seg: Int, _ bring: [Pick], _ from: [CGRect?]) {
        let id = paper.streams[s].id, calmly = !Motion.shared.going || PaperView.plain
        touch(s)
        if !calmly {
            // 每一条的原句和批注，一起从列表里那一行飞出来
            let names = Dictionary(bring.enumerated().map { ($1.note, $0) }, uniquingKeysWith: { a, _ in a })
            var last: Int?
            for g in paper.streams[s].segs {
                if let k = g.clip?.note ?? g.key { last = names[k] } else if g.ink != .mine { last = nil }
                guard let n = last, n < 12, g.ink != .title else { continue }
                if g.ink == .mine { wet.insert(g.id) }
                if let r = from.indices.contains(n) ? from[n] : nil { view.launch[g.id] = (g.clip == nil ? r.offsetBy(dx: 0, dy: r.height * 0.5) : r, Float(n) * 0.07) }
                if g.ink == .mine { last = nil }
            }
        }
        let drying = wet; view.drying = drying
        view.stock(PaperView.stuff(paper))
        refresh(animated: !calmly)
        view.land(down: view.down[id] ?? 0, id)
        view.read(id, animated: !calmly)
        if let (s, g) = paper.find(seg) { write(in: seg, at: paper.streams[s].segs[g].chars.count) }
        syncUniverse(); buzz(); save()
        guard !drying.isEmpty else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.9))
            guard let self else { return }
            self.wet = []; self.refresh()
            try? await Task.sleep(for: .seconds(0.2)); self.view.drying = []
        }
    }

    /// 「批」：先把拼音落定、记住光标，再摆出来挑
    func openTaking() {
        if pending != nil { keep() }
        let was = penSeg.flatMap { p in paper.find(p).flatMap { f in f.g > 0 ? paper.streams[f.s].segs[f.g - 1].id : nil } }
        stopWriting()
        if let c = penAt, paper.find(c.seg) == nil { penAt = was.map { ($0, 0) } }
        clearChoice(); taking = true
    }
    /// 不取了：光标还回原处
    func closeTaking() {
        taking = false
        guard let c = penAt, let (s, g) = paper.find(c.seg), paper.streams[s].id == view.current else { return }
        if paper.streams[s].segs[g].clip != nil { if let n = paper.below(c.seg) { refresh(); write(in: n.seg, at: n.index) } } else { write(in: c.seg, at: c.index) }
    }

    // MARK: 在文章里点

    /// 点了原句：在它下面写
    func writeBelow(_ clip: Int) {
        stopWriting(keepKeyboard: true)
        guard let n = paper.below(clip) else { return }
        refresh(); write(in: n.seg, at: n.index)
    }

    /// 点了出处：回书里那一句看看
    func visit(_ seg: Int) {
        guard let (s, g) = paper.find(seg), let c = paper.streams[s].segs[g].clip else { return }
        let quote = paper.streams[s].segs[g].text, essay = paper.streams[s].id
        if pending != nil { keep() }
        stopWriting(); clearChoice()
        if calm { immerse(false, quiet: true) }
        if let b = c.book {
            guard let i = paper.streams.firstIndex(where: { $0.book == b }), let card = Shelf.card(b) else { return say("这本书已经取下了") }
            writeLeaf(i)
            let r = Gather.origin(c, quote, pages: card.pages.count) { Shelf.leaf(b, $0) }, id = paper.streams[i].id
            view.read(id); syncUniverse(); go(to: r.spot)
            away = Away(essay: essay, at: id, page: r.spot.page); buzz()
            return
        }
        guard let k = c.scroll, let i = paper.streams.firstIndex(where: { $0.key == k && !$0.article }) else { return say("那一卷已经不在了") }
        let r = Gather.origin(c, quote, pages: 1) { _ in paper.leaf(i, x: 0, y: 0) }, id = paper.streams[i].id
        view.read(id); syncUniverse(); away = Away(essay: essay, at: id, page: paper.streams[i].page); buzz()
        guard paper.streams[i].segs.indices.contains(r.spot.seg), let b = view.board.box(paper.streams[i].segs[r.spot.seg].id) else { return }
        let n = paper.streams[i].segs[r.spot.seg].chars.count, a = min(max(0, r.spot.at), n), z = view.board.rects(b, a..<min(n, a + max(1, r.spot.count)))
        view.show(z.isEmpty ? [b.rect] : z, in: b.stream); glow(b.stream, z)
    }
    /// 回文章，停在走之前的地方
    func backToEssay() {
        guard let a = away else { return }
        away = nil; footnote = nil; clearChoice(); stopWriting()
        if paper.streams.contains(where: { $0.id == a.essay }) { view.read(a.essay); syncUniverse(); buzz() } else { say("那一篇已经不在了") }
    }
    /// 翻到写进的那一篇
    func openEssay(_ s: Int) { guard paper.streams.indices.contains(s) else { return }; away = nil; contents = false; taking = false; view.read(paper.streams[s].id); syncUniverse(); buzz() }

    // MARK: 按住原句，折起来挪

    /// 手指按着的是不是纸条
    func strip(_ hit: Board.Hit) -> Int? {
        switch hit {
        case .source(let seg): seg
        case .char(let seg, _): paper.find(seg).flatMap { paper.streams[$0.s].segs[$0.g].clip != nil ? seg : nil }
        default: nil
        }
    }
    func foldUp(_ seg: Int, at p: CGPoint) {
        guard folding == nil, working == nil, arrival == nil, let (s, _) = paper.find(seg) else { return }
        let id = paper.streams[s].id
        if pending != nil { keep() }
        stopWriting(); clearChoice(); footnote = nil; endNoting()
        guard let s = paper.streams.firstIndex(where: { $0.id == id }) else { return }
        let st = paper.streams[s], all = paper.blocks(s)
        guard let k = all.firstIndex(where: { st.segs[$0.lowerBound].id == seg }) else { return }
        let rows = all.map { r -> FoldView.Row in
            let q = st.segs[r.lowerBound], own = st.segs[r].dropFirst().first { !$0.chars.allSatisfy(\.isWhitespace) }
            return .init(seg: q.id, quote: st.shown(q), rest: Array((own.map { st.shown($0) } ?? []).drop(while: \.isWhitespace).prefix { !$0.isNewline }), clip: q.clip!)
        }
        let f = FoldView(rows, held: k, at: p, universe: st.universe, in: view.bounds)
        folding = f; f.alpha = 0; view.addSubview(f)
        UIView.animate(withDuration: Motion.fade(0.18)) { f.alpha = 1 }
        buzz(); say("拖着换先后，拖到最底下是揭下来")
    }
    /// 松手。打断了就原样展开
    func unfold(_ stop: Bool) {
        guard let f = folding else { return }
        folding = nil; note = nil; f.stop()
        let seg = f.rows[f.held].seg
        if !stop, let (s, _) = paper.find(seg) {
            if f.hot { paper.peel(seg); say("揭下来了，字留在纸上，批注还在书里") }
            else if f.place != f.held { paper.move(s, f.held, to: f.place) }
            touch(s); refresh(); save(); buzz()
            if let b = view.board.box(seg) { view.show([b.slip?.rect ?? b.rect], in: b.stream) }
        }
        UIView.animate(withDuration: Motion.fade(0.22)) { f.alpha = 0 } completion: { _ in f.removeFromSuperview() }
    }
    /// 旁白用的：往前挪、往后挪、揭下来
    func shift(_ seg: Int, by n: Int) {
        guard let (s, _) = paper.find(seg), let k = paper.blocks(s).firstIndex(where: { paper.streams[s].segs[$0.lowerBound].id == seg }) else { return }
        stopWriting(); paper.move(s, k, to: min(max(0, k + n), paper.blocks(s).count - 1)); refresh(); save(); buzz()
    }
    func peelOff(_ seg: Int) { stopWriting(); paper.peel(seg); refresh(); save(); say("揭下来了，字留在纸上，批注还在书里") }
}

extension Gather.Piece {
    /// 说的是同一条：书里别处写过字，位置会变，话不变
    func same(_ p: Self) -> Bool { spot.page == p.spot.page && kind == p.kind && (key != nil && key == p.key || text == p.text && whole == p.whole && (abs(spot.seg - p.spot.seg) < 3 || kind == .mine && !text.isEmpty && text.count > 8)) }
}

// MARK: 折起来的样子

/// 整篇折成一行行（竖排是一栏栏）：一张原句和它下面写的第一行
final class FoldView: UIView {
    struct Row { let seg: Int, quote: [Character], rest: [Character], clip: Clip }
    let rows: [Row], held: Int
    /// 现在排在第几个；手指在不在底下「揭下来」那一块
    private(set) var place: Int, hot = false
    private let flat: Bool, step: CGFloat, start: CGPoint, gone = UILabel()
    private var order: [Int], tiles: [UIView] = [], off: CGFloat = 0, finger: CGPoint, armed: Bool, clock: CADisplayLink?
    private var pos: CGFloat { flat ? finger.y : bounds.width - finger.x }
    private var length: CGFloat { flat ? bounds.height - 110 : bounds.width }
    private var total: CGFloat { CGFloat(rows.count) * step }

    init(_ rows: [Row], held: Int, at p: CGPoint, universe: Universe, in box: CGRect) {
        self.rows = rows; self.held = held; place = held; flat = universe.shape.flat; step = flat ? 78 : 80; start = p; finger = p; order = Array(rows.indices); armed = p.y < box.height - 104
        super.init(frame: box)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]; isUserInteractionEnabled = false; accessibilityIdentifier = "折起来"
        let m = Multiverse.material(universe.material)
        backgroundColor = Photos.image(m.folder.appending(path: "base.jpg")).map { UIColor(patternImage: UIImage(cgImage: $0, scale: 3, orientation: .up)) } ?? UIColor(red: CGFloat(m.base.x), green: CGFloat(m.base.y), blue: CGFloat(m.base.z), alpha: 1)
        let ink = UIColor(red: CGFloat(m.mine.x), green: CGFloat(m.mine.y), blue: CGFloat(m.mine.z), alpha: 1), size = flat ? CGSize(width: min(box.width - 44, 620), height: 68) : CGSize(width: 70, height: box.height * 0.6)
        let hand = universe.hand.map { Multiverse.body(Multiverse.face($0)) } ?? Multiverse.body(universe), top = max(62, box.height * 0.08)
        for (i, r) in rows.enumerated() {
            let v = UIView(frame: CGRect(origin: CGPoint(x: flat ? (box.width - size.width) / 2 : 0, y: flat ? 0 : top), size: size))
            let paper = UIImageView(image: Self.strip(r, size, flat: flat, form: universe.shape)), rest = UIImageView(image: Self.line(r.rest, hand, flat ? CGSize(width: size.width - 14, height: 28) : CGSize(width: 28, height: size.height - 14), ink: ink, size: 16, flat: flat))
            paper.frame.origin = flat ? CGPoint(x: -4, y: -4) : CGPoint(x: size.width - 38 - 4, y: -4); rest.frame.origin = flat ? CGPoint(x: 14, y: 38) : CGPoint(x: 0, y: 14); rest.alpha = 0.78
            v.addSubview(paper); v.addSubview(rest); addSubview(v); tiles.append(v)
            if i == held { v.layer.shadowColor = UIColor.black.cgColor; v.layer.shadowOpacity = 0.3; v.layer.shadowRadius = 10; v.layer.shadowOffset = CGSize(width: 0, height: 8) }
        }
        bringSubviewToFront(tiles[held])
        gone.text = "拖到这里揭下来，你写的字留着"; gone.font = UIFont(name: Face.kai, size: 16); gone.textAlignment = .center; gone.textColor = ink; gone.layer.borderWidth = 0.7; gone.layer.borderColor = ink.withAlphaComponent(0.35).cgColor
        gone.frame = CGRect(x: 22, y: box.height - 92, width: box.width - 44, height: 58); insertSubview(gone, at: 0)
        // 按着的那条就停在手指底下，别的照先后排在它上下
        off = pos - step / 2 - CGFloat(held) * step
        off = total + 20 <= length ? max(20, min(off, length - total)) : max(length - total, min(off, 20))
        put(animated: false)
        let c = CADisplayLink(target: self, selector: #selector(roll)); c.add(to: .main, forMode: .common); clock = c
    }
    required init?(coder: NSCoder) { fatalError() }

    func stop() { clock?.invalidate(); clock = nil }
    /// 手指走到哪里，按着的那条就在哪里
    func move(_ p: CGPoint) {
        finger = p
        let low = p.y > bounds.height - 104
        if !low { armed = true }          // 在屏幕底下按一下就松手的，不算要揭
        if hot != (low && armed) { hot = low && armed; gone.backgroundColor = hot ? UIColor(red: 0.66, green: 0.20, blue: 0.14, alpha: 0.9) : .clear; gone.textColor = hot ? .white : UIColor(cgColor: gone.layer.borderColor ?? UIColor.gray.cgColor).withAlphaComponent(1); UISelectionFeedbackGenerator().selectionChanged() }
        sort(); put(animated: true)
    }
    private func sort() {
        guard !hot, abs(finger.x - start.x) + abs(finger.y - start.y) > 6 || place != held else { return }
        let j = max(0, min(order.count - 1, Int(((pos - off) / step).rounded(.down))))
        guard j != place else { return }
        order.remove(at: place); order.insert(held, at: j); place = j; UISelectionFeedbackGenerator().selectionChanged()
    }
    private func put(animated: Bool) {
        func at(_ z: CGFloat) -> CGAffineTransform { flat ? .init(translationX: 0, y: z + 5) : .init(translationX: bounds.width - z - 75, y: 0) }
        let go = { for (j, i) in self.order.enumerated() where i != self.held { self.tiles[i].transform = at(self.off + CGFloat(j) * self.step) } }
        if animated { UIView.animate(withDuration: Motion.fade(0.2), delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) { go() } } else { go() }
        let z = pos - step / 2, side = flat ? CGPoint(x: (finger.x - start.x) * 0.25, y: 0) : CGPoint(x: 0, y: finger.y - start.y)
        tiles[held].transform = at(z).concatenating(.init(translationX: side.x, y: side.y)).scaledBy(x: 1.03, y: 1.03)
    }
    /// 拖到边上，后面的自己让出来
    @objc private func roll() {
        guard total + 20 > length, !hot else { return }
        let was = off
        if pos > length - 50 { off = max(length - total, off - 5) } else if pos < 60 { off = min(20, off + 5) }
        if off != was { sort(); put(animated: false) }
    }

    /// 一截撕下来的纸，写着原句的头几个字
    private static func strip(_ r: Row, _ size: CGSize, flat: Bool, form: Form) -> UIImage {
        let box = flat ? CGSize(width: size.width, height: 36) : CGSize(width: 38, height: size.height), m = Multiverse.material(PaperView.material(of: r.clip, form)), photo = Photos.image(m.folder.appending(path: "base.jpg")).map { UIImage(cgImage: $0, scale: 3, orientation: .up) }
        return UIGraphicsImageRenderer(size: CGSize(width: box.width + 8, height: box.height + 8)).image { c in
            let g = c.cgContext, b = CGRect(x: 4, y: 4, width: box.width, height: box.height)
            // 毛边：每两点咬进去一点点
            var seed = UInt64(truncatingIfNeeded: r.seg &* 2_654_435_761) | 1
            func bite() -> CGFloat { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return CGFloat(seed % 100) / 100 * 1.6 }
            let p = UIBezierPath(); p.move(to: CGPoint(x: b.minX, y: b.minY))
            for x in stride(from: b.minX + 2, to: b.maxX, by: 2.3) { p.addLine(to: CGPoint(x: x, y: b.minY + bite())) }
            for y in stride(from: b.minY + 2, to: b.maxY, by: 2.3) { p.addLine(to: CGPoint(x: b.maxX - bite(), y: y)) }
            for x in stride(from: b.maxX - 2, to: b.minX, by: -2.3) { p.addLine(to: CGPoint(x: x, y: b.maxY - bite())) }
            for y in stride(from: b.maxY - 2, to: b.minY, by: -2.3) { p.addLine(to: CGPoint(x: b.minX + bite(), y: y)) }
            p.close()
            g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.4).cgColor); UIColor.white.setFill(); p.fill(); g.restoreGState()
            g.saveGState(); p.addClip(); photo?.drawAsPattern(in: b); g.restoreGState()
            if m.dark { UIColor(white: 0.85, alpha: 0.35).setStroke(); p.lineWidth = 0.6; p.stroke() }
            let ink = UIColor(red: CGFloat(m.text.x), green: CGFloat(m.text.y), blue: CGFloat(m.text.z), alpha: 1)
            line(r.quote, Board.face(r.clip), flat ? CGSize(width: b.width - 28, height: 36) : CGSize(width: 38, height: b.height - 24), ink: ink, size: 17, flat: flat).draw(at: flat ? CGPoint(x: 18, y: 4) : CGPoint(x: 4, y: 16))
        }
    }
    /// 一行字，写不下的不写
    private static func line(_ c: [Character], _ f: Face, _ box: CGSize, ink: UIColor, size: CGFloat, flat: Bool) -> UIImage {
        let most = max(1, Int((flat ? box.width : box.height) / (size * 1.06)) - 1), c = Array(c.filter { !$0.isNewline }), t = c.count > most ? c.prefix(most) + ["…"] : c[...]
        let l = Layout.seg(Array(t), face: f, style: .init(size: size, pitch: flat ? box.height : box.width, track: 1.04, top: 0, bottom: 9999)), row = flat ? Layout.lines(Array(t), face: f, style: .init(size: size, pitch: box.height, track: 1.02)) : l
        return UIGraphicsImageRenderer(size: box).image { x in
            let g = x.cgContext; g.textMatrix = .identity; g.setFillColor(ink.cgColor)
            for q in row.glyphs {
                let at = flat ? CGPoint(x: q.x, y: q.y) : CGPoint(x: box.width + q.x, y: q.y)
                guard at.y < box.height + 4, at.x > -4 else { continue }
                g.saveGState(); g.translateBy(x: at.x, y: at.y); g.scaleBy(x: 1, y: -1)
                if q.key.turned { g.rotate(by: -.pi / 2) }
                var one = q.key.glyph, p = CGPoint(x: -q.mid.x, y: -q.mid.y); CTFontDrawGlyphs(q.font, &one, &p, 1, g); g.restoreGState()
            }
        }
    }
}

// MARK: 挑批注的清单

/// 毛笔圈的一个圈
struct Ring: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 17, y: 2.6))
        p.addCurve(to: CGPoint(x: 2.7, y: 15.2), control1: CGPoint(x: 8.6, y: 1.4), control2: CGPoint(x: 2.4, y: 7.6))
        p.addCurve(to: CGPoint(x: 15.4, y: 27.3), control1: CGPoint(x: 3, y: 22.6), control2: CGPoint(x: 8.7, y: 27.5))
        p.addCurve(to: CGPoint(x: 27.3, y: 15), control1: CGPoint(x: 22.7, y: 27.1), control2: CGPoint(x: 27.4, y: 21.6))
        p.addCurve(to: CGPoint(x: 14.8, y: 2.9), control1: CGPoint(x: 27.2, y: 8.2), control2: CGPoint(x: 22.2, y: 3))
        return p.applying(.init(scaleX: r.width / 30, y: r.height / 30))
    }
}

/// 一本书的批注。圈：点前面的圈挑几条，点字翻到那一处；取：点哪条拿哪条
struct NoteList<Fold: View>: View {
    enum Mode { case circle, take }
    let desk: Desk, source: Desk.Source, chapters: [Gather.Chapter], mode: Mode
    /// 两处之间折起来的那一道，只在不多的时候画
    var crease: (Int) -> Fold
    @State private var word = ""
    @State private var open: Set<Int> = []

    private var all: [Gather.Piece] { chapters.flatMap(\.pieces).filter { mode == .circle || $0.kind != .ai } }
    private var many: Bool { all.count > 30 }

    var body: some View {
        let used = desk.paper.used, now = desk.paper.streams.firstIndex { $0.id == desk.view.current }
        VStack(spacing: 0) {
            if many {
                TextField("", text: $word, prompt: Text("找一句，或一个词").foregroundStyle(Kit.ink.opacity(0.4))).font(Kit.font(18)).foregroundStyle(Kit.ink).tint(Kit.red).autocorrectionDisabled().textInputAutocapitalization(.never).padding(.horizontal, 20).frame(height: 46).accessibilityIdentifier("找批注")
                Rectangle().fill(Kit.ink.opacity(0.14)).frame(height: 0.5)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(chapters.enumerated()), id: \.element.id) { i, c in
                        let some = c.pieces.filter { (mode == .circle || $0.kind != .ai) && hit($0) }
                        if !many, mode == .circle, let n = Optional(c.folded + (i > 0 ? chapters[i - 1].tail : 0)), n > 0 { crease(n) }
                        if !some.isEmpty {
                            if many { chapter(c, some) }
                            else if source.book != nil { Text(shown(c.title)).font(Kit.font(15)).foregroundStyle(Kit.ink.opacity(0.6)).padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 2) }
                            if !many || !word.isEmpty || open.contains(c.page) {
                                ForEach(some) { p in
                                    if !many, mode == .circle, p.folded > 0 { crease(p.folded) }
                                    row(p, p.key.flatMap { used[$0] }, now)
                                }
                            }
                        }
                    }
                    if many, !word.isEmpty, !all.contains(where: hit) { Text("没有找到").font(Kit.font(15)).foregroundStyle(Kit.ink.opacity(0.6)).frame(maxWidth: .infinity).padding(.vertical, 40) }
                }.padding(.vertical, 8)
            }
        }
        .onAppear { if open.isEmpty, let c = chapters.last(where: { $0.page <= (source.book == nil ? 0 : desk.page) }) ?? chapters.first { open = [c.page] } }
    }
    private func shown(_ t: String) -> String { source.book?.shown(t) ?? t }
    private func hit(_ p: Gather.Piece) -> Bool {
        let w = word.trimmingCharacters(in: .whitespaces); guard !w.isEmpty else { return true }
        let f = String(w.map(Gather.fold)); return String((p.quote + "\n" + p.text).map(Gather.fold)).contains(f)
    }
    static func count(_ n: Int) -> String { n < 10 ? String(Array("一二三四五六七八九十")[n]) : "\(n + 1)" }

    private func ring(_ on: Bool, _ mark: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            ZStack {
                Ring().stroke(Kit.red.opacity(on ? 0.95 : 0.28), style: .init(lineWidth: on ? 1.9 : 1.1, lineCap: .round)).frame(width: 26, height: 26)
                Text(mark).font(Kit.font(mark.count > 1 ? 13 : 16)).foregroundStyle(Kit.red)
            }.frame(width: 46, height: 46).contentShape(.rect)
        }.buttonStyle(Press()).accessibilityLabel(name).accessibilityIdentifier("圈").accessibilityValue(mark).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func chapter(_ c: Gather.Chapter, _ some: [Gather.Piece]) -> some View {
        let own = some.filter { $0.kind != .ai }, n = own.count { desk.circled($0) != nil }, on = !word.isEmpty || open.contains(c.page)
        return HStack(spacing: 0) {
            if mode == .circle { ring(n > 0, n == own.count && n > 0 ? "全" : n > 0 ? "\(n)" : "", "圈这一章") { desk.circle(all: own) }.padding(.leading, 6) }
            Button { if open.contains(c.page) { open.remove(c.page) } else { open.insert(c.page) } } label: {
                HStack { Text(shown(c.title)).font(Kit.font(17)).lineLimit(1); Spacer(minLength: 8); Text("\(some.count) 条").font(Kit.font(13)).foregroundStyle(Kit.ink.opacity(0.55)) }
                    .padding(.leading, mode == .circle ? 4 : 20).padding(.trailing, 20).frame(minHeight: 46).contentShape(.rect)
            }.buttonStyle(Press()).accessibilityIdentifier("批注-章-\(c.page)").accessibilityValue(on ? "摊开" : "收着")
        }
    }

    private func row(_ p: Gather.Piece, _ at: Int?, _ now: Int?) -> some View {
        let k = desk.circled(p), mine = at != nil && at == now
        return HStack(alignment: .top, spacing: 0) {
            if mode == .circle {
                if p.kind == .ai { Color.clear.frame(width: 46, height: 46).padding(.leading, 6) }
                else { ring(k != nil, k.map { Self.count($0) } ?? "", (k == nil ? "圈上：" : "不圈：") + p.text) { desk.circle(p) }.padding(.leading, 6) }
            }
            VStack(alignment: .leading, spacing: 4) {
                Button { if mode == .take { desk.fetch(p, from: source) } else { desk.go(to: p.spot) } } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        if !p.quote.isEmpty { Text(shown(p.quote)).font(Kit.font(15)).foregroundStyle(Kit.ink.opacity(0.62)).lineLimit(3) }
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if p.kind != .mine { Text(p.kind == .gloss ? "批" : "升").font(Kit.font(12)).foregroundStyle(Kit.red).padding(3).overlay(Rectangle().strokeBorder(Kit.line.opacity(0.7), lineWidth: 0.7)) }
                            Text(p.kind == .ai ? shown(p.text) : p.text).font(Kit.font(19)).foregroundStyle(p.kind == .ai ? Kit.ink : Kit.red).multilineTextAlignment(.leading)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { desk.spots[p.id] = $0 }
                }.buttonStyle(Press()).accessibilityIdentifier(mode == .take ? "可取的" : "写过的")
                if let at {
                    Button { if !mine { desk.openEssay(at) } } label: { Text(mine && mode == .take ? "在纸上了" : "写进了《\(desk.paper.name(at))》").font(Kit.font(12)).foregroundStyle(Kit.ink.opacity(0.55)).lineLimit(1).frame(minHeight: 26, alignment: .leading).contentShape(.rect) }
                        .buttonStyle(Press()).disabled(mine).accessibilityIdentifier("写进了")
                }
            }.padding(.leading, mode == .circle ? 4 : 20).padding(.trailing, 20).padding(.vertical, 9).opacity(mine && mode == .take ? 0.45 : 1)
        }
    }
}

/// 写着文章的时候，再取一条
struct TakePanel: View {
    let desk: Desk
    @State private var all: [Desk.Source]?
    @State private var on: String?
    @State private var chapters: [Gather.Chapter]?

    var body: some View {
        VStack(spacing: 0) {
            if let all, !all.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 22) {
                        ForEach(all) { x in
                            Button { on = x.id } label: { Text(x.name).font(Kit.font(18)).foregroundStyle(on == x.id ? Kit.red : Kit.ink).lineLimit(1).frame(height: 44).overlay(alignment: .bottom) { Rectangle().fill(on == x.id ? Kit.red : .clear).frame(height: 1.5) }.contentShape(.rect) }
                                .buttonStyle(Press()).accessibilityIdentifier("批注来自-\(x.name)").accessibilityAddTraits(on == x.id ? .isSelected : [])
                        }
                    }.padding(.horizontal, 20)
                }.padding(.top, 4)
                Rectangle().fill(Kit.ink.opacity(0.14)).frame(height: 0.5)
                if let x = all.first(where: { $0.id == on }), let chapters { NoteList(desk: desk, source: x, chapters: chapters, mode: .take) { _ in EmptyView() }.id(x.id).frame(height: 360) } else { Color.clear.frame(height: 360) }
            } else if all != nil { Text("还没有批过的书。沉浸着读的时候，点一句就能批").font(Kit.font(16)).foregroundStyle(Kit.ink.opacity(0.65)).multilineTextAlignment(.center).padding(.horizontal, 30).padding(.vertical, 50) }
            else { Color.clear.frame(height: 200) }
            Rectangle().fill(Kit.ink.opacity(0.14)).frame(height: 0.5)
            Button { Reach.pressed(); desk.closeTaking() } label: { Text("合上").font(Kit.font(17)).foregroundStyle(Kit.red).frame(maxWidth: .infinity).frame(height: 50).contentShape(.rect) }
                .buttonStyle(Press()).accessibilityIdentifier("合上").modifier(Reachable(id: "合上", act: { desk.closeTaking() }))
        }
        .sheet()
        .task {
            let a = await desk.sources(); all = a
            // 先翻开这一篇里最后那张纸条的书
            let last = desk.paper.streams.first { $0.id == desk.view.current }?.segs.last { $0.clip != nil }?.clip?.book
            on = a.first { $0.id == last }?.id ?? a.first?.id
        }
        .task(id: on) { chapters = nil; if let x = all?.first(where: { $0.id == on }) { chapters = await desk.notes(of: x) } }
    }
}

/// 拿着几条去哪里写：没有写着的文章就一张新纸；有就多给一处
struct WeaveButtons: View {
    let desk: Desk, count: Int, size: CGFloat
    let go: (Bool) -> Void
    var body: some View {
        if let a = desk.ongoing {
            let t = desk.paper.name(a)
            one("放进《\(t.count > 5 ? String(t.prefix(4)) + "…" : t)》", "放进去") { go(false) }
            one("新起一篇", "新起一篇") { go(true) }
        } else { one(count > 1 ? "拿这 \(count) 条去写" : "接着写", "接着写") { go(true) } }
    }
    private func one(_ t: String, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button { Reach.pressed(); act() } label: { Text(t).font(Kit.font(size)).foregroundStyle(Kit.red).lineLimit(1).padding(.horizontal, 10).frame(height: 46).contentShape(.rect) }
            .buttonStyle(Press()).accessibilityIdentifier(id).modifier(Reachable(id: id, act: act))
    }
}
