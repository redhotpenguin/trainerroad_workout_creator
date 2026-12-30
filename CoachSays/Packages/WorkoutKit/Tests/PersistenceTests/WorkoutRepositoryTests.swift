import XCTest
import GRDB
@testable import Persistence
import WorkoutCore

final class WorkoutRepositoryTests: XCTestCase {
    var dbQueue: DatabaseQueue!
    var repo: WorkoutRepository!

    override func setUpWithError() throws {
        dbQueue = try AppDatabase.inMemory().dbQueue
        repo = WorkoutRepository(dbQueue: dbQueue)
    }

    func testReassignWorkoutsMovesOwnerAndMarksDirtyButSkipsSnippets() throws {
        try dbQueue.write { db in
            for (id, member) in [(10, 0), (11, 0), (12, 7), (-1, 0)] {
                try db.execute(sql: """
                    INSERT INTO workoutFile
                    (WorkoutFileID, Name, Duration, TSS, IntensityFactor, LastUpdateTicks,
                     FTPMultiplier, FTPHighThreshold, FTPLowThreshold,
                     LTHRMultiplier, LTHRHighThreshold, LTHRLowThreshold,
                     IsFavorite, SortOrder, MemberID, IsActive, HasText, HasVideo, IsDirty)
                    VALUES (?, 'W', 60, 1, 0.5, 0, 0, 0, 0, 0, 0, 0, 0, 0, ?, 1, 0, 0, 0)
                    """, arguments: [id, member])
            }
        }
        try repo.reassignWorkouts(fromMemberID: 0, to: 99)
        let rows = try dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT WorkoutFileID, MemberID, IsDirty FROM workoutFile ORDER BY WorkoutFileID")
        }
        let byID = Dictionary(uniqueKeysWithValues: rows.map { (($0[0] as Int), (member: $0[1] as Int, dirty: $0[2] as Bool)) })
        XCTAssertEqual(byID[10]?.member, 99); XCTAssertEqual(byID[10]?.dirty, true)
        XCTAssertEqual(byID[11]?.member, 99)
        XCTAssertEqual(byID[12]?.member, 7);  XCTAssertEqual(byID[12]?.dirty, false)
        XCTAssertEqual(byID[-1]?.member, 0)   // snippet untouched
    }

    func testInsertAndFetchByID() throws {
        try dbQueue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO workoutFile
                    (WorkoutFileID, Name, Duration, TSS, IntensityFactor, LastUpdateTicks,
                     FTPMultiplier, FTPHighThreshold, FTPLowThreshold,
                     LTHRMultiplier, LTHRHighThreshold, LTHRLowThreshold,
                     IsFavorite, SortOrder, MemberID, IsActive, HasText, HasVideo, IsDirty)
                    VALUES (42, 'Test Workout', 3600, 50, 0.7, 0, 0.7, 1.05, 0.56,
                            0.7, 1.05, 0.56, 0, 0, 1, 1, 0, 0, 0)
                    """
            )
        }
        let fetched = try repo.fetch(id: 42)
        XCTAssertNotNil(fetched)
        XCTAssertEqual(fetched?.name, "Test Workout")
        XCTAssertEqual(fetched?.duration, 3600)
    }

    func testCoachPromptSurvivesASyncedCopy() throws {
        var w = WorkoutFile.blank(memberID: 1)
        w.coachPrompt = "warmup, then 4x4 @120% FTP"
        try repo.save(&w)
        // A copy decoded from TrainerRoad has no prompt; the stored one stays.
        var fromServer = w
        fromServer.coachPrompt = nil
        try repo.save(&fromServer)
        XCTAssertEqual(try repo.fetch(id: w.id!)?.coachPrompt, "warmup, then 4x4 @120% FTP")
        // "" clears it.
        fromServer.coachPrompt = ""
        try repo.save(&fromServer)
        XCTAssertEqual(try repo.fetch(id: w.id!)?.coachPrompt, "")
    }

    func testSnippetFetch() throws {
        try dbQueue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO workoutFile
                    (WorkoutFileID, Name, Duration, TSS, IntensityFactor, LastUpdateTicks,
                     FTPMultiplier, FTPHighThreshold, FTPLowThreshold,
                     LTHRMultiplier, LTHRHighThreshold, LTHRLowThreshold,
                     IsFavorite, SortOrder, MemberID, IsActive, HasText, HasVideo, IsDirty)
                    VALUES (-1, 'Snippet', 300, 5, 0.5, 0, 0.5, 1.0, 0.5,
                            0.5, 1.0, 0.5, 0, 0, 1, 1, 0, 0, 0)
                    """
            )
        }
        let snippets = try repo.fetchSnippets()
        XCTAssertEqual(snippets.count, 1)
        XCTAssertEqual(snippets[0].name, "Snippet")
        XCTAssertTrue(snippets[0].isSnippet)
    }
}

