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
        // Writer appends a +1s COURSE DATA pad past the last interval to
        // satisfy TR's read-ahead at the finish line.
        XCTAssertEqual(second.details.workoutPoints.count, first.details.workoutPoints.count + 1)
        // Rest intervals are filtered on write (only work intervals + meta row
        // are emitted) and synthesized back from COURSE DATA gaps on parse, so
        // the interval count round-trips.
        XCTAssertEqual(first.details.intervals.count, second.details.intervals.count)
    }
}
