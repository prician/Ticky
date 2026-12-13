import Foundation
import SwiftUI
import TickyCore
import TickyWatchAudio
import WatchKit

@main
struct TickyApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: MetronomeSession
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
        let syncCore = SharedConfigurationSyncCore(
            sourceID: UserDefaultsBPMSyncStorage.stableSourceID(defaults: defaults),
            storage: storage,
            transport: transport,
            clock: SystemSharedConfigurationSyncClock(),
            applyRemoteConfiguration: { [weak session] configuration in
                session?.applySharedConfiguration(configuration)
            }
        )
        session.onSharedConfigurationChange = { [weak syncCore] change in
            syncCore?.localChange(change)
        }
        session.onSessionRecordCreated = { [weak syncCore] record in
            syncCore?.localChange(.saveSessionRecord(record))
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
        _syncCore = State(initialValue: syncCore)
        syncTransport = transport
    }

    var body: some Scene {
        WindowGroup {
            MetronomeView(session: session)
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
