import Foundation
import XCTest
import TickyCore

@MainActor
final class UserDefaultsBPMSyncStorageTests: XCTestCase {
    func test保存记录后重新创建存储仍恢复BPM与修改元数据() throws {
        let suiteName = "UserDefaultsBPMSyncStorageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let record = BPMSyncRecord(
            bpm: BPM(195)!,
            modifiedAt: Date(timeIntervalSince1970: 1_234),
            sourceID: "watch"
        )

        UserDefaultsBPMSyncStorage(defaults: defaults).saveRecord(record)

        let rebuiltStorage = UserDefaultsBPMSyncStorage(defaults: defaults)
        XCTAssertEqual(rebuiltStorage.loadBPM(), 195)
        XCTAssertEqual(rebuiltStorage.loadRecord(), record)
    }

    func test重置清空BPM和同步元数据() throws {
        let suiteName = "UserDefaultsBPMSyncStorageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storage = UserDefaultsBPMSyncStorage(defaults: defaults)
        storage.saveRecord(BPMSyncRecord(
            bpm: BPM(190)!,
            modifiedAt: Date(timeIntervalSince1970: 1_000),
            sourceID: "phone"
        ))

        storage.reset()

        XCTAssertNil(storage.loadBPM())
        XCTAssertNil(storage.loadRecord())
    }

    func test旧版仅BPM记录加载为可同步本地记录() throws {
        let suiteName = "UserDefaultsBPMSyncStorageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(190, forKey: "ticky.bpm")

        let storage = UserDefaultsBPMSyncStorage(defaults: defaults)
        let record = try XCTUnwrap(storage.loadRecord())

        XCTAssertEqual(record.bpm, BPM(190)!)
        XCTAssertEqual(record.modifiedAt, .distantPast)
        XCTAssertFalse(record.sourceID.isEmpty)
        XCTAssertEqual(storage.loadRecord(), record)
    }

    func test稳定来源标识跨存储实例保持不变() throws {
        let suiteName = "UserDefaultsBPMSyncStorageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = UserDefaultsBPMSyncStorage.stableSourceID(defaults: defaults)
        let second = UserDefaultsBPMSyncStorage.stableSourceID(defaults: defaults)

        XCTAssertFalse(first.isEmpty)
        XCTAssertEqual(first, second)
    }
}
