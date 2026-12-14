import Foundation
import SwiftUI
import TickyCore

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
                    Text("运动记录")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.phoneText)

                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 6)

                ZStack(alignment: .bottom) {
                    Color.white.ignoresSafeArea()

                    if visibleRecords.isEmpty {
                        Text("还没有运动记录")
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
        HStack(alignment: .top, spacing: 14) {
            recordColorStrip

            VStack(alignment: .leading, spacing: 9) {
                Text(record.title)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .accessibilityIdentifier("workoutRecordTitle")

                Text(
                    record.date.formatted(
                        .dateTime.year().month().day().hour().minute()
                    )
                )
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.phoneText.opacity(0.5))
                .accessibilityIdentifier("workoutRecordDate")

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 104), spacing: 10)],
                    alignment: .leading,
                    spacing: 8
                ) {
                    metric(
                        systemImage: "timer",
                        value: formattedDuration(record.durationSeconds),
                        identifier: "workoutRecordDuration"
                    )
                    metric(
                        systemImage: "location.fill",
                        value: formattedDistance(record.metrics.distanceKilometers),
                        identifier: "workoutRecordDistance"
                    )
                    metric(
                        systemImage: "flame.fill",
                        value: formattedEnergy(record.metrics.activeEnergyKilocalories),
                        identifier: "workoutRecordEnergy"
                    )
                    metric(
                        systemImage: "speedometer",
                        value: formattedPace(
                            record.metrics.averagePaceSecondsPerKilometer
                        ),
                        identifier: "workoutRecordPace"
                    )
                }

                Button {
                    restoreMessage = nil
                    let outcome = restore(record)
                    if outcome == .blockedByActiveWorkout {
                        restoreMessage = WorkoutRecordCopy.activeWorkoutBlocked
                    }
                } label: {
                    Text("按此配置开始")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.phoneText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(Color(white: 0.95), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("workoutRecordRestoreButton")
                .padding(.top, 2)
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

    private var recordColorStrip: some View {
        VStack(spacing: 3) {
            colorStripSegment(Color(red: 0.47, green: 0.89, blue: 0.72))
            colorStripSegment(Color(red: 0.24, green: 0.72, blue: 0.72))
            colorStripSegment(Color(red: 1.0, green: 0.82, blue: 0.25))
        }
        .frame(width: 5)
    }

    private func colorStripSegment(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(color)
            .frame(width: 5, height: 12)
    }

    private func metric(
        systemImage: String,
        value: String,
        identifier: String
    ) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 14)
                .accessibilityHidden(true)

            Text(value)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .accessibilityIdentifier(identifier)
        }
        .font(.system(size: 12, weight: .medium, design: .rounded))
        .foregroundStyle(Theme.phoneText.opacity(0.62))
    }

    private var healthPrompt: some View {
        Button(action: openHealthAction) {
            HStack(spacing: 6) {
                Text(WorkoutRecordCopy.fullHistoryHealthPrompt)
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
        .accessibilityLabel(WorkoutRecordCopy.fullHistoryHealthPrompt)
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
        return String(format: "%.2f km", distance)
    }

    private func formattedEnergy(_ energy: Double?) -> String {
        guard let energy, energy.isFinite, energy >= 0 else { return "--" }
        return "\(Int(energy.rounded())) kcal"
    }

    private func formattedPace(_ pace: TimeInterval?) -> String {
        guard let pace, pace.isFinite, pace > 0 else { return "--" }
        let totalSeconds = max(1, Int(pace.rounded()))
        return String(format: "%d'%02d\"/km", totalSeconds / 60, totalSeconds % 60)
    }
}
