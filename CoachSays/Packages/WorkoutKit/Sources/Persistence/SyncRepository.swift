import Foundation
import WorkoutCore
import GRDB

/// The workout fields iCloud carries. Identity is the GUID (record name);
/// the owner (`memberID`) is per device and isn't synced.
public struct SyncedWorkout: Equatable, Sendable {
    public var guid: String
    public var name: String
    public var description: String?
    public var mrc: String?
    public var coachPrompt: String?
    public var isFavorite: Bool
    public var isDeleted: Bool
    public var duration: Double
    public var tss: Double
    public var intensityFactor: Double
    public var createdDate: String?
    /// Last-writer-wins clock.
    public var modifiedAt: Date

    public init(guid: String, name: String, description: String?, mrc: String?, coachPrompt: String?,
                isFavorite: Bool, isDeleted: Bool, duration: Double, tss: Double, intensityFactor: Double,
                createdDate: String?, modifiedAt: Date) {
        self.guid = guid
        self.name = name
        self.description = description
        self.mrc = mrc
        self.coachPrompt = coachPrompt
        self.isFavorite = isFavorite
        self.isDeleted = isDeleted
        self.duration = duration
        self.tss = tss
        self.intensityFactor = intensityFactor
        self.createdDate = createdDate
        self.modifiedAt = modifiedAt
    }
}

/// Database side of iCloud sync: the outbox, CloudKit system fields, the
/// sync engine's saved state, and applying records that arrive from iCloud.
/// Changes applied from iCloud never go back into the outbox.
public final class SyncRepository: @unchecked Sendable {
    public let dbQueue: DatabaseQueue

    public init(dbQueue: DatabaseQueue) {
        self.dbQueue = dbQueue
    }

    // MARK: Outbox

