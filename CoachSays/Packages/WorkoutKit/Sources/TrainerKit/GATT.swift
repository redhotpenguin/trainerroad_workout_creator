import Foundation

/// Bluetooth GATT identifiers used by Coach Says, as full 128-bit UUIDs so
/// they work the same over CoreBluetooth and DIRCON.
public enum GATT {
    /// `0000XXXX-0000-1000-8000-00805F9B34FB`.
    public static func uuid(_ short: UInt16) -> UUID {
        UUID(uuidString: String(format: "0000%04X-0000-1000-8000-00805F9B34FB", short))!
    }

    /// The 16-bit form if `uuid` is on the Bluetooth base, else nil.
    public static func shortForm(_ uuid: UUID) -> UInt16? {
        let s = uuid.uuidString
        guard s.hasPrefix("0000"), s.hasSuffix("-0000-1000-8000-00805F9B34FB") else { return nil }
        return UInt16(s.dropFirst(4).prefix(4), radix: 16)
    }

    // Services
    public static let fitnessMachine = uuid(0x1826)
    public static let cyclingPower = uuid(0x1818)
    public static let heartRate = uuid(0x180D)
    public static let battery = uuid(0x180F)
    public static let deviceInformation = uuid(0x180A)

    // Characteristics
    public static let ftmsFeature = uuid(0x2ACC)
    public static let indoorBikeData = uuid(0x2AD2)
    public static let supportedPowerRange = uuid(0x2AD8)
    public static let ftmsControlPoint = uuid(0x2AD9)
    public static let fitnessMachineStatus = uuid(0x2ADA)
    public static let cyclingPowerMeasurement = uuid(0x2A63)
    public static let heartRateMeasurement = uuid(0x2A37)
    public static let batteryLevel = uuid(0x2A19)
    public static let firmwareRevision = uuid(0x2A26)

    /// Wahoo Headwind fan control (reverse-engineered; see docs/DEVICES.md).
    public static let headwindService = UUID(uuidString: "A026EE0C-0A7D-4AB3-97FA-F1500F9FEB8B")!
    public static let headwindControl = UUID(uuidString: "A026E038-0A7D-4AB3-97FA-F1500F9FEB8B")!
}

/// Little-endian reader for GATT payloads. Reads past the end return nil.
struct ByteReader {
    private let bytes: [UInt8]
    private(set) var offset = 0
    init(_ data: Data) { bytes = [UInt8](data) }

    var remaining: Int { bytes.count - offset }

    mutating func u8() -> UInt8? {
        guard remaining >= 1 else { return nil }
        defer { offset += 1 }
        return bytes[offset]
    }
    mutating func u16() -> UInt16? {
        guard remaining >= 2 else { return nil }
        defer { offset += 2 }
        return UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }
    mutating func s16() -> Int16? { u16().map { Int16(bitPattern: $0) } }
    mutating func u24() -> UInt32? {
        guard remaining >= 3 else { return nil }
        defer { offset += 3 }
        return UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16
    }
    mutating func u32() -> UInt32? {
        guard remaining >= 4 else { return nil }
        defer { offset += 4 }
        return (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[offset + $1]) << (8 * $1) }
    }
    mutating func skip(_ n: Int) -> Bool {
        guard remaining >= n else { return false }
        offset += n
        return true
    }
}
