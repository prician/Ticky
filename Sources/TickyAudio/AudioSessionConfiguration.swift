public enum AudioSessionRoutePolicy: Equatable, Sendable {
    case systemDefault
    case longFormAudio
}

public enum AudioSessionConfiguration {
    public static let watchMetronomeRoutePolicy: AudioSessionRoutePolicy = .systemDefault
}
