import SwiftUI
import TickyCore
import TickyLocalization

struct V3WatchWorkoutMetricsView: View {
    let presentation: V3WorkoutMetricsPresentation
    let adapt: AdaptiveLayout

    var body: some View {
        VStack(spacing: adapt(5)) {
            metricRow(presentation.cells[0], presentation.cells[1])
            metricRow(presentation.cells[2], presentation.cells[3])
        }
    }

    private func metricRow(
        _ first: V3WorkoutMetricCell,
        _ second: V3WorkoutMetricCell
    ) -> some View {
        HStack(spacing: adapt(5)) {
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

    private func metricCell(_ cell: V3WorkoutMetricCell) -> some View {
        VStack(alignment: .leading, spacing: adapt(1)) {
            HStack(alignment: .firstTextBaseline, spacing: adapt(2)) {
                Text(cell.value)
                    .font(.system(size: adapt(16), weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .allowsTightening(true)
                    .layoutPriority(1)

                Text(metricUnit(cell.id))
                    .font(.system(size: adapt(7), design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            HStack(spacing: adapt(2)) {
                if let systemImage = cell.systemImage {
                    Image(systemName: systemImage)
                }
                Text(metricName(cell.id))
            }
            .font(.system(size: adapt(8), design: .rounded))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(cell.accessibilityIdentifier)
    }
}
