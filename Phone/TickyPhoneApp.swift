import Foundation
import SwiftUI
import TickyCore
import TickyPhoneAudio

private let savedWorkoutToast = "运动已保存"
private let v2WorkoutMigrationCompletedKey = "ticky.v2WorkoutMigration.completed"

@main
struct TickyPhoneApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: MetronomeSession
    @State private var workoutRuntime: V3WorkoutRuntime
    @State private var workoutCoordinator: SharedWorkoutSessionCoordinator
    private let workoutSyncTransport: WatchConnectivityWorkoutSyncTransport

    init() {
        let defaults = UserDefaults.standard
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-reset") {
            defaults.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        }
        #endif
        let storage = UserDefaultsBPMStorage(defaults: defaults)
        let session = MetronomeSession(
            audioPlaybackService: iPhoneAudioPlaybackService(),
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
            deviceRole: .iPhone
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
        session.onWorkoutRecordCreated = { [weak workoutRuntime, weak workoutCoordinator] record in
            workoutRuntime?.handleWorkoutRecordCreated(
                record,
                sharedState: workoutCoordinator?.core.state
            )
        }
        session.onWorkoutCompletionDecision = { [weak workoutCoordinator] _ in
            workoutCoordinator?.handleNaturalCompletion()
        }
        workoutCoordinator.onLocalWorkoutStarted = { [weak workoutRuntime] startedAt in
            Task { @MainActor in
                await workoutRuntime?.startHealthWorkout(
                    at: startedAt,
                    sessionID: workoutCoordinator.core.state?.session.id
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
        workoutSyncTransport.onMetricsReceived = { [weak workoutRuntime] payload in
            workoutRuntime?.receiveWatchMetrics(payload)
        }

        _session = State(initialValue: session)
        _workoutRuntime = State(initialValue: workoutRuntime)
        _workoutCoordinator = State(initialValue: workoutCoordinator)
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
                    workoutSyncTransport.activate()
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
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
    @State private var stageTrainingConfiguration: V3StageTrainingConfiguration
    @State private var selectedTab = PhoneTab.home
    @State private var configurationRestoreToast: String?
    @State private var configurationRestoreToastToken = UUID()

    init(
        session: MetronomeSession,
        workoutRuntime: V3WorkoutRuntime,
        workoutCoordinator: SharedWorkoutSessionCoordinator
    ) {
        self.session = session
        self.workoutRuntime = workoutRuntime
        self.workoutCoordinator = workoutCoordinator
        _stageTrainingConfiguration = State(
            initialValue: V3StageTrainingConfiguration(
                isEnabled: session.workoutMode == .stageTraining,
                stages: session.stageTrainingStages.map {
                    V3StageTrainingStage(minutes: $0.minutes, bpm: $0.bpm)
                }
            )
        )
    }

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

            if let toastMessage = workoutRuntime.toastMessage ?? configurationRestoreToast {
                Text(toastMessage)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.88), in: Capsule())
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .accessibilityIdentifier(
                        workoutRuntime.toastMessage == nil
                            ? "configurationRestoreToast"
                            : "healthWritebackToast"
                    )
            }
        }
        .animation(.easeInOut(duration: 0.2), value: workoutRuntime.toastMessage)
        .animation(.easeInOut(duration: 0.2), value: configurationRestoreToast)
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
        showConfigurationRestoreToast()
        return outcome
    }

    private func showConfigurationRestoreToast() {
        configurationRestoreToast = "配置切换成功"
        let token = UUID()
        configurationRestoreToastToken = token
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard configurationRestoreToastToken == token else { return }
            configurationRestoreToast = nil
        }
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
    @State private var isStartingWorkout = false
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
                    PhoneWorkoutView(
                        session: session,
                        workoutRuntime: workoutRuntime,
                        workoutCoordinator: workoutCoordinator
                    )
                } else {
                    Color.white
                        .ignoresSafeArea()
                        .overlay {
                            ProgressView()
                                .tint(Theme.accent)
                        }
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
            VStack(spacing: 24) {
                VStack(spacing: 4) {
                    Text(stageTrainingConfiguration.isEnabled ? "阶段步频训练" : "固定步频")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.phoneText.opacity(0.56))
                }
                .padding(.top, 10)

                V3StageTrainingHomeSection(
                    configuration: $stageTrainingConfiguration,
                    session: session,
                    openSettings: { showingStageTrainingSettings = true }
                )

                HStack(alignment: .center, spacing: 16) {
                    if !stageTrainingConfiguration.isEnabled {
                        bpmAdjustmentButton(
                            systemName: "minus",
                            label: "减少 spm",
                            identifier: "bpmDecreaseButton",
                            target: fixedBPM - 1
                        )
                    }

                    ViewThatFits(in: .horizontal) {
                        cadenceDisplay(fontSize: 72)
                        cadenceDisplay(fontSize: 62)
                        cadenceDisplay(fontSize: 52)
                    }
                    .layoutPriority(1)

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
                        value: bpmSliderBinding,
                        in: 0...1,
                        step: 0.001
                    )
                    .tint(Theme.accent)
                    .accessibilityLabel("spm")
                    .accessibilityIdentifier("bpmSlider")
                    .padding(.horizontal, 8)

                    timerSection
                }

                Button {
                    Task { await startStandbyWorkout() }
                } label: {
                    Text("开始")
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Theme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isStartingWorkout)
                .accessibilityIdentifier(
                    stageTrainingConfiguration.isEnabled
                        ? "stageTrainingStartButton"
                        : "startButton"
                )
                .padding(.top, 12)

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
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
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
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.phoneText)
                .padding(.horizontal, 18)
                .frame(height: 48)
                .background(Color(white: 0.97), in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sessionTimerPicker")
        }
    }

    private func cadenceDisplay(fontSize: CGFloat) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
            Text(verbatim: "\(fixedBPM)")
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.phoneText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier("bpmValue")

            Text(verbatim: "spm")
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.phoneText.opacity(0.5))
                .lineLimit(1)
                .layoutPriority(2)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier("cadenceUnit")
        }
        .fixedSize(horizontal: true, vertical: false)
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

    private var bpmSliderBinding: Binding<Double> {
        Binding(
            get: { bpmSliderPosition(for: fixedBPM) },
            set: { setFixedBPM(bpmForSliderPosition($0)) }
        )
    }

    private func bpmSliderPosition(for bpm: Int) -> Double {
        let midpoint = 180
        if bpm <= midpoint {
            return 0.5 * Double(bpm - BPM.fixedCadenceMinimum)
                / Double(midpoint - BPM.fixedCadenceMinimum)
        }
        return 0.5 + 0.5 * Double(bpm - midpoint)
            / Double(BPM.maximum - midpoint)
    }

    private func bpmForSliderPosition(_ position: Double) -> Int {
        let clamped = min(max(position, 0), 1)
        let midpoint = 180
        if clamped < 0.5 {
            let ratio = clamped / 0.5
            return BPM.fixedCadenceMinimum + Int(
                (Double(midpoint - BPM.fixedCadenceMinimum) * ratio).rounded()
            )
        }
        let ratio = (clamped - 0.5) / 0.5
        return midpoint + Int(
            (Double(BPM.maximum - midpoint) * ratio).rounded()
        )
    }

    private func startStandbyWorkout() async {
        guard !isStartingWorkout else { return }
        isStartingWorkout = true
        defer { isStartingWorkout = false }

        await workoutRuntime.prepareForWorkout()
        guard session.state == .idle, session.error == nil else { return }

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
    @State private var ringProgress = 1.0

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()

            VStack(spacing: 26) {
                ZStack {
                    Circle()
                        .trim(from: 0, to: CGFloat(ringProgress))
                        .stroke(
                            Theme.accent,
                            style: StrokeStyle(lineWidth: 12, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: 220, height: 220)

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
            withAnimation(.linear(duration: 3)) {
                ringProgress = 0
            }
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

    private var isStageTraining: Bool {
        session.executionSnapshot?.mode == .stageTraining
    }

    var body: some View {
        ZStack {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                GeometryReader { proxy in
                    VStack(alignment: .leading, spacing: 0) {
                        topSection(
                            elapsedSeconds: workoutCoordinator.core.currentElapsed(
                                at: context.date
                            ) ?? session.executionDurationSeconds
                        )
                            .padding(.top, 8)

                        Spacer(minLength: 16)

                        metricGrid

                        Spacer(minLength: 18)

                        if session.state == .paused,
                           session.completionDecision == nil {
                            pausedCadenceAdjustment
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }

                        VStack(spacing: 12) {
                            controls
                            workoutPagerIndicator
                        }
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
        .background(Theme.phoneBackground.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.18), value: session.state)
        .preferredColorScheme(.light)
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
            Theme.phoneBackground.ignoresSafeArea()

            VStack(spacing: 18) {
                Spacer()

                Text(completionDecisionTitle(decision.reason))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .accessibilityIdentifier("completionDecisionTitle")

                Text("要继续运动吗？")
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.68))
                    .accessibilityIdentifier("completionDecisionQuestion")

                Spacer()

                Button("继续运动") {
                    resolveCompletion(.continueWorkout)
                }
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Theme.accent, in: Capsule())
                .buttonStyle(.plain)
                .accessibilityIdentifier("continueWorkoutButton")

                Button("结束并保存") {
                    resolveCompletion(.finishAndSave)
                }
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.onSecondaryButton)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Theme.secondaryButton, in: Capsule())
                .buttonStyle(.plain)
                .accessibilityIdentifier("finishWorkoutButton")
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 28)
        }
    }

    private func topSection(elapsedSeconds: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "metronome")
                .font(.system(size: 25, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 52, height: 52)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 13))
                .accessibilityIdentifier("workoutAppIcon")

            Text(formattedWorkoutTime(elapsedSeconds))
                .font(.system(size: 54, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.workoutTime)
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .accessibilityIdentifier("workoutTotalTime")

            ViewThatFits(in: .horizontal) {
                workoutCadenceDisplay(fontSize: 58)
                workoutCadenceDisplay(fontSize: 50)
                workoutCadenceDisplay(fontSize: 42)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 14)
    }

    private func workoutCadenceDisplay(fontSize: CGFloat) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
            Text(verbatim: "\(session.bpm.value)")
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.phoneText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier(
                    isStageTraining ? "stageTrainingBPMValue" : "workoutCurrentBPM"
                )

            Text(verbatim: "spm")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.phoneText.opacity(0.5))
                .lineLimit(1)
                .layoutPriority(2)
                .fixedSize(horizontal: true, vertical: false)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var metricGrid: some View {
        VStack(spacing: 14) {
            V3WorkoutMetricsGridView(presentation: workoutRuntime.metricsPresentation)

            if workoutRuntime.watchMetricsConnectionLost {
                Text("Apple Watch 连接中断，显示最后数据")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.orange)
            } else if workoutRuntime.shouldShowWatchMetricsHint {
                Text("连接 Apple Watch 后可查看实时运动数据")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.52))
            }
        }
    }

    private var pausedCadenceAdjustment: some View {
        VStack(spacing: 10) {
            HStack {
                Text(isStageTraining ? "仅调整本阶段步频" : "调整固定步频")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.68))
                    .accessibilityIdentifier(
                        isStageTraining ? "stageTrainingOnlyThisStage" : "workoutCadenceAdjustmentLabel"
                    )

                Spacer()

                Text("\(session.bpm.value) spm")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .monospacedDigit()
                    .accessibilityIdentifier(
                        isStageTraining ? "stageTrainingBPMValue" : "workoutBPMValue"
                    )
            }

            HStack(spacing: 16) {
                cadenceButton(
                    systemName: "minus",
                    identifier: isStageTraining
                        ? "stageTrainingBPMDecreaseButton"
                        : "workoutBPMDecreaseButton",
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
                    identifier: isStageTraining
                        ? "stageTrainingBPMIncreaseButton"
                        : "workoutBPMIncreaseButton",
                    target: session.bpm.value + 1
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color.black.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
        .padding(.bottom, 8)
    }

    private var controls: some View {
        HStack(spacing: 54) {
            Spacer()

            controlButton(
                title: session.state == .playing ? "暂停" : "继续",
                systemName: session.state == .playing ? "pause.fill" : "play.fill",
                identifier: controlIdentifier(
                    fixed: session.state == .playing ? "pauseButton" : "resumeButton",
                    stage: session.state == .playing
                        ? "stageTrainingPauseButton"
                        : "stageTrainingResumeButton"
                ),
                action: togglePlayback
            )

            controlButton(
                title: "结束",
                systemName: "stop.fill",
                identifier: controlIdentifier(
                    fixed: "endButton",
                    stage: "stageTrainingEndButton"
                ),
                action: { workoutCoordinator.requestEnd() }
            )

            Spacer()
        }
    }

    private var workoutPagerIndicator: some View {
        Group {
            if let snapshot = session.executionSnapshot,
               snapshot.mode == .stageTraining,
               !snapshot.stages.isEmpty {
                let index = min(session.activeStageIndex, snapshot.stages.count - 1)
                Text("阶段 \(index + 1)/\(snapshot.stages.count)")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.58))
                    .accessibilityIdentifier("stageTrainingProgress")
            }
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
                    .foregroundStyle(Theme.phoneText)
                    .frame(width: 58, height: 58)
                    .background(Color.black.opacity(0.07), in: Circle())

                Text(title)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.72))
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func controlIdentifier(fixed: String, stage: String) -> String {
        isStageTraining ? stage : fixed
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
                    HStack(spacing: 12) {
                        Text("\(customMinutes) 分钟")
                            .font(.system(size: 20, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .accessibilityIdentifier("sessionTimerCustomMinutes")

                        Spacer(minLength: 8)

                        Button {
                            customMinutes = max(1, customMinutes - 1)
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 16, weight: .bold))
                                .frame(width: 38, height: 38)
                                .background(Color(white: 0.9), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("减少自定义时长")

                        Button {
                            customMinutes = min(180, customMinutes + 1)
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 16, weight: .bold))
                                .frame(width: 38, height: 38)
                                .background(Color(white: 0.9), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("增加自定义时长")
                    }
                    .frame(minHeight: 48)

                    Button("使用 \(customMinutes) 分钟") {
                        guard let timer = SingleStageSessionTimer(customMinutes: customMinutes),
                              session.setSingleStageTimer(timer) else {
                            return
                        }
                        isPresented = false
                    }
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .accessibilityIdentifier("sessionTimerCustomApplyButton")
                }
            }
            .navigationTitle("单段计时")
            .font(.system(size: 17, weight: .medium, design: .rounded))
            .foregroundStyle(.black)
            .tint(Theme.accent)
            .preferredColorScheme(.light)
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
                    .font(.system(size: 18, weight: .medium, design: .rounded))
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
