import Foundation

/// Minimal v2 compatibility boundary. Runtime code must not depend on the old product model.
public enum V2WorkoutMigration {
    private static let legacySessionRecordsKey = "ticky.sessionRecords"
    private static let legacySharedConfigurationKey = "ticky.sharedConfiguration"
    private static let legacyCurrentRhythmKey = "ticky.rhythm.current"
    private static let legacySavedRhythmsKey = "ticky.rhythms"

    public static func configuration(in defaults: UserDefaults) -> RestorableWorkoutConfiguration? {
        for key in [
            legacySharedConfigurationKey,
            legacyCurrentRhythmKey,
            legacySavedRhythmsKey,
        ] {
            guard let data = defaults.data(forKey: key),
                  let configuration = configuration(from: data) else {
                continue
            }
            return configuration
        }
        return nil
    }

    public static func records(in defaults: UserDefaults) -> [WorkoutRecord] {
        for key in [legacySessionRecordsKey, legacySharedConfigurationKey] {
            guard let data = defaults.data(forKey: key) else { continue }
            let migrated = records(from: data)
            if !migrated.isEmpty {
                return migrated
            }
        }
        return []
    }

    public static func configuration(from data: Data) -> RestorableWorkoutConfiguration? {
        if let envelope = try? JSONDecoder().decode(LegacyEnvelope.self, from: data),
           envelope.isSupportedVersion,
           let rhythm = envelope.selectedLegacyRhythm {
            return configuration(
                from: rhythm,
                singleStageTimer: envelope.singleStageTimer ?? .off
            )
        }

        if let rhythm = try? JSONDecoder().decode(LegacyRhythm.self, from: data) {
            return configuration(from: rhythm, singleStageTimer: .off)
        }

        guard let rhythms = try? JSONDecoder().decode([LegacyRhythm].self, from: data),
              let rhythm = rhythms.first else {
            return nil
        }
        return configuration(from: rhythm, singleStageTimer: .off)
    }

    public static func records(from data: Data) -> [WorkoutRecord] {
        if let envelope = try? JSONDecoder().decode(LegacyEnvelope.self, from: data),
           envelope.isSupportedVersion {
            let timer = envelope.singleStageTimer ?? .off
            return records(from: envelope.legacyRecords, singleStageTimer: timer)
        }

        if let records = try? JSONDecoder().decode([LegacyRecord].self, from: data) {
            return self.records(from: records, singleStageTimer: .off)
        }

        return []
    }

    private static func configuration(
        from rhythm: LegacyRhythm,
        singleStageTimer: SingleStageSessionTimer
    ) -> RestorableWorkoutConfiguration? {
        if let stage = rhythm.stages.first, rhythm.stages.count == 1 {
            return RestorableWorkoutConfiguration(
                mode: .fixedCadence,
                bpm: clampedBPM(stage.bpm),
                singleStageTimer: singleStageTimer.isValid ? singleStageTimer : .off
            )
        }

        let stages = rhythm.stages.prefix(5).map { stage in
            WorkoutStage(
                id: stage.id,
                minutes: migratedMinutes(from: stage.durationSeconds),
                bpm: clampedBPM(stage.bpm)
            )
        }.compactMap { $0 }
        guard stages.count >= 2 else { return nil }
        return RestorableWorkoutConfiguration(mode: .stageTraining, stages: stages)
    }

    private static func records(
        from legacyRecords: [LegacyRecord],
        singleStageTimer: SingleStageSessionTimer
    ) -> [WorkoutRecord] {
        let migrated = legacyRecords.compactMap { legacyRecord -> WorkoutRecord? in
            guard let configuration = configuration(
                from: legacyRecord.snapshot.rhythm,
                singleStageTimer: singleStageTimer
            ) else {
                return nil
            }
            let kind: WorkoutRecordKind = configuration.mode == .fixedCadence
                ? .fixedCadence
                : .stageTraining
            return WorkoutRecord(
                id: legacyRecord.id,
                date: legacyRecord.date,
                durationSeconds: legacyRecord.durationSeconds,
                kind: kind,
                bpm: configuration.bpm,
                singleStageTimer: configuration.mode == .fixedCadence
                    ? configuration.singleStageTimer
                    : nil,
                stages: configuration.stages,
                isCompleted: legacyRecord.isCompleted
            )
        }
        return WorkoutRecordRetention.keepingLatest(migrated)
    }

