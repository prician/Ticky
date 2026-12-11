import Foundation
import XCTest
import TickyCore

@MainActor
final class UserDefaultsBPMSyncStorageTests: XCTestCase {
    func test保存共享配置后重新创建存储恢复节奏与当前选择() throws {
        let suiteName = "UserDefaultsBPMSyncStorageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let rhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(195)!,
            name: "保存的节奏",
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000195")!,
            updatedAt: Date(timeIntervalSince1970: 1_234)
        ))
        let configuration = SharedConfiguration(
            rhythms: [SharedRhythmDefinition(rhythm: rhythm, sourceID: "watch")],
            currentSelection: SharedCurrentSelection(
                rhythm: rhythm,
                modifiedAt: Date(timeIntervalSince1970: 1_234),
                sourceID: "watch"
            )
        )

        UserDefaultsBPMSyncStorage(defaults: defaults)
            .saveSharedConfiguration(configuration)

        let rebuiltStorage = UserDefaultsBPMSyncStorage(defaults: defaults)
        let rebuiltConfiguration = try XCTUnwrap(
            rebuiltStorage.loadSharedConfiguration()
        )
        XCTAssertEqual(rebuiltConfiguration, configuration)
        XCTAssertEqual(
            rebuiltConfiguration.currentSelection?.rhythm.singleStageBPM,
            BPM(195)!
        )
    }

    func test重置清空BPM与共享配置() throws {
        let suiteName = "UserDefaultsBPMSyncStorageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storage = UserDefaultsBPMSyncStorage(defaults: defaults)
        let rhythm = try XCTUnwrap(Rhythm.singleStage(
            bpm: BPM(190)!,
            name: "重置前",
            updatedAt: Date(timeIntervalSince1970: 1_000)
        ))
        storage.saveSharedConfiguration(SharedConfiguration(
            rhythms: [SharedRhythmDefinition(rhythm: rhythm, sourceID: "phone")],
            currentSelection: SharedCurrentSelection(
                rhythm: rhythm,
                modifiedAt: rhythm.updatedAt,
                sourceID: "phone"
            )
        ))

        storage.reset()

        XCTAssertNil(storage.loadBPM())
        XCTAssertNil(defaults.data(forKey: "ticky.sharedConfiguration"))
    }

    func test旧版仅BPM记录加载为版本化共享配置() throws {
        let suiteName = "UserDefaultsBPMSyncStorageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(190, forKey: "ticky.bpm")

        let storage = UserDefaultsBPMSyncStorage(defaults: defaults)
        let configuration = try XCTUnwrap(storage.loadSharedConfiguration())

        XCTAssertEqual(configuration.schemaVersion, SharedConfiguration.schemaVersion)
        XCTAssertEqual(configuration.currentSelection?.rhythm.singleStageBPM, BPM(190)!)
        XCTAssertEqual(configuration.visibleRhythms.first?.singleStageBPM, BPM(190)!)
        XCTAssertEqual(storage.loadBPM(), 190)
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
