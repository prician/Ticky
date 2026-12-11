import Foundation
import XCTest

@MainActor
final class TickyPhoneUITests: XCTestCase {
    func test00首次启动显示默认180BPM() {
        // 每个 UI 测试通过启动参数清除持久化状态，保证首次展示独立可重复。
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
        app.launchArguments = []
        app.launch()

        XCTAssertTrue(app.staticTexts["bpmValue"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["bpmValue"].label, finalBPM)
    }

    func test启动显示三个Tab且顺序为节拍节奏记录() {
        let app = launchApp()

        XCTAssertEqual(app.tabBars.count, 1)
        let tabs = app.tabBars.buttons
        XCTAssertEqual(tabs.count, 3)
        XCTAssertEqual(tabs.element(boundBy: 0).label, "节拍")
        XCTAssertEqual(tabs.element(boundBy: 1).label, "节奏")
        XCTAssertEqual(tabs.element(boundBy: 2).label, "记录")
        XCTAssertTrue(tabs["节拍"].isSelected)
    }

    func test节拍Tab提供开始暂停继续结束且不依赖手表() {
        let app = launchApp()

        XCTAssertFalse(app.staticTexts["watchPrompt"].exists)
        let syncStatus = app.staticTexts["syncStatus"]
        XCTAssertTrue(syncStatus.waitForExistence(timeout: 3))
        XCTAssertTrue(
            ["等待同步", "暂无法同步", "已更新"].contains(syncStatus.label),
            "同步状态必须反映真实状态，实际为 \(syncStatus.label)"
        )
        XCTAssertFalse(app.staticTexts["已同步"].exists)
        XCTAssertFalse(syncStatus.label.contains("对方已接收"))
        XCTAssertFalse(app.buttons["保存"].exists)

        app.buttons["startButton"].tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 3))
        app.buttons["pauseButton"].tap()
        XCTAssertTrue(app.buttons["resumeButton"].waitForExistence(timeout: 3))
        app.buttons["resumeButton"].tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 3))
        app.buttons["endButton"].tap()
        XCTAssertTrue(app.buttons["startButton"].waitForExistence(timeout: 3))
    }

    func test节奏Tab支持创建编辑左滑删除和选择且不自动播放() {
        let app = launchApp()
        app.tabBars.buttons["节奏"].tap()

        let defaultRow = app.buttons["rhythmRow_180 BPM"]
        XCTAssertTrue(defaultRow.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["单段节奏 · 180 BPM"].exists)

        let addButton = app.buttons["addRhythmButton"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 3))
        addButton.tap()

        let nameField = app.textFields["rhythmNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 3))
        nameField.tap()
        nameField.typeText("轻松跑")

        let increase = app.buttons["rhythmBPMIncreaseButton"]
        XCTAssertTrue(increase.waitForExistence(timeout: 3))
        increase.tap()
        XCTAssertEqual(app.staticTexts["rhythmBPMValue"].label, "181")
        app.buttons["saveRhythmButton"].tap()

        let createdRow = app.buttons["rhythmRow_轻松跑"]
        XCTAssertTrue(createdRow.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["单段节奏 · 181 BPM"].exists)

        createdRow.tap()
        XCTAssertTrue(app.staticTexts["rhythmToast"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["rhythmToast"].label, "已切换当前节奏")

        app.tabBars.buttons["节拍"].tap()
        XCTAssertEqual(app.staticTexts["currentRhythmTitle"].label, "轻松跑")
        XCTAssertEqual(app.staticTexts["bpmValue"].label, "181")
        XCTAssertTrue(app.buttons["startButton"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["pauseButton"].exists)

        app.tabBars.buttons["节奏"].tap()
        XCTAssertTrue(createdRow.waitForExistence(timeout: 3))
        createdRow.swipeLeft()

        let editAction = app.buttons["编辑"]
        XCTAssertTrue(editAction.waitForExistence(timeout: 3))
        editAction.tap()

        let editIncrease = app.buttons["rhythmBPMIncreaseButton"]
        XCTAssertTrue(editIncrease.waitForExistence(timeout: 3))
        editIncrease.tap()
        app.buttons["saveRhythmButton"].tap()
        XCTAssertTrue(app.staticTexts["单段节奏 · 182 BPM"].waitForExistence(timeout: 3))

        let editedRow = app.buttons["rhythmRow_轻松跑"]
        XCTAssertTrue(editedRow.waitForExistence(timeout: 3))
        editedRow.swipeLeft()

        let deleteAction = app.buttons["删除"]
        XCTAssertTrue(deleteAction.waitForExistence(timeout: 3))
        deleteAction.tap()

        app.tabBars.buttons["节拍"].tap()
        XCTAssertEqual(app.staticTexts["currentRhythmTitle"].label, "180 BPM")
        XCTAssertEqual(app.staticTexts["bpmValue"].label, "180")
        XCTAssertTrue(app.buttons["startButton"].waitForExistence(timeout: 3))
    }

    func test播放中切换节奏被阻止并显示PRD提示() {
        let app = launchApp()
        app.tabBars.buttons["节奏"].tap()

        let addButton = app.buttons["addRhythmButton"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 3))
        addButton.tap()

        let nameField = app.textFields["rhythmNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 3))
        nameField.tap()
        nameField.typeText("临时节奏")
        app.buttons["saveRhythmButton"].tap()

        app.tabBars.buttons["节拍"].tap()
        let startButton = app.buttons["startButton"]
        XCTAssertTrue(startButton.waitForExistence(timeout: 3))
        startButton.tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 3))
        let originalRhythm = app.staticTexts["currentRhythmTitle"].label

        app.tabBars.buttons["节奏"].tap()
        let otherRow = app.buttons["rhythmRow_临时节奏"]
        XCTAssertTrue(otherRow.waitForExistence(timeout: 3))
        otherRow.tap()

        let toast = app.staticTexts["rhythmToast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 3))
        XCTAssertEqual(toast.label, "请先结束当前节拍后再切换节奏")

        app.tabBars.buttons["节拍"].tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["currentRhythmTitle"].label, originalRhythm)
        app.buttons["endButton"].tap()
    }

    func test播放和暂停中当前节奏编辑删除被阻止并显示PRD提示() {
        let app = launchApp()
        app.tabBars.buttons["节奏"].tap()

        let addButton = app.buttons["addRhythmButton"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 3))
        addButton.tap()

        let nameField = app.textFields["rhythmNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 3))
        nameField.tap()
        nameField.typeText("锁定节奏")
        app.buttons["saveRhythmButton"].tap()

        let row = app.buttons["rhythmRow_锁定节奏"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()

        app.tabBars.buttons["节拍"].tap()
        let startButton = app.buttons["startButton"]
        XCTAssertTrue(startButton.waitForExistence(timeout: 3))
        startButton.tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 3))

        app.tabBars.buttons["节奏"].tap()
        assert当前节奏编辑删除被阻止(app, row: row)

        app.tabBars.buttons["节拍"].tap()
        app.buttons["pauseButton"].tap()
        XCTAssertTrue(app.buttons["resumeButton"].waitForExistence(timeout: 3))

        app.tabBars.buttons["节奏"].tap()
        assert当前节奏编辑删除被阻止(app, row: row)

        app.tabBars.buttons["节拍"].tap()
        app.buttons["endButton"].tap()
    }

    func test运动记录展示执行快照和实际时长且点击载入不自动开始() {
        let app = launchApp()
        app.tabBars.buttons["节奏"].tap()

        let addButton = app.buttons["addRhythmButton"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 3))
        addButton.tap()

        let nameField = app.textFields["rhythmNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 3))
        nameField.tap()
        nameField.typeText("记录快照")
        app.buttons["rhythmBPMIncreaseButton"].tap()
        app.buttons["saveRhythmButton"].tap()

        let row = app.buttons["rhythmRow_记录快照"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()

        app.tabBars.buttons["节拍"].tap()
        XCTAssertTrue(app.buttons["startButton"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["currentRhythmTitle"].label, "记录快照")
        XCTAssertEqual(app.staticTexts["bpmValue"].label, "181")
        app.buttons["startButton"].tap()
        Thread.sleep(forTimeInterval: 1.1)
        app.buttons["endButton"].tap()

        app.tabBars.buttons["记录"].tap()
        let recordRow = firstRecordRow(app)
        XCTAssertTrue(recordRow.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["记录快照"].exists)
        XCTAssertTrue(app.staticTexts["已完成"].exists)
        XCTAssertTrue(app.staticTexts["切换节奏"].exists)
        let duration = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@", "实际时长 ")
        ).firstMatch
        XCTAssertTrue(duration.waitForExistence(timeout: 3))

        recordRow.tap()
        let toast = app.staticTexts["recordToast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 3))
        XCTAssertEqual(toast.label, "已切换当前节奏")
        XCTAssertTrue(app.tabBars.buttons["记录"].isSelected)

        app.tabBars.buttons["节拍"].tap()
        XCTAssertEqual(app.staticTexts["currentRhythmTitle"].label, "记录快照")
        XCTAssertEqual(app.staticTexts["bpmValue"].label, "181")
        XCTAssertTrue(app.buttons["startButton"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["pauseButton"].exists)
    }

    func test播放和暂停中点击运动记录被阻止并显示共同Toast() throws {
        let app = launchApp()
        app.buttons["startButton"].tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 3))
        app.buttons["endButton"].tap()

        app.tabBars.buttons["记录"].tap()
        let recordRow = firstRecordRow(app)
        XCTAssertTrue(recordRow.waitForExistence(timeout: 3))

        app.tabBars.buttons["节拍"].tap()
        let startButton = app.buttons["startButton"]
        XCTAssertTrue(startButton.waitForExistence(timeout: 3))
        startButton.tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 3))
        let originalRhythm = app.staticTexts["currentRhythmTitle"].label

        app.tabBars.buttons["记录"].tap()
        recordRow.tap()
        let toast = app.staticTexts["recordToast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 3))
        XCTAssertEqual(toast.label, "请先结束当前节拍后再切换节奏")

        app.tabBars.buttons["节拍"].tap()
        XCTAssertTrue(app.buttons["pauseButton"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["currentRhythmTitle"].label, originalRhythm)
        app.buttons["pauseButton"].tap()
        XCTAssertTrue(app.buttons["resumeButton"].waitForExistence(timeout: 3))

        app.tabBars.buttons["记录"].tap()
        recordRow.tap()
        XCTAssertTrue(toast.waitForExistence(timeout: 3))
        XCTAssertEqual(toast.label, "请先结束当前节拍后再切换节奏")

        app.tabBars.buttons["节拍"].tap()
        XCTAssertTrue(app.buttons["resumeButton"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["currentRhythmTitle"].label, originalRhythm)
        app.buttons["endButton"].tap()
    }

    private func launchApp(reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = reset ? ["--ui-testing-reset"] : []
        app.launch()

        let bpmValue = app.staticTexts["bpmValue"]
        XCTAssertTrue(bpmValue.waitForExistence(timeout: 3))
        return app
    }

    private func assert当前节奏编辑删除被阻止(
        _ app: XCUIApplication,
        row: XCUIElement
    ) {
        row.swipeLeft()
        let editAction = app.buttons["编辑"]
        XCTAssertTrue(editAction.waitForExistence(timeout: 3))
        editAction.tap()

        let toast = app.staticTexts["rhythmToast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 3))
        XCTAssertEqual(toast.label, "请先结束当前节拍后再切换节奏")
        XCTAssertFalse(app.textFields["rhythmNameField"].exists)
        XCTAssertTrue(row.exists)

        row.swipeLeft()
        let deleteAction = app.buttons["删除"]
        XCTAssertTrue(deleteAction.waitForExistence(timeout: 3))
        deleteAction.tap()

        XCTAssertTrue(toast.waitForExistence(timeout: 3))
        XCTAssertEqual(toast.label, "请先结束当前节拍后再切换节奏")
        XCTAssertTrue(row.exists)
    }

    private func firstRecordRow(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "recordRow_")
        ).firstMatch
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
