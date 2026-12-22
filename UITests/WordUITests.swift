import XCTest

/// 真的用手指走一遍：读、写、再读、升级、换宇宙，并确认静下来就不再绘制
final class WordUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-fresh", "-fakeAI"]
        app.launch()
        XCTAssertTrue(app.buttons["升级"].waitForExistence(timeout: 20))
        sleep(2)
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }
    private var probe: [String] { app.staticTexts["probe"].label.components(separatedBy: "|") }
    private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
    private func book(_ s: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }

    func test1ReadWriteRead() {
        shot("01-打开")
        let p = book("崇祯五年")
        XCTAssertTrue(p.exists)
        let top = p.frame.minY
        // 点书里第一句：在原地落笔，上面的字不动
        p.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 16)).tap()
        sleep(1)
        XCTAssertEqual(probe[1], "w")
        app.typeText("I went out in the snow too.")
        sleep(1)
        shot("02-在书里写")
        XCTAssertEqual(book("崇祯五年").frame.minY, top, accuracy: 2)
        XCTAssertTrue(book("I went out").exists)
        // 一划就是读
        at(0.5, 0.42).press(forDuration: 0.02, thenDragTo: at(0.5, 0.25))
        sleep(2)
        XCTAssertEqual(probe[1], "r")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        shot("03-一划继续读")
        // 静下来以后不再绘制
        let a = probe[0]; sleep(3)
        XCTAssertEqual(probe[0], a)
        // 远看
        app.buttons["看全部"].tap(); sleep(2)
        shot("04-看全部")
        app.buttons["回到刚才"].tap(); sleep(2)
        XCTAssertFalse(app.buttons["回到刚才"].exists)
    }

    func test2UpgradeBookAndMine() {
        app.buttons["升级"].tap(); sleep(1)
        shot("05-圈住一段")
        app.buttons["白话"].tap(); sleep(3)
        shot("06-白话长在下面")
        XCTAssertTrue(book("（测试）天冷").exists)
        app.buttons["留下"].tap(); sleep(1)
        XCTAssertTrue(book("（测试）天冷").exists)
        XCTAssertTrue(book("崇祯五年").exists)
        // 自己的字：改写，单独退回，再整体退回
        let end = book("（测试）天冷").frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: end.maxX - 10, dy: end.maxY - 14)).tap()
        sleep(1)
        app.typeText("非常冷，非常静。"); sleep(1)
        app.buttons["升级"].tap(); sleep(1)
        app.buttons["理顺"].tap(); sleep(3)
        shot("07-改了几处")
        XCTAssertEqual(probe[4], "2")
        app.buttons["回到原文"].tap(); sleep(1)
        XCTAssertTrue(book("非常冷，非常静。").exists)
    }

    func test3BlankPaperAndCircle() {
        // 往左上走到空白处，点一下就写
        at(0.3, 0.3).press(forDuration: 0.02, thenDragTo: at(0.9, 0.75)); sleep(3)
        shot("08-空白处")
        at(0.2, 0.2).tap(); sleep(1)
        XCTAssertEqual(probe[1], "w")
        app.typeText("blank paper"); sleep(1)
        XCTAssertTrue(book("blank paper").exists)
        shot("09-空白处落字")
    }

    func test4Universes() {
        app.buttons["宇宙"].tap(); sleep(1)
        shot("10-选宇宙")
        for (m, f) in [("ink", "liujian"), ("gold", "mashan"), ("diamond", "huangyou"), ("jade", "xiaowei"), ("lava", "kuaile"), ("night", "zhimang")] {
            let b = app.buttons["材质-\(m)"], c = app.buttons["字体-\(f)"]
            var n = 0
            while !b.isHittable, n < 8 { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH '材质-'")).allElementsBoundByIndex.first { $0.isHittable }?.swipeLeft(); n += 1 }
            b.tap()
            n = 0
            while !c.isHittable, n < 8 { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH '字体-'")).allElementsBoundByIndex.first { $0.isHittable }?.swipeLeft(); n += 1 }
            c.tap()
            app.buttons["好了"].tap(); sleep(3)
            XCTAssertEqual(probe[3], m); XCTAssertEqual(probe[2], f)
            shot("11-\(m)")
            app.buttons["宇宙"].tap(); sleep(1)
        }
        for m in ["silver", "cinnabar", "porcelain", "neon", "ice", "amethyst", "aurora"] {
            let b = app.buttons["材质-\(m)"]
            var n = 0
            while !b.isHittable, n < 8 { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH '材质-'")).allElementsBoundByIndex.first { $0.isHittable }?.swipeLeft(); n += 1 }
            b.tap(); sleep(2)
            XCTAssertEqual(probe[3], m)
            shot("12-\(m)")
        }
        app.buttons["穿越"].tap(); sleep(2)
        XCTAssertNotEqual(probe[3], "aurora")
        app.buttons["好了"].tap(); sleep(1)
        app.buttons["看全部"].tap(); sleep(2)
        shot("14-多重宇宙远看")
    }

    /// 手指按在水面上时字怎么让开
    func test5Liquid() {
        app.terminate()
        app.launchArguments.append("-lens")
        app.launch()
        sleep(4)
        shot("13-手指按着")
        for (n, a) in [("浅色", ["-compare"]), ("深色", ["-compare", "-dark"]), ("鎏金", ["-compare", "-world", "mashan", "gold"]), ("楷书琉璃", ["-lens", "-world", "kai", "jade"])] {
            app.terminate()
            app.launchArguments = ["-fresh", "-fakeAI"] + a
            app.launch()
            sleep(3)
            shot("15-对比-" + n)
        }
    }
}
