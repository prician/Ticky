import Foundation
import XCTest
import TickyCore

final class RecentRhythmCandidatesTests: XCTestCase {
    func test选择页候选包含一条最近选择和最多五条最近使用节奏() throws {
        let current = try makeSingleStage(idSuffix: 1, bpm: 170, name: "当前节奏")
        let records = try makeRecords(
            rhythmIDs: [2, 3, 4, 5, 6, 7],
            dates: [100, 200, 300, 400, 500, 600]
        ) + [makeRecord(rhythm: current, date: 700)]

        let candidates = RecentRhythmCandidates(
            currentSelection: current,
            sessionRecords: records
        ).candidates

        XCTAssertEqual(candidates.count, 6)
        XCTAssertEqual(candidates.first?.rhythm.id, current.id)
        XCTAssertEqual(candidates.first?.source, .recentSelection)
        XCTAssertEqual(
            Array(candidates.dropFirst()).map(\.rhythm.id),
            [7, 6, 5, 4, 3].map(makeID)
        )
        XCTAssertEqual(
            Array(candidates.dropFirst()).map(\.source),
            Array(repeating: .recentUse, count: 5)
        )
    }

    func test最近选择没有运动记录时仍出现在选择页候选() throws {
        let current = try makeSingleStage(idSuffix: 20, bpm: 180, name: "尚未执行")

        let candidates = RecentRhythmCandidates(
            currentSelection: current,
            sessionRecords: []
        ).candidates

        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates.first?.rhythm, current)
        XCTAssertEqual(candidates.first?.source, .recentSelection)
        XCTAssertNil(candidates.first?.recordID)
    }

    func test最近使用按真实运动记录时间倒序并按节奏身份去重() throws {
        let current = try makeSingleStage(idSuffix: 30, bpm: 160, name: "当前节奏")
        let slower = try makeSingleStage(idSuffix: 31, bpm: 165, name: "较旧节奏")
        let faster = try makeSingleStage(idSuffix: 32, bpm: 175, name: "最新节奏")
        let oldSlowerRecord = makeRecord(rhythm: slower, date: 100)
        let latestSlowerRecord = makeRecord(rhythm: slower, date: 500)
        let records = [
            makeRecord(rhythm: current, date: 600),
            oldSlowerRecord,
            makeRecord(rhythm: faster, date: 400),
            latestSlowerRecord,
        ]

        let candidates = RecentRhythmCandidates(
            currentSelection: current,
            sessionRecords: records
        ).candidates

        XCTAssertEqual(
            candidates.map(\.rhythm.id),
            [current.id, slower.id, faster.id]
        )
        XCTAssertEqual(candidates.map(\.source), [.recentSelection, .recentUse, .recentUse])
        XCTAssertNil(candidates[0].recordID)
        XCTAssertEqual(candidates[1].recordID, latestSlowerRecord.id)
        XCTAssertEqual(candidates[2].recordID, records[2].id)
    }

    func test已删除节奏的运动记录仍作为最近使用候选() throws {
        let current = try makeSingleStage(idSuffix: 35, bpm: 160, name: "当前节奏")
        let deleted = try makeDeletedSingleStage(idSuffix: 36, bpm: 175, name: "已删除节奏")
        let record = makeRecord(rhythm: deleted, date: 500)

        let candidates = RecentRhythmCandidates(
            currentSelection: current,
            sessionRecords: [record]
        ).candidates

        XCTAssertEqual(candidates.count, 2)
        XCTAssertEqual(candidates[1].rhythm, deleted)
        XCTAssertEqual(candidates[1].source, .recentUse)
        XCTAssertEqual(candidates[1].recordID, record.id)
    }

    func test单段节奏和多段节奏在选择页候选中自然混排() throws {
        let current = try makeMultiStage(idSuffix: 40, name: "当前多段")
        let single = try makeSingleStage(idSuffix: 41, bpm: 175, name: "最近单段")
        let multi = try makeMultiStage(idSuffix: 42, name: "较早多段")
        let records = [
            makeRecord(rhythm: multi, date: 100),
            makeRecord(rhythm: single, date: 200),
        ]

        let candidates = RecentRhythmCandidates(
            currentSelection: current,
            sessionRecords: records
        ).candidates

        XCTAssertEqual(
            candidates.map(\.rhythm.id),
            [current.id, single.id, multi.id]
        )
        XCTAssertEqual(candidates.map(\.rhythm.isSingleStage), [false, true, false])
    }

    private func makeSingleStage(
        idSuffix: Int,
        bpm: Int,
        name: String
    ) throws -> Rhythm {
        try XCTUnwrap(
            Rhythm.singleStage(
                bpm: try XCTUnwrap(BPM(bpm)),
                name: name,
                id: makeID(idSuffix),
                updatedAt: Date(timeIntervalSince1970: TimeInterval(idSuffix))
            )
        )
    }

    private func makeDeletedSingleStage(
        idSuffix: Int,
        bpm: Int,
        name: String
    ) throws -> Rhythm {
        let rhythm = try makeSingleStage(idSuffix: idSuffix, bpm: bpm, name: name)
        return try XCTUnwrap(
            Rhythm(
                id: rhythm.id,
                name: rhythm.name,
                stages: rhythm.stages,
                updatedAt: rhythm.updatedAt,
                deletedAt: Date(timeIntervalSince1970: TimeInterval(idSuffix))
            )
        )
    }

    private func makeMultiStage(idSuffix: Int, name: String) throws -> Rhythm {
        let warmup = try XCTUnwrap(
            RhythmStage(name: "热身", durationSeconds: 10, bpm: try XCTUnwrap(BPM(160)))
        )
        let run = try XCTUnwrap(
            RhythmStage(name: "跑步", durationSeconds: 20, bpm: try XCTUnwrap(BPM(180)))
        )
        return try XCTUnwrap(
            Rhythm.multiStage(
                name: name,
                stages: [warmup, run],
                id: makeID(idSuffix),
                updatedAt: Date(timeIntervalSince1970: TimeInterval(idSuffix))
            )
        )
    }

    private func makeRecords(
        rhythmIDs: [Int],
        dates: [TimeInterval]
    ) throws -> [SessionRecord] {
        try rhythmIDs.enumerated().map { index, idSuffix in
            let rhythm = try makeSingleStage(
                idSuffix: idSuffix,
                bpm: 170,
                name: "节奏 \(idSuffix)"
            )
            return makeRecord(rhythm: rhythm, date: dates[index])
        }
    }

    private func makeRecord(rhythm: Rhythm, date: TimeInterval) -> SessionRecord {
        SessionRecord(
            snapshot: RhythmSnapshot(
                rhythm: rhythm,
                capturedAt: Date(timeIntervalSince1970: date)
            ),
            date: Date(timeIntervalSince1970: date),
            durationSeconds: 60
        )
    }

    private func makeID(_ suffix: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", suffix))!
    }
}
