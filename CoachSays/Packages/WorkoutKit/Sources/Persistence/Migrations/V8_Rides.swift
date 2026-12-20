import Foundation
import GRDB

/// Rides and their per-second samples (Phase 3). A ride keeps snapshots of
/// the workout's name and MRC; samples are keyed by (ride, workout second).
public struct V8_Rides: DatabaseMigration {
    public static let identifier = "v8_rides"

    public static func migrate(_ db: Database) throws {
        try db.execute(sql: """
            CREATE TABLE ride (
                id TEXT PRIMARY KEY NOT NULL,
                workoutGUID TEXT,
                name TEXT NOT NULL,
                workoutMRC TEXT,
                ftp INTEGER NOT NULL,
                startedAt DATETIME NOT NULL,
                endedAt DATETIME,
                status TEXT NOT NULL,
                elapsedSeconds INTEGER NOT NULL,
                plannedSeconds INTEGER NOT NULL,
                intensity DOUBLE NOT NULL,
                trainerName TEXT,
                heartRateName TEXT,
                averagePower INTEGER NOT NULL DEFAULT 0,
                normalizedPower INTEGER NOT NULL DEFAULT 0,
                intensityFactor DOUBLE NOT NULL DEFAULT 0,
                tss INTEGER NOT NULL DEFAULT 0,
                kilojoules INTEGER NOT NULL DEFAULT 0,
                averageHeartRate INTEGER,
                maxHeartRate INTEGER,
                averageCadence INTEGER,
                lastSavepointAt DATETIME
            );
            CREATE INDEX ride_startedAt ON ride(startedAt);
            CREATE TABLE rideSample (
                rideId TEXT NOT NULL REFERENCES ride(id) ON DELETE CASCADE,
                t INTEGER NOT NULL,
                target INTEGER NOT NULL,
                power INTEGER NOT NULL,
                cadence INTEGER NOT NULL,
                heartRate INTEGER NOT NULL,
                alpha1 DOUBLE,
                PRIMARY KEY (rideId, t)
            ) WITHOUT ROWID;
            """)
    }
}
