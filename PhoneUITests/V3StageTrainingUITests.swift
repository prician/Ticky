import Foundation
import XCTest

@MainActor
final class V3StageTrainingUITests: XCTestCase {
    func test阶段训练支持编辑预设替换与暂停调速执行() {
        let app = launchApp()

        let settingsButton = app.buttons["stageTrainingSettingsButton"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 4))
        settingsButton.tap()

        let enabledToggle = app.switches["stageTrainingEnabledToggle"]
        XCTAssertTrue(enabledToggle.waitForExistence(timeout: 4))
        if (enabledToggle.value as? String) != "1" {
            enabledToggle.tap()
        }

        replaceText(in: app, identifier: "stageTrainingDurationField_0", with: "5")
        replaceText(in: app, identifier: "stageTrainingBPMField_0", with: "160")
        replaceText(in: app, identifier: "stageTrainingDurationField_1", with: "10")
        replaceText(in: app, identifier: "stageTrainingBPMField_1", with: "180")

        XCTAssertEqual(
            app.textFields["stageTrainingDurationField_0"].value as? String,
            "5"
        )
        XCTAssertEqual(
            app.textFields["stageTrainingBPMField_0"].value as? String,
            "160"
        )

        let presetButton = app.buttons["stageTrainingRunningPresetButton"]
        scrollToHittable(presetButton, in: app)
        presetButton.tap()

        let thirdDuration = app.textFields["stageTrainingDurationField_2"]
        scrollToHittable(thirdDuration, in: app)
        XCTAssertEqual(thirdDuration.value as? String, "10")
        XCTAssertEqual(
            app.textFields["stageTrainingBPMField_2"].value as? String,
            "170"
        )
        XCTAssertFalse(app.staticTexts["stageTrainingStageTitle_3"].exists)

        let doneButton = app.buttons["stageTrainingDoneButton"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 3))
        doneButton.tap()

        let homeSummary = app.staticTexts["stageTrainingSummary"]
        XCTAssertTrue(homeSummary.waitForExistence(timeout: 3))
        XCTAssertTrue(homeSummary.label.contains("3"))
        XCTAssertTrue(homeSummary.label.contains("50"))

        let startButton = app.buttons["stageTrainingStartButton"]
        XCTAssertTrue(startButton.waitForExistence(timeout: 4))
        startButton.tap()

        let pauseButton = app.buttons["stageTrainingPauseButton"]
        XCTAssertTrue(pauseButton.waitForExistence(timeout: 8))
        pauseButton.tap()

        XCTAssertTrue(app.staticTexts["stageTrainingOnlyThisStage"].waitForExistence(timeout: 3))
        app.buttons["stageTrainingBPMIncreaseButton"].tap()
        waitForLabel(app.staticTexts["stageTrainingAdjustedBPMValue"], "171")

        app.buttons["stageTrainingResumeButton"].tap()
        XCTAssertTrue(app.buttons["stageTrainingPauseButton"].waitForExistence(timeout: 3))
        app.buttons["stageTrainingEndButton"].tap()
        let confirmEnd = app.buttons["confirmEndAndSaveButton"].firstMatch
        XCTAssertTrue(confirmEnd.waitForExistence(timeout: 3))
        confirmEnd.tap()
        XCTAssertTrue(app.buttons["stageTrainingStartButton"].waitForExistence(timeout: 4))
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-reset"]
        app.launch()
        return app
    }

    private func replaceText(in app: XCUIApplication, identifier: String, with text: String) {
        let field = app.textFields[identifier]
        scrollToHittable(field, in: app)
        field.tap()
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        let deleteKey = String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20)
        field.typeText(deleteKey + text)
    }

    private func scrollToHittable(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 4))
        for _ in 0..<8 where !element.isHittable {
            if app.collectionViews.firstMatch.exists {
                app.collectionViews.firstMatch.swipeUp()
            } else {
                app.swipeUp()
            }
        }
        XCTAssertTrue(element.isHittable)
    }

    private func waitForLabel(_ element: XCUIElement, _ label: String) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", label),
            object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 4), .completed)
    }
}
