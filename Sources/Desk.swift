import SwiftUI
import UIKit

/// 桌前的人能做的事：读、写、圈、升级、换宇宙。没有模式，全看手上在做什么。
@Observable
final class Desk: NSObject, UITextViewDelegate {
    @ObservationIgnored let paper = Paper()
    @ObservationIgnored let view = PaperView()
    @ObservationIgnored private let pen = Pen()

    // 界面要看的状态
    private(set) var writing = false
    private(set) var choice: Choice?          // 圈起来的字
    private(set) var pending: Pending?        // AI 改完等你定夺
    private(set) var working: Upgrade?
    private(set) var far = false
    private(set) var lost = false
    private(set) var back: [CGPoint] = []
    private(set) var universe = Universe()
    private(set) var frames = 0
    var picking = false { didSet { if picking { hint = false } } }
    var note: String?
    var hint = !UserDefaults.standard.bool(forKey: "hintSeen")

    struct Choice: Equatable { var seg: Int; var range: Range<Int>; var whole: Bool; var own: Bool; var done = false }
    enum Pending {
        case rewrite(seg: Int, rev: Revision)
        case insert(seg: Int)
        var changes: Int { if case .rewrite(_, let r) = self { return r.changes }; return 1 }
        var isInsert: Bool { if case .insert = self { return true }; return false }
    }

    @ObservationIgnored private var penSeg: Int?
    @ObservationIgnored private var holdStart: Int?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var saver: Task<Void, Never>?
    @ObservationIgnored private var noteTimer: Task<Void, Never>?

