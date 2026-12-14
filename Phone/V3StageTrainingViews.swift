import Foundation
import SwiftUI
import TickyCore

// MARK: - Configuration

struct V3StageTrainingStage: Identifiable, Equatable {
    let id: UUID
    var minutes: Int
    var bpm: BPM

    init(id: UUID = UUID(), minutes: Int, bpm: BPM) {
        self.id = id
        self.minutes = Self.clampMinutes(minutes)
        self.bpm = Self.clampBPM(bpm)
    }

    static let defaults: [V3StageTrainingStage] = [
        V3StageTrainingStage(minutes: 10, bpm: BPM(170)!),
        V3StageTrainingStage(minutes: 30, bpm: BPM(180)!),
    ]

    static let runningPreset: [V3StageTrainingStage] = [
        V3StageTrainingStage(minutes: 10, bpm: BPM(170)!),
        V3StageTrainingStage(minutes: 30, bpm: BPM(180)!),
        V3StageTrainingStage(minutes: 10, bpm: BPM(170)!),
    ]

    private static func clampMinutes(_ value: Int) -> Int {
        min(max(value, 1), 120)
    }

    private static func clampBPM(_ value: BPM) -> BPM {
        let clamped = min(max(value.value, BPM.minimum), BPM.maximum)
        return BPM(clamped) ?? value
    }
}

struct V3StageTrainingSummary: Equatable {
    let stageCount: Int
    let totalMinutes: Int
    let bpm: BPM?

    var text: String {
        "\(stageCount) 个阶段 · 共 \(totalMinutes) 分钟"
    }
}

struct V3StageTrainingConfiguration: Equatable {
    var isEnabled: Bool
    var stages: [V3StageTrainingStage]

    init(
        isEnabled: Bool = false,
        stages: [V3StageTrainingStage] = []
    ) {
        self.isEnabled = isEnabled
        self.stages = stages
    }

    mutating func setEnabled(_ enabled: Bool) {
        if enabled {
            ensureDefaultStages()
        }
        isEnabled = enabled
    }

    @discardableResult
    mutating func ensureDefaultStages() -> Bool {
        guard stages.isEmpty else { return false }
        stages = V3StageTrainingStage.defaults
        return true
    }

    @discardableResult
    mutating func applyRunningPreset() -> Bool {
        stages = V3StageTrainingStage.runningPreset
        return true
    }

    @discardableResult
    mutating func appendStage() -> Bool {
        guard stages.count < 5 else { return false }
        let source = stages.last
        stages.append(
            V3StageTrainingStage(
                minutes: source?.minutes ?? 10,
                bpm: source?.bpm ?? BPM(170)!
            )
        )
        return true
    }

    @discardableResult
    mutating func removeStage(id: UUID) -> Bool {
        guard stages.count > 2,
              let index = stages.firstIndex(where: { $0.id == id }) else {
            return false
        }
        stages.remove(at: index)
        return true
    }

    var workoutStages: [WorkoutStage]? {
        guard (2...5).contains(stages.count) else { return nil }
        let result = stages.compactMap {
            WorkoutStage(minutes: $0.minutes, bpm: $0.bpm)
        }
        return result.count == stages.count ? result : nil
    }

    var summary: V3StageTrainingSummary? {
        guard let firstStage = stages.first else { return nil }
        return V3StageTrainingSummary(
            stageCount: stages.count,
            totalMinutes: stages.reduce(0) { $0 + $1.minutes },
            bpm: firstStage.bpm
        )
    }
}

// MARK: - Home section

