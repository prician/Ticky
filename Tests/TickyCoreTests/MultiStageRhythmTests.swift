import Foundation
import XCTest
import TickyCore

@MainActor
final class MultiStageRhythmTests: XCTestCase {
    func test多段节奏要求节奏名称阶段名称和正时长() throws {
        let validStages = [
            try XCTUnwrap(
                RhythmStage(name: "热身", durationSeconds: 5, bpm: BPM(160)!)
            ),
            try XCTUnwrap(
                RhythmStage(name: "跑步", durationSeconds: 10, bpm: BPM(180)!)
            ),
        ]

        XCTAssertEqual(
            Rhythm.multiStage(name: "  晚练  ", stages: validStages)?.displayName,
            "晚练"
        )
        XCTAssertNotNil(
            Rhythm.multiStage(
                name: "单阶段",
                stages: [try XCTUnwrap(validStages.first)]
            )
        )
        XCTAssertNil(Rhythm.multiStage(name: "   ", stages: validStages))
        XCTAssertNil(
            Rhythm.multiStage(
                name: "晚练",
                stages: [
                    try XCTUnwrap(
                        RhythmStage(name: "   ", durationSeconds: 5, bpm: BPM(160)!)
                    )
                ]
            )
        )
        XCTAssertNil(RhythmStage(name: "热身", durationSeconds: 0, bpm: BPM(160)!))
    }

    func test多段节奏保留阶段数组顺序() throws {
        let warmup = try XCTUnwrap(
            RhythmStage(name: "热身", durationSeconds: 300, bpm: BPM(160)!)
        )
        let run = try XCTUnwrap(
            RhythmStage(name: "跑步", durationSeconds: 600, bpm: BPM(180)!)
        )
        let cooldown = try XCTUnwrap(
            RhythmStage(name: "放松", durationSeconds: 300, bpm: BPM(150)!)
        )

        let rhythm = try XCTUnwrap(
            Rhythm.multiStage(name: "三步练", stages: [warmup, run, cooldown])
        )

        XCTAssertEqual(rhythm.stages.map(\.name), ["热身", "跑步", "放松"])
        XCTAssertEqual(rhythm.stages.map(\.bpm.value), [160, 180, 150])
    }

    func test创建选择编辑多段节奏使用同一Rhythm对象模型并保留重排顺序() throws {
        let storage = MultiStageStorageSpy()
        let session = makeSession(storage: storage)
        let warmup = try XCTUnwrap(
            RhythmStage(name: "热身", durationSeconds: 5, bpm: BPM(160)!)
        )
        let run = try XCTUnwrap(
            RhythmStage(name: "跑步", durationSeconds: 10, bpm: BPM(180)!)
        )

        let created = try XCTUnwrap(
            session.createMultiStageRhythm(name: "轻快跑", stages: [warmup, run])
        )
        XCTAssertEqual(created.name, "轻快跑")
        XCTAssertEqual(created.stages, [warmup, run])
        XCTAssertEqual(session.savedRhythms.first { $0.id == created.id }, created)
        XCTAssertEqual(session.selectRhythm(id: created.id), .selected)
        XCTAssertEqual(session.currentRhythm, created)

        let updated = try XCTUnwrap(
            session.updateMultiStageRhythm(
                id: created.id,
                name: "轻快跑",
                stages: [run, warmup]
            )
        )
        XCTAssertEqual(updated.stages, [run, warmup])
        XCTAssertEqual(session.currentRhythm, updated)
        XCTAssertEqual(session.savedRhythms.first { $0.id == created.id }, updated)
    }

