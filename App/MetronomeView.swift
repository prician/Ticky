import Foundation
import SwiftUI
import TickyCore

struct MetronomeView: View {
    let session: MetronomeSession
    @State private var showingEndConfirmation = false
    @State private var showingRhythmSelection = false
    @State private var showingStageProgress = false
    @State private var showingSessionTimer = false

    private var crownBPM: Binding<Double> {
        Binding(
            get: { Double(session.bpm.value) },
            set: {
                session.setBPMFromDigitalCrown(Int($0.rounded()))
            }
        )
    }

    var body: some View {
        AdaptiveLayoutReader(referenceWidth: 184) { adapt in
            ZStack {
                Theme.background.ignoresSafeArea()

                if let error = session.error {
                    playbackErrorView(error, adapt: adapt)
                } else {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        sessionView(adapt: adapt)
                    }
                }
            }
        }
        .focusable()
        .digitalCrownRotation(
            crownBPM,
            from: Double(BPM.minimum),
            through: Double(BPM.maximum),
            by: 1,
            sensitivity: .low,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .task(id: session.state) {
            guard session.state == .playing else { return }

            while !Task.isCancelled, session.state == .playing {
                session.refreshExecutionProgress()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onChange(of: session.state) { _, state in
            if state == .idle {
                showingStageProgress = false
            }
        }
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
        .sheet(isPresented: $showingSessionTimer) {
            WatchSessionTimerSelectionView(
                session: session,
                isPresented: $showingSessionTimer
            )
        }
    }

    private func sessionView(adapt: AdaptiveLayout) -> some View {
        Group {
            if session.state != .idle, showingStageProgress, isMultiStage {
                stageProgressView(adapt: adapt)
            } else {
                executionView(adapt: adapt)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(stageProgressSwipe)
    }

    private func executionView(adapt: AdaptiveLayout) -> some View {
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

            HStack(alignment: .lastTextBaseline, spacing: adapt(4)) {
                Text(session.bpm.value, format: .number)
                    .font(.system(size: adapt(56), weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.75)
                    .accessibilityIdentifier("bpmValue")
                Text("spm")
                    .font(.system(size: adapt(11), design: .rounded))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("bpmUnit")
            }

            if session.state == .idle, session.currentRhythm.isSingleStage {
                Button {
                    showingSessionTimer = true
                } label: {
                    Text("计时 \(session.singleStageTimer.title)")
                        .font(.system(size: adapt(11), weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.onSecondaryButton)
                        .padding(.horizontal, adapt(8))
                        .padding(.vertical, adapt(3))
                        .background(Theme.secondaryButton, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sessionTimerPicker")
            }

            if session.state != .idle {
                Text("运动 \(formattedDuration(session.executionDurationSeconds))")
                    .font(.system(size: adapt(12), weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("executionDurationValue")
            }

            if isMultiStage {
                VStack(spacing: adapt(1)) {
                    Text(session.currentStageName ?? "")
                        .font(.system(size: adapt(13), weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                        .accessibilityIdentifier("currentStageName")
                    Text("剩余 \(formattedDuration(session.stageRemainingSeconds))")
                        .font(.system(size: adapt(11), design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("stageRemainingValue")
                }
            }

            if session.state == .idle {
                Text("旋转表冠调节")
                    .font(.system(size: adapt(11), design: .rounded))
                    .foregroundStyle(.secondary)
            }

            if isMultiStage {
                Text("左滑查看阶段")
                    .font(.system(size: adapt(10), design: .rounded))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("showStageProgressHint")
            }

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

    private func stageProgressView(adapt: AdaptiveLayout) -> some View {
        let stages = session.activeSnapshot?.rhythm.stages ?? []

        return VStack(alignment: .leading, spacing: adapt(6)) {
            HStack {
                Text("阶段进度")
                    .font(.system(size: adapt(13), weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.accent)
                Spacer(minLength: 0)
                Text("\(session.activeStageIndex + 1)/\(stages.count)")
                    .font(.system(size: adapt(11), weight: .medium, design: .rounded))
                    .monospacedDigit()
            }

            ScrollView {
                VStack(spacing: adapt(5)) {
                    ForEach(Array(stages.enumerated()), id: \.element.id) { index, stage in
                        HStack(spacing: adapt(5)) {
                            Circle()
                                .fill(index == session.activeStageIndex ? Theme.accent : Color.secondary)
                                .frame(width: adapt(5), height: adapt(5))
                            Text(stage.name)
                                .font(.system(size: adapt(12), weight: .semibold, design: .rounded))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Text("\(stage.bpm.value)")
                                .font(.system(size: adapt(10), design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(
                            index == session.activeStageIndex ? Color.primary : Color.secondary
                        )
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("stageProgressRow_\(index)")
                        .accessibilityValue(
                            index == session.activeStageIndex ? "当前阶段" : "未开始或已完成"
                        )
                    }
                }
            }

            Text("右滑返回")
                .font(.system(size: adapt(10), design: .rounded))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(.horizontal, adapt(12))
        .padding(.vertical, adapt(4))
        .accessibilityIdentifier("stageProgress")
    }

    private var stageProgressSwipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onEnded { value in
                guard isMultiStage, session.state != .idle,
                      abs(value.translation.width) > abs(value.translation.height) else {
                    return
                }

                withAnimation(.easeInOut(duration: 0.2)) {
                    if value.translation.width < -30 {
                        showingStageProgress = true
                    } else if value.translation.width > 30 {
                        showingStageProgress = false
                    }
                }
            }
    }

    private var isMultiStage: Bool {
        (session.activeSnapshot?.rhythm.stages.count ?? 0) > 1
    }

    private func formattedDuration(_ seconds: TimeInterval) -> String {
        let totalSeconds = max(0, Int(seconds.rounded(.down)))
        return String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    private func playbackErrorView(
        _ error: MetronomeSessionError,
        adapt: AdaptiveLayout
    ) -> some View {
        let message = error == .audioRouteUnavailable
            ? "请连接耳机"
            : "无法播放节拍"

        return VStack(spacing: adapt(10)) {
            Spacer(minLength: 0)

            Text(message)
                .font(.system(size: adapt(18), weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .accessibilityIdentifier(
                    error == .audioRouteUnavailable
                        ? "audioRouteError"
                        : "audioPlaybackError"
                )

            if error == .audioPlaybackFailed,
               let diagnostic = session.audioPlaybackFailureDiagnostic {
                Text(diagnostic)
                    .font(.system(size: adapt(9), design: .monospaced))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(5)
                    .minimumScaleFactor(0.55)
                    .accessibilityIdentifier("audioPlaybackDiagnostic")
            }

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

private struct WatchSessionTimerSelectionView: View {
    let session: MetronomeSession
    @Binding var isPresented: Bool
    @State private var customMinutes: Int

    init(session: MetronomeSession, isPresented: Binding<Bool>) {
        self.session = session
        _isPresented = isPresented
        _customMinutes = State(initialValue: session.singleStageTimer.minutes ?? 15)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("单段会话计时") {
                    timerOptionButton(.off)
                    ForEach(SingleStageSessionTimer.presets, id: \.self) { timer in
                        timerOptionButton(timer)
                    }
                }

                Section("自定义") {
                    Stepper("\(customMinutes) 分钟", value: $customMinutes, in: 1...180)
                        .accessibilityIdentifier("sessionTimerCustomMinutes")
                    Button("使用 \(customMinutes) 分钟") {
                        guard let timer = SingleStageSessionTimer(customMinutes: customMinutes),
                              session.setSingleStageTimer(timer) else {
                            return
                        }
                        isPresented = false
                    }
                    .accessibilityIdentifier("sessionTimerCustomApplyButton")
                }
            }
            .navigationTitle("计时")
        }
    }

    private func timerOptionButton(_ timer: SingleStageSessionTimer) -> some View {
        Button {
            session.setSingleStageTimer(timer)
            isPresented = false
        } label: {
            HStack {
                Text(timer.title)
                Spacer()
                if session.singleStageTimer == timer {
                    Image(systemName: "checkmark")
                }
            }
        }
        .accessibilityIdentifier(timerAccessibilityIdentifier(timer))
    }

    private func timerAccessibilityIdentifier(_ timer: SingleStageSessionTimer) -> String {
        switch timer {
        case .off:
            "sessionTimerOptionOff"
        case .minutes(let minutes):
            "sessionTimerOption\(minutes)"
        }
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
