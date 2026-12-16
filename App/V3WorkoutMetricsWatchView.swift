import SwiftUI
import TickyCore
import TickyLocalization

struct V3WatchWorkoutMetricsView: View {
    let presentation: V3WorkoutMetricsPresentation
    let adapt: AdaptiveLayout

    var body: some View {
        VStack(spacing: adapt(3)) {
            metricRow(presentation.cells[0], presentation.cells[1])
            metricRow(presentation.cells[2], presentation.cells[3])
        }
    }

    private func metricRow(
        _ first: V3WorkoutMetricCell,
        _ second: V3WorkoutMetricCell
    ) -> some View {
        HStack(spacing: adapt(6)) {
            metricCell(first)
            metricCell(second)
        }
    }

    private func metricName(_ id: V3WorkoutMetricID) -> String {
        switch id {
        case .distance:
            WatchLocalization.sharedText("metric.distance")
        case .energy:
            WatchLocalization.sharedText("metric.energy")
        case .pace:
            WatchLocalization.sharedText("metric.pace")
        case .heartRate:
            WatchLocalization.sharedText("metric.heart_rate")
        }
    }

    private func metricUnit(_ id: V3WorkoutMetricID) -> String {
        switch id {
        case .distance:
            WatchLocalization.sharedText("metric.unit.kilometers")
        case .energy:
            WatchLocalization.sharedText("metric.unit.kilocalories")
        case .pace:
            WatchLocalization.sharedText("metric.unit.per_kilometer")
        case .heartRate:
            WatchLocalization.sharedText("metric.unit.heart_rate")
        }
    }

    private func metricSymbol(_ id: V3WorkoutMetricID) -> String {
        switch id {
        case .distance:
            "location"
        case .energy:
            "flame"
        case .pace:
            "timer"
        case .heartRate:
            "heart"
        }
    }

    private func metricTint(_ id: V3WorkoutMetricID) -> Color {
        switch id {
        case .distance:
            Theme.phoneSky
        case .energy:
            Theme.phoneCoral
        case .pace:
            Theme.phoneLavender
        case .heartRate:
            Theme.accent
        }
    }

    private func metricCell(_ cell: V3WorkoutMetricCell) -> some View {
        VStack(alignment: .leading, spacing: adapt(1)) {
            HStack(spacing: adapt(2)) {
                Image(systemName: metricSymbol(cell.id))
                    .font(.system(size: adapt(12), weight: .semibold))
                    .foregroundStyle(metricTint(cell.id))
                    .accessibilityHidden(true)

                Text(metricName(cell.id))
                    .font(.system(size: adapt(12), weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if showsUnitInCaption(cell.id) {
                    Text(metricUnit(cell.id))
                        .font(.system(size: adapt(10), weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }

            if showsUnitInCaption(cell.id) {
                metricValue(cell.value)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: adapt(2)) {
                    metricValue(cell.value)

                    Text(metricUnit(cell.id))
                        .font(.system(size: adapt(10), weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .layoutPriority(2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(cell.accessibilityIdentifier)
    }

    private func metricValue(_ value: String) -> some View {
        Text(value)
            .font(.system(size: adapt(22), weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .allowsTightening(true)
            .layoutPriority(1)
    }

    private func showsUnitInCaption(_ id: V3WorkoutMetricID) -> Bool {
        id != .heartRate
    }
}
