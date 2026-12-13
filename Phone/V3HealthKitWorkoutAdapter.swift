@preconcurrency import HealthKit
import Foundation
import TickyCore

@MainActor
final class V3HealthKitWorkoutAdapter: V3WorkoutHealthAdapting {
    private let healthStore = HKHealthStore()
    private var workoutBuilder: HKWorkoutBuilder?
    private var workoutStartedAt: Date?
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
                toShare: [
                    HKObjectType.workoutType(),
                    distanceType,
                    energyType,
                ],
                read: [
                    HKObjectType.workoutType(),
                    distanceType,
                    energyType,
                    heartRateType,
                ]
            )
        } catch {
            authorization = .denied
            return authorization
        }

        switch healthStore.authorizationStatus(for: HKObjectType.workoutType()) {
        case .sharingAuthorized:
            authorization = .authorized
        case .sharingDenied, .notDetermined:
            authorization = .denied
        @unknown default:
            authorization = .denied
        }
        return authorization
    }

    func startWorkout(at startDate: Date) async -> Bool {
        discardWorkout()
        latestMetrics = V3WorkoutMetrics()

        guard authorization == .authorized else { return false }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .running
        configuration.locationType = .outdoor

        let builder = HKWorkoutBuilder(
            healthStore: healthStore,
            configuration: configuration,
            device: .local()
        )

        do {
            try await builder.beginCollection(at: startDate)
            workoutBuilder = builder
            workoutStartedAt = startDate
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
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = .running
            configuration.locationType = .outdoor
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

        let samples = Self.quantitySamples(for: workout)
        do {
            if !samples.isEmpty {
                try await builder.addSamples(samples)
            }
            try await builder.endCollection(at: workout.endedAt)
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
            ) { _, statistics, _ in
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

    private func discardWorkout() {
        workoutBuilder?.discardWorkout()
        clearWorkout()
        latestMetrics = V3WorkoutMetrics()
    }

    private func clearWorkout() {
        workoutBuilder = nil
        workoutStartedAt = nil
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

    private static func quantitySamples(
        for workout: V3WorkoutHealthWriteback
    ) -> [HKSample] {
        var samples: [HKSample] = []

        if let distance = workout.metrics.distanceMeters,
           distance > 0,
           let distanceType {
            samples.append(HKQuantitySample(
                type: distanceType,
                quantity: HKQuantity(unit: .meter(), doubleValue: distance),
                start: workout.startedAt,
                end: workout.endedAt
            ))
        }

        if let energy = workout.metrics.activeEnergyKilocalories,
           energy > 0,
           let activeEnergyType {
            samples.append(HKQuantitySample(
                type: activeEnergyType,
                quantity: HKQuantity(unit: .kilocalorie(), doubleValue: energy),
                start: workout.startedAt,
                end: workout.endedAt
            ))
        }

        if let heartRate = workout.metrics.currentHeartRateBPM,
           heartRate > 0,
           let heartRateType {
            samples.append(HKQuantitySample(
                type: heartRateType,
                quantity: HKQuantity(unit: heartRateUnit, doubleValue: heartRate),
                start: workout.endedAt,
                end: workout.endedAt
            ))
        }

        return samples
    }
}
