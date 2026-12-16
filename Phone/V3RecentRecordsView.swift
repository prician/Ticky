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

    private let calendar = Calendar.current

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
                header

                ZStack(alignment: .bottom) {
                    Theme.phoneBackground.ignoresSafeArea()

                    if visibleRecords.isEmpty {
                        Text(phoneLocalized("phone.records.empty"))
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.phoneText.opacity(0.55))
                            .accessibilityIdentifier("emptyRecords")
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 11) {
                                weekSummary

                                ForEach(visibleRecords) { record in
                                    card(for: record)
                                }

                                if visibleRecords.count >= WorkoutRecord.maximumRecentCount {
                                    healthPrompt
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 8)
                            .padding(.bottom, restoreMessage == nil ? 12 : 68)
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

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(phoneLocalized("phone.records.title"))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)

                Text(phoneLocalized("phone.records.subtitle"))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneSecondaryText)
            }

            Spacer(minLength: 0)

            Image(systemName: "calendar")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.phoneSecondaryText)
                .frame(width: 32, height: 32)
                .background(Theme.phoneSurfaceRaised, in: Circle())
                .overlay {
                    Circle().stroke(Theme.phoneBorder, lineWidth: 1)
                }
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private var weekSummary: some View {
        let summary = weeklySummary

        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(phoneLocalized("phone.records.week.kicker"))
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .tracking(0.7)
                    .foregroundStyle(Theme.phoneSecondaryText.opacity(0.82))

                Text(
                    phoneFormat(
                        "phone.records.week.summary",
                        summary.currentCount,
                        formattedDuration(summary.currentDuration)
                    )
                )
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.phoneText)
                .lineLimit(1)
                .minimumScaleFactor(0.72)

                Text(comparisonText(current: summary.currentCount, previous: summary.previousCount))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneSecondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            HStack(alignment: .bottom, spacing: 6) {
                ForEach(summary.days) { day in
                    weekBar(day)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.phoneSurface.opacity(0.9), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.phoneBorder.opacity(0.72), lineWidth: 1)
        }
    }

    private func weekBar(_ day: WeekDaySummary) -> some View {
        let isToday = calendar.isDateInToday(day.date)
        let index = calendar.component(.weekday, from: day.date) - 1
        let height = day.duration > 0
            ? 7 + 15 * CGFloat(day.duration / max(day.maxDuration, 1))
            : 5

        return VStack(spacing: 4) {
            Spacer(minLength: 0)

            Capsule()
                .fill(isToday ? Theme.accent : weekdayBarTint(index))
                .frame(width: 7, height: height)

            Text(weekdayLabel(for: day.date))
                .font(.system(size: 7, weight: .bold, design: .rounded))
                .foregroundStyle(isToday ? Theme.phoneMintInk : Theme.phoneSecondaryText.opacity(0.72))
                .lineLimit(1)
        }
        .frame(width: 10, height: 37, alignment: .bottom)
    }

    private func card(for record: WorkoutRecord) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 11) {
                recordArtwork(for: record)

                VStack(alignment: .leading, spacing: 4) {
                    Text(localizedRecordTitle(record))
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.phoneText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .accessibilityIdentifier("workoutRecordTitle")

                    Text(recordDetail(record))
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.phoneSecondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .accessibilityIdentifier("workoutRecordDate")
                }
                .padding(.top, 1)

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
                        .foregroundStyle(Theme.phoneSecondaryText)
                        .frame(width: 30, height: 30)
                        .background(Theme.phoneSurfaceRaised, in: Circle())
                        .overlay {
                            Circle().stroke(Theme.phoneBorder, lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .contentShape(Circle())
                .accessibilityLabel(phoneLocalized("phone.records.restore"))
                .accessibilityIdentifier("workoutRecordRestoreButton")
            }

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(formattedDuration(record.durationSeconds))
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("workoutRecordDuration")

                Text(phoneLocalized("phone.records.duration"))
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.phoneSecondaryText)

                Spacer(minLength: 6)

                Text(recordStatus(record))
                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                    .foregroundStyle(recordStatusTint(record))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(recordStatusTint(record).opacity(0.1), in: Capsule())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.leading, 49)
            .padding(.top, 9)

            HStack(spacing: 6) {
                metric(
                    systemImage: "location",
                    value: formattedDistance(record.metrics.distanceKilometers),
                    identifier: "workoutRecordDistance",
                    tint: Theme.phoneSkyInk
                )
                metric(
                    systemImage: "flame",
                    value: formattedEnergy(record.metrics.activeEnergyKilocalories),
                    identifier: "workoutRecordEnergy",
                    tint: Theme.phoneCoralInk
                )
                metric(
                    systemImage: "timer",
                    value: formattedPace(record.metrics.averagePaceSecondsPerKilometer),
                    identifier: "workoutRecordPace",
                    tint: Theme.phoneLavenderInk
                )
            }
            .padding(.leading, 49)
            .padding(.top, 8)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .background(Theme.phoneSurfaceRaised, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Theme.phoneBorder.opacity(0.84), lineWidth: 1)
        }
        .shadow(color: Theme.phoneText.opacity(0.035), radius: 8, y: 4)
    }

    private func recordArtwork(for record: WorkoutRecord) -> some View {
        let tint = recordTint(record)
        let tile = recordTileTint(record)

        return ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(tile)

            Circle()
                .fill(Theme.phoneSky.opacity(0.38))
                .frame(width: 19, height: 19)
                .offset(x: 9, y: -9)

            Image(systemName: recordSymbol(record))
                .font(.system(size: 20, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .offset(x: -1, y: 2)

            Image(systemName: recordOverlaySymbol(record))
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(recordOverlayTint(record))
                .frame(width: 15, height: 15)
                .background(tile, in: Circle())
                .offset(x: -12, y: 11)
        }
        .frame(width: 38, height: 38)
        .rotationEffect(.degrees(record.kind == .runningPreset ? 1.5 : -1.5))
        .shadow(color: Theme.phoneText.opacity(0.045), radius: 4, y: 2)
        .accessibilityHidden(true)
    }

    private func recordDetail(_ record: WorkoutRecord) -> String {
        let dateText = record.date.formatted(
            .dateTime
                .month().day().hour().minute()
                .locale(phoneAppLocale)
        )

        switch record.kind {
        case .fixedCadence:
            return "\(dateText) · \(phoneFormat("phone.records.fixed_detail", record.bpm.value))"
        case .stageTraining, .runningPreset:
            return "\(dateText) · \(phoneFormat("phone.records.stages_detail", record.stages.count))"
        }
    }

    private func recordStatus(_ record: WorkoutRecord) -> String {
        guard record.isCompleted else {
            return phoneLocalized("phone.records.incomplete")
        }

        switch record.kind {
        case .fixedCadence:
            return phoneLocalized("phone.records.completed")
        case .stageTraining, .runningPreset:
            return phoneFormat(
                "phone.records.stage_progress",
                record.stages.count,
                record.stages.count
            )
        }
    }

    private func recordStatusTint(_ record: WorkoutRecord) -> Color {
        guard record.isCompleted else { return Theme.phoneSecondaryText }

        switch record.kind {
        case .fixedCadence:
            return Theme.phoneMintInk
        case .stageTraining:
            return Theme.phoneLavenderInk
        case .runningPreset:
            return Theme.phoneSkyInk
        }
    }

    private func recordTint(_ record: WorkoutRecord) -> Color {
        switch record.kind {
        case .fixedCadence:
            Theme.phoneCoralInk
        case .stageTraining:
            Theme.phoneLavenderInk
        case .runningPreset:
            Theme.phoneSkyInk
        }
    }

    private func recordTileTint(_ record: WorkoutRecord) -> Color {
        switch record.kind {
        case .fixedCadence:
            Theme.phoneCoral.opacity(0.17)
        case .stageTraining:
            Theme.phoneLavender.opacity(0.2)
        case .runningPreset:
            Theme.phoneSky.opacity(0.19)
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

    private func recordOverlaySymbol(_ record: WorkoutRecord) -> String {
        switch record.kind {
        case .fixedCadence:
            "waveform"
        case .stageTraining:
            "circle.fill"
        case .runningPreset:
            "sun.max.fill"
        }
    }

    private func recordOverlayTint(_ record: WorkoutRecord) -> Color {
        switch record.kind {
        case .fixedCadence:
            Theme.phoneSkyInk
        case .stageTraining:
            Theme.accent
        case .runningPreset:
            Theme.workoutTime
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
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 11)
                .accessibilityHidden(true)

            Text(value)
                .lineLimit(1)
                .minimumScaleFactor(0.64)
                .allowsTightening(true)
                .accessibilityIdentifier(identifier)
        }
        .font(.system(size: 10, weight: .semibold, design: .rounded))
        .foregroundStyle(Theme.phoneSecondaryText)
        .padding(.horizontal, 6)
        .frame(height: 24)
        .background(Theme.phoneSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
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

    private var weeklySummary: WeeklySummary {
        let now = Date()
        guard let currentWeek = calendar.dateInterval(of: .weekOfYear, for: now) else {
            return WeeklySummary(currentDuration: 0, currentCount: 0, previousCount: 0, days: [])
        }

        let previousWeekStart = calendar.date(
            byAdding: .weekOfYear,
            value: -1,
            to: currentWeek.start
        ) ?? currentWeek.start

        let currentRecords = visibleRecords.filter { currentWeek.contains($0.date) }
        let previousRecords = visibleRecords.filter {
            $0.date >= previousWeekStart && $0.date < currentWeek.start
        }
        let currentDuration = currentRecords.reduce(0) { $0 + $1.durationSeconds }
        let dailyDurations = (0..<7).map { offset -> (Date, TimeInterval) in
            guard let date = calendar.date(byAdding: .day, value: offset, to: currentWeek.start) else {
                return (currentWeek.start, 0)
            }
            let duration = currentRecords
                .filter { calendar.isDate($0.date, inSameDayAs: date) }
                .reduce(0) { $0 + $1.durationSeconds }
            return (date, duration)
        }
        let maxDuration = dailyDurations.map(\.1).max() ?? 0

        return WeeklySummary(
            currentDuration: currentDuration,
            currentCount: currentRecords.count,
            previousCount: previousRecords.count,
            days: dailyDurations.map {
                WeekDaySummary(
                    date: calendar.startOfDay(for: $0.0),
                    duration: $0.1,
                    maxDuration: maxDuration
                )
            }
        )
    }

    private func comparisonText(current: Int, previous: Int) -> String {
        if current == 0 && previous == 0 {
            return phoneLocalized("phone.records.week.empty")
        }
        if current == previous {
            return phoneLocalized("phone.records.week.same")
        }
        if current > previous {
            return phoneFormat("phone.records.week.more", current - previous)
        }
        return phoneFormat("phone.records.week.less", previous - current)
    }

    private func weekdayBarTint(_ index: Int) -> Color {
        switch index % 4 {
        case 0:
            Theme.phoneSky.opacity(0.62)
        case 1:
            Theme.phoneCoral.opacity(0.58)
        case 2:
            Theme.phoneLavender.opacity(0.66)
        default:
            Theme.phoneBorder
        }
    }

    private func weekdayLabel(for date: Date) -> String {
        switch calendar.component(.weekday, from: date) {
        case 1:
            phoneLocalized("phone.weekday.sun")
        case 2:
            phoneLocalized("phone.weekday.mon")
        case 3:
            phoneLocalized("phone.weekday.tue")
        case 4:
            phoneLocalized("phone.weekday.wed")
        case 5:
            phoneLocalized("phone.weekday.thu")
        case 6:
            phoneLocalized("phone.weekday.fri")
        default:
            phoneLocalized("phone.weekday.sat")
        }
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

private struct WeeklySummary {
    let currentDuration: TimeInterval
    let currentCount: Int
    let previousCount: Int
    let days: [WeekDaySummary]
}

private struct WeekDaySummary: Identifiable {
    let date: Date
    let duration: TimeInterval
    let maxDuration: TimeInterval

    var id: Date { date }
}
