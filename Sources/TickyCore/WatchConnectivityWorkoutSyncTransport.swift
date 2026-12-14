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

@MainActor
public final class WatchConnectivityWorkoutSyncTransport: NSObject,
    SharedWorkoutSyncTransport {
    private let session: WCSession
    private weak var core: SharedWorkoutSyncCore?
    private var activationRequested = false
    private var latestState: SharedWorkoutExecutionState?
    private var lastMetricsUserInfoSentAt: Date?
    public var onMetricsReceived: ((V3WorkoutMetricSyncPayload) -> Void)?

    public init(session: WCSession = .default) {
        self.session = session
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
        guard WCSession.isSupported() else {
            core?.syncTransportDidBecomeUnavailable()
            return
        }

        session.delegate = self
        guard session.activationState != .activated else {
            activationRequested = false
            return
        }
        guard !activationRequested else { return }
        activationRequested = true
        session.activate()
    }

    public func send(_ state: SharedWorkoutExecutionState) throws {
        latestState = state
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
        try session.updateApplicationContext(context)
        if session.isReachable {
            session.sendMessage(context, replyHandler: nil, errorHandler: nil)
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
            session.sendMessage(message, replyHandler: nil, errorHandler: nil)
            return
        }

        let now = Date()
        guard lastMetricsUserInfoSentAt.map({ now.timeIntervalSince($0) >= 5 }) ?? true else {
            return
        }
        lastMetricsUserInfoSentAt = now
        session.transferUserInfo(message)
    }
}

extension WatchConnectivityWorkoutSyncTransport: WCSessionDelegate {
    public nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        let failed = error != nil
        Task { @MainActor [weak self] in
            self?.activationRequested = false
            if failed {
                self?.core?.syncTransportDidBecomeUnavailable()
            } else {
                self?.resendLatestState()
            }
        }
    }

    public nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        receive(applicationContext)
    }

    public nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any]
    ) {
        if let payload = V3WorkoutMetricSyncPayload(message: message) {
            Task { @MainActor [weak self] in
                self?.onMetricsReceived?(payload)
            }
            return
        }
        receive(message)
    }

    public nonisolated func session(
        _ session: WCSession,
        didReceiveUserInfo userInfo: [String: Any]
    ) {
        if let payload = V3WorkoutMetricSyncPayload(message: userInfo) {
            Task { @MainActor [weak self] in
                self?.onMetricsReceived?(payload)
            }
        }
    }

    public nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        if session.activationState != .activated {
            Task { @MainActor [weak self] in
                self?.activate()
            }
        }
    }

    #if os(iOS)
    public nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        if session.activationState != .activated {
            Task { @MainActor [weak self] in
                self?.activate()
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

    private nonisolated func receive(_ context: [String: Any]) {
        guard let payload = SharedWorkoutSyncPayload(applicationContext: context) else {
            return
        }
        Task { @MainActor [weak self] in
            self?.core?.receiveRemoteState(payload.state)
        }
    }

    private func resendLatestState() {
        guard let latestState else { return }
        do {
            try send(latestState)
        } catch {
            core?.syncTransportDidBecomeUnavailable()
        }
    }
}
#endif
