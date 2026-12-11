import XCTest
import TickyCore

final class AdaptiveScaleTests: XCTestCase {
    func test基准屏宽保持原始布局值() {
        let scale = AdaptiveScale(screenWidth: 184, referenceWidth: 184)

        XCTAssertEqual(scale.adapt(15), 15)
        XCTAssertEqual(scale.adapt(50), 50)
    }

    func test小屏按比例缩小并遵守最小边界() {
        let compactScale = AdaptiveScale(screenWidth: 162, referenceWidth: 184)
        let minimumScale = AdaptiveScale(screenWidth: 80, referenceWidth: 184)

        XCTAssertEqual(compactScale.adapt(46), 40.5, accuracy: 0.000_001)
        XCTAssertEqual(minimumScale.adapt(50), 42.5, accuracy: 0.000_001)
    }

    func test大屏按比例放大并遵守最大边界() {
        let largeScale = AdaptiveScale(screenWidth: 430, referenceWidth: 393)
        let maximumScale = AdaptiveScale(screenWidth: 800, referenceWidth: 393)

        XCTAssertEqual(largeScale.adapt(64), 70.0254452926, accuracy: 0.000_001)
        XCTAssertEqual(maximumScale.adapt(50), 57.5, accuracy: 0.000_001)
    }

    func test无效屏宽不会产生负值或零尺寸() {
        let scale = AdaptiveScale(screenWidth: 0, referenceWidth: 184)

        XCTAssertEqual(scale.adapt(44), 37.4, accuracy: 0.000_001)
        XCTAssertEqual(scale.adapt(0), 0)
    }
}
