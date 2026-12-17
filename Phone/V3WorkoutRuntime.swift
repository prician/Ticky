import Foundation
import Observation
import TickyCore
import TickyLocalization

@MainActor
@Observable
final class V3WorkoutRuntime {
    private let healthAdapter: V3HealthKitWorkoutAdapter
    private let healthCoordinator: V3WorkoutHealthWritebackCoordinator
    private let recordStorage: any WorkoutRecordStorage
    private let weekSummaryStorage: UserDefaultsWorkoutWeekSummaryStorage
    private let deviceID: String
    private let deviceRole: SharedWorkoutDeviceRole
    private let skipsHealthWorkoutForUITesting: Bool
    private var hasRequestedHealthAuthorization = false
    private var activeWorkoutStartedAt: Date?
    private var activeWorkoutSessionID: UUID?
    private var latestWatchMetricsUpdatedAt: Date?
    private var toastToken = UUID()

    private(set) var records: [WorkoutRecord]
    private(set) var weeklySummary: WorkoutWeekSummary
    private(set) var metrics = V3WorkoutMetrics()
    private(set) var toastMessage: String?
    var metricsSyncSender: ((V3WorkoutMetricSyncPayload) -> Void)?

    var metricsPresentation: V3WorkoutMetricsPresentation {
        V3WorkoutMetricsPresentation(metrics: metrics)
    }

    var shouldShowWatchMetricsHint: Bool {
        #if DEBUG
        if TickyScreenshotScene.isEnabled { return false }
        #endif
        return deviceRole == .iPhone && latestWatchMetricsUpdatedAt == nil
    }

    var watchMetricsConnectionLost: Bool {
        guard deviceRole == .iPhone,
              let latestWatchMetricsUpdatedAt else {
            return false
        }
        return Date().timeIntervalSince(latestWatchMetricsUpdatedAt) > 3
    }

    init(
        defaults: UserDefaults,
        deviceID: String,
        deviceRole: SharedWorkoutDeviceRole
    ) {
        let adapter = V3HealthKitWorkoutAdapter()
        self.healthAdapter = adapter
        self.healthCoordinator = V3WorkoutHealthWritebackCoordinator(adapter: adapter)
        self.recordStorage = UserDefaultsWorkoutRecordStorage(defaults: defaults)
        let weekSummaryStorage = UserDefaultsWorkoutWeekSummaryStorage(defaults: defaults)
        self.weekSummaryStorage = weekSummaryStorage
        self.deviceID = deviceID
        self.deviceRole = deviceRole
        var skipsHealthWorkoutForUITesting = false
        #if DEBUG
        skipsHealthWorkoutForUITesting = ProcessInfo.processInfo.arguments.contains(
            "--ui-testing-reset"
        )
        #endif
        self.skipsHealthWorkoutForUITesting = skipsHealthWorkoutForUITesting

        var storedRecords = recordStorage.loadWorkoutRecords()
        if storedRecords.isEmpty {
            let migrated = V2WorkoutMigration.records(in: defaults)
            storedRecords = WorkoutRecordRetention.keepingLatest(migrated)
        }

        #if DEBUG
        if TickyScreenshotScene.isEnabled {
            storedRecords = Self.screenshotRecords()
        } else if let count = Self.uiTestingRecordCount(),
           let fixture = Self.fixtureRecords(count: count) {
            storedRecords = fixture
        }
        #endif

        let now = Date()
        var storedWeekSummary = weekSummaryStorage.loadWeekSummary()
        #if DEBUG
        if TickyScreenshotScene.isEnabled || Self.uiTestingRecordCount() != nil {
            storedWeekSummary = nil
        }
        #endif
        var resolvedWeekSummary = storedWeekSummary?.normalized(for: now)
            ?? WorkoutWeekSummary(now: now)
        if storedWeekSummary == nil {
            storedRecords.forEach { resolvedWeekSummary.add($0) }
        }
        let retainedRecords = WorkoutRecordRetention.keepingLatest(
            storedRecords,
            currentWeekWorkoutCount: resolvedWeekSummary.workoutCount
        )
        records = retainedRecords
        weeklySummary = resolvedWeekSummary
        recordStorage.saveWorkoutRecords(retainedRecords)
        weekSummaryStorage.saveWeekSummary(resolvedWeekSummary)
    }

