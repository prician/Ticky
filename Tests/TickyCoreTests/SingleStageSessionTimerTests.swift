import Foundation
import XCTest
import TickyCore

@MainActor
final class SingleStageSessionTimerTests: XCTestCase {
    func test单段会话计时提供关闭预设和1到180分钟自定义() throws {
        XCTAssertEqual(
            SingleStageSessionTimer.presets,
            [.minutes(5), .minutes(10), .minutes(15), .minutes(20), .minutes(30)]
        )
        XCTAssertNil(SingleStageSessionTimer.off.durationSeconds)
        XCTAssertEqual(
            try XCTUnwrap(SingleStageSessionTimer.minutes(10).durationSeconds),
            600,
            accuracy: 0.000_001
        )
        XCTAssertEqual(
            try XCTUnwrap(SingleStageSessionTimer(customMinutes: 1)?.durationSeconds),
            60,
            accuracy: 0.000_001
        )
        XCTAssertEqual(
            try XCTUnwrap(SingleStageSessionTimer(customMinutes: 180)?.durationSeconds),
            10_800,
            accuracy: 0.000_001
        )
        XCTAssertNil(SingleStageSessionTimer(customMinutes: 0))
        XCTAssertNil(SingleStageSessionTimer(customMinutes: 181))
    }

    func test单段会话计时到期只停止本机节拍并完成一条运动记录() throws {
        let rhythm = try XCTUnwrap(Rhythm.singleStage(bpm: BPM(180)!))
        let storage = SessionTimerStorageSpy(singleStageRhythm: rhythm)
        let audio = SessionTimerAudioSpy()
        let clock = SessionTimerClock(date: Date(timeIntervalSince1970: 1_000))
        let session = makeSession(storage: storage, audio: audio, clock: clock)
        var expiryCount = 0
        var sharedChanges: [SharedConfigurationLocalChange] = []
        session.onSingleStageTimerExpired = { expiryCount += 1 }
        session.onSharedConfigurationChange = { sharedChanges.append($0) }

        XCTAssertTrue(session.setSingleStageTimer(.minutes(1)))
        session.start()
        XCTAssertEqual(try XCTUnwrap(session.timerRemainingSeconds), 60, accuracy: 0.000_001)

        clock.advance(by: 60)
        session.refreshExecutionProgress()

        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(audio.stopCount, 1)
        XCTAssertEqual(session.sessionRecords.count, 1)
        XCTAssertEqual(session.sessionRecords[0].durationSeconds, 60, accuracy: 0.000_001)
        XCTAssertEqual(session.sessionRecords[0].snapshot.rhythm, rhythm)
        XCTAssertEqual(expiryCount, 1)
        XCTAssertTrue(sharedChanges.isEmpty)
        XCTAssertEqual(session.currentRhythm, rhythm)
        XCTAssertEqual(storage.loadedSavedRhythms, [rhythm])

        session.refreshExecutionProgress()
        XCTAssertEqual(expiryCount, 1)
    }

    func test单段会话计时暂停冻结剩余继续后到期() throws {
        let rhythm = try XCTUnwrap(Rhythm.singleStage(bpm: BPM(180)!))
        let storage = SessionTimerStorageSpy(singleStageRhythm: rhythm)
        let audio = SessionTimerAudioSpy()
        let clock = SessionTimerClock(date: Date(timeIntervalSince1970: 1_000))
        let session = makeSession(storage: storage, audio: audio, clock: clock)
        var expiryCount = 0
        session.onSingleStageTimerExpired = { expiryCount += 1 }

        XCTAssertTrue(session.setSingleStageTimer(.minutes(1)))
        session.start()
        clock.advance(by: 20)
        session.refreshExecutionProgress()
        XCTAssertEqual(try XCTUnwrap(session.timerRemainingSeconds), 40, accuracy: 0.000_001)

        try session.pause()
        clock.advance(by: 100)
        XCTAssertEqual(try XCTUnwrap(session.timerRemainingSeconds), 40, accuracy: 0.000_001)
        XCTAssertEqual(session.state, .paused)

        try session.resume()
        clock.advance(by: 39)
        session.refreshExecutionProgress()
        XCTAssertEqual(session.state, .playing)
        XCTAssertEqual(try XCTUnwrap(session.timerRemainingSeconds), 1, accuracy: 0.000_001)

        clock.advance(by: 1)
        session.refreshExecutionProgress()
        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(session.timerRemainingSeconds, nil)
        XCTAssertEqual(expiryCount, 1)
    }

