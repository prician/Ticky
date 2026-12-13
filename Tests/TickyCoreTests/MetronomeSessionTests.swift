import XCTest
import TickyCore

@MainActor
final class MetronomeSessionTests: XCTestCase {
    func test无本地记录时默认180BPM且待机() {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        XCTAssertEqual(session.bpm.value, 180)
        XCTAssertEqual(session.state, .idle)
        XCTAssertTrue(audio.startedBPMs.isEmpty)
    }

    func testBPM接受60到240的闭区间且固定步频下限为80() {
        XCTAssertEqual(BPM(60)?.value, 60)
        XCTAssertEqual(BPM(80)?.value, 80)
        XCTAssertEqual(BPM(180)?.value, 180)
        XCTAssertEqual(BPM(240)?.value, 240)
        XCTAssertFalse(BPM(60)!.isValidFixedCadence)
        XCTAssertFalse(BPM(79)!.isValidFixedCadence)
        XCTAssertTrue(BPM(80)!.isValidFixedCadence)
        XCTAssertNil(BPM(59))
        XCTAssertNil(BPM(241))
        XCTAssertNil(BPM(0))
        XCTAssertNil(BPM(1_000))
    }

    func testBPM换算为正确拍间隔秒数() {
        XCTAssertEqual(BPM(90)!.secondsPerBeat, 2.0 / 3.0, accuracy: 0.000_001)
        XCTAssertEqual(BPM(180)!.secondsPerBeat, 1.0 / 3.0, accuracy: 0.000_001)
        XCTAssertEqual(BPM(240)!.secondsPerBeat, 0.25, accuracy: 0.000_001)
    }

    func test修改BPM后自动保存且公开BPM同步变化() {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.setBPM(190)

        XCTAssertEqual(session.bpm.value, 190)
        XCTAssertEqual(storage.savedBPMs.map(\.value), [190])
    }

    func test重新创建节拍会话时恢复最后保存的合法BPM() {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let firstSession = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        firstSession.setBPM(190)

        let restoredSession = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        XCTAssertEqual(restoredSession.bpm.value, 190)
        XCTAssertEqual(restoredSession.state, .idle)
        XCTAssertTrue(audio.startedBPMs.isEmpty)
    }

    func test非法本地记录回退为默认180且不自动播放() {
        for loadedBPM in [79, 241] {
            let audio = AudioPlaybackServiceSpy()
            let storage = BPMStorageSpy()
            storage.loadedBPM = loadedBPM
            let session = MetronomeSession(
                audioPlaybackService: audio,
                bpmStorage: storage
            )

            XCTAssertEqual(session.bpm.value, 180)
            XCTAssertEqual(session.state, .idle)
            XCTAssertTrue(audio.startedBPMs.isEmpty)
        }
    }

    func testBPM在边界继续越界调节时保持80和240() {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.setBPM(80)
        session.setBPM(79)
        XCTAssertEqual(session.bpm.value, 80)

        session.setBPM(240)
        session.setBPM(241)
        XCTAssertEqual(session.bpm.value, 240)
        XCTAssertEqual(storage.savedBPMs.map(\.value), [80, 240])
    }

    func testBPM每次有效调节按1变化() {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.setBPM(179)
        XCTAssertEqual(session.bpm.value, 179)
        session.setBPM(180)
        XCTAssertEqual(session.bpm.value, 180)
        session.setBPM(181)
        XCTAssertEqual(session.bpm.value, 181)
    }

    func test待机时DigitalCrown调节BPM自动保存() {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.setBPMFromDigitalCrown(181)

        XCTAssertEqual(session.bpm, BPM(181)!)
        XCTAssertEqual(storage.savedBPMs.map(\.value), [181])
    }

