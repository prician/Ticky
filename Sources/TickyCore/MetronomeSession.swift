import Foundation
import Observation

@MainActor
public protocol AudioPlaybackService: AnyObject {
    var onAudioRouteFailure: (() -> Void)? { get set }
    var lastFailureDiagnostic: String? { get }
    func start(bpm: BPM) throws
    func changeBPM(to bpm: BPM) throws
    func changeBPM(to bpm: BPM, restartsAccentCycle: Bool) throws
    func pause() throws
    func resume() throws
    func stop() throws
}

public extension AudioPlaybackService {
    var lastFailureDiagnostic: String? { nil }

    func changeBPM(to bpm: BPM) throws {}

    func changeBPM(to bpm: BPM, restartsAccentCycle: Bool) throws {
        try changeBPM(to: bpm)
    }
}

public enum MetronomeSessionState: Equatable {
    case idle
    case playing
    case paused
}

public enum MetronomeSessionError: Error, Equatable, Sendable {
    case audioRouteUnavailable
    case audioPlaybackFailed
}

public enum AudioPlaybackServiceError: Error, Equatable, Sendable {
    case routeUnavailable
    case playbackFailed
}

@MainActor
@Observable
public final class MetronomeSession {
    public private(set) var state: MetronomeSessionState = .idle
    public private(set) var error: MetronomeSessionError?
    public private(set) var audioPlaybackFailureDiagnostic: String?
    public var onWorkoutRecordCreated: ((WorkoutRecord) -> Void)?
    public var onStageTransition: (() -> Void)?
    public var onSingleStageTimerExpired: (() -> Void)?
    public private(set) var singleStageTimer: SingleStageSessionTimer = .off
    public private(set) var workoutMode: WorkoutMode = .fixedCadence
    public private(set) var fixedCadenceConfiguration: FixedCadenceConfiguration
    public private(set) var stageTrainingStages: [WorkoutStage] = []
    public private(set) var executionSnapshot: WorkoutExecutionSnapshot?
    public private(set) var completionDecision: WorkoutCompletionDecision?
    public var onWorkoutCompletionDecision: ((WorkoutCompletionDecision) -> Void)?

    private let audioPlaybackService: any AudioPlaybackService
    private let bpmStorage: any BPMStorage
    private let clock: any MetronomeSessionClock
    private var accumulatedPlaybackSeconds: TimeInterval = 0
    private var playbackStartedAt: Date?
    private var lastExecutionDurationSeconds: TimeInterval = 0
    private var lastAppliedStageIndex = 0
    private var liveSessionBPM: BPM?
    private var activeSingleStageTimerDurationSeconds: TimeInterval?
    private var isOpenEndedWorkout = false
    private var isAudioOwner = false

    public var bpm: BPM {
        if state != .idle, let executionSnapshot {
            return liveSessionBPM
                ?? activeWorkoutStage?.bpm
                ?? executionSnapshot.initialBPM
        }
        if workoutMode == .stageTraining {
            return stageTrainingStages.first?.bpm ?? fixedCadenceConfiguration.bpm
        }
        return fixedCadenceConfiguration.bpm
    }

    public var activeStageIndex: Int {
        guard let snapshot = executionSnapshot, snapshot.mode == .stageTraining else {
            return 0
        }
        return Self.stageIndex(at: executionDurationSeconds, stages: snapshot.stages)
    }

    public var isSingleStageTimerAvailable: Bool {
        if state != .idle, let executionSnapshot {
            return executionSnapshot.mode == .fixedCadence
        }
        return workoutMode == .fixedCadence
    }

    public var timerRemainingSeconds: TimeInterval? {
        guard isSingleStageTimerAvailable,
              let activeSingleStageTimerDurationSeconds else {
            return nil
        }
        return max(0, activeSingleStageTimerDurationSeconds - executionDurationSeconds)
    }