struct V3StageTrainingHomeSection: View {
    @Binding var configuration: V3StageTrainingConfiguration
    let session: MetronomeSession
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("阶段步频训练")
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)

                Spacer()

                Toggle(
                    "阶段步频训练",
                    isOn: Binding(
                        get: { configuration.isEnabled },
                        set: setEnabled
                    )
                )
                .labelsHidden()
                .tint(Theme.accent)
                .disabled(session.state != .idle)
                .accessibilityIdentifier("stageTrainingToggle")

                Button(action: openSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.phoneText.opacity(0.7))
                .accessibilityLabel("阶段步频训练设置")
                .accessibilityIdentifier("stageTrainingSettingsButton")
            }

            if configuration.isEnabled, let summary = displayedSummary {
                HStack(spacing: 12) {
                    Text(summary.text)
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.phoneText.opacity(0.6))
                        .accessibilityIdentifier("stageTrainingSummary")

                    Text("\(summary.bpm?.value ?? session.bpm.value) spm 起")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.phoneText.opacity(0.75))
                        .accessibilityIdentifier("stageTrainingHomeBPM")
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 18))
    }

    private var displayedSummary: V3StageTrainingSummary? {
        if let snapshot = session.executionSnapshot,
           snapshot.mode == .stageTraining,
           let firstStage = snapshot.stages.first {
            return V3StageTrainingSummary(
                stageCount: snapshot.stages.count,
                totalMinutes: snapshot.stages.reduce(0) { $0 + $1.minutes },
                bpm: session.state == .idle ? firstStage.bpm : session.bpm
            )
        }

        guard let summary = configuration.summary else { return nil }
        return V3StageTrainingSummary(
            stageCount: summary.stageCount,
            totalMinutes: summary.totalMinutes,
            bpm: session.state == .idle ? summary.bpm : session.bpm
        )
    }

    private func setEnabled(_ enabled: Bool) {
        var candidate = configuration
        candidate.setEnabled(enabled)

        let applied: Bool
        if enabled {
            guard let stages = candidate.workoutStages else { return }
            applied = session.configureStageTraining(stages)
        } else {
            applied = session.setWorkoutMode(.fixedCadence)
        }
        guard applied else { return }
        configuration = candidate
    }
}

// MARK: - Settings

struct V3StageTrainingSettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var configuration: V3StageTrainingConfiguration
    let session: MetronomeSession

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("阶段步频训练")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.phoneText)
                            .accessibilityIdentifier("stageTrainingSettingsTitle")

                        Spacer()

                        Toggle(
                            "启用阶段步频训练",
                            isOn: Binding(
                                get: { configuration.isEnabled },
                                set: setEnabled
                            )
                        )
                        .labelsHidden()
                        .tint(Theme.accent)
                        .disabled(session.state != .idle)
                        .accessibilityIdentifier("stageTrainingEnabledToggle")
                    }
                    .padding(.vertical, 6)

                    Text("每段只设置时长和步频。时长 1–120 分钟，步频 60–240 spm。")
                        .font(.system(size: 16, weight: .regular, design: .rounded))
                        .foregroundStyle(Theme.phoneText.opacity(0.58))

                    if let summary = configuration.summary {
                        Text(summary.text)
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.phoneText.opacity(0.7))
                            .accessibilityIdentifier("stageTrainingSettingsSummary")
                    }
                }

                if configuration.isEnabled {
                    Section("阶段") {
                        ForEach($configuration.stages) { $stage in
                            if let index = configuration.stages.firstIndex(where: { $0.id == stage.id }) {
                                V3StageTrainingStageRow(
                                    stage: $stage,
                                    index: index,
                                    canDelete: configuration.stages.count > 2,
                                    remove: { configuration.removeStage(id: stage.id) }
                                )
                            }
                        }

                        if configuration.stages.count < 5 {
                            Button {
                                configuration.appendStage()
                            } label: {
                                Label("添加阶段", systemImage: "plus.circle")
                                    .font(.system(size: 17, weight: .medium, design: .rounded))
                            }
                            .accessibilityIdentifier("stageTrainingAddStageButton")
                        }
                    }

                    Section {
                        Button("跑步预设") {
                            configuration.applyRunningPreset()
                        }
                        .font(.system(size: 18, weight: .medium, design: .rounded))
                        .accessibilityIdentifier("stageTrainingRunningPresetButton")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.phoneBackground)
            .tint(Theme.accent)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .accessibilityIdentifier("stageTrainingDoneButton")
                }
            }
            .onAppear {
                configuration.ensureDefaultStages()
            }
            .onChange(of: configuration.stages) { _, _ in
                applyStagesIfNeeded()
            }
        }
    }

    private func setEnabled(_ enabled: Bool) {
        var candidate = configuration
        candidate.setEnabled(enabled)

        let applied: Bool
        if enabled {
            guard let stages = candidate.workoutStages else { return }
            applied = session.configureStageTraining(stages)
        } else {
            applied = session.setWorkoutMode(.fixedCadence)
        }
        guard applied else { return }
        configuration = candidate
    }

    private func applyStagesIfNeeded() {
        guard configuration.isEnabled,
              session.state == .idle,
              let stages = configuration.workoutStages else {
            return
        }
        session.configureStageTraining(stages)
    }
}

