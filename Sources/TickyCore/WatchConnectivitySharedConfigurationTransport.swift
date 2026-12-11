#if canImport(WatchConnectivity)
import Foundation
import WatchConnectivity

public enum WatchConnectivitySharedConfigurationSyncError: Error, Equatable {
    case unsupported
    case notActivated
    case notPaired
    case watchAppNotInstalled
}

@MainActor
public final class WatchConnectivitySharedConfigurationTransport: NSObject,
    SharedConfigurationTransport {
    private let session: WCSession
    private weak var core: SharedConfigurationSyncCore?
    private var activationRequested = false

    public init(session: WCSession = .default) {
        self.session = session
    }

    public func attach(to core: SharedConfigurationSyncCore) {
        self.core = core
    }

    public func activate() {
        guard WCSession.isSupported() else {
            core?.syncTransportDidBecomeUnavailable()
            return
        }

        session.delegate = self
        if session.activationState == .activated {
            activationRequested = false
            core?.retrySync()
            return
        }
        guard !activationRequested else { return }
        activationRequested = true
        session.activate()
    }

    public func send(_ payload: SharedConfigurationPayload) throws {
        guard session.activationState == .activated else {
            throw WatchConnectivitySharedConfigurationSyncError.notActivated
        }

        #if os(iOS)
        guard session.isPaired else {
            throw WatchConnectivitySharedConfigurationSyncError.notPaired
        }
        guard session.isWatchAppInstalled else {
            throw WatchConnectivitySharedConfigurationSyncError.watchAppNotInstalled
        }
        #endif

        try session.updateApplicationContext(payload.applicationContext)
    }
}

extension WatchConnectivitySharedConfigurationTransport: WCSessionDelegate {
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
                self?.core?.retrySync()
            }
        }
    }

    public nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        guard let payload = SharedConfigurationPayload(
            applicationContext: applicationContext
        ) else {
            return
        }
        Task { @MainActor [weak self] in
            self?.core?.receivePayload(payload)
        }
    }

    public nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let activated = session.activationState == .activated
        Task { @MainActor [weak self] in
            if activated {
                self?.core?.retrySync()
            } else {
                self?.activate()
            }
        }
    }

    #if os(iOS)
    public nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        let activated = session.activationState == .activated
        Task { @MainActor [weak self] in
            if activated {
                self?.core?.retrySync()
            } else {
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
}
#endif