    public var stageRemainingSeconds: TimeInterval {
        guard let snapshot = executionSnapshot,
              snapshot.mode == .stageTraining,
              let stage = activeWorkoutStage else {
            return 0
        }
        let startsAt = snapshot.stages.prefix(activeStageIndex)
            .reduce(0) { $0 + TimeInterval($1.durationSeconds) }
        return max(
            0,
            TimeInterval(stage.durationSeconds) - (executionDurationSeconds - startsAt)
        )
    }

    public var executionDurationSeconds: TimeInterval {
        guard state != .idle else { return lastExecutionDurationSeconds }

        let runningSeconds: TimeInterval
        if state == .playing, let playbackStartedAt {
            runningSeconds = max(0, clock.now().timeIntervalSince(playbackStartedAt))
        } else {
            runningSeconds = 0
        }
        return accumulatedPlaybackSeconds + runningSeconds
    }

    public init(
        audioPlaybackService: any AudioPlaybackService,
        bpmStorage: any BPMStorage,
        clock: any MetronomeSessionClock = SystemMetronomeSessionClock()
    ) {
        let initialBPM = bpmStorage.loadBPM()
            .flatMap(BPM.init)
            .flatMap { $0.isValidFixedCadence ? $0 : nil }
            ?? .defaultValue
        self.audioPlaybackService = audioPlaybackService
        self.bpmStorage = bpmStorage
        self.clock = clock
        self.fixedCadenceConfiguration = FixedCadenceConfiguration(bpm: initialBPM)
        audioPlaybackService.onAudioRouteFailure = { [weak self] in
            self?.handleAudioRouteFailure()
        }
    }

    @discardableResult
    public func configureFixedCadence(
        bpm: BPM,
        singleStageTimer: SingleStageSessionTimer = .off
    ) -> Bool {
        guard state == .idle,
              bpm.isValidFixedCadence,
              singleStageTimer.isValid else {
            return false
        }
        workoutMode = .fixedCadence
        fixedCadenceConfiguration = FixedCadenceConfiguration(
            bpm: bpm,
            singleStageTimer: singleStageTimer
        )
        self.singleStageTimer = singleStageTimer
        liveSessionBPM = nil
        bpmStorage.saveBPM(bpm)
        return true
    }

    @discardableResult
    public func configureStageTraining(_ stages: [WorkoutStage]) -> Bool {
        guard state == .idle, (2...5).contains(stages.count) else { return false }
        workoutMode = .stageTraining
        stageTrainingStages = stages
        singleStageTimer = .off
        liveSessionBPM = nil
        return true
    }

    @discardableResult
    public func setWorkoutMode(_ mode: WorkoutMode) -> Bool {
        guard state == .idle else { return false }
        switch mode {
        case .fixedCadence:
            workoutMode = .fixedCadence
        case .stageTraining:
            guard (2...5).contains(stageTrainingStages.count) else { return false }
            workoutMode = .stageTraining
        }
        return true
    }

    public func makeExecutionSnapshot() -> WorkoutExecutionSnapshot? {
        let capturedAt = clock.now()
        switch workoutMode {
        case .fixedCadence:
            return WorkoutExecutionSnapshot(
                mode: .fixedCadence,
                stages: [],
                initialBPM: fixedCadenceConfiguration.bpm,
                singleStageTimer: fixedCadenceConfiguration.singleStageTimer,
                recordKind: .fixedCadence,
                capturedAt: capturedAt
            )
        case .stageTraining:
            guard (2...5).contains(stageTrainingStages.count),
                  let firstStage = stageTrainingStages.first else {
                return nil
            }
            return WorkoutExecutionSnapshot(
                mode: .stageTraining,
                stages: stageTrainingStages,
                initialBPM: firstStage.bpm,
                singleStageTimer: nil,
                recordKind: .stageTraining,
                capturedAt: capturedAt
            )
        }
    }

    @discardableResult
    public func beginWorkout() -> Bool {
        startWorkout()
    }

