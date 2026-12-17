import Foundation
import SwiftUI
import TickyCore
import TickyLocalization

enum WatchLocalization {
    static func text(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: Bundle.main)
    }

    static func format(_ key: String.LocalizationValue, _ arguments: CVarArg...) -> String {
        TickyLocalization.format(
            String(localized: key, bundle: Bundle.main),
            arguments: arguments
        )
    }

    static func sharedText(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: TickyLocalization.bundle)
    }

    static func sharedFormat(_ key: String.LocalizationValue, _ arguments: CVarArg...) -> String {
        TickyLocalization.format(
            String(localized: key, bundle: TickyLocalization.bundle),
            arguments: arguments
        )
    }
}

private enum WatchTwoPage: Int {
    case first = 0
    case second = 1
}

struct MetronomeView: View {
    let session: MetronomeSession
    let workoutRuntime: V3WorkoutRuntime
    let workoutCoordinator: SharedWorkoutSessionCoordinator
    @State private var standbyPage = WatchTwoPage.first
    @State private var workoutPage = WatchTwoPage.first
    @State private var countdownSeconds: Int? = nil
    @State private var countdownRemaining: TimeInterval? = nil
    @State private var showingSessionTimer = false
    @State private var showingSavedToast = false

    private let runningPresetSummary: [(minutes: Int, bpm: Int)] = [
        (minutes: 10, bpm: 170),
        (minutes: 30, bpm: 180),
        (minutes: 10, bpm: 170),
    ]

    private var crownBPM: Binding<Double> {
        Binding(
            get: {
                Double(min(BPM.maximum, max(BPM.fixedCadenceMinimum, session.bpm.value)))
            },
            set: { newValue in
                guard crownAdjustmentEnabled else { return }
                let value = Int(newValue.rounded())
                if session.state == .paused {
                    guard let bpm = BPM(value) else { return }
                    workoutCoordinator.adjustPausedBPM(bpm)
                } else {
                    session.setBPMFromDigitalCrown(value)
                }
            }
        )
    }

    private var crownAdjustmentEnabled: Bool {
        guard session.error == nil, countdownSeconds == nil,
              session.completionDecision == nil,
              session.workoutMode == .fixedCadence else {
            return false
        }

        switch session.state {
        case .idle:
            return standbyPage == .first
        case .playing:
            return false
        case .paused:
            return workoutPage == .second
        }
    }

    private var isStageTraining: Bool {
        session.workoutMode == .stageTraining
    }

    private var stageTrainingBinding: Binding<Bool> {
        Binding(
            get: { isStageTraining },
            set: { enabled in
                if enabled {
                    let stages = session.stageTrainingStages.isEmpty
                        ? runningPresetStages
                        : session.stageTrainingStages
                    _ = session.configureStageTraining(stages)
                } else {
                    _ = session.configureFixedCadence(
                        bpm: session.fixedCadenceConfiguration.bpm,
                        singleStageTimer: session.fixedCadenceConfiguration.singleStageTimer
                    )
                }
            }
        )
    }

    private var runningPresetStages: [WorkoutStage] {
        runningPresetSummary.compactMap { preset in
            guard let bpm = BPM(preset.bpm) else { return nil }
            return WorkoutStage(minutes: preset.minutes, bpm: bpm)
        }
    }

    private var fixedTimerTitle: String {
        timerTitle(session.fixedCadenceConfiguration.singleStageTimer)
    }

    private var canStartWorkout: Bool {
        guard session.state == .idle, session.error == nil else { return false }
        if isStageTraining {
            return (2...5).contains(session.stageTrainingStages.count)
        }
        return session.fixedCadenceConfiguration.bpm.isValidFixedCadence
    }