    func refreshWeekState(now: Date = Date()) {
        let normalized = weeklySummary.normalized(for: now)
        if normalized != weeklySummary {
            weeklySummary = normalized
            weekSummaryStorage.saveWeekSummary(weeklySummary)
        }

        let retained = WorkoutRecordRetention.keepingLatest(
            records,
            currentWeekWorkoutCount: weeklySummary.workoutCount
        )
        if retained != records {
            records = retained
            recordStorage.saveWorkoutRecords(retained)
        }
    }

    func prepareForWorkout() async {
        await ensureHealthAuthorization()
    }

#if os(iOS)
    func launchWatchApp() async {
        guard deviceRole == .iPhone,
              !skipsHealthWorkoutForUITesting else { return }
        guard await healthAdapter.launchWatchApp() else {
            showToast(
                String(
                    localized: "health.watch_launch_failure",
                    bundle: TickyLocalization.bundle
                )
            )
            return
        }
    }
#endif

    func startHealthWorkout(at startDate: Date, sessionID: UUID? = nil) async {
        activeWorkoutStartedAt = startDate
        activeWorkoutSessionID = sessionID
        metrics = V3WorkoutMetrics()
        latestWatchMetricsUpdatedAt = nil
        #if DEBUG
        if TickyScreenshotScene.isEnabled {
            metrics = Self.screenshotMetrics
            return
        }
        #endif
        guard !skipsHealthWorkoutForUITesting else { return }
        await ensureHealthAuthorization()
        _ = await healthAdapter.startWorkout(at: startDate)
    }

    func discardActiveWorkout() {
        healthAdapter.discardWorkout()
        activeWorkoutStartedAt = nil
        activeWorkoutSessionID = nil
        metrics = V3WorkoutMetrics()
        latestWatchMetricsUpdatedAt = nil
    }

    func refreshMetrics() async {
        guard activeWorkoutStartedAt != nil, deviceRole == .watch else { return }
        #if DEBUG
        if TickyScreenshotScene.isEnabled {
            metrics = Self.screenshotMetrics
            return
        }
        #endif
        metrics = await healthAdapter.currentMetrics()
        guard let activeWorkoutSessionID else { return }
        metricsSyncSender?(
            V3WorkoutMetricSyncPayload(
                sessionID: activeWorkoutSessionID,
                metrics: metrics
            )
        )
    }

    func receiveWatchMetrics(_ payload: V3WorkoutMetricSyncPayload) {
        guard deviceRole == .iPhone else { return }
        if let latestWatchMetricsUpdatedAt,
           payload.updatedAt <= latestWatchMetricsUpdatedAt {
            return
        }
        if let activeWorkoutSessionID,
           activeWorkoutSessionID != payload.sessionID {
            return
        }
        if activeWorkoutSessionID == nil {
            activeWorkoutSessionID = payload.sessionID
        }
        metrics = payload.metrics
        latestWatchMetricsUpdatedAt = payload.updatedAt
    }

    func handleWorkoutRecordCreated(
        _ record: WorkoutRecord,
        sharedState: SharedWorkoutExecutionState? = nil
    ) {
        persist(
            record,
            startedAt: activeWorkoutStartedAt
                ?? sharedState?.startsAt
                ?? sharedState?.countdownDeadline
                ?? record.date.addingTimeInterval(-record.durationSeconds),
            writerMark: sharedState?.session.healthKitWriterMark
                ?? .initiatingDevice(sourceID: deviceID),
            includesLiveMetrics: sharedState.map { $0.session.recordID == record.id } ?? true
        )
    }

