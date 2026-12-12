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

    func testG电子柔和节拍末尾平滑归零避免截断爆音() throws {
        let sampleRate = 44_100.0
        let accents: [BeatAccent] = [.heavy, .light, .regular]

        for accent in accents {
            let tick = try XCTUnwrap(
                TickSoundRenderer.render(beatAccent: accent, sampleRate: sampleRate)
            )
            let lastSample = try XCTUnwrap(tick.samples.last)
            XCTAssertEqual(
                lastSample,
                0,
                accuracy: 1e-7,
                "\(accent) tick must fade to zero at its tail"
            )
        }
    }

    func testG电子柔和节拍重音尾音自然衰减() throws {
        let sampleRate = 44_100.0
        let heavy = try XCTUnwrap(
            TickSoundRenderer.render(beatAccent: .heavy, sampleRate: sampleRate)
        )

        XCTAssertGreaterThanOrEqual(
            audibleTailDuration(of: heavy, sampleRate: sampleRate),
            0.034,
            "heavy tick must retain the reference's audible decay instead of truncating early"
        )
    }

    private func audibleTailDuration(
        of tick: RenderedTick,
        sampleRate: Double
    ) -> Double {
        let threshold = tick.peak * 0.01
        let peakFrame = tick.samples.indices.max {
            abs(tick.samples[$0]) < abs(tick.samples[$1])
        } ?? 0
        let lastAudibleFrame = tick.samples.indices.last {
            $0 >= peakFrame && abs(tick.samples[$0]) >= threshold
        } ?? peakFrame
        return Double(lastAudibleFrame - peakFrame) / sampleRate
    }
}
