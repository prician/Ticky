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
    public let recordTitle: String?
    public let capturedAt: Date

    public init(
        mode: WorkoutMode,
        stages: [WorkoutStage],
        initialBPM: BPM,
        singleStageTimer: SingleStageSessionTimer?,
        recordTitle: String?,
        capturedAt: Date
    ) {
        self.mode = mode
        self.stages = stages
        self.initialBPM = initialBPM
        self.singleStageTimer = singleStageTimer
        self.recordTitle = recordTitle
        self.capturedAt = capturedAt
    }
}