    @discardableResult
    public func startWorkout() -> Bool {
        guard state == .idle, let snapshot = makeExecutionSnapshot() else { return false }
        return startWorkout(using: snapshot)
    }

    @discardableResult
    public func startWorkout(using snapshot: WorkoutExecutionSnapshot) -> Bool {
        startWorkout(
            using: snapshot,
            elapsedSeconds: 0,
            isPaused: false,
            currentBPM: nil,
            playsAudio: true
        )
    }

    @discardableResult
    public func startWorkout(
        using snapshot: WorkoutExecutionSnapshot,
        elapsedSeconds: TimeInterval,
        isPaused: Bool,
        currentBPM: BPM? = nil,
        playsAudio: Bool = true
    ) -> Bool {
        guard state == .idle else { return false }
        guard snapshot.mode == .fixedCadence
            ? snapshot.stages.isEmpty
                && snapshot.singleStageTimer != nil
                && snapshot.initialBPM.isValidFixedCadence
            : (2...5).contains(snapshot.stages.count)
                && snapshot.singleStageTimer == nil else {
            return false
        }

        workoutMode = snapshot.mode
        switch snapshot.mode {
        case .fixedCadence:
            fixedCadenceConfiguration = FixedCadenceConfiguration(
                bpm: snapshot.initialBPM,
                singleStageTimer: snapshot.singleStageTimer ?? .off
            )
            singleStageTimer = snapshot.singleStageTimer ?? .off
        case .stageTraining:
            stageTrainingStages = snapshot.stages
            singleStageTimer = .off
        }
        guard startPlayback(
            executionSnapshot: snapshot,
            playsAudio: playsAudio
        ) else {
            return false
        }

        let elapsed = max(0, elapsedSeconds)
        accumulatedPlaybackSeconds = elapsed
        lastExecutionDurationSeconds = elapsed
        switch snapshot.mode {
        case .fixedCadence:
            let restoredBPM = currentBPM ?? snapshot.initialBPM
            if restoredBPM != snapshot.initialBPM,
               restoredBPM.isValidFixedCadence {
                if !playsAudio ||
                    (try? audioPlaybackService.changeBPM(
                        to: restoredBPM,
                        restartsAccentCycle: false
                    )) != nil {
                    liveSessionBPM = restoredBPM
                }
            }
        case .stageTraining:
            let stageIndex = Self.stageIndex(at: elapsed, stages: snapshot.stages)
            let stageBPM = currentBPM ?? snapshot.stages[safe: stageIndex]?.bpm
                ?? snapshot.initialBPM
            if stageBPM != snapshot.initialBPM {
                if !playsAudio ||
                    (try? audioPlaybackService.changeBPM(
                        to: stageBPM,
                        restartsAccentCycle: true
                    )) != nil {
                    liveSessionBPM = stageBPM
                }
            }
            lastAppliedStageIndex = stageIndex
        }
        if isPaused {
            if playsAudio {
                try? audioPlaybackService.pause()
            }
            playbackStartedAt = nil
            state = .paused
        }
        return true
    }

    @discardableResult
    public func resolveWorkoutCompletion(
        _ action: WorkoutCompletionAction,
        recordID: UUID? = nil
    ) throws -> Bool {
        guard state == .paused, let decision = completionDecision,
              decision.actions.contains(action) else {
            return false
        }
        switch action {
        case .continueWorkout:
            if isAudioOwner {
                try audioPlaybackService.resume()
            }
            completionDecision = nil
            isOpenEndedWorkout = true
            playbackStartedAt = clock.now()
            state = .playing
            return true
        case .finishAndSave:
            if isAudioOwner {
                try audioPlaybackService.stop()
            }
            finishSession(error: nil, completesRecord: true, recordID: recordID)
            return true
        }
    }

