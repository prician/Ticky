import Foundation
import Observation

public struct SharedRhythmDefinition: Codable, Equatable, Sendable {
    public let rhythm: Rhythm
    public let sourceID: String

    public var modifiedAt: Date { rhythm.updatedAt }

    public init(rhythm: Rhythm, sourceID: String) {
        self.rhythm = rhythm
        self.sourceID = sourceID
    }

    public func supersedes(_ other: SharedRhythmDefinition) -> Bool {
        if modifiedAt != other.modifiedAt {
            return modifiedAt > other.modifiedAt
        }
        return sourceID > other.sourceID
    }
}

public struct SharedCurrentSelection: Codable, Equatable, Sendable {
    public let rhythm: Rhythm
    public let modifiedAt: Date
    public let sourceID: String

    public init(rhythm: Rhythm, modifiedAt: Date, sourceID: String) {
        self.rhythm = rhythm
        self.modifiedAt = modifiedAt
        self.sourceID = sourceID
    }

    public func supersedes(_ other: SharedCurrentSelection?) -> Bool {
        guard let other else { return true }
        if modifiedAt != other.modifiedAt {
            return modifiedAt > other.modifiedAt
        }
        return sourceID > other.sourceID
    }
}

public struct SharedConfiguration: Codable, Equatable, Sendable {
    public static let schemaVersion = 1

    public let schemaVersion: Int
    public let rhythms: [SharedRhythmDefinition]
    public let currentSelection: SharedCurrentSelection?
    public let sessionRecords: [SessionRecord]

    public init(
        schemaVersion: Int = Self.schemaVersion,
        rhythms: [SharedRhythmDefinition],
        currentSelection: SharedCurrentSelection?,
        sessionRecords: [SessionRecord] = []
    ) {
        self.schemaVersion = schemaVersion
        self.rhythms = rhythms
        self.currentSelection = currentSelection
        self.sessionRecords = sessionRecords
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        rhythms = try container.decode([SharedRhythmDefinition].self, forKey: .rhythms)
        currentSelection = try container.decodeIfPresent(
            SharedCurrentSelection.self,
            forKey: .currentSelection
        )
        sessionRecords = try container.decodeIfPresent(
            [SessionRecord].self,
            forKey: .sessionRecords
        ) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(rhythms, forKey: .rhythms)
        try container.encodeIfPresent(currentSelection, forKey: .currentSelection)
        try container.encode(sessionRecords, forKey: .sessionRecords)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case rhythms
        case currentSelection
        case sessionRecords
    }

    public var visibleRhythms: [Rhythm] {
        rhythms.filter { $0.rhythm.deletedAt == nil }.map(\.rhythm)
    }

    public func rhythmRecord(id: UUID) -> SharedRhythmDefinition? {
        rhythms.first { $0.rhythm.id == id }
    }

    public static func initial(sourceID: String, now: Date) -> SharedConfiguration {
        let rhythm = Rhythm.defaultSingleStage(updatedAt: now)
        return SharedConfiguration(
            rhythms: [SharedRhythmDefinition(rhythm: rhythm, sourceID: sourceID)],
            currentSelection: SharedCurrentSelection(
                rhythm: rhythm,
                modifiedAt: .distantPast,
                sourceID: sourceID
            )
        )
    }
}

public struct SharedConfigurationPayload: Equatable, Sendable {
    private enum Key {
        static let schemaVersion = "schemaVersion"
        static let configuration = "configuration"
    }

    public let configuration: SharedConfiguration

    public init(configuration: SharedConfiguration) {
        self.configuration = configuration
    }

    public init?(applicationContext: [String: Any]) {
        guard
            let schemaVersion = Self.schemaVersion(from: applicationContext[Key.schemaVersion]),
            schemaVersion == SharedConfiguration.schemaVersion,
            let data = applicationContext[Key.configuration] as? Data,
            let configuration = try? JSONDecoder().decode(SharedConfiguration.self, from: data),
            configuration.schemaVersion == schemaVersion
        else {
            return nil
        }
        self.configuration = configuration
    }

