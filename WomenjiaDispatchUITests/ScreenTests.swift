import XCTest

/// 在模拟器里真的把 App 打开，横过来，一页页点、一页页截图
final class ScreenTests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    private func open(_ page: String = "", size: String = "大", isDark: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-size", size] + (page.isEmpty ? [] : ["-page", page]) + (isDark ? ["-dark"] : [])
        app.launch()
    }

    private func keep(_ name: String, after seconds: TimeInterval = 2) {
        Thread.sleep(forTimeInterval: seconds)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func isGone(_ element: XCUIElement) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [gone], timeout: 8) == .completed
    }

    func testPages() {
        open()
        keep("01 主页", after: 9)
        for (number, page) in ["展开", "派人", "发派单", "改时间", "收款", "新增", "账本", "人员", "设置", "路线", "打字", "请假", "家里人"].enumerated() {
            open(page)
            keep(String(format: "%02d ", number + 2) + page, after: 5)
        }
        open("空的")
        keep("15 第一次打开", after: 4)
    }

    /// 新增填了一半点“关掉”，要先问一声
    func testUnsavedOrderAsksFirst() {
        open("新增")
        let name = app.textFields["例如 张女士"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        name.tap()
        name.typeText("abc")
        app.buttons["关掉"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["刚填的还没保存"].waitForExistence(timeout: 5))
        keep("36 没保存就关", after: 1)
        app.buttons["接着填"].tap()
        XCTAssertTrue(isGone(app.staticTexts["刚填的还没保存"]))
        XCTAssertTrue(name.exists, "点接着填，填的东西还在")
        app.buttons["关掉"].firstMatch.tap()
        XCTAssertTrue(app.buttons["不要了"].waitForExistence(timeout: 5))
        app.buttons["不要了"].tap()
        XCTAssertTrue(isGone(name), "点不要了，页面要关掉")
    }

    /// 说话：听着、回答、一路说“好”
    func testTalking() {
        open("听")
        keep("40 正在听", after: 5)
        open("回答")
        let yes = app.buttons["好"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 20), "加好单要接着问派给谁")
        keep("41 回答", after: 2)
        yes.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '现在发微信告诉'")).firstMatch.waitForExistence(timeout: 5))
        keep("42 接着问", after: 1.5)
    }

    func testSizes() {
        open(size: "特大")
        keep("20 特大字", after: 5)
        open("展开", size: "特大")
        keep("21 特大字 展开", after: 5)
        open(size: "标准")
        keep("22 标准字", after: 5)
    }

    /// 晚上 iPad 会自动变深色，字也要看得清
    func testDark() {
        open("展开", isDark: true)
        keep("24 深色", after: 6)
        open("回答", isDark: true)
        keep("25 深色 回答", after: 9)
        open("派人", isDark: true)
        keep("26 深色 派人", after: 5)
    }

    func testPortrait() {
        XCUIDevice.shared.orientation = .portrait
        open()
        keep("23 竖着拿", after: 6)
    }

    /// 从派人到做完，一路点下去
    func testAssignThenFinish() {
        open()
        let assign = app.buttons["派人"].firstMatch
        XCTAssertTrue(assign.waitForExistence(timeout: 10), "没派人的单，最上面要有“派人”")
        assign.tap()
        XCTAssertTrue(app.staticTexts["派给谁？"].waitForExistence(timeout: 5))
        app.staticTexts["最合适"].firstMatch.tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '派给'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["还差一步：告诉他们"].waitForExistence(timeout: 5))
        keep("30 派好了", after: 1)
        let copy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '复制给'")).firstMatch
        XCTAssertTrue(copy.exists)
        copy.tap()
        XCTAssertTrue(app.buttons["打开微信"].firstMatch.waitForExistence(timeout: 3))
        keep("31 复制好了", after: 1)
        app.buttons["好了"].tap()

        app.staticTexts["金华站"].firstMatch.tap()
        let finish = app.buttons["做完了"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        keep("32 正在做的单")
        finish.tap()
        XCTAssertTrue(app.buttons["收到了"].waitForExistence(timeout: 3), "做完要接着问钱")
        keep("33 盖章", after: 0.1)
        app.buttons["收到了"].tap()
        app.buttons["微信"].firstMatch.tap()
        keep("34 收好钱", after: 1.5)
        app.buttons["撤销"].firstMatch.tap()
        keep("35 撤销", after: 1.5)
    }

    /// 录像用：像人一样不紧不慢地走一遍。平时跑测试会跳过
    func testStory() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["STORY"] == "1", "只在录像时跑")
        func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }
        func button(_ start: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
        }

        // 先把几级地图都看一遍，地图图块存下来，正式录时就不用等网络
        open()
        XCTAssertTrue(app.buttons["金华市"].waitForExistence(timeout: 20))
        for stop in ["金华市", "婺城区", "市区", "看全部单"] {
            app.buttons[stop].tap()
            pause(7)
        }

        open()
        XCTAssertTrue(app.buttons["派人"].firstMatch.waitForExistence(timeout: 15))
        pause(5)

        // 说一句话加单，再说两声“好”
        app.buttons["打开麦克风"].tap()
        pause(6)
        app.buttons["好"].firstMatch.tap()
        pause(2.5)
        app.buttons["好"].firstMatch.tap()
        pause(2.5)

        // 回到今天，把没派人的那张派掉
        button("今天，").tap()
        pause(1.2)
        app.buttons["派人"].firstMatch.tap()
        pause(1.2)
        app.staticTexts["最合适"].firstMatch.tap()
        pause(0.6)
        button("派给").tap()
        pause(1.5)
        button("复制给").tap()
        pause(1.2)
        app.buttons["好了"].tap()
        pause(1)

        // 做完、收钱
        app.staticTexts["金华站"].firstMatch.tap()
        pause(1.5)
        app.buttons["做完了"].firstMatch.tap()
        pause(1.2)
        app.buttons["收到了"].tap()
        pause(1)
        app.buttons["微信"].firstMatch.tap()
        pause(2)

        // 看一个人的路线，再一级级看地图
        app.staticTexts["李阿姨"].firstMatch.tap()
        pause(2)
        app.buttons["看全部"].tap()
        pause(1.2)
        app.buttons["金华市"].tap()
        pause(2)
        app.buttons["婺城区"].tap()
        pause(1.5)
        app.buttons["看全部单"].tap()
        pause(3)
    }

    /// 来回翻日子、开合单子，看有没有掉帧
    func testSmoothness() {
        open()
        XCTAssertTrue(app.staticTexts["今天"].firstMatch.waitForExistence(timeout: 10))
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric, XCTMemoryMetric(application: app)], options: options) {
            app.staticTexts["金华站"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 0.8)
            app.scrollViews.firstMatch.swipeUp()
            app.scrollViews.firstMatch.swipeDown()
            app.staticTexts["金华站"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 0.8)
        }
    }
}