    /// Mirrors an authoritative shared-workout state into the local audio session.
    public func synchronizeSharedWorkoutState(
        elapsedSeconds: TimeInterval,
        isPaused: Bool,
        currentBPM: BPM?,
        stageIndex: Int? = nil
    ) {
        guard state != .idle, executionSnapshot != nil else { return }

        let elapsed = max(0, elapsedSeconds)
        accumulatedPlaybackSeconds = elapsed
        lastExecutionDurationSeconds = elapsed
        if let stageIndex {
            lastAppliedStageIndex = stageIndex
        }

        if isPaused {
            if state == .playing {
                if isAudioOwner {
                    try? audioPlaybackService.pause()
                }
            }
            playbackStartedAt = nil
            state = .paused
        } else {
            if completionDecision != nil {
                isOpenEndedWorkout = true
            }
            completionDecision = nil
            if state == .paused {
                if isAudioOwner {
                    try? audioPlaybackService.resume()
                }
            }
            playbackStartedAt = clock.now()
            state = .playing
        }

        if let currentBPM {
            if !isAudioOwner {
                liveSessionBPM = currentBPM
            } else if (try? audioPlaybackService.changeBPM(
                to: currentBPM,
                restartsAccentCycle: false
            )) != nil {
                liveSessionBPM = currentBPM
            }
        }

        if isPaused,
           !isOpenEndedWorkout,
           completionDecision == nil,
           let snapshot = executionSnapshot,
           let reason = sharedCompletionReason(for: snapshot, elapsed: elapsed) {
            let decision = WorkoutCompletionDecision(
                reason: reason,
                bpm: currentBPM ?? bpm
            )
            completionDecision = decision
            onWorkoutCompletionDecision?(decision)
        }
    }

    public func setBPMFromDigitalCrown(_ value: Int) {
        guard error == nil else { return }
        if state == .idle || (state == .paused && completionDecision == nil) {
            setBPM(value)
        }
    }

    public func setBPM(_ value: Int) {
        guard let bpm = BPM(value) else { return }
        if state == .idle {
            guard workoutMode == .fixedCadence, bpm.isValidFixedCadence else { return }
            fixedCadenceConfiguration = FixedCadenceConfiguration(
                bpm: bpm,
                singleStageTimer: fixedCadenceConfiguration.singleStageTimer
            )
            bpmStorage.saveBPM(bpm)
            return
        }

        guard state == .paused, completionDecision == nil else { return }
        if workoutMode == .fixedCadence {
            guard bpm.isValidFixedCadence else { return }
        }
        if isAudioOwner,
           (try? audioPlaybackService.changeBPM(
               to: bpm,
               restartsAccentCycle: false
           )) == nil {
            return
        }
        liveSessionBPM = bpm
        if workoutMode == .fixedCadence {
            fixedCadenceConfiguration = FixedCadenceConfiguration(
                bpm: bpm,
                singleStageTimer: fixedCadenceConfiguration.singleStageTimer
            )
            bpmStorage.saveBPM(bpm)
        }
    }

    @discardableResult
    public func setSingleStageTimer(_ timer: SingleStageSessionTimer) -> Bool {
        guard state == .idle, workoutMode == .fixedCadence, timer.isValid else {
            return false
        }
        singleStageTimer = timer
        fixedCadenceConfiguration = FixedCadenceConfiguration(
            bpm: fixedCadenceConfiguration.bpm,
            singleStageTimer: timer
        )
        return true
    }

    public func start() {
        _ = startWorkout()
    }

    public func retry() {
        guard state == .idle, error != nil else { return }
        _ = startWorkout()
    }

    public func dismissError() {
        guard state == .idle, error != nil else { return }
        error = nil
        audioPlaybackFailureDiagnostic = nil
    }

    public func pause() throws {
        guard state == .playing else { return }

        refreshExecutionProgress()
        guard state == .playing else { return }
        try audioPlaybackService.pause()
        accumulatePlaybackSeconds()
        playbackStartedAt = nil
        state = .paused
    }

