import XCTest
import CloudKit
import WorkoutCore
import Persistence
@testable import CloudSync

final class CloudRecordsTests: XCTestCase {
    func testRecordNamesCarryTheKind() {
        let id = CloudRecords.recordID(SyncOutboxItem(recordName: "ABC", kind: .workout, operation: .save))
        XCTAssertEqual(id.recordName, "workout-ABC")
        XCTAssertEqual(id.zoneID.zoneName, "CoachSays")
        XCTAssertEqual(CloudRecords.parse(id)?.kind, .workout)
        XCTAssertEqual(CloudRecords.parse(id)?.name, "ABC")
        let settings = CloudRecords.recordID(SyncOutboxItem(recordName: "settings", kind: .settings, operation: .save))
        XCTAssertEqual(settings.recordName, "settings")
        XCTAssertEqual(CloudRecords.parse(settings)?.kind, .settings)
        XCTAssertNil(CloudRecords.parse(CKRecord.ID(recordName: "other", zoneID: CloudRecords.zoneID)))
    }

    func testWorkoutRoundTrip() {
        let w = SyncedWorkout(guid: "G1", name: "4x4", description: "VO2", mrc: "[COURSE HEADER]", coachPrompt: "4x4 @120%",
                              isFavorite: true, isDeleted: false, duration: 3600, tss: 80, intensityFactor: 85,
                              createdDate: "2026-12-29", modifiedAt: Date(timeIntervalSince1970: 1000))
        let id = CloudRecords.recordID(SyncOutboxItem(recordName: "G1", kind: .workout, operation: .save))
        let r = CloudRecords.record(type: CloudRecords.RecordType.workout, id: id, systemFields: nil)
        CloudRecords.fill(r, with: w)
        XCTAssertEqual(CloudRecords.workout(from: r), w)
    }

    func testSystemFieldsKeepTheRecordID() {
        let id = CKRecord.ID(recordName: "workout-G2", zoneID: CloudRecords.zoneID)
        let fields = CloudRecords.systemFields(CKRecord(recordType: CloudRecords.RecordType.workout, recordID: id))
        let restored = CloudRecords.record(type: CloudRecords.RecordType.workout, id: id, systemFields: fields)
        XCTAssertEqual(restored.recordID, id)
        // Fields for another record are ignored.
        let other = CKRecord.ID(recordName: "workout-G3", zoneID: CloudRecords.zoneID)
        XCTAssertEqual(CloudRecords.record(type: CloudRecords.RecordType.workout, id: other, systemFields: fields).recordID, other)
    }

    func testRideRoundTripWithCompressedSamples() throws {
        var ride = Ride(workoutGUID: "G1", name: "4x4", workoutMRC: nil, workoutPrompt: "4x4", ftp: 250,
                        startedAt: Date(timeIntervalSince1970: 5000), status: .completed, elapsedSeconds: 3600,
                        plannedSeconds: 3600)
        let samples = (0..<3600).map { RideSample(t: $0, target: 250, power: 240 + $0 % 20, cadence: 90,
                                                   heartRate: 150, alpha1: $0 % 2 == 0 ? 0.75 : nil) }
        ride.summary = RideSummary(samples: samples, ftp: 250)
        let id = CloudRecords.recordID(SyncOutboxItem(recordName: ride.id.uuidString, kind: .ride, operation: .save))
        let r = CloudRecords.record(type: CloudRecords.RecordType.ride, id: id, systemFields: nil)
        try CloudRecords.fill(r, ride: ride, samples: samples)
        let asset = try XCTUnwrap((r["samples"] as? CKAsset)?.fileURL)
        XCTAssertLessThan(try Data(contentsOf: asset).count, 60_000)
        let back = try XCTUnwrap(CloudRecords.ride(from: r))
        XCTAssertEqual(back.ride, ride)
        XCTAssertEqual(back.samples, samples)
    }
}
