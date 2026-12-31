import SwiftUI
import UIKit
import Translation

/// 桌前的人能做的事：读、写、圈、升级、换宇宙。没有模式，全看手上在做什么。
@Observable
final class Desk: NSObject, UITextViewDelegate {
    @ObservationIgnored let paper = Paper()
    @ObservationIgnored let view = PaperView()
    @ObservationIgnored let pen = Pen()

    // 界面要看的状态
    private(set) var writing = false { didSet { view.pinned = writing } }
    private(set) var choice: Choice?          // 圈起来的字
    var pending: Pending?        // AI 改完等你定夺
    private(set) var working: Upgrade? { didSet { view.working = working != nil } }
    private(set) var far = false
    private(set) var universe = Universe()
    private(set) var theme = ProcessInfo.processInfo.arguments.contains("-fresh") ? Theme() : Theme.load()
    /// 穿着主题时眼前的一身；纸就是空的
    private(set) var look: Theme.Look?
    @ObservationIgnored private var dim: Bool?
    private(set) var frames = 0
    private(set) var moving = 0
    var picking = false { didSet { if picking { hint = false; materials = Multiverse.materials } } }
    /// 正在台子上做一份新材质
    var making = false { didSet { if making { stopWriting() } } }
    /// 拍照取字的台子开着；rubInto 是往哪一款里添字
    var rubbing = false { didSet { if rubbing { stopWriting() } } }
    @ObservationIgnored var rubInto: Face?
    private(set) var materials = Multiverse.materials
    private(set) var faces = Multiverse.faces
    /// 眼前这一卷是哪本书；不是书就是空的
    private(set) var book: BookCard?
    private(set) var page = 0
    /// 正在放进来的书
    private(set) var arrival: Arrival?
    /// 排版完，等你看一眼
    var tidied: Tidied?
    /// 拉到头了，松手会怎样
    private(set) var tug: String?
    /// 沉浸着读：屏幕上只剩这一本，滑不出去。再点一下角上的印才出来
    private(set) var calm = false
    func immerse(_ on: Bool, quiet: Bool = false) {
        if on { hint = false; picking = false; contents = false; footnote = nil; clearChoice() }
        if !on { endNoting() }
        calm = on; view.calm = on; view.sink(on || tucked)
        lay()
        drawMarks()
        UserDefaults.standard.set(on, forKey: "calm")
        if !quiet { buzz(); say(on ? "只剩这一本了，上下滑也不会换书。点右下角\(look == nil ? "的「沉」" : "两个对着的箭头")出来" : "出来了，上下滑能换书") }
    }
    /// 沉浸时竖排的卷子横过来排，上下滑着读。选过就记住
    private(set) var across = UserDefaults.standard.bool(forKey: "across") && !ProcessInfo.processInfo.arguments.contains("-fresh")
    /// 眼前这一卷本来是竖的，才有横竖可换
    var turnable: Bool { !universe.base.fixed }
    func flip() {
        across.toggle(); UserDefaults.standard.set(across, forKey: "across")
        lay(); buzz(); save()
    }
    /// 照现在的选择排眼前这一卷。换了排法，还停在原来读到的那个字
    private func lay() {
        guard opened, let i = paper.streams.firstIndex(where: { $0.id == view.current }) else { return }
        let want = calm && across && !paper.streams[i].universe.base.fixed, id = paper.streams[i].id
        guard paper.streams.contains(where: \.universe.lying) || want, paper.streams[i].universe.lying != want else { return }
        endNoting(); stopWriting()
        hold(id) {
            for j in paper.streams.indices { paper.streams[j].universe.lying = j == i && want }
            universe = paper.streams[i].universe
            if !universe.rolls { fold(i) }
        }
    }
    /// 竖着排只摊开一页：别的先存好，收起来
    private func fold(_ s: Int) {
        guard paper.streams[s].sheets.count > 1 else { return }
        writeLeaf(s); coming = nil
        paper.keep(s, paper.streams[s].page..<paper.streams[s].page + 1)
        view.land(down: 0, paper.streams[s].id)
    }

    /// 字号。读的写的、四种样子都是它
    private(set) var zoom = Desk.kept
    private static var kept: CGFloat {
        let z = UserDefaults.standard.double(forKey: "zoom")
        let a = ProcessInfo.processInfo.arguments; return z > 0 && (!a.contains("-fresh") || a.contains("-zoom")) ? min(Layout.zooms.upperBound, max(Layout.zooms.lowerBound, z)) : 1
    }
    /// 换个字号重排，还停在原来读到的那个字
    func wear(zoom z: CGFloat) {
        let z = min(Layout.zooms.upperBound, max(Layout.zooms.lowerBound, (z * 20).rounded() / 20))
        guard z != zoom else { return }
        zoom = z; UserDefaults.standard.set(Double(z), forKey: "zoom")
        // 每一步都从头一次停的那个字算起，来回拖也不会越拖越远
        hold(view.current, mark) {
            // 别的页先收起来，只重排眼前这一页，后面的一边看一边接
            if let s = paper.streams.firstIndex(where: { $0.id == view.current }), paper.streams[s].sheets.count > 1 { writeLeaf(s); paper.keep(s, paper.streams[s].page..<paper.streams[s].page + 1) }
            Layout.zoom = z; coming = nil; view.cool()
        }
        if penSeg != nil { moveCaret() }
        UISelectionFeedbackGenerator().selectionChanged(); save()
    }
    /// 滑杆按下去的时候读到哪个字
    @ObservationIgnored private var mark: UInt32?
    func sizing(_ on: Bool) { mark = on ? word(view.current) : nil }
    /// 上回停在哪个字上、停在哪里
    @ObservationIgnored private var stuck: (id: Int, at: CGPoint, key: UInt32?)?
    /// 换个排法重排，还停在原来读到的那个字
    private func hold(_ id: Int, _ kept: UInt32? = nil, _ change: () -> Void) {
        // 没滑动过，就还是上回停的那个字：来回换样子不会越换越往前
        let key = kept ?? (stuck.map { $0.id == id && $0.at == CGPoint(x: view.off[id] ?? 0, y: view.down[id] ?? 0) } == true ? stuck!.key : word(id))
        if let key, let w = paper.whereIs(key), let (s, g) = paper.find(w.seg), paper.streams[s].book != nil { paper.streams[s].page = paper.streams[s].segs[g].page }
        change()
        refresh(animated: false)
        func spot() -> CGPoint? {
            guard let key, let w = paper.whereIs(key), let b = view.board.box(w.seg) else { return nil }
            let c = b.layout.carets[min(w.index, b.layout.carets.count - 1)]
            return CGPoint(x: b.x + c.x, y: b.y + c.y)
        }
        // 停的地方靠近这一页的末尾，后面还没接上，先接上再停
        if let p = spot(), let s = view.board.scroll(id), s.rolls, s.after, p.y - 70 > s.height - Layout.height { view.land(down: p.y - 70, id); for _ in 0..<4 { if !unroll(rush: true) { break } } }
        view.stay(at: spot(), in: id)
        stuck = (id, CGPoint(x: view.off[id] ?? 0, y: view.down[id] ?? 0), key)
    }
    /// 眼前读到的那个字。还在开头就是空的
    private func word(_ id: Int) -> UInt32? {
        guard let p = view.corner, case .char(let seg, let n) = view.board.hit(view.board.next(p, in: id), in: id), let (s, g) = paper.find(seg), !paper.streams[s].segs[g].ids.isEmpty else { return nil }
        return paper.streams[s].segs[g].ids[min(n, paper.streams[s].segs[g].ids.count - 1)]
    }

    // MARK: 整本连着

    /// 眼前摊开几页，给测试看
    var sheets: Int { paper.streams.first { $0.id == view.current }?.sheets.count ?? 0 }

    /// 正在排的下一页：排好了才接上去
    @ObservationIgnored var coming: (sheet: Paper.Sheet, st: Stream, next: Int)?

    /// 横排的书一章连着一章：离边上还有两三屏就把下一页备好接上，离得远的收起来。每画一张叫一次；还有活没干完就回答 true
    func unroll(rush: Bool) -> Bool {
        guard opened, arrival == nil, let s = paper.streams.firstIndex(where: { $0.id == view.current }), let b = paper.streams[s].book, paper.streams[s].universe.rolls, let sc = view.here else { coming = nil; return false }
        let h = Layout.height, d = view.down[sc.id] ?? 0, now = paper.streams[s].sheets
        if let p = sc.sheet(at: d + h * 0.4)?.page, p != paper.streams[s].page { paper.streams[s].page = p; footnote = nil; syncUniverse(); translateHere() }
        // 手上正写着、圈着的时候，上面不动
        let still = penSeg == nil && noting == nil && choice == nil && pending == nil && working == nil
        let low = sc.height - d - h, want: Int
        if now.upperBound < paper.streams[s].pages, low < h * 2.5 { want = now.upperBound }
        else if now.lowerBound > 0, d < h * 2, still { want = now.lowerBound - 1 }
        else {
            coming = nil
            if still, now.count > 1 { trim(s, sc, d) }
            return false
        }
        if coming?.sheet.book != b || coming?.sheet.page != want {
            view.cool()
            guard let l = paper.sheet(b, want) else { coming = nil; return false }
            var st = paper.streams[s]
            st.segs = l.segs; st.echoes = l.echoes; st.glosses = []
            st.segs = st.laid; st.echoes = []
            coming = (l, st, 0)
        }
        // 一张画面里只排几毫秒；眼看要滑到头了就一口气排完
        let edge = (want >= now.upperBound ? low : d) < h * 0.6, t = CACurrentMediaTime()
        while let c = coming, c.next < c.st.segs.count, rush || edge || CACurrentMediaTime() - t < 0.003 { view.warm(c.st, c.next); coming?.next += 1 }
        guard let c = coming, c.next >= c.st.segs.count else { return true }
        coming = nil
        let was = view.start(sc.id, paper.streams[s].page)
        guard paper.join(s, c.sheet) else { return false }
        stored[Self.key(b, want)] = c.sheet.leaf
        refresh(animated: false); view.cool()
        if let was, let new = view.start(sc.id, paper.streams[s].page), new != was { view.shift(sc.id, by: new - was); rebuild() }
        return true
    }

    /// 走远了的页存好收起来，整本书不进内存
    private func trim(_ s: Int, _ sc: Board.Scroll, _ d: CGFloat) {
        let h = Layout.height, now = paper.streams[s].sheets
        var r = now
        if sc.starts.count > 1, sc.starts[1].y < d - h * 4 { r = r.lowerBound + 1..<r.upperBound }
        else if let l = sc.starts.last, l.y > d + h * 5.5 { r = r.lowerBound..<r.upperBound - 1 }
        guard r != now, r.contains(paper.streams[s].page) else { return }
        writeLeaf(s)
        let was = view.start(sc.id, paper.streams[s].page)
        paper.keep(s, r)
        refresh(animated: false)
        if let was, let new = view.start(sc.id, paper.streams[s].page), new != was { view.shift(sc.id, by: new - was); rebuild() }
    }

    /// 停在眼前这一页往下 y 的地方；后面几页要先接上，不然够不着
    private func settle(_ s: Int, at y: CGFloat) {
        let id = paper.streams[s].id, n = paper.streams[s].page
        guard paper.streams[s].universe.rolls, paper.streams[s].book != nil else { return }
        for _ in 0..<5 { view.land(down: (view.start(id, n) ?? 0) + y, id); if !unroll(rush: true) { break } }
        view.land(id, x: 0, y: (view.start(id, n) ?? 0) + y, end: false)
        rebuild()
    }

    /// 眼前的字没摆全，或者镜头挪过了：照原样再摆一遍
    func rebuild() { refresh(animated: false); if choice != nil { showChoice() } }
    /// 沉浸时点一句，在旁边批一句。原文不动
    var noting: Noting?
    /// 写批注的纸条有多高，好把那一句让出来
    @ObservationIgnored var noteHigh: CGFloat = 110 { didSet { if abs(noteHigh - oldValue) > 1 { exposeNoted() } } }
    struct Noting: Equatable { let id: Int, quote: String, old: Bool; var text: String }
    var contents = false { didSet { if !contents { seeking = false }; if contents { hint = false; stopWriting(); clearChoice() } } }

    // 批注长成文章，做事的在 Weave.swift
    /// 眼前这一卷是一篇文章
    private(set) var essay = false
    /// 圈着的几条，先圈的在前
    var picks: [Gather.Piece] = []
    /// 正挑一条放进文章
    var taking = false
    /// 从文章里去看原处，还没回来
    var away: Away?
    /// 按住原句折起来了
    var folding: FoldView?
    /// 清单上每一条在屏幕哪里，好从那里飞过去
    @ObservationIgnored var spots: [String: CGRect] = [:]
    /// 光标上次停在哪里
    @ObservationIgnored var penAt: (seg: Int, index: Int)?
    /// 刚带过来、还是朱色的几段
    @ObservationIgnored var wet: Set<Int> = []
    /// 已经在 Word 文件夹里的书
    private(set) var nearby: [URL] = []
    var note: String?
    /// 点开的注释，和它的记号在屏幕哪里
    var footnote: Footnote?
    /// 点开来细看的图或表格
    var looking: Looking?
    struct Footnote: Equatable {
        let text: String, at: CGPoint
        /// 是译文：说的是哪一段的第几个字，接着还能批一句
        var seg: Int?, index = 0
    }
    struct Looking: Identifiable { let id: Int, thing: Thing, folder: URL, face: String }
    var hint = !UserDefaults.standard.bool(forKey: "hintSeen")

