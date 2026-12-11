import Foundation
import SwiftUI
import TickyCore
import TickyPhoneAudio

private let activeSessionGuardToast = "请先结束当前节拍后再切换节奏"

@main
struct TickyPhoneApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: MetronomeSession
    @State private var syncCore: SharedConfigurationSyncCore
    private let syncTransport: WatchConnectivitySharedConfigurationTransport

    init() {
        let defaults = UserDefaults.standard
        #if DEBUG
        // UI tests need deterministic storage; exclude the reset path from Release builds.
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-reset") {
            defaults.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        }
        #endif
        let storage = UserDefaultsBPMSyncStorage(defaults: defaults)
        let sessionRecordStorage = UserDefaultsSessionRecordStorage(defaults: defaults)

        let session = MetronomeSession(
            audioPlaybackService: iPhoneAudioPlaybackService(),
            rhythmStorage: storage,
            bpmStorage: storage,
            sessionRecordStorage: sessionRecordStorage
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
        transport.attach(to: syncCore)
        session.applySharedConfiguration(syncCore.configuration)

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
    let syncStatus: SharedConfigurationSyncStatus

    var body: some View {
        TabView {
            PhoneMetronomeTab(session: session, syncStatus: syncStatus)
                .tabItem {
                    Label("节拍", systemImage: "metronome")
                }

            PhoneRhythmsTab(session: session)
                .tabItem {
                    Label("节奏", systemImage: "music.note.list")
                }

            PhoneRecordsTab(session: session)
                .tabItem {
                    Label("记录", systemImage: "list.bullet.rectangle")
                }
        }
        .tint(Theme.accent)
    }
}

private struct PhoneMetronomeTab: View {
    let session: MetronomeSession
    let syncStatus: SharedConfigurationSyncStatus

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

private struct PhoneRhythmsTab: View {
    let session: MetronomeSession

    @State private var editor: RhythmEditorMode?
    @State private var toastMessage: String?
    @State private var toastToken = UUID()

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Theme.phoneBackground.ignoresSafeArea()

                List {
                    ForEach(session.savedRhythms) { rhythm in
                        Button {
                            select(rhythm)
                        } label: {
                            rhythmRow(rhythm)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("rhythmRow_\(rhythm.displayName)")
                        .listRowBackground(Color.white.opacity(0.7))
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                guard canModifyRhythm(rhythm) else { return }
                                session.deleteRhythm(id: rhythm.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }

                            Button {
                                guard canModifyRhythm(rhythm) else { return }
                                editor = .edit(rhythm)
                            } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .navigationTitle("我的节奏")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            editor = .create
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("创建节奏")
                        .accessibilityIdentifier("addRhythmButton")
                    }
                }

                if let toastMessage {
                    Text(toastMessage)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.onSecondaryButton)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(Theme.secondaryButton, in: Capsule())
                        .padding(.bottom, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .accessibilityIdentifier("rhythmToast")
                }
            }
            .animation(.easeInOut(duration: 0.2), value: toastMessage)
            .sheet(item: $editor) { mode in
                PhoneRhythmEditor(mode: mode) { name, bpm in
                    switch mode {
                    case .create:
                        session.createSingleStageRhythm(name: name, bpm: bpm)
                    case .edit(let rhythm):
                        session.updateSingleStageRhythm(
                            id: rhythm.id,
                            name: name,
                            bpm: bpm
                        )
                    }
                }
            }
        }
    }

    private func rhythmRow(_ rhythm: Rhythm) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(rhythm.displayName)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)

                Text(rhythm.summary)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.58))
            }

            Spacer()

            if rhythm.id == session.currentRhythm.id {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel("当前节奏")
            }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 5)
    }

    private func select(_ rhythm: Rhythm) {
        switch session.selectRhythm(id: rhythm.id) {
        case .selected:
            showToast("已切换当前节奏")
        case .blockedByActiveSession:
            showToast(activeSessionGuardToast)
        case .notFound:
            break
        }
    }

    private func canModifyRhythm(_ rhythm: Rhythm) -> Bool {
        guard session.state != .idle, rhythm.id == session.currentRhythm.id else {
            return true
        }
        showToast(activeSessionGuardToast)
        return false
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
}

private enum RhythmEditorMode: Identifiable {
    case create
    case edit(Rhythm)

    var id: String {
        switch self {
        case .create:
            "create"
        case .edit(let rhythm):
            rhythm.id.uuidString
        }
    }

    var rhythm: Rhythm? {
        switch self {
        case .create:
            nil
        case .edit(let rhythm):
            rhythm
        }
    }
}