    public func resume() throws {
        guard state == .paused, completionDecision == nil else { return }

        try audioPlaybackService.resume()
        playbackStartedAt = clock.now()
        state = .playing
    }

    public func end() throws {
        try end(recordID: nil, durationSeconds: nil, endedAt: nil)
    }

    public func end(
        recordID: UUID,
        durationSeconds: TimeInterval? = nil,
        endedAt: Date? = nil
    ) throws {
        try end(
            recordID: Optional(recordID),
            durationSeconds: durationSeconds,
            endedAt: endedAt
        )
    }

    /// Stops and clears a local workout without creating or saving a record.
    public func abandonWorkout() {
        guard state != .idle else { return }
        if isAudioOwner {
            try? audioPlaybackService.stop()
        }
        finishSession(error: nil, completesRecord: false)
    }

    private func end(
        recordID: UUID?,
        durationSeconds: TimeInterval?,
        endedAt: Date?
    ) throws {
        guard state != .idle else { return }

        if isAudioOwner {
            try audioPlaybackService.stop()
        }
        finishSession(
            error: nil,
            completesRecord: true,
            recordID: recordID,
            durationSeconds: durationSeconds,
            endedAt: endedAt
        )
    }

    public func refreshExecutionProgress() {
        guard state == .playing, let snapshot = executionSnapshot else { return }
        refreshExecutionProgress(snapshot: snapshot)
    }

    private func refreshExecutionProgress(snapshot: WorkoutExecutionSnapshot) {
        guard !isOpenEndedWorkout else { return }

        switch snapshot.mode {
        case .fixedCadence:
            guard let duration = activeSingleStageTimerDurationSeconds,
                  executionDurationSeconds >= duration else {
                return
            }
            pauseForCompletionDecision(reason: .singleStageTimerCompleted, bpm: bpm)
            onSingleStageTimerExpired?()
        case .stageTraining:
            let totalDuration = snapshot.stages.reduce(0) {
                $0 + TimeInterval($1.durationSeconds)
            }
            if executionDurationSeconds >= totalDuration {
                pauseForCompletionDecision(reason: .stageTrainingCompleted, bpm: bpm)
                return
            }

            let stageIndex = Self.stageIndex(
                at: executionDurationSeconds,
                stages: snapshot.stages
            )
            guard stageIndex != lastAppliedStageIndex,
                  let stage = snapshot.stages[safe: stageIndex] else {
                return
            }
            if isAudioOwner,
               (try? audioPlaybackService.changeBPM(
                   to: stage.bpm,
                   restartsAccentCycle: true
               )) == nil {
                return
            }
            liveSessionBPM = stage.bpm
            lastAppliedStageIndex = stageIndex
            onStageTransition?()
        }
    }

    private func sharedCompletionReason(
        for snapshot: WorkoutExecutionSnapshot,
        elapsed: TimeInterval
    ) -> WorkoutCompletionReason? {
        switch snapshot.mode {
        case .fixedCadence:
            guard let duration = snapshot.singleStageTimer?.durationSeconds,
                  elapsed >= duration else {
                return nil
            }
            return .singleStageTimerCompleted
        case .stageTraining:
            let totalDuration = snapshot.stages.reduce(0) {
                $0 + TimeInterval($1.durationSeconds)
            }
            guard elapsed >= totalDuration else { return nil }
            return .stageTrainingCompleted
        }
    }

    private func pauseForCompletionDecision(
        reason: WorkoutCompletionReason,
        bpm: BPM
    ) {
        guard state == .playing else { return }
        accumulatePlaybackSeconds()
        if isAudioOwner {
            try? audioPlaybackService.pause()
        }
        playbackStartedAt = nil
        state = .paused
        let decision = WorkoutCompletionDecision(reason: reason, bpm: bpm)
        completionDecision = decision
        onWorkoutCompletionDecision?(decision)
    }

