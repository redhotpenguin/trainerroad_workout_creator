import Foundation

/// Extra numbers for the ride summary card, all from the saved samples:
/// peak powers, W′ low point and matches, time in each DFA α1 zone, how
/// closely the targets were held and heart-rate recovery after hard reps.
public struct RideHighlights: Equatable, Sendable {
    /// Best average power for each window (seconds → watts); a window
    /// longer than the ride is left out.
    public var peakPower: [Int: Int]
    /// 0…100.
    public var lowestWPrime: Int
    public var matches: Int
    /// Seconds in each α1 zone; empty without beat-to-beat data.
    public var alpha1Seconds: [DFAAlpha1.Zone: Int]
    /// Percent of the seconds with a target where power was within ±5% of it.
    public var onTargetPercent: Int?
    /// Average heart-rate drop in the first minute after each hard rep.
    public var heartRateRecovery: Int?
    public var hardReps: Int

    public static let peakWindows = [5, 60, 300, 1200]

    public init(samples: [RideSample], ftp: Int, wPrimeJoules: Int) {
        let sorted = samples.sorted { $0.t < $1.t }
        let power = sorted.map { Double($0.power) }

        // Peak powers: best rolling average per window.
        var peaks: [Int: Int] = [:]
        for w in Self.peakWindows where power.count >= w {
            var sum = power[0..<w].reduce(0, +)
            var best = sum
            for i in w..<power.count {
                sum += power[i] - power[i - w]
                best = max(best, sum)
            }
            peaks[w] = Int((best / Double(w)).rounded())
        }
        peakPower = peaks

        // W′ low point and matches.
        var metrics = RideMetrics(cp: ftp, wPrime: wPrimeJoules)
        var zones = WPrimeZoneTracker()
        var low = 1.0
        for p in power {
            metrics.add(power: p)
            _ = zones.update(fraction: metrics.wPrimeFraction)
            low = min(low, metrics.wPrimeFraction)
        }
        lowestWPrime = Int((low * 100).rounded())
        matches = zones.matches

        // α1 zones, steadied as during the ride.
        var a1 = Alpha1ZoneTracker()
        for s in sorted { _ = a1.update(alpha1: s.alpha1) }
        alpha1Seconds = a1.secondsIn

        // Execution: power within ±5% of target (pedaling seconds with a target).
        let targeted = sorted.filter { $0.target > 0 && $0.cadence > 0 }
        if targeted.isEmpty {
            onTargetPercent = nil
        } else {
            let hits = targeted.filter { abs(Double($0.power - $0.target)) <= Double($0.target) * 0.05 }.count
            onTargetPercent = Int((Double(hits) / Double(targeted.count) * 100).rounded())
        }

        // Heart-rate recovery: a hard rep (target ≥ 95% FTP for ≥ 60 s) ends
        // when the target drops under 75%; drop = HR then minus HR 60 s later.
        let hard = Double(ftp) * 0.95, easy = Double(ftp) * 0.75
        var drops: [Int] = []
        var hardFor = 0
        for (i, s) in sorted.enumerated() {
            if Double(s.target) >= hard { hardFor += 1; continue }
            defer { hardFor = 0 }
            guard hardFor >= 60, Double(s.target) < easy, i > 0, i + 60 < sorted.count else { continue }
            let atEnd = sorted[i - 1].heartRate, later = sorted[i + 60].heartRate
            if atEnd > 0, later > 0 { drops.append(atEnd - later) }
        }
        hardReps = drops.count
        heartRateRecovery = drops.isEmpty ? nil : Int((Double(drops.reduce(0, +)) / Double(drops.count)).rounded())
    }
}
