import Foundation
import XCTest
import TickyCore

@MainActor
final class WorkoutRecordMigrationTests: XCTestCase {
    func test旧单段配置迁移为固定步频并只保留计时保持重合边界() throws {
        let legacy = LegacyV2Envelope(
            schemaVersion: 2,
            currentConfiguration: singleStageConfiguration(
                bpm: 60,
                name: "晨间节奏",
                accent: "heavyLight"
            ),
            singleStageTimer: .minutes(15),
            records: []
        )
        let data = try JSONEncoder().encode(legacy)

        let configuration = try XCTUnwrap(V2WorkoutMigration.configuration(from: data))

        XCTAssertEqual(configuration.mode, .fixedCadence)
        XCTAssertEqual(configuration.bpm, BPM(80)!)
        XCTAssertEqual(configuration.singleStageTimer, .minutes(15))
        XCTAssertEqual(configuration.stages, [])
        XCTAssertFalse(String(describing: configuration).contains("晨间节奏"))
        XCTAssertFalse(String(describing: configuration).contains("heavyLight"))
    }

    func test旧多段配置只迁移前五段并钳制BPM且丢弃名称类型重音() throws {
        let bpmValues = [60, 70, 80, 100, 130, 250]
        let stages = (1...6).map { index in
            LegacyV2Stage(
                id: UUID(),
                name: "自定义 \(index)",
                durationSeconds: index * 75,
                bpm: LegacyV2BPM(value: bpmValues[index - 1]),
                accentPattern: index.isMultiple(of: 2) ? "heavyLight" : "none",
                type: "run"
            )
        }
        let legacy = LegacyV2Envelope(
            schemaVersion: 2,
            currentConfiguration: LegacyV2Configuration(
                id: UUID(),
                name: "旧多段名称",
                stages: stages,
                updatedAt: Date(timeIntervalSince1970: 100),
                deletedAt: nil
            ),
            singleStageTimer: .off,
            records: []
        )
        let data = try JSONEncoder().encode(legacy)

        let configuration = try XCTUnwrap(V2WorkoutMigration.configuration(from: data))

        XCTAssertEqual(configuration.mode, .stageTraining)
        XCTAssertEqual(configuration.stages.count, 5)
        XCTAssertEqual(configuration.stages.map(\.minutes), [2, 3, 4, 5, 7])
        XCTAssertEqual(configuration.stages.map(\.bpm.value), [80, 80, 80, 100, 130])
        XCTAssertFalse(String(describing: configuration).contains("自定义"))
        XCTAssertFalse(String(describing: configuration).contains("旧多段名称"))
        XCTAssertFalse(String(describing: configuration).contains("heavyLight"))
    }

    func test版本化共享数据与无版本旧记录均可迁移为v3记录() throws {
        let configuration = singleStageConfiguration(
            bpm: 176,
            name: "旧记录",
            accent: nil
        )
        let record = LegacyV2Record(
            id: UUID(),
            snapshot: LegacyV2Snapshot(rhythm: configuration),
            date: Date(timeIntervalSince1970: 100),
            durationSeconds: 600,
            isCompleted: true
        )
        let envelope = LegacyV2Envelope(
            schemaVersion: 2,
            currentSelection: LegacyV2Selection(rhythm: configuration),
            singleStageTimer: .minutes(10),
            records: [record]
        )
        let versionedData = try JSONEncoder().encode(envelope)

        let migratedConfiguration = try XCTUnwrap(
            V2WorkoutMigration.configuration(from: versionedData)
        )
        let migratedRecords = V2WorkoutMigration.records(from: versionedData)

        XCTAssertEqual(migratedConfiguration.bpm, BPM(176)!)
        XCTAssertEqual(migratedConfiguration.singleStageTimer, .minutes(10))
        XCTAssertEqual(migratedRecords.count, 1)
        XCTAssertEqual(migratedRecords[0].kind, .fixedCadence)
        XCTAssertEqual(migratedRecords[0].singleStageTimer, .off)

        let unversionedData = try JSONEncoder().encode([record])
        XCTAssertEqual(V2WorkoutMigration.records(from: unversionedData).count, 1)
    }

    func test旧共享配置包裹的配置与记录可从UserDefaults确定性读取() throws {
        let suiteName = "WorkoutRecordMigrationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let configuration = singleStageConfiguration(
            bpm: 176,
            name: "旧共享配置",
            accent: nil
        )
        let record = LegacyV2Record(
            id: UUID(),
            snapshot: LegacyV2Snapshot(rhythm: configuration),
            date: Date(timeIntervalSince1970: 100),
            durationSeconds: 600,
            isCompleted: true
        )
        let envelope = LegacyV2Envelope(
            schemaVersion: 2,
            currentSelection: LegacyV2Selection(rhythm: configuration),
            singleStageTimer: .minutes(10),
            records: [record]
        )
        defaults.set(
            try JSONEncoder().encode(envelope),
            forKey: "ticky.sharedConfiguration"
        )

