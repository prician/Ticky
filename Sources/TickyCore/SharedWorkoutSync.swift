import Foundation
import Observation
import os

// TEMPORARY DIAGNOSTIC LOGGING — remove once the cross-device end sync issue
// is identified. Filter Console.app by "TickySync".
enum SharedWorkoutSyncLog {
    static let logger = Logger(subsystem: "TickySync", category: "shared-workout")

    static func tag(_ state: SharedWorkoutExecutionState) -> String {
        "\(state.phase.rawValue) s=\(state.session.id.uuidString.prefix(8)) r=\(state.revision) from=\(state.sourceDevice.role.rawValue)"
    }

    static func info(_ message: String) {
        logger.notice("\(message, privacy: .public)")
    }
}

// SHARED WORKOUT STATE CONTRACT — DO NOT CHANGE CASUALLY
//
// This file is the single source of truth for cross-device workout state.
// Existing collaboration semantics are part of the product contract:
// - an active workout is joined, never replaced by a fresh countdown;
// - simultaneous countdowns converge on the session created first;
// - either device may pause/resume/request end, but only the requester may confirm end;
// - audio and HealthKit ownership stay with the originating device;
// - ended states must remain deliverable even when one device is temporarily unreachable.
//
// Any change to these rules must first be confirmed explicitly with the product owner.
// See docs/specs/v3/02-shared-workout-state-contract.md before modifying this machine.

public enum SharedWorkoutDeviceRole: String, Codable, Equatable, Sendable {
    case iPhone
    case watch
}

public struct SharedWorkoutDeviceIdentity: Codable, Equatable, Sendable {
    public let role: SharedWorkoutDeviceRole
    public let sourceID: String

    public init(role: SharedWorkoutDeviceRole, sourceID: String) {
        self.role = role
        self.sourceID = sourceID
    }
}

public struct SharedWorkoutSessionIdentity: Codable, Equatable, Sendable {
    public let id: UUID
    public let recordID: UUID
    public let originatingDevice: SharedWorkoutDeviceIdentity
    public let healthKitWriterDeviceID: String

    public init(
        id: UUID = UUID(),
        recordID: UUID = UUID(),
        originatingDevice: SharedWorkoutDeviceIdentity
    ) {
        self.id = id
        self.recordID = recordID
        self.originatingDevice = originatingDevice
        self.healthKitWriterDeviceID = originatingDevice.sourceID
    }

    public var healthKitWriterMark: V3HealthKitWriterMark {
        V3HealthKitWriterMark(
            initiatingDeviceID: originatingDevice.sourceID,
            healthKitWriterDeviceID: healthKitWriterDeviceID
        )
    }
}

public enum SharedWorkoutExecutionPhase: String, Codable, Equatable, Sendable {
    case countdown
    case playing
    case paused
    case ending
    case ended

    public var isActive: Bool {
        switch self {
        case .countdown, .playing, .paused, .ending:
            true
        case .ended:
            false
        }
    }
}

public struct SharedWorkoutExecutionState: Codable, Equatable, Sendable {
    public let session: SharedWorkoutSessionIdentity
    public let executionSnapshot: WorkoutExecutionSnapshot
    public let countdownStartedAt: Date
    public let countdownDeadline: Date
    public var startsAt: Date?
    public var elapsedSeconds: TimeInterval
    public var phase: SharedWorkoutExecutionPhase
    public var currentBPM: BPM
    public var currentStageIndex: Int?
    public var playingStartedAt: Date?
    public var endRequestedBy: SharedWorkoutDeviceIdentity?
    public var phaseBeforeEndRequest: SharedWorkoutExecutionPhase?
    public var endedAt: Date?
    public var revision: Int
    public var sourceDevice: SharedWorkoutDeviceIdentity
    public var updatedAt: Date

