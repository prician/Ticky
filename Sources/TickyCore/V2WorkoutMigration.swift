import Foundation

public enum V2WorkoutMigration {
    public static func migrate(
        rhythm: Rhythm,
        singleStageTimer: SingleStageSessionTimer = .off
    ) -> RestorableWorkoutConfiguration? {
        if rhythm.isSingleStage, let stage = rhythm.stages.first {
            let bpmValue = min(
                max(stage.bpm.value, BPM.fixedCadenceMinimum),
                BPM.maximum
            )
            guard let bpm = BPM(bpmValue) else { return nil }
            return RestorableWorkoutConfiguration(
                mode: .fixedCadence,
                bpm: bpm,
                singleStageTimer: singleStageTimer.isValid ? singleStageTimer : .off
            )
        }

        let migratedStages = rhythm.stages.prefix(5).map { stage in
            WorkoutStage(
                id: stage.id,
                minutes: migratedMinutes(from: stage.durationSeconds),
                bpm: stage.bpm
            )
        }.compactMap { $0 }
        guard migratedStages.count >= 2 else { return nil }
        return RestorableWorkoutConfiguration(
            mode: .stageTraining,
            stages: migratedStages
        )
    }

    public static func record(
        from legacyRecord: SessionRecord,
        singleStageTimer: SingleStageSessionTimer = .off
    ) -> WorkoutRecord? {
        let rhythm = legacyRecord.snapshot.rhythm
        guard let configuration = migrate(
            rhythm: rhythm,
            singleStageTimer: singleStageTimer
        ) else {
            return nil
        }

        let kind: WorkoutRecordKind
        switch configuration.mode {
        case .fixedCadence:
            kind = .fixedCadence
        case .stageTraining:
            kind = .stageTraining
        }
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

    public static func configuration(from data: Data) -> RestorableWorkoutConfiguration? {
        if let envelope = try? JSONDecoder().decode(LegacyEnvelope.self, from: data),
           envelope.isSupportedVersion,
           let rhythm = envelope.currentRhythm ?? envelope.rhythm {
            return migrate(
                rhythm: rhythm,
                singleStageTimer: envelope.singleStageTimer ?? .off
            )
        }

        guard let rhythm = try? JSONDecoder().decode(Rhythm.self, from: data) else {
            return nil
        }
        return migrate(rhythm: rhythm)
    }

    public static func records(from data: Data) -> [WorkoutRecord] {
        let legacyRecords: [SessionRecord]
        let timer: SingleStageSessionTimer

        if let envelope = try? JSONDecoder().decode(LegacyEnvelope.self, from: data),
           envelope.isSupportedVersion {
            legacyRecords = envelope.records ?? envelope.sessionRecords ?? []
            timer = envelope.singleStageTimer ?? .off
        } else if let decoded = try? JSONDecoder().decode([SessionRecord].self, from: data) {
            legacyRecords = decoded
            timer = .off
        } else {
            return []
        }

        let migrated = legacyRecords.compactMap {
            record(from: $0, singleStageTimer: timer)
        }
        return WorkoutRecordRetention.keepingLatest(migrated)
    }

    private static func migratedMinutes(from durationSeconds: Int) -> Int {
        let minutes = max(1, Int(ceil(Double(durationSeconds) / 60)))
        return min(minutes, 120)
    }
}

private struct LegacyEnvelope: Decodable {
    let schemaVersion: Int?
    let currentRhythm: Rhythm?
    let rhythm: Rhythm?
    let singleStageTimer: SingleStageSessionTimer?
    let records: [SessionRecord]?
    let sessionRecords: [SessionRecord]?

    var isSupportedVersion: Bool {
        guard let schemaVersion else { return true }
        return (1...2).contains(schemaVersion)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case version
        case currentRhythm
        case rhythm
        case singleStageTimer
        case records
        case sessionRecords
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedSchemaVersion = try container.decodeIfPresent(
            Int.self,
            forKey: .schemaVersion
        )
        let decodedVersion = try container.decodeIfPresent(Int.self, forKey: .version)
        schemaVersion = decodedSchemaVersion ?? decodedVersion
        currentRhythm = try container.decodeIfPresent(Rhythm.self, forKey: .currentRhythm)
        rhythm = try container.decodeIfPresent(Rhythm.self, forKey: .rhythm)
        singleStageTimer = try container.decodeIfPresent(
            SingleStageSessionTimer.self,
            forKey: .singleStageTimer
        )
        records = try container.decodeIfPresent([SessionRecord].self, forKey: .records)
        sessionRecords = try container.decodeIfPresent(
            [SessionRecord].self,
            forKey: .sessionRecords
        )
    }
}
