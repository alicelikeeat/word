import XCTest
/// 真的用手指去点，外面同时在录像
final class Play: XCTestCase {
    func shot(_ n: String) { print("@@T \(n) \(Date().timeIntervalSince1970)"); try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: "/tmp/shots/\(n).png")) }
    func run(_ d: String) {
        let app = XCUIApplication(); app.launchArguments = ["-dir", d, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]; app.launch(); sleep(3); shot("\(d)-read")
        let s = app.scrollViews.firstMatch, p = s.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        let q = s.coordinate(withNormalizedOffset: d == "a" ? CGVector(dx: 0.5, dy: 0.36) : CGVector(dx: 0.86, dy: 0.6))
        p.press(forDuration: 0.05, thenDragTo: q, withVelocity: 120, thenHoldForDuration: 0.3); sleep(1); shot("\(d)-scrolled")
        q.press(forDuration: 0.05, thenDragTo: p, withVelocity: 300, thenHoldForDuration: 0.2); sleep(1)
        app.buttons["升级"].firstMatch.press(forDuration: 1.1); sleep(1)
        app.buttons["更多"].firstMatch.tap(); sleep(1); shot("\(d)-menu"); app.buttons["沉浸阅读"].firstMatch.tap(); sleep(2); shot("\(d)-calm"); app.buttons["离开沉浸"].firstMatch.tap(); sleep(2)
        app.buttons["换字换纸"].firstMatch.tap(); sleep(2); shot("\(d)-panel")
        app.switches["材质和背景"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); sleep(1); shot("\(d)-switch"); app.buttons["收起"].firstMatch.tap(); sleep(2)
        if d == "a" { app.descendants(matching: .any)["我写的"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.7)).tap() } else { s.tap() }
        sleep(2); shot("\(d)-write0"); app.typeText("，睡不着的人都看过它"); sleep(1); shot("\(d)-write")
        app.buttons["写好了"].firstMatch.tap(); sleep(1)
    }
    func testA() { run("a") }
    func testB() { run("b") }
    /// 琉璃：三处景，六种样子，先拍静的，再让景慢慢移
    func testR() {
        for scene in 0 ..< 3 {
            let app = XCUIApplication(); app.launchArguments = ["-dir", "r", "-move", "1", "-n", "\(scene * 7)"]; app.launch(); sleep(3)
            let c = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
            for i in 0 ..< 7 { print("@@T r-\(scene)-\(i) \(Date().timeIntervalSince1970)"); sleep(4); if i < 6 { c.tap() } }
            print("@@T r-\(scene)-end \(Date().timeIntervalSince1970)"); app.terminate()
        }
    }
    func testC() {
        for (d, b, n) in [("a", "2", "a-black"), ("b", "1", "b-white"), ("b", "2", "b-black")] {
            let app = XCUIApplication(); app.launchArguments = ["-dir", d, "-base", b, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]; app.launch(); sleep(3); shot(n + "-read")
            app.buttons["换字换纸"].firstMatch.tap(); sleep(2); shot(n + "-panel"); app.terminate()
        }
    }
}
