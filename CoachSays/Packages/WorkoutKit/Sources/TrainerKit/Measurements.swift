import Foundation

/// FTMS Indoor Bike Data (0x2AD2). Fields are nil when the flags leave them
/// out. A trainer may split one sample over several notifications using the
/// "More Data" flag; merge them with `merging(_:)`.
public struct IndoorBikeData: Equatable, Sendable {
    public var moreData = false
    public var speedKmh: Double?
    public var averageSpeedKmh: Double?
    public var cadence: Double?
    public var averageCadence: Double?
    public var distanceMeters: Int?
    public var resistanceLevel: Int?
    public var power: Int?
    public var averagePower: Int?
    public var totalEnergyKcal: Int?
    public var heartRate: Int?
    public var elapsedSeconds: Int?

    public init() {}

    /// Nil if the payload is truncated.
    public init?(_ data: Data) {
        var r = ByteReader(data)
        guard let flags = r.u16() else { return nil }
        func has(_ bit: Int) -> Bool { flags & (1 << bit) != 0 }
        moreData = has(0)
        if !has(0) { guard let v = r.u16() else { return nil }; speedKmh = Double(v) / 100 }
        if has(1) { guard let v = r.u16() else { return nil }; averageSpeedKmh = Double(v) / 100 }
        if has(2) { guard let v = r.u16() else { return nil }; cadence = Double(v) / 2 }
        if has(3) { guard let v = r.u16() else { return nil }; averageCadence = Double(v) / 2 }
        if has(4) { guard let v = r.u24() else { return nil }; distanceMeters = Int(v) }
        if has(5) { guard let v = r.s16() else { return nil }; resistanceLevel = Int(v) }
        if has(6) { guard let v = r.s16() else { return nil }; power = Int(v) }
        if has(7) { guard let v = r.s16() else { return nil }; averagePower = Int(v) }
        if has(8) {
            guard let total = r.u16(), r.skip(3) else { return nil }   // + per hour (u16), per minute (u8)
            totalEnergyKcal = total == 0xFFFF ? nil : Int(total)
        }
        if has(9) { guard let v = r.u8() else { return nil }; heartRate = v == 0 ? nil : Int(v) }
        if has(10) { guard r.skip(1) else { return nil } }                // metabolic equivalent
        if has(11) { guard let v = r.u16() else { return nil }; elapsedSeconds = Int(v) }
    }

    /// Fields from `newer` win; fields it lacks are kept.
    public func merging(_ newer: IndoorBikeData) -> IndoorBikeData {
        var m = self
        m.moreData = newer.moreData
        m.speedKmh = newer.speedKmh ?? speedKmh
        m.averageSpeedKmh = newer.averageSpeedKmh ?? averageSpeedKmh
        m.cadence = newer.cadence ?? cadence
        m.averageCadence = newer.averageCadence ?? averageCadence
        m.distanceMeters = newer.distanceMeters ?? distanceMeters
        m.resistanceLevel = newer.resistanceLevel ?? resistanceLevel
        m.power = newer.power ?? power
        m.averagePower = newer.averagePower ?? averagePower
        m.totalEnergyKcal = newer.totalEnergyKcal ?? totalEnergyKcal
        m.heartRate = newer.heartRate ?? heartRate
        m.elapsedSeconds = newer.elapsedSeconds ?? elapsedSeconds
        return m
    }
}

/// Cycling Power Measurement (0x2A63): power plus optional crank data for
/// cadence (see `CrankCadence`).
public struct CyclingPowerMeasurement: Equatable, Sendable {
    public var power: Int
    public var pedalBalancePercent: Double?
    public var crankRevolutions: UInt16?
    /// 1/1024 s.
    public var crankEventTime: UInt16?

    public init?(_ data: Data) {
        var r = ByteReader(data)
        guard let flags = r.u16(), let p = r.s16() else { return nil }
        func has(_ bit: Int) -> Bool { flags & (1 << bit) != 0 }
        power = Int(p)
        if has(0) { guard let v = r.u8() else { return nil }; pedalBalancePercent = Double(v) / 2 }
        if has(2) { guard r.skip(2) else { return nil } }                 // accumulated torque
        if has(4) { guard r.skip(6) else { return nil } }                 // wheel revs + time
        if has(5) {
            guard let revs = r.u16(), let time = r.u16() else { return nil }
            crankRevolutions = revs
            crankEventTime = time
        }
    }
}

/// Cadence from successive cumulative crank revolution counts and event times.
public struct CrankCadence: Sendable {
    private var last: (revs: UInt16, time: UInt16)?
    private var lastChange = 0
    public private(set) var rpm = 0.0

    public init() {}