    var body: some View {
        AdaptiveLayoutReader(referenceWidth: 184) { adapt in
            ZStack {
                Theme.background.ignoresSafeArea()
                content(adapt: adapt)

                if let toastMessage = workoutRuntime.toastMessage {
                    Text(toastMessage)
                        .font(.system(size: adapt(12), weight: .semibold, design: .rounded))
                        .padding(.horizontal, adapt(10))
                        .padding(.vertical, adapt(5))
                        .background(Color.black.opacity(0.88), in: Capsule())
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, adapt(14))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        .accessibilityIdentifier("healthWritebackToast")
                } else if showingSavedToast {
                    Text(WatchLocalization.sharedText("workout.saved_toast"))
                        .font(.system(size: adapt(12), weight: .semibold, design: .rounded))
                        .padding(.horizontal, adapt(10))
                        .padding(.vertical, adapt(5))
                        .background(Color.black.opacity(0.88), in: Capsule())
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, adapt(14))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        .accessibilityIdentifier("workoutSavedToast")
                }
            }
        }
        .focusable(crownAdjustmentEnabled)
        .digitalCrownRotation(
            crownBPM,
            from: Double(BPM.fixedCadenceMinimum),
            through: Double(BPM.maximum),
            by: 1,
            sensitivity: .low,
            isContinuous: false,
            isHapticFeedbackEnabled: crownAdjustmentEnabled
        )
        .task(id: session.state) {
            guard session.state == .playing else { return }

            while !Task.isCancelled, session.state == .playing {
                workoutCoordinator.refresh()
                await workoutRuntime.refreshMetrics()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .task(id: workoutCoordinator.countdownDeadline) {
            guard let deadline = workoutCoordinator.countdownDeadline else {
                countdownSeconds = nil
                countdownRemaining = nil
                return
            }

            while !Task.isCancelled {
                let remaining = deadline.timeIntervalSinceNow
                guard remaining > 0 else {
                    countdownSeconds = nil
                    countdownRemaining = nil
                    _ = workoutCoordinator.finishCountdown()
                    return
                }

                countdownRemaining = remaining
                countdownSeconds = max(1, Int(ceil(remaining)))
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        .onChange(of: session.state) { oldState, newState in
            if newState == .playing {
                workoutPage = .first
                withAnimation(.easeOut(duration: 0.18)) {
                    showingSavedToast = false
                }
            } else if newState == .idle {
                workoutPage = .first
                if oldState != .idle, session.error == nil {
                    showSavedToast()
                }
            }
        }
        .confirmationDialog(
            WatchLocalization.sharedText("workout.end_confirmation_title"),
            isPresented: Binding(
                get: { workoutCoordinator.isEndConfirmationPresented },
                set: { if !$0 { workoutCoordinator.cancelEnd() } }
            ),
            titleVisibility: .visible
        ) {
            Button(WatchLocalization.sharedText("workout.end_and_save"), role: .destructive, action: endWorkout)
            Button(WatchLocalization.sharedText("common.cancel"), role: .cancel) {}
        }
        .sheet(isPresented: $showingSessionTimer) {
            WatchSessionTimerSelectionView(
                session: session,
                isPresented: $showingSessionTimer
            )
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
              let bpm = BPM(180),
              session.configureFixedCadence(bpm: bpm, singleStageTimer: .off),
              let snapshot = session.makeExecutionSnapshot() else { return }

        _ = workoutCoordinator.beginWatchWorkout(using: snapshot)
        guard scene == "paused" else { return }
        for _ in 0..<200 where session.state != .playing {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard session.state == .playing else { return }
        workoutCoordinator.pause()
        try? await Task.sleep(for: .milliseconds(300))
        withAnimation(.easeOut(duration: 0.18)) {
            workoutPage = .second
        }
    }
    #endif

    @ViewBuilder
    private func content(adapt: AdaptiveLayout) -> some View {
        if let countdownRemaining {
            countdownView(remaining: countdownRemaining, adapt: adapt)
        } else if let decision = session.completionDecision {
            completionDecisionView(decision, adapt: adapt)
        } else if let error = session.error {
            playbackErrorView(error, adapt: adapt)
        } else if session.state == .idle {
            standbyView(adapt: adapt)
        } else {
            workoutView(adapt: adapt)
        }
    }

    private func standbyView(adapt: AdaptiveLayout) -> some View {
        WatchTwoPagePager(page: $standbyPage) {
            runningPage(adapt: adapt)
        } second: {
            settingsPage(adapt: adapt)
        }
    }

    private func runningPage(adapt: AdaptiveLayout) -> some View {
        VStack(spacing: adapt(5)) {
            Spacer(minLength: 0)

            if isStageTraining {
                Text(WatchLocalization.sharedText("stage.training_title"))
                    .font(.system(size: adapt(17), weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.accent)
                    .accessibilityIdentifier("stageTrainingStandbyTitle")

                HStack(alignment: .lastTextBaseline, spacing: adapt(4)) {
                    Text(session.bpm.value, format: .number)
                        .font(.system(size: adapt(43), weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .allowsTightening(true)
                        .layoutPriority(1)
                    Text(WatchLocalization.sharedText("common.spm"))
                        .font(.system(size: adapt(11), design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .layoutPriority(2)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("stageTrainingFirstBPM")
            } else {
                HStack(alignment: .lastTextBaseline, spacing: adapt(4)) {
                    Text(session.bpm.value, format: .number)
                        .font(.system(size: adapt(55), weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .allowsTightening(true)
                        .layoutPriority(1)
                        .accessibilityIdentifier("bpmValue")
                    Text(WatchLocalization.sharedText("common.spm"))
                        .font(.system(size: adapt(11), design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .layoutPriority(2)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .frame(maxWidth: .infinity)

                Text(WatchLocalization.text("watch.crown_to_adjust"))
                    .font(.system(size: adapt(10), design: .rounded))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: adapt(12))

            capsuleButton(
                title: WatchLocalization.text("watch.start"),
                systemImage: "play.fill",
                background: Theme.accent,
                foreground: Theme.onAccent,
                height: adapt(44),
                fontSize: adapt(16),
                action: beginCountdown
            )
            .disabled(!canStartWorkout)
            .accessibilityIdentifier("startButton")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, adapt(10))
        .padding(.top, adapt(4))
        .padding(.bottom, adapt(22))
        .accessibilityIdentifier("standbyRunningPage")
    }

    private func settingsPage(adapt: AdaptiveLayout) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: adapt(10)) {
                Toggle(isOn: stageTrainingBinding) {
                    Label(WatchLocalization.sharedText("stage.training_title"), systemImage: "figure.run")
                        .font(.system(size: adapt(15), weight: .semibold, design: .rounded))
                }
                .tint(Theme.accent)
                .accessibilityIdentifier("stageTrainingToggle")

                if isStageTraining {
                    VStack(alignment: .leading, spacing: adapt(4)) {
                        HStack {
                            Text(WatchLocalization.sharedText("stage.running_preset"))
                                .font(.system(size: adapt(14), weight: .semibold, design: .rounded))
                            Spacer(minLength: 0)
                            Text(WatchLocalization.text("watch.read_only"))
                                .font(.system(size: adapt(11), design: .rounded))
                                .foregroundStyle(.secondary)
                        }

                        ForEach(0..<runningPresetSummary.count, id: \.self) { index in
                            let preset = runningPresetSummary[index]
                            HStack(spacing: adapt(4)) {
                                Text(WatchLocalization.format("watch.stage_number", index + 1))
                                Spacer(minLength: 0)
                                Text(WatchLocalization.format("watch.stage_preset_summary", preset.minutes, preset.bpm))
                            }
                            .font(.system(size: adapt(12), design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        }
                    }
                    .padding(.vertical, adapt(3))
                    .accessibilityIdentifier("runningPresetSummary")
                }

                Button {
                    showingSessionTimer = true
                } label: {
                    HStack(spacing: adapt(5)) {
                        Image(systemName: "timer")
                        VStack(alignment: .leading, spacing: adapt(1)) {
                            Text(WatchLocalization.text("watch.single_stage_timer"))
                                .font(.system(size: adapt(15), weight: .semibold, design: .rounded))
                            Text(isStageTraining ? WatchLocalization.text("watch.stage_timer_disabled_hint") : fixedTimerTitle)
                                .font(.system(size: adapt(11), design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: adapt(11), weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isStageTraining)
                .opacity(isStageTraining ? 0.55 : 1)
                .accessibilityIdentifier("singleStageTimerEntry")

                if isStageTraining {
                    Text(WatchLocalization.text("watch.edit_stages_on_phone"))
                        .font(.system(size: adapt(11), design: .rounded))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("editStagesOnPhoneHint")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, adapt(9))
            .padding(.top, adapt(4))
            .padding(.bottom, adapt(23))
        }
        .accessibilityIdentifier("standbySettingsPage")
    }

    private func workoutView(adapt: AdaptiveLayout) -> some View {
        WatchTwoPagePager(page: $workoutPage) {
            workoutDataPage(adapt: adapt)
        } second: {
            workoutControlPage(adapt: adapt)
        }
    }

    private func workoutDataPage(adapt: AdaptiveLayout) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            VStack(spacing: adapt(2)) {
                HStack(spacing: adapt(3)) {
                    Circle()
                        .fill(workoutStatusTint)
                        .frame(width: adapt(7), height: adapt(7))

                    Text(workoutStatusText)
                        .font(.system(size: adapt(13), weight: .semibold, design: .rounded))
                }
                .foregroundStyle(workoutStatusTint)
                .frame(maxWidth: .infinity, alignment: .center)

                Text(formattedDuration(screenshotFixedElapsed ?? session.executionDurationSeconds))
                    .font(.system(size: adapt(40), weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.workoutTime)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                    .accessibilityIdentifier("workoutDuration")

                V3WatchWorkoutMetricsView(
                    presentation: workoutRuntime.metricsPresentation,
                    adapt: adapt
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, adapt(7))
            .padding(.top, adapt(6))
            .padding(.bottom, adapt(14))
        }
        .accessibilityIdentifier("workoutDataPage")
    }

    private func workoutControlPage(adapt: AdaptiveLayout) -> some View {
        VStack(spacing: adapt(2)) {
            HStack(spacing: adapt(4)) {
                Circle()
                    .fill(workoutStatusTint)
                    .frame(width: adapt(7), height: adapt(7))

                Text(workoutStatusText)
                    .lineLimit(1)
            }
            .font(.system(size: adapt(13), weight: .bold, design: .rounded))
            .foregroundStyle(workoutStatusTint)
            .padding(.horizontal, adapt(10))
            .frame(height: adapt(28))
            .background(workoutStatusTint.opacity(0.15), in: Capsule())

            Spacer(minLength: 0)

            HStack(alignment: .lastTextBaseline, spacing: adapt(3)) {
                Text(session.bpm.value, format: .number)
                    .font(.system(size: adapt(42), weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                    .allowsTightening(true)
                    .layoutPriority(1)
                    .accessibilityIdentifier("workoutCurrentSPM")
                Text(WatchLocalization.sharedText("common.spm"))
                    .font(.system(size: adapt(13), design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(2)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: .infinity)

            Text(crownHint)
                .font(.system(size: adapt(12), design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            HStack(spacing: adapt(24)) {
                circularWorkoutControlButton(
                    title: session.state == .playing
                        ? WatchLocalization.sharedText("workout.pause")
                        : WatchLocalization.sharedText("workout.resume"),
                    systemImage: session.state == .playing ? "pause.fill" : "play.fill",
                    background: Theme.accent,
                    foreground: Theme.onAccent,
                    diameter: adapt(36),
                    fontSize: adapt(17),
                    action: togglePlayback
                )
                .accessibilityIdentifier(
                    session.state == .playing ? "pauseButton" : "resumeButton"
                )

                circularWorkoutControlButton(
                    title: WatchLocalization.sharedText("workout.end"),
                    systemImage: "stop.fill",
                    background: Theme.secondaryButton,
                    foreground: Theme.onSecondaryButton,
                    diameter: adapt(34),
                    fontSize: adapt(15),
                    action: workoutCoordinator.requestEnd
                )
                .accessibilityIdentifier("endButton")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, adapt(7))
        .padding(.top, adapt(3))
        .padding(.bottom, adapt(14))
        .accessibilityIdentifier("workoutControlPage")
    }

    private var workoutStatusText: String {
        session.state == .playing
            ? WatchLocalization.text("watch.status_playing")
            : WatchLocalization.text("watch.status_paused")
    }

    private var workoutStatusTint: Color {
        session.state == .playing ? Theme.accent : Theme.phoneCoral
    }

    private var crownHint: String {
        if session.state == .playing {
            return WatchLocalization.text("watch.pause_to_adjust_cadence")
        }
        if isStageTraining {
            return WatchLocalization.text("watch.stage_cadence_on_phone")
        }
        return WatchLocalization.text("watch.crown_to_adjust_cadence")
    }

    private func countdownView(remaining: TimeInterval, adapt: AdaptiveLayout) -> some View {
        let displaySeconds = max(1, Int(ceil(remaining)))
        let progress = CGFloat(max(0, min(1, remaining / 3)))

        return VStack {
            Spacer(minLength: 0)

            ZStack {
                Circle()
                    .stroke(Theme.secondaryButton, lineWidth: adapt(7))
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: adapt(7), lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.15), value: progress)
                Text(displaySeconds, format: .number)
                    .font(.system(size: adapt(52), weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
            }
            .frame(width: adapt(112), height: adapt(112))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(WatchLocalization.sharedFormat("workout.countdown_accessibility", displaySeconds)))

            Spacer(minLength: 0)
        }
        .padding(.horizontal, adapt(12))
        .allowsHitTesting(false)
        .accessibilityIdentifier("workoutCountdown")
    }

    private func completionDecisionView(
        _ decision: WorkoutCompletionDecision,
        adapt: AdaptiveLayout
    ) -> some View {
        VStack(spacing: adapt(7)) {
            Spacer(minLength: 0)

            Text(decisionTitle(for: decision.reason))
                .font(.system(size: adapt(17), weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("completionDecisionTitle")

            Text(WatchLocalization.sharedText("workout.continue_confirmation_title"))
                .font(.system(size: adapt(11), design: .rounded))
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            capsuleButton(
                title: WatchLocalization.sharedText("workout.continue"),
                systemImage: "play.fill",
                background: Theme.accent,
                foreground: Theme.onAccent,
                height: adapt(42),
                fontSize: adapt(14),
                action: { resolveCompletion(.continueWorkout) }
            )
            .accessibilityIdentifier("completionContinueButton")

            capsuleButton(
                title: WatchLocalization.sharedText("workout.end_and_save"),
                systemImage: "stop.fill",
                background: Theme.secondaryButton,
                foreground: Theme.onSecondaryButton,
                height: adapt(38),
                fontSize: adapt(12),
                action: { resolveCompletion(.finishAndSave) }
            )
            .accessibilityIdentifier("completionFinishButton")
        }
        .padding(.horizontal, adapt(12))
        .padding(.top, adapt(9))
        .padding(.bottom, adapt(8))
        .accessibilityIdentifier("workoutCompletionDecision")
    }

    private func decisionTitle(for reason: WorkoutCompletionReason) -> String {
        switch reason {
        case .stageTrainingCompleted:
            WatchLocalization.sharedText("workout.stage_training_completed")
        case .singleStageTimerCompleted:
            WatchLocalization.text("watch.single_stage_timer_completed")
        }
    }

    private func playbackErrorView(
        _ error: MetronomeSessionError,
        adapt: AdaptiveLayout
    ) -> some View {
        let message = error == .audioRouteUnavailable
            ? WatchLocalization.sharedText("audio.connect_headphones")
            : WatchLocalization.text("watch.audio_playback_failed")

        return VStack(spacing: adapt(9)) {
            Spacer(minLength: 0)

            Text(message)
                .font(.system(size: adapt(18), weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .accessibilityIdentifier(
                    error == .audioRouteUnavailable
                        ? "audioRouteError"
                        : "audioPlaybackError"
                )

            if error == .audioPlaybackFailed,
               let diagnostic = session.audioPlaybackFailureDiagnostic {
                Text(diagnostic)
                    .font(.system(size: adapt(8), design: .monospaced))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(5)
                    .minimumScaleFactor(0.55)
                    .accessibilityIdentifier("audioPlaybackDiagnostic")
            }

            Spacer(minLength: 0)

            capsuleButton(
                title: WatchLocalization.sharedText("common.retry"),
                systemImage: "arrow.clockwise",
                background: Theme.accent,
                foreground: Theme.onAccent,
                height: adapt(42),
                fontSize: adapt(15),
                action: retryWorkout
            )
            .accessibilityIdentifier("retryButton")

            Button(WatchLocalization.sharedText("common.back")) {
                session.dismissError()
            }
            .font(.system(size: adapt(13), weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("returnButton")
        }
        .padding(.horizontal, adapt(12))
        .padding(.vertical, adapt(5))
    }

    private func circularWorkoutControlButton(
        title: String,
        systemImage: String,
        background: Color,
        foreground: Color,
        diameter: CGFloat,
        fontSize: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: fontSize, weight: .bold))
                .foregroundStyle(foreground)
                .frame(width: diameter, height: diameter)
                .background(background, in: Circle())
                .frame(width: max(44, diameter), height: max(44, diameter))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func capsuleButton(
        title: String,
        systemImage: String,
        background: Color,
        foreground: Color,
        height: CGFloat,
        fontSize: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                Text(title)
            }
            .font(.system(size: fontSize, weight: .semibold, design: .rounded))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(background, in: Capsule())
        }
        .buttonStyle(.plain)
        .frame(height: height)
    }

    private func beginCountdown() {
        guard countdownSeconds == nil,
              canStartWorkout,
              let snapshot = session.makeExecutionSnapshot() else {
            return
        }

        withAnimation(.easeOut(duration: 0.18)) {
            showingSavedToast = false
        }
        Task { @MainActor in
            await workoutRuntime.prepareForWorkout()
            guard countdownSeconds == nil,
                  workoutCoordinator.countdownDeadline == nil,
                  session.state == .idle,
                  session.error == nil else {
                return
            }
            _ = workoutCoordinator.beginWatchWorkout(using: snapshot)
        }
    }

    private func togglePlayback() {
        guard session.completionDecision == nil else { return }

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

    private func retryWorkout() {
        session.dismissError()
        beginCountdown()
    }

    private func showSavedToast() {
        withAnimation(.easeOut(duration: 0.18)) {
            showingSavedToast = true
        }

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.easeIn(duration: 0.18)) {
                showingSavedToast = false
            }
        }
    }

    private func timerTitle(_ timer: SingleStageSessionTimer) -> String {
        switch timer {
        case .off:
            WatchLocalization.sharedText("timer.off")
        case .minutes(let minutes):
            WatchLocalization.sharedFormat("timer.minutes", minutes)
        }
    }

    private var screenshotFixedElapsed: TimeInterval? {
        #if DEBUG
        TickyScreenshotScene.fixedElapsed
        #else
        nil
        #endif
    }

    private func formattedDuration(_ seconds: TimeInterval) -> String {
        let totalSeconds = max(0, Int(seconds.rounded(.down)))
        if totalSeconds >= 3600 {
            return String(
                format: "%02d:%02d:%02d",
                totalSeconds / 3600,
                (totalSeconds % 3600) / 60,
                totalSeconds % 60
            )
        }
        return String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}

private struct WatchTwoPagePager<First: View, Second: View>: View {
    @Binding var page: WatchTwoPage
    private let first: First
    private let second: Second

    init(
        page: Binding<WatchTwoPage>,
        @ViewBuilder first: () -> First,
        @ViewBuilder second: () -> Second
    ) {
        _page = page
        self.first = first()
        self.second = second()
    }

    var body: some View {
        GeometryReader { geometry in
            Color.clear
                .frame(width: geometry.size.width, height: geometry.size.height)
                .overlay(alignment: .leading) {
                    HStack(spacing: 0) {
                        first
                            .frame(width: geometry.size.width, height: geometry.size.height)
                        second
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                    .offset(x: -CGFloat(page.rawValue) * geometry.size.width)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 18)
                            .onEnded { value in
                                guard abs(value.translation.width) > abs(value.translation.height),
                                      abs(value.translation.width) > 24 else {
                                    return
                                }

                                let targetRawValue = value.translation.width < 0
                                    ? min(page.rawValue + 1, WatchTwoPage.second.rawValue)
                                    : max(page.rawValue - 1, WatchTwoPage.first.rawValue)
                                guard let target = WatchTwoPage(rawValue: targetRawValue),
                                      target != page else {
                                    return
                                }
                                withAnimation(.easeOut(duration: 0.18)) {
                                    page = target
                                }
                            }
                    )
                }
                .overlay(alignment: .bottom) {
                    HStack(spacing: 5) {
                        ForEach(0..<2, id: \.self) { index in
                            Circle()
                                .fill(index == page.rawValue ? Theme.accent : Color.white.opacity(0.28))
                                .frame(width: 6, height: 6)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, 3)
                    .allowsHitTesting(false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(WatchLocalization.format("watch.page_accessibility", page.rawValue + 1, 2)))
                }
            .clipped()
        }
    }
}

private struct WatchSessionTimerSelectionView: View {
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
                Section(WatchLocalization.text("watch.single_stage_timer")) {
                    timerOptionButton(.off)
                    ForEach(SingleStageSessionTimer.presets, id: \.self) { timer in
                        timerOptionButton(timer)
                    }
                }

                Section(WatchLocalization.text("watch.custom")) {
                    Stepper(WatchLocalization.sharedFormat("timer.minutes", customMinutes), value: $customMinutes, in: 1...180)
                        .accessibilityIdentifier("sessionTimerCustomMinutes")
                    Button(WatchLocalization.format("watch.use_custom_minutes", customMinutes)) {
                        guard let timer = SingleStageSessionTimer(customMinutes: customMinutes),
                              session.setSingleStageTimer(timer) else {
                            return
                        }
                        isPresented = false
                    }
                    .accessibilityIdentifier("sessionTimerCustomApplyButton")
                }
            }
            .navigationTitle(WatchLocalization.text("watch.single_stage_timer"))
        }
    }

    private func timerOptionButton(_ timer: SingleStageSessionTimer) -> some View {
        Button {
            guard session.setSingleStageTimer(timer) else { return }
            isPresented = false
        } label: {
            HStack {
                Text(timerTitle(timer))
                Spacer()
                if session.singleStageTimer == timer {
                    Image(systemName: "checkmark")
                }
            }
        }
        .accessibilityIdentifier(timerAccessibilityIdentifier(timer))
    }

    private func timerTitle(_ timer: SingleStageSessionTimer) -> String {
        switch timer {
        case .off:
            WatchLocalization.sharedText("timer.off")
        case .minutes(let minutes):
            WatchLocalization.sharedFormat("timer.minutes", minutes)
        }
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