    /// done：下面摆出请 AI 改的那一排。tap：轻点选中的，旁边是系统的菜单
    struct Choice: Equatable { var seg: Int; var range: Range<Int>; var whole: Bool; var own: Bool; var done = false; var tap = false }
    enum Arrival {
        case reading(String)
        /// 正在写进手机，不能半路停
        case busy(String)
        case ready(Draft, Tidy.Count)
    }
    struct Tidied { var stream: Int, book: String?, count: Tidy.Count; var before: [Seg] = []; var after: [String] = [] }
    enum Pending {
        case rewrite(seg: Int, rev: Revision)
        case insert(seg: Int)
        var changes: Int { if case .rewrite(_, let r) = self { return r.changes }; return 1 }
        var isInsert: Bool { if case .insert = self { return true }; return false }
    }

    @ObservationIgnored var penSeg: Int?
    @ObservationIgnored private var holdStart: Int?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var saver: Task<Void, Never>?
    @ObservationIgnored private var noteTimer: Task<Void, Never>?
    @ObservationIgnored private var reader: Task<Void, Never>?
    /// 每本书摊开的那几页，上次存的是什么样
    @ObservationIgnored private var stored: [String: Leaf] = [:]
    private static func key(_ b: String, _ n: Int) -> String { "\(b)#\(n)" }
    func forget(_ b: String) { stored = stored.filter { !$0.key.hasPrefix(b + "#") } }

