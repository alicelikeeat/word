import AVFoundation
import SwiftUI
import UIKit

/// 朗读：一句一句念，念到哪一句就圈到哪一句，一章念完接着念下一章。用手机自带的声音，不联网
@Observable
final class Aloud: NSObject, AVSpeechSynthesizerDelegate {
    enum Pace: String, CaseIterable, Identifiable { case slow = "慢", plain = "常", quick = "快"; var id: String { rawValue }
        var rate: Float { switch self { case .slow: 0.40; case .plain: 0.48; case .quick: 0.56 } } }

    private(set) var on = false
    private(set) var paused = false
    var pace = Pace(rawValue: UserDefaults.standard.string(forKey: "pace") ?? "") ?? .plain { didSet { UserDefaults.standard.set(pace.rawValue, forKey: "pace"); if on, pace != oldValue { again() } } }
    /// 念完一句，要下一句；没有了就是空的
    @ObservationIgnored var next: () -> String? = { nil }
    /// 刚才那一句从头再念
    @ObservationIgnored private var line = ""
    @ObservationIgnored private var turn = 0
    @ObservationIgnored var ended: () -> Void = {}
    @ObservationIgnored private lazy var voice: AVSpeechSynthesizer = { let v = AVSpeechSynthesizer(); v.delegate = self; return v }()

    func start() {
        guard !on else { return }
        on = true; paused = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        go()
    }
    func stop() {
        guard on else { return }
        on = false; paused = false; turn += 1
        voice.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        ended()
    }
    func pause() { guard on else { return }; paused.toggle(); if paused { voice.pauseSpeaking(at: .immediate) } else if !voice.continueSpeaking() { again() } }

    private func go() {
        guard on else { return }
        guard let t = next() else { return stop() }
        line = t; say()
    }
    private func again() { turn += 1; voice.stopSpeaking(at: .immediate); paused = false; say() }
    private func say() {
        turn += 1
        let u = AVSpeechUtterance(string: line)
        u.voice = AVSpeechSynthesisVoice(language: Twin.tongue(line) == .en ? "en-US" : "zh-CN")
        u.rate = pace.rate; u.postUtteranceDelay = 0.12
        spoken[ObjectIdentifier(u)] = turn
        voice.speak(u)
    }
    @ObservationIgnored private var spoken: [ObjectIdentifier: Int] = [:]

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        DispatchQueue.main.async { let n = self.spoken.removeValue(forKey: id); if self.on, n == self.turn { self.go() } }
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        DispatchQueue.main.async { self.spoken[id] = nil }
    }
}

/// 正在念的时候，底下一条：停一停、快慢、不念了
struct AloudBar: View {
    let desk: Desk
    var body: some View {
        let a = desk.aloud
        HStack(spacing: 0) {
            Button { a.pause() } label: { Text(a.paused ? "接着念" : "停一停").font(Kit.font(18)).padding(.horizontal, 18).frame(height: 50).contentShape(.rect) }.buttonStyle(Press()).accessibilityIdentifier("停一停")
            Rectangle().fill(Kit.ink.opacity(0.14)).frame(width: 0.5).padding(.vertical, 12)
            ForEach(Aloud.Pace.allCases) { p in
                Button { a.pace = p } label: { Text(p.rawValue).font(Kit.font(18)).foregroundStyle(a.pace == p ? Kit.red : Kit.ink).frame(width: 42, height: 50).contentShape(.rect) }
                    .buttonStyle(Press()).accessibilityIdentifier("语速-\(p.rawValue)").accessibilityAddTraits(a.pace == p ? .isSelected : [])
            }
            Rectangle().fill(Kit.ink.opacity(0.14)).frame(width: 0.5).padding(.vertical, 12)
            Button { a.stop() } label: { Text("不念了").font(Kit.font(18)).foregroundStyle(Kit.red).padding(.horizontal, 18).frame(height: 50).contentShape(.rect) }.buttonStyle(Press()).accessibilityIdentifier("不念了")
        }
        .fixedSize().sheet()
    }
}

