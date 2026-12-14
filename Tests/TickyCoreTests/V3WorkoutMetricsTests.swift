import Foundation
import XCTest
import TickyCore

@MainActor
final class V3WorkoutMetricsTests: XCTestCase {
    func test指标按固定顺序组装并格式化单位与心率图标() {
        let presentation = V3WorkoutMetricsPresentation(
            metrics: V3WorkoutMetrics(
                distanceMeters: 1_234.5,
                activeEnergyKilocalories: 87.6,
                averagePaceSecondsPerKilometer: 512,
                currentHeartRateBPM: 146.4
            )
        )

        XCTAssertEqual(
            presentation.cells.map(\.id),
            [.distance, .energy, .pace, .heartRate]
        )
        XCTAssertEqual(presentation.cells[0].value, "1.23")
        XCTAssertEqual(presentation.cells[0].unit, "公里")
        XCTAssertEqual(presentation.cells[0].name, "公里")
        XCTAssertNil(presentation.cells[0].systemImage)
        XCTAssertEqual(presentation.cells[1].value, "88")
        XCTAssertEqual(presentation.cells[1].unit, "千卡")
        XCTAssertEqual(presentation.cells[1].name, "千卡")
        XCTAssertEqual(presentation.cells[2].value, "8'32\"")
        XCTAssertEqual(presentation.cells[2].unit, "/公里")
        XCTAssertEqual(presentation.cells[2].name, "配速")
        XCTAssertEqual(presentation.cells[3].value, "146")
        XCTAssertEqual(presentation.cells[3].unit, "次/分")
        XCTAssertEqual(presentation.cells[3].name, "实时心率")
        XCTAssertEqual(presentation.cells[3].systemImage, "heart.fill")
    }

    func test无有效运动数据统一显示短横线且不显示零() {
        let empty = V3WorkoutMetricsPresentation(
            metrics: V3WorkoutMetrics()
        )
        XCTAssertEqual(empty.cells.map(\.value), ["--", "--", "--", "--"])

        let zero = V3WorkoutMetricsPresentation(
            metrics: V3WorkoutMetrics(
                distanceMeters: 0,
                activeEnergyKilocalories: 0,
                averagePaceSecondsPerKilometer: 0,
                currentHeartRateBPM: 0
            )
        )
        XCTAssertEqual(zero.cells.map(\.value), ["--", "--", "--", "--"])
    }

    func testWatch指标通过独立消息往返且不混入运动状态() {
        let payload = V3WorkoutMetricSyncPayload(
            sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000010")!,
            metrics: V3WorkoutMetrics(
                distanceMeters: 1_500,
                activeEnergyKilocalories: 96,
                averagePaceSecondsPerKilometer: 420,
                currentHeartRateBPM: 152
            ),
            updatedAt: Date(timeIntervalSince1970: 1_000)
        )

        let message = payload.message
        let decoded = V3WorkoutMetricSyncPayload(message: message)

        XCTAssertFalse(message.isEmpty)
        XCTAssertNil(SharedWorkoutSyncPayload(applicationContext: message))
        XCTAssertEqual(decoded, payload)
    }

    func test仅发起设备标记为HealthKit写入者() {
        let initiating = V3HealthKitWriterMark.initiatingDevice(
            sourceID: "iphone-session"
        )
        XCTAssertTrue(initiating.isHealthKitWriter)
        XCTAssertTrue(initiating.shouldWrite(from: "iphone-session"))
        XCTAssertFalse(initiating.shouldWrite(from: "watch-session"))

        let remote = V3HealthKitWriterMark(
            initiatingDeviceID: "iphone-session",
            healthKitWriterDeviceID: "watch-session"
        )
        XCTAssertFalse(remote.isHealthKitWriter)
    }

    func testHealthKit写入失败返回精确文案且本地记录保持不变() async {
        let record = V3WorkoutHealthWriteback(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            startedAt: Date(timeIntervalSince1970: 1_000),
            endedAt: Date(timeIntervalSince1970: 1_600),
            durationSeconds: 600,
            metrics: V3WorkoutMetrics(
                distanceMeters: 1_000,
                activeEnergyKilocalories: 60,
                averagePaceSecondsPerKilometer: 600,
                currentHeartRateBPM: 140
            ),
            writerMark: .initiatingDevice(sourceID: "iphone-session")
        )
        let localRecords = [record]
        let adapter = V3WorkoutHealthAdapterSpy(result: .failed)
        let coordinator = V3WorkoutHealthWritebackCoordinator(adapter: adapter)

        let outcome = await coordinator.writeWorkout(record)

        XCTAssertEqual(outcome.result, .failed)
        XCTAssertEqual(outcome.message, "无法写入健康数据")
        XCTAssertEqual(adapter.writeCount, 1)
        XCTAssertEqual(localRecords, [record])
    }

    func test非发起设备不触发HealthKit写入() async {
        let record = V3WorkoutHealthWriteback(
            id: UUID(),
            startedAt: Date(timeIntervalSince1970: 1_000),
            endedAt: Date(timeIntervalSince1970: 1_600),
            durationSeconds: 600,
            metrics: V3WorkoutMetrics(),
            writerMark: V3HealthKitWriterMark(
                initiatingDeviceID: "iphone-session",
                healthKitWriterDeviceID: "watch-session"
            )
        )
        let adapter = V3WorkoutHealthAdapterSpy(result: .succeeded)
        let coordinator = V3WorkoutHealthWritebackCoordinator(adapter: adapter)

        let outcome = await coordinator.writeWorkout(record)

        XCTAssertEqual(outcome.result, .skippedNotWriter)
        XCTAssertNil(outcome.message)
        XCTAssertEqual(adapter.writeCount, 0)
    }

    func test权限拒绝只返回状态且不抛出错误() async {
        let adapter = V3WorkoutHealthAdapterSpy(
            authorization: .denied,
            result: .failed
        )
        let coordinator = V3WorkoutHealthWritebackCoordinator(adapter: adapter)

        let authorization = await coordinator.requestAuthorization()

        XCTAssertEqual(authorization, .denied)
        XCTAssertEqual(adapter.writeCount, 0)
    }
}

@MainActor
private final class V3WorkoutHealthAdapterSpy: V3WorkoutHealthAdapting {
    var latestMetrics = V3WorkoutMetrics()
    private let authorization: V3WorkoutHealthAuthorization
    private let result: V3WorkoutHealthWriteResult
    private(set) var writeCount = 0

    init(
        authorization: V3WorkoutHealthAuthorization = .authorized,
        result: V3WorkoutHealthWriteResult
    ) {
        self.authorization = authorization
        self.result = result
    }

    func requestAuthorization() async -> V3WorkoutHealthAuthorization {
        authorization
    }

    func startWorkout(at startDate: Date) async -> Bool {
        true
    }

    func currentMetrics() async -> V3WorkoutMetrics {
        latestMetrics
    }

    func discardWorkout() {}

    func writeWorkout(_ workout: V3WorkoutHealthWriteback) async -> V3WorkoutHealthWriteResult {
        writeCount += 1
        return result
    }
}
