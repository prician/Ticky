import Foundation
import XCTest
import TickyCore

@MainActor
final class WorkoutRecordMigrationTests: XCTestCase {
    func test第十六条记录淘汰最旧本地记录并保持最近十五条() throws {
        let suiteName = "WorkoutRecordMigrationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storage = UserDefaultsSessionRecordStorage(defaults: defaults)
        let records = (1...16).map { index in
            try! makeLegacyRecord(
                date: TimeInterval(index),
                bpm: 180,
                name: "旧节奏 \(index)"
            )
        }

        storage.saveSessionRecords(records)
        let retained = storage.loadSessionRecords()

        XCTAssertEqual(retained.count, 15)
        XCTAssertEqual(retained.first?.date, Date(timeIntervalSince1970: 16))
        XCTAssertEqual(retained.last?.date, Date(timeIntervalSince1970: 2))
        XCTAssertFalse(retained.contains { $0.date == Date(timeIntervalSince1970: 1) })
    }

    func test旧单段节奏迁移为固定步频保留合法计时并清除名称与重音() throws {
        let rhythm = try XCTUnwrap(
            Rhythm.singleStage(
                bpm: BPM(60)!,
                name: "晨间节奏",
                accentPattern: .heavyLight
            )
        )

        let configuration = V2WorkoutMigration.migrate(
            rhythm: rhythm,
            singleStageTimer: .minutes(15)
        )

        XCTAssertEqual(configuration?.mode, .fixedCadence)
        XCTAssertEqual(configuration?.bpm, BPM(80)!)
        XCTAssertEqual(configuration?.singleStageTimer, .minutes(15))
        XCTAssertEqual(configuration?.stages, [])
        XCTAssertFalse(String(describing: configuration).contains("晨间节奏"))
        XCTAssertFalse(String(describing: configuration).contains("heavyLight"))
    }

    func test旧多段节奏仅迁移前五段且丢弃名称类型与重音() throws {
        let stages = (1...6).map { index in
            try! XCTUnwrap(
                RhythmStage(
                    name: "自定义 \(index)",
                    durationSeconds: index * 75,
                    bpm: BPM(150 + index)!,
                    accentPattern: .heavyLight
                )
            )
        }
        let rhythm = try XCTUnwrap(
            Rhythm.multiStage(name: "旧多段名称", stages: stages)
        )

        let configuration = try XCTUnwrap(
            V2WorkoutMigration.migrate(rhythm: rhythm)
        )

        XCTAssertEqual(configuration.mode, .stageTraining)
        XCTAssertEqual(configuration.stages.count, 5)
        XCTAssertEqual(configuration.stages.map(\.minutes), [2, 3, 4, 5, 7])
        XCTAssertEqual(configuration.stages.map(\.bpm.value), [151, 152, 153, 154, 155])
        XCTAssertFalse(String(describing: configuration).contains("自定义"))
        XCTAssertFalse(String(describing: configuration).contains("旧多段名称"))
    }

    func test版本化decoder读取当前节奏且无版本旧数据仍可迁移记录() throws {
        let rhythm = try XCTUnwrap(Rhythm.singleStage(bpm: BPM(176)!))
        let legacyRecord = try makeLegacyRecord(
            date: 100,
            bpm: 176,
            name: "旧记录"
        )
        let envelope = LegacyEnvelope(
            schemaVersion: 2,
            currentRhythm: rhythm,
            singleStageTimer: .minutes(10),
            records: [legacyRecord]
        )
        let data = try JSONEncoder().encode(envelope)

        let configuration = V2WorkoutMigration.configuration(from: data)
        let records = V2WorkoutMigration.records(from: data)

        XCTAssertEqual(configuration?.bpm, BPM(176)!)
        XCTAssertEqual(configuration?.singleStageTimer, .minutes(10))
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?.title, "单段 · 176 spm")

        let unversionedData = try JSONEncoder().encode([legacyRecord])
        XCTAssertEqual(V2WorkoutMigration.records(from: unversionedData).count, 1)
    }

    func test按此配置开始只恢复配置且运动音频不自动开始() throws {
        let audio = WorkoutRecordAudioSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: WorkoutRecordStorageSpy(),
            clock: WorkoutRecordClock(date: Date(timeIntervalSince1970: 1_000))
        )
        let source = try makeLegacyRecord(date: 100, bpm: 176, name: "旧记录")
        let record = try XCTUnwrap(
            V2WorkoutMigration.record(
                from: source,
                singleStageTimer: .minutes(10)
            )
        )
        let configuration = try XCTUnwrap(
            V2WorkoutMigration.migrate(
                rhythm: source.snapshot.rhythm,
                singleStageTimer: .minutes(10)
            )
        )

        XCTAssertEqual(configuration.restore(into: session), .restored)
        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(session.workoutMode, .fixedCadence)
        XCTAssertEqual(session.bpm, BPM(176)!)
        XCTAssertEqual(session.singleStageTimer, .minutes(10))
        XCTAssertTrue(audio.startedBPMs.isEmpty)
        XCTAssertEqual(record.restorableConfiguration, configuration)

        let stages = [
            try XCTUnwrap(WorkoutStage(minutes: 10, bpm: BPM(170)!)),
            try XCTUnwrap(WorkoutStage(minutes: 30, bpm: BPM(180)!)),
        ]
        let stageConfiguration = try XCTUnwrap(
            RestorableWorkoutConfiguration(mode: .stageTraining, stages: stages)
        )
        XCTAssertEqual(stageConfiguration.restore(into: session), .restored)
        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(session.workoutMode, .stageTraining)
        XCTAssertEqual(session.stageTrainingStages, stages)
        XCTAssertTrue(audio.startedBPMs.isEmpty)
    }

    func test活动运动期间恢复动作被阻断且提示文案精确() throws {
        let audio = WorkoutRecordAudioSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: WorkoutRecordStorageSpy(),
            clock: WorkoutRecordClock(date: Date(timeIntervalSince1970: 1_000))
        )
        XCTAssertTrue(session.startWorkout())
        let configuration = try XCTUnwrap(
            RestorableWorkoutConfiguration(mode: .fixedCadence, bpm: BPM(190)!)
        )

        XCTAssertEqual(
            configuration.restore(into: session),
            .blockedByActiveWorkout
        )
        XCTAssertEqual(
            WorkoutRecordCopy.activeWorkoutBlocked,
            "请先结束当前运动后再切换配置"
        )
        XCTAssertEqual(
            WorkoutRecordCopy.fullHistoryHealthPrompt,
            "完整记录在「健康」中查看"
        )
    }

    private func makeLegacyRecord(
        date: TimeInterval,
        bpm: Int,
        name: String?
    ) throws -> SessionRecord {
        let rhythm = try XCTUnwrap(
            Rhythm.singleStage(
                bpm: BPM(bpm)!,
                name: name,
                updatedAt: Date(timeIntervalSince1970: date)
            )
        )
        return SessionRecord(
            snapshot: RhythmSnapshot(
                rhythm: rhythm,
                capturedAt: Date(timeIntervalSince1970: date)
            ),
            date: Date(timeIntervalSince1970: date),
            durationSeconds: 600,
            isCompleted: true
        )
    }
}

private struct LegacyEnvelope: Encodable {
    let schemaVersion: Int
    let currentRhythm: Rhythm
    let singleStageTimer: SingleStageSessionTimer
    let records: [SessionRecord]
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
