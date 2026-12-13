import Foundation
import XCTest

@MainActor
final class TickyPhoneUITests: XCTestCase {
    func test两Tab与固定步频开始暂停调速结束主流程() {
        let app = launchApp()

        XCTAssertEqual(app.tabBars.count, 1)
        XCTAssertEqual(app.tabBars.buttons.count, 2)
        XCTAssertEqual(app.tabBars.buttons.element(boundBy: 0).label, "首页")
        XCTAssertEqual(app.tabBars.buttons.element(boundBy: 1).label, "记录")
        XCTAssertTrue(app.tabBars.buttons["首页"].isSelected)

        XCTAssertEqual(app.staticTexts["bpmValue"].label, "180")
        XCTAssertEqual(app.staticTexts["cadenceUnit"].label, "spm")
        XCTAssertTrue(app.buttons["sessionTimerShortcutOff"].exists)
        XCTAssertTrue(app.buttons["sessionTimerShortcut15"].exists)
        XCTAssertTrue(app.buttons["sessionTimerShortcut20"].exists)
        XCTAssertTrue(app.buttons["sessionTimerShortcut30"].exists)
        XCTAssertTrue(app.buttons["sessionTimerPicker"].exists)
        XCTAssertFalse(app.staticTexts["当前节奏"].exists)
        XCTAssertFalse(app.buttons["节奏"].exists)

        app.buttons["startButton"].tap()
        let countdownValue = app.staticTexts["countdownValue"]
        XCTAssertTrue(countdownValue.waitForExistence(timeout: 2))
        XCTAssertTrue((1...3).contains(Int(countdownValue.label) ?? 0))
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["workoutBPMIncreaseButton"].exists)

        app.buttons["pauseButton"].tap()
        XCTAssertTrue(app.buttons["resumeButton"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["workoutBPMIncreaseButton"].waitForExistence(timeout: 3))
        app.buttons["workoutBPMIncreaseButton"].tap()
        XCTAssertEqual(app.staticTexts["workoutBPMValue"].label, "181 spm")

        app.buttons["resumeButton"].tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["workoutBPMIncreaseButton"].exists)

        app.buttons["endButton"].tap()
        let confirmEnd = app.buttons["结束并保存"]
        XCTAssertTrue(confirmEnd.waitForExistence(timeout: 3))
        confirmEnd.tap()

        XCTAssertTrue(app.buttons["startButton"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["workoutToast"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["workoutToast"].label, "运动已保存")

        app.tabBars.buttons["记录"].tap()
        XCTAssertTrue(app.staticTexts["workoutRecordTitle"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["workoutRecordTitle"].firstMatch.label.hasPrefix("单段 · "))
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset"]
        app.launch()

        let bpmValue = app.staticTexts["bpmValue"]
        XCTAssertTrue(bpmValue.waitForExistence(timeout: 3))
        return app
    }
}
