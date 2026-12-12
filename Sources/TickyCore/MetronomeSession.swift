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

    public var bpm: BPM {
        if state != .idle {
            return liveSessionBPM
                ?? activeStage?.bpm
                ?? currentRhythm.singleStageBPM
                ?? currentRhythm.stages.first?.bpm
                ?? .defaultValue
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
        guard let snapshot = activeSnapshot else { return 0 }
        return Self.stageIndex(
            at: executionDurationSeconds,
            stages: snapshot.rhythm.stages
        )
    }

    public var currentStageName: String? {
        activeStage?.name
    }

    public var isSingleStageTimerAvailable: Bool {
        if state != .idle, let activeSnapshot {
            return activeSnapshot.rhythm.isSingleStage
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
        let bpm = bpmStorage.loadBPM().flatMap(BPM.init) ?? .defaultValue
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
        let fallbackBPM = bpmStorage.loadBPM().flatMap(BPM.init) ?? .defaultValue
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
        audioPlaybackService.onAudioRouteFailure = { [weak self] in
            self?.handleAudioRouteFailure()
        }
    }

    public func setBPMFromDigitalCrown(_ value: Int) {
        guard state == .idle, error == nil else { return }
        setBPM(value)
    }

    public func setBPM(_ value: Int) {
        guard let bpm = BPM(value) else { return }
        guard state == .idle else {
            guard (try? audioPlaybackService.changeBPM(
                to: bpm,
                accentPattern: accentPattern,
                restartsAccentCycle: false
            )) != nil else { return }
            liveSessionBPM = bpm
            return
        }
        guard let updatedRhythm = updateCurrentRhythmBPM(bpm) else { return }
        bpmStorage.saveBPM(bpm)
        onSharedConfigurationChange?(.saveCurrentRhythm(updatedRhythm))
    }

    @discardableResult
    public func setSingleStageTimer(_ timer: SingleStageSessionTimer) -> Bool {
        guard state == .idle, currentRhythm.isSingleStage, timer.isValid else {
            return false
        }
        singleStageTimer = timer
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
        guard state == .paused else { return }

        try audioPlaybackService.resume()
        playbackStartedAt = clock.now()
        state = .playing
    }

    public func end() throws {
        guard state != .idle else { return }

        try audioPlaybackService.stop()
        finishSession(error: nil, completesRecord: true)
    }

    public func refreshExecutionProgress() {
        guard state == .playing, let snapshot = activeSnapshot else { return }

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

    private func finishSession(error: MetronomeSessionError?, completesRecord: Bool) {
        accumulatePlaybackSeconds()
        playbackStartedAt = nil
        lastExecutionDurationSeconds = accumulatedPlaybackSeconds
        accumulatedPlaybackSeconds = 0

        if completesRecord, let snapshot = activeSnapshot {
            let record = SessionRecord(
                snapshot: snapshot,
                date: clock.now(),
                durationSeconds: lastExecutionDurationSeconds,
                isCompleted: true
            )
            sessionRecords = Self.sortedSessionRecords(sessionRecords + [record])
            sessionRecordStorage?.saveSessionRecords(sessionRecords)
            onSessionRecordCreated?(record)
        }

        activeSnapshot = nil
        liveSessionBPM = nil
        activeSingleStageTimerDurationSeconds = nil
        lastAppliedStageIndex = 0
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
