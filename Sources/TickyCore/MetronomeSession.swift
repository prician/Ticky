import Foundation
import Observation

@MainActor
public protocol AudioPlaybackService: AnyObject {
    var onAudioRouteFailure: (() -> Void)? { get set }
    var lastFailureDiagnostic: String? { get }
    func start(bpm: BPM) throws
    func start(bpm: BPM, accentPattern: AccentPattern) throws
    func changeBPM(to bpm: BPM) throws
    func changeBPM(
        to bpm: BPM,
        accentPattern: AccentPattern,
        restartsAccentCycle: Bool
    ) throws
    func pause() throws
    func resume() throws
    func stop() throws
}

public extension AudioPlaybackService {
    var lastFailureDiagnostic: String? { nil }

    func start(bpm: BPM, accentPattern: AccentPattern) throws {
        try start(bpm: bpm)
    }

    func changeBPM(to bpm: BPM) throws {}

    func changeBPM(
        to bpm: BPM,
        accentPattern: AccentPattern,
        restartsAccentCycle: Bool
    ) throws {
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

public enum RhythmSelectionOutcome: Equatable, Sendable {
    case selected
    case blockedByActiveSession
    case notFound
}

public enum SessionRecordSelectionOutcome: Equatable, Sendable {
    case selected
    case blockedByActiveSession
    case notFound
}

@MainActor
@Observable
public final class MetronomeSession {
    public private(set) var savedRhythms: [Rhythm]
    public private(set) var currentRhythm: Rhythm
    public private(set) var sessionRecords: [SessionRecord]
    public private(set) var state: MetronomeSessionState = .idle
    public private(set) var error: MetronomeSessionError?
    public private(set) var audioPlaybackFailureDiagnostic: String?
    public private(set) var activeSnapshot: RhythmSnapshot?
    public var onSharedConfigurationChange: ((SharedConfigurationLocalChange) -> Void)?
    public var onSessionRecordCreated: ((SessionRecord) -> Void)?
    public var onStageTransition: ((RhythmStage) -> Void)?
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
    private let rhythmStorage: (any RhythmStorage)?
    private let sessionRecordStorage: (any SessionRecordStorage)?
    private let clock: any MetronomeSessionClock
    private var pendingSharedConfiguration: SharedConfiguration?
    private var accumulatedPlaybackSeconds: TimeInterval = 0
    private var playbackStartedAt: Date?
    private var lastExecutionDurationSeconds: TimeInterval = 0
    private var lastAppliedStageIndex = 0
    private var liveSessionBPM: BPM?
    private var activeSingleStageTimerDurationSeconds: TimeInterval?
    private var hasConfiguredV3Training = false
    private var isV3Workout = false
    private var isOpenEndedWorkout = false

    public var bpm: BPM {
        if state != .idle {
            if let executionSnapshot {
                return liveSessionBPM
                    ?? activeWorkoutStage?.bpm
                    ?? executionSnapshot.initialBPM
            }
            return liveSessionBPM
                ?? activeStage?.bpm
                ?? currentRhythm.singleStageBPM
                ?? currentRhythm.stages.first?.bpm
                ?? .defaultValue
        }
        if hasConfiguredV3Training {
            if workoutMode == .stageTraining {
                return stageTrainingStages.first?.bpm
                    ?? fixedCadenceConfiguration.bpm
            }
            return fixedCadenceConfiguration.bpm
        }
        return currentRhythm.singleStageBPM
            ?? currentRhythm.stages.first?.bpm
            ?? .defaultValue
    }

    public var accentPattern: AccentPattern {
        if state != .idle, let activeStage {
            return activeStage.accentPattern
        }
        return currentRhythm.stages.first?.accentPattern ?? .none
    }

    public var activeStageIndex: Int {
        if let snapshot = executionSnapshot, snapshot.mode == .stageTraining {
            return Self.stageIndex(at: executionDurationSeconds, stages: snapshot.stages)
        }
        guard let snapshot = activeSnapshot else { return 0 }
        return Self.stageIndex(
            at: executionDurationSeconds,
            stages: snapshot.rhythm.stages
        )
    }

    public var currentStageName: String? {
        if let snapshot = executionSnapshot, snapshot.mode == .stageTraining {
            return "阶段 \(activeStageIndex + 1)"
        }
        return activeStage?.name
    }

    public var isSingleStageTimerAvailable: Bool {
        if state != .idle, let executionSnapshot {
            return executionSnapshot.mode == .fixedCadence
        }
        if hasConfiguredV3Training {
            return workoutMode == .fixedCadence
        }
        return currentRhythm.isSingleStage
    }

    public var timerRemainingSeconds: TimeInterval? {
        guard isSingleStageTimerAvailable,
              let activeSingleStageTimerDurationSeconds else {
            return nil
        }
        return max(0, activeSingleStageTimerDurationSeconds - executionDurationSeconds)
    }

    public var stageRemainingSeconds: TimeInterval {
        if let snapshot = executionSnapshot, snapshot.mode == .stageTraining,
           let stage = activeWorkoutStage {
            let startsAt = snapshot.stages.prefix(activeStageIndex)
                .reduce(0) { $0 + TimeInterval($1.durationSeconds) }
            return max(
                0,
                TimeInterval(stage.durationSeconds) - (executionDurationSeconds - startsAt)
            )
        }
        guard let stage = activeStage else { return 0 }
        let startsAt = activeSnapshot?.rhythm.stages
            .prefix(activeStageIndex)
            .reduce(0) { $0 + TimeInterval($1.durationSeconds) } ?? 0
        return max(0, TimeInterval(stage.durationSeconds) - (executionDurationSeconds - startsAt))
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

    public convenience init(
        audioPlaybackService: any AudioPlaybackService,
        bpmStorage: any BPMStorage,
        sessionRecordStorage: (any SessionRecordStorage)? = nil,
        clock: any MetronomeSessionClock = SystemMetronomeSessionClock()
    ) {
        let bpm = bpmStorage.loadBPM()
            .flatMap(BPM.init)
            .flatMap { $0.isValidFixedCadence ? $0 : nil }
            ?? .defaultValue
        let rhythm = Rhythm.singleStage(bpm: bpm)!
        self.init(
            audioPlaybackService: audioPlaybackService,
            savedRhythms: [rhythm],
            currentRhythm: rhythm,
            sessionRecords: Self.sortedSessionRecords(
                sessionRecordStorage?.loadSessionRecords() ?? []
            ),
            rhythmStorage: nil,
            sessionRecordStorage: sessionRecordStorage,
            bpmStorage: bpmStorage,
            clock: clock
        )
    }

    public convenience init(
        audioPlaybackService: any AudioPlaybackService,
        rhythmStorage: any RhythmStorage,
        bpmStorage: any BPMStorage,
        sessionRecordStorage: (any SessionRecordStorage)? = nil,
        clock: any MetronomeSessionClock = SystemMetronomeSessionClock()
    ) {
        let fallbackBPM = bpmStorage.loadBPM()
            .flatMap(BPM.init)
            .flatMap { $0.isValidFixedCadence ? $0 : nil }
            ?? .defaultValue
        let storedRhythms = rhythmStorage.loadSavedRhythms()
        let rhythm = rhythmStorage.loadCurrentRhythm()
            ?? Rhythm.singleStage(bpm: fallbackBPM)!
        var savedRhythms = storedRhythms
        if let index = savedRhythms.firstIndex(where: { $0.id == rhythm.id }) {
            savedRhythms[index] = rhythm
        } else {
            savedRhythms.append(rhythm)
        }
        rhythmStorage.saveSavedRhythms(savedRhythms)
        self.init(
            audioPlaybackService: audioPlaybackService,
            savedRhythms: savedRhythms,
            currentRhythm: rhythm,
            sessionRecords: Self.sortedSessionRecords(
                sessionRecordStorage?.loadSessionRecords() ?? []
            ),
            rhythmStorage: rhythmStorage,
            sessionRecordStorage: sessionRecordStorage,
            bpmStorage: bpmStorage,
            clock: clock
        )
    }

    private init(
        audioPlaybackService: any AudioPlaybackService,
        savedRhythms: [Rhythm],
        currentRhythm: Rhythm,
        sessionRecords: [SessionRecord],
        rhythmStorage: (any RhythmStorage)?,
        sessionRecordStorage: (any SessionRecordStorage)?,
        bpmStorage: any BPMStorage,
        clock: any MetronomeSessionClock
    ) {
        self.audioPlaybackService = audioPlaybackService
        self.bpmStorage = bpmStorage
        self.rhythmStorage = rhythmStorage
        self.sessionRecordStorage = sessionRecordStorage
        self.clock = clock
        self.savedRhythms = savedRhythms
        self.currentRhythm = currentRhythm
        self.sessionRecords = sessionRecords
        let initialBPM = currentRhythm.singleStageBPM
            ?? currentRhythm.stages.first?.bpm
            ?? .defaultValue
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
        hasConfiguredV3Training = true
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
        hasConfiguredV3Training = true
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
        hasConfiguredV3Training = true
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
                recordTitle: nil,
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
                recordTitle: "阶段步频训练",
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
            currentBPM: nil
        )
    }

    @discardableResult
    public func startWorkout(
        using snapshot: WorkoutExecutionSnapshot,
        elapsedSeconds: TimeInterval,
        isPaused: Bool,
        currentBPM: BPM? = nil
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
        case .stageTraining:
            stageTrainingStages = snapshot.stages
        }
        hasConfiguredV3Training = true
        guard startPlayback(executionSnapshot: snapshot) else { return false }

        let elapsed = max(0, elapsedSeconds)
        accumulatedPlaybackSeconds = elapsed
        lastExecutionDurationSeconds = elapsed
        switch snapshot.mode {
        case .fixedCadence:
            let bpm = currentBPM ?? snapshot.initialBPM
            if bpm != snapshot.initialBPM,
               bpm.isValidFixedCadence,
               (try? audioPlaybackService.changeBPM(
                   to: bpm,
                   accentPattern: .heavyLight,
                   restartsAccentCycle: false
               )) != nil {
                liveSessionBPM = bpm
            }
        case .stageTraining:
            let stageIndex = Self.stageIndex(at: elapsed, stages: snapshot.stages)
            let stageBPM = currentBPM ?? snapshot.stages[safe: stageIndex]?.bpm
                ?? snapshot.initialBPM
            if stageBPM != snapshot.initialBPM,
               (try? audioPlaybackService.changeBPM(
                   to: stageBPM,
                   accentPattern: .heavyLight,
                   restartsAccentCycle: true
               )) != nil {
                liveSessionBPM = stageBPM
            }
            lastAppliedStageIndex = stageIndex
        }
        if isPaused {
            try? audioPlaybackService.pause()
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
            try audioPlaybackService.resume()
            completionDecision = nil
            isOpenEndedWorkout = true
            playbackStartedAt = clock.now()
            state = .playing
            return true
        case .finishAndSave:
            try audioPlaybackService.stop()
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
                try? audioPlaybackService.pause()
            }
            playbackStartedAt = nil
            state = .paused
        } else {
            if completionDecision != nil {
                isOpenEndedWorkout = true
            }
            completionDecision = nil
            if state == .paused {
                try? audioPlaybackService.resume()
            }
            playbackStartedAt = clock.now()
            state = .playing
        }

        if let currentBPM,
           (try? audioPlaybackService.changeBPM(
               to: currentBPM,
               accentPattern: .heavyLight,
               restartsAccentCycle: false
           )) != nil {
            liveSessionBPM = currentBPM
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
        if state == .idle
            || (isV3Workout && state == .paused && completionDecision == nil) {
            setBPM(value)
        }
    }

    public func setBPM(_ value: Int) {
        guard let bpm = BPM(value) else { return }
        guard state == .idle else {
            if isV3Workout {
                guard state == .paused, completionDecision == nil else { return }
                if workoutMode == .fixedCadence, !bpm.isValidFixedCadence {
                    return
                }
            }
            guard (try? audioPlaybackService.changeBPM(
                to: bpm,
                accentPattern: accentPattern,
                restartsAccentCycle: false
            )) != nil else { return }
            liveSessionBPM = bpm
            if isV3Workout, workoutMode == .fixedCadence {
                fixedCadenceConfiguration = FixedCadenceConfiguration(
                    bpm: bpm,
                    singleStageTimer: fixedCadenceConfiguration.singleStageTimer
                )
                bpmStorage.saveBPM(bpm)
                if let updatedRhythm = updateCurrentRhythmBPM(bpm) {
                    onSharedConfigurationChange?(.saveCurrentRhythm(updatedRhythm))
                }
            }
            return
        }
        if hasConfiguredV3Training, workoutMode == .stageTraining {
            return
        }
        guard bpm.isValidFixedCadence else { return }
        fixedCadenceConfiguration = FixedCadenceConfiguration(
            bpm: bpm,
            singleStageTimer: fixedCadenceConfiguration.singleStageTimer
        )
        guard let updatedRhythm = updateCurrentRhythmBPM(bpm) else { return }
        bpmStorage.saveBPM(bpm)
        onSharedConfigurationChange?(.saveCurrentRhythm(updatedRhythm))
    }

    @discardableResult
    public func setSingleStageTimer(_ timer: SingleStageSessionTimer) -> Bool {
        let fixedMode = hasConfiguredV3Training
            ? workoutMode == .fixedCadence
            : currentRhythm.isSingleStage
        guard state == .idle, fixedMode, timer.isValid else {
            return false
        }
        singleStageTimer = timer
        fixedCadenceConfiguration = FixedCadenceConfiguration(
            bpm: fixedCadenceConfiguration.bpm,
            singleStageTimer: timer
        )
        return true
    }

    public func setAccentPattern(_ accentPattern: AccentPattern) {
        guard state == .idle, currentRhythm.isSingleStage else { return }
        guard let updatedRhythm = currentRhythm.replacingSingleStage(
            name: currentRhythm.name,
            bpm: bpm,
            accentPattern: accentPattern,
            updatedAt: clock.now()
        ) else {
            return
        }

        currentRhythm = updatedRhythm
        if let index = savedRhythms.firstIndex(where: { $0.id == updatedRhythm.id }) {
            savedRhythms[index] = updatedRhythm
        } else {
            savedRhythms.append(updatedRhythm)
        }
        rhythmStorage?.saveSavedRhythms(savedRhythms)
        rhythmStorage?.saveCurrentRhythm(updatedRhythm)
        onSharedConfigurationChange?(.saveCurrentRhythm(updatedRhythm))
    }

    @discardableResult
    public func createSingleStageRhythm(
        name: String?,
        bpm: BPM,
        accentPattern: AccentPattern = .heavyLight
    ) -> Rhythm? {
        guard let rhythm = Rhythm.singleStage(
            bpm: bpm,
            name: name,
            accentPattern: accentPattern,
            updatedAt: clock.now()
        ) else {
            return nil
        }
        savedRhythms.append(rhythm)
        rhythmStorage?.saveSavedRhythms(savedRhythms)
        onSharedConfigurationChange?(.saveRhythm(rhythm))
        return rhythm
    }

    @discardableResult
    public func createMultiStageRhythm(
        name: String?,
        stages: [RhythmStage]
    ) -> Rhythm? {
        guard let rhythm = Rhythm.multiStage(
            name: name,
            stages: stages,
            updatedAt: clock.now()
        ) else {
            return nil
        }
        savedRhythms.append(rhythm)
        rhythmStorage?.saveSavedRhythms(savedRhythms)
        onSharedConfigurationChange?(.saveRhythm(rhythm))
        return rhythm
    }

    @discardableResult
    public func updateSingleStageRhythm(
        id: UUID,
        name: String?,
        bpm: BPM
    ) -> Rhythm? {
        updateSingleStageRhythm(
            id: id,
            name: name,
            bpm: bpm,
            accentPattern: nil
        )
    }

    @discardableResult
    public func updateSingleStageRhythm(
        id: UUID,
        name: String?,
        bpm: BPM,
        accentPattern: AccentPattern
    ) -> Rhythm? {
        let optionalAccentPattern: AccentPattern? = accentPattern
        return updateSingleStageRhythm(
            id: id,
            name: name,
            bpm: bpm,
            accentPattern: optionalAccentPattern
        )
    }

    @discardableResult
    private func updateSingleStageRhythm(
        id: UUID,
        name: String?,
        bpm: BPM,
        accentPattern: AccentPattern?
    ) -> Rhythm? {
        guard let index = savedRhythms.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        guard state == .idle || currentRhythm.id != id else {
            return nil
        }
        guard let updatedRhythm = savedRhythms[index].replacingSingleStage(
            name: name,
            bpm: bpm,
            accentPattern: accentPattern,
            updatedAt: clock.now()
        ) else {
            return nil
        }

        savedRhythms[index] = updatedRhythm
        rhythmStorage?.saveSavedRhythms(savedRhythms)
        if currentRhythm.id == id {
            currentRhythm = updatedRhythm
            rhythmStorage?.saveCurrentRhythm(updatedRhythm)
            onSharedConfigurationChange?(.saveCurrentRhythm(updatedRhythm))
        } else {
            onSharedConfigurationChange?(.saveRhythm(updatedRhythm))
        }
        return updatedRhythm
    }

    @discardableResult
    public func updateMultiStageRhythm(
        id: UUID,
        name: String?,
        stages: [RhythmStage]
    ) -> Rhythm? {
        guard let index = savedRhythms.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        guard state == .idle || currentRhythm.id != id else {
            return nil
        }
        let previous = savedRhythms[index]
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stages.isEmpty,
              trimmedName?.isEmpty == false,
              stages.allSatisfy({ !$0.name.isEmpty }),
              let updatedRhythm = Rhythm(
                id: id,
                name: name,
                stages: stages,
                updatedAt: clock.now(),
                deletedAt: previous.deletedAt
              ) else {
            return nil
        }

        savedRhythms[index] = updatedRhythm
        rhythmStorage?.saveSavedRhythms(savedRhythms)
        if currentRhythm.id == id {
            currentRhythm = updatedRhythm
            rhythmStorage?.saveCurrentRhythm(updatedRhythm)
            onSharedConfigurationChange?(.saveCurrentRhythm(updatedRhythm))
        } else {
            onSharedConfigurationChange?(.saveRhythm(updatedRhythm))
        }
        return updatedRhythm
    }

    @discardableResult
    public func deleteRhythm(id: UUID) -> Bool {
        guard let index = savedRhythms.firstIndex(where: { $0.id == id }) else {
            return false
        }
        guard state == .idle || currentRhythm.id != id else {
            return false
        }

        let deletedRhythm = savedRhythms[index]
        let deletingCurrentRhythm = currentRhythm.id == id
        savedRhythms.remove(at: index)
        var fallbackRhythm: Rhythm?
        if deletingCurrentRhythm {
            let fallback: Rhythm
            if savedRhythms.isEmpty {
                fallback = Rhythm.singleStage(
                    bpm: .defaultValue,
                    updatedAt: clock.now()
                )!
                savedRhythms.append(fallback)
            } else {
                fallback = savedRhythms[min(index, savedRhythms.count - 1)]
            }
            currentRhythm = fallback
            fallbackRhythm = fallback
            rhythmStorage?.saveCurrentRhythm(fallback)
        }
        rhythmStorage?.saveSavedRhythms(savedRhythms)
        onSharedConfigurationChange?(.deleteRhythm(
            deletedRhythm,
            fallback: fallbackRhythm
        ))
        return true
    }

    @discardableResult
    public func selectRhythm(id: UUID) -> RhythmSelectionOutcome {
        guard let rhythm = savedRhythms.first(where: { $0.id == id }) else {
            return .notFound
        }
        guard id != currentRhythm.id else { return .selected }
        guard state == .idle else { return .blockedByActiveSession }

        currentRhythm = rhythm
        rhythmStorage?.saveCurrentRhythm(rhythm)
        onSharedConfigurationChange?(.selectRhythm(rhythm))
        return .selected
    }

    @discardableResult
    public func loadSessionRecord(id: UUID) -> SessionRecordSelectionOutcome {
        guard let record = sessionRecords.first(where: { $0.id == id }) else {
            return .notFound
        }
        guard state == .idle else { return .blockedByActiveSession }

        currentRhythm = record.snapshot.rhythm
        rhythmStorage?.saveCurrentRhythm(currentRhythm)
        onSharedConfigurationChange?(.selectRhythm(currentRhythm))
        return .selected
    }

    public func applySharedConfiguration(_ configuration: SharedConfiguration) {
        switch state {
        case .idle:
            applyIdleSharedConfiguration(configuration)
            pendingSharedConfiguration = nil
        case .playing, .paused:
            pendingSharedConfiguration = configuration
        }
    }

    public func start() {
        guard state == .idle else { return }

        startPlayback()
    }

    public func retry() {
        guard state == .idle, error != nil else { return }

        startPlayback()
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

    private func end(
        recordID: UUID?,
        durationSeconds: TimeInterval?,
        endedAt: Date?
    ) throws {
        guard state != .idle else { return }

        try audioPlaybackService.stop()
        finishSession(
            error: nil,
            completesRecord: true,
            recordID: recordID,
            durationSeconds: durationSeconds,
            endedAt: endedAt
        )
    }

    public func refreshExecutionProgress() {
        guard state == .playing else { return }

        if isV3Workout, let snapshot = executionSnapshot {
            refreshV3ExecutionProgress(snapshot: snapshot)
            return
        }

        guard let snapshot = activeSnapshot else { return }

        if snapshot.rhythm.isSingleStage {
            if let activeSingleStageTimerDurationSeconds,
               executionDurationSeconds >= activeSingleStageTimerDurationSeconds {
                try? audioPlaybackService.stop()
                finishSession(error: nil, completesRecord: true)
                onSingleStageTimerExpired?()
            }
            return
        }

        let totalDuration = snapshot.rhythm.stages.reduce(0) {
            $0 + TimeInterval($1.durationSeconds)
        }
        if executionDurationSeconds >= totalDuration {
            try? audioPlaybackService.stop()
            finishSession(error: nil, completesRecord: true)
            return
        }

        let stageIndex = Self.stageIndex(
            at: executionDurationSeconds,
            stages: snapshot.rhythm.stages
        )
        guard stageIndex != lastAppliedStageIndex else { return }

        if let stage = snapshot.rhythm.stages[safe: stageIndex],
           (try? audioPlaybackService.changeBPM(
               to: stage.bpm,
               accentPattern: stage.accentPattern,
               restartsAccentCycle: true
           )) != nil {
            liveSessionBPM = stage.bpm
            lastAppliedStageIndex = stageIndex
            onStageTransition?(stage)
        }
    }

    private func startPlayback(executionSnapshot: WorkoutExecutionSnapshot) -> Bool {
        guard state == .idle else { return false }
        let legacyRhythm = legacyRhythm(from: executionSnapshot)
        let legacySnapshot = RhythmSnapshot(
            rhythm: legacyRhythm,
            capturedAt: executionSnapshot.capturedAt
        )
        do {
            try audioPlaybackService.start(
                bpm: executionSnapshot.initialBPM,
                accentPattern: .heavyLight
            )
            activeSnapshot = legacySnapshot
            self.executionSnapshot = executionSnapshot
            liveSessionBPM = executionSnapshot.initialBPM
            activeSingleStageTimerDurationSeconds = executionSnapshot.singleStageTimer?
                .durationSeconds
            accumulatedPlaybackSeconds = 0
            lastExecutionDurationSeconds = 0
            lastAppliedStageIndex = 0
            playbackStartedAt = clock.now()
            completionDecision = nil
            isV3Workout = true
            isOpenEndedWorkout = false
            state = .playing
            error = nil
            audioPlaybackFailureDiagnostic = nil
            return true
        } catch {
            activeSnapshot = nil
            self.executionSnapshot = nil
            liveSessionBPM = nil
            activeSingleStageTimerDurationSeconds = nil
            playbackStartedAt = nil
            accumulatedPlaybackSeconds = 0
            lastExecutionDurationSeconds = 0
            completionDecision = nil
            isV3Workout = false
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

    private func startPlayback() {
        guard state == .idle else { return }

        let playbackRhythm = Rhythm(
            id: currentRhythm.id,
            name: currentRhythm.name,
            stages: currentRhythm.stages.map { stage in
                RhythmStage(
                    id: stage.id,
                    name: stage.name,
                    durationSeconds: stage.durationSeconds,
                    bpm: stage.bpm,
                    accentPattern: .heavyLight
                )!
            },
            updatedAt: currentRhythm.updatedAt,
            deletedAt: currentRhythm.deletedAt
        )!
        let snapshot = RhythmSnapshot(rhythm: playbackRhythm, capturedAt: clock.now())
        do {
            try audioPlaybackService.start(
                bpm: bpm,
                accentPattern: .heavyLight
            )
            activeSnapshot = snapshot
            liveSessionBPM = bpm
            activeSingleStageTimerDurationSeconds = snapshot.rhythm.isSingleStage
                ? singleStageTimer.durationSeconds
                : nil
            accumulatedPlaybackSeconds = 0
            lastExecutionDurationSeconds = 0
            lastAppliedStageIndex = 0
            playbackStartedAt = clock.now()
            state = .playing
            error = nil
            audioPlaybackFailureDiagnostic = nil
        } catch {
            activeSnapshot = nil
            liveSessionBPM = nil
            activeSingleStageTimerDurationSeconds = nil
            playbackStartedAt = nil
            accumulatedPlaybackSeconds = 0
            lastExecutionDurationSeconds = 0
            state = .idle
            if let playbackError = error as? AudioPlaybackServiceError,
               playbackError == .routeUnavailable {
                self.error = .audioRouteUnavailable
            } else {
                self.error = .audioPlaybackFailed
            }
            audioPlaybackFailureDiagnostic = audioPlaybackService.lastFailureDiagnostic
        }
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

        if completesRecord, let snapshot = activeSnapshot {
            let record = SessionRecord(
                id: recordID ?? UUID(),
                snapshot: snapshot,
                date: endedAt ?? clock.now(),
                durationSeconds: lastExecutionDurationSeconds,
                isCompleted: true
            )
            sessionRecords = Self.sortedSessionRecords(sessionRecords + [record])
            sessionRecordStorage?.saveSessionRecords(sessionRecords)
            onSessionRecordCreated?(record)
        }

        activeSnapshot = nil
        executionSnapshot = nil
        completionDecision = nil
        liveSessionBPM = nil
        activeSingleStageTimerDurationSeconds = nil
        lastAppliedStageIndex = 0
        isV3Workout = false
        isOpenEndedWorkout = false
        state = .idle
        if let pendingSharedConfiguration {
            applyIdleSharedConfiguration(pendingSharedConfiguration)
            self.pendingSharedConfiguration = nil
        }
        self.error = error
    }

    private func accumulatePlaybackSeconds() {
        guard state == .playing, let playbackStartedAt else { return }
        accumulatedPlaybackSeconds += max(
            0,
            clock.now().timeIntervalSince(playbackStartedAt)
        )
    }

    private static func sortedSessionRecords(_ records: [SessionRecord]) -> [SessionRecord] {
        var seenIDs = Set<UUID>()
        return records
            .filter { seenIDs.insert($0.id).inserted }
            .sorted { $0.date > $1.date }
    }

    private func refreshV3ExecutionProgress(
        snapshot: WorkoutExecutionSnapshot
    ) {
        guard !isOpenEndedWorkout else { return }

        switch snapshot.mode {
        case .fixedCadence:
            guard let duration = activeSingleStageTimerDurationSeconds,
                  executionDurationSeconds >= duration else {
                return
            }
            pauseForCompletionDecision(
                reason: .singleStageTimerCompleted,
                bpm: bpm
            )
            onSingleStageTimerExpired?()
        case .stageTraining:
            let totalDuration = snapshot.stages.reduce(0) {
                $0 + TimeInterval($1.durationSeconds)
            }
            if executionDurationSeconds >= totalDuration {
                pauseForCompletionDecision(
                    reason: .stageTrainingCompleted,
                    bpm: bpm
                )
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
            guard (try? audioPlaybackService.changeBPM(
                to: stage.bpm,
                accentPattern: .heavyLight,
                restartsAccentCycle: true
            )) != nil else {
                return
            }
            liveSessionBPM = stage.bpm
            lastAppliedStageIndex = stageIndex
            onStageTransition?(legacyStage(from: stage, index: stageIndex))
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
        try? audioPlaybackService.pause()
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

    private func legacyStage(from stage: WorkoutStage, index: Int) -> RhythmStage {
        RhythmStage(
            id: stage.id,
            name: "阶段 \(index + 1)",
            durationSeconds: stage.durationSeconds,
            bpm: stage.bpm,
            accentPattern: .heavyLight
        )!
    }

    private func legacyRhythm(
        from snapshot: WorkoutExecutionSnapshot
    ) -> Rhythm {
        switch snapshot.mode {
        case .fixedCadence:
            return Rhythm.singleStage(
                bpm: snapshot.initialBPM,
                accentPattern: .heavyLight,
                updatedAt: snapshot.capturedAt
            )!
        case .stageTraining:
            return Rhythm.multiStage(
                name: snapshot.recordTitle ?? "阶段步频训练",
                stages: snapshot.stages.enumerated().map { index, stage in
                    legacyStage(from: stage, index: index)
                },
                updatedAt: snapshot.capturedAt
            )!
        }
    }

    private var activeStage: RhythmStage? {
        guard let snapshot = activeSnapshot else { return nil }
        return snapshot.rhythm.stages[safe: activeStageIndex]
    }

    private static func stageIndex(at elapsed: TimeInterval, stages: [RhythmStage]) -> Int {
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

    @discardableResult
    private func updateCurrentRhythmBPM(_ bpm: BPM) -> Rhythm? {
        guard let updatedRhythm = currentRhythm.replacingSingleStage(
            name: currentRhythm.name,
            bpm: bpm,
            updatedAt: clock.now()
        ) else {
            return nil
        }
        currentRhythm = updatedRhythm
        if let index = savedRhythms.firstIndex(where: { $0.id == updatedRhythm.id }) {
            savedRhythms[index] = updatedRhythm
        } else {
            savedRhythms.append(updatedRhythm)
        }
        rhythmStorage?.saveSavedRhythms(savedRhythms)
        rhythmStorage?.saveCurrentRhythm(updatedRhythm)
        return updatedRhythm
    }

    private func applyIdleSharedConfiguration(_ configuration: SharedConfiguration) {
        var rhythms = configuration.visibleRhythms
        let selectedRhythm: Rhythm?
        if let selection = configuration.currentSelection,
           selection.rhythm.deletedAt == nil,
           rhythms.contains(where: { $0.id == selection.rhythm.id }) {
            selectedRhythm = selection.rhythm
        } else {
            selectedRhythm = rhythms.first
        }

        let current: Rhythm
        if let selectedRhythm {
            current = selectedRhythm
        } else {
            current = Rhythm.defaultSingleStage(updatedAt: clock.now())
            rhythms = [current]
        }

        if let index = rhythms.firstIndex(where: { $0.id == current.id }) {
            rhythms[index] = current
        } else {
            rhythms.append(current)
        }
        savedRhythms = rhythms
        currentRhythm = current
        if !hasConfiguredV3Training {
            fixedCadenceConfiguration = FixedCadenceConfiguration(
                bpm: bpm,
                singleStageTimer: singleStageTimer
            )
        }
        bpmStorage.saveBPM(bpm)
        rhythmStorage?.saveSavedRhythms(savedRhythms)
        rhythmStorage?.saveCurrentRhythm(current)
        mergeSharedSessionRecords(configuration.sessionRecords)
    }

    private func mergeSharedSessionRecords(_ records: [SessionRecord]) {
        let mergedRecords = Self.sortedSessionRecords(sessionRecords + records)
        guard mergedRecords != sessionRecords else { return }
        sessionRecords = mergedRecords
        sessionRecordStorage?.saveSessionRecords(sessionRecords)
    }

    private func handleAudioRouteFailure() {
        guard state != .idle else { return }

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
