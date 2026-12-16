import Foundation
import GRDB

final class WorkoutRepository {
    private let dbQueue: DatabaseQueue

    init(dbQueue: DatabaseQueue) {
        self.dbQueue = dbQueue
    }

    func fetchAll(memberID: Int) throws -> [WorkoutFile] {
        try dbQueue.read { db in
            try WorkoutFile
                .filter(Column("MemberID") == memberID)
                .filter(Column("IsActive") == true)
                .filter(Column("WorkoutFileID") >= 0)
                .order(Column("IsFavorite").desc, Column("WorkoutFileID").desc)
                .fetchAll(db)
        }
    }

    /// The member who owns the most stored workouts (snippets excluded).
    /// Used to pick an identity when running offline with no cached login.
    func mostCommonMemberID() -> Int? {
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
    func reassignWorkouts(fromMemberID old: Int, to new: Int) throws {
        try dbQueue.write { db in
            try db.execute(sql: """
                UPDATE workoutFile SET MemberID = ?, IsDirty = 1
                WHERE MemberID = ? AND WorkoutFileID >= 0
                """, arguments: [new, old])
        }
    }

    /// Snippets are shared by every member on this device.
    /// Import workouts from TrainerRoad's original WorkoutCreator database.
    func importLegacyDatabase(memberID: Int) throws -> Int {
        try LegacyImporter.import(into: dbQueue, memberID: memberID)
    }

    func fetchSnippets() throws -> [WorkoutFile] {
        try dbQueue.read { db in
            try WorkoutFile
                .filter(Column("WorkoutFileID") < 0)
                .order(Column("SortOrder"))
                .fetchAll(db)
        }
    }

    func fetch(id: Int) throws -> WorkoutFile? {
        try dbQueue.read { db in
            try WorkoutFile
                .filter(Column("WorkoutFileID") == id)
                .filter(Column("IsActive") == true)
                .fetchOne(db)
        }
    }

    /// Fetch by ID without filtering on IsActive — used to load soft-deleted
    /// workouts for server-side cleanup.
    func fetchAny(id: Int) throws -> WorkoutFile? {
        try dbQueue.read { db in
            try WorkoutFile
                .filter(Column("WorkoutFileID") == id)
                .fetchOne(db)
        }
    }

    func save(_ workout: inout WorkoutFile) throws {
        try dbQueue.write { db in
            // Records decoded from TrainerRoad carry no GUID; keep the one
            // already stored for this row rather than overwriting it.
            if workout.workoutGUID == nil, let id = workout.id {
                workout.workoutGUID = try String.fetchOne(
                    db, sql: "SELECT WorkoutFileGUID FROM workoutFile WHERE WorkoutFileID = ?",
                    arguments: [id])
            }
            if workout.workoutGUID == nil { workout.workoutGUID = UUID().uuidString }
            try workout.save(db)
        }
    }

    func softDelete(id: Int) throws {
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE workoutFile SET IsActive = 0 WHERE WorkoutFileID = ?",
                arguments: [id]
            )
        }
    }

    func markDirty(id: Int) throws {
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE workoutFile SET IsDirty = 1 WHERE WorkoutFileID = ?",
                arguments: [id]
            )
        }
    }

    func markSynced(id: Int, newID: Int, lastUpdate: String, lastUpdateTicks: Double) throws {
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

    func updateSortOrder(id: Int, sortOrder: Int) throws {
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE workoutFile SET SortOrder = ? WHERE WorkoutFileID = ?",
                arguments: [sortOrder, id]
            )
        }
    }

    func fetchDirty() throws -> [WorkoutFile] {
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

    struct WorkoutIDRecord {
        var id: Int
        var lastUpdateTicks: Double
        var isDirty: Bool
        var isActive: Bool
    }

    func fetchIDs() throws -> [WorkoutIDRecord] {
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

    func hardDelete(id: Int) throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM workoutFile WHERE WorkoutFileID = ?", arguments: [id])
        }
    }
}
