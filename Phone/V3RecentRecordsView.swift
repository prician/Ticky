import Foundation
import SwiftUI
import TickyCore
import TickyLocalization

func phoneWeeklyComparisonText(
    for summary: WorkoutWeekSummary,
    now: Date = Date(),
    calendar: Calendar = .current
) -> String {
    if calendar.component(.weekday, from: now) == 2 {
        return phoneFormat("phone.records.week.monday", summary.workoutCount)
    }

    let todayCount = summary.workoutCount(on: now, calendar: calendar)
    let yesterday = calendar.date(byAdding: .day, value: -1, to: now) ?? now
    let yesterdayCount = summary.workoutCount(on: yesterday, calendar: calendar)

    if todayCount == yesterdayCount {
        return phoneLocalized("phone.records.week.same")
    }
    if todayCount > yesterdayCount {
        return phoneFormat("phone.records.week.more", todayCount - yesterdayCount)
    }
    return phoneFormat("phone.records.week.less", yesterdayCount - todayCount)
}

func phoneWeeklyBarHeight(for workoutCount: Int) -> CGFloat {
    guard workoutCount > 0 else { return 5 }
    return min(24, 8 + CGFloat(workoutCount) * 4)
}

func phoneWeeklyBarColor(
    for date: Date,
    workoutCount: Int,
    calendar: Calendar = .current
) -> Color {
    guard workoutCount > 0 else { return Theme.phoneText.opacity(0.13) }
    if calendar.isDateInToday(date) { return Theme.accent }
    let palette = [Theme.phoneCoral, Theme.phoneSky, Theme.phoneLavender]
    let index = calendar.component(.weekday, from: date) - 1
    return palette[index % palette.count]
}

