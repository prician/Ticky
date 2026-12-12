import XCTest
@testable import TickyAudio

final class AudioSessionConfigurationTests: XCTestCase {
    func testWatch节拍音频使用系统默认路由策略() {
        XCTAssertEqual(
            AudioSessionConfiguration.watchMetronomeRoutePolicy,
            .systemDefault
        )
    }
}
