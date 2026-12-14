import Foundation
import XCTest
import TickyCore

@MainActor
final class AccentPatternTests: XCTestCase {
    func test重轻音只有关闭和固定两拍且从重拍开始交替() {
        XCTAssertEqual(Set(AccentPattern.allCases), [.none, .heavyLight])
        XCTAssertEqual(AccentPattern.none.beatAccent(forBeatIndex: 0), .regular)
        XCTAssertEqual(AccentPattern.none.beatAccent(forBeatIndex: 1), .regular)
        XCTAssertEqual(AccentPattern.heavyLight.beatAccent(forBeatIndex: 0), .heavy)
        XCTAssertEqual(AccentPattern.heavyLight.beatAccent(forBeatIndex: 1), .light)
        XCTAssertEqual(AccentPattern.heavyLight.beatAccent(forBeatIndex: 2), .heavy)
        XCTAssertEqual(AccentPattern.heavyLight.beatAccent(forBeatIndex: 3), .light)
    }

    func test固定步频始终使用重轻两拍且暂停调速不重开重拍周期() throws {
        let audio = AccentAudioPlaybackSpy()
        let storage = AccentBPMStorageSpy()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: storage,
            clock: AccentClock(date: Date(timeIntervalSince1970: 1_000))
        )

        XCTAssertTrue(session.configureFixedCadence(bpm: BPM(180)!))
        session.start()
        XCTAssertEqual(
            audio.startRequests,
            [AccentAudioRequest(bpm: BPM(180)!, accentPattern: .heavyLight)]
        )

        session.setBPM(200)
        XCTAssertEqual(audio.changeRequests, [])

        try session.pause()
        session.setBPM(200)
        XCTAssertEqual(
            audio.changeRequests,
            [
                AccentChangeRequest(
                    bpm: BPM(200)!,
                    accentPattern: .heavyLight,
                    restartsAccentCycle: false
                )
            ]
        )
    }
}

private struct AccentAudioRequest: Equatable {
    let bpm: BPM
    let accentPattern: AccentPattern
}

private struct AccentChangeRequest: Equatable {
    let bpm: BPM
    let accentPattern: AccentPattern
    let restartsAccentCycle: Bool
}

private final class AccentAudioPlaybackSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    private(set) var startRequests: [AccentAudioRequest] = []
    private(set) var changeRequests: [AccentChangeRequest] = []

    func start(bpm: BPM) throws {
        startRequests.append(AccentAudioRequest(bpm: bpm, accentPattern: .none))
    }

    func start(bpm: BPM, accentPattern: AccentPattern) throws {
        startRequests.append(
            AccentAudioRequest(bpm: bpm, accentPattern: accentPattern)
        )
    }

    func changeBPM(to bpm: BPM) throws {}

    func changeBPM(
        to bpm: BPM,
        accentPattern: AccentPattern,
        restartsAccentCycle: Bool
    ) throws {
        changeRequests.append(
            AccentChangeRequest(
                bpm: bpm,
                accentPattern: accentPattern,
                restartsAccentCycle: restartsAccentCycle
            )
        )
    }

    func pause() throws {}
    func resume() throws {}
    func stop() throws {}
}

private final class AccentClock: MetronomeSessionClock {
    private let date: Date

    init(date: Date) {
        self.date = date
    }

    func now() -> Date {
        date
    }
}

private final class AccentBPMStorageSpy: BPMStorage {
    private var bpm: Int?

    func loadBPM() -> Int? {
        bpm
    }

    func saveBPM(_ bpm: BPM) {
        self.bpm = bpm.value
    }
}
