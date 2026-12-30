import Foundation
import WorkoutCore
import GRDB

public final class WorkoutRepository {
    private let dbQueue: DatabaseQueue

    public init(dbQueue: DatabaseQueue) {
        self.dbQueue = dbQueue
    }

    /// Active workouts (no snippets). `memberID == nil` returns every
    /// member's workouts (iPad/iPhone have no TrainerRoad member scoping).
    public func fetchAll(memberID: Int?) throws -> [WorkoutFile] {
        try dbQueue.read { db in
            var request = WorkoutFile.all()
            if let memberID { request = request.filter(Column("MemberID") == memberID) }
            return try request
                .filter(Column("IsActive") == true)
                .filter(Column("WorkoutFileID") >= 0)
                .order(Column("IsFavorite").desc, Column("WorkoutFileID").desc)
                .fetchAll(db)
        }
    }

    /// The member who owns the most stored workouts (snippets excluded).
    /// Used to pick an identity when running offline with no cached login.
    public func mostCommonMemberID() -> Int? {
        try? dbQueue.read { db in
            try Int.fetchOne(db, sql: """
                SELECT MemberID FROM workoutFile
                WHERE WorkoutFileID >= 0 AND IsActive = 1
                GROUP BY MemberID ORDER BY COUNT(*) DESC LIMIT 1
                """)
        }
    }

    /// Move a member's workouts (not snippets) to another member, marking
    /// them dirty so the next sync publishes them under the new owner.
    public func reassignWorkouts(fromMemberID old: Int, to new: Int) throws {
        try dbQueue.write { db in
            try db.execute(sql: """
                UPDATE workoutFile SET MemberID = ?, IsDirty = 1
                WHERE MemberID = ? AND WorkoutFileID >= 0
                """, arguments: [new, old])
        }
    }

    /// Snippets are shared by every member on this device.
    #if os(macOS)
    /// Import workouts from TrainerRoad's original WorkoutCreator database.
    public func importLegacyDatabase(memberID: Int) throws -> Int {
        try LegacyImporter.import(into: dbQueue, memberID: memberID)
    }
    #endif

    public func fetchSnippets() throws -> [WorkoutFile] {
        try dbQueue.read { db in
            try WorkoutFile
                .filter(Column("WorkoutFileID") < 0)
                .order(Column("SortOrder"))
                .fetchAll(db)
        }
    }

    public func fetch(id: Int) throws -> WorkoutFile? {
        try dbQueue.read { db in
            try WorkoutFile
                .filter(Column("WorkoutFileID") == id)
                .filter(Column("IsActive") == true)
                .fetchOne(db)
        }
    }

    /// Fetch by ID without filtering on IsActive — used to load soft-deleted
    /// workouts for server-side cleanup.
    public func fetchAny(id: Int) throws -> WorkoutFile? {
        try dbQueue.read { db in
            try WorkoutFile
                .filter(Column("WorkoutFileID") == id)
                .fetchOne(db)
        }
    }

    public func save(_ workout: inout WorkoutFile) throws {
        try dbQueue.write { db in
            // Records decoded from TrainerRoad carry no GUID; keep the one
            // already stored for this row rather than overwriting it.
            if workout.workoutGUID == nil, let id = workout.id {
                workout.workoutGUID = try String.fetchOne(
                    db, sql: "SELECT WorkoutFileGUID FROM workoutFile WHERE WorkoutFileID = ?",
                    arguments: [id])
            }
            if workout.workoutGUID == nil { workout.workoutGUID = UUID().uuidString }
            // Likewise the coach prompt (local only; "" clears it).
            if workout.coachPrompt == nil, let id = workout.id {
                workout.coachPrompt = try String.fetchOne(
                    db, sql: "SELECT CoachPrompt FROM workoutFile WHERE WorkoutFileID = ?", arguments: [id])
            }
            try workout.save(db)
            try Self.markChanged(id: workout.id, guid: workout.workoutGUID, db)
        }
    }

    /// Stamps the modification time and queues the workout for iCloud
    /// (snippets stay local).
    static func markChanged(id: Int?, guid: String?, _ db: Database) throws {
        guard let id, id >= 0, let guid else { return }
        try db.execute(sql: "UPDATE workoutFile SET CKModifiedAt = ? WHERE WorkoutFileID = ?",
                       arguments: [Date.now.timeIntervalSince1970, id])
        try SyncOutboxItem.enqueue(SyncOutboxItem(recordName: guid, kind: .workout, operation: .save), db)
    }

