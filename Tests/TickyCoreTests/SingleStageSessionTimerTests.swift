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

    func test单段计时到期进入完成决策并仅保存一条固定步频记录() throws {
        let storage = SessionTimerStorageSpy()
        let audio = SessionTimerAudioSpy()
        let clock = SessionTimerClock(date: Date(timeIntervalSince1970: 1_000))
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage,
            clock: clock
        )
        var records: [WorkoutRecord] = []
        var expiryCount = 0
        session.onWorkoutRecordCreated = { records.append($0) }
        session.onSingleStageTimerExpired = { expiryCount += 1 }

        XCTAssertTrue(session.configureFixedCadence(
            bpm: BPM(180)!,
            singleStageTimer: .minutes(1)
        ))
        session.start()
        XCTAssertEqual(try XCTUnwrap(session.timerRemainingSeconds), 60, accuracy: 0.000_001)

        clock.advance(by: 60)
        session.refreshExecutionProgress()

        XCTAssertEqual(session.state, .paused)
        XCTAssertEqual(audio.pauseCount, 1)
        XCTAssertEqual(records.count, 0)
        XCTAssertEqual(session.completionDecision?.reason, .singleStageTimerCompleted)
        XCTAssertEqual(expiryCount, 1)

        XCTAssertTrue(try session.resolveWorkoutCompletion(.finishAndSave))
        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(audio.stopCount, 1)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].kind, .fixedCadence)
        XCTAssertEqual(records[0].bpm, BPM(180)!)
        XCTAssertEqual(records[0].singleStageTimer, .minutes(1))
        XCTAssertEqual(records[0].durationSeconds, 60, accuracy: 0.000_001)
    }

    func test单段计时暂停冻结剩余继续后到期() throws {
        let storage = SessionTimerStorageSpy()
        let audio = SessionTimerAudioSpy()
        let clock = SessionTimerClock(date: Date(timeIntervalSince1970: 1_000))
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage,
            clock: clock
        )
        XCTAssertTrue(session.configureFixedCadence(
            bpm: BPM(180)!,
            singleStageTimer: .minutes(1)
        ))
        session.start()

        clock.advance(by: 20)
        try session.pause()
        XCTAssertEqual(try XCTUnwrap(session.timerRemainingSeconds), 40, accuracy: 0.000_001)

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
        XCTAssertEqual(session.state, .paused)
        XCTAssertEqual(try XCTUnwrap(session.timerRemainingSeconds), 0, accuracy: 0.000_001)
    }

    func test单段计时到期不影响另一端本机节拍会话() throws {
        let firstStorage = SessionTimerStorageSpy()
        let secondStorage = SessionTimerStorageSpy()
        let firstAudio = SessionTimerAudioSpy()
        let secondAudio = SessionTimerAudioSpy()
        let firstClock = SessionTimerClock(date: Date(timeIntervalSince1970: 1_000))
        let secondClock = SessionTimerClock(date: Date(timeIntervalSince1970: 1_000))
        let firstSession = MetronomeSession(
            audioPlaybackService: firstAudio,
            bpmStorage: firstStorage,
            clock: firstClock
        )
        let secondSession = MetronomeSession(
            audioPlaybackService: secondAudio,
            bpmStorage: secondStorage,
            clock: secondClock
        )

        XCTAssertTrue(firstSession.configureFixedCadence(
            bpm: BPM(180)!,
            singleStageTimer: .minutes(1)
        ))
        firstSession.start()
        secondSession.start()

        firstClock.advance(by: 60)
        secondClock.advance(by: 60)
        firstSession.refreshExecutionProgress()
        secondSession.refreshExecutionProgress()

        XCTAssertEqual(firstSession.state, .paused)
        XCTAssertEqual(firstAudio.pauseCount, 1)
        XCTAssertEqual(secondSession.state, .playing)
        XCTAssertEqual(secondAudio.pauseCount, 0)
        XCTAssertNil(secondSession.timerRemainingSeconds)
    }
}

private final class SessionTimerAudioSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    private(set) var pauseCount = 0
    private(set) var stopCount = 0

    func start(bpm: BPM) throws {}
    func changeBPM(to bpm: BPM) throws {}
    func pause() throws { pauseCount += 1 }
    func resume() throws {}

    func stop() throws {
        stopCount += 1
    }
}

private final class SessionTimerStorageSpy: BPMStorage {
    private var bpm: Int?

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
