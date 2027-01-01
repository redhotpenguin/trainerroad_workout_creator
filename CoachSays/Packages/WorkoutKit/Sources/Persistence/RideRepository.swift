import Foundation
import WorkoutCore
import GRDB

/// Rides and their samples. `savepoint` is one transaction (new samples plus
/// the ride's progress row), so a crash loses at most the unsaved seconds.
public final class RideRepository: @unchecked Sendable {
    private let dbQueue: DatabaseQueue

    public init(dbQueue: DatabaseQueue) {
        self.dbQueue = dbQueue
    }

    /// Writes the ride row and appends `newSamples` (samples already saved
    /// for the same second are replaced).
    public func savepoint(_ ride: Ride, newSamples: [RideSample]) throws {
        try dbQueue.write { db in
            try Self.upsert(ride, db)
            // Only finished rides go to iCloud; savepoints stay on this device.
            if ride.status == .completed {
                try SyncOutboxItem.enqueue(SyncOutboxItem(recordName: ride.id.uuidString, kind: .ride, operation: .save), db)
            }
            for s in newSamples {
                try db.execute(sql: """
                    INSERT OR REPLACE INTO rideSample (rideId, t, target, power, cadence, heartRate, alpha1)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [ride.id.uuidString, s.t, s.target, s.power, s.cadence, s.heartRate, s.alpha1])
            }
        }
    }

    /// Newest first.
    public func fetchAll() throws -> [Ride] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM ride ORDER BY startedAt DESC").compactMap(Self.ride)
        }
    }

    public func samples(rideID: UUID) throws -> [RideSample] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM rideSample WHERE rideId = ? ORDER BY t",
                             arguments: [rideID.uuidString]).map { r in
                RideSample(t: r["t"], target: r["target"], power: r["power"], cadence: r["cadence"],
                           heartRate: r["heartRate"], alpha1: r["alpha1"])
            }
        }
    }

    /// Stores the AI write-up of a ride and queues the ride for iCloud.
    public func setAISummary(_ text: String, rideID: UUID) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE ride SET aiSummary = ? WHERE id = ?", arguments: [text, rideID.uuidString])
            let status = try String.fetchOne(db, sql: "SELECT status FROM ride WHERE id = ?", arguments: [rideID.uuidString])
            if status == Ride.Status.completed.rawValue {
                try SyncOutboxItem.enqueue(SyncOutboxItem(recordName: rideID.uuidString, kind: .ride, operation: .save), db)
            }
        }
    }

    public func ride(id: UUID) throws -> Ride? {
        try dbQueue.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM ride WHERE id = ?", arguments: [id.uuidString]).flatMap(Self.ride)
        }
    }

    public func delete(rideID: UUID) throws {
        try dbQueue.write { db in
            let status = try String.fetchOne(db, sql: "SELECT status FROM ride WHERE id = ?", arguments: [rideID.uuidString])
            if status == Ride.Status.completed.rawValue {
                try SyncOutboxItem.enqueue(SyncOutboxItem(recordName: rideID.uuidString, kind: .ride, operation: .delete), db)
            }
            try db.execute(sql: "DELETE FROM rideSample WHERE rideId = ?", arguments: [rideID.uuidString])
            try db.execute(sql: "DELETE FROM ride WHERE id = ?", arguments: [rideID.uuidString])
        }
    }

    // MARK: Rows

    static func upsert(_ r: Ride, _ db: Database) throws {
        let s = r.summary
        try db.execute(sql: """
            INSERT INTO ride (id, workoutGUID, name, workoutMRC, ftp, startedAt, endedAt, status,
                elapsedSeconds, plannedSeconds, intensity, trainerName, heartRateName,
                averagePower, normalizedPower, intensityFactor, tss, kilojoules,
                averageHeartRate, maxHeartRate, averageCadence, lastSavepointAt,
                workoutPrompt, workoutDescription, aiSummary)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                endedAt = excluded.endedAt, status = excluded.status,
                elapsedSeconds = excluded.elapsedSeconds, intensity = excluded.intensity,
                trainerName = excluded.trainerName, heartRateName = excluded.heartRateName,
                averagePower = excluded.averagePower, normalizedPower = excluded.normalizedPower,
                intensityFactor = excluded.intensityFactor, tss = excluded.tss,
                kilojoules = excluded.kilojoules, averageHeartRate = excluded.averageHeartRate,
                maxHeartRate = excluded.maxHeartRate, averageCadence = excluded.averageCadence,
                lastSavepointAt = excluded.lastSavepointAt,
                aiSummary = COALESCE(excluded.aiSummary, ride.aiSummary)
            """, arguments: [
                r.id.uuidString, r.workoutGUID, r.name, r.workoutMRC, r.ftp, r.startedAt, r.endedAt,
                r.status.rawValue, r.elapsedSeconds, r.plannedSeconds, r.intensity, r.trainerName,
                r.heartRateName, s.averagePower, s.normalizedPower, s.intensityFactor, s.tss,
                s.kilojoules, s.averageHeartRate, s.maxHeartRate, s.averageCadence, Date.now,
                r.workoutPrompt, r.workoutDescription, r.aiSummary,
            ])
    }

    static func ride(_ row: Row) -> Ride? {
        guard let id = UUID(uuidString: row["id"]),
              let status = Ride.Status(rawValue: row["status"]) else { return nil }
        let summary = RideSummary(
            averagePower: row["averagePower"], normalizedPower: row["normalizedPower"],
            intensityFactor: row["intensityFactor"], tss: row["tss"], kilojoules: row["kilojoules"],
            averageHeartRate: row["averageHeartRate"], maxHeartRate: row["maxHeartRate"],
            averageCadence: row["averageCadence"])
        var ride = Ride(id: id, workoutGUID: row["workoutGUID"], name: row["name"], workoutMRC: row["workoutMRC"],
                    workoutPrompt: row["workoutPrompt"], workoutDescription: row["workoutDescription"],
                    ftp: row["ftp"], startedAt: row["startedAt"], endedAt: row["endedAt"], status: status,
                    elapsedSeconds: row["elapsedSeconds"], plannedSeconds: row["plannedSeconds"],
                    intensity: row["intensity"], trainerName: row["trainerName"],
                    heartRateName: row["heartRateName"], summary: summary)
        ride.aiSummary = row["aiSummary"]
        return ride
    }
}
