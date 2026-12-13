import Foundation

public enum WorkoutRecordKind: String, Codable, Equatable, Sendable {
    case fixedCadence
    case stageTraining
    case runningPreset
}

public struct WorkoutRecordMetrics: Equatable, Codable, Sendable {
    public let distanceKilometers: Double?
    public let activeEnergyKilocalories: Double?
    public let averagePaceSecondsPerKilometer: TimeInterval?

    public init(
        distanceKilometers: Double? = nil,
        activeEnergyKilocalories: Double? = nil,
        averagePaceSecondsPerKilometer: TimeInterval? = nil
    ) {
        self.distanceKilometers = distanceKilometers
        self.activeEnergyKilocalories = activeEnergyKilocalories
        self.averagePaceSecondsPerKilometer = averagePaceSecondsPerKilometer
    }
}

public enum WorkoutRecordCopy {
    public static let activeWorkoutBlocked = "请先结束当前运动后再切换配置"
    public static let fullHistoryHealthPrompt = "完整记录在「健康」中查看"
}

public enum WorkoutConfigurationRestoreOutcome: Equatable, Sendable {
    case restored
    case blockedByActiveWorkout
    case invalidConfiguration
}

public struct RestorableWorkoutConfiguration: Equatable, Codable, Sendable {
    public let mode: WorkoutMode
    public let bpm: BPM
    public let singleStageTimer: SingleStageSessionTimer
    public let stages: [WorkoutStage]

    public init?(
        mode: WorkoutMode,
        bpm: BPM? = nil,
        singleStageTimer: SingleStageSessionTimer = .off,
        stages: [WorkoutStage] = []
    ) {
        switch mode {
        case .fixedCadence:
            guard let bpm, bpm.isValidFixedCadence,
                  stages.isEmpty,
                  singleStageTimer.isValid else {
                return nil
            }
            self.mode = mode
            self.bpm = bpm
            self.singleStageTimer = singleStageTimer
            self.stages = []
        case .stageTraining:
            guard (2...5).contains(stages.count),
                  stages.allSatisfy({ (1...120).contains($0.minutes) }),
                  let firstStage = stages.first else {
                return nil
            }
            self.mode = mode
            self.bpm = firstStage.bpm
            self.singleStageTimer = .off
            self.stages = stages
        }
    }

    @MainActor
    public func restore(into session: MetronomeSession) -> WorkoutConfigurationRestoreOutcome {
        guard session.state == .idle else { return .blockedByActiveWorkout }

        switch mode {
        case .fixedCadence:
            return session.configureFixedCadence(
                bpm: bpm,
                singleStageTimer: singleStageTimer
            ) ? .restored : .invalidConfiguration
        case .stageTraining:
            return session.configureStageTraining(stages)
                ? .restored : .invalidConfiguration
        }
    }
}

public struct WorkoutRecord: Identifiable, Equatable, Codable, Sendable {
    public static let maximumRecentCount = 15

    public let id: UUID
    public let date: Date
    public let durationSeconds: TimeInterval
    public let kind: WorkoutRecordKind
    public let mode: WorkoutMode
    public let bpm: BPM
    public let singleStageTimer: SingleStageSessionTimer?
    public let stages: [WorkoutStage]
    public let metrics: WorkoutRecordMetrics
    public let isCompleted: Bool

    public init?(
        id: UUID = UUID(),
        snapshot: WorkoutExecutionSnapshot,
        date: Date,
        durationSeconds: TimeInterval,
        metrics: WorkoutRecordMetrics = WorkoutRecordMetrics(),
        kind: WorkoutRecordKind? = nil,
        isCompleted: Bool = true
    ) {
        let resolvedKind = kind ?? Self.kind(for: snapshot)
        guard Self.isKind(resolvedKind, compatibleWith: snapshot.mode) else {
            return nil
        }
        self.id = id
        self.date = date
        self.durationSeconds = max(0, durationSeconds)
        self.kind = resolvedKind
        self.mode = snapshot.mode
        self.bpm = snapshot.initialBPM
        self.singleStageTimer = snapshot.singleStageTimer
        self.stages = snapshot.stages
        self.metrics = metrics
        self.isCompleted = isCompleted
    }

