import Foundation

/// How much of W′ is left, in three states (like the DFA α1 zones):
/// fresh above 50%, digging 20–50%, on the limit below 20%.
public enum WPrimeZone: Hashable, Sendable, CaseIterable {
    case fresh, digging, limit

    public static func zone(_ fraction: Double) -> WPrimeZone {
        fraction > 0.5 ? .fresh : fraction >= 0.2 ? .digging : .limit
    }

    public var shortName: String {
        switch self {
        case .fresh: "FRESH"
        case .digging: "DIGGING"
        case .limit: "LIMIT"
        }
    }

    public var title: String {
        switch self {
        case .fresh: "Fresh"
        case .digging: "Digging in"
        case .limit: "On the limit"
        }
    }

    public var range: String {
        switch self {
        case .fresh: "W′ above 50%"
        case .digging: "W′ 20–50%"
        case .limit: "W′ below 20%"
        }
    }
}

/// The W′ zone, steadied (a change counts after `holdSeconds` past the
/// boundary by `margin`), the time spent in each zone, and the number of
/// matches burned: efforts that each used at least `matchSize` of W′.
public struct WPrimeZoneTracker: Sendable {
    public var holdSeconds = 3
    public var margin = 0.02
    /// Fraction of W′ one effort must use to count as a match.
    public var matchSize = 0.25
    public private(set) var zone: WPrimeZone = .fresh
    public private(set) var secondsIn: [WPrimeZone: Int] = [:]
    public private(set) var matches = 0
    private var outFor = 0
    private var peak = 1.0
    private var inMatch = false
    private var low = 1.0

    public init() {}

    /// One ridden second with the W′ balance fraction (0…1). Returns the
    /// change when the zone changes.
    public mutating func update(fraction f: Double) -> (from: WPrimeZone, to: WPrimeZone)? {
        countMatches(f)
        defer { secondsIn[zone, default: 0] += 1 }
        let raw = WPrimeZone.zone(f)
        let nearBoundary = [0.5, 0.2].contains { abs(f - $0) < margin }
        guard raw != zone, !nearBoundary else {
            if raw == zone { outFor = 0 }
            return nil
        }
        outFor += 1
        guard outFor >= holdSeconds else { return nil }
        let from = zone
        zone = raw
        outFor = 0
        return (from, raw)
    }

    /// A match starts when W′ falls `matchSize` below its high since the
    /// last match, and ends once it has refilled 10% from its low (the
    /// rider has backed off); the next high counts from there.
    private mutating func countMatches(_ f: Double) {
        if inMatch {
            low = min(low, f)
            if f >= low + 0.1 { inMatch = false; peak = f }
        } else {
            peak = max(peak, f)
            if peak - f >= matchSize { inMatch = true; matches += 1; low = f }
        }
    }
}

public extension RideMetrics {
    /// Seconds until W′ is empty if `power` is held; nil at or below CP.
    func secondsToEmpty(at power: Double) -> Int? {
        guard power > cp, wPrimeBalance > 0 else { return power > cp ? 0 : nil }
        return Int((wPrimeBalance / (power - cp)).rounded(.up))
    }

    /// Seconds until W′ is back to `target` (0…1) if `power` (below CP) is
    /// held; nil above CP or already there. Skiba: the deficit shrinks by
    /// a factor (1 − (CP − P)/W′) each second.
    func secondsToRecover(to target: Double, at power: Double) -> Int? {
        let deficit = wPrime - wPrimeBalance
        let goal = wPrime * (1 - target)
        guard power < cp, deficit > goal, goal > 0 else { return nil }
        let k = (cp - max(power, 0)) / wPrime
        guard k > 0, k < 1 else { return k >= 1 ? 1 : nil }
        return Int((log(goal / deficit) / log(1 - k)).rounded(.up))
    }
}