    public var applicationContext: [String: Any] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(configuration) else { return [:] }
        return [
            Key.schemaVersion: configuration.schemaVersion,
            Key.configuration: data,
        ]
    }

    private static func schemaVersion(from value: Any?) -> Int? {
        guard let number = value as? NSNumber else { return nil }
        let intValue = number.intValue
        guard Double(intValue) == number.doubleValue else { return nil }
        return intValue
    }
}

public enum SharedConfigurationLocalChange: Equatable, Sendable {
    case saveRhythm(Rhythm)
    case saveCurrentRhythm(Rhythm)
    case deleteRhythm(Rhythm, fallback: Rhythm?)
    case selectRhythm(Rhythm)
    case saveSessionRecord(SessionRecord)
}

public protocol SharedConfigurationStorage {
    func loadSharedConfiguration() -> SharedConfiguration?
    func saveSharedConfiguration(_ configuration: SharedConfiguration)
}

@MainActor
public protocol SharedConfigurationTransport: AnyObject {
    func send(_ payload: SharedConfigurationPayload) throws
}

public protocol SharedConfigurationSyncClock {
    func now() -> Date
}

public struct SystemSharedConfigurationSyncClock: SharedConfigurationSyncClock {
    public init() {}

    public func now() -> Date {
        Date()
    }
}

public enum SharedConfigurationSyncStatus: Equatable, Sendable {
    case waitingForSync
    case unavailable
    case updated
}

@MainActor
@Observable
public final class SharedConfigurationSyncCore {
    public private(set) var configuration: SharedConfiguration
    public private(set) var status: SharedConfigurationSyncStatus

    private let sourceID: String
    private let storage: any SharedConfigurationStorage
    private let transport: any SharedConfigurationTransport
    private let clock: any SharedConfigurationSyncClock
    private let applyRemoteConfiguration: @MainActor (SharedConfiguration) -> Void
    private var needsSync = true

    public init(
        sourceID: String,
        storage: any SharedConfigurationStorage,
        transport: any SharedConfigurationTransport,
        clock: any SharedConfigurationSyncClock,
        applyRemoteConfiguration: @escaping @MainActor (SharedConfiguration) -> Void = { _ in }
    ) {
        self.sourceID = sourceID
        self.storage = storage
        self.transport = transport
        self.clock = clock
        self.applyRemoteConfiguration = applyRemoteConfiguration
        if let configuration = storage.loadSharedConfiguration() {
            self.configuration = configuration
        } else {
            let configuration = SharedConfiguration.initial(
                sourceID: sourceID,
                now: clock.now()
            )
            self.configuration = configuration
            storage.saveSharedConfiguration(configuration)
        }
        status = .waitingForSync
    }

    public func localChange(_ change: SharedConfigurationLocalChange) {
        var updated = configuration
        switch change {
        case .saveRhythm(let rhythm):
            upsert(rhythm, deletedAt: nil, in: &updated)
        case .saveCurrentRhythm(let rhythm):
            let stamped = upsert(rhythm, deletedAt: nil, in: &updated)
            updated = replacingCurrentSelection(
                with: stamped.rhythm,
                modifiedAt: stamped.modifiedAt,
                in: updated
            )
        case .deleteRhythm(let rhythm, let fallback):
            let tombstone = upsert(
                rhythm,
                deletedAt: rhythm.deletedAt ?? nextModifiedAt(
                    after: updated.rhythmRecord(id: rhythm.id)?.modifiedAt
                ),
                in: &updated
            )
            if let fallback {
                let stampedFallback = upsert(fallback, deletedAt: nil, in: &updated)
                updated = replacingCurrentSelection(
                    with: stampedFallback.rhythm,
                    modifiedAt: stampedFallback.modifiedAt,
                    in: updated
                )
            } else if updated.currentSelection?.rhythm.id == tombstone.rhythm.id {
                updated = SharedConfiguration(
                    schemaVersion: updated.schemaVersion,
                    rhythms: updated.rhythms,
                    currentSelection: nil,
                    sessionRecords: updated.sessionRecords
                )
            }
        case .selectRhythm(let rhythm):
            if updated.rhythmRecord(id: rhythm.id) == nil {
                upsert(rhythm, deletedAt: nil, in: &updated)
            }
            let modifiedAt = nextModifiedAt(after: updated.currentSelection?.modifiedAt)
            updated = replacingCurrentSelection(
                with: rhythm,
                modifiedAt: modifiedAt,
                in: updated
            )
        case .saveSessionRecord(let record):
            guard !updated.sessionRecords.contains(where: { $0.id == record.id }) else {
                return
            }
            updated = SharedConfiguration(
                schemaVersion: updated.schemaVersion,
                rhythms: updated.rhythms,
                currentSelection: updated.currentSelection,
                sessionRecords: Self.sortedSessionRecords(
                    updated.sessionRecords + [record]
                )
            )
        }

        updated = normalized(updated)
        guard updated != configuration else { return }
        configuration = updated
        storage.saveSharedConfiguration(updated)
        send(updated)
    }