    private var activeWorkoutStage: WorkoutStage? {
        guard let snapshot = executionSnapshot, snapshot.mode == .stageTraining else {
            return nil
        }
        return snapshot.stages[safe: activeStageIndex]
    }

    private static func stageIndex(
        at elapsed: TimeInterval,
        stages: [WorkoutStage]
    ) -> Int {
        guard !stages.isEmpty else { return 0 }
        var stageEnd = 0.0
        for (index, stage) in stages.enumerated() {
            stageEnd += TimeInterval(stage.durationSeconds)
            if elapsed < stageEnd {
                return index
            }
        }
        return stages.indices.last ?? 0
    }

    private func startPlayback(
        executionSnapshot: WorkoutExecutionSnapshot,
        playsAudio: Bool
    ) -> Bool {
        guard state == .idle else { return false }
        if playsAudio {
            do {
                try audioPlaybackService.start(
                    bpm: executionSnapshot.initialBPM
                )
            } catch {
                self.executionSnapshot = nil
                liveSessionBPM = nil
                activeSingleStageTimerDurationSeconds = nil
                playbackStartedAt = nil
                accumulatedPlaybackSeconds = 0
                lastExecutionDurationSeconds = 0
                completionDecision = nil
                isAudioOwner = false
                state = .idle
                if let playbackError = error as? AudioPlaybackServiceError,
                   playbackError == .routeUnavailable {
                    self.error = .audioRouteUnavailable
                } else {
                    self.error = .audioPlaybackFailed
                }
                audioPlaybackFailureDiagnostic = audioPlaybackService.lastFailureDiagnostic
                return false
            }
        }

        self.executionSnapshot = executionSnapshot
        liveSessionBPM = executionSnapshot.initialBPM
        activeSingleStageTimerDurationSeconds = executionSnapshot.singleStageTimer?
            .durationSeconds
        accumulatedPlaybackSeconds = 0
        lastExecutionDurationSeconds = 0
        lastAppliedStageIndex = 0
        playbackStartedAt = clock.now()
        completionDecision = nil
        isOpenEndedWorkout = false
        isAudioOwner = playsAudio
        state = .playing
        error = nil
        audioPlaybackFailureDiagnostic = nil
        return true
    }

    private func finishSession(
        error: MetronomeSessionError?,
        completesRecord: Bool,
        recordID: UUID? = nil,
        durationSeconds: TimeInterval? = nil,
        endedAt: Date? = nil
    ) {
        accumulatePlaybackSeconds()
        playbackStartedAt = nil
        lastExecutionDurationSeconds = max(0, durationSeconds ?? accumulatedPlaybackSeconds)
        accumulatedPlaybackSeconds = 0

        if completesRecord,
           let snapshot = executionSnapshot,
           let record = WorkoutRecord(
               id: recordID ?? UUID(),
               snapshot: snapshot,
               date: endedAt ?? clock.now(),
               durationSeconds: lastExecutionDurationSeconds,
               isCompleted: true
           ) {
            onWorkoutRecordCreated?(record)
        }

        executionSnapshot = nil
        completionDecision = nil
        liveSessionBPM = nil
        activeSingleStageTimerDurationSeconds = nil
        lastAppliedStageIndex = 0
        isOpenEndedWorkout = false
        isAudioOwner = false
        state = .idle
        self.error = error
    }

    private func accumulatePlaybackSeconds() {
        guard state == .playing, let playbackStartedAt else { return }
        accumulatedPlaybackSeconds += max(
            0,
            clock.now().timeIntervalSince(playbackStartedAt)
        )
    }

    private func handleAudioRouteFailure() {
        guard isAudioOwner, state != .idle else { return }

        try? audioPlaybackService.stop()
        audioPlaybackFailureDiagnostic = audioPlaybackService.lastFailureDiagnostic
        finishSession(error: .audioRouteUnavailable, completesRecord: false)
    }
}

private extension Array {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
