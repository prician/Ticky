import XCTest

@MainActor
final class TickyPhoneUITests: XCTestCase {
    func test首次启动显示默认180BPM() {
        let app = launchFreshApp()

        XCTAssertEqual(app.staticTexts["bpmValue"].label, "180")
    }

    func test加减按钮每次调整1BPM() {
        let app = launchFreshApp()

        let increase = app.buttons["bpmIncreaseButton"]
        let decrease = app.buttons["bpmDecreaseButton"]
        XCTAssertTrue(increase.waitForExistence(timeout: 3))
        XCTAssertTrue(decrease.waitForExistence(timeout: 3))

        increase.tap()
        XCTAssertEqual(app.staticTexts["bpmValue"].label, "181")

        decrease.tap()
        XCTAssertEqual(app.staticTexts["bpmValue"].label, "180")
    }

    func testBPM边界80和240不能越界() {
        let app = launchFreshApp()
        let slider = app.sliders["bpmSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 3))

        slider.adjust(toNormalizedSliderPosition: 0)
        let decrease = app.buttons["bpmDecreaseButton"]
        for _ in 0..<10 { decrease.tap() }
        XCTAssertEqual(app.staticTexts["bpmValue"].label, "80")

        slider.adjust(toNormalizedSliderPosition: 1)
        let increase = app.buttons["bpmIncreaseButton"]
        for _ in 0..<10 { increase.tap() }
        XCTAssertEqual(app.staticTexts["bpmValue"].label, "240")
    }

    func test滑杆与BPM数字保持同一合法值() {
        let app = launchFreshApp()
        let slider = app.sliders["bpmSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 3))

        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.625, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))

        let adjustedBPM = app.staticTexts["bpmValue"].label
        XCTAssertNotEqual(adjustedBPM, "180")
        let value = Int(adjustedBPM) ?? 0
        XCTAssertTrue(80...240 ~= value, "滑杆应产生合法 BPM，实际为 \(adjustedBPM)")
    }

    func test快速连续修改后重启恢复最终BPM() {
        let app = launchFreshApp()
        let slider = app.sliders["bpmSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 3))

        slider.adjust(toNormalizedSliderPosition: 0.1)
        slider.adjust(toNormalizedSliderPosition: 0.55)
        slider.adjust(toNormalizedSliderPosition: 0.9)
        let finalBPM = app.staticTexts["bpmValue"].label

        app.terminate()
        app.launchArguments = []
        app.launch()

        XCTAssertTrue(app.staticTexts["bpmValue"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["bpmValue"].label, finalBPM)
    }

    func test页面没有保存播放或远程控制且不虚假同步() {
        let app = launchFreshApp()

        XCTAssertTrue(app.staticTexts["watchPrompt"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["watchPrompt"].label, "在手表上开始")
        XCTAssertTrue(app.staticTexts["syncStatus"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["syncStatus"].label, "尚未同步")
        XCTAssertFalse(app.staticTexts["已同步"].exists)
        XCTAssertEqual(app.tabBars.count, 0)

        for label in ["保存", "播放", "暂停", "继续", "结束"] {
            XCTAssertFalse(app.buttons[label].exists, "不应出现 \(label) 按钮")
        }
        XCTAssertEqual(app.buttons.count, 2)
    }

    private func launchFreshApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-reset-bpm"]
        app.launch()

        let bpmValue = app.staticTexts["bpmValue"]
        XCTAssertTrue(bpmValue.waitForExistence(timeout: 3))
        return app
    }
}
