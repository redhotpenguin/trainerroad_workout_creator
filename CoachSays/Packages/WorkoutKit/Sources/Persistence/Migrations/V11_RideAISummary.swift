import Foundation
import GRDB

/// A short write-up of a finished ride by Claude (Settings ▸ Coach AI key).
public struct V11_RideAISummary: DatabaseMigration {
    public static let identifier = "v11_ride_ai_summary"

    public static func migrate(_ db: Database) throws {
        try db.execute(sql: "ALTER TABLE ride ADD COLUMN aiSummary TEXT")
    }
}