    public init(
        session: SharedWorkoutSessionIdentity,
        executionSnapshot: WorkoutExecutionSnapshot,
        countdownStartedAt: Date,
        countdownDeadline: Date,
        startsAt: Date? = nil,
        elapsedSeconds: TimeInterval = 0,
        phase: SharedWorkoutExecutionPhase = .countdown,
        currentBPM: BPM,
        currentStageIndex: Int? = nil,
        playingStartedAt: Date? = nil,
        endRequestedBy: SharedWorkoutDeviceIdentity? = nil,
        phaseBeforeEndRequest: SharedWorkoutExecutionPhase? = nil,
        endedAt: Date? = nil,
        revision: Int,
        sourceDevice: SharedWorkoutDeviceIdentity,
        updatedAt: Date
    ) {
        self.session = session
        self.executionSnapshot = executionSnapshot
        self.countdownStartedAt = countdownStartedAt
        self.countdownDeadline = countdownDeadline
        self.startsAt = startsAt
        self.elapsedSeconds = max(0, elapsedSeconds)
        self.phase = phase
        self.currentBPM = currentBPM
        self.currentStageIndex = currentStageIndex
        self.playingStartedAt = playingStartedAt
        self.endRequestedBy = endRequestedBy
        self.phaseBeforeEndRequest = phaseBeforeEndRequest
        self.endedAt = endedAt
        self.revision = revision
        self.sourceDevice = sourceDevice
        self.updatedAt = updatedAt
    }

    public func elapsed(at date: Date) -> TimeInterval {
        guard phase == .playing, let playingStartedAt else {
            return elapsedSeconds
        }
        return elapsedSeconds + max(0, date.timeIntervalSince(playingStartedAt))
    }

    public func stageIndex(at date: Date) -> Int? {
        guard executionSnapshot.mode == .stageTraining,
              !executionSnapshot.stages.isEmpty else {
            return nil
        }
        let elapsed = elapsed(at: date)
        var stageEnd = 0.0
        for (index, stage) in executionSnapshot.stages.enumerated() {
            stageEnd += TimeInterval(stage.durationSeconds)
            if elapsed < stageEnd {
                return index
            }
        }
        return executionSnapshot.stages.indices.last
    }

    public func shouldWriteHealthKit(on device: SharedWorkoutDeviceIdentity) -> Bool {
        session.healthKitWriterMark.shouldWrite(from: device.sourceID)
    }

    public func supersedes(_ other: Self) -> Bool {
        guard session.id == other.session.id else { return false }
        if revision != other.revision {
            return revision > other.revision
        }
        if sourceDevice.sourceID != other.sourceDevice.sourceID {
            return sourceDevice.sourceID > other.sourceDevice.sourceID
        }
        return updatedAt > other.updatedAt
    }
}

public enum SharedWorkoutBeginOutcome: Equatable, Sendable {
    case started
    case adoptedWatchWorkout
    case alreadyActive
    case invalidSnapshot
}

public enum SharedWorkoutSyncEvent: Equatable, Sendable {
    case countdown(deadline: Date)
    case started(WorkoutExecutionSnapshot)
    case paused(elapsedSeconds: TimeInterval)
    case resumed
    case pauseBPMChanged(BPM)
    case stageChanged(index: Int, bpm: BPM)
    case endRequested(by: SharedWorkoutDeviceIdentity)
    case ended(WorkoutRecord)
    case adoptedWatchWorkout
    case joinedIPhoneWorkout
}

@MainActor
public protocol SharedWorkoutSyncTransport: AnyObject {
    func send(_ state: SharedWorkoutExecutionState) throws
    func requestLatestState() async -> SharedWorkoutExecutionState?
    var isCounterpartAvailable: Bool { get }
}

public extension SharedWorkoutSyncTransport {
    func requestLatestState() async -> SharedWorkoutExecutionState? { nil }
    var isCounterpartAvailable: Bool { false }
}

public struct SharedWorkoutSyncPayload: Equatable, Sendable {
    public static let schemaVersion = 1

    private enum Key {
        static let schemaVersion = "workoutSchemaVersion"
        static let state = "workoutState"
    }

    public let state: SharedWorkoutExecutionState

    public init(state: SharedWorkoutExecutionState) {
        self.state = state
    }

