import Foundation
import GRDB

/// iCloud sync (Phase 4): CloudKit system fields on workouts and rides (so
/// change tags round-trip), a workout modification time for last-writer-wins,
/// an outbox of local changes still to send, and the sync engine's state.
public struct V10_CloudSync: DatabaseMigration {
    public static let identifier = "v10_cloud_sync"

    public static func migrate(_ db: Database) throws {
        try db.execute(sql: """
            ALTER TABLE workoutFile ADD COLUMN CKSystemFields BLOB;
            ALTER TABLE workoutFile ADD COLUMN CKModifiedAt DOUBLE;
            ALTER TABLE ride ADD COLUMN ckSystemFields BLOB;
            CREATE TABLE syncOutbox (
                recordName TEXT NOT NULL,
                kind TEXT NOT NULL,
                operation TEXT NOT NULL,
                seq INTEGER NOT NULL DEFAULT 1,
                PRIMARY KEY (recordName, kind)
            ) WITHOUT ROWID;
            CREATE TABLE syncState (
                key TEXT PRIMARY KEY NOT NULL,
                value BLOB
            ) WITHOUT ROWID;
            """)
    }
}