private struct V3StageTrainingStageRow: View {
    @Binding var stage: V3StageTrainingStage
    let index: Int
    let canDelete: Bool
    let remove: () -> Void

    @State private var minutesText: String
    @State private var bpmText: String
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case minutes
        case bpm
    }

    init(
        stage: Binding<V3StageTrainingStage>,
        index: Int,
        canDelete: Bool,
        remove: @escaping () -> Void
    ) {
        _stage = stage
        self.index = index
        self.canDelete = canDelete
        self.remove = remove
        _minutesText = State(initialValue: String(stage.wrappedValue.minutes))
        _bpmText = State(initialValue: String(stage.wrappedValue.bpm.value))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("阶段 \(index + 1)")
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .accessibilityIdentifier("stageTrainingStageTitle_\(index)")

                Spacer()

                Button(role: .destructive, action: remove) {
                    Image(systemName: "trash")
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .disabled(!canDelete)
                .accessibilityLabel("删除阶段 \(index + 1)")
                .accessibilityIdentifier("stageTrainingRemoveStageButton_\(index)")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("时长")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.55))

                HStack(spacing: 6) {
                    TextField("10", text: $minutesText)
                        .font(.system(size: 18, weight: .medium, design: .rounded))
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .minutes)
                        .onChange(of: minutesText) { _, _ in updateStageIfValid() }
                        .onSubmit { normalizeFields() }
                        .accessibilityLabel("阶段 \(index + 1) 时长")
                        .accessibilityIdentifier("stageTrainingDurationField_\(index)")

                    Text("分钟")
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.phoneText.opacity(0.55))
                }
                .padding(.leading, 12)
                .frame(height: 46)
                .background(Color.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 9))

                Text("步频")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.55))

                HStack(spacing: 6) {
                    TextField("170", text: $bpmText)
                        .font(.system(size: 18, weight: .medium, design: .rounded))
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .bpm)
                        .onChange(of: bpmText) { _, _ in updateStageIfValid() }
                        .onSubmit { normalizeFields() }
                        .accessibilityLabel("阶段 \(index + 1) 步频")
                        .accessibilityIdentifier("stageTrainingBPMField_\(index)")

                    Text("spm")
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.phoneText.opacity(0.55))
                }
                .padding(.leading, 12)
                .frame(height: 46)
                .background(Color.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 9))
            }

            if hasInvalidText {
                Text("请输入 1–120 分钟、\(BPM.minimum)–\(BPM.maximum) spm")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("stageTrainingValidationMessage_\(index)")
            }
        }
        .padding(.vertical, 4)
        .onChange(of: focusedField) { oldValue, _ in
            if oldValue != nil {
                normalizeFields()
            }
        }
    }

    private var hasInvalidText: Bool {
        guard let minutes = Int(minutesText),
              let bpm = Int(bpmText) else {
            return true
        }
        return !(1...120).contains(minutes) || !(BPM.minimum...BPM.maximum).contains(bpm)
    }

    private func updateStageIfValid() {
        guard let minutes = Int(minutesText),
              (1...120).contains(minutes),
              let bpm = Int(bpmText),
              let validBPM = BPM(bpm) else {
            return
        }
        stage.minutes = minutes
        stage.bpm = validBPM
    }

    private func normalizeFields() {
        let minutes = min(max(Int(minutesText) ?? stage.minutes, 1), 120)
        let bpmValue = min(
            max(Int(bpmText) ?? stage.bpm.value, BPM.minimum),
            BPM.maximum
        )
        let bpm = BPM(bpmValue) ?? stage.bpm

        minutesText = String(minutes)
        bpmText = String(bpm.value)
        stage.minutes = minutes
        stage.bpm = bpm
    }
}

