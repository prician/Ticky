import Foundation
import XCTest
import TickyCore

@MainActor
final class RhythmTests: XCTestCase {
    func test合法已存BPM迁移为一个默认单段节奏且保留BPM() throws {
        let suiteName = "RhythmTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(190, forKey: "ticky.bpm")

        let storage = UserDefaultsBPMSyncStorage(defaults: defaults)

        let migratedRhythm = try XCTUnwrap(storage.loadCurrentRhythm())
        XCTAssertEqual(migratedRhythm.stages.count, 1)
        XCTAssertEqual(migratedRhythm.stages.first?.bpm, BPM(190)!)
        XCTAssertEqual(migratedRhythm.displayName, "190 BPM")

        let reloadedRhythm = try XCTUnwrap(storage.loadCurrentRhythm())
        XCTAssertEqual(reloadedRhythm.id, migratedRhythm.id)
        XCTAssertEqual(reloadedRhythm.stages.first?.bpm, BPM(190)!)
    }

    func test非法或缺失已存BPM迁移为默认180单段节奏() throws {
        let scenarios: [Int?] = [nil, 79, 241]

        for storedBPM in scenarios {
            let suiteName = "RhythmTests.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
            defer { defaults.removePersistentDomain(forName: suiteName) }
            if let storedBPM {
                defaults.set(storedBPM, forKey: "ticky.bpm")
            }

            let storage = UserDefaultsBPMSyncStorage(defaults: defaults)
            let rhythm = try XCTUnwrap(storage.loadCurrentRhythm())

            XCTAssertEqual(rhythm.stages.count, 1)
            XCTAssertEqual(rhythm.stages.first?.bpm, BPM.defaultValue)
            XCTAssertEqual(rhythm.displayName, "180 BPM")
        }
    }

    func test保存当前单段节奏后重新创建存储仍恢复同一节奏() throws {
        let suiteName = "RhythmTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storage = UserDefaultsBPMSyncStorage(defaults: defaults)
        let rhythm = try XCTUnwrap(Rhythm.singleStage(bpm: BPM(205)!, name: "轻松跑"))

        storage.saveCurrentRhythm(rhythm)

        let reloadedRhythm = try XCTUnwrap(storage.loadCurrentRhythm())
        XCTAssertEqual(reloadedRhythm, rhythm)
        XCTAssertEqual(storage.loadBPM(), 205)
    }

    func test单段节奏无自定义名称时回退显示BPM() throws {
        let rhythm = try XCTUnwrap(Rhythm.singleStage(bpm: BPM(180)!, name: "   "))

        XCTAssertEqual(rhythm.displayName, "180 BPM")
    }
}