        let migratedConfiguration = try XCTUnwrap(
            V2WorkoutMigration.configuration(in: defaults)
        )
        let migratedRecords = V2WorkoutMigration.records(in: defaults)

        XCTAssertEqual(migratedConfiguration.mode, .fixedCadence)
        XCTAssertEqual(migratedConfiguration.bpm, BPM(176)!)
        XCTAssertEqual(migratedConfiguration.singleStageTimer, .minutes(10))
        XCTAssertEqual(migratedRecords.count, 1)
        XCTAssertEqual(migratedRecords[0].kind, .fixedCadence)
    }

    func test迁移记录合并两个旧存储来源并保持最新顺序() throws {
        let suiteName = "WorkoutRecordMigrationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let older = LegacyV2Record(
            id: UUID(),
            snapshot: LegacyV2Snapshot(
                rhythm: singleStageConfiguration(
                    bpm: 176,
                    name: "旧记录",
                    accent: nil
                )
            ),
            date: Date(timeIntervalSince1970: 100),
            durationSeconds: 600,
            isCompleted: true
        )
        let newer = LegacyV2Record(
            id: UUID(),
            snapshot: LegacyV2Snapshot(
                rhythm: singleStageConfiguration(
                    bpm: 180,
                    name: "共享记录",
                    accent: nil
                )
            ),
            date: Date(timeIntervalSince1970: 200),
            durationSeconds: 300,
            isCompleted: true
        )
        let envelope = LegacyV2Envelope(
            schemaVersion: 2,
            currentSelection: LegacyV2Selection(
                rhythm: singleStageConfiguration(
                    bpm: 180,
                    name: "共享记录",
                    accent: nil
                )
            ),
            singleStageTimer: .off,
            records: [newer]
        )

        defaults.set(try JSONEncoder().encode([older]), forKey: "ticky.sessionRecords")
        defaults.set(try JSONEncoder().encode(envelope), forKey: "ticky.sharedConfiguration")

        XCTAssertEqual(V2WorkoutMigration.records(in: defaults).map(\.date), [
            Date(timeIntervalSince1970: 200),
            Date(timeIntervalSince1970: 100),
        ])
    }

    func test旧保存节奏数组只迁移首个兼容配置() throws {
        let first = LegacyV2Configuration(
            id: UUID(),
            name: "旧列表第一项",
            stages: [
                LegacyV2Stage(
                    id: UUID(),
                    name: "第一段",
                    durationSeconds: 60,
                    bpm: LegacyV2BPM(value: 184),
                    accentPattern: nil,
                    type: nil
                ),
            ],
            updatedAt: Date(timeIntervalSince1970: 100),
            deletedAt: nil
        )
        let data = try JSONEncoder().encode([first])

        let configuration = try XCTUnwrap(V2WorkoutMigration.configuration(from: data))

        XCTAssertEqual(configuration.mode, .fixedCadence)
        XCTAssertEqual(configuration.bpm, BPM(184)!)
    }

    func test迁移记录保持最近十五条并淘汰最旧记录() throws {
        let records = (1...16).map { index in
            LegacyV2Record(
                id: UUID(),
                snapshot: LegacyV2Snapshot(
                    rhythm: singleStageConfiguration(
                        bpm: 180,
                        name: "旧记录 \(index)",
                        accent: nil
                    )
                ),
                date: Date(timeIntervalSince1970: TimeInterval(index)),
                durationSeconds: 600,
                isCompleted: true
            )
        }
        let data = try JSONEncoder().encode(records)

        let retained = V2WorkoutMigration.records(from: data)

        XCTAssertEqual(retained.count, 15)
        XCTAssertEqual(retained.first?.date, Date(timeIntervalSince1970: 16))
        XCTAssertEqual(retained.last?.date, Date(timeIntervalSince1970: 2))
        XCTAssertFalse(retained.contains { $0.date == Date(timeIntervalSince1970: 1) })
    }

    func test恢复记录配置只回到待机且活动运动期间被阻断() throws {
        let audio = WorkoutRecordAudioSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: WorkoutRecordStorageSpy(),
            clock: WorkoutRecordClock(date: Date(timeIntervalSince1970: 1_000))
        )
        let legacyData = try JSONEncoder().encode(
            LegacyV2Envelope(
                schemaVersion: 2,
                currentConfiguration: singleStageConfiguration(
                    bpm: 176,
                    name: "旧记录",
                    accent: nil
                ),
                singleStageTimer: .minutes(10),
                records: []
            )
        )
        let configuration = try XCTUnwrap(V2WorkoutMigration.configuration(from: legacyData))

        XCTAssertEqual(configuration.restore(into: session), .restored)
        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(session.workoutMode, .fixedCadence)
        XCTAssertEqual(session.bpm, BPM(176)!)
        XCTAssertEqual(session.singleStageTimer, .minutes(10))
        XCTAssertTrue(audio.startedBPMs.isEmpty)

        XCTAssertTrue(session.startWorkout())
        XCTAssertEqual(configuration.restore(into: session), .blockedByActiveWorkout)
    }

    func test旧执行快照从recordTitle迁移为无语言记录类型() throws {
        let stages = [
            LegacyExecutionStage(id: UUID(), minutes: 10, bpm: LegacyExecutionBPM(value: 170)),
            LegacyExecutionStage(id: UUID(), minutes: 20, bpm: LegacyExecutionBPM(value: 180)),
        ]
        let legacy = LegacyExecutionSnapshotEnvelope(
            mode: .stageTraining,
            stages: stages,
            initialBPM: LegacyExecutionBPM(value: 170),
            singleStageTimer: nil,
            recordTitle: "跑步预设",
            capturedAt: Date(timeIntervalSince1970: 100)
        )

        let snapshot = try JSONDecoder().decode(
            WorkoutExecutionSnapshot.self,
            from: JSONEncoder().encode(legacy)
        )
        let record = try XCTUnwrap(
            WorkoutRecord(
                snapshot: snapshot,
                date: Date(timeIntervalSince1970: 200),
                durationSeconds: 600
            )
        )

        XCTAssertEqual(snapshot.recordKind, .runningPreset)
        XCTAssertEqual(record.kind, .runningPreset)
    }

    private func singleStageConfiguration(
        bpm: Int,
        name: String?,
        accent: String?
    ) -> LegacyV2Configuration {
        LegacyV2Configuration(
            id: UUID(),
            name: name,
            stages: [
                LegacyV2Stage(
                    id: UUID(),
                    name: name ?? "",
                    durationSeconds: 60,
                    bpm: LegacyV2BPM(value: bpm),
                    accentPattern: accent,
                    type: nil
                ),
            ],
            updatedAt: Date(timeIntervalSince1970: 100),
            deletedAt: nil
        )
    }
}

