import Foundation
import XCTest
import TickyCore

@MainActor
final class V3SessionCoreTests: XCTestCase {
    func test固定步频与阶段训练配置分离且阶段边界受限() throws {
        let oneStage = try XCTUnwrap(
            WorkoutStage(minutes: 10, bpm: BPM(60)!)
        )
        XCTAssertNil(WorkoutStage(minutes: 0, bpm: BPM(170)!))
        XCTAssertNil(WorkoutStage(minutes: 121, bpm: BPM(170)!))
        XCTAssertFalse(
            V3SessionAudioSpy.makeSession().configureStageTraining([oneStage])
        )
        XCTAssertFalse(
            V3SessionAudioSpy.makeSession().configureStageTraining(
                (1...6).map {
                    WorkoutStage(minutes: 1, bpm: BPM(160 + $0)!)!
                }
            )
        )

        let session = V3SessionAudioSpy.makeSession()
        let fixed = try XCTUnwrap(BPM(180))
        XCTAssertFalse(session.configureFixedCadence(
            bpm: try XCTUnwrap(BPM(60)),
            singleStageTimer: .off
        ))
        XCTAssertTrue(session.configureFixedCadence(
            bpm: fixed,
            singleStageTimer: .minutes(15)
        ))
        XCTAssertEqual(session.workoutMode, .fixedCadence)
        XCTAssertEqual(session.fixedCadenceConfiguration.bpm, fixed)
        XCTAssertEqual(session.fixedCadenceConfiguration.singleStageTimer, .minutes(15))

        let stages = [
            try XCTUnwrap(WorkoutStage(minutes: 10, bpm: BPM(170)!)),
            try XCTUnwrap(WorkoutStage(minutes: 30, bpm: BPM(180)!)),
        ]
        XCTAssertTrue(session.configureStageTraining(stages))
        XCTAssertEqual(session.workoutMode, .stageTraining)
        XCTAssertEqual(session.stageTrainingStages, stages)
        XCTAssertEqual(session.fixedCadenceConfiguration.bpm, fixed)
        XCTAssertFalse(session.setSingleStageTimer(.minutes(5)))
    }

    func test开始运动生成不可变执行快照且活动期间拒绝配置替换() throws {
        let clock = V3SessionClock(date: Date(timeIntervalSince1970: 1_000))
        let session = V3SessionAudioSpy.makeSession(clock: clock)
        let stages = [
            try XCTUnwrap(WorkoutStage(minutes: 1, bpm: BPM(170)!)),
            try XCTUnwrap(WorkoutStage(minutes: 2, bpm: BPM(180)!)),
        ]
        XCTAssertTrue(session.configureStageTraining(stages))
        XCTAssertTrue(session.startWorkout())

        let snapshot = try XCTUnwrap(session.executionSnapshot)
        XCTAssertEqual(snapshot.mode, .stageTraining)
        XCTAssertEqual(snapshot.stages, stages)
        XCTAssertEqual(snapshot.initialBPM, BPM(170)!)
        XCTAssertNil(snapshot.singleStageTimer)
        XCTAssertEqual(snapshot.capturedAt, Date(timeIntervalSince1970: 1_000))

        let replacement = [
            try XCTUnwrap(WorkoutStage(minutes: 3, bpm: BPM(190)!)),
            try XCTUnwrap(WorkoutStage(minutes: 4, bpm: BPM(200)!)),
        ]
        XCTAssertFalse(session.configureStageTraining(replacement))
        XCTAssertEqual(session.executionSnapshot, snapshot)
        XCTAssertEqual(session.stageTrainingStages, stages)
    }

    func test接管运行中阶段运动采用总时长当前阶段与暂停状态() throws {
        let clock = V3SessionClock(date: Date(timeIntervalSince1970: 1_000))
        let audio = V3SessionAudioSpy()
        let session = V3SessionAudioSpy.makeSession(audio: audio, clock: clock)
        var records: [WorkoutRecord] = []
        session.onWorkoutRecordCreated = { records.append($0) }
        let snapshot = WorkoutExecutionSnapshot(
            mode: .stageTraining,
            stages: [
                try XCTUnwrap(WorkoutStage(minutes: 1, bpm: BPM(160)!)),
                try XCTUnwrap(WorkoutStage(minutes: 1, bpm: BPM(180)!)),
            ],
            initialBPM: BPM(160)!,
            singleStageTimer: nil,
            recordKind: .stageTraining,
            capturedAt: clock.now()
        )

        XCTAssertTrue(session.startWorkout(
            using: snapshot,
            elapsedSeconds: 75,
            isPaused: true
        ))

        XCTAssertEqual(session.state, .paused)
        XCTAssertEqual(session.executionDurationSeconds, 75)
        XCTAssertEqual(session.activeStageIndex, 1)
        XCTAssertEqual(session.bpm, BPM(180)!)
        XCTAssertEqual(audio.startedBPMs, [BPM(160)!])
        XCTAssertEqual(audio.changedBPMs, [BPM(180)!])
        XCTAssertEqual(audio.pauseCount, 1)
        XCTAssertTrue(records.isEmpty)
    }

