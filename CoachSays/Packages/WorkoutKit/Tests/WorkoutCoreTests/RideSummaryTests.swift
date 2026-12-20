import XCTest
@testable import WorkoutCore

final class RideSummaryTests: XCTestCase {
    func testSteadyHourAtFTP() {
        let samples = (0..<3600).map { RideSample(t: $0, target: 200, power: 200, cadence: 90, heartRate: 150) }
        let s = RideSummary(samples: samples, ftp: 200)
        XCTAssertEqual(s.averagePower, 200)
        XCTAssertEqual(s.normalizedPower, 200)
        XCTAssertEqual(s.intensityFactor, 1.0)
        XCTAssertEqual(s.tss, 100)
        XCTAssertEqual(s.kilojoules, 720)
        XCTAssertEqual(s.averageHeartRate, 150)
        XCTAssertEqual(s.averageCadence, 90)
    }

    func testNPAboveAverageForIntervals() {
        // 30 s at 400 W, 30 s at 0 W, repeated for 20 minutes.
        let samples = (0..<1200).map { t in
            RideSample(t: t, target: 0, power: (t / 30) % 2 == 0 ? 400 : 0, cadence: 0, heartRate: 0)
        }
        let s = RideSummary(samples: samples, ftp: 250)
        XCTAssertEqual(s.averagePower, 200)
        XCTAssertGreaterThan(s.normalizedPower, 250)
        XCTAssertNil(s.averageHeartRate)          // no strap
        XCTAssertNil(s.averageCadence)
    }

    func testEmpty() {
        XCTAssertEqual(RideSummary(samples: [], ftp: 200), .empty)
    }
}