    public func receiveApplicationContext(_ applicationContext: [String: Any]) {
        guard let payload = SharedConfigurationPayload(applicationContext: applicationContext) else {
            return
        }
        receivePayload(payload)
    }

    public func syncTransportDidBecomeUnavailable() {
        status = .unavailable
    }

    @discardableResult
    public func retrySync() -> Bool {
        guard needsSync else { return false }
        send(configuration)
        return true
    }

    func receivePayload(_ payload: SharedConfigurationPayload) {
        let hadUnsyncedLocalChanges = needsSync
        let merged = mergedConfiguration(with: payload.configuration)
        if hadUnsyncedLocalChanges, merged == configuration {
            send(merged)
            return
        }
        guard merged != configuration else { return }

        configuration = merged
        storage.saveSharedConfiguration(merged)
        applyRemoteConfiguration(merged)
        if hadUnsyncedLocalChanges {
            send(merged)
        } else {
            needsSync = false
            status = .updated
        }
    }

    private func mergedConfiguration(with incoming: SharedConfiguration) -> SharedConfiguration {
        var merged = configuration
        var rhythmRecords = merged.rhythms

        for incomingRecord in incoming.rhythms {
            guard !incomingRecord.sourceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            if let index = rhythmRecords.firstIndex(where: {
                $0.rhythm.id == incomingRecord.rhythm.id
            }) {
                if incomingRecord.supersedes(rhythmRecords[index]) {
                    rhythmRecords[index] = incomingRecord
                }
            } else {
                rhythmRecords.append(incomingRecord)
            }
        }

        var selection = merged.currentSelection
        if let incomingSelection = incoming.currentSelection,
           !incomingSelection.sourceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           incomingSelection.supersedes(selection) {
            selection = incomingSelection
        }

        merged = SharedConfiguration(
            schemaVersion: merged.schemaVersion,
            rhythms: rhythmRecords,
            currentSelection: selection,
            sessionRecords: Self.sortedSessionRecords(
                merged.sessionRecords + incoming.sessionRecords
            )
        )
        return normalized(merged)
    }

    @discardableResult
    private func upsert(
        _ rhythm: Rhythm,
        deletedAt: Date?,
        in configuration: inout SharedConfiguration
    ) -> SharedRhythmDefinition {
        let latestKnownDate = [
            configuration.rhythmRecord(id: rhythm.id)?.modifiedAt,
            rhythm.updatedAt,
        ].compactMap { $0 }.max()
        let modifiedAt = nextModifiedAt(after: latestKnownDate)
        let stampedRhythm = Rhythm(
            id: rhythm.id,
            name: rhythm.name,
            stages: rhythm.stages,
            updatedAt: modifiedAt,
            deletedAt: deletedAt.map { _ in modifiedAt }
        )!
        let record = SharedRhythmDefinition(rhythm: stampedRhythm, sourceID: sourceID)
        var rhythmRecords = configuration.rhythms
        if let index = configuration.rhythms.firstIndex(where: {
            $0.rhythm.id == record.rhythm.id
        }) {
            rhythmRecords[index] = record
        } else {
            rhythmRecords.append(record)
        }
        configuration = SharedConfiguration(
            schemaVersion: configuration.schemaVersion,
            rhythms: rhythmRecords,
            currentSelection: configuration.currentSelection,
            sessionRecords: configuration.sessionRecords
        )
        return record
    }

