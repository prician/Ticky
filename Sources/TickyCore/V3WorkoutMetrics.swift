import Foundation

public enum V3WorkoutMetricID: String, CaseIterable, Codable, Equatable, Sendable {
    case distance
    case energy
    case pace
    case heartRate
}

public struct V3WorkoutMetrics: Codable, Equatable, Sendable {
    public let distanceMeters: Double?
    public let activeEnergyKilocalories: Double?
    public let averagePaceSecondsPerKilometer: Double?
    public let currentHeartRateBPM: Double?

    public init(
        distanceMeters: Double? = nil,
        activeEnergyKilocalories: Double? = nil,
        averagePaceSecondsPerKilometer: Double? = nil,
        currentHeartRateBPM: Double? = nil
    ) {
        self.distanceMeters = distanceMeters
        self.activeEnergyKilocalories = activeEnergyKilocalories
        self.averagePaceSecondsPerKilometer = averagePaceSecondsPerKilometer
        self.currentHeartRateBPM = currentHeartRateBPM
    }
}

public struct V3WorkoutMetricSyncPayload: Equatable, Sendable {
    public static let schemaVersion = 1

    private enum Key {
        static let schemaVersion = "workoutMetricSchemaVersion"
        static let payload = "workoutMetricPayload"
    }

    public let sessionID: UUID
    public let metrics: V3WorkoutMetrics
    public let updatedAt: Date

    public init(
        sessionID: UUID,
        metrics: V3WorkoutMetrics,
        updatedAt: Date = Date()
    ) {
        self.sessionID = sessionID
        self.metrics = metrics
        self.updatedAt = updatedAt
    }

    public init?(message: [String: Any]) {
        guard
            Self.intValue(from: message[Key.schemaVersion]) == Self.schemaVersion,
            let data = message[Key.payload] as? Data
        else {
            return nil
        }

        struct Stamp: Codable {
            let sessionID: UUID
            let metrics: V3WorkoutMetrics
            let updatedAt: Date
        }

        guard let stamp = try? JSONDecoder().decode(Stamp.self, from: data) else {
            return nil
        }
        self.sessionID = stamp.sessionID
        self.metrics = stamp.metrics
        self.updatedAt = stamp.updatedAt
    }

    public var message: [String: Any] {
        struct Stamp: Codable {
            let sessionID: UUID
            let metrics: V3WorkoutMetrics
            let updatedAt: Date
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(
            Stamp(sessionID: sessionID, metrics: metrics, updatedAt: updatedAt)
        ) else {
            return [:]
        }
        return [
            Key.schemaVersion: Self.schemaVersion,
            Key.payload: data,
        ]
    }

    private static func intValue(from value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let number = value as? NSNumber {
            let intValue = number.intValue
            guard Double(intValue) == number.doubleValue else { return nil }
            return intValue
        }
        return nil
    }
}

public struct V3WorkoutMetricCell: Identifiable, Equatable, Sendable {
    public let id: V3WorkoutMetricID
    public let value: String
    public let unit: String
    public let name: String
    public let systemImage: String?

    public init(
        id: V3WorkoutMetricID,
        value: String,
        unit: String,
        name: String,
        systemImage: String? = nil
    ) {
        self.id = id
        self.value = value
        self.unit = unit
        self.name = name
        self.systemImage = systemImage
    }

    public var accessibilityIdentifier: String {
        "metric_\(id.rawValue)"
    }
}

public struct V3WorkoutMetricsPresentation: Equatable, Sendable {
    public let cells: [V3WorkoutMetricCell]

    public init(metrics: V3WorkoutMetrics) {
        cells = [
            V3WorkoutMetricCell(
                id: .distance,
                value: Self.distanceValue(metrics.distanceMeters),
                unit: "公里",
                name: "公里"
            ),
            V3WorkoutMetricCell(
                id: .energy,
                value: Self.energyValue(metrics.activeEnergyKilocalories),
                unit: "千卡",
                name: "千卡"
            ),
            V3WorkoutMetricCell(
                id: .pace,
                value: Self.paceValue(metrics.averagePaceSecondsPerKilometer),
                unit: "/公里",
                name: "配速"
            ),
            V3WorkoutMetricCell(
                id: .heartRate,
                value: Self.heartRateValue(metrics.currentHeartRateBPM),
                unit: "次/分",
                name: "实时心率",
                systemImage: "heart.fill"
            ),
        ]
    }

    public func cell(for id: V3WorkoutMetricID) -> V3WorkoutMetricCell {
        cells.first(where: { $0.id == id })
            ?? V3WorkoutMetricCell(id: id, value: "--", unit: "", name: "")
    }

