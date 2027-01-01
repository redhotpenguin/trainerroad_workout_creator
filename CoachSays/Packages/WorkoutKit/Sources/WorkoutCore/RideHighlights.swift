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
    /// Seconds in each Coggan power zone, Z1…Z7 (by % FTP, as `PowerZones`).
    public var powerZoneSeconds: [Int]
    /// Seconds in each heart-rate zone, Z1…Z5 (by % of threshold heart
    /// rate); nil without a threshold or heart-rate data.
    public var heartRateZoneSeconds: [Int]?

    /// Lower bounds, % FTP, of power zones Z2…Z7.
    public static let powerZoneFloors: [Double] = [56, 76, 91, 106, 121, 151]
    /// Lower bounds, % threshold heart rate, of heart-rate zones Z2…Z5 (Coggan).
    public static let heartRateZoneFloors: [Double] = [69, 84, 95, 106]

    static func zone(_ percent: Double, floors: [Double]) -> Int {
        floors.lastIndex { percent >= $0 }.map { $0 + 1 } ?? 0
    }

    public static let peakWindows = [5, 60, 300, 1200]

    /// A letter for a one-minute heart-rate drop after hard work. Under
    /// 12 bpm is the clinical warning line; trained riders often drop 30–50.
    public enum RecoveryGrade: String, Sendable {
        case a = "A", b = "B", c = "C", d = "D"

        public init(drop: Int) {
            switch drop {
            case 40...: self = .a
            case 30..<40: self = .b
            case 20..<30: self = .c
            default: self = .d
            }
        }

        public var word: String {
            switch self { case .a: "excellent"; case .b: "good"; case .c: "fair"; case .d: "low" }
        }
    }

    public var recoveryGrade: RecoveryGrade? { heartRateRecovery.map(RecoveryGrade.init(drop:)) }

    public init(samples: [RideSample], ftp: Int, wPrimeJoules: Int, thresholdHeartRate: Int? = nil) {
        let sorted = samples.sorted { $0.t < $1.t }
        let power = sorted.map { Double($0.power) }

        // Time in zones.
        var pz = Array(repeating: 0, count: 7)
        for p in power where ftp > 0 { pz[Self.zone(p / Double(ftp) * 100, floors: Self.powerZoneFloors)] += 1 }
        powerZoneSeconds = pz
        if let lthr = thresholdHeartRate, lthr > 0, sorted.contains(where: { $0.heartRate > 0 }) {
            var hz = Array(repeating: 0, count: 5)
            for s in sorted where s.heartRate > 0 {
                hz[Self.zone(Double(s.heartRate) / Double(lthr) * 100, floors: Self.heartRateZoneFloors)] += 1
            }
            heartRateZoneSeconds = hz
        } else {
            heartRateZoneSeconds = nil
        }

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

        // Heart-rate recovery: a hard rep (target ≥ 95% FTP for ≥ 2 min) ends
        // when the target drops under 75%; drop = HR then minus HR 60 s later.
        let hard = Double(ftp) * 0.95, easy = Double(ftp) * 0.75
        var drops: [Int] = []
        var hardFor = 0
        for (i, s) in sorted.enumerated() {
            if Double(s.target) >= hard { hardFor += 1; continue }
            defer { hardFor = 0 }
            guard hardFor >= 120, Double(s.target) < easy, i > 0, i + 60 < sorted.count else { continue }
            let atEnd = sorted[i - 1].heartRate, later = sorted[i + 60].heartRate
            if atEnd > 0, later > 0 { drops.append(atEnd - later) }
        }
        hardReps = drops.count
        heartRateRecovery = drops.isEmpty ? nil : Int((Double(drops.reduce(0, +)) / Double(drops.count)).rounded())
    }
}
