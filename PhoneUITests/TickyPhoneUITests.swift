import Foundation
import XCTest

@MainActor
final class TickyPhoneUITests: XCTestCase {
    func test两Tab与固定步频开始暂停调速结束主流程() {
        let app = launchApp()

        XCTAssertEqual(app.tabBars.count, 1)
        XCTAssertEqual(app.tabBars.buttons.count, 2)
        XCTAssertTrue(app.tabBars.buttons.element(boundBy: 0).isSelected)

        XCTAssertEqual(app.staticTexts["bpmValue"].label, "180")
        XCTAssertEqual(app.staticTexts["cadenceUnit"].label, "spm")
        XCTAssertFalse(app.buttons["sessionTimerShortcutOff"].exists)
        XCTAssertFalse(app.buttons["sessionTimerShortcut15"].exists)
        XCTAssertTrue(app.buttons["sessionTimerPicker"].exists)
        XCTAssertTrue(app.buttons["bpmDecreaseButton"].exists)
        XCTAssertTrue(app.buttons["bpmIncreaseButton"].exists)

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
        let confirmEnd = app.buttons["confirmEndAndSaveButton"].firstMatch
        XCTAssertTrue(confirmEnd.waitForExistence(timeout: 3))
        confirmEnd.tap()

        XCTAssertTrue(app.buttons["startButton"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["workoutToast"].waitForExistence(timeout: 3))

        app.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["workoutRecordTitle"].waitForExistence(timeout: 3))
    }

    func test时间面板快捷选项与精确时长选择() {
        let app = launchApp()

        app.buttons["sessionTimerPicker"].tap()

        for minutes in [10, 15, 30, 45, 60] {
            XCTAssertTrue(app.buttons["sessionTimerOption\(minutes)"].waitForExistence(timeout: 3))
        }
        XCTAssertTrue(app.buttons["sessionTimerOptionOff"].exists)
        XCTAssertTrue(app.buttons["sessionTimerCustomApplyButton"].exists)

        app.buttons["sessionTimerOption45"].tap()
        app.buttons["sessionTimerCustomApplyButton"].tap()

        XCTAssertTrue(app.buttons["sessionTimerPicker"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["sessionTimerPicker"].label.contains("45"))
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
