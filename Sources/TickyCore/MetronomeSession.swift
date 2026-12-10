import Observation

@MainActor
public protocol AudioPlaybackService: AnyObject {
    func start(bpm: BPM) throws
}

public enum MetronomeSessionState: Equatable {
    case idle
    case playing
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
}
