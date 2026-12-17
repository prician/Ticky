#if canImport(WatchConnectivity)
import Foundation
import WatchConnectivity

public enum WatchConnectivityWorkoutSyncError: Error, Equatable {
    case unsupported
    case notActivated
    case notPaired
    case watchAppNotInstalled
    case invalidPayload
}

private enum SharedWorkoutWireKey {
    static let latestStateRequest = "workoutLatestStateRequest"
    static let emptyReply = "workoutEmptyReply"
    static let endedAcknowledgement = "workoutEndedAcknowledgement"
}

@MainActor
public final class WatchConnectivityWorkoutSyncTransport: NSObject,
    SharedWorkoutSyncTransport {
    private let session: WCSession
    private let endedOutbox: SharedWorkoutEndedOutbox
    private weak var core: SharedWorkoutSyncCore?
    private var activationRequested = false
    private var latestState: SharedWorkoutExecutionState?
    private var lastMetricsUserInfoSentAt: Date?
    public var onMetricsReceived: ((V3WorkoutMetricSyncPayload) -> Void)?

    public init(
        session: WCSession = .default,
        endedOutbox: SharedWorkoutEndedOutbox = SharedWorkoutEndedOutbox()
    ) {
        self.session = session
        self.endedOutbox = endedOutbox
    }

    public var isCounterpartAvailable: Bool {
        guard WCSession.isSupported(),
              session.activationState == .activated,
              session.isReachable else {
            return false
        }
        #if os(iOS)
        return session.isPaired && session.isWatchAppInstalled
        #else
        return session.isCompanionAppInstalled
        #endif
    }

    public func attach(to core: SharedWorkoutSyncCore) {
        self.core = core
    }

    public func activate() {
        SharedWorkoutSyncLog.info("WC activate requested state=\(self.session.activationState.rawValue) reachable=\(self.session.isReachable) delegateSet=\(self.session.delegate != nil)")
        guard WCSession.isSupported() else {
            core?.syncTransportDidBecomeUnavailable()
            return
        }

        session.delegate = self
        guard session.activationState != .activated else {
            activationRequested = false
            synchronizeAfterActivation()
            return
        }
        guard !activationRequested else { return }
        activationRequested = true
        session.activate()
    }

    public func send(_ state: SharedWorkoutExecutionState) throws {
        latestState = state
        if state.phase == .ended {
            endedOutbox.store(state)
        }
        guard WCSession.isSupported() else {
            throw WatchConnectivityWorkoutSyncError.unsupported
        }
        guard session.activationState == .activated else {
            throw WatchConnectivityWorkoutSyncError.notActivated
        }

        #if os(iOS)
        guard session.isPaired else {
            throw WatchConnectivityWorkoutSyncError.notPaired
        }
        guard session.isWatchAppInstalled else {
            throw WatchConnectivityWorkoutSyncError.watchAppNotInstalled
        }
        #endif

        let payload = SharedWorkoutSyncPayload(state: state)
        let context = payload.applicationContext
        guard !context.isEmpty else {
            throw WatchConnectivityWorkoutSyncError.invalidPayload
        }

        var contextError: (any Error)?
        do {
            try session.updateApplicationContext(context)
        } catch {
            contextError = error
        }

        if state.phase == .ended {
            deliverEndedState(context)
        } else if session.isReachable {
            session.sendMessage(
                context,
                replyHandler: nil,
                errorHandler: nil
            )
        }

        if let contextError {
            throw contextError
        }
    }

    public func requestLatestState() async -> SharedWorkoutExecutionState? {
        guard WCSession.isSupported(),
              session.activationState == .activated,
              session.isReachable else {
            return nil
        }
        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else { return nil }
        #else
        guard session.isCompanionAppInstalled else { return nil }
        #endif

        let request = [SharedWorkoutWireKey.latestStateRequest: true]
        let gate = SharedWorkoutOneShotReply()
        return await withCheckedContinuation { continuation in
            gate.install(continuation)
            Self.sendLatestStateRequest(request, using: session, gate: gate)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                gate.finish(nil)
            }
        }
    }

    public func sendMetrics(_ payload: V3WorkoutMetricSyncPayload) {
        guard WCSession.isSupported(),
              session.activationState == .activated else {
            return
        }

        let message = payload.message
        guard !message.isEmpty else { return }

        if session.isReachable {
            session.sendMessage(
                message,
                replyHandler: nil,
                errorHandler: nil
            )
            return
        }

        let now = Date()
        guard lastMetricsUserInfoSentAt.map({ now.timeIntervalSince($0) >= 5 }) ?? true else {
            return
        }
        lastMetricsUserInfoSentAt = now
        session.transferUserInfo(message)
    }

    private func synchronizeAfterActivation() {
        resendLatestState()
        resendPendingEndedStates()
        guard isCounterpartAvailable else { return }
        Task { @MainActor [weak self] in
            await self?.core?.requestLatestState()
        }
    }

    private func resendLatestState() {
        guard let latestState, latestState.phase != .ended else { return }
        do {
            try send(latestState)
        } catch {
            core?.syncTransportDidBecomeUnavailable()
        }
    }

    private func resendPendingEndedStates() {
        guard session.activationState == .activated else { return }
        for state in endedOutbox.all() {
            let payload = SharedWorkoutSyncPayload(state: state)
            let context = payload.applicationContext
            guard !context.isEmpty else { continue }
            deliverEndedState(context)
        }
    }

    private func deliverEndedState(_ context: [String: Any]) {
        guard session.activationState == .activated else { return }
        session.transferUserInfo(context)
        if session.isReachable {
            session.sendMessage(
                context,
                replyHandler: nil,
                errorHandler: nil
            )
        }
    }

    private func acknowledgeEnded(recordID: UUID) {
        guard session.activationState == .activated else { return }
        let message = [SharedWorkoutWireKey.endedAcknowledgement: recordID.uuidString]
        session.transferUserInfo(message)
        if session.isReachable {
            session.sendMessage(
                message,
                replyHandler: nil,
                errorHandler: nil
            )
        }
    }
}

