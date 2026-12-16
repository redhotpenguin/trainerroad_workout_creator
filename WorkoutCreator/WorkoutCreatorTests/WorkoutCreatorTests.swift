import XCTest
import GRDB
@testable import WorkoutCreator

// MARK: - Database Tests

final class WorkoutRepositoryTests: XCTestCase {
    var dbQueue: DatabaseQueue!
    var repo: WorkoutRepository!

    override func setUpWithError() throws {
        dbQueue = try DatabaseQueue()
        var migrator = DatabaseMigrator()
        migrator.registerMigration(V1_InitialSchema.identifier, migrate: V1_InitialSchema.migrate)
        migrator.registerMigration(V2_AddVideoFields.identifier, migrate: V2_AddVideoFields.migrate)
        migrator.registerMigration(V3_AddSnippetGUID.identifier, migrate: V3_AddSnippetGUID.migrate)
        migrator.registerMigration(V4_AddIntervalRestThreshold.identifier, migrate: V4_AddIntervalRestThreshold.migrate)
        try migrator.migrate(dbQueue)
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
        let snippets = try repo.fetchSnippets(memberID: 1)
        XCTAssertEqual(snippets.count, 1)
        XCTAssertEqual(snippets[0].name, "Snippet")
        XCTAssertTrue(snippets[0].isSnippet)
    }
}

// MARK: - MRC Parser Tests

final class MRCParserTests: XCTestCase {
    private func snippetURL(_ name: String) -> URL {
        // In test bundle, snippets are in the main bundle's DefaultSnippets folder
        let bundle = Bundle(for: type(of: self))
        // Fall back to sibling path relative to source
        if let url = bundle.url(forResource: name, withExtension: "mrc") {
            return url
        }
        let sourceURL = URL(fileURLWithPath: #file)
        return sourceURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("workouts/snippets/\(name).mrc")
    }

    func testParseOverUnders() throws {
        let text = try String(contentsOf: snippetURL("over-unders"), encoding: .utf8)
        let result = try MRCParser.parse(text)
        XCTAssertEqual(result.name, "Over Unders")
        XCTAssertEqual(result.intensityFactor, 0.85, accuracy: 0.001)
        XCTAssertEqual(result.tss, 23, accuracy: 0.5)
        XCTAssertFalse(result.details.workoutPoints.isEmpty)
        XCTAssertFalse(result.details.intervals.isEmpty)
    }

    func testParseAllSevenSnippets() throws {
        let names = [
            "1-minute-interval",
            "10-minute-interval",
            "20-minute-interval",
            "5-minute-interval",
            "over-unders",
            "stepped-warm-up",
            "sweet-spot-warm-up"
        ]
        for name in names {
            let text = try String(contentsOf: snippetURL(name), encoding: .utf8)
            XCTAssertNoThrow(try MRCParser.parse(text), "Failed to parse \(name)")
        }
    }

    func testParse1MinuteInterval() throws {
        let text = try String(contentsOf: snippetURL("1-minute-interval"), encoding: .utf8)
        let result = try MRCParser.parse(text)
        XCTAssertEqual(result.name, "1 Minute Interval")
        XCTAssertEqual(result.intensityFactor, 1.0, accuracy: 0.001)
        XCTAssertEqual(result.tss, 2, accuracy: 0.5)
        XCTAssertEqual(result.details.workoutPoints.count, 2)
        // The meta `0\t60\tWorkout` row is stripped; the remaining `Threshold 1`
        // fully tiles 0–60s so no synthetic recovery intervals are added.
        XCTAssertEqual(result.details.intervals.count, 1)
    }

    func testRoundTrip() throws {
        let text = try String(contentsOf: snippetURL("over-unders"), encoding: .utf8)
        let first = try MRCParser.parse(text)
        let written = MRCWriter.write(
            name: first.name,
            intensityFactor: first.intensityFactor,
            tss: first.tss,
            memberID: first.memberID,
            details: first.details
        )
        let second = try MRCParser.parse(written)
        XCTAssertEqual(first.name, second.name)
        // Writer appends a +1s COURSE DATA pad past the last interval to
        // satisfy TR's read-ahead at the finish line.
        XCTAssertEqual(second.details.workoutPoints.count, first.details.workoutPoints.count + 1)
        // Rest intervals are filtered on write (only work intervals + meta row
        // are emitted) and synthesized back from COURSE DATA gaps on parse, so
        // the interval count round-trips.
        XCTAssertEqual(first.details.intervals.count, second.details.intervals.count)
    }
}

// MARK: - Power Metrics Tests

final class PowerMetricsTests: XCTestCase {
    private func snippetURL(_ name: String) -> URL {
        let sourceURL = URL(fileURLWithPath: #file)
        return sourceURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("workouts/snippets/\(name).mrc")
    }

    func testOverUndersMetrics() throws {
        let text = try String(contentsOf: snippetURL("over-unders"), encoding: .utf8)
        let result = try MRCParser.parse(text)
        let metrics = PowerMetrics.calculate(result.details.workoutPoints)
        XCTAssertEqual(metrics.tss, 23, accuracy: 2.0)
        XCTAssertEqual(metrics.intensityFactor, 0.85, accuracy: 0.05)
    }

    func testExpandToSeconds() {
        let points = [
            WorkoutPoint(minutes: 0, ftpPercent: 50),
            WorkoutPoint(minutes: 1, ftpPercent: 100),
        ]
        let seconds = PowerMetrics.expandToSeconds(points)
        XCTAssertEqual(seconds.count, 60)
        XCTAssertEqual(seconds.first ?? 0, 50, accuracy: 1)
    }

    func testNormalizedPower() {
        // Constant 100% FTP → NP should equal 100
        let rolling = [Double](repeating: 100, count: 60)
        let np = PowerMetrics.normalizedPower(rolling)
        XCTAssertEqual(np, 100, accuracy: 0.01)
    }
}

// MARK: - Exporter Tests

final class WorkoutExporterTests: XCTestCase {
    private func pts(_ p: [(Double, Double)]) -> [WorkoutPoint] {
        p.map { WorkoutPoint(minutes: $0.0, ftpPercent: $0.1) }
    }

