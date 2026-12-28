import SwiftUI
import XCTest
@testable import Word

/// 字会变的一个按钮，和收走它的开关
@MainActor private final class Knob: ObservableObject { @Published var word = "看回繁体"; @Published var open = true; var hit: [String] = [] }
private struct KnobView: View {
    @ObservedObject var m: Knob
    var body: some View { ZStack { if m.open { Text(m.word).frame(width: 220, height: 60).modifier(Reachable(id: m.word) { [word = m.word] in m.hit.append(word) }) } }.frame(maxWidth: .infinity, maxHeight: .infinity) }
}

final class ReachTests: XCTestCase {
    /// 按钮上的字变了再收走，原来那块地方不能留下任何动作（0.16 里它盖住「沉」，沉浸退不出去）
    @MainActor func testNothingStaysBehind() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene), w = UIWindow(windowScene: scene), m = Knob()
        w.rootViewController = UIHostingController(rootView: KnobView(m: m)); w.windowLevel = .alert; w.isHidden = false
        defer { w.isHidden = true }
        let p = CGPoint(x: w.bounds.midX, y: w.bounds.midY)
        func wait(_ ok: () -> Bool) async { for _ in 0..<100 where !ok() { try? await Task.sleep(for: .milliseconds(50)) } }
        for word in ["繁体看成简体", "真的取下", "退回原样"] {
            m.open = true; await wait { Reach.under(p) != nil }
            XCTAssertNotNil(Reach.under(p))
            m.word = word; await wait { Reach.under(p)?.id == word }
            XCTAssertEqual(Reach.under(p)?.id, word, "字变了，登记的还是旧的"); m.hit = []; Reach.under(p)?.act(); XCTAssertEqual(m.hit, [word])
            m.open = false; await wait { Reach.under(p) == nil }
            XCTAssertNil(Reach.under(p), "收走了还留着一块")
        }
    }
}
