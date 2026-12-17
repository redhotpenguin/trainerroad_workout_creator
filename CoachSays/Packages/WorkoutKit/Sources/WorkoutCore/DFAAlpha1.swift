import Foundation

/// Short-term DFA α1 (detrended fluctuation analysis) from RR intervals, as
/// used to estimate the aerobic threshold during exercise (Rogers, Gronwald
/// et al. 2020–21). About 1.0 easy, 0.75 at the aerobic threshold (VT1),
/// 0.5 near the anaerobic threshold (VT2). See docs/HRV.md.
///
/// - A rolling `windowSeconds` of RR intervals (default 2 minutes).
/// - Artifact correction: beats outside 300–2000 ms, or more than
///   `artifactTolerance` away from the median of their neighbours, are
///   replaced by that median. If more than `maxArtifactFraction` of the
///   window was corrected, no value is reported.
/// - Box sizes 4…16 beats; α1 is the slope of log F(n) against log n.
public struct DFAAlpha1: Sendable {
    public var windowSeconds = 120.0
    public var artifactTolerance = 0.2
    public var maxArtifactFraction = 0.05
    public static let boxSizes = Array(4...16)

    /// (RR ms, corrected?)
    private var beats: [(rr: Double, corrected: Bool)] = []

    public init() {}

    public var beatCount: Int { beats.count }
    public var artifactFraction: Double {
        beats.isEmpty ? 0 : Double(beats.filter(\.corrected).count) / Double(beats.count)
    }

    /// Adds beats in arrival order.
    public mutating func add(rrMilliseconds rrs: [Double]) {
        for rr in rrs {
            let recent = beats.suffix(5).map(\.rr)
            let median = recent.isEmpty ? rr : recent.sorted()[recent.count / 2]
            let bad = rr < 300 || rr > 2000 || (recent.count >= 3 && abs(rr - median) > median * artifactTolerance)
            beats.append((bad ? median : rr, bad))
        }
        // Keep the last `windowSeconds` of beats.
        var total = 0.0
        var keep = 0
        for b in beats.reversed() {
            total += b.rr
            if total > windowSeconds * 1000 { break }
            keep += 1
        }
        if keep < beats.count { beats.removeFirst(beats.count - keep) }
    }

    /// Nil until the window is nearly full or when too many beats were corrected.
    public var alpha1: Double? {
        let span = beats.reduce(0) { $0 + $1.rr }
        guard span >= windowSeconds * 1000 * 0.9, beats.count >= 64,
              artifactFraction <= maxArtifactFraction else { return nil }
        return Self.alpha1(beats.map(\.rr))
    }

    /// DFA α1 of a series (exposed for tests).
    public static func alpha1(_ x: [Double]) -> Double? {
        guard x.count >= 32 else { return nil }
        let mean = x.reduce(0, +) / Double(x.count)
        var y: [Double] = []
        y.reserveCapacity(x.count)
        var acc = 0.0
        for v in x { acc += v - mean; y.append(acc) }

        var logN: [Double] = [], logF: [Double] = []
        for n in boxSizes {
            let boxes = y.count / n
            guard boxes >= 2 else { continue }
            var sumSq = 0.0
            for b in 0..<boxes {
                let seg = Array(y[(b * n)..<(b * n + n)])
                sumSq += residualSumOfSquares(seg)
            }
            let f = (sumSq / Double(boxes * n)).squareRoot()
            guard f > 0 else { continue }
            logN.append(log(Double(n)))
            logF.append(log(f))
        }
        guard logN.count >= 3 else { return nil }
        return slope(logN, logF)
    }

    /// Residuals after a least-squares line fit.
    private static func residualSumOfSquares(_ seg: [Double]) -> Double {
        let n = Double(seg.count)
        let xs = (0..<seg.count).map(Double.init)
        let b = slope(xs, seg)
        let a = seg.reduce(0, +) / n - b * (n - 1) / 2
        return zip(xs, seg).reduce(0) { s, p in let r = p.1 - (a + b * p.0); return s + r * r }
    }

    private static func slope(_ xs: [Double], _ ys: [Double]) -> Double {
        let n = Double(xs.count)
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        var num = 0.0, den = 0.0
        for (x, y) in zip(xs, ys) { num += (x - mx) * (y - my); den += (x - mx) * (x - mx) }
        return den == 0 ? 0 : num / den
    }

    /// Where an α1 value sits relative to the thresholds.
    public enum Zone: Equatable, Sendable {
        case belowAerobicThreshold      // α1 > 0.75
        case betweenThresholds          // 0.5…0.75
        case aboveAnaerobicThreshold    // < 0.5
    }

    public static func zone(_ alpha1: Double) -> Zone {
        alpha1 > 0.75 ? .belowAerobicThreshold : alpha1 >= 0.5 ? .betweenThresholds : .aboveAnaerobicThreshold
    }
}

/// Deterministic pseudo-random numbers for tests and the simulator.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    /// Standard normal (Box–Muller).
    public mutating func gaussian() -> Double {
        let u1 = Double.random(in: Double.ulpOfOne..<1, using: &self)
        let u2 = Double.random(in: 0..<1, using: &self)
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}
