import Foundation
import SwiftUI
import TickyCore
import TickyLocalization

struct V3RecentRecordsView: View {
    let records: [WorkoutRecord]
    let restore: (WorkoutRecord) -> WorkoutConfigurationRestoreOutcome
    let openHealth: (() -> Void)?

    @Environment(\.openURL) private var openURL
    @State private var restoreMessage: String?

    init(
        records: [WorkoutRecord],
        restore: @escaping (WorkoutRecord) -> WorkoutConfigurationRestoreOutcome,
        openHealth: (() -> Void)? = nil
    ) {
        self.records = records
        self.restore = restore
        self.openHealth = openHealth
    }

    private var visibleRecords: [WorkoutRecord] {
        WorkoutRecordRetention.keepingLatest(records)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Text(phoneLocalized("phone.records.title"))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.phoneText)

                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 6)

                ZStack(alignment: .bottom) {
                    Theme.phoneBackground.ignoresSafeArea()

                    if visibleRecords.isEmpty {
                        Text(phoneLocalized("phone.records.empty"))
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.phoneText.opacity(0.55))
                            .accessibilityIdentifier("emptyRecords")
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 14) {
                                ForEach(visibleRecords) { record in
                                    card(for: record)
                                }

                                if visibleRecords.count >= WorkoutRecord.maximumRecentCount {
                                    healthPrompt
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                            .padding(.bottom, restoreMessage == nil ? 0 : 64)
                        }
                        .scrollIndicators(.hidden)
                    }

                    if let restoreMessage {
                        Text(restoreMessage)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            .background(Theme.secondaryButton, in: Capsule())
                            .padding(.bottom, 18)
                            .accessibilityIdentifier("recordRestoreBlockedMessage")
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func card(for record: WorkoutRecord) -> some View {
        let tint = recordTint(record)

        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: recordSymbol(record))
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 13))

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(localizedRecordTitle(record))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.phoneText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .accessibilityIdentifier("workoutRecordTitle")

                    Spacer(minLength: 4)

                    Button {
                        restoreMessage = nil
                        let outcome = restore(record)
                        if outcome == .blockedByActiveWorkout {
                            restoreMessage = sharedLocalized("record.active_workout_blocked")
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.phoneText.opacity(0.72))
                            .frame(width: 32, height: 32)
                            .background(Theme.phoneSurfaceRaised, in: Circle())
                            .overlay {
                                Circle()
                                    .stroke(Theme.phoneBorder, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(phoneLocalized("phone.records.restore"))
                    .accessibilityIdentifier("workoutRecordRestoreButton")
                }

                Text(
                    record.date.formatted(
                        .dateTime
                            .month().day().hour().minute()
                            .locale(phoneAppLocale)
                    )
                )
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.phoneSecondaryText)
                .accessibilityIdentifier("workoutRecordDate")

                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text(formattedDuration(record.durationSeconds))
                        .font(.system(size: 31, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.phoneText)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityIdentifier("workoutRecordDuration")

                    Text(phoneLocalized("phone.records.duration"))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.phoneSecondaryText)
                }

                HStack(spacing: 11) {
                    metric(
                        systemImage: "location.fill",
                        value: formattedDistance(record.metrics.distanceKilometers),
                        identifier: "workoutRecordDistance",
                        tint: Theme.phoneSkyInk
                    )
                    metric(
                        systemImage: "flame.fill",
                        value: formattedEnergy(record.metrics.activeEnergyKilocalories),
                        identifier: "workoutRecordEnergy",
                        tint: Theme.phoneCoralInk
                    )
                    metric(
                        systemImage: "speedometer",
                        value: formattedPace(
                            record.metrics.averagePaceSecondsPerKilometer
                        ),
                        identifier: "workoutRecordPace",
                        tint: Theme.phoneLavenderInk
                    )
                }
            }
        }
        .padding(14)
        .background(Theme.phoneSurface.opacity(0.82), in: RoundedRectangle(cornerRadius: 20))
    }

    private func recordTint(_ record: WorkoutRecord) -> Color {
        switch record.kind {
        case .fixedCadence:
            Theme.phoneMintInk
        case .stageTraining:
            Theme.phoneLavenderInk
        case .runningPreset:
            Theme.phoneSkyInk
        }
    }

    private func recordSymbol(_ record: WorkoutRecord) -> String {
        switch record.kind {
        case .fixedCadence:
            "metronome"
        case .stageTraining:
            "figure.run"
        case .runningPreset:
            "figure.walk"
        }
    }

    private func metric(
        systemImage: String,
        value: String,
        identifier: String,
        tint: Color
    ) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 11)
                .accessibilityHidden(true)

            Text(value)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityIdentifier(identifier)
        }
        .font(.system(size: 11, weight: .medium, design: .rounded))
        .foregroundStyle(Theme.phoneSecondaryText)
    }

    private var healthPrompt: some View {
        Button(action: openHealthAction) {
            HStack(spacing: 6) {
                Text(sharedLocalized("record.full_history_health_prompt"))
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(Theme.phoneText.opacity(0.45))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(sharedLocalized("record.full_history_health_prompt"))
        .accessibilityIdentifier("recentRecordsHealthPrompt")
    }

    private func openHealthAction() {
        if let openHealth {
            openHealth()
            return
        }
        guard let healthURL = URL(string: "x-apple-health://") else { return }
        openURL(healthURL)
    }

    private func formattedDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = max(0, Int(duration.rounded(.down)))
        if totalSeconds >= 3_600 {
            return String(
                format: "%d:%02d:%02d",
                totalSeconds / 3_600,
                totalSeconds / 60 % 60,
                totalSeconds % 60
            )
        }
        return String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    private func formattedDistance(_ distance: Double?) -> String {
        guard let distance, distance.isFinite, distance >= 0 else { return "--" }
        return "\(String(format: "%.2f", distance)) \(sharedLocalized("metric.unit.kilometers"))"
    }

    private func formattedEnergy(_ energy: Double?) -> String {
        guard let energy, energy.isFinite, energy >= 0 else { return "--" }
        return "\(Int(energy.rounded())) \(sharedLocalized("metric.unit.kilocalories"))"
    }

    private func formattedPace(_ pace: TimeInterval?) -> String {
        guard let pace, pace.isFinite, pace > 0 else { return "--" }
        let totalSeconds = max(1, Int(pace.rounded()))
        return String(
            format: "%d'%02d\"%@",
            totalSeconds / 60,
            totalSeconds % 60,
            sharedLocalized("metric.unit.per_kilometer")
        )
    }
}
