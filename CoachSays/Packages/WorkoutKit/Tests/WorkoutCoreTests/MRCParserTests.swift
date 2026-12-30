import XCTest
@testable import WorkoutCore

final class MRCParserTests: XCTestCase {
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
        // Writer appends a +1s COURSE DATA pad for TR's read-ahead at the
        // finish line; the parser drops it, so the points round-trip.
        XCTAssertTrue(written.contains("[COURSE DATA]"))
        XCTAssertEqual(second.details.workoutPoints, first.details.workoutPoints)
        // Rest intervals are filtered on write (only work intervals + meta row
        // are emitted) and synthesized back from COURSE DATA gaps on parse, so
        // the interval count round-trips.
        XCTAssertEqual(first.details.intervals.count, second.details.intervals.count)
    }
}

final class MRCPadTests: XCTestCase {
    /// The writer's +1 s read-ahead pad for TrainerRoad isn't read back as
    /// part of the workout, and writing again doesn't stack a second pad.
    func testReadAheadPadIsNotPartOfTheWorkout() throws {
        let details = WorkoutDetails(
            workoutPoints: [WorkoutPoint(minutes: 0, ftpPercent: 50), WorkoutPoint(minutes: 10, ftpPercent: 50),
                            WorkoutPoint(minutes: 10, ftpPercent: 90), WorkoutPoint(minutes: 20, ftpPercent: 90)],
            intervals: [WorkoutInterval(startSeconds: 0, endSeconds: 600, name: "Warm", power: 50),
                        WorkoutInterval(startSeconds: 600, endSeconds: 1200, name: "Work", power: 90)])
        let mrc = MRCWriter.write(name: "T", intensityFactor: 0.7, tss: 20, memberID: 0, details: details)
        XCTAssertTrue(mrc.contains("20.0167\t90"))                       // still written for TR
        let back = try MRCParser.parse(mrc).details
        XCTAssertEqual(back.workoutPoints.last?.minutes, 20)
        XCTAssertEqual(back.intervals.last?.endSeconds, 1200)
        XCTAssertEqual(WorkoutTimeline(details: back).duration, 1200)
        let again = MRCWriter.write(name: "T", intensityFactor: 0.7, tss: 20, memberID: 0, details: back)
        XCTAssertEqual(again.components(separatedBy: "20.0167").count - 1, 1)
    }
}
