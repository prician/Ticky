import Foundation

/// Durable delivery queue for ended shared-workout states. An entry is removed
/// only after the counterpart confirms receipt.
@MainActor
public final class SharedWorkoutEndedOutbox {
    private let defaults: UserDefaults
    private let key: String

    public init(
        defaults: UserDefaults = .standard,
        key: String = "ticky.sharedWorkout.endedOutbox.v1"
    ) {
        self.defaults = defaults
        self.key = key
    }

    public func store(_ state: SharedWorkoutExecutionState) {
        guard state.phase == .ended else { return }
        var states = load()
        if let index = states.firstIndex(where: {
            $0.session.recordID == state.session.recordID
        }) {
            if state.supersedes(states[index]) {
                states[index] = state
            }
        } else {
            states.append(state)
        }
        save(states)
    }

    public func remove(recordID: UUID) {
        let states = load().filter { $0.session.recordID != recordID }
        save(states)
    }

    public func all() -> [SharedWorkoutExecutionState] {
        load()
    }

    private func load() -> [SharedWorkoutExecutionState] {
        guard let data = defaults.data(forKey: key),
              let states = try? JSONDecoder().decode(
                [SharedWorkoutExecutionState].self,
                from: data
              ) else {
            return []
        }
        return states
    }

    private func save(_ states: [SharedWorkoutExecutionState]) {
        guard let data = try? JSONEncoder().encode(states) else { return }
        defaults.set(data, forKey: key)
    }
}
