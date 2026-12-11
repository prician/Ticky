import Foundation
import XCTest
import TickyCore

@MainActor
final class BPMSyncCoreTests: XCTestCase {
    func testiPhone本机修改发送记录且Watch应用后更新并持久化() {
        let phoneTransport = BPMSyncTransportSpy()
        let phoneStorage = BPMSyncRecordStorageSpy()
        let phoneCore = makeCore(
            sourceID: "phone",
            storage: phoneStorage,
            transport: phoneTransport,
            now: Date(timeIntervalSince1970: 1_000)
        )

        phoneCore.localBPMDidChange(BPM(190)!)

        XCTAssertEqual(phoneCore.bpm.value, 190)
        XCTAssertEqual(phoneStorage.savedRecords.count, 1)
        XCTAssertEqual(phoneStorage.loadRecord(), phoneTransport.sentRecords.first)
        XCTAssertEqual(phoneTransport.sentRecords.first?.sourceID, "phone")
        XCTAssertEqual(phoneTransport.sentRecords.first?.modifiedAt, Date(timeIntervalSince1970: 1_000))

        let watchStorage = BPMSyncRecordStorageSpy()
        let watchTransport = BPMSyncTransportSpy()
        let watchCore = makeCore(
            sourceID: "watch",
            storage: watchStorage,
            transport: watchTransport
        )
        watchCore.receiveApplicationContext(phoneTransport.sentRecords[0].applicationContext)

        XCTAssertEqual(watchCore.bpm.value, 190)
        XCTAssertEqual(watchStorage.loadRecord()?.bpm, BPM(190)!)
        XCTAssertTrue(watchTransport.sentRecords.isEmpty, "远端更新不应回声发送")
        XCTAssertEqual(watchCore.status, .updated)
    }

    func testWatch本机修改发送记录且iPhone应用后更新并持久化() {
        let watchTransport = BPMSyncTransportSpy()
        let watchStorage = BPMSyncRecordStorageSpy()
        let watchCore = makeCore(
            sourceID: "watch",
            storage: watchStorage,
            transport: watchTransport,
            now: Date(timeIntervalSince1970: 2_000)
        )

        watchCore.localBPMDidChange(BPM(175)!)

        XCTAssertEqual(watchTransport.sentRecords.first?.sourceID, "watch")
        XCTAssertEqual(watchTransport.sentRecords.first?.bpm, BPM(175)!)

        let phoneStorage = BPMSyncRecordStorageSpy()
        let phoneTransport = BPMSyncTransportSpy()
        let phoneCore = makeCore(
            sourceID: "phone",
            storage: phoneStorage,
            transport: phoneTransport
        )
        phoneCore.receiveApplicationContext(watchTransport.sentRecords[0].applicationContext)

        XCTAssertEqual(phoneCore.bpm.value, 175)
        XCTAssertEqual(phoneStorage.loadRecord()?.bpm, BPM(175)!)
        XCTAssertTrue(phoneTransport.sentRecords.isEmpty)
    }

    func test较新记录覆盖较旧记录而后到达的旧记录不回退() {
        let older = BPMSyncRecord(
            bpm: BPM(180)!,
            modifiedAt: Date(timeIntervalSince1970: 10),
            sourceID: "watch"
        )
        let newer = BPMSyncRecord(
            bpm: BPM(205)!,
            modifiedAt: Date(timeIntervalSince1970: 20),
            sourceID: "phone"
        )
        let storage = BPMSyncRecordStorageSpy(record: older)
        let core = makeCore(sourceID: "watch", storage: storage)

        core.receiveApplicationContext(newer.applicationContext)
        core.receiveApplicationContext(older.applicationContext)

        XCTAssertEqual(core.bpm.value, 205)
        XCTAssertEqual(storage.loadRecord(), newer)
        XCTAssertEqual(storage.savedRecords, [newer])
    }

    func test相同修改时间按来源标识确定性收敛且与到达顺序无关() throws {
        let fromA = BPMSyncRecord(
            bpm: BPM(170)!,
            modifiedAt: Date(timeIntervalSince1970: 30),
            sourceID: "A"
        )
        let fromZ = BPMSyncRecord(
            bpm: BPM(220)!,
            modifiedAt: Date(timeIntervalSince1970: 30),
            sourceID: "Z"
        )

        let firstStorage = BPMSyncRecordStorageSpy()
        let secondStorage = BPMSyncRecordStorageSpy()
        let first = makeCore(sourceID: "receiver-1", storage: firstStorage)
        let second = makeCore(sourceID: "receiver-2", storage: secondStorage)

        first.receiveApplicationContext(fromA.applicationContext)
        first.receiveApplicationContext(fromZ.applicationContext)
        second.receiveApplicationContext(fromZ.applicationContext)
        second.receiveApplicationContext(fromA.applicationContext)

        XCTAssertEqual(first.bpm.value, fromZ.bpm.value)
        XCTAssertEqual(second.bpm.value, fromZ.bpm.value)
        XCTAssertEqual(firstStorage.loadRecord(), fromZ)
        XCTAssertEqual(secondStorage.loadRecord(), fromZ)
    }

