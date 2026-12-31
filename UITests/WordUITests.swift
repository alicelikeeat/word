import UIKit
import XCTest

/// 真的用手指走一遍：读、写、再读、换卷、升级、换字换纸，并确认静下来就不再绘制。
/// 测手势和键盘的几项只画字不画纸（-plain），纸长什么样由 testLook 单独看
final class WordUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-fresh", "-fakeAI", "-plain"]
        app.launch()
        XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60))
        sleep(2)
    }

    override func tearDown() { if app.staticTexts["probe"].exists { print("最慢一张毫秒", probe.last ?? "") } }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }
    /// 帧数、写还是读、字体、材质、改了几处、第几卷、展开多远、远近
    private var probe: [String] { app.staticTexts["probe"].label.components(separatedBy: "|") }
    /// 模拟器忙的时候慢半拍：最多等十五秒，还不对就照旧算没过
    private func until(_ i: Int, _ ok: (String) -> Bool) { for _ in 0..<15 { if ok(probe[i]) { return }; sleep(1) } }
    /// 眼前这一屏书上的字。整棵树只读一回：一个个去问，字多的时候一趟要十几分钟
    private func onScreen() -> [String] {
        var l: [String] = []; let all = app.frame
        func walk(_ e: XCUIElementSnapshot) { if e.identifier == "print", e.frame.intersects(all) { l.append(e.label) }; e.children.forEach(walk) }
        for _ in 0..<3 where l.isEmpty { if let e = try? app.snapshot() { walk(e) } else { sleep(5) } }
        return l
    }
    /// 眼前最上面那一行。to：只在屏幕上面这几成里找
    private func topLine(_ n: Int = 12, from: CGFloat = 90, to: CGFloat = 2) -> String {
        var l: [(CGFloat, String)] = []; let high = app.frame.height * to
        func walk(_ e: XCUIElementSnapshot) { if e.identifier == "print", e.frame.maxY > from, e.frame.minY < high { l.append((e.frame.minY, e.label)) }; e.children.forEach(walk) }
        for _ in 0..<3 where l.isEmpty { if let e = try? app.snapshot() { walk(e) } else { sleep(5) } }
        return String((l.min { $0.0 < $1.0 }?.1 ?? "").prefix(n))
    }
    /// 屏幕上头两行：不停整行的样子，重排以后字对到行上，最多差不到一行
    private func topTwo(from: CGFloat) -> [String] {
        var l: [(CGFloat, String)] = []
        func walk(_ e: XCUIElementSnapshot) { if e.identifier == "print", e.frame.maxY > from, e.frame.minY < app.frame.height { l.append((e.frame.minY, e.label)) }; e.children.forEach(walk) }
        for _ in 0..<3 where l.isEmpty { if let e = try? app.snapshot() { walk(e) } else { sleep(5) } }
        return l.sorted { $0.0 < $1.0 }.prefix(2).map { String($0.1.prefix(10)) }
    }
    /// 剪贴板里现在是什么。测试自己去读，系统会弹窗问许不许，没人答就一直停着；让 App 当成一本书读进来，看它的题目（头十二个字），再说算了
    private func copied() -> String {
        app.buttons["看全部"].tap(); sleep(4); app.buttons["放一本书"].firstMatch.tap(); sleep(2); app.buttons["剪贴板里的文字或网址"].firstMatch.tap()
        guard app.buttons["算了"].waitForExistence(timeout: 30) else { shot("97-剪贴板没读进来"); return "" }
        var l: [String] = []
        func walk(_ e: XCUIElementSnapshot) { if e.elementType == .staticText { l.append(e.label) }; e.children.forEach(walk) }
        if let e = try? app.snapshot() { walk(e) }
        let i = l.firstIndex { $0.contains("章") && $0.contains("剪贴板") } ?? 0, t = i > 0 ? l[i - 1] : ""
        app.buttons["算了"].tap(); sleep(2); app.buttons["回到刚才"].tap(); sleep(4); return t
    }
    /// 重开以后等它回来：记下用了几秒；三分钟还不来，把眼前有什么写出来
    private func back(_ n: String, file: StaticString = #filePath, line: UInt = #line) {
        let t = Date(), ok = app.buttons[n].waitForExistence(timeout: 180); print("量 重开", n, Int(Date().timeIntervalSince(t)), "秒", ok)
        guard !ok else { return }
        shot("97-重开没回来-" + n); print("量 重开没回来", app.state.rawValue, app.debugDescription.prefix(1800).replacingOccurrences(of: "\n", with: " ")); XCTFail("重开以后没看见「\(n)」", file: file, line: line)
    }
    private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
    private func book(_ s: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND identifier != '批的哪一句'", s)).firstMatch }
    /// 题目在系统眼里是「标题」，不算普通文字
    private func title(_ s: String = "") -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: s.isEmpty ? "identifier == 'title'" : "identifier == 'title' AND label CONTAINS %@", s)).firstMatch }
    private func tap(_ x: CGFloat, _ y: CGFloat) { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap() }
    /// 点两下：在那里落笔
    private func pen(_ x: CGFloat, _ y: CGFloat) { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).doubleTap() }
    /// 长按：批那一句
    private func hold(_ x: CGFloat, _ y: CGFloat, _ t: TimeInterval = 0.9) { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).press(forDuration: t) }
    /// 系统弹出来的菜单里的一项。一排放不下的在后面几页
    private func item(_ n: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND (elementType == %d OR elementType == %d) AND identifier != %@", n, Int(XCUIElement.ElementType.menuItem.rawValue), Int(XCUIElement.ElementType.button.rawValue), n)).firstMatch }
    @discardableResult private func choose(_ n: String) -> Bool {
        for _ in 0..<6 {
            let i = item(n); if i.waitForExistence(timeout: 3), i.isHittable { i.tap(); sleep(1); return true }
            let more = app.descendants(matching: .any).matching(NSPredicate(format: "label IN {'Forward', 'Show more items', '显示更多项目', '前进', '向前'}")).firstMatch; guard more.exists else { break }; more.tap(); sleep(1)
        }
        print("菜单里没有", n, app.menuItems.allElementsBoundByIndex.map(\.label)); shot("98-菜单里没有-" + n); return false
    }
    private func swipe(_ a: XCUICoordinate, _ b: XCUICoordinate) { a.press(forDuration: 0.02, thenDragTo: b) }
    /// 等键盘真的起来了再打字，等字真的到了纸上再往下走
    private func write(_ s: String, rest: UInt32 = 2) {
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 20)
        for _ in 0..<10 where !app.keyboards.firstMatch.isHittable { sleep(1) }
        sleep(1)
        let e = book(String(s.prefix { !$0.isNewline }.prefix(8)))
        if !app.keyboards.firstMatch.exists { shot("98-没有键盘-" + s.prefix(4)); print("没有键盘", probe) }
        for n in 1...3 {
            app.typeText(s)
            if e.waitForExistence(timeout: 15) || app.textFields.firstMatch.exists { break }
            print("没打进去，第 \(n) 次", probe)          // 模拟器忙的时候会丢键
        }
        sleep(rest)
    }
    /// 换到第几卷
    private func go(_ n: Int) {
        for _ in 0..<8 {
            let now = Int(probe[5].filter { $0.isNumber || $0 == "-" }) ?? 0
            if now == n { return }
            if now < n { swipe(at(0.5, 0.7), at(0.5, 0.35)) } else { swipe(at(0.5, 0.35), at(0.5, 0.7)) }
            sleep(2)
        }
        XCTAssertEqual(probe[5], "\(n)")
    }
    /// 刚写的字没有一个被键盘挡住
    private func seenAboveKeyboard(_ s: String) {
        let e = book(s), k = app.keyboards.firstMatch
        if !e.exists || !k.exists { shot("99-没看见-" + s.prefix(4)); print("没看见", s, e.exists, k.exists, probe) }
        XCTAssertTrue(e.exists, "字没到纸上"); XCTAssertTrue(k.exists, "键盘没起来")
        XCTAssertLessThanOrEqual(e.frame.maxY, k.frame.minY + 2)
        XCTAssertGreaterThan(e.frame.midX, 0); XCTAssertLessThan(e.frame.midX, app.frame.width)
    }

    /// 四种样子连纸一起画，读和写各拍一张。这里只看长相，字进没进去由别的几项管
    func testLook() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI"]; app.launch()
        XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(3)
        for (i, n, first, words) in [(0, "scroll", "元丰六年", "月色入户"), (1, "sutra", "以无所得", "今天只想安静地坐一会儿"), (2, "page", "崇祯五年", "痴人都在下雪天出门。"), (3, "bound", "王子猷", "乘兴而行，何必见戴")] {
            go(i); XCTAssertEqual(probe[8], n)
            shot("50-\(n)-读")
            if i == 1 { swipe(at(0.1, 0.4), at(0.9, 0.4)); sleep(1); swipe(at(0.1, 0.4), at(0.9, 0.4)); sleep(2); pen(24, 300) }
            else { let f = book(first).frame; if i == 2 { pen(f.midX, f.minY + 30) } else { pen(f.maxX - 18, f.minY + 50) } }
            if app.keyboards.firstMatch.waitForExistence(timeout: 20) { sleep(2); app.typeText(words); sleep(4) }
            shot("51-\(n)-写")
            swipe(at(0.5, 0.3), i == 2 ? at(0.5, 0.24) : at(0.4, 0.3)); sleep(2)
        }
        app.buttons["看全部"].tap(); sleep(3)
        shot("52-放在一起")
        // 草书：点进去那一句变成好认的字
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-world", "liujian", "paper-new", "page"]; app.launch()
        XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(3)
        let f = book("元丰六年").frame
        pen(f.midX, f.minY + 30)
        if app.keyboards.firstMatch.waitForExistence(timeout: 20) { sleep(2); app.typeText("雪停了。天地都很安静"); sleep(4) }
        shot("53-草书-写")
        swipe(at(0.6, 0.3), at(0.4, 0.3)); sleep(3)
        shot("54-草书-读")
        app.buttons["宇宙"].tap(); sleep(2)
        shot("55-挑字体")
        // 一本书在四种样子里：长回目放得下，正文读得清
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "红楼梦-头两回.txt"]; app.launch()
        XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); app.buttons["排好放进去"].tap(); sleep(4)
        shot("60-书-page")
        for n in ["scroll", "sutra", "bound"] {
            app.buttons["宇宙"].tap(); sleep(1); app.buttons["样子-\(n)"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(3)
            shot("60-书-\(n)")
        }
        app.buttons["目录"].tap(); sleep(2); shot("61-目录")
    }
    private static let books = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/Books").path + "/"

    func test1ReadWriteRead() {
        shot("01-打开")
        let p = book("元丰六年")
        XCTAssertTrue(p.exists)
        let right = p.frame.maxX
        // 点书里第一句：在原地落笔，右边的字不动
        pen(right - 18, p.frame.minY + 40)
        sleep(2)
        until(1) { $0 == "w" }; XCTAssertEqual(probe[1], "w")
        write("I could not sleep either.")
        shot("02-在书里写")
        seenAboveKeyboard("I could not")
        XCTAssertEqual(book("元丰六年").frame.maxX, right, accuracy: 2)
        // 一划就是读
        swipe(at(0.3, 0.4), at(0.75, 0.42))
        sleep(2)
        until(1) { $0 == "r" }; XCTAssertEqual(probe[1], "r")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        until(6) { Int($0) ?? 0 > 60 }; XCTAssertGreaterThan(Int(probe[6].filter { $0.isNumber || $0 == "-" }) ?? 0, 60, "划了没动 \(probe)")
        shot("03-一划继续读")
        // 静下来以后不再绘制
        let a = probe[0]; sleep(3)
        XCTAssertEqual(probe[0], a)
        // 上下滑换一卷，再换回来，还停在原来的地方
        let off = probe[6]
        go(1); XCTAssertEqual(probe[3], "indigo-gold")
        shot("04-往上滑到下一卷")
        func same() { XCTAssertLessThanOrEqual(abs((Int(probe[6].filter { $0.isNumber || $0 == "-" }) ?? -9) - (Int(off) ?? 9)), 1, "\(probe[6]) \(off)") }      // 停在半个点上时，四舍五入会左右差一
        go(0); same()
        // 看全部
        app.buttons["看全部"].tap(); sleep(2)
        XCTAssertEqual(probe[7], "far")
        shot("05-看全部")
        app.buttons["回到刚才"].tap(); sleep(2)
        XCTAssertEqual(probe[7], "near"); same()
    }

    func test2UpgradeBookAndMine() {
        go(2)
        app.buttons["升级"].tap(); sleep(2)
        shot("06-圈住一段")
        app.buttons["白话"].tap(); sleep(3)
        shot("07-白话长在旁边")
        XCTAssertTrue(book("（测试）天冷").exists)
        app.buttons["留下"].tap(); sleep(2)
        XCTAssertTrue(book("（测试）天冷").exists)
        XCTAssertTrue(book("崇祯五年").exists)
        // 自己的字：改写，单独退回，再整体退回
        let end = book("（测试）天冷").frame
        pen(end.maxX - 4, end.maxY - 8)
        sleep(2)
        write("非常冷，非常静。")
        app.buttons["升级"].tap(); sleep(2)
        app.buttons["理顺"].tap(); sleep(3)
        shot("08-改了几处")
        XCTAssertEqual(probe[4], "2")
        app.buttons["回到原文"].tap(); sleep(2)
        XCTAssertTrue(book("非常冷，非常静。").exists)
    }

    func test3WriteOnThePainting() {
        // 往右拨，把画展开，点空水面就写
        swipe(at(0.15, 0.6), at(0.95, 0.6)); sleep(3)
        shot("09-展开到画")
        pen(24, 300); sleep(2)
        until(1) { $0 == "w" }; XCTAssertEqual(probe[1], "w")
        write("今晚也有月亮，\n楼下的树影\n落在车顶上，\n没有人抬头")
        shot("10-写在画里")
        seenAboveKeyboard("今晚也有月亮")
        sleep(5)
        swipe(at(0.8, 0.45), at(0.7, 0.45)); sleep(2)
        shot("11-写完收了键盘")
        // 新的一卷
        app.buttons["看全部"].tap(); sleep(2)
        app.buttons["新的一卷"].tap(); sleep(2)
        until(1) { $0 == "w" }; XCTAssertEqual(probe[1], "w")
        write("雨后")
        seenAboveKeyboard("雨后")
        shot("12-新的一卷")
        swipe(at(0.8, 0.45), at(0.7, 0.45)); sleep(2)
        app.buttons["看全部"].tap(); sleep(2)
        shot("13-新的一卷在最下面")
        // 没写字就走开，它自己收走
        app.buttons["新的一卷"].tap(); sleep(2)
        let n = probe[5]
        swipe(at(0.8, 0.4), at(0.6, 0.4)); sleep(2)
        until(1) { $0 == "r" }; XCTAssertEqual(probe[1], "r"); XCTAssertNotEqual(probe[5], n)
    }

    /// 新的底和字的材质：每种搭配开出来看一眼；在面板里分开挑，换底时字跟着配，自己挑过的不动
    func testMats() {
        for (i, w) in [["mashan", "bronze", "page"], ["qiu", "stele", "bound"], ["mashan", "lacquer-shell", "page", "diamond"], ["qiu", "crackle", "page"], ["xia", "peacock", "scroll"], ["mashan", "paper-old", "scroll", "gold"], ["mashan", "lacquer-shell", "page", "solitaire"]].enumerated() {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-world"] + w; app.launch()
            XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); if w.last == "diamond" { shot("70-钻石还没切好") }; sleep(8)
            shot("70-\(i)-\(w[1])-\(w.last!)")
        }
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-bright", "-world", "mashan", "lacquer-shell", "page", "diamond"]; app.launch()      // 更亮的那一路也走一遍
        XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(8)
        shot("70-更亮的钻石")
        app.buttons["宇宙"].tap(); sleep(3)
        shot("71-面板")
        find(app.buttons["字材-baguette"], "字材-"); app.buttons["字材-baguette"].tap(); sleep(1)
        XCTAssertTrue(app.staticTexts["字的材质说明"].label.contains("长方钻"))
        find(app.buttons["材质-old-jade"], "材质-"); app.buttons["材质-old-jade"].tap(); sleep(6)
        XCTAssertEqual(probe[3], "old-jade"); XCTAssertTrue(app.staticTexts["字的材质说明"].label.contains("长方钻"))      // 自己挑过的不动
        shot("72-古玉镶钻")
        find(app.buttons["字材-engraved-gold"], "字材-"); app.buttons["字材-engraved-gold"].tap(); sleep(2)
        find(app.buttons["材质-kesi"], "材质-"); app.buttons["材质-kesi"].tap(); sleep(6)
        XCTAssertTrue(app.staticTexts["字的材质说明"].label.contains("丝线"))
        app.buttons["好了"].tap(); sleep(6)
        shot("73-缂丝平绣")
        app.buttons["看全部"].tap(); sleep(4)
        shot("74-看全部")
        let a = probe[0]; sleep(3); XCTAssertEqual(probe[0], a)      // 静下来就不画了
    }

    /// 英文：跟着中文字体配，也能单挑；中文不动
    /// 中英对照：对照书拆开、收起来、竖着点了看；配另一个版本；手机翻译（测试机上拿一句固定的话顶替）
    func testTwin() {
        func twin(_ s: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND identifier == 'twin'", s)).firstMatch }
        func open(_ f: String, _ more: [String] = []) {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + f] + more; app.launch()
            XCTAssertTrue(app.buttons["算了"].waitForExistence(timeout: 90)); sleep(1)
        }
        func put() { let b = app.buttons["排好放进去"].exists ? app.buttons["排好放进去"] : app.buttons["放进去"]; b.tap(); sleep(4) }
        func menu(_ t: String) { app.buttons["目录"].tap(); XCTAssertTrue(app.buttons[t].waitForExistence(timeout: 10), t); sleep(1); app.buttons[t].tap(); sleep(2) }

        open("v-对照.txt"); XCTAssertTrue(app.buttons["拆成对照"].exists); shot("90-对照书到了"); put()
        XCTAssertTrue(twin("Zhang Huaimin").exists); XCTAssertFalse(book("寻张怀民").label.contains("Zhang")); shot("91-逐段对照")
        // 点译文就是在这一段后面写
        let f = twin("Zhang Huaimin").frame
        pen(f.midX, f.midY); until(1) { $0 == "w" }; XCTAssertEqual(probe[1], "w"); write("我也去过"); seenAboveKeyboard("我也去过"); shot("92-在译文旁边写")
        swipe(at(0.5, 0.3), at(0.5, 0.27)); sleep(2)
        menu("收起译文"); XCTAssertFalse(twin("Zhang Huaimin").exists); XCTAssertTrue(book("寻张怀民").exists); shot("93-收起译文")
        menu("对照"); XCTAssertTrue(twin("Zhang Huaimin").waitForExistence(timeout: 5))
        // 竖着读：译文写在纸条上翻出来，看着还能批一句
        app.buttons["宇宙"].tap(); sleep(1); app.buttons["样子-scroll"].tap(); sleep(3); app.buttons["好了"].tap(); sleep(2)
        XCTAssertFalse(twin("Zhang Huaimin").exists)
        app.buttons["沉浸阅读"].tap(); sleep(5)
        let g = book("解衣欲睡").frame; tap(g.maxX - 14, g.minY + 60); sleep(1); XCTAssertTrue(choose("译文"))
        XCTAssertTrue(app.staticTexts["译文纸条"].waitForExistence(timeout: 5)); sleep(1); shot("94-竖排点了看译文")
        app.buttons["批一句"].tap(); sleep(2)
        XCTAssertTrue(app.textViews["批注"].exists || app.textFields["批注"].exists); shot("95-看着译文批一句")

        open("w-中文.txt", ["-twin", Self.books + "w-英文.txt"]); XCTAssertFalse(app.buttons["拆成对照"].exists); put()
        app.buttons["目录"].tap(); sleep(2); app.buttons["对照"].tap(); sleep(2); shot("96-译文从哪里来"); app.buttons["配另一个版本"].tap()
        XCTAssertTrue(twin("Zhang Huaimin").waitForExistence(timeout: 20)); sleep(1); shot("97-配好了")

        open("w-中文.txt", ["-parrot"]); put()
        app.buttons["目录"].tap(); sleep(2); app.buttons["对照"].tap(); sleep(2); app.buttons["让手机翻译"].tap()
        XCTAssertTrue(twin("quick brown fox").waitForExistence(timeout: 20))
        menu("章-1"); XCTAssertTrue(twin("quick brown fox").waitForExistence(timeout: 20)); shot("98-翻到下一页接着翻")
    }

    /// 多宝颜楷：大字、正文小字、竖排各看一张，里头带一个生僻字；再从「字」里自己挑一次
    func testYan() {
        for (n, w) in [("page", "paper-new"), ("bound", "stele")] {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-world", "duobao", w, n]; app.launch()
            XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(8)
            XCTAssertEqual(probe[2], "duobao"); shot("75-颜体-\(n)-\(w)")
        }
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "龍靈飛鏡.txt"]; app.launch()
        XCTAssertTrue(app.buttons["算了"].waitForExistence(timeout: 90)); sleep(1)
        (app.buttons["排好放进去"].exists ? app.buttons["排好放进去"] : app.buttons["放进去"]).tap(); sleep(4)
        func pick() { app.buttons["字路-楷书"].tap(); sleep(1); find(app.buttons["字体-duobao"], "字体-"); app.buttons["字体-duobao"].tap(); sleep(2) }
        app.buttons["宇宙"].tap(); sleep(3); pick(); shot("76-颜体-挑字体"); app.buttons["好了"].tap(); sleep(5)
        XCTAssertEqual(probe[2], "duobao"); XCTAssertTrue(book("山僧喫茶").exists); shot("77-颜体-正文")
        app.buttons["宇宙"].tap(); sleep(2); app.buttons["样子-scroll"].tap(); sleep(3); pick(); app.buttons["好了"].tap(); sleep(5)      // 换样子会先配回那个样子的字
        XCTAssertEqual(probe[8], "scroll"); XCTAssertEqual(probe[2], "duobao"); shot("78-颜体-竖排")
    }

    func testLatin() {
        for (i, w) in [["song", "paper-new", "page"], ["xuan", "indigo-gold", "sutra"], ["xia", "paper-old", "scroll"]].enumerated() {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-world"] + w; app.launch()
            XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(6)
            pen(app.frame.midX, app.frame.height * 0.42); write("夜游 Moonlight 1083"); shot("79-\(i)-\(w[0])-写")
            swipe(at(0.5, 0.3), at(w[2] == "page" ? 0.5 : 0.6, 0.27)); sleep(4)
            shot("80-\(i)-\(w[0])")
        }
        app.buttons["宇宙"].tap(); sleep(3)
        app.buttons["字路-英文"].tap(); sleep(2)
        shot("81-英文")
        find(app.buttons["英文-fraktur"], "英文-"); app.buttons["英文-fraktur"].tap(); sleep(2)
        XCTAssertTrue(app.buttons["英文-fraktur"].isSelected)
        app.buttons["好了"].tap(); sleep(3)
        shot("82-哥特体")
    }

    func test4Universes() {
        app.buttons["宇宙"].tap(); sleep(2)
        shot("14-换字换纸")
        for (m, f) in [("indigo-gold", "xuan"), ("silk", "youran"), ("lacquer-shell", "dongpo"), ("paper-new", "song"), ("paper-old", "liujian")] {
            let b = app.buttons["材质-\(m)"], c = app.buttons["字体-\(f)"], way = ["xuan": "楷书", "song": "印刷", "liujian": "草书"][f] ?? "行书"
            find(b, "材质-"); b.tap()
            app.buttons["字路-\(way)"].tap(); sleep(1)
            find(c, "字体-"); c.tap(); sleep(1)
            shot("14-字体-\(way)")
            app.buttons["好了"].tap(); sleep(2)
            XCTAssertEqual(probe[3], m); XCTAssertEqual(probe[2], f)
            shot("15-\(m)")
            app.buttons["宇宙"].tap(); sleep(2)
        }
        app.buttons["穿越"].tap(); sleep(2)
        XCTAssertNotEqual(probe[3], "paper-old")
        app.buttons["好了"].tap(); sleep(2)
    }

    /// 横着翻，直到那一个露出来；先往左翻，翻到头再往回
    private func find(_ e: XCUIElement, _ row: String) {
        // 一屏一屏地慢慢挪，停稳了再松手：一行有三十来样，甩一下会从要找的那个上面飞过去。尾上的「自己加」不能碰
        // 整行的位置一次问清楚：一个一个问，纸上放着两千页的书时要问上几十分钟
        func all() -> [(id: String, at: CGRect)] {
            guard let s = try? app.snapshot() else { return [] }
            var out: [(id: String, at: CGRect)] = []
            func walk(_ x: XCUIElementSnapshot) { if x.identifier.hasPrefix(row) { out.append((x.identifier, x.frame)) }; x.children.forEach(walk) }
            walk(s); return out
        }
        // 要找的叫什么：还没挪出来的，直接问它名字会算没过，从它的说明里取
        let w = app.frame.width, bits = "\(e)".split(separator: "\""), name = bits.first.map(String.init) ?? ""
        var left = true, last: [String] = []
        for n in 0..<30 where !e.isHittable {
            let every = all(), seen = every.filter { $0.at.midX > 24 && $0.at.midX < w - 24 && $0.at.width > 0 }, own = seen.filter { !$0.id.hasSuffix("-加") }
            guard let a = own.first, let z = own.last else { print("新样子 一个都没有", n, e, app.buttons["好了"].exists, probe); if n < 2 { shot("x-没有-\(n)") }; sleep(1); continue }
            if n == 29 { print("新样子 还没找到", e, own.map(\.id)); shot("x-找-\(n)") }
            // 看不见的也问得到在哪边，就朝那边挪；问不到的，挪到头再往回找
            let now = own.map(\.id)
            if let t = every.first(where: { $0.id == name }), t.at.width > 0, t.at.midX != 0 { left = t.at.midX > w / 2 } else if own.count < seen.count { left = false } else if now == last { left.toggle() }
            last = now
            let y = a.at.midY, l = min(max(60, a.at.midX), w / 2), r = max(min(w - 60, z.at.midX), l + 150)          // 手指落在面板里面，落到外面面板就收了
            let c = { (x: CGFloat) in self.app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
            c(left ? r : l).press(forDuration: 0.05, thenDragTo: c(left ? l : r), withVelocity: .default, thenHoldForDuration: 0.3)
        }
    }

    /// 刚写下的字是湿的，干了就不再绘制
    func test5WetThenDry() {
        for (n, a) in [("泥金", ["-world", "mashan", "indigo-gold"]), ("夜里", ["-world", "mashan", "paper-old", "-dark"])] {
            app.terminate()
            app.launchArguments = ["-fresh", "-fakeAI", "-plain"] + a
            app.launch(); sleep(3)
            let p = book("元丰六年").frame
            pen(p.maxX - 18, p.minY + 40); sleep(2)
            write("月色入户。", rest: 0)
            shot("16-湿-" + n)
            sleep(9)
            shot("17-干-" + n)
            let f = probe[0]; sleep(3)
            XCTAssertEqual(probe[0], f)
        }
        swipe(at(0.4, 0.42), at(0.6, 0.42)); sleep(2)
        app.buttons["看全部"].tap(); sleep(2)
        shot("18-夜里看全部")
    }

    /// 磁青经、白页、线装书：各读一遍、写一遍，再当场换样子
    func test6Forms() {
        go(1)
        XCTAssertEqual(probe[8], "sutra")
        shot("20-磁青经")
        swipe(at(0.1, 0.4), at(0.9, 0.4)); sleep(1); swipe(at(0.1, 0.4), at(0.9, 0.4)); sleep(2)
        pen(24, 300); sleep(2)
        until(1) { $0 == "w" }; XCTAssertEqual(probe[1], "w")
        write("今天只想安静地坐一会儿")
        seenAboveKeyboard("今天只想")
        shot("21-写在银栏里")
        swipe(at(0.8, 0.3), at(0.7, 0.3)); sleep(2)
        // 白页：上下滑着读，点一下就写，翻到底再拉才换篇
        go(2)
        XCTAssertEqual(probe[8], "page")
        shot("22-白页")
        swipe(at(0.5, 0.7), at(0.5, 0.45)); sleep(2)
        XCTAssertEqual(probe[5], "2"); XCTAssertGreaterThan(Int(probe[9].filter { $0.isNumber || $0 == "-" }) ?? 0, 80)
        shot("23-白页往下读")
        let p = book("到亭上").frame
        pen(p.midX, p.maxY - 8); sleep(2)
        until(1) { $0 == "w" }; XCTAssertEqual(probe[1], "w")
        write("痴人都在下雪天出门。")
        seenAboveKeyboard("痴人都在")
        shot("24-写在白页里")
        swipe(at(0.5, 0.3), at(0.5, 0.24)); sleep(2)
        until(1) { $0 == "r" }; XCTAssertEqual(probe[1], "r")
        go(3); XCTAssertEqual(probe[8], "bound")
        shot("25-线装书")
        let b = book("王子猷").frame
        pen(b.maxX - 18, b.minY + 60); sleep(2)
        until(1) { $0 == "w" }; XCTAssertEqual(probe[1], "w")
        write("乘兴而行，何必见戴")
        seenAboveKeyboard("乘兴而行，何")
        shot("26-批在书眉上")
        swipe(at(0.4, 0.4), at(0.5, 0.4)); sleep(2)
        app.buttons["宇宙"].tap(); sleep(2)
        shot("27-挑样子")
        for (f, n) in [("page", "28-换成白页"), ("sutra", "29-换成磁青"), ("scroll", "30-换成手卷"), ("bound", "31-换回线装书")] {
            app.buttons["样子-" + f].tap(); sleep(2)
            XCTAssertEqual(probe[8], f)
            app.buttons["好了"].tap(); sleep(2)
            shot(n)
            app.buttons["宇宙"].tap(); sleep(2)
        }
        app.buttons["好了"].tap(); sleep(1)
        app.buttons["看全部"].tap(); sleep(2)
        shot("32-四种样子放在一起")
        let a = probe[0]; sleep(3)
        XCTAssertEqual(probe[0], a)
    }

    /// 自己加一种材质：圈一块、挑写法、起名、换上
    func test7OwnMaterial() {
        app.terminate()
        app.launchArguments = ["-fresh", "-fakeAI", "-fakePhoto", "-plain"]
        app.launch()
        XCTAssertTrue(app.buttons["宇宙"].waitForExistence(timeout: 60)); sleep(2)
        app.buttons["宇宙"].tap(); sleep(2)
        let add = app.buttons["材质-加"]
        find(add, "材质-"); shot("40-材质库"); add.tap()
        XCTAssertTrue(app.buttons["就这一块"].waitForExistence(timeout: 20)); sleep(2)
        shot("41-圈一块")
        // 退回去看看几条路，再重新来
        app.buttons["退一步"].tap(); sleep(1)
        app.buttons["用我的接口"].tap(); sleep(1)
        shot("45-几条路")
        app.buttons["退一步"].tap(); sleep(2)
        find(add, "材质-"); add.tap()
        XCTAssertTrue(app.buttons["就这一块"].waitForExistence(timeout: 20)); sleep(2)
        app.buttons["就这一块"].tap()
        XCTAssertTrue(app.buttons["存进材质库"].waitForExistence(timeout: 60)); sleep(1)
        app.buttons["写法-press"].tap()
        app.textFields["名字"].tap(); write("Linen")
        shot("42-挑写法")
        app.buttons["存进材质库"].tap()
        XCTAssertTrue(app.buttons["好了"].waitForExistence(timeout: 30)); sleep(4)
        XCTAssertTrue(probe[3].hasPrefix("own-"))
        shot("43-换上了")
        app.buttons["好了"].tap(); sleep(2)
        shot("44-自己的材质")
    }

    /// 放一本书：读进来、排好、看目录、翻章、在书里写、走了再回来字还在
    func test8Book() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "b-gbk.txt"]; app.launch()
        XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1)
        shot("80-书到了")
        app.buttons["原样放进去"].tap(); sleep(3)
        XCTAssertEqual(probe[11], "0"); XCTAssertEqual(probe[8], "page")
        shot("81-原样")
        app.buttons["一键排版"].tap()
        XCTAssertTrue(app.buttons["撤回"].waitForExistence(timeout: 20)); sleep(2)
        shot("82-排好了")
        app.buttons["撤回"].tap(); sleep(3)
        // 自带的那篇里也有这一句，所以数一数有几处
        func whole() -> Int { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "是日更定矣，余拏一小舟")).count }
        XCTAssertEqual(whole(), 1); shot("82-撤回了")
        app.buttons["一键排版"].tap(); XCTAssertTrue(app.buttons["就这样"].waitForExistence(timeout: 20)); app.buttons["就这样"].tap(); sleep(2)
        XCTAssertEqual(whole(), 2)
        // 目录跳章
        app.buttons["目录"].tap(); sleep(2)
        shot("83-目录")
        app.buttons["章-1"].tap(); sleep(3)
        XCTAssertEqual(probe[11], "1")
        shot("84-第二回")
        // 书里照样点一下就写
        let f = book("晋太元中").frame
        pen(f.midX, f.minY + 30); write("我也想去看看")
        seenAboveKeyboard("我也想去"); shot("85-在书里写")
        swipe(at(0.5, 0.3), at(0.5, 0.26)); sleep(2)
        // 一直往下滑，接着就是下一回，不用再拉
        for _ in 0..<6 where probe[11] == "1" { swipe(at(0.5, 0.75), at(0.5, 0.35)); sleep(2) }
        XCTAssertEqual(probe[11], "2"); XCTAssertEqual(probe[5], "0")
        shot("86-翻到第三回")
        for _ in 0..<6 where probe[11] == "2" { swipe(at(0.5, 0.3), at(0.5, 0.8)); sleep(2) }
        XCTAssertEqual(probe[11], "1"); XCTAssertTrue(book("我也想去看看").exists)
        // 换成手卷，左右拉也能翻章
        app.buttons["宇宙"].tap(); sleep(1); app.buttons["样子-scroll"].tap(); sleep(3); app.buttons["好了"].tap(); sleep(2)
        shot("87-手卷里的书")
        swipe(at(0.3, 0.4), at(0.95, 0.4)); sleep(2)
        for _ in 0..<6 where probe[11] == "1" { swipe(at(0.12, 0.4), at(0.95, 0.4)); sleep(2) }
        XCTAssertEqual(probe[11], "2")
        shot("88-手卷翻章")
        // 关掉再开，停在原处，写的字还在
        app.terminate(); app.launchArguments = ["-fakeAI", "-plain"]; app.launch()
        XCTAssertTrue(app.buttons["目录"].waitForExistence(timeout: 60)); sleep(3)
        XCTAssertEqual(probe[11], "2")
        app.buttons["目录"].tap(); sleep(1); app.buttons["章-1"].tap(); sleep(3)
        XCTAssertTrue(book("我也想去看看").exists)
        app.buttons["看全部"].tap(); sleep(2)
        shot("89-书和卷子放在一起")
        XCTAssertTrue(app.buttons["放一本书"].exists || app.staticTexts["放一本书"].exists)
        // 收拾干净，别影响后面的测试
        app.buttons["回到刚才"].tap(); sleep(2); app.buttons["目录"].tap(); sleep(1)
        app.buttons["取下这本书"].tap(); sleep(1); app.buttons["真的取下"].tap(); sleep(2)
        XCTAssertEqual(probe[11], "-1")
    }

    // MARK: 沉浸着读

    private var slip: XCUIElement { app.descendants(matching: .any).matching(identifier: "批注").firstMatch }
    private func mark(_ s: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "identifier == '批注记号' AND label CONTAINS %@", s)).firstMatch }

    /// 往上划一下，等第 i 个数变大。测试机忙的时候偶尔会丢掉整个手势，丢了再划，最多三下
    private func pull(_ i: Int, _ from: Int) {
        for n in 1...3 {
            swipe(at(0.5, 0.7), at(0.5, 0.45)); sleep(2)
            if Int(probe[i]) ?? 0 > from { return }
            print("这一划没动，第 \(n) 次", probe)
        }
    }

    /// 沉浸时长按一句是批注，原文一字不动；点两下才改字
    private func annotate(_ n: Int, _ f: String) {
        let words = n == 0 ? "元丰六年" : "崇祯五年", b = book(words); XCTAssertTrue(b.waitForExistence(timeout: 10))
        let r = b.frame, old = b.label, p = n == 0 ? CGPoint(x: r.maxX - 18, y: r.minY + 50) : CGPoint(x: r.midX, y: r.minY + 30)
        hold(p.x, p.y)
        XCTAssertTrue(slip.waitForExistence(timeout: 10), "没有批注的纸条 \(probe)"); until(1) { $0 == "r" }; XCTAssertEqual(probe[1], "r")
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 20); sleep(2)
        for _ in 0..<3 where !((slip.value as? String)?.contains("此处甚好") ?? false) { app.typeText("此处甚好"); sleep(3) }
        shot("66-批注-\(f)-写"); XCTAssertEqual(book(words).label, old, "批注动了原文")
        if app.keyboards.firstMatch.exists { XCTAssertLessThanOrEqual(app.buttons["好了"].frame.maxY, app.keyboards.firstMatch.frame.minY + 2) }
        app.buttons["好了"].tap(); sleep(3)
        XCTAssertFalse(slip.exists); XCTAssertFalse(app.keyboards.firstMatch.exists); XCTAssertTrue(mark("此处甚好").exists, "没有批注的记号"); shot("67-批注-\(f)-记号")
        // 再按这一句，翻出来看，键盘不起；点纸面收起
        // 写的时候纸往上让过，这一句已经不在原来的地方：照记号找
        let m = mark("此处甚好").frame; hold(m.midX, m.midY); sleep(2); print("沉浸 再按批过的", f, p, r, slip.value ?? "", app.staticTexts["批的哪一句"].label, "删掉", app.buttons["删掉"].exists, "键盘", app.keyboards.firstMatch.exists, probe)
        XCTAssertTrue(slip.exists); XCTAssertFalse(app.keyboards.firstMatch.exists); XCTAssertTrue(app.buttons["删掉"].exists); XCTAssertEqual(slip.value as? String, "此处甚好"); shot("68-批注-\(f)-翻看")
        tap(app.frame.midX, app.frame.height * 0.3); sleep(2); XCTAssertFalse(slip.exists)
        // 空着走开的不留
        hold(p.x, app.frame.height * 0.5); sleep(2); if slip.exists, app.buttons["删掉"].exists == false { app.buttons["好了"].tap(); sleep(2) } else if slip.exists { app.buttons["好了"].tap(); sleep(2) }
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "批注记号").count, 1)
        // 点两下：光标落进原文，就地添字
        pen(p.x, p.y); sleep(1)
        until(1) { $0 == "w" }; XCTAssertEqual(probe[1], "w", "点两下没有落笔"); let add = n == 0 ? "新添" : "又添"; write(add); shot("63-沉浸里改字-\(f)")
        let now = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", add)).firstMatch.label
        XCTAssertEqual(now.replacingOccurrences(of: add, with: ""), old, "没有添在原文里")
        swipe(at(0.5, 0.4), at(0.5, 0.25)); sleep(3); until(1) { $0 == "r" }; XCTAssertEqual(probe[1], "r"); XCTAssertEqual(probe[5], "\(n)"); XCTAssertTrue(book(add).exists)
        XCTAssertTrue(app.buttons["离开沉浸阅读"].exists); XCTAssertFalse(app.buttons["看全部"].exists)
    }

    /// 四种样子里都试：上下怎么滑都还在这一本，长按是批注、点两下才改字，点角上的印才出来，出来以后点两下照样写
    func testCalm() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-plain"]; app.launch(); XCTAssertTrue(app.buttons["沉浸阅读"].waitForExistence(timeout: 60)); sleep(5)
        // 平时：斜着划还是在读，不换卷；明明白白往上拉才换
        let here = probe[5]
        swipe(at(0.25, 0.6), at(0.66, 0.42)); sleep(2); XCTAssertEqual(probe[5], here, "斜着划换卷了"); XCTAssertGreaterThan(Int(probe[6].filter { $0.isNumber || $0 == "-" }) ?? 0, 30)
        for (n, f) in ["scroll", "sutra", "page", "bound"].enumerated() {
            go(n); XCTAssertTrue(app.buttons["沉浸阅读"].waitForExistence(timeout: 10))
            app.buttons["沉浸阅读"].tap(); sleep(1); if n == 0 { shot("60-刚进沉浸") }
            sleep(5)
            XCTAssertFalse(app.buttons["看全部"].exists); XCTAssertFalse(app.buttons["升级"].exists); XCTAssertTrue(app.buttons["离开沉浸阅读"].exists)
            let page = probe[8] == "page", from = Int(probe[page ? 9 : 6]) ?? 0
            print("沉浸", f, probe)
            // 往上划是往后读
            pull(page ? 9 : 6, from); print("上滑以后", f, probe)
            XCTAssertGreaterThan(Int(probe[page ? 9 : 6]) ?? 0, from, "\(probe)"); XCTAssertEqual(probe[5], "\(n)")
            shot("61-沉浸-\(f)")
            // 一直滑到底，再使劲甩，还是这一卷；往回滑到头也一样
            for _ in 0..<7 { swipe(at(0.5, 0.85), at(0.5, 0.1)); sleep(1) }
            sleep(2); XCTAssertEqual(probe[5], "\(n)"); shot("62-滑到底-\(f)")
            for _ in 0..<8 { swipe(at(0.5, 0.15), at(0.5, 0.9)); sleep(1) }
            sleep(2); XCTAssertEqual(probe[5], "\(n)"); XCTAssertEqual(probe[page ? 9 : 6], "0")
            // 捏拢也不会退到看全部
            app.pinch(withScale: 0.3, velocity: -2); sleep(3); XCTAssertEqual(probe[7], "near"); XCTAssertEqual(probe[5], "\(n)")
            if n == 0 || n == 2 { annotate(n, f) }
            XCTAssertEqual(app.buttons["横排"].exists, !page, "白页本来就是横的 \(probe)")
            if n == 0 || n == 3 {
                // 横过来排：读到的地方不变，上下滑着读，滑到头不出去；再竖回去
                swipe(at(0.3, 0.4), at(0.6, 0.4)); sleep(2); let was = Int(probe[6].filter { $0.isNumber || $0 == "-" }) ?? 0
                app.buttons["横排"].tap(); sleep(3); print("横排", f, probe); shot("69-横排-\(f)")
                XCTAssertEqual(probe[8], "page"); XCTAssertEqual(probe[5], "\(n)")
                for _ in 0..<2 { swipe(at(0.5, 0.75), at(0.5, 0.35)); sleep(1) }; sleep(1); XCTAssertEqual(probe[5], "\(n)", "短文横着排，滑出去了 \(probe)")
                if n == 0 { for _ in 0..<5 { swipe(at(0.5, 0.85), at(0.5, 0.1)); sleep(1) }; sleep(1); XCTAssertEqual(probe[5], "0"); for _ in 0..<6 { swipe(at(0.5, 0.15), at(0.5, 0.9)); sleep(1) }; sleep(1); XCTAssertEqual(probe[5], "0"); XCTAssertEqual(probe[9], "0") }
                app.buttons["竖排"].tap(); sleep(3); XCTAssertEqual(probe[8], f); print("竖回来", f, was, probe)
            }
            app.buttons["离开沉浸阅读"].tap(); sleep(2); if n == 0 { shot("65-写过字再离开") }
            XCTAssertTrue(app.buttons["看全部"].waitForExistence(timeout: 5), "没出来 \(probe)")
            if n == 0 {
                // 出来以后批注的记号还在，点两下就写
                XCTAssertTrue(mark("此处甚好").exists); pen(app.frame.midX, app.frame.height * 0.4); write("出来写一句"); until(1) { $0 == "w" }; XCTAssertEqual(probe[1], "w"); XCTAssertFalse(slip.exists)
                swipe(at(0.4, 0.4), at(0.6, 0.4)); sleep(3); until(1) { $0 == "r" }; XCTAssertEqual(probe[1], "r"); XCTAssertTrue(book("出来写").exists)
            }
        }
        // 长一点的一篇，横着能一路滑下去；记得住：沉浸着离开，再打开还是沉浸，还是横的，还停在那儿
        go(6); app.buttons["沉浸阅读"].tap(); sleep(6); app.buttons["横排"].tap(); sleep(4); print("横排 长文", probe); XCTAssertEqual(probe[8], "page"); shot("69-横排-长文")
        let y = Int(probe[9].filter { $0.isNumber || $0 == "-" }) ?? 0; pull(9, y); let read = Int(probe[9].filter { $0.isNumber || $0 == "-" }) ?? 0; XCTAssertGreaterThan(read, y, "横排滑不动 \(probe)"); shot("69-横排-长文-往下"); sleep(3)
        app.terminate(); app.launchArguments = ["-fakeAI", "-plain"]; app.launch(); sleep(6)
        XCTAssertTrue(app.buttons["离开沉浸阅读"].waitForExistence(timeout: 15)); shot("64-再打开"); print("再打开", read, probe); XCTAssertEqual(probe[5], "6"); XCTAssertEqual(probe[8], "page"); XCTAssertLessThan(abs((Int(probe[9].filter { $0.isNumber || $0 == "-" }) ?? -999) - read), 40); XCTAssertTrue(app.buttons["竖排"].exists)
        app.buttons["离开沉浸阅读"].tap(); sleep(2); XCTAssertEqual(probe[8], "scroll", "离开沉浸没有竖回来"); print("沉浸 走完", probe)
    }

    // MARK: 整本连着读，字号

    /// 沉浸着从头一章一路滑到末一章，中间不停、不用再拉；再一路滑回来。跳章、批注、关掉再开都照样
    func testLong() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "x-连着读.txt"]; app.launch()
        XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4)
        app.buttons["沉浸阅读"].tap(); sleep(6); let home = probe[5]; print("连着 开头", probe)
        func on(_ up: Bool, _ far: CGFloat = 0.6) { let y = 0.5 + far / 2; up ? swipe(at(0.5, y), at(0.5, 1 - y)) : swipe(at(0.5, 1 - y), at(0.5, y)); usleep(1_200_000) }
        // 滑到第二章的题目露出来：接缝拍一张
        var seen = [Int(probe[11].filter { $0.isNumber || $0 == "-" }) ?? -1], seam = false
        for i in 0..<60 {
            // 快到第二页的时候慢慢拖，不让它一下冲过去
            if !seam, seen.last == 0 { at(0.5, 0.75).press(forDuration: 0.05, thenDragTo: at(0.5, 0.35), withVelocity: .slow, thenHoldForDuration: 0.4) } else { on(true) }
            let n = Int(probe[11].filter { $0.isNumber || $0 == "-" }) ?? -1; if n != seen.last { seen.append(n); print("连着 到了第", n, "页", probe) }
            if !seam, title("第三回").exists, case let t = title("第三回").frame, t.minY > 80, t.minY < app.frame.height * 0.75 { seam = true; sleep(3); shot("a0-章与章相接") }
            if n == 7 || seen.count > 1 && i > 3 && probe[9] == "end" { break }
            if n >= 6, i > 8 { let was = probe[9]; on(true); on(true); if probe[9] == was { break } }
        }
        print("连着 一路", seen, probe); XCTAssertTrue(seam, "没看见两章相接的地方")
        XCTAssertGreaterThanOrEqual(seen.last ?? 0, 6, "没滑到末一章 \(seen)"); XCTAssertEqual(seen, seen.sorted()); XCTAssertEqual(probe[5], home, "滑出这本书了")
        XCTAssertLessThanOrEqual(Int(probe[14].filter { $0.isNumber || $0 == "-" }) ?? 99, 6, "走远的页没有收起来 \(probe)"); shot("a1-书尾")
        // 到了书尾再使劲，还是这本
        for _ in 0..<3 { on(true, 0.8) }; sleep(1); XCTAssertEqual(probe[5], home)
        // 跳回第三回，往回滑到书头
        app.buttons["离开沉浸阅读"].tap(); sleep(2); app.buttons["目录"].tap(); sleep(2); app.buttons["章-1"].tap(); sleep(4); XCTAssertEqual(probe[11], "1", "\(probe)"); XCTAssertTrue(title("第三回").exists); let t = title("第三回").frame; XCTAssertGreaterThan(t.minY, 0); XCTAssertLessThan(t.minY, 200); shot("a2-跳到第三回"); XCTAssertFalse(book("金陵城起复贾雨村").exists, "回目摆了两遍"); app.buttons["沉浸阅读"].tap(); sleep(6)
        for _ in 0..<12 where probe[11] != "0" { on(false) }
        XCTAssertEqual(probe[11], "0"); sleep(4)
        // 滑得快的时候数字停下来才更新，等它停稳再比
        for _ in 0..<12 where probe[9] != "0" { let was = probe[9]; on(false); sleep(4); if probe[9] == was { break } }
        sleep(1); XCTAssertEqual(probe[9], "0", "没滑到书头 \(probe)"); XCTAssertEqual(probe[5], home); shot("a3-书头")
        // 滑到第二页中间，关掉再开，还停在那几行
        for _ in 0..<20 where probe[11] != "2" { on(true) }; sleep(3); on(true, 0.3); sleep(4)
        let line = app.staticTexts.matching(identifier: "print").allElementsBoundByIndex.first { $0.frame.minY > 150 && $0.frame.minY < 600 }, words = String((line?.label ?? "").prefix(12)), y = line?.frame.minY ?? 0; print("连着 停在", words, y, probe); shot("a4-关掉以前")
        app.terminate(); app.launchArguments = ["-fakeAI"]; app.launch(); back("离开沉浸阅读"); sleep(5)
        print("连着 再开", probe); shot("a5-再开"); XCTAssertEqual(probe[11], "2"); if !words.isEmpty { XCTAssertTrue(book(words).exists, "停的地方不对"); XCTAssertLessThan(abs(book(words).frame.minY - y), 30, "没停在原处") }
        app.buttons["离开沉浸阅读"].tap(); sleep(2); app.buttons["目录"].tap(); sleep(1); app.buttons["取下这本书"].tap(); sleep(1); app.buttons["真的取下"].tap(); sleep(2)
    }

    /// 字号：拖滑杆，字当场变大变小，停在原来那个字；四种样子各看大小两档；关掉再开还记得
    func testSize() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "x-连着读.txt"]; app.launch()
        XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4)
        for _ in 0..<2 { swipe(at(0.5, 0.75), at(0.5, 0.25)); sleep(2) }
        func size(_ x: CGFloat) {
            app.buttons["宇宙"].tap(); let r = app.descendants(matching: .any).matching(identifier: "字号").firstMatch; XCTAssertTrue(r.waitForExistence(timeout: 10)); sleep(1); if x == 1 { shot("b0-滑杆") }
            // 两头各是一个「字」，中间是滑杆
            let f = r.frame, a = f.minX + 20 + 15 + 14, b = f.maxX - 20 - 27 - 14, o = app.coordinate(withNormalizedOffset: .zero), now = (CGFloat(Int(probe[13].filter { $0.isNumber || $0 == "-" }) ?? 100) / 100 - 0.8) / 0.8
            o.withOffset(CGVector(dx: a + (b - a) * now, dy: f.midY)).press(forDuration: 0.1, thenDragTo: o.withOffset(CGVector(dx: a + (b - a) * x + (x == 1 ? 24 : x == 0 ? -24 : 0), dy: f.midY))); sleep(2)
            app.buttons["好了"].tap(); sleep(3)
        }
        func top() -> String { let l = app.staticTexts.matching(identifier: "print").allElementsBoundByIndex.filter { $0.frame.maxY > 90 }.min { $0.frame.minY < $1.frame.minY }; return String((l?.label ?? "").prefix(10)) }
        let was = top(); shot("b1-白页-中"); print("字号 原来", was, probe)
        size(1); XCTAssertEqual(probe[13], "160"); print("字号 大", top(), probe); XCTAssertEqual(top(), was, "换了字号，跑到别处去了"); shot("b2-白页-大")
        size(0); XCTAssertEqual(probe[13], "80"); print("字号 小", top(), probe); XCTAssertEqual(top(), was, "换了字号，跑到别处去了"); shot("b3-白页-小")
        size(1); XCTAssertEqual(top(), was)
        for f in ["scroll", "sutra", "bound"] {
            app.buttons["宇宙"].tap(); sleep(1); app.buttons["样子-\(f)"].tap(); sleep(3); app.buttons["好了"].tap(); sleep(3); shot("b4-\(f)-大")
            size(0); shot("b5-\(f)-小"); size(0.25); XCTAssertEqual(probe[13], "100"); shot("b6-\(f)-中"); size(1)
        }
        app.terminate(); app.launchArguments = ["-fakeAI"]; app.launch(); back("目录"); sleep(3); XCTAssertEqual(probe[13], "160", "没记住字号")
        // 大字号里照样写
        app.buttons["宇宙"].tap(); sleep(1); app.buttons["样子-page"].tap(); sleep(3); app.buttons["好了"].tap(); sleep(3)
        pen(app.frame.midX, app.frame.height * 0.5); write("字大了好写"); seenAboveKeyboard("字大了好写"); shot("b7-大字里写")
        swipe(at(0.5, 0.3), at(0.5, 0.26)); sleep(2); size(0.25)
        app.buttons["目录"].tap(); sleep(1); app.buttons["取下这本书"].tap(); sleep(1); app.buttons["真的取下"].tap(); sleep(2)
    }

    /// 会动的材质：换上就做一遍，做完就静；按住再做一遍；关了就不动。每种在同一刻停住拍一张
    func testMove() {
        func open(_ a: [String], _ w: [String]) { app.terminate(); app.launchArguments = ["-fresh", "-fakeAI"] + a + ["-world"] + w; app.launch(); XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(6) }
        func wear(_ s: String) { app.buttons["宇宙"].tap(); sleep(2); find(app.buttons["字材-\(s)"], "字材-"); app.buttons["字材-\(s)"].tap() }
        let still = { () -> Bool in let a = self.probe[0]; sleep(2); return self.probe[0] == a }
        func rest(_ n: Int = 40) -> Bool { for _ in 0..<n { if still(), probe[15] == "0" { return true }; sleep(1) }; return false }
        // 先看一眼没动的，再停在正动着的几个时刻，最后等它自己静下来
        for (i, w) in [("molten", "paper-new", ["0.8", "1.7", "3.0"]), ("leaf", "lacquer-shell", ["1.6"]), ("patina", "bronze", ["4.0"]), ("wash", "paper-new", ["1.5"]), ("rubbing", "stele", ["1.8"]), ("brocade", "silk-gold", ["2.2"])].enumerated() {
            // 正文一打开也动一遍，等它静了再拍
            open([], ["mashan", w.1, "page", "ink"]); XCTAssertTrue(rest(20), "打开以后没静下来 \(probe)"); shot("c\(i)-\(w.0)-0-动之前")
            for m in w.2 {
                open(["-moment", m], ["mashan", w.1, "page", "ink"])
                wear(w.0); app.buttons["好了"].tap(); until(15) { $0 != "0" }; sleep(8); print("动 停在", w.0, m, probe)
                XCTAssertNotEqual(probe[15], "0", "没动起来 \(w.0)"); shot("c\(i)-\(w.0)-1-第\(m.replacingOccurrences(of: ".", with: "点"))秒")
            }
            open([], ["mashan", w.1, "page", "ink"]); wear(w.0); app.buttons["好了"].tap()
            XCTAssertTrue(rest(), "没静下来 \(w.0) \(probe)"); sleep(8); shot("c\(i)-\(w.0)-2-静下来"); print("动 静了", w.0, probe)
        }
        // 熔金：按住题目，再做一遍；松手以后又静下来
        open([], ["mashan", "paper-new", "page", "molten"]); XCTAssertTrue(rest(20), "打开以后没静下来 \(probe)")
        let t = title().frame, p = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: t.midX, dy: t.midY))
        p.press(forDuration: 1.2); print("动 按过", probe); XCTAssertNotEqual(probe[15], "0", "按住没动"); shot("c6-按过"); XCTAssertTrue(rest(), "松手没静下来 \(probe)")
        // 上下滑着读：露出来的正文动一遍，自己静下来
        for _ in 0..<2 { swipe(at(0.5, 0.75), at(0.5, 0.3)); sleep(1) }; XCTAssertTrue(rest(), "读完没静下来 \(probe)")
        for _ in 0..<2 { swipe(at(0.5, 0.3), at(0.5, 0.75)); sleep(1) }; XCTAssertTrue(rest(), "滑回来没静下来 \(probe)")
        // 关掉「动效」：换了就是静的，按住也不动，关掉再开还记得
        app.buttons["宇宙"].tap(); sleep(2); shot("c7-开关"); XCTAssertEqual(app.buttons["动效"].value as? String, "开"); app.buttons["动效"].tap(); sleep(1); XCTAssertEqual(app.buttons["动效"].value as? String, "关")
        find(app.buttons["字材-patina"], "字材-"); app.buttons["字材-patina"].tap(); sleep(1); XCTAssertEqual(probe[15], "0", "关了还动"); app.buttons["好了"].tap(); sleep(3)
        p.press(forDuration: 1); XCTAssertEqual(probe[15], "0", "关了还动"); XCTAssertTrue(rest(6)); shot("c8-关了")
        app.terminate(); app.launch(); XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(3)
        app.buttons["宇宙"].tap(); sleep(2); XCTAssertEqual(app.buttons["动效"].value as? String, "关", "没记住"); app.buttons["动效"].tap(); sleep(1); app.buttons["好了"].tap(); sleep(1)
        // 写题目：写下的那几个字自己烧一遍
        open([], ["mashan", "paper-new", "page", "molten"]); p.doubleTap(); write("火"); print("动 写了", probe); shot("c9-写下"); XCTAssertTrue(rest(), "写完没静下来 \(probe)")
    }

    /// 正文也动：滑到眼前动一遍就静，来回滑不再动；两指点一下，那一段再来一遍。顺便量一量显卡多干多少活
    func testBody() {
        let still = { () -> Bool in let a = self.probe[0]; sleep(2); return self.probe[0] == a }
        func rest(_ n: Int = 40) -> Bool { for _ in 0..<n { if still(), probe[15] == "0" { return true }; sleep(1) }; return false }
        // 停在正动着的那一刻，看样子
        for (i, w) in [("molten", "paper-new", "page"), ("", "paper-old", "page"), ("leaf", "lacquer-shell", "page"), ("rubbing", "stele", "page"), ("diamond", "lacquer-shell", "page"), ("molten", "paper-old", "scroll")].enumerated() {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-moment", "1.3", "-world", "mashan", w.1, w.2] + (w.0.isEmpty ? [] : [w.0]); app.launch(); XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(8)
            shot("n\(i)-\(w.0.isEmpty ? "原样" : w.0)-\(w.2)-动着"); print("正文动", w, probe)
        }
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "x-连着读.txt"]; app.launch()
        XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4)
        app.buttons["宇宙"].tap(); sleep(2); app.buttons["样子-page"].tap(); sleep(2); find(app.buttons["字材-molten"], "字材-"); app.buttons["字材-molten"].tap(); sleep(1)
        if app.buttons["动效-正文"].value as? String == "开" { app.buttons["动效-正文"].tap(); sleep(1) }; app.buttons["好了"].tap(); app.buttons["沉浸阅读"].tap(); XCTAssertTrue(rest())
        func count(_ w: String) { let a = probe; for _ in 0..<4 { swipe(at(0.5, 0.78), at(0.5, 0.28)); sleep(6) }; XCTAssertTrue(rest(), "没静下来 " + w); let b = probe; print("量", w, "多画几张", (Int(b[0]) ?? 0) - (Int(a[0]) ?? 0), "显卡毫秒", (Int(b[16]) ?? 0) - (Int(a[16]) ?? 0), "最慢一张", b[10]) }
        count("关着 往下四屏")
        app.buttons["离开沉浸阅读"].tap(); sleep(2); app.buttons["宇宙"].tap(); sleep(2); app.buttons["动效-正文"].tap(); sleep(1); app.buttons["好了"].tap(); app.buttons["沉浸阅读"].tap(); XCTAssertTrue(rest())
        count("开着 往下四屏"); shot("n7-静了")
        // 慢慢划：一直静着。快快划一次：停下来从头再来一遍，动完就静
        func most(_ n: Int, _ w: String) -> Int { var m = 0; for _ in 0..<n { m = max(m, Int(probe[15].filter { $0.isNumber || $0 == "-" }) ?? 0); if m > 0 { shot(w); break }; usleep(300_000) }; return m }
        at(0.5, 0.66).press(forDuration: 0.05, thenDragTo: at(0.5, 0.46), withVelocity: 140, thenHoldForDuration: 0.3); let slow = most(6, "n7-慢划也动了"); print("慢慢划", slow, probe); XCTAssertEqual(slow, 0, "慢慢划也动了")
        for i in 0..<2 { at(0.5, 0.35).press(forDuration: 0.02, thenDragTo: at(0.5, 0.75), withVelocity: 2600, thenHoldForDuration: 0); let m = most(10, "n7-快划一次-\(i)"); print("快快划", i, m, probe); XCTAssertGreaterThan(m, 0, "快快划没动 \(probe)"); XCTAssertTrue(rest(), "没静下来") }
        // 系统有时算不出两根手指落在哪：先点整个屏幕，不行再点眼前那一段
        let may = XCTExpectedFailure.Options(); may.isStrict = false
        XCTExpectFailure("算不出落点", options: may) { app.twoFingerTap() }
        if probe[15] == "0" { XCTExpectFailure("算不出落点", options: may) { app.staticTexts.matching(identifier: "print").allElementsBoundByIndex.first { $0.frame.midY > 200 && $0.frame.midY < 700 }?.twoFingerTap() } }
        usleep(300_000); print("两指点", probe); XCTAssertNotEqual(probe[15], "0", "两指点了没动"); XCTAssertEqual(probe[1], "r"); shot("n8-两指点过"); XCTAssertTrue(rest())
    }

    /// 双行夹注：四种样子里各写一句，收成两行小字，再点开改、摊回去
    func testTuck() {
        for f in ["scroll", "page", "sutra", "bound"] {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-world", "xia", f == "sutra" ? "indigo-gold" : "paper-old", f]; app.launch(); XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(4)
            let b = app.staticTexts.matching(identifier: "print").firstMatch.frame
            pen(f == "page" ? b.midX : b.maxX - 20, f == "page" ? b.minY + 20 : b.minY + 120); write("这一句我读了三遍，还是喜欢")
            XCTAssertTrue(book("这一句我读").exists); swipe(at(0.5, 0.3), at(0.5, 0.27)); sleep(3)
            XCTAssertEqual(probe[1], "r"); shot("d-\(f)-0-没收"); let was = book("这一句我读").frame
            let o = app.coordinate(withNormalizedOffset: .zero); func point() { let r = book("这一句我读").frame; o.withOffset(CGVector(dx: f == "page" ? r.minX + min(60, r.width / 2) : r.maxX - 14, dy: f == "page" ? r.minY + 14 : r.minY + 30)).tap(); sleep(2) }
            point(); shot("d-\(f)-1-菜单"); XCTAssertTrue(choose("夹注"), "没有夹注 \(f)"); sleep(3)
            shot("d-\(f)-2-夹注"); let now = book("这一句我读").frame; print("夹注", f, was, now, probe)
            // 关掉再开，还收着
            app.terminate(); app.launchArguments = ["-fakeAI"]; app.launch(); back("升级"); sleep(4); shot("d-\(f)-3-再开")
            XCTAssertEqual(book("这一句我读").frame.height, now.height, accuracy: 3, "没记住收着")
        }
    }

    /// 收拢、搜全书、朗读、查字：都从书架上看整本，点了翻到那一处
    func testFind() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "x-连着读.txt"]; app.launch()
        XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4)
        // 第一章写一句，第六回再写一句
        for (i, t) in ["读到这里笑了", "刘姥姥来了"].enumerated() {
            if i == 1 { app.buttons["目录"].tap(); sleep(2); app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH '章-' AND label CONTAINS '第六回'")).firstMatch.tap(); sleep(4) }
            pen(app.frame.midX, app.frame.height * 0.5); write(t); swipe(at(0.5, 0.3), at(0.5, 0.26)); sleep(3)
        }
        app.buttons["目录"].tap(); sleep(2); app.buttons["分页-收拢"].tap(); sleep(3); shot("e0-收拢")
        let all = app.buttons.matching(identifier: "写过的"); print("找 写过的", all.count, probe); XCTAssertEqual(all.count, 2)
        all.element(boundBy: 0).tap(); sleep(4); XCTAssertEqual(probe[11], "0", "\(probe)"); XCTAssertTrue(book("读到这里笑了").isHittable || book("读到这里笑了").exists); shot("e1-翻到那一处")
        app.buttons["目录"].tap(); sleep(2); app.buttons["分页-搜全书"].tap(); sleep(2)
        let f = app.textFields["搜什么"]; XCTAssertTrue(f.waitForExistence(timeout: 10)); if !app.keyboards.firstMatch.waitForExistence(timeout: 10) { f.tap(); sleep(2) }; app.typeText("姥姥"); sleep(3); shot("e2-搜")
        let hits = app.buttons.matching(identifier: "搜到的"); print("找 搜到", hits.count, app.staticTexts["搜到几处"].label); XCTAssertGreaterThan(hits.count, 1); XCTAssertTrue(hits.element(boundBy: 0).label.contains("姥姥"))
        hits.element(boundBy: 1).tap(); sleep(5); shot("e3-搜到那一处"); print("找 翻到", probe); XCTAssertNotEqual(probe[11], "0"); XCTAssertTrue(book("姥姥").exists)
        // 从这里念起，念着念着往下走；停、快慢、不念了
        app.buttons["升级"].tap(); sleep(2); XCTAssertTrue(app.buttons["朗读"].waitForExistence(timeout: 5)); shot("e4-菜单"); app.buttons["朗读"].tap(); sleep(3)
        XCTAssertTrue(app.buttons["不念了"].waitForExistence(timeout: 5)); shot("e5-正在念"); let y = probe[9]; app.buttons["语速-快"].tap(); sleep(40); print("找 念了一阵", y, probe); shot("e6-念了一阵")
        app.buttons["停一停"].tap(); sleep(1); app.buttons["不念了"].tap(); sleep(2); XCTAssertFalse(app.buttons["不念了"].exists)
        // 圈两个字，查
        at(0.3, 0.4).tap(); sleep(2); shot("e7-选一个词"); XCTAssertTrue(choose("查字")); sleep(4); shot("e8-查字")
    }

    /// 繁体的书看成简体：放进来的时候选，或者在目录里点；批注、搜索、横竖排都对得上；看得回去
    func testHan() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "y-繁體.epub"]; app.launch()
        XCTAssertTrue(app.buttons["看成简体"].waitForExistence(timeout: 90)); sleep(1); if !app.buttons["看成简体"].label.contains("随时") { app.buttons["看成简体"].tap(); sleep(1) }; shot("h0-放进来")
        (app.buttons["放进去"].exists ? app.buttons["放进去"] : app.buttons["排好放进去"]).tap(); sleep(4); XCTAssertTrue(title("甄士隐梦幻").exists); XCTAssertTrue(book("女娲氏炼石补天之时").exists); shot("h1-简体")
        app.buttons["目录"].tap(); sleep(2); XCTAssertTrue(app.buttons["看回繁体"].exists); shot("h2-目录"); app.buttons["分页-搜全书"].tap(); sleep(2)
        let f = app.textFields["搜什么"]; XCTAssertTrue(f.waitForExistence(timeout: 10)); if !app.keyboards.firstMatch.waitForExistence(timeout: 10) { f.tap(); sleep(2) }; app.typeText("旧书"); sleep(3)
        let hits = app.buttons.matching(identifier: "搜到的"); _ = hits.firstMatch.waitForExistence(timeout: 20); XCTAssertEqual(hits.count, 1); XCTAssertTrue(hits.firstMatch.label.contains("乾隆年间的旧书"), hits.firstMatch.label); shot("h3-搜"); hits.firstMatch.tap(); sleep(4)
        XCTAssertTrue(book("也要把鞋子洗干净").exists); XCTAssertTrue(book("旋转乾坤").exists)
        app.buttons["目录"].tap(); sleep(2); app.buttons["分页-目录"].tap(); sleep(1); app.buttons["看回繁体"].tap(); sleep(3); XCTAssertTrue(book("也要把鞋子洗乾淨").exists); shot("h4-繁体")
        app.buttons["目录"].tap(); sleep(2); app.buttons["分页-目录"].tap(); sleep(1); app.buttons["繁体看成简体"].tap(); sleep(3); XCTAssertTrue(book("也要把鞋子洗干净").exists)
        app.terminate(); app.launchArguments = ["-fakeAI"]; app.launch(); back("升级"); sleep(4); XCTAssertTrue(book("也要把鞋子洗干净").exists, "没记住")
        app.buttons["目录"].tap(); sleep(2); app.buttons["取下这本书"].tap(); sleep(1); app.buttons["真的取下"].tap(); sleep(2)
    }

    /// 空灵模式：三种质感各停在出来的一刻和散到一半；留一句、停住、读完接着写，出来停在读到的地方
    func testAir() {
        func open(_ a: [String]) { app.terminate(); app.launchArguments = ["-fresh", "-fakeAI"] + a; app.launch(); XCTAssertTrue(app.buttons["沉浸阅读"].waitForExistence(timeout: 60)); sleep(3); app.buttons["沉浸阅读"].tap(); sleep(3); XCTAssertTrue(app.buttons["空灵模式"].waitForExistence(timeout: 10)); app.buttons["空灵模式"].tap(); XCTAssertTrue(air.waitForExistence(timeout: 20)) }
        var air: XCUIElement { app.otherElements["空灵"] }
        func v(_ i: Int) -> String { (air.value as? String ?? "").components(separatedBy: "|")[safe: i] ?? "" }
        func pick(_ n: String...) { app.buttons["质感和读法"].tap(); sleep(1); for x in n { app.buttons[x].tap(); sleep(1) }; app.buttons["空灵-收起"].tap() }
        for (i, l) in ["墨", "金", "琉璃"].enumerated() {
            for (k, m) in ["2.2", "9.5"].enumerated() { open(["-moment", m]); pick("质感-\(l)"); sleep(14); shot("g\(i)-\(l)-\(k == 0 ? "浮出来" : "散到一半")"); print("空灵", l, m, air.label, air.value ?? "") }
        }
        for w in ["青山", "晚霞", "雪夜", "秋山", "星河", "碧海"] { open(["-moment", "7"]); app.buttons["质感和读法"].tap(); sleep(1); app.buttons["质感-琉璃"].tap(); sleep(1); find(app.buttons["景-\(w)"], "景-"); app.buttons["景-\(w)"].tap(); sleep(1); XCTAssertTrue(app.buttons["景-\(w)"].isSelected); if w == "碧海" { shot("g2-挑景") }; app.buttons["空灵-收起"].tap(); sleep(14); shot("g2-琉璃-\(w)"); print("空灵 景", w, air.value ?? "") }
        open(["-moment", "7", "-airphoto", Self.books + "../Fonts/碑帖.jpg"]); sleep(14); shot("g2-琉璃-照片"); app.buttons["质感和读法"].tap(); sleep(1); XCTAssertTrue(app.buttons["景-照片"].isSelected, "照片没收下"); app.buttons["空灵-收起"].tap()
        for (l, ws) in [("墨", ["书页", "旧纸", "绢", "洒金", "裂纹瓷"]), ("金", ["磁青", "紫笺", "古玉", "缂丝", "孔雀羽"])] {
            open([]); app.buttons["质感和读法"].tap(); sleep(1); app.buttons["质感-\(l)"].tap(); app.sliders["空灵快慢"].adjust(toNormalizedSliderPosition: 0); sleep(3)
            for w in ws { find(app.buttons["景-\(w)"], "景-"); app.buttons["景-\(w)"].tap(); sleep(3); XCTAssertTrue(app.buttons["景-\(w)"].isSelected); shot("g2-\(l)-\(w)") }
            find(app.buttons[l == "墨" ? "景-白纸" : "景-黑漆"], "景-"); app.buttons[l == "墨" ? "景-白纸" : "景-黑漆"].tap(); app.buttons["空灵-收起"].tap()
        }
        pick("质感-墨")
        open([]); sleep(4); app.buttons["质感和读法"].tap(); sleep(1); shot("g3-开关"); app.sliders["空灵快慢"].adjust(toNormalizedSliderPosition: 1); app.buttons["空灵-收起"].tap(); sleep(6)
        at(0.5, 0.75).tap(); sleep(3); print("空灵 点了停", air.value ?? ""); shot("g3-停住"); XCTAssertEqual(v(2), "stop"); sleep(8); let a = v(3); sleep(3); print("空灵 停住", a, v(3), air.value ?? ""); XCTAssertEqual(v(3), a, "停住了还在画"); let w = v(0); at(0.5, 0.75).tap(); sleep(3); XCTAssertNotEqual(v(0), w)
        // 留一句，读到完，接着写
        at(0.82, 0.3).tap(); sleep(1); print("空灵 留下", air.value ?? "")
        for _ in 0..<60 where v(2) != "end" { sleep(2) }; XCTAssertEqual(v(2), "end", "没读完 \(air.value ?? "")"); sleep(4); shot("g4-读完")
        at(0.5, 0.5).tap(); _ = app.keyboards.firstMatch.waitForExistence(timeout: 20); sleep(1); app.typeText("夜里又读了一遍"); sleep(6); shot("g5-接着写"); XCTAssertTrue(air.label.contains("夜里又读了一遍"), air.label)
        app.buttons["写好了"].tap(); sleep(2); app.buttons["回到书里"].tap(); sleep(4); shot("g6-出来"); app.buttons["离开沉浸阅读"].tap(); sleep(2); app.buttons["看全部"].tap(); sleep(4); XCTAssertTrue(book("夜里又读了一遍").exists, "没存成新的一卷"); shot("g7-看全部")
    }

    /// 兰亭集行：简体的书看成繁体，写简体也看成繁体，点一下看回来；存着的字不动
    func testLanting() {
        for (i, f) in ["page", "scroll", "bound"].enumerated() {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "x-连着读.txt"]; app.launch()
            XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
            func seen() -> String { app.staticTexts.matching(identifier: "print").allElementsBoundByIndex.map(\.label).joined() }
            func trad() -> Bool { let t = seen(); return "來說這見個們話時過後".contains { t.contains($0) } }
            app.buttons["宇宙"].tap(); sleep(2); app.buttons["样子-\(f)"].tap(); sleep(2); app.buttons["字路-行书"].tap(); sleep(1); find(app.buttons["字体-lanting"], "字体-"); app.buttons["字体-lanting"].tap(); sleep(2)
            if i == 0 { shot("l0-选字"); XCTAssertTrue(app.staticTexts["字体出处"].exists) }
            app.buttons["好了"].tap(); sleep(4); shot("l1-\(f)"); XCTAssertTrue(trad(), "没看成繁体 " + seen().prefix(40)); print("兰亭", f, seen().prefix(60), probe)
            guard i == 0 else { continue }
            // 写：打的是简体，看到的是繁体，删一个字不乱
            let b = app.staticTexts.matching(identifier: "print").allElementsBoundByIndex.last { $0.frame.maxY < app.frame.height * 0.75 }!.frame; pen(b.midX, b.minY + 12); _ = app.keyboards.firstMatch.waitForExistence(timeout: 20); sleep(2); app.typeText("头发干了，后来发现云"); sleep(4)
            let m = app.staticTexts.matching(identifier: "mine").firstMatch; print("兰亭 写", m.label); XCTAssertTrue(m.label.contains("頭髮乾了，後來發現雲"), m.label)
            app.typeText(XCUIKeyboardKey.delete.rawValue); sleep(2); XCTAssertTrue(m.label.contains("後來發現"), m.label); XCTAssertFalse(m.label.contains("雲")); shot("l2-写")
            swipe(at(0.5, 0.3), at(0.5, 0.27)); sleep(3)
            app.buttons["宇宙"].tap(); sleep(2); app.buttons["看成繁体"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(3); XCTAssertFalse(trad(), "没看回简体"); XCTAssertTrue(book("头发干了").exists); shot("l3-看回简体")
        }
    }

    /// 智永集草：简体的书看成繁体；缺的字、数字、英文补上，横排竖排都看一眼；写字、换材质、看回简体
    func testZhiyong() {
        for (i, f) in ["page", "scroll", "bound", "sutra"].enumerated() {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "z-草书.txt"]; app.launch()
            XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
            func seen() -> String { app.staticTexts.matching(identifier: "print").allElementsBoundByIndex.map(\.label).joined() }
            app.buttons["宇宙"].tap(); sleep(2); app.buttons["样子-\(f)"].tap(); sleep(2); app.buttons["字路-草书"].tap(); sleep(1); find(app.buttons["字体-zhiyong"], "字体-"); app.buttons["字体-zhiyong"].tap(); sleep(2)
            if i == 0 { shot("z0-选字"); XCTAssertTrue(app.staticTexts["字体出处"].label.contains("1101971")); XCTAssertTrue(app.staticTexts["字体出处"].label.contains("852857 至 852862")); XCTAssertTrue(app.staticTexts["字体出处"].label.contains("CC BY 4.0")) }
            app.buttons["好了"].tap(); sleep(6); shot("z1-\(f)"); print("智永", f, seen().prefix(60), probe); XCTAssertTrue(seen().contains("舊傘") || seen().contains("贏了"), "没看成繁体 " + seen().prefix(40))
            if f == "scroll" { swipe(at(0.25, 0.4), at(0.75, 0.4)); sleep(6); shot("z1-scroll-往左") }
            guard i == 0 else { continue }
            let b = app.staticTexts.matching(identifier: "print").allElementsBoundByIndex.last { $0.frame.maxY < app.frame.height * 0.75 }!.frame; pen(b.midX, b.minY + 12); _ = app.keyboards.firstMatch.waitForExistence(timeout: 20); sleep(2); app.typeText("后来雨停了"); sleep(4)
            let m = app.staticTexts.matching(identifier: "mine").firstMatch; print("智永 写", m.label); XCTAssertTrue(m.label.contains("後來雨停了"), m.label); shot("z2-写"); swipe(at(0.5, 0.3), at(0.5, 0.27)); sleep(3)
            app.buttons["宇宙"].tap(); sleep(2); find(app.buttons["字材-leaf"], "字材-"); app.buttons["字材-leaf"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(7); shot("z3-金箔")
            app.buttons["宇宙"].tap(); sleep(2); app.buttons["看成繁体"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(3); XCTAssertTrue(seen().contains("旧伞"), "没看回简体 " + seen().prefix(40)); XCTAssertTrue(book("后来雨停了").exists); shot("z4-看回简体")
        }
    }

    /// 动效的开关：总的一关全静，底下三样各管各的，都记得住；系统要求静着的时候写明缘故
    func testSwitches() {
        func open(_ a: [String]) { app.terminate(); app.launchArguments = ["-fresh", "-fakeAI"] + a + ["-world", "mashan", "paper-new", "page", "molten"]; app.launch(); XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(6) }
        let still = { () -> Bool in let a = self.probe[0]; sleep(2); return self.probe[0] == a }
        func rest(_ n: Int = 40) -> Bool { for _ in 0..<n { if still(), probe[15] == "0" { return true }; sleep(1) }; return false }
        func set(_ n: String, _ on: Bool) { let b = app.buttons[n]; XCTAssertTrue(b.waitForExistence(timeout: 5), n); if (b.value as? String == "开") != on { b.tap(); sleep(1) }; XCTAssertEqual(b.value as? String, on ? "开" : "关", n) }
        func fling() -> Int { var m = 0; at(0.5, 0.75).press(forDuration: 0.02, thenDragTo: at(0.5, 0.35), withVelocity: 2600, thenHoldForDuration: 0); for _ in 0..<8 { m = max(m, Int(probe[15].filter { $0.isNumber || $0 == "-" }) ?? 0); usleep(300_000) }; return m }
        open([]); XCTAssertTrue(rest()); app.buttons["宇宙"].tap(); sleep(2); shot("s0-都开着"); for n in ["动效", "动效-正文", "动效-材质", "动效-按钮"] { set(n, true) }; XCTAssertFalse(app.staticTexts["动效说明"].exists)
        // 只关材质：题目不烧，正文还动
        set("动效-材质", false); shot("s1-关了材质"); app.buttons["好了"].tap(); XCTAssertTrue(rest()); let t = title().frame, p = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: t.midX, dy: t.midY)); p.press(forDuration: 1); print("开关 材质关 按题目", probe); XCTAssertEqual(probe[15], "0", "材质关了还动")
        var m = fling(); print("开关 材质关 快滑", m); XCTAssertGreaterThan(m, 0, "正文没动"); XCTAssertTrue(rest())
        // 只关正文：快滑不动
        app.buttons["宇宙"].tap(); sleep(2); set("动效-材质", true); set("动效-正文", false); app.buttons["好了"].tap(); XCTAssertTrue(rest()); m = fling(); print("开关 正文关 快滑", m); XCTAssertEqual(m, 0, "正文关了还动")
        // 总的一关：什么都不动，底下三样灰着；重开还记得，再开回来还是原来那几样
        app.buttons["宇宙"].tap(); sleep(2); set("动效", false); sleep(1); shot("s2-全关"); XCTAssertFalse(app.buttons["动效-材质"].isEnabled); app.buttons["好了"].tap(); sleep(1); swipe(at(0.5, 0.35), at(0.5, 0.75)); sleep(2); p.press(forDuration: 1); XCTAssertEqual(probe[15], "0", "全关了还动"); XCTAssertTrue(rest(6))
        app.terminate(); app.launchArguments.removeAll { $0 == "-fresh" }; app.launch(); back("升级"); sleep(3); app.buttons["宇宙"].tap(); sleep(2)
        XCTAssertEqual(app.buttons["动效"].value as? String, "关", "没记住"); set("动效", true); XCTAssertEqual(app.buttons["动效-正文"].value as? String, "关", "没记住"); XCTAssertEqual(app.buttons["动效-材质"].value as? String, "开"); set("动效-正文", true)
        // 系统要求少动：先都静着，写明缘故
        open(["-quiet"]); XCTAssertEqual(probe[15], "0"); app.buttons["宇宙"].tap(); sleep(2); XCTAssertTrue(app.staticTexts["动效说明"].label.contains("减弱动态效果"), app.staticTexts["动效说明"].label); shot("s3-系统让静着"); app.buttons["好了"].tap(); m = fling(); XCTAssertEqual(m, 0, "该静着的还动")
        // 旧版里关过「会动」的，换上来正文和材质还是关着，总开关和按钮开着
        open(["-wasstill"]); XCTAssertEqual(probe[15], "0"); app.buttons["宇宙"].tap(); sleep(2); for (n, v) in [("动效", "开"), ("动效-正文", "关"), ("动效-材质", "关"), ("动效-按钮", "开")] { XCTAssertEqual(app.buttons[n].value as? String, v, "旧版的选择没带过来 " + n) }
    }

    /// 纯白和纯黑：没有纹理；字的每一种材质都看得清，四种样子、按钮、空灵模式都看一眼
    func testPure() {
        func open(_ a: [String]) { app.terminate(); app.launchArguments = ["-fresh", "-fakeAI"] + a; app.launch(); XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(5) }
        for (i, m) in ["white", "black"].enumerated() {
            open(["-world", "duobao", "paper-old", "page"]); app.buttons["宇宙"].tap(); sleep(2); if i == 0 { shot("p0-材质排头") }; find(app.buttons["材质-\(m)"], "材质-"); app.buttons["材质-\(m)"].tap(); sleep(3); XCTAssertEqual(probe[3], m); shot("p\(i)-选中")
            for s in ["plain", "gold", "molten", "leaf", "diamond", "solitaire", "inlay", "engraved-gold", "patina", "goldpaint", "silverpaint", "ink", "wash", "rubbing", "vermilion", "malachite", "azurite", "cobalt", "cloisonne", "brocade", "satin", "couched"] {
                find(app.buttons["字材-\(s)"], "字材-"); app.buttons["字材-\(s)"].tap(); sleep(1); app.buttons["好了"].tap(); sleep(s == "diamond" ? 16 : 10); shot("p\(i)-\(s)"); app.buttons["宇宙"].tap(); sleep(2)
            }
            app.buttons["好了"].tap(); sleep(1)
            for f in ["scroll", "sutra", "bound"] { open(["-world", "duobao", m, f]); sleep(4); shot("p\(i)-样子-\(f)") }
            open(["-world", "duobao", m, "page"]); app.buttons["沉浸阅读"].tap(); sleep(3); shot("p\(i)-沉浸")
        }
        // 沉浸里角上的印：深的浅的底都要看得清，「沉」是出来的路
        for (m, f) in [("indigo-gold", "sutra"), ("lacquer-shell", "page"), ("purple", "page"), ("silk", "scroll"), ("paper-old", "scroll"), ("fleck", "page"), ("crackle", "page")] { open(["-world", "duobao", m, f]); app.buttons["沉浸阅读"].tap(); sleep(6); shot("p2-沉浸-\(m)") }
        var air: XCUIElement { app.otherElements["空灵"] }
        for l in ["墨", "金", "琉璃"] { for w in ["纯白", "纯黑"] {
            open(["-moment", l == "琉璃" ? "2.2" : "7"]); app.buttons["沉浸阅读"].tap(); sleep(3); app.buttons["空灵模式"].tap(); XCTAssertTrue(air.waitForExistence(timeout: 20)); app.buttons["质感和读法"].tap(); sleep(1); app.buttons["质感-\(l)"].tap(); sleep(1); find(app.buttons["景-\(w)"], "景-"); app.buttons["景-\(w)"].tap(); sleep(2); XCTAssertTrue(app.buttons["景-\(w)"].isSelected); if l == "墨" { shot("p3-挑景-\(w)") }; app.buttons["空灵-收起"].tap(); sleep(14); shot("p3-\(l)-\(w)")
        } }
    }

    /// 纸上摊着好几本书，字号又大，字模表装不下：画出来的必须还是该画的那个字，存着的原文一个不变
    func testCrowd() {
        continueAfterFailure = true
        let dir = Self.books + "../Crowd/ab-挤"
        /// 画错的、最多时画错过几个、画着几个、字模几个、清空过几回、眼前凑合着画的几个
        func right(_ n: Int, _ at: String) {
            sleep(2); let p = probe, c = p[18].components(separatedBy: ",").map { Int($0) ?? -1 }; print("乱码", at, p[13], c, p)
            XCTAssertEqual(c[0], 0, "\(at)：有字画成了别的字"); XCTAssertEqual(c[1], 0, "\(at)：中途画错过")
            if c.count > 5 { XCTAssertEqual(c[5], 0, "\(at)：眼前有字是糊的或者没画") }
            guard n > 0 else { return }
            let all = (1...4).compactMap { try? String(contentsOfFile: dir + "\($0).原文", encoding: .utf8) }.joined(separator: "\n")
            let l = onScreen(); XCTAssertFalse(all.isEmpty); XCTAssertFalse(l.isEmpty, at)
            for x in l { XCTAssertTrue(all.contains(x.trimmingCharacters(in: .whitespacesAndNewlines)), "\(at)：存着的原文变了 \(x.prefix(20))") }
        }
        func face(_ way: String, _ f: String, _ form: String) {
            XCTAssertTrue(app.buttons["宇宙"].waitForExistence(timeout: 60)); app.buttons["宇宙"].tap(); sleep(2); app.buttons["样子-\(form)"].tap(); sleep(2); app.buttons["字路-\(way)"].tap(); sleep(1); find(app.buttons["字体-\(f)"], "字体-"); app.buttons["字体-\(f)"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(3)
        }
        for (i, (way, f, form)) in [("印刷", "song", "scroll"), ("行书", "lanting", "bound"), ("楷书", "duobao", "scroll"), ("楷书", "duobao", "page")].enumerated() {
            app.terminate(); app.launchArguments = (i == 0 ? ["-fresh"] : []) + ["-fakeAI", "-book", dir + "\(i + 1).epub"]; app.launch()
            let put = app.buttons.matching(NSPredicate(format: "label IN {'排好放进去', '放进去'}")).firstMatch
            if !put.waitForExistence(timeout: 90) { shot("c0-没放进去"); XCTFail("第\(i + 1)本没打开"); return }
            sleep(1); put.tap(); sleep(4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
            face(way, f, form); right(0, "放进第\(i + 1)本"); shot("c0-第\(i + 1)本")
        }
        // 字号调到最大
        app.buttons["宇宙"].tap(); let r = app.descendants(matching: .any).matching(identifier: "字号").firstMatch; XCTAssertTrue(r.waitForExistence(timeout: 10)); sleep(1)
        let b = r.frame, x = b.minX + 49, y = b.maxX - 61, o = app.coordinate(withNormalizedOffset: .zero)
        o.withOffset(CGVector(dx: x + (y - x) * 0.25, dy: b.midY)).press(forDuration: 0.1, thenDragTo: o.withOffset(CGVector(dx: x + (y - x) * 0.62, dy: b.midY))); sleep(2); app.buttons["好了"].tap(); sleep(3)
        XCTAssertGreaterThan(Int(probe[13].filter { $0.isNumber || $0 == "-" }) ?? 0, 120); right(4, "放大"); shot("c1-放大")
        app.buttons["沉浸阅读"].tap(); sleep(4); right(4, "沉浸"); shot("c2-沉浸")
        for n in 1...8 { swipe(at(0.5, 0.8), at(0.5, 0.2)); right(4, "往后滑\(n)"); if n % 4 == 0 { shot("c3-往后滑\(n)") } }
        for n in 1...3 { swipe(at(0.5, 0.2), at(0.5, 0.8)); right(4, "往回滑\(n)") }
        app.buttons["离开沉浸阅读"].tap(); sleep(2)
        // 换到别的书、看全部、再回来。白页上下划是接着往下读，手卷才是换一卷
        face("楷书", "duobao", "scroll"); right(4, "换成手卷")
        let home = Int(probe[5].filter { $0.isNumber || $0 == "-" }) ?? 0
        let way = home > 1 ? -1 : 1; go(home + way); right(0, "隔壁一本"); shot("c4-隔壁一本"); go(home + way * 2); right(0, "再隔壁一本"); shot("c5-再隔壁一本"); go(home); right(4, "回来")
        app.buttons["看全部"].tap(); sleep(4); right(0, "看全部"); shot("c6-看全部"); app.terminate()
        // 重开还是好的
        app.launchArguments = ["-fakeAI"]; app.launch(); back("沉浸阅读"); sleep(6); right(0, "重开"); shot("c7-重开")
    }

    /// 两千来页的一本书翻到很靠后，平时的界面里滑一下停住，一章接一章：停下来的还是该画的字；点一下选中、拷出去的是原文；重开也是
    func testFar() {
        continueAfterFailure = true
        let dir = Self.books + "../Crowd/ab-挤", glyphs = Array(Set((1...4).compactMap { try? String(contentsOfFile: dir + "\($0).原文", encoding: .utf8) }.joined().filter { $0.isLetter && !$0.isASCII })).sorted()
        // 四百章，一章两千五百字，字都是常用的那几千个；每回造出来都一样
        var seed: UInt64 = 20261230, text = ""
        func roll(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        for c in 1...400 {
            text += "第\(c)章\n"; var n = 0
            while n < 2500 { let k = 30 + roll(90); for i in 0..<k { text.append(glyphs[roll(glyphs.count)]); if i % 17 == 16 { text += "，" } }; text += "。\n"; n += k; if c == 371, n > 600, n < 760 { text += "雪夜青灯读到此处。\n" } }
        }
        let file = NSTemporaryDirectory() + "很长的一本.txt"; try? text.write(toFile: file, atomically: true, encoding: .utf8); print("乱码 样书", glyphs.count, text.count)
        func right(_ at: String) {
            sleep(2); let p = probe, c = p[18].components(separatedBy: ",").map { Int($0) ?? -1 }; print("乱码", at, c, p)
            XCTAssertEqual(c[0], 0, "\(at)：有字画成了别的字"); XCTAssertEqual(c[1], 0, "\(at)：中途画错过"); if c.count > 5 { XCTAssertEqual(c[5], 0, "\(at)：眼前有字是糊的或者没画") }
        }
        for (i, f) in [dir + "1.epub", dir + "2.epub", file].enumerated() {
            app.terminate(); app.launchArguments = (i == 0 ? ["-fresh"] : []) + ["-fakeAI", "-book", f]; app.launch()
            let put = app.buttons.matching(NSPredicate(format: "label IN {'排好放进去', '放进去'}")).firstMatch
            if !put.waitForExistence(timeout: 240) { shot("d0-没放进去"); XCTFail("第\(i + 1)本没打开"); return }
            print("乱码 找到「放进去」", i); sleep(1); put.tap(); sleep(i == 2 ? 12 : 4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
            print("乱码 放进去了", i, probe); app.buttons["宇宙"].tap(); sleep(2); print("乱码 面板开了", i); if i == 2 { find(app.buttons["材质-white"], "材质-"); app.buttons["材质-white"].tap(); sleep(1) }
            print("乱码 底换了", i, probe); app.buttons["字路-\(["行书", "楷书", "印刷"][i])"].tap(); sleep(1); let b = app.buttons["字体-\(["lanting", "duobao", "song"][i])"]; find(b, "字体-"); b.tap(); sleep(2); print("乱码 字体换了", i, probe); app.buttons["好了"].tap(); sleep(3)
        }
        right("长书 开头"); app.buttons["目录"].tap(); sleep(3); app.buttons["分页-搜全书"].tap(); sleep(2)
        let q = app.textFields["搜什么"]; XCTAssertTrue(q.waitForExistence(timeout: 20)); if !app.keyboards.firstMatch.waitForExistence(timeout: 10) { q.tap(); sleep(2) }; app.typeText("青灯读到")
        let hit = app.buttons.matching(identifier: "搜到的").firstMatch; XCTAssertTrue(hit.waitForExistence(timeout: 90), "没搜到"); hit.tap(); sleep(5); right("翻到靠后"); XCTAssertTrue(book("雪夜青灯读到此处").exists, "翻到的不是那一句"); shot("d1-靠后")
        for n in 1...9 { swipe(at(0.5, 0.78), at(0.5, n % 3 == 0 ? 0.55 : 0.22)); right("滑停\(n)"); if n % 3 == 0 { shot("d2-滑停\(n)") } }
        for n in 1...3 { swipe(at(0.5, 0.25), at(0.5, 0.75)); right("往回\(n)") }
        // 点一下选中：重摆以后还是对的字，拷出去的是原文
        for y in [0.42, 0.45, 0.5, 0.36] { at(0.4, y).tap(); if item("整句").waitForExistence(timeout: 6) { break } }; shot("d3-选中"); right("选中");      // 碰巧点在两段中间的空白上，就换一处点
         if choose("整句") { sleep(1) }; if choose("拷贝") { sleep(1); let got = copied(); print("乱码 拷出来", got); XCTAssertGreaterThan(got.count, 1); XCTAssertTrue(text.contains(got.trimmingCharacters(in: .whitespacesAndNewlines)), "拷出来的不是原文 \(got.prefix(30))") } else { XCTFail("没有拷贝") }
        right("拷完"); app.terminate()
        app.launchArguments = ["-fakeAI"]; app.launch(); back("沉浸阅读"); sleep(6); right("重开"); shot("d4-重开"); swipe(at(0.5, 0.78), at(0.5, 0.3)); right("重开再滑"); shot("d5-重开再滑")
    }

    /// 三家体：选了就出三角形，拖着红点纸上的字跟着变；三个角、正中、四种样子、金的墨的都看一眼；重开还记得
    func testSanjia() {
        let tri = app.descendants(matching: .any).matching(identifier: "三角").firstMatch
        func open(_ f: String) {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "z-草书.txt"]; app.launch()
            XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
            app.buttons["宇宙"].tap(); sleep(2); app.buttons["样子-\(f)"].tap(); sleep(2); app.buttons["字路-楷书"].tap(); sleep(1); find(app.buttons["字体-sanjia"], "字体-"); app.buttons["字体-sanjia"].tap(); XCTAssertTrue(tri.waitForExistence(timeout: 20), "没出三角形"); sleep(2)
        }
        func spot(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { tri.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        /// 纸上那一截的样子：每个字换没换形，比图就知道
        func look() -> Data { app.screenshot().image.cgImage!.cropping(to: CGRect(x: 0, y: 300, width: 1000, height: 900)).flatMap { UIImage(cgImage: $0).pngData() } ?? Data() }
        open("page"); XCTAssertEqual(tri.value as? String, "王 34，颜 33，赵 33"); shot("j0-正中"); var seen = [look()]
        for (n, v) in [("王", "王 100，颜 0，赵 0"), ("颜", "王 0，颜 100，赵 0"), ("赵", "王 0，颜 0，赵 100")] { app.buttons["角-\(n)"].tap(); sleep(3); XCTAssertEqual(tri.value as? String, v); shot("j1-\(n)"); let l = look(); XCTAssertFalse(seen.contains(l), "字没变 \(n)"); seen.append(l) }
        spot(0.5, 0.6).press(forDuration: 0.1, thenDragTo: spot(0.3, 0.75), withVelocity: 120, thenHoldForDuration: 1); sleep(2); let v = tri.value as? String ?? ""; print("三家 拖到", v, "每步毫秒", probe.last ?? ""); shot("j2-拖过"); XCTAssertFalse(seen.contains(look()), "拖了字没变")
        spot(0.5, 0.6).press(forDuration: 0.1, thenDragTo: spot(1.6, 0.9), withVelocity: 200, thenHoldForDuration: 0.3); sleep(2); print("三家 拖到外面", tri.value ?? ""); shot("j2-拖到外面")
        for _ in 0..<3 { spot(0.5, 0.2).press(forDuration: 0.05, thenDragTo: spot(0.2, 0.9), withVelocity: 60, thenHoldForDuration: 0); spot(0.2, 0.9).press(forDuration: 0.05, thenDragTo: spot(0.8, 0.9), withVelocity: 60, thenHoldForDuration: 0) }; sleep(3); print("三家 拖了很久 每步毫秒", probe.last ?? ""); shot("j2-拖了很久")
        app.buttons["角-颜"].tap(); sleep(1); app.buttons["三角-记下这一处"].tap(); sleep(1); app.buttons["三角-回正中"].tap(); sleep(1); XCTAssertEqual(tri.value as? String, "王 34，颜 33，赵 33"); app.buttons["记着的"].firstMatch.tap(); sleep(2); XCTAssertEqual(tri.value as? String, "王 0，颜 100，赵 0"); shot("j3-记着的")
        app.buttons["三角-好了"].tap(); sleep(2); shot("j4-字那一屏"); XCTAssertTrue(app.buttons["好了"].isHittable, "「就这样」跑到屏幕外面了"); app.buttons["出处全文"].tap(); sleep(1); shot("j4-出处全文"); XCTAssertTrue(app.buttons["好了"].isHittable); app.buttons["出处全文"].tap(); sleep(1); XCTAssertTrue(app.buttons["取字"].exists); XCTAssertTrue(app.staticTexts["字体出处"].label.contains("1989.363.30")); XCTAssertTrue(app.staticTexts["字体出处"].label.contains("CC BY 4.0"))
        for s in ["molten", "ink", "engraved-gold", "couched", "diamond"] { find(app.buttons["字材-\(s)"], "字材-"); app.buttons["字材-\(s)"].tap(); sleep(1); app.buttons["好了"].tap(); sleep(s == "diamond" ? 18 : 12); shot("j5-\(s)"); app.buttons["宇宙"].tap(); sleep(2) }
        app.buttons["取字"].tap(); sleep(1); XCTAssertEqual(tri.value as? String, "王 0，颜 100，赵 0"); spot(0.5, 0.5).press(forDuration: 0.1, thenDragTo: spot(0.5, 0.15), withVelocity: 150, thenHoldForDuration: 0.5); sleep(14); let last = tri.value as? String; shot("j5-钻石拖过"); app.buttons["三角-好了"].tap(); sleep(1); app.buttons["好了"].tap(); sleep(3)
        app.terminate(); app.launchArguments = ["-fakeAI"]; app.launch(); back("升级"); sleep(4); app.buttons["宇宙"].tap(); sleep(2); app.buttons["取字"].tap(); sleep(1); XCTAssertEqual(tri.value as? String, last, "没记住")
        for f in ["scroll", "sutra", "bound"] { open(f); app.buttons["三角-好了"].tap(); sleep(1); app.buttons["好了"].tap(); sleep(7); shot("j6-\(f)") }
    }

    private func don(_ ids: String...) { app.buttons["宇宙"].tap(); if !app.buttons[ids[0]].waitForExistence(timeout: 12), app.buttons["宇宙"].isHittable { app.buttons["宇宙"].tap(); _ = app.buttons[ids[0]].waitForExistence(timeout: 12) }; sleep(1); for i in ids { app.buttons[i].tap(); sleep(2); if i.hasPrefix("主题-") { if !app.buttons["好了"].waitForExistence(timeout: 12) { print("乱码 面板没回来", i, probe); shot("x-面板没回来"); XCTFail("换了 " + i + "，面板没回来") }; sleep(1) } } }
    private func doff() { app.buttons["好了"].tap(); sleep(2) }
    private func unbox() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "x-连着读.txt"]; app.launch()
        XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
    }
    /// 黄金主题：素和漆、三种底；字和纸在主题里另挑；换回纸和原来一模一样，重开也是
    func testGold() {
        unbox()
        shot("g0-纸")
        don("主题-黄金", "金-su"); shot("g1-素-面板"); doff(); XCTAssertEqual(probe[3], "su"); shot("g1-素"); swipe(at(0.5, 0.7), at(0.5, 0.4)); sleep(2); shot("g1-素-滑过")
        tap(app.frame.midX, app.frame.height * 0.45); sleep(2); shot("g1-素-选中"); at(0.5, 0.1).tap(); sleep(1); pen(app.frame.midX, app.frame.height * 0.45); _ = app.keyboards.firstMatch.waitForExistence(timeout: 20); app.typeText("月光"); sleep(3); shot("g1-素-写"); at(0.5, 0.16).tap(); sleep(3)
        don("金-qi"); shot("g2-漆-面板"); doff(); XCTAssertEqual(probe[3], "qi"); shot("g2-漆"); app.buttons["目录"].tap(); sleep(2); shot("g2-漆-目录"); app.buttons["合上"].tap(); sleep(2)
        for _ in 0..<3 { swipe(at(0.5, 0.35), at(0.5, 0.8)); sleep(1) }; sleep(4); shot("g2-漆-题目")
        app.buttons["沉浸阅读"].tap(); sleep(4); shot("g2-漆-沉浸"); app.buttons["离开沉浸阅读"].tap(); sleep(3)
        for g in ["white", "black"] { don("底-" + g); doff(); XCTAssertEqual(probe[3], g); shot("g3-漆-\(g)"); don("金-su"); doff(); shot("g3-素-\(g)"); don("金-qi"); doff() }
    }

    /// 字和纸在主题里另挑；换回纸和原来一模一样，重开也是；四种样子都穿得上
    func testGoldBack() {
        unbox(); let was = (probe[2], probe[3]); don("主题-黄金", "金-qi")
        // 在主题里另挑一款字，换回纸，再穿上还记得
        app.buttons["字路-楷书"].tap(); sleep(2); find(app.buttons["字体-kai"], "字体-"); app.buttons["字体-kai"].tap(); sleep(2); doff(); XCTAssertEqual(probe[2], "kai")
        don("主题-纸"); doff(); XCTAssertEqual(probe[2], was.0); XCTAssertEqual(probe[3], was.1); shot("g4-换回纸")
        don("主题-黄金"); doff(); XCTAssertEqual(probe[2], "kai"); XCTAssertEqual(probe[3], "qi"); sleep(2)
        app.terminate(); app.launchArguments = ["-fakeAI"]; app.launch(); XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(5); XCTAssertEqual(probe[3], "qi"); shot("g5-重开")
        don("主题-纸"); doff(); XCTAssertEqual(probe[2], was.0); XCTAssertEqual(probe[3], was.1)
        for f in ["scroll", "sutra", "bound"] { don("样子-" + f, "主题-黄金", "金-su"); doff(); shot("g6-素-" + f); don("金-qi"); doff(); shot("g6-漆-" + f); don("主题-纸"); doff(); shot("g6-纸-" + f) }
        // 看全部：两面都看一眼
        for f in ["su", "qi"] { don("主题-黄金", "金-" + f); doff(); app.buttons["看全部"].tap(); sleep(4); shot("g7-看全部-" + f); app.buttons["回到刚才"].tap(); sleep(3) }
    }

    // MARK: 玻璃主题

    private func more(_ n: String) { app.buttons["更多"].tap(); sleep(2); app.buttons[n].tap(); sleep(3) }
    /// 工具栏收着的时候，往回滑一点就出来
    private func bar() { if !app.buttons["宇宙"].isHittable { swipe(at(0.5, 0.35), at(0.5, 0.5)); sleep(3) } }

    /// 玻璃主题：书页和夜光、三种底、每一种面板都看一眼；按钮按下去不漏到纸上
    func testPane() {
        unbox(); let form = probe[8]
        don("主题-玻璃", "璃-page"); shot("v1-书页-面板"); doff(); XCTAssertEqual(probe[3], "white"); XCTAssertEqual(probe[8], form, "换主题换了排法"); shot("v1-书页")
        // 往后滑收起来，页码落下去；往回滑、点空白都回得来
        swipe(at(0.5, 0.7), at(0.5, 0.3)); sleep(4); shot("v1-书页-滑过"); XCTAssertFalse(app.buttons["宇宙"].isHittable, "工具栏没收"); bar(); XCTAssertTrue(app.buttons["宇宙"].isHittable, "工具栏没回来"); shot("v1-书页-回来")
        tap(app.frame.midX, app.frame.height * 0.45); sleep(3); shot("v1-书页-选中"); at(0.5, 0.1).tap(); sleep(2)
        app.buttons["升级"].tap(); sleep(3); shot("v1-书页-升级"); at(0.5, 0.12).tap(); sleep(2)
        hold(app.frame.midX, app.frame.height * 0.4); _ = app.keyboards.firstMatch.waitForExistence(timeout: 20); sleep(2); shot("v1-书页-批注"); at(0.5, 0.1).tap(); sleep(3)
        pen(app.frame.midX, app.frame.height * 0.45); _ = app.keyboards.firstMatch.waitForExistence(timeout: 20); app.typeText("月光"); sleep(3); shot("v1-书页-写"); XCTAssertTrue(app.buttons["写好了"].exists); app.buttons["写好了"].tap(); sleep(3); XCTAssertEqual(probe[1], "r"); XCTAssertFalse(app.keyboards.firstMatch.exists)
        bar(); app.buttons["目录"].tap(); sleep(3); shot("v1-书页-目录"); app.buttons["合上"].tap(); sleep(3); XCTAssertEqual(probe[1], "r")
        app.buttons["更多"].tap(); sleep(2); shot("v1-书页-更多"); app.buttons["搜全书"].tap(); sleep(4); shot("v1-书页-搜"); app.buttons["合上"].tap(); sleep(3)
        // 夜光
        bar(); don("璃-dusk"); shot("v2-夜光-面板"); doff(); XCTAssertEqual(probe[3], "dusk"); XCTAssertEqual(probe[8], form); shot("v2-夜光"); swipe(at(0.5, 0.7), at(0.5, 0.45)); sleep(3); shot("v2-夜光-滑过"); bar()
        for _ in 0..<3 { swipe(at(0.5, 0.35), at(0.5, 0.8)); sleep(1) }; sleep(3); shot("v2-夜光-题目")
        more("沉浸阅读"); shot("v2-夜光-沉浸"); app.buttons["离开沉浸阅读"].press(forDuration: 1.2); sleep(2); shot("v2-夜光-沉浸-菜单"); at(0.5, 0.2).tap(); sleep(2); app.buttons["离开沉浸阅读"].tap(); sleep(3); XCTAssertTrue(app.buttons["宇宙"].isHittable, "没出沉浸")
        app.buttons["看全部"].tap(); sleep(4); shot("v2-夜光-看全部"); XCTAssertTrue(app.buttons["放一本书"].exists); app.buttons["回到刚才"].tap(); sleep(3)
        for g in ["white", "black"] { bar(); don("底-" + g); doff(); XCTAssertEqual(probe[3], g); shot("v3-夜光-\(g)"); bar(); don("璃-page"); doff(); shot("v3-书页-\(g)"); bar(); don("璃-dusk"); doff() }
    }

    /// 手机换深浅。XCUIDevice 的那个开关在模拟器上不起作用，留张条子请外面换
    private func system(dark: Bool) { FileManager.default.createFile(atPath: "/tmp/word-look-" + (dark ? "dark" : "light"), contents: nil); sleep(7) }

    /// 从玻璃换回纸一模一样；和黄金各记各的；重开还穿着；四种样子都穿得上；停住了不再画
    func testPaneBack() {
        system(dark: false)
        unbox(); let was = (probe[2], probe[3]); shot("w0-纸"); don("主题-玻璃", "璃-dusk"); doff(); XCTAssertEqual(probe[3], "dusk")
        sleep(5); let f = probe[0]; sleep(10); XCTAssertEqual(probe[0], f, "停住了还在画")
        bar(); don("字路-楷书"); find(app.buttons["字体-kai"], "字体-"); app.buttons["字体-kai"].tap(); sleep(2); doff(); XCTAssertEqual(probe[2], "kai")
        bar(); don("主题-黄金", "金-qi"); doff(); XCTAssertEqual(probe[2], "duobao"); XCTAssertEqual(probe[3], "qi"); shot("w1-换成黄金")
        don("主题-玻璃"); doff(); XCTAssertEqual(probe[2], "kai"); XCTAssertEqual(probe[3], "dusk")
        app.terminate(); app.launchArguments = ["-fakeAI"]; app.launch(); XCTAssertTrue(app.buttons["看全部"].waitForExistence(timeout: 60)); sleep(5); XCTAssertEqual(probe[3], "dusk"); shot("w2-重开")
        bar(); don("主题-纸"); doff(); XCTAssertEqual(probe[2], was.0); XCTAssertEqual(probe[3], was.1); shot("w3-换回纸")
        for f in ["scroll", "sutra", "bound"] { don("样子-" + f, "主题-玻璃", "璃-page"); doff(); XCTAssertEqual(probe[3], "white", "系统是浅的，书页却是黑的"); sleep(3); shot("w4-书页-" + f); bar(); don("璃-dusk"); doff(); sleep(3); shot("w4-夜光-" + f); bar(); don("主题-纸"); doff() }
        // 系统自己换深浅：跟着换面，读到的地方和排的方向都不动
        don("样子-page", "主题-玻璃", "璃-auto"); doff(); swipe(at(0.5, 0.7), at(0.5, 0.3)); sleep(4); let at = (probe[8], topLine())
        system(dark: true); XCTAssertEqual(probe[3], "dusk", "没跟着系统变深"); XCTAssertEqual(probe[8], at.0); XCTAssertEqual(topLine(), at.1, "换了深浅，挪了地方"); shot("w5-系统变深")
        system(dark: false); XCTAssertEqual(probe[3], "white", "没跟着系统变浅"); XCTAssertEqual(probe[8], at.0); XCTAssertEqual(topLine(), at.1, "换了深浅，挪了地方"); shot("w5-系统变浅")
    }

    // MARK: 批注长成文章

    private var quotes: [XCUIElement] { app.descendants(matching: .any).matching(identifier: "原句").allElementsBoundByIndex }
    /// 纸上几张纸条，照先后
    private var order: [String] { quotes.map { String($0.label.filter { $0.isLetter }.prefix(8)) } }
    /// 按住第 y 处的一句，批一句
    private func gloss(_ x: CGFloat, _ y: CGFloat, _ t: String) {
        hold(x, y); XCTAssertTrue(slip.waitForExistence(timeout: 10), "没有批注的纸条 \(probe)"); if !app.keyboards.firstMatch.waitForExistence(timeout: 45) { shot("s0-没有键盘"); slip.tap(); _ = app.keyboards.firstMatch.waitForExistence(timeout: 20) }; sleep(2)
        for _ in 0..<3 where !((slip.value as? String)?.contains(t) ?? false) { app.typeText(t); sleep(2) }
    }

    /// 从一句开始；圈几条去写；写着再取；点出处回原处再回来；按住挪、揭；关掉再开都在
    func testEssay() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "x-连着读.txt"]; app.launch()
        XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
        app.buttons["宇宙"].tap(); sleep(2); app.buttons["样子-page"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(3)
        app.buttons["沉浸阅读"].tap(); sleep(6); let w = app.frame.width, h = app.frame.height, home = probe[5]
        // 第一条：批完直接接着写
        gloss(w / 2, h * 0.34, "这句好"); shot("s0-接着写"); XCTAssertTrue(app.buttons["接着写"].exists); app.buttons["接着写"].tap(); usleep(500_000); shot("s1-飞过去"); sleep(4)
        until(1) { $0 == "w" }; XCTAssertEqual(probe[1], "w", "没有接着写 \(probe)"); XCTAssertEqual(quotes.count, 1); XCTAssertNotEqual(probe[5], home); let first = order.first ?? ""
        app.typeText("，再想一想"); sleep(2); XCTAssertTrue(book("这句好，再想一想").exists, "没接在批注后面"); shot("s2-写着"); XCTAssertTrue(app.buttons["再取一条"].exists)
        // 点原句是写在它下面，不是走
        let q = quotes[0].frame; pen(q.midX, q.minY + 10); sleep(2); XCTAssertEqual(quotes.count, 1); XCTAssertEqual(probe[1], "w")
        // 点出处回原处；回文章还在老地方
        let was = probe[5]; app.descendants(matching: .any).matching(identifier: "出处").firstMatch.tap(); sleep(3); shot("s3-原处"); XCTAssertEqual(probe[5], home, "没回到书里 \(probe)"); XCTAssertTrue(app.buttons["回文章"].exists)
        app.buttons["回文章"].tap(); sleep(3); XCTAssertEqual(probe[5], was); XCTAssertEqual(order.first, first); print("文章 一条", order, probe)
        // 书里再批三条，收拢里圈：先圈的在前
        app.descendants(matching: .any).matching(identifier: "出处").firstMatch.tap(); sleep(3); swipe(at(0.5, 0.35), at(0.5, 0.7)); sleep(2); if app.buttons["回文章"].exists { app.buttons["回文章"].tap(); sleep(3) }
        go(Int(home) ?? 0); app.buttons["沉浸阅读"].tap(); sleep(5)
        for (i, y) in [0.5, 0.66, 0.82].enumerated() { gloss(w / 2, h * y, "批\(["甲", "乙", "丙"][i])"); XCTAssertTrue(app.buttons["放进去"].exists); app.buttons["批注-好了"].exists ? app.buttons["批注-好了"].tap() : app.buttons["好了"].tap(); sleep(3) }
        app.buttons["离开沉浸阅读"].tap(); sleep(3); app.buttons["目录"].tap(); sleep(2); app.buttons["分页-收拢"].tap(); sleep(3); shot("s4-收拢"); XCTAssertTrue(app.buttons["写进了"].exists, "没说写进了哪一篇")
        let rings = app.buttons.matching(identifier: "圈"); print("圈", rings.count); XCTAssertGreaterThanOrEqual(rings.count, 3)
        for i in [2, 0, 1] { rings.element(boundBy: i).tap(); usleep(700_000) }
        XCTAssertEqual([0, 1, 2].map { rings.element(boundBy: $0).value as? String }, ["二", "三", "一"]); shot("s5-圈好了")
        app.buttons["新起一篇"].tap(); sleep(6); shot("s6-三条"); print("文章 三条", order, probe); swipe(at(0.5, 0.3), at(0.5, 0.42)); sleep(4)
        XCTAssertGreaterThanOrEqual(quotes.count, 2, "\(order)"); until(1) { $0 == "r" }
        // 按住第一张往下拖一格，换了先后
        for _ in 0..<3 where Int(probe[9].filter { $0.isNumber || $0 == "-" }) ?? 0 > 0 { swipe(at(0.5, 0.3), at(0.5, 0.8)); sleep(2) }
        var before = order; let a = quotes[0].frame, o = app.coordinate(withNormalizedOffset: .zero)
        o.withOffset(CGVector(dx: a.midX, dy: a.midY)).press(forDuration: 0.9, thenDragTo: o.withOffset(CGVector(dx: a.midX, dy: a.midY + 90)), withVelocity: 120, thenHoldForDuration: 0.6); sleep(3); print("挪", before, order); shot("s7-挪过")
        XCTAssertEqual(order.prefix(2).map { $0 }, [before[1], before[0]], "没挪成"); XCTAssertEqual(quotes.count, before.count)
        // 按住不动再松手，什么都不变
        before = order; let b = quotes[1].frame; o.withOffset(CGVector(dx: b.midX, dy: b.midY)).press(forDuration: 1.2); sleep(3); XCTAssertEqual(order, before, "没动也变了")
        // 拖到底下揭下来，字还在
        let c = quotes[0].frame, n = quotes.count; o.withOffset(CGVector(dx: c.midX, dy: c.midY)).press(forDuration: 0.9, thenDragTo: at(0.5, 0.95), withVelocity: 300, thenHoldForDuration: 0.8); sleep(3); shot("s8-揭了"); print("揭", before, order)
        XCTAssertEqual(quotes.count, n - 1, "没揭下来"); for t in ["批甲", "批乙", "这句好"] { XCTAssertTrue(book(t).exists, "字没了 " + t) }
        // 再取一条：揭下来的能再取
        app.buttons["再取一条"].tap(); sleep(4); shot("s9-再取一条"); XCTAssertTrue(app.buttons["可取的"].firstMatch.exists)
        app.buttons.matching(identifier: "可取的").element(boundBy: 0).tap(); sleep(5); XCTAssertFalse(app.buttons["合上"].exists); XCTAssertEqual(quotes.count, n, "没取过来 \(order)"); XCTAssertEqual(probe[1], "w"); shot("s10-取来了")
        swipe(at(0.5, 0.3), at(0.5, 0.36)); sleep(4)
        // 题目：点了就写，回车到正文
        for _ in 0..<4 where Int(probe[9].filter { $0.isNumber || $0 == "-" }) ?? 0 > 0 { swipe(at(0.5, 0.3), at(0.5, 0.8)); sleep(2) }
        // 别的卷子的题目在屏幕外头，要点的是眼前这一个
        let heads = app.descendants(matching: .any).matching(identifier: "title").allElementsBoundByIndex.map(\.frame); print("文章 题目们", heads, probe); let t = heads.first { $0.midX > 0 && $0.midX < w && $0.midY > 40 && $0.midY < h } ?? .zero; XCTAssertNotEqual(t, .zero, "眼前没有题目"); pen(t.midX, t.midY); usleep(600_000); shot("s10-点了题目"); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20), "点两下题目没起键盘 \(t) \(probe)"); sleep(2); app.typeText("蚊子和鹤"); let named = title("蚊子和鹤").waitForExistence(timeout: 15); if !named { shot("s10-题目没写上") }; XCTAssertTrue(named, "题目没写上 \(t) \(probe)")
        app.typeText("\n"); sleep(2); app.typeText("开头"); let begun = book("开头").waitForExistence(timeout: 15); if !begun { shot("s10-开头没写上") }; XCTAssertTrue(begun, "回车没到正文 \(probe)"); XCTAssertFalse(title("开头").exists)
        swipe(at(0.5, 0.3), at(0.5, 0.36)); sleep(4)
        // 四种样子各拍一张；静着不画
        for f in ["scroll", "sutra", "bound", "page"] {
            app.buttons["宇宙"].tap(); sleep(2); app.buttons["样子-\(f)"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(5); shot("s11-\(f)")
            if f != "page" { swipe(at(0.25, 0.4), at(0.8, 0.4)); sleep(4); shot("s12-\(f)-往左"); XCTAssertGreaterThanOrEqual(quotes.count, 1); swipe(at(0.8, 0.4), at(0.2, 0.4)); sleep(3) }
        }
        sleep(6); let still = probe[0]; sleep(5); XCTAssertEqual(probe[0], still, "静着还在画")
        // 关掉再开，都在
        let kept = quotes.count; app.terminate(); app.launchArguments = ["-fakeAI"]; app.launch(); sleep(8); XCTAssertTrue(title("蚊子和鹤").exists, "\(probe)"); XCTAssertEqual(quotes.count, kept); shot("s13-再打开"); print("文章 走完", order, probe)
    }

    /// 琉璃连着化开：从头放到读完，不许退出去，也不许越占越多；停住以后不再换画面
    func testGlass() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI"]; app.launch(); XCTAssertTrue(app.buttons["沉浸阅读"].waitForExistence(timeout: 60)); sleep(3); app.buttons["沉浸阅读"].tap(); sleep(3); app.buttons["空灵模式"].tap()
        let air = app.otherElements["空灵"]; XCTAssertTrue(air.waitForExistence(timeout: 20))
        func v() -> [String] { (air.value as? String ?? "").components(separatedBy: "|") }
        app.buttons["质感和读法"].tap(); sleep(1); app.buttons["质感-琉璃"].tap(); sleep(1); app.buttons["空灵-收起"].tap(); sleep(4)
        let t0 = Date(); var top = 0, most = 0, first = 0
        for k in 0..<150 {
            XCTAssertEqual(app.state, .runningForeground, "退出去了，放了 \(Int(Date().timeIntervalSince(t0))) 秒"); guard app.state == .runningForeground else { return }
            let x = v(); guard x.count > 5 else { continue }; let m = Int(x[5]) ?? 0; if k == 3 { first = m }; top = max(top, m); most = max(most, Int(x[4]) ?? 0)
            if k % 4 == 0 || k < 12 { print("琉璃", Int(Date().timeIntervalSince(t0)), "秒", x) }; if k % 12 == 6 { shot("h-琉璃-\(k)") }
            if x[2] == "end" { break }; sleep(2)
        }
        print("琉璃 放完", v(), "开头", first, "最多", top, "同时几个字", most); XCTAssertEqual(v()[safe: 2] ?? "", "end"); XCTAssertLessThan(top, first + 220, "越占越多")
        sleep(6); let a = v(); sleep(5); XCTAssertEqual(v()[safe: 3], a[safe: 3], "读完了还在画"); shot("h-琉璃-读完")
        app.buttons["回到书里"].tap(); sleep(3); XCTAssertTrue(app.buttons["离开沉浸阅读"].exists); app.buttons["离开沉浸阅读"].tap(); sleep(2); XCTAssertTrue(app.buttons["沉浸阅读"].exists, "出不来")
    }

    /// 目录里的按钮点一下字就变，纸条跟着收走：原来那块地方什么都不能留下，不挡「沉」，也不替人按
    func testStuck() {
        var bad: [String] = []
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-plain", "-book", Self.books + "y-繁體.epub"]; app.launch()
        XCTAssertTrue(app.buttons["看成简体"].waitForExistence(timeout: 90)); sleep(1)
        (app.buttons["放进去"].exists ? app.buttons["放进去"] : app.buttons["排好放进去"]).tap(); sleep(4)
        // 眼前这几段里有没有繁体字：翻到哪一段都认得出
        func old() -> Bool { let t = app.staticTexts.matching(identifier: "print").allElementsBoundByIndex.map(\.label).joined(); return "書來說經轉還讀聽後話頭號與".contains { t.contains($0) } }
        let seal = app.buttons["离开沉浸阅读"]
        func enter() { app.buttons["沉浸阅读"].tap(); sleep(3); XCTAssertTrue(seal.waitForExistence(timeout: 10)) }
        func leave(_ w: String) {
            let f = seal.frame, was = old(); tap(f.midX, f.midY); sleep(2)
            if old() != was { bad.append(w + "：点「沉」切了繁简"); shot("k-切了-\(bad.count)") }
            guard seal.exists else { return }
            bad.append(w + "：点「沉」出不来"); shot("k-出不来-\(bad.count)")
            app.terminate(); app.launchArguments = ["-fakeAI", "-plain"]; app.launch(); XCTAssertTrue(seal.waitForExistence(timeout: 60)); sleep(4); seal.tap(); sleep(2)
            XCTAssertFalse(seal.exists, "重开也出不来")
        }
        for f in ["page", "scroll", "bound"] {
            app.buttons["宇宙"].tap(); sleep(2); app.buttons["样子-\(f)"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(3)
            for n in 0..<2 {
                let w = "\(f) 第\(n + 1)遍", was = old()
                app.buttons["目录"].tap(); sleep(2)
                let b = app.buttons["看回繁体"].exists ? app.buttons["看回繁体"] : app.buttons["繁体看成简体"], r = b.frame; print("繁简按钮", w, r)
                b.tap(); sleep(3); print("步", w, "切过", probe); if old() == was { bad.append(w + "：繁简没换"); shot("k-没换-\(bad.count)") }
                enter(); if f != "page" { let turn = app.buttons[n == 1 ? "横排" : "竖排"]; if turn.exists { turn.tap(); sleep(3) } }          // 头一遍竖着，第二遍横过来
                print("沉在", w, seal.frame, probe); if n == 0 { shot("k0-\(f)-沉浸") }
                leave(w); print("步", w, "出来", probe)
                // 再进去，在按钮原来的地方点几下：只许当成点纸
                enter()
                for x in [0.12, 0.4, 0.66] {
                    let p = CGPoint(x: r.minX + r.width * x, y: r.midY)
                    if ["空白模式", "空灵模式", "横排", "竖排", "离开沉浸阅读"].contains(where: { app.buttons[$0].exists && app.buttons[$0].frame.insetBy(dx: -4, dy: -4).contains(p) }) { continue }          // 那里现在是另一方印
                    let was = old(); tap(p.x, p.y); sleep(2)
                    if old() != was { bad.append(w + "：原来的地方 \(x) 还在切繁简") }
                    if slip.exists { tap(app.frame.midX, app.frame.height * 0.3); sleep(2) }
                }
                print("步", w, "点过纸", probe); leave(w + " 点过纸"); print("步", w, "又出来", probe)
            }
        }
        shot("k1-走完")
        // 点了「取下这本书」又合上：原来的地方再点一下，书还在
        app.buttons["目录"].tap(); sleep(2); let t = app.buttons["取下这本书"].frame; app.buttons["取下这本书"].tap(); sleep(1)
        XCTAssertTrue(app.buttons["真的取下"].exists); app.buttons["合上"].tap(); sleep(2)
        enter(); tap(t.midX, t.midY); sleep(3); shot("k2-取下又合上")
        if !book("月亮照").exists && !book("乾坤").exists { bad.append("合上以后，点原来的地方把书取下了") }
        XCTAssertEqual(bad, [])
    }

    /// 长按就出批注：屏幕上中下、横排竖排、按得长按得短、切过繁简、连着滑过两章、重开以后，都一样
    func testTap() {
        var bad: [String] = []
        // 点这里，纸条该出来；出来就收掉
        func poke(_ w: String, _ y: CGFloat, _ hold: TimeInterval = 0.8) {
            let c = at(0.5, y), was = probe; c.press(forDuration: hold); let ok = slip.waitForExistence(timeout: 6)
            if !ok { bad.append(w + " 点 \(y) 按 \(hold)"); print("没出批注", w, y, hold, was, probe); shot("t-没出-\(bad.count)"); if probe[1] == "w" { swipe(at(0.5, 0.35), at(0.5, 0.3)); sleep(3) }; return }
            if app.buttons["好了"].exists { app.buttons["好了"].tap() } else { at(0.5, 0.2).tap() }; sleep(2); if slip.exists { at(0.5, 0.2).tap(); sleep(2) }
        }
        func all(_ w: String) { for y in [0.22, 0.5, 0.78] { poke(w, y) }; for d in [0.6, 1.4] { poke(w, 0.5, d) } }
        func enter() { app.buttons["沉浸阅读"].tap(); sleep(3); XCTAssertTrue(app.buttons["离开沉浸阅读"].waitForExistence(timeout: 10)) }
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-plain", "-book", Self.books + "x-连着读.txt"]; app.launch()
        XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4)
        if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
        app.buttons["宇宙"].tap(); sleep(2); app.buttons["样子-scroll"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(3)
        enter(); if app.buttons["竖排"].exists { app.buttons["竖排"].tap(); sleep(3) }; swipe(at(0.3, 0.5), at(0.7, 0.5)); sleep(3); all("竖排")
        app.buttons["横排"].tap(); sleep(3); swipe(at(0.5, 0.7), at(0.5, 0.35)); sleep(3); all("横排"); shot("t0-横排")
        // 连着滑过两章
        for _ in 0..<40 where (Int(probe[11].filter { $0.isNumber || $0 == "-" }) ?? 0) < 2 { swipe(at(0.5, 0.85), at(0.5, 0.15)); sleep(1) }; sleep(3); print("滑到", probe); all("滑过两章"); shot("t1-滑过两章")
        // 杀掉重开，什么都不动就点
        app.terminate(); app.launchArguments = ["-fakeAI", "-plain"]; app.launch(); back("离开沉浸阅读"); sleep(5); all("重开")
        // 繁体的书，切过繁简
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-plain", "-book", Self.books + "y-繁體.epub"]; app.launch(); XCTAssertTrue(app.buttons["看成简体"].waitForExistence(timeout: 90)); sleep(1)
        (app.buttons["放进去"].exists ? app.buttons["放进去"] : app.buttons["排好放进去"]).tap(); sleep(4)
        for n in 0..<2 {
            app.buttons["目录"].tap(); sleep(2); (app.buttons["看回繁体"].exists ? app.buttons["看回繁体"] : app.buttons["繁体看成简体"]).tap(); sleep(3)
            enter(); for y in [0.22, 0.5, 0.78] { poke("切繁简 \(n)", y) }; app.buttons["离开沉浸阅读"].tap(); sleep(2)
        }
        XCTAssertEqual(bad, [])
    }

    /// 手势：点一下选中一个词，两头有把手，菜单能扩到整句整段；长按批注，按着拖圈一截；点两下落笔。
    /// 横排竖排、平时和沉浸，各走一遍；再加自己写的字
    func testHands() {
        func seen(_ w: String) { XCTAssertTrue(item("翻译").waitForExistence(timeout: 6), "没出菜单 " + w); XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "把手-头").firstMatch.exists, "没有把手 " + w) }
        func gone() -> Bool { for _ in 0..<6 { if !item("翻译").exists, !app.descendants(matching: .any).matching(identifier: "把手-头").firstMatch.exists { return true }; sleep(1) }; return false }
        func grip(_ e: Bool) -> XCUICoordinate { app.descendants(matching: .any).matching(identifier: e ? "把手-尾" : "把手-头").firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }
        for f in ["page", "scroll"] { for calm in [false, true] {
            let w = (f == "page" ? "横排" : "竖排") + (calm ? "-沉浸" : "-平时"), flat = f == "page"
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-world", "duobao", "paper-new", f]; app.launch(); XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(6)
            if calm { app.buttons["沉浸阅读"].tap(); sleep(4) }
            let b = book("元丰六年").frame, p = flat ? CGPoint(x: b.minX + 150, y: b.minY + 20) : CGPoint(x: b.maxX - 18, y: b.minY + 90), old = book("元丰六年").label
            // 点一下：选中，不起键盘；点别处收起
            tap(p.x, p.y); seen(w); shot("u-\(w)-1-选中"); XCTAssertFalse(app.keyboards.firstMatch.exists); XCTAssertEqual(probe[1], "r")
            at(0.5, 0.16).tap(); XCTAssertTrue(gone(), "没收起来 " + w)
            // 整句、拖把手、拷贝
            tap(p.x, p.y); seen(w); XCTAssertTrue(choose("整句"), w); sleep(1); shot("u-\(w)-2-整句"); grip(true).press(forDuration: 0.1, thenDragTo: grip(true).withOffset(flat ? CGVector(dx: -60, dy: 0) : CGVector(dx: 0, dy: -60)), withVelocity: 120, thenHoldForDuration: 0.2); sleep(2); shot("u-\(w)-3-拖过把手"); XCTAssertTrue(choose("拷贝"), w); XCTAssertTrue(gone())
            // 请 AI 改的那一排还在
            tap(p.x, p.y); seen(w); XCTAssertTrue(choose("升级"), w); XCTAssertTrue(app.buttons["白话"].waitForExistence(timeout: 5), "没有升级的那一排 " + w); shot("u-\(w)-4-升级"); at(0.5, 0.16).tap(); XCTAssertTrue(gone())
            // 长按：批这一句；按着拖，圈一截再批
            hold(p.x, p.y); XCTAssertTrue(slip.waitForExistence(timeout: 8), "长按没出批注 " + w); _ = app.keyboards.firstMatch.waitForExistence(timeout: 15); sleep(1); app.typeText("记一笔"); sleep(2); shot("u-\(w)-5-批注"); app.buttons["好了"].tap(); sleep(2); XCTAssertTrue(mark("记一笔").exists, "没有记号 " + w); XCTAssertEqual(book("元丰六年").label, old, "批注动了原文")
            hold(p.x, p.y); XCTAssertTrue(slip.waitForExistence(timeout: 8)); XCTAssertTrue(app.buttons["删掉"].exists, "没翻出原来写的"); app.buttons["删掉"].tap(); sleep(2)
            let o = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y)); o.press(forDuration: 0.8, thenDragTo: o.withOffset(flat ? CGVector(dx: 70, dy: 0) : CGVector(dx: 0, dy: 70)), withVelocity: 120, thenHoldForDuration: 0.3); XCTAssertTrue(slip.waitForExistence(timeout: 8)); sleep(1); shot("u-\(w)-6-圈一截"); print("手势 圈的", w, app.staticTexts["批的哪一句"].label); XCTAssertLessThan(app.staticTexts["批的哪一句"].label.count, 9); app.buttons["好了"].tap(); sleep(2)
            // 点两下：落笔
            pen(p.x, p.y); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "点两下没落笔 " + w); XCTAssertFalse(item("翻译").exists, "落笔了还有菜单"); sleep(2); app.typeText("月光"); sleep(3); shot("u-\(w)-7-落笔"); XCTAssertEqual(probe[1], "w")
            // 写着的时候点别处：写完了，也不选字
            (flat ? at(0.5, 0.16) : at(0.85, 0.2)).tap(); sleep(2); until(1) { $0 == "r" }; XCTAssertEqual(probe[1], "r", "没写完 " + w); XCTAssertFalse(item("翻译").exists)
            // 自己写的字：一样点一下选中
            if !calm { let m = app.staticTexts.matching(identifier: "mine").firstMatch.frame; flat ? tap(m.minX + 14, m.midY) : tap(m.midX, m.minY + 14); seen(w + " 自己的字"); shot("u-\(w)-8-自己的字"); at(0.5, 0.16).tap(); XCTAssertTrue(gone()) }
        } }
        // 翻译、分享各开一次
        let b = book("元丰六年").frame; tap(b.maxX - 18, b.minY + 90); XCTAssertTrue(choose("翻译")); sleep(5); shot("u-翻译")
        // 用过旧版的，头一回打开说一声
        // 话只停十秒，打开就盯着看；测试机慢，没赶上就再开一次
        let told = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '手势换了'")).firstMatch
        func greeted(_ w: String) -> Bool {
            for k in 0..<4 {
                let t = Date(); app.terminate(); app.launchArguments = ["-fakeAI", "-greet"]; app.launch(); let up = Date().timeIntervalSince(t), ok = told.waitForExistence(timeout: 8)
                print("手势 换了", w, k, "打开用了", up, ok ? "看见了" : "没看见", probe); if ok { shot("u-换了手势-\(w)"); return true }
            }
            shot("u-换了手势-\(w)-没有"); return false
        }
        app.terminate(); app.launchArguments = ["-fakeAI"]; app.launch(); sleep(6); let out = app.buttons["离开沉浸阅读"]
        if !out.exists { app.buttons["沉浸阅读"].tap(); sleep(3) }; XCTAssertTrue(out.exists); XCTAssertTrue(greeted("沉浸"))
        sleep(12); XCTAssertFalse(told.exists, "说完了还留着"); out.tap(); sleep(3); XCTAssertTrue(greeted("平时"))
    }

    /// 横排的格线和边框：四种样子、三种底各一屏；松手停整行；换字号、开关线、横竖来回，还停在那个字；写字、图、英文、对照各看一眼
    func testRuled() {
        func grid() -> [String] { probe[19].components(separatedBy: ",") }
        func top() -> String { topLine(10, from: 100) }
        func open(_ f: String, _ more: [String] = []) {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + f] + more; app.launch()
            XCTAssertTrue(app.buttons["算了"].waitForExistence(timeout: 90)); sleep(1); (app.buttons["排好放进去"].exists ? app.buttons["排好放进去"] : app.buttons["放进去"]).tap(); sleep(4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
        }
        func panel(_ go: () -> Void) { unfold(go) }
        func still(_ s: String) { sleep(2); let g = grid(); print("格子", s, g, probe); XCTAssertEqual(g.count, 4, s); if g[0] == "bound" || g[0] == "sutra" { XCTAssertLessThanOrEqual(Int(g[2]) ?? 99, 2, "\(s) 没停在整行 \(g)") } }
        open("红楼梦-头两回.txt")
        for f in ["page", "scroll", "sutra", "bound"] {
            if f != "page" { panel { app.buttons["样子-\(f)"].tap(); sleep(2) } }
            for m in [f == "page" ? "paper-new" : f == "scroll" ? "paper-old" : f == "sutra" ? "indigo-gold" : "paper-book", "white", "black"] {
                panel { find(app.buttons["材质-\(m)"], "材质-"); app.buttons["材质-\(m)"].tap(); sleep(1) }
                app.buttons["沉浸阅读"].tap(); sleep(4); if app.buttons["横排"].exists { app.buttons["横排"].tap(); sleep(3) }
                still("\(f) \(m)"); shot("r-\(f)-\(m)")
                if m == "white" {
                    for v in 0..<3 { swipe(at(0.5, 0.7), at(0.5, v == 1 ? 0.62 : 0.3)); sleep(2); still("\(f) 滑 \(v)") }
                    let was = topTwo(from: 100); shot("r-\(f)-往下"); if app.buttons["竖排"].exists {
                        app.buttons["竖排"].tap(); sleep(3); app.buttons["横排"].tap(); sleep(3); let once = topTwo(from: 100); print("格子 \(f) 横竖来回", was, once)
                        XCTAssertTrue(was.contains(once.first ?? "空") || once.contains(was.first ?? "空"), "横竖来回，挪了地方 \(was) \(once)"); still("\(f) 来回"); shot("r-\(f)-来回")
                        // 再来两回，不会越挪越远
                        for _ in 0..<2 { app.buttons["竖排"].tap(); sleep(2); app.buttons["横排"].tap(); sleep(3) }; XCTAssertEqual(topTwo(from: 100).first, once.first, "来回几次越挪越远")
                    }
                    // 按着慢慢拖，松手最多走半行
                    swipe(at(0.5, 0.5), at(0.5, 0.52)); still("\(f) 慢拖")
                }
                app.buttons["离开沉浸阅读"].tap(); sleep(3)
            }
        }
        // 开关和字号，在白页上
        panel { app.buttons["样子-page"].tap(); sleep(2) }; app.buttons["目录"].tap(); XCTAssertTrue(app.buttons["章-1"].waitForExistence(timeout: 10)); app.buttons["章-1"].tap(); sleep(3); shot("s-第二章")
        swipe(at(0.5, 0.7), at(0.5, 0.3)); sleep(3); let was = top()
        panel { app.buttons["横排-格线"].tap(); sleep(1); app.buttons["横排-边框"].tap(); sleep(1); shot("s-开关") }; XCTAssertEqual(top(), was); shot("s-线都关了"); panel { app.buttons["横排-格线"].tap(); app.buttons["横排-边框"].tap(); sleep(1) }
        pen(app.frame.midX, app.frame.height * 0.4); _ = app.keyboards.firstMatch.waitForExistence(timeout: 15); write("雪夜读到这里"); sleep(2); seenAboveKeyboard("雪夜读到"); shot("s-白页写字"); swipe(at(0.5, 0.3), at(0.5, 0.27)); sleep(3)
        // 两套主题里没有格线
        panel { app.buttons["主题-黄金"].tap(); sleep(2) }; XCTAssertEqual(probe[19], ""); shot("s-黄金"); panel { app.buttons["主题-玻璃"].tap(); sleep(2) }; XCTAssertEqual(probe[19], ""); panel { app.buttons["主题-纸"].tap(); sleep(2) }          // 换回来：主题是记着的，留在玻璃上，同一台机子上后面的测试重开会是玻璃
        // 图多的、英文的、对照的
        for (n, f) in [("图", "u-pictures.epub"), ("英文", "w-英文.txt"), ("对照", "v-对照.txt")] {
            open(f); shot("t-\(n)-白页"); swipe(at(0.5, 0.75), at(0.5, 0.2)); sleep(3); shot("t-\(n)-白页-下")
            panel { app.buttons["样子-bound"].tap(); sleep(2) }; app.buttons["沉浸阅读"].tap(); sleep(4); app.buttons["横排"].tap(); sleep(3); shot("t-\(n)-线装"); swipe(at(0.5, 0.75), at(0.5, 0.2)); sleep(3); still(n); shot("t-\(n)-线装-下")
        }
    }

    /// 打开换字换纸的面板，换完合上。头一下没点开就说出来，再点一下
    private func unfold(_ go: () -> Void) {
        app.buttons["宇宙"].tap()
        if !app.buttons["好了"].waitForExistence(timeout: 8) { print("新样子 面板没开", probe); shot("x-面板没开"); app.buttons["宇宙"].tap(); XCTAssertTrue(app.buttons["好了"].waitForExistence(timeout: 12), "面板打不开") }
        sleep(2); go(); app.buttons["好了"].tap(); sleep(3)
    }

    /// 四种后添的书的样子：横竖、三种底、大小字号都截图；弯着折着的地方点哪儿选哪儿；写字、图、英文、对照各一屏；换来换去停在同一个字；停住不再画
    func testBooks() {
        func open(_ f: String, _ more: [String] = []) {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + f] + more; app.launch()
            XCTAssertTrue(app.buttons["算了"].waitForExistence(timeout: 90)); sleep(1); (app.buttons["排好放进去"].exists ? app.buttons["排好放进去"] : app.buttons["放进去"]).tap(); sleep(4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
        }
        func panel(_ go: () -> Void) { unfold(go) }
        func paper(_ m: String) { panel { find(app.buttons["材质-\(m)"], "材质-"); app.buttons["材质-\(m)"].tap(); sleep(1) } }
        /// 屏幕上这里选中的是哪个词
        func pick(_ x: CGFloat, _ y: CGFloat, _ w: String) -> String {
            at(x, y).tap(); guard item("拷贝").waitForExistence(timeout: 6) else { print("新样子 没选中", w, x, y, probe); shot("k-没选中-\(w)"); XCTFail("没选中 " + w); return "" }
            shot("k-\(w)"); XCTAssertTrue(choose("拷贝"), w); sleep(1); let t = copied(); print("新样子 选中", w, t); XCTAssertFalse(t.isEmpty, w); return t
        }
        func quiet(_ w: String) { sleep(3); let a = Int(probe[0].filter { $0.isNumber || $0 == "-" }) ?? -1; sleep(4); let b = Int(probe[0].filter { $0.isNumber || $0 == "-" }) ?? -2; print("新样子 停住", w, a, b); XCTAssertLessThanOrEqual(abs(b - a), 2, "停住了还在画 " + w) }
        open("红楼梦-头两回.txt")
        for (f, m) in [("slips", "slip-wood"), ("folds", "sutra-paper"), ("album", "album-paper"), ("vellum", "parchment")] {
            // 每一种都从头一回看起：书只有两回，一路往后滑会滑出书去
            app.buttons["目录"].tap(); XCTAssertTrue(app.buttons["章-0"].waitForExistence(timeout: 10)); app.buttons["章-0"].tap(); sleep(3)
            panel { app.buttons["样子-\(f)"].tap(); sleep(2); if f == "slips" { shot("n-面板") } }; shot("n-\(f)-开头"); quiet(f)
            let flat = f == "vellum", side = !(f == "album" || flat)
            func on() { side ? swipe(at(0.3, 0.55), at(0.75, 0.55)) : swipe(at(0.5, 0.7), at(0.5, 0.35)); sleep(3) }
            on(); on(); shot("n-\(f)-往后"); _ = pick(0.5, 0.3, "\(f)-中间"); _ = pick(side ? 0.06 : 0.5, side ? 0.3 : 0.62, "\(f)-边上")
            // 拖到一半停着：看得见纸怎么弯
            let a = side ? at(0.35, 0.5) : at(0.5, 0.7); a.press(forDuration: 0.05, thenDragTo: side ? at(0.68, 0.5) : at(0.5, 0.42), withVelocity: 260, thenHoldForDuration: 0.1); usleep(120_000); shot("n-\(f)-半路"); sleep(3)
            for p in ["white", "black"] { paper(p); shot("n-\(f)-\(p)") }; paper(m)
            app.buttons["沉浸阅读"].tap(); sleep(4); shot("n-\(f)-沉浸")
            if !flat {
                XCTAssertTrue(app.buttons["横排"].exists); app.buttons["横排"].tap(); sleep(3); shot("n-\(f)-横"); swipe(at(0.5, 0.7), at(0.5, 0.35)); sleep(3); shot("n-\(f)-横-往下"); quiet(f + " 横"); swipe(at(0.5, 0.62), at(0.5, 0.35)); sleep(3)
                let b = app.buttons["竖排"]; b.tap(); sleep(3); app.buttons["横排"].tap(); sleep(3); app.buttons["竖排"].tap(); sleep(3); shot("n-\(f)-横竖来回")
            } else { XCTAssertFalse(app.buttons["横排"].exists, "羊皮只有横排") }
            app.buttons["离开沉浸阅读"].tap(); sleep(3)
        }
        // 八种样子换一圈，再回来还是那一段
        func top() -> String { topLine(to: 0.5) }
        app.buttons["目录"].tap(); XCTAssertTrue(app.buttons["章-0"].waitForExistence(timeout: 10)); app.buttons["章-0"].tap(); sleep(3)
        panel { app.buttons["样子-page"].tap(); sleep(2) }; swipe(at(0.5, 0.7), at(0.5, 0.3)); sleep(3); let was = top(); XCTAssertFalse(was.isEmpty)
        for f in ["slips", "scroll", "folds", "sutra", "album", "bound", "vellum", "page"] { panel { app.buttons["样子-\(f)"].tap(); sleep(2) } }; print("新样子 换一圈", was, top()); XCTAssertEqual(top(), was, "换一圈，挪了地方"); shot("n-换一圈")
        print("新样子 完", probe)
    }
    /// 四种新样子里写字、大小字号、图多的、英文的、对照的
    func testQuires() {
        func open(_ f: String, _ more: [String] = []) {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + f] + more; app.launch()
            XCTAssertTrue(app.buttons["算了"].waitForExistence(timeout: 90)); sleep(1); (app.buttons["排好放进去"].exists ? app.buttons["排好放进去"] : app.buttons["放进去"]).tap(); sleep(4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
        }
        func panel(_ go: () -> Void) { unfold(go) }
        // 写字：键盘不挡，收起还在
        for f in ["slips", "folds", "album", "vellum"] {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-world", "chun", f == "slips" ? "slip-wood" : f == "folds" ? "sutra-paper" : f == "album" ? "album-paper" : "parchment", f]; app.launch(); XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(6); shot("m-\(f)-短文")
            if f == "album" { swipe(at(0.5, 0.75), at(0.5, 0.3)); sleep(3); shot("m-album-第二开") }
            pen(app.frame.width * 0.5, app.frame.height * 0.3); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), f); write("雪夜读到这里"); sleep(2); seenAboveKeyboard("雪夜读到"); shot("m-\(f)-写字"); at(0.5, 0.1).tap(); sleep(2); if app.keyboards.firstMatch.exists { swipe(at(0.5, 0.3), at(0.5, 0.27)); sleep(2) }; XCTAssertTrue(book("雪夜读到").exists, f); shot("m-\(f)-写完")
        }
        for z in ["0.8", "1.6"] { for f in ["slips", "folds", "album", "vellum"] { app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-zoom", z, "-world", "chun", f == "slips" ? "slip-wood" : f == "folds" ? "sutra-paper" : f == "album" ? "album-paper" : "parchment", f]; app.launch(); XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(5); if f == "album" { swipe(at(0.5, 0.75), at(0.5, 0.3)); sleep(3) }; shot("z-\(f)-\(z.replacingOccurrences(of: ".", with: "_"))") } }
        for (n, b) in [("图", "u-pictures.epub"), ("英文", "w-英文.txt"), ("对照", "v-对照.txt")] {
            open(b); for f in ["slips", "folds", "album", "vellum"] { panel { app.buttons["样子-\(f)"].tap(); sleep(2) }; f == "album" || f == "vellum" ? swipe(at(0.5, 0.75), at(0.5, 0.3)) : swipe(at(0.2, 0.5), at(0.85, 0.5)); sleep(4); shot("b-\(n)-\(f)") }
        }
        print("新样子 完", probe)
    }

    /// 五种后添的纸：手卷、白页各一屏，大字看得出洇；花笺切成一张张，换上换下停在同一个字；硬黄配磁青经是褐的界栏
    func testSheets() {
        func panel(_ go: () -> Void) { unfold(go) }
        func paper(_ m: String) { panel { find(app.buttons["材质-\(m)"], "材质-"); app.buttons["材质-\(m)"].tap(); sleep(1) } }
        for f in ["scroll", "page"] { for m in ["xuan-raw", "xuan-sized", "tiger", "yellow-waxed", "letter"] {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-world", "chun", m, f]; app.launch(); XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(6); shot("p-\(f)-\(m)")
            print("新纸 \(f) \(m)", probe)
        } }
        // 生宣上的墨：普通墨、洇墨、焦墨
        for k in ["wash", "ink"] { panel { app.buttons["样子-scroll"].tap(); sleep(1); find(app.buttons["材质-xuan-raw"], "材质-"); app.buttons["材质-xuan-raw"].tap(); sleep(1); find(app.buttons["字材-\(k)"], "字材-"); app.buttons["字材-\(k)"].tap(); sleep(1) }; sleep(8); shot("p-生宣-\(k)") }
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "红楼梦-头两回.txt"]; app.launch()
        XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
        func top() -> String { topLine() }
        app.buttons["目录"].tap(); XCTAssertTrue(app.buttons["章-1"].waitForExistence(timeout: 10)); app.buttons["章-1"].tap(); sleep(3); swipe(at(0.5, 0.7), at(0.5, 0.3)); sleep(3); let was = top()
        paper("letter"); shot("q-花笺-白页"); XCTAssertEqual(top(), was, "换上花笺，挪了地方")
        for _ in 0..<3 { paper("paper-new"); paper("letter") }; print("新纸 换来换去", was, top()); XCTAssertEqual(top(), was, "来回换，越换越往前")
        for n in 0..<3 { swipe(at(0.5, 0.75), at(0.5, 0.25)); sleep(3); shot("q-花笺-往下-\(n)") }; let a = Int(probe[0].filter { $0.isNumber || $0 == "-" }) ?? 0; sleep(4); XCTAssertLessThanOrEqual((Int(probe[0].filter { $0.isNumber || $0 == "-" }) ?? 0) - a, 2, "停住了还在画"); print("新纸 显卡", probe[10], probe[16])
        panel { app.buttons["样子-scroll"].tap(); sleep(2); find(app.buttons["材质-letter"], "材质-"); app.buttons["材质-letter"].tap(); sleep(1) }; shot("q-花笺-手卷"); swipe(at(0.2, 0.5), at(0.8, 0.5)); sleep(3); shot("q-花笺-手卷-往后")
        at(0.85, 0.25).tap(); XCTAssertTrue(item("拷贝").waitForExistence(timeout: 6)); shot("q-花笺-选中"); at(0.5, 0.97).tap(); sleep(1)
        app.buttons["沉浸阅读"].tap(); sleep(4); app.buttons["横排"].tap(); sleep(3); shot("q-花笺-手卷横"); app.buttons["竖排"].tap(); sleep(2); app.buttons["离开沉浸阅读"].tap(); sleep(3)
        for f in ["sutra", "bound", "folds", "album", "vellum", "slips"] { panel { app.buttons["样子-\(f)"].tap(); sleep(2); find(app.buttons["材质-letter"], "材质-"); app.buttons["材质-letter"].tap(); sleep(1) }; if f == "album" { swipe(at(0.5, 0.75), at(0.5, 0.3)); sleep(3) }; shot("q-花笺-\(f)") }
        panel { app.buttons["样子-sutra"].tap(); sleep(2); find(app.buttons["材质-yellow-waxed"], "材质-"); app.buttons["材质-yellow-waxed"].tap(); sleep(1) }; shot("q-磁青经-硬黄")
    }

    /// 页码：四种样子都印在最下面；往下读跟着变，换字体换字号、横竖排都不变；写字时收起，沉浸里也有，短稿没有
    func testFolio() {
        let no = app.staticTexts["页码"]
        func now() -> Int { sleep(1); return no.exists ? Int(no.label.filter(\.isNumber)) ?? -1 : -1 }
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI"]; app.launch(); XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 60)); sleep(4); XCTAssertFalse(no.exists, "短稿也有页码"); shot("v0-短稿")
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "红楼梦-头两回.txt"]; app.launch()
        XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
        var seen = [now()]; shot("v1-白页-头一页"); print("页码 开头", seen, no.frame, probe); XCTAssertGreaterThan(seen[0], 0); XCTAssertLessThan(seen[0], 4)
        for _ in 0..<5 { swipe(at(0.5, 0.75), at(0.5, 0.25)); sleep(2); seen.append(now()) }; print("页码 往下", seen, probe); XCTAssertEqual(seen, seen.sorted()); XCTAssertGreaterThan(seen.last!, seen[0]); shot("v2-白页-往下"); let was = now()
        // 印在最下面，不压着印章，也不压着横条
        XCTAssertGreaterThan(no.frame.minY, app.buttons["宇宙"].frame.maxY - 4); XCTAssertLessThan(no.frame.midY, app.frame.maxY - 14)
        app.buttons["宇宙"].tap(); sleep(2); XCTAssertFalse(no.exists, "面板底下还有页码"); app.buttons["字路-楷书"].tap(); sleep(1); find(app.buttons["字体-duobao"], "字体-"); app.buttons["字体-duobao"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(3); XCTAssertLessThanOrEqual(abs(now() - was), 1, "换了字体页码变了")
        app.buttons["沉浸阅读"].tap(); sleep(4); XCTAssertLessThanOrEqual(abs(now() - was), 1); shot("v3-沉浸"); app.buttons["离开沉浸阅读"].tap(); sleep(3)
        pen(app.frame.midX, app.frame.height * 0.4); _ = app.keyboards.firstMatch.waitForExistence(timeout: 15); sleep(2); XCTAssertFalse(no.exists, "写字时还有页码"); swipe(at(0.5, 0.3), at(0.5, 0.27)); sleep(3); XCTAssertTrue(no.exists)
        for (f, m) in [("scroll", "molten"), ("sutra", "plain"), ("bound", "plain"), ("page", "leaf")] {
            app.buttons["宇宙"].tap(); sleep(2); app.buttons["样子-\(f)"].tap(); sleep(2); if m != "plain" { find(app.buttons["字材-\(m)"], "字材-"); app.buttons["字材-\(m)"].tap(); sleep(1) }; app.buttons["好了"].tap(); sleep(6); if f != "page" { swipe(at(0.2, 0.4), at(0.85, 0.4)); sleep(3) }; print("页码", f, now()); XCTAssertGreaterThan(now(), 0); shot("v4-\(f)")
            if f == "bound" || f == "scroll" { app.buttons["沉浸阅读"].tap(); sleep(4); print("页码 竖排沉浸", now(), no.frame, probe); XCTAssertGreaterThan(now(), 0); shot("v5-沉浸-\(f)"); XCTAssertGreaterThan(no.frame.minY, app.buttons["离开沉浸阅读"].frame.maxY - 6, "页码碰到印章了"); app.buttons["离开沉浸阅读"].tap(); sleep(3) }
        }
        app.buttons["看全部"].tap(); sleep(3); XCTAssertFalse(no.exists)
    }

    /// 空白模式：点一个字消失，再点回来；粗细、字体、横竖、简繁换来换去还是那几个；出来字没动，再进去还空着
    func testBlank() {
        func words() -> [String] { app.descendants(matching: .any).matching(identifier: "print").allElementsBoundByIndex.map(\.label) }
        func blank(_ n: Int) -> XCUIElement { app.buttons["字\(n)"] }
        /// 点掉几个 | 算了几个字 | 平均 | 最慢 | 还等几个 | 停在第几个字 | 几兆
        func tally() -> [String] { app.staticTexts["空白-数"].label.split(separator: "|").map(String.init) }
        func ready(_ why: String) { let from = Date(); for _ in 0..<60 { if tally().count > 4, tally()[4] == "0" { break }; usleep(300_000) }; print("空白", why, tally(), String(format: "%.1f 秒", Date().timeIntervalSince(from))) }
        func kind(_ k: String, _ f: String) { app.buttons["空白类-" + k].tap(); sleep(1); find(app.buttons["空白字-" + f], "空白字-"); app.buttons["空白字-" + f].tap(); sleep(2); ready(f) }
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "红楼梦-头两回.txt"]; app.launch()
        XCTAssertTrue(app.buttons["排好放进去"].waitForExistence(timeout: 90)); sleep(1); app.buttons["排好放进去"].tap(); sleep(4); if app.buttons["就这样"].exists { app.buttons["就这样"].tap(); sleep(1) }
        let first = words().first ?? ""; app.buttons["沉浸阅读"].tap(); sleep(3); app.buttons["空白模式"].tap(); XCTAssertTrue(app.buttons["空白-收起"].waitForExistence(timeout: 20)); shot("w0-刚进来"); ready("宋"); sleep(2); shot("w1-宋")
        let n = 40, was = blank(n).label; XCTAssertTrue(blank(n).exists); let at = blank(n).frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: at.midX, dy: at.midY)).tap(); usleep(250_000); shot("w2-正消失"); sleep(1); XCTAssertEqual(blank(n).label, "空", "没消失"); XCTAssertEqual(tally()[0], "1"); XCTAssertEqual(blank(n).frame, at, "位置动了")
        blank(n + 1).tap(); blank(n + 2).tap(); sleep(1); XCTAssertEqual(tally()[0], "3"); shot("w3-空了三个"); blank(n).tap(); sleep(1); XCTAssertEqual(blank(n).label, was, "没回来"); XCTAssertEqual(tally()[0], "2")
        // 滑一滑，一个字也不会不见；滑起来调整就收了
        swipe(self.at(0.5, 0.6), self.at(0.5, 0.35)); sleep(2); XCTAssertEqual(tally()[0], "2", "滑的时候点掉了字"); XCTAssertFalse(app.buttons["空白-收起"].exists); shot("w4-滑过"); swipe(self.at(0.5, 0.35), self.at(0.5, 0.7)); sleep(2); app.buttons["空白-打开"].tap(); sleep(2)
        let w = app.otherElements["空白-粗细"].firstMatch.exists ? app.otherElements["空白-粗细"].firstMatch : app.descendants(matching: .any)["空白-粗细"].firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)).tap(); sleep(2); shot("w5-最细"); w.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap(); sleep(2); shot("w5-最粗"); w.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.5)).tap(); sleep(1)
        for (k, f) in [("印刷", "fang"), ("印刷", "kaiti"), ("印刷", "hei"), ("楷书", "kai"), ("楷书", "duobao"), ("楷书", "sanjia"), ("行书", "lanting"), ("草书", "zhiyong"), ("美术", "kuaile")] { kind(k, f); shot("w6-\(f)"); XCTAssertEqual(tally()[0], "2", "换了字体，点掉的变了 " + f) }
        kind("印刷", "song"); app.buttons["空白-更多"].tap(); sleep(2); shot("w7-更多"); app.buttons["空白-竖"].tap(); sleep(3); ready("竖"); shot("w8-竖"); XCTAssertEqual(tally()[0], "2"); app.buttons["空白-繁"].tap(); sleep(2); ready("繁"); shot("w9-竖繁")
        app.buttons["空白-横"].tap(); sleep(2); app.buttons["空白-简"].tap(); sleep(2); app.buttons["空白-全部恢复"].tap(); sleep(2); XCTAssertEqual(tally()[0], "0"); app.buttons["空白-撤回"].tap(); sleep(2); XCTAssertEqual(tally()[0], "2")
        app.buttons["空白-回到书里"].tap(); sleep(3); XCTAssertTrue(app.buttons["离开沉浸阅读"].exists); app.buttons["离开沉浸阅读"].tap(); sleep(3); XCTAssertEqual(words().first ?? "", first, "书上的字动了")
        // 关掉再开，还空着
        app.terminate(); app.launchArguments = ["-fakeAI"]; app.launch(); back("沉浸阅读"); sleep(3); app.buttons["沉浸阅读"].tap(); sleep(3); app.buttons["空白模式"].tap(); XCTAssertTrue(app.buttons["空白-收起"].waitForExistence(timeout: 20)); ready("再进来"); XCTAssertEqual(tally()[0], "2", "关掉再开，点掉的没留住"); shot("w10-再进来")
    }

    // MARK: 书里的图、注释、表格

    private func plate(_ label: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'plate' AND label CONTAINS %@", label)).firstMatch }

    /// 翻到第几章。系统偶尔从顶上弹一条通知，把这一下挡掉，目录还开着就再点一次
    private func chapter(_ n: Int) {
        app.buttons["目录"].tap()
        let b = app.buttons["章-\(n)"]; XCTAssertTrue(b.waitForExistence(timeout: 10)); sleep(1); b.tap(); sleep(3)
        if b.exists { b.tap(); sleep(3) }
    }

    /// 四种样子里各看一遍，再点开图、注释和表格
    func testPictures() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-book", Self.books + "u-pictures.epub"]; app.launch()
        XCTAssertTrue(app.staticTexts["带来"].waitForExistence(timeout: 60)); XCTAssertEqual(app.staticTexts["带来"].label, "里面有5 张图，4 条注释，1 张表")
        shot("70-图-放进来")
        (app.buttons["放进去"].exists ? app.buttons["放进去"] : app.buttons["排好放进去"]).tap(); sleep(4)
        shot("71-图-封面")
        for n in ["page", "scroll", "sutra", "bound"] {
            if n != "page" { app.buttons["宇宙"].tap(); sleep(1); app.buttons["样子-\(n)"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(3) }
            chapter(1)
            shot("72-图-\(n)-1")
            if n == "page" { swipe(at(0.5, 0.75), at(0.5, 0.2)) } else { swipe(at(0.15, 0.4), at(0.75, 0.4)) }
            sleep(3); shot("73-图-\(n)-2")
            if n == "page" { swipe(at(0.5, 0.75), at(0.5, 0.2)) } else { swipe(at(0.15, 0.4), at(0.75, 0.4)) }
            sleep(3); shot("74-图-\(n)-3")
        }
        app.buttons["宇宙"].tap(); sleep(1); app.buttons["样子-page"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(3)
        chapter(1)
        // 注释在记号旁边弹出来，再点一下收起；没有起键盘
        let n = app.descendants(matching: .any).matching(identifier: "footnote").firstMatch
        XCTAssertTrue(n.waitForExistence(timeout: 10)); let f = n.frame; tap(f.midX, f.midY); sleep(2)
        XCTAssertTrue(app.staticTexts["注释"].exists); print("点得开 注释", app.staticTexts["注释"].label); shot("75-注释")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        tap(f.midX, 700); sleep(1); XCTAssertFalse(app.staticTexts["注释"].exists); until(1) { $0 == "r" }; XCTAssertEqual(probe[1], "r")
        // 图点开细看
        for _ in 0..<4 where !(plate("雪后").exists && plate("雪后").frame.midY < 700) { swipe(at(0.5, 0.7), at(0.5, 0.5)); sleep(1) }
        if !plate("雪后").exists { print("没看见 图", probe, app.debugDescription.split(separator: "\n").filter { $0.contains("plate") || $0.contains("footnote") || $0.contains("图") }.joined(separator: " ¦ ")); shot("75-没找到图") }
        let p = plate("雪后").frame; tap(p.midX, p.midY); sleep(3)
        XCTAssertTrue(app.buttons["回到书里"].exists); shot("76-细看")
        app.scrollViews["细看"].doubleTap(); sleep(2); shot("77-放大")
        app.buttons["回到书里"].tap(); sleep(2)
        // 图后面照样写字
        let c = book("图一").frame; pen(c.midX, c.midY); sleep(1); write("图也看见了"); shot("78-图下面写字")
        swipe(at(0.5, 0.3), at(0.5, 0.2)); sleep(2)
        // 第二回：表格、长图、矢量图
        chapter(2); shot("80-表格-page")
        let t = plate("表格").frame; tap(t.midX, t.midY); sleep(2); shot("81-表格细看"); XCTAssertTrue(app.buttons["回到书里"].exists); app.buttons["回到书里"].tap(); sleep(2)
        for i in 1...3 { swipe(at(0.5, 0.75), at(0.5, 0.2)); sleep(2); shot("82-第二回-\(i)") }
        app.buttons["宇宙"].tap(); sleep(1); app.buttons["样子-scroll"].tap(); sleep(2); app.buttons["好了"].tap(); sleep(3); shot("83-表格-scroll")
        app.buttons["看全部"].tap(); sleep(3); shot("84-封面靠在旁边")
        print("点得开 图", probe)
    }

    // MARK: 真的打开系统的「文件」

    /// 选文件那一页里的一个文件。系统把它写成「名字, 种类」，种类各版本说法不一，只认名字
    private func file(_ stem: String) -> XCUIElement { app.cells.matching(NSPredicate(format: "label BEGINSWITH %@ OR identifier BEGINSWITH %@", stem, stem)).firstMatch }
    private func pick(_ stem: String, look: Bool = true) -> Bool {
        guard app.cells.matching(NSPredicate(format: "label CONTAINS 'KB' OR label CONTAINS 'bytes' OR label CONTAINS 'item'")).firstMatch.waitForExistence(timeout: 40) else { print("文件页是空的", stem); return false }
        sleep(1)
        // 文件页只报看得见的那几排；没有就往下翻，也别点在底下那条按钮后面
        var f = file(stem)
        func ready() -> Bool { f.exists && f.frame.midY < app.frame.height * 0.84 && f.frame.midY > app.frame.height * 0.27 && f.isHittable }  // 搜索栏底下那一截点不着
        for n in 0..<26 where !ready() {
            // 系统记得上回翻到哪儿，要找的可能在上面：翻到底还没有，就掉头往上
            if n > 9, !f.exists { swipe(at(0.5, 0.42), at(0.5, 0.72)); sleep(2); f = file(stem); continue }
            // 翻过头了，被上面那条盖住的，往回翻一点
            if f.exists, f.frame.midY < app.frame.height * 0.4 { swipe(at(0.5, 0.45), at(0.5, 0.62)) } else { swipe(at(0.5, 0.72), at(0.5, 0.42)) }
            sleep(2); f = file(stem)
        }
        guard ready() else { print("没看见文件", stem, app.cells.allElementsBoundByIndex.prefix(40).map { $0.label }); return false }
        print("选文件", stem, "能点", f.isEnabled, f.isHittable, f.label)
        f.tap()
        guard look else { return true }
        // 列表还没停稳时，头一下只会让它停住；文件页还在，就再点一次
        sleep(4); if f.exists, f.isHittable, app.buttons["Browse"].exists { print("选文件", stem, "点了第二下"); f.tap() }
        let open = app.buttons["打开"].exists ? app.buttons["打开"] : app.buttons["Open"]
        if open.waitForExistence(timeout: 2), open.isEnabled { open.tap() }
        return true
    }

    /// 一种种格式，从系统的文件页里真的点过去
    /// 分成两半，慢机器上各占一台，谁没过只重来那一半
    func test9PickBooks() { everyFormat(["f-epub3", "s-folder", "g-epub2", "q-anchor", "a-utf8", "b-gbk", "e", "o"]) }
    func test9PickPapers() { everyFormat(["f-epub3", "h-pandoc", "i-pandoc", "j-page", "k-office", "l-gbk", "n", "t-pdf"]) }
    private func everyFormat(_ all: [String]) {
        var bad: [String] = []; picker()
        for f in all {
            menu(); if f == "f-epub3" { shot("91-系统的文件页") }
            guard pick(f) else { bad.append(f + " 没看见"); shot("92-没看见-\(f)"); leave(); continue }
            if app.buttons["算了"].waitForExistence(timeout: 40) { print("点得开", f, app.staticTexts["书的大小"].label); app.buttons["算了"].tap(); sleep(1) } else { bad.append(f); shot("92-打不开-\(f)"); leave() }
        }
        XCTAssertEqual(bad, [])
    }

    /// 带锁的说得出原因；放在 Word 文件夹里的，不用选文件也能打开
    func test9LockedAndFolder() {
        var bad: [String] = []; picker()
        app.buttons["放一本书"].firstMatch.tap(); XCTAssertTrue(app.buttons["a-utf8.txt"].waitForExistence(timeout: 15)); shot("93-文件夹里的书")
        app.buttons["a-utf8.txt"].tap(); XCTAssertTrue(app.buttons["算了"].waitForExistence(timeout: 30)); print("点得开 文件夹里的", app.staticTexts["书的大小"].label); app.buttons["算了"].tap(); sleep(2)
        for f in ["p-locked", "r-locked"] {
            // 说明三秒半就收，点完马上看，不等别的。慢机器上可能一眼都没赶上，那就再点一次，最多四次
            var said = false
            for n in 1...4 where !said {
                menu()
                guard pick(f, look: false) else { bad.append(f + " 没看见"); shot("92-没看见-\(f)"); leave(); break }
                said = app.staticTexts["note"].waitForExistence(timeout: 12)
                if said { print("说了原因", f, "第", n, "次", app.staticTexts["note"].label); shot("94-说了原因-\(f)"); sleep(4) } else { shot("92-没赶上-\(f)"); leave() }
            }
            if !said { bad.append(f + " 没说原因") }
        }
        XCTAssertEqual(bad, [])
    }

    private func picker() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-plain", "-samples", Self.books]; app.launch()
        XCTAssertTrue(app.buttons["看全部"].waitForExistence(timeout: 60)); sleep(2)
        app.buttons["看全部"].tap(); sleep(2)
    }
    /// 点开「放一本书」，再点「从文件里挑」。模拟器忙的时候菜单出得慢，没出来就拍一张，再点
    private func menu() {
        let from = app.buttons["从文件里挑"]
        for i in 1...4 {
            app.buttons["放一本书"].firstMatch.tap()
            if from.waitForExistence(timeout: 12) { break }
            print("菜单没出来", i); shot("90-菜单没出来")
        }
        from.tap(); sleep(3)
    }
    /// 关掉选文件那一页。叉号的说法各版本不一；都找不到就往下一拉
    private func leave() {
        for n in ["取消", "Cancel", "关闭", "Close", "close"] where app.buttons[n].firstMatch.exists { app.buttons[n].firstMatch.tap(); sleep(2); break }
        if app.buttons["Browse"].exists || app.buttons["浏览"].exists { swipe(at(0.5, 0.12), at(0.5, 0.95)); sleep(2) }
    }

    /// 导进一款自己的字体，四种样子都换上看看
    func testOwnFont() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-samples", Self.books + "../Fonts"]; app.launch()
        XCTAssertTrue(app.buttons["看全部"].waitForExistence(timeout: 60)); sleep(2)
        app.buttons["宇宙"].tap(); XCTAssertTrue(app.buttons["字路-自己"].waitForExistence(timeout: 20))
        app.buttons["字路-自己"].tap(); sleep(1); shot("70-自己的字体-空")
        app.buttons["字体-加"].tap(); sleep(3)
        XCTAssertTrue(pick("样帖", look: true))
        let b = app.buttons["字体-own-WordTestStele"]
        XCTAssertTrue(b.waitForExistence(timeout: 30)); sleep(3); shot("71-自己的字体-加了")
        for f in ["page", "sutra", "bound"] {
            app.buttons["样子-\(f)"].tap(); sleep(1); app.buttons["字路-自己"].tap(); sleep(1); b.tap(); sleep(3); shot("72-自己的字体-\(f)")
        }
    }

    /// 拍照取字：照片直接递进去，从框字走到换上看
    func testRubbing() {
        app.terminate(); app.launchArguments = ["-fresh", "-fakeAI", "-rubbing", Self.books + "../Fonts/碑帖.jpg"]; app.launch()
        XCTAssertTrue(app.buttons["看全部"].waitForExistence(timeout: 60)); sleep(2)
        app.buttons["宇宙"].tap(); XCTAssertTrue(app.buttons["字路-自己"].waitForExistence(timeout: 20)); app.buttons["字路-自己"].tap(); sleep(1)
        app.buttons["字体-拍"].tap(); XCTAssertTrue(app.buttons["切字"].waitForExistence(timeout: 30)); sleep(1); shot("75-框住")
        app.buttons["切字"].tap(); XCTAssertTrue(app.buttons["格-3"].waitForExistence(timeout: 60)); sleep(1); shot("76-切好")
        app.buttons["格-3"].tap(); sleep(1); shot("77-改一个"); app.buttons["格-3"].tap()
        app.buttons["就这些字"].tap(); XCTAssertTrue(app.textFields["名字"].waitForExistence(timeout: 10)); shot("78-起名")
        app.buttons["做成字体"].tap(); XCTAssertTrue(app.buttons["宇宙"].waitForExistence(timeout: 60) || app.buttons["好了"].waitForExistence(timeout: 5)); sleep(3); shot("79-做好了")
        for f in ["page", "sutra", "bound"] {
            app.buttons["样子-\(f)"].tap(); sleep(1); app.buttons["字路-自己"].tap(); sleep(1)
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH '字体-own-rub'")).firstMatch.tap(); sleep(3); shot("79-\(f)")
        }
    }
}

private extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }
