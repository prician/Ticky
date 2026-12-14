import Foundation
import Observation
import TickyCore

@MainActor
@Observable
final class V3WorkoutRuntime {
    private let healthAdapter: V3HealthKitWorkoutAdapter
    private let healthCoordinator: V3WorkoutHealthWritebackCoordinator
    private let recordStorage: any WorkoutRecordStorage
    private let deviceID: String
    private let skipsHealthWorkoutForUITesting: Bool
    private var hasRequestedHealthAuthorization = false
    private var activeWorkoutStartedAt: Date?
    private var toastToken = UUID()

    private(set) var records: [WorkoutRecord]
    private(set) var metrics = V3WorkoutMetrics()
    private(set) var toastMessage: String?

    var metricsPresentation: V3WorkoutMetricsPresentation {
        V3WorkoutMetricsPresentation(metrics: metrics)
    }

    init(
        defaults: UserDefaults,
        deviceID: String,
        legacyRecords: [SessionRecord]
    ) {
        let adapter = V3HealthKitWorkoutAdapter()
        self.healthAdapter = adapter
        self.healthCoordinator = V3WorkoutHealthWritebackCoordinator(adapter: adapter)
        self.recordStorage = UserDefaultsWorkoutRecordStorage(defaults: defaults)
        self.deviceID = deviceID
        var skipsHealthWorkoutForUITesting = false
        #if DEBUG
        skipsHealthWorkoutForUITesting = ProcessInfo.processInfo.arguments.contains(
            "--ui-testing-reset"
        )
        #endif
        self.skipsHealthWorkoutForUITesting = skipsHealthWorkoutForUITesting

        let storedRecords = recordStorage.loadWorkoutRecords()
        if !storedRecords.isEmpty {
            records = storedRecords
        } else {
            let migrated = legacyRecords.compactMap { V2WorkoutMigration.record(from: $0) }
            records = WorkoutRecordRetention.keepingLatest(migrated)
            recordStorage.saveWorkoutRecords(records)
        }

        #if DEBUG
        if let count = Self.uiTestingRecordCount(),
           let fixture = Self.fixtureRecords(count: count) {
            records = fixture
            recordStorage.saveWorkoutRecords(records)
        }
        #endif
    }

    func prepareForWorkout() async {
        await ensureHealthAuthorization()
    }

    func startHealthWorkout(at startDate: Date) async {
        activeWorkoutStartedAt = startDate
        guard !skipsHealthWorkoutForUITesting else { return }
        await ensureHealthAuthorization()
        _ = await healthAdapter.startWorkout(at: startDate)
    }

    func refreshMetrics() async {
        guard activeWorkoutStartedAt != nil else { return }
        metrics = await healthAdapter.currentMetrics()
    }

    func handleSessionRecordCreated(
        _ legacyRecord: SessionRecord,
        session: MetronomeSession,
        sharedState: SharedWorkoutExecutionState? = nil
    ) {
        guard let snapshot = session.executionSnapshot,
              let record = WorkoutRecord(
                  id: legacyRecord.id,
                  snapshot: snapshot,
                  date: legacyRecord.date,
                  durationSeconds: legacyRecord.durationSeconds,
                  metrics: WorkoutRecordMetrics(
                      distanceKilometers: metrics.distanceMeters.map { $0 / 1_000 },
                      activeEnergyKilocalories: metrics.activeEnergyKilocalories,
                      averagePaceSecondsPerKilometer: metrics.averagePaceSecondsPerKilometer
                  )
              ) else {
            return
        }

        persist(
            record,
            startedAt: activeWorkoutStartedAt
                ?? sharedState?.startsAt
                ?? sharedState?.countdownDeadline
                ?? legacyRecord.date.addingTimeInterval(-legacyRecord.durationSeconds),
            writerMark: sharedState?.session.healthKitWriterMark
                ?? .initiatingDevice(sourceID: deviceID)
        )
    }

    func handleRemoteRecord(
        _ legacyRecord: SessionRecord,
        state: SharedWorkoutExecutionState
    ) {
        guard let record = WorkoutRecord(
            id: legacyRecord.id,
            snapshot: state.executionSnapshot,
            date: legacyRecord.date,
            durationSeconds: legacyRecord.durationSeconds
        ) else {
            return
        }
        persist(
            record,
            startedAt: state.startsAt
                ?? state.countdownDeadline,
            writerMark: state.session.healthKitWriterMark
        )
    }

    private func persist(
        _ record: WorkoutRecord,
        startedAt: Date,
        writerMark: V3HealthKitWriterMark
    ) {
        guard !records.contains(where: { $0.id == record.id }) else { return }

        records = WorkoutRecordRetention.keepingLatest(records + [record])
        recordStorage.saveWorkoutRecords(records)

        guard writerMark.shouldWrite(from: deviceID) else {
            activeWorkoutStartedAt = nil
            metrics = V3WorkoutMetrics()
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

        Task { @MainActor in
            let outcome = await healthCoordinator.writeWorkout(writeback)
            metrics = V3WorkoutMetrics()
            if let message = outcome.message {
                showToast(message)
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
