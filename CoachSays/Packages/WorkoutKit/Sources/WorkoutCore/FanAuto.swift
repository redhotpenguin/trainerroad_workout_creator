import Foundation

/// Sets a fan's speed from effort: power (against FTP), heart rate, or
/// the higher of the two. Speeds come in 5 % steps from the rider's lowest
/// speed to 100 %. To keep the fan from hunting, a new speed is sent at once
/// only if it's at least `bigChange` away from the last one; smaller changes
/// wait `settleSeconds`.
public struct FanAuto: Sendable {
    public enum Source: String, CaseIterable, Sendable {
        case power, heartRate
        /// The higher of the power and heart-rate speeds: power reacts the
        /// moment an interval starts, heart rate keeps cooling through the
        /// recovery after it.
        case effort
    }

    /// The rider's choices (Settings ▸ Fan).
    public struct Settings: Equatable, Sendable {
        /// Speed at easy effort, 0–100 %.
        public var minimum: Int
        /// Power, in % of FTP, at which the fan reaches 100 %. The rise
        /// starts at `powerRampStart` of FTP.
        public var fullPowerPercent: Int
        /// Heart rate where the fan starts to rise, and where it's at 100 %.
        public var heartRateLow: Int
        public var heartRateHigh: Int

        public static let powerRampStart = 0.5
        public static let standard = Settings(minimum: 20, fullPowerPercent: 100,
                                              heartRateLow: 100, heartRateHigh: 150)

        public init(minimum: Int, fullPowerPercent: Int, heartRateLow: Int, heartRateHigh: Int) {
            self.minimum = minimum
            self.fullPowerPercent = fullPowerPercent
            self.heartRateLow = heartRateLow
            self.heartRateHigh = heartRateHigh
        }
    }

    public static let bigChange = 10
    public static let settleSeconds = 15
    /// Seconds of power averaged (heart rate is smooth already).
    public static let powerWindow = 10

    public let source: Source
    public let ftp: Int
    public let settings: Settings

    public private(set) var lastSent: Int?
    private var powers: [Double] = []
    private var waiting = 0

    public init(source: Source, ftp: Int, settings: Settings = .standard) {
        self.source = source
        self.ftp = ftp
        self.settings = settings
    }

    /// Call once a second. Returns a speed to send, or nil to leave it.
    public mutating func update(power: Double, heartRate: Double) -> Int? {
        powers.append(power)
        if powers.count > Self.powerWindow { powers.removeFirst(powers.count - Self.powerWindow) }
        let avg = powers.reduce(0, +) / Double(powers.count)
        let byPower = Self.speed(powerFraction: ftp > 0 ? avg / Double(ftp) : 0, settings: settings)
        let byHeart = heartRate > 0 ? Self.speed(heartRate: heartRate, settings: settings) : nil
        let target: Int
        switch source {
        case .power: target = byPower
        case .heartRate:
            guard let byHeart else { return nil }   // no sensor: leave the fan alone
            target = byHeart
        case .effort: target = max(byPower, byHeart ?? 0)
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

    /// `powerRampStart` of FTP or less → minimum; `fullPowerPercent` of FTP
    /// or more → 100 %; linear between.
    public static func speed(powerFraction f: Double, settings: Settings = .standard) -> Int {
        let start = Settings.powerRampStart
        let full = max(Double(settings.fullPowerPercent) / 100, start + 0.05)
        return ramp((f - start) / (full - start), minimum: settings.minimum)
    }

    public static func speed(heartRate: Double, settings: Settings = .standard) -> Int {
        let span = Double(max(settings.heartRateHigh - settings.heartRateLow, 1))
        return ramp((heartRate - Double(settings.heartRateLow)) / span, minimum: settings.minimum)
    }

    /// 0…1 → minimum…100, in 5 % steps.
    private static func ramp(_ x: Double, minimum: Int) -> Int {
        let lo = Double(min(max(minimum, 0), 100))
        let raw = lo + min(max(x, 0), 1) * (100 - lo)
        return Int((raw / 5).rounded()) * 5
    }
}
