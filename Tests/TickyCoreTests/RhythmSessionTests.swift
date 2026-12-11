import Foundation
import XCTest
import TickyCore

@MainActor
final class RhythmSessionTests: XCTestCase {
    func test未结束播放中同步BPM后重新创建节拍会话恢复最新BPM() throws {
        let suiteName = "RhythmSessionTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storage = UserDefaultsBPMSyncStorage(defaults: defaults)
        let clock = MutableMetronomeSessionClock(
            date: Date(timeIntervalSince1970: 1_000)
        )
        let firstSession = MetronomeSession(
            audioPlaybackService: RhythmAudioPlaybackSpy(),
            rhythmStorage: storage,
            bpmStorage: storage,
            clock: clock
        )

        firstSession.setBPM(190)
        firstSession.start()
        let originalRhythm = firstSession.currentRhythm
        firstSession.applySyncedBPM(BPM(205)!)

        XCTAssertEqual(firstSession.bpm, BPM(190)!)
        XCTAssertEqual(storage.loadBPM(), 205)

        let restoredSession = MetronomeSession(
            audioPlaybackService: RhythmAudioPlaybackSpy(),
            rhythmStorage: storage,
            bpmStorage: storage,
            clock: clock
        )

        XCTAssertEqual(restoredSession.bpm, BPM(205)!)
        XCTAssertEqual(restoredSession.currentRhythm.id, originalRhythm.id)
        XCTAssertEqual(restoredSession.currentRhythm.name, originalRhythm.name)
        XCTAssertEqual(restoredSession.currentRhythm.stages.first?.id, originalRhythm.stages.first?.id)
        XCTAssertEqual(
            restoredSession.currentRhythm.stages.first?.durationSeconds,
            originalRhythm.stages.first?.durationSeconds
        )
        XCTAssertEqual(
            restoredSession.currentRhythm.stages.first?.accentPattern,
            originalRhythm.stages.first?.accentPattern
        )
    }

    func test开始节拍会话捕获不可变单段节奏快照() {
        let audio = RhythmAudioPlaybackSpy()
        let storage = RhythmBPMStorageSpy(loadedBPM: 190)
        let clock = MutableMetronomeSessionClock(
            date: Date(timeIntervalSince1970: 1_000)
        )
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage,
            clock: clock
        )

        session.start()
        let startedSnapshot = session.activeSnapshot

        XCTAssertEqual(startedSnapshot?.rhythm.stages.count, 1)
        XCTAssertEqual(startedSnapshot?.rhythm.stages.first?.bpm, BPM(190)!)
        XCTAssertEqual(startedSnapshot?.capturedAt, Date(timeIntervalSince1970: 1_000))

        session.applySyncedBPM(BPM(205)!)

        XCTAssertEqual(session.activeSnapshot, startedSnapshot)
        XCTAssertEqual(audio.startedBPMs.map(\.value), [190])
    }

    func test节拍会话执行时长排除暂停时间() throws {
        let audio = RhythmAudioPlaybackSpy()
        let storage = RhythmBPMStorageSpy(loadedBPM: 180)
        let clock = MutableMetronomeSessionClock(
            date: Date(timeIntervalSince1970: 1_000)
        )
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage,
            clock: clock
        )

        session.start()
        clock.advance(by: 10)
        XCTAssertEqual(session.executionDurationSeconds, 10, accuracy: 0.000_001)

        try session.pause()
        clock.advance(by: 20)
        XCTAssertEqual(session.executionDurationSeconds, 10, accuracy: 0.000_001)

        try session.resume()
        clock.advance(by: 5)
        XCTAssertEqual(session.executionDurationSeconds, 15, accuracy: 0.000_001)

        try session.end()
        XCTAssertEqual(session.executionDurationSeconds, 15, accuracy: 0.000_001)
    }
}

private final class MutableMetronomeSessionClock: MetronomeSessionClock {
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

private final class RhythmAudioPlaybackSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    private(set) var startedBPMs: [BPM] = []

    func start(bpm: BPM) throws {
        startedBPMs.append(bpm)
    }

    func pause() throws {}
    func resume() throws {}
    func stop() throws {}
}

private final class RhythmBPMStorageSpy: BPMStorage {
    private var bpm: Int?

    init(loadedBPM: Int?) {
        bpm = loadedBPM
    }

    func loadBPM() -> Int? {
        bpm
    }

    func saveBPM(_ bpm: BPM) {
        self.bpm = bpm.value
    }
}
