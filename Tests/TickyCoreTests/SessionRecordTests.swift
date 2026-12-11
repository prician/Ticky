import Foundation
import XCTest
import TickyCore

@MainActor
final class SessionRecordTests: XCTestCase {
    func test真实节拍会话结束后只生成一条已完成运动记录() throws {
        let storage = SessionRecordStorageSpy()
        let session = makeSession(storage: storage)

        session.start()
        XCTAssertTrue(storage.records.isEmpty)
        try session.end()

        let record = try XCTUnwrap(session.sessionRecords.first)
        XCTAssertEqual(session.sessionRecords.count, 1)
        XCTAssertTrue(record.isCompleted)
        XCTAssertEqual(record.snapshot.rhythm, session.currentRhythm)
        XCTAssertEqual(storage.records, [record])
    }

    func test音频启动失败和未结束节拍会话不生成运动记录() {
        let audio = SessionRecordAudioPlaybackSpy()
        audio.startError = SessionRecordAudioError.startFailed
        let storage = SessionRecordStorageSpy()
        let session = makeSession(audio: audio, storage: storage)

        session.start()

        XCTAssertEqual(session.state, .idle)
        XCTAssertTrue(session.sessionRecords.isEmpty)
        XCTAssertTrue(storage.records.isEmpty)
    }

