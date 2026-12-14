import Foundation
import SwiftUI
import TickyCore
import TickyPhoneAudio

private let savedWorkoutToast = "运动已保存"

@main
struct TickyPhoneApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: MetronomeSession
    @State private var workoutRuntime: V3WorkoutRuntime
    @State private var syncCore: SharedConfigurationSyncCore
    @State private var workoutCoordinator: SharedWorkoutSessionCoordinator
    private let syncTransport: WatchConnectivitySharedConfigurationTransport
    private let workoutSyncTransport: WatchConnectivityWorkoutSyncTransport

    init() {
        let defaults = UserDefaults.standard
        #if DEBUG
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
        let localDevice = SharedWorkoutDeviceIdentity(role: .iPhone, sourceID: sourceID)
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
        session.onWorkoutCompletionDecision = { [weak workoutCoordinator] _ in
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
            PhoneTabShell(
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

private enum PhoneTab: Hashable {
    case home
    case records
}

private struct PhoneTabShell: View {
    let session: MetronomeSession
    let workoutRuntime: V3WorkoutRuntime
    let workoutCoordinator: SharedWorkoutSessionCoordinator
    @State private var stageTrainingConfiguration = V3StageTrainingConfiguration()
    @State private var selectedTab = PhoneTab.home

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                PhoneHomeView(
                    session: session,
                    stageTrainingConfiguration: $stageTrainingConfiguration,
                    workoutRuntime: workoutRuntime,
                    workoutCoordinator: workoutCoordinator
                )
                    .tabItem {
                        Label("首页", systemImage: "house")
                    }
                    .tag(PhoneTab.home)

                V3RecentRecordsView(
                    records: workoutRuntime.records,
                    restore: restore
                )
                    .tabItem {
                        Label("记录", systemImage: "list.bullet.rectangle")
                    }
                    .tag(PhoneTab.records)
            }
            .tint(Theme.accent)

            if let toastMessage = workoutRuntime.toastMessage {
                Text(toastMessage)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.88), in: Capsule())
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .accessibilityIdentifier("healthWritebackToast")
            }
        }
        .animation(.easeInOut(duration: 0.2), value: workoutRuntime.toastMessage)
    }

    private func restore(_ record: WorkoutRecord) -> WorkoutConfigurationRestoreOutcome {
        let outcome = record.restorableConfiguration.restore(into: session)
        guard outcome == .restored else { return outcome }

        switch record.mode {
        case .fixedCadence:
            stageTrainingConfiguration.isEnabled = false
        case .stageTraining:
            stageTrainingConfiguration = V3StageTrainingConfiguration(
                isEnabled: true,
                stages: record.stages.map {
                    V3StageTrainingStage(minutes: $0.minutes, bpm: $0.bpm)
                }
            )
        }
        selectedTab = .home
        return outcome
    }
}

private struct PhoneHomeView: View {
    let session: MetronomeSession
    @Binding var stageTrainingConfiguration: V3StageTrainingConfiguration
    let workoutRuntime: V3WorkoutRuntime
    let workoutCoordinator: SharedWorkoutSessionCoordinator

    @State private var showingTimerSelection = false
    @State private var showingStageTrainingSettings = false
    @State private var showingWorkoutFlow = false
    @State private var isCountingDown = false
    @State private var toastMessage: String?
    @State private var toastToken = UUID()

