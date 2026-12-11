import SwiftUI
import TickyCore
import TickyPhoneAudio

@main
struct TickyPhoneApp: App {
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
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-test-bpm"),
           ProcessInfo.processInfo.arguments.indices.contains(index + 1),
           let value = Int(ProcessInfo.processInfo.arguments[index + 1]),
           let bpm = BPM(value) {
            storage.saveBPM(bpm)
        }

        let session = MetronomeSession(
            audioPlaybackService: iPhoneAudioPlaybackService(),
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
            PhoneBPMView(session: session, syncStatus: syncCore.status)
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

private struct PhoneBPMView: View {
    let session: MetronomeSession
    let syncStatus: BPMSyncStatus

    var body: some View {
        AdaptiveLayoutReader(referenceWidth: 393) { adapt in
            ZStack {
                Theme.phoneBackground.ignoresSafeArea()

                VStack(spacing: adapt(24)) {
                    VStack(spacing: adapt(8)) {
                        Text("Ticky")
                            .font(.system(size: adapt(20), weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.phoneText)
                            .accessibilityIdentifier("tickyTitle")

                        HStack(spacing: adapt(6)) {
                            Circle()
                                .fill(syncStatusColor)
                                .frame(width: adapt(7), height: adapt(7))

                            Text(syncStatusTitle)
                                .font(.system(size: adapt(12), weight: .medium, design: .rounded))
                                .foregroundStyle(Theme.phoneText.opacity(0.58))
                                .accessibilityIdentifier("syncStatus")
                        }
                    }

                    Spacer()

                    VStack(spacing: adapt(2)) {
                        Text(session.bpm.value, format: .number)
                            .font(.system(size: adapt(96), weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.phoneText)
                            .minimumScaleFactor(0.75)
                            .accessibilityIdentifier("bpmValue")

                        Text("BPM")
                            .font(.system(size: adapt(12), weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.phoneText.opacity(0.55))
                    }

                    HStack(spacing: adapt(36)) {
                        Button {
                            session.setBPM(session.bpm.value - 1)
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: adapt(24), weight: .bold))
                                .foregroundStyle(Theme.onAccent)
                                .frame(width: adapt(64), height: adapt(64))
                                .background(Theme.accent, in: Circle())
                        }
                        .accessibilityLabel("减少 BPM")
                        .accessibilityIdentifier("bpmDecreaseButton")

                        Button {
                            session.setBPM(session.bpm.value + 1)
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: adapt(24), weight: .bold))
                                .foregroundStyle(Theme.onAccent)
                                .frame(width: adapt(64), height: adapt(64))
                                .background(Theme.accent, in: Circle())
                        }
                        .accessibilityLabel("增加 BPM")
                        .accessibilityIdentifier("bpmIncreaseButton")
                    }

                    Slider(
                        value: Binding(
                            get: { Double(session.bpm.value) },
                            set: { session.setBPM(Int($0.rounded())) }
                        ),
                        in: Double(BPM.minimum)...Double(BPM.maximum),
                        step: 1
                    )
                    .tint(Theme.accent)
                    .accessibilityLabel("BPM")
                    .accessibilityIdentifier("bpmSlider")
                    .padding(.horizontal, adapt(12))

                    VStack(spacing: adapt(6)) {
                        Image(systemName: "applewatch")
                            .font(.system(size: adapt(23), weight: .medium))
                            .foregroundStyle(Theme.phoneText.opacity(0.7))

                        Text("在手表上开始")
                            .font(.system(size: adapt(15), weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.phoneText.opacity(0.65))
                            .accessibilityIdentifier("watchPrompt")
                    }

                    Spacer()
                }
                .padding(adapt(32))
            }
        }
    }

    private var syncStatusTitle: String {
        switch syncStatus {
        case .waitingForSync:
            "等待同步"
        case .unavailable:
            "暂无法同步"
        case .updated:
            "已更新"
        }
    }

    private var syncStatusColor: Color {
        switch syncStatus {
        case .waitingForSync, .updated:
            Theme.accent
        case .unavailable:
            Theme.phoneText.opacity(0.42)
        }
    }
}
