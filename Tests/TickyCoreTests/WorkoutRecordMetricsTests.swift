import XCTest
import TickyCore

final class WorkoutRecordMetricsTests: XCTestCase {
    func test记录补上真实的距离热量和配距且其余字段不变() {
        let record = WorkoutRecord(
            id: UUID(),
            date: Date(timeIntervalSince1970: 1_000),
            durationSeconds: 300,
            kind: .fixedCadence,
            bpm: BPM(180)!,
            singleStageTimer: .minutes(30)
        )!
        let metrics = WorkoutRecordMetrics(
            distanceKilometers: 0.62,
            activeEnergyKilocalories: 48,
            averagePaceSecondsPerKilometer: 480
        )

        let updated = record.withMetrics(metrics)

        XCTAssertEqual(updated.id, record.id)
        XCTAssertEqual(updated.date, record.date)
        XCTAssertEqual(updated.durationSeconds, 300)
        XCTAssertEqual(updated.kind, record.kind)
        XCTAssertEqual(updated.bpm, record.bpm)
        XCTAssertEqual(updated.singleStageTimer, record.singleStageTimer)
        XCTAssertEqual(updated.metrics, metrics)
    }
}