    func test播放和暂停时DigitalCrown输入不改变节拍会话BPM() throws {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.setBPM(190)
        var localChanges: [SharedConfigurationLocalChange] = []
        session.onSharedConfigurationChange = { localChanges.append($0) }

        session.start()
        session.setBPMFromDigitalCrown(200)

        XCTAssertEqual(session.bpm, BPM(190)!)
        XCTAssertEqual(audio.changedBPMs, [])

        try session.pause()
        session.setBPMFromDigitalCrown(210)

        XCTAssertEqual(session.bpm, BPM(190)!)
        XCTAssertEqual(audio.changedBPMs, [])
        XCTAssertEqual(storage.loadBPM(), 190)
        XCTAssertTrue(localChanges.isEmpty)
    }

    func test播放中调节BPM只影响当前会话且不保存节奏() throws {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.setBPM(190)
        let savedRhythm = session.currentRhythm
        var localChanges: [SharedConfigurationLocalChange] = []
        session.onSharedConfigurationChange = { localChanges.append($0) }

        session.start()
        session.setBPM(200)

        XCTAssertEqual(session.bpm, BPM(200)!)
        XCTAssertEqual(audio.changedBPMs, [BPM(200)!])
        XCTAssertEqual(session.currentRhythm, savedRhythm)
        XCTAssertEqual(storage.loadBPM(), 190)
        XCTAssertTrue(localChanges.isEmpty)
    }

    func test暂停中调节BPM只影响当前会话且继续后保持() throws {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.setBPM(190)
        let savedRhythm = session.currentRhythm
        var localChanges: [SharedConfigurationLocalChange] = []
        session.onSharedConfigurationChange = { localChanges.append($0) }

        session.start()
        try session.pause()
        session.setBPM(210)

        XCTAssertEqual(session.bpm, BPM(210)!)
        XCTAssertEqual(audio.changedBPMs, [BPM(210)!])
        XCTAssertEqual(session.currentRhythm, savedRhythm)
        XCTAssertEqual(storage.loadBPM(), 190)
        XCTAssertTrue(localChanges.isEmpty)

        try session.resume()

        XCTAssertEqual(session.bpm, BPM(210)!)
        XCTAssertEqual(session.currentRhythm, savedRhythm)
        XCTAssertTrue(localChanges.isEmpty)
    }

    func test音频启动成功后节拍会话进入播放且音频播放模块收到180BPM() {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.start()

        XCTAssertEqual(session.state, .playing)
        XCTAssertEqual(audio.startedBPMs.map(\.value), [180])
    }

    func test以90_180_240开始时音频播放模块收到相同BPM() {
        for value in [90, 180, 240] {
            let audio = AudioPlaybackServiceSpy()
            let storage = BPMStorageSpy()
            storage.loadedBPM = value
            let session = MetronomeSession(
                audioPlaybackService: audio,
                bpmStorage: storage
            )

            session.start()

            XCTAssertEqual(session.bpm.value, value)
            XCTAssertEqual(audio.startedBPMs.map(\.value), [value])
        }
    }

    func test音频启动失败时节拍会话保持待机() {
        let audio = AudioPlaybackServiceSpy()
        audio.startError = AudioPlaybackErrorStub.startFailed
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.start()

        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(audio.startedBPMs.map(\.value), [180])
        XCTAssertEqual(session.error, .audioPlaybackFailed)
    }

    func test音频启动失败保存底层诊断并在重试成功后清除() {
        let audio = AudioPlaybackServiceSpy()
        audio.startError = AudioPlaybackErrorStub.startFailed
        audio.startFailureDiagnostic = "setActive: NSError -50"
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: BPMStorageSpy()
        )

        session.start()

        XCTAssertEqual(
            session.audioPlaybackFailureDiagnostic,
            "setActive: NSError -50"
        )

        audio.startError = nil
        audio.startFailureDiagnostic = nil
        session.retry()

