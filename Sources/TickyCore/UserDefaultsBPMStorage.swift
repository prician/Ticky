import Foundation

public struct UserDefaultsBPMStorage: BPMStorage {
    private static let bpmKey = "ticky.bpm"
    private static let stableSourceIDKey = "ticky.sync.sourceID"

    private let defaults: UserDefaults

    nonisolated public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    nonisolated public func loadBPM() -> Int? {
        guard defaults.object(forKey: Self.bpmKey) != nil else { return nil }
        return defaults.integer(forKey: Self.bpmKey)
    }

    nonisolated public func saveBPM(_ bpm: BPM) {
        defaults.set(bpm.value, forKey: Self.bpmKey)
    }

    public static func stableSourceID(defaults: UserDefaults) -> String {
        if let sourceID = defaults.string(forKey: stableSourceIDKey), !sourceID.isEmpty {
            return sourceID
        }

        let sourceID = UUID().uuidString
        defaults.set(sourceID, forKey: stableSourceIDKey)
        return sourceID
    }
}