    func test单段会话计时到期不影响另一端本机节拍会话() throws {
        let rhythm = try XCTUnwrap(Rhythm.singleStage(bpm: BPM(180)!))
        let firstStorage = SessionTimerStorageSpy(singleStageRhythm: rhythm)
        let secondStorage = SessionTimerStorageSpy(singleStageRhythm: rhythm)
        let firstAudio = SessionTimerAudioSpy()
        let secondAudio = SessionTimerAudioSpy()
        let firstClock = SessionTimerClock(date: Date(timeIntervalSince1970: 1_000))
        let secondClock = SessionTimerClock(date: Date(timeIntervalSince1970: 1_000))
        let firstSession = makeSession(
            storage: firstStorage,
            audio: firstAudio,
            clock: firstClock
        )
        let secondSession = makeSession(
            storage: secondStorage,
            audio: secondAudio,
            clock: secondClock
        )

        XCTAssertTrue(firstSession.setSingleStageTimer(.minutes(1)))
        firstSession.start()
        secondSession.start()

        firstClock.advance(by: 60)
        secondClock.advance(by: 60)
        firstSession.refreshExecutionProgress()
        secondSession.refreshExecutionProgress()

        XCTAssertEqual(firstSession.state, .idle)
        XCTAssertEqual(firstAudio.stopCount, 1)
        XCTAssertEqual(secondSession.state, .playing)
        XCTAssertEqual(secondAudio.stopCount, 0)
        XCTAssertNil(secondSession.timerRemainingSeconds)
    }

    func test多段节奏不暴露总时长计时也不触发单段计时到期() throws {
        let stages = [
            try XCTUnwrap(RhythmStage(name: "热身", durationSeconds: 60, bpm: BPM(160)!)),
            try XCTUnwrap(RhythmStage(name: "跑步", durationSeconds: 60, bpm: BPM(180)!)),
        ]
        let singleStage = try XCTUnwrap(Rhythm.singleStage(bpm: BPM(180)!))
        let multiStage = try XCTUnwrap(Rhythm.multiStage(name: "两段跑", stages: stages))
        let storage = SessionTimerStorageSpy(
            singleStageRhythm: singleStage,
            additionalRhythms: [multiStage]
        )
        let audio = SessionTimerAudioSpy()
        let clock = SessionTimerClock(date: Date(timeIntervalSince1970: 1_000))
        let session = makeSession(storage: storage, audio: audio, clock: clock)
        var expiryCount = 0
        session.onSingleStageTimerExpired = { expiryCount += 1 }

        XCTAssertTrue(session.setSingleStageTimer(.minutes(1)))
        XCTAssertEqual(session.selectRhythm(id: multiStage.id), .selected)
        XCTAssertFalse(session.isSingleStageTimerAvailable)
        XCTAssertNil(session.timerRemainingSeconds)
        XCTAssertFalse(session.setSingleStageTimer(.minutes(5)))

        session.start()
        clock.advance(by: 60)
        session.refreshExecutionProgress()

        XCTAssertEqual(session.state, .playing)
        XCTAssertEqual(audio.stopCount, 0)
        XCTAssertNil(session.timerRemainingSeconds)
        XCTAssertEqual(expiryCount, 0)
    }

    private func makeSession(
        storage: SessionTimerStorageSpy,
        audio: SessionTimerAudioSpy,
        clock: SessionTimerClock
    ) -> MetronomeSession {
        MetronomeSession(
            audioPlaybackService: audio,
            rhythmStorage: storage,
            bpmStorage: storage,
            sessionRecordStorage: storage,
            clock: clock
        )
    }
}

private final class SessionTimerAudioSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    private(set) var stopCount = 0

    func start(bpm: BPM) throws {}
    func changeBPM(to bpm: BPM) throws {}
    func pause() throws {}
    func resume() throws {}

    func stop() throws {
        stopCount += 1
    }
}

private final class SessionTimerStorageSpy: RhythmStorage,
    SessionRecordStorage,
    BPMStorage {
    private(set) var loadedSavedRhythms: [Rhythm]
    private var currentRhythm: Rhythm?
    private var records: [SessionRecord] = []
    private var bpm: Int?

    init(singleStageRhythm: Rhythm, additionalRhythms: [Rhythm] = []) {
        loadedSavedRhythms = [singleStageRhythm] + additionalRhythms
        currentRhythm = singleStageRhythm
        bpm = singleStageRhythm.singleStageBPM?.value
    }

    func loadSavedRhythms() -> [Rhythm] {
        loadedSavedRhythms
    }

    func saveSavedRhythms(_ rhythms: [Rhythm]) {
        loadedSavedRhythms = rhythms
    }

    func loadCurrentRhythm() -> Rhythm? {
        currentRhythm
    }

    func saveCurrentRhythm(_ rhythm: Rhythm) {
        currentRhythm = rhythm
    }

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

private final class SessionTimerClock: MetronomeSessionClock {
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
