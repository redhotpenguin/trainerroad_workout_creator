import Foundation
import GRDB

/// "Coach says …": the prompt a workout was built from (or the rider's own
/// words for it), and on rides a snapshot of it and of the workout's
/// description for the ride summary card.
public struct V9_CoachPrompts: DatabaseMigration {
    public static let identifier = "v9_coach_prompts"

    public static func migrate(_ db: Database) throws {
        let wf = try db.columns(in: "workoutFile").map { $0.name.lowercased() }
        if !wf.contains("coachprompt") {
            try db.execute(sql: "ALTER TABLE workoutFile ADD COLUMN CoachPrompt TEXT")
        }
        try db.execute(sql: """
            ALTER TABLE ride ADD COLUMN workoutPrompt TEXT;
            ALTER TABLE ride ADD COLUMN workoutDescription TEXT;
            """)
    }
}
