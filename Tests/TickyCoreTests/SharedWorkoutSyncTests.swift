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

    func testiPhone待机时接管Watch运动且不二次倒计时或计时() throws {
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
        XCTAssertEqual(adopted.elapsed(at: clock.now()), 20)
        XCTAssertEqual(adopted.executionSnapshot.initialBPM, BPM(175))
        XCTAssertEqual(adopted.startsAt, date(203))
        XCTAssertTrue(adopted.shouldWriteHealthKit(on: watchIdentity))
        XCTAssertFalse(adopted.shouldWriteHealthKit(on: iPhoneIdentity))
        XCTAssertEqual(phoneEvents, [.adoptedWatchWorkout])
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
        XCTAssertTrue(adopted.shouldWriteHealthKit(on: watchIdentity))
        XCTAssertFalse(adopted.shouldWriteHealthKit(on: iPhoneIdentity))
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
            recordTitle: nil,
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
    private(set) var sentStates: [SharedWorkoutExecutionState] = []

    var isCounterpartAvailable: Bool { peer != nil }

    func send(_ state: SharedWorkoutExecutionState) throws {
        guard isAvailable else { throw TransportError.unavailable }
        sentStates.append(state)
        peer?.receiver?.receiveRemoteState(state)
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
