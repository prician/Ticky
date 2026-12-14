import Foundation
import SwiftUI
import TickyCore
import TickyWatchAudio
import WatchKit

@main
struct TickyApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: MetronomeSession
    @State private var workoutRuntime: V3WorkoutRuntime
    @State private var syncCore: SharedConfigurationSyncCore
    @State private var workoutCoordinator: SharedWorkoutSessionCoordinator
    private let syncTransport: WatchConnectivitySharedConfigurationTransport
    private let workoutSyncTransport: WatchConnectivityWorkoutSyncTransport

    init() {
        let defaults = UserDefaults.standard
        let storage = UserDefaultsBPMSyncStorage(defaults: defaults)

        let session = MetronomeSession(
            audioPlaybackService: WatchAudioPlaybackService(),
            rhythmStorage: storage,
            bpmStorage: storage,
            sessionRecordStorage: storage
        )
        let transport = WatchConnectivitySharedConfigurationTransport()
        let sourceID = UserDefaultsBPMSyncStorage.stableSourceID(defaults: defaults)
        let syncCore = SharedConfigurationSyncCore(
            sourceID: sourceID,
            storage: storage,
            transport: transport,
            clock: SystemSharedConfigurationSyncClock(),
            applyRemoteConfiguration: { [weak session] configuration in
                session?.applySharedConfiguration(configuration)
            }
        )
        let workoutRuntime = V3WorkoutRuntime(
            defaults: defaults,
            deviceID: sourceID,
            legacyRecords: session.sessionRecords
        )
        let workoutSyncTransport = WatchConnectivityWorkoutSyncTransport()
        let localDevice = SharedWorkoutDeviceIdentity(role: .watch, sourceID: sourceID)
        let workoutSyncCore = SharedWorkoutSyncCore(
            localDevice: localDevice,
            transport: workoutSyncTransport
        )
        let workoutCoordinator = SharedWorkoutSessionCoordinator(
            core: workoutSyncCore,
            session: session,
            localDevice: localDevice
        )
        session.onSharedConfigurationChange = { [weak syncCore] change in
            syncCore?.localChange(change)
        }
        session.onSessionRecordCreated = { [weak session, weak syncCore, weak workoutRuntime, weak workoutCoordinator] record in
            syncCore?.localChange(.saveSessionRecord(record))
            guard let session, let workoutRuntime else { return }
            workoutRuntime.handleSessionRecordCreated(
                record,
                session: session,
                sharedState: workoutCoordinator?.core.state
            )
        }
        session.onStageTransition = { _ in
            WKInterfaceDevice.current().play(.directionUp)
        }
        session.onWorkoutCompletionDecision = { [weak workoutCoordinator] _ in
            WKInterfaceDevice.current().play(.notification)
            workoutCoordinator?.handleNaturalCompletion()
        }
        workoutCoordinator.onLocalWorkoutStarted = { [weak workoutRuntime] startedAt in
            Task { @MainActor in
                await workoutRuntime?.startHealthWorkout(at: startedAt)
            }
        }
        workoutCoordinator.onRemoteRecord = { [weak workoutRuntime] record, state in
            workoutRuntime?.handleRemoteRecord(record, state: state)
        }
        transport.attach(to: syncCore)
        workoutSyncTransport.attach(to: workoutSyncCore)
        for record in session.sessionRecords {
            syncCore.localChange(.saveSessionRecord(record))
        }
        session.applySharedConfiguration(syncCore.configuration)

        _session = State(initialValue: session)
        _workoutRuntime = State(initialValue: workoutRuntime)
        _syncCore = State(initialValue: syncCore)
        _workoutCoordinator = State(initialValue: workoutCoordinator)
        syncTransport = transport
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
                    syncTransport.activate()
                    workoutSyncTransport.activate()
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    syncTransport.activate()
                    workoutSyncTransport.activate()
                }
        }
    }
}
