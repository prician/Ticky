import TickyCore

public enum iPhoneAudioUnavailableError: Error, Equatable, Sendable {
    case notImplemented
}

@MainActor
public final class iPhoneAudioPlaybackService: AudioPlaybackService {
    public init() {}

    public func start(bpm: BPM) throws {
        throw iPhoneAudioUnavailableError.notImplemented
    }

    public func pause() throws {
        throw iPhoneAudioUnavailableError.notImplemented
    }

    public func resume() throws {
        throw iPhoneAudioUnavailableError.notImplemented
    }

    public func stop() throws {
        throw iPhoneAudioUnavailableError.notImplemented
    }
}
