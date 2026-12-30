import XCTest
@testable import WorkoutCore

final class DFAAlpha1Tests: XCTestCase {
    private func whiteNoise(_ n: Int, seed: UInt64 = 1) -> [Double] {
        var r = SeededRandom(seed: seed)
        return (0..<n).map { _ in 600 + 20 * r.gaussian() }
    }

    private func randomWalk(_ n: Int, seed: UInt64 = 2) -> [Double] {
        var r = SeededRandom(seed: seed)
        var v = 600.0
        return (0..<n).map { _ in v += 5 * r.gaussian(); return v }
    }

    func testKnownScalingExponents() {
        // White noise has α ≈ 0.5; a random walk (Brownian) has α ≈ 1.5.
        let white = (1...20).compactMap { DFAAlpha1.alpha1(whiteNoise(300, seed: $0)) }
        XCTAssertEqual(white.reduce(0, +) / Double(white.count), 0.5, accuracy: 0.08)
        let brown = (1...20).compactMap { DFAAlpha1.alpha1(randomWalk(300, seed: $0)) }
        XCTAssertEqual(brown.reduce(0, +) / Double(brown.count), 1.5, accuracy: 0.12)
    }

    func testNeedsAFullWindowAndFewArtifacts() {
        var d = DFAAlpha1()
        d.add(rrMilliseconds: Array(whiteNoise(100)))     // 60 s of beats
        XCTAssertNil(d.alpha1)
        d.add(rrMilliseconds: Array(whiteNoise(120, seed: 3)))
        XCTAssertNotNil(d.alpha1)
        // Window trimmed to about 2 minutes.
        XCTAssertLessThanOrEqual(d.beatCount, 205)

        var noisy = DFAAlpha1()
        var beats = whiteNoise(220)
        for i in stride(from: 10, to: 220, by: 10) { beats[i] = 1500 }   // ~10% missed beats
        noisy.add(rrMilliseconds: beats)
        XCTAssertGreaterThan(noisy.artifactFraction, 0.05)
        XCTAssertNil(noisy.alpha1)
    }

    func testZones() {
        XCTAssertEqual(DFAAlpha1.zone(1.0), .belowAerobicThreshold)
        XCTAssertEqual(DFAAlpha1.zone(0.6), .betweenThresholds)
        XCTAssertEqual(DFAAlpha1.zone(0.4), .aboveAnaerobicThreshold)
    }
}

final class Alpha1ZoneTrackerTests: XCTestCase {
    func testChangesOnlyAfterHoldingPastTheBoundary() {
        var t = Alpha1ZoneTracker()
        XCTAssertEqual(t.update(alpha1: nil)?.to, nil)
        let first = t.update(alpha1: 0.95)
        XCTAssertNil(first?.from)
        XCTAssertEqual(first?.to, .belowAerobicThreshold)
        // Hovering on the line doesn't count.
        for _ in 0..<60 { XCTAssertNil(t.update(alpha1: 0.74)) }
        XCTAssertEqual(t.zone, .belowAerobicThreshold)
        // Clearly over AeT: changes after 15 s.
        for _ in 0..<14 { XCTAssertNil(t.update(alpha1: 0.65)) }
        let change = t.update(alpha1: 0.65)
        XCTAssertEqual(change?.from, .belowAerobicThreshold)
        XCTAssertEqual(change?.to, .betweenThresholds)
        // A short dip doesn't flip it.
        for _ in 0..<10 { XCTAssertNil(t.update(alpha1: 0.4)) }
        for _ in 0..<5 { XCTAssertNil(t.update(alpha1: 0.65)) }
        XCTAssertEqual(t.zone, .betweenThresholds)
        XCTAssertEqual(t.secondsIn[.belowAerobicThreshold], 1 + 60 + 14)
        XCTAssertEqual(t.secondsIn[.betweenThresholds], 16)
    }

    func testFastRecoveryLandsInTheLatestZone() {
        var t = Alpha1ZoneTracker()
        _ = t.update(alpha1: 0.4)
        XCTAssertEqual(t.zone, .aboveAnaerobicThreshold)
        for _ in 0..<8 { XCTAssertNil(t.update(alpha1: 0.6)) }
        for _ in 0..<6 { XCTAssertNil(t.update(alpha1: 0.95)) }
        let change = t.update(alpha1: 0.95)
        XCTAssertEqual(change?.from, .aboveAnaerobicThreshold)
        XCTAssertEqual(change?.to, .belowAerobicThreshold)
    }
}
