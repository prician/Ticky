import Foundation
import XCTest

@MainActor
final class V3RecentRecordsUITests: XCTestCase {
    func test记录卡渲染与健康提示阈值() {
        let fullHistoryApp = launchApp(recordCount: 15)
        fullHistoryApp.tabBars.buttons["记录"].tap()

        XCTAssertTrue(
            fullHistoryApp.staticTexts["workoutRecordTitle"]
                .firstMatch
                .waitForExistence(timeout: 4)
        )
        XCTAssertTrue(fullHistoryApp.staticTexts["workoutRecordDate"].firstMatch.exists)
        XCTAssertEqual(
            fullHistoryApp.staticTexts["workoutRecordDuration"].firstMatch.label,
            "01:00:00"
        )
        XCTAssertEqual(
            fullHistoryApp.staticTexts["workoutRecordDistance"].firstMatch.label,
            "5.00 km"
        )
        XCTAssertEqual(
            fullHistoryApp.staticTexts["workoutRecordEnergy"].firstMatch.label,
            "320 kcal"
        )
        XCTAssertEqual(
            fullHistoryApp.staticTexts["workoutRecordPace"].firstMatch.label,
            "5'00\"/km"
        )
        XCTAssertTrue(
            fullHistoryApp.buttons["workoutRecordRestoreButton"].firstMatch.exists
        )

        let healthPrompt = fullHistoryApp.buttons["recentRecordsHealthPrompt"]
        scrollUntilVisible(healthPrompt, in: fullHistoryApp)
        XCTAssertEqual(healthPrompt.label, "完整记录在「健康」中查看")

        fullHistoryApp.terminate()

        let underLimitApp = launchApp(recordCount: 14)
        underLimitApp.tabBars.buttons["记录"].tap()
        XCTAssertTrue(
            underLimitApp.staticTexts["workoutRecordTitle"]
                .firstMatch
                .waitForExistence(timeout: 4)
        )
        scrollToBottom(in: underLimitApp)
        XCTAssertFalse(underLimitApp.buttons["recentRecordsHealthPrompt"].exists)
    }

    private func launchApp(recordCount: Int) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing-reset",
            "--ui-testing-records-count=\(recordCount)",
        ]
        app.launch()
        return app
    }

    private func scrollUntilVisible(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<16 where !element.exists {
            app.swipeUp()
        }
        XCTAssertTrue(element.waitForExistence(timeout: 3))
    }

    private func scrollToBottom(in app: XCUIApplication) {
        for _ in 0..<16 {
            app.swipeUp()
        }
    }
}
