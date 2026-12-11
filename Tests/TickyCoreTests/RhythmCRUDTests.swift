import Foundation
import XCTest
import TickyCore

@MainActor
final class RhythmCRUDTests: XCTestCase {
    func test创建选择编辑单段节奏后重新创建节拍会话恢复列表与当前节奏() throws {
        let (suiteName, defaults, storage) = makeStorage()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let session = makeSession(storage: storage)

        XCTAssertEqual(session.savedRhythms.count, 1)
        XCTAssertEqual(session.currentRhythm.displayName, "180 BPM")

        let created = try XCTUnwrap(
            session.createSingleStageRhythm(name: "轻松跑", bpm: BPM(190)!)
        )
        XCTAssertEqual(session.savedRhythms.count, 2)
        XCTAssertEqual(session.savedRhythms.last?.id, created.id)
        XCTAssertEqual(session.currentRhythm.displayName, "180 BPM")

        XCTAssertEqual(session.selectRhythm(id: created.id), .selected)
        XCTAssertEqual(session.currentRhythm.id, created.id)

        let edited = try XCTUnwrap(
            session.updateSingleStageRhythm(
                id: created.id,
                name: "放松跑",
                bpm: BPM(200)!
            )
        )
        XCTAssertEqual(session.currentRhythm, edited)
        XCTAssertEqual(session.savedRhythms.first { $0.id == created.id }, edited)
        XCTAssertEqual(session.bpm, BPM(200)!)

        let restoredSession = makeSession(storage: storage)
        XCTAssertEqual(restoredSession.savedRhythms.map(\.id), session.savedRhythms.map(\.id))
        XCTAssertEqual(restoredSession.savedRhythms.first { $0.id == created.id }, edited)
        XCTAssertEqual(restoredSession.currentRhythm, edited)
    }

    func test待机选择单段节奏只更新当前节拍且不自动播放() throws {
        let (suiteName, defaults, storage) = makeStorage()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let audio = CRUDAudioPlaybackSpy()
        let session = makeSession(storage: storage, audio: audio)
        let rhythm = try XCTUnwrap(
            session.createSingleStageRhythm(name: "慢跑", bpm: BPM(160)!)
        )

        XCTAssertEqual(session.selectRhythm(id: rhythm.id), .selected)
        XCTAssertEqual(session.currentRhythm, rhythm)
        XCTAssertEqual(session.state, .idle)
        XCTAssertTrue(audio.startedBPMs.isEmpty)
    }

    func test播放中尝试切换节奏被阻止且当前节拍不变化() throws {
        let (suiteName, defaults, storage) = makeStorage()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let audio = CRUDAudioPlaybackSpy()
        let session = makeSession(storage: storage, audio: audio)
        let otherRhythm = try XCTUnwrap(
            session.createSingleStageRhythm(name: "慢跑", bpm: BPM(160)!)
        )
        let originalRhythm = session.currentRhythm

        session.start()
        let snapshot = try XCTUnwrap(session.activeSnapshot)

        XCTAssertEqual(session.selectRhythm(id: otherRhythm.id), .blockedByActiveSession)
        XCTAssertEqual(session.currentRhythm, originalRhythm)
        XCTAssertEqual(session.activeSnapshot, snapshot)
        XCTAssertEqual(audio.startedBPMs, [BPM(180)!])
    }

    func test暂停中尝试切换节奏被阻止且当前节拍不变化() throws {
        let (suiteName, defaults, storage) = makeStorage()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let audio = CRUDAudioPlaybackSpy()
        let session = makeSession(storage: storage, audio: audio)
        let otherRhythm = try XCTUnwrap(
            session.createSingleStageRhythm(name: "慢跑", bpm: BPM(160)!)
        )
        let originalRhythm = session.currentRhythm

        session.start()
        try session.pause()

        XCTAssertEqual(session.selectRhythm(id: otherRhythm.id), .blockedByActiveSession)
        XCTAssertEqual(session.currentRhythm, originalRhythm)
        XCTAssertEqual(session.state, .paused)
        XCTAssertEqual(audio.startedBPMs, [BPM(180)!])
    }

    func test播放中编辑当前节奏被阻止且不修改状态() throws {
        let (suiteName, defaults, storage) = makeStorage()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let session = makeSession(storage: storage)
        let originalRhythm = session.currentRhythm

        session.start()
        let snapshot = try XCTUnwrap(session.activeSnapshot)

        XCTAssertNil(
            session.updateSingleStageRhythm(
                id: originalRhythm.id,
                name: "跑中修改",
                bpm: BPM(200)!
            )
        )
        XCTAssertEqual(session.currentRhythm, originalRhythm)
        XCTAssertEqual(
            session.savedRhythms.first { $0.id == originalRhythm.id },
            originalRhythm
        )
        XCTAssertEqual(session.bpm, BPM(180)!)
        XCTAssertEqual(session.activeSnapshot, snapshot)
    }

    func test暂停中编辑当前节奏被阻止且不修改状态() throws {
        let (suiteName, defaults, storage) = makeStorage()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let session = makeSession(storage: storage)
        let originalRhythm = session.currentRhythm

        session.start()
        try session.pause()
        let snapshot = try XCTUnwrap(session.activeSnapshot)

        XCTAssertNil(
            session.updateSingleStageRhythm(
                id: originalRhythm.id,
                name: "暂停修改",
                bpm: BPM(160)!
            )
        )
        XCTAssertEqual(session.currentRhythm, originalRhythm)
        XCTAssertEqual(
            session.savedRhythms.first { $0.id == originalRhythm.id },
            originalRhythm
        )
        XCTAssertEqual(session.bpm, BPM(180)!)
        XCTAssertEqual(session.activeSnapshot, snapshot)
        XCTAssertEqual(session.state, .paused)
    }