    private static func clampedBPM(_ legacyBPM: LegacyBPM) -> BPM {
        BPM(min(max(legacyBPM.value, BPM.fixedCadenceMinimum), BPM.maximum))!
    }

    private static func migratedMinutes(from durationSeconds: Int) -> Int {
        let minutes = max(1, Int(ceil(Double(durationSeconds) / 60)))
        return min(minutes, 120)
    }
}

private struct LegacyEnvelope: Decodable {
    let schemaVersion: Int?
    let currentRhythm: LegacyRhythm?
    let rhythm: LegacyRhythm?
    let currentSelection: LegacyCurrentSelection?
    let rhythms: [LegacyRhythmDefinition]?
    let singleStageTimer: SingleStageSessionTimer?
    let records: [LegacyRecord]?
    let sessionRecords: [LegacyRecord]?

    var isSupportedVersion: Bool {
        guard let schemaVersion else { return true }
        return (1...2).contains(schemaVersion)
    }

    var selectedLegacyRhythm: LegacyRhythm? {
        currentRhythm
            ?? rhythm
            ?? currentSelection?.rhythm
            ?? rhythms?.first?.rhythm
    }

    var legacyRecords: [LegacyRecord] {
        records ?? sessionRecords ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case version
        case currentRhythm
        case rhythm
        case currentSelection
        case rhythms
        case singleStageTimer
        case records
        case sessionRecords
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion)
            ?? (try? container.decodeIfPresent(Int.self, forKey: .version))
        currentRhythm = try container.decodeIfPresent(LegacyRhythm.self, forKey: .currentRhythm)
        rhythm = try container.decodeIfPresent(LegacyRhythm.self, forKey: .rhythm)
        currentSelection = try container.decodeIfPresent(
            LegacyCurrentSelection.self,
            forKey: .currentSelection
        )
        rhythms = try container.decodeIfPresent(
            [LegacyRhythmDefinition].self,
            forKey: .rhythms
        )
        singleStageTimer = try container.decodeIfPresent(
            SingleStageSessionTimer.self,
            forKey: .singleStageTimer
        )
        records = try container.decodeIfPresent([LegacyRecord].self, forKey: .records)
        sessionRecords = try container.decodeIfPresent(
            [LegacyRecord].self,
            forKey: .sessionRecords
        )
    }
}

private struct LegacyCurrentSelection: Decodable {
    let rhythm: LegacyRhythm
}

private struct LegacyRhythmDefinition: Decodable {
    let rhythm: LegacyRhythm
}

private struct LegacyRecord: Decodable {
    let id: UUID
    let snapshot: LegacySnapshot
    let date: Date
    let durationSeconds: TimeInterval
    let isCompleted: Bool

    private enum CodingKeys: String, CodingKey {
        case id
        case snapshot
        case date
        case durationSeconds
        case isCompleted
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        snapshot = try container.decode(LegacySnapshot.self, forKey: .snapshot)
        date = try container.decode(Date.self, forKey: .date)
        durationSeconds = max(0, try container.decode(TimeInterval.self, forKey: .durationSeconds))
        isCompleted = try container.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? true
    }
}

private struct LegacySnapshot: Decodable {
    let rhythm: LegacyRhythm
}

private struct LegacyRhythm: Decodable {
    let stages: [LegacyStage]

    private enum CodingKeys: String, CodingKey {
        case stages
    }
}

private struct LegacyStage: Decodable {
    let id: UUID
    let durationSeconds: Int
    let bpm: LegacyBPM

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case durationSeconds
        case bpm
        case accentPattern
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        durationSeconds = try container.decode(Int.self, forKey: .durationSeconds)
        bpm = try container.decode(LegacyBPM.self, forKey: .bpm)
    }
}

private struct LegacyBPM: Decodable {
    let value: Int
}
