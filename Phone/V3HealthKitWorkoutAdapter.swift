@preconcurrency import HealthKit
import os
import Foundation
import TickyCore

@MainActor
final class V3HealthKitWorkoutAdapter: NSObject, V3WorkoutHealthAdapting {
    private let healthStore = HKHealthStore()
    private var workoutBuilder: HKWorkoutBuilder?
    private var workoutStartedAt: Date?
#if os(watchOS)
    private var workoutSession: HKWorkoutSession?
#endif
    private var authorization: V3WorkoutHealthAuthorization = .unavailable

    private(set) var latestMetrics = V3WorkoutMetrics()

    func requestAuthorization() async -> V3WorkoutHealthAuthorization {
        guard HKHealthStore.isHealthDataAvailable(),
              let distanceType = Self.distanceType,
              let energyType = Self.activeEnergyType,
              let heartRateType = Self.heartRateType else {
            authorization = .unavailable
            return authorization
        }

        do {
            try await healthStore.requestAuthorization(
                toShare: [HKObjectType.workoutType()],
                read: [
                    distanceType,
                    energyType,
                    heartRateType,
                ]
            )
        } catch {
            authorization = .denied
            return authorization
        }

        // Apple does not expose read-authorization status. A completed request is
        // enough to enable read metrics; writeback failures are handled separately.
        authorization = .authorized
        return authorization
    }

#if os(iOS)
    func launchWatchApp() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }

        let configuration = makeWorkoutConfiguration()

        do {
            try await healthStore.startWatchApp(toHandle: configuration)
            return true
        } catch {
            return false
        }
    }
