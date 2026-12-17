import Foundation
import Observation

@MainActor
@Observable
public final class SharedWorkoutSessionCoordinator {
    public let core: SharedWorkoutSyncCore
    public let session: MetronomeSession
    public let localDevice: SharedWorkoutDeviceIdentity

    public private(set) var countdownDeadline: Date?
    public private(set) var isEndConfirmationPresented = false
    public var shouldShowCompletionDecisionLocally: Bool {
        guard localDevice.role != .watch else { return true }
        return !hasCounterpartForActiveSession || !core.isCounterpartAvailable
    }
    public var onRemoteRecord: ((WorkoutRecord, SharedWorkoutExecutionState) -> Void)?
    public var onWorkoutSessionStarted: ((Date, UUID) -> Void)?
    public var onLocalWorkoutStarted: ((Date) -> Void)?
    public var onLocalWorkoutAbandoned: (() -> Void)?
    public var onWatchLaunchRequested: (() -> Void)?

    private var startedSessionIDs: Set<UUID> = []
    private var activeSessionID: UUID?
    private var activeSessionWritesHealthKit = false
    private var hasCounterpartForActiveSession = false

    public init(
        core: SharedWorkoutSyncCore,
        session: MetronomeSession,
        localDevice: SharedWorkoutDeviceIdentity
    ) {
        self.core = core
        self.session = session
        self.localDevice = localDevice
        core.onEvent = { [weak self] event in
            self?.handle(event)
        }
    }

    @discardableResult
    public func beginIPhoneWorkout(
        using snapshot: WorkoutExecutionSnapshot
    ) -> SharedWorkoutBeginOutcome {
        discardStaleLocalWorkoutIfNeeded()
        let outcome = begin(core.beginIPhoneWorkout(using: snapshot))
        if outcome == .started {
            onWatchLaunchRequested?()
        }
        return outcome
    }

    @discardableResult
    public func beginIPhoneWorkoutAfterCheckingRemote(
        using snapshot: WorkoutExecutionSnapshot
    ) async -> SharedWorkoutBeginOutcome {
        if core.state == nil {
            await core.requestLatestState()
        }
        discardStaleLocalWorkoutIfNeeded()
        let outcome = begin(core.beginIPhoneWorkout(using: snapshot))
        if outcome == .started {
            onWatchLaunchRequested?()
        }
        return outcome
    }

    @discardableResult
    public func beginWatchWorkout(
        using snapshot: WorkoutExecutionSnapshot
    ) -> SharedWorkoutBeginOutcome {
        discardStaleLocalWorkoutIfNeeded()
        return begin(core.beginWatchWorkout(using: snapshot))
    }

    @discardableResult
    public func finishCountdown() -> Bool {
        _ = core.confirmCountdown()
        guard let state = core.state, state.phase == .playing else { return false }
        countdownDeadline = nil
        startSessionIfNeeded(with: state)
        return true
    }

    public func pause() {
        core.pause()
    }

    public func resume() {
        core.resume()
    }

    public func adjustPausedBPM(_ bpm: BPM) {
        session.setBPM(bpm.value)
        core.adjustPausedBPM(bpm)
    }

    public func requestEnd() {
        core.requestEnd()
    }

    public func cancelEnd() {
        isEndConfirmationPresented = false
        core.cancelEnd()
    }

    @discardableResult
    public func confirmEnd() -> Bool {
        isEndConfirmationPresented = false
        return core.confirmEnd()
    }

    public func resolveCompletion(_ action: WorkoutCompletionAction) {
        switch action {
        case .continueWorkout:
            guard (try? session.resolveWorkoutCompletion(action)) == true else { return }
            core.resume()
        case .finishAndSave:
            core.requestEnd()
            _ = core.confirmEnd()
        }
    }

    public func handleNaturalCompletion() {
        core.pause()
    }

    public func refresh() {
        core.refresh()
        session.refreshExecutionProgress()
    }

    private func discardStaleLocalWorkoutIfNeeded() {
        guard let state = core.state,
              state.session.originatingDevice == localDevice else {
            return
        }
        if session.state != .idle {
            session.abandonWorkout()
            if activeSessionWritesHealthKit {
                onLocalWorkoutAbandoned?()
            }
        }
        core.discardLocalWorkout()
        countdownDeadline = nil
        isEndConfirmationPresented = false
        hasCounterpartForActiveSession = false
        activeSessionID = nil
        activeSessionWritesHealthKit = false
    }

