import SwiftUI
import UIKit

/// 桌前的人能做的事：读、写、圈、升级、换宇宙。没有模式，全看手上在做什么。
@Observable
final class Desk: NSObject, UITextViewDelegate {
    @ObservationIgnored let paper = Paper()
    @ObservationIgnored let view = PaperView()
    @ObservationIgnored private var pen = Pen()
    var penLog: String { "画\(view.frames) 现\(String(format: "%.1f", CACurrentMediaTime().truncatingRemainder(dividingBy: 1000))) 停\(view.isPaused) 键\(Int(view.keyboard)) \(Pen.log)|fr\(pen.isFirstResponder)|n\(pen.text.count)|seg\(penSeg ?? -1)|win\(pen.window != nil)|key\(pen.window?.isKeyWindow ?? false)|\(Int(pen.frame.minX)),\(Int(pen.frame.minY)),\(Int(pen.frame.width)),\(Int(pen.frame.height))" }

    // 界面要看的状态
    private(set) var writing = false
    private(set) var choice: Choice?          // 圈起来的字
    private(set) var pending: Pending?        // AI 改完等你定夺
    private(set) var working: Upgrade? { didSet { view.working = working != nil } }
    private(set) var far = false
    private(set) var universe = Universe()
    private(set) var frames = 0
    var picking = false { didSet { if picking { hint = false; materials = Multiverse.materials } } }
    /// 正在台子上做一份新材质
    var making = false { didSet { if making { stopWriting() } } }
    private(set) var materials = Multiverse.materials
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
            if p.version > 1, let y = p.lastY { start = Int(y) }
        } else { Texts.fill(paper) }
        if args.contains("-fresh") { hint = true }
        #if DEBUG
        // 截图用：把第一卷换到指定的宇宙
        if let i = args.firstIndex(of: "-world"), i + 2 < args.count, !paper.streams.isEmpty {
            paper.streams[0].universe = Universe(face: args[i + 1], material: args[i + 2])
        }
        if args.contains("-dark") { view.overrideUserInterfaceStyle = .dark }
        #endif
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(keyboard), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        nc.addObserver(self, selector: #selector(leave), name: UIApplication.willResignActiveNotification, object: nil)
    }

    @ObservationIgnored private var start = 0
    @ObservationIgnored private var opened = false

    /// 尺寸定下来后，展开到上次离开的地方
    func open() {
        guard !opened, view.bounds.width > 0 else { return }
        opened = true
        view.stock(paper.streams.map(\.universe.material), wait: true)
        view.refresh(paper, animated: false)
        view.restore(Dictionary(uniqueKeysWithValues: paper.streams.map { ($0.id, CGFloat($0.x)) }), Dictionary(uniqueKeysWithValues: paper.streams.map { ($0.id, CGFloat($0.y)) }))
        if !paper.streams.isEmpty { view.read(paper.streams[min(max(0, start), paper.streams.count - 1)].id, animated: false) }
        syncUniverse()
        Task { AI.warmUp() }
    }

    func text(of seg: Int) -> String? { paper.find(seg).map { paper.streams[$0.s].segs[$0.g].text } }

    // MARK: 手势传进来的事

    /// 手指一划就是在读：键盘自己退下，没写字的口子自己合上
    func startedReading() {
        seen()
        picking = false
        stopWriting()
    }

    private func seen() { if hint { hint = false; UserDefaults.standard.set(true, forKey: "hintSeen") } }

    func tapped(_ p: CGPoint, in id: Int) {
        if picking { picking = false; return }
        if choice != nil, working == nil { clearChoice(); return }
        seen()
        var hit = view.board.hit(p, in: id)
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
        if pending != nil { keep(); hit = view.board.hit(p, in: id) }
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
            if let p = penSeg, let (s, g) = paper.find(p), paper.streams[s].id == stream, g == paper.streams[s].segs.count - 1 {
                write(in: p, at: paper.streams[s].segs[g].chars.count); return
            }
            stopWriting(keepKeyboard: true)
            guard let s = paper.streams.firstIndex(where: { $0.id == stream }), let last = paper.streams[s].segs.last else { return }
            if last.ink == .mine { write(in: last.id, at: last.chars.count) }
            else if let new = paper.insert(.mine, "", after: last.id) { refresh(); write(in: new, at: 0) }
        case .blank: stopWriting()
        }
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

    /// 长按：先圈住整段，手指再走就圈一截
    func held(_ p: CGPoint, in id: Int) {
        guard working == nil, case .char(let hitSeg, let hitIndex) = view.board.hit(p, in: id), let at = paper.find(hitSeg) else { return }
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
        seen()
        if pending != nil { keep() }
        let seg: Int, at: Int
        if let s = penSeg, let g = paper.find(s), !paper.streams[g.s].segs[g.g].chars.isEmpty {
            seg = s; at = charIndex(pen.selectedRange.location)
        } else {
            stopWriting()
            guard let (sc, c) = view.place(CGPoint(x: view.bounds.midX, y: view.bounds.height * 0.3)) else { return }
            func d(_ r: CGRect) -> CGFloat { sc.form.flat ? max(r.minY - c.y, 0, c.y - r.maxY) : max(r.minX - c.x, 0, c.x - r.maxX) }
            guard let b = view.board.boxes.filter({ $0.stream == sc.id && $0.ink != .title && $0.count > 0 }).min(by: { d($0.rect) < d($1.rect) }) else { say("这一卷还没有字"); return }
            seg = b.seg; at = view.board.index(in: b, at: c)
        }
        // 先收键盘：没落定的拼音这时才变成字，之后再量这一段有多长
        pen.resignFirstResponder()
        guard let (s, g) = paper.find(seg) else { return }
        let sg = paper.streams[s].segs[g]
        choice = Choice(seg: seg, range: Board.paragraph(sg.chars, at: at), whole: true, own: sg.ink != .print, done: true)
        showChoice(); view.show(view.selection.rects, in: view.selection.id); buzz()
    }

    private func showChoice() {
        guard let c = choice, let b = view.board.box(c.seg) else { view.selection = (0, []); return }
        view.selection = (b.stream, view.board.rects(b, c.range))
    }

    func clearChoice() { choice = nil; view.selection = (0, []); job?.cancel(); job = nil; working = nil }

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
        if !pen.isFirstResponder, ProcessInfo.processInfo.arguments.contains("-penFresh") {
            pen.delegate = nil; pen.removeFromSuperview(); pen = Pen(); pen.delegate = self; pen.configure(); view.addSubview(pen)
        }
        if pen.markedTextRange != nil { pen.unmarkText() }
        pen.text = sg.text
        pen.font = Multiverse.face(for: sg.ink, in: paper.streams[s]).font(20)
        placePen()
        let at = min(index, sg.chars.count)
        pen.selectedRange = NSRange(location: String(sg.chars[..<at]).utf16.count, length: 0)
        if !pen.isFirstResponder { pen.becomeFirstResponder() }
        // 头一次写在书后面：把画的空水面展开到眼前
        if sg.chars.isEmpty, let b = view.board.box(seg), let sc = view.board.scroll(b.stream), !sc.form.flat, sc.tail > 30, abs(sc.tail + b.x) < 1 { view.read(sc.id, at: sc.tail - (sc.form == .scroll ? 26 : 112)) }
        moveCaret()
    }

    private func placePen() {
        guard let seg = penSeg, let b = view.board.box(seg) else { return }
        guard let s = view.board.scroll(b.stream) else { return }
        pen.frame = view.screen(b.rect, in: s)
        if ProcessInfo.processInfo.arguments.contains("-penBig") { pen.frame = CGRect(x: 40, y: 100, width: 240, height: 120) }
    }

    private func stopWriting(keepKeyboard: Bool = false) {
        if keepKeyboard { pen.unmarkText() } else if pen.isFirstResponder { pen.resignFirstResponder() }
        guard penSeg != nil else { return }
        penSeg = nil; writing = false
        view.hideCaret()
        paper.tidy()
        refresh(); save()
    }

    func textViewDidEndEditing(_ t: UITextView) {
        // 键盘被系统收走时也一样收尾；圈选时段落还在，不会被清掉
        if penSeg != nil { penSeg = nil; writing = false; view.hideCaret(); paper.tidy(); refresh(); save() }
    }

    func textViewDidChange(_ t: UITextView) {
        guard let seg = penSeg else { return }
        paper.setText(seg, Array(t.text))
        refresh()
        moveCaret()
        save()
    }

    func textViewDidChangeSelection(_ t: UITextView) { if penSeg != nil { moveCaret() } }

    private func charIndex(_ utf16: Int) -> Int {
        let s = pen.text ?? ""
        var n = 0, at = 0
        for c in s { if at >= utf16 { break }; at += c.utf16.count; n += 1 }
        return n
    }

    private func moveCaret() {
        guard let seg = penSeg, let b = view.board.box(seg) else { return }
        let r = pen.selectedRange, l = b.layout, c = l.carets[min(charIndex(r.location + r.length), l.carets.count - 1)]
        view.showCaret(b.stream, CGPoint(x: b.x + c.x, y: b.y + c.y + (l.flat ? l.pitch / 2 : 0)), size: l.size, flat: l.flat, color: UIColor(red: 0.76, green: 0.29, blue: 0.22, alpha: 1))
        view.revealCaret()
    }

    @objc private func keyboard(_ n: Notification) {
        guard let r = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else { return }
        let f = view.convert(r, from: nil)
        view.keyboard = max(0, view.bounds.height - f.minY)
        if writing, view.keyboard > 0 { view.revealCaret() } else { view.lower() }
    }

    // MARK: 升级

    func upgrade(_ u: Upgrade) {
        guard var c = choice, working == nil, let (s, g) = paper.find(c.seg) else { return }
        if let t = AI.trouble { say(t); return }
        let chars = paper.streams[s].segs[g].chars
        // 整段升级就以此刻的整段为准，刚打完的几个字也算在内
        if c.whole { c = Choice(seg: c.seg, range: Board.paragraph(chars, at: c.range.lowerBound), whole: true, own: c.own, done: c.done); choice = c; showChoice() }
        guard c.range.upperBound <= chars.count, !c.range.isEmpty else { return }
        let piece = String(chars[c.range]), context = String(chars[..<c.range.lowerBound])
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
        guard form != universe.shape else { return }
        let d = form.dress
        universe = Universe(face: d.face, material: d.material, form: form.rawValue)
        dress()
        view.read(view.current, at: 0)
    }

    func wear(face: String? = nil, material: String? = nil) {
        if let face { universe.face = face }
        guard let material else { return dress() }
        // 自己的材质可能还没进显存，备好了再换，不闪一下别的纸
        let id = view.current
        view.stock(paper.streams.filter { $0.id != id }.map(\.universe.material) + [material]) { [weak self] in
            guard let self, self.view.current == id else { return }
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

    /// 别的 App 递来一个 .wordmaterial
    func open(file u: URL) {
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
        view.window?.rootViewController?.present(UIActivityViewController(activityItems: [u], applicationActivities: nil), animated: true)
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

    /// 穿越：随便去一个没去过的宇宙
    func jump() { let n = Multiverse.random(not: universe); wear(face: n.face, material: n.material) }

    private func dress() {
        if let s = paper.streams.firstIndex(where: { $0.id == view.current }) { paper.streams[s].universe = universe }
        refresh(animated: false)      // 换了字体整页重排，字直接就位，不满屏乱飞
        if penSeg != nil { moveCaret() }
        buzz(); save()
    }

    private func syncUniverse() {
        guard !writing, let c = view.here, c.universe != universe else { return }
        universe = c.universe
    }

    // MARK: 去哪

    func overview() {
        seen(); stopWriting(); clearChoice()
        view.showAll()
    }

    /// 从看全部回到刚才那一卷
    func goBack() { view.read(view.current) }

    func cameraMoved(still: Bool) {
        guard opened else { return }
        if far != view.isFar { far = view.isFar }
        if writing { placePen() }
        syncUniverse()
        if still { frames = view.frames; save() }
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

    private func refresh(animated: Bool = true) {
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
        view.refresh(paper, tint: tint, animated: animated)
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
        for i in paper.streams.indices {
            paper.streams[i].x = Double(view.off[paper.streams[i].id] ?? 0); paper.streams[i].y = Double(view.down[paper.streams[i].id] ?? 0)
        }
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
        alpha = ProcessInfo.processInfo.arguments.contains("-penAlpha") ? 1 : 0.02
        isScrollEnabled = false
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        smartDashesType = .no
        inlinePredictionType = .no
        if ProcessInfo.processInfo.arguments.contains("-quiet") { autocorrectionType = .no; spellCheckingType = .no }
        writingToolsBehavior = .none
        accessibilityIdentifier = "pen"
        frame = CGRect(x: 0, y: 0, width: 1, height: 1)
    }
    nonisolated(unsafe) static var log = ""
    static func note(_ t: String) { log += t + String(format: "%.1f ", CACurrentMediaTime().truncatingRemainder(dividingBy: 1000)) }
    static func stack() -> String {
        var out: [String] = []
        for l in Thread.callStackSymbols.dropFirst(2).prefix(22) {
            let w = l.split(separator: " ").map(String.init)
            if w.count > 3 { out.append(String(w[3...].prefix(3).joined(separator: " ").prefix(60))) }
        }
        return out.joined(separator: "<")
    }
    override func insertText(_ t: String) { Self.note("i"); super.insertText(t) }
    override func becomeFirstResponder() -> Bool { let r = super.becomeFirstResponder(); Self.note(r ? "B" : "x"); return r }
    override func resignFirstResponder() -> Bool { let r = super.resignFirstResponder(); Self.note(r ? "R" : "y"); if r { Self.log += "[" + Self.stack() + "] " }; return r }
    override func pressesBegan(_ p: Set<UIPress>, with e: UIPressesEvent?) { Self.log += "p"; super.pressesBegan(p, with: e) }
    /// 手指穿过去，落在纸上
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }

    var markedRange: NSRange? {
        guard let r = markedTextRange else { return nil }
        let a = offset(from: beginningOfDocument, to: r.start), n = offset(from: r.start, to: r.end)
        return n > 0 ? NSRange(location: a, length: n) : nil
    }
}
