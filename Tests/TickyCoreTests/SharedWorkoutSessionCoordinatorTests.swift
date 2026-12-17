import Foundation
import XCTest
import TickyCore

@MainActor
final class SharedWorkoutSessionCoordinatorTests: XCTestCase {
    func testiPhone成功开始运动时请求启动WatchApp() throws {
        let clock = CoordinatorClock(date: date(50))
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
        var watchLaunchRequestCount = 0
        coordinator.onWatchLaunchRequested = {
            watchLaunchRequestCount += 1
        }

        XCTAssertEqual(coordinator.beginIPhoneWorkout(using: snapshot), .started)

        XCTAssertEqual(watchLaunchRequestCount, 1)
    }

    func testiPhone无效快照不请求启动WatchApp() {
        let clock = CoordinatorClock(date: date(60))
        let session = makeSession(clock: clock)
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
        var watchLaunchRequestCount = 0
        coordinator.onWatchLaunchRequested = {
            watchLaunchRequestCount += 1
        }
        let invalidSnapshot = WorkoutExecutionSnapshot(
            mode: .fixedCadence,
            stages: [],
            initialBPM: BPM(180)!,
            singleStageTimer: nil,
            capturedAt: clock.now()
        )

        XCTAssertEqual(
            coordinator.beginIPhoneWorkout(using: invalidSnapshot),
            .invalidSnapshot
        )
        XCTAssertEqual(watchLaunchRequestCount, 0)
    }

    func testWatch本地开始运动不请求启动WatchApp() {
        let clock = CoordinatorClock(date: date(70))
        let session = makeSession(clock: clock)
        let core = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: InMemoryCoordinatorTransport(),
            clock: clock
        )
        let coordinator = SharedWorkoutSessionCoordinator(
            core: core,
            session: session,
            localDevice: watchIdentity
        )
        var watchLaunchRequestCount = 0
        coordinator.onWatchLaunchRequested = {
            watchLaunchRequestCount += 1
        }

