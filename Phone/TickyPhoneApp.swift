import Foundation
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

        let session = MetronomeSession(
            audioPlaybackService: iPhoneAudioPlaybackService(),
            rhythmStorage: storage,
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
            PhoneTabShell(session: session, syncStatus: syncCore.status)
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

private struct PhoneTabShell: View {
    let session: MetronomeSession
    let syncStatus: BPMSyncStatus

    var body: some View {
        TabView {
            PhoneMetronomeTab(session: session, syncStatus: syncStatus)
                .tabItem {
                    Label("节拍", systemImage: "metronome")
                }

            PhonePlaceholderTab(
                title: "节奏",
                message: "我的节奏将在后续切片中提供"
            )
            .tabItem {
                Label("节奏", systemImage: "music.note.list")
            }

            PhonePlaceholderTab(
                title: "记录",
                message: "运动记录将在后续切片中提供"
            )
            .tabItem {
                Label("记录", systemImage: "list.bullet.rectangle")
            }
        }
        .tint(Theme.accent)
    }
}

private struct PhoneMetronomeTab: View {
    let session: MetronomeSession
    let syncStatus: BPMSyncStatus

    var body: some View {
        AdaptiveLayoutReader(referenceWidth: 393) { adapt in
            ZStack {
                Theme.phoneBackground.ignoresSafeArea()

                if session.error == .audioRouteUnavailable {
                    routeErrorView(adapt: adapt)
                } else {
                    metronomeView(adapt: adapt)
                }
            }
        }
    }

    private func metronomeView(adapt: AdaptiveLayout) -> some View {
        VStack(spacing: adapt(20)) {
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

            VStack(spacing: adapt(4)) {
                Text("当前节奏")
                    .font(.system(size: adapt(12), weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.55))

                Text(session.currentRhythm.displayName)
                    .font(.system(size: adapt(18), weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .accessibilityIdentifier("currentRhythmTitle")
            }

            VStack(spacing: adapt(2)) {
                Text(session.bpm.value, format: .number)
                    .font(.system(size: adapt(82), weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .minimumScaleFactor(0.75)
                    .accessibilityIdentifier("bpmValue")

                Text("BPM")
                    .font(.system(size: adapt(12), weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.55))
            }

            HStack(spacing: adapt(36)) {
                adjustmentButton(
                    systemName: "minus",
                    label: "减少 BPM",
                    identifier: "bpmDecreaseButton",
                    adapt: adapt,
                    action: { session.setBPM(session.bpm.value - 1) }
                )

                adjustmentButton(
                    systemName: "plus",
                    label: "增加 BPM",
                    identifier: "bpmIncreaseButton",
                    adapt: adapt,
                    action: { session.setBPM(session.bpm.value + 1) }
                )
            }
            .disabled(session.state != .idle)
            .opacity(session.state == .idle ? 1 : 0.45)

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
            .disabled(session.state != .idle)
            .opacity(session.state == .idle ? 1 : 0.45)
            .padding(.horizontal, adapt(12))

            if session.state != .idle {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(formattedDuration(session.executionDurationSeconds))
                        .font(.system(size: adapt(15), weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.phoneText.opacity(0.65))
                        .monospacedDigit()
                        .accessibilityIdentifier("executionDuration")
                }
            }

            sessionControls(adapt: adapt)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, adapt(32))
        .padding(.top, adapt(24))
        .padding(.bottom, adapt(16))
    }

    private func adjustmentButton(
        systemName: String,
        label: String,
        identifier: String,
        adapt: AdaptiveLayout,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: adapt(24), weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: adapt(64), height: adapt(64))
                .background(Theme.accent, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private func sessionControls(adapt: AdaptiveLayout) -> some View {
        if session.state == .idle {
            capsuleButton(
                title: "开始",
                background: Theme.accent,
                foreground: Theme.onAccent,
                height: adapt(54),
                fontSize: adapt(18),
                identifier: "startButton",
                action: session.start
            )
            .frame(maxWidth: .infinity)
        } else {
            HStack(spacing: adapt(12)) {
                capsuleButton(
                    title: session.state == .playing ? "暂停" : "继续",
                    background: Theme.accent,
                    foreground: Theme.onAccent,
                    height: adapt(54),
                    fontSize: adapt(18),
                    identifier: session.state == .playing ? "pauseButton" : "resumeButton",
                    action: togglePlayback
                )

                capsuleButton(
                    title: "结束",
                    background: Theme.secondaryButton,
                    foreground: Theme.onSecondaryButton,
                    height: adapt(54),
                    fontSize: adapt(18),
                    identifier: "endButton",
                    action: endSession
                )
            }
        }
    }

    private func capsuleButton(
        title: String,
        background: Color,
        foreground: Color,
        height: CGFloat,
        fontSize: CGFloat,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(background)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(height: height)
        .accessibilityIdentifier(identifier)
    }

    private func routeErrorView(adapt: AdaptiveLayout) -> some View {
        VStack(spacing: adapt(16)) {
            Spacer()

            Text("请连接耳机")
                .font(.system(size: adapt(22), weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.phoneText)
                .accessibilityIdentifier("audioRouteError")

            capsuleButton(
                title: "重试",
                background: Theme.accent,
                foreground: Theme.onAccent,
                height: adapt(50),
                fontSize: adapt(17),
                identifier: "retryButton",
                action: session.retry
            )

            Button("返回", action: session.dismissError)
                .font(.system(size: adapt(15), weight: .medium, design: .rounded))
                .foregroundStyle(Theme.phoneText.opacity(0.65))
                .accessibilityIdentifier("returnButton")

            Spacer()
        }
        .padding(.horizontal, adapt(32))
    }

    private func togglePlayback() {
        do {
            if session.state == .playing {
                try session.pause()
            } else {
                try session.resume()
            }
        } catch {}
    }

    private func endSession() {
        do {
            try session.end()
        } catch {}
    }

    private func formattedDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = max(0, Int(duration.rounded(.down)))
        return String(
            format: "%02d:%02d",
            totalSeconds / 60,
            totalSeconds % 60
        )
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

private struct PhonePlaceholderTab: View {
    let title: String
    let message: String

    var body: some View {
        ZStack {
            Theme.phoneBackground.ignoresSafeArea()

            VStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)

                Text(message)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.58))
            }
            .multilineTextAlignment(.center)
            .padding(32)
        }
    }
}
