import Foundation
import CloudKit
import GRDB
import os
import WorkoutCore
import Persistence

/// iCloud sync of workouts, finished rides and settings through
/// `CKSyncEngine`, in one custom zone of the private database.
///
/// Local changes reach it through the database outbox (`syncOutbox`), which
/// it watches; an entry leaves the outbox only once iCloud has it. Records
/// from other devices are applied through `SyncRepository` (last writer wins
/// for workouts and settings; finished rides don't change).
public final class CloudSyncEngine: CKSyncEngineDelegate, @unchecked Sendable {
    public enum Status: Equatable, Sendable {
        case starting
        case synced(Date)
        case noAccount
        case failed(String)
    }

    private let container: CKContainer
    private let repo: SyncRepository
    private let settings: SettingsSyncSource
    private let onRemoteChange: @Sendable () -> Void
    private let onStatus: @Sendable (Status) -> Void
    private let log = Logger(subsystem: "com.phred.coachsays", category: "CloudSync")
    private let lock = OSAllocatedUnfairLock<State>(initialState: State())

    private struct State {
        var engine: CKSyncEngine?
        var observer: AnyDatabaseCancellable?
        /// Outbox `seq` of each record in the batch being sent.
        var sending: [String: SyncOutboxItem] = [:]
        var memberID = 0
        var sendTask: Task<Void, Never>?
    }

    private var engine: CKSyncEngine? { lock.withLock { $0.engine } }

    /// - Parameters:
    ///   - onRemoteChange: after records from another device were applied.
    public init(containerIdentifier: String, repo: SyncRepository, settings: SettingsSyncSource,
                onRemoteChange: @escaping @Sendable () -> Void,
                onStatus: @escaping @Sendable (Status) -> Void) {
        container = CKContainer(identifier: containerIdentifier)
        self.repo = repo
        self.settings = settings
        self.onRemoteChange = onRemoteChange
        self.onStatus = onStatus
    }

    /// The owner given to workouts that arrive from other devices (the Mac's
    /// TrainerRoad member; 0 on iPad and iPhone).
    public var memberID: Int {
        get { lock.withLock { $0.memberID } }
        set { lock.withLock { $0.memberID = newValue } }
    }

    // MARK: Start

