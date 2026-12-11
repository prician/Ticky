import Foundation

public enum RhythmCandidateSource: Equatable, Sendable {
    case recentSelection
    case recentUse
}

public struct RhythmCandidate: Identifiable, Equatable, Sendable {
    public let rhythm: Rhythm
    public let source: RhythmCandidateSource
    public let recordID: UUID?

    public var id: UUID {
        rhythm.id
    }

    public init(
        rhythm: Rhythm,
        source: RhythmCandidateSource,
        recordID: UUID? = nil
    ) {
        self.rhythm = rhythm
        self.source = source
        self.recordID = recordID
    }
}

public struct RecentRhythmCandidates: Equatable, Sendable {
    public let candidates: [RhythmCandidate]

    public init(currentSelection: Rhythm, sessionRecords: [SessionRecord]) {
        var seenRhythmIDs: Set<UUID> = [currentSelection.id]
        var recentUseCandidates: [RhythmCandidate] = []

        for record in sessionRecords.sorted(by: { $0.date > $1.date }) {
            let rhythm = record.snapshot.rhythm
            guard seenRhythmIDs.insert(rhythm.id).inserted else { continue }
            recentUseCandidates.append(
                RhythmCandidate(
                    rhythm: rhythm,
                    source: .recentUse,
                    recordID: record.id
                )
            )
            if recentUseCandidates.count == 5 {
                break
            }
        }

        candidates = [
            RhythmCandidate(rhythm: currentSelection, source: .recentSelection)
        ] + recentUseCandidates
    }
}
