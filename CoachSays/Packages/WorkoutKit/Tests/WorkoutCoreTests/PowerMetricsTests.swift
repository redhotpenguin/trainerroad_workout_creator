import XCTest
@testable import WorkoutCore

final class PowerMetricsTests: XCTestCase {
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