    public func start() {
        guard engine == nil else { return }
        onStatus(.starting)
        let saved = (try? repo.engineState()).flatMap {
            try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0)
        }
        makeEngine(state: saved)
        // Send whatever changed while sync wasn't running, then keep watching.
        let observation = DatabaseRegionObservation(tracking: Table("syncOutbox"))
        let cancellable = observation.start(in: repo.dbQueue, onError: { [log] in
            log.error("outbox observation failed: \($0)")
        }, onChange: { [weak self] _ in self?.queueOutbox() })
        lock.withLock { $0.observer = cancellable }
        queueOutbox()
        // Don't wait for the engine's own scheduling (it can be slow to
        // start, or not run at all for a debug launch): sync now.
        Task { await syncNow() }
    }

    private func makeEngine(state: CKSyncEngine.State.Serialization?) {
        let config = CKSyncEngine.Configuration(database: container.privateCloudDatabase,
                                                stateSerialization: state, delegate: self)
        let engine = CKSyncEngine(config)
        lock.withLock { $0.engine = engine }
        if state == nil {
            // First run (or after an account change): make the zone and send everything.
            engine.state.add(pendingDatabaseChanges: [.saveZone(CloudRecords.zone)])
            try? repo.enqueueEverything()
        }
    }

    /// Fetch, then send. For pull-to-refresh, the app coming to the front
    /// and Settings ▸ iCloud ▸ Sync Now.
    public func syncNow() async {
        guard let engine else { return }
        do {
            try await engine.fetchChanges()
            try await engine.sendChanges()
            onStatus(.synced(.now))
        } catch {
            report(error)
        }
    }

    /// Hands every outbox entry to the engine as a pending change (adding
    /// one that's already pending does nothing), and sends soon.
    private func queueOutbox() {
        guard let engine, let items = try? repo.outbox(), !items.isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: items.map { item in
            let id = CloudRecords.recordID(item)
            return item.operation == .delete ? .deleteRecord(id) : .saveRecord(id)
        })
        scheduleSend()
    }

    /// Sends two seconds after the last local change (edits come in bursts).
    private func scheduleSend() {
        let task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, let engine = self.engine else { return }
            do {
                try await engine.sendChanges()
                self.onStatus(.synced(.now))
            } catch {
                self.report(error)
            }
        }
        lock.withLock { $0.sendTask?.cancel(); $0.sendTask = task }
    }

    private func report(_ error: Error) {
        if let ck = error as? CKError, ck.code == .notAuthenticated {
            onStatus(.noAccount)
        } else {
            onStatus(.failed(error.localizedDescription))
        }
        log.error("sync failed: \(error)")
        print("[CloudSync] sync failed: \(error)")
    }

    // MARK: CKSyncEngineDelegate

    public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            if let data = try? JSONEncoder().encode(update.stateSerialization) {
                try? repo.setEngineState(data)
            }
        case .accountChange(let change):
            handleAccountChange(change)
        case .fetchedDatabaseChanges(let changes):
            // Our zone was deleted (e.g. "Delete Data from iCloud"): keep the
            // local data and send it again.
            if changes.deletions.contains(where: { $0.zoneID == CloudRecords.zoneID }) {
                restart()
            }
        case .fetchedRecordZoneChanges(let changes):
            applyFetched(changes)
        case .sentRecordZoneChanges(let sent):
            handleSent(sent, engine: syncEngine)
        case .didSendChanges, .didFetchChanges:
            onStatus(.synced(.now))
        default:
            break
        }
    }

    public func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext,
                                          syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        guard !changes.isEmpty else { return nil }
        let outbox = Dictionary(((try? repo.outbox()) ?? []).map { (CloudRecords.recordName($0.kind, $0.recordName), $0) },
                                uniquingKeysWith: { a, _ in a })
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { [self] recordID in
            if let item = outbox[recordID.recordName] {
                lock.withLock { $0.sending[recordID.recordName] = item }
            }
            return record(for: recordID)
        }
    }

    /// The record to save for a pending change; nil drops the change (the
    /// row is gone).
    private func record(for id: CKRecord.ID) -> CKRecord? {
        guard let (kind, name) = CloudRecords.parse(id) else { return nil }
        do {
            switch kind {
            case .workout:
                guard let (w, fields) = try repo.workout(guid: name) else { return nil }
                let r = CloudRecords.record(type: CloudRecords.RecordType.workout, id: id, systemFields: fields)
                CloudRecords.fill(r, with: w)
                return r
            case .ride:
                guard let (ride, samples, fields) = try repo.ride(id: name) else { return nil }
                let r = CloudRecords.record(type: CloudRecords.RecordType.ride, id: id, systemFields: fields)
                try CloudRecords.fill(r, ride: ride, samples: samples)
                return r
            case .settings:
                let fields = try repo.settingsSystemFields()
                let r = CloudRecords.record(type: CloudRecords.RecordType.settings, id: id, systemFields: fields)
                CloudRecords.fill(r, settings: settings.currentSettings())
                return r
            }
        } catch {
            log.error("couldn't build \(id.recordName): \(error)")
            return nil
        }
    }

    // MARK: Events

    private func handleAccountChange(_ change: CKSyncEngine.Event.AccountChange) {
        switch change.changeType {
        case .signIn, .switchAccounts:
            restart()
        case .signOut:
            try? repo.forgetCloudState()
            onStatus(.noAccount)
        @unknown default:
            break
        }
    }

    /// Forget change tags and engine state and start over; this device's
    /// data stays and is sent again.
    private func restart() {
        try? repo.forgetCloudState()
        lock.withLock { $0.engine = nil; $0.sending = [:] }
        makeEngine(state: nil)
        queueOutbox()
    }

    private func applyFetched(_ changes: CKSyncEngine.Event.FetchedRecordZoneChanges) {
        var changed = false
        for mod in changes.modifications {
            changed = apply(mod.record) || changed
        }
        for deletion in changes.deletions {
            guard let (kind, name) = CloudRecords.parse(deletion.recordID) else { continue }
            switch kind {
            case .workout: try? repo.applyRemoteWorkoutDeletion(guid: name)
            case .ride: try? repo.applyRemoteRideDeletion(id: name)
            case .settings: break
            }
            changed = true
        }
        if changed { onRemoteChange() }
    }

    /// Applies one record from iCloud. Returns true if local data changed.
    @discardableResult
    private func apply(_ record: CKRecord) -> Bool {
        let fields = CloudRecords.systemFields(record)
        do {
            switch record.recordType {
            case CloudRecords.RecordType.workout:
                guard let w = CloudRecords.workout(from: record) else { return false }
                return try repo.applyRemote(w, systemFields: fields, memberID: memberID) == .applied
            case CloudRecords.RecordType.ride:
                guard let (ride, samples) = CloudRecords.ride(from: record) else { return false }
                try repo.applyRemote(ride, samples: samples, systemFields: fields)
                return true
            case CloudRecords.RecordType.settings:
                guard let s = CloudRecords.settings(from: record) else { return false }
                try repo.setSettingsSystemFields(fields)
                if s.modifiedAt > settings.currentSettings().modifiedAt {
                    settings.apply(s)
                    try repo.removeFromOutbox(repo.outbox().filter { $0.kind == .settings })
                    return true
                }
                // Ours is newer: send it (on top of the server's change tag).
                try repo.enqueue(SyncOutboxItem(recordName: SyncOutboxItem.settingsRecordName, kind: .settings, operation: .save))
                return false
            default:
                return false
            }
        } catch {
            log.error("couldn't apply \(record.recordID.recordName): \(error)")
            return false
        }
    }

    private func handleSent(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, engine: CKSyncEngine) {
        var done: [SyncOutboxItem] = []
        func finished(_ id: CKRecord.ID) {
            if let item = lock.withLock({ $0.sending.removeValue(forKey: id.recordName) }) { done.append(item) }
        }
        for record in sent.savedRecords {
            storeSystemFields(record)
            finished(record.recordID)
        }
        for id in sent.deletedRecordIDs { finished(id) }
        for (id, error) in sent.failedRecordDeletes where error.code == .unknownItem { finished(id) }   // already gone

        for failure in sent.failedRecordSaves {
            let id = failure.record.recordID
            switch failure.error.code {
            case .serverRecordChanged:
                // Another device saved first: last writer wins. Applying the
                // server copy either takes it, or keeps ours and re-queues it
                // on top of the server's change tag.
                if let server = failure.error.serverRecord {
                    if apply(server) { onRemoteChange() }
                }
                finished(id)
                queueOutbox()
            case .zoneNotFound, .userDeletedZone:
                engine.state.add(pendingDatabaseChanges: [.saveZone(CloudRecords.zone)])
                engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
            case .unknownItem:
                // Deleted in iCloud meanwhile: save it as a new record.
                clearSystemFields(id)
                engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable,
                 .requestRateLimited, .notAuthenticated, .operationCancelled, .accountTemporarilyUnavailable:
                break   // the engine tries again
            default:
                log.error("save of \(id.recordName) failed: \(failure.error)")
                print("[CloudSync] save of \(id.recordName) failed: \(failure.error)")
                onStatus(.failed(failure.error.localizedDescription))
            }
        }
        // Entries that changed while being sent stay in the outbox; send them again.
        if !done.isEmpty, let again = try? repo.removeFromOutbox(done), !again.isEmpty { queueOutbox() }
    }

    private func storeSystemFields(_ record: CKRecord) {
        guard let (kind, name) = CloudRecords.parse(record.recordID) else { return }
        let data = CloudRecords.systemFields(record)
        switch kind {
        case .workout: try? repo.setWorkoutSystemFields(guid: name, data)
        case .ride: try? repo.setRideSystemFields(id: name, data)
        case .settings: try? repo.setSettingsSystemFields(data)
        }
    }

    private func clearSystemFields(_ id: CKRecord.ID) {
        guard let (kind, name) = CloudRecords.parse(id) else { return }
        switch kind {
        case .workout: try? repo.setWorkoutSystemFields(guid: name, nil)
        case .ride: try? repo.setRideSystemFields(id: name, nil)
        case .settings: try? repo.setSettingsSystemFields(nil)
        }
    }
}
