import Foundation
import XCTest
import TickyCore

@MainActor
final class RhythmTests: XCTestCase {
    func test解码越界BPM被拒绝() throws {
        for value in [79, 241] {
            let data = try XCTUnwrap("{\"value\":\(value)}".data(using: .utf8))

            XCTAssertThrowsError(try JSONDecoder().decode(BPM.self, from: data))
        }
    }

    func test解码非正时长阶段被拒绝() throws {
        let data = try XCTUnwrap("""
        {
          "id": "00000000-0000-0000-0000-000000000001",
          "name": "热身",
          "durationSeconds": 0,
          "bpm": { "value": 180 },
          "accentPattern": "none"
        }
        """.data(using: .utf8))

        XCTAssertThrowsError(try JSONDecoder().decode(RhythmStage.self, from: data))
    }

    func test解码空阶段节奏被拒绝() throws {
        let data = try XCTUnwrap("""
        {
          "id": "00000000-0000-0000-0000-000000000002",
          "name": "无阶段",
          "stages": [],
          "updatedAt": 0
        }
        """.data(using: .utf8))

        XCTAssertThrowsError(try JSONDecoder().decode(Rhythm.self, from: data))
    }

    func test解码多段节奏含空阶段名被拒绝() throws {
        let data = try XCTUnwrap("""
        {
          "id": "00000000-0000-0000-0000-000000000003",
          "name": "多段",
          "stages": [
            {
              "id": "00000000-0000-0000-0000-000000000004",
              "name": "热身",
              "durationSeconds": 60,
              "bpm": { "value": 160 },
              "accentPattern": "none"
            },
            {
              "id": "00000000-0000-0000-0000-000000000005",
              "name": "   ",
              "durationSeconds": 60,
              "bpm": { "value": 180 },
              "accentPattern": "none"
            }
          ],
          "updatedAt": 0
        }
        """.data(using: .utf8))

        XCTAssertThrowsError(try JSONDecoder().decode(Rhythm.self, from: data))
    }

    func test合法已存BPM迁移为一个默认单段节奏且保留BPM() throws {
        let suiteName = "RhythmTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(190, forKey: "ticky.bpm")

        let storage = UserDefaultsBPMSyncStorage(defaults: defaults)

        let migratedRhythm = try XCTUnwrap(storage.loadCurrentRhythm())
        XCTAssertEqual(migratedRhythm.stages.count, 1)
        XCTAssertEqual(migratedRhythm.stages.first?.bpm, BPM(190)!)
        XCTAssertEqual(migratedRhythm.displayName, "190 spm")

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
            XCTAssertEqual(rhythm.displayName, "180 spm")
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

    func test单段节奏无自定义名称时回退显示spm() throws {
        let rhythm = try XCTUnwrap(Rhythm.singleStage(bpm: BPM(180)!, name: "   "))

        XCTAssertEqual(rhythm.displayName, "180 spm")
    }
    func test新建节奏默认固定重轻且旧none数据仍可解码() throws {
        let single = Rhythm.defaultSingleStage()
        let stage = try XCTUnwrap(
            RhythmStage(name: "跑步", durationSeconds: 60, bpm: BPM(180)!)
        )
        let multi = try XCTUnwrap(Rhythm.multiStage(name: "多段", stages: [stage]))
        let legacyData = try XCTUnwrap("""
        {
          "id": "00000000-0000-0000-0000-000000000006",
          "name": "旧节奏",
          "durationSeconds": 60,
          "bpm": { "value": 180 },
          "accentPattern": "none"
        }
        """.data(using: .utf8))

        XCTAssertEqual(single.stages.first?.accentPattern, .heavyLight)
        XCTAssertEqual(multi.stages.first?.accentPattern, .heavyLight)
        XCTAssertEqual(
            try JSONDecoder().decode(RhythmStage.self, from: legacyData).accentPattern,
            .none
        )
    }
}