    func test阶段顺序推进到最后一段后暂停并等待完成决策() throws {
        let clock = V3SessionClock(date: Date(timeIntervalSince1970: 1_000))
        let audio = V3SessionAudioSpy()
        let session = V3SessionAudioSpy.makeSession(audio: audio, clock: clock)
        var records: [WorkoutRecord] = []
        session.onWorkoutRecordCreated = { records.append($0) }
        let stages = [
            try XCTUnwrap(WorkoutStage(minutes: 1, bpm: BPM(160)!)),
            try XCTUnwrap(WorkoutStage(minutes: 1, bpm: BPM(180)!)),
        ]
        XCTAssertTrue(session.configureStageTraining(stages))
        XCTAssertTrue(session.startWorkout())

        clock.advance(by: 60)
        session.refreshExecutionProgress()
        XCTAssertEqual(session.activeStageIndex, 1)
        XCTAssertEqual(session.bpm, BPM(180)!)
        XCTAssertEqual(audio.changedBPMs, [BPM(180)!])

        clock.advance(by: 60)
        session.refreshExecutionProgress()
        XCTAssertEqual(session.state, .paused)
        XCTAssertEqual(audio.pauseCount, 1)
        XCTAssertEqual(records.count, 0)
        XCTAssertEqual(
            session.completionDecision?.reason,
            .stageTrainingCompleted
        )

        clock.advance(by: 30)
        XCTAssertEqual(session.executionDurationSeconds, 120, accuracy: 0.000_001)
        XCTAssertTrue(
            try session.resolveWorkoutCompletion(.finishAndSave)
        )
        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(session.completionDecision, nil)
        XCTAssertEqual(audio.stopCount, 1)
    }

    func test暂停后才可调速且阶段训练下一段恢复预设BPM() throws {
        let clock = V3SessionClock(date: Date(timeIntervalSince1970: 1_000))
        let audio = V3SessionAudioSpy()
        let session = V3SessionAudioSpy.makeSession(audio: audio, clock: clock)
        var records: [WorkoutRecord] = []
        session.onWorkoutRecordCreated = { records.append($0) }
        let stages = [
            try XCTUnwrap(WorkoutStage(minutes: 1, bpm: BPM(160)!)),
            try XCTUnwrap(WorkoutStage(minutes: 1, bpm: BPM(180)!)),
        ]
        XCTAssertTrue(session.configureStageTraining(stages))
        XCTAssertTrue(session.startWorkout())

        session.setBPM(200)
        XCTAssertEqual(session.bpm, BPM(160)!)
        XCTAssertTrue(audio.changedBPMs.isEmpty)

        try session.pause()
        session.setBPM(200)
        XCTAssertEqual(session.bpm, BPM(200)!)
        XCTAssertEqual(audio.changedBPMs, [BPM(200)!])
        XCTAssertEqual(session.stageTrainingStages, stages)

        try session.resume()
        clock.advance(by: 60)
        session.refreshExecutionProgress()
        XCTAssertEqual(session.activeStageIndex, 1)
        XCTAssertEqual(session.bpm, BPM(180)!)
        XCTAssertEqual(audio.changedBPMs, [BPM(200)!, BPM(180)!])
    }

    func test固定模式单段计时暂停冻结且到点进入决策继续后不再重启计时() throws {
        let clock = V3SessionClock(date: Date(timeIntervalSince1970: 1_000))
        let audio = V3SessionAudioSpy()
        let session = V3SessionAudioSpy.makeSession(audio: audio, clock: clock)
        var records: [WorkoutRecord] = []
        session.onWorkoutRecordCreated = { records.append($0) }
        XCTAssertTrue(session.configureFixedCadence(
            bpm: BPM(180)!,
            singleStageTimer: .minutes(1)
        ))
        XCTAssertTrue(session.startWorkout())
        XCTAssertEqual(session.timerRemainingSeconds, 60)

        clock.advance(by: 30)
        try session.pause()
        clock.advance(by: 100)
        XCTAssertEqual(session.timerRemainingSeconds, 30)
        try session.resume()
        clock.advance(by: 30)
        session.refreshExecutionProgress()

        XCTAssertEqual(session.state, .paused)
        XCTAssertEqual(audio.pauseCount, 2)
        XCTAssertEqual(records.count, 0)
        XCTAssertEqual(session.completionDecision?.reason, .singleStageTimerCompleted)

        clock.advance(by: 20)
        XCTAssertTrue(try session.resolveWorkoutCompletion(.continueWorkout))
        XCTAssertEqual(session.state, .playing)
        clock.advance(by: 20)
        session.refreshExecutionProgress()
        XCTAssertEqual(session.state, .playing)
        XCTAssertEqual(session.timerRemainingSeconds, 0)
        XCTAssertEqual(records.count, 0)

        try session.end()
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(
            records[0].durationSeconds,
            80,
            accuracy: 0.000_001
        )
    }
}

private final class V3SessionClock: MetronomeSessionClock {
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

private final class V3SessionAudioSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    private(set) var startedBPMs: [BPM] = []
    private(set) var changedBPMs: [BPM] = []
    private(set) var pauseCount = 0
    private(set) var resumeCount = 0
    private(set) var stopCount = 0

    static func makeSession(
        audio: V3SessionAudioSpy = V3SessionAudioSpy(),
        clock: V3SessionClock = V3SessionClock(date: Date(timeIntervalSince1970: 1_000))
    ) -> MetronomeSession {
        MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: V3SessionStorageSpy(),
            clock: clock
        )
    }

    func start(bpm: BPM) throws {
        startedBPMs.append(bpm)
    }

    func changeBPM(to bpm: BPM) throws {
        changedBPMs.append(bpm)
    }

    func pause() throws {
        pauseCount += 1
    }

    func resume() throws {
        resumeCount += 1
    }

    func stop() throws {
        stopCount += 1
    }
}

private final class V3SessionStorageSpy: BPMStorage {
    private var bpm: Int?

    init(bpm: Int? = nil) {
        self.bpm = bpm
    }

    func loadBPM() -> Int? {
        bpm
    }

    func saveBPM(_ bpm: BPM) {
        self.bpm = bpm.value
    }
}