    private var fixedBPM: Int {
        max(BPM.fixedCadenceMinimum, min(BPM.maximum, session.bpm.value))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.white.ignoresSafeArea()

            if let error = session.error {
                playbackErrorView(error: error)
            } else {
                standbyView
            }

            if let toastMessage {
                Text(toastMessage)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .background(Theme.secondaryButton, in: Capsule())
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityIdentifier("workoutToast")
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toastMessage)
        .sheet(isPresented: $showingTimerSelection) {
            PhoneSessionTimerSelectionView(
                session: session,
                isPresented: $showingTimerSelection
            )
        }
        .sheet(isPresented: $showingStageTrainingSettings) {
            V3StageTrainingSettingsView(
                configuration: $stageTrainingConfiguration,
                session: session
            )
        }
        .fullScreenCover(isPresented: $showingWorkoutFlow) {
            Group {
                if isCountingDown {
                    PhoneCountdownView {
                        finishCountdown()
                    }
                } else if session.state != .idle {
                    if session.executionSnapshot?.mode == .stageTraining {
                        V3StageTrainingWorkoutView(
                            session: session,
                            metricsPresentation: workoutRuntime.metricsPresentation,
                            workoutCoordinator: workoutCoordinator,
                            refreshMetrics: { await workoutRuntime.refreshMetrics() }
                        )
                    } else {
                        PhoneWorkoutView(
                            session: session,
                            workoutRuntime: workoutRuntime,
                            workoutCoordinator: workoutCoordinator
                        )
                    }
                } else {
                    Color.black.ignoresSafeArea()
                }
            }
            .interactiveDismissDisabled()
        }
        .onChange(of: session.state) { oldState, newState in
            guard oldState != .idle, newState == .idle, showingWorkoutFlow else { return }
            finishWorkout()
        }
    }

