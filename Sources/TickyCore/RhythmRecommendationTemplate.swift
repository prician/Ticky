import Foundation

public enum RhythmRecommendationTemplate: String, CaseIterable, Identifiable, Sendable {
    case superSlowJog = "超慢跑"
    case running = "跑步"

    public var id: String {
        switch self {
        case .superSlowJog:
            "superSlowJog"
        case .running:
            "running"
        }
    }

    public var rhythmName: String {
        rawValue
    }

    public var stages: [RhythmStage] {
        let bpmValues: [Int]
        switch self {
        case .superSlowJog:
            bpmValues = [160, 180, 160]
        case .running:
            bpmValues = [170, 180, 170]
        }

        let stageSpecifications: [(name: String, durationSeconds: Int)] = [
            ("热身", 600),
            ("正式跑步", 1_800),
            ("放松", 600),
        ]

        return stageSpecifications.enumerated().map { index, specification in
            RhythmStage(
                name: specification.name,
                durationSeconds: specification.durationSeconds,
                bpm: BPM(bpmValues[index])!
            )!
        }
    }
}