    func handleRemoteRecord(
        _ record: WorkoutRecord,
        state: SharedWorkoutExecutionState
    ) {
        persist(
            record,
            startedAt: state.startsAt
                ?? state.countdownDeadline,
            writerMark: state.session.healthKitWriterMark,
            includesLiveMetrics: activeWorkoutSessionID == state.session.id
        )
    }

    private func persist(
        _ incomingRecord: WorkoutRecord,
        startedAt: Date,
        writerMark: V3HealthKitWriterMark,
        includesLiveMetrics: Bool
    ) {
        let record = includesLiveMetrics
            ? incomingRecord.withMetrics(
                WorkoutRecordMetrics(
                    distanceKilometers: metrics.distanceMeters.map { $0 / 1_000 },
                    activeEnergyKilocalories: metrics.activeEnergyKilocalories,
                    averagePaceSecondsPerKilometer: metrics.averagePaceSecondsPerKilometer
                )
            )
            : incomingRecord
        guard !records.contains(where: { $0.id == record.id }) else { return }

        refreshWeekState()
        var updatedWeekSummary = weeklySummary
        updatedWeekSummary.add(record)
        weeklySummary = updatedWeekSummary
        weekSummaryStorage.saveWeekSummary(updatedWeekSummary)
        records = WorkoutRecordRetention.keepingLatest(
            records + [record],
            currentWeekWorkoutCount: weeklySummary.workoutCount
        )
        recordStorage.saveWorkoutRecords(records)

        guard writerMark.shouldWrite(from: deviceID) else {
            healthAdapter.discardWorkout()
            activeWorkoutStartedAt = nil
            activeWorkoutSessionID = nil
            metrics = V3WorkoutMetrics()
            latestWatchMetricsUpdatedAt = nil
            return
        }

        let writeback = V3WorkoutHealthWriteback(
            id: record.id,
            startedAt: startedAt,
            endedAt: record.date,
            durationSeconds: record.durationSeconds,
            metrics: metrics,
            writerMark: writerMark
        )
        activeWorkoutStartedAt = nil
        activeWorkoutSessionID = nil

        Task { @MainActor in
            let outcome = await healthCoordinator.writeWorkout(writeback)
            metrics = V3WorkoutMetrics()
            latestWatchMetricsUpdatedAt = nil
            if outcome.result == .failed {
                showToast(
                    String(
                        localized: "health.write_failure",
                        bundle: TickyLocalization.bundle
                    )
                )
            }
        }
    }

    private func ensureHealthAuthorization() async {
        guard !skipsHealthWorkoutForUITesting,
              !hasRequestedHealthAuthorization else { return }
        hasRequestedHealthAuthorization = true
        _ = await healthCoordinator.requestAuthorization()
    }

    private func showToast(_ message: String) {
        toastMessage = message
        let token = UUID()
        toastToken = token
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            guard toastToken == token else { return }
            toastMessage = nil
        }
    }

    #if DEBUG
    private static func uiTestingRecordCount() -> Int? {
        let prefix = "--ui-testing-records-count="
        return ProcessInfo.processInfo.arguments
            .first(where: { $0.hasPrefix(prefix) })
            .flatMap { Int($0.dropFirst(prefix.count)) }
    }

    private static let screenshotMetrics = V3WorkoutMetrics(
        distanceMeters: 2_840,
        activeEnergyKilocalories: 236,
        averagePaceSecondsPerKilometer: 375,
        currentHeartRateBPM: 132
    )

    private static func screenshotRecords() -> [WorkoutRecord] {
        let now = Date()
        let calendar = Calendar.current
        func date(daysAgo: Int, hour: Int, minute: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        func stages(_ pairs: [(Int, Int)]) -> [WorkoutStage] {
            pairs.compactMap { WorkoutStage(minutes: $0.0, bpm: BPM($0.1)!) }
        }
        func metrics(_ distance: Double, _ energy: Double, _ pace: TimeInterval) -> WorkoutRecordMetrics {
            WorkoutRecordMetrics(
                distanceKilometers: distance,
                activeEnergyKilocalories: energy,
                averagePaceSecondsPerKilometer: pace
            )
        }
        // 单段与多段（阶段训练）交替出现，让截图里同时看到两种记录卡片。
        let records: [WorkoutRecord?] = [
            WorkoutRecord(
                date: date(daysAgo: 0, hour: 7, minute: 12),
                durationSeconds: 32 * 60,
                kind: .fixedCadence,
                bpm: BPM(178)!,
                singleStageTimer: .off,
                metrics: metrics(3.12, 246, 369)
            ),
            WorkoutRecord(
                date: date(daysAgo: 1, hour: 18, minute: 40),
                durationSeconds: 28 * 60,
                kind: .stageTraining,
                bpm: BPM(160)!,
                stages: stages([(5, 160), (18, 180), (5, 165)]),
                metrics: metrics(2.76, 214, 372)
            ),
            WorkoutRecord(
                date: date(daysAgo: 2, hour: 7, minute: 5),
                durationSeconds: 36 * 60,
                kind: .fixedCadence,
                bpm: BPM(175)!,
                singleStageTimer: .off,
                metrics: metrics(3.48, 272, 378)
            ),
            WorkoutRecord(
                date: date(daysAgo: 3, hour: 19, minute: 15),
                durationSeconds: 22 * 60,
                kind: .stageTraining,
                bpm: BPM(160)!,
                stages: stages([(3, 160), (10, 180), (6, 176), (3, 165)]),
                metrics: metrics(2.18, 168, 365)
            ),
            WorkoutRecord(
                date: date(daysAgo: 4, hour: 9, minute: 30),
                durationSeconds: 40 * 60,
                kind: .fixedCadence,
                bpm: BPM(172)!,
                singleStageTimer: .off,
                metrics: metrics(3.75, 301, 384)
            ),
            WorkoutRecord(
                date: date(daysAgo: 6, hour: 8, minute: 20),
                durationSeconds: 26 * 60,
                kind: .stageTraining,
                bpm: BPM(155)!,
                stages: stages([(3, 155), (5, 170), (10, 182), (5, 172), (3, 160)]),
                metrics: metrics(2.55, 199, 370)
            ),
        ]
        return WorkoutRecordRetention.keepingLatest(records.compactMap { $0 })
    }

    private static func fixtureRecords(count: Int) -> [WorkoutRecord]? {
        guard count > 0 else { return [] }
        let now = Date()
        let records = (0..<min(count, WorkoutRecord.maximumRecentCount)).compactMap { index in
            WorkoutRecord(
                date: now.addingTimeInterval(TimeInterval(-index * 3_600)),
                durationSeconds: 3_600,
                kind: .fixedCadence,
                bpm: BPM(180)!,
                singleStageTimer: .minutes(60),
                metrics: WorkoutRecordMetrics(
                    distanceKilometers: 5,
                    activeEnergyKilocalories: 320,
                    averagePaceSecondsPerKilometer: 300
                )
            )
        }
        return WorkoutRecordRetention.keepingLatest(records)
    }
    #endif
}

#if DEBUG
enum TickyScreenshotScene {
    static var name: String? {
        let prefix = "--ui-testing-screenshot-scene="
        return ProcessInfo.processInfo.arguments
            .first(where: { $0.hasPrefix(prefix) })
            .map { String($0.dropFirst(prefix.count)) }
    }

    static var isEnabled: Bool { name != nil }

    static var fixedElapsed: TimeInterval? {
        name == "active" || name == "paused" ? 1_122 : nil
    }
}

@MainActor
final class ScreenshotNoopAudioPlaybackService: AudioPlaybackService {
    var onAudioRouteFailure: (() -> Void)?
    var lastFailureDiagnostic: String? { nil }

    func start(bpm: BPM) throws {}
    func changeBPM(to bpm: BPM) throws {}
    func changeBPM(to bpm: BPM, restartsAccentCycle: Bool) throws {}
    func pause() throws {}
    func resume() throws {}
    func stop() throws {}
}
#endif