#endif

    func startWorkout(at startDate: Date) async -> Bool {
        discardWorkout()
        latestMetrics = V3WorkoutMetrics()

        guard authorization == .authorized else { return false }

        let configuration = makeWorkoutConfiguration()

        let builder = HKWorkoutBuilder(
            healthStore: healthStore,
            configuration: configuration,
            device: .local()
        )

#if os(watchOS)
        let session: HKWorkoutSession
        do {
            session = try HKWorkoutSession(
                healthStore: healthStore,
                configuration: configuration
            )
        } catch {
            discardWorkout()
            return false
        }
        session.delegate = self
        workoutSession = session
#endif

        do {
            try await builder.beginCollection(at: startDate)
            workoutBuilder = builder
            workoutStartedAt = startDate
#if os(watchOS)
            session.startActivity(with: startDate)
#endif
            return true
        } catch {
            discardWorkout()
            return false
        }
    }

    func currentMetrics() async -> V3WorkoutMetrics {
        guard authorization == .authorized,
              let startedAt = workoutStartedAt else {
            latestMetrics = V3WorkoutMetrics()
            return latestMetrics
        }

        let now = Date()
        let elapsed = max(0, now.timeIntervalSince(startedAt))

        async let distanceMeters = cumulativeQuantity(
            type: Self.distanceType,
            unit: .meter(),
            start: startedAt,
            end: now
        )
        async let activeEnergy = cumulativeQuantity(
            type: Self.activeEnergyType,
            unit: .kilocalorie(),
            start: startedAt,
            end: now
        )
        async let heartRate = latestHeartRate(before: now)

        let distance = Self.positive(await distanceMeters)
        let energy = Self.positive(await activeEnergy)
        let heartRateValue = Self.positive(await heartRate)
        let pace: Double?
        if let distance, distance > 0 {
            pace = elapsed / distance * 1_000
        } else {
            pace = nil
        }

        latestMetrics = V3WorkoutMetrics(
            distanceMeters: distance,
            activeEnergyKilocalories: energy,
            averagePaceSecondsPerKilometer: pace,
            currentHeartRateBPM: heartRateValue
        )
        return latestMetrics
    }

    func writeWorkout(
        _ workout: V3WorkoutHealthWriteback
    ) async -> V3WorkoutHealthWriteResult {
        guard workout.writerMark.isHealthKitWriter,
              authorization == .authorized else {
            return .failed
        }

        let builder: HKWorkoutBuilder
        if let workoutBuilder {
            builder = workoutBuilder
        } else {
            let configuration = makeWorkoutConfiguration()
            builder = HKWorkoutBuilder(
                healthStore: healthStore,
                configuration: configuration,
                device: .local()
            )
            do {
                try await builder.beginCollection(at: workout.startedAt)
            } catch {
                latestMetrics = V3WorkoutMetrics()
                return .failed
            }
        }

        do {
            // Keep the Health permission surface small: write one workout summary
            // instead of requesting separate write access for every quantity type.
            try await builder.endCollection(at: workout.endedAt)
#if os(watchOS)
            workoutSession?.end()
#endif
            _ = try await builder.finishWorkout()
            latestMetrics = V3WorkoutMetrics()
            clearWorkout()
            return .succeeded
        } catch {
            builder.discardWorkout()
            latestMetrics = V3WorkoutMetrics()
            clearWorkout()
            return .failed
        }
    }

    private func cumulativeQuantity(
        type: HKQuantityType?,
        unit: HKUnit,
        start: Date,
        end: Date
    ) async -> Double? {
        guard let type else { return nil }

        return await withCheckedContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(
                withStart: start,
                end: end,
                options: .strictStartDate
            )
            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, error in
                // TEMPORARY DIAGNOSTIC LOGGING — remove with the TickySync logs.
                Logger(subsystem: "TickySync", category: "health").notice(
                    "HK \(type.identifier) sum=\(statistics?.sumQuantity().map { String($0.doubleValue(for: unit)) } ?? "nil") error=\(error.map { String(describing: $0) } ?? "nil")"
                )
                continuation.resume(
                    returning: statistics?
                        .sumQuantity()?
                        .doubleValue(for: unit)
                )
            }
            healthStore.execute(query)
        }
    }

    private func latestHeartRate(before date: Date) async -> Double? {
        guard let heartRateType = Self.heartRateType else { return nil }
        let unit = Self.heartRateUnit

        return await withCheckedContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(
                withStart: date.addingTimeInterval(-30),
                end: date,
                options: .strictStartDate
            )
            let sort = NSSortDescriptor(
                key: HKSampleSortIdentifierEndDate,
                ascending: false
            )
            let query = HKSampleQuery(
                sampleType: heartRateType,
                predicate: predicate,
                limit: 1,
                sortDescriptors: [sort]
            ) { _, samples, _ in
                let quantitySample = samples?.first as? HKQuantitySample
                continuation.resume(
                    returning: quantitySample?
                        .quantity
                        .doubleValue(for: unit)
                )
            }
            healthStore.execute(query)
        }
    }

    func discardWorkout() {
        workoutBuilder?.discardWorkout()
#if os(watchOS)
        workoutSession?.end()
#endif
        clearWorkout()
        latestMetrics = V3WorkoutMetrics()
    }

    private func clearWorkout() {
        workoutBuilder = nil
        workoutStartedAt = nil
#if os(watchOS)
        workoutSession = nil
#endif
    }

    private func makeWorkoutConfiguration() -> HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .running
        configuration.locationType = .outdoor
        return configuration
    }

    private static var distanceType: HKQuantityType? {
        HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning)
    }

    private static var activeEnergyType: HKQuantityType? {
        HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)
    }

    private static var heartRateType: HKQuantityType? {
        HKQuantityType.quantityType(forIdentifier: .heartRate)
    }

    private static var heartRateUnit: HKUnit {
        HKUnit.count().unitDivided(by: .minute())
    }

    private static func positive(_ value: Double?) -> Double? {
        guard let value, value > 0 else { return nil }
        return value
    }


}

#if os(watchOS)
extension V3HealthKitWorkoutAdapter: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        guard toState == .ended else { return }
        Task { @MainActor [weak self] in
            guard let self, self.workoutSession === workoutSession else { return }
            self.workoutSession = nil
        }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didFailWithError error: Error
    ) {
        Task { @MainActor [weak self] in
            guard let self, self.workoutSession === workoutSession else { return }
            self.workoutSession = nil
        }
    }
}
#endif