    public init?(applicationContext: [String: Any]) {
        guard
            let schemaVersion = Self.intValue(from: applicationContext[Key.schemaVersion]),
            schemaVersion == Self.schemaVersion,
            let data = applicationContext[Key.state] as? Data,
            let state = try? JSONDecoder().decode(
                SharedWorkoutExecutionState.self,
                from: data
            )
        else {
            return nil
        }
        self.state = state
    }

    public var applicationContext: [String: Any] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(state) else { return [:] }
        return [
            Key.schemaVersion: Self.schemaVersion,
            Key.state: data,
        ]
    }

    private static func intValue(from value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let number = value as? NSNumber {
            let intValue = number.intValue
            guard Double(intValue) == number.doubleValue else { return nil }
            return intValue
        }
        return nil
    }
}

@MainActor
@Observable
public final class SharedWorkoutSyncCore {
    public static let countdownDuration: TimeInterval = 3

    public private(set) var state: SharedWorkoutExecutionState?
    public private(set) var latestRemoteState: SharedWorkoutExecutionState?
    public private(set) var latestEndedState: SharedWorkoutExecutionState?
    public private(set) var isTransportAvailable = true
    public var isCounterpartAvailable: Bool { transport.isCounterpartAvailable }
    public var onEvent: ((SharedWorkoutSyncEvent) -> Void)?

    public func currentElapsed(at date: Date? = nil) -> TimeInterval? {
        state?.elapsed(at: date ?? clock.now())
    }

    public var stateForSyncRequest: SharedWorkoutExecutionState? {
        state ?? latestRemoteState ?? latestEndedState
    }

    private let localDevice: SharedWorkoutDeviceIdentity
    private let clock: any MetronomeSessionClock
    private let transport: any SharedWorkoutSyncTransport
    private var emittedRecordIDs: Set<UUID> = []
    private var endedSessionIDs: Set<UUID> = []
    private var handledEndedRecordIDs: Set<UUID> = []
    private let endedSessionStore: (any SharedWorkoutEndedSessionStore)?

    public init(
        localDevice: SharedWorkoutDeviceIdentity,
        transport: any SharedWorkoutSyncTransport,
        clock: any MetronomeSessionClock = SystemMetronomeSessionClock(),
        endedSessionStore: (any SharedWorkoutEndedSessionStore)? = nil
    ) {
        self.localDevice = localDevice
        self.transport = transport
        self.clock = clock
        self.endedSessionStore = endedSessionStore
        endedSessionIDs = endedSessionStore?.loadEndedSessionIDs() ?? []
    }

    @discardableResult
    public func beginIPhoneWorkout(
        using snapshot: WorkoutExecutionSnapshot
    ) -> SharedWorkoutBeginOutcome {
        guard localDevice.role == .iPhone else { return .alreadyActive }
        return begin(using: snapshot)
    }

    /// Queries Watch before deciding whether an iPhone start joins an existing
    /// workout or creates a new one. The transport limits the wait to one second.
    @discardableResult
    public func beginIPhoneWorkoutAfterCheckingRemote(
        using snapshot: WorkoutExecutionSnapshot
    ) async -> SharedWorkoutBeginOutcome {
        guard localDevice.role == .iPhone else { return .alreadyActive }
        await requestLatestState()
        return begin(using: snapshot)
    }

    @discardableResult
    public func beginWatchWorkout(
        using snapshot: WorkoutExecutionSnapshot
    ) -> SharedWorkoutBeginOutcome {
        guard localDevice.role == .watch else { return .alreadyActive }
        return begin(using: snapshot)
    }

    /// Pulls the counterpart's latest state before a start decision. The platform
    /// transport bounds this wait so an unreachable device never blocks local start.
    public func requestLatestState() async {
        guard let remote = await transport.requestLatestState() else { return }
        receiveRemoteState(remote)
    }

    @discardableResult
    public func confirmCountdown() -> Bool {
        guard var current = state,
              current.phase == .countdown,
              clock.now() >= current.countdownDeadline else {
            return false
        }
        let now = clock.now()
        current.startsAt = current.countdownDeadline
        current.elapsedSeconds = 0
        current.phase = .playing
        current.playingStartedAt = current.countdownDeadline
        current.currentStageIndex = current.stageIndex(at: now)
        stamp(&current, at: now)
        commit(current, event: .started(current.executionSnapshot))
        return true
    }

