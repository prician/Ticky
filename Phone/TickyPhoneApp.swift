import Foundation
import SwiftUI
import TickyCore
import TickyPhoneAudio
import TickyLocalization

private let v2WorkoutMigrationCompletedKey = "ticky.v2WorkoutMigration.completed"

func phoneLocalized(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .main)
}

func phoneFormat(_ key: String.LocalizationValue, _ arguments: CVarArg...) -> String {
    TickyLocalization.format(
        phoneLocalized(key),
        arguments: arguments
    )
}

func sharedLocalized(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: TickyLocalization.bundle)
}

func sharedFormat(_ key: String.LocalizationValue, _ arguments: CVarArg...) -> String {
    TickyLocalization.format(
        sharedLocalized(key),
        arguments: arguments
    )
}

private struct PhoneTopToastBanner: View {
    let message: String
    let accessibilityIdentifier: String

    var body: some View {
        Text(message)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.88), in: Capsule())
            .accessibilityIdentifier(accessibilityIdentifier)
    }
}

func localizedTimerTitle(_ timer: SingleStageSessionTimer) -> String {
    switch timer {
    case .off:
        sharedLocalized("timer.off")
    case .minutes(let minutes):
        sharedFormat("timer.minutes", minutes)
    }
}

func localizedRecordTitle(_ record: WorkoutRecord) -> String {
    switch record.kind {
    case .fixedCadence:
        sharedFormat("record.fixed_title", record.bpm.value)
    case .stageTraining:
        sharedFormat("record.stage_title", record.stages.count)
    case .runningPreset:
        sharedFormat("record.running_preset_title", record.stages.count)
    }
}

var phoneAppLocale: Locale {
    Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
}

enum TickyLineIcon {
    case timer
    case target
    case history
    case play
    case pause
    case settings
    case close
    case metronome
    case run
    case minus
    case plus
    case chevronRight
    case stop
}

