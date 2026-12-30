import XCTest
@testable import WorkoutCore

final class WPrimeZonesTests: XCTestCase {
    func testZones() {
        XCTAssertEqual(WPrimeZone.zone(0.9), .fresh)
        XCTAssertEqual(WPrimeZone.zone(0.35), .digging)
        XCTAssertEqual(WPrimeZone.zone(0.1), .limit)
    }

    func testTrackerWaitsAndCountsMatches() {
        var t = WPrimeZoneTracker()
        XCTAssertNil(t.update(fraction: 1))
        XCTAssertNil(t.update(fraction: 0.49))      // near the line: no change
        XCTAssertNil(t.update(fraction: 0.4))
        XCTAssertNil(t.update(fraction: 0.4))
        XCTAssertEqual(t.update(fraction: 0.4)?.to, .digging)
        XCTAssertEqual(t.matches, 1)               // 1.0 → 0.4 used 60%
        for _ in 0..<3 { _ = t.update(fraction: 0.9) }
        XCTAssertEqual(t.zone, .fresh)
        for _ in 0..<3 { _ = t.update(fraction: 0.6) }  // used 30% again
        XCTAssertEqual(t.matches, 2)
        XCTAssertEqual(t.secondsIn.values.reduce(0, +), 11)
    }

    func testTimeToEmptyAndRecover() {
        var m = RideMetrics(cp: 200, wPrime: 20_000)
        XCTAssertEqual(m.secondsToEmpty(at: 300), 200)          // 20 kJ / 100 W
        XCTAssertNil(m.secondsToEmpty(at: 150))
        for _ in 0..<100 { m.add(power: 300) }                 // half used
        XCTAssertEqual(m.wPrimeFraction, 0.5, accuracy: 0.001)
        let back = try! XCTUnwrap(m.secondsToRecover(to: 0.9, at: 100))
        // Check against the model itself.
        var n = m
        for _ in 0..<back { n.add(power: 100) }
        XCTAssertGreaterThanOrEqual(n.wPrimeFraction, 0.9)
        var early = m
        for _ in 0..<(back - 2) { early.add(power: 100) }
        XCTAssertLessThan(early.wPrimeFraction, 0.9)
    }
}