    public func refresh(at date: Date? = nil) {
        guard var current = state,
              current.phase == .playing else {
            return
        }
        let now = date ?? clock.now()
        let stageIndex = current.stageIndex(at: now)
        guard let stageIndex,
              stageIndex != current.currentStageIndex,
              let stage = current.executionSnapshot.stages[safe: stageIndex] else {
            return
        }
        current.elapsedSeconds = current.elapsed(at: now)
        current.playingStartedAt = now
        current.currentStageIndex = stageIndex
        current.currentBPM = stage.bpm
        stamp(&current, at: now)
        commit(current, event: .stageChanged(index: stageIndex, bpm: stage.bpm))
    }

    public func pause() {
        guard var current = state,
              current.phase == .playing else {
            return
        }
        let now = clock.now()
        normalizeStage(in: &current, at: now)
        current.elapsedSeconds = current.elapsed(at: now)
        current.playingStartedAt = nil
        current.phase = .paused
        stamp(&current, at: now)
        commit(current, event: .paused(elapsedSeconds: current.elapsedSeconds))
    }

    public func resume() {
        guard var current = state,
              current.phase == .paused else {
            return
        }
        let now = clock.now()
        current.playingStartedAt = now
        current.phase = .playing
        stamp(&current, at: now)
        commit(current, event: .resumed)
    }

    public func adjustPausedBPM(_ bpm: BPM) {
        guard var current = state,
              current.phase == .paused else {
            return
        }
        if current.executionSnapshot.mode == .fixedCadence, !bpm.isValidFixedCadence {
            return
        }
        current.currentBPM = bpm
        stamp(&current, at: clock.now())
        commit(current, event: .pauseBPMChanged(bpm))
    }

    public func requestEnd() {
        guard var current = state,
              current.phase == .playing || current.phase == .paused else {
            return
        }
        let now = clock.now()
        normalizeStage(in: &current, at: now)
        if current.phase == .playing {
            current.elapsedSeconds = current.elapsed(at: now)
            current.playingStartedAt = nil
        }
        current.phaseBeforeEndRequest = current.phase
        current.phase = .ending
        current.endRequestedBy = localDevice
        stamp(&current, at: now)
        commit(current, event: .endRequested(by: localDevice))
    }

    public func cancelEnd() {
        guard var current = state,
              current.phase == .ending,
              current.endRequestedBy == localDevice else {
            return
        }
        let now = clock.now()
        let restoredPhase: SharedWorkoutExecutionPhase = current.phaseBeforeEndRequest == .playing
            ? .playing
            : .paused
        current.phase = restoredPhase
        current.endRequestedBy = nil
        current.phaseBeforeEndRequest = nil
        current.playingStartedAt = restoredPhase == .playing ? now : nil
        stamp(&current, at: now)
        if restoredPhase == .playing {
            commit(current, event: .resumed)
        } else {
            commit(current, event: .paused(elapsedSeconds: current.elapsedSeconds))
        }
    }

    @discardableResult
    public func confirmEnd() -> Bool {
        guard var current = state,
              current.phase == .ending,
              current.endRequestedBy == localDevice else {
            return false
        }
        let now = clock.now()
        current.endedAt = now
        current.phase = .ended
        current.playingStartedAt = nil
        stamp(&current, at: now)
        let record = makeRecord(for: current, endedAt: now)
        rememberEnded(sessionID: current.session.id)
        handledEndedRecordIDs.insert(record.id)
        latestEndedState = current
        commit(current, event: .ended(record))
        return true
    }

    /// Records that the local workout for an ended session has fully stopped.
    /// The transport must only acknowledge delivery after this is true.
    public func markEndedHandled(recordID: UUID) {
        handledEndedRecordIDs.insert(recordID)
    }

    public func isEndedHandled(recordID: UUID) -> Bool {
        handledEndedRecordIDs.contains(recordID)
    }

    public func acknowledgeEnded() {
        guard state?.phase == .ended else { return }
        SharedWorkoutSyncLog.info("\(localDevice.role.rawValue) ended state cleared")
        state = nil
    }

