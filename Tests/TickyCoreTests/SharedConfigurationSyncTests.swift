import Foundation
import XCTest
import TickyCore

@MainActor
final class SharedConfigurationSyncTests: XCTestCase {
    func test内存传输按节奏实体合并独立修改而非整包替换() throws {
        let phoneStorage = SharedConfigurationStorageSpy()
        let watchStorage = SharedConfigurationStorageSpy()
        let phoneTransport = InMemorySharedConfigurationTransport()
        let watchTransport = InMemorySharedConfigurationTransport()
        phoneTransport.peer = watchTransport
        watchTransport.peer = phoneTransport
        let phone = makeCore(
            sourceID: "phone",
            storage: phoneStorage,
            transport: phoneTransport,
            now: Date(timeIntervalSince1970: 10)
        )
        let watch = makeCore(
            sourceID: "watch",
            storage: watchStorage,
            transport: watchTransport,
            now: Date(timeIntervalSince1970: 11)
        )

        let phoneRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(160)!,
            name: "手机节奏",
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            updatedAt: Date(timeIntervalSince1970: 10)
        ))
        let watchRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(200)!,
            name: "手表节奏",
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
            updatedAt: Date(timeIntervalSince1970: 11)
        ))

        phone.localChange(.saveRhythm(phoneRhythm))
        watch.localChange(.saveRhythm(watchRhythm))

        XCTAssertTrue(phone.configuration.visibleRhythms.contains { $0.id == phoneRhythm.id })
        XCTAssertTrue(phone.configuration.visibleRhythms.contains { $0.id == watchRhythm.id })
        XCTAssertTrue(watch.configuration.visibleRhythms.contains { $0.id == phoneRhythm.id })
        XCTAssertTrue(watch.configuration.visibleRhythms.contains { $0.id == watchRhythm.id })
        XCTAssertEqual(
            phone.configuration.visibleRhythms.map(\.id),
            watch.configuration.visibleRhythms.map(\.id)
        )
    }

    func test同一节奏并发编辑按更新时间最后写入者胜出() throws {
        let rhythmID = UUID(uuidString: "00000000-0000-0000-0000-000000000007")!
        let baseRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(175)!,
            name: "共享节奏",
            id: rhythmID,
            updatedAt: Date(timeIntervalSince1970: 10)
        ))
        let base = SharedConfiguration(
            rhythms: [SharedRhythmDefinition(rhythm: baseRhythm, sourceID: "phone")],
            currentSelection: nil
        )
        let phoneStorage = SharedConfigurationStorageSpy(configuration: base)
        let watchStorage = SharedConfigurationStorageSpy(configuration: base)
        let phoneTransport = InMemorySharedConfigurationTransport()
        let watchTransport = InMemorySharedConfigurationTransport()
        phoneTransport.peer = watchTransport
        watchTransport.peer = phoneTransport
        phoneTransport.isAvailable = false
        watchTransport.isAvailable = false
        let phone = makeCore(
            sourceID: "phone",
            storage: phoneStorage,
            transport: phoneTransport,
            now: Date(timeIntervalSince1970: 20)
        )
        let watch = makeCore(
            sourceID: "watch",
            storage: watchStorage,
            transport: watchTransport,
            now: Date(timeIntervalSince1970: 30)
        )

        phone.localChange(.saveRhythm(try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(190)!,
            name: "手机较旧",
            id: rhythmID,
            updatedAt: Date(timeIntervalSince1970: 20)
        ))))
        watch.localChange(.saveRhythm(try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(210)!,
            name: "手表较新",
            id: rhythmID,
            updatedAt: Date(timeIntervalSince1970: 30)
        ))))
        phoneTransport.isAvailable = true
        watchTransport.isAvailable = true

        XCTAssertTrue(phone.retrySync())

        let phoneRhythm = try XCTUnwrap(
            phone.configuration.rhythmRecord(id: rhythmID)?.rhythm
        )
        let watchRhythm = try XCTUnwrap(
            watch.configuration.rhythmRecord(id: rhythmID)?.rhythm
        )
        XCTAssertEqual(phoneRhythm.singleStageBPM, BPM(210)!)
        XCTAssertEqual(phoneRhythm.name, "手表较新")
        XCTAssertEqual(phoneRhythm, watchRhythm)
    }

    func test删除墓碑同步后旧版本不能复活且双方收敛() throws {
        let rhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(175)!,
            name: "待删除",
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
            updatedAt: Date(timeIntervalSince1970: 10)
        ))
        let tombstone = try XCTUnwrap(Rhythm(
            id: rhythm.id,
            name: rhythm.name,
            stages: rhythm.stages,
            updatedAt: Date(timeIntervalSince1970: 20),
            deletedAt: Date(timeIntervalSince1970: 20)
        ))

        let phoneStorage = SharedConfigurationStorageSpy(configuration: SharedConfiguration(
            rhythms: [SharedRhythmDefinition(rhythm: rhythm, sourceID: "phone")],
            currentSelection: nil
        ))
        let watchStorage = SharedConfigurationStorageSpy(configuration: SharedConfiguration(
            rhythms: [SharedRhythmDefinition(rhythm: rhythm, sourceID: "watch")],
            currentSelection: nil
        ))
        let phoneTransport = InMemorySharedConfigurationTransport()
        let watchTransport = InMemorySharedConfigurationTransport()
        phoneTransport.peer = watchTransport
        watchTransport.peer = phoneTransport
        let phone = makeCore(
            sourceID: "phone",
            storage: phoneStorage,
            transport: phoneTransport,
            now: Date(timeIntervalSince1970: 20)
        )
        let watch = makeCore(
            sourceID: "watch",
            storage: watchStorage,
            transport: watchTransport,
            now: Date(timeIntervalSince1970: 20)
        )

        phone.localChange(.deleteRhythm(tombstone, fallback: nil))

        XCTAssertFalse(phone.configuration.visibleRhythms.contains { $0.id == rhythm.id })
        XCTAssertFalse(watch.configuration.visibleRhythms.contains { $0.id == rhythm.id })

        let stale = SharedConfiguration(
            rhythms: [
                SharedRhythmDefinition(
                    rhythm: try XCTUnwrap(Rhythm(
                        id: rhythm.id,
                        name: rhythm.name,
                        stages: rhythm.stages,
                        updatedAt: Date(timeIntervalSince1970: 15)
                    )),
                    sourceID: "watch"
                )
            ],
            currentSelection: nil
        )
        watch.receiveApplicationContext(SharedConfigurationPayload(configuration: stale).applicationContext)

        XCTAssertFalse(phone.configuration.visibleRhythms.contains { $0.id == rhythm.id })
        XCTAssertFalse(watch.configuration.visibleRhythms.contains { $0.id == rhythm.id })
        XCTAssertEqual(
            phone.configuration.rhythmRecord(id: rhythm.id)?.rhythm.deletedAt != nil,
            true
        )
        XCTAssertEqual(
            watch.configuration.rhythmRecord(id: rhythm.id)?.rhythm.deletedAt != nil,
            true
        )
    }

    func test离线本机修改持久化并在传输恢复后收敛() throws {
        let storage = SharedConfigurationStorageSpy()
        let offlineTransport = InMemorySharedConfigurationTransport()
        offlineTransport.isAvailable = false
        let offlineClock = MutableSharedConfigurationClock(date: Date(timeIntervalSince1970: 30))
        var phone = makeCore(
            sourceID: "phone",
            storage: storage,
            transport: offlineTransport,
            clock: offlineClock
        )
        let rhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(190)!,
            name: "离线节奏",
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!,
            updatedAt: Date(timeIntervalSince1970: 30)
        ))

        phone.localChange(.saveCurrentRhythm(rhythm))

        XCTAssertEqual(phone.status, .unavailable)
        XCTAssertTrue(
            storage.loadSharedConfiguration()?.visibleRhythms.contains { $0.id == rhythm.id }
                == true
        )
        let savedSelection = try XCTUnwrap(
            storage.loadSharedConfiguration()?.currentSelection?.rhythm
        )
        XCTAssertEqual(savedSelection.id, rhythm.id)
        XCTAssertEqual(savedSelection.stages, rhythm.stages)

        let watchStorage = SharedConfigurationStorageSpy()
        let watchTransport = InMemorySharedConfigurationTransport()
        let watch = makeCore(
            sourceID: "watch",
            storage: watchStorage,
            transport: watchTransport,
            now: Date(timeIntervalSince1970: 31)
        )
        let recoveredTransport = InMemorySharedConfigurationTransport()
        recoveredTransport.peer = watchTransport
        phone = makeCore(
            sourceID: "phone",
            storage: storage,
            transport: recoveredTransport,
            clock: offlineClock
        )

        XCTAssertTrue(phone.retrySync())
        XCTAssertTrue(watch.configuration.visibleRhythms.contains { $0.id == rhythm.id })
        let syncedSelection = try XCTUnwrap(watch.configuration.currentSelection?.rhythm)
        XCTAssertEqual(syncedSelection.id, rhythm.id)
        XCTAssertEqual(syncedSelection.stages, rhythm.stages)
    }

    func test离线两端并发修改在重连时双向收敛() throws {
        let phoneTransport = InMemorySharedConfigurationTransport()
        let watchTransport = InMemorySharedConfigurationTransport()
        phoneTransport.peer = watchTransport
        watchTransport.peer = phoneTransport
        phoneTransport.isAvailable = false
        watchTransport.isAvailable = false
        let phone = makeCore(
            sourceID: "phone",
            storage: SharedConfigurationStorageSpy(),
            transport: phoneTransport,
            now: Date(timeIntervalSince1970: 40)
        )
        let watch = makeCore(
            sourceID: "watch",
            storage: SharedConfigurationStorageSpy(),
            transport: watchTransport,
            now: Date(timeIntervalSince1970: 41)
        )
        let phoneRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(185)!,
            name: "手机离线节奏",
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000005")!,
            updatedAt: Date(timeIntervalSince1970: 40)
        ))
        let watchRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(195)!,
            name: "手表离线节奏",
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000006")!,
            updatedAt: Date(timeIntervalSince1970: 41)
        ))

        phone.localChange(.saveRhythm(phoneRhythm))
        watch.localChange(.saveRhythm(watchRhythm))
        phoneTransport.isAvailable = true
        watchTransport.isAvailable = true

        XCTAssertTrue(phone.retrySync())
        XCTAssertTrue(phone.configuration.visibleRhythms.contains { $0.id == phoneRhythm.id })
        XCTAssertTrue(phone.configuration.visibleRhythms.contains { $0.id == watchRhythm.id })
        XCTAssertTrue(watch.configuration.visibleRhythms.contains { $0.id == phoneRhythm.id })
        XCTAssertTrue(watch.configuration.visibleRhythms.contains { $0.id == watchRhythm.id })
    }

    func test播放与暂停中收到配置不改变活动会话且结束后应用最新配置() throws {
        let clock = MutableSharedConfigurationClock(date: Date(timeIntervalSince1970: 100))
        let audio = SharedConfigurationAudioPlaybackSpy()
        let sessionStorage = SharedConfigurationSessionStorage()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: sessionStorage,
            clock: clock
        )
        let syncStorage = SharedConfigurationStorageSpy()
        let transport = InMemorySharedConfigurationTransport()
        let syncCore = makeCore(
            sourceID: "watch",
            storage: syncStorage,
            transport: transport,
            clock: clock,
            applyRemoteConfiguration: { session.applySharedConfiguration($0) }
        )
        _ = syncCore.configuration
        let remoteTransport = InMemorySharedConfigurationTransport()
        remoteTransport.peer = transport
        let remote = makeCore(
            sourceID: "phone",
            storage: SharedConfigurationStorageSpy(),
            transport: remoteTransport,
            clock: clock
        )

        session.start()
        let snapshot = try XCTUnwrap(session.activeSnapshot)
        clock.advance(by: 10)
        let playingDuration = session.executionDurationSeconds

        let playingRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(200)!,
            name: "播放中远端",
            updatedAt: Date(timeIntervalSince1970: 110)
        ))
        remote.localChange(.saveCurrentRhythm(playingRhythm))

        XCTAssertEqual(session.state, .playing)
        XCTAssertEqual(session.activeSnapshot, snapshot)
        XCTAssertEqual(session.bpm, BPM(180)!)
        XCTAssertEqual(session.executionDurationSeconds, playingDuration, accuracy: 0.000_001)
        XCTAssertEqual(session.savedRhythms, [snapshot.rhythm])
        XCTAssertEqual(audio.startedBPMs, [BPM(180)!])

        try session.pause()
        clock.advance(by: 5)
        let pausedDuration = session.executionDurationSeconds
        let pausedRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(210)!,
            name: "暂停中远端",
            updatedAt: Date(timeIntervalSince1970: 115)
        ))
        remote.localChange(.saveCurrentRhythm(pausedRhythm))

        XCTAssertEqual(session.state, .paused)
        XCTAssertEqual(session.activeSnapshot, snapshot)
        XCTAssertEqual(session.bpm, BPM(180)!)
        XCTAssertEqual(session.executionDurationSeconds, pausedDuration, accuracy: 0.000_001)
        XCTAssertEqual(session.savedRhythms, [snapshot.rhythm])

        try session.end()
        XCTAssertEqual(session.state, .idle)
        XCTAssertEqual(session.currentRhythm.id, pausedRhythm.id)
        XCTAssertEqual(session.currentRhythm.stages, pausedRhythm.stages)
        XCTAssertEqual(session.bpm, BPM(210)!)
        XCTAssertEqual(audio.startedBPMs, [BPM(180)!])
    }

    func test待机接收共享当前选择保存完整节奏快照且不自动开始() throws {
        let audio = SharedConfigurationAudioPlaybackSpy()
        let sessionStorage = SharedConfigurationSessionStorage()
        let session = MetronomeSession(
            audioPlaybackService: audio,
            bpmStorage: sessionStorage
        )
        let remoteRhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(205)!,
            name: "共享选择",
            updatedAt: Date(timeIntervalSince1970: 120)
        ))
        let configuration = SharedConfiguration(
            rhythms: [SharedRhythmDefinition(rhythm: remoteRhythm, sourceID: "phone")],
            currentSelection: SharedCurrentSelection(
                rhythm: remoteRhythm,
                modifiedAt: Date(timeIntervalSince1970: 120),
                sourceID: "phone"
            )
        )

        session.applySharedConfiguration(configuration)

        XCTAssertEqual(session.currentRhythm, remoteRhythm)
        XCTAssertEqual(session.currentRhythm.stages, remoteRhythm.stages)
        XCTAssertEqual(session.bpm, BPM(205)!)
        XCTAssertEqual(session.state, .idle)
        XCTAssertTrue(audio.startedBPMs.isEmpty)
    }

    func test运动记录通过共享载荷按稳定ID追加并去重() throws {
        let phoneTransport = InMemorySharedConfigurationTransport()
        let watchTransport = InMemorySharedConfigurationTransport()
        phoneTransport.peer = watchTransport
        watchTransport.peer = phoneTransport
        let phone = makeCore(
            sourceID: "phone",
            storage: SharedConfigurationStorageSpy(),
            transport: phoneTransport,
            now: Date(timeIntervalSince1970: 50)
        )
        let watch = makeCore(
            sourceID: "watch",
            storage: SharedConfigurationStorageSpy(),
            transport: watchTransport,
            now: Date(timeIntervalSince1970: 51)
        )
        let older = makeSharedRecord(date: 1_000, bpm: 160)
        let newer = makeSharedRecord(date: 2_000, bpm: 170)

        phone.localChange(.saveSessionRecord(older))
        phone.localChange(.saveSessionRecord(newer))
        phone.localChange(.saveSessionRecord(older))

        XCTAssertEqual(
            watch.configuration.sessionRecords.map(\.id),
            [newer.id, older.id]
        )
        XCTAssertEqual(
            phone.configuration.sessionRecords.map(\.id),
            [newer.id, older.id]
        )
    }

    func test共享配置载荷包含运动记录但不包含播放状态或实时BPM字段() throws {
        let record = makeSharedRecord(date: 1_000, bpm: 160)
        let configuration = SharedConfiguration(
            rhythms: [SharedRhythmDefinition(
                rhythm: record.snapshot.rhythm,
                sourceID: "watch"
            )],
            currentSelection: SharedCurrentSelection(
                rhythm: record.snapshot.rhythm,
                modifiedAt: record.date,
                sourceID: "watch"
            ),
            sessionRecords: [record]
        )
        let payload = SharedConfigurationPayload(configuration: configuration)

        XCTAssertEqual(
            Set(payload.applicationContext.keys),
            ["schemaVersion", "configuration"]
        )
        let decoded = try XCTUnwrap(
            SharedConfigurationPayload(applicationContext: payload.applicationContext)
        )
        XCTAssertEqual(decoded.configuration.sessionRecords, [record])
        let data = try XCTUnwrap(payload.applicationContext["configuration"] as? Data)
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        XCTAssertEqual(
            Set(object.keys),
            ["schemaVersion", "rhythms", "currentSelection", "sessionRecords"]
        )
        XCTAssertNil(object["playbackState"])
        XCTAssertNil(object["liveBPM"])
        XCTAssertNil(object["pauseCommand"])
        XCTAssertNil(object["endCommand"])
    }

    func test旧版共享载荷缺少运动记录时仍可解码() throws {
        let record = makeSharedRecord(date: 1_000, bpm: 160)
        let configuration = SharedConfiguration(
            rhythms: [SharedRhythmDefinition(
                rhythm: record.snapshot.rhythm,
                sourceID: "watch"
            )],
            currentSelection: SharedCurrentSelection(
                rhythm: record.snapshot.rhythm,
                modifiedAt: record.date,
                sourceID: "watch"
            )
        )
        let encoded = try JSONEncoder().encode(configuration)
        var legacyObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        legacyObject.removeValue(forKey: "sessionRecords")
        let legacyConfigurationData = try JSONSerialization.data(withJSONObject: legacyObject)

        let payload = try XCTUnwrap(SharedConfigurationPayload(applicationContext: [
            "schemaVersion": SharedConfiguration.schemaVersion,
            "configuration": legacyConfigurationData,
        ]))

        XCTAssertTrue(payload.configuration.sessionRecords.isEmpty)
    }

    func test版本化载荷只包含schema和共享配置数据() {
        let core = makeCore(
            sourceID: "phone",
            storage: SharedConfigurationStorageSpy(),
            transport: InMemorySharedConfigurationTransport()
        )
        let payload = SharedConfigurationPayload(configuration: core.configuration)

        XCTAssertEqual(Set(payload.applicationContext.keys), ["schemaVersion", "configuration"])
        XCTAssertEqual(payload.applicationContext["schemaVersion"] as? Int, 1)
    }

    private func makeCore(
        sourceID: String,
        storage: SharedConfigurationStorageSpy,
        transport: InMemorySharedConfigurationTransport,
        now: Date = Date(timeIntervalSince1970: 0)
    ) -> SharedConfigurationSyncCore {
        makeCore(
            sourceID: sourceID,
            storage: storage,
            transport: transport,
            clock: MutableSharedConfigurationClock(date: now)
        )
    }

    private func makeSharedRecord(date: TimeInterval, bpm: Int) -> SessionRecord {
        let rhythm = Rhythm.singleStage(
            bpm: BPM(bpm)!,
            updatedAt: Date(timeIntervalSince1970: date)
        )!
        return SessionRecord(
            snapshot: RhythmSnapshot(
                rhythm: rhythm,
                capturedAt: Date(timeIntervalSince1970: date)
            ),
            date: Date(timeIntervalSince1970: date),
            durationSeconds: 60,
            isCompleted: true
        )
    }

    private func makeCore(
        sourceID: String,
        storage: SharedConfigurationStorageSpy,
        transport: InMemorySharedConfigurationTransport,
        clock: MutableSharedConfigurationClock,
        applyRemoteConfiguration: @escaping @MainActor (SharedConfiguration) -> Void = { _ in }
    ) -> SharedConfigurationSyncCore {
        let core = SharedConfigurationSyncCore(
            sourceID: sourceID,
            storage: storage,
            transport: transport,
            clock: clock,
            applyRemoteConfiguration: applyRemoteConfiguration
        )
        transport.receiver = core
        return core
    }
}

