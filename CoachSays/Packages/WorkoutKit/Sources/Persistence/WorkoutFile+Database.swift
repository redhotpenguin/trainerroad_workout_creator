import Foundation
import GRDB
import WorkoutCore

extension WorkoutFile: FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "workoutFile"

    public mutating func willInsert(_ db: Database) throws {
        if workoutGUID == nil { workoutGUID = UUID().uuidString }
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = Int(inserted.rowID)
    }
}