/// 收拢：只看你写过的地方，其余折成一道道折痕。点哪一处就翻到书里那一处
struct GatherList: View {
    let desk: Desk
    let book: BookCard
    @State private var all: (chapters: [Gather.Chapter], tail: Int)?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let all {
                    if all.chapters.isEmpty { Text("这本书里还没有写过字").font(Kit.font(16)).foregroundStyle(Kit.ink.opacity(0.6)).frame(maxWidth: .infinity).padding(.vertical, 60) }
                    ForEach(Array(all.chapters.enumerated()), id: \.element.id) { i, c in
                        // 上一章剩下的和中间整章整章没写过的，合成一道折
                        if let n = Optional(c.folded + (i > 0 ? all.chapters[i - 1].tail : 0)), n > 0 { crease(n) }
                        Text(book.shown(c.title)).font(Kit.font(15)).foregroundStyle(Kit.ink.opacity(0.6)).padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 2)
                        ForEach(c.pieces) { p in
                            if p.folded > 0 { crease(p.folded) }
                            piece(p)
                        }
                    }
                    if let l = all.chapters.last, l.tail + all.tail > 0 { crease(l.tail + all.tail) }
                }
            }.padding(.vertical, 8)
        }
        .frame(height: 420)
        .task(id: book.id) {
            let b = book; desk.settleLeaf()
            let r = await Task.detached(priority: .userInitiated) { Gather.mine(b) { Shelf.leaf(b.id, $0) } }.value
            all = r
        }
    }

    private func piece(_ p: Gather.Piece) -> some View {
        Button { desk.go(to: p.spot) } label: {
            VStack(alignment: .leading, spacing: 5) {
                if !p.quote.isEmpty { Text(book.shown(p.quote)).font(Kit.font(15)).foregroundStyle(Kit.ink.opacity(0.62)).lineLimit(3) }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if p.kind != .mine { Text(p.kind == .gloss ? "批" : "升").font(Kit.font(12)).foregroundStyle(Kit.red).padding(3).overlay(Rectangle().strokeBorder(Kit.red.opacity(0.7), lineWidth: 0.7)) }
                    Text(p.kind == .ai ? book.shown(p.text) : p.text).font(Kit.font(19)).foregroundStyle(p.kind == .ai ? Kit.ink : Kit.red).multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 9).contentShape(.rect)
        }.buttonStyle(Press()).accessibilityIdentifier("写过的")
    }

    /// 一道折痕：折进去了多少字
    private func crease(_ n: Int) -> some View {
        HStack(spacing: 10) {
            fold
            Text("折起 \(ArrivalPanel.size(n))").font(Kit.font(11)).foregroundStyle(Kit.ink.opacity(0.42)).fixedSize()
            fold
        }.padding(.horizontal, 20).padding(.vertical, 5).accessibilityHidden(true)
    }
    private var fold: some View { VStack(spacing: 0) { Rectangle().fill(.white.opacity(0.8)).frame(height: 0.7); Rectangle().fill(Kit.ink.opacity(0.22)).frame(height: 0.7); LinearGradient(colors: [Kit.ink.opacity(0.09), .clear], startPoint: .top, endPoint: .bottom).frame(height: 5) } }
}

/// 搜全书：边打边搜，点哪一处就翻到那一处
struct FindList: View {
    let desk: Desk
    let book: BookCard
    @State private var hits: [Gather.Hit] = []
    @State private var more = false
    @State private var done = ""
    @FocusState private var typing: Bool

    var body: some View {
        @Bindable var desk = desk
        VStack(spacing: 0) {
            TextField("", text: $desk.sought, prompt: Text("找哪几个字").foregroundStyle(Kit.ink.opacity(0.4))).font(Kit.font(20)).foregroundStyle(Kit.ink).tint(Kit.red).focused($typing).submitLabel(.search).autocorrectionDisabled().textInputAutocapitalization(.never)
                .padding(.horizontal, 20).frame(height: 50).accessibilityIdentifier("搜什么")
            Rectangle().fill(Kit.ink.opacity(0.14)).frame(height: 0.5)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !done.isEmpty { Text(hits.isEmpty ? "整本书里没有「\(done)」" : more ? "先看前 \(hits.count) 处，多打几个字找得更准" : "一共 \(hits.count) 处").font(Kit.font(13)).foregroundStyle(Kit.ink.opacity(0.6)).padding(.horizontal, 20).padding(.top, 10).accessibilityIdentifier("搜到几处") }
                    ForEach(hits) { h in
                        Button { typing = false; desk.go(to: h.spot) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                (Text(book.shown(h.before)) + Text(book.shown(h.word)).foregroundColor(Kit.red).bold() + Text(book.shown(h.after))).font(Kit.font(17)).lineLimit(2).multilineTextAlignment(.leading)
                                Text(book.shown(title(h.spot.page)) + (h.ink == .mine ? "，你写的" : "")).font(Kit.font(12)).foregroundStyle(Kit.ink.opacity(0.5)).lineLimit(1)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 8).contentShape(.rect)
                        }.buttonStyle(Press()).accessibilityIdentifier("搜到的")
                    }
                }.padding(.bottom, 8)
            }.frame(height: typing ? 210 : 370)
        }
        .onAppear { typing = desk.sought.isEmpty }
        .task(id: desk.sought) {
            let q = desk.sought.trimmingCharacters(in: .whitespacesAndNewlines), b = book
            guard !q.isEmpty else { hits = []; done = ""; more = false; return }
            try? await Task.sleep(for: .milliseconds(180)); guard !Task.isCancelled else { return }
            desk.settleLeaf()
            let job = Task.detached(priority: .userInitiated) { Gather.find(q, in: b) { Shelf.leaf(b.id, $0) } }
            let r = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
            guard !Task.isCancelled else { return }
            hits = r.hits; more = r.more; done = q
        }
    }
    private func title(_ n: Int) -> String { var i = min(n, book.pages.count - 1); while i > 0, book.pages[i].more { i -= 1 }; return book.pages[i].title }
}