    private var standbyView: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 4) {
                    Text(stageTrainingConfiguration.isEnabled ? "阶段步频训练" : "固定步频")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.phoneText.opacity(0.56))

                    Text(stageTrainingConfiguration.isEnabled ? "按阶段顺序完成训练" : "直接设置本次步频")
                        .font(.system(size: 13, weight: .regular, design: .rounded))
                        .foregroundStyle(Theme.phoneText.opacity(0.42))
                }
                .padding(.top, 10)

                V3StageTrainingHomeSection(
                    configuration: $stageTrainingConfiguration,
                    session: session,
                    openSettings: { showingStageTrainingSettings = true }
                )

                HStack(alignment: .center, spacing: 24) {
                    if !stageTrainingConfiguration.isEnabled {
                        bpmAdjustmentButton(
                            systemName: "minus",
                            label: "减少 spm",
                            identifier: "bpmDecreaseButton",
                            target: fixedBPM - 1
                        )
                    }

                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text(fixedBPM, format: .number)
                            .font(.system(size: 78, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.phoneText)
                            .minimumScaleFactor(0.72)
                            .accessibilityIdentifier("bpmValue")

                        Text("spm")
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.phoneText.opacity(0.5))
                            .accessibilityIdentifier("cadenceUnit")
                    }

                    if !stageTrainingConfiguration.isEnabled {
                        bpmAdjustmentButton(
                            systemName: "plus",
                            label: "增加 spm",
                            identifier: "bpmIncreaseButton",
                            target: fixedBPM + 1
                        )
                    }
                }

                if !stageTrainingConfiguration.isEnabled {
                    Slider(
                        value: Binding(
                            get: { Double(fixedBPM) },
                            set: { setFixedBPM(Int($0.rounded())) }
                        ),
                        in: Double(BPM.fixedCadenceMinimum)...Double(BPM.maximum),
                        step: 1
                    )
                    .tint(Theme.accent)
                    .accessibilityLabel("spm")
                    .accessibilityIdentifier("bpmSlider")
                    .padding(.horizontal, 8)

                    timerSection
                }

                Button(action: startStandbyWorkout) {
                    Text("开始")
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Theme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(
                    stageTrainingConfiguration.isEnabled
                        ? "stageTrainingStartButton"
                        : "startButton"
                )
                .padding(.top, 4)

                Spacer(minLength: 20)
            }
            .padding(.horizontal, 28)
        }
    }

    private var timerSection: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                ForEach(timerShortcuts, id: \.0) { title, timer in
                    Button(title) {
                        session.setSingleStageTimer(timer)
                    }
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(
                        session.singleStageTimer == timer
                            ? Theme.onAccent
                            : Theme.phoneText.opacity(0.72)
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(
                        session.singleStageTimer == timer
                            ? Theme.accent
                            : Color(white: 0.95),
                        in: Capsule()
                    )
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(timerShortcutIdentifier(timer))
                }
            }

            Button {
                showingTimerSelection = true
            } label: {
                HStack {
                    Image(systemName: "timer")
                    Text("单段计时 \(session.singleStageTimer.title)")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.phoneText)
                .padding(.horizontal, 18)
                .frame(height: 48)
                .background(Color(white: 0.97), in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sessionTimerPicker")
        }
    }

    private var timerShortcuts: [(String, SingleStageSessionTimer)] {
        [
            ("关", .off),
            ("15", .minutes(15)),
            ("20", .minutes(20)),
            ("30", .minutes(30)),
        ]
    }

    private func bpmAdjustmentButton(
        systemName: String,
        label: String,
        identifier: String,
        target: Int
    ) -> some View {
        Button {
            setFixedBPM(target)
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 52, height: 52)
                .background(Theme.accent, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func setFixedBPM(_ value: Int) {
        let clamped = max(BPM.fixedCadenceMinimum, min(BPM.maximum, value))
        session.setBPM(clamped)
    }

    private func startStandbyWorkout() {
        Task { await workoutRuntime.prepareForWorkout() }

        if stageTrainingConfiguration.isEnabled {
            stageTrainingConfiguration.ensureDefaultStages()
            guard let stages = stageTrainingConfiguration.workoutStages,
                  session.configureStageTraining(stages) else {
                return
            }
        } else {
            guard let bpm = BPM(fixedBPM),
              session.configureFixedCadence(
                bpm: bpm,
                singleStageTimer: session.singleStageTimer
              ) else {
                return
            }
        }

        guard let snapshot = session.makeExecutionSnapshot() else {
            return
        }

        switch workoutCoordinator.beginIPhoneWorkout(using: snapshot) {
        case .started:
            isCountingDown = true
            showingWorkoutFlow = true
        case .adoptedWatchWorkout:
            isCountingDown = false
            showingWorkoutFlow = true
            showToast("已同步 Apple Watch 当前运动")
        case .alreadyActive, .invalidSnapshot:
            break
        }
    }

    private func finishCountdown() {
        guard workoutCoordinator.finishCountdown() else {
            showingWorkoutFlow = false
            isCountingDown = false
            return
        }
        isCountingDown = false
    }

    private func finishWorkout() {
        guard showingWorkoutFlow else { return }
        showingWorkoutFlow = false
        isCountingDown = false
        showToast(savedWorkoutToast)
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

    private func timerShortcutIdentifier(_ timer: SingleStageSessionTimer) -> String {
        switch timer {
        case .off:
            "sessionTimerShortcutOff"
        case .minutes(let minutes):
            "sessionTimerShortcut\(minutes)"
        }
    }

    private func playbackErrorView(error: MetronomeSessionError) -> some View {
        VStack(spacing: 18) {
            Spacer()

            Text("请连接耳机")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.phoneText)
                .accessibilityIdentifier("audioRouteError")

            Button("重试") {
                session.retry()
            }
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 28)
            .frame(height: 48)
            .background(Theme.accent, in: Capsule())
            .accessibilityIdentifier("retryButton")

            Button("返回", action: session.dismissError)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.phoneText.opacity(0.6))
                .accessibilityIdentifier("returnButton")

            Spacer()
        }
        .padding(.horizontal, 32)
    }

}

private struct PhoneCountdownView: View {
    let onFinished: () -> Void

    @State private var value = 3

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()

            VStack(spacing: 26) {
                ZStack {
                    Circle()
                        .trim(from: 0, to: CGFloat(value) / 3)
                        .stroke(
                            Theme.accent,
                            style: StrokeStyle(lineWidth: 12, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: 220, height: 220)
                        .animation(.linear(duration: 1), value: value)

                    Text(value, format: .number)
                        .font(.system(size: 86, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.phoneText)
                        .monospacedDigit()
                        .accessibilityIdentifier("countdownValue")
                }

                Text("准备开始")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.58))
            }
        }
        .task {
            for nextValue in [3, 2, 1] {
                value = nextValue
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
            }
            onFinished()
        }
    }
}

private struct PhoneWorkoutView: View {
    let session: MetronomeSession
    let workoutRuntime: V3WorkoutRuntime
    let workoutCoordinator: SharedWorkoutSessionCoordinator