    /// Clears only the local execution state. A counterpart workout cached for
    /// adoption must survive so that a second start cannot replace it.
    public func discardActiveWorkout() {
        state = nil
    }

    /// Clears an abandoned local session before a fresh start or retry.
    public func discardLocalWorkout() {
        guard let state,
              state.session.originatingDevice == localDevice else {
            return
        }
        self.state = nil
    }

    public func receiveRemoteState(_ remote: SharedWorkoutExecutionState) {
        // An ended session is final: a late active state for it must never
        // restart or re-join the workout on this device.
        SharedWorkoutSyncLog.info("RX \(localDevice.role.rawValue) got \(SharedWorkoutSyncLog.tag(remote)); local=\(state.map { SharedWorkoutSyncLog.tag($0) } ?? "nil")")

        if remote.phase != .ended,
           endedSessionIDs.contains(remote.session.id) {
            SharedWorkoutSyncLog.info("RX ignored: session already ended")
            return
        }

        if let current = state, current.session.id == remote.session.id {
            guard remote.supersedes(current) else {
                SharedWorkoutSyncLog.info("RX ignored: not newer than local")
                return
            }
            applyRemote(remote, replacing: current)
            SharedWorkoutSyncLog.info("RX applied \(remote.phase.rawValue)")
            return
        }

        if let current = state {
            if remote.phase == .ended {
                latestRemoteState = remote
                emitEndedRecordIfNeeded(for: remote)
                return
            }

            guard remote.phase.isActive,
                  remoteWinsConflict(remote, over: current) else {
                SharedWorkoutSyncLog.info("RX ignored: different active session \(SharedWorkoutSyncLog.tag(current))")
                return
            }
            state = remote
            latestRemoteState = nil
            emitJoinedEvent(for: remote)
            return
        }

        // Standby: cache the counterpart's state instead of resuming a workout
        // behind the user's back. It is adopted when the user taps start, and an
        // ended session still has to save its record on this device.
        latestRemoteState = remote
        if remote.phase == .ended {
            emitEndedRecordIfNeeded(for: remote)
            return
        }

        // A workout the iPhone just started launches the Watch into it directly.
        if localDevice.role == .watch,
           remote.session.originatingDevice.role == .iPhone {
            state = remote
            latestRemoteState = nil
            emitJoinedEvent(for: remote)
        }
    }

    public func syncTransportDidBecomeUnavailable() {
        isTransportAvailable = false
    }

    private func begin(
        using snapshot: WorkoutExecutionSnapshot
    ) -> SharedWorkoutBeginOutcome {
        guard state == nil else { return .alreadyActive }

        // Start joins whatever workout the pair currently has, including this
        // device's own session left running by the counterpart after a relaunch.
        if let remote = latestRemoteState, remote.phase.isActive {
            latestRemoteState = nil
            state = remote
            onEvent?(.adoptedWatchWorkout)
            return .adoptedWatchWorkout
        }

        guard Self.isValidSnapshot(snapshot) else { return .invalidSnapshot }

        let now = clock.now()
        let session = SharedWorkoutSessionIdentity(originatingDevice: localDevice)
        let countdownDeadline = now.addingTimeInterval(Self.countdownDuration)
        let initial = SharedWorkoutExecutionState(
            session: session,
            executionSnapshot: snapshot,
            countdownStartedAt: now,
            countdownDeadline: countdownDeadline,
            currentBPM: snapshot.initialBPM,
            currentStageIndex: snapshot.mode == .stageTraining ? 0 : nil,
            revision: 0,
            sourceDevice: localDevice,
            updatedAt: now
        )
        latestRemoteState = nil
        commit(initial, event: .countdown(deadline: countdownDeadline))
        return .started
    }

