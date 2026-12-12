import Foundation

public enum AccentPattern: String, Codable, CaseIterable, Equatable, Sendable {
    case none
    case heavyLight
}

public enum BeatAccent: Equatable, Sendable {
    case regular
    case heavy
    case light
}

public struct ScheduledBeat: Equatable, Sendable {
    public let index: Int
    public let dueDate: Date
    public let accent: BeatAccent

    public init(index: Int, dueDate: Date, accent: BeatAccent) {
        self.index = index
        self.dueDate = dueDate
        self.accent = accent
    }
}

public struct BeatAccentSchedule: Equatable, Sendable {
    public private(set) var bpm: BPM
    public private(set) var accentPattern: AccentPattern
    public private(set) var nextBeatIndex: Int
    public private(set) var nextBeatDueDate: Date

    public init(
        bpm: BPM,
        accentPattern: AccentPattern = .none,
        startingAt date: Date
    ) {
        self.bpm = bpm
        self.accentPattern = accentPattern
        self.nextBeatIndex = 0
        self.nextBeatDueDate = date
    }

    public var nextBeat: ScheduledBeat {
        ScheduledBeat(
            index: nextBeatIndex,
            dueDate: nextBeatDueDate,
            accent: accentPattern.beatAccent(forBeatIndex: nextBeatIndex)
        )
    }

    @discardableResult
    public mutating func advance(to date: Date) -> ScheduledBeat {
        let beatDuration = bpm.secondsPerBeat
        while nextBeatDueDate < date {
            nextBeatDueDate = nextBeatDueDate.addingTimeInterval(beatDuration)
            nextBeatIndex += 1
        }
        return nextBeat
    }

    @discardableResult
    public mutating func changeBPM(
        to bpm: BPM,
        accentPattern: AccentPattern,
        at date: Date,
        restartsAccentCycle: Bool
    ) -> ScheduledBeat {
        if restartsAccentCycle {
            nextBeatIndex = 0
            nextBeatDueDate = date
        } else {
            advance(to: date)
        }
        self.bpm = bpm
        self.accentPattern = accentPattern
        return nextBeat
    }

    public mutating func delayNextBeat(by seconds: TimeInterval) {
        nextBeatDueDate = nextBeatDueDate.addingTimeInterval(seconds)
    }
}

public extension AccentPattern {
    func beatAccent(forBeatIndex index: Int) -> BeatAccent {
        switch self {
        case .none:
            .regular
        case .heavyLight:
            index.isMultiple(of: 2) ? .heavy : .light
        }
    }
}

public struct RhythmStage: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let name: String
    public let durationSeconds: Int
    public let bpm: BPM
    public let accentPattern: AccentPattern

    public init?(
        id: UUID = UUID(),
        name: String = "",
        durationSeconds: Int,
        bpm: BPM,
        accentPattern: AccentPattern = .heavyLight
    ) {
        guard durationSeconds > 0 else { return nil }
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.durationSeconds = durationSeconds
        self.bpm = bpm
        self.accentPattern = accentPattern
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let name = try container.decode(String.self, forKey: .name)
        let durationSeconds = try container.decode(Int.self, forKey: .durationSeconds)
        let bpm = try container.decode(BPM.self, forKey: .bpm)
        let accentPattern = try container.decodeIfPresent(
            AccentPattern.self,
            forKey: .accentPattern
        ) ?? .none
        guard let stage = RhythmStage(
            id: id,
            name: name,
            durationSeconds: durationSeconds,
            bpm: bpm,
            accentPattern: accentPattern
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .durationSeconds,
                in: container,
                debugDescription: "Rhythm stage duration must be positive"
            )
        }
        self = stage
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case durationSeconds
        case bpm
        case accentPattern
    }
}

public struct Rhythm: Identifiable, Equatable, Codable, Sendable {
    public static let defaultSingleStageID = UUID(
        uuidString: "00000000-0000-0000-0000-000000000180"
    )!

    public let id: UUID
    public let name: String?
    public let stages: [RhythmStage]
    public let updatedAt: Date
    public let deletedAt: Date?

