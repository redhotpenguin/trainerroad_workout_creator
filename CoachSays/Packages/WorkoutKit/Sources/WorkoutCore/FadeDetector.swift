import Foundation

/// Spots a rider fading during a hard ERG interval.
///
/// In ERG the trainer holds power, so fatigue shows up as cadence sagging
/// while power stays put (the rider grinds a bigger torque at lower rpm).
/// This is a heuristic, not a validated physiological measure: riders also
/// change cadence on purpose. It is deliberately conservative:
///
/// - only intervals at ≥ `minimumPercent` FTP lasting ≥ `minimumLength` s;
/// - the rider's own cadence for this interval is learned first (the mean
///   of seconds `baselineWindow`), so a naturally low cadence isn't a fade;
/// - fires when the last `recentWindow` s average is ≥ `dropFraction` below
///   that baseline **and** still falling (least-squares slope ≤ `slope`);
/// - ignores stops (cadence under `stoppedCadence`; that's auto-pause);
/// - can fire again while the fade continues, at most once per
///   `cooldown` seconds.
public struct FadeDetector: Sendable {
    public var minimumPercent = 90.0
    public var minimumLength = 60
    public var baselineWindow = 15..<45
    public var recentWindow = 20
    public var dropFraction = 0.08
    public var slope = -0.10            // rpm per second
    public var stoppedCadence = 20.0
    public var cooldown = 45

    private var intervalStart: Int?
    private var cadences: [Double] = []
    private var lastFired: Int?

    public init() {}

    /// Feed one second of an interval; returns true when it's time to nudge.
    /// - Parameters:
    ///   - second: workout clock (s); `intervalStart`/`intervalEnd` bound
    ///     the current interval; `percent` is its target % FTP.
    public mutating func update(second: Int, intervalStart start: Int, intervalEnd end: Int,
                                percent: Double, cadence: Double) -> Bool {
        if intervalStart != start {
            intervalStart = start
            cadences = []
            lastFired = nil
        }
        guard percent >= minimumPercent, end - start >= minimumLength else { return false }
        guard cadence >= stoppedCadence else { return false }
        cadences.append(cadence)
        let n = cadences.count
        guard n >= baselineWindow.upperBound + recentWindow / 2 else { return false }
        let baseline = mean(cadences[baselineWindow])
        let recent = Array(cadences.suffix(recentWindow))
        guard mean(recent[...]) <= baseline * (1 - dropFraction),
              leastSquaresSlope(recent) <= slope else { return false }
        if let lastFired, second - lastFired < cooldown { return false }
        lastFired = second
        return true
    }

    private func mean(_ xs: ArraySlice<Double>) -> Double { xs.reduce(0, +) / Double(max(xs.count, 1)) }

    private func leastSquaresSlope(_ ys: [Double]) -> Double {
        let n = Double(ys.count)
        let xMean = (n - 1) / 2, yMean = ys.reduce(0, +) / n
        var num = 0.0, den = 0.0
        for (i, y) in ys.enumerated() {
            num += (Double(i) - xMean) * (y - yMean)
            den += (Double(i) - xMean) * (Double(i) - xMean)
        }
        return den == 0 ? 0 : num / den
    }

    /// Short encouragement lines; Phase 5 can have the AI coach write these.
    public static let encouragements = [
        "Don't quit! A little bit more!",
        "Stay with it. Smooth circles.",
        "You've done harder. Hold this.",
        "Breathe. Relax the shoulders. Keep turning.",
        "This is where it counts.",
        // Navy SEAL sayings
        "The only easy day was yesterday.",
        "It pays to be a winner.",
        "Don't ring the bell.",
        "Get comfortable being uncomfortable.",
        "Slow is smooth, smooth is fast.",
        "The more you sweat in training, the less you bleed in war.",
        "Embrace the suck.",
    ]
}
