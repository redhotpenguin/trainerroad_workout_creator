import CoreBluetooth
import Foundation

/// Little-endian byte appenders for building GATT payloads.
extension Data {
    mutating func appendLE(_ v: UInt16) {
        Swift.withUnsafeBytes(of: v.littleEndian) { append(contentsOf: $0) }
    }
    mutating func appendLE(_ v: Int16) { appendLE(UInt16(bitPattern: v)) }
    mutating func appendLE(_ v: UInt32) {
        Swift.withUnsafeBytes(of: v.littleEndian) { append(contentsOf: $0) }
    }
}

/// Fitness Machine Service (0x1826) UUIDs, opcodes, and payload builders.
///
/// Layouts validated against the Phase 1 Python scaffold (`trainer_sim/ftms_service.py`):
///   feature      = 0240000008000000
///   power range  = 0000d0070100
///   bike data    = 4400 <speed*100> <cadence*2> <power>
enum FTMS {
    static let serviceUUID = CBUUID(string: "1826")
    static let featureUUID = CBUUID(string: "2ACC")
    static let indoorBikeDataUUID = CBUUID(string: "2AD2")
    static let controlPointUUID = CBUUID(string: "2AD9")
    static let statusUUID = CBUUID(string: "2ADA")
    static let powerRangeUUID = CBUUID(string: "2AD8")

    // Control Point op codes
    static let opRequestControl: UInt8 = 0x00
    static let opReset: UInt8 = 0x01
    static let opSetTargetPower: UInt8 = 0x05
    static let opStartResume: UInt8 = 0x07
    static let opStopPause: UInt8 = 0x08
    static let opSetSimParams: UInt8 = 0x11
    static let opResponse: UInt8 = 0x80

    // Control Point result codes
    static let resultSuccess: UInt8 = 0x01
    static let resultOpNotSupported: UInt8 = 0x02
    static let resultInvalidParameter: UInt8 = 0x03
    static let resultOperationFailed: UInt8 = 0x04
    static let resultControlNotPermitted: UInt8 = 0x05

    /// Fitness Machine Feature (read): Cadence (bit1) + Power Measurement (bit14);
    /// Target Setting: Power Target Setting Supported (bit3).
    static func featureValue() -> Data {
        var d = Data()
        let machine: UInt32 = (1 << 1) | (1 << 14)
        let target: UInt32 = (1 << 3)
        d.appendLE(machine)
        d.appendLE(target)
        return d
    }

    /// Supported Power Range (read): min (sint16), max (sint16), step (uint16).
    static func powerRangeValue() -> Data {
        var d = Data()
        d.appendLE(Int16(0))
        d.appendLE(Int16(2000))
        d.appendLE(UInt16(1))
        return d
    }

    /// Indoor Bike Data (notify): flags + instantaneous speed/cadence/power.
    /// Flags = Instantaneous Cadence (bit2) | Instantaneous Power (bit6); bit0 (More Data)
    /// cleared means Instantaneous Speed is present.
    static func indoorBikeData(speedKmh: Double, cadenceRpm: Double, powerW: Int) -> Data {
        var d = Data()
        let flags: UInt16 = (1 << 2) | (1 << 6)
        d.appendLE(flags)
        d.appendLE(UInt16(clamping: Int((speedKmh * 100).rounded())))     // 0.01 km/h
        d.appendLE(UInt16(clamping: Int((cadenceRpm * 2).rounded())))     // 0.5 rpm
        d.appendLE(Int16(clamping: powerW))                              // watts
        return d
    }

    /// Control Point response indication: [0x80, requestOp, resultCode].
    static func controlResponse(op: UInt8, result: UInt8) -> Data {
        Data([opResponse, op, result])
    }

    /// Fitness Machine Status (notify): opcode + optional params.
    static func status(op: UInt8, params: Data = Data()) -> Data {
        Data([op]) + params
    }
}
