import Foundation

public struct SessionRecord: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let snapshot: RhythmSnapshot
    public let date: Date
    public let durationSeconds: TimeInterval
    public let isCompleted: Bool

    public init(
        id: UUID = UUID(),
        snapshot: RhythmSnapshot,
        date: Date,
        durationSeconds: TimeInterval,
        isCompleted: Bool = true
    ) {
        self.id = id
        self.snapshot = snapshot
        self.date = date
        self.durationSeconds = max(0, durationSeconds)
        self.isCompleted = isCompleted
    }
}

public protocol SessionRecordStorage {
    func loadSessionRecords() -> [SessionRecord]
    func saveSessionRecords(_ records: [SessionRecord])
}

public struct UserDefaultsSessionRecordStorage: SessionRecordStorage {
    private static let sessionRecordsKey = "ticky.sessionRecords"

    private let defaults: UserDefaults

    nonisolated public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    nonisolated public func loadSessionRecords() -> [SessionRecord] {
        guard let data = defaults.data(forKey: Self.sessionRecordsKey),
              let records = try? JSONDecoder().decode([SessionRecord].self, from: data)
        else {
            return []
        }
        return SessionRecordRetention.keepingLatest(records)
    }

    nonisolated public func saveSessionRecords(_ records: [SessionRecord]) {
        let retained = SessionRecordRetention.keepingLatest(records)
        guard let data = try? JSONEncoder().encode(retained) else {
            return
        }
        defaults.set(data, forKey: Self.sessionRecordsKey)
    }
}

public enum SessionRecordRetention {
    public static let maximumRecentCount = 15

    public static func keepingLatest(_ records: [SessionRecord]) -> [SessionRecord] {
        var seenIDs = Set<UUID>()
        return Array(
            records
                .sorted { $0.date > $1.date }
                .filter { seenIDs.insert($0.id).inserted }
                .prefix(maximumRecentCount)
        )
    }
}
