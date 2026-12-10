import Observation

@MainActor
public protocol AudioPlaybackService: AnyObject {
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

@MainActor
@Observable
public final class MetronomeSession {
    public private(set) var bpm: BPM
    public private(set) var state: MetronomeSessionState = .idle

    private let audioPlaybackService: any AudioPlaybackService
    private let bpmStorage: any BPMStorage

    public init(
        audioPlaybackService: any AudioPlaybackService,
        bpmStorage: any BPMStorage
    ) {
        self.audioPlaybackService = audioPlaybackService
        self.bpmStorage = bpmStorage
        self.bpm = bpmStorage.loadBPM().flatMap(BPM.init) ?? .defaultValue
    }

    public func setBPM(_ value: Int) {
        guard state == .idle, let bpm = BPM(value) else { return }

        self.bpm = bpm
        bpmStorage.saveBPM(bpm)
    }

    public func start() {
        guard state == .idle else { return }

        do {
            try audioPlaybackService.start(bpm: bpm)
            state = .playing
        } catch {
            state = .idle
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
    }
}
