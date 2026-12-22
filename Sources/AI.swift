import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// AI 升级的几种方式。自己写的字：改写；书上的字：原文不动，在下面长出一段。
enum Upgrade: String, CaseIterable, Identifiable {
    case smooth, tight, open          // 自己写的
    case plain, explain               // 书上的
    var id: String { rawValue }

    static let own: [Upgrade] = [.smooth, .tight, .open]
    static let book: [Upgrade] = [.plain, .explain]

    var name: String {
        switch self {
        case .smooth: "理顺"; case .tight: "精炼"; case .open: "放开写"
        case .plain: "白话"; case .explain: "解释"
        }
    }
    var symbol: String {
        switch self {
        case .smooth: "water.waves"; case .tight: "drop"; case .open: "wind"
        case .plain: "text.bubble"; case .explain: "lightbulb"
        }
    }
    var order: String {
        switch self {
        case .smooth: "把下面这段文字改顺：修正语病、错字和别扭的地方，保留作者的意思、语气和用词习惯，能不改的字就不改。"
        case .tight: "把下面这段文字改得更精炼有力：删掉重复和空话，保留全部意思、作者的语气和最好的句子。"
        case .open: "把下面这段文字升级：写得更具体、更有画面和节奏，可以适当展开，但不要编造事实，不要堆砌辞藻，保持作者的语气。"
        case .plain: "把下面这段文字翻成通顺好懂的现代白话，忠实原文，不加评论。"
        case .explain: "用一两句话讲清下面这段文字在说什么、妙在哪里，像懂书的朋友随口讲给人听。"
        }
    }
}

struct Trouble: Error { let text: String }

enum AI {
    /// 现在能不能用；不能用时说清楚为什么
    static var trouble: String? {
        #if DEBUG
        if fake { return nil }
        #endif
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.deviceNotEligible): return "这台手机不支持 Apple 的本机 AI，需要 iPhone 15 Pro 或更新的机型"
        case .unavailable(.appleIntelligenceNotEnabled): return "先在系统设置里打开 Apple 智能，才能升级文字"
        case .unavailable(.modelNotReady): return "手机还在下载 AI 模型，过一会儿再试"
        case .unavailable: return "本机 AI 现在用不了"
        }
        #else
        return "这个系统没有本机 AI"
        #endif
    }

    static func run(_ u: Upgrade, text: String, context: String) async throws -> String {
        #if DEBUG
        if fake {
            try await Task.sleep(for: .seconds(0.8))
            return Self.pretend(u, text)
        }
        #endif
        if let trouble { throw Trouble(text: trouble) }
        #if canImport(FoundationModels)
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: "你是一位克制的中文编辑。只输出改好的文字本身，不要标题、引号、说明或前后缀。用原文的语言回答。")
        let around = context.isEmpty ? "" : "\n\n前文（只供参考，不要改也不要输出）：\n\(context.suffix(300))"
        do {
            let r = try await session.respond(to: "\(u.order)\(around)\n\n要处理的文字：\n\(text)",
                                              options: GenerationOptions(temperature: u == .open ? 0.8 : 0.3))
            let t = clean(r.content, original: text)
            if t.isEmpty { throw Trouble(text: "AI 没有写出内容，再试一次") }
            return t
        } catch let e as LanguageModelSession.GenerationError {
            switch e {
            case .exceededContextWindowSize: throw Trouble(text: "这段太长了，圈一小段再试")
            case .guardrailViolation, .refusal: throw Trouble(text: "本机 AI 不肯处理这段文字")
            case .unsupportedLanguageOrLocale: throw Trouble(text: "本机 AI 还不支持这种语言")
            case .rateLimited: throw Trouble(text: "手机正忙，歇一下再试")
            default: throw Trouble(text: "AI 出了点问题，再试一次")
            }
        }
        #else
        throw Trouble(text: "这个系统没有本机 AI")
        #endif
    }

    static func warmUp() {
        #if canImport(FoundationModels)
        if trouble == nil { LanguageModelSession().prewarm() }
        #endif
    }

    /// 去掉模型爱加的引号和开场白
    static func clean(_ s: String, original: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        for p in ["改写后：", "改写：", "修改后：", "润色后：", "白话：", "解释：", "输出："] where t.hasPrefix(p) {
            t = String(t.dropFirst(p.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for (a, b) in [("“", "”"), ("「", "」"), ("\"", "\"")] where t.hasPrefix(a) && t.hasSuffix(b) && !original.hasPrefix(a) && t.count > 2 {
            t = String(t.dropFirst().dropLast())
        }
        return t
    }

    #if DEBUG
    static let fake = ProcessInfo.processInfo.arguments.contains("-fakeAI")
    private static func pretend(_ u: Upgrade, _ t: String) -> String {
        switch u {
        case .plain: "（测试）天冷得很，湖上什么声音都没有。"
        case .explain: "（测试）他专挑没人的时候去，其实是在等一个懂他的人。"
        case .smooth: t.replacingOccurrences(of: "非常", with: "很")
        case .tight: t.replacingOccurrences(of: "非常", with: "")
        case .open: t + "雪落在水上，一点声音也没有。"
        }
    }
    #endif
}