        XCTAssertNil(session.audioPlaybackFailureDiagnostic)
    }

    func test音频播放失败后重试成功会清除错误并进入播放() {
        let audio = AudioPlaybackServiceSpy()
        audio.startError = AudioPlaybackErrorStub.startFailed
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.start()
        XCTAssertEqual(session.error, .audioPlaybackFailed)

        audio.startError = nil
        session.retry()

        XCTAssertEqual(session.state, .playing)
        XCTAssertNil(session.error)
        XCTAssertEqual(audio.startedBPMs.map(\.value), [180, 180])
    }

    func test音频路由不可用时暴露可映射为请连接耳机的错误() {
        let audio = AudioPlaybackServiceSpy()
        audio.startError = AudioPlaybackServiceError.routeUnavailable
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.start()

        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(session.error, .audioRouteUnavailable)
        XCTAssertEqual(audio.startedBPMs.map(\.value), [180])
    }

    func test音频路由失败后重试成功会清除错误并进入播放() {
        let audio = AudioPlaybackServiceSpy()
        audio.startError = AudioPlaybackServiceError.routeUnavailable
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.start()
        XCTAssertEqual(session.error, .audioRouteUnavailable)

        audio.startError = nil
        session.retry()

        XCTAssertEqual(session.state, .playing)
        XCTAssertNil(session.error)
        XCTAssertEqual(audio.startedBPMs.map(\.value), [180, 180])
    }

    func test音频路由重试再次失败时保持待机与错误() {
        let audio = AudioPlaybackServiceSpy()
        audio.startError = AudioPlaybackServiceError.routeUnavailable
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.start()
        session.retry()

        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(session.error, .audioRouteUnavailable)
        XCTAssertEqual(audio.startedBPMs.map(\.value), [180, 180])
    }

    func test从音频路由错误返回待机会清除错误并保留BPM() {
        let audio = AudioPlaybackServiceSpy()
        audio.startError = AudioPlaybackServiceError.routeUnavailable
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.setBPM(190)
        session.start()

        session.dismissError()

        XCTAssertEqual(session.state, .idle)
        XCTAssertNil(session.error)
        XCTAssertEqual(session.bpm.value, 190)
        XCTAssertEqual(storage.loadBPM(), 190)
    }

    func test播放中不可恢复的音频路由失效会停止音频并进入恢复状态() throws {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.setBPM(190)
        session.start()

        audio.simulateAudioRouteFailure()

        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(session.error, .audioRouteUnavailable)
        XCTAssertEqual(session.bpm.value, 190)
        XCTAssertEqual(audio.stopCount, 1)
    }

    func test正常播放不暴露音频路由错误() {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.start()

        XCTAssertEqual(session.state, .playing)
        XCTAssertNil(session.error)
    }

    func test重复开始只启动一个节拍会话() {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.start()
        session.start()

        XCTAssertEqual(session.state, .playing)
        XCTAssertEqual(audio.startedBPMs.map(\.value), [180])
    }

    func test完整节拍会话可经历播放暂停继续和结束() throws {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.start()
        XCTAssertEqual(session.state, .playing)

        try session.pause()
        XCTAssertEqual(session.state, .paused)

        try session.resume()
        XCTAssertEqual(session.state, .playing)

        try session.end()
        XCTAssertEqual(session.state, .idle)
    }

    func test暂停会立即暂停音频且保持BPM() throws {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.setBPM(190)
        session.start()

        try session.pause()

        XCTAssertEqual(audio.pauseCount, 1)
        XCTAssertEqual(session.bpm.value, 190)
        XCTAssertEqual(session.state, .paused)
    }

    func test继续会恢复暂停前BPM的音频() throws {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.setBPM(190)
        session.start()
        try session.pause()

        try session.resume()

        XCTAssertEqual(audio.resumeCount, 1)
        XCTAssertEqual(session.bpm.value, 190)
        XCTAssertEqual(session.state, .playing)
    }

    func test从播放或暂停结束都会停止音频回到待机并保留BPM() throws {
        for shouldPauseFirst in [false, true] {
            let audio = AudioPlaybackServiceSpy()
            let storage = BPMStorageSpy()
            let session = MetronomeSession(
                audioPlaybackService: audio,
                bpmStorage: storage
            )
            session.setBPM(190)
            session.start()
            if shouldPauseFirst {
                try session.pause()
            }

            try session.end()

            XCTAssertEqual(audio.stopCount, 1)
            XCTAssertEqual(session.state, .idle)
            XCTAssertEqual(session.bpm.value, 190)
            XCTAssertEqual(storage.loadBPM(), 190)
        }
    }

    func test非法或重复控制不会破坏当前状态或重复驱动音频() throws {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        try session.pause()
        try session.resume()
        try session.end()
        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(audio.pauseCount, 0)
        XCTAssertEqual(audio.resumeCount, 0)
        XCTAssertEqual(audio.stopCount, 0)

        session.start()
        try session.pause()
        try session.pause()
        XCTAssertEqual(session.state, .paused)
        XCTAssertEqual(audio.pauseCount, 1)

        try session.resume()
        try session.resume()
        XCTAssertEqual(session.state, .playing)
        XCTAssertEqual(audio.resumeCount, 1)
    }

    func test暂停失败时保持播放状态() throws {
        let audio = AudioPlaybackServiceSpy()
        audio.pauseError = AudioPlaybackErrorStub.pauseFailed
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.start()

        XCTAssertThrowsError(try session.pause())

        XCTAssertEqual(session.state, .playing)
        XCTAssertEqual(audio.pauseCount, 1)
    }

    func test继续失败时保持暂停状态() throws {
        let audio = AudioPlaybackServiceSpy()
        audio.resumeError = AudioPlaybackErrorStub.resumeFailed
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.start()
        try session.pause()

        XCTAssertThrowsError(try session.resume())

        XCTAssertEqual(session.state, .paused)
        XCTAssertEqual(audio.resumeCount, 1)
    }

    func test暂停后继续触发音频路由失败会停止音频并回到待机错误() throws {
        let audio = AudioPlaybackServiceSpy()
        audio.resumeTriggersAudioRouteFailure = true
        audio.resumeError = AudioPlaybackErrorStub.resumeFailed
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.start()
        try session.pause()

        XCTAssertThrowsError(try session.resume())

        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(session.error, .audioRouteUnavailable)
        XCTAssertEqual(audio.stopCount, 1)
    }

    func test结束失败时保持原状态() throws {
        for shouldPauseFirst in [false, true] {
            let audio = AudioPlaybackServiceSpy()
            audio.stopError = AudioPlaybackErrorStub.stopFailed
            let storage = BPMStorageSpy()
            let session = MetronomeSession(
                audioPlaybackService: audio,
                bpmStorage: storage
            )
            session.start()
            if shouldPauseFirst {
                try session.pause()
            }

            XCTAssertThrowsError(try session.end())

            XCTAssertEqual(session.state, shouldPauseFirst ? .paused : .playing)
            XCTAssertEqual(audio.stopCount, 1)
        }
    }

    func test本地修改先持久化再通知共享配置同步核心() {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        var changes: [SharedConfigurationLocalChange] = []
        session.onSharedConfigurationChange = { change in
            if case .saveCurrentRhythm(let rhythm) = change {
                XCTAssertEqual(storage.loadBPM(), rhythm.singleStageBPM?.value)
            }
            changes.append(change)
        }

        session.setBPM(190)

        XCTAssertEqual(changes.count, 1)
        guard case .saveCurrentRhythm(let rhythm) = changes[0] else {
            return XCTFail("应通知保存当前节奏")
        }
        XCTAssertEqual(rhythm.singleStageBPM, BPM(190)!)
    }

    func test待机时应用共享配置更新当前选择并持久化且不自动开始() throws {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        let remoteRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(205)!,
            name: "远端节奏",
            updatedAt: Date(timeIntervalSince1970: 100)
        ))
        var localChanges: [SharedConfigurationLocalChange] = []
        session.onSharedConfigurationChange = { localChanges.append($0) }

        session.applySharedConfiguration(sharedConfiguration(for: remoteRhythm))

        XCTAssertEqual(session.currentRhythm, remoteRhythm)
        XCTAssertEqual(session.bpm, BPM(205)!)
        XCTAssertEqual(storage.loadBPM(), 205)
        XCTAssertEqual(session.state, .idle)
        XCTAssertTrue(audio.startedBPMs.isEmpty)
        XCTAssertTrue(localChanges.isEmpty, "远端应用不应被当作本机新修改回声发送")
    }

    func test播放中应用共享配置不动态变速且结束后应用最新选择() throws {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.setBPM(190)
        session.start()
        let remoteRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(205)!,
            name: "远端节奏",
            updatedAt: Date(timeIntervalSince1970: 100)
        ))

        session.applySharedConfiguration(sharedConfiguration(for: remoteRhythm))

        XCTAssertEqual(session.bpm.value, 190)
        XCTAssertEqual(storage.loadBPM(), 190)
        XCTAssertEqual(audio.startedBPMs.map(\.value), [190])
        XCTAssertEqual(audio.commandLog, ["start:190"])

        try session.end()

        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(session.bpm, BPM(205)!)
        XCTAssertEqual(session.currentRhythm, remoteRhythm)

        session.start()

        XCTAssertEqual(audio.startedBPMs.map(\.value), [190, 205])
    }

    func test暂停中应用共享配置保持当前会话速度且结束后显示最新值() throws {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.setBPM(190)
        session.start()
        try session.pause()
        let remoteRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(205)!,
            name: "远端节奏",
            updatedAt: Date(timeIntervalSince1970: 100)
        ))

        session.applySharedConfiguration(sharedConfiguration(for: remoteRhythm))

        XCTAssertEqual(session.state, .paused)
        XCTAssertEqual(session.bpm.value, 190)
        XCTAssertEqual(storage.loadBPM(), 190)
        XCTAssertEqual(audio.startedBPMs.map(\.value), [190])

        try session.end()

        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(session.bpm, BPM(205)!)
        XCTAssertEqual(session.currentRhythm, remoteRhythm)
    }

    func test完整控制链路只驱动一次开始暂停继续和结束() throws {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )
        session.setBPM(190)

        session.start()
        try session.pause()
        try session.resume()
        try session.end()

        XCTAssertEqual(audio.commandLog, [
            "start:190",
            "pause",
            "resume",
            "stop",
        ])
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
}