    func test运动中应用共享配置不改变记录中的执行快照() throws {
        let storage = SessionRecordStorageSpy()
        let session = makeSession(storage: storage)
        let remoteRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(205)!,
            updatedAt: Date(timeIntervalSince1970: 2_000)
        ))

        session.start()
        session.applySharedConfiguration(sharedConfiguration(for: remoteRhythm))
        try session.end()

        let record = try XCTUnwrap(session.sessionRecords.first)
        XCTAssertEqual(record.snapshot.rhythm.singleStageBPM, BPM(180)!)
        XCTAssertEqual(session.bpm, BPM(205)!)
    }

    func test运动记录快照不受后续当前节奏编辑影响() throws {
        let storage = SessionRecordStorageSpy()
        let session = makeSession(storage: storage)

        session.start()
        try session.end()
        let originalRecord = try XCTUnwrap(session.sessionRecords.first)

        session.setBPM(200)

        XCTAssertEqual(session.bpm, BPM(200)!)
        XCTAssertEqual(session.sessionRecords.first, originalRecord)
        XCTAssertEqual(originalRecord.snapshot.rhythm.singleStageBPM, BPM(180)!)
    }

    func test实际播放时长排除暂停时间并写入运动记录() throws {
        let storage = SessionRecordStorageSpy()
        let clock = SessionRecordClock(date: Date(timeIntervalSince1970: 1_000))
        let session = makeSession(storage: storage, clock: clock)

        session.start()
        clock.advance(by: 10)
        try session.pause()
        clock.advance(by: 20)
        try session.resume()
        clock.advance(by: 5)
        try session.end()

        let record = try XCTUnwrap(session.sessionRecords.first)
        XCTAssertEqual(record.durationSeconds, 15, accuracy: 0.000_001)
        XCTAssertEqual(record.date, Date(timeIntervalSince1970: 1_035))
    }

    func test运动记录按日期倒序加载和追加() throws {
        let storage = SessionRecordStorageSpy()
        storage.records = [
            makeRecord(date: 1_000),
            makeRecord(date: 3_000),
            makeRecord(date: 2_000),
        ]
        let clock = SessionRecordClock(date: Date(timeIntervalSince1970: 4_000))
        let session = makeSession(storage: storage, clock: clock)

        XCTAssertEqual(
            session.sessionRecords.map(\.date),
            [
                Date(timeIntervalSince1970: 3_000),
                Date(timeIntervalSince1970: 2_000),
                Date(timeIntervalSince1970: 1_000),
            ]
        )

        session.start()
        try session.end()

        XCTAssertEqual(session.sessionRecords.first?.date, Date(timeIntervalSince1970: 4_000))
        XCTAssertEqual(session.sessionRecords.count, 4)
    }

    func test待机点击运动记录载入执行快照且不自动开始() throws {
        let record = makeRecord(date: 1_000, bpm: 160, name: "旧节奏")
        let storage = SessionRecordStorageSpy()
        storage.records = [record]
        let audio = SessionRecordAudioPlaybackSpy()
        let session = makeSession(audio: audio, storage: storage)

        XCTAssertEqual(session.loadSessionRecord(id: record.id), .selected)
        XCTAssertEqual(session.currentRhythm, record.snapshot.rhythm)
        XCTAssertEqual(session.state, .idle)
        XCTAssertTrue(audio.startedBPMs.isEmpty)
    }

    func test待机点击运动记录通知共享配置同步当前选择() throws {
        let record = makeRecord(date: 1_000, bpm: 160, name: "旧节奏")
        let storage = SessionRecordStorageSpy()
        storage.records = [record]
        let session = makeSession(storage: storage)
        var changes: [SharedConfigurationLocalChange] = []
        session.onSharedConfigurationChange = { changes.append($0) }

        XCTAssertEqual(session.loadSessionRecord(id: record.id), .selected)

        XCTAssertEqual(changes, [.selectRhythm(record.snapshot.rhythm)])
    }

    func test播放或暂停中点击运动记录被阻止且当前节奏不变() throws {
        let record = makeRecord(date: 1_000, bpm: 160, name: "旧节奏")
        let storage = SessionRecordStorageSpy()
        storage.records = [record]
        let session = makeSession(storage: storage)
        let originalRhythm = session.currentRhythm

        session.start()
        XCTAssertEqual(session.loadSessionRecord(id: record.id), .blockedByActiveSession)
        XCTAssertEqual(session.currentRhythm, originalRhythm)

        try session.pause()
        XCTAssertEqual(session.loadSessionRecord(id: record.id), .blockedByActiveSession)
        XCTAssertEqual(session.currentRhythm, originalRhythm)
        XCTAssertEqual(session.state, .paused)
    }

    func testWatch单段实时调速后结束仍记录启动快照与实际播放时长() throws {
        let audio = SessionRecordAudioPlaybackSpy()
        let storage = SessionRecordStorageSpy()
        let clock = SessionRecordClock(date: Date(timeIntervalSince1970: 1_000))
        let session = makeSession(audio: audio, storage: storage, clock: clock)
        var createdRecords: [SessionRecord] = []
        session.onSessionRecordCreated = { createdRecords.append($0) }

        session.start()
        clock.advance(by: 10)
        session.setBPM(205)
        try session.pause()
        clock.advance(by: 20)
        session.setBPM(215)
        try session.resume()
        clock.advance(by: 5)
        try session.end()

        let record = try XCTUnwrap(session.sessionRecords.first)
        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(record.snapshot.rhythm.singleStageBPM, BPM(180)!)
        XCTAssertEqual(record.durationSeconds, 15, accuracy: 0.000_001)
        XCTAssertEqual(createdRecords, [record])
        XCTAssertEqual(storage.records, [record])
    }

    func test待机合并共享运动记录按稳定ID去重并保持倒序() throws {
        let storage = SessionRecordStorageSpy()
        let session = makeSession(storage: storage)
        let older = makeRecord(date: 1_000, bpm: 160, name: "较旧")
        let newer = makeRecord(date: 2_000, bpm: 170, name: "较新")
        let sharedRecords = [older, newer, older]
        let sharedRhythm = newer.snapshot.rhythm

        session.applySharedConfiguration(SharedConfiguration(
            rhythms: [SharedRhythmDefinition(rhythm: sharedRhythm, sourceID: "watch")],
            currentSelection: SharedCurrentSelection(
                rhythm: sharedRhythm,
                modifiedAt: newer.date,
                sourceID: "watch"
            ),
            sessionRecords: sharedRecords
        ))

        XCTAssertEqual(session.sessionRecords.map(\.id), [newer.id, older.id])
        XCTAssertEqual(storage.records.map(\.id), [newer.id, older.id])
    }

    func testUserDefaults运动记录存储可持久化排序后的记录() throws {
        let suiteName = "SessionRecordTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storage = UserDefaultsSessionRecordStorage(defaults: defaults)
        let older = makeRecord(date: 1_000)
        let newer = makeRecord(date: 2_000)

        storage.saveSessionRecords([older, newer])

        XCTAssertEqual(storage.loadSessionRecords(), [newer, older])
    }

    func test共享配置存储也可持久化运动记录() throws {
        let suiteName = "SessionRecordTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storage = UserDefaultsBPMSyncStorage(defaults: defaults)
        let older = makeRecord(date: 1_000)
        let newer = makeRecord(date: 2_000)

        storage.saveSessionRecords([older, newer])

        XCTAssertEqual(storage.loadSessionRecords(), [newer, older])
    }

    private func makeSession(
        audio: SessionRecordAudioPlaybackSpy = SessionRecordAudioPlaybackSpy(),
        storage: SessionRecordStorageSpy,
        clock: SessionRecordClock = SessionRecordClock(date: Date(timeIntervalSince1970: 1_000))
    ) -> MetronomeSession {
        MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage,
            sessionRecordStorage: storage,
            clock: clock
        )
    }

    private func sharedConfiguration(for rhythm: Rhythm) -> SharedConfiguration {
        SharedConfiguration(
            rhythms: [SharedRhythmDefinition(rhythm: rhythm, sourceID: "phone")],
            currentSelection: SharedCurrentSelection(
                rhythm: rhythm,
                modifiedAt: rhythm.updatedAt,
                sourceID: "phone"
            )
        )
    }

    private func makeRecord(
        date: TimeInterval,
        bpm: Int = 180,
        name: String? = nil
    ) -> SessionRecord {
        let rhythm = Rhythm.singleStage(
            bpm: BPM(bpm)!,
            name: name,
            updatedAt: Date(timeIntervalSince1970: date)
        )!
        return SessionRecord(
            snapshot: RhythmSnapshot(
                rhythm: rhythm,
                capturedAt: Date(timeIntervalSince1970: date)
            ),
            date: Date(timeIntervalSince1970: date),
            durationSeconds: 60,
            isCompleted: true
        )
    }
}

private enum SessionRecordAudioError: Error {
    case startFailed
}

private final class SessionRecordAudioPlaybackSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    private(set) var startedBPMs: [BPM] = []
    var startError: Error?
    private(set) var changedBPMs: [BPM] = []

    func changeBPM(to bpm: BPM) throws {
        changedBPMs.append(bpm)
    }

    func start(bpm: BPM) throws {
        startedBPMs.append(bpm)
        if let startError {
            throw startError
        }
    }

    func pause() throws {}
    func resume() throws {}
    func stop() throws {}
}

private final class SessionRecordStorageSpy: SessionRecordStorage, BPMStorage {
    var records: [SessionRecord] = []
    var bpm: Int?

    func loadSessionRecords() -> [SessionRecord] {
        records
    }

    func saveSessionRecords(_ records: [SessionRecord]) {
        self.records = records
    }

    func loadBPM() -> Int? {
        bpm
    }

    func saveBPM(_ bpm: BPM) {
        self.bpm = bpm.value
    }
}

private final class SessionRecordClock: MetronomeSessionClock {
    private var date: Date

    init(date: Date) {
        self.date = date
    }

    func now() -> Date {
        date
    }

    func advance(by seconds: TimeInterval) {
        date = date.addingTimeInterval(seconds)
    }
}