// MARK: - Execution

struct V3StageTrainingWorkoutView: View {
    let session: MetronomeSession
    let metricsPresentation: V3WorkoutMetricsPresentation
    let workoutCoordinator: SharedWorkoutSessionCoordinator
    let refreshMetrics: @MainActor () async -> Void
    let onStartRequested: (() -> Void)?

    init(
        session: MetronomeSession,
        metricsPresentation: V3WorkoutMetricsPresentation = V3WorkoutMetricsPresentation(
            metrics: V3WorkoutMetrics()
        ),
        workoutCoordinator: SharedWorkoutSessionCoordinator,
        refreshMetrics: @escaping @MainActor () async -> Void = {},
        onStartRequested: (() -> Void)? = nil
    ) {
        self.session = session
        self.metricsPresentation = metricsPresentation
        self.workoutCoordinator = workoutCoordinator
        self.refreshMetrics = refreshMetrics
        self.onStartRequested = onStartRequested
    }

    var body: some View {
        AdaptiveLayoutReader(referenceWidth: 393) { adapt in
            ZStack {
                Theme.phoneBackground.ignoresSafeArea()

                VStack(spacing: adapt(22)) {
                    Text("阶段步频训练")
                        .font(.system(size: adapt(14), weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.phoneText.opacity(0.58))
                        .accessibilityIdentifier("stageTrainingWorkoutTitle")

                    Spacer(minLength: 0)

                    bpmDisplay(adapt: adapt)

                    if session.state != .idle {
                        V3WorkoutMetricsGridView(presentation: metricsPresentation)
                            .accessibilityIdentifier("stageTrainingMetricsGrid")
                    }

                    if session.state == .idle {
                        startControl(adapt: adapt)
                    } else if session.completionDecision != nil,
                              workoutCoordinator.shouldShowCompletionDecisionLocally {
                        V3StageTrainingCompletionDecisionView(
                            continueWorkout: { resolve(.continueWorkout) },
                            finishAndSave: { resolve(.finishAndSave) }
                        )
                    } else {
                        activeControls(adapt: adapt)
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, adapt(26))
                .padding(.vertical, adapt(18))
            }
        }
        .task(id: session.state) {
            guard session.state == .playing else { return }
            while !Task.isCancelled, session.state == .playing {
                workoutCoordinator.refresh()
                await refreshMetrics()
                try? await Task.sleep(for: .seconds(1))
            }
        }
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
    }

    private func bpmDisplay(adapt: AdaptiveLayout) -> some View {
        VStack(spacing: adapt(2)) {
            HStack(alignment: .lastTextBaseline, spacing: adapt(6)) {
                Text("\(session.bpm.value)")
                    .font(.system(size: adapt(72), weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .monospacedDigit()
                    .accessibilityIdentifier("stageTrainingBPMValue")

                Text("spm")
                    .font(.system(size: adapt(18), weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.58))
            }

            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(formattedDuration(session.executionDurationSeconds))
                    .font(.system(size: adapt(28), weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .monospacedDigit()
                    .accessibilityIdentifier("stageTrainingElapsedTime")
            }
        }
    }

    private func startControl(adapt: AdaptiveLayout) -> some View {
        Button {
            if let onStartRequested {
                onStartRequested()
            } else {
                session.startWorkout()
            }
        } label: {
            Text("开始")
                .font(.system(size: adapt(18), weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity)
                .frame(height: adapt(54))
                .background(Theme.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("stageTrainingStartButton")
    }

    @ViewBuilder
    private func activeControls(adapt: AdaptiveLayout) -> some View {
        VStack(spacing: adapt(14)) {
            if session.state == .paused {
                VStack(spacing: adapt(12)) {
                    Text("仅本段")
                        .font(.system(size: adapt(15), weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("stageTrainingOnlyThisStage")

                    HStack(spacing: adapt(20)) {
                        cadenceButton(
                            systemName: "minus",
                            label: "减少 spm",
                            identifier: "stageTrainingBPMDecreaseButton",
                            adapt: adapt,
                            action: { setWorkoutBPM(session.bpm.value - 1) }
                        )

                        cadenceButton(
                            systemName: "plus",
                            label: "增加 spm",
                            identifier: "stageTrainingBPMIncreaseButton",
                            adapt: adapt,
                            action: { setWorkoutBPM(session.bpm.value + 1) }
                        )
                    }
                }
            }

            HStack(spacing: adapt(12)) {
                actionButton(
                    title: session.state == .playing ? "暂停" : "继续",
                    identifier: session.state == .playing
                        ? "stageTrainingPauseButton"
                        : "stageTrainingResumeButton",
                    background: Theme.accent,
                    foreground: Theme.onAccent,
                    adapt: adapt,
                    action: togglePlayback
                )

                actionButton(
                    title: "结束",
                    identifier: "stageTrainingEndButton",
                    background: Theme.secondaryButton,
                    foreground: Theme.onSecondaryButton,
                    adapt: adapt,
                    action: workoutCoordinator.requestEnd
                )
            }

            HStack(spacing: adapt(7)) {
                Circle()
                    .fill(Theme.accent)
                    .frame(width: adapt(8), height: adapt(8))
                Circle()
                    .fill(Theme.phoneText.opacity(0.22))
                    .frame(width: adapt(8), height: adapt(8))
            }
            .accessibilityHidden(true)
        }
    }

    private func cadenceButton(
        systemName: String,
        label: String,
        identifier: String,
        adapt: AdaptiveLayout,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: adapt(22), weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: adapt(58), height: adapt(58))
                .background(Theme.accent, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func actionButton(
        title: String,
        identifier: String,
        background: Color,
        foreground: Color,
        adapt: AdaptiveLayout,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: adapt(18), weight: .semibold, design: .rounded))
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity)
                .frame(height: adapt(54))
                .background(background, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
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

    private func resolve(_ action: WorkoutCompletionAction) {
        workoutCoordinator.resolveCompletion(action)
    }

    private func setWorkoutBPM(_ value: Int) {
        let clamped = max(BPM.fixedCadenceMinimum, min(BPM.maximum, value))
        guard let bpm = BPM(clamped) else { return }
        workoutCoordinator.adjustPausedBPM(bpm)
    }

    private func formattedDuration(_ duration: TimeInterval) -> String {
        let seconds = max(0, Int(duration))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

struct V3StageTrainingCompletionDecisionView: View {
    let continueWorkout: () -> Void
    let finishAndSave: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("阶段训练已完成")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.phoneText)
                .accessibilityIdentifier("stageTrainingCompletedTitle")

            Text("要继续运动吗？")
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.phoneText.opacity(0.62))

            Button("继续运动", action: continueWorkout)
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .foregroundStyle(Theme.onAccent)
                .accessibilityIdentifier("stageTrainingContinueButton")

            Button("结束并保存", action: finishAndSave)
                .buttonStyle(.bordered)
                .tint(Theme.phoneText)
                .accessibilityIdentifier("stageTrainingFinishAndSaveButton")
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
    }
}
