import XCTest
@testable import WorkoutCore

final class ZWOImporterTests: XCTestCase {
    private let zwo = """
    <workout_file>
        <author>Coach Says</author>
        <name>4x4 VO2</name>
        <description>Hard &amp; short</description>
        <sportType>bike</sportType>
        <workout>
            <Warmup Duration="600" PowerLow="0.50" PowerHigh="0.75">
                <textevent timeoffset="10" message="Easy spin"/>
            </Warmup>
            <IntervalsT Repeat="4" OnDuration="240" OffDuration="240" OnPower="1.20" OffPower="0.50">
                <textevent timeoffset="250" message="Recover"/>
            </IntervalsT>
            <SteadyState Duration="300" Power="0.55"/>
        </workout>
    </workout_file>
    """

    func testParsesSegmentsPowersAndCues() throws {
        let w = try ZWOImporter.parse(Data(zwo.utf8))
        XCTAssertEqual(w.name, "4x4 VO2")
        XCTAssertEqual(w.description, "Hard & short")
        XCTAssertEqual(w.details.intervals.count, 1 + 8 + 1)
        XCTAssertEqual(w.details.intervals.last?.endSeconds, 600 + 8 * 240 + 300)
        XCTAssertEqual(w.details.workoutPoints.first?.ftpPercent, 50)
        XCTAssertEqual(w.details.workoutPoints[1].ftpPercent, 75)       // ramp end
        XCTAssertEqual(w.details.intervals[1].power, 120)
        XCTAssertEqual(w.details.intervals[2].power, 50)
        XCTAssertEqual(w.details.intervals[0].cues.first?.text, "Easy spin")
        // 250 s into the IntervalsT block is 10 s into the first recovery.
        XCTAssertEqual(w.details.intervals[2].cues.first?.text, "Recover")
        XCTAssertEqual(w.details.intervals[2].cues.first?.offsetSeconds, 10)
    }

    func testRoundTripsThroughMRC() throws {
        let w = try ZWOImporter.parse(Data(zwo.utf8))
        let file = WorkoutFile.make(name: w.name, description: w.description, details: w.details, memberID: 0)
        let parsed = try MRCParser.parse(try XCTUnwrap(file.fileContents))
        XCTAssertEqual(parsed.details.intervals.count, w.details.intervals.count)
        XCTAssertEqual(file.duration, 2820)
        XCTAssertGreaterThan(file.tss, 0)
    }

    func testRejectsNonWorkoutXML() {
        XCTAssertThrowsError(try ZWOImporter.parse(Data("<html></html>".utf8)))
    }
}
