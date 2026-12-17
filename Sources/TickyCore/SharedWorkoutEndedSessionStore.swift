import Foundation

/// Remembers which shared workout sessions have ended, so a stale state delivered
/// after a relaunch can never bring an ended workout back.
@MainActor
public protocol SharedWorkoutEndedSessionStore {
    func loadEndedSessionIDs() -> Set<UUID>
    func saveEndedSessionIDs(_ ids: Set<UUID>)
}

@MainActor
public final class UserDefaultsSharedWorkoutEndedSessionStore: SharedWorkoutEndedSessionStore {
    public static let maximumRememberedSessions = 100

    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults, key: String = "sharedWorkout.endedSessionIDs") {
        self.defaults = defaults
        self.key = key
    }

    public func loadEndedSessionIDs() -> Set<UUID> {
        Set(
            (defaults.stringArray(forKey: key) ?? [])
                .compactMap(UUID.init(uuidString:))
        )
    }

    public func saveEndedSessionIDs(_ ids: Set<UUID>) {
        let kept = Array(ids.sorted { $0.uuidString < $1.uuidString }
            .suffix(Self.maximumRememberedSessions))
        defaults.set(kept.map(\.uuidString), forKey: key)
    }
}
