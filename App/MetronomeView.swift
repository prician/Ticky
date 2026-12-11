import SwiftUI
import TickyCore

struct MetronomeView: View {
    let session: MetronomeSession
    @State private var showingEndConfirmation = false
    @State private var showingRhythmSelection = false

    private var crownBPM: Binding<Double> {
        Binding(
            get: { Double(session.bpm.value) },
            set: {
                guard session.error == nil else { return }
                session.setBPM(Int($0.rounded()))
            }
        )
    }

    var body: some View {
        AdaptiveLayoutReader(referenceWidth: 184) { adapt in
            ZStack {
                Theme.background.ignoresSafeArea()

                if session.error == .audioRouteUnavailable {
                    routeErrorView(adapt: adapt)
                } else {
                    sessionView(adapt: adapt)
                }
            }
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
        .sheet(isPresented: $showingRhythmSelection) {
            WatchRhythmSelectionView(
                session: session,
                isPresented: $showingRhythmSelection
            )
        }
    }

    private func sessionView(adapt: AdaptiveLayout) -> some View {
        VStack(spacing: adapt(6)) {
            if session.state == .idle {
                Button {
                    showingRhythmSelection = true
                } label: {
                    Text(session.currentRhythm.displayName)
                        .font(.system(size: adapt(13), weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("currentRhythmButton")
            } else {
                Text(statusTitle)
                    .font(.system(size: adapt(13), weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.accent)
            }

            Spacer(minLength: 0)

            VStack(spacing: adapt(1)) {
                Text(session.bpm.value, format: .number)
                    .font(.system(size: adapt(56), weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.75)
                    .accessibilityIdentifier("bpmValue")
                Text("BPM")
                    .font(.system(size: adapt(11), design: .rounded))
                    .foregroundStyle(.secondary)
            }

            Text("旋转表冠调节")
                .font(.system(size: adapt(11), design: .rounded))
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            if session.state == .idle {
                startButton(adapt: adapt)
            } else {
                sessionControls(adapt: adapt)
            }
        }
        .padding(.horizontal, adapt(12))
        .padding(.vertical, adapt(4))
    }

    private func routeErrorView(adapt: AdaptiveLayout) -> some View {
        VStack(spacing: adapt(10)) {
            Spacer(minLength: 0)

            Text("请连接耳机")
                .font(.system(size: adapt(18), weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("audioRouteError")

            Spacer(minLength: 0)

            capsuleButton(
                title: "重试",
                background: Theme.accent,
                foreground: Theme.onAccent,
                height: adapt(46),
                fontSize: adapt(17),
                action: session.retry
            )
            .accessibilityIdentifier("retryButton")

            Button(action: session.dismissError) {
                Text("返回")
                    .font(.system(size: adapt(15), weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.plain)
            .frame(height: adapt(44))
            .accessibilityIdentifier("returnButton")
        }
        .padding(.horizontal, adapt(12))
        .padding(.vertical, adapt(4))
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

    private func startButton(adapt: AdaptiveLayout) -> some View {
        capsuleButton(
            title: "开始",
            background: Theme.accent,
            foreground: Theme.onAccent,
            height: adapt(50),
            fontSize: adapt(17),
            action: session.start
        )
        .accessibilityIdentifier("startButton")
    }

    private func sessionControls(adapt: AdaptiveLayout) -> some View {
        GeometryReader { proxy in
            let spacing = adapt(6)
            let availableWidth = max(0, proxy.size.width - spacing)

            HStack(spacing: spacing) {
                capsuleButton(
                    title: session.state == .playing ? "暂停" : "继续",
                    background: Theme.accent,
                    foreground: Theme.onAccent,
                    height: adapt(50),
                    fontSize: adapt(17),
                    action: togglePlayback
                )
                .frame(width: availableWidth * 2 / 3)
                .accessibilityIdentifier(
                    session.state == .playing ? "pauseButton" : "resumeButton"
                )

                capsuleButton(
                    title: "结束",
                    background: Theme.secondaryButton,
                    foreground: Theme.onSecondaryButton,
                    height: adapt(50),
                    fontSize: adapt(17),
                    action: { showingEndConfirmation = true }
                )
                .frame(width: availableWidth / 3)
                .accessibilityIdentifier("endButton")
            }
        }
        .frame(height: adapt(50))
    }

    private func capsuleButton(
        title: String,
        background: Color,
        foreground: Color,
        height: CGFloat,
        fontSize: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(background)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(height: height)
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

private struct WatchRhythmSelectionView: View {
    let session: MetronomeSession
    @Binding var isPresented: Bool

    private var candidates: [RhythmCandidate] {
        RecentRhythmCandidates(
            currentSelection: session.currentRhythm,
            sessionRecords: session.sessionRecords
        ).candidates
    }

    var body: some View {
        NavigationStack {
            List(candidates) { candidate in
                Button {
                    switch candidate.source {
                    case .recentSelection:
                        isPresented = false
                    case .recentUse:
                        guard let recordID = candidate.recordID,
                              session.loadSessionRecord(id: recordID) == .selected
                        else {
                            return
                        }
                        isPresented = false
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(candidate.rhythm.displayName)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                        HStack(spacing: 4) {
                            Text(candidate.source.displayName)
                            Text("·")
                            Text(candidate.rhythm.stageSummary)
                        }
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(
                    "rhythmSelectionRow_\(candidate.rhythm.id.uuidString)"
                )
            }
            .navigationTitle("选择节奏")
        }
    }
}

private extension RhythmCandidateSource {
    var displayName: String {
        switch self {
        case .recentSelection:
            "最近选择"
        case .recentUse:
            "最近使用"
        }
    }
}

private extension Rhythm {
    var stageSummary: String {
        if let bpm = singleStageBPM {
            return "\(bpm.value) BPM"
        }
        return "\(stages.count) 个阶段"
    }
}