    /// Returns the current cadence. If the count hasn't moved for
    /// `stopAfter` updates, cadence drops to 0.
    public mutating func update(revolutions: UInt16, eventTime: UInt16, stopAfter: Int = 8) -> Double {
        defer { last = (revolutions, eventTime) }
        guard let l = last else { return rpm }
        let dRevs = revolutions &- l.revs
        let dTime = eventTime &- l.time
        if dRevs == 0 || dTime == 0 {
            lastChange += 1
            if lastChange >= stopAfter { rpm = 0 }
            return rpm
        }
        lastChange = 0
        rpm = Double(dRevs) * 60 * 1024 / Double(dTime)
        return rpm
    }
}

/// Heart Rate Measurement (0x2A37).
public struct HeartRateMeasurement: Equatable, Sendable {
    public var bpm: Int
    /// Nil when the sensor doesn't report contact.
    public var contact: Bool?
    /// Milliseconds between beats (chest straps; optical sensors send none).
    public var rrIntervals: [Double] = []

    public init?(_ data: Data) {
        var r = ByteReader(data)
        guard let flags = r.u8() else { return nil }
        if flags & 0x01 != 0 { guard let v = r.u16() else { return nil }; bpm = Int(v) }
        else { guard let v = r.u8() else { return nil }; bpm = Int(v) }
        contact = flags & 0x04 != 0 ? flags & 0x02 != 0 : nil
        if flags & 0x08 != 0 { guard r.skip(2) else { return nil } }
        if flags & 0x10 != 0 {
            while let v = r.u16() { rrIntervals.append(Double(v) * 1000 / 1024) }
        }
    }
}

/// Fitness Machine Feature (0x2ACC).
public struct FTMSFeatures: Equatable, Sendable {
    public let machine: UInt32
    public let targets: UInt32

    public init?(_ data: Data) {
        var r = ByteReader(data)
        guard let m = r.u32(), let t = r.u32() else { return nil }
        machine = m
        targets = t
    }

    public var reportsCadence: Bool { machine & (1 << 1) != 0 }
    public var reportsPower: Bool { machine & (1 << 14) != 0 }
    public var supportsPowerTarget: Bool { targets & (1 << 3) != 0 }
    public var supportsSimulation: Bool { targets & (1 << 13) != 0 }
}

/// Supported Power Range (0x2AD8).
public struct PowerRange: Equatable, Sendable {
    public let minimum: Int
    public let maximum: Int
    public let increment: Int

    public init?(_ data: Data) {
        var r = ByteReader(data)
        guard let lo = r.s16(), let hi = r.s16(), let step = r.u16() else { return nil }
        minimum = Int(lo); maximum = Int(hi); increment = max(Int(step), 1)
    }

    public func clamp(_ watts: Int) -> Int {
        let w = min(max(watts, minimum), maximum)
        return w - (w - minimum) % increment
    }
}

/// FTMS Control Point (0x2AD9) requests. Used for ERG control (Phase 2,
/// second step); the trainer answers with an indication `0x80, op, result`.
public enum FTMSCommand: Equatable, Sendable {
    case requestControl
    case reset
    case setTargetPower(Int)
    case startOrResume
    case stop
    case pause
    /// Wind m/s, grade %, rolling resistance, wind resistance kg/m.
    case simulation(windSpeed: Double, grade: Double, crr: Double, cw: Double)

    public var bytes: Data {
        func le16(_ v: Int) -> [UInt8] {
            let u = UInt16(bitPattern: Int16(clamping: v))
            return [UInt8(u & 0xFF), UInt8(u >> 8)]
        }
        switch self {
        case .requestControl: return Data([0x00])
        case .reset: return Data([0x01])
        case .setTargetPower(let w): return Data([0x05] + le16(w))
        case .startOrResume: return Data([0x07])
        case .stop: return Data([0x08, 0x01])
        case .pause: return Data([0x08, 0x02])
        case let .simulation(wind, grade, crr, cw):
            return Data([0x11] + le16(Int((wind * 1000).rounded())) + le16(Int((grade * 100).rounded()))
                        + [UInt8(clamping: Int((crr * 10000).rounded())), UInt8(clamping: Int((cw * 100).rounded()))])
        }
    }
}

/// An FTMS Control Point indication: the trainer's answer to a command.
public struct FTMSResponse: Equatable, Sendable {
    public enum Result: UInt8, Sendable {
        case success = 1, notSupported, invalidParameter, failed, controlNotPermitted
    }
    public let opCode: UInt8
    public let result: Result?

    public init?(_ data: Data) {
        guard data.count >= 3, data[data.startIndex] == 0x80 else { return nil }
        opCode = data[data.startIndex + 1]
        result = Result(rawValue: data[data.startIndex + 2])
    }
}