    private func normalized(_ configuration: SharedConfiguration) -> SharedConfiguration {
        var rhythmRecords = configuration.rhythms
        var seenRhythmIDs = Set<UUID>()
        rhythmRecords = rhythmRecords.filter { record in
            seenRhythmIDs.insert(record.rhythm.id).inserted
        }

        var selection = configuration.currentSelection
        if let selected = selection,
           let record = rhythmRecords.first(where: { $0.rhythm.id == selected.rhythm.id }),
           record.rhythm.deletedAt != nil {
            let timestamp = nextModifiedAt(
                after: max(selected.modifiedAt, record.modifiedAt)
            )
            selection = fallbackSelection(
                in: &rhythmRecords,
                modifiedAt: timestamp,
                sourceID: sourceID
            )
        } else if selection == nil,
                  let visibleRecord = rhythmRecords.first(where: {
                      $0.rhythm.deletedAt == nil
                  }) {
            selection = SharedCurrentSelection(
                rhythm: visibleRecord.rhythm,
                modifiedAt: nextModifiedAt(after: visibleRecord.modifiedAt),
                sourceID: sourceID
            )
        }

        return SharedConfiguration(
            schemaVersion: configuration.schemaVersion,
            rhythms: rhythmRecords,
            currentSelection: selection,
            sessionRecords: Self.sortedSessionRecords(configuration.sessionRecords)
        )
    }

    private func fallbackSelection(
        in rhythmRecords: inout [SharedRhythmDefinition],
        modifiedAt: Date,
        sourceID: String
    ) -> SharedCurrentSelection {
        if let visibleRecord = rhythmRecords.first(where: { $0.rhythm.deletedAt == nil }) {
            return SharedCurrentSelection(
                rhythm: visibleRecord.rhythm,
                modifiedAt: modifiedAt,
                sourceID: sourceID
            )
        }

        let fallbackRhythm = Rhythm.singleStage(
            bpm: .defaultValue,
            updatedAt: modifiedAt
        )!
        rhythmRecords.append(
            SharedRhythmDefinition(rhythm: fallbackRhythm, sourceID: sourceID)
        )
        return SharedCurrentSelection(
            rhythm: fallbackRhythm,
            modifiedAt: modifiedAt,
            sourceID: sourceID
        )
    }

    private func replacingCurrentSelection(
        with rhythm: Rhythm,
        modifiedAt: Date,
        in configuration: SharedConfiguration
    ) -> SharedConfiguration {
        SharedConfiguration(
            schemaVersion: configuration.schemaVersion,
            rhythms: configuration.rhythms,
            currentSelection: SharedCurrentSelection(
                rhythm: rhythm,
                modifiedAt: modifiedAt,
                sourceID: sourceID
            ),
            sessionRecords: configuration.sessionRecords
        )
    }

    private func nextModifiedAt(after date: Date?) -> Date {
        let now = clock.now()
        guard let date, now <= date else { return now }
        return date.addingTimeInterval(0.001)
    }

    private static func sortedSessionRecords(_ records: [SessionRecord]) -> [SessionRecord] {
        var seenIDs = Set<UUID>()
        return records
            .filter { seenIDs.insert($0.id).inserted }
            .sorted { $0.date > $1.date }
    }

    private func send(_ configuration: SharedConfiguration) {
        needsSync = false
        do {
            try transport.send(SharedConfigurationPayload(configuration: configuration))
            status = .waitingForSync
        } catch {
            needsSync = true
            status = .unavailable
        }
    }
}