    override init() {
        super.init()
        view.desk = self
        pen.delegate = self
        pen.configure()
        view.addSubview(pen)
        let args = ProcessInfo.processInfo.arguments
        if !args.contains("-fresh"), let d = try? Data(contentsOf: Paper.file), let p = try? JSONDecoder().decode(SavedPaper.self, from: d) {
            paper.load(p)
            if let x = p.lastX, let y = p.lastY { start = CGPoint(x: x, y: y) }
        } else { Texts.fill(paper) }
        if args.contains("-fresh") { hint = true }
        #if DEBUG
        // 截图用：把第一栏换到指定的宇宙
        if let i = args.firstIndex(of: "-world"), i + 2 < args.count, !paper.streams.isEmpty {
            paper.streams[0].universe = Universe(face: args[i + 1], material: args[i + 2])
        }
        if args.contains("-dark") { view.overrideUserInterfaceStyle = .dark }
        #endif
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(keyboard), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        nc.addObserver(self, selector: #selector(leave), name: UIApplication.willResignActiveNotification, object: nil)
    }

    @ObservationIgnored private var start: CGPoint?
    @ObservationIgnored private var opened = false

    /// 尺寸定下来后，把镜头放到上次离开的地方
    func open() {
        guard !opened, view.bounds.width > 0 else { return }
        opened = true
        view.refresh(paper, animated: false)
        let c = start ?? CGPoint(x: Layout.width / 2, y: view.bounds.midY - 110)
        view.fly(to: c, k: 1, animated: false)
        syncUniverse()
        Task { AI.warmUp() }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-compare") { view.compareWithSystem() }
        if ProcessInfo.processInfo.arguments.contains("-lens") {
            Task { @MainActor in
                while true { view.pretendTouch(CGPoint(x: 200, y: 300)); try? await Task.sleep(for: .seconds(0.7)) }
            }
        }
        #endif
    }

    func text(of seg: Int) -> String? { paper.find(seg).map { paper.streams[$0.s].segs[$0.g].text } }

    // MARK: 手势传进来的事

    /// 手指一划就是在读：键盘自己退下，没写字的口子自己合上
    func startedReading() {
        if hint { hint = false; UserDefaults.standard.set(true, forKey: "hintSeen") }
        picking = false
        stopWriting()
    }

    func tapped(_ p: CGPoint) {
        if picking { picking = false; return }
        if choice != nil, working == nil { clearChoice(); return }
        if hint { hint = false; UserDefaults.standard.set(true, forKey: "hintSeen") }
        var hit = view.board.hit(p)
        // 点到 AI 改过的地方：退回这一处，再点又换回来
        if case .rewrite(let seg, var rev) = pending, case .char(seg, _) = hit, let b = view.board.box(seg) {
            let i = min(view.board.index(in: b, at: p, caret: false), b.count - 1)
            if let n = rev.part(at: i), !rev.parts[n].same {
                rev.parts[n].on.toggle()
                pending = .rewrite(seg: seg, rev: rev)
                paper.show(rev, in: seg)
                refresh(); buzz()
                return
            }
        }
        if pending != nil { keep(); hit = view.board.hit(p) }
        switch hit {
        case .char(let seg, let i):
            guard let (s, g) = paper.find(seg) else { return }
            switch paper.streams[s].segs[g].ink {
            case .mine, .ai: write(in: seg, at: i)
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
            stopWriting(keepKeyboard: true)
            guard let s = paper.streams.firstIndex(where: { $0.id == stream }), let last = paper.streams[s].segs.last else { return }
            if last.ink == .mine { write(in: last.id, at: last.chars.count) }
            else if let new = paper.insert(.mine, "", after: last.id) { refresh(); write(in: new, at: 0) }
        case .blank:
            stopWriting(keepKeyboard: true)
            let seg = paper.makeSeg(.mine, "")
            paper.addStream(title: "", x: p.x - 4, y: p.y - 18, segs: [seg], universe: universe)
            refresh(); write(in: seg.id, at: 0)
        }
    }

    /// 长按：先圈住整段，手指再走就圈一截
    func held(_ p: CGPoint) {
        guard working == nil, case .char(let hitSeg, let hitIndex) = view.board.hit(p), let at = paper.find(hitSeg) else { return }
        let ids = paper.streams[at.s].segs[at.g].ids
        guard !ids.isEmpty else { return }
        let id = ids[min(hitIndex, ids.count - 1)]
        if pending != nil { keep() }
        stopWriting()
        guard let (seg, i) = paper.whereIs(id), let (s, g) = paper.find(seg) else { return }
        let sg = paper.streams[s].segs[g]
        guard sg.ink != .title, !sg.chars.isEmpty else { return }
        holdStart = min(i, sg.chars.count - 1)
        choice = Choice(seg: seg, range: Board.paragraph(sg.chars, at: i), whole: true, own: sg.ink != .print)
        showChoice(); buzz()
    }

    func circled(to p: CGPoint) {
        guard var c = choice, let a = holdStart, let b = view.board.box(c.seg) else { return }
        let i = min(view.board.index(in: b, at: p, caret: false), b.count - 1)
        guard !c.whole || abs(i - a) > 0 else { return }
        c.whole = false
        c.range = min(a, i)..<max(a, i) + 1
        if c != choice { choice = c; showChoice() }
    }

    func released() {
        holdStart = nil
        choice?.done = true
    }

    /// 不用长按也行：升级正在写的、或者屏幕中间的那一段
    func chooseHere() {
        hint = false
        if pending != nil { keep() }
        let seg: Int, at: Int
        if let s = penSeg, let g = paper.find(s), !paper.streams[g.s].segs[g.g].chars.isEmpty {
            seg = s; at = charIndex(pen.selectedRange.location)
        } else {
            stopWriting()
            let c = view.world(CGPoint(x: view.bounds.midX, y: view.bounds.height * 0.42))
            func d(_ r: CGRect) -> CGFloat { hypot(max(r.minX - c.x, 0, c.x - r.maxX), max(r.minY - c.y, 0, c.y - r.maxY)) }
            guard let b = view.board.boxes.filter({ $0.ink != .title && $0.count > 0 }).min(by: { d($0.rect) < d($1.rect) }) else { return }
            seg = b.seg; at = view.board.index(in: b, at: c)
        }
        guard let (s, g) = paper.find(seg) else { return }
        let sg = paper.streams[s].segs[g]
        pen.resignFirstResponder()
        choice = Choice(seg: seg, range: Board.paragraph(sg.chars, at: at), whole: true, own: sg.ink != .print, done: true)
        showChoice(); buzz()
    }

    private func showChoice() {
        guard let c = choice, let b = view.board.box(c.seg) else { view.selection = []; return }
        view.selection = view.board.rects(b, c.range)
    }

    func clearChoice() { choice = nil; view.selection = []; job?.cancel(); job = nil; working = nil }

    func copyChoice() {
        guard let c = choice, let (s, g) = paper.find(c.seg) else { return }
        UIPasteboard.general.string = String(paper.streams[s].segs[g].chars[c.range])
        clearChoice(); say("已拷贝")
    }

    // MARK: 写

    private func write(in seg: Int, at index: Int) {
        guard let (s, g) = paper.find(seg) else { return }
        let sg = paper.streams[s].segs[g]
        penSeg = seg
        writing = true
        universe = paper.streams[s].universe
        if pen.markedTextRange != nil { pen.unmarkText() }
        pen.text = sg.text
        pen.font = Multiverse.face(universe.face).font(Layout.size)
        placePen()
        let at = min(index, sg.chars.count)
        pen.selectedRange = NSRange(location: String(sg.chars[..<at]).utf16.count, length: 0)
        if !pen.isFirstResponder { pen.becomeFirstResponder() }
        moveCaret()
    }

    private func placePen() {
        guard let seg = penSeg, let b = view.board.box(seg) else { return }
        pen.frame = CGRect(origin: view.screen(b.rect.origin), size: CGSize(width: Layout.width, height: max(Layout.lineHeight, b.rect.height)))
    }

    private func stopWriting(keepKeyboard: Bool = false) {
        if keepKeyboard { pen.unmarkText() } else if pen.isFirstResponder { pen.resignFirstResponder() }
        guard penSeg != nil else { return }
        penSeg = nil; writing = false
        view.showCaret(nil)
        paper.tidy()
        refresh(); save()
    }

    func textViewDidEndEditing(_ t: UITextView) {
        // 键盘被系统收走时也一样收尾；圈选时段落还在，不会被清掉
        if penSeg != nil { penSeg = nil; writing = false; view.showCaret(nil); paper.tidy(); refresh(); save() }
    }

    func textViewDidChange(_ t: UITextView) {
        guard let seg = penSeg else { return }
        let before = paper.find(seg).map { paper.streams[$0.s].segs[$0.g].chars.count } ?? 0
        paper.setText(seg, Array(t.text))
        refresh()
        moveCaret()
        if t.text.count > before, let c = caretPoint() { view.ripple(at: CGPoint(x: c.x - 10, y: c.y + 18), power: 3.5) }
        save()
    }

    func textViewDidChangeSelection(_ t: UITextView) { if penSeg != nil { moveCaret() } }

    private func charIndex(_ utf16: Int) -> Int {
        let s = pen.text ?? ""
        var n = 0, at = 0
        for c in s { if at >= utf16 { break }; at += c.utf16.count; n += 1 }
        return n
    }

    private func caretPoint() -> CGPoint? {
        guard let seg = penSeg, let b = view.board.box(seg) else { return nil }
        let r = pen.selectedRange
        let i = min(charIndex(r.location + r.length), b.layout.carets.count - 1)
        let c = b.layout.carets[i]
        // 行尾的光标留在行尾，不跳到下一行开头
        return CGPoint(x: b.x + c.x, y: b.y + c.y)
    }

    private func moveCaret() {
        guard let c = caretPoint(), let seg = penSeg, let (s, _) = paper.find(seg) else { return }
        let m = paper.streams[s].universe.material
        view.showCaret(c, color: UIColor(Material.color(Multiverse.materials[Multiverse.materialIndex(m)].mine)))
        view.revealCaret()
    }

    @objc private func keyboard(_ n: Notification) {
        guard let r = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else { return }
        let f = view.convert(r, from: nil)
        view.keyboard = max(0, view.bounds.height - f.minY)
        if writing { view.revealCaret() }
    }

    // MARK: 升级

    func upgrade(_ u: Upgrade) {
        guard let c = choice, working == nil, let (s, g) = paper.find(c.seg) else { return }
        if let t = AI.trouble { say(t); return }
        let chars = paper.streams[s].segs[g].chars
        guard c.range.upperBound <= chars.count, !c.range.isEmpty else { return }
        let piece = String(chars[c.range]), context = String(chars[..<c.range.lowerBound])
        working = u
        buzz()
        job = Task { @MainActor [weak self] in
            // 等的时候，这段字底下的水一直在动
            let stir = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    if let r = self?.view.selection.randomElement() {
                        self?.view.ripple(at: CGPoint(x: .random(in: r.minX...r.maxX), y: r.midY), power: 5)
                    }
                    try? await Task.sleep(for: .seconds(0.9))
                }
            }
            defer { stir.cancel() }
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
        choice = nil; view.selection = []
        guard let (s, g) = paper.find(c.seg), paper.streams[s].segs[g].chars == chars else { say("这段字刚才变了，再圈一次"); return }
        if c.own {
            var rev = Revision(of: chars, range: c.range, to: Array(out))
            guard rev.changes > 0 else { say("这段已经很好，AI 没有改动"); return }
            rev.number(paper.streams[s].segs[g].ids) { self.paper.freshIDs($0) }
            pending = .rewrite(seg: c.seg, rev: rev)
            paper.show(rev, in: c.seg)
        } else if let new = paper.insert(.ai, out, after: c.seg) {
            pending = .insert(seg: new)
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

    func wear(face: String? = nil, material: String? = nil) {
        if let face { universe.face = face }
        if let material { universe.material = material }
        dress()
    }

    /// 穿越：随便去一个没去过的宇宙
    func jump() { universe = Multiverse.random(not: universe); dress() }

    private func dress() {
        let id: Int? = penSeg.flatMap { paper.find($0) }.map { paper.streams[$0.s].id } ?? view.nearestColumn()?.id
        if let id, let s = paper.streams.firstIndex(where: { $0.id == id }) { paper.streams[s].universe = universe }
        let c = view.world(CGPoint(x: view.bounds.midX, y: view.bounds.height * 0.4))
        refresh()
        for i in 0..<3 { view.ripple(at: CGPoint(x: c.x + CGFloat(i - 1) * 90, y: c.y + CGFloat(i % 2) * 70), power: 13) }
        if penSeg != nil { moveCaret() }
        buzz(); save()
    }

    private func syncUniverse() {
        guard !writing, let c = view.nearestColumn(), c.universe != universe else { return }
        universe = c.universe
    }

    // MARK: 去哪

    func overview() {
        stopWriting(); clearChoice()
        back.append(view.world(CGPoint(x: view.bounds.midX, y: view.bounds.midY)))
        if back.count > 20 { back.removeFirst() }
        view.showAll()
    }

    func goBack() {
        stopWriting()
        guard let p = back.popLast() else { return }
        view.fly(to: p, k: 1)
    }

    func goNearest() {
        guard let c = view.nearestColumn() else { return }
        view.fly(to: CGPoint(x: c.rect.midX, y: c.rect.minY + min(220, c.rect.height / 2)), k: 1)
    }

    func cameraMoved(k: CGFloat, empty: Bool, still: Bool) {
        guard opened else { return }
        if far != (k < 0.55) { far = k < 0.55 }
        if lost != empty { lost = empty }
        placePen()
        if still { syncUniverse(); frames = view.frames; save() }
    }

    // MARK: 成稿

    func share() {
        stopWriting()
        let t = paper.manuscript
        guard !t.isEmpty else { say("纸上还没有你写的字"); return }
        let v = UIActivityViewController(activityItems: [t], applicationActivities: nil)
        view.window?.rootViewController?.present(v, animated: true)
    }

    var penElement: UIView? { writing ? pen : nil }

    // MARK: 杂

    private func refresh() {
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
        view.refresh(paper, tint: tint)
        placePen()
    }

    func say(_ s: String) {
        note = s
        noteTimer?.cancel()
        noteTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled { self?.note = nil }
        }
    }

    private func buzz() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }

    @objc private func leave() { saver?.cancel(); writeOut() }

    private func save() {
        saver?.cancel()
        saver = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.writeOut() }
        }
    }

    private func writeOut() {
        guard opened else { return }
        let c = view.world(CGPoint(x: view.bounds.midX, y: view.bounds.midY))
        var p: (Int, String)?
        if case .rewrite(let seg, let rev) = pending { p = (seg, String(rev.original)) }
        let snap = paper.snapshot(last: (Double(c.x), Double(c.y)), pending: p), md = paper.manuscript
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
