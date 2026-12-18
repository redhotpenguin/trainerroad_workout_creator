import Foundation

/// Sets a fan's speed from effort: power (as a fraction of FTP) or heart
/// rate. Speeds come in 5 % steps from `minimum` to 100 %. To keep the fan
/// from hunting, a new speed is sent at once only if it's at least
/// `bigChange` away from the last one; smaller changes wait `settleSeconds`.
public struct FanAuto: Sendable {
    public enum Source: String, CaseIterable, Sendable { case power, heartRate }

    public static let minimum = 20
    public static let bigChange = 10
    public static let settleSeconds = 15
    /// Seconds of power averaged (heart rate is smooth already).
    public static let powerWindow = 10

    public let source: Source
    public let ftp: Int
    /// Heart rate at or below which the fan is at `minimum`, and at or
    /// above which it's at 100 %.
    public var heartRateLow = 100
    public var heartRateHigh = 170

    public private(set) var lastSent: Int?
    private var powers: [Double] = []
    private var waiting = 0

    public init(source: Source, ftp: Int) {
        self.source = source
        self.ftp = ftp
    }

    /// Call once a second. Returns a speed to send, or nil to leave it.
    public mutating func update(power: Double, heartRate: Double) -> Int? {
        powers.append(power)
        if powers.count > Self.powerWindow { powers.removeFirst(powers.count - Self.powerWindow) }
        let target: Int
        switch source {
        case .power:
            let avg = powers.reduce(0, +) / Double(powers.count)
            target = Self.speed(powerFraction: ftp > 0 ? avg / Double(ftp) : 0)
        case .heartRate:
            guard heartRate > 0 else { return nil }   // no sensor: leave the fan alone
            target = Self.speed(heartRate: heartRate, low: heartRateLow, high: heartRateHigh)
        }
        guard let last = lastSent else { return send(target) }
        if target == last { waiting = 0; return nil }
        if abs(target - last) >= Self.bigChange { return send(target) }
        waiting += 1
        return waiting >= Self.settleSeconds ? send(target) : nil
    }

    private mutating func send(_ s: Int) -> Int {
        lastSent = s
        waiting = 0
        return s
    }

    /// 50 % of FTP or less → `minimum`; FTP or more → 100 %; linear between.
    public static func speed(powerFraction f: Double) -> Int {
        ramp((f - 0.5) / 0.5)
    }

    public static func speed(heartRate: Double, low: Int, high: Int) -> Int {
        ramp((heartRate - Double(low)) / Double(max(high - low, 1)))
    }

    /// 0…1 → minimum…100, in 5 % steps.
    private static func ramp(_ x: Double) -> Int {
        let raw = Double(minimum) + min(max(x, 0), 1) * Double(100 - minimum)
        return Int((raw / 5).rounded()) * 5
    }
}
