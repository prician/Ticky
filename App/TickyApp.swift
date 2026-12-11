import Foundation
import SwiftUI
import TickyCore
import TickyWatchAudio

@main
struct TickyApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: MetronomeSession
    @State private var syncCore: BPMSyncCore
    private let syncTransport: WatchConnectivityBPMTransport

    init() {
        let defaults = UserDefaults.standard
        let storage = UserDefaultsBPMSyncStorage(defaults: defaults)
        if ProcessInfo.processInfo.arguments.contains("-reset-bpm") {
            storage.reset()
        }

        let session = MetronomeSession(
            audioPlaybackService: WatchAudioPlaybackService(),
            bpmStorage: storage
        )
        let transport = WatchConnectivityBPMTransport()
        let syncCore = BPMSyncCore(
            sourceID: UserDefaultsBPMSyncStorage.stableSourceID(defaults: defaults),
            storage: storage,
            transport: transport,
            clock: SystemBPMSyncClock(),
            applyRemoteBPM: { [weak session] bpm in
                session?.applySyncedBPM(bpm)
            }
        )
        session.onLocalBPMChange = { [weak syncCore] bpm in
            syncCore?.localBPMDidChange(bpm)
        }
        transport.attach(to: syncCore)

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