    private func applyRemote(
        _ remote: SharedWorkoutExecutionState,
        replacing current: SharedWorkoutExecutionState
    ) {
        state = remote
        switch remote.phase {
        case .playing where current.phase == .countdown:
            onEvent?(.started(remote.executionSnapshot))
        case .playing where current.phase == .paused:
            onEvent?(.resumed)
        case .paused where current.phase == .playing:
            onEvent?(.paused(elapsedSeconds: remote.elapsedSeconds))
        case .ending where current.phase != .ending:
            if let requestedBy = remote.endRequestedBy {
                onEvent?(.endRequested(by: requestedBy))
            }
        case .ended:
            emitEndedRecordIfNeeded(for: remote)
        default:
            if remote.currentBPM != current.currentBPM,
               remote.currentStageIndex == current.currentStageIndex {
                onEvent?(.pauseBPMChanged(remote.currentBPM))
            } else if let index = remote.currentStageIndex,
                      index != current.currentStageIndex,
                      let stage = remote.executionSnapshot.stages[safe: index] {
                onEvent?(.stageChanged(index: index, bpm: stage.bpm))
            }
        }
    }

    private func emitJoinedEvent(for remote: SharedWorkoutExecutionState) {
        switch remote.phase {
        case .countdown:
            onEvent?(.countdown(deadline: remote.countdownDeadline))
        case .playing:
            onEvent?(.started(remote.executionSnapshot))
        case .paused:
            onEvent?(.paused(elapsedSeconds: remote.elapsedSeconds))
        case .ending:
            if let requestedBy = remote.endRequestedBy {
                onEvent?(.endRequested(by: requestedBy))
            }
        case .ended:
            emitEndedRecordIfNeeded(for: remote)
        }
    }

    private func rememberEnded(sessionID: UUID) {
        guard endedSessionIDs.insert(sessionID).inserted else { return }
        endedSessionStore?.saveEndedSessionIDs(endedSessionIDs)
    }

    private func emitEndedRecordIfNeeded(for state: SharedWorkoutExecutionState) {
        rememberEnded(sessionID: state.session.id)
        guard emittedRecordIDs.insert(state.session.recordID).inserted else { return }
        let endedAt = state.endedAt ?? state.updatedAt
        latestEndedState = state
        onEvent?(.ended(makeRecord(for: state, endedAt: endedAt)))
    }

    private func remoteWinsConflict(
        _ remote: SharedWorkoutExecutionState,
        over local: SharedWorkoutExecutionState
    ) -> Bool {
        guard local.phase == .countdown else { return false }
        if remote.countdownStartedAt != local.countdownStartedAt {
            return remote.countdownStartedAt < local.countdownStartedAt
        }
        return remote.session.id.uuidString < local.session.id.uuidString
    }

    private func normalizeStage(
        in state: inout SharedWorkoutExecutionState,
        at date: Date
    ) {
        guard let stageIndex = state.stageIndex(at: date),
              stageIndex != state.currentStageIndex,
              let stage = state.executionSnapshot.stages[safe: stageIndex] else {
            return
        }
        state.elapsedSeconds = state.elapsed(at: date)
        state.playingStartedAt = date
        state.currentStageIndex = stageIndex
        state.currentBPM = stage.bpm
    }

    private func stamp(_ state: inout SharedWorkoutExecutionState, at date: Date) {
        state.revision += 1
        state.sourceDevice = localDevice
        state.updatedAt = date
    }

    private func commit(
        _ state: SharedWorkoutExecutionState,
        event: SharedWorkoutSyncEvent
    ) {
        self.state = state
        onEvent?(event)
        do {
            try transport.send(state)
            isTransportAvailable = true
        } catch {
            isTransportAvailable = false
        }
    }

    private func makeRecord(
        for state: SharedWorkoutExecutionState,
        endedAt: Date
    ) -> WorkoutRecord {
        WorkoutRecord(
            id: state.session.recordID,
            snapshot: state.executionSnapshot,
            date: endedAt,
            durationSeconds: state.elapsed(at: endedAt),
            isCompleted: true
        )!
    }

    private static func isValidSnapshot(_ snapshot: WorkoutExecutionSnapshot) -> Bool {
        switch snapshot.mode {
        case .fixedCadence:
            return snapshot.stages.isEmpty
                && snapshot.singleStageTimer != nil
                && snapshot.initialBPM.isValidFixedCadence
        case .stageTraining:
            return (2...5).contains(snapshot.stages.count)
                && snapshot.singleStageTimer == nil
        }
    }
}

private extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