private struct LegacyV2Envelope: Encodable {
    let schemaVersion: Int?
    let currentConfiguration: LegacyV2Configuration?
    let currentSelection: LegacyV2Selection?
    let records: [LegacyV2Record]?
    let singleStageTimer: SingleStageSessionTimer?

    init(
        schemaVersion: Int? = nil,
        currentConfiguration: LegacyV2Configuration? = nil,
        currentSelection: LegacyV2Selection? = nil,
        singleStageTimer: SingleStageSessionTimer? = nil,
        records: [LegacyV2Record]
    ) {
        self.schemaVersion = schemaVersion
        self.currentConfiguration = currentConfiguration
        self.currentSelection = currentSelection
        self.singleStageTimer = singleStageTimer
        self.records = records
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case currentConfiguration = "currentRhythm"
        case currentSelection
        case records = "sessionRecords"
        case singleStageTimer
    }
}

private struct LegacyV2Selection: Encodable {
    let rhythm: LegacyV2Configuration
}

private struct LegacyV2Configuration: Encodable {
    let id: UUID
    let name: String?
    let stages: [LegacyV2Stage]
    let updatedAt: Date
    let deletedAt: Date?
}

private struct LegacyV2Stage: Encodable {
    let id: UUID
    let name: String
    let durationSeconds: Int
    let bpm: LegacyV2BPM
    let accentPattern: String?
    let type: String?
}

private struct LegacyV2BPM: Encodable {
    let value: Int
}

private struct LegacyV2Record: Encodable {
    let id: UUID
    let snapshot: LegacyV2Snapshot
    let date: Date
    let durationSeconds: TimeInterval
    let isCompleted: Bool
}

private struct LegacyV2Snapshot: Encodable {
    let rhythm: LegacyV2Configuration
}

private struct LegacyExecutionSnapshotEnvelope: Encodable {
    let mode: WorkoutMode
    let stages: [LegacyExecutionStage]
    let initialBPM: LegacyExecutionBPM
    let singleStageTimer: SingleStageSessionTimer?
    let recordTitle: String?
    let capturedAt: Date
}

private struct LegacyExecutionStage: Encodable {
    let id: UUID
    let minutes: Int
    let bpm: LegacyExecutionBPM
}

private struct LegacyExecutionBPM: Encodable {
    let value: Int
}

private final class WorkoutRecordAudioSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    private(set) var startedBPMs: [BPM] = []

    func start(bpm: BPM) throws {
        startedBPMs.append(bpm)
    }

    func changeBPM(to bpm: BPM) throws {}
    func pause() throws {}
    func resume() throws {}
    func stop() throws {}
}

private final class WorkoutRecordStorageSpy: BPMStorage {
    private var bpm: Int?

    func loadBPM() -> Int? {
        bpm
    }

    func saveBPM(_ bpm: BPM) {
        self.bpm = bpm.value
    }
}

private final class WorkoutRecordClock: MetronomeSessionClock {
    let date: Date

    init(date: Date) {
        self.date = date
    }

    func now() -> Date {
        date
    }
}
