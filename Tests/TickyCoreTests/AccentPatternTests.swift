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

    func test多段节奏每阶段独立保存重轻音配置() throws {
        let stages = [
            try XCTUnwrap(
                RhythmStage(
                    name: "热身",
                    durationSeconds: 2,
                    bpm: BPM(160)!,
                    accentPattern: .none
                )
            ),
            try XCTUnwrap(
                RhythmStage(
                    name: "跑步",
                    durationSeconds: 2,
                    bpm: BPM(180)!,
                    accentPattern: .heavyLight
                )
            ),
        ]

        let rhythm = try XCTUnwrap(Rhythm.multiStage(name: "两段跑", stages: stages))

        XCTAssertEqual(rhythm.stages.map(\.accentPattern), [.none, .heavyLight])
    }

    func test实时调速后重轻拍序号连续前进且不补拍不重叠() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        var schedule = BeatAccentSchedule(
            bpm: BPM(120)!,
            accentPattern: .heavyLight,
            startingAt: start
        )

        let firstAfterChange = schedule.changeBPM(
            to: BPM(90)!,
            accentPattern: .heavyLight,
            at: start.addingTimeInterval(0.75),
            restartsAccentCycle: false
        )

        XCTAssertEqual(firstAfterChange.index, 2)
        XCTAssertEqual(firstAfterChange.accent, .heavy)
        XCTAssertEqual(
            firstAfterChange.dueDate.timeIntervalSince(start),
            1.0,
            accuracy: 0.000_001
        )
        XCTAssertGreaterThan(firstAfterChange.dueDate, start.addingTimeInterval(0.75))

        let secondAfterChange = schedule.changeBPM(
            to: BPM(120)!,
            accentPattern: .heavyLight,
            at: start.addingTimeInterval(1.1),
            restartsAccentCycle: false
        )

        XCTAssertEqual(secondAfterChange.index, 3)
        XCTAssertEqual(secondAfterChange.accent, .light)
        XCTAssertEqual(
            secondAfterChange.dueDate.timeIntervalSince(start),
            5.0 / 3.0,
            accuracy: 0.000_001
        )
        XCTAssertGreaterThan(secondAfterChange.dueDate, start.addingTimeInterval(1.1))
    }

    func test单段节奏创建和编辑保存重轻音配置() throws {
        let initial = Rhythm.defaultSingleStage(bpm: BPM(180)!)
        let storage = AccentStorageSpy(
            savedRhythms: [initial],
            currentRhythm: initial
        )
        let session = makeSession(storage: storage, audio: AccentAudioPlaybackSpy())
        var sharedChanges: [SharedConfigurationLocalChange] = []
        session.onSharedConfigurationChange = { sharedChanges.append($0) }

        let created = try XCTUnwrap(
            session.createSingleStageRhythm(
                name: "重轻跑",
                bpm: BPM(180)!,
                accentPattern: .heavyLight
            )
        )
        XCTAssertEqual(created.stages.first?.accentPattern, .heavyLight)
        XCTAssertEqual(session.savedRhythms.last?.stages.first?.accentPattern, .heavyLight)

        let updated = try XCTUnwrap(
            session.updateSingleStageRhythm(
                id: created.id,
                name: "重轻跑",
                bpm: BPM(190)!,
                accentPattern: .none
            )
        )
        XCTAssertEqual(updated.stages.first?.accentPattern, AccentPattern.none)
        XCTAssertEqual(
            storage.loadSavedRhythms().last?.stages.first?.accentPattern,
            AccentPattern.none
        )
        XCTAssertEqual(sharedChanges.count, 2)
    }

    func test单段节奏可保存重轻音且实时调速不写回共享配置() throws {
        let rhythm = try XCTUnwrap(
            Rhythm.singleStage(
                bpm: BPM(180)!,
                name: "重轻跑",
                accentPattern: .heavyLight
            )
        )
        let storage = AccentStorageSpy(savedRhythms: [rhythm], currentRhythm: rhythm)
        let audio = AccentAudioPlaybackSpy()
        let session = makeSession(storage: storage, audio: audio)
        let savedRhythm = session.currentRhythm
        var sharedChanges: [SharedConfigurationLocalChange] = []
        session.onSharedConfigurationChange = { sharedChanges.append($0) }

        session.start()
        session.setBPM(200)

        XCTAssertEqual(
            audio.startRequests,
            [AccentAudioRequest(bpm: BPM(180)!, accentPattern: .heavyLight)]
        )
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
        XCTAssertEqual(session.accentPattern, .heavyLight)
        XCTAssertEqual(session.currentRhythm, savedRhythm)
        XCTAssertTrue(sharedChanges.isEmpty)
    }

    func test旧关闭重轻音单段节奏开始时规范为重轻拍() throws {
        let rhythm = try XCTUnwrap(
            Rhythm.singleStage(
                bpm: BPM(180)!,
                name: "旧单段",
                accentPattern: .none
            )
        )
        let storage = AccentStorageSpy(savedRhythms: [rhythm], currentRhythm: rhythm)
        let audio = AccentAudioPlaybackSpy()
        let session = makeSession(storage: storage, audio: audio)

        session.start()

        XCTAssertEqual(session.accentPattern, .heavyLight)
        XCTAssertEqual(session.activeSnapshot?.rhythm.stages.map(\.accentPattern), [.heavyLight])
        XCTAssertEqual(
            audio.startRequests,
            [AccentAudioRequest(bpm: BPM(180)!, accentPattern: .heavyLight)]
        )
        XCTAssertEqual(session.currentRhythm, rhythm)
    }

    func test旧关闭重轻音多段节奏开始及后续阶段都规范为重轻拍() throws {
        let stages = [
            try XCTUnwrap(
                RhythmStage(
                    name: "热身",
                    durationSeconds: 2,
                    bpm: BPM(160)!,
                    accentPattern: .none
                )
            ),
            try XCTUnwrap(
                RhythmStage(
                    name: "跑步",
                    durationSeconds: 2,
                    bpm: BPM(180)!,
                    accentPattern: .none
                )
            ),
        ]
        let rhythm = try XCTUnwrap(Rhythm.multiStage(name: "旧两段", stages: stages))
        let storage = AccentStorageSpy(savedRhythms: [rhythm], currentRhythm: rhythm)
        let audio = AccentAudioPlaybackSpy()
        let clock = AccentClock(date: Date(timeIntervalSince1970: 1_000))
        let session = makeSession(storage: storage, audio: audio, clock: clock)

        session.start()

        XCTAssertEqual(session.accentPattern, .heavyLight)
        XCTAssertEqual(
            session.activeSnapshot?.rhythm.stages.map(\.accentPattern),
            [.heavyLight, .heavyLight]
        )
        XCTAssertEqual(
            audio.startRequests,
            [AccentAudioRequest(bpm: BPM(160)!, accentPattern: .heavyLight)]
        )

        clock.advance(by: 2)
        session.refreshExecutionProgress()

        XCTAssertEqual(session.activeStageIndex, 1)
        XCTAssertEqual(session.accentPattern, .heavyLight)
        XCTAssertEqual(
            audio.changeRequests,
            [
                AccentChangeRequest(
                    bpm: BPM(180)!,
                    accentPattern: .heavyLight,
                    restartsAccentCycle: true
                )
            ]
        )
        XCTAssertEqual(session.currentRhythm, rhythm)
    }

    private func makeSession(
        storage: AccentStorageSpy,
        audio: AccentAudioPlaybackSpy,
        clock: AccentClock = AccentClock(date: Date(timeIntervalSince1970: 1_000))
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

private final class AccentStorageSpy: RhythmStorage,
    SessionRecordStorage,
    BPMStorage {
    private var savedRhythms: [Rhythm]
    private var currentRhythm: Rhythm?
    private var records: [SessionRecord] = []
    private var bpm: Int?

    init(savedRhythms: [Rhythm] = [], currentRhythm: Rhythm? = nil) {
        self.savedRhythms = savedRhythms
        self.currentRhythm = currentRhythm
    }

    func loadSavedRhythms() -> [Rhythm] {
        savedRhythms
    }

    func saveSavedRhythms(_ rhythms: [Rhythm]) {
        savedRhythms = rhythms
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
