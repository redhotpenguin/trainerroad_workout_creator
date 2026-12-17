import Foundation

/// What the app needs from any trainer connection, merged across the
/// characteristics a trainer sends (FTMS Indoor Bike Data first, Cycling
/// Power as fallback).
public struct TrainerReading: Equatable, Sendable {
    public var power: Int?
    public var cadence: Double?
    public var speedKmh: Double?
    /// Some trainers relay a heart rate in Indoor Bike Data.
    public var heartRate: Int?
    public var at: Date

    public init(power: Int? = nil, cadence: Double? = nil, speedKmh: Double? = nil,
                heartRate: Int? = nil, at: Date = .now) {
        self.power = power; self.cadence = cadence; self.speedKmh = speedKmh
        self.heartRate = heartRate; self.at = at
    }
}

public enum ConnectionState: Equatable, Sendable {
    case disconnected
    case connecting
    case connected
    case failed(String)

    public var isConnected: Bool { self == .connected }
}

/// Turns raw notifications from a trainer into `TrainerReading`s.
/// Shared by the DIRCON and Bluetooth trainer connections.
public struct TrainerDecoder: Sendable {
    private var pending: IndoorBikeData?
    private var crank = CrankCadence()
    private var lastFTMS: Date?

    public init() {}

    /// Returns a reading when the notification completes one.
    public mutating func decode(characteristic: UUID, value: Data, at now: Date = .now) -> TrainerReading? {
        if characteristic == GATT.indoorBikeData, let d = IndoorBikeData(value) {
            let merged = pending.map { $0.merging(d) } ?? d
            if d.moreData { pending = merged; return nil }
            pending = nil
            lastFTMS = now
            return TrainerReading(power: merged.power, cadence: merged.cadence, speedKmh: merged.speedKmh,
                                  heartRate: merged.heartRate, at: now)
        }
        if characteristic == GATT.cyclingPowerMeasurement, let m = CyclingPowerMeasurement(value) {
            var cadence: Double?
            if let revs = m.crankRevolutions, let t = m.crankEventTime {
                cadence = crank.update(revolutions: revs, eventTime: t)
            }
            // FTMS is preferred; use Cycling Power only if FTMS has gone quiet.
            if let last = lastFTMS, now.timeIntervalSince(last) < 3 { return nil }
            return TrainerReading(power: m.power, cadence: cadence, at: now)
        }
        return nil
    }
}
