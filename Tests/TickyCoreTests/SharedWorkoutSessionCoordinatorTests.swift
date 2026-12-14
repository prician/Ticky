import Foundation
import XCTest
import TickyCore

@MainActor
final class SharedWorkoutSessionCoordinatorTests: XCTestCase {
    func test协调层使用共享记录ID结束本地运动() throws {
        let clock = CoordinatorClock(date: date(100))
        let session = makeSession(clock: clock)
        XCTAssertTrue(session.configureFixedCadence(
            bpm: try XCTUnwrap(BPM(180)),
            singleStageTimer: .off
        ))
        let snapshot = try XCTUnwrap(session.makeExecutionSnapshot())
        let core = SharedWorkoutSyncCore(
            localDevice: phoneIdentity,
            transport: InMemoryCoordinatorTransport(),
            clock: clock
        )
        let coordinator = SharedWorkoutSessionCoordinator(
            core: core,
            session: session,
            localDevice: phoneIdentity
        )
        var records: [WorkoutRecord] = []
        session.onWorkoutRecordCreated = { records.append($0) }

        XCTAssertEqual(coordinator.beginIPhoneWorkout(using: snapshot), .started)
        let recordID = try XCTUnwrap(core.state?.session.recordID)
        clock.advance(by: 3)
        XCTAssertTrue(coordinator.finishCountdown())
        clock.advance(by: 10)

        coordinator.requestEnd()
        XCTAssertTrue(coordinator.confirmEnd())

        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(record.id, recordID)
        XCTAssertEqual(record.durationSeconds, 10)
        XCTAssertEqual(session.state, .idle)
    }

    func testiPhone待机接收Watch结束记录且不成为HealthKit写入方() throws {
        let clock = CoordinatorClock(date: date(200))
        let phoneSession = makeSession(clock: clock)
        let phoneTransport = InMemoryCoordinatorTransport()
        let watchTransport = InMemoryCoordinatorTransport()
        phoneTransport.peer = watchTransport
        watchTransport.peer = phoneTransport

        let phoneCore = SharedWorkoutSyncCore(
            localDevice: phoneIdentity,
            transport: phoneTransport,
            clock: clock
        )
        let watchCore = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: watchTransport,
            clock: clock
        )
        phoneTransport.receiver = phoneCore
        watchTransport.receiver = watchCore
        let phoneCoordinator = SharedWorkoutSessionCoordinator(
            core: phoneCore,
            session: phoneSession,
            localDevice: phoneIdentity
        )

        var receivedRecords: [WorkoutRecord] = []
        var receivedStates: [SharedWorkoutExecutionState] = []
        phoneCoordinator.onRemoteRecord = { record, state in
            receivedRecords.append(record)
            receivedStates.append(state)
        }

        XCTAssertEqual(watchCore.beginWatchWorkout(
            using: makeFixedSnapshot(bpm: 175, at: clock.now())
        ), .started)
        let recordID = try XCTUnwrap(watchCore.state?.session.recordID)
        clock.advance(by: 3)
        XCTAssertTrue(watchCore.confirmCountdown())
        clock.advance(by: 30)
        watchCore.pause()
        watchCore.requestEnd()
        XCTAssertTrue(watchCore.confirmEnd())

