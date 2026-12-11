import XCTest

@MainActor
final class TickyPhoneUITests: XCTestCase {
    func test00首次启动显示默认180BPM() {
        // 首次安装状态由模拟器侧卸载 App 保证；测试进程内卸载后无法重装。
        let app = launchApp()

        XCTAssertEqual(app.staticTexts["bpmValue"].label, "180")
    }

    func test加减按钮每次调整1BPM() throws {
        let app = launchApp()

        let increase = app.buttons["bpmIncreaseButton"]
        let decrease = app.buttons["bpmDecreaseButton"]
        let slider = app.sliders["bpmSlider"]
        XCTAssertTrue(increase.waitForExistence(timeout: 3))
        XCTAssertTrue(decrease.waitForExistence(timeout: 3))
        XCTAssertTrue(slider.waitForExistence(timeout: 3))
        moveToBoundary(240, app: app, slider: slider)

        decrease.tap()
        waitForBPM(app, "239")
        increase.tap()
        waitForBPM(app, "240")
    }

    func testBPM边界80和240不能越界() {
        let app = launchApp()
        let slider = app.sliders["bpmSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 3))
        moveToBoundary(80, app: app, slider: slider)

        let decrease = app.buttons["bpmDecreaseButton"]
        XCTAssertTrue(decrease.waitForExistence(timeout: 3))
        for _ in 0..<10 { decrease.tap() }
        waitForBPM(app, "80")

        moveToBoundary(240, app: app, slider: slider)
        let increase = app.buttons["bpmIncreaseButton"]
        XCTAssertTrue(increase.waitForExistence(timeout: 3))
        for _ in 0..<10 { increase.tap() }
        waitForBPM(app, "240")
    }

    func test滑杆与BPM数字保持同一合法值() {
        let app = launchApp()
        let slider = app.sliders["bpmSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 3))

        moveToBoundary(240, app: app, slider: slider)
        slider.adjust(toNormalizedSliderPosition: 0.5)
        waitForBPMChange(app, from: "240")

        let adjustedBPM = app.staticTexts["bpmValue"].label
        let value = Int(adjustedBPM) ?? 0
        XCTAssertTrue(80...240 ~= value, "滑杆应产生合法 BPM，实际为 \(adjustedBPM)")
    }

    func test快速连续修改后重启恢复最终BPM() {
        let app = launchApp()
        let slider = app.sliders["bpmSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 3))

        moveToBoundary(240, app: app, slider: slider)
        let firstBPM = app.staticTexts["bpmValue"].label
        slider.adjust(toNormalizedSliderPosition: 0.1)
        waitForBPMChange(app, from: firstBPM)
        let secondBPM = app.staticTexts["bpmValue"].label
        slider.adjust(toNormalizedSliderPosition: 0.55)
        waitForBPMChange(app, from: secondBPM)
        let thirdBPM = app.staticTexts["bpmValue"].label
        slider.adjust(toNormalizedSliderPosition: 0.9)
        waitForBPMChange(app, from: thirdBPM)
        let finalBPM = app.staticTexts["bpmValue"].label

        app.terminate()
        app.launch()

        XCTAssertTrue(app.staticTexts["bpmValue"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["bpmValue"].label, finalBPM)
    }

    func test页面没有保存播放或远程控制且不虚假同步() {
        let app = launchApp()

        XCTAssertTrue(app.staticTexts["watchPrompt"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["watchPrompt"].label, "在手表上开始")
        let syncStatus = app.staticTexts["syncStatus"]
        XCTAssertTrue(syncStatus.waitForExistence(timeout: 3))
        XCTAssertTrue(
            ["等待同步", "暂无法同步", "已更新"].contains(syncStatus.label),
            "同步状态必须反映真实状态，实际为 \(syncStatus.label)"
        )
        XCTAssertFalse(app.staticTexts["已同步"].exists)
        XCTAssertFalse(syncStatus.label.contains("对方已接收"))
        XCTAssertEqual(app.tabBars.count, 0)

        for label in ["保存", "播放", "暂停", "继续", "结束"] {
            XCTAssertFalse(app.buttons[label].exists, "不应出现 \(label) 按钮")
        }
        XCTAssertEqual(app.buttons.count, 2)
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()

        let bpmValue = app.staticTexts["bpmValue"]
        XCTAssertTrue(bpmValue.waitForExistence(timeout: 3))
        return app
    }

    private func moveToBoundary(_ boundary: Int, app: XCUIApplication, slider: XCUIElement) {
        let buttonIdentifier = boundary == 80 ? "bpmDecreaseButton" : "bpmIncreaseButton"
        let button = app.buttons[buttonIdentifier]
        XCTAssertTrue(button.waitForExistence(timeout: 3))

        slider.adjust(toNormalizedSliderPosition: boundary == 80 ? 0 : 1)

        let bpmValue = app.staticTexts["bpmValue"]
        for _ in 0..<200 {
            guard Int(bpmValue.label) != boundary else { break }
            button.tap()
        }
        waitForBPM(app, "\(boundary)")
    }

    private func waitForBPM(_ app: XCUIApplication, _ expected: String) {
        let bpmValue = app.staticTexts["bpmValue"]
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", expected),
            object: bpmValue
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 3), .completed)
    }

    private func waitForBPMChange(_ app: XCUIApplication, from original: String) {
        let bpmValue = app.staticTexts["bpmValue"]
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", original),
            object: bpmValue
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 3), .completed)
    }
}