    func test重复远端上下文保持幂等且不更新存储() {
        let record = BPMSyncRecord(
            bpm: BPM(200)!,
            modifiedAt: Date(timeIntervalSince1970: 40),
            sourceID: "phone"
        )
        let storage = BPMSyncRecordStorageSpy()
        let transport = BPMSyncTransportSpy()
        let core = makeCore(sourceID: "watch", storage: storage, transport: transport)

        core.receiveApplicationContext(record.applicationContext)
        core.receiveApplicationContext(record.applicationContext)

        XCTAssertEqual(core.bpm.value, 200)
        XCTAssertEqual(core.status, .updated)
        XCTAssertEqual(storage.savedRecords, [record])
        XCTAssertTrue(transport.sentRecords.isEmpty)
    }

    func test传输不可用时本机修改仍保存且恢复后重试最新记录() {
        let storage = BPMSyncRecordStorageSpy()
        let transport = BPMSyncTransportSpy()
        transport.sendError = SyncTransportStub.unavailable
        let core = makeCore(
            sourceID: "phone",
            storage: storage,
            transport: transport,
            now: Date(timeIntervalSince1970: 50)
        )

        core.localBPMDidChange(BPM(190)!)

        XCTAssertEqual(core.bpm.value, 190)
        XCTAssertEqual(storage.loadRecord()?.bpm, BPM(190)!)
        XCTAssertEqual(core.status, .unavailable)
        XCTAssertTrue(transport.sentRecords.isEmpty)

        transport.sendError = nil
        core.retrySync()

        XCTAssertEqual(core.status, .waitingForSync)
        XCTAssertEqual(transport.sentRecords.last, storage.loadRecord())
    }

    func test离线本机修改重建核心后仍重试发送最新记录() throws {
        let storage = BPMSyncRecordStorageSpy()
        let offlineTransport = BPMSyncTransportSpy()
        offlineTransport.sendError = SyncTransportStub.unavailable
        let first = makeCore(
            sourceID: "phone",
            storage: storage,
            transport: offlineTransport,
            now: Date(timeIntervalSince1970: 55)
        )

        first.localBPMDidChange(BPM(190)!)

        let latestRecord = try XCTUnwrap(storage.loadRecord())
        XCTAssertEqual(first.status, .unavailable)

        let recoveredTransport = BPMSyncTransportSpy()
        let rebuilt = makeCore(
            sourceID: "phone",
            storage: storage,
            transport: recoveredTransport,
            now: Date(timeIntervalSince1970: 56)
        )

        XCTAssertEqual(rebuilt.bpm.value, 190)
        XCTAssertEqual(rebuilt.status, .waitingForSync)
        XCTAssertTrue(rebuilt.retrySync())
        XCTAssertEqual(recoveredTransport.sentRecords, [latestRecord])
        XCTAssertEqual(rebuilt.status, .waitingForSync)
    }

    func test较新远端记录到达后重试不得回传旧本地记录() {
        let storage = BPMSyncRecordStorageSpy()
        let transport = BPMSyncTransportSpy()
        transport.sendError = SyncTransportStub.unavailable
        let core = makeCore(
            sourceID: "phone",
            storage: storage,
            transport: transport,
            now: Date(timeIntervalSince1970: 57)
        )

        core.localBPMDidChange(BPM(180)!)
        let newerRemote = BPMSyncRecord(
            bpm: BPM(205)!,
            modifiedAt: Date(timeIntervalSince1970: 58),
            sourceID: "watch"
        )
        core.receiveApplicationContext(newerRemote.applicationContext)
        transport.sendError = nil

        XCTAssertFalse(core.retrySync())
        XCTAssertEqual(core.bpm.value, 205)
        XCTAssertEqual(storage.loadRecord(), newerRemote)
        XCTAssertTrue(transport.sentRecords.isEmpty)
        XCTAssertEqual(core.status, .updated)
    }

    func test调用传输成功只进入等待同步而不是声称对端已接收() {
        let transport = BPMSyncTransportSpy()
        let core = makeCore(
            sourceID: "phone",
            storage: BPMSyncRecordStorageSpy(),
            transport: transport
        )

        core.localBPMDidChange(BPM(190)!)

        XCTAssertEqual(transport.sentRecords.count, 1)
        XCTAssertEqual(core.status, .waitingForSync)
    }

    func test远端记录应用后重建核心仍恢复已同步BPM与记录() {
        let record = BPMSyncRecord(
            bpm: BPM(215)!,
            modifiedAt: Date(timeIntervalSince1970: 60),
            sourceID: "phone"
        )
        let storage = BPMSyncRecordStorageSpy()
        let transport = BPMSyncTransportSpy()

        let first = makeCore(sourceID: "watch", storage: storage)
        first.receiveApplicationContext(record.applicationContext)

        let rebuilt = makeCore(sourceID: "watch", storage: storage, transport: transport)

        XCTAssertEqual(rebuilt.bpm.value, 215)
        XCTAssertEqual(storage.loadRecord(), record)
        XCTAssertEqual(rebuilt.status, .updated)
        XCTAssertFalse(rebuilt.retrySync(), "远端来源的最新记录不应作为回声重传")
        XCTAssertTrue(transport.sentRecords.isEmpty)
    }

