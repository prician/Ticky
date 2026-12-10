import SwiftUI
import TickyCore

struct MetronomeView: View {
    let session: MetronomeSession
    @State private var showingEndConfirmation = false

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
                Text(statusTitle)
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

                Text("旋转表冠调节")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .opacity(session.state == .idle ? 1 : 0)
                    .accessibilityHidden(session.state != .idle)

                Spacer(minLength: 0)

                if session.state == .idle {
                    startButton
                } else {
                    sessionControls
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
        .confirmationDialog(
            "结束节拍会话？",
            isPresented: $showingEndConfirmation,
            titleVisibility: .visible
        ) {
            Button("结束", role: .destructive, action: endSession)
            Button("取消", role: .cancel) {}
        } message: {
            Text("确定结束本次节拍会话吗？")
        }
    }

    private var statusTitle: String {
        switch session.state {
        case .idle:
            "Ticky"
        case .playing:
            "节拍中"
        case .paused:
            "已暂停"
        }
    }

    private var startButton: some View {
        Button(action: session.start) {
            Text("开始")
                .font(.headline)
                .foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.accent)
                .clipShape(Capsule())
        }
        .frame(height: 50)
        .buttonStyle(.plain)
        .accessibilityIdentifier("startButton")
    }

    private var sessionControls: some View {
        GeometryReader { proxy in
            let spacing: CGFloat = 6
            let availableWidth = max(0, proxy.size.width - spacing)

            HStack(spacing: spacing) {
                controlButton(
                    title: session.state == .playing ? "暂停" : "继续",
                    background: Theme.accent,
                    foreground: Theme.onAccent,
                    action: togglePlayback
                )
                .frame(width: availableWidth * 2 / 3)
                .accessibilityIdentifier(
                    session.state == .playing ? "pauseButton" : "resumeButton"
                )

                controlButton(
                    title: "结束",
                    background: Theme.secondaryButton,
                    foreground: Theme.onSecondaryButton,
                    action: { showingEndConfirmation = true }
                )
                .frame(width: availableWidth / 3)
                .accessibilityIdentifier("endButton")
            }
        }
        .frame(height: 50)
    }

    private func controlButton(
        title: String,
        background: Color,
        foreground: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(background)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func togglePlayback() {
        do {
            if session.state == .playing {
                try session.pause()
            } else {
                try session.resume()
            }
        } catch {}
    }

    private func endSession() {
        do {
            try session.end()
        } catch {}
    }
}
