import Foundation

/// Running ride metrics, fed one second at a time while riding.
///
/// - **W′ balance**: Skiba's differential model (Skiba, Fulford, Clarke &
///   Skiba 2015). Above critical power (CP, taken as FTP) the balance drains
///   by P − CP joules per second; below it, it refills by
///   (W′ − balance)·(CP − P)/W′, so it comes back fast when empty and
///   slows as it fills.
/// - **Normalized power**: 30 s rolling average, mean of its 4th power,
///   4th root (Coggan).
/// - **Work** in kJ.
public struct RideMetrics: Sendable {
    public let cp: Double
    public let wPrime: Double
    public private(set) var wPrimeBalance: Double
    public private(set) var joules = 0.0
    private var window: [Double] = []
    private var fourthPowerSum = 0.0
    private var rollingCount = 0

    /// - Parameters: `cp` in watts (FTP), `wPrime` in joules.
    public init(cp: Int, wPrime: Int) {
        self.cp = Double(max(cp, 1))
        self.wPrime = Double(max(wPrime, 1))
        wPrimeBalance = self.wPrime
    }

    public var kilojoules: Int { Int((joules / 1000).rounded()) }
    /// 0…1.
    public var wPrimeFraction: Double { max(0, min(1, wPrimeBalance / wPrime)) }
    /// Nil until 30 s of riding.
    public var normalizedPower: Int? {
        guard rollingCount > 0 else { return nil }
        return Int(pow(fourthPowerSum / Double(rollingCount), 0.25).rounded())
    }

    public mutating func add(power: Double) {
        let p = max(power, 0)
        joules += p
        if p > cp {
            wPrimeBalance -= p - cp
        } else {
            wPrimeBalance += (wPrime - wPrimeBalance) * (cp - p) / wPrime
        }
        wPrimeBalance = min(wPrimeBalance, wPrime)
        window.append(p)
        if window.count > 30 { window.removeFirst() }
        if window.count == 30 {
            fourthPowerSum += pow(window.reduce(0, +) / 30, 4)
            rollingCount += 1
        }
    }
}

/// Short coach notes about hard reps and the rests after them:
///
/// - at the end of each hard rep, its final heart rate against the first
///   rep at the same target (reps are counted per target %, so warm-up
///   openers don't shift the numbering of the main set);
/// - 60 s into the rest after a hard rep, how far heart rate dropped,
///   against the previous rest.
///
/// A hard rep is an interval at ≥ `hardPercent` FTP lasting ≥ `minimumLength` s.
public struct RepTracker: Sendable {
    public var hardPercent = 95.0
    public var minimumLength = 120
    public static let recoverySeconds = 60

    private var current: (start: Int, hard: Bool, percent: Int)?
    private var lastHR = 0.0
    private var repHRs: [Int: [Int]] = [:]   // target % → end-of-rep HRs
    private var restStart: (second: Int, hr: Double)?
    private var drops: [Int] = []

    public init() {}

    /// Feed one riding second. Returns a note to show, if any.
    public mutating func update(second: Int, intervalStart: Int, intervalEnd: Int,
                                percent: Double, heartRate: Double) -> String? {
        var note: String?
        if current?.start != intervalStart {
            // The previous interval just ended.
            if let c = current, c.hard, lastHR > 0 {
                let hr = Int(lastHR.rounded())
                repHRs[c.percent, default: []].append(hr)
                let group = repHRs[c.percent]!
                note = group.count == 1 ? "Rep 1 done · ended at \(hr) bpm"
                                        : "Rep \(group.count) done · \(hr) bpm (rep 1: \(group[0]))"
                restStart = percent < hardPercent ? (second, lastHR) : nil
            } else if percent >= hardPercent {
                restStart = nil
            }
            let hard = percent >= hardPercent && intervalEnd - intervalStart >= minimumLength
            current = (intervalStart, hard, Int(percent.rounded()))
        }
        if let r = restStart, second - r.second == Self.recoverySeconds {
            let drop = Int((r.hr - heartRate).rounded())
            note = drops.last.map { "Recovery: HR ↓ \(drop) bpm in 1 min (last rest ↓ \($0))" }
                ?? "Recovery: HR ↓ \(drop) bpm in 1 min"
            drops.append(drop)
            restStart = nil
        }
        lastHR = heartRate
        return note
    }
}