private final class MutableSharedConfigurationClock:
    SharedConfigurationSyncClock,
    MetronomeSessionClock {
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

private final class SharedConfigurationStorageSpy: SharedConfigurationStorage {
    private var configuration: SharedConfiguration?

    init(configuration: SharedConfiguration? = nil) {
        self.configuration = configuration
    }

    func loadSharedConfiguration() -> SharedConfiguration? {
        configuration
    }

    func saveSharedConfiguration(_ configuration: SharedConfiguration) {
        self.configuration = configuration
    }
}

@MainActor
private final class InMemorySharedConfigurationTransport: SharedConfigurationTransport {
    enum TransportError: Error {
        case unavailable
    }

    weak var receiver: SharedConfigurationSyncCore?
    weak var peer: InMemorySharedConfigurationTransport?
    var isAvailable = true
    private(set) var sentPayloads: [SharedConfigurationPayload] = []

    func send(_ payload: SharedConfigurationPayload) throws {
        guard isAvailable else { throw TransportError.unavailable }
        sentPayloads.append(payload)
        peer?.receiver?.receiveApplicationContext(payload.applicationContext)
    }
}

private final class SharedConfigurationSessionStorage: BPMStorage, RhythmStorage {
    private var bpm: Int?
    private var rhythms: [Rhythm] = []
    private var current: Rhythm?

    func loadBPM() -> Int? { bpm }
    func saveBPM(_ bpm: BPM) { self.bpm = bpm.value }
    func loadSavedRhythms() -> [Rhythm] { rhythms }
    func saveSavedRhythms(_ rhythms: [Rhythm]) { self.rhythms = rhythms }
    func loadCurrentRhythm() -> Rhythm? { current }
    func saveCurrentRhythm(_ rhythm: Rhythm) {
        current = rhythm
        if let bpm = rhythm.singleStageBPM {
            self.bpm = bpm.value
        }
    }
}

private final class SharedConfigurationAudioPlaybackSpy: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    private(set) var startedBPMs: [BPM] = []

    func start(bpm: BPM) throws {
        startedBPMs.append(bpm)
    }

    func pause() throws {}
    func resume() throws {}
    func stop() throws {}
}
