import Foundation
import HealthKit
import SwiftUI
import TickyCore
import TickyWatchAudio
import WatchKit

private let v2WorkoutMigrationCompletedKey = "ticky.v2WorkoutMigration.completed"

@MainActor
private final class WatchWorkoutLaunchBridge {
    static let shared = WatchWorkoutLaunchBridge()

    private var handler: (() -> Void)?
    private var hasPendingLaunch = false

    func install(_ handler: @escaping () -> Void) {
        self.handler = handler
        if hasPendingLaunch {
            hasPendingLaunch = false
            handler()
        }
    }

    func launch() {
        if let handler {
            handler()
        } else {
            hasPendingLaunch = true
        }
    }
}

@MainActor
final class TickyWatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        WatchWorkoutLaunchBridge.shared.launch()
    }
}

@main
struct TickyApp: App {
    @WKApplicationDelegateAdaptor(TickyWatchAppDelegate.self)
    private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: MetronomeSession
    @State private var workoutRuntime: V3WorkoutRuntime
    @State private var workoutCoordinator: SharedWorkoutSessionCoordinator
    private let workoutSyncTransport: WatchConnectivityWorkoutSyncTransport

    init() {
        let defaults = UserDefaults.standard
        let storage = UserDefaultsBPMStorage(defaults: defaults)
        #if DEBUG
        let audioPlaybackService: any AudioPlaybackService = TickyScreenshotScene.isEnabled
            ? ScreenshotNoopAudioPlaybackService()
            : WatchAudioPlaybackService()
        #else
        let audioPlaybackService: any AudioPlaybackService = WatchAudioPlaybackService()
        #endif
        let session = MetronomeSession(
            audioPlaybackService: audioPlaybackService,
            bpmStorage: storage
        )
        let migratedLegacyConfiguration: RestorableWorkoutConfiguration?
        if defaults.bool(forKey: v2WorkoutMigrationCompletedKey) {
            migratedLegacyConfiguration = nil
        } else {
            migratedLegacyConfiguration = V2WorkoutMigration.configuration(in: defaults)
            defaults.set(true, forKey: v2WorkoutMigrationCompletedKey)
        }
        if let migratedLegacyConfiguration {
            _ = migratedLegacyConfiguration.restore(into: session)
        }
        let sourceID = UserDefaultsBPMStorage.stableSourceID(defaults: defaults)
        let workoutRuntime = V3WorkoutRuntime(
            defaults: defaults,
            deviceID: sourceID,
            deviceRole: .watch
        )
        let workoutSyncTransport = WatchConnectivityWorkoutSyncTransport()
        let localDevice = SharedWorkoutDeviceIdentity(role: .watch, sourceID: sourceID)
        let workoutSyncCore = SharedWorkoutSyncCore(
            localDevice: localDevice,
            transport: workoutSyncTransport,
            endedSessionStore: UserDefaultsSharedWorkoutEndedSessionStore(defaults: defaults)
        )
        let workoutCoordinator = SharedWorkoutSessionCoordinator(
            core: workoutSyncCore,
            session: session,
            localDevice: localDevice
        )
        session.onWorkoutRecordCreated = { [weak workoutRuntime, weak workoutCoordinator] record in
            workoutRuntime?.handleWorkoutRecordCreated(
                record,
                sharedState: workoutCoordinator?.core.state
            )
        }
        session.onStageTransition = {
            WKInterfaceDevice.current().play(.directionUp)
        }
        session.onWorkoutCompletionDecision = { [weak workoutCoordinator] _ in
            WKInterfaceDevice.current().play(.notification)
            workoutCoordinator?.handleNaturalCompletion()
        }
        workoutCoordinator.onWorkoutSessionStarted = { [weak workoutRuntime] startedAt, sessionID in
            Task { @MainActor in
                await workoutRuntime?.startHealthWorkout(
                    at: startedAt,
                    sessionID: sessionID
                )
            }
        }
        workoutCoordinator.onLocalWorkoutAbandoned = { [weak workoutRuntime] in
            workoutRuntime?.discardActiveWorkout()
        }
        workoutCoordinator.onRemoteRecord = { [weak workoutRuntime] record, state in
            workoutRuntime?.handleRemoteRecord(record, state: state)
        }
        workoutSyncTransport.attach(to: workoutSyncCore)
        WatchWorkoutLaunchBridge.shared.install {
            workoutSyncTransport.activate()
        }
        workoutRuntime.metricsSyncSender = { payload in
            workoutSyncTransport.sendMetrics(payload)
        }

        _session = State(initialValue: session)
        _workoutRuntime = State(initialValue: workoutRuntime)
        _workoutCoordinator = State(initialValue: workoutCoordinator)
        self.workoutSyncTransport = workoutSyncTransport
    }

    var body: some Scene {
        WindowGroup {
            MetronomeView(
                session: session,
                workoutRuntime: workoutRuntime,
                workoutCoordinator: workoutCoordinator
            )
                .task {
                    workoutSyncTransport.activate()
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    workoutSyncTransport.activate()
                }
        }
    }
}
