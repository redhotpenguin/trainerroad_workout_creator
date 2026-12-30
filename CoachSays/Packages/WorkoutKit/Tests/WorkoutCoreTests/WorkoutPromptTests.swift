import XCTest
@testable import WorkoutCore

final class WorkoutPromptTests: XCTestCase {
    /// Steady steps of (seconds, % FTP) or ramps (seconds, from, to).
    private enum S { case steady(Int, Double); case ramp(Int, Double, Double) }

    private func details(_ steps: [S]) -> WorkoutDetails {
        var t = 0, points: [WorkoutPoint] = [], intervals: [WorkoutInterval] = []
        for s in steps {
            let (secs, a, b): (Int, Double, Double) = switch s {
            case .steady(let d, let p): (d, p, p)
            case .ramp(let d, let x, let y): (d, x, y)
            }
            points += [WorkoutPoint(minutes: Double(t) / 60, ftpPercent: a),
                       WorkoutPoint(minutes: Double(t + secs) / 60, ftpPercent: b)]
            intervals.append(WorkoutInterval(startSeconds: t, endSeconds: t + secs, name: "", power: (a + b) / 2))
            t += secs
        }
        return WorkoutDetails(workoutPoints: points, intervals: intervals)
    }

    private func reps(_ n: Int, _ unit: [S]) -> [S] { Array(repeating: unit, count: n).flatMap { $0 } }

    func testClassicIntervals() {
        let w = details([.ramp(600, 45, 70)] + reps(4, [.steady(240, 120), .steady(240, 50)]).dropLast()
                        + [.steady(600, 40)])
        XCTAssertEqual(WorkoutPrompt.describe(w),
                       "10 min warmup, then 4x4 min @120% FTP w/ 4 min easy, then 10 min cooldown")
    }

    func testOverUndersNestInsideSets() {
        let block = reps(10, [.steady(30, 120), .steady(30, 75)])
        let w = details([.steady(600, 55)] + reps(3, block + [.steady(240, 40)]) + [.steady(300, 40)])
        XCTAssertEqual(WorkoutPrompt.describe(w),
                       "10 min warmup, then 3x10 min of 30s @120% / 30s @75% w/ 4 min easy, then 9 min cooldown")
    }

    func testOpenersAndShortTempoStayInTheWarmup() {
        let w = details([.steady(600, 50), .steady(60, 110), .steady(120, 50), .steady(240, 80), .steady(120, 50)]
                        + reps(3, [.steady(1200, 90), .steady(240, 50)]))
        XCTAssertEqual(WorkoutPrompt.describe(w),
                       "19 min warmup with openers, then 3x20 min @90% FTP w/ 4 min easy, then 4 min cooldown")
    }

    func testTabataRoundsShortTimes() {
        let w = details([.steady(600, 50)] + reps(8, [.steady(21, 170), .steady(9, 0)]) + [.steady(120, 40)])
        XCTAssertEqual(WorkoutPrompt.describe(w),
                       "10 min warmup, then 8x20s @170% FTP w/ 10s easy, then 2 min cooldown")
    }

    func testSteadyRideAndEmptyWorkout() {
        XCTAssertEqual(WorkoutPrompt.describe(details([.steady(3600, 65)])), "60 min @65% FTP")
        XCTAssertEqual(WorkoutPrompt.describe(WorkoutDetails(workoutPoints: [], intervals: [])), "")
    }

    func testLead() {
        XCTAssertEqual(WorkoutPrompt.coachSays("warmup, then 4x4"), "Coach says warmup, then 4x4")
        XCTAssertEqual(WorkoutPrompt.coachSays("coach says 4x4"), "coach says 4x4")
        XCTAssertEqual(WorkoutPrompt.stripLead("Coach says: 4x4 @120%"), "4x4 @120%")
        XCTAssertEqual(WorkoutPrompt.stripLead("4x4 @120%"), "4x4 @120%")
    }

    func testPlainTextFromHTML() {
        XCTAssertEqual(WorkoutPrompt.plainText(fromHTML: "<p><span>4DP Full Frontal &amp; more</span></p><p>Go</p>"),
                       "4DP Full Frontal & more\nGo")
    }
}
