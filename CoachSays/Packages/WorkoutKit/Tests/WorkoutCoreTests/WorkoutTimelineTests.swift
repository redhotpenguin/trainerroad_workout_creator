import XCTest
@testable import WorkoutCore

final class WorkoutTimelineTests: XCTestCase {
    private func timeline() -> WorkoutTimeline {
        // 0–10 min ramp 50→75%, step to 120% for 4 min, step to 50% for 4 min.
        let points = [(0, 50), (10, 75), (10, 120), (14, 120), (14, 50), (18, 50)]
            .map { WorkoutPoint(minutes: Double($0.0), ftpPercent: Double($0.1)) }
        let intervals = [
            WorkoutInterval(startSeconds: 0, endSeconds: 600, name: "Warm Up", power: 62),
            WorkoutInterval(startSeconds: 600, endSeconds: 840, name: "VO2 Max 1", power: 120,
                            cues: [CuePoint(offsetSeconds: 30, durationSeconds: 10, text: "Go")]),
            WorkoutInterval(startSeconds: 840, endSeconds: 1080, name: "Recovery", power: 50),
        ]
        return WorkoutTimeline(details: WorkoutDetails(workoutPoints: points, intervals: intervals))
    }

    func testRampsStepsAndEnds() {
        let t = timeline()
        XCTAssertEqual(t.duration, 1080)
        XCTAssertEqual(t.targetPercent(at: 0), 50)
        XCTAssertEqual(t.targetPercent(at: 300), 62.5, accuracy: 0.001)   // half-way up the ramp
        XCTAssertEqual(t.targetPercent(at: 600), 120)                     // step
        XCTAssertEqual(t.targetPercent(at: 700), 120)
        XCTAssertEqual(t.targetPercent(at: 900), 50)
        XCTAssertEqual(t.targetPercent(at: 5000), 50)
    }

    func testIntervalsAndCues() {
        let t = timeline()
        XCTAssertEqual(t.intervalIndex(at: 0), 0)
        XCTAssertEqual(t.intervalIndex(at: 600), 1)
        XCTAssertNil(t.intervalIndex(at: 1080))
        XCTAssertEqual(t.cue(at: 630)?.text, "Go")
        XCTAssertEqual(t.cue(at: 639)?.text, "Go")
        XCTAssertNil(t.cue(at: 640))
    }

    func testShortCuesStayUpTenSecondsButNotPastTheNextCue() {
        let interval = WorkoutInterval(startSeconds: 0, endSeconds: 100, name: "A", power: 100, cues: [
            CuePoint(offsetSeconds: 0, durationSeconds: 0, text: "one"),
            CuePoint(offsetSeconds: 5, durationSeconds: 0, text: "two"),
        ])
        let t = WorkoutTimeline(details: WorkoutDetails(workoutPoints: [], intervals: [interval]))
        XCTAssertEqual(t.cue(at: 4)?.text, "one")
        XCTAssertEqual(t.cue(at: 5)?.text, "two")
        XCTAssertEqual(t.cue(at: 14)?.text, "two")
        XCTAssertNil(t.cue(at: 15))
    }
}
