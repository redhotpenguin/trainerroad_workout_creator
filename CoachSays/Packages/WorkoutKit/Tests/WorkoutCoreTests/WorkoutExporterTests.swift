import XCTest
@testable import WorkoutCore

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
