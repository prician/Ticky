import Foundation
import SwiftUI
import TickyCore
import TickyLocalization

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

    var text: String {
        sharedFormat("stage.training_summary", stageCount, totalMinutes)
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
        guard !stages.isEmpty else { return nil }
        return V3StageTrainingSummary(
            stageCount: stages.count,
            totalMinutes: stages.reduce(0) { $0 + $1.minutes }
        )
    }
}

// MARK: - Home section

struct V3StageTrainingHomeSection: View {
    @Binding var configuration: V3StageTrainingConfiguration
    let session: MetronomeSession
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            TickyGlyphTile(
                kind: .run,
                tint: configuration.isEnabled ? Theme.accent : Theme.phoneCoral,
                iconColor: configuration.isEnabled
                    ? Theme.phoneMintInk
                    : Theme.phoneCoralInk,
                size: 40,
                iconSize: 19
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(phoneLocalized("phone.stage.home_title"))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)

                Text(stageSubtitle)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneSecondaryText)
                    .lineLimit(1)
                    .accessibilityIdentifier(
                        configuration.isEnabled ? "stageTrainingSummary" : "stageTrainingIdleSummary"
                    )
            }

            Spacer(minLength: 8)

            Toggle(
                sharedLocalized("stage.training_title"),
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
                TickyLineIconView(
                    kind: .settings,
                    size: 15,
                    color: Theme.phoneSecondaryText
                )
                .frame(width: 36, height: 36)
                .overlay {
                    Circle()
                        .stroke(Theme.phoneBorder, lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.phoneSecondaryText)
            .accessibilityLabel(phoneLocalized("phone.stage.settings_accessibility"))
            .accessibilityIdentifier("stageTrainingSettingsButton")
        }
        .padding(.vertical, 4)
    }

    private var stageSubtitle: String {
        guard configuration.isEnabled else { return phoneLocalized("phone.stage.disabled_subtitle") }
        return displayedSummary?.text ?? phoneLocalized("phone.stage.enabled_subtitle")
    }

    private var displayedSummary: V3StageTrainingSummary? {
        if let snapshot = session.executionSnapshot,
           snapshot.mode == .stageTraining,
           !snapshot.stages.isEmpty {
            return V3StageTrainingSummary(
                stageCount: snapshot.stages.count,
                totalMinutes: snapshot.stages.reduce(0) { $0 + $1.minutes }
            )
        }

        guard let summary = configuration.summary else { return nil }
        return V3StageTrainingSummary(
            stageCount: summary.stageCount,
            totalMinutes: summary.totalMinutes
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
                        Text(sharedLocalized("stage.training_title"))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.phoneText)
                            .accessibilityIdentifier("stageTrainingSettingsTitle")

                        Spacer()

                        Toggle(
                            phoneLocalized("phone.stage.toggle_accessibility"),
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

                    if let summary = configuration.summary {
                        Text(summary.text)
                            .font(.system(size: 19, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.phoneText.opacity(0.7))
                            .accessibilityIdentifier("stageTrainingSettingsSummary")
                    }
                }

                if configuration.isEnabled {
                    Section {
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
                                Label(phoneLocalized("phone.stage.add"), systemImage: "plus.circle")
                                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                            }
                            .foregroundStyle(Theme.accent)
                            .tint(Theme.accent)
                            .accessibilityIdentifier("stageTrainingAddStageButton")
                        }
                    } header: {
                        Text(sharedLocalized("stage.short_title"))
                    }

                    Section {
                        Button(sharedLocalized("stage.running_preset")) {
                            configuration.applyRunningPreset()
                        }
                        .font(.system(size: 21, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.accent)
                        .tint(Theme.accent)
                        .accessibilityIdentifier("stageTrainingRunningPresetButton")
                    }

                }
            }
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .tint(Theme.accent)
            .background(Theme.phoneBackground)
            .preferredColorScheme(.light)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(sharedLocalized("common.done")) {
                        dismiss()
                    }
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.accent)
                    .tint(Theme.accent)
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Text(phoneFormat("phone.stage.number", index + 1))
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("stageTrainingStageTitle_\(index)")

                Spacer(minLength: 4)

                TextField("10", text: $minutesText)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .keyboardType(.numberPad)
                    .focused($focusedField, equals: .minutes)
                    .onChange(of: minutesText) { _, _ in updateStageIfValid() }
                    .onSubmit { normalizeFields() }
                    .frame(width: 44, height: 38)
                    .foregroundStyle(Theme.phoneText)
                    .background(Theme.phoneSurfaceRaised, in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Theme.phoneBorder, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    .accessibilityLabel(phoneFormat("phone.stage.duration_accessibility", index + 1))
                    .accessibilityIdentifier("stageTrainingDurationField_\(index)")

                Text(phoneLocalized("phone.stage.minutes_unit"))
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.6))

                TextField("170", text: $bpmText)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .keyboardType(.numberPad)
                    .focused($focusedField, equals: .bpm)
                    .onChange(of: bpmText) { _, _ in updateStageIfValid() }
                    .onSubmit { normalizeFields() }
                    .frame(width: 52, height: 38)
                    .foregroundStyle(Theme.phoneText)
                    .background(Theme.phoneSurfaceRaised, in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Theme.phoneBorder, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    .accessibilityLabel(phoneFormat("phone.stage.bpm_accessibility", index + 1))
                    .accessibilityIdentifier("stageTrainingBPMField_\(index)")

                Text(sharedLocalized("common.spm"))
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.6))

                Button(role: .destructive, action: remove) {
                    Image(systemName: "trash")
                        .frame(width: 28, height: 32)
                }
                .buttonStyle(.plain)
                .disabled(!canDelete)
                .accessibilityLabel(phoneFormat("phone.stage.remove_accessibility", index + 1))
                .accessibilityIdentifier("stageTrainingRemoveStageButton_\(index)")
            }

            if hasInvalidText {
                Text(phoneFormat("phone.stage.validation", BPM.minimum, BPM.maximum))
                    .font(.system(size: 16, weight: .medium, design: .rounded))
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
