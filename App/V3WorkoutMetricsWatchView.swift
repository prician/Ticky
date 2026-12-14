import SwiftUI
import TickyCore

struct V3WatchWorkoutMetricsView: View {
    let presentation: V3WorkoutMetricsPresentation
    let adapt: AdaptiveLayout

    var body: some View {
        VStack(spacing: adapt(7)) {
            metricRow(presentation.cells[0], presentation.cells[1])
            metricRow(presentation.cells[2], presentation.cells[3])
        }
    }

    private func metricRow(
        _ first: V3WorkoutMetricCell,
        _ second: V3WorkoutMetricCell
    ) -> some View {
        HStack(spacing: adapt(7)) {
            metricCell(first)
            metricCell(second)
        }
    }

    private func metricCell(_ cell: V3WorkoutMetricCell) -> some View {
        VStack(alignment: .leading, spacing: adapt(2)) {
            HStack(alignment: .firstTextBaseline, spacing: adapt(2)) {
                Text(cell.value)
                    .font(.system(size: adapt(30), weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .allowsTightening(true)
                    .layoutPriority(1)

                Text(cell.unit)
                    .font(.system(size: adapt(9), design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            HStack(spacing: adapt(2)) {
                if let systemImage = cell.systemImage {
                    Image(systemName: systemImage)
                }
                Text(cell.name)
            }
            .font(.system(size: adapt(9), design: .rounded))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(cell.accessibilityIdentifier)
    }
}
