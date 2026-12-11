import Foundation
import Observation

@MainActor
public protocol AudioPlaybackService: AnyObject {
    var onAudioRouteFailure: (() -> Void)? { get set }
    func start(bpm: BPM) throws
    func pause() throws
    func resume() throws
    func stop() throws
}

public enum MetronomeSessionState: Equatable {
    case idle
    case playing
    case paused
}

public enum MetronomeSessionError: Error, Equatable, Sendable {
    case audioRouteUnavailable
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
    public private(set) var activeSnapshot: RhythmSnapshot?
    public var onLocalBPMChange: ((BPM) -> Void)?

    private let audioPlaybackService: any AudioPlaybackService
    private let bpmStorage: any BPMStorage
    private let rhythmStorage: (any RhythmStorage)?
    private let sessionRecordStorage: (any SessionRecordStorage)?
    private let clock: any MetronomeSessionClock
    private var pendingSyncedBPM: BPM?
    private var accumulatedPlaybackSeconds: TimeInterval = 0
    private var playbackStartedAt: Date?
    private var lastExecutionDurationSeconds: TimeInterval = 0

    public var bpm: BPM {
        currentRhythm.singleStageBPM
            ?? currentRhythm.stages.first?.bpm
            ?? .defaultValue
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

    public func setBPM(_ value: Int) {
        guard state == .idle, let bpm = BPM(value) else { return }
        updateCurrentRhythmBPM(bpm)
        bpmStorage.saveBPM(bpm)
        onLocalBPMChange?(bpm)
    }

    @discardableResult
    public func createSingleStageRhythm(name: String?, bpm: BPM) -> Rhythm? {
        guard let rhythm = Rhythm.singleStage(
            bpm: bpm,
            name: name,
            updatedAt: clock.now()
        ) else {
            return nil
        }
        savedRhythms.append(rhythm)
        rhythmStorage?.saveSavedRhythms(savedRhythms)
        return rhythm
    }

    @discardableResult
    public func updateSingleStageRhythm(
        id: UUID,
        name: String?,
        bpm: BPM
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
            updatedAt: clock.now()
        ) else {
            return nil
        }

        savedRhythms[index] = updatedRhythm
        rhythmStorage?.saveSavedRhythms(savedRhythms)
        if currentRhythm.id == id {
            currentRhythm = updatedRhythm
            rhythmStorage?.saveCurrentRhythm(updatedRhythm)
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

        let deletingCurrentRhythm = currentRhythm.id == id
        savedRhythms.remove(at: index)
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
            rhythmStorage?.saveCurrentRhythm(fallback)
        }
        rhythmStorage?.saveSavedRhythms(savedRhythms)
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
        return .selected
    }

    public func applySyncedBPM(_ bpm: BPM) {
        bpmStorage.saveBPM(bpm)
        switch state {
        case .idle:
            updateCurrentRhythmBPM(bpm)
            pendingSyncedBPM = nil
        case .playing, .paused:
            pendingSyncedBPM = bpm
        }
    }

    public func start() {
        guard state == .idle else { return }

        startPlayback()
    }

    public func retry() {
        guard state == .idle, error == .audioRouteUnavailable else { return }

        startPlayback()
    }

    public func dismissError() {
        guard state == .idle, error != nil else { return }

        error = nil
    }

    public func pause() throws {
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

    private func startPlayback() {
        guard state == .idle else { return }

        let snapshot = RhythmSnapshot(rhythm: currentRhythm, capturedAt: clock.now())
        do {
            try audioPlaybackService.start(bpm: bpm)
            activeSnapshot = snapshot
            accumulatedPlaybackSeconds = 0
            lastExecutionDurationSeconds = 0
            playbackStartedAt = clock.now()
            state = .playing
            error = nil
        } catch {
            activeSnapshot = nil
            playbackStartedAt = nil
            accumulatedPlaybackSeconds = 0
            lastExecutionDurationSeconds = 0
            state = .idle
            self.error = .audioRouteUnavailable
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
        }

        activeSnapshot = nil
        state = .idle
        if let pendingSyncedBPM {
            updateCurrentRhythmBPM(pendingSyncedBPM)
            self.pendingSyncedBPM = nil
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
        records.sorted { $0.date > $1.date }
    }

    private func updateCurrentRhythmBPM(_ bpm: BPM) {
        guard let updatedRhythm = currentRhythm.replacingSingleStage(
            name: currentRhythm.name,
            bpm: bpm,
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
    }

    private func handleAudioRouteFailure() {
        guard state != .idle else { return }

        try? audioPlaybackService.stop()
        finishSession(error: .audioRouteUnavailable, completesRecord: false)
    }
}