    private let workoutYellow = Color(red: 1, green: 0.82, blue: 0.2)

    var body: some View {
        ZStack {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                GeometryReader { proxy in
                    VStack(alignment: .leading, spacing: 0) {
                        topSection(at: context.date)
                            .padding(.top, 18)

                        Spacer(minLength: 28)

                        metricGrid

                        Spacer(minLength: 24)

                        if session.state == .paused,
                           session.completionDecision == nil {
                            pausedCadenceAdjustment
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }

                        controls
                            .padding(.bottom, max(10, proxy.safeAreaInsets.bottom))
                    }
                    .padding(.horizontal, 24)
                }
            }

            if let decision = session.completionDecision,
               workoutCoordinator.shouldShowCompletionDecisionLocally {
                completionDecisionView(decision)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.18), value: session.state)
        .preferredColorScheme(.dark)
        .confirmationDialog(
            "结束本次运动？",
            isPresented: Binding(
                get: { workoutCoordinator.isEndConfirmationPresented },
                set: { if !$0 { workoutCoordinator.cancelEnd() } }
            ),
            titleVisibility: .visible
        ) {
            Button("结束并保存", role: .destructive, action: endWorkout)
            Button("取消", role: .cancel) {}
        }
        .task(id: session.state) {
            guard session.state == .playing else { return }
            while !Task.isCancelled, session.state == .playing {
                workoutCoordinator.refresh()
                await workoutRuntime.refreshMetrics()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func completionDecisionView(
        _ decision: WorkoutCompletionDecision
    ) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 18) {
                Spacer()

                Text(completionDecisionTitle(decision.reason))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(workoutYellow)
                    .accessibilityIdentifier("completionDecisionTitle")

                Text("要继续运动吗？")
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.76))
                    .accessibilityIdentifier("completionDecisionQuestion")

                Spacer()

                Button("继续运动") {
                    resolveCompletion(.continueWorkout)
                }
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(workoutYellow, in: Capsule())
                .buttonStyle(.plain)
                .accessibilityIdentifier("continueWorkoutButton")