    func test多段执行自动切换阶段BPM并在最后阶段结束生成单条记录() throws {
        let stages = [
            try XCTUnwrap(
                RhythmStage(name: "热身", durationSeconds: 2, bpm: BPM(160)!)
            ),
            try XCTUnwrap(
                RhythmStage(name: "跑步", durationSeconds: 2, bpm: BPM(180)!)
            ),
        ]
        let rhythm = try XCTUnwrap(
            Rhythm.multiStage(
                name: "两段跑",
                stages: stages,
                updatedAt: Date(timeIntervalSince1970: 900)
            )
        )
        let storage = MultiStageStorageSpy(
            savedRhythms: [rhythm],
            currentRhythm: rhythm
        )
        let audio = MultiStageAudioPlaybackSpy()
        let clock = MultiStageClock(date: Date(timeIntervalSince1970: 1_000))
        let session = makeSession(storage: storage, audio: audio, clock: clock)

        session.start()
        XCTAssertEqual(session.state, .playing)
        XCTAssertEqual(session.activeStageIndex, 0)
        XCTAssertEqual(session.currentStageName, "热身")
        XCTAssertEqual(session.bpm, BPM(160)!)
        XCTAssertEqual(session.stageRemainingSeconds, 2, accuracy: 0.000_001)

        clock.advance(by: 2)
        session.refreshExecutionProgress()

        XCTAssertEqual(audio.startBPMs, [BPM(160)!])
        XCTAssertEqual(audio.changedBPMs, [BPM(180)!])
        XCTAssertEqual(session.activeStageIndex, 1)
        XCTAssertEqual(session.currentStageName, "跑步")
        XCTAssertEqual(session.bpm, BPM(180)!)
        XCTAssertEqual(session.stageRemainingSeconds, 2, accuracy: 0.000_001)
        XCTAssertEqual(session.executionDurationSeconds, 2, accuracy: 0.000_001)

        clock.advance(by: 2)
        session.refreshExecutionProgress()

        XCTAssertEqual(session.state, .idle)
        XCTAssertNil(session.activeSnapshot)
        XCTAssertEqual(audio.stopCount, 1)
        XCTAssertEqual(session.sessionRecords.count, 1)
        let record = try XCTUnwrap(session.sessionRecords.first)
        XCTAssertTrue(record.isCompleted)
        XCTAssertEqual(record.snapshot.rhythm.stages, stages)
        XCTAssertEqual(record.durationSeconds, 4, accuracy: 0.000_001)
    }

    func test暂停冻结阶段剩余和总执行时间继续后从同一点推进() throws {
        let stages = [
            try XCTUnwrap(
                RhythmStage(name: "热身", durationSeconds: 5, bpm: BPM(160)!)
            ),
            try XCTUnwrap(
                RhythmStage(name: "跑步", durationSeconds: 5, bpm: BPM(180)!)
            ),
        ]
        let rhythm = try XCTUnwrap(Rhythm.multiStage(name: "暂停测试", stages: stages))
        let storage = MultiStageStorageSpy(
            savedRhythms: [rhythm],
            currentRhythm: rhythm
        )
        let audio = MultiStageAudioPlaybackSpy()
        let clock = MultiStageClock(date: Date(timeIntervalSince1970: 1_000))
        let session = makeSession(storage: storage, audio: audio, clock: clock)

        session.start()
        XCTAssertEqual(session.activeSnapshot?.rhythm.stages.map(\.name), ["热身", "跑步"])
        clock.advance(by: 2)
        session.refreshExecutionProgress()
        XCTAssertEqual(session.activeStageIndex, 0)
        XCTAssertEqual(session.currentStageName, "热身")
        XCTAssertEqual(session.stageRemainingSeconds, 3, accuracy: 0.000_001)
        XCTAssertEqual(session.executionDurationSeconds, 2, accuracy: 0.000_001)

        try session.pause()
        clock.advance(by: 10)
        XCTAssertEqual(session.activeStageIndex, 0)
        XCTAssertEqual(session.currentStageName, "热身")
        XCTAssertEqual(session.stageRemainingSeconds, 3, accuracy: 0.000_001)
        XCTAssertEqual(session.executionDurationSeconds, 2, accuracy: 0.000_001)

        try session.resume()
        clock.advance(by: 1)
        session.refreshExecutionProgress()
        XCTAssertEqual(session.activeStageIndex, 0)
        XCTAssertEqual(session.stageRemainingSeconds, 2, accuracy: 0.000_001)
        XCTAssertEqual(session.executionDurationSeconds, 3, accuracy: 0.000_001)
    }