struct TickyLineIconView: View {
    let kind: TickyLineIcon
    var size: CGFloat = 16
    var color: Color = Theme.phoneText
    var lineWidth: CGFloat = 1.75

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 24
            var path = Path()

            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * scale, y: y * scale)
            }

            func ellipse(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
                path.addEllipse(
                    in: CGRect(
                        x: (x - radius) * scale,
                        y: (y - radius) * scale,
                        width: radius * 2 * scale,
                        height: radius * 2 * scale
                    )
                )
            }

            switch kind {
            case .timer:
                ellipse(12, 13.5, 7)
                path.move(to: point(12, 6.5))
                path.addLine(to: point(12, 13.5))
                path.addLine(to: point(15, 15.5))
                path.move(to: point(9, 3))
                path.addLine(to: point(15, 3))
            case .target:
                ellipse(12, 12, 8)
                ellipse(12, 12, 4.5)
                ellipse(12, 12, 1)
            case .history:
                path.addArc(
                    center: point(12.5, 12.5),
                    radius: 7.5 * scale,
                    startAngle: .degrees(-55),
                    endAngle: .degrees(245),
                    clockwise: false
                )
                path.move(to: point(4.6, 7.4))
                path.addLine(to: point(5.2, 11.2))
                path.addLine(to: point(8.8, 9.8))
                path.move(to: point(12.5, 8.5))
                path.addLine(to: point(12.5, 12.5))
                path.addLine(to: point(15.5, 14.5))
            case .play:
                path.move(to: point(8, 5.5))
                path.addLine(to: point(18.5, 12))
                path.addLine(to: point(8, 18.5))
                path.closeSubpath()
            case .pause:
                path.move(to: point(9, 6))
                path.addLine(to: point(9, 18))
                path.move(to: point(15, 6))
                path.addLine(to: point(15, 18))
            case .settings:
                for index in 0..<16 {
                    let angle = -Double.pi / 2 + Double(index) * .pi / 8
                    let radius: CGFloat = index.isMultiple(of: 2) ? 7.2 : 5.8
                    let gearPoint = CGPoint(
                        x: 12 + CGFloat(cos(angle)) * radius,
                        y: 12 + CGFloat(sin(angle)) * radius
                    )
                    let scaledPoint = CGPoint(x: gearPoint.x * scale, y: gearPoint.y * scale)
                    if index == 0 {
                        path.move(to: scaledPoint)
                    } else {
                        path.addLine(to: scaledPoint)
                    }
                }
                path.closeSubpath()
                ellipse(12, 12, 2.6)
            case .close:
                path.move(to: point(6.5, 6.5))
                path.addLine(to: point(17.5, 17.5))
                path.move(to: point(17.5, 6.5))
                path.addLine(to: point(6.5, 17.5))
            case .metronome:
                path.move(to: point(7, 21))
                path.addLine(to: point(9.2, 4))
                path.addLine(to: point(14.8, 4))
                path.addLine(to: point(17, 21))
                path.addLine(to: point(7, 21))
                path.move(to: point(12, 20))
                path.addLine(to: point(16.5, 7))
                ellipse(16.5, 7, 1.2)
                path.move(to: point(9.5, 16))
                path.addLine(to: point(15.3, 16))
            case .run:
                ellipse(16.5, 4.5, 2)
                path.move(to: point(14.5, 7))
                path.addLine(to: point(10.5, 12.5))
                path.move(to: point(11.5, 9.5))
                path.addLine(to: point(7, 11))
                path.move(to: point(11.5, 9.5))
                path.addLine(to: point(15, 10.5))
                path.move(to: point(10.5, 12.5))
                path.addLine(to: point(7, 19.5))
                path.move(to: point(10.5, 12.5))
                path.addLine(to: point(15.5, 17))
                path.addLine(to: point(18, 17))
            case .minus:
                path.move(to: point(6, 12))
                path.addLine(to: point(18, 12))
            case .plus:
                path.move(to: point(6, 12))
                path.addLine(to: point(18, 12))
                path.move(to: point(12, 6))
                path.addLine(to: point(12, 18))
            case .chevronRight:
                path.move(to: point(9, 6))
                path.addLine(to: point(15, 12))
                path.addLine(to: point(9, 18))
            case .stop:
                path.addRoundedRect(
                    in: CGRect(x: 7 * scale, y: 7 * scale, width: 10 * scale, height: 10 * scale),
                    cornerSize: CGSize(width: 1.5 * scale, height: 1.5 * scale)
                )
            }

            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct TickyGlyphTile: View {
    let kind: TickyLineIcon
    let tint: Color
    let iconColor: Color
    var size: CGFloat = 38
    var iconSize: CGFloat = 18

    var body: some View {
        TickyLineIconView(
            kind: kind,
            size: iconSize,
            color: iconColor,
            lineWidth: 1.8
        )
        .frame(width: size, height: size)
        .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.3))
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.3)
                .stroke(tint.opacity(0.2), lineWidth: 1)
        }
        .shadow(color: Theme.phoneText.opacity(0.04), radius: 4, y: 2)
    }
}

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
        #if DEBUG
        let audioPlaybackService: any AudioPlaybackService = TickyScreenshotScene.isEnabled
            ? ScreenshotNoopAudioPlaybackService()
            : iPhoneAudioPlaybackService()
        #else
        let audioPlaybackService: any AudioPlaybackService = iPhoneAudioPlaybackService()
        #endif
        let session = MetronomeSession(
            audioPlaybackService: audioPlaybackService,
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
            transport: workoutSyncTransport,
            endedSessionStore: UserDefaultsSharedWorkoutEndedSessionStore(defaults: defaults)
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
        workoutCoordinator.onWatchLaunchRequested = { [weak workoutRuntime] in
            Task { @MainActor in
                await workoutRuntime?.launchWatchApp()
            }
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
                    workoutRuntime.refreshWeekState()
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
        #if DEBUG
        _selectedTab = State(initialValue: TickyScreenshotScene.name == "records" ? .records : .home)
        #endif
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
                        Label(phoneLocalized("phone.tab.home"), systemImage: "house")
                    }
                    .tag(PhoneTab.home)

                V3RecentRecordsView(
                    records: workoutRuntime.records,
                    weeklySummary: workoutRuntime.weeklySummary,
                    restore: restore
                )
                    .tabItem {
                        Label(phoneLocalized("phone.tab.records"), systemImage: "list.bullet.rectangle")
                    }
                    .tag(PhoneTab.records)
            }
            .tint(Theme.accent)
            .preferredColorScheme(.light)

            if let toastMessage = workoutRuntime.toastMessage ?? configurationRestoreToast {
                PhoneTopToastBanner(
                    message: toastMessage,
                    accessibilityIdentifier: workoutRuntime.toastMessage == nil
                        ? "configurationRestoreToast"
                        : "healthWritebackToast"
                )
                .padding(.top, 8)
                .transition(.opacity.combined(with: .move(edge: .top)))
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
        configurationRestoreToast = phoneLocalized("phone.home.configuration_restore_toast")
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
            PhoneHomeBackground().ignoresSafeArea()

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
                    Theme.phoneBackground
                        .ignoresSafeArea()
                        .overlay {
                            ProgressView()
                                .tint(Theme.accent)
                        }
                }
            }
            .overlay(alignment: .top) {
                if let toastMessage = workoutRuntime.toastMessage {
                    PhoneTopToastBanner(
                        message: toastMessage,
                        accessibilityIdentifier: "healthWritebackToast"
                    )
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: workoutRuntime.toastMessage)
            .interactiveDismissDisabled()
        }
        .onChange(of: session.state) { oldState, newState in
            guard oldState != .idle, newState == .idle, showingWorkoutFlow else { return }
            finishWorkout()
        }
        .task {
            #if DEBUG
            await runScreenshotSceneIfNeeded()
            #endif
        }
    }

    #if DEBUG
    private func runScreenshotSceneIfNeeded() async {
        guard let scene = TickyScreenshotScene.name,
              scene == "active" || scene == "paused",
              session.state == .idle,
              let bpm = BPM(fixedBPM),
              session.configureFixedCadence(bpm: bpm, singleStageTimer: .off),
              let snapshot = session.makeExecutionSnapshot() else { return }

        let outcome = await workoutCoordinator.beginIPhoneWorkoutAfterCheckingRemote(using: snapshot)
        guard outcome == .started else { return }
        // Skip the countdown view in screenshot scenes: let the deadline pass,
        // confirm synchronously, then present the workout screen directly.
        try? await Task.sleep(for: .seconds(3.2))
        guard workoutCoordinator.finishCountdown(), session.state != .idle else { return }
        if scene == "paused" {
            workoutCoordinator.pause()
        }
        showingWorkoutFlow = true
    }
    #endif

    private var standbyView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Text(stageTrainingConfiguration.isEnabled ? sharedLocalized("stage.training_title") : phoneLocalized("phone.mode.fixed_cadence"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(Theme.phoneSecondaryText)
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(Theme.phoneSurface, in: Capsule())
                    .overlay {
                        Capsule()
                            .stroke(Theme.phoneBorder, lineWidth: 1)
                    }
                    .padding(.top, 10)

                V3StageTrainingHomeSection(
                    configuration: $stageTrainingConfiguration,
                    session: session,
                    openSettings: { showingStageTrainingSettings = true }
                )
                .padding(.top, 16)

                weeklyRhythmStrip
                    .padding(.top, 18)

                standbyPanel
                    .padding(.top, 28)

                Spacer(minLength: 28)
            }
            .padding(.horizontal, 24)
        }
        .scrollIndicators(.hidden)
    }

    private var standbyPanel: some View {
        VStack(spacing: 0) {
            cadencePanelHeader

            cadenceSection
                .padding(.top, 10)

            trainingContextCard
                .padding(.top, 20)

            startButton
                .padding(.top, 18)
        }
        .padding(.horizontal, 16)
        .padding(.top, 17)
        .padding(.bottom, 20)
        .background(Theme.phoneSurface, in: RoundedRectangle(cornerRadius: 30))
        .overlay {
            RoundedRectangle(cornerRadius: 30)
                .stroke(Theme.phoneBorder, lineWidth: 1)
        }
    }

    private var cadencePanelHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(phoneLocalized("phone.home.current_cadence"))
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(Theme.phoneSecondaryText)

                Text(stageTrainingConfiguration.isEnabled ? phoneLocalized("phone.home.varies_by_stage") : phoneLocalized("phone.mode.fixed_cadence"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.72))
            }

            Spacer()

            HStack(spacing: 5) {
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 6, height: 6)

                Text(phoneLocalized("phone.home.stable"))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(Theme.phoneMintInk)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(Theme.accent.opacity(0.14), in: Capsule())
        }
        .padding(.horizontal, 4)
    }

    private var weeklyRhythmStrip: some View {
        let days = workoutRuntime.weeklySummary.days
        let summary = phoneWeeklyComparisonText(for: workoutRuntime.weeklySummary)

        return HStack(alignment: .bottom, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(phoneLocalized("phone.home.weekly_rhythm"))
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.7)
                    .foregroundStyle(Theme.phoneSecondaryText)

                Text(summary)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .accessibilityIdentifier("homeRecentTrainingSummary")
            }

            Spacer(minLength: 8)

            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days, id: \.date) { day in
                    let isToday = Calendar.current.isDateInToday(day.date)
                    let label = phoneWeekdayLabel(for: day.date)
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(phoneWeeklyBarColor(for: day.date, workoutCount: day.workoutCount))
                            .frame(width: 5, height: phoneWeeklyBarHeight(for: day.workoutCount))
                            .frame(height: 24, alignment: .bottom)

                        Text(label)
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(
                                isToday ? Theme.phoneMintInk : Theme.phoneSecondaryText
                            )
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .accessibilityLabel(
                        phoneFormat("phone.home.weekly_accessibility", label, day.workoutCount)
                    )
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 11)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.phoneBorder)
                .frame(height: 1)
        }
    }

    private var cadenceSection: some View {
        VStack(spacing: 18) {
            HStack(alignment: .center, spacing: 16) {
                if !stageTrainingConfiguration.isEnabled {
                    RepeatingBPMButton(
                        icon: .minus,
                        label: phoneLocalized("phone.cadence.decrease"),
                        identifier: "bpmDecreaseButton",
                        action: { setFixedBPM(fixedBPM - 1) }
                    )
                }

                ViewThatFits(in: .horizontal) {
                    cadenceDisplay(fontSize: 82)
                    cadenceDisplay(fontSize: 70)
                    cadenceDisplay(fontSize: 58)
                }
                .layoutPriority(1)

                if !stageTrainingConfiguration.isEnabled {
                    RepeatingBPMButton(
                        icon: .plus,
                        label: phoneLocalized("phone.cadence.increase"),
                        identifier: "bpmIncreaseButton",
                        action: { setFixedBPM(fixedBPM + 1) }
                    )
                }
            }
            .frame(maxWidth: .infinity)

            if !stageTrainingConfiguration.isEnabled {
                VStack(spacing: 8) {
                    Slider(
                        value: bpmSliderBinding,
                        in: 0...1,
                        step: 0.001
                    )
                    .tint(Theme.accent)
                    .accessibilityLabel("spm")
                    .accessibilityIdentifier("bpmSlider")

                    bpmRuler
                }
                .frame(maxWidth: 280)
            }
        }
    }

    private var startButton: some View {
        Button {
            Task { await startStandbyWorkout() }
        } label: {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(Theme.phoneText)
                        .frame(width: 64, height: 64)

                    Circle()
                        .stroke(Theme.accent, lineWidth: 3)
                        .frame(width: 64, height: 64)

                    TickyLineIconView(kind: .play, size: 23, color: .white, lineWidth: 1.75)
                }
                .frame(width: 64, height: 64)
                .shadow(color: Theme.phoneText.opacity(0.14), radius: 8, y: 5)
                .contentShape(Circle())

                Text(phoneLocalized("phone.home.start"))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)

                Text(startButtonHint)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneSecondaryText)
            }
        }
        .buttonStyle(.plain)
        .disabled(isStartingWorkout)
        .opacity(isStartingWorkout ? 0.45 : 1)
        .accessibilityLabel(phoneLocalized("phone.home.start_accessibility"))
        .accessibilityIdentifier(
            stageTrainingConfiguration.isEnabled
                ? "stageTrainingStartButton"
                : "startButton"
        )
    }

    private var startButtonHint: String {
        if stageTrainingConfiguration.isEnabled {
            return phoneFormat("phone.home.start_hint_stages", stageTrainingConfiguration.stages.count)
        }
        return phoneFormat("phone.home.start_hint_fixed", fixedBPM)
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
                .foregroundStyle(Theme.phoneSecondaryText)
                .lineLimit(1)
                .layoutPriority(2)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier("cadenceUnit")
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var timerContextValue: String {
        if case .minutes(let minutes) = session.singleStageTimer {
            return sharedFormat("timer.minutes", minutes)
        }
        return phoneLocalized("phone.timer.unset")
    }

    private var trainingContextCard: some View {
        HStack(spacing: 0) {
            if stageTrainingConfiguration.isEnabled {
                trainingContextCell(
                    icon: .run,
                    value: phoneFormat("phone.context.stage_count", stageTrainingConfiguration.stages.count),
                    label: sharedLocalized("stage.short_title"),
                    isActive: true
                )
            } else {
                Button {
                    showingTimerSelection = true
                } label: {
                    trainingContextCell(
                        icon: .timer,
                        value: timerContextValue,
                        label: phoneLocalized("phone.context.timer"),
                        isActive: session.singleStageTimer != .off
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(phoneFormat("phone.timer.picker_accessibility", localizedTimerTitle(session.singleStageTimer)))
                .accessibilityIdentifier("sessionTimerPicker")
            }

            trainingContextCell(
                icon: .target,
                value: stageTrainingConfiguration.isEnabled
                    ? sharedFormat("common.minutes", stageTrainingConfiguration.summary?.totalMinutes ?? 0)
                    : "\(fixedBPM) spm",
                label: stageTrainingConfiguration.isEnabled ? phoneLocalized("phone.context.total_duration") : phoneLocalized("phone.context.target")
            )

            trainingContextCell(
                icon: .history,
                value: workoutRuntime.records.first.map {
                    formattedContextDuration($0.durationSeconds)
                } ?? phoneLocalized("phone.context.no_previous"),
                label: phoneLocalized("phone.context.last")
            )
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 10)
        .padding(.vertical, 11)
        .background(Theme.phoneSurfaceRaised, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .stroke(Theme.phoneBorder, lineWidth: 1)
        }
    }

    private func trainingContextCell(
        icon: TickyLineIcon,
        value: String,
        label: String,
        isActive: Bool = false
    ) -> some View {
        let style = contextGlyphStyle(for: icon)

        return HStack(spacing: 7) {
            TickyGlyphTile(
                kind: icon,
                tint: style.tint,
                iconColor: style.icon,
                size: 32,
                iconSize: 16
            )

            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(
                        isActive ? Theme.phoneMintInk : Theme.phoneSecondaryText
                    )

                Text(value)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func contextGlyphStyle(for icon: TickyLineIcon) -> (tint: Color, icon: Color) {
        switch icon {
        case .timer:
            (Theme.phoneCoral, Theme.phoneCoralInk)
        case .target:
            (Theme.phoneSky, Theme.phoneSkyInk)
        case .history:
            (Theme.phoneLavender, Theme.phoneLavenderInk)
        case .run:
            (Theme.accent, Theme.phoneMintInk)
        default:
            (Theme.phoneSurfaceRaised, Theme.phoneSecondaryText)
        }
    }

    private func formattedContextDuration(_ duration: TimeInterval) -> String {
        let seconds = max(0, Int(duration.rounded(.down)))
        let minutes = seconds / 60
        if minutes >= 60 {
            return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, seconds % 60)
        }
        return String(format: "%02d:%02d", minutes, seconds % 60)
    }

    private var bpmRuler: some View {
        GeometryReader { proxy in
            let width = proxy.size.width

            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    for bpm in stride(
                        from: BPM.fixedCadenceMinimum,
                        through: BPM.maximum,
                        by: 5
                    ) {
                        let x = CGFloat(bpmSliderPosition(for: bpm)) * size.width
                        let isMajor = bpm.isMultiple(of: 20)
                        let tick = CGRect(
                            x: x - (isMajor ? 0.75 : 0.5),
                            y: 0,
                            width: isMajor ? 1.5 : 1,
                            height: isMajor ? 10 : 6
                        )
                        context.fill(
                            Path(roundedRect: tick, cornerRadius: 0.5),
                            with: .color(Theme.phoneText.opacity(isMajor ? 0.4 : 0.18))
                        )
                    }
                }
                .frame(height: 12)

                ForEach([80, 120, 180, 240], id: \.self) { bpm in
                    Text(verbatim: "\(bpm)")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.phoneSecondaryText)
                        .position(
                            x: min(
                                max(
                                    CGFloat(bpmSliderPosition(for: bpm)) * width,
                                    14
                                ),
                                width - 14
                            ),
                            y: 21
                        )
                }
            }
        }
        .frame(height: 30)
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

        switch await workoutCoordinator.beginIPhoneWorkoutAfterCheckingRemote(
            using: snapshot
        ) {
        case .started:
            isCountingDown = true
            showingWorkoutFlow = true
        case .adoptedWatchWorkout:
            isCountingDown = false
            showingWorkoutFlow = true
            showToast(phoneLocalized("phone.home.watch_workout_synced"))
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
        showToast(sharedLocalized("workout.saved_toast"))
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

    private func playbackErrorView(error: MetronomeSessionError) -> some View {
        VStack(spacing: 18) {
            Spacer()

            Text(sharedLocalized("audio.connect_headphones"))
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.phoneText)
                .accessibilityIdentifier("audioRouteError")

            Button(sharedLocalized("common.retry")) {
                session.retry()
            }
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 28)
            .frame(height: 48)
            .background(Theme.accent, in: Capsule())
            .accessibilityIdentifier("retryButton")

            Button(sharedLocalized("common.back"), action: session.dismissError)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.phoneText.opacity(0.6))
                .accessibilityIdentifier("returnButton")

            Spacer()
        }
        .padding(.horizontal, 32)
    }

}

