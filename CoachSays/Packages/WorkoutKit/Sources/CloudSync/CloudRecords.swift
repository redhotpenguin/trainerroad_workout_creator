import Foundation
import CloudKit
import WorkoutCore
import Persistence

/// The app's settings as one iCloud record: a JSON object of UserDefaults
/// values and when they last changed (last writer wins).
public struct SyncedSettings: Equatable, Sendable {
    public var values: Data
    public var modifiedAt: Date

    public init(values: Data, modifiedAt: Date) {
        self.values = values
        self.modifiedAt = modifiedAt
    }
}

/// Reads and applies the synced settings (the app's UserDefaults keys).
public protocol SettingsSyncSource: Sendable {
    func currentSettings() -> SyncedSettings
    /// Called with a newer copy from another device.
    func apply(_ settings: SyncedSettings)
}

/// Rows ↔ CloudKit records, in one custom zone of the private database.
/// Record names carry the kind: "workout-<GUID>", "ride-<UUID>", "settings".
enum CloudRecords {
    static let zoneName = "CoachSays"
    static let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
    static let zone = CKRecordZone(zoneID: zoneID)

    enum RecordType {
        static let workout = "Workout"
        static let ride = "Ride"
        static let settings = "Settings"
    }

    // MARK: Names

    static func recordID(_ item: SyncOutboxItem) -> CKRecord.ID {
        CKRecord.ID(recordName: recordName(item.kind, item.recordName), zoneID: zoneID)
    }

    static func recordName(_ kind: SyncOutboxItem.Kind, _ name: String) -> String {
        kind == .settings ? SyncOutboxItem.settingsRecordName : "\(kind.rawValue)-\(name)"
    }

    /// The outbox kind and local name for a record ID.
    static func parse(_ id: CKRecord.ID) -> (kind: SyncOutboxItem.Kind, name: String)? {
        let n = id.recordName
        if n == SyncOutboxItem.settingsRecordName { return (.settings, n) }
        for kind in [SyncOutboxItem.Kind.workout, .ride] where n.hasPrefix(kind.rawValue + "-") {
            return (kind, String(n.dropFirst(kind.rawValue.count + 1)))
        }
        return nil
    }

    // MARK: System fields

    /// A record to save: from its stored system fields (keeps the change tag)
    /// or new.
    static func record(type: String, id: CKRecord.ID, systemFields: Data?) -> CKRecord {
        if let systemFields, let coder = try? NSKeyedUnarchiver(forReadingFrom: systemFields) {
            coder.requiresSecureCoding = true
            defer { coder.finishDecoding() }
            if let r = CKRecord(coder: coder), r.recordID == id { return r }
        }
        return CKRecord(recordType: type, recordID: id)
    }

