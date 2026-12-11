import Foundation
import XCTest
import TickyCore

@MainActor
final class RhythmSessionTests: XCTestCase {
    func test待机应用共享当前选择后重新创建节拍会话恢复最新BPM() throws {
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
        let remoteRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(205)!,
            name: "共享当前选择",
            updatedAt: Date(timeIntervalSince1970: 1_000)
        ))

        firstSession.applySharedConfiguration(sharedConfiguration(for: remoteRhythm))

        XCTAssertEqual(firstSession.bpm, BPM(205)!)
        XCTAssertEqual(storage.loadBPM(), 205)

        let restoredSession = MetronomeSession(
            audioPlaybackService: RhythmAudioPlaybackSpy(),
            rhythmStorage: storage,
            bpmStorage: storage,
            clock: clock
        )

        XCTAssertEqual(restoredSession.bpm, BPM(205)!)
        XCTAssertEqual(restoredSession.currentRhythm.id, remoteRhythm.id)
        XCTAssertEqual(restoredSession.currentRhythm.name, remoteRhythm.name)
        XCTAssertEqual(restoredSession.currentRhythm.stages, remoteRhythm.stages)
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

        let remoteRhythm = Rhythm.singleStage(
            bpm: BPM(205)!,
            name: "播放中共享选择",
            updatedAt: Date(timeIntervalSince1970: 1_010)
        )!
        session.applySharedConfiguration(sharedConfiguration(for: remoteRhythm))

        XCTAssertEqual(session.activeSnapshot, startedSnapshot)
        XCTAssertEqual(audio.startedBPMs.map(\.value), [190])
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
