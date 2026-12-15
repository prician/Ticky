import SwiftUI
import TickyCore
import TickyLocalization

struct V3WorkoutMetricsGridView: View {
    let presentation: V3WorkoutMetricsPresentation

    private let columns = [
        GridItem(.flexible(), spacing: 10, alignment: .leading),
        GridItem(.flexible(), spacing: 10, alignment: .leading),
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(presentation.cells) { cell in
                metricCell(cell)
            }
        }
    }

    private func metricName(_ id: V3WorkoutMetricID) -> String {
        switch id {
        case .distance:
            sharedLocalized("metric.distance")
        case .energy:
            sharedLocalized("metric.energy")
        case .pace:
            sharedLocalized("metric.pace")
        case .heartRate:
            sharedLocalized("metric.heart_rate")
        }
    }

    private func metricUnit(_ id: V3WorkoutMetricID) -> String {
        switch id {
        case .distance:
            sharedLocalized("metric.unit.kilometers")
        case .energy:
            sharedLocalized("metric.unit.kilocalories")
        case .pace:
            sharedLocalized("metric.unit.per_kilometer")
        case .heartRate:
            sharedLocalized("metric.unit.heart_rate")
        }
    }

    private func metricCell(_ cell: V3WorkoutMetricCell) -> some View {
        let tint = metricTint(cell.id)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: cell.systemImage ?? metricSymbol(cell.id))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 26, height: 26)
                    .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))

                Text(metricName(cell.id))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneSecondaryText)
                    .lineLimit(1)
            }

            HStack(alignment: .lastTextBaseline, spacing: 5) {
                Text(cell.value)
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.phoneText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)

                Text(metricUnit(cell.id))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.phoneSecondaryText)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .stroke(tint.opacity(0.2), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(cell.accessibilityIdentifier)
    }

    private func metricTint(_ id: V3WorkoutMetricID) -> Color {
        switch id {
        case .distance:
            Theme.phoneSkyInk
        case .energy:
            Theme.phoneCoralInk
        case .pace:
            Theme.phoneLavenderInk
        case .heartRate:
            Theme.phoneMintInk
        }
    }

    private func metricSymbol(_ id: V3WorkoutMetricID) -> String {
        switch id {
        case .distance:
            "figure.walk"
        case .energy:
            "flame.fill"
        case .pace:
            "speedometer"
        case .heartRate:
            "heart.fill"
        }
    }
}
