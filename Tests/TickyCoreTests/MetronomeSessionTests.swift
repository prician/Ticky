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

    func testBPM只接受80到240的闭区间() {
        XCTAssertEqual(BPM(80)?.value, 80)
        XCTAssertEqual(BPM(180)?.value, 180)
        XCTAssertEqual(BPM(240)?.value, 240)
        XCTAssertNil(BPM(79))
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

    func test播放中修改BPM不会改变当前会话速度() {
        let audio = AudioPlaybackServiceSpy()
        let storage = BPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage
        )

        session.setBPM(190)
        session.start()
        session.setBPM(200)

        XCTAssertEqual(session.bpm.value, 190)
        XCTAssertEqual(audio.startedBPMs.map(\.value), [190])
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
}

private enum AudioPlaybackErrorStub: Error {
    case startFailed
}

private final class AudioPlaybackServiceSpy: AudioPlaybackService {
    private(set) var startedBPMs: [BPM] = []
    var startError: Error?

    func start(bpm: BPM) throws {
        startedBPMs.append(bpm)
        if let startError {
            throw startError
        }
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
