import Foundation
import Observation

public struct BPMSyncRecord: Equatable, Sendable {
    private enum Key {
        static let bpm = "bpm"
        static let modifiedAt = "modifiedAt"
        static let sourceID = "sourceID"
    }

    public let bpm: BPM
    public let modifiedAt: Date
    public let sourceID: String

    public init(bpm: BPM, modifiedAt: Date, sourceID: String) {
        self.bpm = bpm
        self.modifiedAt = modifiedAt
        self.sourceID = sourceID
    }

    public init?(applicationContext: [String: Any]) {
        guard
            let bpm = Self.validatedBPM(applicationContext[Key.bpm]),
            let modifiedAt = applicationContext[Key.modifiedAt] as? Date,
            let sourceID = applicationContext[Key.sourceID] as? String,
            !sourceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }

        self.init(bpm: bpm, modifiedAt: modifiedAt, sourceID: sourceID)
    }

    public var applicationContext: [String: Any] {
        [
            Key.bpm: bpm.value,
            Key.modifiedAt: modifiedAt,
            Key.sourceID: sourceID,
        ]
    }

    public func supersedes(_ other: BPMSyncRecord?) -> Bool {
        guard let other else { return true }
        if modifiedAt != other.modifiedAt {
            return modifiedAt > other.modifiedAt
        }
        return sourceID > other.sourceID
    }

    private static func validatedBPM(_ value: Any?) -> BPM? {
        guard let number = value as? NSNumber else { return nil }
        let intValue = number.intValue
        guard Double(intValue) == number.doubleValue else { return nil }
        return BPM(intValue)
    }
}

public protocol BPMSyncRecordStorage {
    func loadRecord() -> BPMSyncRecord?
    func saveRecord(_ record: BPMSyncRecord)
}

@MainActor
public protocol BPMSyncTransport: AnyObject {
    func send(_ record: BPMSyncRecord) throws
}

public protocol BPMSyncClock {
    func now() -> Date
}

public struct SystemBPMSyncClock: BPMSyncClock {
    public init() {}

    public func now() -> Date {
        Date()
    }
}

public enum BPMSyncStatus: Equatable, Sendable {
    case waitingForSync
    case unavailable
    case updated
}

@MainActor
@Observable
public final class BPMSyncCore {
    public private(set) var bpm: BPM
    public private(set) var status: BPMSyncStatus
    public private(set) var latestRecord: BPMSyncRecord?

    private let sourceID: String
    private let storage: any BPMSyncRecordStorage
    private let transport: any BPMSyncTransport
    private let clock: any BPMSyncClock
    private let applyRemoteBPM: @MainActor (BPM) -> Void

    public init(
        sourceID: String,
        storage: any BPMSyncRecordStorage,
        transport: any BPMSyncTransport,
        clock: any BPMSyncClock,
        applyRemoteBPM: @escaping @MainActor (BPM) -> Void = { _ in }
    ) {
        let record = storage.loadRecord()
        self.sourceID = sourceID
        self.storage = storage
        self.transport = transport
        self.clock = clock
        self.applyRemoteBPM = applyRemoteBPM
        self.bpm = record?.bpm ?? .defaultValue
        self.latestRecord = record
        self.status = record.map { $0.sourceID == sourceID ? .waitingForSync : .updated }
            ?? .waitingForSync
    }

    public func localBPMDidChange(_ bpm: BPM) {
        let now = clock.now()
        let modifiedAt: Date
        if let latestRecord, latestRecord.sourceID == sourceID, now <= latestRecord.modifiedAt {
            modifiedAt = latestRecord.modifiedAt.addingTimeInterval(0.001)
        } else {
            modifiedAt = now
        }

        let record = BPMSyncRecord(bpm: bpm, modifiedAt: modifiedAt, sourceID: sourceID)
        self.bpm = bpm
        self.latestRecord = record
        storage.saveRecord(record)
        send(record)
    }

    public func receiveApplicationContext(_ applicationContext: [String: Any]) {
        guard let record = BPMSyncRecord(applicationContext: applicationContext) else {
            return
        }
        receiveRecord(record)
    }

    public func syncTransportDidBecomeUnavailable() {
        status = .unavailable
    }

    @discardableResult
    public func retrySync() -> Bool {
        guard let latestRecord, latestRecord.sourceID == sourceID else {
            return false
        }
        send(latestRecord)
        return true
    }

    func receiveRecord(_ record: BPMSyncRecord) {
        guard record.supersedes(latestRecord) else { return }

        latestRecord = record
        bpm = record.bpm
        storage.saveRecord(record)
        applyRemoteBPM(record.bpm)
        status = .updated
    }

    private func send(_ record: BPMSyncRecord) {
        do {
            try transport.send(record)
            status = .waitingForSync
        } catch {
            status = .unavailable
        }
    }
}
