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

        let session = MetronomeSession(
            audioPlaybackService: iPhoneAudioPlaybackService(),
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
    @State private var showingSessionTimer = false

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
        .task(id: session.state) {
            guard session.state == .playing else { return }

            while !Task.isCancelled, session.state == .playing {
                session.refreshExecutionProgress()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .sheet(isPresented: $showingSessionTimer) {
            PhoneSessionTimerSelectionView(
                session: session,
                isPresented: $showingSessionTimer
            )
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

            if session.state == .idle, session.currentRhythm.isSingleStage {
                Picker(
                    "重轻音",
                    selection: Binding(
                        get: { session.accentPattern },
                        set: { session.setAccentPattern($0) }
                    )
                ) {
                    Text("关").tag(AccentPattern.none)
                    Text("重-轻").tag(AccentPattern.heavyLight)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("accentPatternPicker")
                .padding(.horizontal, adapt(12))

                Button {
                    showingSessionTimer = true
                } label: {
                    HStack(spacing: adapt(6)) {
                        Image(systemName: "timer")
                        Text("计时 \(session.singleStageTimer.title)")
                    }
                    .font(.system(size: adapt(14), weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.onSecondaryButton)
                    .frame(maxWidth: .infinity)
                    .frame(height: adapt(42))
                    .background(Theme.secondaryButton, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sessionTimerPicker")
                .padding(.horizontal, adapt(12))
            }

            if session.state != .idle {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    VStack(spacing: adapt(4)) {
                        if !session.currentRhythm.isSingleStage,
                           let currentStageName = session.currentStageName {
                            Text(currentStageName)
                                .font(.system(size: adapt(17), weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.phoneText)
                                .accessibilityIdentifier("currentStageName")

                            Text("阶段剩余 \(formattedCountdown(session.stageRemainingSeconds))")
                                .font(.system(size: adapt(13), weight: .medium, design: .rounded))
                                .foregroundStyle(Theme.phoneText.opacity(0.58))
                                .monospacedDigit()
                                .accessibilityIdentifier("stageRemaining")
                        }

                        if let timerRemainingSeconds = session.timerRemainingSeconds {
                            Text("定时剩余 \(formattedDuration(timerRemainingSeconds))")
                                .font(.system(size: adapt(15), weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.phoneText.opacity(0.65))
                                .monospacedDigit()
                                .accessibilityIdentifier("sessionTimerRemaining")
                        }

                        Text("本次执行 \(formattedDuration(session.executionDurationSeconds))")
                            .font(.system(size: adapt(15), weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.phoneText.opacity(0.65))
                            .monospacedDigit()
                            .accessibilityIdentifier("executionDuration")
                    }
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

    private func formattedCountdown(_ duration: TimeInterval) -> String {
        let totalSeconds = max(0, Int(duration.rounded(.up)))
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

private struct PhoneSessionTimerSelectionView: View {
    let session: MetronomeSession
    @Binding var isPresented: Bool
    @State private var customMinutes: Int

    init(session: MetronomeSession, isPresented: Binding<Bool>) {
        self.session = session
        _isPresented = isPresented
        _customMinutes = State(initialValue: session.singleStageTimer.minutes ?? 15)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("单段会话计时") {
                    timerOptionButton(.off)
                    ForEach(SingleStageSessionTimer.presets, id: \.self) { timer in
                        timerOptionButton(timer)
                    }
                }

                Section("自定义") {
                    Stepper("\(customMinutes) 分钟", value: $customMinutes, in: 1...180)
                        .accessibilityIdentifier("sessionTimerCustomMinutes")

                    Button("使用 \(customMinutes) 分钟") {
                        guard let timer = SingleStageSessionTimer(customMinutes: customMinutes),
                              session.setSingleStageTimer(timer) else {
                            return
                        }
                        isPresented = false
                    }
                    .accessibilityIdentifier("sessionTimerCustomApplyButton")
                }
            }
            .navigationTitle("计时")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        isPresented = false
                    }
                }
            }
        }
    }

    private func timerOptionButton(_ timer: SingleStageSessionTimer) -> some View {
        Button {
            session.setSingleStageTimer(timer)
            isPresented = false
        } label: {
            HStack {
                Text(timer.title)
                Spacer()
                if session.singleStageTimer == timer {
                    Image(systemName: "checkmark")
                }
            }
        }
        .accessibilityIdentifier(timerAccessibilityIdentifier(timer))
    }

    private func timerAccessibilityIdentifier(_ timer: SingleStageSessionTimer) -> String {
        switch timer {
        case .off:
            "sessionTimerOptionOff"
        case .minutes(let minutes):
            "sessionTimerOption\(minutes)"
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
                PhoneRhythmEditor(mode: mode) { result in
                    switch (mode, result) {
                    case (.create, .single(let name, let bpm, let accentPattern)):
                        session.createSingleStageRhythm(
                            name: name,
                            bpm: bpm,
                            accentPattern: accentPattern
                        )
                    case (.edit(let rhythm), .single(let name, let bpm, let accentPattern)):
                        session.updateSingleStageRhythm(
                            id: rhythm.id,
                            name: name,
                            bpm: bpm,
                            accentPattern: accentPattern
                        )
                    case (.create, .multi(let name, let stages)):
                        session.createMultiStageRhythm(name: name, stages: stages)
                    case (.edit(let rhythm), .multi(let name, let stages)):
                        session.updateMultiStageRhythm(
                            id: rhythm.id,
                            name: name,
                            stages: stages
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

private enum RhythmEditorResult {
    case single(name: String?, bpm: BPM, accentPattern: AccentPattern)
    case multi(name: String, stages: [RhythmStage])
}

private enum RhythmEditorKind: String, CaseIterable, Identifiable {
    case single = "单段节奏"
    case multi = "多段节奏"

    var id: String { rawValue }
}

private struct RhythmEditorStageDraft: Identifiable, Equatable {
    let id: UUID
    var name: String
    var duration: String
    var bpm: String
    var accentPattern: AccentPattern

    init(
        id: UUID = UUID(),
        name: String = "阶段 1",
        duration: String = "60",
        bpm: String = "\(BPM.defaultValue.value)",
        accentPattern: AccentPattern = .none
    ) {
        self.id = id
        self.name = name
        self.duration = duration
        self.bpm = bpm
        self.accentPattern = accentPattern
    }

    init(stage: RhythmStage) {
        self.id = stage.id
        self.name = stage.name
        self.duration = "\(stage.durationSeconds)"
        self.bpm = "\(stage.bpm.value)"
        self.accentPattern = stage.accentPattern
    }
}

private struct PhoneRhythmEditor: View {
    @Environment(\.dismiss) private var dismiss

    let mode: RhythmEditorMode
    let onSave: (RhythmEditorResult) -> Void

    @State private var kind: RhythmEditorKind
    @State private var name: String
    @State private var bpmValue: Int
    @State private var singleAccentPattern: AccentPattern
    @State private var stages: [RhythmEditorStageDraft]

    init(mode: RhythmEditorMode, onSave: @escaping (RhythmEditorResult) -> Void) {
        self.mode = mode
        self.onSave = onSave

        let rhythm = mode.rhythm
        let initialKind: RhythmEditorKind =
            rhythm?.isSingleStage == false ? .multi : .single
        let initialBPM = rhythm?.singleStageBPM?.value
            ?? rhythm?.stages.first?.bpm.value
            ?? BPM.defaultValue.value
        let initialAccentPattern = rhythm?.stages.first?.accentPattern ?? .none
        let initialStages = rhythm?.stages.map(RhythmEditorStageDraft.init(stage:))
            ?? [RhythmEditorStageDraft(bpm: "\(initialBPM)")]

        _kind = State(initialValue: initialKind)
        _name = State(initialValue: rhythm?.name ?? "")
        _bpmValue = State(initialValue: initialBPM)
        _singleAccentPattern = State(initialValue: initialAccentPattern)
        _stages = State(initialValue: initialStages)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("节奏类型") {
                    Picker("节奏类型", selection: $kind) {
                        ForEach(RhythmEditorKind.allCases) { kind in
                            Text(kind.rawValue).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("rhythmTypePicker")
                    .disabled(mode.rhythm != nil)
                }

                if kind == .single {
                    singleStageEditor
                } else {
                    multiStageEditor
                }
            }
            .navigationTitle(navigationTitle)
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
                        guard let result = saveResult else { return }
                        onSave(result)
                        dismiss()
                    }
                    .disabled(saveResult == nil)
                    .accessibilityIdentifier("saveRhythmButton")
                }
            }
            .onChange(of: kind) { _, newKind in
                synchronizeStageDraft(for: newKind)
            }
        }
    }

    private var singleStageEditor: some View {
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

            Picker("重轻音", selection: $singleAccentPattern) {
                Text("关闭").tag(AccentPattern.none)
                Text("重-轻").tag(AccentPattern.heavyLight)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("singleStageAccentPatternPicker")
        }
    }

    private var multiStageEditor: some View {
        Group {
            Section("节奏") {
                TextField("节奏名称", text: $name)
                    .accessibilityIdentifier("rhythmNameField")
            }

            Section("阶段") {
                ForEach($stages) { $stage in
                    let index = stages.firstIndex(where: { $0.id == stage.id }) ?? 0

                    VStack(alignment: .leading, spacing: 10) {
                        Text("阶段 \(index + 1)")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.phoneText.opacity(0.55))

                        TextField("阶段名称", text: $stage.name)
                            .accessibilityIdentifier("stageNameField_\(index)")

                        HStack(spacing: 12) {
                            TextField("时长（秒）", text: $stage.duration)
                                .keyboardType(.numberPad)
                                .accessibilityIdentifier("stageDurationField_\(index)")

                            TextField("BPM", text: $stage.bpm)
                                .keyboardType(.numberPad)
                                .accessibilityIdentifier("stageBPMField_\(index)")
                        }

                        Picker("重轻音", selection: $stage.accentPattern) {
                            Text("关闭").tag(AccentPattern.none)
                            Text("重-轻").tag(AccentPattern.heavyLight)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("stageAccentPatternPicker_\(index)")

                        HStack(spacing: 18) {
                            Button {
                                moveStage(at: index, by: -1)
                            } label: {
                                Label("上移", systemImage: "arrow.up")
                            }
                            .buttonStyle(.plain)
                            .disabled(index == 0)
                            .accessibilityIdentifier("moveStageUpButton_\(index)")

                            Button {
                                moveStage(at: index, by: 1)
                            } label: {
                                Label("下移", systemImage: "arrow.down")
                            }
                            .buttonStyle(.plain)
                            .disabled(index == stages.count - 1)
                            .accessibilityIdentifier("moveStageDownButton_\(index)")

                            Spacer()

                            Button(role: .destructive) {
                                removeStage(at: index)
                            } label: {
                                Label("删除阶段", systemImage: "trash")
                            }
                            .buttonStyle(.plain)
                            .disabled(stages.count == 1)
                            .accessibilityIdentifier("removeStageButton_\(index)")
                        }
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                Button {
                    addStage()
                } label: {
                    Label("添加阶段", systemImage: "plus.circle")
                }
                .accessibilityIdentifier("addStageButton")

                if !isMultiStageValid {
                    Text("节奏名称、阶段名称、正时长和合法 BPM 均为必填")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("rhythmValidationMessage")
                }
            }

            Section {
                HStack(spacing: 12) {
                    ForEach(RhythmRecommendationTemplate.allCases) { template in
                        Button(template.rhythmName) {
                            applyTemplate(template)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .accessibilityIdentifier("rhythmTemplateButton_\(template.id)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }

    private var navigationTitle: String {
        switch (mode.rhythm == nil, kind) {
        case (true, .single):
            "创建单段节奏"
        case (false, .single):
            "编辑单段节奏"
        case (true, .multi):
            "创建多段节奏"
        case (false, .multi):
            "编辑多段节奏"
        }
    }

    private var saveResult: RhythmEditorResult? {
        switch kind {
        case .single:
            guard let bpm = BPM(bpmValue) else { return nil }
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return .single(
                name: trimmedName.isEmpty ? nil : trimmedName,
                bpm: bpm,
                accentPattern: singleAccentPattern
            )
        case .multi:
            guard let rhythmName = validRhythmName,
                  let builtStages = builtStages else {
                return nil
            }
            return .multi(name: rhythmName, stages: builtStages)
        }
    }

    private var isMultiStageValid: Bool {
        validRhythmName != nil && builtStages != nil
    }

    private var validRhythmName: String? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedName.isEmpty ? nil : trimmedName
    }

    private var builtStages: [RhythmStage]? {
        guard !stages.isEmpty else { return nil }

        var result: [RhythmStage] = []
        result.reserveCapacity(stages.count)
        for stage in stages {
            let stageName = stage.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !stageName.isEmpty,
                  let duration = Int(stage.duration),
                  duration > 0,
                  let bpmValue = Int(stage.bpm),
                  let bpm = BPM(bpmValue),
                  let rhythmStage = RhythmStage(
                    id: stage.id,
                    name: stageName,
                    durationSeconds: duration,
                    bpm: bpm,
                    accentPattern: stage.accentPattern
                  ) else {
                return nil
            }
            result.append(rhythmStage)
        }
        return result
    }

    private func synchronizeStageDraft(for newKind: RhythmEditorKind) {
        guard newKind == .multi else {
            if let firstStage = stages.first,
               let bpm = Int(firstStage.bpm),
               BPM(bpm) != nil {
                bpmValue = bpm
                singleAccentPattern = firstStage.accentPattern
            }
            return
        }

        if stages.isEmpty {
            stages = [RhythmEditorStageDraft(bpm: "\(bpmValue)")]
        }
        if stages[0].name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            stages[0].name = "阶段 1"
        }
        if stages[0].duration.isEmpty {
            stages[0].duration = "60"
        }
        if stages[0].bpm.isEmpty {
            stages[0].bpm = "\(bpmValue)"
        }
    }

    private func addStage() {
        let sourceBPM = stages.last?.bpm ?? "\(bpmValue)"
        stages.append(
            RhythmEditorStageDraft(
                name: "阶段 \(stages.count + 1)",
                duration: "60",
                bpm: sourceBPM
            )
        )
    }

    private func applyTemplate(_ template: RhythmRecommendationTemplate) {
        name = template.rhythmName
        stages = template.stages.map(RhythmEditorStageDraft.init(stage:))
    }

    private func removeStage(at index: Int) {
        guard stages.count > 1, stages.indices.contains(index) else { return }
        stages.remove(at: index)
    }

    private func moveStage(at index: Int, by offset: Int) {
        let destination = index + offset
        guard stages.indices.contains(index),
              stages.indices.contains(destination) else {
            return
        }
        stages.swapAt(index, destination)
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
