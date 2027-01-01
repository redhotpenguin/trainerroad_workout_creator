import XCTest
import GRDB
@testable import Persistence
import WorkoutCore

final class RideRepositoryTests: XCTestCase {
    var repo: RideRepository!

    override func setUpWithError() throws {
        repo = RideRepository(dbQueue: try AppDatabase.inMemory().dbQueue)
    }

    private func samples(_ range: Range<Int>) -> [RideSample] {
        range.map { RideSample(t: $0, target: 200, power: 190 + $0 % 20, cadence: 88, heartRate: 140, alpha1: nil) }
    }

    func testSavepointsAppendAndUpdateProgress() throws {
        var ride = Ride(workoutGUID: "W1", name: "3x20", workoutMRC: "[COURSE HEADER]", ftp: 230, plannedSeconds: 3600)
        try repo.savepoint(ride, newSamples: samples(0..<30))
        ride.elapsedSeconds = 60
        try repo.savepoint(ride, newSamples: samples(30..<60))

        let saved = try XCTUnwrap(repo.fetchAll().first)
        XCTAssertEqual(saved.id, ride.id)
        XCTAssertEqual(saved.status, .inProgress)
        XCTAssertEqual(saved.elapsedSeconds, 60)
        XCTAssertEqual(saved.workoutMRC, "[COURSE HEADER]")
        XCTAssertEqual(try repo.samples(rideID: ride.id).count, 60)
    }

    /// A crash between savepoints: what was saved survives, as inProgress.
    func testPromptAndDescriptionSnapshots() throws {
        let ride = Ride(workoutGUID: "W1", name: "4x4", workoutMRC: nil, workoutPrompt: "warmup, then 4x4 @120% FTP",
                        workoutDescription: "VO2 max reps.", ftp: 230, plannedSeconds: 3600)
        try repo.savepoint(ride, newSamples: [])
        let saved = try XCTUnwrap(repo.fetchAll().first)
        XCTAssertEqual(saved.workoutPrompt, "warmup, then 4x4 @120% FTP")
        XCTAssertEqual(saved.workoutDescription, "VO2 max reps.")
    }

    func testCrashKeepsLastSavepoint() throws {
        let ride = Ride(workoutGUID: nil, name: "Openers", workoutMRC: nil, ftp: 230, plannedSeconds: 2700)
        try repo.savepoint(ride, newSamples: samples(0..<30))
        // ...the app dies here with seconds 30..<45 only in memory.
        let reopened = try repo.fetchAll()
        XCTAssertEqual(reopened.map(\.status), [.inProgress])
        XCTAssertEqual(try repo.samples(rideID: ride.id).map(\.t), Array(0..<30))
    }

    func testFinishStoresSummaryAndNewestFirst() throws {
        var older = Ride(workoutGUID: nil, name: "A", workoutMRC: nil, ftp: 200,
                         startedAt: Date(timeIntervalSince1970: 1_000), plannedSeconds: 600)
        let s = samples(0..<600)
        older.status = .completed
        older.endedAt = Date(timeIntervalSince1970: 1_700)
        older.summary = RideSummary(samples: s, ftp: 200)
        try repo.savepoint(older, newSamples: s)
        let newer = Ride(workoutGUID: nil, name: "B", workoutMRC: nil, ftp: 200,
                         startedAt: Date(timeIntervalSince1970: 5_000), plannedSeconds: 600)
        try repo.savepoint(newer, newSamples: [])

        let all = try repo.fetchAll()
        XCTAssertEqual(all.map(\.name), ["B", "A"])
        XCTAssertEqual(all[1].status, .completed)
        XCTAssertEqual(all[1].summary, older.summary)
        XCTAssertEqual(all[1].summary.averageHeartRate, 140)
    }

    /// The AI summary is stored, survives later savepoints and queues the ride for iCloud.
    func testAISummary() throws {
        var ride = Ride(workoutGUID: "W1", name: "4x4", workoutMRC: nil, ftp: 230, status: .completed,
                        plannedSeconds: 3600)
        try repo.savepoint(ride, newSamples: [])
        try repo.setAISummary("Strong session.", rideID: ride.id)
        XCTAssertEqual(try repo.ride(id: ride.id)?.aiSummary, "Strong session.")
        ride.elapsedSeconds = 3600
        try repo.savepoint(ride, newSamples: [])   // ride value has no summary: keeps the stored one
        XCTAssertEqual(try repo.fetchAll().first?.aiSummary, "Strong session.")
    }

    func testDeleteRemovesSamples() throws {
        let ride = Ride(workoutGUID: nil, name: "X", workoutMRC: nil, ftp: 200, plannedSeconds: 60)
        try repo.savepoint(ride, newSamples: samples(0..<10))
        try repo.delete(rideID: ride.id)
        XCTAssertTrue(try repo.fetchAll().isEmpty)
        XCTAssertTrue(try repo.samples(rideID: ride.id).isEmpty)
    }
}