    func testStepsBecomeSteadyStatesAndRampsStayRamps() {
        // 0-3 @50, step to 100 for 2 min, then ramp 100→40 over 5 min
        let segs = WorkoutExporter.segments(from: pts([(0, 50), (3, 50), (3, 100), (5, 100), (10, 40)]))
        XCTAssertEqual(segs, [
            .init(startSeconds: 0, durationSeconds: 180, pctFrom: 50, pctTo: 50),
            .init(startSeconds: 180, durationSeconds: 120, pctFrom: 100, pctTo: 100),
            .init(startSeconds: 300, durationSeconds: 300, pctFrom: 100, pctTo: 40),
        ])
    }

    func testAdjacentEqualSteadiesMergeAndFractionalMinutesRound() {
        // 13.75 → 13.76 at 300 is a redundant point; 0.0833 min ≈ 5 s
        let segs = WorkoutExporter.segments(from: pts([(0, 300), (0.0833, 300), (0.0833, 300), (0.1, 300), (0.1, 40), (1, 40)]))
        XCTAssertEqual(segs.map(\.durationSeconds), [6, 54])
        XCTAssertEqual(segs.map(\.pctFrom), [300, 40])
    }

    func testZWOContainsPowerFractionsCuesAndEscaping() {
        var iv = WorkoutInterval(startSeconds: 0, endSeconds: 120, name: "Work", power: 105)
        iv.cues = [CuePoint(offsetSeconds: 30, durationSeconds: 8, text: "Don't \"quit\" <now> & go")]
        let details = WorkoutDetails(workoutPoints: pts([(0, 105), (2, 105), (2, 50), (4, 50)]), intervals: [iv])
        let xml = WorkoutExporter.zwo(name: "A & B", description: nil, details: details)
        XCTAssertTrue(xml.contains("<name>A &amp; B</name>"))
        XCTAssertTrue(xml.contains("<SteadyState Duration=\"120\" Power=\"1.05\">"))
        XCTAssertTrue(xml.contains("timeoffset=\"30\" message=\"Don&apos;t &quot;quit&quot; &lt;now&gt; &amp; go\""))
        XCTAssertTrue(xml.contains("<SteadyState Duration=\"120\" Power=\"0.5\"/>"))
        XCTAssertNotNil(try? XMLDocument(xmlString: xml))
    }

    func testERGUsesWatts() {
        let details = WorkoutDetails(workoutPoints: pts([(0, 50), (1.5, 100)]), intervals: [])
        let erg = WorkoutExporter.erg(name: "X", details: details, ftp: 250)
        XCTAssertTrue(erg.contains("0\t125\n1.5\t250\n"))
    }

    func testFileStemDisambiguatesAndSanitizes() {
        XCTAssertEqual(WorkoutExporter.fileStem(name: "3x20 w/ 4 rest", id: 5226974), "3x20 w- 4 rest (5226974)")
        XCTAssertEqual(WorkoutExporter.fileStem(name: "  ", id: 1), "Untitled (1)")
    }
}