    static func systemFields(_ record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    // MARK: Workout

    static func fill(_ r: CKRecord, with w: SyncedWorkout) {
        r["name"] = w.name
        r["details"] = w.description
        r["mrc"] = w.mrc
        r["coachPrompt"] = w.coachPrompt
        r["favorite"] = w.isFavorite ? 1 : 0
        r["deleted"] = w.isDeleted ? 1 : 0
        r["duration"] = w.duration
        r["tss"] = w.tss
        r["intensityFactor"] = w.intensityFactor
        r["createdDate"] = w.createdDate
        r["modifiedAt"] = w.modifiedAt
    }

    static func workout(from r: CKRecord) -> SyncedWorkout? {
        guard r.recordType == RecordType.workout, let (kind, guid) = parse(r.recordID), kind == .workout,
              let name = r["name"] as? String else { return nil }
        return SyncedWorkout(
            guid: guid, name: name, description: r["details"] as? String, mrc: r["mrc"] as? String,
            coachPrompt: r["coachPrompt"] as? String, isFavorite: (r["favorite"] as? Int ?? 0) != 0,
            isDeleted: (r["deleted"] as? Int ?? 0) != 0, duration: r["duration"] as? Double ?? 0,
            tss: r["tss"] as? Double ?? 0, intensityFactor: r["intensityFactor"] as? Double ?? 0,
            createdDate: r["createdDate"] as? String,
            modifiedAt: r["modifiedAt"] as? Date ?? .distantPast)
    }

    // MARK: Ride

    static func fill(_ r: CKRecord, ride: Ride, samples: [RideSample]) throws {
        r["workoutGUID"] = ride.workoutGUID
        r["name"] = ride.name
        r["workoutMRC"] = ride.workoutMRC
        r["workoutPrompt"] = ride.workoutPrompt
        r["workoutDescription"] = ride.workoutDescription
        r["ftp"] = ride.ftp
        r["startedAt"] = ride.startedAt
        r["endedAt"] = ride.endedAt
        r["elapsedSeconds"] = ride.elapsedSeconds
        r["plannedSeconds"] = ride.plannedSeconds
        r["intensity"] = ride.intensity
        r["trainerName"] = ride.trainerName
        r["heartRateName"] = ride.heartRateName
        r["aiSummary"] = ride.aiSummary
        let s = ride.summary
        r["averagePower"] = s.averagePower
        r["normalizedPower"] = s.normalizedPower
        r["intensityFactor"] = s.intensityFactor
        r["tss"] = s.tss
        r["kilojoules"] = s.kilojoules
        r["averageHeartRate"] = s.averageHeartRate
        r["maxHeartRate"] = s.maxHeartRate
        r["averageCadence"] = s.averageCadence
        // Samples as a compressed asset keep the record far under 1 MB.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ride-\(ride.id.uuidString).samples")
        try SampleCodec.encode(samples).write(to: url, options: .atomic)
        r["samples"] = CKAsset(fileURL: url)
    }

    static func ride(from r: CKRecord) -> (ride: Ride, samples: [RideSample])? {
        guard r.recordType == RecordType.ride, let (kind, name) = parse(r.recordID), kind == .ride,
              let id = UUID(uuidString: name), let rideName = r["name"] as? String,
              let ftp = r["ftp"] as? Int, let startedAt = r["startedAt"] as? Date else { return nil }
        let summary = RideSummary(
            averagePower: r["averagePower"] as? Int ?? 0, normalizedPower: r["normalizedPower"] as? Int ?? 0,
            intensityFactor: r["intensityFactor"] as? Double ?? 0, tss: r["tss"] as? Int ?? 0,
            kilojoules: r["kilojoules"] as? Int ?? 0, averageHeartRate: r["averageHeartRate"] as? Int,
            maxHeartRate: r["maxHeartRate"] as? Int, averageCadence: r["averageCadence"] as? Int)
        var ride = Ride(id: id, workoutGUID: r["workoutGUID"] as? String, name: rideName,
                        workoutMRC: r["workoutMRC"] as? String, workoutPrompt: r["workoutPrompt"] as? String,
                        workoutDescription: r["workoutDescription"] as? String, ftp: ftp, startedAt: startedAt,
                        endedAt: r["endedAt"] as? Date, status: .completed,
                        elapsedSeconds: r["elapsedSeconds"] as? Int ?? 0, plannedSeconds: r["plannedSeconds"] as? Int ?? 0,
                        intensity: r["intensity"] as? Double ?? 1, trainerName: r["trainerName"] as? String,
                        heartRateName: r["heartRateName"] as? String, summary: summary)
        ride.aiSummary = r["aiSummary"] as? String
        let samples = (r["samples"] as? CKAsset)?.fileURL
            .flatMap { try? Data(contentsOf: $0) }.flatMap(SampleCodec.decode) ?? []
        return (ride, samples)
    }

    // MARK: Settings

    static func fill(_ r: CKRecord, settings: SyncedSettings) {
        r["values"] = settings.values
        r["modifiedAt"] = settings.modifiedAt
    }

    static func settings(from r: CKRecord) -> SyncedSettings? {
        guard r.recordType == RecordType.settings, let values = r["values"] as? Data else { return nil }
        return SyncedSettings(values: values, modifiedAt: r["modifiedAt"] as? Date ?? .distantPast)
    }
}

/// Ride samples as zlib-compressed rows of whole numbers:
/// [t, target, power, cadence, heartRate, alpha1 × 1000 or -1].
enum SampleCodec {
    static func encode(_ samples: [RideSample]) throws -> Data {
        let rows = samples.map { s in
            [s.t, s.target, s.power, s.cadence, s.heartRate, s.alpha1.map { Int(($0 * 1000).rounded()) } ?? -1]
        }
        let json = try JSONSerialization.data(withJSONObject: rows)
        return try (json as NSData).compressed(using: .zlib) as Data
    }

    static func decode(_ data: Data) -> [RideSample]? {
        guard let json = try? (data as NSData).decompressed(using: .zlib) as Data,
              let rows = try? JSONSerialization.jsonObject(with: json) as? [[Int]] else { return nil }
        return rows.compactMap { r in
            guard r.count >= 6 else { return nil }
            return RideSample(t: r[0], target: r[1], power: r[2], cadence: r[3], heartRate: r[4],
                              alpha1: r[5] < 0 ? nil : Double(r[5]) / 1000)
        }
    }
}
