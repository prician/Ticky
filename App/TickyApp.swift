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
    private let syncTransport: WatchConnectivitySharedConfigurationTransport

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
        session.onSharedConfigurationChange = { [weak syncCore] change in
            syncCore?.localChange(change)
        }
        session.onSessionRecordCreated = { [weak session, weak syncCore, weak workoutRuntime] record in
            syncCore?.localChange(.saveSessionRecord(record))
            guard let session else { return }
            workoutRuntime?.handleSessionRecordCreated(record, session: session)
        }
        session.onStageTransition = { _ in
            WKInterfaceDevice.current().play(.directionUp)
        }
        session.onWorkoutCompletionDecision = { _ in
            WKInterfaceDevice.current().play(.notification)
        }
        transport.attach(to: syncCore)
        for record in session.sessionRecords {
            syncCore.localChange(.saveSessionRecord(record))
        }
        session.applySharedConfiguration(syncCore.configuration)

        _session = State(initialValue: session)
        _workoutRuntime = State(initialValue: workoutRuntime)
        _syncCore = State(initialValue: syncCore)
        syncTransport = transport
    }

    var body: some Scene {
        WindowGroup {
            MetronomeView(session: session, workoutRuntime: workoutRuntime)
                .task {
                    syncTransport.activate()
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    syncTransport.activate()
                }
        }
    }
}