                Button("结束并保存") {
                    resolveCompletion(.finishAndSave)
                }
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color(white: 0.2), in: Capsule())
                .buttonStyle(.plain)
                .accessibilityIdentifier("finishWorkoutButton")
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 28)
        }
    }

    private func topSection(at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Image(systemName: "metronome")
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 52, height: 52)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 13))
                    .accessibilityIdentifier("workoutAppIcon")

                Spacer()

                Text(date, format: .dateTime.hour().minute())
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .monospacedDigit()
                    .accessibilityIdentifier("systemTime")
            }

            Text(formattedWorkoutTime(session.executionDurationSeconds))
                .font(.system(size: 54, weight: .bold, design: .rounded))
                .foregroundStyle(workoutYellow)
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .accessibilityIdentifier("workoutTotalTime")
        }
    }

    private var metricGrid: some View {
        V3WorkoutMetricsGridView(presentation: workoutRuntime.metricsPresentation)
    }

    private var pausedCadenceAdjustment: some View {
        VStack(spacing: 10) {
            HStack {
                Text("调整固定步频")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.72))

                Spacer()

                Text("\(session.bpm.value) spm")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(workoutYellow)
                    .monospacedDigit()
                    .accessibilityIdentifier("workoutBPMValue")
            }

            HStack(spacing: 16) {
                cadenceButton(
                    systemName: "minus",
                    identifier: "workoutBPMDecreaseButton",
                    target: session.bpm.value - 1
                )

                Slider(
                    value: Binding(
                        get: { Double(session.bpm.value) },
                        set: { setWorkoutBPM(Int($0.rounded())) }
                    ),
                    in: Double(BPM.fixedCadenceMinimum)...Double(BPM.maximum),
                    step: 1
                )
                .tint(Theme.accent)
                .accessibilityIdentifier("workoutBPMSlider")

                cadenceButton(
                    systemName: "plus",
                    identifier: "workoutBPMIncreaseButton",
                    target: session.bpm.value + 1
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 18))
        .padding(.bottom, 8)
    }

    private var controls: some View {
        HStack(spacing: 54) {
            Spacer()

            controlButton(
                title: session.state == .playing ? "暂停" : "继续",
                systemName: session.state == .playing ? "pause.fill" : "play.fill",
                identifier: session.state == .playing ? "pauseButton" : "resumeButton",
                action: togglePlayback
            )

            controlButton(
                title: "结束",
                systemName: "stop.fill",
                identifier: "endButton",
                action: { workoutCoordinator.requestEnd() }
            )

            Spacer()
        }
    }

    private func controlButton(
        title: String,
        systemName: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemName)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(Color(white: 0.2), in: Circle())

                Text(title)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.82))
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func cadenceButton(
        systemName: String,
        identifier: String,
        target: Int
    ) -> some View {
        Button {
            setWorkoutBPM(target)
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 34, height: 34)
                .background(Theme.accent, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func setWorkoutBPM(_ value: Int) {
        let clamped = max(BPM.fixedCadenceMinimum, min(BPM.maximum, value))
        guard let bpm = BPM(clamped) else { return }
        workoutCoordinator.adjustPausedBPM(bpm)
    }

    private func togglePlayback() {
        if session.state == .playing {
            workoutCoordinator.pause()
        } else {
            workoutCoordinator.resume()
        }
    }

    private func endWorkout() {
        _ = workoutCoordinator.confirmEnd()
    }

    private func resolveCompletion(_ action: WorkoutCompletionAction) {
        workoutCoordinator.resolveCompletion(action)
    }

    private func completionDecisionTitle(
        _ reason: WorkoutCompletionReason
    ) -> String {
        switch reason {
        case .stageTrainingCompleted:
            "阶段训练已完成"
        case .singleStageTimerCompleted:
            "本次计时已完成"
        }
    }

    private func formattedWorkoutTime(_ duration: TimeInterval) -> String {
        let totalSeconds = max(0, Int(duration.rounded(.down)))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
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
                Section("单段计时") {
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
            .navigationTitle("单段计时")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        isPresented = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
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
        .accessibilityIdentifier(timerOptionIdentifier(timer))
    }

    private func timerOptionIdentifier(_ timer: SingleStageSessionTimer) -> String {
        switch timer {
        case .off:
            "sessionTimerOptionOff"
        case .minutes(let minutes):
            "sessionTimerOption\(minutes)"
        }
    }
}

private struct PhoneRecordsView: View {
    let session: MetronomeSession

    var body: some View {
        NavigationStack {
            ZStack {
                Color.white.ignoresSafeArea()

                if session.sessionRecords.isEmpty {
                    Text("还没有运动记录")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.phoneText.opacity(0.55))
                        .accessibilityIdentifier("emptyRecords")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            ForEach(session.sessionRecords) { record in
                                recordCard(record)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 18)
                    }
                }
            }
            .navigationTitle("运动记录")
        }
    }

    private func recordCard(_ record: SessionRecord) -> some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Theme.accent)
                .frame(width: 5)

            VStack(alignment: .leading, spacing: 7) {
                Text(recordTitle(record))
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .accessibilityIdentifier("recordTitle")

                Text(record.date.formatted(.dateTime.year().month().day().hour().minute()))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.5))

                HStack(spacing: 12) {
                    Label(formattedDuration(record.durationSeconds), systemImage: "timer")
                    Label("--", systemImage: "location.fill")
                    Label("--", systemImage: "flame.fill")
                }
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.phoneText.opacity(0.62))
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.black.opacity(0.07), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.05), radius: 8, y: 3)
    }

    private func recordTitle(_ record: SessionRecord) -> String {
        if record.snapshot.rhythm.isSingleStage {
            let bpm = record.snapshot.rhythm.singleStageBPM?.value
                ?? record.snapshot.rhythm.stages.first?.bpm.value
                ?? BPM.defaultValue.value
            return "单段 · \(bpm) spm"
        }
        return "阶段训练 · \(record.snapshot.rhythm.stages.count) 段"
    }

    private func formattedDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = max(0, Int(duration.rounded(.down)))
        return String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}