private struct RepeatingBPMButton: View {
    let icon: TickyLineIcon
    let label: String
    let identifier: String
    let action: () -> Void

    @State private var repeatTask: Task<Void, Never>?
    @State private var didRepeat = false
    @State private var repeatSession = UUID()

    var body: some View {
        Button {
            guard !didRepeat else { return }
            action()
        } label: {
            TickyLineIconView(kind: icon, size: 14, color: Theme.phoneText)
                .frame(width: 28, height: 28)
                .overlay {
                    Circle()
                        .stroke(Theme.phoneText.opacity(0.7), lineWidth: 1.5)
                }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onLongPressGesture(
            minimumDuration: 0.38,
            maximumDistance: 18,
            pressing: { isPressing in
                if isPressing {
                    startRepeating()
                } else {
                    stopRepeating()
                }
            },
            perform: {}
        )
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func startRepeating() {
        repeatTask?.cancel()
        didRepeat = false
        let session = UUID()
        repeatSession = session
        repeatTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(380))
            } catch {
                return
            }

            guard repeatSession == session else { return }
            didRepeat = true
            while !Task.isCancelled {
                action()
                do {
                    try await Task.sleep(for: .milliseconds(100))
                } catch {
                    return
                }
            }
        }
    }

    private func stopRepeating() {
        repeatTask?.cancel()
        repeatTask = nil

        let session = repeatSession
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard repeatSession == session, repeatTask == nil else { return }
            didRepeat = false
        }
    }
}