        XCTAssertEqual(
            coordinator.beginWatchWorkout(
                using: makeFixedSnapshot(bpm: 180, at: clock.now())
            ),
            .started
        )
        XCTAssertEqual(watchLaunchRequestCount, 0)
    }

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

    func test再次开始会放弃未结束本机运动且不保存() throws {
        let clock = CoordinatorClock(date: date(550))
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
        let abandonedSessionID = try XCTUnwrap(core.state?.session.id)
        clock.advance(by: 3)
        XCTAssertTrue(coordinator.finishCountdown())
        clock.advance(by: 5)
        XCTAssertEqual(session.state, .playing)

        XCTAssertEqual(coordinator.beginIPhoneWorkout(using: snapshot), .started)
        XCTAssertNotEqual(core.state?.session.id, abandonedSessionID)
        XCTAssertEqual(core.state?.phase, .countdown)
        XCTAssertEqual(session.state, .idle)
        XCTAssertTrue(records.isEmpty)
    }

    func test手机先开始时Watch加入只镜像状态不播放音频() throws {
        let clock = CoordinatorClock(date: date(600))
        let phoneAudio = CoordinatorAudioSpy()
        let watchAudio = CoordinatorAudioSpy()
        let phoneSession = makeSession(clock: clock, audio: phoneAudio)
        let watchSession = makeSession(clock: clock, audio: watchAudio)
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

        XCTAssertEqual(
            phoneCoordinator.beginIPhoneWorkout(
                using: makeFixedSnapshot(bpm: 180, at: clock.now())
            ),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(phoneCoordinator.finishCountdown())
        clock.advance(by: 5)

        XCTAssertEqual(phoneAudio.startCount, 1)
        XCTAssertEqual(watchAudio.startCount, 0)
        XCTAssertEqual(phoneSession.state, .playing)
        XCTAssertEqual(watchCore.state?.phase, .playing)
        XCTAssertEqual(watchCoordinator.core.state?.phase, .playing)
        XCTAssertEqual(watchSession.state, .playing)
        XCTAssertEqual(watchCore.currentElapsed(at: clock.now()), 5)
        XCTAssertEqual(phoneCoordinator.core.currentElapsed(at: clock.now()), 5)
    }

    func test手机新开始会加入Watch旧运动且不接管音频() throws {
        let clock = CoordinatorClock(date: date(700))
        let phoneAudio = CoordinatorAudioSpy()
        let watchAudio = CoordinatorAudioSpy()
        let phoneSession = makeSession(clock: clock, audio: phoneAudio)
        let watchSession = makeSession(clock: clock, audio: watchAudio)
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
        var abandonedWatchWorkoutCount = 0
        watchCoordinator.onLocalWorkoutAbandoned = {
            abandonedWatchWorkoutCount += 1
        }
        var watchLaunchRequestCount = 0
        phoneCoordinator.onWatchLaunchRequested = {
            watchLaunchRequestCount += 1
        }

        XCTAssertEqual(
            watchCoordinator.beginWatchWorkout(
                using: makeFixedSnapshot(bpm: 175, at: clock.now())
            ),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(watchCoordinator.finishCountdown())
        clock.advance(by: 20)
        let watchSessionID = try XCTUnwrap(watchCore.state?.session.id)

        XCTAssertEqual(
            phoneCoordinator.beginIPhoneWorkout(
                using: makeFixedSnapshot(bpm: 180, at: clock.now())
            ),
            .adoptedWatchWorkout
        )

        XCTAssertEqual(watchAudio.startCount, 1)
        XCTAssertEqual(phoneAudio.startCount, 0)
        XCTAssertEqual(abandonedWatchWorkoutCount, 0)
        XCTAssertEqual(watchLaunchRequestCount, 0)
        XCTAssertEqual(phoneCore.state?.session.id, watchSessionID)
        XCTAssertEqual(phoneSession.state, .playing)
        XCTAssertEqual(watchSession.state, .playing)
        XCTAssertEqual(phoneCoordinator.core.currentElapsed(at: clock.now()), 20)
    }

    func test手机开始前查询Watch并加入正在进行的运动() async throws {
        let clock = CoordinatorClock(date: date(750))
        let phoneAudio = CoordinatorAudioSpy()
        let watchAudio = CoordinatorAudioSpy()
        let phoneSession = makeSession(clock: clock, audio: phoneAudio)
        let watchSession = makeSession(clock: clock, audio: watchAudio)
        XCTAssertTrue(phoneSession.configureFixedCadence(
            bpm: try XCTUnwrap(BPM(180)),
            singleStageTimer: .off
        ))
        let phoneSnapshot = try XCTUnwrap(phoneSession.makeExecutionSnapshot())
        let phoneTransport = InMemoryCoordinatorTransport()
        let watchCore = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: InMemoryCoordinatorTransport(),
            clock: clock
        )
        let watchCoordinator = SharedWorkoutSessionCoordinator(
            core: watchCore,
            session: watchSession,
            localDevice: watchIdentity
        )
        let phoneCore = SharedWorkoutSyncCore(
            localDevice: phoneIdentity,
            transport: phoneTransport,
            clock: clock
        )
        let phoneCoordinator = SharedWorkoutSessionCoordinator(
            core: phoneCore,
            session: phoneSession,
            localDevice: phoneIdentity
        )
        var watchLaunchRequestCount = 0
        phoneCoordinator.onWatchLaunchRequested = {
            watchLaunchRequestCount += 1
        }

        XCTAssertEqual(
            watchCoordinator.beginWatchWorkout(
                using: makeFixedSnapshot(bpm: 175, at: clock.now())
            ),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(watchCoordinator.finishCountdown())
        clock.advance(by: 12)
        phoneTransport.latestStateForRequest = watchCore.state

        let outcome = await phoneCoordinator.beginIPhoneWorkoutAfterCheckingRemote(
            using: phoneSnapshot
        )

        XCTAssertEqual(phoneTransport.requestCount, 1)
        XCTAssertEqual(outcome, .adoptedWatchWorkout)
        XCTAssertEqual(phoneCore.state?.session.id, watchCore.state?.session.id)
        XCTAssertEqual(phoneCore.currentElapsed(at: clock.now()), 12)
        XCTAssertEqual(phoneAudio.startCount, 0)
        XCTAssertEqual(watchAudio.startCount, 1)
        XCTAssertEqual(watchLaunchRequestCount, 0)
    }

    func test另一场运动结束不会终止本机当前运动() throws {
        let clock = CoordinatorClock(date: date(800))
        let phoneSession = makeSession(clock: clock)
        let watchSession = makeSession(clock: clock)
        let phoneCore = SharedWorkoutSyncCore(
            localDevice: phoneIdentity,
            transport: InMemoryCoordinatorTransport(),
            clock: clock
        )
        let watchCore = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: InMemoryCoordinatorTransport(),
            clock: clock
        )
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
        var remoteRecords: [WorkoutRecord] = []
        phoneCoordinator.onRemoteRecord = { record, _ in
            remoteRecords.append(record)
        }

        XCTAssertEqual(
            phoneCoordinator.beginIPhoneWorkout(
                using: makeFixedSnapshot(bpm: 180, at: clock.now())
            ),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(phoneCoordinator.finishCountdown())
        let phoneSessionID = try XCTUnwrap(phoneCore.state?.session.id)

        XCTAssertEqual(
            watchCoordinator.beginWatchWorkout(
                using: makeFixedSnapshot(bpm: 170, at: clock.now())
            ),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(watchCoordinator.finishCountdown())
        clock.advance(by: 10)
        watchCoordinator.requestEnd()
        XCTAssertTrue(watchCoordinator.confirmEnd())
        let ended = try XCTUnwrap(watchCore.latestEndedState)

        phoneCore.receiveRemoteState(ended)

        XCTAssertEqual(phoneCore.state?.session.id, phoneSessionID)
        XCTAssertEqual(phoneCore.state?.phase, .playing)
        XCTAssertEqual(phoneSession.state, .playing)
        XCTAssertEqual(remoteRecords.map(\.id), [ended.session.recordID])
    }

    func test一端确认结束后另一端真正停止且旧状态不能恢复这场运动() throws {
        let clock = CoordinatorClock(date: date(800))
        let phoneSession = makeSession(clock: clock)
        let watchSession = makeSession(clock: clock)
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
        var watchRecords: [WorkoutRecord] = []
        watchSession.onWorkoutRecordCreated = { watchRecords.append($0) }

        XCTAssertEqual(
            phoneCoordinator.beginIPhoneWorkout(
                using: makeFixedSnapshot(bpm: 180, at: clock.now())
            ),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(phoneCoordinator.finishCountdown())
        clock.advance(by: 5)
        let endedSessionID = try XCTUnwrap(phoneCore.state?.session.id)
        let recordID = try XCTUnwrap(phoneCore.state?.session.recordID)
        var staleActiveState = try XCTUnwrap(watchCore.state)
        XCTAssertEqual(watchSession.state, .playing)

        phoneCoordinator.requestEnd()
        XCTAssertTrue(phoneCoordinator.confirmEnd())

        XCTAssertEqual(watchSession.state, .idle)
        XCTAssertTrue(watchCore.isEndedHandled(recordID: recordID))
        XCTAssertTrue(phoneCore.isEndedHandled(recordID: recordID))
        XCTAssertEqual(watchRecords.map(\.id), [recordID])

        // A late active state and a duplicate ended state must not revive the
        // workout or add a second record.
        watchCore.receiveRemoteState(staleActiveState)
        XCTAssertNil(watchCore.state)
        XCTAssertEqual(watchSession.state, .idle)

        staleActiveState.sourceDevice = watchIdentity
        phoneCore.acknowledgeEnded()
        phoneCore.receiveRemoteState(staleActiveState)
        XCTAssertNil(phoneCore.state)
        XCTAssertEqual(
            phoneCoordinator.beginIPhoneWorkout(
                using: makeFixedSnapshot(bpm: 180, at: clock.now())
            ),
            .started
        )
        XCTAssertNotEqual(phoneCore.state?.session.id, endedSessionID)
        XCTAssertEqual(phoneCore.state?.elapsedSeconds, 0)
    }

    func test手机重开后点击开始重新加入自己的运动并恢复HealthKit() throws {
        let clock = CoordinatorClock(date: date(900))
        let phoneCore = SharedWorkoutSyncCore(
            localDevice: phoneIdentity,
            transport: InMemoryCoordinatorTransport(),
            clock: clock
        )
        let phoneSession = makeSession(clock: clock)
        let phoneCoordinator = SharedWorkoutSessionCoordinator(
            core: phoneCore,
            session: phoneSession,
            localDevice: phoneIdentity
        )
        XCTAssertEqual(
            phoneCoordinator.beginIPhoneWorkout(
                using: makeFixedSnapshot(bpm: 180, at: clock.now())
            ),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(phoneCoordinator.finishCountdown())
        clock.advance(by: 60)
        let liveState = try XCTUnwrap(phoneCore.state)

        // Relaunch: a fresh core, coordinator and session on the same device.
        let relaunchedCore = SharedWorkoutSyncCore(
            localDevice: phoneIdentity,
            transport: InMemoryCoordinatorTransport(),
            clock: clock
        )
        let relaunchedSession = makeSession(clock: clock)
        let relaunchedCoordinator = SharedWorkoutSessionCoordinator(
            core: relaunchedCore,
            session: relaunchedSession,
            localDevice: phoneIdentity
        )
        var healthKitStarts: [Date] = []
        relaunchedCoordinator.onLocalWorkoutStarted = { healthKitStarts.append($0) }
        var watchLaunchRequests = 0
        relaunchedCoordinator.onWatchLaunchRequested = { watchLaunchRequests += 1 }

        relaunchedCore.receiveRemoteState(liveState)
        XCTAssertEqual(relaunchedSession.state, .idle, "重开后先待机，不自动恢复运动")

        XCTAssertEqual(
            relaunchedCoordinator.beginIPhoneWorkout(
                using: makeFixedSnapshot(bpm: 180, at: clock.now())
            ),
            .adoptedWatchWorkout
        )
        XCTAssertEqual(relaunchedCore.state?.session.id, liveState.session.id)
        XCTAssertEqual(relaunchedCore.currentElapsed(at: clock.now()), 60)
        XCTAssertEqual(relaunchedSession.state, .playing)
        XCTAssertEqual(healthKitStarts, [liveState.startsAt].compactMap { $0 })
        XCTAssertEqual(watchLaunchRequests, 0)

    }

    private var phoneIdentity: SharedWorkoutDeviceIdentity {
        SharedWorkoutDeviceIdentity(role: .iPhone, sourceID: "phone")
    }

    private var watchIdentity: SharedWorkoutDeviceIdentity {
        SharedWorkoutDeviceIdentity(role: .watch, sourceID: "watch")
    }

    private func makeSession(
        clock: CoordinatorClock,
        audio: CoordinatorAudioSpy = CoordinatorAudioSpy()
    ) -> MetronomeSession {
        MetronomeSession(
            audioPlaybackService: audio,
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
            recordKind: .fixedCadence,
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
    var latestStateForRequest: SharedWorkoutExecutionState?
    private(set) var requestCount = 0

    var isCounterpartAvailable: Bool {
        isCounterpartAvailableOverride ?? (peer != nil)
    }

    func send(_ state: SharedWorkoutExecutionState) throws {
        guard peer != nil else { return }
        peer?.receiver?.receiveRemoteState(state)
    }

    func requestLatestState() async -> SharedWorkoutExecutionState? {
        requestCount += 1
        return latestStateForRequest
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
    private(set) var startCount = 0

    func start(bpm: BPM) throws {
        startCount += 1
    }
    func changeBPM(to bpm: BPM) throws {}
    func pause() throws {}
    func resume() throws {}
    func stop() throws {}
}

private final class CoordinatorBPMStorage: BPMStorage {
    func loadBPM() -> Int? { nil }
    func saveBPM(_ bpm: BPM) {}
}
