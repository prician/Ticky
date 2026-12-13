import Foundation

public enum SingleStageSessionTimer: Equatable, Hashable, Codable, Sendable {
    case off
    case minutes(Int)

    public static let presets: [SingleStageSessionTimer] = [
        .minutes(5),
        .minutes(10),
        .minutes(15),
        .minutes(20),
        .minutes(30),
    ]

    public init?(customMinutes: Int) {
        guard (1...180).contains(customMinutes) else { return nil }
        self = .minutes(customMinutes)
    }

    public var minutes: Int? {
        switch self {
        case .off:
            nil
        case .minutes(let minutes):
            minutes
        }
    }

    public var durationSeconds: TimeInterval? {
        minutes.map { TimeInterval($0 * 60) }
    }

    public var isValid: Bool {
        switch self {
        case .off:
            true
        case .minutes(let minutes):
            (1...180).contains(minutes)
        }
    }

    public var title: String {
        switch self {
        case .off:
            "关闭"
        case .minutes(let minutes):
            "\(minutes) 分钟"
        }
    }
}
