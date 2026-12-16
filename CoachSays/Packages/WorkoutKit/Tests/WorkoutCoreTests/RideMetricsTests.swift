import XCTest
@testable import WorkoutCore

final class RideMetricsTests: XCTestCase {
    func testWPrimeDrainsAboveCPAndRefillsBelow() {
        var m = RideMetrics(cp: 250, wPrime: 20000)
        for _ in 0..<100 { m.add(power: 350) }          // 100 J/s over CP
        XCTAssertEqual(m.wPrimeBalance, 10000, accuracy: 0.001)
        XCTAssertEqual(m.wPrimeFraction, 0.5, accuracy: 0.0001)
        for _ in 0..<60 { m.add(power: 100) }
        XCTAssertGreaterThan(m.wPrimeBalance, 10000)
        XCTAssertLessThan(m.wPrimeBalance, 20000)
        for _ in 0..<3000 { m.add(power: 0) }
        XCTAssertEqual(m.wPrimeFraction, 1, accuracy: 0.001)
    }

    func testNormalizedPowerAndWork() {
        var m = RideMetrics(cp: 250, wPrime: 20000)
        for _ in 0..<29 { m.add(power: 200) }
        XCTAssertNil(m.normalizedPower)
        for _ in 0..<571 { m.add(power: 200) }
        XCTAssertEqual(m.normalizedPower, 200)
        XCTAssertEqual(m.kilojoules, 120)               // 200 W × 600 s
        // Surges raise NP above average power.
        var v = RideMetrics(cp: 250, wPrime: 20000)
        for t in 0..<1200 { v.add(power: (t / 60) % 2 == 0 ? 350 : 50) }
        XCTAssertGreaterThan(v.normalizedPower!, 200)
    }

    func testRepTrackerNotes() {
        var r = RepTracker()
        var notes: [Int: String] = [:]
        // Two 120 s reps at 120% with 120 s rests; HR rises in reps, drops in rests.
        let plan = [(0, 120, 120.0), (120, 240, 50.0), (240, 360, 120.0), (360, 480, 50.0)]
        for (start, end, pct) in plan {
            for s in start..<end {
                let hr = pct > 100 ? 150 + Double(s - start) / 4 + Double(start / 10)
                                   : 170 - Double(s - start) / 2
                if let n = r.update(second: s, intervalStart: start, intervalEnd: end, percent: pct, heartRate: hr) {
                    notes[s] = n
                }
            }
        }
        XCTAssertEqual(notes[120], "Rep 1 done · ended at 180 bpm")
        XCTAssertTrue(notes[180]?.hasPrefix("Recovery: HR ↓") ?? false)
        XCTAssertTrue(notes[360]?.hasPrefix("Rep 2 done") ?? false)
        XCTAssertTrue(notes[360]?.contains("(rep 1: 180)") ?? false)
        XCTAssertTrue(notes[420]?.contains("last rest") ?? false)
        XCTAssertEqual(notes.count, 4)
    }

    func testShortOpenersAndOtherTargetsDontShiftRepNumbers() {
        var r = RepTracker()
        var notes: [String] = []
        // 60 s opener at 110%, then two 120 s reps at 120%.
        let plan = [(0, 60, 110.0), (60, 180, 50.0), (180, 300, 120.0), (300, 420, 50.0), (420, 540, 120.0), (540, 600, 50.0)]
        for (start, end, pct) in plan {
            for s in start..<end {
                if let n = r.update(second: s, intervalStart: start, intervalEnd: end, percent: pct, heartRate: 160) {
                    notes.append(n)
                }
            }
        }
        XCTAssertEqual(notes.filter { $0.hasPrefix("Rep") }, ["Rep 1 done · ended at 160 bpm",
                                                             "Rep 2 done · 160 bpm (rep 1: 160)"])
    }
}
