import Foundation
import XCTest
import TickyCore

@MainActor
final class RhythmRecommendationTemplateTests: XCTestCase {
    func test超慢跑推荐模板预填三段起始值() throws {
        assertTemplate(
            .superSlowJog,
            rhythmName: "超慢跑",
            stageNames: ["热身", "正式跑步", "放松"],
            durations: [600, 1_800, 600],
            bpms: [160, 180, 160]
        )
    }

    func test跑步推荐模板预填三段起始值() throws {
        assertTemplate(
            .running,
            rhythmName: "跑步",
            stageNames: ["热身", "正式跑步", "放松"],
            durations: [600, 1_800, 600],
            bpms: [170, 180, 170]
        )
    }

    private func assertTemplate(
        _ template: RhythmRecommendationTemplate,
        rhythmName: String,
        stageNames: [String],
        durations: [Int],
        bpms: [Int]
    ) {
        XCTAssertEqual(template.rhythmName, rhythmName)
        XCTAssertEqual(template.stages.map(\.name), stageNames)
        XCTAssertEqual(template.stages.map(\.durationSeconds), durations)
        XCTAssertEqual(template.stages.map(\.bpm), bpms.map { BPM($0)! })
        XCTAssertEqual(
            template.stages.map(\.accentPattern),
            [.heavyLight, .heavyLight, .heavyLight]
        )
    }
}