private enum AudioPlaybackErrorStub: Error {
    case startFailed
    case pauseFailed
    case resumeFailed
    case stopFailed
}

private final class AudioPlaybackServiceSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    var startFailureDiagnostic: String?
    private(set) var startedBPMs: [BPM] = []
    private(set) var changedBPMs: [BPM] = []
    private(set) var commandLog: [String] = []
    private(set) var pauseCount = 0
    private(set) var resumeCount = 0
    private(set) var stopCount = 0
    var startError: Error?
    var pauseError: Error?
    var resumeError: Error?
    var stopError: Error?
    var resumeTriggersAudioRouteFailure = false

    var lastFailureDiagnostic: String? {
        startFailureDiagnostic
    }

    func start(bpm: BPM) throws {
        startedBPMs.append(bpm)
        commandLog.append("start:\(bpm.value)")
        if let startError {
            throw startError
        }
    }

    func changeBPM(to bpm: BPM) throws {
        changedBPMs.append(bpm)
        commandLog.append("changeBPM:\(bpm.value)")
    }

    func pause() throws {
        pauseCount += 1
        commandLog.append("pause")
        if let pauseError {
            throw pauseError
        }
    }

    func resume() throws {
        resumeCount += 1
        commandLog.append("resume")
        if resumeTriggersAudioRouteFailure {
            onAudioRouteFailure?()
        }
        if let resumeError {
            throw resumeError
        }
    }

    func stop() throws {
        stopCount += 1
        commandLog.append("stop")
        if let stopError {
            throw stopError
        }
    }

    func simulateAudioRouteFailure() {
        onAudioRouteFailure?()
    }
}

private final class BPMStorageSpy: BPMStorage {
    var loadedBPM: Int?
    private(set) var savedBPMs: [BPM] = []

    func loadBPM() -> Int? {
        loadedBPM
    }

    func saveBPM(_ bpm: BPM) {
        savedBPMs.append(bpm)
        loadedBPM = bpm.value
    }
}
