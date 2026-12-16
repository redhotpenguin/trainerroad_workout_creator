import XCTest
@testable import WorkoutCore

final class FadeDetectorTests: XCTestCase {
    /// Runs a 240 s interval at `percent` with cadence(t); returns the
    /// seconds at which the detector fired.
    private func run(percent: Double = 120, length: Int = 240, _ cadence: (Int) -> Double) -> [Int] {
        var d = FadeDetector()
        return (0..<length).filter {
            d.update(second: 600 + $0, intervalStart: 600, intervalEnd: 600 + length,
                     percent: percent, cadence: cadence($0))
        }
    }

    func testSteadyCadenceWithNoiseNeverFires() {
        var rng = SystemRandomNumberGenerator()
        XCTAssertEqual(run { _ in 92 + Double.random(in: -3...3, using: &rng) }, [])
    }

    func testSlowDeclineFiresRepeatedlyButNotMoreOftenThanTheCooldown() {
        // Steady 92 rpm for a minute, then losing ~0.15 rpm/s for 3 minutes.
        let fired = run { t in t < 60 ? 92 : 92 - Double(t - 60) * 0.15 }
        XCTAssertGreaterThan(fired.count, 1)
        XCTAssertGreaterThan(fired[0], 60)
        for (a, b) in zip(fired, fired.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, 45) }
    }

    func testRecoveringCadenceStopsFiring() {
        // Fades from 60 s to 120 s, then recovers and holds.
        let fired = run { t in t < 60 ? 92 : t < 120 ? 92 - Double(t - 60) * 0.2 : 92 }
        XCTAssertFalse(fired.isEmpty)
        XCTAssertTrue(fired.allSatisfy { $0 < 140 })
    }

    func testLowButSteadyCadenceIsNotAFade() {
        XCTAssertEqual(run { _ in 72 }, [])
    }

    func testStoppingIsNotAFade() {
        XCTAssertEqual(run { t in t < 100 ? 92 : 0 }, [])
    }

    func testEasyOrShortIntervalsAreIgnored() {
        XCTAssertEqual(run(percent: 60) { t in 92 - Double(t) * 0.2 }, [])
        XCTAssertEqual(run(length: 45) { t in 92 - Double(t) * 0.5 }, [])
    }
}