        XCTAssertEqual(receivedRecords.count, 1)
        XCTAssertEqual(receivedRecords[0].id, recordID)
        XCTAssertEqual(receivedRecords[0].durationSeconds, 30)
        XCTAssertEqual(receivedStates.first?.session.recordID, recordID)
        XCTAssertFalse(try XCTUnwrap(receivedStates.first).shouldWriteHealthKit(on: phoneIdentity))
        XCTAssertTrue(try XCTUnwrap(receivedStates.first).shouldWriteHealthKit(on: watchIdentity))
        XCTAssertEqual(phoneSession.state, .idle)
    }

    func test自然完成静默同步完成决策且继续后双端恢复() throws {
        let clock = CoordinatorClock(date: date(300))
        let phoneSession = makeSession(clock: clock)
        let watchSession = makeSession(clock: clock)
        let stages = [
            try XCTUnwrap(WorkoutStage(minutes: 1, bpm: BPM(160)!)),
            try XCTUnwrap(WorkoutStage(minutes: 1, bpm: BPM(180)!)),
        ]
        XCTAssertTrue(phoneSession.configureStageTraining(stages))

        let phoneTransport = InMemoryCoordinatorTransport()
        let watchTransport = InMemoryCoordinatorTransport()
        phoneTransport.peer = watchTransport
        watchTransport.peer = phoneTransport
        let phoneCore = SharedWorkoutSyncCore(
            localDevice: phoneIdentity,
            transport: phoneTransport,
            clock: clock
        )
        let watchCore = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: watchTransport,
            clock: clock
        )
        phoneTransport.receiver = phoneCore
        watchTransport.receiver = watchCore
        let phoneCoordinator = SharedWorkoutSessionCoordinator(
            core: phoneCore,
            session: phoneSession,
            localDevice: phoneIdentity
        )
        let watchCoordinator = SharedWorkoutSessionCoordinator(
            core: watchCore,
            session: watchSession,
            localDevice: watchIdentity
        )
        phoneSession.onWorkoutCompletionDecision = { _ in
            phoneCoordinator.handleNaturalCompletion()
        }
        watchSession.onWorkoutCompletionDecision = { _ in
            watchCoordinator.handleNaturalCompletion()
        }

        let snapshot = try XCTUnwrap(phoneSession.makeExecutionSnapshot())
        XCTAssertEqual(phoneCoordinator.beginIPhoneWorkout(using: snapshot), .started)
        clock.advance(by: 3)
        XCTAssertTrue(phoneCoordinator.finishCountdown())
        clock.advance(by: 120)
        phoneCoordinator.refresh()

        XCTAssertEqual(phoneSession.completionDecision?.reason, .stageTrainingCompleted)
        XCTAssertEqual(watchSession.completionDecision?.reason, .stageTrainingCompleted)
        XCTAssertEqual(phoneCore.state?.phase, .paused)
        XCTAssertEqual(watchCore.state?.phase, .paused)

        phoneCoordinator.resolveCompletion(.continueWorkout)
        clock.advance(by: 1)
        phoneCoordinator.refresh()
        XCTAssertEqual(phoneSession.state, .playing)
        XCTAssertEqual(watchSession.state, .playing)
        XCTAssertNil(phoneSession.completionDecision)
        XCTAssertNil(watchSession.completionDecision)
        XCTAssertEqual(phoneCore.state?.phase, .playing)
        XCTAssertEqual(watchCore.state?.phase, .playing)

        XCTAssertFalse(phoneCoordinator.shouldShowCompletionDecisionLocally)
        phoneCoordinator.pause()
        XCTAssertEqual(phoneSession.state, .paused)
        XCTAssertNil(phoneSession.completionDecision)
        XCTAssertEqual(phoneCore.state?.phase, .paused)
    }

    func test配对Watch断连时iPhone展示完成决策() throws {
        let clock = CoordinatorClock(date: date(350))
        let session = makeSession(clock: clock)
        XCTAssertTrue(session.configureFixedCadence(
            bpm: try XCTUnwrap(BPM(180)),
            singleStageTimer: .off
        ))
        let snapshot = try XCTUnwrap(session.makeExecutionSnapshot())
        let transport = InMemoryCoordinatorTransport()
        transport.isCounterpartAvailableOverride = true
        let core = SharedWorkoutSyncCore(
            localDevice: phoneIdentity,
            transport: transport,
            clock: clock
        )
        let coordinator = SharedWorkoutSessionCoordinator(
            core: core,
            session: session,
            localDevice: phoneIdentity
        )

        XCTAssertEqual(coordinator.beginIPhoneWorkout(using: snapshot), .started)
        XCTAssertFalse(coordinator.shouldShowCompletionDecisionLocally)

        transport.isCounterpartAvailableOverride = false
        XCTAssertTrue(coordinator.shouldShowCompletionDecisionLocally)
    }

    func test结束取消恢复原播放状态() throws {
        let clock = CoordinatorClock(date: date(400))
        let session = makeSession(clock: clock)
        XCTAssertTrue(session.configureFixedCadence(
            bpm: try XCTUnwrap(BPM(180)),
            singleStageTimer: .off
        ))
        let snapshot = try XCTUnwrap(session.makeExecutionSnapshot())
        let core = SharedWorkoutSyncCore(
            localDevice: phoneIdentity,
            transport: InMemoryCoordinatorTransport(),
            clock: clock
        )
        let coordinator = SharedWorkoutSessionCoordinator(
            core: core,
            session: session,
            localDevice: phoneIdentity
        )

        XCTAssertEqual(coordinator.beginIPhoneWorkout(using: snapshot), .started)
        clock.advance(by: 3)
        XCTAssertTrue(coordinator.finishCountdown())
        clock.advance(by: 10)

        coordinator.requestEnd()
        coordinator.cancelEnd()
        XCTAssertEqual(core.state?.phase, .playing)
        XCTAssertEqual(session.state, .playing)

        coordinator.pause()
        coordinator.requestEnd()
        coordinator.cancelEnd()
        XCTAssertEqual(core.state?.phase, .paused)
        XCTAssertEqual(session.state, .paused)
    }

    func test倒计时确认在已开始时保持幂等() throws {
        let clock = CoordinatorClock(date: date(500))
        let session = makeSession(clock: clock)
        XCTAssertTrue(session.configureFixedCadence(
            bpm: try XCTUnwrap(BPM(180)),
            singleStageTimer: .off
        ))
        let snapshot = try XCTUnwrap(session.makeExecutionSnapshot())
        let core = SharedWorkoutSyncCore(
            localDevice: phoneIdentity,
            transport: InMemoryCoordinatorTransport(),
            clock: clock
        )
        let coordinator = SharedWorkoutSessionCoordinator(
            core: core,
            session: session,
            localDevice: phoneIdentity
        )

        XCTAssertEqual(coordinator.beginIPhoneWorkout(using: snapshot), .started)
        clock.advance(by: 3)
        XCTAssertTrue(coordinator.finishCountdown())
        clock.advance(by: 1)
        XCTAssertTrue(coordinator.finishCountdown())
        XCTAssertEqual(coordinator.countdownDeadline, nil)
        XCTAssertEqual(core.state?.phase, .playing)
        XCTAssertEqual(session.state, .playing)
    }

    private var phoneIdentity: SharedWorkoutDeviceIdentity {
        SharedWorkoutDeviceIdentity(role: .iPhone, sourceID: "phone")
    }

    private var watchIdentity: SharedWorkoutDeviceIdentity {
        SharedWorkoutDeviceIdentity(role: .watch, sourceID: "watch")
    }

    private func makeSession(clock: CoordinatorClock) -> MetronomeSession {
        MetronomeSession(
            audioPlaybackService: CoordinatorAudioSpy(),
            bpmStorage: CoordinatorBPMStorage(),
            clock: clock
        )
    }

    private func makeFixedSnapshot(
        bpm: Int,
        at date: Date
    ) -> WorkoutExecutionSnapshot {
        WorkoutExecutionSnapshot(
            mode: .fixedCadence,
            stages: [],
            initialBPM: BPM(bpm)!,
            singleStageTimer: .off,
            recordTitle: nil,
            capturedAt: date
        )
    }

    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: seconds)
    }
}

@MainActor
private final class InMemoryCoordinatorTransport: SharedWorkoutSyncTransport {
    enum TransportError: Error {
        case unavailable
    }

    weak var peer: InMemoryCoordinatorTransport?
    weak var receiver: SharedWorkoutSyncCore?
    var isCounterpartAvailableOverride: Bool?

    var isCounterpartAvailable: Bool {
        isCounterpartAvailableOverride ?? (peer != nil)
    }

    func send(_ state: SharedWorkoutExecutionState) throws {
        guard peer != nil else { return }
        peer?.receiver?.receiveRemoteState(state)
    }
}

private final class CoordinatorClock: MetronomeSessionClock {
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

private final class CoordinatorAudioSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?

    func start(bpm: BPM) throws {}
    func changeBPM(to bpm: BPM) throws {}
    func pause() throws {}
    func resume() throws {}
    func stop() throws {}
}

private final class CoordinatorBPMStorage: BPMStorage {
    func loadBPM() -> Int? { nil }
    func saveBPM(_ bpm: BPM) {}
}
