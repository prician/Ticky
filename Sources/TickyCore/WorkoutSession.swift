import Foundation

public enum WorkoutMode: String, Codable, Equatable, Sendable {
    case fixedCadence
    case stageTraining
}

public struct FixedCadenceConfiguration: Equatable, Codable, Sendable {
    public let bpm: BPM
    public let singleStageTimer: SingleStageSessionTimer

    public init(
        bpm: BPM,
        singleStageTimer: SingleStageSessionTimer = .off
    ) {
        self.bpm = bpm
        self.singleStageTimer = singleStageTimer
    }
}

public struct WorkoutStage: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let minutes: Int
    public let bpm: BPM

    public var durationSeconds: Int {
        minutes * 60
    }

    public init?(
        id: UUID = UUID(),
        minutes: Int,
        bpm: BPM
    ) {
        guard (1...120).contains(minutes) else { return nil }
        self.id = id
        self.minutes = minutes
        self.bpm = bpm
    }
}

public enum WorkoutCompletionReason: String, Codable, Equatable, Sendable {
    case stageTrainingCompleted
    case singleStageTimerCompleted
}

public enum WorkoutCompletionAction: String, Codable, Equatable, Sendable {
    case continueWorkout
    case finishAndSave
}

public struct WorkoutCompletionDecision: Equatable, Codable, Sendable {
    public let reason: WorkoutCompletionReason
    public let bpm: BPM
    public let actions: [WorkoutCompletionAction]

    public init(
        reason: WorkoutCompletionReason,
        bpm: BPM,
        actions: [WorkoutCompletionAction] = [.continueWorkout, .finishAndSave]
    ) {
        self.reason = reason
        self.bpm = bpm
        self.actions = actions
    }
}

public struct WorkoutExecutionSnapshot: Equatable, Codable, Sendable {
    public let mode: WorkoutMode
    public let stages: [WorkoutStage]
    public let initialBPM: BPM
    public let singleStageTimer: SingleStageSessionTimer?
    public let recordKind: WorkoutRecordKind
    public let capturedAt: Date

    public init(
        mode: WorkoutMode,
        stages: [WorkoutStage],
        initialBPM: BPM,
        singleStageTimer: SingleStageSessionTimer?,
        recordKind: WorkoutRecordKind? = nil,
        capturedAt: Date
    ) {
        self.mode = mode
        self.stages = stages
        self.initialBPM = initialBPM
        self.singleStageTimer = singleStageTimer
        self.recordKind = recordKind ?? (mode == .fixedCadence ? .fixedCadence : .stageTraining)
        self.capturedAt = capturedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let mode = try container.decode(WorkoutMode.self, forKey: .mode)
        let decodedRecordKind = try container.decodeIfPresent(
            WorkoutRecordKind.self,
            forKey: .recordKind
        )
        let legacyRecordTitle = try container.decodeIfPresent(
            String.self,
            forKey: .recordTitle
        )
        recordKind = decodedRecordKind ?? Self.migratedRecordKind(
            mode: mode,
            legacyRecordTitle: legacyRecordTitle
        )
        stages = try container.decode([WorkoutStage].self, forKey: .stages)
        initialBPM = try container.decode(BPM.self, forKey: .initialBPM)
        singleStageTimer = try container.decodeIfPresent(
            SingleStageSessionTimer.self,
            forKey: .singleStageTimer
        )
        capturedAt = try container.decode(Date.self, forKey: .capturedAt)
        self.mode = mode
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(mode, forKey: .mode)
        try container.encode(stages, forKey: .stages)
        try container.encode(initialBPM, forKey: .initialBPM)
        try container.encodeIfPresent(singleStageTimer, forKey: .singleStageTimer)
        try container.encode(recordKind, forKey: .recordKind)
        try container.encode(capturedAt, forKey: .capturedAt)
    }

    private static func migratedRecordKind(
        mode: WorkoutMode,
        legacyRecordTitle: String?
    ) -> WorkoutRecordKind {
        guard mode == .stageTraining else { return .fixedCadence }
        guard let legacyRecordTitle else { return .stageTraining }
        return legacyRecordTitle == "跑步预设" || legacyRecordTitle.hasPrefix("跑步预设 ·")
            ? .runningPreset
            : .stageTraining
    }

    private enum CodingKeys: String, CodingKey {
        case mode
        case stages
        case initialBPM
        case singleStageTimer
        case recordKind
        case recordTitle
        case capturedAt
    }
}
