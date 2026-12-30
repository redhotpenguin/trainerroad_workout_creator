import XCTest
@testable import WorkoutCore

final class RideHighlightsTests: XCTestCase {
    /// 10 min easy, 3 × (2 min @ 300 W, 3 min easy): HR rises in the reps and falls 30 bpm after.
    private func ride() -> [RideSample] {
        var out: [RideSample] = []
        var t = 0
        func add(_ secs: Int, target: Int, power: Int, hr: (Int) -> Int) {
            for i in 0..<secs { t += 1; out.append(RideSample(t: t, target: target, power: power, cadence: 90, heartRate: hr(i))) }
        }
        add(600, target: 120, power: 120) { _ in 120 }
        for _ in 0..<3 {
            add(120, target: 300, power: 300) { i in 120 + i / 3 }       // ends at 159
            add(180, target: 100, power: 105) { i in max(159 - i / 2, 120) }  // 60 s later: 129
        }
        return out
    }

    func testHighlights() {
        let h = RideHighlights(samples: ride(), ftp: 200, wPrimeJoules: 20_000)
        XCTAssertEqual(h.peakPower[5], 300)
        XCTAssertEqual(h.peakPower[60], 300)
        XCTAssertNotNil(h.peakPower[1200])
        XCTAssertEqual(h.peakPower.count, 4)
        // Each rep uses 120 × 100 J = 12 kJ = 60% of W′: three matches.
        XCTAssertEqual(h.matches, 3)
        XCTAssertLessThan(h.lowestWPrime, 45)
        XCTAssertTrue(h.alpha1Seconds.isEmpty)
        XCTAssertEqual(h.hardReps, 3)
        XCTAssertEqual(h.heartRateRecovery, 30)
        // 105 W on a 100 W target is within 5%; everything else is exact.
        XCTAssertEqual(h.onTargetPercent, 100)
    }

    func testShortRideLeavesOutLongPeaks() {
        let samples = (1...90).map { RideSample(t: $0, target: 0, power: 200, cadence: 90, heartRate: 0) }
        let h = RideHighlights(samples: samples, ftp: 200, wPrimeJoules: 20_000)
        XCTAssertEqual(Set(h.peakPower.keys), [5, 60])
        XCTAssertNil(h.onTargetPercent)
        XCTAssertNil(h.heartRateRecovery)
    }
}
