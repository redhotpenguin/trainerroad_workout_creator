import Foundation
import WorkoutCore
import GRDB

/// - Every row gets a permanent `WorkoutFileGUID` (CloudKit record name).
/// - Snippets used to share id -1, so the V5 primary key let only one exist.
///   Existing snippets keep -1; the seeder now hands out -2, -3, ... for the
///   rest of the bundled defaults.
/// - Snippets become shared by all members (MemberID 0).
public struct V7_SnippetIDsAndWorkoutGUIDs: DatabaseMigration {
    public static let identifier = "v7_snippet_ids_and_workout_guids"

    public static func migrate(_ db: Database) throws {
        let ids = try Int.fetchAll(db, sql: "SELECT WorkoutFileID FROM workoutFile WHERE WorkoutFileGUID IS NULL OR WorkoutFileGUID = ''")
        for id in ids {
            try db.execute(sql: "UPDATE workoutFile SET WorkoutFileGUID = ? WHERE WorkoutFileID = ?",
                           arguments: [UUID().uuidString, id])
        }
        try db.execute(sql: "UPDATE workoutFile SET MemberID = 0 WHERE WorkoutFileID < 0")
        try db.execute(sql: "CREATE UNIQUE INDEX IF NOT EXISTS workoutFile_guid ON workoutFile(WorkoutFileGUID)")
    }
}
