import Foundation

/// Wahoo KICKR Headwind fan commands, written to `GATT.headwindControl`
/// without response. Community-documented, confirmed on firmware 2.0.43
/// (see docs/DEVICES.md).
public enum HeadwindCommand: Equatable, Sendable {
    /// Manual mode: the fan holds the speed it's given.
    case manualMode
    /// Fan speed 0–100 %. Applies in manual mode.
    case speed(Int)

    public var bytes: Data {
        switch self {
        case .manualMode: Data([0x04, 0x04])
        case .speed(let s): Data([0x02, UInt8(min(max(s, 0), 100))])
        }
    }
}

/// The fan's once-a-second status: `fd 01 <speed %> <mode>`.
public struct HeadwindStatus: Equatable, Sendable {
    public static let manualMode: UInt8 = 0x04
    public let speed: Int
    public let mode: UInt8
    public var isManual: Bool { mode == Self.manualMode }

    public init?(_ data: Data) {
        let b = [UInt8](data)
        guard b.count >= 4, b[0] == 0xFD, b[1] == 0x01 else { return nil }
        speed = Int(b[2])
        mode = b[3]
    }
}
