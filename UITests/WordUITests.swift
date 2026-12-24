import XCTest

/// 真的用手指走一遍：读、写、再读、换卷、升级、换字换纸，并确认静下来就不再绘制
final class WordUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-fresh", "-fakeAI"]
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
    private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
    private func book(_ s: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }
    private func tap(_ x: CGFloat, _ y: CGFloat) { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap() }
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
            let now = Int(probe[5]) ?? 0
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

    func test1ReadWriteRead() {
        shot("01-打开")
        let p = book("元丰六年")
        XCTAssertTrue(p.exists)
        let right = p.frame.maxX
        // 点书里第一句：在原地落笔，右边的字不动
        tap(right - 18, p.frame.minY + 40)
        sleep(2)
        XCTAssertEqual(probe[1], "w")
        write("I could not sleep either.")
        shot("02-在书里写")
        seenAboveKeyboard("I could not")
        XCTAssertEqual(book("元丰六年").frame.maxX, right, accuracy: 2)
        // 一划就是读
        swipe(at(0.3, 0.4), at(0.75, 0.42))
        sleep(2)
        XCTAssertEqual(probe[1], "r")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertGreaterThan(Int(probe[6]) ?? 0, 60)
        shot("03-一划继续读")
        // 静下来以后不再绘制
        let a = probe[0]; sleep(3)
        XCTAssertEqual(probe[0], a)
        // 上下滑换一卷，再换回来，还停在原来的地方
        let off = probe[6]
        go(1); XCTAssertEqual(probe[3], "indigo-gold")
        shot("04-往上滑到下一卷")
        go(0); XCTAssertEqual(probe[6], off)
        // 看全部
        app.buttons["看全部"].tap(); sleep(2)
        XCTAssertEqual(probe[7], "far")
        shot("05-看全部")
        app.buttons["回到刚才"].tap(); sleep(2)
        XCTAssertEqual(probe[7], "near"); XCTAssertEqual(probe[6], off)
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
        tap(end.maxX - 4, end.maxY - 8)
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
        tap(24, 300); sleep(2)
        XCTAssertEqual(probe[1], "w")
        write("今晚也有月亮，\n楼下的树影\n落在车顶上，\n没有人抬头")
        shot("10-写在画里")
        seenAboveKeyboard("今晚也有月亮")
        sleep(5)
        swipe(at(0.8, 0.45), at(0.7, 0.45)); sleep(2)
        shot("11-写完收了键盘")
        // 新的一卷
        app.buttons["看全部"].tap(); sleep(2)
        app.buttons["新的一卷"].tap(); sleep(2)
        XCTAssertEqual(probe[1], "w")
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
        XCTAssertEqual(probe[1], "r"); XCTAssertNotEqual(probe[5], n)
    }

    func test4Universes() {
        app.buttons["宇宙"].tap(); sleep(2)
        shot("14-换字换纸")
        for (m, f) in [("indigo-gold", "mashan"), ("silk", "longcang"), ("lacquer-shell", "mashan"), ("paper-new", "song"), ("paper-old", "zhimang")] {
            let b = app.buttons["材质-\(m)"], c = app.buttons["字体-\(f)"]
            find(b, "材质-"); b.tap()
            find(c, "字体-"); c.tap()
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
        for n in 0..<14 where !e.isHittable {
            let any = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", row)).allElementsBoundByIndex.first { $0.isHittable }
            if n < 7 { any?.swipeLeft() } else { any?.swipeRight() }
        }
    }

    /// 刚写下的字是湿的，干了就不再绘制
    func test5WetThenDry() {
        for (n, a) in [("泥金", ["-world", "mashan", "indigo-gold"]), ("夜里", ["-world", "mashan", "paper-old", "-dark"])] {
            app.terminate()
            app.launchArguments = ["-fresh", "-fakeAI"] + a
            app.launch(); sleep(3)
            let p = book("元丰六年").frame
            tap(p.maxX - 18, p.minY + 40); sleep(2)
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
        tap(24, 300); sleep(2)
        XCTAssertEqual(probe[1], "w")
        write("今天只想安静地坐一会儿")
        seenAboveKeyboard("今天只想")
        shot("21-写在银栏里")
        swipe(at(0.8, 0.3), at(0.7, 0.3)); sleep(2)
        // 白页：上下滑着读，点一下就写，翻到底再拉才换篇
        go(2)
        XCTAssertEqual(probe[8], "page")
        shot("22-白页")
        swipe(at(0.5, 0.7), at(0.5, 0.45)); sleep(2)
        XCTAssertEqual(probe[5], "2"); XCTAssertGreaterThan(Int(probe[9]) ?? 0, 80)
        shot("23-白页往下读")
        let p = book("到亭上").frame
        tap(p.midX, p.maxY - 8); sleep(2)
        XCTAssertEqual(probe[1], "w")
        write("痴人都在下雪天出门。")
        seenAboveKeyboard("痴人都在")
        shot("24-写在白页里")
        swipe(at(0.5, 0.3), at(0.5, 0.24)); sleep(2)
        XCTAssertEqual(probe[1], "r")
        go(3); XCTAssertEqual(probe[8], "bound")
        shot("25-线装书")
        let b = book("王子猷").frame
        tap(b.maxX - 18, b.minY + 60); sleep(2)
        XCTAssertEqual(probe[1], "w")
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
        app.launchArguments = ["-fresh", "-fakeAI", "-fakePhoto"]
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

    private func say(_ t: String) { XCTContext.runActivity(named: "没看见 " + t) { _ in } }
    private var pen: String { app.staticTexts["penlog"].exists ? app.staticTexts["penlog"].label : "?" }
    private func n() -> Int { let p = pen.components(separatedBy: "|"); return p.count > 2 ? Int(p[2].dropFirst()) ?? -1 : -1 }
    private func fast(_ a: [String]) {
        for i in 0..<9 {
            if i % 3 == 0 { app.terminate(); app.launchArguments = ["-fresh", "-fakeAI"] + a; app.launch(); sleep(2) }
            let q = book(i % 2 == 0 ? "元丰六年" : "庭下如积水").frame
            tap(q.maxX - 18, q.minY + 40)
            app.typeText("月色入户"); sleep(1)
            var k = 0
            while n() < 1, k < 6 { sleep(1); k += 1 }
            say("\(a) \(i) 打字后 \(k) 秒 \(pen) 毫秒 \(probe.last ?? "")")
            if n() < 1 {
                for key in ["Q", "q"] { let b = app.keyboards.keys[key]; if b.exists, b.isHittable { b.tap(); sleep(2); say("\(a) \(i) 按屏幕键 \(pen)"); break } }
                app.typeText("再来"); sleep(3); say("\(a) \(i) 再打 \(pen)")
            }
            swipe(at(0.3, 0.4), at(0.36, 0.4)); sleep(2)
            swipe(at(0.3, 0.4), at(0.9, 0.4)); swipe(at(0.3, 0.4), at(0.9, 0.4).withOffset(.zero)); sleep(1)
            swipe(at(0.9, 0.4), at(0.1, 0.4)); swipe(at(0.9, 0.4), at(0.1, 0.4)); swipe(at(0.9, 0.4), at(0.1, 0.4)); sleep(2)
        }
    }
    /// 先在磁青里写，再到白页里写：第二次写字会不会出事
    private func page(_ a: [String]) {
        for i in 0..<3 {
            app.terminate(); app.launchArguments = ["-fresh", "-fakeAI"] + a; app.launch(); sleep(2)
            go(1)
            swipe(at(0.1, 0.4), at(0.9, 0.4)); sleep(1); swipe(at(0.1, 0.4), at(0.9, 0.4)); sleep(2)
            tap(24, 300); sleep(2)
            write("今天只想安静地坐一会儿")
            say("\(i) 磁青 \(pen)")
            swipe(at(0.8, 0.3), at(0.7, 0.3)); sleep(2)
            go(2)
            swipe(at(0.5, 0.7), at(0.5, 0.45)); sleep(2)
            let p = book("到亭上").frame
            tap(p.midX, p.maxY - 8); sleep(2)
            say("\(i) 白页点了 \(pen)")
            write("痴人都在下雪天出门。")
            say("\(i) 白页写了 \(probe) \(pen)")
            sleep(3); say("\(i) 过三秒 键盘\(app.keyboards.firstMatch.exists) \(pen)")
        }
    }
    func test9Page() { page([]) }
    func test9PageQuiet() { page(["-quiet"]) }
    func test9Diag() { fast([]) }
    func test9DiagFixed() { fast(["-penBig", "-penAlpha"]) }
    func test9DiagFresh() { fast(["-penFresh"]) }
}
