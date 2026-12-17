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
