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

@MainActor
@Observable
public final class MetronomeSession {
    public private(set) var currentRhythm: Rhythm
    public private(set) var state: MetronomeSessionState = .idle
    public private(set) var error: MetronomeSessionError?
    public private(set) var activeSnapshot: RhythmSnapshot?
    public var onLocalBPMChange: ((BPM) -> Void)?

    private let audioPlaybackService: any AudioPlaybackService
    private let bpmStorage: any BPMStorage
    private let rhythmStorage: (any RhythmStorage)?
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
        clock: any MetronomeSessionClock = SystemMetronomeSessionClock()
    ) {
        let bpm = bpmStorage.loadBPM().flatMap(BPM.init) ?? .defaultValue
        let rhythm = Rhythm.singleStage(bpm: bpm)!
        self.init(
            audioPlaybackService: audioPlaybackService,
            currentRhythm: rhythm,
            rhythmStorage: nil,
            bpmStorage: bpmStorage,
            clock: clock
        )
    }

    public convenience init(
        audioPlaybackService: any AudioPlaybackService,
        rhythmStorage: any RhythmStorage,
        bpmStorage: any BPMStorage,
        clock: any MetronomeSessionClock = SystemMetronomeSessionClock()
    ) {
        let fallbackBPM = bpmStorage.loadBPM().flatMap(BPM.init) ?? .defaultValue
        let rhythm = rhythmStorage.loadCurrentRhythm()
            ?? Rhythm.singleStage(bpm: fallbackBPM)!
        self.init(
            audioPlaybackService: audioPlaybackService,
            currentRhythm: rhythm,
            rhythmStorage: rhythmStorage,
            bpmStorage: bpmStorage,
            clock: clock
        )
    }

    private init(
        audioPlaybackService: any AudioPlaybackService,
        currentRhythm: Rhythm,
        rhythmStorage: (any RhythmStorage)?,
        bpmStorage: any BPMStorage,
        clock: any MetronomeSessionClock
    ) {
        self.audioPlaybackService = audioPlaybackService
        self.bpmStorage = bpmStorage
        self.rhythmStorage = rhythmStorage
        self.clock = clock
        self.currentRhythm = currentRhythm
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
        finishSession(error: nil)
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

    private func finishSession(error: MetronomeSessionError?) {
        accumulatePlaybackSeconds()
        playbackStartedAt = nil
        lastExecutionDurationSeconds = accumulatedPlaybackSeconds
        accumulatedPlaybackSeconds = 0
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

    private func updateCurrentRhythmBPM(_ bpm: BPM) {
        guard let updatedRhythm = currentRhythm.replacingSingleStageBPM(bpm) else {
            return
        }
        currentRhythm = updatedRhythm
        rhythmStorage?.saveCurrentRhythm(updatedRhythm)
    }

    private func handleAudioRouteFailure() {
        guard state != .idle else { return }

        try? audioPlaybackService.stop()
        finishSession(error: .audioRouteUnavailable)
    }
}
