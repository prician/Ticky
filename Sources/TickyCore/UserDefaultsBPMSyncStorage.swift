import Foundation

public struct UserDefaultsBPMSyncStorage: BPMStorage,
    RhythmStorage,
    SharedConfigurationStorage,
    SessionRecordStorage {
    private static let bpmKey = "ticky.bpm"
    private static let savedRhythmsKey = "ticky.rhythms"
    private static let currentRhythmKey = "ticky.rhythm.current"
    private static let modifiedAtKey = "ticky.bpm.modifiedAt"
    private static let sourceIDKey = "ticky.bpm.sourceID"
    private static let stableSourceIDKey = "ticky.sync.sourceID"
    private static let sharedConfigurationKey = "ticky.sharedConfiguration"
    private static let sessionRecordsKey = "ticky.sessionRecords"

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

    nonisolated public func loadSavedRhythms() -> [Rhythm] {
        guard let data = defaults.data(forKey: Self.savedRhythmsKey),
              let rhythms = try? JSONDecoder().decode([Rhythm].self, from: data)
        else {
            return []
        }
        return rhythms.filter { $0.deletedAt == nil }
    }

    nonisolated public func saveSavedRhythms(_ rhythms: [Rhythm]) {
        let availableRhythms = rhythms.filter { $0.deletedAt == nil }
        if let data = try? JSONEncoder().encode(availableRhythms) {
            defaults.set(data, forKey: Self.savedRhythmsKey)
        }
    }

    nonisolated public func loadCurrentRhythm() -> Rhythm? {
        if let data = defaults.data(forKey: Self.currentRhythmKey),
           let rhythm = try? JSONDecoder().decode(Rhythm.self, from: data) {
            return reconciledCurrentRhythm(rhythm)
        }

        let bpm = loadBPM()
            .flatMap(BPM.init)
            .flatMap { $0.isValidFixedCadence ? $0 : nil }
            ?? .defaultValue
        let rhythm = Rhythm.defaultSingleStage(bpm: bpm)
        saveCurrentRhythm(rhythm)
        return rhythm
    }

    nonisolated public func loadSharedConfiguration() -> SharedConfiguration? {
        if let data = defaults.data(forKey: Self.sharedConfigurationKey),
           let configuration = try? JSONDecoder().decode(
               SharedConfiguration.self,
               from: data
           ),
           configuration.schemaVersion == SharedConfiguration.schemaVersion {
            return configuration
        }

        let sourceID = Self.stableSourceID(defaults: defaults)
        let storedRhythms = loadSavedRhythms()
        let currentRhythm = loadCurrentRhythm() ?? Rhythm.defaultSingleStage()
        var rhythms = storedRhythms
        if !rhythms.contains(where: { $0.id == currentRhythm.id }) {
            rhythms.append(currentRhythm)
        }
        let configuration = SharedConfiguration(
            rhythms: rhythms.map {
                SharedRhythmDefinition(rhythm: $0, sourceID: sourceID)
            },
            currentSelection: SharedCurrentSelection(
                rhythm: currentRhythm,
                modifiedAt: .distantPast,
                sourceID: sourceID
            )
        )
        saveSharedConfiguration(configuration)
        return configuration
    }

    nonisolated public func saveSharedConfiguration(_ configuration: SharedConfiguration) {
        guard let data = try? JSONEncoder().encode(configuration) else { return }
        defaults.set(data, forKey: Self.sharedConfigurationKey)
    }

    nonisolated public func loadSessionRecords() -> [SessionRecord] {
        guard let data = defaults.data(forKey: Self.sessionRecordsKey),
              let records = try? JSONDecoder().decode([SessionRecord].self, from: data)
        else {
            return []
        }
        return SessionRecordRetention.keepingLatest(records)
    }

    nonisolated public func saveSessionRecords(_ records: [SessionRecord]) {
        guard let data = try? JSONEncoder().encode(
            SessionRecordRetention.keepingLatest(records)
        ) else {
            return
        }
        defaults.set(data, forKey: Self.sessionRecordsKey)
    }

    nonisolated private func reconciledCurrentRhythm(_ rhythm: Rhythm) -> Rhythm {
        guard rhythm.isSingleStage,
              let storedBPM = loadBPM()
                .flatMap(BPM.init)
                .flatMap({ $0.isValidFixedCadence ? $0 : nil }),
              let stage = rhythm.stages.first,
              storedBPM != stage.bpm,
              let updatedStage = RhythmStage(
                id: stage.id,
                name: stage.name,
                durationSeconds: stage.durationSeconds,
                bpm: storedBPM,
                accentPattern: stage.accentPattern
              ),
              let updatedRhythm = Rhythm(
                id: rhythm.id,
                name: rhythm.name,
                stages: [updatedStage],
                updatedAt: rhythm.updatedAt,
                deletedAt: rhythm.deletedAt
              ) else {
            return rhythm
        }

        saveCurrentRhythm(updatedRhythm)
        return updatedRhythm
    }

    nonisolated public func saveCurrentRhythm(_ rhythm: Rhythm) {
        if let bpm = rhythm.singleStageBPM {
            saveBPM(bpm)
        }
        if let data = try? JSONEncoder().encode(rhythm) {
            defaults.set(data, forKey: Self.currentRhythmKey)
        }
    }

    nonisolated public func reset() {
        defaults.removeObject(forKey: Self.bpmKey)
        defaults.removeObject(forKey: Self.savedRhythmsKey)
        defaults.removeObject(forKey: Self.currentRhythmKey)
        defaults.removeObject(forKey: Self.modifiedAtKey)
        defaults.removeObject(forKey: Self.sourceIDKey)
        defaults.removeObject(forKey: Self.sharedConfigurationKey)
        defaults.removeObject(forKey: Self.sessionRecordsKey)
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