    private static func distanceValue(_ meters: Double?) -> String {
        guard let meters, meters > 0 else { return "--" }
        return String(format: "%.2f", meters / 1_000)
    }

    private static func energyValue(_ kilocalories: Double?) -> String {
        guard let kilocalories, kilocalories > 0 else { return "--" }
        return String(format: "%.0f", kilocalories)
    }

    private static func paceValue(_ seconds: Double?) -> String {
        guard let seconds, seconds > 0 else { return "--" }
        let roundedSeconds = Int(seconds.rounded())
        return "\(roundedSeconds / 60)'\(roundedSeconds % 60)\""
    }

    private static func heartRateValue(_ beatsPerMinute: Double?) -> String {
        guard let beatsPerMinute, beatsPerMinute > 0 else { return "--" }
        return String(format: "%.0f", beatsPerMinute)
    }
}

public enum V3WorkoutHealthAuthorization: Equatable, Sendable {
    case authorized
    case denied
    case unavailable
}

public enum V3WorkoutHealthWriteResult: Equatable, Sendable {
    case succeeded
    case failed
}

public struct V3HealthKitWriterMark: Codable, Equatable, Sendable {
    public let initiatingDeviceID: String
    public let healthKitWriterDeviceID: String

    public init(initiatingDeviceID: String, healthKitWriterDeviceID: String) {
        self.initiatingDeviceID = initiatingDeviceID
        self.healthKitWriterDeviceID = healthKitWriterDeviceID
    }

    public static func initiatingDevice(sourceID: String) -> V3HealthKitWriterMark {
        V3HealthKitWriterMark(
            initiatingDeviceID: sourceID,
            healthKitWriterDeviceID: sourceID
        )
    }

    public var isHealthKitWriter: Bool {
        initiatingDeviceID == healthKitWriterDeviceID
    }

    public func shouldWrite(from deviceID: String) -> Bool {
        isHealthKitWriter && healthKitWriterDeviceID == deviceID
    }
}

public struct V3WorkoutHealthWriteback: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let startedAt: Date
    public let endedAt: Date
    public let durationSeconds: TimeInterval
    public let metrics: V3WorkoutMetrics
    public let writerMark: V3HealthKitWriterMark

    public init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date,
        durationSeconds: TimeInterval,
        metrics: V3WorkoutMetrics,
        writerMark: V3HealthKitWriterMark
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = max(0, durationSeconds)
        self.metrics = metrics
        self.writerMark = writerMark
    }
}

public enum V3WorkoutHealthWritebackStatus: Equatable, Sendable {
    case succeeded
    case failed
    case skippedNotWriter
}

public struct V3WorkoutHealthWritebackOutcome: Equatable, Sendable {
    public let result: V3WorkoutHealthWritebackStatus
    public let message: String?

    public init(
        result: V3WorkoutHealthWritebackStatus,
        message: String? = nil
    ) {
        self.result = result
        self.message = message
    }
}

@MainActor
public protocol V3WorkoutHealthAdapting: AnyObject {
    var latestMetrics: V3WorkoutMetrics { get }

    func requestAuthorization() async -> V3WorkoutHealthAuthorization
    func startWorkout(at startDate: Date) async -> Bool
    func currentMetrics() async -> V3WorkoutMetrics
    func discardWorkout()
    func writeWorkout(_ workout: V3WorkoutHealthWriteback) async -> V3WorkoutHealthWriteResult
}

@MainActor
public struct V3WorkoutHealthWritebackCoordinator {
    public static let writeFailureMessage = "无法写入健康数据"

    private let adapter: any V3WorkoutHealthAdapting

    public init(adapter: any V3WorkoutHealthAdapting) {
        self.adapter = adapter
    }

    public func requestAuthorization() async -> V3WorkoutHealthAuthorization {
        await adapter.requestAuthorization()
    }

    public func writeWorkout(
        _ workout: V3WorkoutHealthWriteback
    ) async -> V3WorkoutHealthWritebackOutcome {
        guard workout.writerMark.isHealthKitWriter else {
            return V3WorkoutHealthWritebackOutcome(result: .skippedNotWriter)
        }

        switch await adapter.writeWorkout(workout) {
        case .succeeded:
            return V3WorkoutHealthWritebackOutcome(result: .succeeded)
        case .failed:
            return V3WorkoutHealthWritebackOutcome(
                result: .failed,
                message: Self.writeFailureMessage
            )
        }
    }
}