    public init?(
        id: UUID = UUID(),
        name: String? = nil,
        stages: [RhythmStage],
        updatedAt: Date = Date(),
        deletedAt: Date? = nil
    ) {
        guard !stages.isEmpty else { return nil }
        if stages.count > 1, stages.contains(where: {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) {
            return nil
        }

        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        if stages.count > 1, trimmedName?.isEmpty != false {
            return nil
        }
        self.id = id
        self.name = trimmedName?.isEmpty == false ? trimmedName : nil
        self.stages = stages
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let name = try container.decodeIfPresent(String.self, forKey: .name)
        let stages = try container.decode([RhythmStage].self, forKey: .stages)
        let updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        let deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
        guard let rhythm = Rhythm(
            id: id,
            name: name,
            stages: stages,
            updatedAt: updatedAt,
            deletedAt: deletedAt
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .stages,
                in: container,
                debugDescription: "Rhythm requires stages with valid names"
            )
        }
        self = rhythm
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case stages
        case updatedAt
        case deletedAt
    }

    public static func singleStage(
        bpm: BPM,
        name: String? = nil,
        accentPattern: AccentPattern = .heavyLight,
        id: UUID = UUID(),
        updatedAt: Date = Date()
    ) -> Rhythm? {
        guard let stage = RhythmStage(
            name: name ?? "",
            durationSeconds: 60,
            bpm: bpm,
            accentPattern: accentPattern
        ) else {
            return nil
        }
        return Rhythm(
            id: id,
            name: name,
            stages: [stage],
            updatedAt: updatedAt
        )
    }

    public static func multiStage(
        name: String?,
        stages: [RhythmStage],
        id: UUID = UUID(),
        updatedAt: Date = Date()
    ) -> Rhythm? {
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stages.isEmpty,
              trimmedName?.isEmpty == false,
              stages.allSatisfy({ !$0.name.isEmpty }),
              let rhythm = Rhythm(
                id: id,
                name: name,
                stages: stages,
                updatedAt: updatedAt
              ) else {
            return nil
        }
        return rhythm
    }

    public static func defaultSingleStage(
        bpm: BPM = .defaultValue,
        updatedAt: Date = Date()
    ) -> Rhythm {
        singleStage(
            bpm: bpm,
            id: defaultSingleStageID,
            updatedAt: updatedAt
        )!
    }

    public var isSingleStage: Bool {
        stages.count == 1
    }

    public var singleStageBPM: BPM? {
        guard let stage = stages.first, stages.count == 1 else { return nil }
        return stage.bpm
    }

    public var displayName: String {
        if let name, !name.isEmpty {
            return name
        }
        if let bpm = singleStageBPM {
            return "\(bpm.value) spm"
        }
        return "节奏"
    }

    public var typeDisplayName: String {
        isSingleStage ? "单段节奏" : "多段节奏"
    }

    public var summary: String {
        if let bpm = singleStageBPM {
            return "\(typeDisplayName) · \(bpm.value) spm"
        }

        let totalSeconds = stages.reduce(0) { $0 + $1.durationSeconds }
        let totalMinutes = totalSeconds / 60
        return "\(typeDisplayName) · \(totalMinutes) 分钟"
    }

    public func replacingSingleStage(
        name: String?,
        bpm: BPM,
        accentPattern: AccentPattern? = nil,
        updatedAt: Date
    ) -> Rhythm? {
        guard let stage = stages.first, stages.count == 1 else { return nil }
        let replacementStages = [
            RhythmStage(
                id: stage.id,
                name: stage.name,
                durationSeconds: stage.durationSeconds,
                bpm: bpm,
                accentPattern: accentPattern ?? stage.accentPattern
            )
        ].compactMap { $0 }
        return Rhythm(
            id: id,
            name: name,
            stages: replacementStages,
            updatedAt: updatedAt,
            deletedAt: deletedAt
        )
    }
}

public struct RhythmSnapshot: Equatable, Codable, Sendable {
    public let rhythm: Rhythm
    public let capturedAt: Date

    public init(rhythm: Rhythm, capturedAt: Date) {
        self.rhythm = rhythm
        self.capturedAt = capturedAt
    }
}

public protocol RhythmStorage {
    func loadSavedRhythms() -> [Rhythm]
    func saveSavedRhythms(_ rhythms: [Rhythm])
    func loadCurrentRhythm() -> Rhythm?
    func saveCurrentRhythm(_ rhythm: Rhythm)
}

public protocol MetronomeSessionClock {
    func now() -> Date
}

public struct SystemMetronomeSessionClock: MetronomeSessionClock {
    public init() {}

    public func now() -> Date {
        Date()
    }
}