    /// Adds stock workouts whose GUID this database has never had. They're
    /// stamped as old (modified at 0), so any copy already in iCloud, such as a
    /// deletion made on another device, wins over the fresh one.
    @discardableResult
    public func addMissingStock(_ workouts: [WorkoutFile]) throws -> Int {
        try dbQueue.write { db in
            var added = 0
            for var w in workouts {
                guard let guid = w.workoutGUID,
                      try Int.fetchOne(db, sql: "SELECT 1 FROM workoutFile WHERE WorkoutFileGUID = ?",
                                       arguments: [guid]) == nil else { continue }
                try w.insert(db)
                try db.execute(sql: "UPDATE workoutFile SET CKModifiedAt = 0 WHERE WorkoutFileID = ?", arguments: [w.id])
                try SyncOutboxItem.enqueue(SyncOutboxItem(recordName: guid, kind: .workout, operation: .save), db)
                added += 1
            }
            return added
        }
    }

    /// Hides the workout; iCloud carries the deletion as a flag on its record.
    public func softDelete(id: Int) throws {
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE workoutFile SET IsActive = 0 WHERE WorkoutFileID = ?",
                arguments: [id]
            )
            let guid = try String.fetchOne(db, sql: "SELECT WorkoutFileGUID FROM workoutFile WHERE WorkoutFileID = ?",
                                           arguments: [id])
            try Self.markChanged(id: id, guid: guid, db)
        }
    }

    public func markDirty(id: Int) throws {
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE workoutFile SET IsDirty = 1 WHERE WorkoutFileID = ?",
                arguments: [id]
            )
        }
    }

    public func markSynced(id: Int, newID: Int, lastUpdate: String, lastUpdateTicks: Double) throws {
        try dbQueue.write { db in
            try db.execute(
                sql: """
                    UPDATE workoutFile
                    SET WorkoutFileID = ?, LastUpdate = ?, LastUpdateTicks = ?, IsDirty = 0
                    WHERE WorkoutFileID = ?
                    """,
                arguments: [newID, lastUpdate, lastUpdateTicks, id]
            )
        }
    }

    public func updateSortOrder(id: Int, sortOrder: Int) throws {
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE workoutFile SET SortOrder = ? WHERE WorkoutFileID = ?",
                arguments: [sortOrder, id]
            )
        }
    }

    public func fetchDirty() throws -> [WorkoutFile] {
        // IsActive filter excludes soft-deleted workouts so we don't republish
        // ghosts. softDelete() leaves IsDirty alone, so without this filter
        // every locally-deleted workout would be uploaded on the next sync.
        try dbQueue.read { db in
            try WorkoutFile
                .filter(Column("IsDirty") == true)
                .filter(Column("IsActive") == true)
                .filter(Column("WorkoutFileID") >= 0)
                .fetchAll(db)
        }
    }

    public struct WorkoutIDRecord {
        public var id: Int
        public var lastUpdateTicks: Double
        public var isDirty: Bool
        public var isActive: Bool
    }

    public func fetchIDs() throws -> [WorkoutIDRecord] {
        try dbQueue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT WorkoutFileID, LastUpdateTicks, IsDirty, IsActive FROM workoutFile WHERE WorkoutFileID >= 0"
            )
            return rows.map { WorkoutIDRecord(
                id: $0["WorkoutFileID"],
                lastUpdateTicks: $0["LastUpdateTicks"],
                isDirty: $0["IsDirty"],
                isActive: $0["IsActive"]
            )}
        }
    }

    public func hardDelete(id: Int) throws {
        try dbQueue.write { db in
            if id >= 0, let guid = try String.fetchOne(
                db, sql: "SELECT WorkoutFileGUID FROM workoutFile WHERE WorkoutFileID = ?", arguments: [id]) {
                try SyncOutboxItem.enqueue(SyncOutboxItem(recordName: guid, kind: .workout, operation: .delete), db)
            }
            try db.execute(sql: "DELETE FROM workoutFile WHERE WorkoutFileID = ?", arguments: [id])
        }
    }
}
