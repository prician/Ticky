import XCTest
import TickyCore

final class AudioRouteHealthTests: XCTestCase {
    func test音频引擎运行但没有路由输出时仍视为可播放() {
        let health = AudioRouteHealth(
            engineIsRunning: true,
            reportedOutputCount: 0
        )

        XCTAssertTrue(health.isUsable)
    }

    func test音频引擎停止时即使报告路由输出仍视为不可播放() {
        let health = AudioRouteHealth(
            engineIsRunning: false,
            reportedOutputCount: 1
        )

        XCTAssertFalse(health.isUsable)
    }
}
