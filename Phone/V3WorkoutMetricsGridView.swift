import SwiftUI
import TickyCore

struct V3WorkoutMetricsGridView: View {
    let presentation: V3WorkoutMetricsPresentation

    private let columns = [
        GridItem(.flexible(), spacing: 24, alignment: .leading),
        GridItem(.flexible(), spacing: 24, alignment: .leading),
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 28) {
            ForEach(presentation.cells) { cell in
                metricCell(cell)
            }
        }
    }

    private func metricCell(_ cell: V3WorkoutMetricCell) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(cell.value)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text(cell.unit)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }

            HStack(spacing: 5) {
                if let systemImage = cell.systemImage {
                    Image(systemName: systemImage)
                }
                Text(cell.name)
            }
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(cell.accessibilityIdentifier)
    }
}
