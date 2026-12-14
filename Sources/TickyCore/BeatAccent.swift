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

public protocol MetronomeSessionClock {
    func now() -> Date
}

public struct SystemMetronomeSessionClock: MetronomeSessionClock {
    public init() {}

    public func now() -> Date {
        Date()
    }
}
