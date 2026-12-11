import Foundation

public struct UserDefaultsBPMSyncStorage: BPMStorage, BPMSyncRecordStorage {
    private static let bpmKey = "ticky.bpm"
    private static let modifiedAtKey = "ticky.bpm.modifiedAt"
    private static let sourceIDKey = "ticky.bpm.sourceID"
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

    nonisolated public func loadRecord() -> BPMSyncRecord? {
        if let modifiedAt = defaults.object(forKey: Self.modifiedAtKey) as? Date,
           let sourceID = defaults.string(forKey: Self.sourceIDKey),
           !sourceID.isEmpty {
            return BPMSyncRecord(applicationContext: [
                "bpm": defaults.integer(forKey: Self.bpmKey),
                "modifiedAt": modifiedAt,
                "sourceID": sourceID,
            ])
        }

        guard let value = loadBPM(), let bpm = BPM(value) else {
            return nil
        }
        return BPMSyncRecord(
            bpm: bpm,
            modifiedAt: .distantPast,
            sourceID: Self.stableSourceID(defaults: defaults)
        )
    }

    nonisolated public func saveRecord(_ record: BPMSyncRecord) {
        defaults.set(record.bpm.value, forKey: Self.bpmKey)
        defaults.set(record.modifiedAt, forKey: Self.modifiedAtKey)
        defaults.set(record.sourceID, forKey: Self.sourceIDKey)
    }

    nonisolated public func reset() {
        defaults.removeObject(forKey: Self.bpmKey)
        defaults.removeObject(forKey: Self.modifiedAtKey)
        defaults.removeObject(forKey: Self.sourceIDKey)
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
