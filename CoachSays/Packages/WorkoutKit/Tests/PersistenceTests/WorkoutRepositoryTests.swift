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
