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

    /// The same record carrying the live distance, energy and pace of the
    /// workout it belongs to.
    public func withMetrics(_ metrics: WorkoutRecordMetrics) -> WorkoutRecord {
        WorkoutRecord(
            id: id,
            date: date,
            durationSeconds: durationSeconds,
            kind: kind,
            bpm: bpm,
            singleStageTimer: singleStageTimer,
            stages: stages,
            metrics: metrics,
            isCompleted: isCompleted
        ) ?? self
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
        snapshot.recordKind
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

public struct WorkoutDaySummary: Codable, Equatable, Sendable {
    public let date: Date
    public let workoutCount: Int
    public let durationSeconds: TimeInterval

    public init(date: Date, workoutCount: Int, durationSeconds: TimeInterval) {
        self.date = date
        self.workoutCount = workoutCount
        self.durationSeconds = durationSeconds
    }
}

public struct WorkoutWeekSummary: Codable, Equatable, Sendable {
    public let weekStart: Date
    public private(set) var days: [WorkoutDaySummary]

    public init(now: Date = Date(), calendar: Calendar = .current) {
        self.init(weekStart: Self.weekStart(for: now, calendar: calendar), calendar: calendar)
    }

    public init(weekStart: Date, calendar: Calendar = .current) {
        let resolvedStart = Self.weekStart(for: weekStart, calendar: calendar)
        self.weekStart = resolvedStart
        self.days = (0..<7).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: resolvedStart) else {
                return nil
            }
            return WorkoutDaySummary(
                date: calendar.startOfDay(for: date),
                workoutCount: 0,
                durationSeconds: 0
            )
        }
    }

    public var workoutCount: Int {
        days.reduce(0) { $0 + $1.workoutCount }
    }

    public var durationSeconds: TimeInterval {
        days.reduce(0) { $0 + $1.durationSeconds }
    }

    public func workoutCount(on date: Date, calendar: Calendar = .current) -> Int {
        guard let index = dayIndex(for: date, calendar: calendar) else { return 0 }
        return days[index].workoutCount
    }

    public mutating func add(_ record: WorkoutRecord, calendar: Calendar = .current) {
        guard let index = dayIndex(for: record.date, calendar: calendar) else { return }
        let day = days[index]
        days[index] = WorkoutDaySummary(
            date: day.date,
            workoutCount: day.workoutCount + 1,
            durationSeconds: day.durationSeconds + record.durationSeconds
        )
    }

    public func normalized(for now: Date = Date(), calendar: Calendar = .current) -> WorkoutWeekSummary {
        let currentWeekStart = Self.weekStart(for: now, calendar: calendar)
        guard currentWeekStart == weekStart else {
            return WorkoutWeekSummary(weekStart: currentWeekStart, calendar: calendar)
        }
        return self
    }

    public static func weekStart(for date: Date, calendar: Calendar = .current) -> Date {
        var mondayFirstCalendar = calendar
        mondayFirstCalendar.firstWeekday = 2
        let dayStart = mondayFirstCalendar.startOfDay(for: date)
        let weekday = mondayFirstCalendar.component(.weekday, from: dayStart)
        let daysSinceMonday = (weekday + 5) % 7
        return mondayFirstCalendar.date(
            byAdding: .day,
            value: -daysSinceMonday,
            to: dayStart
        ) ?? dayStart
    }

    private func dayIndex(for date: Date, calendar: Calendar) -> Int? {
        let dayStart = calendar.startOfDay(for: date)
        let difference = calendar.dateComponents([.day], from: weekStart, to: dayStart).day
        guard let difference, (0..<7).contains(difference), difference < days.count else {
            return nil
        }
        return difference
    }
}

public enum WorkoutRecordRetention {
    public static func limit(currentWeekWorkoutCount: Int) -> Int {
        max(WorkoutRecord.maximumRecentCount, currentWeekWorkoutCount)
    }

    public static func keepingLatest(_ records: [WorkoutRecord]) -> [WorkoutRecord] {
        keepingLatest(records, limit: WorkoutRecord.maximumRecentCount)
    }

    public static func keepingLatest(
        _ records: [WorkoutRecord],
        currentWeekWorkoutCount: Int
    ) -> [WorkoutRecord] {
        keepingLatest(records, limit: limit(currentWeekWorkoutCount: currentWeekWorkoutCount))
    }

    static func keepingLatest(_ records: [WorkoutRecord], limit: Int) -> [WorkoutRecord] {
        var seenIDs = Set<UUID>()
        return Array(
            records
                .sorted { $0.date > $1.date }
                .filter { seenIDs.insert($0.id).inserted }
                .prefix(max(0, limit))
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
        return WorkoutRecordRetention.keepingLatest(records, limit: records.count)
    }

    nonisolated public func saveWorkoutRecords(_ records: [WorkoutRecord]) {
        let retained = WorkoutRecordRetention.keepingLatest(records, limit: records.count)
        guard let data = try? JSONEncoder().encode(retained) else { return }
        defaults.set(data, forKey: Self.workoutRecordsKey)
    }
}

public struct UserDefaultsWorkoutWeekSummaryStorage {
    private static let weekSummaryKey = "ticky.workoutWeekSummary.v1"

    private let defaults: UserDefaults

    nonisolated public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    nonisolated public func loadWeekSummary() -> WorkoutWeekSummary? {
        guard let data = defaults.data(forKey: Self.weekSummaryKey) else { return nil }
        return try? JSONDecoder().decode(WorkoutWeekSummary.self, from: data)
    }

    nonisolated public func saveWeekSummary(_ summary: WorkoutWeekSummary) {
        guard let data = try? JSONEncoder().encode(summary) else { return }
        defaults.set(data, forKey: Self.weekSummaryKey)
    }
}