func phoneWeekdayLabel(for date: Date) -> String {
    switch Calendar.current.component(.weekday, from: date) {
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

struct V3RecentRecordsView: View {
    let records: [WorkoutRecord]
    let weeklySummary: WorkoutWeekSummary
    let restore: (WorkoutRecord) -> WorkoutConfigurationRestoreOutcome
    let openHealth: (() -> Void)?

    @Environment(\.openURL) private var openURL
    @State private var restoreMessage: String?

    private let calendar = Calendar.current

    init(
        records: [WorkoutRecord],
        weeklySummary: WorkoutWeekSummary,
        restore: @escaping (WorkoutRecord) -> WorkoutConfigurationRestoreOutcome,
        openHealth: (() -> Void)? = nil
    ) {
        self.records = records
        self.weeklySummary = weeklySummary
        self.restore = restore
        self.openHealth = openHealth
    }

    private var visibleRecords: [WorkoutRecord] {
        WorkoutRecordRetention.keepingLatest(
            records,
            currentWeekWorkoutCount: weeklySummary.workoutCount
        )
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                PhoneRecordsBackground().ignoresSafeArea()

                VStack(spacing: 0) {
                    header

                    ZStack(alignment: .bottom) {
                        if visibleRecords.isEmpty {
                            Text(phoneLocalized("phone.records.empty"))
                                .font(.system(size: 15, weight: .medium, design: .rounded))
                                .foregroundStyle(Theme.phoneText.opacity(0.55))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .accessibilityIdentifier("emptyRecords")
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 11) {
                                    weekSummary

                                    ForEach(visibleRecords) { record in
                                        card(for: record)
                                    }

                                    if visibleRecords.count >= WorkoutRecordRetention.limit(
                                        currentWeekWorkoutCount: weeklySummary.workoutCount
                                    ) {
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
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
                        summary.workoutCount,
                        formattedDuration(summary.durationSeconds)
                    )
                )
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.phoneText)
                .lineLimit(1)
                .minimumScaleFactor(0.72)

                Text(phoneWeeklyComparisonText(for: summary))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneSecondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            HStack(alignment: .bottom, spacing: 6) {
                ForEach(summary.days, id: \.date) { day in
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

    private func weekBar(_ day: WorkoutDaySummary) -> some View {
        let isToday = calendar.isDateInToday(day.date)
        let height = phoneWeeklyBarHeight(for: day.workoutCount)

        return VStack(spacing: 4) {
            Spacer(minLength: 0)

            Capsule()
                .fill(phoneWeeklyBarColor(for: day.date, workoutCount: day.workoutCount))
                .frame(width: 7, height: height)

            Text(phoneWeekdayLabel(for: day.date))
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
        let tile = recordTileTint(record)

        return ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(tile)

            RecordArtworkMark(kind: record.kind)
                .frame(width: 25, height: 25)
        }
        .frame(width: 38, height: 38)
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Theme.phoneText.opacity(0.05), lineWidth: 1)
        }
        .rotationEffect(.degrees(recordArtworkRotation(record.kind)))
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

    private func recordArtworkRotation(_ kind: WorkoutRecordKind) -> Double {
        switch kind {
        case .fixedCadence:
            -1.5
        case .stageTraining:
            -1.2
        case .runningPreset:
            1.1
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

private struct RecordArtworkMark: View {
    let kind: WorkoutRecordKind

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 32
            context.scaleBy(x: scale, y: scale)

            switch kind {
            case .fixedCadence:
                drawCadence(in: &context)
            case .stageTraining:
                drawStages(in: &context)
            case .runningPreset:
                drawPreset(in: &context)
            }
        }
    }

    private func drawCadence(in context: inout GraphicsContext) {
        let coral = Color(red: 255 / 255, green: 136 / 255, blue: 120 / 255)
        let coralLight = Color(red: 255 / 255, green: 184 / 255, blue: 168 / 255)

        context.fill(
            Path(ellipseIn: CGRect(x: 17, y: 2.5, width: 8, height: 8)),
            with: .color(coralLight)
        )

        var body = Path()
        body.move(to: CGPoint(x: 18.5, y: 11.5))
        body.addLine(to: CGPoint(x: 14.3, y: 17.4))
        body.addLine(to: CGPoint(x: 8.5, y: 18.5))
        context.stroke(
            body,
            with: .color(coral),
            style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
        )

        var lowerLimb = Path()
        lowerLimb.move(to: CGPoint(x: 14.8, y: 17.3))
        lowerLimb.addLine(to: CGPoint(x: 19.2, y: 20.5))
        lowerLimb.addLine(to: CGPoint(x: 22, y: 25.8))
        context.stroke(
            lowerLimb,
            with: .color(Theme.accent),
            style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
        )

        var upperLimb = Path()
        upperLimb.move(to: CGPoint(x: 11.8, y: 14.4))
        upperLimb.addLine(to: CGPoint(x: 16.6, y: 15.7))
        upperLimb.addLine(to: CGPoint(x: 20.8, y: 11.9))
        context.stroke(
            upperLimb,
            with: .color(Theme.phoneSky),
            style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
        )
    }

    private func drawPreset(in context: inout GraphicsContext) {
        var cloud = Path()
        cloud.move(to: CGPoint(x: 13, y: 25))
        cloud.addCurve(
            to: CGPoint(x: 6.7, y: 19.2),
            control1: CGPoint(x: 9.2, y: 25),
            control2: CGPoint(x: 6.7, y: 22.5)
        )
        cloud.addCurve(
            to: CGPoint(x: 13, y: 12.9),
            control1: CGPoint(x: 6.7, y: 15.7),
            control2: CGPoint(x: 9.5, y: 12.9)
        )
        cloud.addCurve(
            to: CGPoint(x: 18.9, y: 17.2),
            control1: CGPoint(x: 15.9, y: 12.9),
            control2: CGPoint(x: 18.2, y: 14.5)
        )
        cloud.addCurve(
            to: CGPoint(x: 20, y: 17.1),
            control1: CGPoint(x: 19.3, y: 17.2),
            control2: CGPoint(x: 19.6, y: 17.1)
        )
        cloud.addCurve(
            to: CGPoint(x: 25, y: 21.7),
            control1: CGPoint(x: 23, y: 17.1),
            control2: CGPoint(x: 25, y: 19.1)
        )
        cloud.addCurve(
            to: CGPoint(x: 20.4, y: 25),
            control1: CGPoint(x: 25, y: 24.1),
            control2: CGPoint(x: 23.2, y: 25)
        )
        cloud.closeSubpath()

        context.fill(cloud, with: .color(Theme.phoneSky.opacity(0.16)))
        context.stroke(
            cloud,
            with: .color(Theme.phoneSky),
            style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
        )
        context.fill(
            Path(ellipseIn: CGRect(x: 8.8, y: 15.8, width: 6.4, height: 6.4)),
            with: .color(Theme.workoutTime)
        )

        var rays = Path()
        rays.move(to: CGPoint(x: 5, y: 8))
        rays.addLine(to: CGPoint(x: 7, y: 9.2))
        rays.move(to: CGPoint(x: 15, y: 5))
        rays.addLine(to: CGPoint(x: 15, y: 7))
        context.stroke(
            rays,
            with: .color(Theme.accent),
            style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
        )
    }

    private func drawStages(in context: inout GraphicsContext) {
        context.fill(
            Path(ellipseIn: CGRect(x: 5, y: 5, width: 22, height: 22)),
            with: .color(Theme.phoneLavender.opacity(0.13))
        )
        context.stroke(
            Path(ellipseIn: CGRect(x: 9, y: 9, width: 14, height: 14)),
            with: .color(Theme.phoneLavender),
            style: StrokeStyle(lineWidth: 1.8)
        )
        context.fill(
            Path(ellipseIn: CGRect(x: 12.8, y: 12.8, width: 6.4, height: 6.4)),
            with: .color(Theme.accent)
        )

        var ticks = Path()
        ticks.move(to: CGPoint(x: 16, y: 3))
        ticks.addLine(to: CGPoint(x: 16, y: 7))
        ticks.move(to: CGPoint(x: 16, y: 25))
        ticks.addLine(to: CGPoint(x: 16, y: 29))
        ticks.move(to: CGPoint(x: 3, y: 16))
        ticks.addLine(to: CGPoint(x: 7, y: 16))
        ticks.move(to: CGPoint(x: 25, y: 16))
        ticks.addLine(to: CGPoint(x: 29, y: 16))
        context.stroke(
            ticks,
            with: .color(Theme.phoneCoral),
            style: StrokeStyle(lineWidth: 2, lineCap: .round)
        )
    }
}