    func test非法或缺失字段的上下文被拒绝且不破坏合法本地值() {
        let legal = BPMSyncRecord(
            bpm: BPM(190)!,
            modifiedAt: Date(timeIntervalSince1970: 70),
            sourceID: "watch"
        )
        let storage = BPMSyncRecordStorageSpy(record: legal)
        let core = makeCore(sourceID: "phone", storage: storage)

        let invalidContexts: [[String: Any]] = [
            [:],
            ["bpm": 79, "modifiedAt": legal.modifiedAt, "sourceID": "watch"],
            ["bpm": 241, "modifiedAt": legal.modifiedAt, "sourceID": "watch"],
            ["bpm": 200, "sourceID": "watch"],
            ["bpm": 200, "modifiedAt": legal.modifiedAt],
            ["bpm": 200, "modifiedAt": legal.modifiedAt, "sourceID": ""],
            ["bpm": 200, "modifiedAt": "not-a-date", "sourceID": "watch"],
            ["bpm": "200", "modifiedAt": legal.modifiedAt, "sourceID": "watch"],
        ]

        for context in invalidContexts {
            core.receiveApplicationContext(context)
        }

        XCTAssertEqual(core.bpm.value, 190)
        XCTAssertEqual(storage.loadRecord(), legal)
        XCTAssertTrue(storage.savedRecords.isEmpty)
    }

    func test相同或更旧的合法记录不得覆盖本地较新记录() {
        let current = BPMSyncRecord(
            bpm: BPM(210)!,
            modifiedAt: Date(timeIntervalSince1970: 80),
            sourceID: "phone"
        )
        let older = BPMSyncRecord(
            bpm: BPM(150)!,
            modifiedAt: Date(timeIntervalSince1970: 70),
            sourceID: "watch"
        )
        let storage = BPMSyncRecordStorageSpy(record: current)
        let core = makeCore(sourceID: "phone", storage: storage)

        core.receiveApplicationContext(current.applicationContext)
        core.receiveApplicationContext(older.applicationContext)

        XCTAssertEqual(core.bpm.value, 210)
        XCTAssertEqual(storage.loadRecord(), current)
        XCTAssertTrue(storage.savedRecords.isEmpty)
    }

    func test同一时钟下连续本机修改仍保留最后明确修改值() {
        let clock = BPMSyncClockStub(date: Date(timeIntervalSince1970: 90))
        let storage = BPMSyncRecordStorageSpy()
        let transport = BPMSyncTransportSpy()
        let core = makeCore(sourceID: "phone", storage: storage, transport: transport, clock: clock)

        core.localBPMDidChange(BPM(190)!)
        core.localBPMDidChange(BPM(175)!)

        XCTAssertEqual(core.bpm.value, 175)
        XCTAssertEqual(storage.loadRecord()?.bpm, BPM(175)!)
        XCTAssertEqual(transport.sentRecords.last?.bpm, BPM(175)!)
    }

    private func makeCore(
        sourceID: String,
        storage: BPMSyncRecordStorageSpy,
        transport: BPMSyncTransportSpy = BPMSyncTransportSpy(),
        clock: BPMSyncClockStub = BPMSyncClockStub(date: Date(timeIntervalSince1970: 0))
    ) -> BPMSyncCore {
        BPMSyncCore(
            sourceID: sourceID,
            storage: storage,
            transport: transport,
            clock: clock
        )
    }

    private func makeCore(
        sourceID: String,
        storage: BPMSyncRecordStorageSpy,
        transport: BPMSyncTransportSpy,
        now: Date
    ) -> BPMSyncCore {
        makeCore(
            sourceID: sourceID,
            storage: storage,
            transport: transport,
            clock: BPMSyncClockStub(date: now)
        )
    }
}

private final class BPMSyncRecordStorageSpy: BPMSyncRecordStorage {
    private(set) var record: BPMSyncRecord?
    private(set) var savedRecords: [BPMSyncRecord] = []

    init(record: BPMSyncRecord? = nil) {
        self.record = record
    }

    func loadRecord() -> BPMSyncRecord? {
        record
    }

    func saveRecord(_ record: BPMSyncRecord) {
        self.record = record
        savedRecords.append(record)
    }
}

@MainActor
private final class BPMSyncTransportSpy: BPMSyncTransport {
    var sendError: Error?
    private(set) var sentRecords: [BPMSyncRecord] = []

    func send(_ record: BPMSyncRecord) throws {
        if let sendError {
            throw sendError
        }
        sentRecords.append(record)
    }
}

private final class BPMSyncClockStub: BPMSyncClock {
    var date: Date

    init(date: Date) {
        self.date = date
    }

    func now() -> Date {
        date
    }
}

private enum SyncTransportStub: Error {
    case unavailable
}
