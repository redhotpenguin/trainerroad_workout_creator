import CoreBluetooth
import Foundation

/// Cycling Power Service (0x1818).
///
/// TrainerRoad reads the *power number* from here (the Cycling Power Measurement),
/// while it uses FTMS for *control*. Without this service TR has no power source and
/// shows "---" for power even though the workout advances.
enum CPS {
    static let serviceUUID = CBUUID(string: "1818")
    static let measurementUUID = CBUUID(string: "2A63")  // notify
    static let featureUUID = CBUUID(string: "2A65")      // read
    static let sensorLocationUUID = CBUUID(string: "2A5D") // read

    /// Cycling Power Feature (read): uint32 bitmask. 0 = no optional features advertised
    /// (we report power-only, which is all TR needs for the power source).
    static func featureValue() -> Data {
        var d = Data()
        d.appendLE(UInt32(0))
        return d
    }

    /// Sensor Location (read): single byte. 0x0D = Rear Hub (sensible for a trainer).
    static func sensorLocationValue() -> Data {
        Data([0x0D])
    }

    /// Cycling Power Measurement (notify): flags (uint16) + instantaneous power (sint16).
    /// Flags = 0 → power-only, no optional fields. e.g. 150 W → 0000 9600.
    static func measurement(powerW: Int) -> Data {
        var d = Data()
        d.appendLE(UInt16(0))                 // flags: power-only
        d.appendLE(Int16(clamping: powerW))   // instantaneous power, watts
        return d
    }
}