final class StockAndOutboxTests: XCTestCase {
    var dbQueue: DatabaseQueue!
    var repo: WorkoutRepository!

    override func setUpWithError() throws {
        dbQueue = try AppDatabase.inMemory().dbQueue
        repo = WorkoutRepository(dbQueue: dbQueue)
    }

    private func outbox() throws -> [String] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT recordName, kind, operation FROM syncOutbox ORDER BY recordName")
                .map { "\($0["kind"] as String):\($0["operation"] as String):\($0["recordName"] as String)" }
        }
    }

    func testStockRidesAreAddedOnceWithFixedGUIDs() throws {
        let stock = StockWorkouts.all.map { StockWorkouts.workout($0, memberID: 7) }
        XCTAssertEqual(try repo.addMissingStock(stock), 3)
        XCTAssertEqual(try repo.addMissingStock(stock), 0)
        let easy30 = try XCTUnwrap(repo.fetchAll(memberID: 7).first { $0.name == "Easy 30" })
        XCTAssertEqual(easy30.duration, 1800)
        XCTAssertEqual(easy30.workoutGUID, "C0AC4545-0000-4000-8000-000000000030")
        XCTAssertTrue(easy30.isDirty)   // so TrainerRoad sync publishes rather than removes it
        XCTAssertEqual(try outbox().count, 3)
        let modified = try dbQueue.read { db in
            try Double.fetchOne(db, sql: "SELECT CKModifiedAt FROM workoutFile WHERE WorkoutFileGUID = ?",
                                arguments: [easy30.workoutGUID])
        }
        XCTAssertEqual(modified, 0)
    }

    func testSavesAndDeletesQueueForICloudButSnippetsDont() throws {
        var w = WorkoutFile.blank(memberID: 1)
        try repo.save(&w)
        let guid = try XCTUnwrap(w.workoutGUID)
        XCTAssertEqual(try outbox(), ["workout:save:\(guid)"])
        try repo.hardDelete(id: w.id!)
        XCTAssertEqual(try outbox(), ["workout:delete:\(guid)"])   // latest operation wins

        var snippet = WorkoutFile.blank(memberID: 0)
        snippet.id = -9
        try repo.save(&snippet)
        XCTAssertEqual(try outbox().count, 1)
    }

    func testOnlyFinishedRidesQueue() throws {
        let rides = RideRepository(dbQueue: dbQueue)
        var ride = Ride(workoutGUID: nil, name: "R", workoutMRC: nil, ftp: 200, plannedSeconds: 600)
        try rides.savepoint(ride, newSamples: [])
        XCTAssertTrue(try outbox().isEmpty)
        ride.status = .completed
        try rides.savepoint(ride, newSamples: [])
        XCTAssertEqual(try outbox(), ["ride:save:\(ride.id.uuidString)"])
        try rides.delete(rideID: ride.id)
        XCTAssertEqual(try outbox(), ["ride:delete:\(ride.id.uuidString)"])
    }
}

final class SyncRepositoryTests: XCTestCase {
    var dbQueue: DatabaseQueue!
    var repo: WorkoutRepository!
    var sync: SyncRepository!

