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
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(cell.value)
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)

                Text(cell.unit)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneText.opacity(0.55))
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                if let systemImage = cell.systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(cell.name)
            }
            .font(.system(size: 16, weight: .medium, design: .rounded))
            .foregroundStyle(Theme.phoneText.opacity(0.55))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(cell.accessibilityIdentifier)
    }
}
