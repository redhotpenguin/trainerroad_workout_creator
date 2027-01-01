import Foundation
import WorkoutCore
import GRDB

/// Owns the SQLite connection and schema. The app creates one on-disk
/// instance at launch and injects its repository into the stores; tests and
/// previews use `inMemory()`.
public final class AppDatabase {
    public let dbQueue: DatabaseQueue

    public init(dbQueue: DatabaseQueue) throws {
        self.dbQueue = dbQueue
        try Self.migrator.migrate(dbQueue)
    }

    /// `~/Library/Application Support/CoachSays/workouts.sqlite`, with the
    /// bundled snippets installed.
    public static func onDisk() throws -> AppDatabase {
        let appSupport = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)
        let dbDir = appSupport.appendingPathComponent(LegacyAppMigration.folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let db = try AppDatabase(dbQueue: DatabaseQueue(path: dbDir.appendingPathComponent("workouts.sqlite").path))
        try SnippetSeeder.seedIfNeeded(dbQueue: db.dbQueue)
        return db
    }

    public static func inMemory() throws -> AppDatabase {
        try AppDatabase(dbQueue: DatabaseQueue())
    }

    public static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        let migrations: [DatabaseMigration.Type] = [
            V1_InitialSchema.self,
            V2_AddVideoFields.self,
            V3_AddSnippetGUID.self,
            V4_AddIntervalRestThreshold.self,
            V5_FixWorkoutFilePrimaryKey.self,
            V6_ClearDirtyOnInactive.self,
            V7_SnippetIDsAndWorkoutGUIDs.self,
            V8_Rides.self,
            V9_CoachPrompts.self,
            V10_CloudSync.self,
            V11_RideAISummary.self,
        ]
        for m in migrations { migrator.registerMigration(m.identifier, migrate: m.migrate) }
        return migrator
    }
}
