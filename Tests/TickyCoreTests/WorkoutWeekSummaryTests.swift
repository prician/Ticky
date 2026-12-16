import Foundation
import XCTest
import TickyCore

final class WorkoutWeekSummaryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func test本周汇总按周一到周日累计同日训练() throws {
        let now = date(2026, 12, 16, 10)
        let monday = date(2026, 12, 14, 9)
        let wednesdayMorning = date(2026, 12, 16, 8)
        let wednesdayEvening = date(2026, 12, 16, 20)
        let nextWeek = date(2026, 12, 21, 9)
        var summary = WorkoutWeekSummary(now: now, calendar: calendar)

        summary.add(try makeRecord(date: monday, duration: 600), calendar: calendar)
        summary.add(try makeRecord(date: wednesdayMorning, duration: 900), calendar: calendar)
        summary.add(try makeRecord(date: wednesdayEvening, duration: 300), calendar: calendar)
        summary.add(try makeRecord(date: nextWeek, duration: 1_200), calendar: calendar)

        XCTAssertEqual(summary.days.map(\.workoutCount), [1, 0, 2, 0, 0, 0, 0])
        XCTAssertEqual(summary.days[2].durationSeconds, 1_200)
        XCTAssertEqual(summary.workoutCount, 3)
        XCTAssertEqual(summary.durationSeconds, 1_800)
        XCTAssertEqual(summary.workoutCount(on: wednesdayMorning, calendar: calendar), 2)
    }

    func test跨周后清空上一周数据() throws {
        let calendar = calendar
        let sunday = date(2026, 12, 20, 23)
        var summary = WorkoutWeekSummary(now: sunday, calendar: calendar)
        summary.add(try makeRecord(date: sunday, duration: 600), calendar: calendar)

        let nextWeekSummary = summary.normalized(
            for: date(2026, 12, 21, 0),
            calendar: calendar
        )

        XCTAssertEqual(nextWeekSummary.weekStart, date(2026, 12, 21, 0))
        XCTAssertEqual(nextWeekSummary.workoutCount, 0)
        XCTAssertEqual(nextWeekSummary.durationSeconds, 0)
    }

    func test明细保留量取十五条与本周次数较大值() throws {
        let now = date(2026, 12, 16, 12)
        let oldRecords = try (0..<10).map { index in
            try makeRecord(
                date: now.addingTimeInterval(TimeInterval(-(index + 20) * 3_600)),
                duration: 600
            )
        }
        let tenCurrentRecords = try (0..<10).map { index in
            try makeRecord(
                date: now.addingTimeInterval(TimeInterval(-index * 60)),
                duration: 600
            )
        }
        let fifteenRetained = WorkoutRecordRetention.keepingLatest(
            oldRecords + tenCurrentRecords,
            currentWeekWorkoutCount: 10
        )
        XCTAssertEqual(fifteenRetained.count, 15)

        let twentyCurrentRecords = try (0..<20).map { index in
            try makeRecord(
                date: now.addingTimeInterval(TimeInterval(-index * 60)),
                duration: 600
            )
        }
        let twentyRetained = WorkoutRecordRetention.keepingLatest(
            oldRecords + twentyCurrentRecords,
            currentWeekWorkoutCount: 20
        )
        XCTAssertEqual(twentyRetained.count, 20)
        XCTAssertEqual(Set(twentyRetained.map(\.id)), Set(twentyCurrentRecords.map(\.id)))
    }

    func test动态明细与周汇总可持久化读取() throws {
        let suiteName = "WorkoutWeekSummaryTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let now = date(2026, 12, 16, 12)
        let records = try (0..<20).map { index in
            try makeRecord(
                date: now.addingTimeInterval(TimeInterval(-index * 60)),
                duration: 600
            )
        }
        let summary = WorkoutWeekSummary(now: now, calendar: calendar)
        let recordStorage = UserDefaultsWorkoutRecordStorage(defaults: defaults)
        let summaryStorage = UserDefaultsWorkoutWeekSummaryStorage(defaults: defaults)

        recordStorage.saveWorkoutRecords(records)
        summaryStorage.saveWeekSummary(summary)

        XCTAssertEqual(recordStorage.loadWorkoutRecords().count, 20)
        XCTAssertEqual(summaryStorage.loadWeekSummary(), summary)
    }

    private func makeRecord(date: Date, duration: TimeInterval) throws -> WorkoutRecord {
        try XCTUnwrap(
            WorkoutRecord(
                date: date,
                durationSeconds: duration,
                kind: .fixedCadence,
                bpm: BPM(180)!,
                singleStageTimer: .minutes(10)
            )
        )
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int) -> Date {
        calendar.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour)
        )!
    }
}
