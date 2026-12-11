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
    public private(set) var bpm: BPM
    public private(set) var state: MetronomeSessionState = .idle
    public private(set) var error: MetronomeSessionError?
    public var onLocalBPMChange: ((BPM) -> Void)?

    private let audioPlaybackService: any AudioPlaybackService
    private let bpmStorage: any BPMStorage
    private var pendingSyncedBPM: BPM?

    public init(
        audioPlaybackService: any AudioPlaybackService,
        bpmStorage: any BPMStorage
    ) {
        self.audioPlaybackService = audioPlaybackService
        self.bpmStorage = bpmStorage
        self.bpm = bpmStorage.loadBPM().flatMap(BPM.init) ?? .defaultValue
        audioPlaybackService.onAudioRouteFailure = { [weak self] in
            self?.handleAudioRouteFailure()
        }
    }

    public func setBPM(_ value: Int) {
        guard state == .idle, let bpm = BPM(value) else { return }

        self.bpm = bpm
        bpmStorage.saveBPM(bpm)
        onLocalBPMChange?(bpm)
    }

    public func applySyncedBPM(_ bpm: BPM) {
        bpmStorage.saveBPM(bpm)

        switch state {
        case .idle:
            self.bpm = bpm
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

    private func startPlayback() {
        guard state == .idle else { return }

        do {
            try audioPlaybackService.start(bpm: bpm)
            state = .playing
            error = nil
        } catch {
            state = .idle
            self.error = .audioRouteUnavailable
        }
    }

    public func pause() throws {
        guard state == .playing else { return }

        try audioPlaybackService.pause()
        state = .paused
    }

    public func resume() throws {
        guard state == .paused else { return }

        try audioPlaybackService.resume()
        state = .playing
    }

    public func end() throws {
        guard state != .idle else { return }

        try audioPlaybackService.stop()
        state = .idle
        if let pendingSyncedBPM {
            bpm = pendingSyncedBPM
            self.pendingSyncedBPM = nil
        }
        error = nil
    }

    private func handleAudioRouteFailure() {
        guard state != .idle else { return }

        try? audioPlaybackService.stop()
        state = .idle
        if let pendingSyncedBPM {
            bpm = pendingSyncedBPM
            self.pendingSyncedBPM = nil
        }
        error = .audioRouteUnavailable
    }
}