    public func outbox() throws -> [SyncOutboxItem] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT recordName, kind, operation, seq FROM syncOutbox").compactMap { r in
                guard let kind = SyncOutboxItem.Kind(rawValue: r["kind"]),
                      let op = SyncOutboxItem.Operation(rawValue: r["operation"]) else { return nil }
                return SyncOutboxItem(recordName: r["recordName"], kind: kind, operation: op, seq: r["seq"])
            }
        }
    }

    /// Removes entries iCloud has received, unless they changed since
    /// (`seq` moved on). Returns the ones that changed, to send again.
    @discardableResult
    public func removeFromOutbox(_ items: [SyncOutboxItem]) throws -> [SyncOutboxItem] {
        try dbQueue.write { db in
            var changed: [SyncOutboxItem] = []
            for i in items {
                try db.execute(sql: "DELETE FROM syncOutbox WHERE recordName = ? AND kind = ? AND seq = ?",
                               arguments: [i.recordName, i.kind.rawValue, i.seq])
                if db.changesCount == 0,
                   try Int.fetchOne(db, sql: "SELECT 1 FROM syncOutbox WHERE recordName = ? AND kind = ?",
                                    arguments: [i.recordName, i.kind.rawValue]) != nil {
                    changed.append(i)
                }
            }
            return changed
        }
    }

    /// The outbox entry for one record, if any.
    public func outboxItem(recordName: String, kind: SyncOutboxItem.Kind) throws -> SyncOutboxItem? {
        try outbox().first { $0.recordName == recordName && $0.kind == kind }
    }

    public func enqueue(_ item: SyncOutboxItem) throws {
        try dbQueue.write { db in try SyncOutboxItem.enqueue(item, db) }
    }

    /// Everything this device has: on first sync, and after an iCloud
    /// account change. Workouts (deleted ones too, as flags), finished rides
    /// and the settings.
    public func enqueueEverything() throws {
        try dbQueue.write { db in
            for guid in try String.fetchAll(db, sql: """
                SELECT WorkoutFileGUID FROM workoutFile WHERE WorkoutFileID >= 0 AND WorkoutFileGUID IS NOT NULL
                """) {
                try SyncOutboxItem.enqueue(SyncOutboxItem(recordName: guid, kind: .workout, operation: .save), db)
            }
            for id in try String.fetchAll(db, sql: "SELECT id FROM ride WHERE status = 'completed'") {
                try SyncOutboxItem.enqueue(SyncOutboxItem(recordName: id, kind: .ride, operation: .save), db)
            }
            try SyncOutboxItem.enqueue(SyncOutboxItem(recordName: SyncOutboxItem.settingsRecordName,
                                                      kind: .settings, operation: .save), db)
        }
    }

    // MARK: Engine state

    public func engineState() throws -> Data? {
        try dbQueue.read { db in try Data.fetchOne(db, sql: "SELECT value FROM syncState WHERE key = 'engine'") }
    }

    public func setEngineState(_ data: Data?) throws {
        try dbQueue.write { db in
            if let data {
                try db.execute(sql: "INSERT OR REPLACE INTO syncState (key, value) VALUES ('engine', ?)", arguments: [data])
            } else {
                try db.execute(sql: "DELETE FROM syncState WHERE key = 'engine'")
            }
        }
    }

    /// The settings record's system fields (there's no settings table).
    public func settingsSystemFields() throws -> Data? {
        try dbQueue.read { db in try Data.fetchOne(db, sql: "SELECT value FROM syncState WHERE key = 'settings'") }
    }

    public func setSettingsSystemFields(_ data: Data?) throws {
        try dbQueue.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO syncState (key, value) VALUES ('settings', ?)", arguments: [data])
        }
    }

    /// After an iCloud account change: forget every change tag and the engine
    /// state. Local data stays.
    public func forgetCloudState() throws {
        try dbQueue.write { db in
            try db.execute(sql: """
                UPDATE workoutFile SET CKSystemFields = NULL;
                UPDATE ride SET ckSystemFields = NULL;
                DELETE FROM syncState;
                """)
        }
    }

    // MARK: Workouts

    /// The workout as iCloud should see it, with its stored system fields.
    public func workout(guid: String) throws -> (workout: SyncedWorkout, systemFields: Data?)? {
        try dbQueue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM workoutFile WHERE WorkoutFileGUID = ?",
                                             arguments: [guid]),
                  (row["WorkoutFileID"] as Int?).map({ $0 >= 0 }) == true else { return nil }
            let w = try WorkoutFile(row: row)
            let synced = SyncedWorkout(
                guid: guid, name: w.name, description: w.description, mrc: w.fileContents,
                coachPrompt: w.coachPrompt, isFavorite: w.isFavorite, isDeleted: !w.isActive,
                duration: w.duration, tss: w.tss, intensityFactor: w.intensityFactor,
                createdDate: w.createdDate,
                modifiedAt: Date(timeIntervalSince1970: row["CKModifiedAt"] ?? 0))
            return (synced, row["CKSystemFields"])
        }
    }

    public func setWorkoutSystemFields(guid: String, _ data: Data?) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE workoutFile SET CKSystemFields = ? WHERE WorkoutFileGUID = ?",
                           arguments: [data, guid])
        }
    }

    public enum ApplyResult: Equatable, Sendable {
        /// The iCloud version is now the local one.
        case applied
        /// This device's change is newer; it stays and will be sent.
        case keptLocal
    }

    /// Applies a workout from iCloud: last writer wins by `modifiedAt`. A
    /// new workout is owned by `memberID` (this device's TrainerRoad member,
    /// or 0). Received changes are marked dirty so the Mac publishes them to
    /// TrainerRoad.
    @discardableResult
    public func applyRemote(_ remote: SyncedWorkout, systemFields: Data?, memberID: Int) throws -> ApplyResult {
        try dbQueue.write { db in
            let local = try Row.fetchOne(db, sql: """
                SELECT WorkoutFileID, CKModifiedAt FROM workoutFile WHERE WorkoutFileGUID = ?
                """, arguments: [remote.guid])
            if let local {
                let localModified = Date(timeIntervalSince1970: local["CKModifiedAt"] ?? 0)
                if localModified > remote.modifiedAt {
                    try db.execute(sql: "UPDATE workoutFile SET CKSystemFields = ? WHERE WorkoutFileGUID = ?",
                                   arguments: [systemFields, remote.guid])
                    try SyncOutboxItem.enqueue(SyncOutboxItem(recordName: remote.guid, kind: .workout, operation: .save), db)
                    return .keptLocal
                }
                try db.execute(sql: """
                    UPDATE workoutFile SET Name = ?, Description = ?, FileContents = ?, CoachPrompt = ?,
                        IsFavorite = ?, IsActive = ?, Duration = ?, TSS = ?, IntensityFactor = ?,
                        IsDirty = 1, LastUpdate = ?, CKModifiedAt = ?, CKSystemFields = ?
                    WHERE WorkoutFileGUID = ?
                    """, arguments: [remote.name, remote.description, remote.mrc, remote.coachPrompt,
                                     remote.isFavorite, !remote.isDeleted, remote.duration, remote.tss,
                                     remote.intensityFactor, ISO8601DateFormatter().string(from: remote.modifiedAt),
                                     remote.modifiedAt.timeIntervalSince1970, systemFields, remote.guid])
            } else {
                var w = WorkoutFile.blank(memberID: memberID)
                w.workoutGUID = remote.guid
                w.name = remote.name
                w.description = remote.description
                w.fileContents = remote.mrc
                w.coachPrompt = remote.coachPrompt
                w.isFavorite = remote.isFavorite
                w.isActive = !remote.isDeleted   // kept as a tombstone so stock workouts stay deleted
                w.duration = remote.duration
                w.tss = remote.tss
                w.intensityFactor = remote.intensityFactor
                w.createdDate = remote.createdDate ?? w.createdDate
                w.hasText = remote.mrc.flatMap { try? MRCParser.parse($0) }?
                    .details.intervals.contains { !$0.cues.isEmpty } ?? false
                try w.insert(db)
                try db.execute(sql: """
                    UPDATE workoutFile SET CKModifiedAt = ?, CKSystemFields = ? WHERE WorkoutFileID = ?
                    """, arguments: [remote.modifiedAt.timeIntervalSince1970, systemFields, w.id])
            }
            try db.execute(sql: "DELETE FROM syncOutbox WHERE recordName = ? AND kind = 'workout'", arguments: [remote.guid])
            return .applied
        }
    }

    /// The record was deleted in iCloud: hide the workout here.
    public func applyRemoteWorkoutDeletion(guid: String) throws {
        try dbQueue.write { db in
            try db.execute(sql: """
                UPDATE workoutFile SET IsActive = 0, CKSystemFields = NULL WHERE WorkoutFileGUID = ? AND WorkoutFileID >= 0
                """, arguments: [guid])
            try db.execute(sql: "DELETE FROM syncOutbox WHERE recordName = ? AND kind = 'workout'", arguments: [guid])
        }
    }

    // MARK: Rides

    public func ride(id: String) throws -> (ride: Ride, samples: [RideSample], systemFields: Data?)? {
        try dbQueue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM ride WHERE id = ? AND status = 'completed'",
                                             arguments: [id]),
                  let ride = RideRepository.ride(row) else { return nil }
            let samples = try Row.fetchAll(db, sql: "SELECT * FROM rideSample WHERE rideId = ? ORDER BY t",
                                           arguments: [id]).map { r in
                RideSample(t: r["t"], target: r["target"], power: r["power"], cadence: r["cadence"],
                           heartRate: r["heartRate"], alpha1: r["alpha1"])
            }
            return (ride, samples, row["ckSystemFields"])
        }
    }

    public func setRideSystemFields(id: String, _ data: Data?) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE ride SET ckSystemFields = ? WHERE id = ?", arguments: [data, id])
        }
    }

    /// A finished ride from another device. Rides don't change once
    /// finished, so one already here only takes the new system fields and
    /// an AI summary it doesn't have yet.
    public func applyRemote(_ ride: Ride, samples: [RideSample], systemFields: Data?) throws {
        try dbQueue.write { db in
            let exists = try Int.fetchOne(db, sql: "SELECT 1 FROM ride WHERE id = ?", arguments: [ride.id.uuidString]) != nil
            if !exists {
                try RideRepository.upsert(ride, db)
                for s in samples {
                    try db.execute(sql: """
                        INSERT OR REPLACE INTO rideSample (rideId, t, target, power, cadence, heartRate, alpha1)
                        VALUES (?, ?, ?, ?, ?, ?, ?)
                        """, arguments: [ride.id.uuidString, s.t, s.target, s.power, s.cadence, s.heartRate, s.alpha1])
                }
            } else if let text = ride.aiSummary {
                try db.execute(sql: "UPDATE ride SET aiSummary = ? WHERE id = ? AND aiSummary IS NULL",
                               arguments: [text, ride.id.uuidString])
            }
            try db.execute(sql: "UPDATE ride SET ckSystemFields = ? WHERE id = ?",
                           arguments: [systemFields, ride.id.uuidString])
            try db.execute(sql: "DELETE FROM syncOutbox WHERE recordName = ? AND kind = 'ride'",
                           arguments: [ride.id.uuidString])
        }
    }

    public func applyRemoteRideDeletion(id: String) throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM rideSample WHERE rideId = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM ride WHERE id = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM syncOutbox WHERE recordName = ? AND kind = 'ride'", arguments: [id])
        }
    }
}