    func test播放中删除当前节奏被阻止且不修改状态() throws {
        let (suiteName, defaults, storage) = makeStorage()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let session = makeSession(storage: storage)
        let originalRhythm = session.currentRhythm
        let originalRhythms = session.savedRhythms

        session.start()
        let snapshot = try XCTUnwrap(session.activeSnapshot)

        XCTAssertFalse(session.deleteRhythm(id: originalRhythm.id))
        XCTAssertEqual(session.savedRhythms, originalRhythms)
        XCTAssertEqual(session.currentRhythm, originalRhythm)
        XCTAssertEqual(session.bpm, BPM(180)!)
        XCTAssertEqual(session.activeSnapshot, snapshot)
    }

    func test暂停中删除当前节奏被阻止且不修改状态() throws {
        let (suiteName, defaults, storage) = makeStorage()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let session = makeSession(storage: storage)
        let originalRhythm = session.currentRhythm
        let originalRhythms = session.savedRhythms

        session.start()
        try session.pause()
        let snapshot = try XCTUnwrap(session.activeSnapshot)

        XCTAssertFalse(session.deleteRhythm(id: originalRhythm.id))
        XCTAssertEqual(session.savedRhythms, originalRhythms)
        XCTAssertEqual(session.currentRhythm, originalRhythm)
        XCTAssertEqual(session.bpm, BPM(180)!)
        XCTAssertEqual(session.activeSnapshot, snapshot)
        XCTAssertEqual(session.state, .paused)
    }

    func test活动会话仍允许编辑和删除非当前节奏() throws {
        let (suiteName, defaults, storage) = makeStorage()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let session = makeSession(storage: storage)
        let otherRhythm = try XCTUnwrap(
            session.createSingleStageRhythm(name: "非当前", bpm: BPM(170)!)
        )
        let originalRhythm = session.currentRhythm

        session.start()
        let snapshot = try XCTUnwrap(session.activeSnapshot)

        let edited = try XCTUnwrap(
            session.updateSingleStageRhythm(
                id: otherRhythm.id,
                name: "非当前已编辑",
                bpm: BPM(175)!
            )
        )
        XCTAssertEqual(session.savedRhythms.first { $0.id == otherRhythm.id }, edited)
        XCTAssertEqual(session.currentRhythm, originalRhythm)
        XCTAssertEqual(session.activeSnapshot, snapshot)

        XCTAssertTrue(session.deleteRhythm(id: otherRhythm.id))
        XCTAssertFalse(session.savedRhythms.contains { $0.id == otherRhythm.id })
        XCTAssertEqual(session.currentRhythm, originalRhythm)
        XCTAssertEqual(session.activeSnapshot, snapshot)
    }

    func test删除当前节奏回退到列表中的相邻可用节奏() throws {
        let (suiteName, defaults, storage) = makeStorage()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let session = makeSession(storage: storage)
        let first = try XCTUnwrap(
            session.createSingleStageRhythm(name: "热身", bpm: BPM(160)!)
        )
        let second = try XCTUnwrap(
            session.createSingleStageRhythm(name: "跑步", bpm: BPM(180)!)
        )

        XCTAssertEqual(session.selectRhythm(id: first.id), .selected)
        XCTAssertTrue(session.deleteRhythm(id: first.id))

        XCTAssertFalse(session.savedRhythms.contains { $0.id == first.id })
        XCTAssertEqual(session.currentRhythm.id, second.id)
    }

    func test删除最后一条当前节奏恢复默认180BPM单段节奏() throws {
        let (suiteName, defaults, storage) = makeStorage()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let session = makeSession(storage: storage)
        let originalCurrentID = session.currentRhythm.id

        XCTAssertTrue(session.deleteRhythm(id: originalCurrentID))

        XCTAssertEqual(session.savedRhythms.count, 1)
        XCTAssertEqual(session.currentRhythm, session.savedRhythms[0])
        XCTAssertNotEqual(session.currentRhythm.id, originalCurrentID)
        XCTAssertEqual(session.currentRhythm.displayName, "180 BPM")
        XCTAssertEqual(session.bpm, BPM.defaultValue)

        let restoredSession = makeSession(storage: storage)
        XCTAssertEqual(restoredSession.savedRhythms, session.savedRhythms)
        XCTAssertEqual(restoredSession.currentRhythm, session.currentRhythm)
    }

    private func makeStorage() -> (String, UserDefaults, UserDefaultsBPMSyncStorage) {
        let suiteName = "RhythmCRUDTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (suiteName, defaults, UserDefaultsBPMSyncStorage(defaults: defaults))
    }

    private func makeSession(
        storage: UserDefaultsBPMSyncStorage,
        audio: CRUDAudioPlaybackSpy = CRUDAudioPlaybackSpy()
    ) -> MetronomeSession {
        MetronomeSession(
            audioPlaybackService: audio,
            rhythmStorage: storage,
            bpmStorage: storage
        )
    }
}

private final class CRUDAudioPlaybackSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    private(set) var startedBPMs: [BPM] = []

    func start(bpm: BPM) throws {
        startedBPMs.append(bpm)
    }

    func pause() throws {}
    func resume() throws {}
    func stop() throws {}
}
