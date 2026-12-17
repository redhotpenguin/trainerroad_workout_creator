import Foundation

/// Wahoo Direct Connect (DIRCON) framing: Bluetooth-style GATT operations
/// over TCP. Each message is a 6-byte header (version 1, message id,
/// sequence number, response code, big-endian body length) and a body.
/// Verified against the KICKR BIKE (docs/DEVICES.md).
public enum Dircon {
    public static let serviceType = "_wahoo-fitness-tnp._tcp"

    public enum MessageID: UInt8, Sendable {
        case discoverServices = 0x01
        case discoverCharacteristics = 0x02
        case read = 0x03
        case write = 0x04
        case enableNotifications = 0x05
        case notification = 0x06
    }

    public struct Message: Equatable, Sendable {
        public var id: UInt8
        public var sequence: UInt8
        public var responseCode: UInt8
        public var body: Data

        public init(id: MessageID, sequence: UInt8, responseCode: UInt8 = 0, body: Data = Data()) {
            self.id = id.rawValue
            self.sequence = sequence
            self.responseCode = responseCode
            self.body = body
        }

        init(rawID: UInt8, sequence: UInt8, responseCode: UInt8, body: Data) {
            id = rawID; self.sequence = sequence; self.responseCode = responseCode; self.body = body
        }

        public var messageID: MessageID? { MessageID(rawValue: id) }

        public var encoded: Data {
            let n = UInt16(body.count)
            return Data([1, id, sequence, responseCode, UInt8(n >> 8), UInt8(n & 0xFF)]) + body
        }
    }

    /// Splits a TCP byte stream into messages.
    public struct Decoder: Sendable {
        private var buffer = Data()
        public init() {}

        public mutating func feed(_ data: Data) -> [Message] {
            buffer.append(data)
            var out: [Message] = []
            while buffer.count >= 6 {
                let b = [UInt8](buffer.prefix(6))
                let length = Int(b[4]) << 8 | Int(b[5])
                guard buffer.count >= 6 + length else { break }
                let body = Data(buffer.dropFirst(6).prefix(length))
                out.append(Message(rawID: b[1], sequence: b[2], responseCode: b[3], body: body))
                buffer = Data(buffer.dropFirst(6 + length))
            }
            return out
        }
    }

    // MARK: Bodies

    public static func uuidBytes(_ u: UUID) -> Data {
        withUnsafeBytes(of: u.uuid) { Data($0) }
    }

    public static func uuid(from data: Data) -> UUID? {
        guard data.count >= 16 else { return nil }
        let b = [UInt8](data.prefix(16))
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                           b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    public struct Characteristic: Equatable, Sendable {
        public let uuid: UUID
        /// Bit 0 read, bit 1 write, bit 2 notify.
        public let properties: UInt8
        public var canRead: Bool { properties & 1 != 0 }
        public var canWrite: Bool { properties & 2 != 0 }
        public var canNotify: Bool { properties & 4 != 0 }
    }

    public static func parseServices(_ body: Data) -> [UUID] {
        stride(from: 0, to: body.count - 15, by: 16).compactMap { uuid(from: body.dropFirst($0)) }
    }

    /// Body is the service UUID, then (UUID, properties) per characteristic.
    public static func parseCharacteristics(_ body: Data) -> [Characteristic] {
        stride(from: 16, to: body.count - 16, by: 17).compactMap { i in
            uuid(from: body.dropFirst(i)).map { Characteristic(uuid: $0, properties: body[body.startIndex + i + 16]) }
        }
    }

    /// A notification or read response body: characteristic UUID then value.
    public static func splitValue(_ body: Data) -> (UUID, Data)? {
        uuid(from: body).map { ($0, Data(body.dropFirst(16))) }
    }
}