    func test阶段切换公开全部阶段和当前阶段且每次切换只触发一次触觉() throws {
        let stages = [
            try XCTUnwrap(
                RhythmStage(name: "热身", durationSeconds: 2, bpm: BPM(160)!)
            ),
            try XCTUnwrap(
                RhythmStage(name: "跑步", durationSeconds: 2, bpm: BPM(180)!)
            ),
            try XCTUnwrap(
                RhythmStage(name: "放松", durationSeconds: 2, bpm: BPM(150)!)
            ),
        ]
        let rhythm = try XCTUnwrap(Rhythm.multiStage(name: "三段跑", stages: stages))
        let storage = MultiStageStorageSpy(
            savedRhythms: [rhythm],
            currentRhythm: rhythm
        )
        let audio = MultiStageAudioPlaybackSpy()
        let clock = MultiStageClock(date: Date(timeIntervalSince1970: 1_000))
        let session = makeSession(storage: storage, audio: audio, clock: clock)
        var transitions: [String] = []
        session.onStageTransition = { transitions.append($0.name) }

        session.start()
        XCTAssertEqual(session.activeSnapshot?.rhythm.stages, stages)

        clock.advance(by: 2)
        session.refreshExecutionProgress()
        XCTAssertEqual(session.activeStageIndex, 1)
        XCTAssertEqual(session.currentStageName, "跑步")
        XCTAssertEqual(transitions, ["跑步"])

        session.refreshExecutionProgress()
        XCTAssertEqual(transitions, ["跑步"])

        clock.advance(by: 2)
        session.refreshExecutionProgress()
        XCTAssertEqual(session.activeStageIndex, 2)
        XCTAssertEqual(session.currentStageName, "放松")
        XCTAssertEqual(transitions, ["跑步", "放松"])
    }

    func test多段播放中调速只影响当前会话且下一阶段从配置BPM开始() throws {
        let stages = [
            try XCTUnwrap(
                RhythmStage(name: "热身", durationSeconds: 2, bpm: BPM(160)!)
            ),
            try XCTUnwrap(
                RhythmStage(name: "跑步", durationSeconds: 2, bpm: BPM(180)!)
            ),
        ]
        let rhythm = try XCTUnwrap(Rhythm.multiStage(name: "两段跑", stages: stages))
        let storage = MultiStageStorageSpy(
            savedRhythms: [rhythm],
            currentRhythm: rhythm
        )
        let audio = MultiStageAudioPlaybackSpy()
        let clock = MultiStageClock(date: Date(timeIntervalSince1970: 1_000))
        let session = makeSession(storage: storage, audio: audio, clock: clock)
        let savedRhythm = session.currentRhythm
        var sharedChanges: [SharedConfigurationLocalChange] = []
        session.onSharedConfigurationChange = { sharedChanges.append($0) }

        session.start()
        session.setBPM(200)
        XCTAssertEqual(session.bpm, BPM(200)!)
        XCTAssertEqual(session.currentRhythm, savedRhythm)
        XCTAssertTrue(sharedChanges.isEmpty)
        XCTAssertEqual(audio.changedBPMs, [BPM(200)!])

        clock.advance(by: 2)
        session.refreshExecutionProgress()
        XCTAssertEqual(session.activeStageIndex, 1)
        XCTAssertEqual(session.currentStageName, "跑步")
        XCTAssertEqual(session.bpm, BPM(180)!)
        XCTAssertEqual(audio.changedBPMs, [BPM(200)!, BPM(180)!])
        XCTAssertEqual(session.currentRhythm, savedRhythm)
        XCTAssertTrue(sharedChanges.isEmpty)
    }

    private func makeSession(
        storage: MultiStageStorageSpy,
        audio: MultiStageAudioPlaybackSpy = MultiStageAudioPlaybackSpy(),
        clock: MultiStageClock = MultiStageClock(date: Date(timeIntervalSince1970: 1_000))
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

private final class MultiStageAudioPlaybackSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    private(set) var startBPMs: [BPM] = []
    private(set) var changedBPMs: [BPM] = []
    private(set) var stopCount = 0

    func start(bpm: BPM) throws {
        startBPMs.append(bpm)
    }

    func changeBPM(to bpm: BPM) throws {
        changedBPMs.append(bpm)
    }

    func pause() throws {}
    func resume() throws {}

    func stop() throws {
        stopCount += 1
    }
}

private final class MultiStageStorageSpy: RhythmStorage,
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

private final class MultiStageClock: MetronomeSessionClock {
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