extension WatchConnectivityWorkoutSyncTransport: WCSessionDelegate {
    public nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        Task { @MainActor [weak self] in
            self?.activationRequested = false
            guard error == nil, activationState == .activated else {
                self?.core?.syncTransportDidBecomeUnavailable()
                return
            }
            self?.synchronizeAfterActivation()
        }
    }

    public nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        handleIncoming(applicationContext)
    }

    public nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any]
    ) {
        handleIncoming(message)
    }

    public nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        if Self.isLatestStateRequest(message) {
            let reply = SharedWorkoutReplyHandler(replyHandler)
            Task { @MainActor [weak self] in
                guard let self, let state = self.core?.stateForSyncRequest else {
                    reply.send([SharedWorkoutWireKey.emptyReply: true])
                    return
                }
                reply.send(SharedWorkoutSyncPayload(state: state).applicationContext)
            }
            return
        }

        handleIncoming(message)
        replyHandler([SharedWorkoutWireKey.emptyReply: true])
    }

    public nonisolated func session(
        _ session: WCSession,
        didReceiveUserInfo userInfo: [String: Any]
    ) {
        handleIncoming(userInfo)
    }

    public nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.session.activationState != .activated {
                self.activate()
            } else if self.session.isReachable {
                self.synchronizeAfterActivation()
            }
        }
    }

    #if os(iOS)
    public nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.session.activationState != .activated {
                self.activate()
            } else if self.session.isReachable {
                self.synchronizeAfterActivation()
            }
        }
    }

    public nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    public nonisolated func sessionDidDeactivate(_ session: WCSession) {
        Task { @MainActor [weak self] in
            self?.activate()
        }
    }
    #endif

    private nonisolated static func sendLatestStateRequest(
        _ request: [String: Any],
        using session: WCSession,
        gate: SharedWorkoutOneShotReply
    ) {
        session.sendMessage(
            request,
            replyHandler: { reply in
                let payload = SharedWorkoutSyncPayload(applicationContext: reply)
                gate.finish(payload?.state)
            },
            errorHandler: { _ in
                gate.finish(nil)
            }
        )
    }

    private nonisolated static func isLatestStateRequest(_ message: [String: Any]) -> Bool {
        message[SharedWorkoutWireKey.latestStateRequest] as? Bool == true
    }

    private nonisolated static func acknowledgedRecordID(
        in message: [String: Any]
    ) -> UUID? {
        guard let value = message[SharedWorkoutWireKey.endedAcknowledgement] as? String else {
            return nil
        }
        return UUID(uuidString: value)
    }

    private nonisolated func handleIncoming(_ message: [String: Any]) {
        SharedWorkoutSyncLog.info("WC incoming keys=\(message.keys.sorted())")
        if let payload = V3WorkoutMetricSyncPayload(message: message) {
            Task { @MainActor [weak self] in
                self?.onMetricsReceived?(payload)
            }
            return
        }

        if let recordID = Self.acknowledgedRecordID(in: message) {
            Task { @MainActor [weak self] in
                self?.endedOutbox.remove(recordID: recordID)
            }
            return
        }

        guard let payload = SharedWorkoutSyncPayload(applicationContext: message) else {
            SharedWorkoutSyncLog.info("WC dropped message keys=\(message.keys.sorted())")
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            SharedWorkoutSyncLog.info("WC coreAttached=\(self.core != nil) reachable=\(self.session.isReachable)")
            self.core?.receiveRemoteState(payload.state)
            let recordID = payload.state.session.recordID
            if payload.state.phase == .ended {
                let handled = self.core?.isEndedHandled(recordID: recordID) == true
                SharedWorkoutSyncLog.info("WC ended handled=\(handled) ack=\(handled)")
                if handled {
                    self.acknowledgeEnded(recordID: recordID)
                }
            }
        }
    }
}

private final class SharedWorkoutOneShotReply: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<SharedWorkoutExecutionState?, Never>?

    func install(
        _ continuation: CheckedContinuation<SharedWorkoutExecutionState?, Never>
    ) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    func finish(_ state: SharedWorkoutExecutionState?) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: state)
    }
}

private final class SharedWorkoutReplyHandler: @unchecked Sendable {
    private let handler: ([String: Any]) -> Void

    init(_ handler: @escaping ([String: Any]) -> Void) {
        self.handler = handler
    }

    func send(_ reply: [String: Any]) {
        handler(reply)
    }
}
#endif
