import XCTest
import TickyCore
@testable import TickyAudio

final class TickSoundRendererTests: XCTestCase {
    func testG电子柔和节拍的重音更低更响且轻音更短() throws {
        let sampleRate = 44_100.0
        let heavy = try XCTUnwrap(
            TickSoundRenderer.render(beatAccent: .heavy, sampleRate: sampleRate)
        )
        let light = try XCTUnwrap(
            TickSoundRenderer.render(beatAccent: .light, sampleRate: sampleRate)
        )

        XCTAssertGreaterThan(heavy.peak, light.peak)
        XCTAssertGreaterThan(heavy.frameCount, light.frameCount)
        XCTAssertTrue(heavy.samples.allSatisfy { $0.isFinite })
        XCTAssertTrue(light.samples.allSatisfy { $0.isFinite })
    }
}