    override init() {
        super.init()
        view.desk = self
        Motion.shared.changed = { [weak view] in view?.motionChanged() }
        pen.delegate = self
        pen.configure()
        view.addSubview(pen)
        let args = ProcessInfo.processInfo.arguments
        if !args.contains("-fresh") { Self.keepOld() }
        if !args.contains("-fresh"), let d = try? Data(contentsOf: Paper.file), let p = try? JSONDecoder().decode(SavedPaper.self, from: d) {
            paper.load(p)
            if p.version > 1, let y = p.lastY { start = Int(y) }
        } else { Texts.fill(paper) }
        if args.contains("-fresh") { hint = true; for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix("spot") || k == "calm" || k == "across" { UserDefaults.standard.removeObject(forKey: k) } }
        #if DEBUG
        // 测试用：把样书放进 Word 文件夹
        if let i = args.firstIndex(of: "-samples"), i + 1 < args.count { FilePicker.samples(from: URL(fileURLWithPath: args[i + 1])) }
        // 截图用：把第一卷换到指定的宇宙
        if let i = args.firstIndex(of: "-world"), i + 2 < args.count, !paper.streams.isEmpty {
            paper.streams[0].universe = Universe(face: args[i + 1], material: args[i + 2], form: i + 3 < args.count ? Form(rawValue: args[i + 3])?.rawValue : nil)
            paper.streams[0].universe.skin = i + 4 < args.count && Skin.find(args[i + 4]) != nil ? args[i + 4] : Multiverse.material(args[i + 2]).pair
        }
        if args.contains("-dark") { view.overrideUserInterfaceStyle = .dark }
        #endif
        Layout.zoom = zoom
        for i in paper.streams.indices { if let b = paper.streams[i].book { stored[Self.key(b, paper.streams[i].page)] = paper.leaf(i, x: paper.streams[i].x, y: paper.streams[i].y) } }
        #if DEBUG
        if let i = args.firstIndex(of: "-book"), i + 1 < args.count { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.open(file: URL(fileURLWithPath: args[i + 1])) } }
        #endif
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(keyboard), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        nc.addObserver(self, selector: #selector(leave), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(comeBack), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// 换成这一版头一次打开：原来的纸先抄一份放在旁边，万一读不开也找得回来
    private static func keepOld() {
        let to = Paper.file.deletingLastPathComponent().appendingPathComponent("纸-升级前.json"), fm = FileManager.default
        guard !fm.fileExists(atPath: to.path), let d = try? Data(contentsOf: Paper.file) else { return }
        try? d.write(to: to, options: .atomic)
    }

    @ObservationIgnored private var start = 0
    @ObservationIgnored private var opened = false

    /// 尺寸定下来后，展开到上次离开的地方
    func open() {
        guard !opened, view.bounds.width > 0 else { return }
        opened = true
        if UserDefaults.standard.bool(forKey: "calm"), across, !ProcessInfo.processInfo.arguments.contains("-fresh"), !paper.streams.isEmpty {
            let i = min(max(0, start), paper.streams.count - 1)          // 上次是横着读的，存下的位置也是横着量的
            paper.streams[i].universe.lying = !paper.streams[i].universe.base.fixed
        }
        view.stock(PaperView.stuff(paper), wait: true)
        // 0.23 起横排有了格子，一章的长短变了：旧版存下的位置照旧的排法量，找到那个字再换
        let grid = UserDefaults.standard.bool(forKey: "ruled"); Ruled.on = grid
        view.refresh(paper, animated: false)
        view.restore(Dictionary(uniqueKeysWithValues: paper.streams.map { ($0.id, CGFloat($0.x)) }), Dictionary(uniqueKeysWithValues: paper.streams.map { ($0.id, CGFloat($0.y)) }))
        if !paper.streams.isEmpty {
            let s = min(max(0, start), paper.streams.count - 1)
            view.read(paper.streams[s].id, animated: false); settle(s, at: CGFloat(paper.streams[s].y))
        }
        if !grid {
            UserDefaults.standard.set(true, forKey: "ruled")
            let was = Dictionary(uniqueKeysWithValues: view.board.scrolls.map { ($0.id, $0.height) })
            hold(view.current) { Ruled.on = true }
            for s in view.board.scrolls where s.id != view.current && s.rule != nil { if let h = was[s.id], h > 0, let d = view.down[s.id], d > 0 { view.land(down: d * s.height / h, s.id) } }
        }
        syncUniverse()
        claim()
        if UserDefaults.standard.bool(forKey: "calm"), !ProcessInfo.processInfo.arguments.contains("-fresh") { immerse(true, quiet: true) }
        Task { AI.warmUp() }
    }

    func text(of seg: Int) -> String? { paper.echo(text: seg) ?? paper.find(seg).map { spoken($0.s, paper.streams[$0.s].shown(paper.streams[$0.s].segs[$0.g]), aloud: true) } }
    /// 去掉占位的记号，拷出去、念出来、交给 AI 的都是字
    private func spoken(_ s: Int, _ c: some Sequence<Character>, aloud: Bool = false) -> String { paper.streams[s].bag.map { Things.words(c, $0.list, spoken: aloud) } ?? String(c.map { $0 }) }

    /// 这一卷看成简体的时候，跟着换成简体
    private func seen(_ s: Int, _ t: String) -> String { paper.streams[s].shown(t) }

    // MARK: 手势传进来的事

    /// 手指一划就是在读：键盘自己退下，没写字的口子自己合上
    func startedReading() {
        seen()
        footnote = nil
        picking = false; contents = false; tidied = nil; taking = false
        endNoting()
        stopWriting()
        follow = false
    }

    /// 0.21 换了手势：用过旧版的，头一回打开说一声
    func greet() {
        let d = UserDefaults.standard, args = ProcessInfo.processInfo.arguments; defer { d.set(true, forKey: "gestures") }
        guard !hint, !args.contains("-fresh"), !d.bool(forKey: "gestures") || args.contains("-greet") else { return }
        say("手势换了：点一下选字，长按批注，点两下写字", 10)
    }
    private func seen() { if hint { hint = false; UserDefaults.standard.set(true, forKey: "hintSeen") } }

    /// 点一下：选中点到的那个词。回答紧接着再点一下算不算落笔：只是收起了什么、打开了什么的，不算
    @discardableResult func tapped(_ p: CGPoint, in id: Int) -> Bool {
        if taking { closeTaking(); return false }
        if picking || contents || tidied != nil { picking = false; contents = false; tidied = nil; return false }
        guard arrival == nil else { return false }
        if aloud.on { aloud.pause(); return false }                             // 念着的时候点一下纸，停一停、接着念
        if noting != nil { endNoting(); return false }
        if working != nil { return false }
        if let c = choice {
            // 点在选中的字上，菜单再出来一回；点别处收起来
            if c.tap, !c.done, view.selection.id == id, view.selection.rects.contains(where: { $0.insetBy(dx: -4, dy: -4).contains(p) }) { offer(after: 0.3) } else { clearChoice() }
            return true
        }
        if footnote != nil { footnote = nil; return false }
        seen()
        // 注释在旁边弹出来，图和表格点开细看；写着字的时候也一样
        if let n = view.board.note(at: p, in: id), let s = view.board.scroll(id), let (a, g) = paper.find(n.box.seg), let b = paper.streams[a].bag, let i = Things.index(paper.streams[a].segs[g].chars[n.char]) {
            stopWriting()
            footnote = Footnote(text: b.list[i].text, at: view.screen(n.at, in: s)); buzz()
            return false
        }
        if let l = view.board.plate(at: p, in: id) { look(at: l); return false }
        var hit = view.board.hit(p, in: id)
        // 点到 AI 改过的地方：退回这一处，再点又换回来
        if case .rewrite(let seg, var rev) = pending, case .char(seg, _) = hit, let b = view.board.box(seg) {
            let i = min(view.board.index(in: b, at: p, caret: false), b.count - 1)
            if let n = rev.part(at: i), !rev.parts[n].same {
                rev.parts[n].on.toggle()
                pending = .rewrite(seg: seg, rev: rev)
                paper.show(rev, in: seg)
                refresh(); buzz()
                return false
            }
        }
        if pending != nil { keep(); hit = view.board.hit(p, in: id) }
        // 纸条上的出处：写着字的时候也是点一下就回原处
        if case .source(let seg) = hit { visit(seg); return false }
        // 正写着字：点这一段是挪光标，点别处是写完了
        if let pen = penSeg {
            if case .char(pen, let i) = hit { write(in: pen, at: i) } else { stopWriting() }
            return true
        }
        choose(hit, at: p); return true
    }

    /// 连着点两下：在这里落笔。沉浸着读的时候，书上的字也能改；平时自己的字写在书的行间，原文不动
    func doubled(_ p: CGPoint, in id: Int) {
        guard arrival == nil, working == nil else { return }
        clearChoice(); footnote = nil
        if calm, !essay { press(p, in: id) } else { if pending != nil { keep() }; reach(view.board.hit(p, in: id)) }
    }

    // MARK: 轻点选中

    @ObservationIgnored private var offering: Task<Void, Never>?
    @ObservationIgnored private var told = false
    /// 把手摆不摆出来
    var gripped: Bool { choice.map { $0.tap || $0.done } == true && working == nil }

    private func choose(_ hit: Board.Hit, at p: CGPoint) {
        guard case .char(let seg, _) = hit, let b = view.board.box(seg), let (s, g) = paper.find(seg), !paper.streams[s].segs[g].chars.isEmpty else { return tell() }
        let sg = paper.streams[s].segs[g], i = max(0, min(view.board.index(in: b, at: p, caret: false), sg.chars.count - 1)), r = Words.at(sg.chars, i)
        // 离字远着呢，是点在空白上
        guard view.board.rects(b, i..<i + 1).contains(where: { $0.insetBy(dx: -26, dy: -26).contains(p) }) else { return tell() }
        choice = Choice(seg: seg, range: r, whole: false, own: sg.ink != .print, tap: true)
        showChoice(); buzz(); offer(after: 0.32)
    }
    private func tell() { tuck(false); steered.run = 0; if !told { told = true; say("点两下，在这里写字") } }

    /// 菜单等一小会儿再出来：万一接着还有第二下，那是要写字
    func offer(after t: Double = 0.05) {
        offering?.cancel()
        guard choice?.tap == true, choice?.done == false else { return }
        offering = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(t)); guard !Task.isCancelled, let self, self.choice?.tap == true, self.choice?.done == false else { return }
            self.view.showMenu()
        }
    }

    /// 选中的往外扩：一句、一段、全部
    private func widen(_ r: Range<Int>, whole: Bool = false) {
        guard var c = choice else { return }
        c.range = r; c.whole = whole; choice = c; showChoice(); offer(after: 0.25)
    }
    /// 拖把手。哪一头都不越过另一头，至少留一个字
    func stretch(end: Bool, to p: CGPoint) {
        guard let c = choice, let b = view.board.box(c.seg) else { return }
        stretch(end, view.board.index(in: b, at: p))
    }
    func stretch(end: Bool, by n: Int) { if let c = choice { stretch(end, (end ? c.range.upperBound : c.range.lowerBound) + n) } }
    private func stretch(_ end: Bool, _ i: Int) {
        guard var c = choice, let (s, g) = paper.find(c.seg) else { return }
        let n = paper.streams[s].segs[g].chars.count
        c.range = end ? c.range.lowerBound..<min(n, max(i, c.range.lowerBound + 1)) : max(0, min(i, c.range.upperBound - 1))..<c.range.upperBound
        c.whole = false
        if c != choice { choice = c; showChoice(); UISelectionFeedbackGenerator().selectionChanged() }
    }

    /// 菜单里有什么：最常用的排前面，用不上的不摆
    var menu: [UIMenuElement] {
        guard let c = choice, c.tap, let (s, g) = paper.find(c.seg) else { return [] }
        let sg = paper.streams[s].segs[g], t = sg.chars, at = min(c.range.lowerBound, max(0, t.count - 1)), line = trimmed(t, Sentence.whole(t, at: at)), para = Board.paragraph(t, at: at)
        func item(_ n: String, _ go: @escaping () -> Void) -> UIAction { UIAction(title: n, identifier: .init("选-" + n)) { _ in go() } }
        var m = [item("翻译") { [weak self] in self?.translateChoice() }, item("拷贝") { [weak self] in self?.copyChoice() }]
        if sg.ink != .title { m.append(item("升级") { [weak self] in self?.choice?.done = true }) }
        if !line.isEmpty, c.range != line, c.range.count < line.count { m.append(item("整句") { [weak self] in self?.widen(line) }) }
        if c.range != para, c.range.count < para.count, para != line { m.append(item("整段") { [weak self] in self?.widen(para, whole: true) }) }
        let old = paper.glossed(s).contains { $0.spans.contains { $0.seg == c.seg && $0.range.overlaps(c.range) } }
        m.append(item(old ? "看批注" : "批注") { [weak self] in guard let c = self?.choice else { return }; self?.clearChoice(); self?.annotate(c.seg, at: c.range.lowerBound, range: old ? nil : c.range) })
        if choiceWord != nil { m.append(item("查字") { [weak self] in self?.lookUp() }) }
        m.append(item("朗读") { [weak self] in self?.readChoice() })
        if choiceEcho != nil { m.append(item("译文") { [weak self] in self?.showEcho() }) }
        if let k = choiceTuck { m.append(item(k ? "摊开" : "夹注") { [weak self] in self?.tuckChoice() }) }
        m.append(item("分享") { [weak self] in self?.shareChoice() })
        if c.range.count < t.count, para.count < t.count { m.append(item("全选") { [weak self] in self?.widen(0..<t.count) }) }
        return m
    }
    private func trimmed(_ c: [Character], _ r: Range<Int>) -> Range<Int> {
        var r = r
        while let f = r.first, c[f].isWhitespace || c[f].isNewline { r = f + 1..<r.upperBound }
        while let l = r.last, c[l].isWhitespace || c[l].isNewline { r = r.lowerBound..<l }
        return r
    }
    /// 选中的字，照纸上看到的
    private var choiceText: String? {
        guard let c = choice, let (s, g) = paper.find(c.seg) else { return nil }
        let t = spoken(s, paper.streams[s].shown(paper.streams[s].segs[g])[c.range]); return Tidy.blank(t) ? nil : t
    }
    /// 系统的翻译，不用先给书配译文
    var foreign = ""
    var translating = false
    func translateChoice() {
        guard let t = choiceText else { clearChoice(); return say("这里是图，没有字") }
        foreign = t; clearChoice(); translating = true
    }
    func shareChoice() {
        guard let t = choiceText else { clearChoice(); return say("这里是图，点一下能放大看") }
        let v = UIActivityViewController(activityItems: [t], applicationActivities: nil), r = view.chosen.reduce(CGRect.null) { $0.union($1) }
        v.popoverPresentationController?.sourceView = view; v.popoverPresentationController?.sourceRect = r.isNull ? CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1) : r
        clearChoice(); view.window?.rootViewController?.present(v, animated: true)
    }

    /// 在这里落笔：自己的字接着写，书里的句子后面另起一行，空处接在最后
    private func reach(_ hit: Board.Hit) {
        switch hit {
        case .char(let seg, let i):
            guard let (s, g) = paper.find(seg) else { return }
            if paper.streams[s].segs[g].clip != nil { return writeBelow(seg) }
            if paper.streams[s].article, paper.streams[s].segs[g].ink == .title { return write(in: seg, at: i) }
            switch paper.streams[s].segs[g].ink {
            case .mine, .ai: write(in: seg, at: i)
            case .twin: break
            case .print:
                let ids = paper.streams[s].segs[g].ids
                guard !ids.isEmpty else { return }
                let id = ids[min(max(0, i - 1), ids.count - 1)]
                stopWriting(keepKeyboard: true)
                // 收口之后这一段可能并回去了，按那个字重新找位置
                guard let (seg, i) = paper.whereIs(id) else { return }
                if let new = paper.open(after: i, in: seg) { refresh(); write(in: new, at: 0) }
            case .title:
                stopWriting(keepKeyboard: true)
                if let new = paper.insert(.mine, "", after: seg) { refresh(); write(in: new, at: 0) }
            }
        case .below(let stream):
            if let p = penSeg, let (s, g) = paper.find(p), paper.streams[s].id == stream, g == paper.streams[s].segs.count - 1 {
                write(in: p, at: paper.streams[s].segs[g].chars.count); return
            }
            stopWriting(keepKeyboard: true)
            guard let s = paper.streams.firstIndex(where: { $0.id == stream }), let last = paper.streams[s].segs.last else { return }
            if last.ink == .mine { write(in: last.id, at: last.chars.count) }
            else if let new = paper.insert(.mine, "", after: last.id) { refresh(); write(in: new, at: 0) }
        case .source(let seg): visit(seg)
        case .blank: stopWriting()
        }
    }

    // MARK: 批注

    /// 批这一句；批过了就翻出原来写的
    func annotate(_ seg: Int, at i: Int, range: Range<Int>? = nil) {
        guard noting == nil, let (s, g) = paper.find(seg) else { return }
        stopWriting(); footnote = nil
        let c = paper.streams[s].segs[g].chars
        guard c.indices.contains(i) else { return }
        if range == nil, let old = paper.glossed(s).last(where: { $0.spans.contains { $0.seg == seg && $0.range.contains(i) } })?.gloss {
            noting = Noting(id: old.id, quote: seen(s, spoken(s, Array(paper.quote(old.id)), aloud: true)), old: true, text: old.text)
        } else {
            let r = trimmed(c, range ?? Sentence.whole(c, at: i))
            guard !r.isEmpty, !Tidy.blank(spoken(s, c[r])), let n = paper.gloss(seg, r, "") else { return }
            noting = Noting(id: n, quote: seen(s, spoken(s, c[r])), old: false, text: "")
        }
        drawMarks(); exposeNoted(); buzz()
    }

    func noted(_ t: String) {
        guard let n = noting, n.text != t else { return }
        noting?.text = t
        paper.setGloss(n.id, t); save()
    }

    /// 写完了。一个字没写的不留
    func endNoting(drop: Bool = false) {
        guard let n = noting else { return }
        noting = nil
        if drop || Tidy.trim(n.text).isEmpty { paper.dropGloss(n.id) }
        view.selection = (0, [])
        drawMarks(); view.lower(); save()
    }

    /// 说的是哪几个字，在屏幕上圈出来
    private func exposeNoted() {
        guard let n = noting, let s = paper.streams.firstIndex(where: { $0.glosses.contains { $0.id == n.id } }) else { return }
        let r = (paper.glossed(s).first { $0.gloss.id == n.id }?.spans ?? []).flatMap { p in view.board.box(p.seg).map { view.board.rects($0, p.range) } ?? [] }
        view.selection = (paper.streams[s].id, r)
        view.expose(r, in: paper.streams[s].id, under: noteHigh)
    }

    /// 批过的句子旁边画一道线
    private func drawMarks() {
        view.marks = paper.streams.indices.flatMap { s in paper.glossed(s).compactMap { (g, spans) -> PaperView.Mark? in
            guard g.id != noting?.id, let f = spans.first else { return nil }
            let l = spans.flatMap { p in view.board.box(p.seg).map { view.board.lines($0, p.range) } ?? [] }
            return PaperView.Mark(id: g.id, seg: f.seg, char: f.range.lowerBound, text: g.text, lines: l, flat: paper.streams[s].universe.shape.flat, stream: paper.streams[s].id, dark: Multiverse.material(paper.streams[s].universe.material).dark)
        } }
    }

    func look(at p: Board.Plate) {
        guard let s = view.board.scroll(p.stream) else { return }
        stopWriting()
        looking = Looking(id: p.key, thing: p.bag.list[p.thing], folder: p.bag.folder, face: Multiverse.body(s.universe).id)
        buzz()
    }

    /// 打开一卷
    func open(_ id: Int) { seen(); view.read(id) }

    /// 取一卷新的，提笔就写。没写字就走开，它自己收走
    func newScroll() {
        seen(); clearChoice()
        if pending != nil { keep() }
        stopWriting(keepKeyboard: true)
        let seg = paper.makeSeg(.mine, "")
        let i = paper.addStream(title: "", x: 0, y: 0, segs: [seg], universe: universe)
        refresh()
        view.read(paper.streams[i].id, at: 0)
        write(in: seg.id, at: 0)
    }

    /// 长按是批注：先圈住这一句，手指再走就圈一截，松手就写。批过的，松手翻出原来写的
    func held(_ p: CGPoint, in id: Int) {
        aloud.stop()
        if let c = strip(view.board.hit(p, in: id)), let s = view.board.scroll(id) { return foldUp(c, at: view.screen(p, in: s)) }
        guard working == nil, arrival == nil, case .char(let hitSeg, _) = view.board.hit(p, in: id), let b = view.board.box(hitSeg), let at = paper.find(hitSeg) else { return }
        let ids = paper.streams[at.s].segs[at.g].ids, ink = paper.streams[at.s].segs[at.g].ink
        // 题目有自己的材质：按着它是看它再做一遍，不批
        guard !ids.isEmpty, ink != .title || Skin.find(paper.streams[at.s].universe.skin) == nil else { return }
        let key = ids[max(0, min(view.board.index(in: b, at: p, caret: false), ids.count - 1))]
        endNoting(); clearChoice(); footnote = nil
        if pending != nil { keep() }
        stopWriting()
        // 收口之后这一段可能并回去了，按那个字重新找位置
        guard let (seg, i) = paper.whereIs(key), let (s, g) = paper.find(seg) else { return }
        let sg = paper.streams[s].segs[g], r = trimmed(sg.chars, Sentence.whole(sg.chars, at: i))
        guard !r.isEmpty else { return }
        holdStart = min(i, sg.chars.count - 1)
        choice = Choice(seg: seg, range: r, whole: true, own: sg.ink != .print)
        showChoice(); buzz()
    }

    /// 沉浸着读的时候点两下：光标落进手指点的地方，书里的字也能改、能添
    private func press(_ p: CGPoint, in id: Int) {
        guard working == nil, arrival == nil else { return }
        endNoting(); clearChoice(); footnote = nil
        if pending != nil { keep() }
        let hit = view.board.hit(p, in: id)
        guard case .char(let seg, let i) = hit, let (s, g) = paper.find(seg), paper.streams[s].segs[g].ink == .print else { reach(hit); return buzz() }
        // 上一处的口子先合上，合上以后这一段可能换了编号，按那个字重新找
        let ids = paper.streams[s].segs[g].ids
        guard !ids.isEmpty else { return }
        let last = i >= ids.count, key = ids[min(i, ids.count - 1)]
        stopWriting(keepKeyboard: true)
        guard let (now, n) = paper.whereIs(key), let (a, b) = paper.find(now) else { return }
        let c = paper.streams[a].segs[b].chars
        var to = last ? n + 1 : n
        while to < c.count, c[to] == Things.head || c[to] == Things.quote || c[to] == Things.boldOn { to += 1 }      // 看不见的记号后面才是字
        write(in: now, at: to); buzz()
    }

    func circled(to p: CGPoint) {
        guard var c = choice, let a = holdStart, let b = view.board.box(c.seg) else { return }
        let i = min(view.board.index(in: b, at: p, caret: false), b.count - 1)
        guard !c.whole || abs(i - a) > 0 else { return }
        c.whole = false
        c.range = min(a, i)..<max(a, i) + 1
        if c != choice { choice = c; showChoice() }
    }

    func released(_ stop: Bool = false) {
        guard let i = holdStart, let c = choice else { return }
        holdStart = nil; clearChoice()
        if !stop { annotate(c.seg, at: i, range: c.whole ? nil : c.range) }
    }

    /// 不用长按也行：升级正在写的、或者屏幕中间的那一段
    func chooseHere() {
        seen()
        if pending != nil { keep() }
        let seg: Int, at: Int
        if let s = penSeg, let g = paper.find(s), !paper.streams[g.s].segs[g.g].chars.isEmpty, paper.streams[g.s].segs[g.g].ink != .title || !paper.streams[g.s].article {
            seg = s; at = charIndex(pen.selectedRange.location)
        } else {
            stopWriting()
            guard let (sc, c) = view.place(CGPoint(x: view.bounds.midX, y: view.bounds.height * 0.3)) else { return }
            func d(_ r: CGRect) -> CGFloat { sc.form.flat ? max(r.minY - c.y, 0, c.y - r.maxY) : max(r.minX - c.x, 0, c.x - r.maxX) }
            guard let b = view.board.boxes.filter({ $0.stream == sc.id && $0.ink != .title && $0.count > 0 && $0.slip == nil }).min(by: { d($0.rect) < d($1.rect) }) else { say("这一卷还没有字"); return }
            seg = b.seg; at = view.board.index(in: b, at: c)
        }
        // 先收键盘：没落定的拼音这时才变成字，之后再量这一段有多长
        letGo()
        guard let (s, g) = paper.find(seg) else { return }
        let sg = paper.streams[s].segs[g]
        choice = Choice(seg: seg, range: Board.paragraph(sg.chars, at: at), whole: true, own: sg.ink != .print, done: true)
        showChoice(); view.show(view.selection.rects, in: view.selection.id); buzz()
    }

    private func showChoice() {
        guard let c = choice, let b = view.board.box(c.seg) else { view.selection = (0, []); return }
        view.selection = (b.stream, view.board.rects(b, c.range))
    }

    // MARK: 双行夹注

    /// 圈着的这一段：nil 是不能收，true 是已经收成夹注了
    var choiceTuck: Bool? {
        guard let c = choice, let (s, g) = paper.find(c.seg), paper.tuckable(c.seg) else { return nil }
        return paper.streams[s].segs[g].tuck
    }
    /// 收成两行小字，或者摊回原来的大小
    func tuckChoice() {
        guard let c = choice, let on = choiceTuck else { return }
        clearChoice(); paper.tuck(c.seg, !on)
        refresh(); buzz(); save()
        if let b = view.board.box(c.seg) { view.show([b.rect], in: b.stream) }
    }

    // MARK: 找到书里的一处

    /// 搜全书时打的字，收起来再打开还在
    var sought = ""
    /// 眼前改过的先存回书架，搜和收拢都从书架上看
    func settleLeaf() { if let s = paper.streams.firstIndex(where: { $0.id == view.current }) { writeLeaf(s) } }

    /// 翻到书里的那一处，圈一下给你看
    func go(to p: Gather.Spot) {
        guard let s = paper.streams.firstIndex(where: { $0.id == view.current }), paper.streams[s].book != nil else { return }
        // 先记住是哪个字：翻过去以后，拆开的段落会重新并起来
        turn(to: p.page)
        guard let s = paper.streams.firstIndex(where: { $0.id == view.current }) else { return }
        let segs = paper.streams[s].segs.filter { $0.page == p.page }
        guard segs.indices.contains(p.seg), let b = view.board.box(segs[p.seg].id) else { return }
        let n = segs[p.seg].chars.count, a = min(max(0, p.at), n), r = view.board.rects(b, a..<min(n, a + max(1, p.count)))
        view.show(r.isEmpty ? [b.rect] : r, in: b.stream)
        glow(b.stream, r)
    }
    /// 圈一下，过一会儿自己散
    func glow(_ id: Int, _ r: [CGRect]) {
        view.selection = (id, r)
        Task { @MainActor [weak self] in try? await Task.sleep(for: .seconds(1.8)); guard let self, self.choice == nil, self.noting == nil, !self.aloud.on else { return }; self.view.selection = (0, []) }
    }

    // MARK: 朗读

    let aloud = Aloud()
    /// 念到哪个字了：下一句从它后面找
    @ObservationIgnored private var heard: UInt32?
    /// 手指划开了就不追，等那一句回到眼前再跟着走
    @ObservationIgnored private var follow = true

    /// 从圈着的这一处念起
    func readChoice() {
        guard let c = choice, let (s, g) = paper.find(c.seg), paper.streams[s].segs[g].ids.indices.contains(c.range.lowerBound) else { return }
        let whole = Sentence.whole(paper.streams[s].segs[g].chars, at: c.range.lowerBound), first = c.whole ? c.range.lowerBound : whole.lowerBound
        clearChoice(); stopWriting()
        // 收了笔，段落可能并回去了
        heard = nil; begin = paper.streams.indices.contains(s) ? paper.streams[s].segs.first { $0.id == c.seg }.flatMap { $0.ids.indices.contains(first) ? $0.ids[first] : nil } : nil
        readAloud()
    }
    @ObservationIgnored private var begin: UInt32?
    private func readAloud() {
        follow = true
        aloud.next = { [weak self] in self?.nextLine() }
        aloud.ended = { [weak self] in self?.view.selection = (0, []) }
        aloud.start(); buzz()
    }

    /// 下一句：圈住它，走到它跟前。这一页念完了接着翻
    private func nextLine() -> String? {
        for _ in 0..<40 {
            guard let s = paper.streams.firstIndex(where: { $0.id == view.current }) else { return nil }
            let segs = paper.streams[s].segs
            var g = 0, i = 0
            if let b = begin, let w = paper.whereIs(b), let k = segs.firstIndex(where: { $0.id == w.seg }) { g = k; i = w.index }
            else if let h = heard, let w = paper.whereIs(h), let k = segs.firstIndex(where: { $0.id == w.seg }) { g = k; i = w.index + 1 }
            else if heard != nil || begin != nil { return nil }                 // 换到别的卷上去了
            begin = nil
            while segs.indices.contains(g), i >= segs[g].chars.count { g += 1; i = 0 }
            if segs.indices.contains(g) {
                if paper.streams[s].twice.contains(segs[g].id) { heard = segs[g].ids.last; continue }        // 题目刚念过
                let c = segs[g].chars, end = max(i + 1, Sentence.end(c, from: i)), r = i..<min(c.count, end)
                heard = segs[g].ids[r.upperBound - 1]
                let t = spoken(s, c[r], aloud: true).trimmingCharacters(in: .whitespacesAndNewlines)
                guard t.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
                if let b = view.board.box(segs[g].id) {
                    let box = view.board.rects(b, r); view.selection = (b.stream, box)
                    if !follow { follow = view.sees(box, in: b.stream) }
                    if follow { view.show(box, in: b.stream) }
                }
                return t
            }
            // 念到摊开的末尾了
            guard paper.streams[s].book != nil, let last = paper.streams[s].sheets.last, last + 1 < paper.streams[s].pages else { return nil }
            if paper.streams[s].universe.rolls {
                let was = paper.streams[s].sheets.upperBound; for _ in 0..<3 { _ = unroll(rush: true); if paper.streams.indices.contains(s), paper.streams[s].sheets.upperBound > was { break } }
                if paper.streams[s].sheets.upperBound > was { continue }
            }
            turn(to: last + 1)
            guard let t = paper.streams.first(where: { $0.id == view.current }), let f = t.segs.first(where: { $0.page == last + 1 && !$0.ids.isEmpty }) else { return nil }
            heard = nil; begin = f.ids[0]
        }
        return nil
    }

    // MARK: 空灵模式

    var air: Air?
    /// 空灵里第几个字，是书上哪一段的第几个
    @ObservationIgnored private var airy: [(seg: Int, at: Int)] = []

    /// 从眼前读到的这个字起，到这一章（这一卷）完
    func openAir() {
        endNoting(); stopWriting(); clearChoice(); footnote = nil; aloud.stop()
        guard let s = paper.streams.firstIndex(where: { $0.id == view.current }) else { return }
        let st = paper.streams[s], from = word(st.id).flatMap { paper.whereIs($0) }, page = from.flatMap { f in st.segs.first { $0.id == f.seg }?.page } ?? st.page
        var go = from == nil, chars: [Character] = [], raw: [Character] = []; airy = []
        let twice = st.twice
        for g in st.segs where g.page == page && (g.ink == .print || g.ink == .mine) && !twice.contains(g.id) {
            var a = 0
            if !go { guard g.id == from?.seg else { continue }; go = true; a = Sentence.whole(g.chars, at: min(from!.index, max(0, g.chars.count - 1))).lowerBound }
            let seen = st.shown(g)
            for i in a..<max(a, g.chars.count) { chars.append(seen[i]); raw.append(g.chars[i]); airy.append((g.id, i)) }
            chars.append("\n"); raw.append("\n"); airy.append((g.id, max(0, g.chars.count - 1)))
        }
        guard chars.contains(where: { $0.isLetter || $0.isNumber }) else { return say("这里没有字可读了") }
        let f = Multiverse.face(for: .title, in: st), font = f.ps.isEmpty ? Multiverse.face("kai") : f
        air = Air(title: st.shown(st.title), chars: chars, font: font.font(60), raw: st.universe.trad ? raw : nil); buzz()
    }

    /// 出来：停在刚才读到的地方。接着写了的，和留下的句子一起存成新的一卷；书上的字不动
    func closeAir(_ a: Air) {
        air = nil
        if airy.indices.contains(a.reached) || a.reached >= airy.count, let l = airy.isEmpty ? nil : airy[min(a.reached, airy.count - 1)], let b = view.board.box(l.seg) {
            view.show(view.board.rects(b, l.at..<l.at + 1), in: b.stream)
        }
        let k = a.keepsake
        guard !k.mine.isEmpty else { return }
        var segs = k.kept.isEmpty ? [] : [paper.makeSeg(.print, k.kept)]; segs.append(paper.makeSeg(.mine, k.mine))
        let i = paper.addStream(title: "", x: 0, y: 0, segs: segs, universe: Form.page.dress)
        refresh(animated: false); view.stock(PaperView.stuff(paper)) { }
        _ = i; save(); say("写下的存成新的一卷了，在最下面")
    }

    // MARK: 空白模式

    var blank: Blank?
    /// 空白里第几个字，是书上哪一段的第几个；在里面翻到了别的章，是第几页
    @ObservationIgnored private var blanked: (page: Int, at: [(seg: Int, at: Int)]) = (0, [])

    /// 这一章的字，照书上本来的写法。批注、译文不进来
    func openBlank() {
        endNoting(); stopWriting(); clearChoice(); footnote = nil; aloud.stop()
        guard let s = paper.streams.firstIndex(where: { $0.id == view.current }) else { return }
        if paper.streams[s].book == nil, paper.streams[s].key == nil { paper.streams[s].key = Paper.fresh(); save() }
        let st = paper.streams[s], from = word(st.id).flatMap { paper.whereIs($0) }, page = from.flatMap { f in st.segs.first { $0.id == f.seg }?.page } ?? st.page, twice = st.twice
        var parts: [[Character]] = [], map: [(seg: Int, at: Int)] = [], start = 0
        let title = leafTitle(st, page); map += title.map { _ in (seg: -1, at: 0) }
        for g in st.segs where g.page == page && (g.ink == .print || g.ink == .mine) && !twice.contains(g.id) {
            var one: [Character] = []
            for (i, c) in g.chars.enumerated() {
                if from?.seg == g.id, from?.index == i { start = map.count }
                if c.isNewline { if !one.isEmpty { parts.append(one); one = [] } } else { one.append(c); map.append((g.id, i)) }
            }
            if !one.isEmpty { parts.append(one) }
        }
        guard parts.contains(where: { $0.contains { $0.isLetter || $0.isNumber } }) else { return say("这里没有字可读了") }
        let file = st.book.map { Blanks.file(book: $0, page) } ?? Blanks.file(own: st.key ?? "\(st.id)")
        blanked = (page, map)
        let old = Han.old(parts.joined().prefix(3000)), id = st.book, count = st.pages
        blank = Blank(Blank.Leaf(title: title, parts: parts, file: file, more: id != nil && page + 1 < count), at: start, old: old, face: st.universe.face) { [weak self] in
            guard let self, let id else { return nil }
            let n = self.blanked.page + 1; guard n < count, let l = Shelf.leaf(id, n) else { return nil }
            self.blanked = (n, [])
            let body = l.segs.filter { $0.ink == .print || $0.ink == .mine }.flatMap { $0.text.split(whereSeparator: \.isNewline).map(Array.init) }
            return Blank.Leaf(title: self.leafTitle(st, n), parts: body, file: Blanks.file(book: id, n), more: n + 1 < count)
        }
        buzz()
    }
    /// 出来：停在刚才读到的地方。书上的字一个没动
    func closeBlank(_ b: Blank) {
        let n = b.view?.here ?? 0; blank = nil
        if blanked.at.isEmpty { turn(to: blanked.page) }
        else if blanked.at.indices.contains(n), blanked.at[n].seg >= 0, let x = view.board.box(blanked.at[n].seg) { view.show(view.board.rects(x, blanked.at[n].at..<blanked.at[n].at + 1), in: x.stream) }
        blanked = (0, [])
    }
    private func leafTitle(_ st: Stream, _ n: Int) -> [Character] {
        guard let id = st.book, let c = book?.id == id ? book : Shelf.card(id), c.pages.indices.contains(n) else { return Array(st.title) }
        return Array(c.pages[n].title.isEmpty ? c.title : c.pages[n].title)
    }

    // MARK: 查字

    /// 圈着的这几个字能不能查：圈得短才查
    var choiceWord: String? {
        guard let c = choice, !c.whole, c.range.count <= 12, let (s, g) = paper.find(c.seg) else { return nil }
        let t = spoken(s, paper.streams[s].shown(paper.streams[s].segs[g])[c.range]).trimmingCharacters(in: .alphanumerics.inverted)
        return t.isEmpty ? nil : t
    }
    /// 用手机自带的词典
    func lookUp() {
        guard let t = choiceWord else { return }
        clearChoice()
        view.window?.rootViewController?.present(UIReferenceLibraryViewController(term: t), animated: true)
    }

    /// 圈着的这一段有没有译文可看。横着排、已经摆在下面的不用再翻
    var choiceEcho: String? {
        guard let c = choice, let (s, _) = paper.find(c.seg), !(paper.streams[s].twinned && paper.streams[s].universe.shape.flat) else { return nil }
        return paper.streams[s].echo(of: c.seg)
    }
    func showEcho() {
        guard let c = choice, let t = choiceEcho, let r = view.selection.rects.first, let sc = view.board.scroll(view.selection.id) else { return }
        let f = view.screen(r, in: sc)
        clearChoice(); footnote = Footnote(text: t, at: CGPoint(x: f.midX, y: min(max(f.minY, 120), view.bounds.height * 0.6)), seg: c.seg, index: c.range.lowerBound)
    }
    /// 看着译文，批一句
    func annotateEcho() {
        guard let n = footnote, let seg = n.seg else { return }
        annotate(seg, at: n.index)
    }

    func clearChoice() { offering?.cancel(); if choice?.tap == true { view.hideMenu() }; choice = nil; view.selection = (0, []); job?.cancel(); job = nil; working = nil }

    func copyChoice() {
        guard let c = choice, let (s, g) = paper.find(c.seg) else { return }
        let t = spoken(s, paper.streams[s].shown(paper.streams[s].segs[g])[c.range])
        guard !Tidy.blank(t) else { clearChoice(); return say("这里是图，点一下能放大看") }
        UIPasteboard.general.string = t
        clearChoice(); say("已拷贝")
    }

    // MARK: 写

    func write(in seg: Int, at index: Int) {
        guard let (s, g) = paper.find(seg) else { return }
        let sg = paper.streams[s].segs[g]
        penSeg = seg
        writing = true
        if sg.tuck { refresh() }                // 夹注先摊开再改，写完自己收回去
        universe = paper.streams[s].universe
        if pen.markedTextRange != nil { pen.unmarkText() }
        pen.text = sg.text
        // 深色的纸配深色的键盘，不然底下亮一大块
        let look: UIKeyboardAppearance = Multiverse.material(universe.material).dark ? .dark : .default
        if pen.keyboardAppearance != look { pen.keyboardAppearance = look; if pen.isFirstResponder { pen.reloadInputViews() } }
        pen.font = Multiverse.face(for: sg.ink, in: paper.streams[s]).font(20)
        placePen()
        let at = min(index, sg.chars.count)
        pen.selectedRange = NSRange(location: String(sg.chars[..<at]).utf16.count, length: 0)
        if !pen.isFirstResponder { took = Date(); pen.becomeFirstResponder() }
        // 头一次写在书后面：把画的空水面展开到眼前
        if sg.chars.isEmpty, let b = view.board.box(seg), let sc = view.board.scroll(b.stream), !sc.rolls, sc.tail > 30, abs(sc.tail + b.x) < 1 { view.read(sc.id, at: sc.tail - (sc.form == .scroll ? 26 : 112)) }
        moveCaret()
    }

    /// 草书难认：笔停在哪一句，那一句就先换成好认的字，走开再变回来。换了就回 true
    @discardableResult private func clarify() -> Bool {
        var want: (seg: Int, range: Range<Int>)?
        if let seg = penSeg, let (s, g) = paper.find(seg), Multiverse.face(for: paper.streams[s].segs[g].ink, in: paper.streams[s]).cursive {
            want = (seg, Sentence.whole(paper.streams[s].segs[g].chars, at: charIndex(pen.selectedRange.location)))
        }
        guard want?.seg != view.clear?.seg || want?.range != view.clear?.range else { return false }
        view.clear = want
        return true
    }

    private func placePen() {
        guard let seg = penSeg, let b = view.board.box(seg) else { return }
        guard let s = view.board.scroll(b.stream) else { return }
        pen.frame = view.screen(b.rect, in: s)
    }

    func stopWriting(keepKeyboard: Bool = false) {
        if keepKeyboard { pen.unmarkText() } else { letGo() }
        guard let p = penSeg else { return }
        penAt = (p, charIndex(pen.selectedRange.location))
        penSeg = nil; writing = false; view.clear = nil
        view.hideCaret()
        paper.tidy()
        refresh(); save()
    }

    /// 我们自己收键盘
    func letGo() {
        guard pen.isFirstResponder else { return }
        took = .distantPast; pen.resignFirstResponder()
    }
    private var took = Date.distantPast

    func textViewDidEndEditing(_ t: UITextView) {
        // 刚点下去写字，键盘就被系统收走：多半是细看的图、目录这些盖在上面的刚退场，顺手带走的。再要回来一次
        if let seg = penSeg, Date().timeIntervalSince(took) < 3 {
            took = .distantPast
            DispatchQueue.main.async { [self] in
                guard penSeg == seg, !pen.isFirstResponder else { return }
                let over = view.window?.rootViewController?.presentedViewController
                if over == nil || over!.isBeingDismissed, UIApplication.shared.applicationState == .active, pen.becomeFirstResponder() { return }
                textViewDidEndEditing(pen)
            }
            return
        }
        // 键盘被系统收走时也一样收尾；圈选时段落还在，不会被清掉
        if let p = penSeg { penAt = (p, charIndex(pen.selectedRange.location)); penSeg = nil; writing = false; view.clear = nil; view.hideCaret(); paper.tidy(); refresh(); save() }
    }

    /// 写着题目按回车，是接着写正文
    func textView(_ t: UITextView, shouldChangeTextIn r: NSRange, replacementText x: String) -> Bool {
        guard x == "\n", let p = penSeg, let (s, g) = paper.find(p), paper.streams[s].article, paper.streams[s].segs[g].ink == .title else { return true }
        let all = paper.streams[s].segs
        if g + 1 < all.count, all[g + 1].ink == .mine { let n = all[g + 1]; DispatchQueue.main.async { self.write(in: n.id, at: 0) } }
        else if let n = paper.insert(.mine, "", after: p) { DispatchQueue.main.async { self.refresh(); self.write(in: n, at: 0) } }
        return false
    }

    func textViewDidChange(_ t: UITextView) {
        guard let seg = penSeg else { return }
        if let (s, _) = paper.find(seg), paper.streams[s].article { touch(s) }
        paper.setText(seg, Array(t.text))
        clarify()
        refresh()
        moveCaret()
        save()
    }

    func textViewDidChangeSelection(_ t: UITextView) { if penSeg != nil { moveCaret() } }

    func charIndex(_ utf16: Int) -> Int {
        let s = pen.text ?? ""
        var n = 0, at = 0
        for c in s { if at >= utf16 { break }; at += c.utf16.count; n += 1 }
        return n
    }

    private func moveCaret() {
        guard let seg = penSeg else { return }
        if clarify() { refresh() }
        guard let b = view.board.box(seg) else { return }
        let r = pen.selectedRange, l = b.layout, c = l.carets[min(charIndex(r.location + r.length), l.carets.count - 1)]
        view.showCaret(b.stream, CGPoint(x: b.x + c.x, y: b.y + c.y + (l.flat ? l.pitch / 2 : 0)), size: l.size, flat: l.flat, color: Kit.sign(UIColor(red: 0.76, green: 0.29, blue: 0.22, alpha: 1)))
        view.revealCaret()
    }

    @objc private func keyboard(_ n: Notification) {
        guard let r = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else { return }
        let f = view.convert(r, from: nil)
        view.keyboard = max(0, view.bounds.height - f.minY)
        withAnimation(Motion.ui(.easeOut(duration: n.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25))) { raised = view.keyboard }
        if noting != nil { exposeNoted() } else if writing, view.keyboard > 0 { view.revealCaret() } else { view.lower() }
    }

    // MARK: 升级

    func upgrade(_ u: Upgrade) {
        guard var c = choice, working == nil, let (s, g) = paper.find(c.seg) else { return }
        if let t = AI.trouble { say(t); return }
        let chars = paper.streams[s].segs[g].chars
        // 整段升级就以此刻的整段为准，刚打完的几个字也算在内
        if c.whole { c = Choice(seg: c.seg, range: Board.paragraph(chars, at: c.range.lowerBound), whole: true, own: c.own, done: c.done); choice = c; showChoice() }
        guard c.range.upperBound <= chars.count, !c.range.isEmpty else { return }
        let piece = spoken(s, chars[c.range]), context = spoken(s, chars[..<c.range.lowerBound])
        guard !Tidy.blank(piece) else { say("这里是图，没有字"); return }
        working = u
        buzz()
        job = Task { @MainActor [weak self] in
            do {
                let out = try await AI.run(u, text: piece, context: context)
                guard !Task.isCancelled, let self else { return }
                self.working = nil; self.job = nil
                self.land(out, choice: c, chars: chars)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.working = nil; self.job = nil
                self.say((error as? Trouble)?.text ?? "AI 出了点问题，再试一次")
            }
        }
    }

    private func land(_ out: String, choice c: Choice, chars: [Character]) {
        choice = nil; view.selection = (0, [])
        guard let (s, g) = paper.find(c.seg), paper.streams[s].segs[g].chars == chars else { say("这段字刚才变了，再圈一次"); return }
        if c.own {
            var rev = Revision(of: chars, range: c.range, to: Array(out))
            guard rev.changes > 0 else { say("这段已经很好，AI 没有改动"); return }
            rev.number(paper.streams[s].segs[g].ids) { self.paper.freshIDs($0) }
            pending = .rewrite(seg: c.seg, rev: rev)
            paper.show(rev, in: c.seg)
        } else if let new = paper.insert(.ai, out, after: c.seg) {
            pending = .insert(seg: new)
            refresh()
            if let b = view.board.box(new) { view.show([b.rect], in: b.stream) }
            buzz(); return
        }
        refresh(); buzz()
    }

    /// 留下改动
    func keep() {
        guard let p = pending else { return }
        pending = nil
        if case .rewrite(let seg, let rev) = p { paper.settle(rev, in: seg) }
        refresh(); save()
    }

    /// 回到原文
    func undo() {
        guard let p = pending else { return }
        pending = nil
        switch p {
        case .rewrite(let seg, var rev):
            for i in rev.parts.indices { rev.parts[i].on = false }
            paper.show(rev, in: seg)
        case .insert(let seg): paper.remove(seg)
        }
        refresh(); save(); buzz()
    }

    // MARK: 宇宙

    /// 换一种样子：先配上最合适的字和纸，之后还能各自换
    func wear(form: Form) {
        guard form != (look == nil ? universe.base : universe.shape), let s = paper.streams.firstIndex(where: { $0.id == view.current }) else { return }
        // 新样子配的底可能还没进显存，备好了再换
        let id = view.current
        view.stock([form.dress.material] + PaperView.stuff(paper)) { [weak self] in
            guard let self, self.view.current == id, self.paper.streams.indices.contains(s) else { return }
            self.hold(id) {
                let u = self.universe; self.universe = form.dress; self.universe.gold = u.gold; self.universe.glass = u.glass; if let l = self.look { self.universe.dress(l.picks, body: l.body, glass: l.glass) }
                self.universe.lying = self.calm && self.across && !form.fixed
                self.paper.streams[s].universe = self.universe; self.coming = nil; self.view.cool(); self.view.acting = id
                if !self.universe.rolls { self.fold(s) }
            }
            if self.penSeg != nil { self.moveCaret() }
            self.buzz(); self.save()
        }
    }

    /// 单换英文；空的就跟着中文字体配
    func wear(latin: String?) { universe.latin = latin; dress() }

    /// 三家体在三角形上挪：拖着的时候只换眼前看得见的，松手（done）再把整本换过去、记下来
    func move(to p: Spot, done: Bool) {
        guard universe.face == "sanjia", let s = paper.streams.firstIndex(where: { $0.id == view.current }), done || universe.at != p else { return }
        if spotFrom == nil { spotFrom = universe.at }
        #if DEBUG
        let from = Date(); defer { let t = Int(Date().timeIntervalSince(from) * 1000); if done { worst.1 = max(worst.1, t) } else { worst.0 = max(worst.0, t) }; moveCost = "\(worst.0),\(worst.1)" }
        #endif
        universe.spot = p.all; paper.streams[s].universe = universe; view.nimble = !done
        refresh(animated: false)
        var keep = Set(paper.streams.flatMap { [$0.universe.at.name] + $0.segs.compactMap { $0.clip?.spot }.compactMap { Spot($0)?.name } }); keep.insert(Spot.middle.name)
        if !done, let f = spotFrom { keep.insert(f.name) }
        view.free(but: keep)
        guard done else { return }
        spotFrom = nil; coming = nil; p.keep(universe.shape.rawValue)
        if penSeg != nil { moveCaret() }
        buzz(); save()
    }

    /// 单换字的材质；空的是用底子原来的写法
    func wear(skin: String?) { universe.skin = skin; dress() }

    @ObservationIgnored private var spotFrom: Spot?
    /// 三角形上挪一步，最慢一回几毫秒：拖着的、松手的。给测试看
    private(set) var moveCost = "0,0"
    @ObservationIgnored private var worst = (0, 0)

    /// 只写繁体的字体：纸上看成繁体，还是照简体的样子看。存着的字不动
    func wear(plain: Bool) { universe.plain = plain ? true : nil; dress() }

    func wear(face: String? = nil, material: String? = nil) {
        if let face { universe.face = face; universe.hand = nil; if face == "sanjia" { universe.spot = Spot.last(universe.shape.rawValue).all } }
        guard let material else { return dress() }
        // 自己的材质可能还没进显存，备好了再换，不闪一下别的纸
        let id = view.current
        view.stock([material] + PaperView.stuff(paper)) { [weak self] in
            guard let self, self.view.current == id else { return }
            // 字的材质还是上一种底配的那一门，就跟着换成新底配的；自己挑过的不动
            if self.universe.skin == Multiverse.material(self.universe.material).pair { self.universe.skin = Multiverse.material(material).pair }
            self.universe.material = material
            self.dress()
        }
    }

    // MARK: 自己的材质

    /// 台子收起来了；做成了就换上看看
    func gotMaterial(_ id: String?) {
        making = false
        materials = Multiverse.materials
        guard let id else { return }
        picking = true
        wear(material: id)
        say("收进材质库了，长按它能分享")
    }

    /// 别的 App 递来的，或者自己挑的一个文件：.wordmaterial 是材质，别的都当书
    func open(file u: URL) {
        if Foundry.exts.contains(u.pathExtension.lowercased()) { return gotFont(u) }
        guard u.pathExtension.lowercased() == "wordmaterial" else { return bring(u) }
        guard let d = Parcel.load(u) else { return say("这个文件打不开") }
        say("正在打开材质")
        Task { @MainActor in
            do {
                let p = try await Task.detached { try Parcel.open(d) }.value
                gotMaterial(try Library.add(p.card, base: p.base, height: p.height))
            } catch { say(error.localizedDescription) }
        }
    }

    func give(_ m: Material) {
        guard let u = Parcel.file(m) else { return say("没写成文件") }
        view.top?.present(UIActivityViewController(activityItems: [u], applicationActivities: nil), animated: true)
    }

    /// 删掉一份，正用着它的卷子换回旧纸
    func drop(_ m: Material) {
        for i in paper.streams.indices where paper.streams[i].universe.material == m.id { paper.streams[i].universe.material = Universe().material }
        Library.remove(m.id)
        materials = Multiverse.materials
        if universe.material == m.id { universe.material = Universe().material }
        refresh(animated: false); save()
        say("删掉了")
    }

    // MARK: 自己的字体

    func pickFont() { FilePicker.open(Foundry.types) { [weak self] in self?.gotFont($0) } }

    /// 一个字体文件：认得就收下，当场换上看看
    func gotFont(_ u: URL) {
        say("正在看这款字体")
        Task { @MainActor in
            defer { FilePicker.tidy(u) }
            let open = u.startAccessingSecurityScopedResource(); defer { if open { u.stopAccessingSecurityScopedResource() } }
            do {
                let new = try Foundry.add(u)
                faces = Multiverse.faces; picking = true
                wear(face: new[0].id)
                say(new[0].have >= 3000 ? "\(new[0].name)收进来了" : "\(new[0].name)收进来了，常用字里缺 \(Foundry.common.count - new[0].have) 个，用相近的字补")
            } catch { say(error.localizedDescription) }
        }
    }

    func rub(into f: Face? = nil) { rubInto = f; rubbing = true }

    /// 拓好了：换上看看
    func gotRubbing(_ id: String?) {
        rubbing = false
        guard let id else { return }
        faces = Multiverse.faces; picking = true
        wear(face: id)
        let n = Foundry.rubbed(id)?.marks.count ?? 0
        say("做好了，\(n) 个字是照片里的。长按它能接着添")
    }

    /// 苹果那边能下的，还没下的
    private(set) var shop: [Foundry.Shop] = []
    /// 正在下哪一款，下到几成
    private(set) var fetching: (id: String, part: Double)?

    func browse() { guard shop.isEmpty else { return }; Task { shop = await Task.detached { Foundry.shop() }.value } }

    func fetch(_ s: Foundry.Shop) {
        guard fetching == nil else { return say("等这一款下完") }
        fetching = (s.id, 0)
        Task { @MainActor in
            let ok = await Foundry.fetch(s.ps) { x in Task { @MainActor [weak self] in if self?.fetching?.id == s.id { self?.fetching?.part = x } } }
            fetching = nil
            guard ok else { return say("\(s.name)没下成，看看网络再点一次") }
            let id = Foundry.keep(s)
            faces = Multiverse.faces; shop.removeAll { $0.id == s.id }
            wear(face: id)
        }
    }

    /// 开 App 时把下过的认领回来，认到了重排一遍
    private func claim() {
        let mine = Foundry.cards.filter(\.apple).map(\.ps); guard !mine.isEmpty else { return }
        Task { @MainActor in
            for ps in mine where UIFont(name: ps, size: 12) == nil { _ = await Foundry.fetch(ps) { _ in } }
            Foundry.turn += 1; refresh(animated: false)
        }
    }

    func flipBrush(_ f: Face) { Foundry.flip(f.id); faces = Multiverse.faces; refresh(animated: false) }

    /// 删掉一款，正用着它的卷子换回旧字体
    func drop(_ f: Face) {
        for i in paper.streams.indices {
            if paper.streams[i].universe.face == f.id { paper.streams[i].universe.face = paper.streams[i].universe.base.dress.face }
            if paper.streams[i].universe.hand == f.id { paper.streams[i].universe.hand = nil }
        }
        if universe.face == f.id { universe.face = universe.base.dress.face }
        if universe.hand == f.id { universe.hand = nil }
        Foundry.remove(f.id); faces = Multiverse.faces
        refresh(animated: false); save()
        say("删掉了")
    }

    /// 穿越：随便去一个没去过的宇宙
    func jump() { let n = Multiverse.random(not: universe); universe.skin = Multiverse.material(universe.material).pair; wear(face: n.face, material: n.material) }

    private func dress() {
        if let l = look { universe.claim(l.picks, body: l.body, glass: l.glass) }
        // 换上、换下花笺：一张一张的，要重排，还停在同一个字上
        let was = paper.streams.first { $0.id == view.current }?.universe.material ?? universe.material, cut = (Multiverse.material(was).sheets != nil) != (Multiverse.material(universe.material).sheets != nil)
        func put() { if let s = paper.streams.firstIndex(where: { $0.id == view.current }) { let old = paper.streams[s].universe; if old.skin != universe.skin || old.material != universe.material { view.acting = view.current }; paper.streams[s].universe = universe; coming = nil; view.cool(); if !universe.rolls { fold(s) } } }
        if cut { hold(view.current) { put() } } else { put() }
        if !cut { refresh(animated: false) }      // 换了字体整页重排，字直接就位，不满屏乱飞
        if penSeg != nil { moveCaret() }
        buzz(); save()
    }

    func syncUniverse() {
        if let st = paper.streams.first(where: { $0.id == view.current }) {
            if st.book != book?.id { book = st.book.flatMap(Shelf.card); picks = [] }
            if st.article != essay { essay = st.article }
            if let a = away, st.id != a.at || st.book != nil && st.page != a.page { away = nil }          // 接着往下读了，就不用再惦记着回去
            if st.page != page { page = st.page }
        }
        guard !writing, let c = view.here, c.universe != universe else { return }
        universe = c.universe
    }

    // MARK: 书

    /// 从「文件」里挑一本
    func pickBook() { FilePicker.open(FilePicker.books) { [weak self] in self?.open(file: $0) } }

    /// 读一个文件。大的书要一会儿，在后台读
    func bring(_ u: URL) {
        let name = u.lastPathComponent
        take("正在打开《\(Reader.stem(name))》") { try await Desk.load(u, $0) }
    }
    private static func load(_ u: URL, _ tell: @escaping @Sendable (String) -> Void) async throws -> Draft {
        let name = u.lastPathComponent
        let open = u.startAccessingSecurityScopedResource()
        defer { if open { u.stopAccessingSecurityScopedResource() } }
        defer { FilePicker.tidy(u) }
        // 云盘里还没下载的，先取下来
        if (try? u.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?.ubiquitousItemDownloadingStatus == .notDownloaded { tell("正在从云盘取《\(Reader.stem(name))》"); try? FileManager.default.startDownloadingUbiquitousItem(at: u) }
        var got: Result<Data, Error>?, folder: Result<Draft, Error>?, trouble: NSError?
        NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &trouble) { v in
            if (try? v.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { folder = Result { try Reader.open(folder: v) } }
            else { got = Result { try Data(contentsOf: v, options: .mappedIfSafe) } }
        }
        if let folder { return try folder.get() }
        guard case .success(let d) = got else {
            let e: Error? = trouble ?? { if case .failure(let e) = got { return e }; return nil }()
            let n = e as NSError?
            throw Unreadable("手机没让 Word 读这个文件\(n.map { "（\($0.domain) \($0.code)）" } ?? "")。在「文件」里把它拷进 Word 文件夹，再来放书")
        }
        guard d.count < 400 << 20 else { throw Unreadable.huge }
        return try await Desk.read(d, name, tell)
    }

    /// 剪贴板里的：是网址就取那一页，不然就当文字
    func bringPasted() {
        guard let s = UIPasteboard.general.string.map({ Tidy.trim($0) }), !s.isEmpty else { return say("剪贴板里没有文字") }
        guard s.count < 2000, !s.contains(where: \.isWhitespace), let u = URL(string: s), let h = u.host(), ["http", "https"].contains(u.scheme?.lowercased()) else {
            return take("正在读剪贴板") { _ in
                var b = try Reader.open(Array(s.utf8), name: "")
                b.kind = "剪贴板"
                if b.title == "未题", let f = s.split(whereSeparator: \.isNewline).first { b.title = String(Tidy.trim(f).prefix(12)) }
                return b
            }
        }
        take("正在取 \(h)") { tell in
            let (d, r) = try await URLSession.shared.data(from: u)
            guard (r as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true else { throw Unreadable("这个网页打不开") }
            guard d.count < 40 << 20 else { throw Unreadable.huge }
            let last = r.suggestedFilename ?? u.lastPathComponent
            return try await Desk.read(d, last.isEmpty ? h : last, tell)
        }
    }

    private static func read(_ d: Data, _ name: String, _ tell: @escaping @Sendable (String) -> Void) async throws -> Draft {
        let b = [UInt8](d)
        return try Reader.kind(b, name: name) == .pdf ? await Pdf.open(d, name: name, tell) : Reader.open(b, name: name)
    }

    private func take(_ what: String, _ work: @escaping @Sendable (@escaping @Sendable (String) -> Void) async throws -> Draft) {
        seen(); stopWriting(); clearChoice(); picking = false; contents = false; tidied = nil
        reader?.cancel()
        arrival = .reading(what)
        reader = Task { @MainActor [weak self] in
            let tell: @Sendable (String) -> Void = { t in Task { @MainActor in if case .reading = self?.arrival { self?.arrival = .reading(t) } } }
            let job = Task.detached(priority: .userInitiated) {
                let b = try await work(tell), shape = Tidy.Shape(b.chapters.flatMap(\.lines))
                var n = Tidy.Count()
                for c in b.chapters { _ = Shelf.tidy(Shelf.segs(c.lines), shape, &n) }
                return (b, n, Twin.woven(b), Han.old(b.chapters.prefix(30).flatMap { $0.lines.prefix(60) }.joined(separator: "\n")))
            }
            do {
                let (b, n, w, o) = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
                guard !Task.isCancelled, let self else { return }
                self.woven = w; self.split = w; self.old = o; self.arrival = .ready(b, n); self.buzz()
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.arrival = nil
                self.say((error as? Unreadable)?.text ?? (error is URLError ? "网页取不到，看看网络" : "这个文件打不开"))
            }
        }
    }

    // MARK: 中英对照

    /// 正要放进来的这本是一段中文一段英文；拆不拆成对照
    private(set) var woven = false
    var split = true
    /// 正要放进来的这本是繁体；看不看成简体，记住上回选的
    private(set) var old = false
    var simple = UserDefaults.standard.bool(forKey: "simple") { didSet { UserDefaults.standard.set(simple, forKey: "simple") } }
    /// 正请手机翻译的这一页。系统的翻译只肯在界面里开工，所以放在这里等界面来取
    private(set) var asking: TranslationSession.Configuration?

    /// 摆出译文，或者收起来
    func flipTwins() {
        guard var c = book, let on = c.twins, let s = paper.streams.firstIndex(where: { $0.book == c.id }) else { return }
        contents = false; footnote = nil; endNoting(); stopWriting(); clearChoice()
        c.twins = !on
        do { try Shelf.save(c) } catch { return say("没存上，看看手机还有没有空间") }
        book = c
        hold(paper.streams[s].id) { paper.streams[s].twinned = !on }
        if !on, !paper.streams[s].universe.shape.flat { say("点一下字，再点「译文」") }
        buzz(); save(); translateHere()
    }

    /// 眼前这本是不是繁体
    var bookIsOld: Bool {
        guard let c = book, let s = paper.streams.first(where: { $0.book == c.id }) else { return false }
        return c.simple != nil || Han.old(c.pages.map(\.title).joined(separator: "") + String(s.segs.filter { $0.ink == .print }.flatMap(\.chars).prefix(1500)))
    }
    /// 繁体看成简体，再点一下看回繁体。存着的字不动
    func flipSimple() {
        guard var c = book, let s = paper.streams.firstIndex(where: { $0.book == c.id }) else { return }
        contents = false; footnote = nil; endNoting(); stopWriting(); clearChoice()
        c.simple = !(c.simple == true); simple = c.simple == true
        do { try Shelf.save(c) } catch { return say("没存上，看看手机还有没有空间") }
        book = c
        hold(paper.streams[s].id) { paper.streams[s].simple = c.simple == true }
        say(c.simple == true ? "看成简体了，书上存的还是繁体" : "看回繁体了"); buzz(); save()
    }

    /// 挑同一本书的另一种文字的版本，配成对照
    func pickTwin() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-twin"), i + 1 < args.count { return match(URL(fileURLWithPath: args[i + 1])) }
        #endif
        FilePicker.open(FilePicker.books) { [weak self] in self?.match($0) }
    }
    func match(_ u: URL) {
        guard let b = book, let s = paper.streams.firstIndex(where: { $0.book == b.id }) else { return }
        contents = false; stopWriting(); clearChoice(); writeLeaf(s)
        reader?.cancel()
        arrival = .reading("正在读另一个版本")
        reader = Task { @MainActor [weak self] in
            let job = Task.detached(priority: .userInitiated) { try await Desk.load(u) { _ in } }
            do {
                let d = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
                guard !Task.isCancelled else { return }
                self?.arrival = .busy("正在一段一段地配")
                let n = try await Task.detached(priority: .userInitiated) { try Shelf.pair(b.id, with: d) }.value
                guard let self else { return }
                self.arrival = nil
                self.echo(b.id); self.say("配好了 \(n) 段译文\(self.howTo)")
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.arrival = nil
                self.say((error as? Unreadable)?.text ?? "这个文件打不开")
            }
        }
    }
    private var howTo: String { universe.shape.flat ? "" : "。点一下字，再点「译文」" }

    /// 译文换过了：重新挂到眼前这一页上
    private func echo(_ id: String, animated: Bool = false) {
        book = Shelf.card(id)
        guard let s = paper.streams.firstIndex(where: { $0.book == id }) else { return }
        if animated {
            let id = paper.streams[s].id, was = view.start(id, paper.streams[s].page)
            paper.echo(s); refresh()
            if let was, let new = view.start(id, paper.streams[s].page), new != was { view.shift(id, by: new - was); rebuild() }          // 翻好的是上面那一页，眼前别动
        } else { hold(paper.streams[s].id) { paper.echo(s) } }
        buzz()
    }

    /// 让手机自己翻：看到哪一页翻哪一页，不联网也行
    func askPhone() {
        guard var c = book, let s = paper.streams.firstIndex(where: { $0.book == c.id }) else { return }
        contents = false; stopWriting(); clearChoice(); writeLeaf(s)
        switch Twin.tongue(of: paper.streams[s].segs.filter { $0.ink == .print }.map(\.text)) {
        case .zh: c.into = "en"
        case .en: c.into = "zh-Hans"
        case .none: return say("这一页没有要翻的字")
        }
        c.twins = true
        do { try Shelf.save(c) } catch { return say("没存上，看看手机还有没有空间") }
        book = c; paper.streams[s].twinned = true
        translateHere()
    }

    /// 眼前这一页还没翻过，就请手机翻
    private func translateHere() {
        guard let c = book, let to = c.into, c.twins == true, !Shelf.echoed(c.id, page) else { return }
        #if DEBUG
        // 测试机上没有系统翻译，拿一句固定的话顶替，看后面的路走不走得通
        if ProcessInfo.processInfo.arguments.contains("-parrot") { Task { @MainActor in self.translated(c.id, page, lines(c)) { _ in "The quick brown fox jumps over the lazy dog." } }; return }
        #endif
        say("手机正在翻译这一页")
        let from = to == "en" ? "zh-Hans" : "en"
        if asking?.target == Locale.Language(identifier: to) { asking?.invalidate() }
        else { asking = .init(source: Locale.Language(identifier: from), target: Locale.Language(identifier: to)) }
    }
    /// 眼前这一页要翻的一段段，题目也算
    private func lines(_ c: BookCard) -> [String] {
        guard let s = paper.streams.firstIndex(where: { $0.book == c.id }) else { return [] }
        let l = paper.leaf(s, page, x: 0, y: 0).segs
        return l.filter { $0.ink == .title }.map(\.text) + Twin.paragraphs(l)
    }
    private func translated(_ id: String, _ n: Int, _ all: [String], _ say: (Int) -> String?) {
        guard let s = paper.streams.firstIndex(where: { $0.book == id }), paper.streams[s].sheets.contains(n) else { return }
        let l = paper.leaf(s, n, x: 0, y: 0).segs
        let t = Twin.hang(all.enumerated().map { Twin.Line(text: $1, twin: say($0)) }, on: [l])[0]
        do { try Shelf.save(twins: t, n, of: id) } catch { return self.say("没存上，看看手机还有没有空间") }
        echo(id, animated: true)
    }
    /// 界面把系统的翻译送来了
    @MainActor func translate(_ session: TranslationSession) async {
        guard let c = book, let to = c.into, !Shelf.echoed(c.id, page) else { return }
        let n = page, all = lines(c), want: Twin.Tongue = to == "en" ? .zh : .en
        let ask = all.enumerated().filter { Twin.tongue($1) == want }.map { TranslationSession.Request(sourceText: Tidy.trim(Things.bare($1)), clientIdentifier: "\($0)") }
        do {
            var got: [Int: String] = [:]
            for r in try await session.translations(from: ask) { if let i = r.clientIdentifier.flatMap(Int.init) { got[i] = r.targetText } }
            translated(c.id, n, all) { got[$0] }
            if n == page, note == "手机正在翻译这一页" { say("翻好了\(howTo)") }
        } catch {
            guard !Task.isCancelled else { return }
            // 一页也没翻成：退回没有译文的样子
            if !c.pages.indices.contains(where: { Shelf.echoed(c.id, $0) }), var b = Shelf.card(c.id) { b.twins = nil; b.into = nil; try? Shelf.save(b); echo(c.id) }
            say("手机这会儿翻不了。先在系统的「翻译」里下载好中文和英文，再试一次")
        }
    }

    func refuse() { reader?.cancel(); reader = nil; arrival = nil }

    /// 放上纸：在眼前这一卷的上面添一卷
    func accept(tidy: Bool) {
        guard case .ready(let b, _) = arrival else { return }
        let split = woven && self.split, old = self.old, simple = self.simple
        arrival = .busy("正在放上纸")
        reader = Task { @MainActor [weak self] in
            let c = try? await Task.detached(priority: .userInitiated) { 
                var c = try Shelf.add(b, tidy: tidy, split: split); if old { c.simple = simple; try Shelf.save(c) }
                return c
            }.value
            guard let self else { return }
            self.arrival = nil
            guard let c, let id = self.paper.addBook(c, at: self.view.here?.index ?? 0, universe: Form.page.dress) else { return self.say("没放成，看看手机还有没有空间") }
            self.stored[Self.key(c.id, 0)] = Shelf.leaf(c.id, 0)
            self.view.stock(PaperView.stuff(self.paper)) { [weak self] in
                guard let self else { return }
                self.refresh(animated: false)
                self.view.read(id, at: 0, animated: false)
                self.syncUniverse(); self.save(); self.buzz()
            }
        }
    }

    /// 早先放进来的同一本，那时候还不会读图
    var older: BookCard? {
        guard case .ready(let b, _) = arrival, !b.things.isEmpty else { return nil }
        return paper.streams.compactMap { $0.book.flatMap(Shelf.card) }.first { $0.things == nil && $0.twins == nil && $0.title == b.title && $0.author == b.author }
    }

    /// 把图和注释补进那一本：写过的字、读到的地方都留着
    func refill() {
        guard let o = older, case .ready(let b, _) = arrival, let s = paper.streams.firstIndex(where: { $0.book == o.id }) else { return }
        writeLeaf(s)
        let page = paper.streams[s].page
        arrival = .busy("正在补上图和注释")
        reader = Task { @MainActor [weak self] in
            let r = try? await Task.detached(priority: .userInitiated) { try Shelf.refill(o.id, with: b, page: page) }.value
            guard let self else { return }
            self.arrival = nil
            guard let r, let s = self.paper.streams.firstIndex(where: { $0.book == o.id }) else { return self.say("没补成，书还是原来的样子") }
            let look = self.paper.streams[s].universe
            self.paper.streams.remove(at: s)
            guard let id = self.paper.addBook(r.card, page: r.page, at: s, universe: look) else { return self.say("没补成") }
            self.paper.rebook(o.id, r.card.id)          // 纸条记着的是旧的那本，先改过来再收旧书
            self.forget(o.id); self.stored[Self.key(r.card.id, r.page)] = Shelf.leaf(r.card.id, r.page)
            self.refresh(animated: false)
            self.view.read(id, at: 0, animated: false)
            self.syncUniverse(); self.writeOut()
            Shelf.remove(o.id)
            self.say("补上了，写过的字都在"); self.buzz()
        }
    }

    /// 手上正拉着：n 是松手会翻去哪边
    func tugging(_ n: Int) {
        guard n != 0, let c = book else { if tug != nil { tug = nil }; return }
        let p = c.pages[min(max(0, page + n), c.pages.count - 1)], t = p.more && n > 0 || n < 0 && c.pages[page].more ? "松手，接着读" : "松手，\(n > 0 ? "翻到" : "回到")\(c.shown(p.title).prefix(16))"
        if tug != t { tug = t; buzz() }
    }

    func turn(by n: Int) { turn(to: page + n, end: n < 0) }

    /// 翻到第 n 页
    func turn(to n: Int, end: Bool = false) {
        footnote = nil
        contents = false
        endNoting()
        if pending != nil { keep() }
        stopWriting(); clearChoice(); tidied = nil
        guard let s = paper.streams.firstIndex(where: { $0.id == view.current }), let b = paper.streams[s].book, n >= 0, n < paper.streams[s].pages else { return }
        // 已经连在纸上的，直接滑过去
        if paper.streams[s].universe.rolls, view.start(view.current, n) != nil {
            paper.streams[s].page = n
            settle(s, at: 0); paper.streams[s].page = n
            syncUniverse(); buzz(); save(); return translateHere()
        }
        guard n != paper.streams[s].page else { return view.read(view.current, at: 0) }
        writeLeaf(s); coming = nil
        guard let l = paper.turn(s, to: n) else { return say("这一章打不开") }
        forget(b); stored[Self.key(b, n)] = l
        view.land(down: 0, paper.streams[s].id)
        refresh(turning: paper.streams[s].id)
        view.land(paper.streams[s].id, x: 0, y: 0, end: end)
        settle(s, at: 0); paper.streams[s].page = n
        syncUniverse(); buzz(); save(); translateHere()
    }

    /// 把眼前这一页存回书架。没变就不写
    func writeLeaf(_ i: Int) {
        guard let b = paper.streams[i].book else { return }
        let id = paper.streams[i].id
        var p: (Int, String)?
        if case .rewrite(let seg, let rev) = pending { p = (seg, String(rev.original)) }
        var saved = false
        for n in paper.streams[i].sheets {
            // 停在哪里只有眼前这一页要记，别的页照旧
            let k = Self.key(b, n), here = n == paper.streams[i].page
            let l = paper.leaf(i, n, x: here ? Double(view.off[id] ?? 0) : stored[k]?.x ?? 0, y: here ? Double(depth(i)) : stored[k]?.y ?? 0, pending: p)
            guard l != stored[k] else { continue }
            do { try Shelf.save(l, n, of: b); stored[k] = l; saved = true } catch { say("没存上，看看手机还有没有空间") }
        }
        if saved, book?.id == b { book = Shelf.card(b) }
    }
    /// 翻到多低，从眼前这一页的开头量起
    private func depth(_ i: Int) -> CGFloat { let id = paper.streams[i].id; return (view.down[id] ?? 0) - (view.start(id, paper.streams[i].page) ?? 0) }

    /// 从纸上取下一本书
    func takeDown() {
        aloud.stop()
        guard let b = book, let s = paper.streams.firstIndex(where: { $0.book == b.id }) else { return }
        contents = false; tidied = nil
        stopWriting()
        paper.streams.remove(at: s)
        forget(b.id); coming = nil; book = nil
        if paper.streams.isEmpty { Texts.first(paper) }
        refresh(animated: false)
        Shelf.remove(b.id)
        syncUniverse(); save(); say("取下来了")
    }

    // MARK: 一键排版

    /// 眼前是书就排整本，是自己写的就排这一卷。只动空格、换行和标点
    func tidy() {
        contents = false
        if pending != nil { keep() }
        stopWriting(); clearChoice()
        guard let s = paper.streams.firstIndex(where: { $0.id == view.current }) else { return }
        let id = paper.streams[s].id
        if let b = paper.streams[s].book {
            writeLeaf(s)
            arrival = .busy("正在排版")
            reader = Task { @MainActor [weak self] in
                let n = try? await Task.detached(priority: .userInitiated) { try Shelf.tidy(b) }.value
                guard let self else { return }
                self.arrival = nil
                guard let n else { return self.say("没排成，书还是原来的样子") }
                self.reload(b)
                if n.total > 0 { self.tidied = Tidied(stream: id, book: b, count: n) } else { self.say(n.words) }
            }
            return
        }
        var n = Tidy.Count()
        let old = paper.streams[s].segs, new = Shelf.tidy(old.map { $0.saved() }, nil, &n)
        guard n.total > 0 else { return say(n.words) }
        if new.count == old.count { for (g, w) in zip(old, new) where g.text != w.text { paper.setText(g.id, Array(w.text)) } }          // 没动的字留在原处，动了的游过去
        else {
            let kept = paper.saved(s) ?? []
            paper.streams[s].segs = new.map { paper.makeSeg($0) }
            paper.anchor(kept, in: s)
        }
        paper.streams[s].segs.removeAll { $0.chars.isEmpty }
        tidied = Tidied(stream: id, book: nil, count: n, before: old, after: paper.streams[s].segs.map(\.text))
        refresh(); save(); buzz()
    }

    /// 撤回排版
    func untidy() {
        guard let t = tidied else { return untidyBook() }
        tidied = nil
        if t.book != nil { return untidyBook() }
        guard let s = paper.streams.firstIndex(where: { $0.id == t.stream }), paper.streams[s].segs.map(\.text) == t.after else { return say("排完又写过字了，这一卷不退") }
        let kept = paper.saved(s) ?? []
        paper.streams[s].segs = t.before
        paper.anchor(kept, in: s)
        refresh(); save(); buzz()
    }

    func untidyBook() {
        contents = false
        guard let s = paper.streams.firstIndex(where: { $0.id == view.current }), let b = paper.streams[s].book else { return }
        stopWriting(); writeLeaf(s)
        guard let kept = try? Shelf.untidy(b) else { return say("没退成") }
        reload(b)
        say(kept > 0 ? "退回原样了；排完又写过字的 \(kept) 页没动" : "退回原样了")
    }

    func settleTidy() { tidied = nil }

    private func reload(_ b: String) {
        guard let s = paper.streams.firstIndex(where: { $0.book == b }) else { return }
        let id = paper.streams[s].id, y = depth(s), n = paper.streams[s].page
        guard let l = paper.turn(s, to: n) else { return }
        coming = nil; view.cool(); forget(b); stored[Self.key(b, n)] = l; book = Shelf.card(b)
        view.land(down: y, id)
        refresh(turning: id)
        view.land(id, x: view.off[id] ?? 0, y: y, end: false)
        settle(s, at: y)
        save(); buzz()
    }

    // MARK: 去哪

    func overview() {
        footnote = nil; endNoting()
        nearby = FilePicker.nearby()
        seen(); stopWriting(); clearChoice(); taking = false; away = nil
        view.showAll()
    }

    /// 从看全部回到刚才那一卷
    func goBack() { view.read(view.current) }

    func cameraMoved(still: Bool) {
        guard opened else { return }
        if far != view.isFar { far = view.isFar }
        if writing { placePen() }
        syncUniverse()
        if moving != view.moving { moving = view.moving }
        turnFolio(still)
        if let l = look { if l.glass { steer() } else if l.su { gild() } }
        if still { frames = view.frames; save() }
    }

    // MARK: 玻璃主题的工具栏

    /// 往后读着，工具栏收起来了；往回滑、点没有字的地方就回来
    private(set) var tucked = false
    /// 从「更多」里点的搜全书
    @ObservationIgnored var seeking = false
    @ObservationIgnored private var steered = (id: -1, flat: false, at: CGFloat(0), run: CGFloat(0))
    private func steer() {
        guard !far, !writing, let sc = view.here else { return }
        let flat = sc.rolls, at = (flat ? view.down[sc.id] : view.off[sc.id]) ?? 0
        guard steered.id == sc.id, steered.flat == flat else { steered = (sc.id, flat, at, 0); tuck(false); return }
        let d = at - steered.at; steered.at = at
        guard abs(d) < 600 else { return }                 // 跳过去的不算滑
        steered.run = d * steered.run < 0 ? d : steered.run + d
        if at < 24 || steered.run < -20 { tuck(false) } else if steered.run > 44 { tuck(true) }
    }
    func tuck(_ on: Bool) { guard tucked != on else { return }; tucked = on; view.sink(on || calm) }

    // MARK: 金边

    /// 整本书读到几成：右边的金边慢慢薄下去，左边厚起来
    private(set) var gone = 0.0
    /// 光走到金边的哪里。跟着滑动来回走；关了「材质」的动效就停在一处
    private(set) var glow = 0.12
    /// 键盘占多高：金边收到键盘上面，还是完整一圈
    private(set) var raised: CGFloat = 0
    /// 有面板开着，后面的书页暗一点
    var shaded: Bool { picking || contents || taking || noting != nil || arrival != nil }
    private func gild() {
        guard !far, let i = paper.streams.firstIndex(where: { $0.id == view.current }), let sc = view.here else { return }
        let off = Double(abs(view.off[view.current] ?? 0)), long = max(1, Double(sc.rolls ? sc.height : sc.length)), part = min(1, off / long), st = paper.streams[i]
        var g = part
        if let b = book, st.book == b.id, b.pages.count > 1 { g = (Double(st.page ?? 0) + part) / Double(b.pages.count) }
        if abs(g - gone) > 0.004 { gone = g }
        var l = 0.12
        if Motion.shared.on(.matter) { let t = (off / 700 + 0.12).truncatingRemainder(dividingBy: 2); l = t > 1 ? 2 - t : t }
        if abs(l - glow) > 0.003 { glow = l }
    }

    // MARK: 页码

    /// 眼前这一页在纸书上是第几页；短稿、远看、写着字、下面开着纸条的时候没有
    private(set) var folio: String?
    @ObservationIgnored private var paces: [String: Int] = [:]
    @ObservationIgnored private var looked: CFTimeInterval = 0
    private func turnFolio(_ still: Bool) {
        // 滑着的时候一秒看十回就够了
        let t = CACurrentMediaTime(); guard still || t - looked > 0.1 else { return }
        looked = t
        let n = pageNow(); if n != folio { folio = n }
        view.imprint(busy ? nil : n)
    }
    /// 下面开着纸条、正写着字、看全部的时候，页码让开
    var busy: Bool { far || writing || picking || contents || taking || tidied != nil || noting != nil || arrival != nil || choice?.done == true || folding != nil }
    func refolio() { if opened { turnFolio(true) } }
    /// 每一段有几个字，数过的不再数：长文章滑着的时候一秒要问十回
    @ObservationIgnored private var weights: [Int: (n: Int, w: Int)] = [:]
    private func weigh(_ s: Seg) -> Int {
        if let k = weights[s.id], k.n == s.chars.count { return k.w }
        if weights.count > 6000 { weights = [:] }
        let w = Folio.weigh(s.chars); weights[s.id] = (s.chars.count, w); return w
    }
    private func pageNow() -> String? {
        guard !view.isFar, let i = paper.streams.firstIndex(where: { $0.id == view.current }), let sc = view.board.scroll(view.current) else { return nil }
        let st = paper.streams[i], flat = sc.form.flat
        guard let at = view.place(CGPoint(x: view.bounds.midX, y: view.bounds.height * (flat ? 0.45 : 0.4)))?.point else { return nil }
        let hit = view.board.hit(at, in: st.id); var seg = st.segs.last?.id ?? 0, k = Int.max
        if case .char(let s, let n) = hit { seg = s; k = n } else if case .source(let s) = hit { seg = s; k = 0 }
        guard let g = st.segs.firstIndex(where: { $0.id == seg }) else { return nil }
        let own = st.book == nil, page = st.segs[g].page
        // 书里只数书上的字：自己写在行间的不占页
        func count(_ s: Seg) -> Bool { own || s.page == page && s.ink == .print }
        let here = count(st.segs[g]) ? Folio.weigh(st.segs[g].chars.prefix(k)) : 0; var before = 0
        for s in st.segs[..<g] where count(s) { before += weigh(s) }
        if let id = st.book {
            guard let c = book?.id == id ? book : Shelf.card(id) else { return nil }
            if paces[id] == nil { let text: String = Shelf.leaf(id, min(1, c.pages.count - 1))?.segs.map(\.text).joined() ?? ""; paces[id] = Folio.pace(text) }
            let pace = paces[id] ?? 500
            guard c.pages.count > 1 || c.count > pace else { return nil }
            return Folio.label(c.pages, page, before + here, pace: pace)
        }
        // 自己写的：够得上一页多，才有页码
        var all = 0; for s in st.segs { all += weigh(s) }
        let pace = Folio.pace(st.segs.lazy.flatMap(\.chars))
        return all > pace ? String((before + here) / pace + 1) : nil
    }

    // MARK: 成稿

    func share() {
        stopWriting()
        let t = paper.manuscript
        guard !t.isEmpty else { say("纸上还没有你写的字"); return }
        let v = UIActivityViewController(activityItems: [t], applicationActivities: nil)
        view.top?.present(v, animated: true)
    }

    var penElement: UIView? { writing ? pen : nil }

    // MARK: 杂

    /// 正在这一段里写
    func writes(_ seg: Int) -> Bool { penSeg == seg }

    // MARK: 主题

    /// 换主题：纸是原来的样子，黄金有素和漆两面。存着的字、每本书原来的字和纸都不动
    func wear(theme t: Theme) {
        guard t != theme, !swapping else { return }
        t.keep(); if let d = view.systemDark { dim = d }
        // 自己画的面板和系统的面板不能当场对调：旧的那一块还没收完，新的盖上来，它就卡在半路，合上以后整个屏幕点不动。
        // 先合上，换好了，再从按钮里长出来
        guard picking, (t.look(dark: dim ?? false)?.glass == true) != (look?.glass == true) else { theme = t; return guise() }
        swapping = true; picking = false
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.5)); guard let self else { return }
            // 系统的面板收得慢，等它真走了再换：不然它走到最后还会回头把新开的那一块关掉
            for _ in 0..<40 where self.view.window?.rootViewController?.presentedViewController != nil { try? await Task.sleep(for: .seconds(0.1)) }
            self.theme = t; self.guise()
            // 头一回要先把纸备进显存，真换上了再打开，不然打开的还是旧的那一块
            let glass = t.look(dark: self.dim ?? false)?.glass == true
            for _ in 0..<50 where (self.look?.glass == true) != glass { try? await Task.sleep(for: .seconds(0.1)) }
            try? await Task.sleep(for: .seconds(0.8)); self.swapping = false
            if !self.sheeted, !self.writing, !self.calm, !self.far { self.picking = true }
        }
    }
    @ObservationIgnored private(set) var swapping = false
    /// 系统换了深浅
    func dusk(_ dark: Bool) { guard dark != dim else { return }; dim = dark; guise() }
    /// 眼前该穿哪一身，就给每一卷换上；要用的纸先备进显存，换的时候不闪
    private func guise() {
        let l = theme.look(dark: dim ?? false)
        guard l != look else { return settle(l) }
        let go = { [weak self] in
            guard let self else { return }
            let change = {
                self.look = l; Kit.look = l; self.settle(l)
                for i in self.paper.streams.indices { if let l { self.paper.streams[i].universe.dress(l.picks, body: l.body, glass: l.glass) } else { self.paper.streams[i].universe.undress() } }
                self.universe = self.paper.streams.first { $0.id == self.view.current }?.universe ?? self.universe
            }
            // 字体跟着换，一行几个字就不一样了：正读着的，还停在原来那个字
            if self.opened, !self.view.isFar, self.penSeg == nil { self.hold(self.view.current, nil, change) }
            else { change(); self.refresh(animated: false); if self.penSeg != nil { self.moveCaret() } }
            self.save()
        }
        guard opened, let l else { return go() }
        view.stock([l.material] + PaperView.stuff(paper), then: go)
    }
    /// 玻璃主题的深浅和系统不一样，才把自己这扇窗固定住；一样就让系统管着，它一变我们就知道
    private func settle(_ l: Theme.Look?) {
        guard let l, l.glass, l.dark != (dim ?? false) else { view.side = .unspecified; return }
        view.side = l.dark ? .dark : .light
    }
    /// 新添的书、新写的一篇，也跟着穿上
    private func clothe() {
        guard let l = look else { return }
        for i in paper.streams.indices where paper.streams[i].universe.own == nil { paper.streams[i].universe.dress(l.picks, body: l.body, glass: l.glass) }
        if universe.own == nil { universe.dress(l.picks, body: l.body, glass: l.glass) }
    }

    func refresh(animated: Bool = true, turning: Int? = nil) {
        clothe()
        var tint: [UInt32: Float] = [:]
        if case .rewrite(let seg, let rev) = pending {
            // AI 那段字本来就是青色，改动就换成朱色，免得看不出来
            let on: Float = paper.find(seg).map { paper.streams[$0.s].segs[$0.g].ink } == .ai ? 1 : 3
            for p in rev.parts where !p.same { for id in p.shownIDs { tint[id] = p.on ? on : 4 } }
        }
        if let seg = penSeg, let r = pen.markedRange, let (s, g) = paper.find(seg) {
            let ids = paper.streams[s].segs[g].ids
            for i in charIndex(r.location)..<max(charIndex(r.location), min(ids.count, charIndex(r.location + r.length))) { tint[ids[i]] = 5 }
        }
        for g in wet { if let (s, i) = paper.find(g) { for id in paper.streams[s].segs[i].ids { tint[id] = 3 } } }
        view.unfold(penSeg)
        view.refresh(paper, tint: tint, animated: animated, turning: turning)
        drawMarks()
        placePen()
    }

    func say(_ s: String, _ t: Double? = nil) {
        note = s
        noteTimer?.cancel()
        noteTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(t ?? max(3.5, 1.5 + Double(s.count) * 0.2)))      // 长的多留一会儿，读得完
            if !Task.isCancelled { self?.note = nil }
        }
    }

    func buzz() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }

    /// 刚去「文件」里放了书回来，菜单里就该有
    @objc private func comeBack() { nearby = FilePicker.nearby(); if let d = view.systemDark { dusk(d) } }

    @objc private func leave() { saver?.cancel(); writeOut() }

    func save() {
        saver?.cancel()
        saver = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.writeOut() }
        }
    }

    private func writeOut() {
        guard opened else { return }
        for i in paper.streams.indices {
            paper.streams[i].x = Double(view.off[paper.streams[i].id] ?? 0); paper.streams[i].y = Double(depth(i))
        }
        for i in paper.streams.indices { writeLeaf(i) }
        var p: (Int, String)?
        if case .rewrite(let seg, let rev) = pending { p = (seg, String(rev.original)) }
        let snap = paper.snapshot(last: (0, Double(view.here?.index ?? 0)), pending: p), md = paper.manuscript
        Task.detached(priority: .utility) {
            if let d = try? JSONEncoder().encode(snap) { try? d.write(to: Paper.file, options: .atomic) }
            try? md.write(to: Paper.draftFile, atomically: true, encoding: .utf8)
        }
    }
}

/// 看不见的笔：只为了借用系统键盘和输入法。字由纸来画。
final class Pen: UITextView {
    func configure() {
        backgroundColor = .clear
        textColor = .clear
        tintColor = .clear
        alpha = 0.02
        isScrollEnabled = false
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        smartDashesType = .no
        inlinePredictionType = .no
        writingToolsBehavior = .none
        accessibilityIdentifier = "pen"
        frame = CGRect(x: 0, y: 0, width: 1, height: 1)
    }
    /// 手指穿过去，落在纸上
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }

    var markedRange: NSRange? {
        guard let r = markedTextRange else { return nil }
        let a = offset(from: beginningOfDocument, to: r.start), n = offset(from: r.start, to: r.end)
        return n > 0 ? NSRange(location: a, length: n) : nil
    }
}