private struct PhoneRhythmEditor: View {
    @Environment(\.dismiss) private var dismiss

    let mode: RhythmEditorMode
    let onSave: (String?, BPM) -> Void

    @State private var name: String
    @State private var bpmValue: Int

    init(mode: RhythmEditorMode, onSave: @escaping (String?, BPM) -> Void) {
        self.mode = mode
        self.onSave = onSave
        _name = State(initialValue: mode.rhythm?.name ?? "")
        _bpmValue = State(
            initialValue: mode.rhythm?.singleStageBPM?.value
                ?? BPM.defaultValue.value
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("单段节奏") {
                    TextField("名称（可选）", text: $name)
                        .accessibilityIdentifier("rhythmNameField")

                    HStack(spacing: 16) {
                        Button {
                            bpmValue = max(BPM.minimum, bpmValue - 1)
                        } label: {
                            Image(systemName: "minus")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("减少 BPM")
                        .accessibilityIdentifier("rhythmBPMDecreaseButton")

                        VStack(spacing: 2) {
                            Text("\(bpmValue)")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.phoneText)
                                .accessibilityIdentifier("rhythmBPMValue")

                            Text("BPM")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.phoneText.opacity(0.55))
                        }
                        .frame(maxWidth: .infinity)

                        Button {
                            bpmValue = min(BPM.maximum, bpmValue + 1)
                        } label: {
                            Image(systemName: "plus")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("增加 BPM")
                        .accessibilityIdentifier("rhythmBPMIncreaseButton")
                    }
                    .frame(height: 54)

                    Slider(
                        value: Binding(
                            get: { Double(bpmValue) },
                            set: { bpmValue = Int($0.rounded()) }
                        ),
                        in: Double(BPM.minimum)...Double(BPM.maximum),
                        step: 1
                    )
                    .tint(Theme.accent)
                    .accessibilityLabel("单段节奏 BPM")
                    .accessibilityIdentifier("rhythmBPMSlider")
                }
            }
            .navigationTitle(mode.rhythm == nil ? "创建单段节奏" : "编辑单段节奏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                    .accessibilityIdentifier("cancelRhythmButton")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let bpm = BPM(bpmValue) else { return }
                        onSave(name, bpm)
                        dismiss()
                    }
                    .accessibilityIdentifier("saveRhythmButton")
                }
            }
        }
    }
}

private struct PhoneRecordsTab: View {
    let session: MetronomeSession

    @State private var toastMessage: String?
    @State private var toastToken = UUID()

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Theme.phoneBackground.ignoresSafeArea()

                List {
                    ForEach(session.sessionRecords) { record in
                        Button {
                            select(record)
                        } label: {
                            recordRow(record)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("recordRow_\(record.id.uuidString)")
                        .listRowBackground(Color.white.opacity(0.7))
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .navigationTitle("运动记录")
                .overlay {
                    if session.sessionRecords.isEmpty {
                        Text("还没有运动记录")
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.phoneText.opacity(0.58))
                            .accessibilityIdentifier("emptyRecords")
                    }
                }

                if let toastMessage {
                    Text(toastMessage)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.onSecondaryButton)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(Theme.secondaryButton, in: Capsule())
                        .padding(.bottom, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .accessibilityIdentifier("recordToast")
                }
            }
            .animation(.easeInOut(duration: 0.2), value: toastMessage)
        }
    }

    private func recordRow(_ record: SessionRecord) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(formattedDate(record.date))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.52))

                Text(record.snapshot.rhythm.displayName)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .accessibilityIdentifier("recordRhythmTitle")

                HStack(spacing: 8) {
                    Text("实际时长 \(formattedDuration(record.durationSeconds))")
                    Text("已完成")
                }
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.phoneText.opacity(0.58))
            }

            Spacer()

            Text("切换节奏")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.accent.opacity(0.9))
        }
        .contentShape(Rectangle())
        .padding(.vertical, 6)
    }

    private func select(_ record: SessionRecord) {
        switch session.loadSessionRecord(id: record.id) {
        case .selected:
            showToast("已切换当前节奏")
        case .blockedByActiveSession:
            showToast(activeSessionGuardToast)
        case .notFound:
            break
        }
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

    private func formattedDate(_ date: Date) -> String {
        date.formatted(
            .dateTime
                .year()
                .month()
                .day()
                .hour()
                .minute()
        )
    }

    private func formattedDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = max(0, Int(duration.rounded(.down)))
        return String(
            format: "%02d:%02d",
            totalSeconds / 60,
            totalSeconds % 60
        )
    }
}