    public init?(
        id: UUID = UUID(),
        date: Date,
        durationSeconds: TimeInterval,
        kind: WorkoutRecordKind,
        bpm: BPM,
        singleStageTimer: SingleStageSessionTimer? = nil,
        stages: [WorkoutStage] = [],
        metrics: WorkoutRecordMetrics = WorkoutRecordMetrics(),
        isCompleted: Bool = true
    ) {
        switch kind {
        case .fixedCadence:
            guard stages.isEmpty,
                  bpm.isValidFixedCadence,
                  let singleStageTimer,
                  singleStageTimer.isValid else {
                return nil
            }
            self.mode = .fixedCadence
        case .stageTraining, .runningPreset:
            guard (2...5).contains(stages.count),
                  stages.first?.bpm == bpm,
                  singleStageTimer == nil else {
                return nil
            }
            self.mode = .stageTraining
        }
        self.id = id
        self.date = date
        self.durationSeconds = max(0, durationSeconds)
        self.kind = kind
        self.bpm = bpm
        self.singleStageTimer = singleStageTimer
        self.stages = stages
        self.metrics = metrics
        self.isCompleted = isCompleted
    }

    public var title: String {
        switch kind {
        case .fixedCadence:
            "单段 · \(bpm.value) spm"
        case .stageTraining:
            "阶段训练 · \(stages.count) 段"
        case .runningPreset:
            "跑步预设 · \(stages.count) 段"
        }
    }

    public var restorableConfiguration: RestorableWorkoutConfiguration {
        switch mode {
        case .fixedCadence:
            RestorableWorkoutConfiguration(
                mode: .fixedCadence,
                bpm: bpm,
                singleStageTimer: singleStageTimer ?? .off
            )!
        case .stageTraining:
            RestorableWorkoutConfiguration(
                mode: .stageTraining,
                stages: stages
            )!
        }
    }

    private static func kind(for snapshot: WorkoutExecutionSnapshot) -> WorkoutRecordKind {
        switch snapshot.mode {
        case .fixedCadence:
            .fixedCadence
        case .stageTraining:
            snapshot.recordTitle == "跑步预设" ? .runningPreset : .stageTraining
        }
    }

    private static func isKind(_ kind: WorkoutRecordKind, compatibleWith mode: WorkoutMode) -> Bool {
        switch (kind, mode) {
        case (.fixedCadence, .fixedCadence),
             (.stageTraining, .stageTraining),
             (.runningPreset, .stageTraining):
            true
        default:
            false
        }
    }
}

public enum WorkoutRecordRetention {
    public static func keepingLatest(_ records: [WorkoutRecord]) -> [WorkoutRecord] {
        var seenIDs = Set<UUID>()
        return Array(
            records
                .sorted { $0.date > $1.date }
                .filter { seenIDs.insert($0.id).inserted }
                .prefix(WorkoutRecord.maximumRecentCount)
        )
    }
}

public protocol WorkoutRecordStorage {
    func loadWorkoutRecords() -> [WorkoutRecord]
    func saveWorkoutRecords(_ records: [WorkoutRecord])
}

public struct UserDefaultsWorkoutRecordStorage: WorkoutRecordStorage {
    private static let workoutRecordsKey = "ticky.workoutRecords.v3"

    private let defaults: UserDefaults

    nonisolated public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    nonisolated public func loadWorkoutRecords() -> [WorkoutRecord] {
        guard let data = defaults.data(forKey: Self.workoutRecordsKey),
              let records = try? JSONDecoder().decode([WorkoutRecord].self, from: data) else {
            return []
        }
        return WorkoutRecordRetention.keepingLatest(records)
    }

    nonisolated public func saveWorkoutRecords(_ records: [WorkoutRecord]) {
        let retained = WorkoutRecordRetention.keepingLatest(records)
        guard let data = try? JSONEncoder().encode(retained) else { return }
        defaults.set(data, forKey: Self.workoutRecordsKey)
    }
}