    override func setUpWithError() throws {
        dbQueue = try AppDatabase.inMemory().dbQueue
        repo = WorkoutRepository(dbQueue: dbQueue)
        sync = SyncRepository(dbQueue: dbQueue)
    }

    private func remote(_ guid: String, name: String, at seconds: Double, deleted: Bool = false) -> SyncedWorkout {
        SyncedWorkout(guid: guid, name: name, description: nil, mrc: nil, coachPrompt: "4x4", isFavorite: true,
                      isDeleted: deleted, duration: 1800, tss: 40, intensityFactor: 70, createdDate: nil,
                      modifiedAt: Date(timeIntervalSince1970: seconds))
    }

    func testNewRemoteWorkoutIsInsertedForThisDevicesMember() throws {
        XCTAssertEqual(try sync.applyRemote(remote("G1", name: "From iPad", at: 100), systemFields: Data([1]), memberID: 42), .applied)
        let w = try XCTUnwrap(repo.fetchAll(memberID: 42).first)
        XCTAssertEqual(w.name, "From iPad")
        XCTAssertEqual(w.coachPrompt, "4x4")
        XCTAssertTrue(w.isDirty)
        XCTAssertTrue(try sync.outbox().isEmpty)   // received changes don't echo back
        XCTAssertEqual(try sync.workout(guid: "G1")?.systemFields, Data([1]))
    }

    func testLastWriterWins() throws {
        var w = WorkoutFile.blank(memberID: 1)
        w.name = "Local"
        try repo.save(&w)                        // modified now
        let guid = try XCTUnwrap(w.workoutGUID)
        // Older iCloud copy: local stays and is (still) queued to send.
        XCTAssertEqual(try sync.applyRemote(remote(guid, name: "Old", at: 100), systemFields: Data([2]), memberID: 1), .keptLocal)
        XCTAssertEqual(try repo.fetch(id: w.id!)?.name, "Local")
        XCTAssertEqual(try sync.outbox().map(\.recordName), [guid])
        XCTAssertEqual(try sync.workout(guid: guid)?.systemFields, Data([2]))
        // Newer iCloud copy wins, including a deletion.
        let later = Date.now.timeIntervalSince1970 + 60
        XCTAssertEqual(try sync.applyRemote(remote(guid, name: "New", at: later, deleted: true), systemFields: nil, memberID: 1), .applied)
        XCTAssertNil(try repo.fetch(id: w.id!))   // inactive
        XCTAssertEqual(try sync.workout(guid: guid)?.workout.isDeleted, true)
        XCTAssertTrue(try sync.outbox().isEmpty)
    }

    func testRemoteRideIsInsertedOnce() throws {
        var ride = Ride(workoutGUID: nil, name: "R", workoutMRC: nil, ftp: 200, plannedSeconds: 600)
        ride.status = .completed
        let samples = (0..<3).map { RideSample(t: $0, target: 100, power: 100, cadence: 90, heartRate: 120) }
        try sync.applyRemote(ride, samples: samples, systemFields: Data([3]))
        try sync.applyRemote(ride, samples: samples, systemFields: Data([4]))
        let saved = try XCTUnwrap(sync.ride(id: ride.id.uuidString))
        XCTAssertEqual(saved.samples.count, 3)
        XCTAssertEqual(saved.systemFields, Data([4]))
        XCTAssertTrue(try sync.outbox().isEmpty)
        try sync.applyRemoteRideDeletion(id: ride.id.uuidString)
        XCTAssertNil(try sync.ride(id: ride.id.uuidString))
    }

    func testEnqueueEverythingAndForget() throws {
        var w = WorkoutFile.blank(memberID: 1)
        try repo.save(&w)
        try sync.removeFromOutbox(try sync.outbox())
        try sync.setEngineState(Data([9]))
        try sync.enqueueEverything()
        XCTAssertEqual(Set(try sync.outbox().map(\.kind)), [.workout, .settings])
        try sync.forgetCloudState()
        XCTAssertNil(try sync.engineState())
    }
}
