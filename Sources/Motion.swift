import SwiftUI
import UIKit

/// 动效的开关：一个总的，底下分三样。系统里减弱了动态效果、省着电、手机热了，就先全静着，缓过来自己再动
@Observable
final class Motion {
    static let shared = Motion()
    /// 正文：快快划一次，停下来眼前这一屏重放。材质：题目上的金、墨、绣，和跟着手指、手机走的光。按钮：按钮和面板进出时的过渡
    enum Part: String, CaseIterable, Identifiable { case text = "正文", matter = "材质", ui = "按钮"; var id: String { rawValue }
        fileprivate var key: String { switch self { case .text: "motion-text"; case .matter: "motion-matter"; case .ui: "motion-ui" } } }

    /// 总开关
    var all: Bool { didSet { UserDefaults.standard.set(all, forKey: "motion"); changed() } }
    private var parts: [Part: Bool]
    /// 系统让它先静着的缘故；没有就是空的
    private(set) var quiet: String?
    /// 开关变了，纸上跟着静下来或者动起来
    @ObservationIgnored var changed: () -> Void = { }

    private init() {
        let d = UserDefaults.standard
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-wasstill") { for k in ["motion"] + Part.allCases.map(\.key) { d.removeObject(forKey: k) }; d.set(false, forKey: "lively") }          // 当作旧版里关过「会动」
        #endif
        // 0.20 以前只有一个「会动」：关过的，正文和材质还是关着
        let old = d.object(forKey: "lively") as? Bool ?? true
        all = d.object(forKey: "motion") as? Bool ?? true
        parts = Dictionary(uniqueKeysWithValues: Part.allCases.map { ($0, d.object(forKey: $0.key) as? Bool ?? ($0 == .ui ? true : old)) })
        quiet = Self.why
        for n in [UIAccessibility.reduceMotionStatusDidChangeNotification, .NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        }
    }
    private func look() { let w = Self.why; if w != quiet { quiet = w; changed() } }
    private static var why: String? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-quiet") { return "系统里开着「减弱动态效果」，先都静着" }
        #endif
        if UIAccessibility.isReduceMotionEnabled { return "系统里开着「减弱动态效果」，先都静着" }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return "手机在省电，先都静着" }
        if ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue { return "手机有点热，先都静着，凉了再动" }
        return nil
    }

    subscript(_ p: Part) -> Bool {
        get { parts[p] ?? true }
        set { parts[p] = newValue; UserDefaults.standard.set(newValue, forKey: p.key); changed() }
    }
    /// 总的开着，系统也没拦着
    var going: Bool { all && quiet == nil }
    /// 这一样现在真的会动吗
    func on(_ p: Part) -> Bool { going && self[p] && (p == .ui || !PaperView.plain) }
    /// 界面上的过渡；关了就一步到位
    static func ui(_ a: Animation) -> Animation? { shared.on(.ui) ? a : nil }
    static func fade(_ s: TimeInterval) -> TimeInterval { shared.on(.ui) ? s : 0 }
}

/// 设在「字」那一屏里的一行：总开关，和底下三样
struct MotionRow: View {
    private var m: Motion { .shared }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                tick("动效", m.all, "动效") { m.all.toggle() }.padding(.leading, 6)
                Rectangle().fill(Kit.ink.opacity(0.16)).frame(width: 0.5, height: 22).padding(.horizontal, 4)
                ForEach(Motion.Part.allCases) { p in tick(p.rawValue, m[p], "动效-" + p.rawValue) { m[p].toggle() } }.opacity(m.all ? 1 : 0.35).disabled(!m.all)
                Spacer(minLength: 0)
            }
            if m.all, let q = m.quiet { Text(q).font(Kit.font(13)).foregroundStyle(Kit.red).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16).padding(.bottom, 4).accessibilityIdentifier("动效说明") }
        }
    }
    private func tick(_ t: String, _ on: Bool, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(on ? (id == t ? Kit.line : Kit.red) : .clear).frame(width: 13, height: 13).overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(on ? Kit.line : Kit.ink.opacity(0.5), lineWidth: 1))
                Text(t).font(Kit.font(18)).lineLimit(1).fixedSize()
            }.frame(height: 44).padding(.horizontal, 10).contentShape(.rect)
        }.buttonStyle(Press()).accessibilityLabel(id == t ? "动效总开关" : "动效：" + t).accessibilityValue(on ? "开" : "关").accessibilityIdentifier(id)
    }
}
