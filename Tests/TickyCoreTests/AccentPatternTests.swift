import Foundation
import XCTest
import TickyCore

@MainActor
final class AccentPatternTests: XCTestCase {
    func test固定两拍始终从重拍开始并轻重交替() {
        let start = Date(timeIntervalSince1970: 1_000)
        let bpm = BPM(180)!
        var schedule = BeatAccentSchedule(bpm: bpm, startingAt: start)

        XCTAssertEqual(schedule.nextBeat.accent, .heavy)
        schedule.advance(to: start.addingTimeInterval(bpm.secondsPerBeat * 0.5))
        XCTAssertEqual(schedule.nextBeat.accent, .light)
        schedule.advance(to: start.addingTimeInterval(bpm.secondsPerBeat * 1.5))
        XCTAssertEqual(schedule.nextBeat.accent, .heavy)
        schedule.advance(to: start.addingTimeInterval(bpm.secondsPerBeat * 2.5))
        XCTAssertEqual(schedule.nextBeat.accent, .light)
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
        XCTAssertEqual(audio.startRequests, [BPM(180)!])

        session.setBPM(200)
        XCTAssertEqual(audio.changeRequests, [])

        try session.pause()
        session.setBPM(200)
        XCTAssertEqual(
            audio.changeRequests,
            [AccentChangeRequest(bpm: BPM(200)!, restartsAccentCycle: false)]
        )
    }
}

private struct AccentChangeRequest: Equatable {
    let bpm: BPM
    let restartsAccentCycle: Bool
}

private final class AccentAudioPlaybackSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    private(set) var startRequests: [BPM] = []
    private(set) var changeRequests: [AccentChangeRequest] = []

    func start(bpm: BPM) throws {
        startRequests.append(bpm)
    }

    func changeBPM(to bpm: BPM) throws {}

    func changeBPM(to bpm: BPM, restartsAccentCycle: Bool) throws {
        changeRequests.append(
            AccentChangeRequest(
                bpm: bpm,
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