    private func begin(_ outcome: SharedWorkoutBeginOutcome) -> SharedWorkoutBeginOutcome {
        if case .ended = core.state?.phase {
            core.acknowledgeEnded()
        }
        switch outcome {
        case .started:
            isEndConfirmationPresented = false
            hasCounterpartForActiveSession = core.isCounterpartAvailable
        case .adoptedWatchWorkout:
            hasCounterpartForActiveSession = true
            if let state = core.state {
                startSessionIfNeeded(with: state)
            }
        case .alreadyActive, .invalidSnapshot:
            break
        }
        return outcome
    }

    private func handle(_ event: SharedWorkoutSyncEvent) {
        switch event {
        case .countdown(let deadline):
            countdownDeadline = deadline
            isEndConfirmationPresented = false
            if let state = core.state,
               state.session.originatingDevice != localDevice {
                hasCounterpartForActiveSession = true
            }

        case .started:
            countdownDeadline = nil
            if localDevice.role == .watch,
               core.state?.session.originatingDevice.role == .iPhone {
                hasCounterpartForActiveSession = true
            }
            if let state = core.state {
                startSessionIfNeeded(with: state)
            }

        case .paused, .resumed, .pauseBPMChanged, .stageChanged:
            if let state = core.state {
                syncSession(with: state)
            }

        case .endRequested(let device):
            isEndConfirmationPresented = device == localDevice
            if let state = core.state {
                syncSession(with: state)
            }

        case .ended(let record):
            guard let endedState = core.latestEndedState else { return }
            let isCurrentSession = core.state?.session.recordID == record.id
            SharedWorkoutSyncLog.info("CO \(localDevice.role.rawValue) ended event current=\(isCurrentSession) sessionState=\(self.session.state)")
            if isCurrentSession {
                countdownDeadline = nil
                isEndConfirmationPresented = false
                hasCounterpartForActiveSession = false
                activeSessionID = nil
                activeSessionWritesHealthKit = false
                if session.state != .idle {
                    do {
                        try session.end(
                            recordID: record.id,
                            durationSeconds: record.durationSeconds,
                            endedAt: record.date
                        )
                    } catch {
                        session.abandonWorkout()
                        onRemoteRecord?(record, endedState)
                    }
                } else {
                    onRemoteRecord?(record, endedState)
                }
                SharedWorkoutSyncLog.info("CO after end sessionState=\(self.session.state)")
                if core.state?.phase == .ended {
                    core.acknowledgeEnded()
                }
            } else {
                onRemoteRecord?(record, endedState)
            }
            core.markEndedHandled(recordID: record.id)

        case .adoptedWatchWorkout:
            if let state = core.state {
                startSessionIfNeeded(with: state)
            }

        case .joinedIPhoneWorkout:
            hasCounterpartForActiveSession = true
            if let state = core.state {
                startSessionIfNeeded(with: state)
            }
        }
    }

    private func startSessionIfNeeded(with state: SharedWorkoutExecutionState) {
        guard state.phase.isActive else { return }
        if session.state != .idle, activeSessionID != state.session.id {
            session.abandonWorkout()
            if activeSessionWritesHealthKit {
                onLocalWorkoutAbandoned?()
            }
            activeSessionID = nil
            activeSessionWritesHealthKit = false
        }
        if session.state == .idle {
            guard session.startWorkout(
                using: state.executionSnapshot,
                elapsedSeconds: core.currentElapsed() ?? state.elapsedSeconds,
                isPaused: state.phase != .playing,
                currentBPM: state.currentBPM,
                playsAudio: state.session.originatingDevice == localDevice
            ) else {
                return
            }
        } else {
            syncSession(with: state, pausedOverride: state.phase != .playing)
        }

        activeSessionID = state.session.id
        activeSessionWritesHealthKit = state.shouldWriteHealthKit(on: localDevice)
        guard startedSessionIDs.insert(state.session.id).inserted else { return }
        let startedAt = state.startsAt ?? state.countdownDeadline
        onWorkoutSessionStarted?(startedAt, state.session.id)
        guard state.shouldWriteHealthKit(on: localDevice) else { return }
        onLocalWorkoutStarted?(startedAt)
    }

    private func syncSession(
        with state: SharedWorkoutExecutionState,
        pausedOverride: Bool? = nil
    ) {
        if session.state == .idle {
            startSessionIfNeeded(with: state)
            return
        }
        let isPaused = pausedOverride ?? (state.phase != .playing)
        session.synchronizeSharedWorkoutState(
            elapsedSeconds: isPaused
                ? state.elapsedSeconds
                : core.currentElapsed() ?? state.elapsedSeconds,
            isPaused: isPaused,
            currentBPM: state.currentBPM,
            stageIndex: state.currentStageIndex
        )
    }
}