private struct PhoneCountdownView: View {
    let onFinished: () -> Void

    @State private var value = 3
    @State private var ringProgress = 1.0

    var body: some View {
        ZStack {
            Theme.phoneBackground.ignoresSafeArea()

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

                Text(phoneLocalized("phone.countdown.prepare"))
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

    private var screenshotFixedElapsed: TimeInterval? {
        #if DEBUG
        TickyScreenshotScene.fixedElapsed
        #else
        nil
        #endif
    }

    var body: some View {
        ZStack {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                GeometryReader { proxy in
                    VStack(alignment: .leading, spacing: 0) {
                        topSection(
                            elapsedSeconds: screenshotFixedElapsed
                                ?? workoutCoordinator.core.currentElapsed(at: context.date)
                                ?? session.executionDurationSeconds
                        )
                            .padding(.top, 8)

                        metricGrid
                            .padding(.top, 14)

                        if session.state == .paused,
                           session.completionDecision == nil {
                            pausedCadenceAdjustment
                                .padding(.top, 12)
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }

                        Spacer(minLength: 24)

                        controls
                            .frame(maxWidth: .infinity)

                        Color.clear
                            .frame(height: max(84, proxy.size.height * 0.14))
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 24)
                }
            }

            if let decision = session.completionDecision,
               workoutCoordinator.shouldShowCompletionDecisionLocally {
                completionDecisionView(decision)
            }
        }
        .background(PhoneWorkoutBackground().ignoresSafeArea())
        .animation(.easeInOut(duration: 0.18), value: session.state)
        .preferredColorScheme(.light)
        .confirmationDialog(
            sharedLocalized("workout.end_confirmation_title"),
            isPresented: Binding(
                get: { workoutCoordinator.isEndConfirmationPresented },
                set: { if !$0 { workoutCoordinator.cancelEnd() } }
            ),
            titleVisibility: .visible
        ) {
            Button(sharedLocalized("workout.end_and_save"), role: .destructive, action: endWorkout)
                .accessibilityIdentifier("confirmEndAndSaveButton")
            Button(sharedLocalized("common.cancel"), role: .cancel) {}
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

                Text(sharedLocalized("workout.continue_confirmation_title"))
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.68))
                    .accessibilityIdentifier("completionDecisionQuestion")

                Spacer()

                Button(sharedLocalized("workout.continue")) {
                    resolveCompletion(.continueWorkout)
                }
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Theme.accent, in: Capsule())
                .buttonStyle(.plain)
                .accessibilityIdentifier("continueWorkoutButton")

