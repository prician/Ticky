import Foundation
import XCTest
import TickyCore

@MainActor
final class SharedWorkoutSyncTests: XCTestCase {
    func test倒计时交出完整执行快照且传输不可用不阻塞本机开始() throws {
        let snapshot = makeFixedSnapshot(bpm: 180, at: 10)
        let offlineTransport = InMemoryWorkoutTransport()
        offlineTransport.isAvailable = false
        let offlineCore = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: offlineTransport,
            clock: MutableWorkoutSyncClock(date: date(10))
        )

        XCTAssertEqual(
            offlineCore.beginIPhoneWorkout(using: snapshot),
            .started
        )
        XCTAssertEqual(offlineCore.state?.phase, .countdown)
        XCTAssertEqual(offlineCore.state?.executionSnapshot, snapshot)
        XCTAssertEqual(
            offlineCore.state?.countdownDeadline,
            date(13)
        )
        XCTAssertEqual(offlineCore.state?.elapsedSeconds, 0)
        XCTAssertFalse(offlineCore.isTransportAvailable)

        let phoneTransport = InMemoryWorkoutTransport()
        let watchTransport = InMemoryWorkoutTransport()
        let clock = MutableWorkoutSyncClock(date: date(20))
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: phoneTransport,
            clock: clock
        )
        let watch = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: watchTransport,
            clock: clock
        )
        phoneTransport.peer = watchTransport
        watchTransport.peer = phoneTransport
        phoneTransport.receiver = phone
        watchTransport.receiver = watch

        XCTAssertEqual(phone.beginIPhoneWorkout(using: snapshot), .started)
        let handedOff = try XCTUnwrap(watch.state)
        XCTAssertEqual(handedOff.session.id, phone.state?.session.id)
        XCTAssertEqual(handedOff.executionSnapshot, snapshot)
        XCTAssertEqual(handedOff.countdownDeadline, date(23))
        XCTAssertEqual(handedOff.phase, .countdown)
    }

    func test双端暂停继续结束与暂停调速双向同步() throws {
        let phoneTransport = InMemoryWorkoutTransport()
        let watchTransport = InMemoryWorkoutTransport()
        let clock = MutableWorkoutSyncClock(date: date(100))
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: phoneTransport,
            clock: clock
        )
        let watch = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: watchTransport,
            clock: clock
        )
        phoneTransport.peer = watchTransport
        watchTransport.peer = phoneTransport
        phoneTransport.receiver = phone
        watchTransport.receiver = watch

        XCTAssertEqual(
            phone.beginIPhoneWorkout(using: makeFixedSnapshot(bpm: 180, at: 100)),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(phone.confirmCountdown())
        XCTAssertEqual(clock.now(), date(103))

        clock.advance(by: 10)
        watch.pause()
        XCTAssertEqual(phone.state?.phase, .paused)
        XCTAssertEqual(phone.state?.elapsedSeconds, 10)
        XCTAssertEqual(watch.state?.elapsedSeconds, 10)

        phone.adjustPausedBPM(try XCTUnwrap(BPM(190)))
        XCTAssertEqual(phone.state?.currentBPM, BPM(190))
        XCTAssertEqual(watch.state?.currentBPM, BPM(190))
        XCTAssertEqual(phone.state?.executionSnapshot.initialBPM, BPM(180))

        clock.advance(by: 5)
        phone.resume()
        XCTAssertEqual(watch.state?.phase, .playing)
        XCTAssertEqual(phone.state?.elapsed(at: clock.now()), 10)

        clock.advance(by: 2)
        phone.requestEnd()
        XCTAssertEqual(phone.state?.phase, .ending)
        XCTAssertEqual(watch.state?.phase, .ending)
        XCTAssertEqual(phone.state?.endRequestedBy, iPhoneIdentity)
        XCTAssertFalse(watch.confirmEnd(), "非操作端不能确认结束")

        XCTAssertTrue(phone.confirmEnd())
        XCTAssertEqual(phone.state?.phase, .ended)
        XCTAssertEqual(watch.state?.phase, .ended)
        XCTAssertEqual(phone.state?.elapsed(at: clock.now()), 12)
        XCTAssertEqual(watch.state?.elapsed(at: clock.now()), 12)
        XCTAssertEqual(phone.state?.session.id, watch.state?.session.id)
    }

    func testiPhone新开始会加入旧Watch运动而非接管() throws {
        let phoneTransport = InMemoryWorkoutTransport()
        let watchTransport = InMemoryWorkoutTransport()
        let clock = MutableWorkoutSyncClock(date: date(200))
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: phoneTransport,
            clock: clock
        )
        let watch = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: watchTransport,
            clock: clock
        )
        phoneTransport.peer = watchTransport
        watchTransport.peer = phoneTransport
        phoneTransport.receiver = phone
        watchTransport.receiver = watch

        var phoneEvents: [SharedWorkoutSyncEvent] = []
        phone.onEvent = { phoneEvents.append($0) }

        XCTAssertEqual(
            watch.beginWatchWorkout(using: makeFixedSnapshot(bpm: 175, at: 200)),
            .started
        )
        XCTAssertNil(phone.state, "Watch 单独开始不驱动 iPhone")
        clock.advance(by: 3)
        XCTAssertTrue(watch.confirmCountdown())
        XCTAssertNil(phone.state)
        clock.advance(by: 20)

        let watchSessionID = try XCTUnwrap(watch.state?.session.id)
        let outcome = phone.beginIPhoneWorkout(
            using: makeFixedSnapshot(bpm: 200, at: clock.now().timeIntervalSince1970)
        )

        XCTAssertEqual(outcome, .adoptedWatchWorkout)
        let adopted = try XCTUnwrap(phone.state)
        XCTAssertEqual(adopted.session.id, watchSessionID)
        XCTAssertEqual(adopted.phase, .playing)
        XCTAssertEqual(adopted.executionSnapshot.initialBPM, BPM(175))
        XCTAssertEqual(adopted.startsAt, date(203))
        XCTAssertEqual(phone.currentElapsed(at: clock.now()), 20)
        XCTAssertFalse(adopted.shouldWriteHealthKit(on: iPhoneIdentity))
        XCTAssertTrue(adopted.shouldWriteHealthKit(on: watchIdentity))
        XCTAssertEqual(phoneEvents, [.adoptedWatchWorkout])
    }

    func testiPhone开始前查询Watch状态并加入正在进行的运动() async throws {
        let clock = MutableWorkoutSyncClock(date: date(500))
        let watch = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock
        )
        XCTAssertEqual(
            watch.beginWatchWorkout(using: makeFixedSnapshot(bpm: 175, at: 500)),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(watch.confirmCountdown())
        clock.advance(by: 20)

        let phoneTransport = InMemoryWorkoutTransport()
        phoneTransport.latestStateForRequest = watch.state
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: phoneTransport,
            clock: clock
        )

        let outcome = await phone.beginIPhoneWorkoutAfterCheckingRemote(
            using: makeFixedSnapshot(bpm: 200, at: 523)
        )

        XCTAssertEqual(phoneTransport.requestCount, 1)
        XCTAssertEqual(outcome, .adoptedWatchWorkout)
        XCTAssertEqual(phone.state?.session.id, watch.state?.session.id)
        XCTAssertEqual(phone.currentElapsed(at: clock.now()), 20)
    }

    func testiPhone查询不到Watch时按原逻辑本地开始() async throws {
        let clock = MutableWorkoutSyncClock(date: date(550))
        let transport = InMemoryWorkoutTransport()
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: transport,
            clock: clock
        )

        let outcome = await phone.beginIPhoneWorkoutAfterCheckingRemote(
            using: makeFixedSnapshot(bpm: 180, at: 550)
        )

        XCTAssertEqual(transport.requestCount, 1)
        XCTAssertEqual(outcome, .started)
        XCTAssertEqual(phone.state?.phase, .countdown)
        XCTAssertEqual(phone.state?.session.originatingDevice, iPhoneIdentity)
        XCTAssertEqual(phone.state?.countdownDeadline, date(553))
    }

    func test双端同时倒计时以先创建的会话为准() throws {
        let clock = MutableWorkoutSyncClock(date: date(600))
        let phoneTransport = InMemoryWorkoutTransport()
        let watchTransport = InMemoryWorkoutTransport()
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: phoneTransport,
            clock: clock
        )
        let watch = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: watchTransport,
            clock: clock
        )

        XCTAssertEqual(
            watch.beginWatchWorkout(using: makeFixedSnapshot(bpm: 175, at: 600)),
            .started
        )
        clock.advance(by: 1)
        XCTAssertEqual(
            phone.beginIPhoneWorkout(using: makeFixedSnapshot(bpm: 180, at: 601)),
            .started
        )
        let phoneInitial = try XCTUnwrap(phone.state)
        let watchInitial = try XCTUnwrap(watch.state)

        phone.receiveRemoteState(watchInitial)
        watch.receiveRemoteState(phoneInitial)

        XCTAssertEqual(phone.state?.session.id, watchInitial.session.id)
        XCTAssertEqual(watch.state?.session.id, watchInitial.session.id)
        XCTAssertEqual(phone.state?.phase, .countdown)
        XCTAssertEqual(phone.state?.countdownDeadline, watchInitial.countdownDeadline)
    }

    func test本地有运动会话时另一场结束只同步记录且不打断当前运动() throws {
        let clock = MutableWorkoutSyncClock(date: date(650))
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock
        )
        let watch = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock
        )
        var phoneRecords: [WorkoutRecord] = []
        phone.onEvent = { event in
            if case .ended(let record) = event { phoneRecords.append(record) }
        }

        XCTAssertEqual(
            phone.beginIPhoneWorkout(using: makeFixedSnapshot(bpm: 180, at: 650)),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(phone.confirmCountdown())
        let phoneSessionID = try XCTUnwrap(phone.state?.session.id)

        XCTAssertEqual(
            watch.beginWatchWorkout(using: makeFixedSnapshot(bpm: 170, at: 653)),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(watch.confirmCountdown())
        clock.advance(by: 10)
        watch.pause()
        watch.requestEnd()
        XCTAssertTrue(watch.confirmEnd())
        let ended = try XCTUnwrap(watch.state)

        phone.receiveRemoteState(ended)
        phone.receiveRemoteState(ended)

        XCTAssertEqual(phone.state?.session.id, phoneSessionID)
        XCTAssertEqual(phone.state?.phase, .playing)
        XCTAssertEqual(phoneRecords.map(\.id), [ended.session.recordID])
    }

    func test同一运动只产生一条WorkoutRecord且Watch记录同步到iPhone() throws {
        let phoneTransport = InMemoryWorkoutTransport()
        let watchTransport = InMemoryWorkoutTransport()
        let clock = MutableWorkoutSyncClock(date: date(300))
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: phoneTransport,
            clock: clock
        )
        let watch = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: watchTransport,
            clock: clock
        )
        phoneTransport.peer = watchTransport
        watchTransport.peer = phoneTransport
        phoneTransport.receiver = phone
        watchTransport.receiver = watch

        var watchRecords: [WorkoutRecord] = []
        var phoneRecords: [WorkoutRecord] = []
        watch.onEvent = { event in
            if case .ended(let record) = event { watchRecords.append(record) }
        }
        phone.onEvent = { event in
            if case .ended(let record) = event { phoneRecords.append(record) }
        }

        XCTAssertEqual(
            watch.beginWatchWorkout(using: makeFixedSnapshot(bpm: 170, at: 300)),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(watch.confirmCountdown())
        clock.advance(by: 30)
        watch.pause()
        watch.requestEnd()
        XCTAssertTrue(watch.confirmEnd())

        let watchRecord = try XCTUnwrap(watchRecords.first)
        XCTAssertEqual(watchRecords.count, 1)
        XCTAssertEqual(phoneRecords.count, 1)
        XCTAssertEqual(phoneRecords[0].id, watchRecord.id)
        XCTAssertEqual(phoneRecords[0].durationSeconds, 30)
        XCTAssertEqual(phoneRecords[0].kind, watchRecord.kind)
        XCTAssertEqual(phoneRecords[0].bpm, watchRecord.bpm)
        XCTAssertEqual(phoneRecords[0].stages, watchRecord.stages)

        phone.receiveRemoteState(try XCTUnwrap(watch.state))
        XCTAssertEqual(phoneRecords.count, 1, "重复接收结束状态不能重复生成记录")
    }

    func testHealthKit只由运动会话最早发起设备写入() throws {
        let phoneCore = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: MutableWorkoutSyncClock(date: date(400))
        )
        XCTAssertEqual(
            phoneCore.beginIPhoneWorkout(
                using: makeFixedSnapshot(bpm: 180, at: 400)
            ),
            .started
        )
        let phoneDriven = try XCTUnwrap(phoneCore.state)
        XCTAssertEqual(phoneDriven.session.healthKitWriterDeviceID, iPhoneIdentity.sourceID)
        XCTAssertTrue(phoneDriven.shouldWriteHealthKit(on: iPhoneIdentity))
        XCTAssertFalse(phoneDriven.shouldWriteHealthKit(on: watchIdentity))

        let watchCore = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: MutableWorkoutSyncClock(date: date(410))
        )
        XCTAssertEqual(
            watchCore.beginWatchWorkout(
                using: makeFixedSnapshot(bpm: 185, at: 410)
            ),
            .started
        )
        let watchDriven = try XCTUnwrap(watchCore.state)
        XCTAssertEqual(watchDriven.session.healthKitWriterDeviceID, watchIdentity.sourceID)
        XCTAssertTrue(watchDriven.shouldWriteHealthKit(on: watchIdentity))
        XCTAssertFalse(watchDriven.shouldWriteHealthKit(on: iPhoneIdentity))

        let phoneTransport = InMemoryWorkoutTransport()
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: phoneTransport,
            clock: MutableWorkoutSyncClock(date: date(420))
        )
        phone.receiveRemoteState(watchDriven)
        XCTAssertEqual(
            phone.beginIPhoneWorkout(
                using: makeFixedSnapshot(bpm: 190, at: 420)
            ),
            .adoptedWatchWorkout
        )
        let adopted = try XCTUnwrap(phone.state)
        XCTAssertEqual(adopted.session.id, watchDriven.session.id)
        XCTAssertFalse(adopted.shouldWriteHealthKit(on: iPhoneIdentity))
        XCTAssertTrue(adopted.shouldWriteHealthKit(on: watchIdentity))
    }

    func test结束状态待确认队列按记录去重并持久化() throws {
        let clock = MutableWorkoutSyncClock(date: date(700))
        let core = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock
        )
        XCTAssertEqual(
            core.beginWatchWorkout(using: makeFixedSnapshot(bpm: 180, at: 700)),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(core.confirmCountdown())
        clock.advance(by: 8)
        core.pause()
        core.requestEnd()
        XCTAssertTrue(core.confirmEnd())
        var ended = try XCTUnwrap(core.state)
        ended.revision += 1

        let suiteName = "SharedWorkoutEndedOutboxTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let outbox = SharedWorkoutEndedOutbox(defaults: defaults, key: "outbox")
        outbox.store(try XCTUnwrap(core.state))
        outbox.store(ended)

        let reloaded = SharedWorkoutEndedOutbox(defaults: defaults, key: "outbox")
        XCTAssertEqual(reloaded.all().count, 1)
        XCTAssertEqual(reloaded.all().first?.revision, ended.revision)

        reloaded.remove(recordID: ended.session.recordID)
        XCTAssertTrue(reloaded.all().isEmpty)
    }

    func test结束状态只有本机处理完成后才允许确认收到() throws {
        let clock = MutableWorkoutSyncClock(date: date(900))
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock
        )
        let recordID: UUID

        XCTAssertEqual(
            phone.beginIPhoneWorkout(using: makeFixedSnapshot(bpm: 180, at: 900)),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(phone.confirmCountdown())
        recordID = try XCTUnwrap(phone.state?.session.recordID)
        XCTAssertFalse(phone.isEndedHandled(recordID: recordID))

        phone.requestEnd()
        XCTAssertTrue(phone.confirmEnd())
        XCTAssertTrue(phone.isEndedHandled(recordID: recordID))
        XCTAssertFalse(phone.isEndedHandled(recordID: UUID()))
    }

    func test手机重开后保持待机且点击开始重新加入自己的运动() throws {
        let clock = MutableWorkoutSyncClock(date: date(1_000))
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock
        )
        XCTAssertEqual(
            phone.beginIPhoneWorkout(using: makeFixedSnapshot(bpm: 180, at: 1_000)),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(phone.confirmCountdown())
        clock.advance(by: 60)
        let liveState = try XCTUnwrap(phone.state)

        // The phone app was killed and relaunched: standby until the user taps start.
        let relaunchedPhone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock
        )
        var relaunchedEvents: [SharedWorkoutSyncEvent] = []
        relaunchedPhone.onEvent = { relaunchedEvents.append($0) }
        relaunchedPhone.receiveRemoteState(liveState)
        XCTAssertNil(relaunchedPhone.state)
        XCTAssertTrue(relaunchedEvents.isEmpty)

        XCTAssertEqual(
            relaunchedPhone.beginIPhoneWorkout(using: makeFixedSnapshot(bpm: 200, at: 1_063)),
            .adoptedWatchWorkout
        )
        XCTAssertEqual(relaunchedPhone.state?.session.id, liveState.session.id)
        XCTAssertEqual(relaunchedPhone.currentElapsed(at: clock.now()), 60)
        XCTAssertEqual(relaunchedEvents, [.adoptedWatchWorkout])

        // The same holds for the Watch after it was killed and relaunched.
        let watch = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock
        )
        XCTAssertEqual(
            watch.beginWatchWorkout(using: makeFixedSnapshot(bpm: 180, at: 1_063)),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(watch.confirmCountdown())
        clock.advance(by: 15)
        let watchState = try XCTUnwrap(watch.state)
        let relaunchedWatch = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock
        )
        relaunchedWatch.receiveRemoteState(watchState)
        XCTAssertNil(relaunchedWatch.state)
        XCTAssertEqual(
            relaunchedWatch.beginWatchWorkout(using: makeFixedSnapshot(bpm: 200, at: 1_081)),
            .adoptedWatchWorkout
        )
        XCTAssertEqual(relaunchedWatch.state?.session.id, watchState.session.id)
        XCTAssertEqual(relaunchedWatch.currentElapsed(at: clock.now()), 15)
    }

    func test待机设备收到自己发起运动的结束状态仍保存记录() throws {
        let clock = MutableWorkoutSyncClock(date: date(1_100))
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock
        )
        XCTAssertEqual(
            phone.beginIPhoneWorkout(using: makeFixedSnapshot(bpm: 180, at: 1_100)),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(phone.confirmCountdown())
        clock.advance(by: 20)
        phone.requestEnd()
        XCTAssertTrue(phone.confirmEnd())
        let endedState = try XCTUnwrap(phone.state)
        let endedAt = endedState.endedAt ?? endedState.updatedAt

        let relaunchedPhone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock
        )
        var events: [SharedWorkoutSyncEvent] = []
        relaunchedPhone.onEvent = { events.append($0) }
        relaunchedPhone.receiveRemoteState(endedState)
        XCTAssertNil(relaunchedPhone.state)
        XCTAssertEqual(events, [.ended(WorkoutRecord(
            id: endedState.session.recordID,
            snapshot: endedState.executionSnapshot,
            date: endedAt,
            durationSeconds: endedState.elapsed(at: endedAt),
            isCompleted: true
        )!)])
    }

    func test已结束的会话在重启后仍不能被旧状态恢复() throws {
        let suiteName = "SharedWorkoutSyncTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsSharedWorkoutEndedSessionStore(defaults: defaults)
        let clock = MutableWorkoutSyncClock(date: date(1_200))
        let phone = SharedWorkoutSyncCore(
            localDevice: iPhoneIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock,
            endedSessionStore: store
        )
        XCTAssertEqual(
            phone.beginIPhoneWorkout(using: makeFixedSnapshot(bpm: 180, at: 1_200)),
            .started
        )
        clock.advance(by: 3)
        XCTAssertTrue(phone.confirmCountdown())
        clock.advance(by: 10)
        let stalePlaying = try XCTUnwrap(phone.state)
        phone.requestEnd()
        XCTAssertTrue(phone.confirmEnd())

        let relaunchedWatch = SharedWorkoutSyncCore(
            localDevice: watchIdentity,
            transport: InMemoryWorkoutTransport(),
            clock: clock,
            endedSessionStore: store
        )
        var events: [SharedWorkoutSyncEvent] = []
        relaunchedWatch.onEvent = { events.append($0) }
        relaunchedWatch.receiveRemoteState(stalePlaying)
        XCTAssertNil(relaunchedWatch.state, "已结束的会话不能被旧的播放状态恢复")
        XCTAssertTrue(events.isEmpty)
    }

    private var iPhoneIdentity: SharedWorkoutDeviceIdentity {
        SharedWorkoutDeviceIdentity(role: .iPhone, sourceID: "phone")
    }

    private var watchIdentity: SharedWorkoutDeviceIdentity {
        SharedWorkoutDeviceIdentity(role: .watch, sourceID: "watch")
    }

    private func makeFixedSnapshot(
        bpm: Int,
        at seconds: TimeInterval
    ) -> WorkoutExecutionSnapshot {
        WorkoutExecutionSnapshot(
            mode: .fixedCadence,
            stages: [],
            initialBPM: BPM(bpm)!,
            singleStageTimer: .off,
            recordKind: .fixedCadence,
            capturedAt: date(seconds)
        )
    }

    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: seconds)
    }
}

@MainActor
private final class InMemoryWorkoutTransport: SharedWorkoutSyncTransport {
    enum TransportError: Error {
        case unavailable
    }

    weak var peer: InMemoryWorkoutTransport?
    weak var receiver: SharedWorkoutSyncCore?
    var isAvailable = true
    var latestStateForRequest: SharedWorkoutExecutionState?
    private(set) var requestCount = 0
    private(set) var sentStates: [SharedWorkoutExecutionState] = []

    var isCounterpartAvailable: Bool { peer != nil }

    func send(_ state: SharedWorkoutExecutionState) throws {
        guard isAvailable else { throw TransportError.unavailable }
        sentStates.append(state)
        peer?.receiver?.receiveRemoteState(state)
    }

    func requestLatestState() async -> SharedWorkoutExecutionState? {
        requestCount += 1
        return latestStateForRequest
    }
}

private final class MutableWorkoutSyncClock: MetronomeSessionClock {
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
