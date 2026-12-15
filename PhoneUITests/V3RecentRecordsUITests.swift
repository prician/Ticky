import Foundation
import XCTest

@MainActor
final class V3RecentRecordsUITests: XCTestCase {
    func test记录卡渲染与健康提示阈值() {
        let fullHistoryApp = launchApp(recordCount: 15)
        fullHistoryApp.tabBars.buttons.element(boundBy: 1).tap()

        XCTAssertTrue(
            element("workoutRecordTitle", in: fullHistoryApp)
                .waitForExistence(timeout: 4)
        )
        XCTAssertTrue(element("workoutRecordDate", in: fullHistoryApp).exists)
        XCTAssertEqual(
            fullHistoryApp.staticTexts["workoutRecordDuration"].firstMatch.label,
            "1:00:00"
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
        XCTAssertTrue(element("workoutRecordRestoreButton", in: fullHistoryApp).exists)

        let healthPrompt = fullHistoryApp.buttons["recentRecordsHealthPrompt"]
        scrollUntilVisible(healthPrompt, in: fullHistoryApp)
        XCTAssertTrue(healthPrompt.exists)

        fullHistoryApp.terminate()

        let underLimitApp = launchApp(recordCount: 14)
        underLimitApp.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(
            element("workoutRecordTitle", in: underLimitApp)
                .waitForExistence(timeout: 4)
        )
        scrollToBottom(in: underLimitApp)
        XCTAssertFalse(underLimitApp.buttons["recentRecordsHealthPrompt"].exists)
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: identifier)
            .firstMatch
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
