import SwiftUI
import TickyCore

struct MetronomeView: View {
    let session: MetronomeSession

    private var crownBPM: Binding<Double> {
        Binding(
            get: { Double(session.bpm.value) },
            set: { session.setBPM(Int($0.rounded())) }
        )
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 6) {
                Text(session.state == .idle ? "Ticky" : "节拍中")
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .foregroundStyle(session.state == .idle ? Color.primary : Theme.accent)

                Spacer(minLength: 0)

                VStack(spacing: 0) {
                    Text(session.bpm.value, format: .number)
                        .font(.system(size: 56, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.75)
                        .accessibilityIdentifier("bpmValue")
                    Text("BPM")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if session.state == .idle {
                    Text("旋转表冠调节")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                if session.state == .idle {
                    Button(action: session.start) {
                        Text("开始")
                            .font(.headline)
                            .foregroundStyle(Theme.onAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.accent)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("startButton")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        .digitalCrownRotation(
            crownBPM,
            from: Double(BPM.minimum),
            through: Double(BPM.maximum),
            by: 1,
            sensitivity: .low,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
    }
}