                Button(sharedLocalized("workout.end_and_save")) {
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
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                statusBadge

                Spacer(minLength: 8)

                if let progress = stageProgressText {
                    Text(progress)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.phoneLavenderInk)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(Theme.phoneLavender.opacity(0.14), in: Capsule())
                        .accessibilityIdentifier("stageTrainingProgress")
                }
            }
            .padding(.horizontal, 2)
            .padding(.top, 8)

            Text(sharedLocalized("workout.elapsed"))
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(Theme.phoneSecondaryText)
                .padding(.top, 22)

            Text(formattedWorkoutTime(elapsedSeconds))
                .font(.system(size: 54, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.workoutTime)
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
                .accessibilityIdentifier("workoutTotalTime")

            cadenceSummaryCard
                .padding(.top, 18)
        }
        .frame(maxWidth: .infinity)
    }

    private var statusBadge: some View {
        let isPlaying = session.state == .playing
        let title = sharedLocalized(isPlaying ? "workout.status_playing" : "workout.status_paused")
        let color = isPlaying ? Theme.accent : Theme.phoneCoral

        return HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)

            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(isPlaying ? Theme.phoneMintInk : Theme.phoneCoralInk)
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(color.opacity(0.13), in: Capsule())
    }

    private var stageProgressText: String? {
        guard let snapshot = session.executionSnapshot,
              snapshot.mode == .stageTraining,
              !snapshot.stages.isEmpty else {
            return nil
        }
        let index = min(session.activeStageIndex, snapshot.stages.count - 1)
        return sharedFormat("workout.stage_sequence", index + 1, snapshot.stages.count)
    }

    private var cadenceSummaryCard: some View {
        HStack(spacing: 12) {
            TickyLineIconView(kind: .metronome, size: 22, color: Theme.onAccent, lineWidth: 1.8)
                .frame(width: 42, height: 42)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("workoutAppIcon")

            VStack(alignment: .leading, spacing: 3) {
                Text(phoneLocalized("phone.home.current_cadence"))
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(Theme.phoneSecondaryText)

                workoutCadenceDisplay(fontSize: 34)
            }

            Spacer(minLength: 6)

            cadenceSignal
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.phoneSurface, in: RoundedRectangle(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .stroke(Theme.phoneBorder, lineWidth: 1)
        }
    }

    private var cadenceSignal: some View {
        HStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array([8, 14, 20, 14].enumerated()), id: \.offset) { _, height in
                    Capsule()
                        .fill(Theme.accent.opacity(0.7))
                        .frame(width: 3, height: CGFloat(height))
                }
            }
            .frame(height: 20, alignment: .bottom)

            Text(phoneLocalized("phone.home.stable"))
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.phoneMintInk)
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(Theme.accent.opacity(0.12), in: Capsule())
    }

    private func workoutCadenceDisplay(fontSize: CGFloat) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 5) {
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

            Text(sharedLocalized("common.spm"))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.phoneSecondaryText)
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
                Text(sharedLocalized("health.watch_connection_lost"))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.orange)
            } else if workoutRuntime.shouldShowWatchMetricsHint {
                Text(sharedLocalized("health.connect_watch_for_live_data"))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.52))
            }
        }
    }

    private var pausedCadenceAdjustment: some View {
        VStack(spacing: 10) {
            HStack {
                Text(isStageTraining ? phoneLocalized("phone.workout.adjust_stage_bpm") : phoneLocalized("phone.workout.adjust_fixed_bpm"))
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
                    .accessibilityLabel(
                        isStageTraining
                            ? "\(session.bpm.value)"
                            : "\(session.bpm.value) spm"
                    )
                    .accessibilityIdentifier(
                        isStageTraining ? "stageTrainingAdjustedBPMValue" : "workoutBPMValue"
                    )
            }

            HStack(spacing: 16) {
                cadenceButton(
                    icon: .minus,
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
                    icon: .plus,
                    identifier: isStageTraining
                        ? "stageTrainingBPMIncreaseButton"
                        : "workoutBPMIncreaseButton",
                    target: session.bpm.value + 1
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Theme.phoneSurface, in: RoundedRectangle(cornerRadius: 18))
        .padding(.bottom, 8)
    }

    private var controls: some View {
        HStack(spacing: 42) {
            Spacer()

            controlButton(
                title: session.state == .playing ? sharedLocalized("workout.pause") : sharedLocalized("workout.resume"),
                icon: session.state == .playing ? .pause : .play,
                identifier: controlIdentifier(
                    fixed: session.state == .playing ? "pauseButton" : "resumeButton",
                    stage: session.state == .playing
                        ? "stageTrainingPauseButton"
                        : "stageTrainingResumeButton"
                ),
                isPrimary: true,
                action: togglePlayback
            )

            controlButton(
                title: sharedLocalized("workout.end"),
                icon: .stop,
                identifier: controlIdentifier(
                    fixed: "endButton",
                    stage: "stageTrainingEndButton"
                ),
                isPrimary: false,
                action: { workoutCoordinator.requestEnd() }
            )

            Spacer()
        }
    }

    private func controlButton(
        title: String,
        icon: TickyLineIcon,
        identifier: String,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let fill = isPrimary ? Theme.phoneText : Theme.phoneSurface
        let foreground = isPrimary ? Color.white : Theme.phoneText

        return Button(action: action) {
            VStack(spacing: 7) {
                TickyLineIconView(kind: icon, size: 23, color: foreground, lineWidth: 1.9)
                    .frame(width: 58, height: 58)
                    .background(fill, in: Circle())
                    .overlay {
                        Circle()
                            .stroke(
                                isPrimary ? Theme.accent.opacity(0.65) : Theme.phoneBorder,
                                lineWidth: isPrimary ? 2 : 1.5
                            )
                    }

                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.68))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func controlIdentifier(fixed: String, stage: String) -> String {
        isStageTraining ? stage : fixed
    }

    private func cadenceButton(
        icon: TickyLineIcon,
        identifier: String,
        target: Int
    ) -> some View {
        Button {
            setWorkoutBPM(target)
        } label: {
            TickyLineIconView(kind: icon, size: 15, color: Theme.onAccent)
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
            sharedLocalized("workout.stage_training_completed")
        case .singleStageTimerCompleted:
            phoneLocalized("phone.workout.timer_completed")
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

    @State private var selectedMinutes: Int
    @State private var isTimerEnabled: Bool
    @State private var scrollPosition: Int?

    private let quickMinutes = [10, 15, 30, 45, 60]

    init(session: MetronomeSession, isPresented: Binding<Bool>) {
        self.session = session
        _isPresented = isPresented
        let initialMinutes = session.singleStageTimer.minutes ?? 15
        _selectedMinutes = State(initialValue: initialMinutes)
        _isTimerEnabled = State(initialValue: session.singleStageTimer != .off)
        _scrollPosition = State(initialValue: initialMinutes)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(phoneLocalized("phone.timer.title"))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneSecondaryText)

                Spacer()

                Button {
                    isPresented = false
                } label: {
                    TickyLineIconView(kind: .close, size: 15, color: Theme.phoneText)
                        .frame(width: 36, height: 36)
                        .overlay {
                            Circle()
                                .stroke(Theme.phoneBorder, lineWidth: 1.5)
                        }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.phoneText)
                .accessibilityLabel(phoneLocalized("phone.timer.close_accessibility"))
                .accessibilityIdentifier("sessionTimerCloseButton")
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)

            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(isTimerEnabled ? "\(selectedMinutes)" : "--")
                    .font(.system(size: 68, weight: .bold, design: .rounded))
                    .foregroundStyle(
                        isTimerEnabled ? Theme.phoneText : Theme.phoneSecondaryText
                    )
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .accessibilityIdentifier("sessionTimerCustomMinutes")

                Text(phoneLocalized("phone.timer.minutes_unit"))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneSecondaryText)
                    .padding(.bottom, 10)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 10)

            HStack(spacing: 8) {
                ForEach(quickMinutes, id: \.self) { minutes in
                    Button {
                        select(minutes)
                    } label: {
                        Text(verbatim: "\(minutes)")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .foregroundStyle(
                                isTimerEnabled && selectedMinutes == minutes
                                    ? Theme.onAccent
                                    : Theme.phoneText.opacity(0.72)
                            )
                            .background(
                                isTimerEnabled && selectedMinutes == minutes
                                    ? Theme.accent
                                    : Theme.phoneSurfaceRaised,
                                in: Capsule()
                            )
                            .overlay {
                                Capsule()
                                    .stroke(
                                        isTimerEnabled && selectedMinutes == minutes
                                            ? Theme.accent
                                            : Theme.phoneBorder,
                                        lineWidth: 1.5
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sessionTimerOption\(minutes)")
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)

            timerRuler
                .padding(.top, 24)

            Spacer(minLength: 16)

            HStack(spacing: 12) {
                Button {
                    isTimerEnabled = false
                } label: {
                    HStack(spacing: 7) {
                        TickyLineIconView(kind: .timer, size: 15)
                        Text(phoneLocalized("phone.timer.none"))
                    }
                }
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(
                    isTimerEnabled ? Theme.phoneSecondaryText : Theme.accent
                )
                .frame(height: 46)
                .padding(.horizontal, 18)
                .overlay {
                    Capsule()
                        .stroke(
                            isTimerEnabled ? Theme.phoneBorder : Theme.accent,
                            lineWidth: 1.5
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sessionTimerOptionOff")

                Button {
                    applySelection()
                } label: {
                    Text(isTimerEnabled ? phoneFormat("phone.timer.use_minutes", selectedMinutes) : phoneLocalized("phone.timer.disable"))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.onAccent)
                .background(Theme.accent, in: Capsule())
                .accessibilityIdentifier("sessionTimerCustomApplyButton")
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Theme.phoneBackground)
        .tint(Theme.accent)
        .preferredColorScheme(.light)
        .presentationDetents([.height(450), .large])
        .presentationDragIndicator(.visible)
        .onChange(of: scrollPosition) { _, newValue in
            guard let newValue, newValue != selectedMinutes else { return }
            selectedMinutes = newValue
            isTimerEnabled = true
        }
        .onChange(of: selectedMinutes) { _, newValue in
            guard scrollPosition != newValue else { return }
            scrollPosition = newValue
        }
    }

    private var timerRuler: some View {
        GeometryReader { proxy in
            ZStack {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(1...180, id: \.self) { minute in
                            Button {
                                select(minute)
                            } label: {
                                VStack(spacing: 5) {
                                    RoundedRectangle(cornerRadius: 0.5)
                                        .fill(
                                            minute == selectedMinutes
                                                ? Theme.accent
                                                : Theme.phoneText.opacity(
                                                    minute.isMultiple(of: 10) ? 0.42 : 0.2
                                                )
                                        )
                                        .frame(
                                            width: minute == selectedMinutes ? 2 : 1,
                                            height: minute.isMultiple(of: 10) ? 22 : 12
                                        )

                                    if minute.isMultiple(of: 10) {
                                        Text(verbatim: "\(minute)")
                                            .font(.system(size: 10, weight: .medium, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(
                                                minute == selectedMinutes
                                                    ? Theme.accent
                                                    : Theme.phoneSecondaryText
                                            )
                                    } else {
                                        Color.clear.frame(height: 12)
                                    }
                                }
                                .frame(width: 22, height: 44)
                            }
                            .buttonStyle(.plain)
                            .id(minute)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $scrollPosition, anchor: .center)
                .contentMargins(
                    .horizontal,
                    max(0, (proxy.size.width - 22) / 2),
                    for: .scrollContent
                )
                .frame(height: 50)

                Rectangle()
                    .fill(isTimerEnabled ? Theme.accent : Theme.phoneBorder)
                    .frame(width: 1.5, height: 34)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: 50)
    }

    private func select(_ minutes: Int) {
        selectedMinutes = minutes
        isTimerEnabled = true
        scrollPosition = minutes
    }

    private func applySelection() {
        if isTimerEnabled {
            guard let timer = SingleStageSessionTimer(customMinutes: selectedMinutes),
                  session.setSingleStageTimer(timer) else {
                return
            }
        } else {
            session.setSingleStageTimer(.off)
        }
        isPresented = false
    }
}
